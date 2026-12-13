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
    @StateObject private var chat: ChatStore
    @StateObject private var voiceInput: VoiceInputManager

    init() {
        _chat = StateObject(wrappedValue: ChatStore())
        _voiceInput = StateObject(wrappedValue: VoiceInputManager())
    }
    @State private var inputText: String = ""
    @State private var showAttachmentImporter: Bool = false
    @State private var showHistory: Bool = false
    // 语音胶囊只聚焦输入框并弹出键盘；系统键盘听写仍需用户手动点麦克风。
    @State private var voiceMode: Bool = false
    @State private var voicePressing: Bool = false
    @State private var thinkingExpanded: Bool = true
    @State private var replyNow: Date = Date()
    @State private var clockTimer: Timer?
    @FocusState private var inputFocused: Bool

    // 当前对话消息数量；供对话页状态角标展示。
    private var messageCount: Int {
        return chat.messages.count
    }

    // 最后一条消息 ID；滚动监听按 ID 变化触发，避免整个消息数组刷新导致反复滚动。
    private var lastMessageID: UUID? {
        return chat.messages.last?.id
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.easeOut(duration: 0.22)) {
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
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        if messageCount == 0 {
                            ChatEmptyState(modelName: currentModelName, address: remoteAddress)
                                .padding(.top, 44)
                        } else {
                            LazyVStack(spacing: 12) {
                                modelStatusRow
                                if !chat.thinkingSteps.isEmpty {
                                    ThinkingStepsView(
                                        expanded: $thinkingExpanded,
                                        steps: chat.thinkingSteps,
                                        isRunning: chat.isReplying,
                                        elapsedSeconds: chat.replyElapsedSeconds(at: replyNow),
                                        tokenCount: chat.estimatedTokenCount
                                    )
                                }
                                ForEach(chat.messages) { message in
                                    let isLastMessage = message.id == chat.messages.last?.id
                                    let speedText = chat.replyStartedAt == nil ? nil : chat.replySpeed(at: replyNow)
                                    MessageBubble(
                                        message: message,
                                        isStreaming: isLastMessage && chat.isReplying,
                                        showFooter: isLastMessage && !message.content.isEmpty,
                                        replySpeed: speedText
                                    )
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                    }
                    .padding(.bottom, 16)
                    .onAppear {
                        scrollToLastMessage(proxy)
                    }
                    .onChange(of: lastMessageID) { _ in
                        scrollToLastMessage(proxy)
                    }
                    .onChange(of: chat.isReplying) { _ in
                        scrollToLastMessage(proxy)
                    }
                }

                if !chat.attachments.isEmpty {
                    AttachmentStrip(attachments: chat.attachments, remove: { id in
                        chat.removeAttachment(id: id)
                    })
                    .padding(.horizontal)
                }

                inputBar
            }
            .background(
                AppPalette.pageGradient(for: colorScheme)
                    .ignoresSafeArea()
            )
            .navigationTitle(LocalizedKey.tabChat.text)
            .navigationBarTitleDisplayMode(.inline)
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
        }
    }

    private var modelStatusRow: some View {
        HStack(spacing: 6) {
            Image(systemName: isRemoteModelActive ? "wifi" : "cpu")
                .font(.caption)
                .foregroundColor(AppPalette.secondaryText)
            Text(LocalizedKey.chatModelStatus.text)
                .font(.caption)
                .foregroundColor(AppPalette.secondaryText)
            Text(currentModelName)
                .font(.caption)
                .foregroundColor(AppPalette.primaryText)
                .lineLimit(1)
            Spacer()
            if chat.isReplying {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            reasoningStatus
            if voiceMode {
                voiceInputBar
            } else {
                textInputRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        // 与 RootTabView 中浏览器工具栏、主 Dock 之间的 4pt 间距保持一致。
        .padding(.bottom, 4)
    }

    private var reasoningStatus: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(chat.reasoningEnabled ? AppPalette.accent : AppPalette.secondaryText)
                .frame(width: 7, height: 7)
            Text(chat.reasoningEnabled ? "思考已开启：难题答得更准，但要约 1 分钟" : "思考已关闭：立即回答")
                .font(.caption)
                .foregroundColor(AppPalette.secondaryText)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppPalette.cardBackground)
        .clipShape(Capsule())
    }

    private var textInputRow: some View {
        HStack(spacing: 10) {
            Button {
                chat.toggleReasoning()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(chat.reasoningEnabled ? AppPalette.accent : AppPalette.secondaryText)
                        .frame(width: 7, height: 7)
                    Text("思考")
                        .font(.subheadline)
                }
                .foregroundColor(chat.reasoningEnabled ? AppPalette.accent : AppPalette.secondaryText)
                .padding(.horizontal, 12)
                .frame(minHeight: 38)
                .background(chat.reasoningEnabled ? AppPalette.accent.opacity(0.12) : Color.clear)
                .overlay(
                    Capsule()
                        .stroke(chat.reasoningEnabled ? AppPalette.accent.opacity(0.35) : Color.clear, lineWidth: 1)
                )
                .contentShape(Capsule())
            }
            .accessibilityLabel("思考开关")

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

            Button {
                focusInputForDictation()
            } label: {
                Image(systemName: "mic")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }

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
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .background(AppPalette.secondaryBackground)
        .clipShape(Capsule())
    }

    private var voiceCaption: String {
        return voiceInput.transcript.isEmpty ? LocalizedKey.holdToTalk.text : voiceInput.transcript
    }

    private var voiceInputBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: voicePressing ? "mic.fill" : "mic")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(voicePressing ? AppPalette.accent : AppPalette.secondaryText)
                    Text(voiceCaption)
                        .font(.body)
                        .foregroundColor(AppPalette.secondaryText)
                        .lineLimit(1)
                    Spacer()
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 14)
                .background(voicePressing ? AppPalette.accent.opacity(0.12) : AppPalette.secondaryBackground)
                .clipShape(Capsule())
                .contentShape(Rectangle())
                .onLongPressGesture(
                    minimumDuration: 0.25,
                    maximumDistance: .infinity,
                    pressing: { pressing in
                        voicePressing = pressing
                        if pressing {
                            voiceInput.start()
                        } else {
                            voiceInput.stop()
                            if !voiceInput.transcript.isEmpty {
                                inputText = voiceInput.transcript
                            }
                            switchToTextInput()
                        }
                    },
                    perform: {}
                )

                Button {
                    voiceInput.stop()
                    switchToTextInput()
                } label: {
                    Image(systemName: "keyboard")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(AppPalette.secondaryBackground))
                        .contentShape(Rectangle())
                }

                Button {
                    showAttachmentImporter = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(AppPalette.secondaryBackground))
                        .contentShape(Rectangle())
                }
            }

            if let error = voiceInput.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(AppPalette.danger)
                    .padding(.horizontal, 14)
            }
        }
        .padding(.horizontal, 8)
    }

    private func focusInputForDictation() {
        voiceMode = false
        inputFocused = true
    }

    private func switchToTextInput() {
        voiceInput.stop()
        voicePressing = false
        voiceMode = false
        inputFocused = true
    }

    private func sendMessage() {
        guard !inputText.isEmpty else {
            return
        }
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
            return "思考中… \(elapsedSeconds) s · \(tokenCount)"
        }
        return "思考了 \(elapsedSeconds) 秒 · \(tokenCount) 个 token"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    VStack(alignment: .leading, spacing: 10) {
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
                .padding(12)
                .background(AppPalette.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

// 逐字上屏：流式输出按小段时间间隔追加到可见文本；静态消息和结束后的最终文本直接完整显示。
struct TypewriterText: View {
    let text: String
    let animate: Bool
    @State private var shownCount: Int = 0
    @State private var timer: Timer?

    var body: some View {
        Text(String(text.prefix(shownCount)))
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
                stopTimer()
            }
    }

    private func configureAnimation() {
        if !animate {
            finishImmediately()
            return
        }
        if shownCount > text.count {
            shownCount = 0
        }
        guard shownCount < text.count else {
            stopTimer()
            return
        }
        stopTimer()
        let nextTimer = Timer(timeInterval: 0.016, repeats: true) { _ in
            DispatchQueue.main.async {
                shownCount = min(text.count, shownCount + 2)
                if shownCount >= text.count {
                    stopTimer()
                }
            }
        }
        RunLoop.main.add(nextTimer, forMode: .common)
        timer = nextTimer
    }

    private func finishImmediately() {
        stopTimer()
        shownCount = text.count
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    let isStreaming: Bool
    let showFooter: Bool
    let replySpeed: String?
    @State private var thinkingExpanded: Bool = true

    private var isUser: Bool {
        return message.role == .user
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if !isUser {
                AssistantAvatar()
            }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                messageContentView
                if showFooter, let replySpeed = replySpeed {
                    footerView(replySpeed: replySpeed)
                }
            }
            .padding(isUser ? 12 : 0)
            .background(isUser ? AppPalette.accent : Color.clear)
            .foregroundColor(isUser ? Color.white : AppPalette.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: isUser ? 280 : .infinity, alignment: isUser ? .trailing : .leading)
            .contextMenu {
                Button(LocalizedKey.copy.text) {
                    UIPasteboard.general.string = message.content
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
        VStack(alignment: .leading, spacing: 8) {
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
                Text(text)
                    .font(.caption)
                    .foregroundColor(AppPalette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(AppPalette.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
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
