import SwiftUI
import WebKit
import UniformTypeIdentifiers

// 浏览器页：内置 WebView；地址栏导航、前进后退、刷新、翻译开关、脚本启停、链接提取。
struct BrowserView: UIViewRepresentable {
    @EnvironmentObject var controller: BrowserController

    private static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    @Binding var isChromeCollapsed: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller) { collapsed in
            DispatchQueue.main.async {
                isChromeCollapsed = collapsed
            }
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.processPool = BrowserController.sharedProcessPool
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptEnabled = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.suppressesIncrementalRendering = false
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.userContentController.addUserScript(TranslationUserScript.makeUserScript())
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = Self.mobileUserAgent
        webView.navigationDelegate = context.coordinator
        webView.scrollView.delegate = context.coordinator
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.underPageBackgroundColor = .clear
        webView.isOpaque = false
        controller.attach(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.customUserAgent = Self.mobileUserAgent
        uiView.backgroundColor = .clear
        uiView.scrollView.backgroundColor = .clear
        uiView.scrollView.contentInsetAdjustmentBehavior = .never
        uiView.underPageBackgroundColor = .clear
        uiView.isOpaque = false
        controller.applyBrowserTheme()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, UIScrollViewDelegate {
        weak var controller: BrowserController?
        private let onChromeVisibilityChange: (Bool) -> Void
        private var lastScrollOffset: CGFloat = 0
        private var chromeIsCollapsed = false
        private var navigationStartedAt: Date?
        private var responseReceivedAt: Date?
        private var pageCommittedAt: Date?
        private var redirectCount = 0
        private var responseStatusCode: Int?

        init(controller: BrowserController, onChromeVisibilityChange: @escaping (Bool) -> Void) {
            self.controller = controller
            self.onChromeVisibilityChange = onChromeVisibilityChange
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
            let delta = offset - lastScrollOffset
            lastScrollOffset = offset

            let shouldCollapse: Bool
            if offset < 24 {
                shouldCollapse = false
            } else if delta > 8 {
                shouldCollapse = true
            } else if delta < -8 {
                shouldCollapse = false
            } else {
                return
            }

            guard shouldCollapse != chromeIsCollapsed else { return }
            chromeIsCollapsed = shouldCollapse
            onChromeVisibilityChange(shouldCollapse)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            controller?.currentURL = webView.url
            controller?.pageProgress = 0
            controller?.pageError = nil
            navigationStartedAt = Date()
            responseReceivedAt = nil
            pageCommittedAt = nil
            redirectCount = 0
            responseStatusCode = nil
            controller?.pageLoadDiagnostics = "正在记录网页加载耗时…"
        }

        func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
            redirectCount += 1
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            responseReceivedAt = Date()
            responseStatusCode = (navigationResponse.response as? HTTPURLResponse)?.statusCode
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            pageCommittedAt = Date()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller?.currentURL = webView.url
            controller?.pageTitle = webView.title ?? ""
            controller?.refreshNavigationFlags()
            controller?.recordHistory()
            controller?.pageProgress = 1
            controller?.pageError = nil
            controller?.pageLoadDiagnostics = makeLoadDiagnostics()
            controller?.applyBrowserTheme()
            controller?.onPageFinished()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavigationFailure(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavigationFailure(error)
        }

        private func handleNavigationFailure(_ error: Error) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            controller?.pageError = error.localizedDescription
            controller?.onPageFailed(error.localizedDescription)
            let elapsed = navigationStartedAt.map { Date().timeIntervalSince($0) }
            let duration = elapsed.map { String(format: "%.2f", $0) + " 秒" } ?? "未知"
            controller?.pageLoadDiagnostics = "加载失败｜耗时 \(duration)｜错误：\(error.localizedDescription)"
        }

        private func makeLoadDiagnostics() -> String {
            let total = navigationStartedAt.map { Date().timeIntervalSince($0) }
            let response = navigationStartedAt.flatMap { start in responseReceivedAt.map { $0.timeIntervalSince(start) } }
            let commit = navigationStartedAt.flatMap { start in pageCommittedAt.map { $0.timeIntervalSince(start) } }
            func seconds(_ value: TimeInterval?) -> String {
                guard let value = value else { return "未记录" }
                return String(format: "%.2f 秒", value)
            }
            let status = responseStatusCode.map { "HTTP \($0)" } ?? "HTTP 状态未知"
            return "响应 \(seconds(response))｜页面提交 \(seconds(commit))｜总耗时 \(seconds(total))｜重定向 \(redirectCount) 次｜\(status)"
        }

        // 识别常见文件下载链接后转交下载器，不再在 WebView 内直接打开。
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let ext = url.pathExtension.lowercased()
            let downloadable = ["zip", "ipa", "mlmodel", "mlmodelc", "js", "user.js", "swift", "json", "plist", "txt", "h", "m", "c", "cpp", "py", "ts", "csv", "md", "markdown", "yaml", "yml", "log", "xml"]
            if downloadable.contains(ext) {
                controller?.enqueueDownload(urlString: url.absoluteString, fileName: url.lastPathComponent)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

struct BrowserContainerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var controller: BrowserController
    @EnvironmentObject var scriptManager: ScriptManager
    @EnvironmentObject var settings: SettingsStore
    @State private var address: String = ""
    @State private var isBrowserChromeCollapsed: Bool = false
    @State private var showHistory: Bool = false
    @State private var showBookmarks: Bool = false
    @State private var showBrowserScripts: Bool = false
    @State private var showScriptImporter: Bool = false
    @State private var showBrowserSettings: Bool = false

    // 浏览器工具栏与底部 Dock 的合计预留高度；WKWebView 不跟随 SwiftUI safeAreaInset，必须在框架层腾出空间。
    private let bottomDockReserve: CGFloat = 124

    // 地址栏文字字符数；供浏览器地址输入占用估算。
    private var addressCharacterCount: Int {
        return address.count
    }

    // 当前浏览器脚本数量；供脚本状态展示。
    private var scriptCount: Int {
        return scriptManager.scripts.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppPalette.pageGradient(for: colorScheme)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    if !isBrowserChromeCollapsed {
                        topAddressBar
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if controller.agentStatus != "待命" || !controller.actionRecords.isEmpty {
                        agentExecutionPanel
                    }

                    ZStack {
                        BrowserView(isChromeCollapsed: $isBrowserChromeCollapsed)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.bottom, bottomDockReserve)
                            .opacity(controller.showBrowserPage ? 1 : 0)
                            .allowsHitTesting(controller.showBrowserPage)

                        if !controller.showBrowserPage {
                            extractedPagePanel
                        } else if controller.currentURL == nil {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                browserSearchCard
                                browserCategoryRow
                                    .padding(.top, 28)
                                Spacer(minLength: 0)
                            }
                        } else {
                            VStack(spacing: 0) {
                                ProgressView(value: controller.pageProgress)
                                    .progressViewStyle(.linear)
                                    .frame(height: 2)
                                    .padding(.horizontal, 12)
                                    .opacity(controller.pageProgress >= 1 ? 0 : 1)

                                if let pageError = controller.pageError {
                                    Text(pageError)
                                        .font(.footnote)
                                        .foregroundColor(.red)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                }
                                if !controller.pageLoadDiagnostics.isEmpty {
                                    Text(controller.pageLoadDiagnostics)
                                        .font(.system(size: 10))
                                        .foregroundColor(AppPalette.secondaryText)
                                        .lineLimit(2)
                                        .padding(.horizontal, 12)
                                        .padding(.top, 4)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
            .animation(.easeInOut(duration: 0.22), value: isBrowserChromeCollapsed)
            .navigationTitle(controller.pageTitle.isEmpty ? LocalizedKey.tabBrowser.text : controller.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                controller.scripts = scriptManager.scripts
                if let url = controller.currentURL {
                    address = url.absoluteString
                }
            }
            .onChange(of: controller.currentURL) { url in
                if let url = url {
                    address = url.absoluteString
                }
            }
            .onChange(of: scriptManager.scripts.count) { _ in
                controller.scripts = scriptManager.scripts
            }
            .sheet(isPresented: $showHistory) {
                BrowserRecordListView(
                    controller: controller,
                    records: controller.history,
                    titleKey: .browserHistory,
                    emptyKey: .emptyHistory,
                    isHistory: true
                )
            }
            .sheet(isPresented: $showBookmarks) {
                BrowserRecordListView(
                    controller: controller,
                    records: controller.bookmarks,
                    titleKey: .browserBookmarks,
                    emptyKey: .emptyBookmarks,
                    isHistory: false
                )
            }
            .sheet(isPresented: $showBrowserScripts) {
                BrowserScriptsSheet(scriptManager: scriptManager, showImporter: $showScriptImporter)
            }
            .fileImporter(
                isPresented: $showScriptImporter,
                allowedContentTypes: [.data, .plainText, .json, .sourceCode],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        scriptManager.importScript(fileURL: url)
                    }
                case .failure(let failure):
                    scriptManager.importError = failure.localizedDescription
                }
            }
            .sheet(isPresented: $showBrowserSettings) {
                BrowserSettingsSheet(
                    controller: controller,
                    scriptManager: scriptManager,
                    settings: settings,
                    showHistory: $showHistory,
                    showScripts: $showBrowserScripts
                ) {
                    showBrowserSettings = false
                }
            }
        }
    }

    // Safari 风格统一浏览器栏：前进/后退、地址输入、刷新与更多功能集中在同一行。
    // 页面向下滚动时自动收起，向上滚动或回到顶部时重新显示。
    private var topAddressBar: some View {
        HStack(spacing: 8) {
            Button {
                controller.goBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
            }
            .disabled(!controller.canGoBack)
            .accessibilityLabel("后退")

            Button {
                controller.goForward()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
            }
            .disabled(!controller.canGoForward)
            .accessibilityLabel("前进")

            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.caption)
                    .foregroundColor(AppPalette.secondaryText)
                TextField(LocalizedKey.addressBar.text, text: $address)
                    .textFieldStyle(.plain)
                    .autocapitalization(.none)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .onSubmit {
                        controller.navigate(to: address)
                    }
                Button {
                    if controller.pageProgress < 1 {
                        controller.stopLoading()
                    } else {
                        controller.reload()
                    }
                } label: {
                    Image(systemName: controller.pageProgress < 1 ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                }
                .accessibilityLabel(controller.pageProgress < 1 ? "停止加载" : "刷新")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(AppPalette.secondaryBackground.opacity(0.78))
            .clipShape(Capsule())

            Menu {
                Button {
                    showHistory = true
                } label: {
                    Label(LocalizedKey.browserHistory.text, systemImage: "clock")
                }
                Button {
                    showBookmarks = true
                } label: {
                    Label(LocalizedKey.browserBookmarks.text, systemImage: "bookmark")
                }
                Button {
                    showBrowserScripts = true
                } label: {
                    Label(LocalizedKey.browserScripts.text, systemImage: "curlybraces")
                }
                Button {
                    showBrowserSettings = true
                } label: {
                    Label(LocalizedKey.browserSettings.text, systemImage: "gear")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppPalette.primaryText)
                    .frame(width: 28, height: 36)
            }
        }
        .foregroundColor(AppPalette.primaryText)
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private var agentExecutionPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("智能浏览器 Agent", systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(controller.agentStatus)
                    .font(.caption)
                    .foregroundColor(controller.pendingAgentConfirmation ? AppPalette.danger : AppPalette.secondaryText)
                if controller.agentStatus.hasPrefix("正在执行") || controller.pendingAgentConfirmation {
                    Button("停止") {
                        if let stop = controller.onStopAgent { stop() } else { controller.cancelAgentActions() }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppPalette.danger)
                }
            }
            if controller.agentTotalSteps > 0 {
                ProgressView(value: Double(controller.agentCurrentStep), total: Double(controller.agentTotalSteps))
                Text("步骤 \(controller.agentCurrentStep) / \(controller.agentTotalSteps)")
                    .font(.caption2)
                    .foregroundColor(AppPalette.secondaryText)
            }
            if controller.pendingAgentConfirmation {
                Text("当前网页请求提交表单。请先检查网页内容，确认后才会真正提交。")
                    .font(.caption)
                    .foregroundColor(AppPalette.primaryText)
                HStack {
                    Button("取消操作", role: .cancel) {
                        if let stop = controller.onStopAgent { stop() }
                        else {
                            controller.resolveAgentConfirmation(approved: false)
                            controller.cancelAgentActions()
                        }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("确认执行") {
                        controller.resolveAgentConfirmation(approved: true)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            if !controller.actionRecords.isEmpty {
                ForEach(controller.actionRecords.suffix(3)) { record in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: record.isValid ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .foregroundColor(record.isValid ? AppPalette.accent : AppPalette.danger)
                        Text(record.summary)
                            .font(.caption)
                            .foregroundColor(AppPalette.primaryText)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(AppPalette.secondaryBackground.opacity(0.82))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 10)
        .padding(.top, 6)
    }

    private var extractedPagePanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(controller.extractedText.isEmpty ? LocalizedKey.repositoryChangesEmpty.text : controller.extractedText)
                    .font(.body)
                    .foregroundColor(AppPalette.primaryText)
                if !controller.extractedLinks.isEmpty {
                    Text("页面链接")
                        .font(.headline)
                        .foregroundColor(AppPalette.primaryText)
                    ForEach(controller.extractedLinks) { link in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(link.title.isEmpty ? link.href : link.title)
                                .font(.subheadline)
                                .foregroundColor(AppPalette.primaryText)
                            Text(link.href)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(AppPalette.secondaryBackground.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(16)
    }

    private var browserSearchCard: some View {
        HStack(spacing: 10) {
            TextField("搜索任何内容", text: $address)
                .textFieldStyle(.plain)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onSubmit {
                    controller.navigate(to: address)
                }
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(AppPalette.secondaryText)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 28)
    }

    private var browserCategoryRow: some View {
        HStack(spacing: 10) {
            ForEach(BrowserCategory.samples) { category in
                Button {
                    controller.navigate(to: category.urlString)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: category.icon)
                            .font(.system(size: 20, weight: .semibold))
                        Text(category.title)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(AppPalette.secondaryBackground.opacity(0.72))
                    .foregroundColor(AppPalette.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 24)
    }
}

private struct BrowserCategory: Identifiable {
    let id: UUID
    let icon: String
    let title: String
    let urlString: String

    init(id: UUID = UUID(), icon: String, title: String, urlString: String) {
        self.id = id
        self.icon = icon
        self.title = title
        self.urlString = urlString
    }

    static let samples: [BrowserCategory] = [
        BrowserCategory(icon: "square.grid.2x2", title: "搜索", urlString: "https://www.bing.com"),
        BrowserCategory(icon: "flame.fill", title: "热点", urlString: "https://news.baidu.com"),
        BrowserCategory(icon: "film", title: "视频", urlString: "https://www.bilibili.com"),
        BrowserCategory(icon: "photo", title: "图片", urlString: "https://image.baidu.com"),
        BrowserCategory(icon: "wrench.and.screwdriver", title: "工具", urlString: "https://www.bing.com")
    ]
}

// 浏览历史与书签清单：点击重新打开，可滑动删除。
struct BrowserRecordListView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: BrowserController
    let records: [BrowserRecord]
    let titleKey: LocalizedKey
    let emptyKey: LocalizedKey
    let isHistory: Bool

    var body: some View {
        NavigationStack {
            List {
                if records.isEmpty {
                    Text(emptyKey.text)
                        .font(.subheadline)
                        .foregroundColor(AppPalette.secondaryText)
                } else {
                    ForEach(records) { record in
                        Button {
                            controller.openRecord(record)
                        } label: {
                            AppRowView(
                                icon: isHistory ? "clock" : "bookmark",
                                title: record.title,
                                subtitle: record.urlString,
                                showsChevron: true
                            ) {}
                        }
                        .listRowBackground(AppPalette.groupedCard)
                        .swipeActions {
                            Button(LocalizedKey.delete.text, role: .destructive) {
                                if isHistory {
                                    controller.removeHistory(id: record.id)
                                } else {
                                    controller.removeBookmark(id: record.id)
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(titleKey.text)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedKey.cancel.text) {
                        dismiss()
                    }
                }
            }
        }
    }
}

// 浏览器脚本清单：复用现有脚本管理器的启停、删除和导入入口。
struct BrowserScriptsSheet: View {
    @ObservedObject var scriptManager: ScriptManager
    @Binding var showImporter: Bool

    var body: some View {
        NavigationStack {
            List {
                if scriptManager.scripts.isEmpty {
                    Text(LocalizedKey.emptyScripts.text)
                        .font(.subheadline)
                        .foregroundColor(AppPalette.secondaryText)
                } else {
                    ForEach(scriptManager.scripts) { script in
                        AppRowView(
                            icon: "curlybraces",
                            title: script.name,
                            subtitle: script.sourcePath,
                            showsChevron: false
                        ) {
                            Toggle("", isOn: Binding(
                                get: { script.isEnabled },
                                set: { _ in scriptManager.toggleScript(id: script.id) }
                            ))
                            Button(LocalizedKey.delete.text, role: .destructive) {
                                scriptManager.removeScript(id: script.id)
                            }
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                }

                Button(LocalizedKey.importScript.text) {
                    scriptManager.importError = nil
                    showImporter = true
                }
                if let importError = scriptManager.importError, !importError.isEmpty {
                    Text(importError)
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(LocalizedKey.browserScripts.text)
        }
    }
}

// 浏览器设置：收纳书签、历史、主题、脚本入口，并跳转 App 设置中的下载镜像配置。
struct BrowserSettingsSheet: View {
    @ObservedObject var controller: BrowserController
    @ObservedObject var scriptManager: ScriptManager
    @ObservedObject var settings: SettingsStore
    @Binding var showHistory: Bool
    @Binding var showScripts: Bool
    let openAppSettings: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var themeIcon: String {
        switch controller.browserTheme {
        case .system:
            return "circle.lefthalf.fill"
        case .light:
            return "sun.max"
        case .dark:
            return "moon.fill"
        }
    }

    private var themeName: String {
        switch controller.browserTheme {
        case .system:
            return LocalizedKey.appearanceSystem.text
        case .light:
            return LocalizedKey.appearanceLight.text
        case .dark:
            return LocalizedKey.appearanceDark.text
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        controller.toggleBookmark()
                    } label: {
                        AppRowView(
                            icon: controller.isBookmarked ? "bookmark.fill" : "bookmark",
                            title: LocalizedKey.browserBookmarks.text,
                            subtitle: "\(controller.bookmarks.count)",
                            showsChevron: true
                        ) {}
                    }
                    Button {
                        showHistory = true
                        dismiss()
                    } label: {
                        AppRowView(
                            icon: "clock",
                            title: LocalizedKey.browserHistory.text,
                            subtitle: "\(controller.history.count)",
                            showsChevron: true
                        ) {}
                    }
                    Button {
                        showScripts = true
                        dismiss()
                    } label: {
                        AppRowView(
                            icon: "curlybraces",
                            title: LocalizedKey.browserScripts.text,
                            subtitle: "\(scriptManager.scripts.count)",
                            showsChevron: true
                        ) {}
                    }
                    Button {
                        controller.cycleBrowserTheme()
                    } label: {
                        AppRowView(
                            icon: themeIcon,
                            title: LocalizedKey.appearance.text,
                            subtitle: themeName,
                            showsChevron: false
                        ) {}
                    }
                }

                Section {
                    Button {
                        openAppSettings()
                    } label: {
                        AppRowView(
                            icon: "arrow.down.circle",
                            title: LocalizedKey.downloadBehavior.text,
                            subtitle: "\(settings.downloadMirrors.count)",
                            showsChevron: true
                        ) {}
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(LocalizedKey.browserSettings.text)
        }
    }
}
