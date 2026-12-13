import Foundation
import UIKit

// 代码编辑状态：支持复制 / 剪切 / 粘贴 / 手动编辑；外部代码可粘贴导入。
final class CodeEditorViewModel: ObservableObject {
    @Published var code: String = ""
    @Published var language: String = "swift"
    @Published var fileName: String = "ContentView.swift"
    @Published var localPath: String = ""
    @Published var saveMessage: String?
    @Published var saveFailed: Bool = false

    func load(code: String, fileName: String, language: String, localPath: String) {
        self.code = code
        self.fileName = fileName.isEmpty ? "ContentView.swift" : fileName
        self.language = language.isEmpty ? "swift" : language
        self.localPath = localPath
        saveMessage = nil
        saveFailed = false
    }

    func paste(_ text: String) {
        code += text
    }

    // 剪切：把当前代码复制到剪贴板后清空编辑区；选区级替换在后续版本细化。
    func cut() {
        UIPasteboard.general.string = code
        code = ""
    }

    func replaceSelection(with text: String) {
        // 第一版为整段替换；选区定位与局部替换随 TextEditor 选区接口细化。
        code = text
    }

    // 当前代码字符数；供编辑页状态与保存前占用估算。
    var codeCharacterCount: Int {
        return code.count
    }

    // 编辑文件名字符数；供代码编辑页状态与占用估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 编辑语言标识字符数；供代码编辑页元信息占用估算。
    var languageCharacterCount: Int {
        return language.count
    }

    // 编辑本机路径字符数；供代码编辑页元信息占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }

    // 把编辑结果写回本机工程文件；保存失败时返回 nil，界面保留当前编辑内容并显示原因。
    @discardableResult
    func save() -> URL? {
        guard !localPath.isEmpty else {
            saveFailed = true
            saveMessage = "尚未配置保存路径"
            return nil
        }
        let destination = URL(fileURLWithPath: localPath)
        do {
            try code.write(to: destination, atomically: true, encoding: .utf8)
            saveFailed = false
            saveMessage = "已保存"
            return destination
        } catch {
            saveFailed = true
            saveMessage = "保存失败：\(error.localizedDescription)"
            return nil
        }
    }
}
