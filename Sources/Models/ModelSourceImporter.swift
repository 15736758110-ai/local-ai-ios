import Foundation

// Hugging Face 模型仓库地址解析、清单读取与 Core ML 文件筛选。
// 该入口只负责把仓库内的模型包、权重和分词器文件下载到本机 Models 目录；
// 是否能作为对话 LLM 加载，仍由 ModelManager 的 inputIds/logits 特征与本地分词器检查决定。
enum ModelSourceImporter {
    struct ResolvedSource {
        let owner: String
        let repo: String
        let subpath: String?
    }

    struct Entry: Decodable {
        let type: String
        let path: String
        let size: Int64?
    }

    private static let tokenizerFileNames: Set<String> = [
        "tokenizer.json",
        "tokenizer_config.json",
        "tokenizer.model",
        "vocab.json",
        "merges.txt",
        "special_tokens_map.json",
        "added_tokens.json",
        "chat_template.jinja",
        "config.json",
        "generation_config.json"
    ]

    private static let excludedFileNames: Set<String> = [
        ".gitattributes",
        "readme.md",
        "license",
        "license.md",
        "model_card.md"
    ]

    static func resolve(_ source: String) -> ResolvedSource? {
        var raw = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            return nil
        }
        if !raw.contains("://") {
            raw = "https://huggingface.co/" + raw
        }
        guard let url = URL(string: raw), let host = url.host else {
            return nil
        }
        guard host == "huggingface.co" || host == "hf.co" else {
            return nil
        }
        let components = url.path.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
        guard components.count >= 2 else {
            return nil
        }
        let owner = components[0]
        let repo = components[1]
        var rest = Array(components.dropFirst(2))
        if rest.first == "tree" || rest.first == "resolve" {
            rest.removeFirst()
        }
        if rest.first == "main" {
            rest.removeFirst()
        }
        let subpath = rest.isEmpty ? nil : rest.joined(separator: "/")
        return ResolvedSource(owner: owner, repo: repo, subpath: subpath)
    }

    static func slug(from resolved: ResolvedSource) -> String {
        let raw = resolved.owner + "--" + resolved.repo
        let cleaned = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "-")
        return cleaned.isEmpty ? "downloaded-model" : cleaned
    }

    static func fetchEntries(resolved: ResolvedSource) async throws -> [Entry] {
        var path = "/api/models/\(resolved.owner)/\(resolved.repo)/tree/main"
        if let subpath = resolved.subpath, !subpath.isEmpty {
            guard let encoded = subpath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
                throw ModelSourceError.invalidURL
            }
            path += "/" + encoded
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "huggingface.co"
        components.path = path
        components.queryItems = [
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "blobs", value: "true")
        ]
        guard let url = components.url else {
            throw ModelSourceError.invalidURL
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ModelSourceError.repositoryUnavailable
        }
        do {
            return try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            throw ModelSourceError.invalidManifest
        }
    }

    static func shouldInclude(_ path: String) -> Bool {
        let components = path.split(separator: "/").map { String($0) }
        guard let lastComponent = components.last else {
            return false
        }
        if lastComponent.hasPrefix(".") {
            return false
        }
        let lowerName = lastComponent.lowercased()
        if Self.excludedFileNames.contains(lowerName) {
            return false
        }
        if Self.tokenizerFileNames.contains(lastComponent) {
            return true
        }
        let fileExtension = (lastComponent as NSString).pathExtension.lowercased()
        if fileExtension == "mlmodel" {
            return true
        }
        let insideCoreMLPackage = components.contains { component in
            component.hasSuffix(".mlpackage") || component.hasSuffix(".mlmodelc")
        }
        guard insideCoreMLPackage else {
            return false
        }
        let outsidePackageTextTypes: Set<String> = ["md", "txt", "gitattributes"]
        return !outsidePackageTextTypes.contains(fileExtension)
    }

    static func download(entry: Entry, resolved: ResolvedSource, baseDirectory: URL) async throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "huggingface.co"
        components.path = "/\(resolved.owner)/\(resolved.repo)/resolve/main/\(entry.path)"
        guard let url = components.url else {
            throw ModelSourceError.invalidURL
        }
        let (location, response) = try await URLSession.shared.download(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ModelSourceError.downloadFailed
        }
        let destination = baseDirectory.appendingPathComponent(entry.path)
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: location, to: destination)
        return destination
    }
}

enum ModelSourceError: Error, LocalizedError {
    case invalidURL
    case repositoryUnavailable
    case invalidManifest
    case missingModelArtifact
    case downloadFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "模型地址无效，请粘贴 Hugging Face 仓库地址或 owner/repo 格式"
        case .repositoryUnavailable:
            return "无法读取模型仓库：仓库不存在、需要登录，或当前网络无法访问"
        case .invalidManifest:
            return "模型仓库清单格式无效，无法识别可下载文件"
        case .missingModelArtifact:
            return "未找到 Core ML 模型文件；GGUF、ONNX、MLX 和纯语音识别模型不能用于当前对话链路"
        case .downloadFailed:
            return "模型文件下载失败，请检查网络后重试"
        }
    }
}
