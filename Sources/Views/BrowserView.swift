import SwiftUI
import WebKit

// 浏览器页：内置 WebView；打开网址、前进后退、刷新、翻译按钮、脚本启停、GitHub 浏览下载。
struct BrowserView: UIViewRepresentable {
    @EnvironmentObject var browserController: BrowserController

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        browserController.attach(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let url = browserController.currentURL {
            uiView.load(URLRequest(url: url))
        }
    }
}

struct BrowserContainerView: View {
    @EnvironmentObject var browserController: BrowserController
    @EnvironmentObject var scriptManager: ScriptManager

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Button {
                        browserController.perform(action: BrowserAction(type: .navigate, url: "https://github.com"))
                    } label: {
                        Image(systemName: "globe")
                    }
                    Button(LocalizedKey.translateToChinese.text) {
                        // TODO: 注入页面翻译脚本，在中英文之间转换。
                    }
                    Spacer()
                    Toggle(LocalizedKey.tabBrowser.text, isOn: $browserController.showBrowserPage)
                }
                .padding()

                BrowserView()
            }
            .navigationTitle(LocalizedKey.tabBrowser.text)
            .onAppear {
                browserController.scripts = scriptManager.scripts
            }
            .onChange(of: scriptManager.scripts.count) { _ in
                browserController.scripts = scriptManager.scripts
            }
        }
    }
}
