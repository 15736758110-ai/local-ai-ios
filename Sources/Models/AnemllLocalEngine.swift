import CoreML
import Foundation
import Tokenizers

// ANEMLL Core ML 拆分模型的最小推理编排：embeddings → FFN chunk（MLState 保存 KV 缓存）→ LM Head。
// 当前只实现逐 token infer 路径；批量 prefill 的 padding、动态 slice 与旋转位置分支暂不纳入本工程。
@available(iOS 18.0, *)
final class AnemllLocalEngine: @unchecked Sendable {
    private enum EngineError: Error, LocalizedError {
        case missingModelComponent(String)
        case missingFeature(String)
        case missingOutputFeature(String)
        case emptyHiddenStates
        case invalidTokenCount

        var errorDescription: String? {
            switch self {
            case .missingModelComponent(let name):
                return "ANEMLL 模型缺少 \(name) 分块"
            case .missingFeature(let name):
                return "ANEMLL 模型特征不匹配：缺少 \(name)"
            case .missingOutputFeature(let name):
                return "ANEMLL 模型缺少输出特征：\(name)"
            case .emptyHiddenStates:
                return "ANEMLL 模型未产生隐藏状态"
            case .invalidTokenCount:
                return "分词结果为空，无法开始生成"
            }
        }
    }

    private static let imStartTokenID = 151644
    private static let imEndTokenID = 151645

    private let embedModel: MLModel
    private let ffnModels: [MLModel]
    private let lmHeadModel: MLModel
    private let tokenizer: Tokenizers.Tokenizer
    private let predictionQueue = DispatchQueue(label: "com.localaiapp.anemll", qos: .userInitiated)
    private var ffnState: MLState?
    private let eosTokenIDs: Set<Int>
    private let contextLength: Int
    private let vocabSize: Int
    private let lmHeadChunkSizes: [Int]?

    private struct MetaConfig: Sendable {
        let contextLength: Int?
        let vocabSize: Int?
        let lmHeadChunkSizes: [Int]?
    }

    private init(
        embedModel: MLModel,
        ffnModels: [MLModel],
        lmHeadModel: MLModel,
        tokenizer: Tokenizers.Tokenizer,
        eosTokenIDs: Set<Int>,
        contextLength: Int,
        vocabSize: Int,
        lmHeadChunkSizes: [Int]?
    ) {
        self.embedModel = embedModel
        self.ffnModels = ffnModels
        self.lmHeadModel = lmHeadModel
        self.tokenizer = tokenizer
        self.eosTokenIDs = eosTokenIDs
        self.contextLength = contextLength
        self.vocabSize = vocabSize
        self.lmHeadChunkSizes = lmHeadChunkSizes
    }

