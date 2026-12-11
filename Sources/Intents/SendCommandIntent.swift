import Foundation
import AppIntents

// Siri 快捷指令：App 暴露一个可被快捷指令调用的动作，用于传递指令并唤起 App。
// 锁屏下只能传递简单指令；复杂对话与代码操作建议解锁后在 App 内完成。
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
        // TODO: 将指令写入共享指令队列，App 前台或后台唤醒后读取处理。
        return .result()
    }
}
