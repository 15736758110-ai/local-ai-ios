import Foundation

// 体积与下载速度的统一格式化；模型列表、模板列表、下载任务行复用同一套显示。
enum ByteFormat {
    static func bytes(_ value: Int64) -> String {
        let normalized = max(0, value)
        if normalized < 1024 {
            return "\(normalized) B"
        }
        let kilobytes = Double(normalized) / 1024.0
        if kilobytes < 1024 {
            return String(format: "%.1f KB", kilobytes)
        }
        let megabytes = kilobytes / 1024.0
        return String(format: "%.1f MB", megabytes)
    }

    static func speed(_ bytesPerSecond: Int64) -> String {
        return bytes(bytesPerSecond) + "/s"
    }

    // 字符数格式化：文本、代码、附件预览复用；按字符量显示 B / KB / MB。
    static func characters(_ count: Int) -> String {
        return bytes(Int64(max(0, count)))
    }

    // 体积单位分级数量；供格式化能力说明与状态排查展示。
    static var sizeUnitCount: Int {
        return 3
    }
}
