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
    @Published var extractedLinks: [PageLink] = []
    @Published var actionRecords: [BrowserActionRecord] = []
    @Published var scripts: [ScriptInfo] = []
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var translationEnabled: Bool = false
    @Published var translationTargetLang: String = "zh-CN"
    @Published var isTranslated: Bool = false
    @Published var isTranslating: Bool = false
    @Published var history: [BrowserRecord] = []
    @Published var bookmarks: [BrowserRecord] = []
    @Published var browserTheme: BrowserTheme = .system
    @Published var pageProgress: Double = 0
    @Published var pageError: String?
    @Published var pageLoadDiagnostics: String = ""
    @Published var agentStatus: String = "待命"
    @Published var agentCurrentStep: Int = 0
    @Published var agentTotalSteps: Int = 0
    @Published var pendingAgentConfirmation: Bool = false

    private var pendingAgentResolution: ((Bool) -> Void)?

    private let historyStore = JsonStore<BrowserRecord>(fileName: "browser_history")
    private let bookmarkStore = JsonStore<BrowserRecord>(fileName: "browser_bookmarks")

    var downloadManager: DownloadManager?
    var onPresentBrowser: (() -> Void)?
    var onStopAgent: (() -> Void)?
    var lastActionSummary: String = ""
    private var webView: WKWebView?
    private var progressObserver: NSKeyValueObservation?
    private var pendingAgentNavigationCompletion: ((Bool, String) -> Void)?
    private var pendingAgentNavigationTimeout: DispatchWorkItem?
    private var agentExecutionID = UUID()
    private let translationController: TranslationController
    private var appliedThemeDark: Bool?

    static let sharedProcessPool = WKProcessPool()
    static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    init() {
        history = historyStore.load()
        bookmarks = bookmarkStore.load()
        translationController = TranslationController(service: GoogleTranslationService())
        translationController.onTranslatingChange = { [weak self] translating in
            self?.isTranslating = translating
        }
        translationController.onTranslatedChange = { [weak self] translated in
            self?.isTranslated = translated
        }
        Self.configureSharedNetworkCache()
    }

    // 网络缓存压低内存与磁盘占用；网页正文缓存在 App 自己的预算缓存层，不依赖 WebKit 持久化磁盘缓存。
    private static func configureSharedNetworkCache() {
        URLCache.shared = URLCache(
            memoryCapacity: 2 * 1024 * 1024,
            diskCapacity: 8 * 1024 * 1024,
            directory: nil
        )
    }

    // 复用单个 WebView：停止加载并清空 DOM；实例保留，页面大对象立即释放。
    func clearPageContent() {
        webView?.stopLoading()
        webView?.loadHTMLString("", baseURL: nil)
        extractedText = ""
        MemoryManager.shared.releaseTemporaryText(key: "pageText")
    }

    func attach(webView: WKWebView) {
        self.webView = webView
        webView.customUserAgent = Self.mobileUserAgent
        webView.configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        translationController.attach(webView: webView)
        progressObserver = webView.observe(\.estimatedProgress, options: [.new]) { observed, _ in
            self.pageProgress = min(max(observed.estimatedProgress, 0), 1)
        }
        applyEnabledScripts()
        applyBrowserTheme()
        if currentURL != nil {
            loadURL()
        }
    }

    func stopLoading() {
        webView?.stopLoading()
    }

    // 浏览器识别到下载链接后转交下载器后台下载。
    func enqueueDownload(urlString: String, fileName: String) {
        let directory = downloadManager?.defaultDirectory ?? AppDirectories.downloads.lastPathComponent
        downloadManager?.enqueue(sourceURL: urlString, fileName: fileName, directory: directory)
    }

    // 地址栏输入导航：网址直连；普通关键词转为搜索地址。下载镜像只作用于文件下载，不改动网页会话。
    func navigate(to raw: String) {
        guard let url = makeNavigableURL(raw) else {
            return
        }
        pageError = nil
        currentURL = url
        loadURL()
        onPresentBrowser?()
    }

    private func makeNavigableURL(_ raw: String) -> URL? {
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.isEmpty {
            return nil
        }
        if candidate.contains("://") {
            return isValidHTTPURL(candidate) ? URL(string: candidate) : nil
        }
        if !candidate.contains(" "), candidate.contains(".") {
            let directURL = "https://" + candidate
            return isValidHTTPURL(directURL) ? URL(string: directURL) : nil
        }
        guard let encoded = candidate.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        return URL(string: "https://www.bing.com/search?q=" + encoded)
    }

    // 导航链接必须是 http/https，且不能缺少主机名；空主机地址不进入 WebView。
    private func isValidHTTPURL(_ raw: String?) -> Bool {
        guard let raw = raw else {
            return false
        }
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: candidate) else {
            return false
        }
        guard let scheme = url.scheme, scheme == "http" || scheme == "https" else {
            return false
        }
        guard let host = url.host, !host.isEmpty else {
            return false
        }
        return true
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

    func cycleBrowserTheme() {
        let order: [BrowserTheme] = [.system, .light, .dark]
        if let index = order.firstIndex(of: browserTheme) {
            browserTheme = order[(index + 1) % order.count]
        }
        applyBrowserTheme()
    }

    // 浏览器独立主题：页面加载完成后注入覆盖样式；跟随系统时读取 WebView 当前浅色/深色模式。
    func applyBrowserTheme() {
        guard let webView = webView else {
            return
        }
        let isDark: Bool
        switch browserTheme {
        case .system:
            isDark = webView.traitCollection.userInterfaceStyle == .dark
        case .light:
            isDark = false
        case .dark:
            isDark = true
        }
        guard appliedThemeDark != isDark else {
            return
        }
        appliedThemeDark = isDark
        let css = isDark ? BrowserTheme.darkCss : BrowserTheme.lightCss
        guard let cssJSON = String(data: try! JSONEncoder().encode(css), encoding: .utf8) else {
            return
        }
        let script = """
        var oldStyle = document.getElementById('browser-theme-style');
        if (oldStyle) { oldStyle.remove(); }
        var style = document.createElement('style');
        style.id = 'browser-theme-style';
        style.textContent = \(cssJSON);
        if (document.head) { document.head.appendChild(style); }
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    func refreshNavigationFlags() {
        guard let webView = webView else {
            return
        }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // 页面完成加载后写入浏览历史；同一地址去重，最新记录排在最前。
    func recordHistory() {
        guard let url = currentURL else {
            return
        }
        let title = pageTitle.isEmpty ? (url.host ?? url.absoluteString) : pageTitle
        let record = BrowserRecord(
            id: UUID(),
            title: title,
            urlString: url.absoluteString,
            createdAt: Date()
        )
        history.removeAll { item in
            return item.urlString == record.urlString
        }
        history.insert(record, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        historyStore.save(history)
    }

    var isBookmarked: Bool {
        guard let url = currentURL?.absoluteString else {
            return false
        }
        return bookmarks.contains { item in
            return item.urlString == url
        }
    }

    func toggleBookmark() {
        guard let url = currentURL?.absoluteString else {
            return
        }
        if let index = bookmarks.firstIndex(where: { item in item.urlString == url }) {
            bookmarks.remove(at: index)
        } else {
            let title = pageTitle.isEmpty ? (currentURL?.host ?? url) : pageTitle
            let record = BrowserRecord(
                id: UUID(),
                title: title,
                urlString: url,
                createdAt: Date()
            )
            bookmarks.insert(record, at: 0)
        }
        bookmarkStore.save(bookmarks)
    }

    func removeHistory(id: UUID) {
        history.removeAll { item in
            return item.id == id
        }
        historyStore.save(history)
    }

    func removeBookmark(id: UUID) {
        bookmarks.removeAll { item in
            return item.id == id
        }
        bookmarkStore.save(bookmarks)
    }

    func openRecord(_ record: BrowserRecord) {
        navigate(to: record.urlString)
    }

    // 新页面加载完成后同步开关与目标语言；翻译开关状态保留，便于链接跳转后的新页面继续自动翻译。
    func onPageFinished() {
        translationController.handlePageFinished(
            enabled: translationEnabled,
            targetLang: translationTargetLang
        )
        completePendingAgentNavigation(success: true, message: "网页加载完成")
    }

    // 页面导航失败时结束等待，避免 Agent 永久挂起。
    func onPageFailed(_ message: String) {
        completePendingAgentNavigation(success: false, message: "网页加载失败：\(message)")
    }

    // 取消当前 Agent 浏览器步骤；迟到的 JavaScript / 导航回调会因执行令牌失效而被丢弃。
    func cancelAgentActions() {
        agentExecutionID = UUID()
        pendingAgentNavigationTimeout?.cancel()
        pendingAgentNavigationTimeout = nil
        pendingAgentNavigationCompletion = nil
        pendingAgentResolution = nil
        pendingAgentConfirmation = false
        if agentStatus != "待命" && agentStatus != "已完成" {
            agentStatus = "已停止"
        }
        webView?.stopLoading()
    }

    // 只有用户点击确认卡片才会放行当前暂停的敏感动作。
    func resolveAgentConfirmation(approved: Bool) {
        guard let resolution = pendingAgentResolution else { return }
        pendingAgentResolution = nil
        pendingAgentConfirmation = false
        agentStatus = approved ? "正在执行" : "已取消"
        resolution(approved)
    }

    private func waitForAgentNavigation(completion: @escaping (Bool, String) -> Void) {
        pendingAgentNavigationTimeout?.cancel()
        pendingAgentNavigationCompletion = completion
        let timeout = DispatchWorkItem { [weak self] in
            self?.completePendingAgentNavigation(success: false, message: "等待网页加载超时")
        }
        pendingAgentNavigationTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: timeout)
    }

    private func completePendingAgentNavigation(success: Bool, message: String) {
        guard let completion = pendingAgentNavigationCompletion else { return }
        pendingAgentNavigationCompletion = nil
        pendingAgentNavigationTimeout?.cancel()
        pendingAgentNavigationTimeout = nil
        completion(success, message)
    }

    // 点击或提交后等待 WebKit 导航稳定；不阻塞主线程，最多等待 12 秒。
    private func waitForPageSettle(startedAt: Date = Date(), completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, let webView = self.webView else {
                completion(false)
                return
            }
            let elapsed = Date().timeIntervalSince(startedAt)
            if elapsed >= 12 {
                completion(false)
            } else if !webView.isLoading && elapsed >= 0.7 {
                completion(true)
            } else {
                self.waitForPageSettle(startedAt: startedAt, completion: completion)
            }
        }
    }

    // Agent 专用串行执行入口：每一步完成并回写结果后才执行下一步，单轮最多 8 个动作。
    func performAgentActions(
        _ actions: [BrowserAction],
        completion: @escaping (String) -> Void
    ) {
        guard !actions.isEmpty else {
            completion("没有可执行的浏览器动作。")
            return
        }
        cancelAgentActions()
        actionRecords.removeAll()
        let executionID = agentExecutionID
        let limitedActions = Array(actions.prefix(8))
        agentCurrentStep = 0
        agentTotalSteps = limitedActions.count
        agentStatus = "正在执行"
        var summaries: [String] = []

        func runNext(_ index: Int) {
            guard executionID == self.agentExecutionID else { return }
            guard index < limitedActions.count else {
                if actions.count > limitedActions.count {
                    summaries.append("本轮动作数量超过上限，剩余动作未执行")
                }
                self.lastActionSummary = summaries.joined(separator: "；")
                self.agentStatus = "已完成"
                self.pendingAgentConfirmation = false
                completion(self.lastActionSummary)
                return
            }

            let action = limitedActions[index]
            self.agentCurrentStep = index + 1
            self.agentStatus = "正在执行第 \(index + 1) 步"
            let record = self.makeActionRecord(action)
            self.actionRecords.append(record)

            func finishStep(_ success: Bool, _ detail: String) {
                guard executionID == self.agentExecutionID else { return }
                if let recordIndex = self.actionRecords.lastIndex(where: { $0.id == record.id }) {
                    self.actionRecords[recordIndex].isValid = success
                    self.actionRecords[recordIndex].summary = detail
                }
                summaries.append(detail)
                self.lastActionSummary = summaries.joined(separator: "；")
                if success {
                    runNext(index + 1)
                } else {
                    if !self.pendingAgentConfirmation {
                        self.agentStatus = "执行遇到问题"
                    }
                    completion(self.lastActionSummary + "；流程已暂停，等待模型根据执行结果重新判断")
                }
            }

            switch action.type {
            case .open, .navigate:
                guard let url = action.url, self.isValidHTTPURL(url) else {
                    finishStep(false, "导航地址无效，未执行")
                    return
                }
                guard self.webView != nil else {
                    finishStep(false, "浏览器尚未初始化，无法打开网页")
                    return
                }
                self.waitForAgentNavigation { success, message in
                    finishStep(success, success ? "已打开页面：\(self.currentURL?.absoluteString ?? url)" : message)
                }
                self.navigate(to: url)

            case .extractContent:
                self.extractPageText(target: action.extractTarget) { success in
                    let detail = success
                        ? "已提取页面正文 \(self.extractedText.count) 字、链接 \(self.extractedLinks.count) 条"
                        : "页面正文提取失败"
                    finishStep(success, detail)
                }

            case .clickLink:
                guard let selector = action.extractTarget, !selector.isEmpty else {
                    finishStep(false, "点击动作缺少 CSS 选择器")
                    return
                }
                self.evaluateClick(selector: selector) { success in
                    guard success else {
                        finishStep(false, "页面未找到匹配链接，未触发点击")
                        return
                    }
                    self.waitForPageSettle {
                        guard $0 else {
                            finishStep(false, "点击后页面未能稳定加载")
                            return
                        }
                        self.extractPageText(target: nil) { extracted in
                            finishStep(extracted, extracted ? "已点击链接并更新页面内容" : "点击成功，但页面内容提取失败")
                        }
                    }
                }

            case .fillForm:
                guard let selector = action.extractTarget, let value = action.payload else {
                    finishStep(false, "填写动作缺少选择器或内容")
                    return
                }
                self.evaluateFill(selector: selector, text: value) { success in
                    finishStep(success, success ? "已填写目标输入框" : "未找到可填写的输入框")
                }

            case .submitForm:
                guard let selector = action.extractTarget, !selector.isEmpty else {
                    finishStep(false, "提交动作缺少表单选择器")
                    return
                }
                self.pendingAgentConfirmation = true
                self.agentStatus = "等待用户确认"
                self.pendingAgentResolution = { approved in
                    guard executionID == self.agentExecutionID else { return }
                    guard approved else {
                        finishStep(false, "用户取消了表单提交，未执行提交动作")
                        return
                    }
                    self.evaluateSubmit(selector: selector) { success in
                        guard success else {
                            finishStep(false, "未找到可提交的表单")
                            return
                        }
                        self.waitForPageSettle {
                            guard $0 else {
                                finishStep(false, "表单提交后页面未能稳定加载")
                                return
                            }
                            self.extractPageText(target: nil) { extracted in
                                finishStep(extracted, extracted ? "用户确认后已提交表单并更新页面内容" : "表单已提交，但页面内容提取失败")
                            }
                        }
                    }
                }

            case .scroll:
                self.evaluateScroll(selector: action.extractTarget, direction: action.payload) { success in
                    finishStep(success, success ? "页面滚动完成" : "页面滚动失败")
                }

            case .wait:
                guard let requestedSeconds = self.waitSeconds(action.payload) else {
                    finishStep(false, "等待时间无效，必须是非负数字")
                    return
                }
                let seconds = min(requestedSeconds, 10)
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                    finishStep(true, "已等待 \(String(format: "%.1f", seconds)) 秒")
                }

            case .goBack:
                guard let webView = self.webView, webView.canGoBack else {
                    finishStep(false, "当前页面没有可返回的上一页")
                    return
                }
                self.waitForAgentNavigation { success, message in
                    finishStep(success, success ? "已返回上一页" : message)
                }
                webView.goBack()

            case .downloadFile:
                guard let url = action.url, self.isValidHTTPURL(url) else {
                    finishStep(false, "下载地址无效，未加入下载")
                    return
                }
                let name = URL(string: url)?.lastPathComponent ?? "download"
                self.enqueueDownload(urlString: url, fileName: name)
                finishStep(true, "已加入下载队列：\(name)")

            case .finish:
                if let recordIndex = self.actionRecords.lastIndex(where: { $0.id == record.id }) {
                    self.actionRecords[recordIndex].isValid = true
                    self.actionRecords[recordIndex].summary = "模型要求结束浏览器流程"
                }
                summaries.append("模型要求结束浏览器流程")
                self.lastActionSummary = summaries.joined(separator: "；")
                completion(self.lastActionSummary)
            }
        }

        runNext(0)
    }

    // 批量执行模型下发的浏览器动作；按顺序导航、提取、点击或下载，并记录执行摘要供下一轮模型上下文使用。
    func perform(actions: [BrowserAction]) {
        guard !actions.isEmpty else {
            lastActionSummary = ""
            actionRecords.removeAll()
            return
        }
        var summaries: [String] = []
        for action in actions {
            perform(action: action)
            let record = makeActionRecord(action)
            actionRecords.append(record)
            summaries.append(record.summary)
        }
        lastActionSummary = summaries.joined(separator: "；")
    }

    // 执行模型下发的浏览器动作。
    func perform(action: BrowserAction) {
        switch action.type {
        case .open, .navigate:
            if let url = action.url {
                navigate(to: url)
            }
        case .extractContent:
            extractPageText(target: action.extractTarget)
        case .clickLink:
            // 根据链接选择器定位页面元素并触发点击；选择器先转义为 JS 字符串字面量。
            if let selector = action.extractTarget {
                evaluateClick(selector: selector) { [weak self] success in
                    self?.updateRecord(for: action, success: success)
                }
            }
        case .submitForm:
            if let selector = action.extractTarget {
                evaluateSubmit(selector: selector) { [weak self] success in
                    self?.updateRecord(for: action, success: success)
                }
            }
        case .fillForm:
            if let selector = action.extractTarget, let text = action.payload {
                evaluateFill(selector: selector, text: text) { [weak self] success in
                    self?.updateRecord(for: action, success: success)
                }
            }
        case .scroll:
            evaluateScroll(selector: action.extractTarget, direction: action.payload)
        case .wait:
            // 等待动作不阻塞主线程；仅记录等待意图，页面是否加载完成由 WebKit 导航状态跟踪。
            break
        case .goBack:
            goBack()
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
        webView?.stopLoading()
        pageProgress = 0
        guard let webView = webView, let url = currentURL else { return }
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)
        request.httpShouldUsePipelining = true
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
        if !lastActionSummary.isEmpty {
            parts.append("浏览器动作结果：\(lastActionSummary)")
        }
        if !actionRecords.isEmpty {
            let recentRecords = Array(actionRecords.suffix(5))
            let recordLines = recentRecords.map { record in
                return "\(record.actionType)：\(record.summary)"
            }
            parts.append("浏览器动作记录：\(recordLines.joined(separator: "；"))")
        }
        return parts.joined(separator: "\n")
    }

    private func makeActionRecord(_ action: BrowserAction) -> BrowserActionRecord {
        let isValid = actionIsValid(action)
        let summary = actionRecordSummary(action, isValid: isValid)
        return BrowserActionRecord(
            actionType: action.type.rawValue,
            url: action.url,
            extractTarget: action.extractTarget,
            summary: summary,
            recordedAt: Date(),
            isValid: isValid
        )
    }

    private func actionIsValid(_ action: BrowserAction) -> Bool {
        switch action.type {
        case .open, .navigate, .downloadFile:
            return isValidHTTPURL(action.url)
        case .clickLink, .submitForm:
            return !(action.extractTarget ?? "").isEmpty
        case .fillForm:
            return !(action.extractTarget ?? "").isEmpty && !(action.payload ?? "").isEmpty
        case .scroll:
            return true
        case .wait:
            return waitSeconds(action.payload) != nil
        case .extractContent, .finish, .goBack:
            return true
        }
    }

    private func actionRecordSummary(_ action: BrowserAction, isValid: Bool) -> String {
        if !isValid {
            switch action.type {
            case .open, .navigate, .downloadFile:
                return "动作缺少目标链接，未生成有效浏览器记录"
            case .clickLink, .submitForm, .fillForm:
                return "动作缺少页面选择器或填写内容，未生成有效浏览器记录"
            case .scroll, .wait, .goBack:
                return actionSummary(action)
            case .extractContent, .finish:
                return actionSummary(action)
            }
        }
        return actionSummary(action)
    }

    private func actionSummary(_ action: BrowserAction) -> String {
        switch action.type {
        case .open, .navigate:
            guard let url = action.url else { return "打开页面" }
            return "已导航到 \(url)"
        case .extractContent:
            return "已提取页面正文"
        case .clickLink:
            return "已触发页面元素点击"
        case .submitForm:
            return "已提交页面表单"
        case .fillForm:
            return "已填写表单输入框"
        case .scroll:
            return "已滚动页面"
        case .wait:
            let seconds = waitSeconds(action.payload) ?? 0
            return "已请求等待 \(Int(seconds.rounded())) 秒后继续"
        case .goBack:
            return "已返回上一页"
        case .downloadFile:
            guard let url = action.url else { return "已加入下载任务" }
            return "已加入下载：\(url)"
        case .finish:
            return "浏览器流程结束"
        }
    }

    // 提取页面文字内容，送入模型上下文；长文本分段提取，用完释放。
    private func extractPageText(target: String?, completion: ((Bool) -> Void)? = nil) {
        guard let webView = webView else {
            completion?(false)
            return
        }
        let script = "document.body.innerText"
        webView.evaluateJavaScript(script) { [weak self] result, error in
            guard let self = self, error == nil, let rawText = result as? String else {
                completion?(false)
                return
            }
            let compact = MemoryBudget.compactWhitespace(rawText)
            let limited = MemoryBudget.trim(compact, limit: MemoryBudget.current.pageCharacterLimit)
            MemoryManager.shared.releaseTemporaryText(key: "pageText")
            self.extractedText = limited
            MemoryManager.shared.cacheTemporaryText(key: "pageText", value: limited)
            self.extractLinks { success in
                completion?(success)
            }
        }
    }

    // 扫描页面内链接（文字 + href），供模型判断下一步浏览目标。
    private func extractLinks(completion: ((Bool) -> Void)? = nil) {
        guard let webView = webView else {
            completion?(false)
            return
        }
        let script = """
        (function() {
            var nodes = Array.prototype.slice.call(document.querySelectorAll('a[href]'));
            return nodes.map(function(node) {
                return { title: (node.innerText || '').trim(), href: node.href };
            });
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, error in
            guard let self = self, error == nil, let array = result as? [[String: String]] else {
                completion?(false)
                return
            }
            var links: [PageLink] = []
            var seenHrefs = Set<String>()
            for item in array {
                guard let href = item["href"] else { continue }
                if seenHrefs.contains(href) { continue }
                seenHrefs.insert(href)
                let title = item["title"] ?? ""
                links.append(PageLink(title: title, href: href))
            }
            self.extractedLinks = links
            completion?(true)
        }
    }

    // 注入已启用脚本；翻译 WKUserScript 必须保留，不能被自定义脚本清除或重复注册。
    private func applyEnabledScripts() {
        let enabled = scripts.filter { $0.isEnabled }
        guard let webView = webView else { return }
        webView.configuration.userContentController.removeAllUserScripts()
        webView.configuration.userContentController.addUserScript(TranslationUserScript.makeUserScript())
        for script in enabled {
            let userScript = WKUserScript(source: script.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            webView.configuration.userContentController.addUserScript(userScript)
        }
    }

    func toggleScript(id: UUID) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[index].isEnabled.toggle()
    }

    // 全部脚本数量；供浏览器脚本状态角标展示。
    var totalScriptCount: Int {
        return scripts.count
    }

    // 已启用脚本数量；供浏览器脚本状态角标展示。
    var enabledScriptCount: Int {
        var count = 0
        for script in scripts {
            if script.isEnabled {
                count += 1
            }
        }
        return count
    }

    // 当前页面已提取正文的字符数；供浏览器上下文占用估算。
    var extractedTextCharacterCount: Int {
        return extractedText.count
    }

    // 当前页面已提取链接数量；供浏览器链接清单状态展示。
    var extractedLinkCount: Int {
        return extractedLinks.count
    }

    // 页面标题字符数；供浏览器上下文占用估算。
    var pageTitleCharacterCount: Int {
        return pageTitle.count
    }

    // 当前地址字符数；无地址返回 0；供浏览器上下文占用估算。
    var currentURLCharacterCount: Int {
        return currentURL?.absoluteString.count ?? 0
    }

    // 最近动作摘要字符数；供浏览器动作结果上下文占用估算。
    var lastActionSummaryCharacterCount: Int {
        return lastActionSummary.count
    }

    // 结构化浏览器动作记录数量；供浏览器自动化状态与上下文占用估算。
    var actionRecordCount: Int {
        return actionRecords.count
    }

    // 有效浏览器动作记录数量；目标链接或选择器缺失时不计为有效记录。
    var validActionRecordCount: Int {
        var count = 0
        for record in actionRecords {
            if record.isValid {
                count += 1
            }
        }
        return count
    }

    // 无效浏览器动作记录数量；供模型判断上一轮浏览器指令是否缺少必要参数。
    var invalidActionRecordCount: Int {
        return actionRecords.count - validActionRecordCount
    }

    // 全部动作记录目标链接总字符数；供浏览器上下文占用估算。
    var totalRecordURLCharacterCount: Int {
        var total = 0
        for record in actionRecords {
            total += record.urlCharacterCount
        }
        return total
    }

    // 全部动作记录选择器总字符数；供浏览器上下文占用估算。
    var totalRecordTargetCharacterCount: Int {
        var total = 0
        for record in actionRecords {
            total += record.extractTargetCharacterCount
        }
        return total
    }

    // 全部动作记录摘要总字符数；供浏览器上下文占用估算。
    var totalRecordSummaryCharacterCount: Int {
        var total = 0
        for record in actionRecords {
            total += record.summaryCharacterCount
        }
        return total
    }

    // 已提取链接标题总字符数；供浏览器链接清单上下文占用估算。
    var totalLinkTitleCharacterCount: Int {
        var total = 0
        for link in extractedLinks {
            total += link.titleCharacterCount
        }
        return total
    }

    // 已提取链接地址总字符数；供浏览器链接清单上下文占用估算。
    var totalLinkHrefCharacterCount: Int {
        var total = 0
        for link in extractedLinks {
            total += link.hrefCharacterCount
        }
        return total
    }

    // 翻译开关：开启后不仅翻译当前页，链接跳转到新页面也会在加载完成后自动继续翻译；关闭时恢复原文。
    func toggleTranslation() {
        if translationEnabled {
            translationEnabled = false
            translationController.setEnabled(false, targetLang: translationTargetLang)
        } else {
            translationEnabled = true
            translationController.setEnabled(true, targetLang: translationTargetLang)
        }
    }

    // 导航完成后由控制器调用；开关仍开启时，对新 DOM 重新收集文本并翻译。
    func translateCurrentPage() {
        guard translationEnabled else { return }
        translationController.scanCurrentPage()
    }

    private func evaluateClick(selector: String, completion: @escaping (Bool) -> Void) {
        guard let webView = webView else {
            completion(false)
            return
        }
        let selectorLiteral = javaScriptString(selector)
        let script = """
        (function() {
            var element = document.querySelector(\(selectorLiteral));
            if (element) {
                element.click();
                return true;
            }
            return false;
        })();
        """
        webView.evaluateJavaScript(script) { result, _ in
            completion(result as? Bool ?? false)
        }
    }

    private func evaluateSubmit(selector: String, completion: @escaping (Bool) -> Void) {
        guard let webView = webView else {
            completion(false)
            return
        }
        let selectorLiteral = javaScriptString(selector)
        let script = """
        (function() {
            var element = document.querySelector(\(selectorLiteral));
            if (!element) { return false; }
            var form = (element.tagName || '').toLowerCase() === 'form' ? element : element.closest('form');
            if (!form) { return false; }
            if (typeof form.requestSubmit === 'function') {
                form.requestSubmit();
            } else {
                form.submit();
            }
            return true;
        })();
        """
        webView.evaluateJavaScript(script) { result, error in
            completion(error == nil && (result as? Bool ?? false))
        }
    }

    // 填写输入框：设置 value 后派发 input/change 事件，确保页面框架能感知到内容变化。
    private func evaluateFill(selector: String, text: String, completion: @escaping (Bool) -> Void) {
        guard let webView = webView else {
            completion(false)
            return
        }
        let selectorLiteral = javaScriptString(selector)
        let textLiteral = javaScriptString(text)
        let script = """
        (function() {
            var element = document.querySelector(\(selectorLiteral));
            if (!element) { return false; }
            var tag = (element.tagName || '').toLowerCase();
            var writable = tag === 'input' || tag === 'textarea' || element.isContentEditable;
            if (!writable) { return false; }
            var proto = tag === 'textarea' ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype;
            var descriptor = Object.getOwnPropertyDescriptor(proto, 'value');
            if (descriptor && descriptor.set) {
                descriptor.set.call(element, \(textLiteral));
            } else {
                element.value = \(textLiteral);
            }
            element.dispatchEvent(new Event('input', { bubbles: true }));
            element.dispatchEvent(new Event('change', { bubbles: true }));
            return true;
        })();
        """
        webView.evaluateJavaScript(script) { result, _ in
            completion(result as? Bool ?? false)
        }
    }

    // 滚动页面：带选择器时滚动到对应元素，否则按方向滚动窗口；方向缺省向下 400 像素。
    private func evaluateScroll(selector: String?, direction: String?, completion: ((Bool) -> Void)? = nil) {
        guard let webView = webView else {
            completion?(false)
            return
        }
        let selectorLiteral: String
        if let selector = selector, !selector.isEmpty {
            selectorLiteral = javaScriptString(selector)
        } else {
            selectorLiteral = "null"
        }
        let dir = (direction ?? "down").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let scrollCall: String
        switch dir {
        case "top":
            scrollCall = "window.scrollTo(0, 0);"
        case "bottom":
            scrollCall = "window.scrollTo(0, document.body.scrollHeight);"
        case "up":
            scrollCall = "window.scrollBy(0, -400);"
        default:
            if let amount = Int(dir) {
                scrollCall = "window.scrollBy(0, \(amount));"
            } else {
                scrollCall = "window.scrollBy(0, 400);"
            }
        }
        let script = """
        (function() {
            var sel = \(selectorLiteral);
            if (sel) {
                var element = document.querySelector(sel);
                if (element) {
                    element.scrollIntoView({ behavior: 'auto', block: 'center' });
                    return true;
                }
            }
            \(scrollCall)
            return true;
        })();
        """
        webView.evaluateJavaScript(script) { result, error in
            completion?(error == nil && (result as? Bool ?? false))
        }
    }

    // 等待动作参数解析：空参数按 0 秒处理；非法数字标记动作无效，避免模型下发不可识别的等待时长。
    private func waitSeconds(_ raw: String?) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return 0
        }
        guard let value = Double(raw), value >= 0 else {
            return nil
        }
        return value
    }

    // 元素操作完成后回写最新匹配记录：未找到元素时标记无效并说明操作未生效。
    private func updateRecord(for action: BrowserAction, success: Bool) {
        guard let index = actionRecords.lastIndex(where: { record in
            return record.actionType == action.type.rawValue && record.extractTarget == action.extractTarget
        }) else {
            return
        }
        actionRecords[index].isValid = success
        if success {
            actionRecords[index].summary = actionSummary(action)
        } else {
            actionRecords[index].summary = "页面未找到匹配元素，操作未生效"
        }
    }

    // 把选择器转成 JS 字符串字面量；先转义反斜杠，再处理引号和换行，避免选择器破坏页面脚本。
    private func javaScriptString(_ value: String) -> String {
        var escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
        escaped = escaped.replacingOccurrences(of: "'", with: "\\'")
        escaped = escaped.replacingOccurrences(of: "\"", with: "\\\"")
        escaped = escaped.replacingOccurrences(of: "\n", with: "\\n")
        return "'\(escaped)'"
    }
}

