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
    func reply(for request: ModelRequest, completion: @escaping (Result<ModelReply, Error>) -> Void) {
        BackgroundQueue.run { () -> ModelReply in
            let composed = request.composedPrompt()
            let replyText: String
            if let loaded = self.loadedModel {
                if self.predictionReady,
                   let provider = self.featureProvider(from: self.preparedInputValues(for: request)),
                   let output = try? loaded.prediction(from: provider) {
                    let generated = self.outputText(from: output)
                    if !generated.isEmpty {
                        replyText = generated
                    } else {
                        replyText = "模型已加载；当前骨架尚未接通 prediction 输入输出适配。\n\n当前问题：\(request.prompt)\n\n上下文长度：\(composed.count) 字符。"
                    }
                } else {
                    replyText = "模型已加载；当前骨架尚未接通 prediction 输入输出适配。\n\n当前问题：\(request.prompt)\n\n上下文长度：\(composed.count) 字符。"
                }
            } else {
                replyText = "已收到本轮问题：\n\(request.prompt)\n\n当前为本地骨架兜底回复；接入并加载适配好的 Core ML 模型后，这里会返回模型生成的文字、代码和浏览器动作。\n\n组装后的上下文长度：\(composed.count) 字符。"
            }
            return self.makeReply(from: replyText)
        } completion: { completedResult in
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

    // 从输出特征提供器读取已映射的文本特征；非字符串特征留待具体模型类型适配。
    private func outputText(from provider: MLFeatureProvider) -> String {
        var parts: [String] = []
        for binding in outputFeatureBindings where binding.isMapped {
            guard let featureValue = provider.featureValue(for: binding.featureName) else {
                continue
            }
            if featureValue.type == .string {
                let text = featureValue.stringValue
                if !text.isEmpty {
                    parts.append(text)
                }
            }
        }
        return parts.joined(separator: "\n")
    }

    // 把模型输出文本解析为结构化回复；真实 prediction 接入后在此解析输出特征中的文字、代码块和浏览器动作。
    private func makeReply(from outputText: String) -> ModelReply {
        let result = CodeBlockParser.parse(outputText)
        return ModelReply(text: result.plainText, codeBlocks: result.blocks, browserActions: [])
    }

    // 流式回复入口：完整回复生成后，先把正文作为一个片段交给界面追加，再回传结构化结果。
    // 真实逐 token 输出接入后，onFragment 会按模型返回的小片段持续回调。
    func replyStream(
        for request: ModelRequest,
        onFragment: @escaping (String) -> Void,
        completion: @escaping (Result<ModelReply, Error>) -> Void
    ) {
        reply(for: request) { result in
            if case .success(let reply) = result {
                onFragment(reply.text)
            }
            completion(result)
        }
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
