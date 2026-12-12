import SwiftUI

// 底部固定 4 Tab 根视图：对话、浏览器、模型/模板、设置/我的。
struct RootTabView: View {
    @State private var selectedTab: Tab = .chat
    @Namespace private var tabNamespace

    enum Tab: Hashable {
        case chat
        case browser
        case models
        case settings
    }

    private struct TabItem: Identifiable {
        let id: String
        let tab: Tab
        let icon: String
        let title: LocalizedKey
    }

    // 底部 Tab 固定数量；供界面状态与无障碍朗读展示。
    static var tabCount: Int {
        return 4
    }

    private let tabs: [TabItem] = [
        TabItem(id: LocalizedKey.tabChat.rawValue, tab: .chat, icon: "bubble.left.and.bubble.right", title: .tabChat),
        TabItem(id: LocalizedKey.tabBrowser.rawValue, tab: .browser, icon: "doc.text", title: .tabBrowser),
        TabItem(id: LocalizedKey.tabModels.rawValue, tab: .models, icon: "checkmark.square", title: .tabModels),
        TabItem(id: LocalizedKey.tabSettings.rawValue, tab: .settings, icon: "person", title: .tabSettings)
    ]

    var body: some View {
        ZStack {
            switch selectedTab {
            case .chat:
                ChatView()
            case .browser:
                BrowserContainerView()
            case .models:
                ModelsTemplatesView()
            case .settings:
                SettingsView()
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 6) {
                ForEach(tabs) { item in
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                            selectedTab = item.tab
                        }
                    } label: {
                        ZStack {
                            if selectedTab == item.tab {
                                Capsule()
                                    .fill(Color(.secondarySystemBackground))
                                    .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                            }
                            Image(systemName: item.icon)
                                .foregroundColor(selectedTab == item.tab ? Color.primary : Color.secondary)
                                .scaleEffect(selectedTab == item.tab ? 1.08 : 1.0)
                        }
                        .frame(width: 64, height: 52)
                    }
                    .accessibilityLabel(item.title.text)
                }
            }
            .padding(8)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }
}
