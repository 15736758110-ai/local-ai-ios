import Foundation
import Combine

// 对话记录状态：消息列表持久化到本机 JSON；模型推理与流式回答在后续版本接入。
final class ChatStore: ObservableObject {
    static let pendingCommandKey = "pending_command"

    @Published var messages: [ChatMessage] = []
    private let store = JsonStore<ChatMessage>(fileName: "chat_messages")

    init() {
        messages = store.load()
    }

    func send(_ text: String) {
        let userMessage = ChatMessage(role: .user, content: text)
        messages.append(userMessage)
        persist()

        let placeholder = ChatMessage(role: .assistant, content: "")
        messages.append(placeholder)
        persist()

        // TODO: 接入本机 Core ML 模型推理；当前离线兜底回复只用于骨架演示，不联网、不购买 token。
        // 模型结果分段流式追加到最后一条 assistant 消息，并用 setAssistantReply / appendToLastAssistant 拆分代码块。
        setAssistantReply(fallbackReply(for: text))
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
        persist()
    }

    // 流式片段追加到最后一条 assistant 消息；每次追加后重新解析代码围栏。
    func appendToLastAssistant(_ fragment: String) {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else {
            return
        }
        messages[index].content += fragment
        let result = CodeBlockParser.parse(messages[index].content)
        messages[index].codeBlocks = result.blocks
        persist()
    }

    func clear() {
        messages.removeAll()
        persist()
    }

    private func fallbackReply(for text: String) -> String {
        return "已收到：\(text)\n当前为离线兜底回复；导入并加载本机 Core ML 模型后，这里会显示模型生成的回答。代码工程可在模型/模板页拼装，下载任务在同一页面管理。"
    }

    private func persist() {
        store.save(messages)
    }
}
