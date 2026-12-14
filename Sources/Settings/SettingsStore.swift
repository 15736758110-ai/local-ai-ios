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
    @Published var defaultDownloadDirectory: String {
        didSet { UserDefaults.standard.set(defaultDownloadDirectory, forKey: "downloadDirectory") }
    }
    @Published var notificationEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationEnabled, forKey: "notificationEnabled") }
    }
    @Published var completionSoundEnabled: Bool {
        didSet { UserDefaults.standard.set(completionSoundEnabled, forKey: "completionSoundEnabled") }
    }
    @Published var completionSoundID: Int {
        didSet { UserDefaults.standard.set(completionSoundID, forKey: CompletionSoundPlayer.soundIDKey) }
    }
    @Published var voiceInputEnabled: Bool {
        didSet { UserDefaults.standard.set(voiceInputEnabled, forKey: "voiceInputEnabled") }
    }
    @Published var agentEnabled: Bool {
        didSet { UserDefaults.standard.set(agentEnabled, forKey: "agentEnabled") }
    }
    @Published var replyVoiceEnabled: Bool {
        didSet { UserDefaults.standard.set(replyVoiceEnabled, forKey: "replyVoiceEnabled") }
    }
    @Published var backgroundRefreshEnabled: Bool {
        didSet { UserDefaults.standard.set(backgroundRefreshEnabled, forKey: "backgroundRefreshEnabled") }
    }
    @Published var githubAccelerationEnabled: Bool {
        didSet { UserDefaults.standard.set(githubAccelerationEnabled, forKey: "githubAccelerationEnabled") }
    }
    @Published var webSearchEnabled: Bool {
        didSet { UserDefaults.standard.set(webSearchEnabled, forKey: "webSearchEnabled") }
    }
    @Published var developerModeEnabled: Bool {
        didSet { UserDefaults.standard.set(developerModeEnabled, forKey: "developerModeEnabled") }
    }
    @Published var downloadMirrorEnabled: Bool {
        didSet { UserDefaults.standard.set(downloadMirrorEnabled, forKey: "downloadMirrorEnabled") }
    }
    @Published var downloadMirrors: [DownloadMirror] {
        didSet {
            if let data = try? JSONEncoder().encode(downloadMirrors) {
                UserDefaults.standard.set(data, forKey: "downloadMirrors")
            }
        }
    }
    @Published var hfBaseURL: String {
        didSet { UserDefaults.standard.set(hfBaseURL, forKey: "hfBaseURL") }
    }

    init() {
        let languageRaw = UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.zh.rawValue
        let selectedLanguage = AppLanguage(rawValue: languageRaw) ?? .zh
        _appLanguage = Published(initialValue: selectedLanguage)
        LocalizedKey.currentLanguage = selectedLanguage

        let themeRaw = UserDefaults.standard.string(forKey: "theme") ?? AppTheme.system.rawValue
        _theme = Published(initialValue: AppTheme(rawValue: themeRaw) ?? .system)

        _showBrowserPage = Published(initialValue: UserDefaults.standard.object(forKey: "showBrowserPage") as? Bool ?? true)
        _useLocation = Published(initialValue: UserDefaults.standard.object(forKey: "useLocation") as? Bool ?? true)
        _dailyNewsEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "dailyNewsEnabled") as? Bool ?? true)

        let savedDirectory = UserDefaults.standard.string(forKey: "downloadDirectory") ?? "Downloads"
        _defaultDownloadDirectory = Published(initialValue: SettingsStore.sanitizedDirectory(savedDirectory))
        _notificationEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "notificationEnabled") as? Bool ?? true)
        _completionSoundEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "completionSoundEnabled") as? Bool ?? true)

        var savedSoundID = UserDefaults.standard.integer(forKey: CompletionSoundPlayer.soundIDKey)
        if savedSoundID == 0 {
            savedSoundID = CompletionSoundOption.bloom.id
        }
        _completionSoundID = Published(initialValue: savedSoundID)

        _voiceInputEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "voiceInputEnabled") as? Bool ?? true)
        _agentEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "agentEnabled") as? Bool ?? true)
        _replyVoiceEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "replyVoiceEnabled") as? Bool ?? true)
        _backgroundRefreshEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "backgroundRefreshEnabled") as? Bool ?? true)
        _githubAccelerationEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "githubAccelerationEnabled") as? Bool ?? true)
        _webSearchEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "webSearchEnabled") as? Bool ?? true)
        _developerModeEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "developerModeEnabled") as? Bool ?? false)
        _downloadMirrorEnabled = Published(initialValue: UserDefaults.standard.object(forKey: "downloadMirrorEnabled") as? Bool ?? true)
        _hfBaseURL = Published(initialValue: SettingsStore.sanitizedBaseURL(UserDefaults.standard.string(forKey: "hfBaseURL") ?? ""))

        let loadedMirrors: [DownloadMirror]
        if let data = UserDefaults.standard.data(forKey: "downloadMirrors"),
           let decoded = try? JSONDecoder().decode([DownloadMirror].self, from: data) {
            loadedMirrors = decoded.map { SettingsStore.sanitizedMirror($0) }
        } else {
            loadedMirrors = SettingsStore.defaultMirrors
        }
        _downloadMirrors = Published(initialValue: loadedMirrors)
    }

    // 下载目录只保留安全相对路径；非法目录回退到默认 Downloads。
    static func sanitizedDirectory(_ path: String) -> String {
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

    private static func sanitizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ""
        }
        if !trimmed.contains("://") {
            trimmed = "https://" + trimmed
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    private static let mirrorHosts: Set<String> = [
        "github.com",
        "raw.githubusercontent.com",
        "objects.githubusercontent.com",
        "codeload.github.com"
    ]

    static let defaultMirrors: [DownloadMirror] = [
        DownloadMirror(name: "gh-proxy", urlString: "https://gh-proxy.com/", enabled: true),
        DownloadMirror(name: "ghproxy.net", urlString: "https://ghproxy.net/", enabled: false),
        DownloadMirror(name: "mirror.ghproxy", urlString: "https://mirror.ghproxy.com/", enabled: false),
        DownloadMirror(name: "moeyy", urlString: "https://github.moeyy.xyz/", enabled: false)
    ]

    var enabledMirrorURLs: [String] {
        return downloadMirrors.filter { $0.enabled && $0.isValid }.map { $0.urlString }
    }

    func mirroredDownloadURL(_ sourceURL: String) -> String {
        guard downloadMirrorEnabled else {
            return sourceURL
        }
        guard let mirror = downloadMirrors.first(where: { $0.enabled && $0.isValid }),
              let original = URL(string: sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = original.host,
              SettingsStore.mirrorHosts.contains(host) else {
            return sourceURL
        }
        return mirror.mirrorPrefix(for: original)
    }

    func addMirror() {
        let mirror = DownloadMirror(name: LocalizedKey.mirrorName.text, urlString: "https://", enabled: false)
        downloadMirrors.append(mirror)
    }

    func removeMirror(id: UUID) {
        downloadMirrors.removeAll { $0.id == id }
    }

    func updateMirror(id: UUID, name: String, urlString: String, enabled: Bool) {
        guard let index = downloadMirrors.firstIndex(where: { $0.id == id }) else {
            return
        }
        let mirror = DownloadMirror(id: id, name: name, urlString: urlString, enabled: enabled)
        downloadMirrors[index] = SettingsStore.sanitizedMirror(mirror)
    }

    private static func sanitizedMirror(_ mirror: DownloadMirror) -> DownloadMirror {
        let cleanedName = mirror.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedURL = mirror.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = DownloadMirror(id: mirror.id, name: cleanedName, urlString: cleanedURL, enabled: mirror.enabled)
        normalized.enabled = mirror.enabled && normalized.isValid
        return normalized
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
        if downloadMirrorEnabled { count += 1 }
        return count
    }

    // 设置页功能开关总数；供开关状态比例展示。
    var totalFeatureCount: Int {
        return 8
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
