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
    func reply(for request: ModelRequest, completion: @escaping (Result<ModelReply, Error>) -> Void) {
        if let service = ggufService {
            let prompt = request.composedPrompt()
            Task {
                do {
                    let messages = [
                        LlamaChatMessage(role: .system, content: "你是一个中文 AI 助手。请准确、清晰地回答用户。"),
                        LlamaChatMessage(role: .user, content: prompt)
                    ]
                    let stream = try await service.streamCompletion(
                        of: messages,
                        samplingConfig: LlamaSamplingConfig(temperature: 0.25, seed: UInt32.random(in: 1...UInt32.max))
                    )
                    var output = ""
                    for try await fragment in stream {
                        try Task.checkCancellation()
                        output += fragment
                    }
                    await MainActor.run {
                        completion(.success(self.makeReply(from: output)))
                    }
                } catch {
                    await MainActor.run { completion(.failure(error)) }
                }
            }
            return
        }
        completion(.failure(LocalModelError.modelNotLoaded))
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
