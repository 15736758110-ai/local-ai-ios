import SwiftUI

// 底部固定 4 Tab 根视图：对话、浏览器、模型/模板、设置/我的。
struct RootTabView: View {
    @State private var selectedTab: Tab = .chat

    enum Tab: Hashable {
        case chat
        case browser
        case models
        case settings
    }

    // 底部 Tab 固定数量；供界面状态与无障碍朗读展示。
    static var tabCount: Int {
        return 4
    }

    // 当前选中 Tab 的本地化标题；供导航栏与无障碍朗读使用。
    var selectedTabTitle: String {
        switch selectedTab {
        case .chat: return LocalizedKey.tabChat.text
        case .browser: return LocalizedKey.tabBrowser.text
        case .models: return LocalizedKey.tabModels.text
        case .settings: return LocalizedKey.tabSettings.text
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ChatView()
                .tabItem {
                    Label(LocalizedKey.tabChat.text, systemImage: "bubble.left.and.bubble.right")
                }
                .tag(Tab.chat)

            BrowserContainerView()
                .tabItem {
                    Label(LocalizedKey.tabBrowser.text, systemImage: "globe")
                }
                .tag(Tab.browser)

            ModelsTemplatesView()
                .tabItem {
                    Label(LocalizedKey.tabModels.text, systemImage: "cube.stack")
                }
                .tag(Tab.models)

            SettingsView()
                .tabItem {
                    Label(LocalizedKey.tabSettings.text, systemImage: "gearshape")
                }
                .tag(Tab.settings)
        }
    }
}
