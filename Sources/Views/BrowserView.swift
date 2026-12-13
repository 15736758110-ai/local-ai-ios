import SwiftUI
import WebKit

// 浏览器页：内置 WebView；地址栏导航、前进后退、刷新、翻译开关、脚本启停、链接提取。
struct BrowserView: UIViewRepresentable {
    @EnvironmentObject var controller: BrowserController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptEnabled = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.underPageBackgroundColor = .clear
        webView.isOpaque = false
        controller.attach(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.backgroundColor = .clear
        uiView.scrollView.backgroundColor = .clear
        uiView.underPageBackgroundColor = .clear
        uiView.isOpaque = false
        controller.applyBrowserTheme()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var controller: BrowserController?

        init(controller: BrowserController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller?.currentURL = webView.url
            controller?.pageTitle = webView.title ?? ""
            controller?.refreshNavigationFlags()
            controller?.recordHistory()
            controller?.pageProgress = 1
            controller?.pageError = nil
            controller?.applyBrowserTheme()
            controller?.resetTranslationOnNavigation()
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
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField(LocalizedKey.addressBar.text, text: $address)
                        .textFieldStyle(.plain)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .onSubmit {
                            controller.navigate(to: address)
                        }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(AppPalette.groupedCard)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(8)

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

                BrowserView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if controller.currentURL == nil {
                    BrowserEmptyPlaceholder()
                        .allowsHitTesting(false)
                }
            }
            .background(
                AppPalette.pageGradient(for: colorScheme)
                    .ignoresSafeArea()
            )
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
}

private struct BrowserEmptyPlaceholder: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            AppPalette.pageGradient(for: colorScheme)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(AppPalette.accent)
                Text(LocalizedKey.addressBar.text)
                    .font(.subheadline)
                    .foregroundColor(AppPalette.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
