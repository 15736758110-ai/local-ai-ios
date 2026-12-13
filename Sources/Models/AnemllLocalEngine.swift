import CoreML
import Foundation
import Tokenizers

// ANEMLL Core ML 拆分模型的最小推理编排：embeddings → FFN chunk（MLState 保存 KV 缓存）→ LM Head。
// 当前只实现逐 token infer 路径；批量 prefill 的 padding、动态 slice 与旋转位置分支暂不纳入本工程。
@available(iOS 18.0, *)
final class AnemllLocalEngine: @unchecked Sendable {
    private enum EngineError: Error, LocalizedError {
        case missingModelComponent(String)
        case missingOutputFeature(String)
        case emptyHiddenStates
        case invalidTokenCount

        var errorDescription: String? {
            switch self {
            case .missingModelComponent(let name):
                return "ANEMLL 模型缺少 \(name) 分块"
            case .missingOutputFeature(let name):
                return "ANEMLL 模型缺少输出特征：\(name)"
            case .emptyHiddenStates:
                return "ANEMLL 模型未产生隐藏状态"
            case .invalidTokenCount:
                return "分词结果为空，无法开始生成"
            }
        }
    }

    private let embedModel: MLModel
    private let ffnModel: MLModel
    private let lmHeadModel: MLModel
    private let tokenizer: Tokenizers.Tokenizer
    private let predictionQueue = DispatchQueue(label: "com.localaiapp.anemll", qos: .userInitiated)
    private var ffnState: MLState?
    private let eosTokenIDs: Set<Int>
    private let contextLength = 2048
    private let lmHeadChunkCount = 16
    private let lmHeadChunkSize = 9496

    private init(
        embedModel: MLModel,
        ffnModel: MLModel,
        lmHeadModel: MLModel,
        tokenizer: Tokenizers.Tokenizer,
        eosTokenIDs: Set<Int>
    ) {
        self.embedModel = embedModel
        self.ffnModel = ffnModel
        self.lmHeadModel = lmHeadModel
        self.tokenizer = tokenizer
        self.eosTokenIDs = eosTokenIDs
    }

    static func load(directory: URL) async throws -> AnemllLocalEngine {
        let children = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var embedURL: URL?
        var ffnURL: URL?
        var lmHeadURL: URL?

        for child in children {
            guard child.pathExtension.lowercased() == "mlmodelc" else {
                continue
            }
            let name = child.lastPathComponent.lowercased()
            if name.contains("embedding") || name.contains("embed") {
                embedURL = child
            } else if name.contains("lm_head") || name.contains("lmhead") || name.hasSuffix("_head.mlmodelc") {
                lmHeadURL = child
            } else if name.contains("ffn") || name.contains("chunk") || name.contains("transformer") {
                ffnURL = child
            }
        }

        guard let embedSource = embedURL else {
            throw EngineError.missingModelComponent("embeddings")
        }
        guard let ffnSource = ffnURL else {
            throw EngineError.missingModelComponent("FFN/Transformer")
        }
        guard let lmHeadSource = lmHeadURL else {
            throw EngineError.missingModelComponent("LM Head")
        }

        let embedModel = try MLModel(contentsOf: embedSource)
        let ffnModel = try MLModel(contentsOf: ffnSource)
        let lmHeadModel = try MLModel(contentsOf: lmHeadSource)
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory)
        let eosTokenIDs = Self.loadEosTokenIDs(in: directory)

