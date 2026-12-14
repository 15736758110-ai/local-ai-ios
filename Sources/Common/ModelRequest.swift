import Foundation

// 模型推理请求：把本轮用户输入、历史消息、附件文本和浏览器上下文统一交给模型管理层。
// 第一版只提供请求组装；真实 Core ML 推理接口在模型输入输出格式确认后接入。
struct ModelRequest: Identifiable {
    let id: UUID
    var prompt: String
    var history: [ChatMessage]
    var attachmentTexts: [String]
    var browserContext: String
    var downloadContext: String
    var projectContext: String
    var webContext: String
    var reasoningEnabled: Bool
    var createdAt: Date

    init(id: UUID = UUID(), prompt: String, history: [ChatMessage], attachmentTexts: [String], browserContext: String, downloadContext: String = "", projectContext: String = "", webContext: String = "", reasoningEnabled: Bool = true, createdAt: Date = Date()) {
        self.id = id
        self.prompt = prompt
        self.history = history
        self.attachmentTexts = attachmentTexts
        self.browserContext = browserContext
        self.downloadContext = downloadContext
        self.projectContext = projectContext
        self.webContext = webContext
        self.reasoningEnabled = reasoningEnabled
        self.createdAt = createdAt
    }

    // 历史消息数量；供请求上下文占用估算。
    var historyCount: Int {
        return history.count
    }

    // 附件文本数量；供请求上下文占用估算。
    var attachmentCount: Int {
        return attachmentTexts.count
    }

    // 当前问题字符数；供请求上下文占用估算。
    var promptCharacterCount: Int {
        return prompt.count
    }

    // 浏览器上下文字符数；供请求上下文占用估算。
    var browserContextCharacterCount: Int {
        return browserContext.count
    }

    // 下载任务状态上下文字符数；供请求上下文占用估算。
    var downloadContextCharacterCount: Int {
        return downloadContext.count
    }

    // 本机生成工程上下文字符数；供模板代码与模型请求占用估算。
    var projectContextCharacterCount: Int {
        return projectContext.count
    }

    // 联网检索资料字符数；供 RAG 上下文占用估算。
    var webContextCharacterCount: Int {
        return webContext.count
    }

    // 附件文本总字符数；供请求上下文占用估算。
    var totalAttachmentTextCharacterCount: Int {
        var total = 0
        for text in attachmentTexts {
            total += text.count
        }
        return total
    }

    // 组装后完整提示词字符数；供模型输入长度估算。
    var composedPromptCharacterCount: Int {
        return composedPrompt().count
    }

    private static func trimmed(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isBlank(_ text: String) -> Bool {
        return trimmed(text).isEmpty
    }

    // 合并上下文，避免把超长历史全部送入模型；只保留最近对话和附件摘要。
    func composedPrompt(historyLimit: Int = 12, attachmentLimit: Int = 3) -> String {
        let safeHistoryLimit = max(0, historyLimit)
        let safeAttachmentLimit = max(0, attachmentLimit)
        var parts: [String] = []

        if !ModelRequest.isBlank(browserContext) {
            parts.append("浏览器上下文：\n\(ModelRequest.trimmed(browserContext))")
        }

        if !ModelRequest.isBlank(downloadContext) {
            parts.append("下载任务状态：\n\(ModelRequest.trimmed(downloadContext))")
        }

        if !ModelRequest.isBlank(projectContext) {
            parts.append("本机生成工程：\n\(ModelRequest.trimmed(projectContext))")
        }

        if !ModelRequest.isBlank(webContext) {
            parts.append("检索到的网页资料（仅供参考；资料不足时要明确说明，不要复制粘贴原文）：\n\(ModelRequest.trimmed(webContext))")
        }

        let recentHistory = Array(history.suffix(safeHistoryLimit))
        let validHistory = recentHistory.filter { !ModelRequest.isBlank($0.content) || !$0.codeBlocks.isEmpty }
        if !validHistory.isEmpty {
            var historyText: [String] = []
            for message in validHistory {
                let roleText = message.role == .user ? "用户" : "助手"
                let bodyText: String
                if message.content.isEmpty {
                    bodyText = message.codeBlocks.map { block in
                        return block.title
                    }.joined(separator: "、")
                } else {
                    bodyText = message.content
                }
                historyText.append("\(roleText)：\(bodyText)")
            }
            parts.append("历史对话：\n" + historyText.joined(separator: "\n"))
        }

        let nonEmptyAttachments = attachmentTexts.filter { !ModelRequest.isBlank($0) }
        let limitedAttachments = Array(nonEmptyAttachments.prefix(safeAttachmentLimit))
        if !limitedAttachments.isEmpty {
            var attachmentLines: [String] = []
            for text in limitedAttachments {
                let preview = String(ModelRequest.trimmed(text).prefix(500))
                attachmentLines.append(preview)
            }
            parts.append("附件内容：\n" + attachmentLines.joined(separator: "\n---\n"))
        }

        // Agent 浏览器协议：仅当用户明确要求网页操作时输出结构化动作。
        // 动作由 App 的 WKWebView 执行；模型不得声称尚未执行的操作已经成功。
        parts.append("""
        Agent 智能浏览器操作规则：
        - 用户要求搜索网页、打开网站、查找并点击链接、填写搜索框、滚动、下载或打开网页播放时，必须尝试使用内置浏览器动作，而不是只给教程。
        - 页面尚未打开时先输出 open 或 navigate；需要了解页面时输出 extractContent；后续动作必须依据真实页面正文和链接。
        - 点击优先使用当前页面提取到的真实链接。clickLink 的 target 必须是页面中可用的 CSS 选择器；填写使用 fillForm，必要时再 submitForm。不得编造网址、选择器、搜索结果或下载地址。
        - 下载前确认目标确为用户要求的文件。付费、登录、购买、发布、删除、提交等敏感或不可逆操作必须先征求用户确认。
        - 网页播放以目标网页真实可访问且自身支持播放为前提。遇到登录、验证码、地区限制或网页阻止自动化时，说明限制并交由用户处理。
        - 需要操作浏览器时，在回复中附加 browser-actions JSON 代码块，内容为 BrowserAction 数组。每项使用 type，并可包含 url、target、payload；type 仅允许 open、navigate、extractContent、clickLink、fillForm、submitForm、scroll、wait、goBack、downloadFile、finish。
        - 动作按执行顺序排列，不输出空动作。不需要浏览器时不要输出动作代码块。动作尚未执行前，不得在自然语言中宣称已经完成。
        - 当前浏览器上下文为空时，不得假装已看到网页；先导航，等待页面内容可用，再依据实际内容决定下一步。
        """)

        parts.append("当前问题：\n" + prompt)
        return parts.joined(separator: "\n\n")
    }
}
