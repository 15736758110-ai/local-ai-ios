import SwiftUI
import UIKit

// 代码编辑界面：代码区手动编辑，支持复制、剪切、外部粘贴导入、清空和保存。
struct CodeEditorView: View {
    @StateObject private var editor = CodeEditorViewModel()
    private let initialCode: String
    private let initialFileName: String
    private let initialLanguage: String
    private let initialPath: String

    init(code: String = "", fileName: String = "ContentView.swift", language: String = "swift", localPath: String = "") {
        initialCode = code
        initialFileName = fileName
        initialLanguage = language
        initialPath = localPath
    }

    // 当前代码语言标识字符数；供编辑页状态展示。
    private var languageCharacterCount: Int {
        return editor.language.count
    }

    // 编辑文件名字符数；供编辑页元信息展示。
    private var fileNameCharacterCount: Int {
        return editor.fileName.count
    }

    // 编辑本机路径字符数；供编辑页元信息展示。
    private var localPathCharacterCount: Int {
        return editor.localPath.count
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(editor.fileName)
                    Text(editor.language)
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                    Spacer()
                    Button(LocalizedKey.copy.text) {
                        UIPasteboard.general.string = editor.code
                    }
                    Button(LocalizedKey.cut.text) {
                        editor.cut()
                    }
                    Button(LocalizedKey.paste.text) {
                        if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                            editor.paste(pasted)
                        }
                    }
                    Button(LocalizedKey.clear.text) {
                        editor.replaceSelection(with: "")
                    }
                    Button(LocalizedKey.save.text) {
                        editor.save()
                    }
                    if !editor.code.isEmpty {
                        ShareLink(item: editor.code) {
                            Label(LocalizedKey.share.text, systemImage: "square.and.arrow.up")
                        }
                    }
                }

                TextEditor(text: $editor.code)
                    .font(.system(.caption, design: .monospaced))
                    .background(AppPalette.secondaryBackground)

                if let saveMessage = editor.saveMessage {
                    Text(saveMessage)
                        .font(.caption)
                        .foregroundColor(editor.saveFailed ? Color.red : Color.green)
                }
                Text("\(LocalizedKey.memoryStatus.text)：\(ByteFormat.characters(editor.code.count))")
                    .font(.caption)
                    .foregroundColor(AppPalette.secondaryText)
            }
            .padding()
            .navigationTitle(LocalizedKey.codeEditor.text)
            .onAppear {
                editor.load(code: initialCode, fileName: initialFileName, language: initialLanguage, localPath: initialPath)
            }
        }
    }
}
