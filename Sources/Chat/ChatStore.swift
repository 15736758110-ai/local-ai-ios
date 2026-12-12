import Foundation
import Combine

// 对话记录状态：消息列表持久化到本机 JSON；维护思考步骤、附件清单与待确认弹窗。
// 模型推理与流式回答在后续版本接入；当前离线兜底回复只用于骨架演示，不联网、不购买 token。
final class ChatStore: ObservableObject {
    static let pendingCommandKey = "pending_command"

    @Published var messages: [ChatMessage] = []
    @Published var thinkingSteps: [ThinkingStep] = []
    @Published var attachments: [FileAttachment] = []
    @Published var pendingPrompt: ConfirmationPrompt?
    @Published var isReplying: Bool = false

    private let messageStore = JsonStore<ChatMessage>(fileName: "chat_messages")
    private let attachmentStore = JsonStore<FileAttachment>(fileName: "chat_attachments")

    // 模型管理器由 App 入口注入；对话状态通过它发起推理请求。
    weak var modelManager: ModelManager?
    weak var browserController: BrowserController?

    init() {
        messages = messageStore.load()
        attachments = attachmentStore.load()
    }

    func send(_ text: String) {
        let userMessage = ChatMessage(role: .user, content: text)
        messages.append(userMessage)
        persistMessages()

        let placeholder = ChatMessage(role: .assistant, content: "")
        messages.append(placeholder)
        persistMessages()

        startThinking(for: text)

        let attachmentTexts = attachments.map { attachment in
            attachment.extractedText
        }
        let browserContext = browserController?.browserSummary() ?? ""
        let request = ModelRequest(
            prompt: text,
            history: trimmedHistory(),
            attachmentTexts: attachmentTexts,
            browserContext: browserContext
        )

        guard let manager = modelManager else {
            finishThinking()
            setAssistantReply("模型管理器尚未初始化，请重新打开应用。")
            return
        }

        manager.reply(for: request) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let reply):
                self.finishThinking()
                self.setAssistantReply(reply.text)
            case .failure:
                self.finishThinking()
                self.setAssistantReply("本地模型暂不可用，请导入并加载 Core ML 模型后再试。")
            }
        }
    }

    // 读取快捷指令 / Siri 唤起时传入的待处理指令；读取后清除队列。
    func consumePendingCommand() -> String? {
        guard let pending = UserDefaults.standard.string(forKey: Self.pendingCommandKey), !pending.isEmpty else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: Self.pendingCommandKey)
        return pending
    }

    // 模型完整回复写入最后一条 assistant 消息，围栏代码段拆成代码卡片。
    func setAssistantReply(_ text: String) {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else {
            return
        }
        let result = CodeBlockParser.parse(text)
        messages[index].content = result.plainText
        messages[index].codeBlocks = result.blocks
        persistMessages()
    }

    // 流式片段追加到最后一条 assistant 消息；每次追加后重新解析代码围栏。
    func appendToLastAssistant(_ fragment: String) {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else {
            return
        }
        messages[index].content += fragment
        let result = CodeBlockParser.parse(messages[index].content)
        messages[index].codeBlocks = result.blocks
        persistMessages()
    }

    func clear() {
        messages.removeAll()
        attachments.removeAll()
        thinkingSteps.removeAll()
        pendingPrompt = nil
        persistMessages()
        persistAttachments()
    }

    // MARK: 思考步骤编排

    private func startThinking(for text: String) {
        thinkingSteps.removeAll()
        isReplying = true

        let analyze = ThinkingStep(title: "分析需求", detail: text, status: .running)
        let plan = ThinkingStep(title: "规划执行步骤", detail: "判断是否需要浏览网页、调用模板或生成代码。", status: .pending)
        let respond = ThinkingStep(title: "组织回答", detail: "整理文字与代码片段，准备上屏。", status: .pending)
        thinkingSteps.append(analyze)
        thinkingSteps.append(plan)
        thinkingSteps.append(respond)
    }

    private func finishThinking() {
        for index in thinkingSteps.indices {
            thinkingSteps[index].status = .completed
        }
        isReplying = false
    }

    // MARK: 附件

    func addAttachment(url: URL) {
        let text = TextFileParser.parse(url: url)
        var size: Int64 = 0
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let fileSize = values.fileSize {
            size = Int64(fileSize)
        }
        let attachment = FileAttachment(
            fileName: url.lastPathComponent,
            fileExtension: url.pathExtension,
            localPath: url.path,
            extractedText: text,
            byteCount: size
        )
        attachments.append(attachment)
        persistAttachments()
    }

    func removeAttachment(id: UUID) {
        attachments.removeAll { $0.id == id }
        persistAttachments()
    }

    // 上下文精简：超长历史只保留最近若干轮，降低模型上下文占用；用完释放临时文本。
    func trimmedHistory(limit: Int = 12) -> [ChatMessage] {
        guard messages.count > limit else {
            return messages
        }
        let start = messages.count - limit
        return Array(messages[start...])
    }

    private func persistMessages() {
        messageStore.save(messages)
    }

    private func persistAttachments() {
        attachmentStore.save(attachments)
    }
}
