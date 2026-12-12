import Foundation

// 对话内发送的文件附件：第一版支持纯文本、代码、Markdown、JSON、CSV、TXT；
// 读取文本后分段送入上下文，用完释放内存。PDF / Word / 图片 / 压缩包不在第一版范围。
struct FileAttachment: Identifiable, Codable {
    let id: UUID
    var fileName: String
    var fileExtension: String
    var localPath: String
    var extractedText: String
    var byteCount: Int64
    var createdAt: Date

    init(id: UUID = UUID(), fileName: String, fileExtension: String, localPath: String, extractedText: String, byteCount: Int64, createdAt: Date = Date()) {
        self.id = id
        self.fileName = fileName
        self.fileExtension = fileExtension
        self.localPath = localPath
        self.extractedText = extractedText
        self.byteCount = max(0, byteCount)
        self.createdAt = createdAt
    }

    // 附件文本字符数；供上下文占用估算。
    var textCharacterCount: Int {
        return extractedText.count
    }

    // 附件文件名字符数；供附件清单占用与状态排查估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 附件扩展名字符数；供附件元信息占用估算。
    var fileExtensionCharacterCount: Int {
        return fileExtension.count
    }

    // 附件本机路径字符数；供附件清单上下文占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }
}

// 文件解析器：读取沙盒内文本类文件，按扩展名识别编码；超大文本截断到上限，避免占用过多内存。
enum TextFileParser {
    static let maxCharacters = 20_000

    static let supportedExtensions: [String] = [
        "txt", "md", "markdown", "json", "csv",
        "swift", "h", "m", "c", "cpp", "js", "ts", "py",
        "java", "kt", "xml", "plist", "yaml", "yml", "log"
    ]

    static func canParse(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return supportedExtensions.contains(ext)
    }

    // 支持解析的扩展名数量；供附件能力说明与状态排查展示。
    static var supportedExtensionCount: Int {
        return supportedExtensions.count
    }

    // 附件文本字符数：供编辑页与上下文占用估算；空附件返回 0。
    static func textCharacterCount(_ text: String) -> Int {
        return text.count
    }

    static func parse(url: URL) -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else {
            return ""
        }
        guard var text = String(data: data, encoding: .utf8) else {
            return ""
        }
        if text.count > maxCharacters {
            let end = text.index(text.startIndex, offsetBy: maxCharacters)
            text = String(text[..<end]) + "\n…（内容过长，已截断）"
        }
        MemoryManager.shared.releaseTemporaryText(key: url.path)
        MemoryManager.shared.cacheTemporaryText(key: url.path, value: text)
        return text
    }
}
