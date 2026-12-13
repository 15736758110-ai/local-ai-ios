import SwiftUI

// 全局 App 入口（@main）。第一版骨架：挂载底部 4 Tab 根视图，注入各模块状态对象。
@main
struct LocalAIApp: App {
    // 注入到根视图的管理器数量；供启动状态与依赖排查展示。
    static var injectedManagerCount: Int {
        return 11
    }

    @StateObject private var settings = SettingsStore()
    @StateObject private var remoteModelStore = RemoteModelStore()
    @StateObject private var modelManager = ModelManager()
    @StateObject private var browserController = BrowserController()
    @StateObject private var downloadManager = DownloadManager()
    @StateObject private var templateManager = TemplateManager()
    @StateObject private var scriptManager = ScriptManager()
    @StateObject private var locationManager = LocationManager()
    @StateObject private var notificationScheduler = NotificationScheduler.shared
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
                .environmentObject(locationManager)
                .environmentObject(notificationScheduler)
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
                    let notificationEnabled = settings.notificationEnabled && settings.dailyNewsEnabled
                    notificationScheduler.requestAuthorization(enabled: notificationEnabled)
                    notificationScheduler.scheduleDailySummary(enabled: notificationEnabled)
                }
                .onChange(of: settings.notificationEnabled) { enabled in
                    if !enabled {
                        notificationScheduler.clearScheduledNotifications()
                    } else {
                        notificationScheduler.scheduleDailySummary(enabled: settings.dailyNewsEnabled)
                    }
                }
                .onChange(of: settings.dailyNewsEnabled) { enabled in
                    notificationScheduler.scheduleDailySummary(enabled: settings.notificationEnabled && enabled)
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
