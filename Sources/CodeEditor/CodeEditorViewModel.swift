import Foundation
import UIKit

final class CodeEditorViewModel: ObservableObject {
    @Published var code: String = ""
    @Published var language: String = "swift"
    @Published var fileName: String = "ContentView.swift"
    @Published var localPath: String = ""

    func load(code: String, fileName: String, language: String, localPath: String) {
        self.code = code
        self.fileName = fileName
        self.language = language
        self.localPath = localPath
    }

    func paste(_ text: String) {
        code += text
    }

    func cut() {
        UIPasteboard.general.string = code
        code = ""
    }

    func replaceSelection(with text: String) {
        code = text
    }

    @discardableResult
    func save() -> URL? {
        guard !localPath.isEmpty else {
            return nil
        }
        let destination = URL(fileURLWithPath: localPath)
        do {
            try code.write(to: destination, atomically: true, encoding: .utf8)
            return destination
        } catch {
            return nil
        }
    }
}
