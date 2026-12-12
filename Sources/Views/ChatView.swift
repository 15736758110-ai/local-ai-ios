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
    @FocusState private var inputFocused: Bool

    // 当前对话消息数量；供对话页状态角标展示。
    private var messageCount: Int {
        return chat.messages.count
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
                ScrollView {
                    LazyVStack(spacing: 12) {
                        modelStatusRow
                        if !chat.thinkingSteps.isEmpty {
                            ThinkingStepsView(steps: chat.thinkingSteps)
                        }
                        ForEach(chat.messages) { message in
                            MessageBubble(message: message)
                        }
                    }
                    .padding(.bottom, 100)
                }

                if !chat.attachments.isEmpty {
                    AttachmentStrip(attachments: chat.attachments, remove: { id in
                        chat.removeAttachment(id: id)
                    })
                    .padding(.horizontal)
                }

                inputBar
            }
            .padding(.bottom, 72)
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
                if let pending = chat.consumePendingCommand() {
                    chat.send(pending)
                }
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
            if voiceMode {
                voiceInputBar
            } else {
                textInputRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 6)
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

// 思考步骤分区展示：步骤标题、说明与状态图标。
struct ThinkingStepsView: View {
    let steps: [ThinkingStep]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(steps) { step in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: iconName(for: step.status))
                        .foregroundColor(AppPalette.secondaryText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.subheadline).fontWeight(.medium)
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
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func iconName(for status: ThinkingStep.StepStatus) -> String {
        switch status {
        case .pending: return "circle"
        case .running: return "arrow.clockwise"
        case .completed: return "checkmark.circle"
        case .failed: return "exclamationmark.circle"
        }
    }
}

struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool {
        return message.role == .user
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if !isUser {
                Image(systemName: "face.smiling.fill")
                    .font(.title2)
                    .foregroundColor(AppPalette.secondaryText)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(AppPalette.secondaryBackground))
            }
            VStack(alignment: .leading, spacing: 8) {
                if message.content.isEmpty && message.codeBlocks.isEmpty {
                    ProgressView()
                } else {
                    Text(message.content)
                }
                ForEach(message.codeBlocks) { block in
                    CodeCardView(block: block)
                }
            }
            .padding(12)
            .background(isUser ? AppPalette.accent : AppPalette.cardBackground)
            .foregroundColor(isUser ? Color.white : AppPalette.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: 300, alignment: isUser ? .trailing : .leading)
            .contextMenu {
                Button(LocalizedKey.copy.text) {
                    UIPasteboard.general.string = message.content
                }
            }
            if isUser { Spacer() }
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
