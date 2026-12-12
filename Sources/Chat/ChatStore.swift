import Foundation
import Combine

// 对话记录状态：消息列表持久化到本机 JSON；维护思考步骤、附件清单与待确认弹窗。
final class ChatStore: ObservableObject {
    static let pendingCommandKey = "pending_command"

    @Published var messages: [ChatMessage] = []
    @Published var thinkingSteps: [ThinkingStep] = []
    @Published var attachments: [FileAttachment] = []
    @Published var pendingPrompt: ConfirmationPrompt?
    @Published var isReplying: Bool = false

    private let messageStore = JsonStore<ChatMessage>(fileName: "chat_messages")
    private let attachmentStore = JsonStore<FileAttachment>(fileName: "chat_attachments")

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
                self.setAssistantReply(reply)
                self.browserController?.perform(actions: reply.browserActions)
            case .failure:
                self.finishThinking()
                self.setAssistantReply("本地模型暂不可用，请导入并加载 Core ML 模型后再试。")
            }
        }
    }

    func consumePendingCommand() -> String? {
        guard let pending = UserDefaults.standard.string(forKey: Self.pendingCommandKey), !pending.isEmpty else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: Self.pendingCommandKey)
        return pending
    }

    func setAssistantReply(_ reply: ModelReply) {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else {
            return
        }
        let result = CodeBlockParser.parse(reply.text)
        messages[index].content = result.plainText
        messages[index].codeBlocks = reply.codeBlocks.isEmpty ? result.blocks : reply.codeBlocks
        persistMessages()
    }

    func setAssistantReply(_ text: String) {
        setAssistantReply(ModelReply(text: text))
    }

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
        guard let attachment = attachments.first(where: { $0.id == id }) else {
            return
        }
        MemoryManager.shared.releaseTemporaryText(key: attachment.localPath)
        attachments.removeAll { $0.id == id }
        persistAttachments()
    }

    func trimmedHistory(limit: Int = 12) -> [ChatMessage] {
        guard messages.count > limit else {
            return messages
        }
        let start = messages.count - limit
        return Array(messages[start...])
    }

    func releaseRemovedAttachmentCache() {
        for attachment in attachments {
            MemoryManager.shared.releaseTemporaryText(key: attachment.localPath)
        }
    }

    private func persistMessages() {
        messageStore.save(messages)
    }

    private func persistAttachments() {
        attachmentStore.save(attachments)
    }
}
