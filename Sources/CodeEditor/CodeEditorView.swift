import SwiftUI
import UIKit

// 代码编辑界面：代码区手动编辑，支持复制、剪切、外部粘贴导入、清空。
struct CodeEditorView: View {
    @StateObject private var editor = CodeEditorViewModel()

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
                }

                TextEditor(text: $editor.code)
                    .font(.system(.caption, design: .monospaced))
                    .background(AppPalette.secondaryBackground)
            }
            .padding()
            .navigationTitle(LocalizedKey.codeEditor.text)
        }
    }
}
