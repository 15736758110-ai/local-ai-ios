import Foundation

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
}

protocol ScriptManaging: ObservableObject {
    var scripts: [ScriptInfo] { get }
    func importScript(fileURL: URL)
    func toggleScript(id: UUID)
    func removeScript(id: UUID)
    func refreshScriptList()
}

final class ScriptManager: ObservableObject, ScriptManaging {
    @Published var scripts: [ScriptInfo] = []
    private let store = JsonStore<ScriptInfo>(fileName: "installed_scripts")

    init() {
        refreshScriptList()
    }

    func importScript(fileURL: URL) {
        _ = AppDirectories.copyFile(from: fileURL, to: AppDirectories.scripts)
        refreshScriptList()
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

    func sourceText(id: UUID) -> String {
        guard let info = scripts.first(where: { $0.id == id }) else {
            return ""
        }
        return info.source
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
