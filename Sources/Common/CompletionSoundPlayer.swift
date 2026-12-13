import AudioToolbox
import Foundation

// 对话回复和下载任务完成提示音统一收口；1021 为系统 Bloom，音色比旧 Fanfare(1025) 更轻、更短促。
enum CompletionSoundPlayer {
    static func playIfEnabled() {
        let enabled = UserDefaults.standard.object(forKey: "completionSoundEnabled") as? Bool ?? true
        guard enabled else {
            return
        }
        AudioServicesPlaySystemSound(1021)
    }
}
