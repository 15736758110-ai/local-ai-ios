import SwiftUI

// 底部固定 4 Tab 根视图：对话、浏览器、模型/模板、设置/我的。
struct RootTabView: View {
    @EnvironmentObject private var settings: SettingsStore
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
        TabItem(id: LocalizedKey.tabChat.rawValue, tab: .chat, icon: "bubble.left.fill", title: .tabChat),
        TabItem(id: LocalizedKey.tabBrowser.rawValue, tab: .browser, icon: "doc.text", title: .tabBrowser),
        TabItem(id: LocalizedKey.tabModels.rawValue, tab: .models, icon: "checkmark.square", title: .tabModels),
        TabItem(id: LocalizedKey.tabSettings.rawValue, tab: .settings, icon: "person", title: .tabSettings)
    ]

    private var tabAnimation: Animation? {
        if settings.reduceMotion {
            return nil
        }
        return .spring(response: 0.28, dampingFraction: 0.75)
    }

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
            HStack(spacing: 0) {
                ForEach(tabs) { item in
                    Button {
                        if let tabAnimation = tabAnimation {
                            withAnimation(tabAnimation) {
                                selectedTab = item.tab
                            }
                        } else {
                            selectedTab = item.tab
                        }
                    } label: {
                        ZStack {
                            if selectedTab == item.tab {
                                Capsule()
                                    .fill(Color(.secondarySystemBackground))
                                    .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                                    .padding(6)
                            }
                            Image(systemName: item.icon)
                                .font(.title3)
                                .foregroundColor(selectedTab == item.tab ? Color.primary : Color.secondary)
                                .scaleEffect(selectedTab == item.tab ? 1.08 : 1.0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
                    }
                    .accessibilityLabel(item.title.text)
                }
            }
            .padding(8)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
    }
}