    static func load(directory: URL) async throws -> AnemllLocalEngine {
        let children = compiledModelDirectories(in: directory)
        var embedURL: URL?
        var ffnURLs: [URL] = []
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
                ffnURLs.append(child)
            }
        }

        guard let embedSource = embedURL else {
            throw EngineError.missingModelComponent("embeddings")
        }
        ffnURLs.sort { $0.path < $1.path }
        guard !ffnURLs.isEmpty else {
            throw EngineError.missingModelComponent("FFN/Transformer")
        }
        guard let lmHeadSource = lmHeadURL else {
            throw EngineError.missingModelComponent("LM Head")
        }

        let embedModel = try MLModel(contentsOf: embedSource)
        let ffnModels = try ffnURLs.map { url in
            try MLModel(contentsOf: url, configuration: Self.ffnInferConfiguration())
        }
        let lmHeadModel = try MLModel(contentsOf: lmHeadSource)
        try Self.validateModelComponents(embedModel: embedModel, ffnModels: ffnModels, lmHeadModel: lmHeadModel)
        let tokenizerDirectory = Self.tokenizerDirectory(in: directory) ?? directory
        let tokenizer = try await AutoTokenizer.from(modelFolder: tokenizerDirectory)
        let meta = Self.loadMetaConfig(in: directory)
        let modelMeta = Self.loadLMHeadMetadata(in: lmHeadSource)
        let eosTokenIDs = Self.loadEosTokenIDs(in: directory)
        let contextLength = meta.contextLength ?? modelMeta.contextLength ?? Self.loadConfigInt(keys: ["max_position_embeddings", "n_ctx"], in: directory, fallback: 2048)
        let vocabSize = meta.vocabSize ?? modelMeta.vocabSize ?? Self.loadConfigInt(keys: ["vocab_size"], in: directory, fallback: 151936)

        return AnemllLocalEngine(
            embedModel: embedModel,
            ffnModels: ffnModels,
            lmHeadModel: lmHeadModel,
            tokenizer: tokenizer,
            eosTokenIDs: eosTokenIDs,
            contextLength: contextLength,
            vocabSize: vocabSize,
            lmHeadChunkSizes: meta.lmHeadChunkSizes ?? modelMeta.lmHeadChunkSizes
        )
    }

    func generate(
        prompt: String,
        maxTokens: Int,
        shouldCancel: @Sendable () -> Bool = { false },
        onFragment: @escaping @Sendable (String) -> Void
    ) throws -> String {
        let promptTokens = chatTokens(for: prompt)
        guard !promptTokens.isEmpty else {
            throw EngineError.invalidTokenCount
        }
        let safeMaxTokens = min(max(maxTokens, 32), 256)
        let reservedTokens = promptTokens.count + safeMaxTokens + 1
        let promptLimit = max(0, contextLength - reservedTokens)
        // 保留上下文末尾的最新指令，避免长历史把用户当前问题截掉。
        let tokens = Array(promptTokens.suffix(promptLimit))
        guard !tokens.isEmpty else {
            throw EngineError.invalidTokenCount
        }

        ffnState = ffnModels[0].makeState()
        var hiddenStates: MLMultiArray?

        for (position, tokenID) in tokens.enumerated() {
            if shouldCancel() {
                throw CancellationError()
            }
            hiddenStates = try runForward(tokenID: tokenID, position: position, previousHidden: hiddenStates)
        }

        guard let initialHidden = hiddenStates else {
            throw EngineError.emptyHiddenStates
        }

        var generatedTokens: [Int] = []
        var position = tokens.count
        var currentHidden = initialHidden

        while generatedTokens.count < safeMaxTokens, position < contextLength {
            if shouldCancel() {
                throw CancellationError()
            }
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
        guard let state = ffnState else {
            throw EngineError.missingModelComponent("FFN KV 缓存状态")
        }

        let positionIDs = try MLMultiArray(shape: Self.numberShape([1]), dataType: .int32)
        positionIDs[0] = NSNumber(value: position)

        let currentPosition = try MLMultiArray(shape: Self.numberShape([1]), dataType: .int32)
        currentPosition[0] = NSNumber(value: position)

        let causalMask = try makeCausalMask(position: position)
        var currentHidden = hiddenStates

        for ffnModel in ffnModels {
            let provider = try MLDictionaryFeatureProvider(dictionary: [
                "hidden_states": currentHidden,
                "position_ids": positionIDs,
                "causal_mask": causalMask,
                "current_pos": currentPosition
            ])
            let output = try ffnModel.prediction(from: provider, using: state, options: MLPredictionOptions())
            guard let outputHidden = output.featureValue(for: "output_hidden_states")?.multiArrayValue else {
                throw EngineError.missingOutputFeature("output_hidden_states")
            }
            currentHidden = outputHidden
        }
        return currentHidden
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

        let chunkCount = min(idxArray.count, scoreArray.count)
        guard chunkCount > 0 else {
            throw EngineError.missingOutputFeature("LM Head argmax 分片")
        }
        let layout = lmHeadLayout(chunkCount: chunkCount)

        var bestChunk = 0
        var bestScore = -Float.infinity
        for chunk in 0..<chunkCount {
            let score = scoreArray[chunk].floatValue
            if score > bestScore {
                bestScore = score
                bestChunk = chunk
            }
        }

        let localTokenID = idxArray[bestChunk].intValue
        return localTokenID + layout.offsets[bestChunk]
    }

    private func lmHeadLayout(chunkCount: Int) -> (sizes: [Int], offsets: [Int]) {
        if let configuredSizes = lmHeadChunkSizes,
           configuredSizes.count == chunkCount,
           configuredSizes.allSatisfy({ $0 > 0 }) {
            var offsets: [Int] = []
            var runningOffset = 0
            for size in configuredSizes {
                offsets.append(runningOffset)
                runningOffset += size
            }
            return (configuredSizes, offsets)
        }

        let base = vocabSize / chunkCount
        let remainder = vocabSize % chunkCount
        var sizes: [Int] = []
        var offsets: [Int] = []
        var runningOffset = 0
        for index in 0..<chunkCount {
            let size = max(1, base + (index < remainder ? 1 : 0))
            sizes.append(size)
            offsets.append(runningOffset)
            runningOffset += size
        }
        return (sizes, offsets)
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

    private func chatTokens(for prompt: String) -> [Int] {
        var tokens: [Int] = [Self.imStartTokenID]
        tokens += tokenizer.encode(text: "user\n", addSpecialTokens: false)
        tokens += tokenizer.encode(text: prompt, addSpecialTokens: false)
        tokens.append(Self.imEndTokenID)
        tokens += tokenizer.encode(text: "\n", addSpecialTokens: false)
        tokens.append(Self.imStartTokenID)
        tokens += tokenizer.encode(text: "assistant\n", addSpecialTokens: false)
        return tokens
    }

    private static func validateModelComponents(embedModel: MLModel, ffnModels: [MLModel], lmHeadModel: MLModel) throws {
        let embedInputs = embedModel.modelDescription.inputDescriptionsByName
        let embedOutputs = embedModel.modelDescription.outputDescriptionsByName
        guard embedInputs["input_ids"] != nil else {
            throw EngineError.missingFeature("embedding.input_ids")
        }
        guard embedOutputs["hidden_states"] != nil else {
            throw EngineError.missingFeature("embedding.hidden_states")
        }

        for (index, ffnModel) in ffnModels.enumerated() {
            let ffnInputs = ffnModel.modelDescription.inputDescriptionsByName
            let ffnOutputs = ffnModel.modelDescription.outputDescriptionsByName
            let requiredInputs = ["hidden_states", "position_ids", "causal_mask", "current_pos"]
            for inputName in requiredInputs {
                guard ffnInputs[inputName] != nil else {
                    throw EngineError.missingFeature("FFN \(index + 1).\(inputName)")
                }
            }
            guard ffnOutputs["output_hidden_states"] != nil else {
                throw EngineError.missingFeature("FFN \(index + 1).output_hidden_states")
            }
        }

        let lmHeadInputs = lmHeadModel.modelDescription.inputDescriptionsByName
        guard lmHeadInputs["hidden_states"] != nil else {
            throw EngineError.missingFeature("LM Head.hidden_states")
        }
        let lmHeadOutputs = lmHeadModel.modelDescription.outputDescriptionsByName
        guard lmHeadOutputs["argmax_idx"] != nil else {
            throw EngineError.missingOutputFeature("argmax_idx")
        }
        guard lmHeadOutputs["argmax_val"] != nil else {
            throw EngineError.missingOutputFeature("argmax_val")
        }
    }

    private static func ffnInferConfiguration() -> MLModelConfiguration {
        let configuration = MLModelConfiguration()
        configuration.functionName = "infer"
        return configuration
    }

    private static func compiledModelDirectories(in directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var result: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            guard item.pathExtension.lowercased() == "mlmodelc" else {
                continue
            }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            result.append(item)
        }
        return result.sorted { $0.path < $1.path }
    }

    private static func tokenizerDirectory(in directory: URL) -> URL? {
        let rootTokenizer = directory.appendingPathComponent("tokenizer.json")
        if FileManager.default.fileExists(atPath: rootTokenizer.path) {
            return directory
        }
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        while let item = enumerator.nextObject() as? URL {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            let tokenizerFile = item.appendingPathComponent("tokenizer.json")
            if FileManager.default.fileExists(atPath: tokenizerFile.path) {
                return item
            }
        }
        return nil
    }

    private static func firstFile(named fileName: String, in directory: URL) -> URL? {
        let rootFile = directory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: rootFile.path) {
            return rootFile
        }
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        var matches: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            if item.lastPathComponent == fileName {
                matches.append(item)
            }
        }
        return matches.sorted { $0.path < $1.path }.first
    }

    private static func loadMetaConfig(in directory: URL) -> MetaConfig {
        guard let metaURL = firstFile(named: "meta.yaml", in: directory),
              let text = try? String(contentsOf: metaURL, encoding: .utf8) else {
            return MetaConfig(contextLength: nil, vocabSize: nil, lmHeadChunkSizes: nil)
        }

        var parametersIndent: Int?
        var contextLength: Int?
        var vocabSize: Int?
        var chunkSizes: [Int]?

        for line in text.components(separatedBy: .newlines) {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty || trimmedLine.hasPrefix("#") {
                continue
            }

            let indent = line.prefix(while: { $0 == " " }).count
            if trimmedLine == "parameters:" {
                parametersIndent = indent
                continue
            }
            guard let baseIndent = parametersIndent, indent > baseIndent else {
                continue
            }

            let pieces = trimmedLine.components(separatedBy: ":")
            guard pieces.count >= 2 else {
                continue
            }
            let key = pieces[0].trimmingCharacters(in: .whitespaces)
            var rawValue = pieces.dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces)
            if let commentIndex = rawValue.firstIndex(of: "#") {
                rawValue = String(rawValue.prefix(upTo: commentIndex)).trimmingCharacters(in: .whitespaces)
            }

            switch key {
            case "context_length":
                contextLength = parseMetaInt(rawValue)
            case "vocab_size":
                vocabSize = parseMetaInt(rawValue)
            case "lm_head_chunk_sizes":
                chunkSizes = parseMetaIntList(rawValue)
            default:
                continue
            }
        }

        return MetaConfig(
            contextLength: contextLength,
            vocabSize: vocabSize,
            lmHeadChunkSizes: chunkSizes
        )
    }

    private static func parseMetaInt(_ rawValue: String) -> Int? {
        guard let number = NumberFormatter().number(from: rawValue) else {
            return nil
        }
        return number.intValue
    }

    private static func parseMetaIntList(_ rawValue: String) -> [Int]? {
        guard rawValue.hasPrefix("["), rawValue.hasSuffix("]") else {
            return nil
        }
        let inner = String(rawValue.dropFirst().dropLast())
        let values = inner.components(separatedBy: ",").compactMap { parseMetaInt($0) }
        return values.isEmpty ? nil : values
    }

    private static func loadLMHeadMetadata(in modelDirectory: URL) -> MetaConfig {
        let metadataURL = modelDirectory.appendingPathComponent("metadata.json")
        guard let data = try? Data(contentsOf: metadataURL),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return MetaConfig(contextLength: nil, vocabSize: nil, lmHeadChunkSizes: nil)
        }

        var entries: [[String: Any]] = []
        if let single = json as? [String: Any] {
            entries.append(single)
        } else if let array = json as? [[String: Any]] {
            entries.append(contentsOf: array)
        }

        var contextLength: Int?
        var vocabSize: Int?
        var chunkSizes: [Int]?

        for entry in entries {
            guard let userMetadata = entry["userDefinedMetadata"] as? [String: Any] else {
                continue
            }
            if contextLength == nil {
                contextLength = parseMetaStringInt(userMetadata["com.anemll.context_length"])
            }
            if vocabSize == nil {
                vocabSize = parseMetaStringInt(userMetadata["com.anemll.vocab_size"])
            }
            if chunkSizes == nil {
                chunkSizes = parseMetaStringIntList(userMetadata["com.anemll.lm_head_chunk_sizes"])
            }
        }

        return MetaConfig(
            contextLength: contextLength,
            vocabSize: vocabSize,
            lmHeadChunkSizes: chunkSizes
        )
    }

    private static func parseMetaStringInt(_ value: Any?) -> Int? {
        guard let string = value as? String else {
            return nil
        }
        return parseMetaInt(string)
    }

    private static func parseMetaStringIntList(_ value: Any?) -> [Int]? {
        guard let string = value as? String else {
            return nil
        }
        let values = string.components(separatedBy: ",").compactMap { parseMetaInt($0) }
        return values.isEmpty ? nil : values
    }

    private static func loadConfigInt(keys: [String], in directory: URL, fallback: Int) -> Int {
        guard let configURL = firstFile(named: "config.json", in: directory),
              let data = try? Data(contentsOf: configURL) else {
            return fallback
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return fallback
        }
        for key in keys {
            if let number = object[key] as? NSNumber {
                return number.intValue
            }
            if let value = object[key] as? Int {
                return value
            }
        }
        return fallback
    }

    private static func loadEosTokenIDs(in directory: URL) -> Set<Int> {
        var tokenIDs: Set<Int> = [151643, 151645]
        guard let configURL = firstFile(named: "generation_config.json", in: directory),
              let data = try? Data(contentsOf: configURL) else {
            return tokenIDs
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return tokenIDs
        }
        if let singleID = object["eos_token_id"] as? NSNumber {
            tokenIDs.insert(singleID.intValue)
        }
        if let idList = object["eos_token_id"] as? [NSNumber] {
            for tokenID in idList {
                tokenIDs.insert(tokenID.intValue)
            }
        }
        return tokenIDs
    }
}
