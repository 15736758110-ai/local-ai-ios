import Foundation

// 联网检索结果：标题、来源链接与摘要；模型只把摘要作为参考上下文，不直接复制网页原文。
struct WebSource: Identifiable, Codable {
    let id: UUID
    var title: String
    var urlString: String
    var snippet: String

    init(id: UUID = UUID(), title: String, urlString: String, snippet: String) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.snippet = snippet
    }

    var titleCharacterCount: Int {
        return title.count
    }

    var snippetCharacterCount: Int {
        return snippet.count
    }
}
