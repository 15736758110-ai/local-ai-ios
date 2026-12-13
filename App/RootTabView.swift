import SwiftUI

// 底部固定 4 Tab 根视图：对话、浏览器、模型/模板、设置/我的。
struct RootTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var browserController: BrowserController
    @EnvironmentObject private var scriptManager: ScriptManager
    @EnvironmentObject private var settings: SettingsStore
    @Binding var selectedTab: Tab
    @Namespace private var tabNamespace

    @State private var showHistory: Bool = false
    @State private var showBookmarks: Bool = false
    @State private var showBrowserScripts: Bool = false
    @State private var showScriptImporter: Bool = false
    @State private var showBrowserSettings: Bool = false

    enum Tab: Hashable {
        case chat
        case browser
        case models
        case settings
    }

    init(selectedTab: Binding<Tab>) {
        self._selectedTab = selectedTab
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

    private var tabAnimation: Animation {
        return .spring(response: 0.28, dampingFraction: 0.75)
    }

    var body: some View {
        ZStack {
            AppPalette.pageGradient(for: colorScheme)
                .ignoresSafeArea()

            ChatView()
                .opacity(selectedTab == .chat ? 1 : 0)
                .allowsHitTesting(selectedTab == .chat)

            BrowserContainerView()
                .opacity(selectedTab == .browser ? 1 : 0)
                .allowsHitTesting(selectedTab == .browser)

            ModelsTemplatesView()
                .opacity(selectedTab == .models ? 1 : 0)
                .allowsHitTesting(selectedTab == .models)

            SettingsView()
                .opacity(selectedTab == .settings ? 1 : 0)
                .allowsHitTesting(selectedTab == .settings)
        }
        .onAppear {
            browserController.onPresentBrowser = {
                selectedTab = .browser
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                if selectedTab == .browser {
                    browserToolbar
                }
                dock
            }
            .padding(.bottom, 6)
            .background(.clear)
        }
        .sheet(isPresented: $showHistory) {
            BrowserRecordListView(
                controller: browserController,
                records: browserController.history,
                titleKey: .browserHistory,
                emptyKey: .emptyHistory,
                isHistory: true
            )
        }
        .sheet(isPresented: $showBookmarks) {
            BrowserRecordListView(
                controller: browserController,
                records: browserController.bookmarks,
                titleKey: .browserBookmarks,
                emptyKey: .emptyBookmarks,
                isHistory: false
            )
        }
        .sheet(isPresented: $showBrowserScripts) {
            BrowserScriptsSheet(scriptManager: scriptManager, showImporter: $showScriptImporter)
        }
        .sheet(isPresented: $showBrowserSettings) {
            BrowserSettingsSheet(
                controller: browserController,
                scriptManager: scriptManager,
                settings: settings,
                showHistory: $showHistory,
                showScripts: $showBrowserScripts
            ) {
                selectedTab = .settings
                showBrowserSettings = false
            }
        }
        .fileImporter(
            isPresented: $showScriptImporter,
            allowedContentTypes: [.fileURL],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    scriptManager.importScript(fileURL: url)
                }
            case .failure:
                break
            }
        }
    }

    private var dock: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { item in
                Button {
                    withAnimation(tabAnimation) {
                        selectedTab = item.tab
                    }
                } label: {
                    ZStack {
                        if selectedTab == item.tab {
                            Capsule()
                                .fill(AppPalette.cardBackground)
                                .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                                .padding(5)
                        }
                        Image(systemName: item.icon)
                            .font(.title3)
                            .foregroundColor(selectedTab == item.tab ? AppPalette.primaryText : AppPalette.secondaryText)
                            .scaleEffect(selectedTab == item.tab ? 1.08 : 1.0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46)
                }
                .accessibilityLabel(item.title.text)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .padding(.horizontal, 16)
    }

    private var browserToolbar: some View {
        HStack(spacing: 2) {
            toolbarButton(icon: "chevron.left", disabled: !browserController.canGoBack) {
                browserController.goBack()
            }
            toolbarButton(icon: "chevron.right", disabled: !browserController.canGoForward) {
                browserController.goForward()
            }
            toolbarButton(icon: "arrow.clockwise", disabled: false) {
                browserController.reload()
            }

            Button {
                browserController.toggleBookmark()
            } label: {
                Image(systemName: browserController.isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .disabled(browserController.currentURL == nil)

            Button {
                if let url = browserController.currentURL {
                    UIPasteboard.general.url = url
                }
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .disabled(browserController.currentURL == nil)

            Button {
                browserController.toggleTranslation()
            } label: {
                Group {
                    if browserController.isTranslating {
                        ProgressView()
                    } else {
                        Image(systemName: browserController.isTranslated ? "globe.fill" : "globe")
                            .foregroundColor(browserController.isTranslated ? .accentColor : AppPalette.secondaryText)
                    }
                }
                .font(.system(size: 18, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .disabled(browserController.isTranslating)

            Button {
                showBrowserSettings = true
            } label: {
                Image(systemName: "gear")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .padding(.horizontal, 20)
    }

    private func toolbarButton(icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .disabled(disabled)
    }
}
