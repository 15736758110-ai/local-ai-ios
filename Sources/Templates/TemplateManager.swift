import Foundation

// 外部模板描述：从本机文件夹 / GitHub 下载，拼装进生成的工程代码。
struct TemplateInfo: Identifiable, Codable {
    let id: String
    var name: String
    var version: String
    var fileName: String
    var category: String
    var localPath: String
}

// 模板管理协议：下载、导入、拼装、列表刷新。
protocol TemplateManaging: ObservableObject {
    var templates: [TemplateInfo] { get }
    func importTemplate(fileURL: URL)
    func assemble(projectName: String, templateId: String, parameters: [String: String]) -> String
    func refreshTemplateList()
}

// 模板管理实现：模板文件保存在本机 Templates 目录；
// 拼装时把 {{参数名}} 占位符替换为实际参数，模板骨架与模型生成的差异代码在后续版本合并。
final class TemplateManager: ObservableObject, TemplateManaging {
    @Published var templates: [TemplateInfo] = []
    private let store = JsonStore<TemplateInfo>(fileName: "installed_templates")

    init() {
        refreshTemplateList()
    }

    func importTemplate(fileURL: URL) {
        _ = AppDirectories.copyFile(from: fileURL, to: AppDirectories.templates)
        refreshTemplateList()
    }

    func assemble(projectName: String, templateId: String, parameters: [String: String]) -> String {
        guard let template = templates.first(where: { $0.id == templateId }) else {
            return ""
        }
        var text = (try? String(contentsOfFile: template.localPath, encoding: .utf8)) ?? ""
        for key in parameters.keys {
            let token = "{{\(key)}}"
            text = text.replacingOccurrences(of: token, with: parameters[key] ?? "")
        }
        text = text.replacingOccurrences(of: "{{projectName}}", with: projectName)
        return text
    }

    func refreshTemplateList() {
        let files = AppDirectories.files(
            in: AppDirectories.templates,
            extensions: ["swift", "json", "zip", "txt", "plist"]
        )
        let persisted = store.load()
        var result: [TemplateInfo] = []

        for file in files {
            let existing = persisted.first(where: { $0.localPath == file.path })
            let info = TemplateInfo(
                id: existing?.id ?? file.lastPathComponent,
                name: existing?.name ?? file.deletingPathExtension().lastPathComponent,
                version: existing?.version ?? "1.0",
                fileName: file.lastPathComponent,
                category: existing?.category ?? "general",
                localPath: file.path
            )
            result.append(info)
        }

        templates = result
        store.save(result)
    }

    // 删除本机模板文件并移除列表。
    func removeTemplate(id: String) {
        guard let index = templates.firstIndex(where: { $0.id == id }) else {
            return
        }
        let info = templates[index]
        AppDirectories.removeFile(at: URL(fileURLWithPath: info.localPath))
        templates.remove(at: index)
        store.save(templates)
    }
}
