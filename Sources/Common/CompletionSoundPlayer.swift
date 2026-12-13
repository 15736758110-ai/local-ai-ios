import AudioToolbox
import Foundation

// 完成提示音选项：使用 iOS AudioToolbox 内置系统声音，避免随 App 打包额外音频资源。
struct CompletionSoundOption: Identifiable, Equatable {
    let id: Int
    let name: String
    let systemSoundID: UInt32

    var soundID: UInt32 {
        return systemSoundID
    }

    static let bloom = CompletionSoundOption(id: 1021, name: "Bloom · 轻快完成", systemSoundID: 1021)

    static let all: [CompletionSoundOption] = [
        bloom,
        CompletionSoundOption(id: 1025, name: "Fanfare · 号角提示", systemSoundID: 1025),
        CompletionSoundOption(id: 1003, name: "收到消息", systemSoundID: 1003),
        CompletionSoundOption(id: 1007, name: "锁屏轻响", systemSoundID: 1007),
        CompletionSoundOption(id: 1013, name: "轻弹 Flick", systemSoundID: 1013),
        CompletionSoundOption(id: 1015, name: "气泡弹出 Pop", systemSoundID: 1015),
        CompletionSoundOption(id: 1019, name: "滑过 Swish", systemSoundID: 1019),
        CompletionSoundOption(id: 1020, name: "音符提示", systemSoundID: 1020)
    ]

    static func option(for id: Int) -> CompletionSoundOption {
        guard let match = all.first(where: { $0.id == id }) else {
            return bloom
        }
        return match
    }
}

// 对话回复和下载任务完成提示音统一收口；设置页可选择系统提示音并即时试听。
enum CompletionSoundPlayer {
    static let soundIDKey = "completionSoundID"

    static func playIfEnabled() {
        let enabled = UserDefaults.standard.object(forKey: "completionSoundEnabled") as? Bool ?? true
        guard enabled else {
            return
        }
        let savedID = UserDefaults.standard.integer(forKey: soundIDKey)
        let option = CompletionSoundOption.option(for: savedID)
        play(soundID: option.soundID)
    }

    static func play(soundID: UInt32) {
        AudioServicesPlaySystemSound(soundID)
    }

    static func play(option: CompletionSoundOption) {
        play(soundID: option.soundID)
    }
}
