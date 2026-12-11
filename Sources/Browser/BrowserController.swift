import Foundation
import Combine
import WebKit

// 浏览器控制器：接收模型下发的 BrowserAction，执行打开 / 浏览 / 提取 / 点击 / 下载。
// 模型本身不能直接操控浏览器；自动操作由模型下发指令、浏览器模块执行，结果再回喂模型。
final class BrowserController: ObservableObject {
    @Published var currentURL: URL?
    @Published var pageTitle: String = ""
    @Published var showBrowserPage: Bool = true   // 浏览器显示开关：关闭时后台提取内容、不弹页面
    @Published var extractedText: String = ""
    @Published var scripts: [ScriptInfo] = []
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false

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
            // TODO: 根据链接选择器定位页面元素并触发点击。
            break
        case .downloadFile:
            // 识别下载链接后转交 DownloadManager 后台加速下载；文件名取链接末尾路径。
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

    // 提取页面文字内容，送入模型上下文；长文本分段提取，用完释放。
    private func extractPageText(target: String?) {
        guard let webView = webView else { return }
        let script = "document.body.innerText"
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let text = result as? String else { return }
            self?.extractedText = text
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
}
