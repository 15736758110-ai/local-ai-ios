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

// 浏览历史与书签清单：点击重新打开，可滑动删除。
private struct BrowserRecordListView: View {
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
private struct BrowserScriptsSheet: View {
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
                    showImporter = true
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(LocalizedKey.browserScripts.text)
        }
    }
}

// 浏览器设置：收纳书签、历史、主题、脚本入口，并跳转 App 设置中的下载镜像配置。
private struct BrowserSettingsSheet: View {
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
