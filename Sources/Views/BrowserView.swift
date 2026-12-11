import SwiftUI
import WebKit

// 浏览器页：内置 WebView；地址栏导航、前进后退、刷新、翻译开关、脚本启停、GitHub 浏览下载。
struct BrowserView: UIViewRepresentable {
    @EnvironmentObject var controller: BrowserController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        controller.attach(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var controller: BrowserController?

        init(controller: BrowserController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller?.currentURL = webView.url
            controller?.pageTitle = webView.title ?? ""
            controller?.refreshNavigationFlags()
        }

        // 识别常见文件下载链接后转交下载器，不再在 WebView 内直接打开。
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let ext = url.pathExtension.lowercased()
            let downloadable = ["zip", "ipa", "mlmodel", "mlmodelc", "js", "user.js", "swift", "json", "plist", "txt"]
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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button {
                        controller.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!controller.canGoBack)

                    Button {
                        controller.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!controller.canGoForward)

                    Button {
                        controller.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }

                    Button {
                        controller.stopLoading()
                    } label: {
                        Image(systemName: "xmark")
                    }

                    TextField(LocalizedKey.addressBar.text, text: $address)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .onSubmit {
                            controller.navigate(to: address)
                        }

                    Button(LocalizedKey.translateToChinese.text) {
                        // TODO: 注入页面翻译脚本，在中英文之间转换。
                    }
                }
                .padding(8)

                Toggle(LocalizedKey.tabBrowser.text, isOn: $controller.showBrowserPage)
                    .padding(.horizontal)

                BrowserView()
            }
            .navigationTitle(controller.pageTitle.isEmpty ? LocalizedKey.tabBrowser.text : controller.pageTitle)
            .onAppear {
                controller.scripts = scriptManager.scripts
                if let url = controller.currentURL {
                    address = url.absoluteString
                }
            }
            .onChange(of: scriptManager.scripts.count) { _ in
                controller.scripts = scriptManager.scripts
            }
        }
    }
}
