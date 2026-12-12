import SwiftUI
import WebKit

// 浏览器页：内置 WebView；地址栏导航、前进后退、刷新、翻译开关、脚本启停、链接提取。
struct BrowserView: UIViewRepresentable {
    @EnvironmentObject var controller: BrowserController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.underPageBackgroundColor = .systemBackground
        webView.isOpaque = false
        controller.attach(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.backgroundColor = .systemBackground
        uiView.scrollView.backgroundColor = .systemBackground
        uiView.underPageBackgroundColor = .systemBackground
        uiView.isOpaque = false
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
            controller?.resetTranslationOnNavigation()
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
    @EnvironmentObject var controller: BrowserController
    @EnvironmentObject var scriptManager: ScriptManager
    @State private var address: String = ""
    @State private var showLinks: Bool = false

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
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Button {
                            controller.goBack()
                        } label: {
                            Image(systemName: "chevron.left")
                                .frame(width: 28, height: 28)
                        }
                        .disabled(!controller.canGoBack)

                        Button {
                            controller.goForward()
                        } label: {
                            Image(systemName: "chevron.right")
                                .frame(width: 28, height: 28)
                        }
                        .disabled(!controller.canGoForward)

                        Button {
                            controller.reload()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .frame(width: 28, height: 28)
                        }

                        Button {
                            controller.stopLoading()
                        } label: {
                            Image(systemName: "xmark")
                                .frame(width: 28, height: 28)
                        }

                        Spacer()

                        Button {
                            showLinks.toggle()
                        } label: {
                            Label("\(controller.extractedLinks.count)", systemImage: "link")
                                .labelStyle(.titleAndIcon)
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(LocalizedKey.addressBar.text, text: $address)
                            .textFieldStyle(.plain)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .onSubmit {
                                controller.navigate(to: address)
                            }

                        Button {
                            controller.toggleTranslation()
                        } label: {
                            Image(systemName: controller.isTranslated ? "globe.fill" : "globe")
                                .frame(width: 28, height: 28)
                                .foregroundColor(controller.isTranslated ? .accentColor : AppPalette.secondaryText)
                        }
                        .accessibilityLabel(LocalizedKey.translateToChinese.text)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AppPalette.secondaryBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(8)

                Toggle(LocalizedKey.tabBrowser.text, isOn: $controller.showBrowserPage)
                    .padding(.horizontal)

                BrowserView()

                if showLinks && !controller.extractedLinks.isEmpty {
                    linkList
                }
            }
            .background(AppPalette.background)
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

    private var linkList: some View {
        List(controller.extractedLinks) { link in
            Button {
                controller.navigate(to: link.href)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.title.isEmpty ? link.href : link.title)
                        .font(.subheadline)
                    Text(link.href)
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxHeight: 180)
    }
}
