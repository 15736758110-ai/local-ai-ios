import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 对话页：DeepSeek / 豆包风格单列聊天气泡；底部输入框 + 语音按钮 + 附件按钮 + 发送按钮。
struct ChatView: View {
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var browserController: BrowserController
    @EnvironmentObject var templateManager: TemplateManager
    @StateObject private var chat: ChatStore

    init() {
        _chat = StateObject(wrappedValue: ChatStore())
    }
    @State private var inputText: String = ""
    @State private var showAttachmentImporter: Bool = false
    // 语音展示态：App 不自带录音引擎，此状态只在“按住说话”外观与键盘输入外观之间切换。
    @State private var voiceMode: Bool = true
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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if !chat.thinkingSteps.isEmpty {
                            ThinkingStepsView(steps: chat.thinkingSteps)
                        }
                        ForEach(chat.messages) { message in
                            MessageBubble(message: message)
                        }
                    }
                    .padding()
                }

                if !chat.attachments.isEmpty {
                    AttachmentStrip(attachments: chat.attachments, remove: { id in
                        chat.removeAttachment(id: id)
                    })
                    .padding(.horizontal)
                }

                inputBar
            }
            .navigationTitle(LocalizedKey.tabChat.text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedKey.clearChat.text) {
                        chat.clear()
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
                allowedContentTypes: [.fileURL, .image],
                allowsMultipleSelection: true
            ) { result in
                handleAttachmentImport(result: result)
            }
        }
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            if voiceMode {
                voiceInputBar
            } else {
                textInputRow
            }
        }
        .padding()
    }

    private var textInputRow: some View {
        HStack(spacing: 10) {
            TextField(LocalizedKey.inputPlaceholder.text, text: $inputText, axis: .vertical)
                .focused($inputFocused)
                .lineLimit(1...4)
                .padding(12)
                .background(AppPalette.secondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            Button {
                sendMessage()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .frame(width: 40, height: 40)
            }
        }
    }

    private var voiceInputBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: voicePressing ? "mic.fill" : "mic")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(voicePressing ? AppPalette.accent : AppPalette.secondaryText)
                Text(LocalizedKey.holdToTalk.text)
                    .font(.body)
                    .foregroundColor(AppPalette.secondaryText)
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
                    if !pressing {
                        switchToTextInput()
                    }
                },
                perform: {}
            )

            Button {
                switchToTextInput()
            } label: {
                Image(systemName: "keyboard")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(AppPalette.secondaryBackground))
            }

            Button {
                showAttachmentImporter = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(AppPalette.secondaryBackground))
            }
        }
        .padding(.horizontal, 8)
    }

    private func switchToTextInput() {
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

    var body: some View {
        HStack {
            if message.role == .user { Spacer() }
            VStack(alignment: .leading, spacing: 8) {
                Text(message.content)
                ForEach(message.codeBlocks) { block in
                    CodeCardView(block: block)
                }
            }
            .padding(12)
            .background(AppPalette.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contextMenu {
                Button(LocalizedKey.copy.text) {
                    UIPasteboard.general.string = message.content
                }
            }
            if message.role == .assistant { Spacer() }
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
