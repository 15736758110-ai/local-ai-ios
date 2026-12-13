import Foundation

// Hugging Face 模型仓库地址解析、清单读取与 Core ML 文件筛选。
// 该入口只负责把仓库内的模型包、权重和分词器文件下载到本机 Models 目录；
// 是否能作为对话 LLM 加载，仍由 ModelManager 的 inputIds/logits 特征与本地分词器检查决定。
enum ModelSourceImporter {
    struct ResolvedSource {
        let owner: String
        let repo: String
        let subpath: String?
        let host: String?
    }

    struct Entry: Decodable {
        let type: String
        let path: String
        let size: Int64?
    }

    private struct ModelMetadata: Decodable {
        let siblings: [Sibling]
    }

    private struct Sibling: Decodable {
        let rfilename: String
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 1800
        return URLSession(configuration: configuration)
    }()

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

    private static let hubHosts: [String] = ["huggingface.co", "hf-mirror.com"]

    private static func orderedHosts(for resolved: ResolvedSource) -> [String] {
        guard let host = resolved.host, hubHosts.contains(host) else {
            return hubHosts
        }
        return [host] + hubHosts.filter { $0 != host }
    }

    private static let excludedTaskKeywords: Set<String> = [
        "audioencoder",
        "melspectrogram",
        "whisper"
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
        guard host == "huggingface.co" || host == "hf.co" || host == "hf-mirror.com" else {
            return nil
        }
        let components = url.path.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
        guard components.count >= 2 else {
            return nil
        }
        let owner = components[0]
        let repo = components[1]
        // 深层文件或目录链接只用于识别 owner/repo；清单始终从仓库根目录读取，避免 Manifest.json 或不存在的子目录导致 404。
        return ResolvedSource(owner: owner, repo: repo, subpath: nil, host: url.host)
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

        var treeEntries: [Entry] = []
        var lastError: Error?
        for host in orderedHosts(for: resolved) {
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = path
            components.queryItems = [
                URLQueryItem(name: "recursive", value: "true"),
                URLQueryItem(name: "blobs", value: "true")
            ]
            guard let url = components.url else {
                throw ModelSourceError.invalidURL
            }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw ModelSourceError.repositoryUnavailable
                }
                do {
                    treeEntries = try JSONDecoder().decode([Entry].self, from: data)
                    break
                } catch {
                    throw ModelSourceError.invalidManifest
                }
            } catch {
                lastError = error
            }
        }

        let siblingEntries = await fetchSiblingEntries(resolved: resolved)
        var entries = treeEntries
        let existingPaths = Set(entries.map(\.path))
        entries.append(contentsOf: siblingEntries.filter { !existingPaths.contains($0.path) })

        guard !entries.isEmpty else {
            throw lastError ?? ModelSourceError.repositoryUnavailable
        }
        return entries
    }

    private static func fetchSiblingEntries(resolved: ResolvedSource) async -> [Entry] {
        for host in orderedHosts(for: resolved) {
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/api/models/\(resolved.owner)/\(resolved.repo)"
            guard let url = components.url else {
                continue
            }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    continue
                }
                let metadata = try JSONDecoder().decode(ModelMetadata.self, from: data)
                return metadata.siblings.map { Entry(type: "file", path: $0.rfilename, size: nil) }
            } catch {
                continue
            }
        }
        return []
    }

    static func shouldInclude(_ entry: Entry) -> Bool {
        guard entry.type != "directory" else {
            return false
        }
        return shouldInclude(entry.path)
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
        let lowerPath = path.lowercased()
        if Self.excludedTaskKeywords.contains(where: { lowerPath.contains($0) }) {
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

    static func containsModelArtifact(_ path: String) -> Bool {
        let extensionName = (path as NSString).pathExtension.lowercased()
        if path.hasSuffix(".mlpackage") || path.hasSuffix(".mlmodelc") || extensionName == "mlmodel" {
            return true
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
        return components.contains { $0.hasSuffix(".mlpackage") || $0.hasSuffix(".mlmodelc") }
    }

    static func orderedDownloadEntries(_ entries: [Entry]) -> [Entry] {
        entries.sorted { downloadRank($0.path) < downloadRank($1.path) }
    }

    private static func downloadRank(_ path: String) -> Int {
        let lowerPath = path.lowercased()
        let lastComponent = path.split(separator: "/").last.map(String.init) ?? path
        if lowerPath.hasSuffix("weight.bin") {
            return 0
        }
        if lowerPath.hasSuffix("model.mlmodel") || lowerPath.hasSuffix("manifest.json") {
            return 1
        }
        if tokenizerFileNames.contains(lastComponent) {
            return 2
        }
        return 3
    }

    static func download(entry: Entry, resolved: ResolvedSource, baseDirectory: URL) async throws -> URL {
        let destination = baseDirectory.appendingPathComponent(entry.path)
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var lastError: Error?
        for host in orderedHosts(for: resolved) {
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/\(resolved.owner)/\(resolved.repo)/resolve/main/\(entry.path)"
            guard let url = components.url else {
                throw ModelSourceError.invalidURL
            }
            do {
                let (location, response) = try await session.download(from: url)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw DownloadHTTPError(host: host, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                }
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: location, to: destination)
                if let expectedSize = entry.size,
                   AppDirectories.fileSize(of: destination) != expectedSize {
                    try FileManager.default.removeItem(at: destination)
                    throw ModelSourceError.partialFile
                }
                return destination
            } catch {
                lastError = error
            }
        }
        throw lastError ?? ModelSourceError.downloadFailed
    }

    private struct DownloadHTTPError: Error, LocalizedError {
        let host: String
        let status: Int

        var errorDescription: String? {
            return "模型文件下载失败：\(host) 返回 HTTP \(status)"
        }
    }
}

enum ModelSourceError: Error, LocalizedError {
    case invalidURL
    case repositoryUnavailable
    case invalidManifest
    case missingModelArtifact
    case partialFile
    case downloadFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "模型地址无效，请粘贴仓库主页或 owner/repo，不要粘贴单个 Manifest.json"
        case .repositoryUnavailable:
            return "无法读取模型仓库：仓库不存在、需要登录，或当前网络无法访问"
        case .invalidManifest:
            return "模型仓库清单格式无效，无法识别可下载文件"
        case .missingModelArtifact:
            return "未找到 Core ML 对话模型；GGUF、ONNX、MLX、MLC 和语音识别模型不能用于当前对话链路"
        case .partialFile:
            return "模型文件下载不完整，已清理损坏文件；请在稳定 Wi-Fi 下重试"
        case .downloadFailed:
            return "模型文件下载失败，请检查网络后重试"
        }
    }
}
