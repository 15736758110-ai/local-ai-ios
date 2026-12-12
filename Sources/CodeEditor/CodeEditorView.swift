import SwiftUI
import UIKit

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
                }

                TextEditor(text: $editor.code)
                    .font(.system(.caption, design: .monospaced))
                    .background(AppPalette.secondaryBackground)
            }
            .padding()
            .navigationTitle(LocalizedKey.codeEditor.text)
            .onAppear {
                editor.load(code: initialCode, fileName: initialFileName, language: initialLanguage, localPath: initialPath)
            }
        }
    }
}
