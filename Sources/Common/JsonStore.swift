import Foundation

// 通用 JSON 持久化：把 Codable 数组保存到 Documents 下的单个 JSON 文件。
// 模型列表、脚本列表、模板列表、对话记录、下载任务记录都复用这一套，避免重复写存取逻辑。
struct JsonStore<T: Codable> {
    let fileName: String

    private var fileURL: URL {
        AppDirectories.documents
            .appendingPathComponent(fileName)
            .appendingPathExtension("json")
    }

    func load() -> [T] {
        guard let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        guard let items = try? JSONDecoder().decode([T].self, from: data) else {
            return []
        }
        return items
    }

    func save(_ items: [T]) {
        guard let data = try? JSONEncoder().encode(items) else {
            return
        }
        try? data.write(to: fileURL)
    }

    // 持久化条目数：供设置页与状态排查查看记录规模；读取失败返回 0。
    var storedCount: Int {
        return load().count
    }

    // 持久化文件名为字符数；供记录规模与持久化状态排查估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 当前记录是否为空；供列表空态判断使用。
    var isEmpty: Bool {
        return storedCount == 0
    }
}
