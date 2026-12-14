import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 对话页：DeepSeek / 豆包风格单列聊天气泡；底部输入框 + 语音按钮 + 附件按钮 + 发送按钮。
struct ChatView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var remoteStore: RemoteModelStore
    @EnvironmentObject var browserController: BrowserController
    @EnvironmentObject var templateManager: TemplateManager
    @EnvironmentObject var settings: SettingsStore
    @StateObject private var chat: ChatStore
    @StateObject private var voiceInput: VoiceInputManager
    @StateObject private var speechOutput: SpeechOutputManager

    init() {
        _chat = StateObject(wrappedValue: ChatStore())
        _voiceInput = StateObject(wrappedValue: VoiceInputManager())
        _speechOutput = StateObject(wrappedValue: SpeechOutputManager())
    }
    @State private var inputText: String = ""
    @State private var showAttachmentImporter: Bool = false
    @State private var showHistory: Bool = false
    @State private var sharedMessage: ChatMessage?
    @State private var thinkingExpanded: Bool = false
    @State private var replyNow: Date = Date()
    @State private var clockTimer: Timer?
    @State private var lastScrollAt: Date = Date(timeIntervalSince1970: 0)
    @FocusState private var inputFocused: Bool

    // 当前对话消息数量；供对话页状态角标展示。
    private var messageCount: Int {
        return chat.messages.count
    }

    // 最后一条消息 ID；滚动监听按 ID 变化触发，避免整个消息数组刷新导致反复滚动。
    private var lastMessageID: UUID? {
        return chat.messages.last?.id
    }

    // 最后一条助手消息正文字符数；流式增量变化时持续跟随到底部，避免只在消息创建时滚动一次。
    private var streamingTextCount: Int {
        guard let message = chat.messages.last(where: { $0.role == .assistant }) else {
            return 0
        }
        return message.contentCharacterCount
    }

    // 当前待发送附件数量；供附件条状态展示。
    private var attachmentCount: Int {
        return chat.attachments.count
    }

    // 输入框文字字符数；供输入区占用估算。
    private var inputCharacterCount: Int {
        return inputText.count
    }

    private var activeLocalModel: MLModelInfo? {
        return modelManager.installedModels.first { $0.id == modelManager.activeModelId }
    }

    private var isRemoteModelActive: Bool {
        return remoteStore.enabled && remoteStore.isConfigured
    }

    private var currentModelName: String {
        if isRemoteModelActive {
            return remoteStore.modelName
        }
        if let model = activeLocalModel {
            return model.name
        }
        return LocalizedKey.noSelectedModel.text
    }

    // 空对话信息卡展示局域网地址；接口未配置时显示未配置，不暴露密钥。
    private var remoteAddress: String {
        guard isRemoteModelActive, let url = remoteStore.endpointURL else {
            return "未配置"
        }
        var host = url.host ?? ""
        if let port = url.port {
            host += ":\(port)"
        }
        return host.isEmpty ? "未配置" : host
    }

    // 流式回复时等待片段进入界面后，再平滑滚到最后一条消息底部；延迟一个渲染周期避免内容高度尚未更新。
    private func scrollToLastMessage(_ proxy: ScrollViewProxy) {
        guard let id = lastMessageID else {
            return
        }
        let now = Date()
        guard now.timeIntervalSince(lastScrollAt) > 0.08 else {
            return
        }
        lastScrollAt = now
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo(id, anchor: .bottom)
            }
        }
    }

    // 文件选择器只列出解析器可读取的文本与代码类型，避免图片、PDF 等文件在列表中不可选择。
    private var supportedFileContentTypes: [UTType] {
        var types: [UTType] = [.plainText, .json, .xml, .sourceCode, .commaSeparatedText]
        for extensionName in TextFileParser.supportedExtensions {
            if let fileType = UTType(filenameExtension: extensionName) {
                types.append(fileType)
            }
        }
        return Array(Set(types))
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack {
                ScrollViewReader { proxy in
                    ScrollView {
                        if messageCount == 0 {
                            ChatEmptyState(modelName: currentModelName, address: remoteAddress)
                                .padding(.top, 44)
                        } else {
                            LazyVStack(spacing: 10) {
                                if !chat.thinkingSteps.isEmpty {
                                    ThinkingStepsView(
                                        expanded: $thinkingExpanded,
                                        steps: chat.thinkingSteps,
                                        isRunning: chat.isReplying,
                                        elapsedSeconds: chat.replyElapsedSeconds(at: replyNow),
                                        tokenCount: chat.estimatedTokenCount
                                    )
                                }
                                let lastAssistantID = chat.messages.last(where: { $0.role == .assistant })?.id
                                ForEach(chat.messages) { message in
                                    let isLastMessage = message.id == chat.messages.last?.id
                                    let speedText = chat.replyStartedAt == nil ? nil : chat.replySpeed(at: replyNow)
                                    MessageBubble(
                                        message: message,
                                        isStreaming: isLastMessage && chat.isReplying,
                                        showFooter: isLastMessage && !message.content.isEmpty,
                                        replySpeed: speedText,
                                        canRegenerate: message.role == .assistant && message.id == lastAssistantID && !chat.isReplying,
                                        onRegenerate: { chat.regenerateLastReply() },
                                        onShare: { sharedMessage = message },
                                        onDelete: { id in
                                            chat.deleteMessage(id: id)
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                    }
                    .padding(.bottom, 12)
                    // 滚动时交互式收起键盘；点击消息区也主动结束输入焦点。
                    .scrollDismissesKeyboard(.interactively)
                    .simultaneousGesture(TapGesture().onEnded { inputFocused = false })
                    .onAppear {
                        scrollToLastMessage(proxy)
                    }
                    .onChange(of: lastMessageID) { _ in
                        scrollToLastMessage(proxy)
                    }
                    .onChange(of: streamingTextCount) { _ in
                        scrollToLastMessage(proxy)
                    }
                    .onChange(of: chat.isReplying) { replying in
                        if replying {
                            speechOutput.stop()
                        }
                        scrollToLastMessage(proxy)
                    }
                    .onChange(of: voiceInput.transcript) { newValue in
                        if voiceInput.isRecording {
                            inputText = newValue
                        }
                    }
                    .onChange(of: chat.replyFinishedAt) { newValue in
                        guard newValue != nil else { return }
                        CompletionSoundPlayer.playIfEnabled()
                        speakLatestReply()
                    }
                }
                .background(
                    AppPalette.pageGradient(for: colorScheme)
                        .ignoresSafeArea()
                )
                .navigationTitle(LocalizedKey.tabChat.text)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("完成") { inputFocused = false }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showHistory = true
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(AppPalette.secondaryBackground))
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            chat.toggleReasoning()
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(chat.reasoningEnabled ? AppPalette.accent : AppPalette.secondaryText)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(AppPalette.secondaryBackground))
                        }
                        .accessibilityLabel("深度思考开关")
                        .accessibilityHint(chat.reasoningEnabled ? "思考已开启" : "思考已关闭")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            speechOutput.stop()
                            voiceInput.stop()
                            chat.clear()
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(AppPalette.secondaryBackground))
                        }
                    }
                }
                .onAppear {
                    chat.modelManager = modelManager
                    chat.browserController = browserController
                    browserController.onStopAgent = { chat.stopReply() }
                    chat.templateManager = templateManager
                    clockTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                        replyNow = Date()
                    }
                    if let pending = chat.consumePendingCommand() {
                        chat.send(pending)
                    }
                }
                .onDisappear {
                    clockTimer?.invalidate()
                    clockTimer = nil
                    speechOutput.stop()
                    voiceInput.stop()
                }
                .fileImporter(
                    isPresented: $showAttachmentImporter,
                    allowedContentTypes: supportedFileContentTypes,
                    allowsMultipleSelection: true
                ) { result in
                    handleAttachmentImport(result: result)
                }
                .sheet(isPresented: $showHistory) {
                    ChatHistoryView(chat: chat, isPresented: $showHistory)
                }
                .sheet(item: $sharedMessage) { message in
                    ShareSheet(items: [shareText(for: message)])
                }
                .sheet(item: $chat.pendingPrompt) { prompt in
                    NavigationStack {
                        List {
                            Section {
                                Text(prompt.question)
                                    .foregroundColor(AppPalette.primaryText)
                            }
                            Section {
                                ForEach(prompt.options) { option in
                                    Button {
                                        chat.selectPromptOption(option)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(option.label)
                                                .foregroundColor(AppPalette.primaryText)
                                            Spacer()
                                            if option.isPreferred {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundColor(.accentColor)
                                            }
                                        }
                                    }
                                }
                            } footer: {
                                Text(LocalizedKey.pendingPromptSelection.text)
                            }
                        }
                        .scrollContentBackground(.hidden)
                        .navigationTitle(LocalizedKey.pendingPromptTitle.text)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(LocalizedKey.cancel.text) {
                                    chat.dismissPrompt()
                                }
                            }
                        }
                    }
                }
            }
            bottomBar
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            agentAssistantPanel
            if !chat.attachments.isEmpty {
                AttachmentStrip(attachments: chat.attachments, remove: { id in
                    chat.removeAttachment(id: id)
                })
                .padding(.horizontal)
            }
            inputBar
        }
    }

    private var agentAssistantPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "sparkle.magnifyingglass")
                    .foregroundColor(AppPalette.accent)
                Text("智能浏览器 Agent")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(browserController.agentStatus)
                    .font(.caption)
                    .foregroundColor(browserController.pendingAgentConfirmation ? AppPalette.danger : AppPalette.secondaryText)
                Button {
                    browserController.onPresentBrowser?()
                } label: {
                    Image(systemName: "safari")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("打开浏览器查看执行过程")
            }
            if browserController.pendingAgentConfirmation {
                VStack(alignment: .leading, spacing: 8) {
                    Text("网页正在请求提交表单。提交可能产生外部影响，请检查当前网页内容后决定。")
                        .font(.footnote)
                        .foregroundColor(AppPalette.primaryText)
                    HStack {
                        Button("取消操作", role: .cancel) {
                            browserController.resolveAgentConfirmation(approved: false)
                            chat.stopReply()
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Button("确认执行") {
                            browserController.resolveAgentConfirmation(approved: true)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(10)
                .background(AppPalette.secondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text("直接描述网页任务，模型会按需调用浏览器。")
                    .font(.caption)
                    .foregroundColor(AppPalette.secondaryText)
                HStack(spacing: 7) {
                    agentExample("搜索并比较商品价格")
                    agentExample("打开网页并提取重点")
                    agentExample("查找公开文件")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(AppPalette.secondaryBackground.opacity(0.58))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 12)
        }
    }

    private func agentExample(_ title: String) -> some View {
        Button {
            inputText = title
            inputFocused = true
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(AppPalette.pageGradient(for: colorScheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            textInputRow
            if let error = voiceInput.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(AppPalette.danger)
                    .padding(.horizontal, 14)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        // 与 RootTabView 中浏览器工具栏、主 Dock 之间的 4pt 间距保持一致。
        .padding(.bottom, 4)
    }

    private var textInputRow: some View {
        HStack(spacing: 10) {
            Button {
                showAttachmentImporter = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }

            TextField(LocalizedKey.inputPlaceholder.text, text: $inputText, axis: .vertical)
                .focused($inputFocused)
                .lineLimit(1...4)
                .submitLabel(.send)
                .onSubmit {
                    sendMessage()
                }
                .onChange(of: inputText) { newValue in
                    handleInputTextChange(newValue)
                }

            Button {
                toggleVoiceInput()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: voiceInput.isRecording ? "mic.fill" : "mic")
                    Text(LocalizedKey.voice.text)
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(voiceInput.isRecording ? AppPalette.accent : AppPalette.secondaryText)
                .frame(minWidth: 52, minHeight: 38)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(LocalizedKey.voice.text)

            if chat.isReplying {
                Button {
                    chat.stopReply()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(AppPalette.danger)
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("停止生成")
            } else {
                Button {
                    sendMessage()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(inputText.isEmpty ? AppPalette.secondaryText : AppPalette.accent)
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(LocalizedKey.send.text)
                .disabled(inputText.isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .background(AppPalette.secondaryBackground)
        .clipShape(Capsule())
    }

    private func toggleVoiceInput() {
        guard settings.voiceInputEnabled else {
            voiceInput.stop()
            return
        }
        if voiceInput.isRecording {
            voiceInput.stop()
            if !voiceInput.transcript.isEmpty {
                inputText = voiceInput.transcript
            }
        } else {
            inputFocused = false
            voiceInput.start()
        }
    }

    private func speakLatestReply() {
        guard settings.replyVoiceEnabled else {
            speechOutput.stop()
            return
        }
        guard let message = chat.messages.last(where: { $0.role == .assistant }),
              !message.content.isEmpty else {
            speechOutput.stop()
            return
        }
        speechOutput.speak(message.content)
    }

    private func handleInputTextChange(_ newValue: String) {
        guard newValue.contains("\n") else {
            return
        }
        inputText = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        sendMessage()
    }

    private func sendMessage() {
        guard !inputText.isEmpty else {
            return
        }
        speechOutput.stop()
        voiceInput.stop()
        inputFocused = false
        chat.send(inputText)
        inputText = ""
    }

    private func handleAttachmentImport(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                chat.addAttachment(url: url)
            }
        case .failure:
            break
        }
    }

    // 分享消息正文；代码块按 Markdown 围栏拼接到文本末尾，便于直接发送到其他应用。
    private func shareText(for message: ChatMessage) -> String {
        var parts: [String] = []
        if !message.content.isEmpty {
            parts.append(message.content)
        }
        for block in message.codeBlocks {
            parts.append("```\(block.language)\n\(block.code)\n```")
        }
        return parts.joined(separator: "\n\n")
    }
}

// 助手小头像：思考胶囊与助手消息共用同一图标和尺寸。
private struct AssistantAvatar: View {
    var body: some View {
        Circle()
            .fill(AppPalette.secondaryBackground)
            .frame(width: 28, height: 28)
            .overlay(
                Image(systemName: "leaf.fill")
                    .font(.caption)
                    .foregroundColor(AppPalette.accent)
            )
    }
}

// 思考胶囊：支持折叠展开；运行中显示秒数与估算片段，完成后显示耗时和量级估算。
struct ThinkingStepsView: View {
    @Binding var expanded: Bool
    let steps: [ThinkingStep]
    let isRunning: Bool
    let elapsedSeconds: Int
    let tokenCount: Int

    private var statusTitle: String {
        if isRunning {
            return "正在生成 · \(tokenCount) 字"
        }
        return "已思考 \(elapsedSeconds) 秒 · \(tokenCount) 字"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    AssistantAvatar()
                    Circle()
                        .fill(AppPalette.accent)
                        .frame(width: 7, height: 7)
                    Text(statusTitle)
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                }
                .padding(10)
                .background(AppPalette.cardBackground)
                .clipShape(Capsule())
            }

            if expanded {
                HStack(alignment: .top, spacing: 10) {
                    Rectangle()
                        .fill(AppPalette.accent)
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(steps) { step in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(step.title)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(AppPalette.primaryText)
                                if !step.detail.isEmpty {
                                    Text(step.detail)
                                        .font(.caption)
                                        .foregroundColor(AppPalette.secondaryText)
                                }
                            }
                        }
                    }
                }
                .padding(10)
                .background(AppPalette.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}

// 逐字上屏：收到的片段先进入目标文本，显示层按帧补齐前缀；背压大时加快补齐，避免文字大量积压。
// 流式阶段显示闪烁光标，静态消息和完成后的最终文本直接完整显示；减少动态效果时立即显示全文。
struct TypewriterText: View {
    let text: String
    let animate: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownCount: Int = 0
    @State private var displayTimer: Timer?
    @State private var cursorTimer: Timer?
    @State private var cursorVisible: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(.init(String(text.prefix(shownCount))))
                .font(.body)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            if animate {
                Circle()
                    .fill(AppPalette.accent)
                    .frame(width: 5, height: 5)
                    .opacity(cursorVisible ? 1 : 0)
                    .padding(.leading, 3)
            }
        }
        .onAppear {
            configureAnimation()
        }
        .onChange(of: text) { _ in
            configureAnimation()
        }
        .onChange(of: animate) { newValue in
            if newValue {
                configureAnimation()
            } else {
                finishImmediately()
            }
        }
        .onDisappear {
            stopTimers()
        }
    }

    private func configureAnimation() {
        if !animate || reduceMotion {
            finishImmediately()
            return
        }
        if shownCount > text.count {
            shownCount = text.count
        }
        guard shownCount < text.count else {
            stopDisplayTimer()
            startCursorTimer()
            return
        }
        stopDisplayTimer()
        cursorVisible = true
        startCursorTimer()

        let nextTimer = Timer(timeInterval: 0.016, repeats: true) { _ in
            DispatchQueue.main.async {
                let backlog = self.text.count - self.shownCount
                let step = backlog > 30 ? 6 : backlog > 12 ? 4 : 2
                self.shownCount = min(self.text.count, self.shownCount + step)
                if self.shownCount >= self.text.count {
                    self.stopDisplayTimer()
                }
            }
        }
        RunLoop.main.add(nextTimer, forMode: .common)
        displayTimer = nextTimer
    }

    private func startCursorTimer() {
        guard cursorTimer == nil else { return }
        let timer = Timer(timeInterval: 0.45, repeats: true) { _ in
            DispatchQueue.main.async {
                self.cursorVisible.toggle()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        cursorTimer = timer
    }

    private func finishImmediately() {
        stopTimers()
        shownCount = text.count
        cursorVisible = false
    }

    private func stopDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    private func stopTimers() {
        stopDisplayTimer()
        cursorTimer?.invalidate()
        cursorTimer = nil
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    let isStreaming: Bool
    let showFooter: Bool
    let replySpeed: String?
    let canRegenerate: Bool
    let onRegenerate: () -> Void
    let onShare: () -> Void
    let onDelete: (UUID) -> Void
    @State private var thinkingExpanded: Bool = false

    private var isUser: Bool {
        return message.role == .user
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if !isUser {
                AssistantAvatar()
            }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
                messageContentView
                if showFooter, let replySpeed = replySpeed {
                    footerView(replySpeed: replySpeed)
                }
            }
            .padding(isUser ? EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12) : EdgeInsets())
            .background(isUser ? AppPalette.accent : Color.clear)
            .foregroundColor(isUser ? Color.white : AppPalette.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: isUser ? 300 : .infinity, alignment: isUser ? .trailing : .leading)
            .contextMenu {
                Button(LocalizedKey.copy.text) {
                    UIPasteboard.general.string = message.content
                }
                Button(LocalizedKey.share.text) {
                    onShare()
                }
                if !isUser {
                    Button(LocalizedKey.retry.text) {
                        onRegenerate()
                    }
                }
                Button(role: .destructive) {
                    onDelete(message.id)
                } label: {
                    Label(LocalizedKey.deleteMessage.text, systemImage: "trash")
                }
            }
            if isUser {
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var messageContentView: some View {
        if let thinking = message.safeThinking {
            ThinkingCardView(text: thinking, expanded: $thinkingExpanded)
        }
        if message.content.isEmpty && message.codeBlocks.isEmpty && message.safeThinking == nil {
            ProgressView()
        } else {
            TypewriterText(text: message.content, animate: isStreaming)
        }
        ForEach(message.codeBlocks) { block in
            CodeCardView(block: block)
        }
        if !message.safeWebSources.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(LocalizedKey.webSources.text)
                    .font(.caption2)
                    .foregroundColor(AppPalette.secondaryText)
                ForEach(message.safeWebSources) { source in
                    sourceLink(source)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func sourceLink(_ source: WebSource) -> some View {
        if let url = URL(string: source.urlString) {
            Link(destination: url) {
                Text(source.title.isEmpty ? source.urlString : source.title)
                    .font(.caption)
                    .foregroundColor(AppPalette.accent)
            }
        } else {
            Text(source.urlString)
                .font(.caption)
                .foregroundColor(AppPalette.secondaryText)
        }
    }

    private func footerView(replySpeed: String) -> some View {
        HStack(spacing: 6) {
            Button {
                UIPasteboard.general.string = message.content
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.caption2)
            }
            if canRegenerate {
                Button {
                    onRegenerate()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2)
                }
                .accessibilityLabel(LocalizedKey.retry.text)
            }
            Button {
                onShare()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.caption2)
            }
            .accessibilityLabel(LocalizedKey.share.text)
            Text(replySpeed)
                .font(.caption2)
                .foregroundColor(AppPalette.secondaryText)
            Spacer()
        }
    }
}

private struct ThinkingCardView: View {
    let text: String
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "leaf.fill")
                        .font(.caption)
                    Text(LocalizedKey.thinking.text)
                        .font(.caption)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                }
                .foregroundColor(AppPalette.secondaryText)
                .contentShape(Rectangle())
            }

            if expanded {
                Text(.init(text))
                    .font(.caption)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundColor(AppPalette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .background(AppPalette.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// 新对话空状态：居中图标、应用名、副标题与模型 / 上下文 / 地址信息行。
private struct ChatEmptyState: View {
    let modelName: String
    let address: String

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .stroke(AppPalette.accent.opacity(0.18), lineWidth: 1)
                    .frame(width: 170, height: 170)
                Circle()
                    .fill(AppPalette.accent.opacity(0.10))
                    .frame(width: 150, height: 150)
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(AppPalette.accent)
                    .frame(width: 74, height: 74)
                    .overlay(
                        Image(systemName: "leaf.fill")
                            .font(.title)
                            .foregroundColor(Color.white)
                    )
            }

            HStack(spacing: 0) {
                Text("Local ")
                    .foregroundColor(AppPalette.primaryText)
                Text("AI")
                    .foregroundColor(AppPalette.accent)
            }
            .font(.system(size: 32, weight: .bold))

            Text("在本地设备上运行。100% 本地，无需联网。")
                .font(.subheadline)
                .foregroundColor(AppPalette.secondaryText)

            VStack(spacing: 0) {
                infoRow(label: "模型", value: modelName)
                // 现有模型元数据未携带上下文窗口；参考图先展示 65,536，后续接入真实配置后替换。
                infoRow(label: "上下文", value: "65,536 个 token")
                infoRow(label: "地址", value: address)
            }
            .padding(.horizontal, 12)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
    }

    private func infoRow(label: String, value: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                    .foregroundColor(AppPalette.secondaryText)
                Spacer()
                Text(value)
                    .foregroundColor(AppPalette.primaryText)
                    .lineLimit(1)
            }
            .padding(.vertical, 12)
            Divider()
                .background(AppPalette.accent.opacity(0.25))
        }
    }
}

struct CodeCardView: View {
    let block: CodeBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(block.title)
                Spacer()
                Button(LocalizedKey.copy.text) {
                    UIPasteboard.general.string = block.code
                }
            }
            ScrollView(.horizontal) {
                Text(block.code)
                    .font(.system(.caption, design: .monospaced))
            }
        }
        .padding(10)
        .background(AppPalette.secondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contextMenu {
            Button(LocalizedKey.copy.text) {
                UIPasteboard.general.string = block.code
            }
        }
    }
}

// 历史会话列表：恢复此前消息与附件，也可滑动删除旧会话。
private struct ChatHistoryView: View {
    @ObservedObject var chat: ChatStore
    @Binding var isPresented: Bool

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    var body: some View {
        NavigationStack {
            List {
                if chat.sessions.isEmpty {
                    Text(LocalizedKey.emptyChatHistory.text)
                        .foregroundColor(AppPalette.secondaryText)
                }
                ForEach(chat.sessions) { session in
                    Button {
                        chat.loadSession(id: session.id)
                        isPresented = false
                    } label: {
                        AppRowView(
                            icon: "clock",
                            title: session.title,
                            subtitle: "\(dateFormatter.string(from: session.updatedAt)) · \(session.messageCount)",
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            chat.deleteSession(id: session.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(LocalizedKey.chatHistory.text)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .destructive) {
                        chat.clearSessions()
                    } label: {
                        Text(LocalizedKey.clearHistory.text)
                    }
                    .disabled(chat.sessions.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedKey.cancel.text) {
                        isPresented = false
                    }
                }
            }
        }
    }
}

// 已发送附件清单：文件名、体积；可单独移除。
struct AttachmentStrip: View {
    let attachments: [FileAttachment]
    let remove: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { attachment in
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                        Text(attachment.fileName)
                            .font(.caption)
                        Button {
                            remove(attachment.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(AppPalette.secondaryText)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppPalette.secondaryBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }
}
