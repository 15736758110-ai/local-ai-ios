import Foundation

// 浏览器脚本：可导入、独立开关启停；仅作用于浏览器页面，不访问本机其他数据。
struct ScriptInfo: Identifiable, Codable {
    let id: UUID
    var name: String
    var source: String
    var sourcePath: String
    var isEnabled: Bool
    var createdAt: Date

    init(id: UUID = UUID(), name: String, source: String, sourcePath: String, isEnabled: Bool, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.source = source
        self.sourcePath = sourcePath
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }

    // 脚本名称字符数；供脚本清单占用与状态排查估算。
    var nameCharacterCount: Int {
        return name.count
    }

    // 脚本源码字符数；供脚本条目上下文占用估算。
    var sourceCharacterCount: Int {
        return source.count
    }

    // 脚本本机路径字符数；供脚本条目元信息占用估算。
    var sourcePathCharacterCount: Int {
        return sourcePath.count
    }
}

// 脚本管理协议：导入、启停、删除、列表刷新。
protocol ScriptManaging: ObservableObject {
    var scripts: [ScriptInfo] { get }
    func importScript(fileURL: URL)
    func toggleScript(id: UUID)
    func removeScript(id: UUID)
    func refreshScriptList()
}

// 脚本管理实现：脚本文件放在本机 Scripts 目录，元数据持久化；
// 开关状态只影响注入浏览器页面，不读取本机其他应用数据。
final class ScriptManager: ObservableObject, ScriptManaging {
    @Published var scripts: [ScriptInfo] = []
    @Published var importError: String?
    private let store = JsonStore<ScriptInfo>(fileName: "installed_scripts")

    init() {
        refreshScriptList()
    }

    func importScript(fileURL: URL) {
        importError = nil
        let extensionName = fileURL.pathExtension.lowercased()
        guard extensionName == "js" else {
            importError = "浏览器脚本仅支持 .js 文件"
            return
        }
        do {
            _ = try AppDirectories.copyFile(from: fileURL, to: AppDirectories.scripts)
            refreshScriptList()
        } catch {
            importError = error.localizedDescription
            refreshScriptList()
        }
    }

    func toggleScript(id: UUID) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else {
            return
        }
        scripts[index].isEnabled.toggle()
        persist()
    }

    func removeScript(id: UUID) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else {
            return
        }
        let info = scripts[index]
        AppDirectories.removeFile(at: URL(fileURLWithPath: info.sourcePath))
        scripts.remove(at: index)
        persist()
    }

    // 脚本源码预览：供设置页查看导入脚本内容；文件读取失败时返回空字符串。
    func sourceText(id: UUID) -> String {
        guard let info = scripts.first(where: { $0.id == id }) else {
            return ""
        }
        return info.source
    }

    // 脚本源码字符数：供脚本占用与上下文预览估算；空脚本返回 0。
    func sourceCharacterCount(id: UUID) -> Int {
        guard let info = scripts.first(where: { $0.id == id }) else {
            return 0
        }
        return info.source.count
    }

    // 全部脚本数量；供脚本分区角标展示。
    var totalScriptCount: Int {
        return scripts.count
    }

    // 已启用脚本数量；供脚本分区角标展示。
    var enabledScriptCount: Int {
        var count = 0
        for script in scripts {
            if script.isEnabled {
                count += 1
            }
        }
        return count
    }

    // 已停用脚本数量；供脚本分区角标展示。
    var disabledScriptCount: Int {
        return scripts.count - enabledScriptCount
    }

    // 全部脚本源码总字符数；供脚本缓存占用估算。
    var totalSourceCharacterCount: Int {
        var total = 0
        for script in scripts {
            total += script.source.count
        }
        return total
    }

    // 本机脚本文件总字节数；供脚本目录存储占用汇总展示。
    var totalScriptByteCount: Int64 {
        var total: Int64 = 0
        for script in scripts {
            let fileURL = URL(fileURLWithPath: script.sourcePath)
            total += AppDirectories.fileSize(of: fileURL)
        }
        return total
    }

    func refreshScriptList() {
        let files = AppDirectories.files(
            in: AppDirectories.scripts,
            extensions: ["js", "user.js"]
        )
        let persisted = store.load()
        var result: [ScriptInfo] = []

        for file in files {
            let source = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            let existing = persisted.first(where: { $0.sourcePath == file.path })
            let info = ScriptInfo(
                id: existing?.id ?? UUID(),
                name: existing?.name ?? file.deletingPathExtension().lastPathComponent,
                source: source,
                sourcePath: file.path,
                isEnabled: existing?.isEnabled ?? true,
                createdAt: existing?.createdAt ?? Date()
            )
            result.append(info)
        }

        scripts = result
        persist()
    }

    private func persist() {
        store.save(scripts)
    }
}
