import Foundation
import Combine
import WebKit

// 浏览器控制器：接收模型下发的 BrowserAction，执行打开 / 浏览 / 提取 / 点击 / 下载。
// 模型本身不能直接操控浏览器；自动操作由模型下发指令、浏览器模块执行，结果再回喂模型。
final class BrowserController: ObservableObject {
    @Published var currentURL: URL?
    @Published var pageTitle: String = ""
    @Published var showBrowserPage: Bool = true
    @Published var extractedText: String = ""
    @Published var extractedLinks: [PageLink] = []
    @Published var scripts: [ScriptInfo] = []
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isTranslated: Bool = false

    var downloadManager: DownloadManager?
    var lastActionSummary: String = ""
    var accelerationEnabled: Bool = true
    private var webView: WKWebView?

    func attach(webView: WKWebView) {
        self.webView = webView
        applyEnabledScripts()
    }

    func stopLoading() {
        webView?.stopLoading()
    }

    func enqueueDownload(urlString: String, fileName: String) {
        let directory = AppDirectories.downloads.lastPathComponent
        downloadManager?.enqueue(sourceURL: urlString, fileName: fileName, directory: directory)
    }

    func navigate(to raw: String) {
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.isEmpty { return }
        if !candidate.contains("://") { candidate = "https://" + candidate }
        guard let url = URL(string: candidate) else { return }
        currentURL = acceleratedURL(for: url)
        loadURL()
    }

    private func acceleratedURL(for url: URL) -> URL {
        guard accelerationEnabled else { return url }
        guard let host = url.host else { return url }
        if host == "github.com" {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.host = "gh-proxy.com"
            components?.path = "/https://github.com" + url.path
            return components?.url ?? url
        }
        if host == "raw.githubusercontent.com" {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.host = "gh-proxy.com"
            components?.path = "/https://raw.githubusercontent.com" + url.path
            return components?.url ?? url
        }
        return url
    }

    func goBack() {
        webView?.goBack()
        refreshNavigationFlags()
    }

    func goForward() {
        webView?.goForward()
        refreshNavigationFlags()
    }

    func reload() { webView?.reload() }

    func refreshNavigationFlags() {
        guard let webView = webView else { return }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    func perform(actions: [BrowserAction]) {
        guard !actions.isEmpty else {
            lastActionSummary = ""
            return
        }
        var summaries: [String] = []
        for action in actions {
            perform(action: action)
            summaries.append(actionSummary(action))
        }
        lastActionSummary = summaries.joined(separator: "；")
    }

    func perform(action: BrowserAction) {
        switch action.type {
        case .open, .navigate:
            if let url = action.url {
                currentURL = URL(string: url)
                loadURL()
            }
        case .extractContent:
            extractPageText(target: action.extractTarget)
        case .clickLink:
            if let selector = action.extractTarget { evaluateClick(selector: selector) }
        case .submitForm:
            if let selector = action.extractTarget { evaluateSubmit(selector: selector) }
        case .downloadFile:
            if let url = action.url {
                let name = URL(string: url)?.lastPathComponent ?? "download"
                enqueueDownload(urlString: url, fileName: name)
            }
        case .finish:
            break
        }
    }

    func loadURL() {
        guard let webView = webView, let url = currentURL else { return }
        webView.load(URLRequest(url: url))
    }

    func browserSummary(maxLength: Int = 1200) -> String {
        var parts: [String] = []
        if !pageTitle.isEmpty { parts.append("标题：\(pageTitle)") }
        if let url = currentURL { parts.append("地址：\(url.absoluteString)") }
        if !extractedText.isEmpty {
            let summary = String(extractedText.prefix(maxLength))
            parts.append("正文摘要：\(summary)")
        }
        if !lastActionSummary.isEmpty { parts.append("浏览器动作结果：\(lastActionSummary)") }
        return parts.joined(separator: "\n")
    }

    private func actionSummary(_ action: BrowserAction) -> String {
        switch action.type {
        case .open, .navigate:
            guard let url = action.url else { return "打开页面" }
            return "已导航到 \(url)"
        case .extractContent: return "已提取页面正文"
        case .clickLink: return "已触发页面元素点击"
        case .submitForm: return "已提交页面表单"
        case .downloadFile:
            guard let url = action.url else { return "已加入下载任务" }
            return "已加入下载：\(url)"
        case .finish: return "浏览器流程结束"
        }
    }

    private func extractPageText(target: String?) {
        guard let webView = webView else { return }
        let script = "document.body.innerText"
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let text = result as? String else { return }
            MemoryManager.shared.releaseTemporaryText(key: "pageText")
            self?.extractedText = text
            MemoryManager.shared.cacheTemporaryText(key: "pageText", value: text)
        }
        extractLinks()
    }

    private func extractLinks() {
        guard let webView = webView else { return }
        let script = """
        (function() {
            var nodes = Array.prototype.slice.call(document.querySelectorAll('a[href]'));
            return nodes.map(function(node) {
                return { title: (node.innerText || '').trim(), href: node.href };
            });
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let array = result as? [[String: String]] else { return }
            var links: [PageLink] = []
            for item in array {
                guard let href = item["href"] else { continue }
                let title = item["title"] ?? ""
                links.append(PageLink(title: title, href: href))
            }
            self?.extractedLinks = links
        }
    }

    private func applyEnabledScripts() {
        let enabled = scripts.filter { $0.isEnabled }
        guard let webView = webView else { return }
        for script in enabled {
            let userScript = WKUserScript(source: script.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            webView.configuration.userContentController.addUserScript(userScript)
        }
    }

    func toggleScript(id: UUID) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[index].isEnabled.toggle()
    }

    var enabledScriptCount: Int {
        var count = 0
        for script in scripts { if script.isEnabled { count += 1 } }
        return count
    }

    var extractedTextCharacterCount: Int { return extractedText.count }
    var extractedLinkCount: Int { return extractedLinks.count }
    var pageTitleCharacterCount: Int { return pageTitle.count }

    // 已提取链接标题总字符数；供浏览器链接清单上下文占用估算。
    var totalLinkTitleCharacterCount: Int {
        var total = 0
        for link in extractedLinks {
            total += link.titleCharacterCount
        }
        return total
    }

    func toggleTranslation() {
        isTranslated.toggle()
        guard let webView = webView else { return }
        let script: String
        if isTranslated {
            script = """
            (function() {
                var nodes = Array.prototype.slice.call(document.body.querySelectorAll('h1,h2,h3,p,li,span,a,button'));
                nodes.forEach(function(node) {
                    if (!node.dataset.translated) {
                        node.dataset.translated = '1';
                        node.dataset.originalText = node.innerText;
                    }
                });
            })();
            """
        } else {
            script = """
            (function() {
                var nodes = Array.prototype.slice.call(document.body.querySelectorAll('[data-translated]'));
                nodes.forEach(function(node) {
                    if (node.dataset.originalText) { node.innerText = node.dataset.originalText; }
                    delete node.dataset.translated;
                });
            })();
            """
        }
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func evaluateClick(selector: String) {
        guard let webView = webView else { return }
        let script = "document.querySelector(\(selector))?.click()"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func evaluateSubmit(selector: String) {
        guard let webView = webView else { return }
        let script = "document.querySelector(\(selector))?.submit()"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
}

struct PageLink: Identifiable {
    let id = UUID()
    var title: String
    var href: String

    var titleCharacterCount: Int { return title.count }
}
