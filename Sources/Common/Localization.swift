import SwiftUI

// 本地化：仅中英文。字符串走内置字典，避免主 Bundle 资源未命中时直接显示键名。
enum LocalizedKey: String {
    case tabChat = "tab_chat"
    case tabBrowser = "tab_browser"
    case tabModels = "tab_models"
    case tabSettings = "tab_settings"
    case inputPlaceholder = "input_placeholder"
    case send = "send"
    case voice = "voice"
    case holdToTalk = "hold_to_talk"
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
    case chatHistory = "chat_history"
    case emptyChatHistory = "empty_chat_history"
    case importModel = "import_model"
    case modelSourceURL = "model_source_url"
    case modelSourcePlaceholder = "model_source_placeholder"
    case downloadModel = "download_model"
    case modelDownloadHint = "model_download_hint"
    case importScript = "import_script"
    case importTemplate = "import_template"
    case copyURL = "copy_url"
    case deleteMessage = "delete_message"
    case clearHistory = "clear_history"
    case clearCache = "clear_cache"
    case statusPaused = "status_paused"
    case statusCompleted = "status_completed"
    case statusFailed = "status_failed"
    case statusCancelled = "status_cancelled"
    case statusQueued = "status_queued"
    case statusRunning = "status_running"
    case statusDownloading = "status_downloading"
    case useLocation = "use_location"
    case dailyNews = "daily_news"
    case webSearch = "web_search"
    case webSearchDesc = "web_search_desc"
    case webSources = "web_sources"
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
    case replyVoice = "reply_voice"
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
    case remoteModel = "remote_model"
    case remoteModelDesc = "remote_model_desc"
    case remoteServer = "remote_server"
    case remoteApiKey = "remote_api_key"
    case remoteModelName = "remote_model_name"
    case testConnection = "test_connection"
    case remoteConnecting = "remote_connecting"
    case remoteConnected = "remote_connected"
    case remoteFailed = "remote_failed"
    case chatModelStatus = "chat_model_status"
    case noSelectedModel = "no_selected_model"
    case memoryStatus = "memory_status"
    case developerMode = "developer_mode"
    case language = "language"
    case appearance = "appearance"
    case general = "general"
    case scriptManagement = "script_management"
    case browserHistory = "browser_history"
    case browserBookmarks = "browser_bookmarks"
    case browserScripts = "browser_scripts"
    case emptyHistory = "empty_history"
    case emptyBookmarks = "empty_bookmarks"
    case emptyScripts = "empty_scripts"
    case showBrowserPage = "show_browser_page"
    case browserPageDesc = "browser_page_desc"
    case useLocationDesc = "use_location_desc"
    case dailyNewsDesc = "daily_news_desc"
    case notificationDesc = "notification_desc"
    case completionSoundDesc = "completion_sound_desc"
    case replyVoiceDesc = "reply_voice_desc"
    case backgroundRefreshDesc = "background_refresh_desc"
    case githubAccelerationDesc = "github_acceleration_desc"
    case developerModeDesc = "developer_mode_desc"
    case downloadBehavior = "download_behavior"
    case downloadMirrorEnabled = "download_mirror_enabled"
    case downloadMirrorDesc = "download_mirror_desc"
    case mirrorName = "mirror_name"
    case mirrorURL = "mirror_url"
    case addMirror = "add_mirror"
    case hfBaseURL = "hf_base_url"
    case hfBaseURLDesc = "hf_base_url_desc"
    case repositoryChanges = "repository_changes"
    case repositoryChangesEmpty = "repository_changes_empty"
    case changeAdded = "change_added"
    case changeModified = "change_modified"
    case changeDeleted = "change_deleted"
    case pendingPromptTitle = "pending_prompt_title"
    case pendingPromptSelection = "pending_prompt_selection"
    case languageDesc = "language_desc"
    case appearanceDesc = "appearance_desc"
    case browserSettings = "browser_settings"
    case appearanceSystem = "appearance_system"
    case appearanceLight = "appearance_light"
    case appearanceDark = "appearance_dark"

