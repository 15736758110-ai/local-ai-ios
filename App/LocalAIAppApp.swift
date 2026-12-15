import SwiftUI

// 全局 App 入口：注入聊天、模型、浏览器、下载与设置模块。
@main
struct LocalAIApp: App {
    static var injectedManagerCount: Int { return 9 }

    @StateObject private var settings = SettingsStore()
    @StateObject private var remoteModelStore = RemoteModelStore()
    @StateObject private var modelManager = ModelManager()
    @StateObject private var browserController = BrowserController()
    @StateObject private var downloadManager = DownloadManager()
    @StateObject private var templateManager = TemplateManager()
    @StateObject private var scriptManager = ScriptManager()
    @StateObject private var buildStatusManager = BuildStatusManager()
    @StateObject private var repositoryChangeManager = RepositoryChangeManager()
    @State private var selectedTab: RootTabView.Tab = .chat

    var body: some Scene {
        WindowGroup {
            RootTabView(selectedTab: $selectedTab)
                .id(settings.appLanguage.rawValue)
                .environmentObject(settings)
                .environmentObject(remoteModelStore)
                .environmentObject(modelManager)
                .environmentObject(browserController)
                .environmentObject(downloadManager)
                .environmentObject(templateManager)
                .environmentObject(scriptManager)
                .environmentObject(buildStatusManager)
                .environmentObject(repositoryChangeManager)
                .onAppear {
                    ResourceCoordinator.shared.modelManager = modelManager
                    ResourceCoordinator.shared.browserController = browserController
                    modelManager.remoteStore = remoteModelStore
                    browserController.downloadManager = downloadManager
                    browserController.browserTheme = BrowserTheme(appTheme: settings.theme)
                    browserController.applyBrowserTheme()
                    downloadManager.mirrorEnabled = settings.downloadMirrorEnabled
                    downloadManager.mirrorPrefixes = settings.enabledMirrorURLs
                    modelManager.hfBaseURL = settings.hfBaseURL
                    browserController.showBrowserPage = settings.showBrowserPage
                    downloadManager.defaultDirectory = settings.defaultDownloadDirectory
                }
                .onChange(of: settings.theme) { theme in
                    browserController.browserTheme = BrowserTheme(appTheme: theme)
                    browserController.applyBrowserTheme()
                }
                .onChange(of: settings.downloadMirrorEnabled) { enabled in
                    downloadManager.mirrorEnabled = enabled
                }
                .onChange(of: settings.downloadMirrors) { _ in
                    downloadManager.mirrorPrefixes = settings.enabledMirrorURLs
                }
                .onChange(of: settings.hfBaseURL) { baseURL in
                    modelManager.hfBaseURL = baseURL
                }
                .onChange(of: settings.showBrowserPage) { visible in
                    browserController.showBrowserPage = visible
                }
                .onChange(of: settings.defaultDownloadDirectory) { directory in
                    downloadManager.defaultDirectory = SettingsStore.sanitizedDirectory(directory)
                }
                .environment(\.locale, settings.appLocale)
                .preferredColorScheme(settings.colorScheme)
        }
    }
}
