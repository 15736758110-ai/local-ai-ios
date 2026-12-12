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
    private var webView: WKWebView?

    func attach(webView: WKWebView) {
        self.webView = webView
        applyEnabledScripts()
    }

    func stopLoading() {
        webView?.stopLoading()
    }

    // 浏览器识别到下载链接后转交下载器后台下载。
    func enqueueDownload(urlString: String, fileName: String) {
        let directory = AppDirectories.downloads.lastPathComponent
        downloadManager?.enqueue(sourceURL: urlString, fileName: fileName, directory: directory)
    }

    // 地址栏输入导航：补全 https:// 协议后加载。
    func navigate(to raw: String) {
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.isEmpty {
            return
        }
        if !candidate.contains("://") {
            candidate = "https://" + candidate
        }
        guard let url = URL(string: candidate) else {
            return
        }
        currentURL = url
        loadURL()
    }

    func goBack() {
        webView?.goBack()
        refreshNavigationFlags()
    }

    func goForward() {
        webView?.goForward()
        refreshNavigationFlags()
    }

    func reload() {
        webView?.reload()
    }

    func refreshNavigationFlags() {
        guard let webView = webView else {
            return
        }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // 执行模型下发的浏览器动作。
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
            if let selector = action.extractTarget {
                evaluateClick(selector: selector)
            }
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
        let request = URLRequest(url: url)
        webView.load(request)
    }

    // 返回当前页面标题、地址和已提取正文摘要，供模型请求拼装浏览器上下文。
    func browserSummary(maxLength: Int = 1200) -> String {
        var parts: [String] = []
        if !pageTitle.isEmpty {
            parts.append("标题：\(pageTitle)")
        }
        if let url = currentURL {
            parts.append("地址：\(url.absoluteString)")
        }
        if !extractedText.isEmpty {
            let summary = String(extractedText.prefix(maxLength))
            parts.append("正文摘要：\(summary)")
        }
        return parts.joined(separator: "\n")
    }

    // 提取页面文字内容，送入模型上下文；长文本分段提取，用完释放。
    private func extractPageText(target: String?) {
        guard let webView = webView else { return }
        let script = "document.body.innerText"
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let text = result as? String else { return }
            self?.extractedText = text
            MemoryManager.shared.cacheTemporaryText(key: "pageText", value: text)
        }
        extractLinks()
    }

    // 扫描页面内链接（文字 + href），供模型判断下一步浏览目标。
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

    // 注入已启用脚本；页面切换后随页面重新应用。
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

    // 翻译按钮：第一版注入占位翻译脚本；真实翻译引擎后续接入。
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
                    if (node.dataset.originalText) {
                        node.innerText = node.dataset.originalText;
                    }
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
}

// 页面链接条目：标题与目标地址。
struct PageLink: Identifiable {
    let id = UUID()
    var title: String
    var href: String
}