    // 当前界面语言；设置页切换后写入，视图由 SettingsStore 的 ObservableObject 驱动刷新。
    static var currentLanguage: AppLanguage = .zh

    var text: String {
        let table: [String: String] = Self.currentLanguage == .en ? Self.enStrings : Self.zhStrings
        return table[rawValue] ?? rawValue
    }

    private static let zhStrings: [String: String] = [
        "tab_chat": "对话",
        "tab_browser": "浏览器",
        "tab_models": "模型/模板",
        "tab_settings": "设置",
        "input_placeholder": "输入你的需求…",
        "send": "发送",
        "voice": "语音",
        "hold_to_talk": "按住说话",
        "copy": "复制",
        "cut": "剪切",
        "paste": "粘贴",
        "share": "分享",
        "delete": "删除",
        "open": "打开",
        "view": "查看",
        "translate_to_chinese": "翻译成中文",
        "download": "下载",
        "clear_chat": "新对话",
        "chat_history": "历史对话",
        "empty_chat_history": "暂无历史对话",
        "import_model": "导入模型",
        "model_source_url": "模型仓库地址",
        "model_source_placeholder": "粘贴 owner/repo 或仓库主页，不要粘贴 Manifest.json",
        "download_model": "下载到本机",
        "model_download_hint": "仅支持 Core ML 对话模型；粘贴仓库主页即可。GGUF、ONNX、MLX、MLC 和语音识别模型不能用于当前对话。",
        "import_script": "导入脚本",
        "import_template": "导入模板",
        "copy_url": "复制网址",
        "delete_message": "删除消息",
        "clear_history": "清空历史",
        "clear_cache": "清空临时缓存",
        "status_paused": "已暂停",
        "status_completed": "已完成",
        "status_failed": "下载失败",
        "status_cancelled": "已取消",
        "status_downloading": "下载中",
        "status_queued": "排队中",
        "status_running": "构建中",
        "use_location": "使用定位",
        "daily_news": "每日热点通知",
        "web_search": "联网检索",
        "web_search_desc": "普通问题直接由模型回答；仅当问题需要实时信息、价格、新闻、天气，或明确要求搜索时，先检索网页资料再综合回答。",
        "web_sources": "参考来源",
        "download_directory": "下载目录",
        "version_update": "检查版本更新",
        "theme_light": "白天",
        "theme_dark": "黑夜",
        "theme_system": "跟随系统",
        "pause": "暂停",
        "resume": "继续",
        "cancel": "取消",
        "retry": "重试",
        "model_active": "使用中",
        "unload": "卸载",
        "address_bar": "输入网址",
        "assemble": "拼装",
        "template_preview": "模板预览",
        "code_editor": "代码编辑",
        "clear": "清空",
        "location": "定位城市",
        "notification": "本地通知",
        "completion_sound": "完成提示音",
        "reply_voice": "回复朗读",
        "background_refresh": "后台刷新",
        "file_catalog": "本机文件清单",
        "media": "媒体素材",
        "build_status": "构建状态",
        "attachment": "附件",
        "thinking": "思考过程",
        "save": "保存",
        "version_title": "版本信息",
        "update_check": "检查版本更新",
        "update_available": "发现新版本，可在后续版本更新",
        "update_up_to_date": "当前已是最新版本",
        "github_acceleration": "GitHub 加速",
        "offline_model": "离线模型",
        "remote_model": "局域网模型",
        "remote_model_desc": "连接 PS4 主机上运行的 OpenAI 兼容本地模型。",
        "remote_server": "服务地址",
        "remote_api_key": "访问密钥",
        "remote_model_name": "模型名称",
        "test_connection": "测试连接",
        "remote_connecting": "连接中…",
        "remote_connected": "连接成功",
        "remote_failed": "连接失败",
        "chat_model_status": "当前模型",
        "no_selected_model": "未选择模型",
        "memory_status": "临时文本缓存",
        "developer_mode": "开发者模式",
        "language": "语言",
        "appearance": "外观",
        "general": "通用",
        "script_management": "脚本管理",
        "browser_history": "浏览历史",
        "browser_bookmarks": "书签",
        "browser_scripts": "浏览器脚本",
        "empty_history": "暂无浏览历史",
        "empty_bookmarks": "暂无书签",
        "empty_scripts": "暂无浏览器脚本",
        "show_browser_page": "显示浏览器页面",
        "browser_page_desc": "关闭后只在后台提取网页内容，不再弹出浏览器页面。",
        "use_location_desc": "允许读取当前城市，仅用于定位相关上下文。",
        "daily_news_desc": "每日热点摘要与本地通知提醒。",
        "notification_desc": "控制任务完成和每日摘要的本地通知。",
        "completion_sound_desc": "任务完成时播放提示音。",
        "reply_voice_desc": "回复完成后，用本机语音朗读最后一条助手消息。",
        "background_refresh_desc": "后台刷新网页缓存和临时文本状态。",
        "github_acceleration_desc": "通过备用镜像加速 GitHub 与 raw 文件访问；镜像不可用时可关闭。",
        "developer_mode_desc": "开发者调试入口，目前为预留开关。",
        "download_behavior": "下载器行为",
        "download_mirror_enabled": "启用下载镜像加速",
        "download_mirror_desc": "对 GitHub 仓库、Raw 和 Release 资源地址使用首个启用的镜像前缀；镜像名称和地址可编辑。",
        "mirror_name": "镜像名称",
        "mirror_url": "镜像前缀地址",
        "add_mirror": "新增镜像",
        "hf_base_url": "模型站自定义地址",
        "hf_base_url_desc": "填写 Hugging Face 或可用代理的基础地址；留空时依次尝试直连和公共镜像。",
        "repository_changes": "仓库改动记录",
        "repository_changes_empty": "暂无模板生成的待提交改动",
        "change_added": "新增",
        "change_modified": "修改",
        "change_deleted": "删除",
        "pending_prompt_title": "需要确认",
        "pending_prompt_selection": "请选择一个选项，选择后会作为下一条消息发送。",
        "language_desc": "切换界面显示语言，设置后保持不变。",
        "appearance_desc": "选择浅色、深色外观，或跟随系统主题。",
        "browser_settings": "浏览器设置",
        "appearance_system": "跟随系统",
        "appearance_light": "浅色",
        "appearance_dark": "深色"
    ]

