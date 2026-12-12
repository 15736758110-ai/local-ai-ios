import SwiftUI

// 底部固定 4 Tab 根视图：对话、浏览器、模型/模板、设置/我的。
struct RootTabView: View {
    @EnvironmentObject private var browserController: BrowserController
    @EnvironmentObject private var scriptManager: ScriptManager
    @State private var selectedTab: Tab = .chat
    @Namespace private var tabNamespace

    @State private var showHistory: Bool = false
    @State private var showBookmarks: Bool = false
    @State private var showBrowserScripts: Bool = false
    @State private var showScriptImporter: Bool = false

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

    private var tabAnimation: Animation {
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
            VStack(spacing: 8) {
                if selectedTab == .browser {
                    browserToolbar
                }
                dock
            }
            .padding(.bottom, 10)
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

            Button {
                showHistory = true
            } label: {
                Image(systemName: "clock")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }

            Button {
                browserController.cycleBrowserTheme()
            } label: {
                Image(systemName: browserThemeIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }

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
                showBrowserScripts = true
            } label: {
                Image(systemName: "curlybraces")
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

    private var browserThemeIcon: String {
        switch browserController.browserTheme {
        case .system:
            return "circle.lefthalf.fill"
        case .light:
            return "sun.max"
        case .dark:
            return "moon.fill"
        }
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
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.title)
                                    .font(.body)
                                    .foregroundColor(AppPalette.primaryText)
                                Text(record.urlString)
                                    .font(.caption)
                                    .foregroundColor(AppPalette.secondaryText)
                                    .lineLimit(1)
                            }
                        }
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
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(script.name)
                                    .font(.body)
                                Text(script.sourcePath)
                                    .font(.caption)
                                    .foregroundColor(AppPalette.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { script.isEnabled },
                                set: { _ in scriptManager.toggleScript(id: script.id) }
                            ))
                            Button(LocalizedKey.delete.text, role: .destructive) {
                                scriptManager.removeScript(id: script.id)
                            }
                        }
                    }
                }

                Button(LocalizedKey.importScript.text) {
                    showImporter = true
                }
            }
            .navigationTitle(LocalizedKey.browserScripts.text)
        }
    }
}
