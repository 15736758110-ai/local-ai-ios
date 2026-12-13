//
//  CoreMLLoader.swift
//  local-ai-ios
//
//  Core ML 模型加载器：接管 .mlpackage / .mlmodel / .mlmodelc 的编译、加载、卸载与状态上报。
//  本文件只解决"模型能不能真正载入并驻留内存"，即 README 待接入第 1 条的前半段；
//  分词器与 prefill / decode 编排属于后半段，需按具体模型再补。
//

import Foundation
import CoreML

/// 模型加载状态。界面直接绑定这个枚举，不再笼统显示"未连接"。
enum CoreMLLoadState: String {
    case idle
    case loading
    case ready
    case failed

    var title: String {
        switch self {
        case .idle:
            return "未加载"
        case .loading:
            return "加载中"
        case .ready:
            return "已就绪"
        case .failed:
            return "加载失败"
        }
    }
}

/// 加载结果快照，供列表与详情页展示。
struct CoreMLModelInfo {
    var name: String = ""
    var path: String = ""
    var state: CoreMLLoadState = .idle
    var detail: String = ""
    var computeUnits: String = ""
    var inputNames: [String] = []
    var outputNames: [String] = []
    var fileSizeBytes: Int64 = 0

    var sizeText: String {
        if fileSizeBytes <= 0 {
            return "-"
        }
        let mb = Double(fileSizeBytes) / 1024.0 / 1024.0
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }
}

/// 单例加载器：同一时刻只驻留一个模型，切换时先卸载再加载，控制 RAM 峰值。
final class CoreMLLoader {

    static let shared = CoreMLLoader()

    private let workQueue = DispatchQueue(label: "com.localai.coreml.loader", qos: .userInitiated)
    private var model: MLModel?
    private var info = CoreMLModelInfo()

    private init() {}

    /// 当前状态快照。
    func currentInfo() -> CoreMLModelInfo {
        return info
    }

    /// 是否已有模型驻留内存。
    func isLoaded() -> Bool {
        return model != nil
    }

    /// 加载模型。.mlmodel / .mlpackage 会先编译成 .mlmodelc 再读，.mlmodelc 直接读。
    /// - Parameters:
    ///   - url: 模型文件或包路径
    ///   - preferNeuralEngine: true 走 CPU + 神经引擎（A15 更省电），false 走 CPU + GPU
    ///   - completion: 主线程回调最终状态
    func loadModel(at url: URL, preferNeuralEngine: Bool, completion: @escaping (CoreMLModelInfo) -> Void) {
        let targetPath = url.path
        let targetName = url.deletingPathExtension().lastPathComponent
        let unitsText = preferNeuralEngine ? "CPU + 神经引擎" : "CPU + GPU"
        let sizeBytes = CoreMLLoader.directorySize(at: url)

        info = CoreMLModelInfo(name: targetName, path: targetPath, state: .loading,
                               detail: "正在编译并加载", computeUnits: unitsText,
                               inputNames: [], outputNames: [], fileSizeBytes: sizeBytes)

        workQueue.async { [weak self] in
            guard let self = self else {
                return
            }
            var result = self.info
            do {
                let compiledURL = try CoreMLLoader.compiledModelURL(for: url)
                let configuration = MLModelConfiguration()
                if #available(iOS 13.0, *) {
                    configuration.computeUnits = preferNeuralEngine ? .cpuAndNeuralEngine : .cpuAndGPU
                }
                let loaded = try MLModel(contentsOf: compiledURL, configuration: configuration)
                let inputs = loaded.modelDescription.inputDescriptionsByName.keys.sorted()
                let outputs = loaded.modelDescription.outputDescriptionsByName.keys.sorted()

                self.model = loaded
                result.state = .ready
                result.inputNames = inputs
                result.outputNames = outputs
                if inputs.isEmpty && outputs.isEmpty {
                    result.detail = "已加载，但模型没有声明输入输出，可能不是对话模型"
                } else {
                    result.detail = "已加载：输入 \(inputs.count) 个，输出 \(outputs.count) 个"
                }
            } catch {
                self.model = nil
                result.state = .failed
                result.inputNames = []
                result.outputNames = []
                result.detail = CoreMLLoader.friendlyMessage(for: error)
            }
            self.info = result
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    /// 卸载模型，释放内存。
    func unload() {
        model = nil
        info = CoreMLModelInfo(name: info.name, path: info.path, state: .idle,
                               detail: "已卸载", computeUnits: info.computeUnits,
                               inputNames: [], outputNames: [],
                               fileSizeBytes: info.fileSizeBytes)
    }

    // MARK: - 内部工具

    private static func compiledModelURL(for url: URL) throws -> URL {
        if url.pathExtension.lowercased() == "mlmodelc" {
            return url
        }
        return try MLModel.compileModel(at: url)
    }

    private static func directorySize(at url: URL) -> Int64 {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return 0
        }
        if !isDirectory.boolValue {
            let attributes = try? manager.attributesOfItem(atPath: url.path)
            return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        if let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: keys) {
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: Set(keys))
                if values?.isRegularFile == true {
                    total += Int64(values?.fileSize ?? 0)
                }
            }
        }
        return total
    }

    private static func friendlyMessage(for error: Error) -> String {
        let text = error.localizedDescription
        let lower = text.lowercased()
        if lower.contains("memory") {
            return "内存不足：模型偏大，6GB 机型建议 2B 以下并开启 4bit 量化"
        }
        if lower.contains("no such file") || lower.contains("not found") {
            return "文件缺失：mlpackage 没下载完整（Manifest 或权重分片不全）"
        }
        return text
    }
}
