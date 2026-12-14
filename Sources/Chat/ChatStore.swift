import Foundation
import Combine

// 对话记录状态：消息列表持久化到本机 JSON；维护思考步骤、附件清单与待确认弹窗。
// 模型推理与流式回答在后续版本接入；当前离线兜底回复只用于骨架演示，不联网、不购买 token。
final class ChatStore: ObservableObject {
    static let pendingCommandKey = "pending_command"
    private static let reasoningEnabledKey = "reasoning_enabled"

    @Published var reasoningEnabled: Bool
    @Published var messages: [ChatMessage] = []
    @Published var thinkingSteps: [ThinkingStep] = []
    @Published var attachments: [FileAttachment] = []
    @Published var pendingPrompt: ConfirmationPrompt?
    @Published var isReplying: Bool = false
    @Published var streamingFragmentCount: Int = 0
    @Published var lastStreamingFragment: String = ""
    @Published var replyStartedAt: Date?
    @Published var replyFinishedAt: Date?
    @Published var sessions: [ChatSession] = []

    private let messageStore = JsonStore<ChatMessage>(fileName: "chat_messages")
    private let attachmentStore = JsonStore<FileAttachment>(fileName: "chat_attachments")
    private let sessionStore = JsonStore<ChatSession>(fileName: "chat_sessions")

    private var streamFlushTimer: Timer?
    private var streamMessageID: UUID?
    private var agentRunID = UUID()

    // 模型管理器由 App 入口注入；对话状态通过它发起推理请求。
    weak var modelManager: ModelManager?
    weak var browserController: BrowserController?
    weak var templateManager: TemplateManager?

    init() {
        reasoningEnabled = UserDefaults.standard.object(forKey: Self.reasoningEnabledKey) as? Bool ?? true
        messages = messageStore.load()
        attachments = attachmentStore.load()
        sessions = sessionStore.load()
    }

    func toggleReasoning() {
        reasoningEnabled.toggle()
        UserDefaults.standard.set(reasoningEnabled, forKey: Self.reasoningEnabledKey)
    }

    func send(_ text: String) {
        agentRunID = UUID()
        browserController?.cancelAgentActions()
        let userMessage = ChatMessage(role: .user, content: text)
        messages.append(userMessage)
        persistMessages()

        let placeholder = ChatMessage(role: .assistant, content: "")
        messages.append(placeholder)
        persistMessages()

        startThinking(for: text)
        prepareContextForNewRequest()

        let searchAllowed = UserDefaults.standard.bool(forKey: "webSearchEnabled")
        if searchAllowed && WebSearchPolicy.needsSearch(prompt: text) {
            ResourceCoordinator.shared.prepareForSearch()
            WebSearchService.shared.search(query: text) { [weak self] sources in
                DispatchQueue.main.async {
                    self?.startModelReply(text: text, webSources: sources)
                }
            }
        } else {
            ResourceCoordinator.shared.prepareForGeneration()
            startModelReply(text: text, webSources: [])
        }
    }

    // 重新生成最后一条助手回复：定位最后一条用户消息，删除其后的旧助手回复，再以同一问题发起新请求。
    func regenerateLastReply() {
        guard !isReplying else {
            return
        }
        agentRunID = UUID()
        browserController?.cancelAgentActions()
        guard let lastUserIndex = messages.lastIndex(where: { $0.role == .user }) else {
            return
        }
        let prompt = messages[lastUserIndex].content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            return
        }

        while let assistantIndex = messages.lastIndex(where: { $0.role == .assistant }),
              assistantIndex > lastUserIndex {
            messages.remove(at: assistantIndex)
        }

        let placeholder = ChatMessage(role: .assistant, content: "")
        messages.append(placeholder)
        persistMessages()

