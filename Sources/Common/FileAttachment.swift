import Foundation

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
        self.byteCount = byteCount
        self.createdAt = createdAt
    }
}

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
