import Foundation

// 围栏代码块解析结果：正文去掉代码围栏，代码块单独成卡片交给代码区展示。
struct CodeBlockParseResult {
    let plainText: String
    let blocks: [CodeBlock]
}

// 把模型回复里的 ```语言 ... ``` 围栏代码段拆成 CodeBlock；
// 正文文本与代码块分离，便于聊天气泡展示和代码卡片复制 / 粘贴 / 编辑。
enum CodeBlockParser {
    static func parse(_ text: String) -> CodeBlockParseResult {
        var blocks: [CodeBlock] = []
        var plainParts: [String] = []

        let pattern = "```([^\\n]*)\\n([\\s\\S]*?)```"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return CodeBlockParseResult(plainText: text, blocks: [])
        }

        let fullRange = NSRange(text.startIndex..., in: text)
        var lastIndex = text.startIndex

        regex.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match = match else { return }
            guard let wholeRange = Range(match.range, in: text) else { return }

            if wholeRange.lowerBound > lastIndex {
                plainParts.append(String(text[lastIndex..<wholeRange.lowerBound]))
            }

            var language = ""
            if match.numberOfRanges > 1,
                let langRange = Range(match.range(at: 1), in: text) {
                language = String(text[langRange]).trimmingCharacters(in: .whitespaces)
            }

            var code = ""
            if match.numberOfRanges > 2,
                let codeRange = Range(match.range(at: 2), in: text) {
                code = String(text[codeRange])
            }

            let title = language.isEmpty ? "code" : language
            blocks.append(CodeBlock(language: language, code: code, title: title))
            lastIndex = wholeRange.upperBound
        }

        if lastIndex < text.endIndex {
            plainParts.append(String(text[lastIndex...]))
        }

        return CodeBlockParseResult(plainText: plainParts.joined(), blocks: blocks)
    }

    // 代码块总字符数：供上下文占用与代码卡片预览估算；无代码块返回 0。
    static func totalCharacterCount(_ blocks: [CodeBlock]) -> Int {
        var total = 0
        for block in blocks {
            total += block.code.count
        }
        return total
    }

    // 代码块使用的不同语言数量；供代码卡片分类展示估算。
    static func distinctLanguageCount(_ blocks: [CodeBlock]) -> Int {
        var languages: Set<String> = []
        for block in blocks {
            languages.insert(block.language)
        }
        return languages.count
    }
}
