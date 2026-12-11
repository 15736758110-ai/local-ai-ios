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
}

// 模型管理协议：加载 / 卸载 / 切换。只驻留当前模型，不用即释放，控制 RAM。
protocol ModelManaging: ObservableObject {
    var installedModels: [MLModelInfo] { get }
    var activeModelId: String? { get }
    var isLoaded: Bool { get }

    func loadModel(id: String)
    func unloadModel()
    func switchModel(id: String)
    func importModel(fileURL: URL)
    func refreshModelList()
}

// 模型管理实现：扫描本机模型目录、导入文件、保存列表元数据；
// 加载时尝试用 MLModel(contentsOf:) 载入编译产物；推理接口在后续版本接入，当前只维护生命周期与内存驻留策略。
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
        // 加载新模型前先卸载旧模型，避免多个模型同时常驻内存。
        unloadModel()
        guard let info = installedModels.first(where: { $0.id == id }) else {
            return
        }
        activeModelId = info.id
        loadError = nil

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
                self.isLoaded = true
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
