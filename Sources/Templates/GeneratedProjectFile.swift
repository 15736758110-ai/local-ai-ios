import Foundation

// 模板拼装生成的单个工程文件：保存相对路径、代码内容和语言标识。
// 多文件工程生成时，由模板管理器按相对路径写入本机 Projects 目录。
struct GeneratedProjectFile: Identifiable, Codable {
    let id: UUID
    var relativePath: String
    var content: String
    var language: String

    init(
        id: UUID = UUID(),
        relativePath: String,
        content: String,
        language: String
    ) {
        self.id = id
        self.relativePath = relativePath
        self.content = content
        self.language = language.isEmpty ? "swift" : language
    }

    // 相对路径字符数；供生成工程文件清单占用估算。
    var pathCharacterCount: Int {
        return relativePath.count
    }

    // 文件内容字符数；供生成工程代码规模估算。
    var contentCharacterCount: Int {
        return content.count
    }

    // 语言标识字符数；供生成工程文件元信息占用估算。
    var languageCharacterCount: Int {
        return language.count
    }
}
