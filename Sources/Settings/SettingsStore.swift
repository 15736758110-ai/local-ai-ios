import Foundation
import Combine
import SwiftUI

// 设置持久化存储：语言、主题、浏览器显示开关、定位、通知、下载目录、减弱动效、提示音等。
final class SettingsStore: ObservableObject {
    @Published var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: "appLanguage")
            LocalizedKey.currentLanguage = appLanguage
        }
    }
    @Published var theme: AppTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }
    @Published var showBrowserPage: Bool {
        didSet { UserDefaults.standard.set(showBrowserPage, forKey: "showBrowserPage") }
    }
    @Published var useLocation: Bool {
        didSet { UserDefaults.standard.set(useLocation, forKey: "useLocation") }
    }
    @Published var dailyNewsEnabled: Bool {
        didSet { UserDefaults.standard.set(dailyNewsEnabled, forKey: "dailyNewsEnabled") }
    }
    @Published var reduceMotion: Bool {
        didSet { UserDefaults.standard.set(reduceMotion, forKey: "reduceMotion") }
    }
    @Published var defaultDownloadDirectory: String {
        didSet { UserDefaults.standard.set(defaultDownloadDirectory, forKey: "downloadDirectory") }
    }
    @Published var notificationEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationEnabled, forKey: "notificationEnabled") }
    }
    @Published var completionSoundEnabled: Bool {
        didSet { UserDefaults.standard.set(completionSoundEnabled, forKey: "completionSoundEnabled") }
    }
    @Published var backgroundRefreshEnabled: Bool {
        didSet { UserDefaults.standard.set(backgroundRefreshEnabled, forKey: "backgroundRefreshEnabled") }
    }
    @Published var githubAccelerationEnabled: Bool {
        didSet { UserDefaults.standard.set(githubAccelerationEnabled, forKey: "githubAccelerationEnabled") }
    }
    @Published var developerModeEnabled: Bool {
        didSet { UserDefaults.standard.set(developerModeEnabled, forKey: "developerModeEnabled") }
    }

    init() {
        let languageRaw = UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.zh.rawValue
        let selectedLanguage = AppLanguage(rawValue: languageRaw) ?? .zh
        appLanguage = selectedLanguage
        LocalizedKey.currentLanguage = selectedLanguage

        let themeRaw = UserDefaults.standard.string(forKey: "theme") ?? AppTheme.system.rawValue
        theme = AppTheme(rawValue: themeRaw) ?? .system

        showBrowserPage = UserDefaults.standard.object(forKey: "showBrowserPage") as? Bool ?? true
        useLocation = UserDefaults.standard.object(forKey: "useLocation") as? Bool ?? true
        dailyNewsEnabled = UserDefaults.standard.object(forKey: "dailyNewsEnabled") as? Bool ?? true
        reduceMotion = UserDefaults.standard.object(forKey: "reduceMotion") as? Bool ?? false
        let savedDirectory = UserDefaults.standard.string(forKey: "downloadDirectory") ?? "Downloads"
        defaultDownloadDirectory = SettingsStore.safeDirectory(savedDirectory)
        notificationEnabled = UserDefaults.standard.object(forKey: "notificationEnabled") as? Bool ?? true
        completionSoundEnabled = UserDefaults.standard.object(forKey: "completionSoundEnabled") as? Bool ?? true
        backgroundRefreshEnabled = UserDefaults.standard.object(forKey: "backgroundRefreshEnabled") as? Bool ?? true
        githubAccelerationEnabled = UserDefaults.standard.object(forKey: "githubAccelerationEnabled") as? Bool ?? true
        developerModeEnabled = UserDefaults.standard.object(forKey: "developerModeEnabled") as? Bool ?? false
    }

    // 下载目录只保留安全相对路径；非法目录回退到默认 Downloads。初始化器内不能调用实例方法，因此使用静态方法。
    private static func safeDirectory(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.contains("\\") else {
            return "Downloads"
        }
        let components = trimmed.components(separatedBy: "/")
        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                return "Downloads"
            }
        }
        return trimmed
    }

    var appLocale: Locale {
        appLanguage.locale
    }

    var colorScheme: ColorScheme? {
        theme.colorScheme
    }

    // 已开启的功能开关数量；供设置页状态角标展示。
    var enabledFeatureCount: Int {
        var count = 0
        if useLocation { count += 1 }
        if dailyNewsEnabled { count += 1 }
        if notificationEnabled { count += 1 }
        if completionSoundEnabled { count += 1 }
        if backgroundRefreshEnabled { count += 1 }
        if githubAccelerationEnabled { count += 1 }
        if developerModeEnabled { count += 1 }
        return count
    }

    // 设置页功能开关总数；供开关状态比例展示。
    var totalFeatureCount: Int {
        return 7
    }

    // 已关闭的功能开关数量；供设置页状态角标展示。
    var disabledFeatureCount: Int {
        return totalFeatureCount - enabledFeatureCount
    }

    // 默认下载目录字符数；供下载目录状态与上下文占用估算。
    var downloadDirectoryCharacterCount: Int {
        return defaultDownloadDirectory.count
    }
}
