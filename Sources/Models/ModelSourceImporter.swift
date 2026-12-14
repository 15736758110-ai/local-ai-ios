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
        var branch: String?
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

    private struct Endpoint {
        let scheme: String
        let host: String
        let pathPrefix: String
    }

    struct StageError: Error, LocalizedError {
        let stage: String
        let host: String
        let fileName: String?
        let statusCode: Int?
        let underlying: Error?

        var errorDescription: String? {
            var parts: [String] = [stage, host]
            if let statusCode = statusCode {
                parts.append("HTTP \(statusCode)")
            }
            if let fileName = fileName {
                parts.append(fileName)
            }
            var text = parts.joined(separator: " · ")
            if let underlying = underlying {
                text += "：\(underlying.localizedDescription)"
            }
            return text
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 1800
        return URLSession(configuration: configuration)
    }()

    private static func modelRequest(url: URL, acceptsJSON: Bool = true) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        let accept = acceptsJSON ? "application/json" : "application/octet-stream"
        request.setValue(accept, forHTTPHeaderField: "Accept")
        return request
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
        "generation_config.json",
        "meta.yaml",
        "meta.yml"
    ]

    private static let excludedFileNames: Set<String> = [
        ".gitattributes",
        "readme.md",
        "license",
        "license.md",
        "model_card.md"
    ]

    private static let hubHosts: [String] = ["hf-mirror.net", "hf-mirror.com", "huggingface.co"]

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
        guard host == "huggingface.co" || host == "hf.co" || host == "hf-mirror.net" || host == "hf-mirror.com" else {
            return nil
        }
        let components = url.path.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
        guard components.count >= 2 else {
            return nil
        }
        let owner = components[0]
        let repo = components[1]
        // 深层文件或目录链接只用于识别 owner/repo；清单始终从仓库根目录读取，避免 Manifest.json 或不存在的子目录导致 404。
        return ResolvedSource(owner: owner, repo: repo, subpath: nil, host: url.host, branch: nil)
    }

    static func slug(from resolved: ResolvedSource) -> String {
        let raw = resolved.owner + "--" + resolved.repo
        let cleaned = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "-")
        return cleaned.isEmpty ? "downloaded-model" : cleaned
    }

    static func fetchEntries(resolved: ResolvedSource, baseURL: String) async throws -> [Entry] {
        var resolvedSource = resolved
        let endpoints = endpoints(for: resolvedSource, baseURL: baseURL)
        let branches = ["main", "master"]
        var treeEntries: [Entry] = []
        var lastError: Error?

        treeLoop: for endpoint in endpoints {
            branchLoop: for branch in branches {
                let segments = ["api", "models", resolvedSource.owner, resolvedSource.repo, "tree", branch]
                guard let url = makeURL(endpoint: endpoint, segments: segments, queryItems: [
                    URLQueryItem(name: "recursive", value: "true")
                ]) else {
                    throw ModelSourceError.invalidURL
                }

                do {
                    let (data, response) = try await retryable {
                        try await session.data(for: modelRequest(url: url))
                    }
                    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        let status = (response as? HTTPURLResponse)?.statusCode
                        throw StageError(stage: "读取模型清单", host: endpoint.host, fileName: nil, statusCode: status, underlying: nil)
                    }
                    treeEntries = try JSONDecoder().decode([Entry].self, from: data)
                    resolvedSource.branch = branch
                    break treeLoop
                } catch {
                    lastError = wrapStageError(error, stage: "读取模型清单", endpoint: endpoint, fileName: nil)
                }
            }
        }

        let siblingEntries = await fetchSiblingEntries(resolved: resolvedSource, endpoints: endpoints)
        var entries = treeEntries
        let existingPaths = Set(entries.map(\.path))
        entries.append(contentsOf: siblingEntries.filter { !existingPaths.contains($0.path) })

        guard !entries.isEmpty else {
            throw lastError ?? ModelSourceError.repositoryUnavailable
        }
        return entries
    }

    private static func fetchSiblingEntries(resolved: ResolvedSource, endpoints: [Endpoint]) async -> [Entry] {
        for endpoint in endpoints {
            let segments = ["api", "models", resolved.owner, resolved.repo]
            guard let url = makeURL(endpoint: endpoint, segments: segments, queryItems: nil) else {
                continue
            }
            do {
                let (data, response) = try await retryable {
                    try await session.data(for: modelRequest(url: url))
                }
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

    // ANEMLL 导出会把一个模型拆成 embeddings、FFN/Transformer 分块和 LM Head；这些分块必须配合 KV 状态单独编排，
    // 不能按单文件 Core ML 对话模型加载。清单阶段先识别，避免继续下载完整权重后在模型页误显示为多个可加载模型。
    static func isChunkedAnemllModel(paths: [String]) -> Bool {
        let compiledNames = paths.compactMap { path -> String? in
            let components = path.split(separator: "/")
            guard let component = components.first(where: { $0.hasSuffix(".mlmodelc") }) else {
                return nil
            }
            return String(component).lowercased()
        }
        guard compiledNames.count >= 2 else {
            return false
        }
        let hasEmbedding = compiledNames.contains { $0.contains("embedding") || $0.contains("embed") }
        let hasLMHead = compiledNames.contains {
            $0.contains("lm_head") || $0.contains("lmhead") || $0.hasSuffix("_head.mlmodelc")
        }
        let hasTransformerChunk = compiledNames.contains {
            $0.contains("ffn") || $0.contains("chunk") || $0.contains("transformer")
        }
        return hasLMHead && (hasEmbedding || hasTransformerChunk)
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

    static func download(entry: Entry, resolved: ResolvedSource, baseDirectory: URL, baseURL: String) async throws -> URL {
        let destination = baseDirectory.appendingPathComponent(entry.path)
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let endpoints = endpoints(for: resolved, baseURL: baseURL)
        let fileName = URL(fileURLWithPath: entry.path).lastPathComponent
        var branchCandidates: [String] = []
        if let branch = resolved.branch {
            branchCandidates.append(branch)
        }
        branchCandidates.append("main")
        branchCandidates.append("master")
        var lastError: Error?

        downloadLoop: for endpoint in endpoints {
            var endpointBranches = Set<String>()
            branchLoop: for branch in branchCandidates {
                if endpointBranches.contains(branch) {
                    continue
                }
                endpointBranches.insert(branch)

                let fileSegments = entry.path.split(separator: "/").map(String.init)
                let segments = [resolved.owner, resolved.repo, "resolve", branch] + fileSegments
                guard let url = makeURL(endpoint: endpoint, segments: segments, queryItems: nil) else {
                    throw ModelSourceError.invalidURL
                }

                do {
                    let (location, response) = try await retryable {
                        try await session.download(for: modelRequest(url: url, acceptsJSON: false))
                    }
                    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        let status = (response as? HTTPURLResponse)?.statusCode
                        throw StageError(stage: "下载模型文件", host: endpoint.host, fileName: fileName, statusCode: status, underlying: nil)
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
                    lastError = wrapStageError(error, stage: "下载模型文件", endpoint: endpoint, fileName: fileName)
                }
            }
        }
        throw lastError ?? ModelSourceError.downloadFailed
    }

    private static func endpoints(for resolved: ResolvedSource, baseURL: String) -> [Endpoint] {
        var result: [Endpoint] = []
        let cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty, let url = URL(string: cleaned), let host = url.host, let scheme = url.scheme {
            let prefix = url.path == "/" ? "" : url.path
            result.append(Endpoint(scheme: scheme, host: host, pathPrefix: prefix))
        }

        for host in hubHosts {
            result.append(Endpoint(scheme: "https", host: host, pathPrefix: ""))
        }
        return result
    }

    private static func makeURL(endpoint: Endpoint, segments: [String], queryItems: [URLQueryItem]?) -> URL? {
        var components = URLComponents()
        components.scheme = endpoint.scheme
        components.host = endpoint.host
        let encodedSegments = segments.map { segment in
            segment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        }
        let prefix = endpoint.pathPrefix.hasSuffix("/") ? String(endpoint.pathPrefix.dropLast()) : endpoint.pathPrefix
        components.percentEncodedPath = prefix + "/" + encodedSegments.joined(separator: "/")
        components.queryItems = queryItems
        return components.url
    }

    private static func retryable<T>(_ operation: () async throws -> T) async throws -> T {
        var lastError: Error?
        for attempt in 1...2 {
            do {
                return try await operation()
            } catch {
                lastError = error
                if Task.isCancelled {
                    throw error
                }
                if attempt == 2 {
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        throw lastError ?? ModelSourceError.downloadFailed
    }

    private static func wrapStageError(_ error: Error, stage: String, endpoint: Endpoint, fileName: String?) -> Error {
        if let stageError = error as? StageError {
            return stageError
        }
        return StageError(stage: stage, host: endpoint.host, fileName: fileName, statusCode: nil, underlying: error)
    }
}

enum ModelSourceError: Error, LocalizedError {
    case invalidURL
    case repositoryUnavailable
    case invalidManifest
    case missingModelArtifact
    case unsupportedChunkedModel
    case partialFile
    case partialDownload([Error])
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
        case .unsupportedChunkedModel:
            return "该仓库是 ANEMLL 分块模型（embeddings、Transformer 分块、LM Head），需要专用 KV 缓存编排；当前对话链路暂不支持"
        case .partialFile:
            return "模型文件下载不完整，已清理损坏文件；请在稳定 Wi-Fi 下重试"
        case .partialDownload(let errors):
            var seenFileNames = Set<String>()
            var fileNames: [String] = []
            for error in errors {
                guard let fileName = (error as? ModelSourceImporter.StageError)?.fileName, !fileName.isEmpty,
                      !seenFileNames.contains(fileName) else {
                    continue
                }
                seenFileNames.insert(fileName)
                fileNames.append(fileName)
            }
            if fileNames.isEmpty {
                return "部分模型文件下载失败；已保留成功下载的文件，请在稳定 Wi-Fi 下重试"
            }
            return "部分模型文件下载失败：\(fileNames.joined(separator: "、"))；已保留成功下载的文件，请重试"
        case .downloadFailed:
            return "模型文件下载失败，请检查网络、自定义模型站地址后重试"
        }
    }
}