        startThinking(for: prompt)
        prepareContextForNewRequest()
        startModelReply(text: prompt, webSources: [])
    }

    // 停止本轮生成：通知模型管理器取消远程请求；已收到的回复片段保留在消息里。
    func stopReply() {
        guard isReplying else {
            return
        }
        agentRunID = UUID()
        modelManager?.cancelReply()
        browserController?.cancelAgentActions()
        finishThinking()
    }

    // 确认弹窗选择：关闭当前弹窗，并把所选选项作为下一条用户消息接续流程。
    func selectPromptOption(_ option: PromptOption) {
        guard pendingPrompt != nil else {
            return
        }
        pendingPrompt = nil
        let value = option.value.isEmpty ? option.label : option.value
        send(value)
    }

    func dismissPrompt() {
        pendingPrompt = nil
    }

    private func startModelReply(text: String, webSources: [WebSource]) {
        ResourceCoordinator.shared.prepareForGeneration()
        let attachmentTexts = attachments.map { attachment in
            attachment.extractedText
        }
        let browserContext = browserController?.browserSummary() ?? ""
        let downloadContext = browserController?.downloadManager?.statusSummary() ?? ""
        let projectContext = generatedProjectContext()
        let webContext = webContext(for: webSources)
        let request = ModelRequest(
            prompt: text,
            history: trimmedHistory(limit: MemoryBudget.current.historyMessageLimit),
            attachmentTexts: attachmentTexts,
            browserContext: browserContext,
            downloadContext: downloadContext,
            projectContext: projectContext,
            webContext: webContext,
            reasoningEnabled: reasoningEnabled
        )

        guard let manager = modelManager else {
            finishThinking()
            setAssistantReply("模型管理器尚未初始化，请重新打开应用。")
            return
        }

        manager.replyStream(
            for: request,
            onFragment: { [weak self] fragment in
                self?.appendToLastAssistant(fragment)
            },
            completion: { [weak self] result in
                guard let self = self else { return }
                ResourceCoordinator.shared.prepareForGeneration()
                switch result {
                case .success(let reply):
                    var completedReply = reply
                    completedReply.webSources = webSources
                    self.setAssistantReply(completedReply)
                    guard !completedReply.browserActions.isEmpty else {
                        self.finishThinking()
                        return
                    }
                    self.executeAgentStep(
                        actions: completedReply.browserActions,
                        originalPrompt: text,
                        webSources: webSources,
                        runID: self.agentRunID,
                        iteration: 0
                    )
                case .failure(let error):
                    if error is ReplyCancelled {
                        self.finishThinking()
                        return
                    }
                    self.finishThinking()
                    let remoteStore = modelManager?.remoteStore
                    let isRemoteActive = remoteStore?.enabled == true && remoteStore?.isConfigured == true
                    let prefix = isRemoteActive ? "远程模型不可用：" : "本地模型不可用："
                    self.setAssistantReply(prefix + error.localizedDescription)
                }
            }
        )
    }



    // 只把明确的肯定表达视为表单提交确认；否定或取消表达优先，不从模糊措辞推断同意。
    private func userExplicitlyConfirmedAction(_ prompt: String) -> Bool {
        let value = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = value.lowercased()
        let negativeTerms = ["不确认", "不要提交", "不提交", "取消提交", "先别提交", "不同意", "不要执行"]
        if negativeTerms.contains(where: { value.contains($0) }) {
            return false
        }
        let confirmationTerms = ["确认提交", "同意提交", "我确认", "确认执行", "确认操作"]
        return confirmationTerms.contains(where: { value.contains($0) }) || lower == "confirm"
    }

    // Agent 闭环：串行执行浏览器动作，把真实页面结果交回同一个模型继续决策。
    // 为控制内存和避免长时间占用主线程，每个用户任务最多进行 5 轮模型决策。
    private func executeAgentStep(
        actions: [BrowserAction],
        originalPrompt: String,
        webSources: [WebSource],
        runID: UUID,
        iteration: Int
    ) {
        guard runID == agentRunID, isReplying else { return }
        guard iteration < 5 else {
            appendToLastAssistant("\n\n已达到本轮自动浏览上限，任务暂时停止。你可以继续发消息让我接着处理。")
            finishThinking()
            return
        }
        guard let controller = browserController else {
            appendToLastAssistant("\n\n浏览器控制器尚未连接，无法继续执行网页操作。")
            finishThinking()
            return
        }

        controller.performAgentActions(
            actions,
            userConfirmedSensitiveAction: userExplicitlyConfirmedAction(originalPrompt)
        ) { [weak self] executionSummary in
            DispatchQueue.main.async {
                guard let self = self, self.agentRunID == runID, self.isReplying else { return }
                self.requestAgentContinuation(
                    originalPrompt: originalPrompt,
                    executionSummary: executionSummary,
                    webSources: webSources,
                    runID: runID,
                    iteration: iteration + 1
                )
            }
        }
    }

    private func requestAgentContinuation(
        originalPrompt: String,
        executionSummary: String,
        webSources: [WebSource],
        runID: UUID,
        iteration: Int
    ) {
        guard runID == agentRunID, isReplying else { return }
        guard let manager = modelManager else {
            appendToLastAssistant("\n\n模型管理器已不可用，Agent 流程停止。")
            finishThinking()
            return
        }

        ResourceCoordinator.shared.prepareForGeneration()
        let browserContext = browserController?.browserSummary(maxLength: 3_000) ?? ""
        let request = ModelRequest(
            prompt: """
            用户原始任务：\(originalPrompt)

            刚刚执行的浏览器动作结果：
            \(executionSummary)

            当前真实浏览器页面上下文：
            \(browserContext)

            请根据以上真实执行结果继续完成用户任务。若仍需网页操作，只输出下一组 browser-actions JSON 动作；若任务已完成，给出简洁最终答复。不得把未执行的动作描述成已完成。不要重复已经成功的动作。
            """,
            history: trimmedHistory(limit: MemoryBudget.current.historyMessageLimit),
            attachmentTexts: attachments.map { $0.extractedText },
            browserContext: browserContext,
            downloadContext: browserController?.downloadManager?.statusSummary() ?? "",
            projectContext: generatedProjectContext(),
            webContext: webContext(for: webSources),
            reasoningEnabled: reasoningEnabled
        )

        manager.replyStream(
            for: request,
            onFragment: { [weak self] fragment in
                guard let self = self, self.agentRunID == runID else { return }
                self.appendToLastAssistant(fragment)
            },
            completion: { [weak self] result in
                guard let self = self, self.agentRunID == runID, self.isReplying else { return }
                ResourceCoordinator.shared.prepareForGeneration()
                switch result {
                case .success(let reply):
                    var completedReply = reply
                    completedReply.webSources = webSources
                    self.setAssistantReply(completedReply)
                    guard !completedReply.browserActions.isEmpty else {
                        self.finishThinking()
                        return
                    }
                    self.executeAgentStep(
                        actions: completedReply.browserActions,
                        originalPrompt: originalPrompt,
                        webSources: webSources,
                        runID: runID,
                        iteration: iteration
                    )
                case .failure(let error):
                    if error is ReplyCancelled {
                        self.finishThinking()
                        return
                    }
                    self.appendToLastAssistant("\n\nAgent 后续决策失败：\(error.localizedDescription)")
                    self.finishThinking()
                }
            }
        )
    }

    private func webContext(for sources: [WebSource]) -> String {
        guard !sources.isEmpty else {
            return ""
        }
        let profile = MemoryBudget.current
        let budgeted = sources.prefix(profile.searchPageCount).map { source in
            var copy = source
            copy.title = MemoryBudget.trim(source.title, limit: profile.snippetCharacterLimit)
            copy.snippet = MemoryBudget.trim(source.snippet, limit: profile.snippetCharacterLimit)
            return copy
        }
        let context = budgeted.map { source in
            "标题：\(source.title)\n链接：\(source.urlString)\n摘要：\(source.snippet)"
        }.joined(separator: "\n---\n")
        return MemoryBudget.trim(context, limit: profile.webContextCharacterLimit)
    }

    // 读取快捷指令 / Siri 唤起时传入的待处理指令；读取后清除队列。
    func consumePendingCommand() -> String? {
        guard let pending = UserDefaults.standard.string(forKey: Self.pendingCommandKey), !pending.isEmpty else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: Self.pendingCommandKey)
        return pending
    }

    // 模型完整回复写入最后一条 assistant 消息；结构化代码块优先采用模型输出，缺失时再从围栏文本解析。
    func setAssistantReply(_ reply: ModelReply) {
        invalidateStreamFlushTimer()
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else {
            return
        }
        let result = CodeBlockParser.parse(reply.text)
        messages[index].content = result.plainText
        messages[index].codeBlocks = reply.codeBlocks.isEmpty ? result.blocks : reply.codeBlocks
        messages[index].webSources = reply.webSources.isEmpty ? nil : reply.webSources
        messages[index].thinking = reply.thinking
        persistMessages()
    }

    // 兼容纯文本回复入口：先包成结构化回复再走同一落盘逻辑。
    func setAssistantReply(_ text: String) {
        setAssistantReply(ModelReply(text: text))
    }

    // 流式片段追加到最后一条 assistant 消息；片段按主线程 FIFO 入队，避免后台回调乱序覆盖文本。
    // 代码块解析与 JSON 落盘做短节流，避免每个 token 都整文解析、整表编码造成主线程卡顿。
    func appendToLastAssistant(_ fragment: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let index = self.messages.lastIndex(where: { $0.role == .assistant }) else {
                return
            }
            let messageID = self.messages[index].id
            let split = ThinkingParser.split(self.messages[index].content + fragment)
            self.messages[index].content = split.body
            self.messages[index].thinking = split.thinking
            self.streamingFragmentCount += 1
            self.lastStreamingFragment = fragment
            self.scheduleStreamPersist(messageID: messageID)
        }
    }

    private func scheduleStreamPersist(messageID: UUID) {
        streamMessageID = messageID
        streamFlushTimer?.invalidate()
        let timer = Timer(timeInterval: 0.22, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.flushStreamPersistedMessage()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        streamFlushTimer = timer
    }

    private func flushStreamPersistedMessage() {
        guard let messageID = streamMessageID,
              let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].role == .assistant else {
            return
        }
        let result = CodeBlockParser.parse(messages[index].content)
        messages[index].codeBlocks = result.blocks
        persistMessages()
    }

    private func invalidateStreamFlushTimer() {
        streamFlushTimer?.invalidate()
        streamFlushTimer = nil
        streamMessageID = nil
    }

    func clear() {
        agentRunID = UUID()
        modelManager?.cancelReply()
        browserController?.cancelAgentActions()
        invalidateStreamFlushTimer()
        archiveCurrentSession()
        messages.removeAll()
        attachments.removeAll()
        thinkingSteps.removeAll()
        pendingPrompt = nil
        streamingFragmentCount = 0
        lastStreamingFragment = ""
        replyStartedAt = nil
        replyFinishedAt = nil
        isReplying = false
        persistMessages()
        persistAttachments()
    }

    // 单条消息删除；回复进行中不允许改动消息列表，避免迟到的流式片段写入错位消息。
    func deleteMessage(id: UUID) {
        guard !isReplying else {
            return
        }
        messages.removeAll { item in
            return item.id == id
        }
        persistMessages()
    }

    // 清空已归档历史会话；当前正在显示的消息仍由新对话入口单独清理。
    func clearSessions() {
        sessions.removeAll()
        persistSessions()
    }

    // 切换历史会话：先归档当前未保存会话，再恢复历史消息与附件。
    func loadSession(id: UUID) {
        invalidateStreamFlushTimer()
        archiveCurrentSession()
        guard let index = sessions.firstIndex(where: { $0.id == id }) else {
            return
        }
        let session = sessions[index]
        sessions.remove(at: index)
        messages = session.messages
        attachments = session.attachments
        thinkingSteps.removeAll()
        pendingPrompt = nil
        streamingFragmentCount = 0
        lastStreamingFragment = ""
        replyStartedAt = nil
        replyFinishedAt = nil
        persistSessions()
        persistMessages()
        persistAttachments()
    }

    func deleteSession(id: UUID) {
        sessions.removeAll { $0.id == id }
        persistSessions()
    }

    private func archiveCurrentSession() {
        guard !messages.isEmpty else {
            return
        }
        let title = sessionTitle()
        let session = ChatSession(
            title: title,
            messages: messages,
            attachments: attachments,
            updatedAt: Date()
        )
        if let firstMessageID = messages.first?.id {
            sessions.removeAll { $0.messages.first?.id == firstMessageID }
        }
        sessions.insert(session, at: 0)
        if sessions.count > 50 {
            sessions = Array(sessions.prefix(50))
        }
        persistSessions()
    }

    private func sessionTitle() -> String {
        guard let userMessage = messages.first(where: { $0.role == .user }) else {
            return "对话"
        }
        let trimmed = userMessage.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(20)).isEmpty ? "对话" : String(trimmed.prefix(20))
    }

    private func persistSessions() {
        sessionStore.save(sessions)
    }

    // MARK: 思考步骤编排

    private func startThinking(for text: String) {
        thinkingSteps.removeAll()
        isReplying = true
        streamingFragmentCount = 0
        lastStreamingFragment = ""
        replyStartedAt = Date()
        replyFinishedAt = nil

        guard reasoningEnabled else {
            return
        }

        let analyze = ThinkingStep(title: "分析需求", detail: text, status: .running)
        let plan = ThinkingStep(title: "规划执行步骤", detail: "判断是否需要浏览网页、调用模板或生成代码。", status: .pending)
        let respond = ThinkingStep(title: "组织回答", detail: "整理文字与代码片段，准备上屏。", status: .pending)
        thinkingSteps.append(analyze)
        thinkingSteps.append(plan)
        thinkingSteps.append(respond)
    }

    private func finishThinking() {
        for index in thinkingSteps.indices {
            thinkingSteps[index].status = .completed
        }
        replyFinishedAt = Date()
        isReplying = false
    }

    // 本轮回复耗时；界面每秒刷新一次时间戳，避免后台模型结束后继续跳动。
    func replyElapsedSeconds(at date: Date) -> Int {
        guard let startedAt = replyStartedAt else {
            return 0
        }
        let finishedAt = replyFinishedAt ?? date
        return max(0, Int(finishedAt.timeIntervalSince(startedAt).rounded()))
    }

    // 当前后端未返回真实 usage；这里用输出字符数做界面量级估算，不把它伪装成分词器 token。
    var estimatedTokenCount: Int {
        return max(streamingBufferCharacterCount, streamingFragmentCount)
    }

    func replySpeed(at date: Date) -> String {
        let elapsed = max(1, replyElapsedSeconds(at: date))
        let speed = Double(estimatedTokenCount) / Double(elapsed)
        return String(format: "%.1f 字/秒", speed)
    }

    // MARK: 附件

    func addAttachment(url: URL) {
        guard TextFileParser.canParse(url: url) else {
            return
        }
        guard !attachments.contains(where: { $0.localPath == url.path }) else {
            return
        }
        let rawText = TextFileParser.parse(url: url)
        let text = MemoryBudget.trim(rawText, limit: 5_000)
        var size: Int64 = 0
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let fileSize = values.fileSize {
            size = Int64(fileSize)
        }
        let attachment = FileAttachment(
            fileName: url.lastPathComponent,
            fileExtension: url.pathExtension,
            localPath: url.path,
            extractedText: text,
            byteCount: size
        )
        attachments.append(attachment)
        persistAttachments()
    }

    func removeAttachment(id: UUID) {
        guard let attachment = attachments.first(where: { $0.id == id }) else {
            return
        }
        MemoryManager.shared.releaseTemporaryText(key: attachment.localPath)
        attachments.removeAll { $0.id == id }
        persistAttachments()
    }

    // 消息数量；供对话分区角标与上下文占用估算。
    var messageCount: Int {
        return messages.count
    }

    // 附件数量；供对话分区角标展示。
    var attachmentCount: Int {
        return attachments.count
    }

    // 当前附件文件总字节数；供对话附件存储占用汇总展示。
    var totalAttachmentByteCount: Int64 {
        var total: Int64 = 0
        for attachment in attachments {
            total += max(0, attachment.byteCount)
        }
        return total
    }

    // 当前附件解析文本总字符数；供对话上下文占用估算。
    var totalAttachmentTextCharacterCount: Int {
        var total = 0
        for attachment in attachments {
            total += attachment.textCharacterCount
        }
        return total
    }

    // 思考步骤数量；供思考进度状态展示。
    var thinkingStepCount: Int {
        return thinkingSteps.count
    }

    // 用户消息数量；供对话分区角标与上下文占用估算。
    var userMessageCount: Int {
        var count = 0
        for message in messages {
            if message.role == .user {
                count += 1
            }
        }
        return count
    }

    // 助手消息数量；供对话分区角标与上下文占用估算。
    var assistantMessageCount: Int {
        var count = 0
        for message in messages {
            if message.role == .assistant {
                count += 1
            }
        }
        return count
    }

    // 已完成思考步骤数量；供思考进度状态展示。
    var completedThinkingStepCount: Int {
        var count = 0
        for step in thinkingSteps {
            if step.status == .completed {
                count += 1
            }
        }
        return count
    }

    // 正在执行的思考步骤数量；供思考进度状态展示。
    var runningThinkingStepCount: Int {
        var count = 0
        for step in thinkingSteps {
            if step.status == .running {
                count += 1
            }
        }
        return count
    }

    // 待执行思考步骤数量；供思考进度状态展示。
    var pendingThinkingStepCount: Int {
        var count = 0
        for step in thinkingSteps {
            if step.status == .pending {
                count += 1
            }
        }
        return count
    }

    // 待确认弹窗选项数量；无弹窗返回 0。
    var pendingPromptOptionCount: Int {
        return pendingPrompt?.optionCount ?? 0
    }

    // 浏览器结构化动作记录数量；供对话上下文判断上一轮自动化结果。
    var browserActionRecordCount: Int {
        return browserController?.actionRecordCount ?? 0
    }

    // 无效浏览器动作记录数量；供对话上下文判断是否缺少链接或页面选择器。
    var invalidBrowserActionRecordCount: Int {
        return browserController?.invalidActionRecordCount ?? 0
    }

    // 进行中下载任务数量；供对话状态衔接后台下载进度。
    var activeDownloadTaskCount: Int {
        return browserController?.downloadManager?.activeTaskCount ?? 0
    }

    // 已完成下载任务数量；供对话状态衔接后台下载结果。
    var completedDownloadTaskCount: Int {
        return browserController?.downloadManager?.completedTaskCount ?? 0
    }

    // 失败或取消下载任务数量；供对话状态判断下载阻塞。
    var failedDownloadTaskCount: Int {
        return browserController?.downloadManager?.failedTaskCount ?? 0
    }

    // 最近一次流式片段字符数；供流式回答状态与上下文占用估算。
    var lastStreamingFragmentCharacterCount: Int {
        return lastStreamingFragment.count
    }

    // 当前最后一条助手消息缓冲字符数；供流式回答进度与上下文占用估算。
    var streamingBufferCharacterCount: Int {
        guard let message = messages.last(where: { $0.role == .assistant }) else {
            return 0
        }
        return message.contentCharacterCount
    }

    // 全部消息正文总字符数；供对话上下文占用估算。
    var totalMessageCharacterCount: Int {
        var total = 0
        for message in messages {
            total += message.contentCharacterCount
        }
        return total
    }

    // 全部消息代码块数量；供对话代码卡片占用估算。
    var totalCodeBlockCount: Int {
        var total = 0
        for message in messages {
            total += message.codeBlockCount
        }
        return total
    }

    // 待确认弹窗问题字符数；无弹窗返回 0；供对话确认流程上下文占用估算。
    var pendingPromptQuestionCharacterCount: Int {
        return pendingPrompt?.questionCharacterCount ?? 0
    }

    // 上下文精简：超长历史只保留最近若干轮，降低模型上下文占用；用完释放临时文本。
    func trimmedHistory(limit: Int = 12) -> [ChatMessage] {
        let safeLimit = max(0, limit)
        guard messages.count > safeLimit else {
            return messages
        }
        let start = messages.count - safeLimit
        return Array(messages[start...])
    }

    // 附件文本进入上下文前先清空已移除附件的临时缓存；避免旧文件文本继续占用内存。
    func releaseRemovedAttachmentCache() {
        for attachment in attachments {
            MemoryManager.shared.releaseTemporaryText(key: attachment.localPath)
        }
    }

    // 发起新一轮请求前，先释放上一轮浏览器正文缓存与已脱离列表的附件文本缓存。
    func prepareContextForNewRequest() {
        MemoryManager.shared.releaseTemporaryText(key: "pageText")
        releaseRemovedAttachmentCache()
    }

    // 组装本机最近生成工程的简短上下文；没有生成记录时返回空字符串。
    private func generatedProjectContext() -> String {
        guard let manager = templateManager, manager.hasGeneratedProject else {
            return ""
        }
        let preview = String(manager.lastGeneratedContent.prefix(1000))
        return "工程名：\(manager.lastGeneratedProjectName)\n文件路径：\(manager.lastGeneratedFilePath)\n代码预览：\(preview)"
    }

    private func persistMessages() {
        messageStore.save(messages)
    }

    private func persistAttachments() {
        attachmentStore.save(attachments)
    }
}
