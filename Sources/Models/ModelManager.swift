import Foundation
import CoreML
import Combine
import Generation
import Models
import Tokenizers
import SwiftLlama

private enum LocalModelError: Error, LocalizedError {
    case missingTokenizerDirectory
    case modelNotLoaded
    case busy
    case unsupportedBundle

    var errorDescription: String? {
        switch self {
        case .missingTokenizerDirectory:
            return "缺少与模型同目录的本地分词器文件夹（需包含 tokenizer.json 与 tokenizer_config.json）"
        case .modelNotLoaded:
            return "本地语言模型尚未加载完成"
        case .busy:
            return "本地模型正在生成，请等待本轮回复结束"
        case .unsupportedBundle:
            return "该模型为 ANEMLL 分块模型，需要专用 KV 缓存编排，当前对话链路暂不支持"
        }
    }
}

// 用户主动停止本轮生成；界面保留已收到的片段，不把它当作普通报错覆盖。
struct ReplyCancelled: Error, LocalizedError {
    init() {}

    var errorDescription: String? {
        return "已取消生成"
    }
}

// Core ML 模型描述（本机已安装模型文件）。
struct MLModelInfo: Identifiable, Codable {
    let id: String
    var name: String
    var version: String
    var fileSizeBytes: Int64
    var fileName: String
    var localPath: String
    var isEnabled: Bool

    // 模型名称字符数；供模型清单占用与状态排查估算。
    var nameCharacterCount: Int {
        return name.count
    }

    // 模型版本字符数；供模型清单元信息占用估算。
    var versionCharacterCount: Int {
        return version.count
    }

    // 模型文件名字符数；供模型清单元信息占用估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 模型本机路径字符数；供模型清单上下文占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }
}

// 模型管理协议：加载 / 卸载 / 切换；第一版预留推理请求入口。只驻留当前模型，不用即释放，控制 RAM。
protocol ModelManaging: ObservableObject {
    var installedModels: [MLModelInfo] { get }
    var activeModelId: String? { get }
    var isLoaded: Bool { get }

    func loadModel(id: String)
    func unloadModel()
    func switchModel(id: String)
    func importModel(fileURL: URL)
    func refreshModelList()
    func reply(for request: ModelRequest, completion: @escaping (Result<ModelReply, Error>) -> Void)
}

// 模型管理实现：扫描本机模型目录、导入文件、保存列表元数据；
// 加载时尝试用 MLModel(contentsOf:) 载入编译产物；推理接口在后续版本接入，当前只维护生命周期与内存驻留策略。
final class ModelManager: ObservableObject, ModelManaging {
    @Published var installedModels: [MLModelInfo] = []
    @Published var activeModelId: String?
    @Published var isLoaded: Bool = false
    @Published var loadError: String?
    @Published var predictionError: String?
    @Published var inputFeatureBindings: [MLFeatureBinding] = []
    @Published var outputFeatureBindings: [MLFeatureBinding] = []
    @Published var modelSourceURL: String = ""
    var hfBaseURL: String = ""
    @Published var isModelDownloading: Bool = false
    @Published var modelDownloadProgress: Double = 0
    @Published var modelDownloadStatus: String = ""
    @Published var modelDownloadError: String?
    @Published var modelImportError: String?
    @Published var modelImportStatus: String = ""

    private var modelDownloadTask: Task<Void, Never>?
    private var loadedModel: MLModel?
    private var llmModelBox: AnyObject?
    private var anemllEngineBox: AnyObject?
    private var ggufService: LlamaService?
    private var hasLLMLoaded: Bool = false
    private let generationLock = NSLock()
    private var generating = false
    private var replyCancelled = false
    private var generationTask: Task<Void, Never>?
    private(set) var budgetProfile = MemoryBudget.current
    var remoteStore: RemoteModelStore?
    private let store = JsonStore<MLModelInfo>(fileName: "installed_models")

    init() {
        refreshModelList()
    }

    func loadModel(id: String) {
        // 加载新模型前先卸载旧模型，避免多个模型同时常驻内存。
        unloadModel()
        guard let info = installedModels.first(where: { $0.id == id }) else {
            return
        }
        let ggufURL = URL(fileURLWithPath: info.localPath)
        if ggufURL.pathExtension.lowercased() == "gguf" {
            // GGUF 由 llama.cpp 以 mmap 方式加载，模型文件页可按需换入换出，
            // 不要求可用内存覆盖整个文件；只拦截明显超出设备物理内存的体积，
            // 避免把可以正常加载的中等规模模型挡在门外。
            let physicalBytes = Int64(ProcessInfo.processInfo.physicalMemory)
            guard info.fileSizeBytes > 0, info.fileSizeBytes <= physicalBytes * 3 / 4 else {
                loadError = "模型体积超出设备承载范围（文件 \(ByteFormat.bytes(info.fileSizeBytes))），暂不加载该 GGUF 模型"
                predictionError = loadError
                isLoaded = false
                return
            }
            let context = UInt32(max(512, min(8192, budgetProfile.contextTokens)))
            ggufService = LlamaService(modelUrl: ggufURL, config: LlamaConfig(batchSize: 512, maxTokenCount: context, useGPU: true))
            activeModelId = info.id
            loadError = nil
            predictionError = nil
            isLoaded = true
            return
        }
        if modelIsUnsupported(info) {
            guard MemoryBudget.canKeepLocalModel(requiredBytes: info.fileSizeBytes) else {
                loadError = "当前可用内存不足，暂不加载该模型"
                predictionError = loadError
                isLoaded = false
                return
            }
            activeModelId = info.id
            loadError = nil
            predictionError = nil
            isLoaded = false
            if #available(iOS 18.0, *) {
                loadAnemllModel(info: info)
            } else {
                loadError = "当前系统版本不支持 ANEMLL 状态化 Core ML 模型"
                predictionError = loadError
                isLoaded = false
            }
            return
        }
        guard MemoryBudget.canKeepLocalModel(requiredBytes: info.fileSizeBytes) else {
            loadError = "当前可用内存不足，暂不加载该模型"
            predictionError = loadError
            isLoaded = false
            return
        }
        activeModelId = info.id
        loadError = nil
        isLoaded = false

