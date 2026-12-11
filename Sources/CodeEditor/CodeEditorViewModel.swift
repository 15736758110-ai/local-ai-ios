import Foundation
import UIKit

// 代码编辑状态：支持复制 / 剪切 / 粘贴 / 手动编辑；外部代码可粘贴导入。
final class CodeEditorViewModel: ObservableObject {
    @Published var code: String = ""
    @Published var language: String = "swift"
    @Published var fileName: String = "ContentView.swift"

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
}
