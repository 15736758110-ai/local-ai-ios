import Foundation
import CoreML
import Combine

struct MLModelInfo: Identifiable, Codable {
    let id: String
    var name: String
    var version: String
    var fileSizeBytes: Int64
    var fileName: String
    var localPath: String
    var isEnabled: Bool
}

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

final class ModelManager: ObservableObject, ModelManaging {
    @Published var installedModels: [MLModelInfo] = []
    @Published var activeModelId: String?
    @Published var isLoaded: Bool = false
    @Published var loadError: String?

    private var loadedModel: MLModel?
    private let store = JsonStore<MLModelInfo>(fileName: "installed_models")

    init() {
        refreshModelList()
    }

    func loadModel(id: String) {
        unloadModel()
        guard let info = installedModels.first(where: { $0.id == id }) else {
            return
        }
        activeModelId = info.id
        loadError = nil

        let modelURL = URL(fileURLWithPath: info.localPath)
        BackgroundQueue.run { () -> MLModel? in
            if FileManager.default.fileExists(atPath: modelURL.path) {
                return try MLModel(contentsOf: modelURL)
            }
            return nil
        } completion: { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let model):
                self.loadedModel = model
                self.isLoaded = true
            case .failure(let error):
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
    }

    func switchModel(id: String) {
        loadModel(id: id)
    }

    func importModel(fileURL: URL) {
        _ = AppDirectories.copyFile(from: fileURL, to: AppDirectories.models)
        refreshModelList()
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

    func reply(for request: ModelRequest, completion: @escaping (Result<ModelReply, Error>) -> Void) {
        BackgroundQueue.run { () -> ModelReply in
            let composed = request.composedPrompt()
            let replyText = "已收到本轮问题：\n\(request.prompt)\n\n当前为本地骨架兜底回复；接入并加载适配好的 Core ML 模型后，这里会返回模型生成的文字、代码和浏览器动作。\n\n组装后的上下文长度：\(composed.count) 字符。"
            return ModelReply(text: replyText, codeBlocks: [], browserActions: [])
        } completion: { completedResult in
            completion(completedResult)
        }
    }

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
