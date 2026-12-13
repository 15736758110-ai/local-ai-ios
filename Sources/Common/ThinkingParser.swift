import Foundation

// 模型思考标签解析：把 <think>...</think> 或 <thinking>...</thinking> 内的推理文字与最终正文分离。
// 标签尚未闭合时保留原始片段，避免流式输出中途误删模型正在生成的思考内容。
enum ThinkingParser {
    static func split(_ raw: String) -> (thinking: String?, body: String) {
        guard !raw.isEmpty else {
            return (nil, raw)
        }

        let pattern = "<think(?:ing)?>(.*?)</think(?:ing)?>"
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return (nil, raw)
        }

        var thinkingParts: [String] = []
        var body = raw
        let fullRange = NSRange(raw.startIndex..., in: raw)
        let matches = regex.matches(in: raw, range: fullRange)

        for match in matches.reversed() {
            guard match.numberOfRanges > 1 else {
                continue
            }
            let thinkingRange = match.range(at: 1)
            if let thinkingSwiftRange = Range(thinkingRange, in: raw) {
                let thinkingText = String(raw[thinkingSwiftRange])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !thinkingText.isEmpty {
                    thinkingParts.append(thinkingText)
                }
            }
            if let bodyRange = Range(match.range, in: raw) {
                body.removeSubrange(bodyRange)
            }
        }

        let thinking = thinkingParts.isEmpty ? nil : thinkingParts.joined(separator: "\n\n")
        return (thinking, body)
    }
}
