import SwiftUI

// 本地化：仅中英文。界面文案走字符串表，切换后即时刷新。
enum LocalizedKey: String {
    case tabChat = "tab_chat"
    case tabBrowser = "tab_browser"
    case tabModels = "tab_models"
    case tabSettings = "tab_settings"
    case inputPlaceholder = "input_placeholder"
    case send = "send"
    case voice = "voice"
    case copy = "copy"
    case cut = "cut"
    case paste = "paste"
    case share = "share"
    case delete = "delete"
    case open = "open"
    case view = "view"
    case translateToChinese = "translate_to_chinese"
    case download = "download"
    case clearChat = "clear_chat"
    case importModel = "import_model"
    case importScript = "import_script"
    case importTemplate = "import_template"
    case statusPaused = "status_paused"
    case statusCompleted = "status_completed"
    case statusFailed = "status_failed"
    case statusCancelled = "status_cancelled"
    case statusQueued = "status_queued"
    case statusRunning = "status_running"
    case statusDownloading = "status_downloading"
    case useLocation = "use_location"
    case dailyNews = "daily_news"
    case reduceMotion = "reduce_motion"
    case downloadDirectory = "download_directory"
    case versionUpdate = "version_update"
    case themeLight = "theme_light"
    case themeDark = "theme_dark"
    case themeSystem = "theme_system"
    case pause = "pause"
    case resume = "resume"
    case cancel = "cancel"
    case retry = "retry"
    case modelActive = "model_active"
    case unload = "unload"
    case addressBar = "address_bar"
    case assemble = "assemble"
    case templatePreview = "template_preview"
    case codeEditor = "code_editor"
    case clear = "clear"
    case location = "location"
    case notification = "notification"
    case completionSound = "completion_sound"
    case backgroundRefresh = "background_refresh"
    case fileCatalog = "file_catalog"
    case media = "media"
    case buildStatus = "build_status"
    case attachment = "attachment"
    case thinking = "thinking"
    case save = "save"
    case versionTitle = "version_title"
    case updateCheck = "update_check"
    case updateAvailable = "update_available"
    case updateUpToDate = "update_up_to_date"
    case githubAcceleration = "github_acceleration"
    case offlineModel = "offline_model"
    case memoryStatus = "memory_status"
    case developerMode = "developer_mode"

    var text: String {
        NSLocalizedString(rawValue, comment: "")
    }
}

// 支持的语言：中文、英文。
enum AppLanguage: String, CaseIterable, Identifiable {
    case zh = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var locale: Locale {
        Locale(identifier: rawValue)
    }

    var displayName: String {
        switch self {
        case .zh: return "中文"
        case .en: return "English"
        }
    }

    // 支持语言数量；供设置页语言选项状态展示。
    static var supportedLanguageCount: Int {
        return allCases.count
    }

    // 语言标识字符数；供语言选项元信息占用估算。
    var rawValueCharacterCount: Int {
        return rawValue.count
    }

    // 语言显示名称字符数；供语言选项元信息占用估算。
    var displayNameCharacterCount: Int {
        return displayName.count
    }
}
