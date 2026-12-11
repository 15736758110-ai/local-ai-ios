import SwiftUI
import UIKit

// 对话页：DeepSeek / 豆包风格单列聊天气泡；底部输入框 + 语音按钮 + 发送按钮。
struct ChatView: View {
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var browserController: BrowserController
    @StateObject private var chat = ChatStore()
    @State private var inputText: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(chat.messages) { message in
                            MessageBubble(message: message)
                        }
                    }
                    .padding()
                }

                inputBar
            }
            .navigationTitle(LocalizedKey.tabChat.text)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedKey.clearChat.text) {
                        chat.clear()
                    }
                }
            }
            .onAppear {
                if let pending = chat.consumePendingCommand() {
                    chat.send(pending)
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField(LocalizedKey.inputPlaceholder.text, text: $inputText, axis: .vertical)
                .lineLimit(1...4)
                .padding(12)
                .background(AppPalette.secondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            Button {
                // TODO: 联动唤起输入法自带语音识别；识别结果回填输入框；App 不自带语音引擎、不接外部语音服务。
            } label: {
                Image(systemName: "mic")
                    .frame(width: 40, height: 40)
            }

            Button {
                if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                    inputText += pasted
                }
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .frame(width: 40, height: 40)
            }

            Button {
                sendMessage()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
            }
        }
        .padding()
    }

    private func sendMessage() {
        guard !inputText.isEmpty else {
            return
        }
        chat.send(inputText)
        inputText = ""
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
    }
}
