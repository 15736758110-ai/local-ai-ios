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
    @Published var isTranslated: Bool = false
    @Published var isTranslating: Bool = false
    @Published var history: [BrowserRecord] = []
    @Published var bookmarks: [BrowserRecord] = []
    @Published var browserTheme: BrowserTheme = .system
    @Published var pageProgress: Double = 0
    @Published var pageError: String?

    private let historyStore = JsonStore<BrowserRecord>(fileName: "browser_history")
    private let bookmarkStore = JsonStore<BrowserRecord>(fileName: "browser_bookmarks")

    var downloadManager: DownloadManager?
    var onPresentBrowser: (() -> Void)?
    var lastActionSummary: String = ""
    private var webView: WKWebView?
    private var progressObserver: NSKeyValueObservation?
    private var translationMap: [String: String] = [:]
    private var translationRequestID = 0
    private var appliedThemeDark: Bool?
    private let translationSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    static let sharedProcessPool = WKProcessPool()

    init() {
        history = historyStore.load()
        bookmarks = bookmarkStore.load()
        Self.configureSharedNetworkCache()
    }

    // WebKit 自身负责网页缓存；这里同时放大共享 URLCache，复用可缓存的网络资源与 DNS/连接预热结果。
    private static func configureSharedNetworkCache() {
        URLCache.shared = URLCache(
            memoryCapacity: 8 * 1024 * 1024,
            diskCapacity: 32 * 1024 * 1024,
            directory: nil
        )
    }

    func attach(webView: WKWebView) {
        self.webView = webView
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
        let directory = AppDirectories.downloads.lastPathComponent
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

    // 新页面加载完成后复位单页译文；翻译开关状态保留，便于链接跳转后的新页面继续自动翻译。
    func resetTranslationOnNavigation() {
        translationRequestID += 1
        translationMap.removeAll()
        isTranslated = false
        isTranslating = false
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
        translationRequestID += 1
        translationMap.removeAll()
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
        case .extractContent, .finish:
            return true
        }
    }

    private func actionRecordSummary(_ action: BrowserAction, isValid: Bool) -> String {
        if !isValid {
            switch action.type {
            case .open, .navigate, .downloadFile:
                return "动作缺少目标链接，未生成有效浏览器记录"
            case .clickLink, .submitForm:
                return "动作缺少页面选择器，未生成有效浏览器记录"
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
        case .downloadFile:
            guard let url = action.url else { return "已加入下载任务" }
            return "已加入下载：\(url)"
        case .finish:
            return "浏览器流程结束"
        }
    }

    // 提取页面文字内容，送入模型上下文；长文本分段提取，用完释放。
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
            var seenHrefs = Set<String>()
            for item in array {
                guard let href = item["href"] else { continue }
                if seenHrefs.contains(href) { continue }
                seenHrefs.insert(href)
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
        webView.configuration.userContentController.removeAllUserScripts()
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
        guard let webView = webView, !isTranslating else { return }

        if translationEnabled {
            translationEnabled = false
            isTranslated = false
            let restoreScript = """
            (function() {
                var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
                while (walker.nextNode()) {
                    var node = walker.currentNode;
                    if (node.__originalText != null) {
                        node.textContent = node.__originalText;
                    }
                }

                var attrNames = ['placeholder', 'title', 'aria-label'];
                var elements = Array.prototype.slice.call(document.body.querySelectorAll('[' + attrNames.join('],[') + ']'));
                elements.forEach(function(element) {
                    attrNames.forEach(function(name) {
                        var originalKey = 'original' + name.charAt(0).toUpperCase() + name.slice(1);
                        if (element.dataset[originalKey] != null) {
                            element.setAttribute(name, element.dataset[originalKey]);
                            delete element.dataset[originalKey];
                        }
                    });
                });
            })();
            """
            webView.evaluateJavaScript(restoreScript, completionHandler: nil)
            return
        }

        translationEnabled = true
        startTranslation()
    }

    // 导航完成后由控制器调用；开关仍开启时，对新 DOM 重新收集文本并翻译。
    func translateCurrentPage() {
        guard translationEnabled else { return }
        startTranslation()
    }

    private func startTranslation() {
        guard let webView = webView else { return }
        translationRequestID += 1
        let requestID = translationRequestID

        isTranslating = true
        let collectScript = """
        (function() {
            var items = [];
            function addItem(kind, value) {
                var text = (value || '').trim();
                var key = kind + ':' + text;
                if (text && items.indexOf(key) === -1) {
                    items.push(key);
                }
            }

            var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
            while (walker.nextNode()) {
                var node = walker.currentNode;
                if (node.__originalText == null) {
                    node.__originalText = node.textContent || '';
                }
                addItem('text', node.__originalText);
            }

            var attrNames = ['placeholder', 'title', 'aria-label'];
            var elements = Array.prototype.slice.call(document.body.querySelectorAll('[' + attrNames.join('],[') + ']'));
            elements.forEach(function(element) {
                attrNames.forEach(function(name) {
                    addItem(name, element.getAttribute(name));
                });
            });
            return items;
        })();
        """
        webView.evaluateJavaScript(collectScript) { [weak self] result, _ in
            guard let self = self, requestID == self.translationRequestID, let texts = result as? [String] else {
                self?.isTranslating = false
                return
            }
            self.translateOriginalTexts(texts, requestID: requestID)
        }
    }

    private func translateOriginalTexts(_ texts: [String], requestID: Int) {
        let uniqueTexts = Array(Set(texts)).filter { !$0.isEmpty }
        let targets = Array(uniqueTexts.prefix(80))
        guard !targets.isEmpty else {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, requestID == self.translationRequestID else { return }
                self.isTranslated = false
                self.isTranslating = false
            }
            return
        }
        let group = DispatchGroup()
        let resultQueue = DispatchQueue(label: "local-ai-translation-results")
        var results: [String: String] = [:]

        for original in targets {
            group.enter()
            guard let request = translationRequest(for: original) else {
                group.leave()
                continue
            }
            translationSession.dataTask(with: request) { [weak self] data, _, error in
                defer { group.leave() }
                guard error == nil, let data = data, let translated = self?.parseTranslationResponse(data: data) else { return }
                resultQueue.sync {
                    results[original] = translated
                }
            }.resume()
        }

        group.notify(queue: DispatchQueue.main) { [weak self] in
            guard let self = self, requestID == self.translationRequestID else { return }
            self.isTranslating = false
            if results.isEmpty {
                self.isTranslated = false
                return
            }
            self.applyTranslationMap(results)
            self.isTranslated = true
        }
    }

    private func translationRequest(for text: String) -> URLRequest? {
        guard var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: "zh-CN"),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func parseTranslationResponse(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []),
              let outer = json as? [Any],
              let segments = outer.first as? [Any] else {
            return nil
        }
        let translated = segments.compactMap { segment -> String? in
            guard let item = segment as? [Any], let text = item.first as? String else { return nil }
            return text
        }.joined()
        return translated.isEmpty ? nil : translated
    }

    private func applyTranslationMap(_ map: [String: String]) {
        translationMap.merge(map) { _, new in new }
        guard let webView = webView, !translationMap.isEmpty else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: translationMap, options: []),
              let json = String(data: data, encoding: .utf8) else { return }
        let script = """
        (function(translations) {
            var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
            while (walker.nextNode()) {
                var node = walker.currentNode;
                var original = (node.__originalText || '').trim();
                if (original && translations['text:' + original]) {
                    node.textContent = translations['text:' + original];
                }
            }

            var attrNames = ['placeholder', 'title', 'aria-label'];
            var elements = Array.prototype.slice.call(document.body.querySelectorAll('[' + attrNames.join('],[') + ']'));
            elements.forEach(function(element) {
                attrNames.forEach(function(name) {
                    var original = (element.getAttribute(name) || '').trim();
                    if (!original) { return; }
                    var originalKey = 'original' + name.charAt(0).toUpperCase() + name.slice(1);
                    if (element.dataset[originalKey] == null) {
                        element.dataset[originalKey] = element.getAttribute(name);
                    }
                    var key = name + ':' + original;
                    if (translations[key]) {
                        element.setAttribute(name, translations[key]);
                    }
                });
            });
        })(\(json))
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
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
            if (element) {
                element.submit();
                return true;
            }
            return false;
        })();
        """
        webView.evaluateJavaScript(script) { result, _ in
            completion(result as? Bool ?? false)
        }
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
