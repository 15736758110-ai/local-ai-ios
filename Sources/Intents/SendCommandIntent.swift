import Foundation
import AppIntents

// Siri 快捷指令：App 暴露一个可被快捷指令调用的动作，把指令写入本机队列；
// App 前台或后台唤醒后由 ChatStore 读取处理。锁屏下只能传递简单指令。
struct SendCommandIntent: AppIntent {
    static var title: LocalizedStringResource = "Send command to Local AI App"
    static var description: IntentDescription? = nil

    @Parameter(title: "Command")
    var command: String

    init() {}

    init(command: String) {
        self.command = command
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(command, forKey: ChatStore.pendingCommandKey)
        return .result()
    }
}
