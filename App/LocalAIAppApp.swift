import SwiftUI

// 全局 App 入口（@main）。第一版骨架：挂载底部 4 Tab 根视图。
@main
struct LocalAIApp: App {
    @StateObject private var settings = SettingsStore()
    @StateObject private var modelManager = ModelManager()
    @StateObject private var browserController = BrowserController()
    @StateObject private var downloadManager = DownloadManager()
    @StateObject private var templateManager = TemplateManager()
    @StateObject private var scriptManager = ScriptManager()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(settings)
                .environmentObject(modelManager)
                .environmentObject(browserController)
                .environmentObject(downloadManager)
                .environmentObject(templateManager)
                .environmentObject(scriptManager)
                .onAppear {
                    browserController.downloadManager = downloadManager
                }
                .environment(\.locale, settings.appLocale)
                .preferredColorScheme(settings.colorScheme)
        }
    }
}
