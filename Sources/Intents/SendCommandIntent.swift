import AppIntents
import Foundation

// Siri / 快捷指令动作：把指令写入本机待处理队列，对话页打开后自动读取并发送。
struct SendCommandIntent: AppIntent {
    static var title: LocalizedStringResource = "发送对话指令"

    @Parameter(title: "指令")
    var command: String

    init() {}

    init(command: String) {
        self.command = command
    }

    func perform() async throws -> some IntentResult {
        let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCommand.isEmpty {
            UserDefaults.standard.set(trimmedCommand, forKey: ChatStore.pendingCommandKey)
        }
        return .result()
    }
}
