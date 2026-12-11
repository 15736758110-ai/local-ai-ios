import Foundation
import Combine

// 对话记录状态：消息列表持久化到本机 JSON；第一版先维护会话与消息追加，
// 模型推理与流式回答在后续版本接入。
final class ChatStore: ObservableObject {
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
        // TODO: 调用本机 Core ML 模型生成回答；需要浏览器操作时构造 BrowserAction 交给 BrowserController 执行；
        // 模型结果分段流式追加到最后一条 assistant 消息。
    }

    func clear() {
        messages.removeAll()
        persist()
    }

    private func persist() {
        store.save(messages)
    }
}