        return AnemllLocalEngine(
            embedModel: embedModel,
            ffnModel: ffnModel,
            lmHeadModel: lmHeadModel,
            tokenizer: tokenizer,
            eosTokenIDs: eosTokenIDs
        )
    }

    func generate(
        prompt: String,
        maxTokens: Int,
        onFragment: @escaping @Sendable (String) -> Void
    ) throws -> String {
        let promptTokens = tokenizer.encode(text: prompt, addSpecialTokens: false)
        guard !promptTokens.isEmpty else {
            throw EngineError.invalidTokenCount
        }
        let safeMaxTokens = min(max(maxTokens, 32), 256)
        let reservedTokens = promptTokens.count + safeMaxTokens + 1
        let promptLimit = max(0, contextLength - reservedTokens)
        let tokens = Array(promptTokens.prefix(promptLimit))
        guard !tokens.isEmpty else {
            throw EngineError.invalidTokenCount
        }

        ffnState = ffnModel.makeState()
        var hiddenStates: MLMultiArray?

        for (position, tokenID) in tokens.enumerated() {
            hiddenStates = try runForward(tokenID: tokenID, position: position, previousHidden: hiddenStates)
        }

        guard let initialHidden = hiddenStates else {
            throw EngineError.emptyHiddenStates
        }

        var generatedTokens: [Int] = []
        var position = tokens.count
        var currentHidden = initialHidden

        while generatedTokens.count < safeMaxTokens, position < contextLength {
            let nextTokenID = try predictToken(hiddenStates: currentHidden)
            if eosTokenIDs.contains(nextTokenID) {
                break
            }
            generatedTokens.append(nextTokenID)

            let fragment = tokenizer.decode(tokens: [nextTokenID], skipSpecialTokens: true)
            if !fragment.isEmpty {
                DispatchQueue.main.async {
                    onFragment(fragment)
                }
            }

            currentHidden = try runForward(tokenID: nextTokenID, position: position, previousHidden: currentHidden)
            position += 1
        }

        return tokenizer.decode(tokens: generatedTokens, skipSpecialTokens: true)
    }

    private func runForward(
        tokenID: Int,
        position: Int,
        previousHidden: MLMultiArray?
    ) throws -> MLMultiArray {
        return try predictionQueue.sync {
            let embeddingHidden = try embed(tokenID: tokenID)
            return try runFFN(hiddenStates: embeddingHidden, position: position)
        }
    }

    private func embed(tokenID: Int) throws -> MLMultiArray {
        let inputIDs = try MLMultiArray(shape: Self.numberShape([1, 1]), dataType: .int32)
        inputIDs[[0, 0] as [NSNumber]] = NSNumber(value: tokenID)

        let provider = try MLDictionaryFeatureProvider(dictionary: ["input_ids": inputIDs])
        let output = try embedModel.prediction(from: provider)
        guard let hidden = output.featureValue(for: "hidden_states")?.multiArrayValue else {
            throw EngineError.missingOutputFeature("hidden_states")
        }
        return hidden
    }

    private func runFFN(hiddenStates: MLMultiArray, position: Int) throws -> MLMultiArray {
        let positionIDs = try MLMultiArray(shape: Self.numberShape([1]), dataType: .int32)
        positionIDs[0] = NSNumber(value: position)

        let currentPosition = try MLMultiArray(shape: Self.numberShape([1]), dataType: .int32)
        currentPosition[0] = NSNumber(value: position)

        let causalMask = try makeCausalMask(position: position)
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            "hidden_states": hiddenStates,
            "position_ids": positionIDs,
            "causal_mask": causalMask,
            "current_pos": currentPosition
        ])

        guard let state = ffnState else {
            throw EngineError.missingModelComponent("FFN KV 缓存状态")
        }
        let output = try ffnModel.prediction(from: provider, using: state, options: MLPredictionOptions())
        guard let outputHidden = output.featureValue(for: "output_hidden_states")?.multiArrayValue else {
            throw EngineError.missingOutputFeature("output_hidden_states")
        }
        return outputHidden
    }

    private func predictToken(hiddenStates: MLMultiArray) throws -> Int {
        let provider = try MLDictionaryFeatureProvider(dictionary: ["hidden_states": hiddenStates])
        let output = try lmHeadModel.prediction(from: provider)

        guard let idxArray = output.featureValue(for: "argmax_idx")?.multiArrayValue else {
            throw EngineError.missingOutputFeature("argmax_idx")
        }
        guard let scoreArray = output.featureValue(for: "argmax_val")?.multiArrayValue else {
            throw EngineError.missingOutputFeature("argmax_val")
        }

        var bestChunk = 0
        var bestScore = -Float.infinity
        for chunk in 0..<lmHeadChunkCount {
            let score = scoreArray[chunk].floatValue
            if score > bestScore {
                bestScore = score
                bestChunk = chunk
            }
        }

        let localTokenID = idxArray[bestChunk].intValue
        return localTokenID + bestChunk * lmHeadChunkSize
    }

    private func makeCausalMask(position: Int) throws -> MLMultiArray {
        let mask = try MLMultiArray(shape: Self.numberShape([1, 1, 1, contextLength]), dataType: .float16)
        let pointer = mask.dataPointer.assumingMemoryBound(to: Float16.self)
        for index in 0..<contextLength {
            let allowed = index <= position
            pointer[index] = allowed ? Float16(0.0) : -Float16.infinity
        }
        return mask
    }

    private static func numberShape(_ values: [Int]) -> [NSNumber] {
        return values.map { NSNumber(value: $0) }
    }

    private static func loadEosTokenIDs(in directory: URL) -> Set<Int> {
        var tokenIDs: Set<Int> = [151643]
        let configURL = directory.appendingPathComponent("generation_config.json")
        guard let data = try? Data(contentsOf: configURL) else {
            return tokenIDs
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return tokenIDs
        }
        if let singleID = object["eos_token_id"] as? Int {
            tokenIDs.insert(singleID)
        }
        if let idList = object["eos_token_id"] as? [Int] {
            for tokenID in idList {
                tokenIDs.insert(tokenID)
            }
        }
        return tokenIDs
    }
}
