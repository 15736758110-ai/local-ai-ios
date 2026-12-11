import Foundation
import SwiftUI

// 代码编辑状态：支持复制 / 剪切 / 粘贴 / 手动编辑；外部代码可粘贴导入。
final class CodeEditorViewModel: ObservableObject {
    @Published var code: String = ""
    @Published var language: String = "swift"
    @Published var fileName: String = "ContentView.swift"

    func paste(_ text: String) {
        code += text
    }

    func replaceSelection(with text: String) {
        // TODO: 替换当前选中文本；剪切 = 复制选中内容后移除选区。
        code = text
    }
}