// 浏览器独立主题：跟随系统、浅色、深色。
enum BrowserTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String {
        return rawValue
    }

    init(appTheme: AppTheme) {
        switch appTheme {
        case .system:
            self = .system
        case .light:
            self = .light
        case .dark:
            self = .dark
        }
    }

    static let lightCss = """
    html, body { background-color: #f7f7f9 !important; color: #111827 !important; }
    a { color: #0066cc !important; }
    input, textarea, select { background-color: #ffffff !important; color: #111827 !important; }
    """

    static let darkCss = """
    html, body { background-color: #1c1c1e !important; color: #f2f2f7 !important; }
    a { color: #7db4ff !important; }
    input, textarea, select { background-color: #2c2c2e !important; color: #f2f2f7 !important; }
    """
}

// 浏览历史与书签条目：标题、地址和保存时间。
struct BrowserRecord: Identifiable, Codable {
    let id: UUID
    var title: String
    var urlString: String
    var createdAt: Date
}

// 页面链接条目：标题与目标地址。
struct PageLink: Identifiable {
    let id = UUID()
    var title: String
    var href: String

    // 链接标题字符数；供链接清单占用与上下文估算。
    var titleCharacterCount: Int {
        return title.count
    }

    // 链接地址字符数；供链接清单占用与上下文估算。
    var hrefCharacterCount: Int {
        return href.count
    }
}

// 浏览器动作执行记录：保存动作类型、目标参数、有效性和摘要，供下一轮模型结构化回喂。
struct BrowserActionRecord: Identifiable {
    let id: UUID
    var actionType: String
    var url: String?
    var extractTarget: String?
    var summary: String
    var recordedAt: Date
    var isValid: Bool

    init(
        id: UUID = UUID(),
        actionType: String,
        url: String?,
        extractTarget: String?,
        summary: String,
        recordedAt: Date,
        isValid: Bool
    ) {
        self.id = id
        self.actionType = actionType
        self.url = url
        self.extractTarget = extractTarget
        self.summary = summary
        self.recordedAt = recordedAt
        self.isValid = isValid
    }

    // 动作记录链接字符数；无链接返回 0。
    var urlCharacterCount: Int {
        return url?.count ?? 0
    }

    // 动作记录选择器字符数；无选择器返回 0。
    var extractTargetCharacterCount: Int {
        return extractTarget?.count ?? 0
    }

    // 动作记录摘要字符数；供浏览器上下文占用估算。
    var summaryCharacterCount: Int {
        return summary.count
    }
}
