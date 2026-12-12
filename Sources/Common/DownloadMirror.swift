import Foundation

// 下载镜像条目：名称、代理前缀地址和启用状态；地址可在设置页编辑、复制、删除。
struct DownloadMirror: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var urlString: String
    var enabled: Bool

    init(id: UUID = UUID(), name: String, urlString: String, enabled: Bool) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.urlString = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        self.enabled = enabled
    }

    var isValid: Bool {
        guard let url = URL(string: urlString), let scheme = url.scheme, scheme == "http" || scheme == "https" else {
            return false
        }
        return url.host?.isEmpty == false
    }

    func mirrorPrefix(for originalURL: URL) -> String {
        let trimmedBase = urlString.hasSuffix("/") ? urlString : urlString + "/"
        return trimmedBase + originalURL.absoluteString
    }
}
