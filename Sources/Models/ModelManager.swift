import Foundation
import CoreML
import Combine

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

    private var loadedModel: MLModel?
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
        activeModelId = info.id
        loadError = nil
        isLoaded = false

        let modelURL = URL(fileURLWithPath: info.localPath)
        BackgroundQueue.run { () -> MLModel? in
            // 第一版加载 .mlmodelc 编译目录；.mlmodel 源文件需在 Mac 端编译后再放入目录。
            if FileManager.default.fileExists(atPath: modelURL.path) {
                return try MLModel(contentsOf: modelURL)
            }
            return nil
        } completion: { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let model):
                self.loadedModel = model
                self.isLoaded = model != nil
                if let loaded = model {
                    self.registerDescriptionBindings(model: loaded)
                } else {
                    self.loadError = "模型文件不存在或目录无效"
                }
            case .failure(let error):
                // 真实模型尚未提供时，本地占位状态保持可用；错误信息仅记录在界面上。
                self.loadError = error.localizedDescription
                self.isLoaded = false
            }
        }
    }

    func unloadModel() {
        loadedModel = nil
        activeModelId = nil
        isLoaded = false
        loadError = nil
        predictionError = nil
    }

    func switchModel(id: String) {
        loadModel(id: id)
    }

    func importModel(fileURL: URL) {
        _ = AppDirectories.copyFile(from: fileURL, to: AppDirectories.models)
        refreshModelList()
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

    // 模型是否具备 prediction 条件：已加载模型，且至少有一个可用文本输入和标量文本输出。
    var predictionReady: Bool {
        guard isLoaded else {
            return false
        }
        return mappedInputBindingCount > 0 && mappedOutputBindingCount > 0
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
        let files = AppDirectories.files(
            in: AppDirectories.models,
            extensions: ["mlmodel", "mlmodelc"]
        )
        let persisted = store.load()
        var result: [MLModelInfo] = []

        for file in files {
            let displayName = file.deletingPathExtension().lastPathComponent
            let existing = persisted.first(where: { $0.fileName == file.lastPathComponent })
            let info = MLModelInfo(
                id: existing?.id ?? file.lastPathComponent,
                name: existing?.name ?? displayName,
                version: existing?.version ?? "1.0",
                fileSizeBytes: AppDirectories.fileSize(of: file),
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
        var predictionErrorText: String?
        BackgroundQueue.run { () -> ModelReply in
            let composed = request.composedPrompt()
            let replyText: String
            if let loaded = self.loadedModel {
                if self.predictionReady, let provider = self.featureProvider(from: self.preparedInputValues(for: request)) {
                    do {
                        let output = try loaded.prediction(from: provider)
                        let outputText = self.outputText(from: output)
                        if outputText.isEmpty {
                            predictionErrorText = "模型输出为空"
                            replyText = "模型已加载；当前骨架尚未接通 prediction 输入输出适配。\n\n当前问题：\(request.prompt)\n\n上下文长度：\(composed.count) 字符。"
                        } else {
                            replyText = outputText
                        }
                    } catch {
                        predictionErrorText = error.localizedDescription
                        replyText = "模型已加载；当前骨架尚未接通 prediction 输入输出适配。\n\n当前问题：\(request.prompt)\n\n上下文长度：\(composed.count) 字符。"
                    }
                } else {
                    replyText = "模型已加载；当前骨架尚未接通 prediction 输入输出适配。\n\n当前问题：\(request.prompt)\n\n上下文长度：\(composed.count) 字符。"
                }
            } else {
                replyText = "已收到本轮问题：\n\(request.prompt)\n\n当前为本地骨架兜底回复；接入并加载适配好的 Core ML 模型后，这里会返回模型生成的文字、代码和浏览器动作。\n\n组装后的上下文长度：\(composed.count) 字符。"
            }
            return self.makeReply(from: replyText)
        } completion: { [weak self] completedResult in
            guard let self = self else {
                completion(completedResult)
                return
            }
            self.predictionError = predictionErrorText
            completion(completedResult)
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
        let result = CodeBlockParser.parse(outputText)
        let actions = parseBrowserActions(plainText: result.plainText, blocks: result.blocks)
        return ModelReply(text: result.plainText, codeBlocks: result.blocks, browserActions: actions)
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
                    shouldDownload: item.shouldDownload ?? false
                )
                actions.append(action)
            }
        }
        return actions
    }

    // 浏览器动作 JSON 的轻量解码结构；不要求模型提供 id，动作 ID 由浏览器侧生成。
    private struct ActionJSON: Codable {
        let type: String?
        let url: String?
        let target: String?
        let selector: String?
        let shouldDownload: Bool?
    }

    // 流式回复入口：完整回复生成后，按行拆成片段交给界面追加，再回传结构化结果。
    // 真实逐 token 输出接入后，onFragment 会按模型返回的小片段持续回调。
    func replyStream(
        for request: ModelRequest,
        onFragment: @escaping (String) -> Void,
        completion: @escaping (Result<ModelReply, Error>) -> Void
    ) {
        reply(for: request) { result in
            if case .success(let reply) = result {
                for fragment in self.replyFragments(reply.text) {
                    onFragment(fragment)
                }
            }
            completion(result)
        }
    }

    // 兜底回复按行拆分片段；空行不触发界面追加。真实模型可替换为逐 token 切片。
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