    private static let enStrings: [String: String] = [
        "tab_chat": "Chat",
        "tab_browser": "Browser",
        "tab_models": "Models",
        "tab_settings": "Settings",
        "input_placeholder": "Type your request…",
        "send": "Send",
        "voice": "Voice",
        "hold_to_talk": "Hold to Talk",
        "copy": "Copy",
        "cut": "Cut",
        "paste": "Paste",
        "share": "Share",
        "delete": "Delete",
        "open": "Open",
        "view": "View",
        "translate_to_chinese": "Translate to Chinese",
        "download": "Download",
        "clear_chat": "New Chat",
        "chat_history": "Chat History",
        "empty_chat_history": "No chat history",
        "import_model": "Import Model",
        "model_source_url": "Model Repository",
        "model_source_placeholder": "Paste owner/repo or a repository homepage, not Manifest.json",
        "download_model": "Download to Device",
        "model_download_hint": "Only Core ML chat models are supported; paste the repository homepage. GGUF, ONNX, MLX, MLC and speech models do not work with this chat path.",
        "import_script": "Import Script",
        "import_template": "Import Template",
        "copy_url": "Copy URL",
        "delete_message": "Delete Message",
        "clear_history": "Clear History",
        "clear_cache": "Clear Temporary Cache",
        "status_paused": "Paused",
        "status_completed": "Completed",
        "status_failed": "Failed",
        "status_cancelled": "Cancelled",
        "status_downloading": "Downloading",
        "status_queued": "Queued",
        "status_running": "Building",
        "use_location": "Use Location",
        "daily_news": "Daily News Notification",
        "web_search": "Web Search",
        "web_search_desc": "Answer ordinary questions directly; retrieve web sources only for real-time information, prices, news, weather, or an explicit search request.",
        "web_sources": "Sources",
        "download_directory": "Download Directory",
        "version_update": "Check for Updates",
        "theme_light": "Light",
        "theme_dark": "Dark",
        "theme_system": "System",
        "pause": "Pause",
        "resume": "Resume",
        "cancel": "Cancel",
        "retry": "Retry",
        "model_active": "Active",
        "unload": "Unload",
        "address_bar": "Enter URL",
        "assemble": "Assemble",
        "template_preview": "Template Preview",
        "code_editor": "Code Editor",
        "clear": "Clear",
        "location": "City",
        "notification": "Local Notifications",
        "completion_sound": "Completion Sound",
        "reply_voice": "Read Reply Aloud",
        "background_refresh": "Background Refresh",
        "file_catalog": "Local Files",
        "media": "Media Assets",
        "build_status": "Build Status",
        "attachment": "Attachment",
        "thinking": "Thinking",
        "save": "Save",
        "version_title": "Version",
        "update_check": "Check for Updates",
        "update_available": "A newer version is available in a later release.",
        "update_up_to_date": "You are on the latest version.",
        "github_acceleration": "GitHub Acceleration",
        "offline_model": "Offline Model",
        "remote_model": "LAN Model",
        "remote_model_desc": "Connect to an OpenAI-compatible local model running on a PS4 console.",
        "remote_server": "Server Address",
        "remote_api_key": "API Key",
        "remote_model_name": "Model Name",
        "test_connection": "Test Connection",
        "remote_connecting": "Connecting…",
        "remote_connected": "Connected",
        "remote_failed": "Connection Failed",
        "chat_model_status": "Current Model",
        "no_selected_model": "No Model Selected",
        "memory_status": "Temporary Text Cache",
        "developer_mode": "Developer Mode",
        "language": "Language",
        "appearance": "Appearance",
        "general": "General",
        "script_management": "Script Management",
        "browser_history": "History",
        "browser_bookmarks": "Bookmarks",
        "browser_scripts": "Browser Scripts",
        "empty_history": "No browsing history",
        "empty_bookmarks": "No bookmarks",
        "empty_scripts": "No browser scripts",
        "show_browser_page": "Show Browser Page",
        "browser_page_desc": "Extract page content in the background when hidden.",
        "use_location_desc": "Read the current city only for location-related context.",
        "daily_news_desc": "Daily hotspot summary and local notification reminders.",
        "notification_desc": "Controls local notifications for completed tasks and daily summaries.",
        "completion_sound_desc": "Play a sound when a task completes.",
        "reply_voice_desc": "Read the latest assistant message aloud on this device after the reply finishes.",
        "background_refresh_desc": "Refresh web cache and temporary text state in the background.",
        "github_acceleration_desc": "Speed up GitHub and raw file access through a mirror; turn it off if the mirror fails.",
        "developer_mode_desc": "Developer debugging entry; this switch is currently reserved.",
        "download_behavior": "Download Behavior",
        "download_mirror_enabled": "Enable Download Mirror Acceleration",
        "download_mirror_desc": "Use the first enabled mirror prefix for GitHub repository, Raw, and release asset URLs. Mirror names and addresses are editable.",
        "mirror_name": "Mirror Name",
        "mirror_url": "Mirror Prefix URL",
        "add_mirror": "Add Mirror",
        "hf_base_url": "Custom Model Repository Address",
        "hf_base_url_desc": "Enter a Hugging Face origin or an available proxy base; leave empty to try direct and the public mirror.",
        "repository_changes": "Repository Changes",
        "repository_changes_empty": "No generated changes are waiting to be committed",
        "change_added": "Added",
        "change_modified": "Modified",
        "change_deleted": "Deleted",
        "pending_prompt_title": "Confirmation Required",
        "pending_prompt_selection": "Choose an option; it will be sent as the next message.",
        "language_desc": "Switch the interface language; the choice stays saved.",
        "appearance_desc": "Choose light, dark, or the system appearance.",
        "browser_settings": "Browser Settings",
        "appearance_system": "System",
        "appearance_light": "Light",
        "appearance_dark": "Dark"
    ]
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
