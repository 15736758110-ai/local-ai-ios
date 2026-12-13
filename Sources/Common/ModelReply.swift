import Foundation

// 模型回复结果：区分纯文本回答、代码块和浏览器动作；第一版先保留结构化输出位置。
struct ModelReply: Identifiable {
    let id: UUID
    var text: String
    var codeBlocks: [CodeBlock]
    var browserActions: [BrowserAction]
    var webSources: [WebSource]
    var thinking: String?
    var isStreaming: Bool
    var createdAt: Date

    init(id: UUID = UUID(), text: String, codeBlocks: [CodeBlock] = [], browserActions: [BrowserAction] = [], webSources: [WebSource] = [], thinking: String? = nil, isStreaming: Bool = false, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.codeBlocks = codeBlocks
        self.browserActions = browserActions
        self.webSources = webSources
        self.thinking = thinking
        self.isStreaming = isStreaming
        self.createdAt = createdAt
    }

    // 回复携带的代码块数量；供对话列表与上下文占用估算。
    var codeBlockCount: Int {
        return codeBlocks.count
    }

    // 回复携带的浏览器动作数量。
    var browserActionCount: Int {
        return browserActions.count
    }

    // 回复携带的联网来源数量；供引用来源展示与占用估算。
    var webSourceCount: Int {
        return webSources.count
    }

    // 回复正文字符数；供对话上下文占用估算。
    var textCharacterCount: Int {
        return text.count
    }

    // 全部代码块代码总字符数；供回复上下文占用估算。
    var totalCodeCharacterCount: Int {
        var total = 0
        for block in codeBlocks {
            total += block.codeCharacterCount
        }
        return total
    }

    // 全部浏览器动作目标选择器总字符数；供动作上下文占用估算。
    var totalActionTargetCharacterCount: Int {
        var total = 0
        for action in browserActions {
            total += action.extractTarget?.count ?? 0
        }
        return total
    }
}
