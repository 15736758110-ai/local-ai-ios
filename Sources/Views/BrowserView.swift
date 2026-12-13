import SwiftUI
import WebKit

// 浏览器页：内置 WebView；地址栏导航、前进后退、刷新、翻译开关、脚本启停、链接提取。
struct BrowserView: UIViewRepresentable {
    @EnvironmentObject var controller: BrowserController

    private static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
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

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var controller: BrowserController?

        init(controller: BrowserController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            controller?.currentURL = webView.url
            controller?.pageProgress = 0
            controller?.pageError = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller?.currentURL = webView.url
            controller?.pageTitle = webView.title ?? ""
            controller?.refreshNavigationFlags()
            controller?.recordHistory()
            controller?.pageProgress = 1
            controller?.pageError = nil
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
            guard nsError.code != NSURLErrorCancelled else {
                return
            }
            controller?.pageError = error.localizedDescription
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
    @State private var address: String = ""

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
                    topAddressBar

                    ZStack {
                        BrowserView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.bottom, bottomDockReserve)

                        if controller.currentURL == nil {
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
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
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
        }
    }

    private var topAddressBar: some View {
        HStack(spacing: 10) {
            Button {} label: {
                Image(systemName: "line.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppPalette.primaryText)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundColor(AppPalette.secondaryText)
                TextField(LocalizedKey.addressBar.text, text: $address)
                    .textFieldStyle(.plain)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .onSubmit {
                        controller.navigate(to: address)
                    }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AppPalette.secondaryBackground.opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 14))

            Button {} label: {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppPalette.primaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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
