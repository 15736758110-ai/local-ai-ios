import Foundation

// 对话消息数据模型。流式输出时内容分段追加；上下文在模型侧精简。
struct ChatMessage: Identifiable, Codable {
    let id: UUID
    let role: Role
    var content: String
    var codeBlocks: [CodeBlock]
    var webSources: [WebSource]?
    var thinking: String?
    let createdAt: Date

    enum Role: String, Codable {
        case user
        case assistant
        case system
    }

    init(id: UUID = UUID(), role: Role, content: String, codeBlocks: [CodeBlock] = [], webSources: [WebSource]? = nil, thinking: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.content = content
        self.codeBlocks = codeBlocks
        self.webSources = webSources
        self.thinking = thinking
        self.createdAt = createdAt
    }

    // 消息携带的代码块数量；供列表角标与上下文占用估算。
    var codeBlockCount: Int {
        return codeBlocks.count
    }

    // 消息正文字符数；供对话上下文占用估算。
    var contentCharacterCount: Int {
        return content.count
    }

    // 解码旧消息时 webSources 可能缺失；展示层统一走该计算属性。
    var safeWebSources: [WebSource] {
        return webSources ?? []
    }

    // 解码旧消息时 thinking 可能缺失；展示层统一走该计算属性。
    var safeThinking: String? {
        guard let thinking = thinking, !thinking.isEmpty else {
            return nil
        }
        return thinking
    }
}

// 历史会话：保存一组消息与附件；当前会话切换到新对话或历史记录时归档。
struct ChatSession: Identifiable, Codable {
    let id: UUID
    var title: String
    var messages: [ChatMessage]
    var attachments: [FileAttachment]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        messages: [ChatMessage],
        attachments: [FileAttachment],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.attachments = attachments
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var messageCount: Int {
        return messages.count
    }
}

// 代码块：卡片化展示，代码区支持复制 / 剪切 / 粘贴 / 手动编辑。
struct CodeBlock: Identifiable, Codable {
    let id: UUID
    var language: String
    var code: String
    var title: String

    init(id: UUID = UUID(), language: String, code: String, title: String) {
        self.id = id
        self.language = language
        self.code = code
        self.title = title
    }

    // 代码文本字符数；供代码卡片占用与上下文估算。
    var codeCharacterCount: Int {
        return code.count
    }

    // 代码语言字符数；供代码卡片元信息占用估算。
    var languageCharacterCount: Int {
        return language.count
    }

    // 代码标题字符数；供代码卡片元信息占用估算。
    var titleCharacterCount: Int {
        return title.count
    }
}

// 浏览器交给模型的操作指令：模型决定动作，浏览器模块执行。
struct BrowserAction: Identifiable, Codable {
    let id: UUID
    let type: ActionType
    var url: String?
    var extractTarget: String?
    var payload: String?
    var shouldDownload: Bool

    enum ActionType: String, Codable {
        case open
        case navigate
        case extractContent
        case clickLink
        case downloadFile
        case finish
        case submitForm
        case fillForm
        case scroll
        case wait
        case goBack
    }

    init(id: UUID = UUID(), type: ActionType, url: String? = nil, extractTarget: String? = nil, payload: String? = nil, shouldDownload: Bool = false) {
        self.id = id
        self.type = type
        self.url = url
        self.extractTarget = extractTarget
        self.payload = payload
        self.shouldDownload = shouldDownload
    }

    // 动作链接字符数；无链接返回 0；供浏览器动作上下文占用估算。
    var urlCharacterCount: Int {
        return url?.count ?? 0
    }

    // 动作目标选择器字符数；无目标返回 0；供浏览器动作上下文占用估算。
    var extractTargetCharacterCount: Int {
        return extractTarget?.count ?? 0
    }

    // 动作附带参数字符数（填写文本、滚动方向、等待秒数等）；无参数返回 0。
    var payloadCharacterCount: Int {
        return payload?.count ?? 0
    }
}