        let sourceURL = URL(fileURLWithPath: info.localPath)
        BackgroundQueue.run { () -> MLModel? in
            guard FileManager.default.fileExists(atPath: sourceURL.path) else {
                return nil
            }
            let compiledURL = try Self.compiledModelURL(for: sourceURL)
            return try MLModel(contentsOf: compiledURL)
        } completion: { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let model):
                guard let loaded = model else {
                    self.loadError = "模型文件不存在或目录无效"
                    self.isLoaded = false
                    return
                }
                self.loadedModel = loaded
                if self.isLanguageModel(loaded) {
                    if #available(iOS 18.0, *) {
                        self.attachLanguageModel(underlying: loaded, info: info)
                        return
                    }
                }
                self.isLoaded = true
                self.registerDescriptionBindings(model: loaded)
            case .failure(let error):
                // 真实模型尚未提供时，本地占位状态保持可用；错误信息仅记录在界面上。
                self.loadError = error.localizedDescription
                self.predictionError = error.localizedDescription
                self.isLoaded = false
            }
        }
    }

    func unloadModel() {
        loadedModel = nil
        llmModelBox = nil
        anemllEngineBox = nil
        ggufService = nil
        hasLLMLoaded = false
        activeModelId = nil
        isLoaded = false
        loadError = nil
        predictionError = nil
        endGeneration()
    }

    // 低内存或检索阶段释放模型对象；保留当前模型选择，回前台或下一轮请求时按需重载。
    func releaseModel() {
        loadedModel = nil
        llmModelBox = nil
        anemllEngineBox = nil
        ggufService = nil
        hasLLMLoaded = false
        isLoaded = false
        loadError = nil
        predictionError = nil
        endGeneration()
    }

    func releaseIdleLocalModel() {
        releaseModel()
    }

    func reloadIfNeeded() {
        guard let modelId = activeModelId, !isLoaded else {
            return
        }
        loadModel(id: modelId)
    }

    private func beginGeneration() -> Bool {
        generationLock.lock()
        defer {
            generationLock.unlock()
        }
        guard !generating else {
            return false
        }
        generating = true
        replyCancelled = false
        return true
    }

    private func endGeneration() {
        generationLock.lock()
        generating = false
        generationLock.unlock()
    }

    // 停止本轮回复：标记取消并取消当前任务；ANEMLL 在 token 边界立即停止，LLM 至少会丢弃迟到的最终结果。
    func cancelReply() {
        generationLock.lock()
        replyCancelled = true
        generationLock.unlock()
        generationTask?.cancel()
        remoteStore?.cancelRequest()
        if let service = ggufService { Task { await service.stopCompletion() } }
    }

    func switchModel(id: String) {
        loadModel(id: id)
    }

    func importModel(fileURL: URL) {
        modelImportError = nil
        modelImportStatus = ""

        // 文件提供器返回的是安全作用域 URL。不要在取得访问权之前调用
        // fileExists；iCloud/第三方提供器可能因此被误判为文件不存在。
        // copyFile 会在安全作用域和 NSFileCoordinator 内完成实际读取与复制。
        let extensionName = fileURL.pathExtension.lowercased()
        guard extensionName == "gguf" else {
            modelImportError = "只支持导入 .gguf 格式的模型文件，当前选择的是：\(fileURL.lastPathComponent)"
            return
        }

        // 数 GB 的 GGUF 复制或 iCloud 首次下载可能持续数分钟；
        // 先立即给出可见状态，避免界面长时间无反馈被误判为导入失败。
        let fileName = fileURL.lastPathComponent
        modelImportStatus = "正在导入 \(fileName)…大文件可能需要几分钟，请保持 App 在前台"

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let destination = try AppDirectories.copyFile(from: fileURL, to: AppDirectories.models)
                let copiedBytes = AppDirectories.fileSize(of: destination)
                DispatchQueue.main.async {
                    self.refreshModelList()
                    if copiedBytes > 0 {
                        self.modelImportError = nil
                        self.modelImportStatus = "导入完成：\(destination.lastPathComponent)（\(ByteFormat.bytes(copiedBytes))）"
                    } else {
                        self.modelImportStatus = ""
                        self.modelImportError = "导入失败（\(fileName)）：复制后的文件为空，请检查设备剩余存储空间后重试"
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.refreshModelList()
                    self.modelImportStatus = ""
                    self.modelImportError = "导入失败（\(fileName)）：\(error.localizedDescription)"
                }
            }
        }
    }

    // 从 Hugging Face 仓库地址直接下载模型包、权重和分词器；下载完成后刷新本机模型列表。
    func downloadModel(from source: String) {
        guard !isModelDownloading else { return }
        if let directURL = URL(string: source.trimmingCharacters(in: .whitespacesAndNewlines)), directURL.scheme?.hasPrefix("http") == true, directURL.pathExtension.lowercased() == "gguf" {
            downloadGGUF(from: directURL)
            return
        }
        guard let resolved = ModelSourceImporter.resolve(source) else {
            modelDownloadStatus = "下载失败"
            modelDownloadError = ModelSourceError.invalidURL.errorDescription
            return
        }
        modelDownloadTask?.cancel()
        isModelDownloading = true
        modelDownloadError = nil
        modelDownloadProgress = 0
        modelDownloadStatus = "正在读取模型清单…"

        modelDownloadTask = Task {
            do {
                let entries = try await ModelSourceImporter.fetchEntries(resolved: resolved, baseURL: hfBaseURL)
                let selected = ModelSourceImporter.orderedDownloadEntries(entries.filter { ModelSourceImporter.shouldInclude($0) })
                let hasModelArtifact = selected.contains { ModelSourceImporter.containsModelArtifact($0.path) }
                guard hasModelArtifact else {
                    throw ModelSourceError.missingModelArtifact
                }
                let baseDirectory = AppDirectories.models.appendingPathComponent(ModelSourceImporter.slug(from: resolved))
                try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
                let totalBytes = selected.reduce(Int64(0)) { total, entry in
                    total + max(0, entry.size ?? 0)
                }
                var downloadedBytes: Int64 = 0
                var downloadFailures: [Error] = []

                for entry in selected {
                    if Task.isCancelled {
                        throw ModelSourceError.downloadFailed
                    }
                    let destination = baseDirectory.appendingPathComponent(entry.path)
                    if let expectedSize = entry.size,
                       FileManager.default.fileExists(atPath: destination.path),
                       AppDirectories.fileSize(of: destination) == expectedSize {
                        downloadedBytes += expectedSize
                        continue
                    }
                    let entryName = URL(fileURLWithPath: entry.path).lastPathComponent
                    await MainActor.run {
                        self.modelDownloadStatus = "正在下载 \(entryName)"
                    }
                    do {
                        let downloadedDestination = try await ModelSourceImporter.download(
                            entry: entry,
                            resolved: resolved,
                            baseDirectory: baseDirectory,
                            baseURL: hfBaseURL
                        )
                        downloadedBytes += max(0, entry.size ?? AppDirectories.fileSize(of: downloadedDestination))
                    } catch {
                        downloadFailures.append(error)
                    }
                    let progress = totalBytes > 0 ? Double(downloadedBytes) / Double(totalBytes) : 0
                    await MainActor.run {
                        self.modelDownloadProgress = min(1, max(0, progress))
                    }
                }

                if !downloadFailures.isEmpty {
                    throw ModelSourceError.partialDownload(downloadFailures)
                }

                await MainActor.run {
                    self.refreshModelList()
                    var seenComponents = Set<String>()
                    var missingComponents: [String] = []
                    for model in self.installedModels {
                        for component in self.missingAnemllComponents(for: model) {
                            if !seenComponents.contains(component) {
                                seenComponents.insert(component)
                                missingComponents.append(component)
                            }
                        }
                    }
                    let missingTokenizer = self.installedModels.contains { !self.modelHasTokenizer(id: $0.id) }
                    if !missingComponents.isEmpty {
                        self.modelDownloadStatus = "下载完成，但缺少：\(missingComponents.joined(separator: "、"))"
                    } else if missingTokenizer {
                        self.modelDownloadStatus = "下载完成，但缺少分词器，暂不能对话"
                    } else {
                        self.modelDownloadStatus = "下载完成"
                    }
                    self.modelDownloadError = nil
                    self.isModelDownloading = false
                }
            } catch {
                await MainActor.run {
                    self.refreshModelList()
                    self.modelDownloadStatus = "下载失败"
                    self.modelDownloadError = error.localizedDescription
                    self.isModelDownloading = false
                }
            }
        }
    }

    private func downloadGGUF(from url: URL) {
        modelDownloadTask?.cancel()
        isModelDownloading = true
        modelDownloadProgress = 0
        modelDownloadStatus = "正在下载 GGUF 模型…"
        modelDownloadError = nil
        modelDownloadTask = Task {
            do {
                let (temporaryURL, response) = try await URLSession.shared.download(from: url)
                try Task.checkCancellation()
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { throw URLError(.badServerResponse) }
                let fileName = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
                guard fileName.lowercased().hasSuffix(".gguf") else { throw URLError(.unsupportedURL) }
                let destination = AppDirectories.models.appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: temporaryURL, to: destination)
                await MainActor.run {
                    self.refreshModelList()
                    self.modelDownloadProgress = 1
                    self.modelDownloadStatus = "GGUF 下载完成"
                    self.isModelDownloading = false
                }
            } catch {
                await MainActor.run {
                    self.modelDownloadStatus = "GGUF 下载失败"
                    self.modelDownloadError = error.localizedDescription
                    self.isModelDownloading = false
                }
            }
        }
    }

    func cancelModelDownload() {
        modelDownloadTask?.cancel()
        modelDownloadTask = nil
        isModelDownloading = false
    }

    private func modelHasTokenizer(id: String) -> Bool {
        guard let info = installedModels.first(where: { $0.id == id }) else {
            return false
        }
        let modelURL = URL(fileURLWithPath: info.localPath)
        return tokenizerDirectory(for: modelURL) != nil
    }

    // 启用或停用本机模型；停用后界面不允许加载该模型。
    func setModelEnabled(id: String, enabled: Bool) {
        guard let index = installedModels.firstIndex(where: { $0.id == id }) else {
            return
        }
        installedModels[index].isEnabled = enabled
        store.save(installedModels)
    }

    // 登记或更新模型输入特征映射；真实 Core ML prediction 接入后按特征名称对齐请求字段。
    func setInputBinding(featureName: String, featureType: String, isMapped: Bool, note: String) {
        upsertBinding(
            bindings: &inputFeatureBindings,
            featureName: featureName,
            featureType: featureType,
            isMapped: isMapped,
            note: note
        )
    }

    // 登记或更新模型输出特征映射；真实 Core ML prediction 接入后按特征名称对齐回复解析。
    func setOutputBinding(featureName: String, featureType: String, isMapped: Bool, note: String) {
        upsertBinding(
            bindings: &outputFeatureBindings,
            featureName: featureName,
            featureType: featureType,
            isMapped: isMapped,
            note: note
        )
    }

    private func upsertBinding(
        bindings: inout [MLFeatureBinding],
        featureName: String,
        featureType: String,
        isMapped: Bool,
        note: String
    ) {
        guard !featureName.isEmpty else {
            return
        }
        if let index = bindings.firstIndex(where: { record in
            record.featureName == featureName
        }) {
            bindings[index].featureType = featureType
            bindings[index].isMapped = isMapped
            bindings[index].mappingNote = note
        } else {
            bindings.append(
                MLFeatureBinding(
                    featureName: featureName,
                    featureType: featureType,
                    isMapped: isMapped,
                    mappingNote: note
                )
            )
        }
    }

    // 本机已安装模型数量；供模型分区角标展示。
    var installedModelCount: Int {
        return installedModels.count
    }

    // 已启用模型数量；供模型分区角标展示。
    var enabledModelCount: Int {
        var count = 0
        for model in installedModels {
            if model.isEnabled {
                count += 1
            }
        }
        return count
    }

    // 已停用模型数量；供模型分区角标展示。
    var disabledModelCount: Int {
        return installedModels.count - enabledModelCount
    }

    // 当前活动模型信息；供模型状态汇总属性复用。
    private var activeModel: MLModelInfo? {
        guard let id = activeModelId else {
            return nil
        }
        return installedModels.first(where: { $0.id == id })
    }

    // 当前活动模型名称字符数；无活动模型返回 0；供模型状态排查估算。
    var activeModelNameCharacterCount: Int {
        return activeModel?.nameCharacterCount ?? 0
    }

    // 已加载模型数量；同一时刻只驻留一个模型，未加载返回 0。
    var loadedModelCount: Int {
        return isLoaded ? 1 : 0
    }

    // 本机模型文件总字节数；供模型目录存储占用汇总展示。
    var totalModelByteCount: Int64 {
        var total: Int64 = 0
        for model in installedModels {
            total += model.fileSizeBytes
        }
        return total
    }

    // 模型加载错误字符数；无错误返回 0；供模型状态排查估算。
    var loadErrorCharacterCount: Int {
        return loadError?.count ?? 0
    }

    // 预测错误字符数；无错误返回 0；供 Core ML 适配状态排查估算。
    var predictionErrorCharacterCount: Int {
        return predictionError?.count ?? 0
    }

    // 输入特征映射数量；供 Core ML 适配进度展示。
    var inputBindingCount: Int {
        return inputFeatureBindings.count
    }

    // 输出特征映射数量；供 Core ML 适配进度展示。
    var outputBindingCount: Int {
        return outputFeatureBindings.count
    }

    // 已映射输入特征数量；供判断模型输入字段是否对齐完成。
    var mappedInputBindingCount: Int {
        var count = 0
        for binding in inputFeatureBindings {
            if binding.isMapped {
                count += 1
            }
        }
        return count
    }

    // 已映射输出特征数量；供判断模型输出字段是否对齐完成。
    var mappedOutputBindingCount: Int {
        var count = 0
        for binding in outputFeatureBindings {
            if binding.isMapped {
                count += 1
            }
        }
        return count
    }

    // 未映射输入特征数量；供模型适配缺口展示。
    var unmappedInputBindingCount: Int {
        return inputFeatureBindings.count - mappedInputBindingCount
    }

    // 未映射输出特征数量；供模型适配缺口展示。
    var unmappedOutputBindingCount: Int {
        return outputFeatureBindings.count - mappedOutputBindingCount
    }

    // 模型是否具备 prediction 条件：已加载 LLM 直接可推理；普通标量 Core ML 需输入输出映射完成。
    var predictionReady: Bool {
        guard isLoaded else {
            return false
        }
        return ggufService != nil || llmModelBox != nil || anemllEngineBox != nil || (mappedInputBindingCount > 0 && mappedOutputBindingCount > 0)
    }

    // 根据 Core ML 描述判断是否为带 inputIds/logits 的自回归语言模型，避免把普通图像/分类模型交给 LLM 加载器。
    private func isLanguageModel(_ model: MLModel) -> Bool {
        let description = model.modelDescription
        let hasInputIds = description.inputDescriptionsByName["inputIds"] != nil
        let hasLogits = description.outputDescriptionsByName["logits"] != nil
        return hasInputIds && hasLogits
    }

    // ANEMLL 拆包模型的本地目录识别：embeddings、FFN/Transformer 分块和 LM Head 不能作为三个独立聊天模型加载。
    private func compiledModelDirectories(in directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var result: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  item.pathExtension.lowercased() == "mlmodelc" else {
                continue
            }
            result.append(item)
        }
        return result.sorted { $0.path < $1.path }
    }

    private func anemllNamedDirectories(in directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var result: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  anemllComponentName(item.lastPathComponent) else {
                continue
            }
            result.append(item)
        }
        return result.sorted { $0.path < $1.path }
    }

    private func anemllComponentDirectoryNames(in directory: URL) -> [String] {
        let compiled = compiledModelDirectories(in: directory).map { $0.lastPathComponent.lowercased() }
        let named = anemllNamedDirectories(in: directory).map { $0.lastPathComponent.lowercased() }
        return Array(Set(compiled + named)).sorted()
    }

    private func isAnemllBundleDirectory(_ directory: URL) -> Bool {
        let names = anemllComponentDirectoryNames(in: directory)
        return names.contains { anemllComponentName($0) }
    }

    private func anemllComponentName(_ name: String) -> Bool {
        let lowerName = name.lowercased()
        if lowerName.contains("embedding") || lowerName.contains("embed") {
            return true
        }
        if lowerName.contains("lm_head") || lowerName.contains("lmhead") || lowerName.hasSuffix("_head.mlmodelc") {
            return true
        }
        return lowerName.contains("ffn") || lowerName.contains("chunk") || lowerName.contains("transformer")
    }

    // 下载仓库通常位于 Models/<repo-slug>/ 下；按 Models 下第一层目录归组，避免嵌套布局里把同一个 ANEMLL 包拆成多条记录。
    private func bundleRoot(for file: URL) -> URL {
        let modelsURL = AppDirectories.models
        let modelsPath = modelsURL.path
        let filePath = file.path
        guard filePath.hasPrefix(modelsPath) else {
            return file.deletingLastPathComponent()
        }
        var relative = String(filePath.dropFirst(modelsPath.count))
        if relative.hasPrefix("/") {
            relative.removeFirst()
        }
        let parts = relative.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
        guard let firstPart = parts.first, parts.count > 1 else {
            return modelsURL
        }
        return modelsURL.appendingPathComponent(firstPart)
    }

    private func anemllBundleDirectory(for info: MLModelInfo) -> URL {
        let url = URL(fileURLWithPath: info.localPath)
        return bundleRoot(for: url)
    }

    func modelIsUnsupported(_ info: MLModelInfo) -> Bool {
        let url = URL(fileURLWithPath: info.localPath)
        let root = bundleRoot(for: url)
        return isAnemllBundleDirectory(root) || isAnemllBundleDirectory(url) || isAnemllBundleDirectory(url.deletingLastPathComponent())
    }

    // 返回 ANEMLL 编排包缺失的组件名称；普通模型或完整包返回空数组。
    func missingAnemllComponents(for info: MLModelInfo) -> [String] {
        guard modelIsUnsupported(info) else {
            return []
        }
        let directory = anemllBundleDirectory(for: info)
        let names = anemllComponentDirectoryNames(in: directory)
        var missing: [String] = []
        if !names.contains(where: { $0.contains("embedding") || $0.contains("embed") }) {
            missing.append("embedding")
        }
        if !names.contains(where: { $0.contains("ffn") || $0.contains("chunk") || $0.contains("transformer") }) {
            missing.append("FFN/Transformer")
        }
        if !names.contains(where: { $0.contains("lm_head") || $0.contains("lmhead") || $0.hasSuffix("_head.mlmodelc") }) {
            missing.append("LM Head")
        }
        if !modelHasTokenizer(id: info.id) {
            missing.append("分词器")
        }
        return missing
    }

    // 编译未编译的 Core ML 源文件；已编译目录直接返回。
    private static func compiledModelURL(for source: URL) throws -> URL {
        let extensionName = source.pathExtension.lowercased()
        guard extensionName != "mlmodelc" else {
            return source
        }
        return try MLModel.compileModel(at: source)
    }

    // 查找同模型旁边的本地分词器目录；目录内必须包含 tokenizer.json，避免首次推理再联网回 Hugging Face。
    // 兼容 HF 仓库把 tokenizer.json 与 tokenizer_config.json 松散放在模型目录旁边的布局。
    private func tokenizerDirectory(for modelURL: URL) -> URL? {
        let manager = FileManager.default
        if let directDirectory = firstTokenizerDirectory(in: modelURL) {
            return directDirectory
        }
        var current: URL? = modelURL
        while let candidate = current {
            let baseName = candidate.deletingPathExtension().lastPathComponent
            let candidates = [
                candidate.appendingPathComponent(baseName + "-tokenizer"),
                candidate.appendingPathComponent("tokenizer"),
                candidate
            ]
            for directory in candidates {
                var isDirectory: ObjCBool = false
                guard manager.fileExists(atPath: directory.path, isDirectory: &isDirectory) else {
                    continue
                }
                guard isDirectory.boolValue else {
                    continue
                }
                if let tokenizerDirectory = firstTokenizerDirectory(in: directory) {
                    return tokenizerDirectory
                }
            }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path {
                break
            }
            current = parent
        }
        return nil
    }

    private func firstTokenizerDirectory(in directory: URL) -> URL? {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }

        let directDataFile = directory.appendingPathComponent("tokenizer.json")
        let directConfigFile = directory.appendingPathComponent("tokenizer_config.json")
        if manager.fileExists(atPath: directDataFile.path),
           manager.fileExists(atPath: directConfigFile.path) {
            return directory
        }

        guard let enumerator = manager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        var matches: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            var childDirectory: ObjCBool = false
            guard manager.fileExists(atPath: item.path, isDirectory: &childDirectory), childDirectory.boolValue else {
                continue
            }
            let dataFile = item.appendingPathComponent("tokenizer.json")
            let configFile = item.appendingPathComponent("tokenizer_config.json")
            if manager.fileExists(atPath: dataFile.path),
               manager.fileExists(atPath: configFile.path) {
                matches.append(item)
            }
        }
        return matches.sorted { $0.path < $1.path }.first
    }

    private func modelByteCount(for url: URL) -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return AppDirectories.fileSize(of: url)
        }
        let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        var total: Int64 = 0
        while let item = enumerator?.nextObject() as? URL {
            if let values = try? item.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    // 模型包目录本身作为加载入口；包内编译产物或 ANEMLL 分片目录内的 model.mlmodel 不再单独登记，避免同一模型出现多条记录。
    private func isNestedCoreMLArtifact(_ url: URL) -> Bool {
        let components = url.path.split(separator: "/").map { String($0) }
        let ancestorComponents = components.dropLast()
        let insidePackage = ancestorComponents.contains { component in
            component.hasSuffix(".mlpackage") || component.hasSuffix(".mlmodelc")
        }
        let insideAnemllComponent = ancestorComponents.contains { component in
            anemllComponentName(component)
        }
        return insidePackage || insideAnemllComponent
    }

    // 读取模型描述并自动登记特征；字符串输入、字符串/整数/浮点标量输出先标记为可用映射。
    private func registerDescriptionBindings(model: MLModel) {
        inputFeatureBindings = []
        outputFeatureBindings = []
        let description = model.modelDescription
        for (featureName, featureDescription) in description.inputDescriptionsByName {
            let featureType = featureTypeLabel(featureDescription.type)
            let isMapped = featureDescription.type == .string
            let note = isMapped ? "模型描述自动登记的文本输入" : "该输入类型需结合具体模型适配"
            setInputBinding(featureName: featureName, featureType: featureType, isMapped: isMapped, note: note)
        }
        for (featureName, featureDescription) in description.outputDescriptionsByName {
            let featureType = featureTypeLabel(featureDescription.type)
            let mappedTypes: [MLFeatureType] = [.string, .int64, .double]
            let isMapped = mappedTypes.contains(featureDescription.type)
            let note = isMapped ? "模型描述自动登记的标量文本输出" : "该输出类型需结合具体模型适配"
            setOutputBinding(featureName: featureName, featureType: featureType, isMapped: isMapped, note: note)
        }
    }

    // 加载 ANEMLL 拆分 Core ML 模型；embeddings、FFN 分块和 LM Head 由 AnemllLocalEngine 按顺序编排。
    @available(iOS 18.0, *)
    private func loadAnemllModel(info: MLModelInfo) {
        anemllEngineBox = nil
        llmModelBox = nil
        loadedModel = nil
        hasLLMLoaded = false
        let sourceURL = anemllBundleDirectory(for: info)

        Task.detached { [weak self] in
            guard let self = self else {
                return
            }
            do {
                let engine = try await AnemllLocalEngine.load(directory: sourceURL)
                await MainActor.run {
                    self.anemllEngineBox = engine
                    self.llmModelBox = nil
                    self.loadedModel = nil
                    self.hasLLMLoaded = false
                    self.isLoaded = true
                    self.loadError = nil
                    self.predictionError = nil
                }
            } catch {
                await MainActor.run {
                    self.anemllEngineBox = nil
                    self.loadError = error.localizedDescription
                    self.predictionError = error.localizedDescription
                    self.isLoaded = false
                    self.hasLLMLoaded = false
                }
            }
        }
    }

    // 把已编译的 MLModel 包装成可自回归生成的 LanguageModel；分词器只从本地目录读取。
    @available(iOS 18.0, *)
    private func attachLanguageModel(underlying model: MLModel, info: MLModelInfo) {
        Task.detached { [weak self] in
            guard let self = self else {
                return
            }
            do {
                let modelURL = URL(fileURLWithPath: info.localPath)
                guard let tokenizerURL = self.tokenizerDirectory(for: modelURL) else {
                    throw LocalModelError.missingTokenizerDirectory
                }
                let tokenizer = try await AutoTokenizer.from(modelFolder: tokenizerURL)
                let llm = LanguageModel(model: model, tokenizer: tokenizer)
                await MainActor.run {
                    self.llmModelBox = llm
                    self.loadedModel = nil
                    self.hasLLMLoaded = true
                    self.isLoaded = true
                    self.loadError = nil
                    self.predictionError = nil
                }
            } catch {
                await MainActor.run {
                    self.loadError = error.localizedDescription
                    self.predictionError = error.localizedDescription
                    self.isLoaded = false
                    self.hasLLMLoaded = false
                }
            }
        }
    }

    // Core ML 特征类型转成本机可读标签；未知类型归入 other，避免依赖新增枚举值。
    private func featureTypeLabel(_ featureType: MLFeatureType) -> String {
        switch featureType {
        case .string:
            return "string"
        case .int64:
            return "int64"
        case .double:
            return "double"
        case .multiArray:
            return "multiArray"
        case .dictionary:
            return "dictionary"
        case .image:
            return "image"
        case .sequence:
            return "sequence"
        case .state:
            return "state"
        case .invalid:
            return "invalid"
        @unknown default:
            return "other"
        }
    }

    // 全部输入特征名称总字符数；供模型适配上下文占用估算。
    var totalInputFeatureNameCharacterCount: Int {
        var total = 0
        for binding in inputFeatureBindings {
            total += binding.featureNameCharacterCount
        }
        return total
    }

    // 全部输出特征名称总字符数；供模型适配上下文占用估算。
    var totalOutputFeatureNameCharacterCount: Int {
        var total = 0
        for binding in outputFeatureBindings {
            total += binding.featureNameCharacterCount
        }
        return total
    }

    // 按已映射输入特征准备文本输入；真实 Core ML 接入后再转换为 MLFeatureProvider。
    func preparedInputValues(for request: ModelRequest) -> [String: String] {
        guard predictionReady else {
            return [:]
        }
        var values: [String: String] = [:]
        let composed = request.composedPrompt()
        for binding in inputFeatureBindings {
            if binding.isMapped {
                values[binding.featureName] = composed
            }
        }
        return values
    }

    // 已准备输入字段数量；供 prediction 适配进度展示。
    func preparedInputValueCount(for request: ModelRequest) -> Int {
        return preparedInputValues(for: request).count
    }

    // 已准备输入文本总字符数；供模型输入规模估算。
    func preparedInputValueCharacterCount(for request: ModelRequest) -> Int {
        var total = 0
        for (_, value) in preparedInputValues(for: request) {
            total += value.count
        }
        return total
    }

    func refreshModelList() {
        let files = AppDirectories.recursiveFiles(in: AppDirectories.models, extensions: ["gguf"])
        let persisted = store.load()
        var groupedBundles: [URL: [URL]] = [:]
        var standaloneFiles: [URL] = []

        // Models 根目录本身不能充当 ANEMLL 编排根目录：只要 Models 下任意子目录
        // 名字带 embedding/ffn 等关键字，直接导入到根目录的 GGUF 就会被错误吞进
        // 一个以根目录为 localPath 的记录，导致刚导入的模型在列表里消失、也无法加载。
        let modelsRoot = AppDirectories.models
        for file in files {
            let root = bundleRoot(for: file)
            if root != modelsRoot && isAnemllBundleDirectory(root) {
                groupedBundles[root, default: []].append(file)
            } else {
                standaloneFiles.append(file)
            }
        }

        var result: [MLModelInfo] = []
        for directory in groupedBundles.keys.sorted(by: { $0.path < $1.path }) {
            let children = groupedBundles[directory] ?? []
            let existing = persisted.first(where: { $0.localPath == directory.path })
                ?? persisted.first(where: { $0.fileName == directory.lastPathComponent })
            let size = children.reduce(Int64(0)) { total, file in
                total + modelByteCount(for: file)
            }
            let info = MLModelInfo(
                id: existing?.id ?? directory.lastPathComponent,
                name: existing?.name ?? directory.lastPathComponent,
                version: existing?.version ?? "1.0",
                fileSizeBytes: size,
                fileName: directory.lastPathComponent,
                localPath: directory.path,
                isEnabled: existing?.isEnabled ?? true
            )
            result.append(info)
        }

        for file in standaloneFiles.sorted(by: { $0.path < $1.path }) {
            let displayName = file.deletingPathExtension().lastPathComponent
            let existing = persisted.first(where: { $0.localPath == file.path })
                ?? persisted.first(where: { $0.fileName == file.lastPathComponent })
            let info = MLModelInfo(
                id: existing?.id ?? file.lastPathComponent,
                name: existing?.name ?? displayName,
                version: existing?.version ?? "1.0",
                fileSizeBytes: modelByteCount(for: file),
                fileName: file.lastPathComponent,
                localPath: file.path,
                isEnabled: existing?.isEnabled ?? true
            )
            result.append(info)
        }

        installedModels = result
        store.save(result)
    }

    // 最小推理入口：模型未加载或特征尚未适配时返回结构化兜底回复；适配完成后在此执行 prediction。
    // 输入仍对接已映射文本；输出支持字符串、整数和浮点标量，图像、数组、字典等待具体模型补充转换。
    func reply(for request: ModelRequest, completion: @escaping (Result<ModelReply, Error>) -> Void) {
        guard let service = ggufService else { completion(.failure(LocalModelError.modelNotLoaded)); return }
        let prompt = request.composedPrompt()
        Task {
            do {
                let messages = [
                    LlamaChatMessage(role: .system, content: "你是一个中文 AI 助手。请准确、清晰地回答用户。"),
                    LlamaChatMessage(role: .user, content: prompt)
                ]
                let stream = try await service.streamCompletion(of: messages, samplingConfig: LlamaSamplingConfig(temperature: 0.25, seed: UInt32.random(in: 1...UInt32.max)))
                var output = ""
                for try await fragment in stream { try Task.checkCancellation(); output += fragment }
                await MainActor.run { completion(.success(self.makeReply(from: output))) }
            } catch { await MainActor.run { completion(.failure(error)) } }
        }
    }
    // 把已映射的文本输入字典转成 Core ML 特征提供器；输入为空时不构造 provider。
    private func featureProvider(from values: [String: String]) -> MLFeatureProvider? {
        guard !values.isEmpty else {
            return nil
        }
        var rawValues: [String: Any] = [:]
        for (featureName, value) in values {
            rawValues[featureName] = value
        }
        return try? MLDictionaryFeatureProvider(dictionary: rawValues)
    }

    // 从输出特征提供器读取已映射特征；文本、整数和浮点标量转成回复文本，图像、数组和字典仍留待具体模型适配。
    private func outputText(from provider: MLFeatureProvider) -> String {
        var parts: [String] = []
        for binding in outputFeatureBindings where binding.isMapped {
            guard let featureValue = provider.featureValue(for: binding.featureName) else {
                continue
            }
            if let text = scalarOutputText(from: featureValue), !text.isEmpty {
                parts.append(text)
            }
        }
        return parts.joined(separator: "\n")
    }

    // 把 Core ML 标量输出转成普通文本；不支持的类型返回 nil，由调用方跳过。
    private func scalarOutputText(from featureValue: MLFeatureValue) -> String? {
        switch featureValue.type {
        case .string:
            let text = featureValue.stringValue
            return text.isEmpty ? nil : text
        case .int64:
            return String(featureValue.int64Value)
        case .double:
            return String(featureValue.doubleValue)
        default:
            return nil
        }
    }

    // 把模型输出文本解析为结构化回复；拆分正文、代码块，并从 JSON 动作块恢复浏览器指令。
    private func makeReply(from outputText: String) -> ModelReply {
        let split = ThinkingParser.split(outputText)
        let result = CodeBlockParser.parse(split.body)
        let actions = parseBrowserActions(plainText: result.plainText, blocks: result.blocks)
        return ModelReply(text: result.plainText, codeBlocks: result.blocks, browserActions: actions, thinking: split.thinking)
    }

    // 解析模型输出中的 JSON 浏览器动作；字段缺失或类型不合法时跳过，不让动作解析影响正文展示。
    private func parseBrowserActions(plainText: String, blocks: [CodeBlock]) -> [BrowserAction] {
        var candidates: [String] = []
        for block in blocks {
            let language = block.language.lowercased()
            let title = block.title.lowercased()
            if language == "json" || title == "json" {
                candidates.append(block.code)
            }
        }
        if candidates.isEmpty {
            candidates.append(plainText)
        }

        var actions: [BrowserAction] = []
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8) else {
                continue
            }
            guard let decoded = try? JSONDecoder().decode([ActionJSON].self, from: data) else {
                continue
            }
            for item in decoded {
                guard let rawType = item.type else {
                    continue
                }
                guard let actionType = BrowserAction.ActionType(rawValue: rawType) else {
                    continue
                }
                let target = item.target ?? item.selector
                let action = BrowserAction(
                    type: actionType,
                    url: item.url,
                    extractTarget: target,
                    payload: item.payload ?? item.text,
                    shouldDownload: item.shouldDownload ?? false
                )
                actions.append(action)
            }
        }
        if actions.isEmpty, let fallback = fallbackBrowserAction(in: plainText) {
            actions.append(fallback)
        }
        return actions
    }

    // 模型只返回 Markdown 普通链接时，从回复正文提取首个 http/https 地址，转为内置浏览器打开动作。
    private func fallbackBrowserAction(in text: String) -> BrowserAction? {
        let pattern = #"https?://[^\s\]\)\"'<>]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        let wholeRange = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: wholeRange),
              let matchRange = Range(match.range, in: text) else {
            return nil
        }
        var urlString = String(text[matchRange])
        urlString = urlString.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}>\"'"))
        guard let url = URL(string: urlString),
              let scheme = url.scheme, scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return BrowserAction(type: .open, url: urlString)
    }

    // 浏览器动作 JSON 的轻量解码结构；不要求模型提供 id，动作 ID 由浏览器侧生成。
    private struct ActionJSON: Codable {
        let type: String?
        let url: String?
        let target: String?
        let selector: String?
        let payload: String?
        let text: String?
        let shouldDownload: Bool?
    }

    // 流式回复入口：已加载 LLM 时走自回归生成；普通 Core ML 模型继续走原有标量预测兜底路径。
    func replyStream(
        for request: ModelRequest,
        onFragment: @escaping (String) -> Void,
        completion: @escaping (Result<ModelReply, Error>) -> Void
    ) {
        if let remote = remoteStore, remote.enabled, remote.isConfigured {
            sendRemoteReply(for: request, onFragment: onFragment, completion: completion)
            return
        }
        if #available(iOS 18.0, *), anemllEngineBox != nil {
            guard beginGeneration() else {
                completion(.failure(LocalModelError.busy))
                return
            }
            generateAnemll(for: request, onFragment: onFragment) { [weak self] result in
                self?.generationTask = nil
                self?.endGeneration()
                completion(result)
            }
            return
        }
        if #available(iOS 18.0, *) {
            if llmModelBox != nil {
                guard beginGeneration() else {
                    completion(.failure(LocalModelError.busy))
                    return
                }
                generateLLM(for: request, onFragment: onFragment) { [weak self] result in
                    self?.generationTask = nil
                    self?.endGeneration()
                    completion(result)
                }
                return
            }
        }
        reply(for: request) { result in
            if case .success(let reply) = result {
                for fragment in self.replyFragments(reply.text) {
                    onFragment(fragment)
                }
            }
            completion(result)
        }
    }

    // PS4 局域网模型：优先按 SSE 分片接收；后端忽略流式时，回退为整段 JSON。
    private func sendRemoteReply(
        for request: ModelRequest,
        onFragment: @escaping (String) -> Void,
        completion: @escaping (Result<ModelReply, Error>) -> Void
    ) {
        guard let remote = remoteStore else {
            completion(.failure(LocalModelError.modelNotLoaded))
            return
        }
        let messages = remoteMessages(for: request)
        remote.sendChat(messages: messages, onFragment: { piece in
            DispatchQueue.main.async {
                onFragment(piece)
            }
        }, completion: { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else {
                    return
                }
                switch result {
                case .success(let text):
                    completion(.success(self.makeReply(from: text)))
                case .failure(let error):
                    if error is CancellationError {
                        completion(.failure(ReplyCancelled()))
                    } else {
                        self.predictionError = error.localizedDescription
                        completion(.failure(error))
                    }
                }
            }
        })
    }

    // 组装远程 OpenAI 兼容消息：系统消息携带浏览器、下载、工程、检索与附件上下文，历史消息保留多轮对话。
    private func remoteMessages(for request: ModelRequest) -> [RemoteChatMessage] {
        var parts: [String] = []
        let browserContext = Self.remoteTrimmed(request.browserContext)
        if !browserContext.isEmpty {
            parts.append("浏览器上下文：\n\(browserContext)")
        }
        let downloadContext = Self.remoteTrimmed(request.downloadContext)
        if !downloadContext.isEmpty {
            parts.append("下载任务状态：\n\(downloadContext)")
        }
        let projectContext = Self.remoteTrimmed(request.projectContext)
        if !projectContext.isEmpty {
            parts.append("本机生成工程：\n\(projectContext)")
        }
        let webContext = Self.remoteTrimmed(request.webContext)
        if !webContext.isEmpty {
            parts.append("检索到的网页资料（仅供参考；资料不足时要明确说明，不要复制粘贴原文）：\n\(webContext)")
        }
        let attachments = request.attachmentTexts.map { Self.remoteTrimmed($0) }.filter { !$0.isEmpty }
        let limitedAttachments = Array(attachments.prefix(3))
        if !limitedAttachments.isEmpty {
            parts.append("附件内容：\n" + limitedAttachments.joined(separator: "\n---\n"))
        }
        parts.append("""
        Agent 智能浏览器协议：
        - 用户要求搜索网页、打开网站、查找并点击链接、填写网页、滚动或下载时，优先使用内置浏览器动作，不要只给操作教程。
        - 先基于真实浏览器上下文决定动作；页面未打开时先输出 open 或 navigate，随后提取正文和链接，再决定下一步。
        - 需要执行时，在回复中附加 browser-actions JSON 代码块，内容为 BrowserAction 数组；每项包含 type，可选 url、target、payload。动作类型仅允许 open、navigate、extractContent、clickLink、fillForm、submitForm、scroll、wait、goBack、downloadFile、finish。
        - 不得编造网页内容、链接、选择器或执行结果。每次收到浏览器执行结果后，结合最新页面上下文继续决策；没有动作时才给最终答复。
        - 表单提交可能产生外部影响，只有用户明确确认提交后才输出 submitForm；登录、验证码、付款、删除等交由用户处理或确认。
        - 网页播放仅在目标网页真实可访问且自身支持播放时进行；遇到限制时如实说明。
        """)
        if request.reasoningEnabled {
            parts.append("回答要求：先在 <think> 标签内写出简短推理，再在标签外给出最终回答。")
        } else {
            parts.append("回答要求：直接给出最终回答，不要输出 <think> 思考标签。")
        }

        var messages: [RemoteChatMessage] = []
        if !parts.isEmpty {
            messages.append(RemoteChatMessage(role: "system", content: parts.joined(separator: "\n\n")))
        }
        let history = Array(request.history.suffix(12))
        for message in history {
            let content = remoteHistoryContent(message)
            guard !content.isEmpty else {
                continue
            }
            let role: String
            switch message.role {
            case .user:
                role = "user"
            case .assistant:
                role = "assistant"
            case .system:
                role = "system"
            }
            messages.append(RemoteChatMessage(role: role, content: content))
        }
        messages.append(RemoteChatMessage(role: "user", content: Self.remoteTrimmed(request.prompt)))
        return messages
    }

    private func remoteHistoryContent(_ message: ChatMessage) -> String {
        if !message.content.isEmpty {
            return message.content
        }
        return message.codeBlocks.map { $0.title }.joined(separator: "、")
    }

    private static func remoteTrimmed(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Core ML LLM 自回归生成：分词、状态缓存、采样解码由 LanguageModel 内部完成；这里只把累计输出切片成界面片段。
    @available(iOS 18.0, *)
    private func generateLLM(
        for request: ModelRequest,
        onFragment: @escaping (String) -> Void,
        completion: @escaping (Result<ModelReply, Error>) -> Void
    ) {
        let task = Task.detached { [weak self] in
            guard let self = self else {
                return
            }
            let prompt = request.composedPrompt()
            var emitted = ""
            do {
                guard let llm = self.llmModelBox as? LanguageModel else {
                    throw LocalModelError.modelNotLoaded
                }
                var config = llm.defaultGenerationConfig
                // 按内存预算限定输出长度，避免长生成占用过多内存与 KV 缓存。
                config.maxNewTokens = min(max(config.maxNewTokens, 64), budgetProfile.maxNewTokens)
                config.doSample = false
                let fullText = try await llm.generate(config: config, prompt: prompt) { snapshot in
                    let previous = emitted
                    emitted = snapshot
                    guard snapshot.count > previous.count else {
                        return
                    }
                    let fragment = String(snapshot[previous.endIndex...])
                    DispatchQueue.main.async {
                        onFragment(fragment)
                    }
                }
                if Task.isCancelled {
                    throw CancellationError()
                }
                let reply = self.makeReply(from: fullText)
                DispatchQueue.main.async {
                    completion(.success(reply))
                }
            } catch {
                let reportedError: Error = (error is CancellationError || Task.isCancelled) ? ReplyCancelled() : error
                if !(reportedError is ReplyCancelled) {
                    await MainActor.run {
                        self.predictionError = reportedError.localizedDescription
                    }
                }
                DispatchQueue.main.async {
                    completion(.failure(reportedError))
                }
            }
        }
        generationTask = task
    }

    // ANEMLL 拆分模型逐 token 生成；KV 缓存、张量编组和 LM Head 选片在引擎内部完成。
    @available(iOS 18.0, *)
    private func generateAnemll(
        for request: ModelRequest,
        onFragment: @escaping (String) -> Void,
        completion: @escaping (Result<ModelReply, Error>) -> Void
    ) {
        let task = Task.detached { [weak self] in
            guard let self = self else {
                return
            }
            guard let engine = self.anemllEngineBox as? AnemllLocalEngine else {
                DispatchQueue.main.async {
                    completion(.failure(LocalModelError.modelNotLoaded))
                }
                return
            }
            let prompt = request.composedPrompt()
            do {
                let maxTokens = min(max(self.budgetProfile.maxNewTokens, 64), 256)
                let fullText = try engine.generate(prompt: prompt, maxTokens: maxTokens, shouldCancel: { self.isReplyCancelled() }) { fragment in
                    DispatchQueue.main.async {
                        onFragment(fragment)
                    }
                }
                if self.isReplyCancelled() || Task.isCancelled {
                    throw CancellationError()
                }
                let reply = self.makeReply(from: fullText)
                DispatchQueue.main.async {
                    completion(.success(reply))
                }
            } catch {
                let reportedError: Error = (error is CancellationError || self.isReplyCancelled() || Task.isCancelled) ? ReplyCancelled() : error
                if !(reportedError is ReplyCancelled) {
                    await MainActor.run {
                        self.predictionError = reportedError.localizedDescription
                    }
                }
                DispatchQueue.main.async {
                    completion(.failure(reportedError))
                }
            }
        }
        generationTask = task
    }

    private func isReplyCancelled() -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return replyCancelled
    }

    // 兜底回复按行拆分片段；空行不触发界面追加。普通模型仍可替换为逐 token 切片。
    private func replyFragments(_ text: String) -> [String] {
        let lines = text.components(separatedBy: .newlines)
        return lines.filter { !$0.isEmpty }
    }

    // 删除本机模型文件并移除列表；若是当前活动模型则先卸载释放内存。
    func removeModel(id: String) {
        guard let index = installedModels.firstIndex(where: { $0.id == id }) else {
            return
        }
        let info = installedModels[index]
        AppDirectories.removeFile(at: URL(fileURLWithPath: info.localPath))
        installedModels.remove(at: index)
        if activeModelId == id {
            unloadModel()
        }
        store.save(installedModels)
    }
}
