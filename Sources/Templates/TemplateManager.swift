import Foundation

// 外部模板描述：从本机文件夹 / GitHub 下载，拼装进生成的工程代码。
struct TemplateInfo: Identifiable, Codable {
    let id: String
    var name: String
    var version: String
    var fileName: String
    var category: String
    var localPath: String

    // 模板名称字符数；供模板清单占用与状态排查估算。
    var nameCharacterCount: Int {
        return name.count
    }

    // 模板版本字符数；供模板清单元信息占用估算。
    var versionCharacterCount: Int {
        return version.count
    }

    // 模板文件名字符数；供模板清单元信息占用估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 模板本机路径字符数；供模板清单上下文占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }

    // 模板分类字符数；供模板清单元信息占用估算。
    var categoryCharacterCount: Int {
        return category.count
    }
}

// 模板管理协议：下载、导入、拼装、列表刷新。
protocol TemplateManaging: ObservableObject {
    var templates: [TemplateInfo] { get }
    func importTemplate(fileURL: URL)
    func assemble(projectName: String, templateId: String, parameters: [String: String]) -> String
    func refreshTemplateList()
}

// 模板管理实现：模板文件保存在本机 Templates 目录；
// 拼装时把 {{参数名}} 占位符替换为实际参数；拼装结果可导出到本机工程目录。
final class TemplateManager: ObservableObject, TemplateManaging {
    @Published var templates: [TemplateInfo] = []
    @Published var lastGeneratedProjectName: String = ""
    @Published var lastGeneratedContent: String = ""
    @Published var lastGeneratedFilePath: String = ""
    @Published var generatedProjectCount: Int = 0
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

    // 模板占位符清单：拼装前列出未替换的参数名，供界面提示缺失参数。
    func placeholderKeys(templateId: String) -> [String] {
        guard let template = templates.first(where: { $0.id == templateId }) else {
            return []
        }
        let text = (try? String(contentsOfFile: template.localPath, encoding: .utf8)) ?? ""
        var keys: [String] = []
        var searchStart = text.startIndex

        while true {
            guard let openRange = text[searchStart...].range(of: "{{") else {
                break
            }
            let afterOpen = text.index(openRange.lowerBound, offsetBy: 2)
            guard let closeRange = text[afterOpen...].range(of: "}}") else {
                break
            }
            let key = String(text[afterOpen..<closeRange.lowerBound])
            if !keys.contains(key) {
                keys.append(key)
            }
            searchStart = text.index(after: closeRange.lowerBound)
        }
        return keys
    }

    // 拼装结果字符数；供模板预览与代码编辑页占用估算。
    func assembledCharacterCount(projectName: String, templateId: String, parameters: [String: String]) -> Int {
        let result = assemble(projectName: projectName, templateId: templateId, parameters: parameters)
        return result.count
    }

    // 模板占位符参数数量；供缺失参数提示与模板状态展示。
    func placeholderKeyCount(templateId: String) -> Int {
        return placeholderKeys(templateId: templateId).count
    }

    // 拼装前仍缺少的参数名；projectName 由工程名自动填入，不计为缺失参数。
    func missingParameterKeys(templateId: String, parameters: [String: String]) -> [String] {
        return placeholderKeys(templateId: templateId).filter { key in
            if key == "projectName" {
                return false
            }
            let value = parameters[key] ?? ""
            return value.isEmpty
        }
    }

    // 拼装前缺少的参数数量；供模板参数完整性提示。
    func missingParameterCount(templateId: String, parameters: [String: String]) -> Int {
        return missingParameterKeys(templateId: templateId, parameters: parameters).count
    }

    // 拼装结果中仍未替换的占位符数量；供判断模板代码是否可直接进入工程生成。
    func unresolvedPlaceholderCount(projectName: String, templateId: String, parameters: [String: String]) -> Int {
        let assembled = assemble(projectName: projectName, templateId: templateId, parameters: parameters)
        var count = 0
        var searchStart = assembled.startIndex
        while true {
            guard let openRange = assembled[searchStart...].range(of: "{{") else {
                break
            }
            let afterOpen = assembled.index(openRange.lowerBound, offsetBy: 2)
            guard let closeRange = assembled[afterOpen...].range(of: "}}") else {
                break
            }
            count += 1
            searchStart = assembled.index(after: closeRange.lowerBound)
        }
        return count
    }

    // 拼装结果是否参数完整；缺少参数或仍残留占位符时返回 false。
    func assembledIsComplete(projectName: String, templateId: String, parameters: [String: String]) -> Bool {
        let missing = missingParameterCount(templateId: templateId, parameters: parameters)
        let unresolved = unresolvedPlaceholderCount(
            projectName: projectName,
            templateId: templateId,
            parameters: parameters
        )
        return missing == 0 && unresolved == 0
    }

    // 全部模板数量；供模板分区角标展示。
    var totalTemplateCount: Int {
        return templates.count
    }

    // 本机模板文件总字节数；供模板目录存储占用汇总展示。
    var totalTemplateByteCount: Int64 {
        var total: Int64 = 0
        for template in templates {
            let fileURL = URL(fileURLWithPath: template.localPath)
            total += AppDirectories.fileSize(of: fileURL)
        }
        return total
    }

    // 本机模板源码总字符数；供模板目录文本占用估算。
    var totalTemplateSourceCharacterCount: Int {
        var total = 0
        for template in templates {
            let text = (try? String(contentsOfFile: template.localPath, encoding: .utf8)) ?? ""
            total += text.count
        }
        return total
    }

    // 全部模板占位符数量；供模板缺失参数汇总展示。
    var totalPlaceholderKeyCount: Int {
        var total = 0
        for template in templates {
            total += placeholderKeyCount(templateId: template.id)
        }
        return total
    }

    // 把拼装结果写入本机工程目录，供代码编辑区与后续提交流程读取。
    @discardableResult
    func saveAssembledProject(projectName: String, content: String) -> URL? {
        let projectsFolder = AppDirectories.projects
        let sanitized = projectName.isEmpty ? "LocalApp" : projectName
        let baseName = sanitized.replacingOccurrences(of: " ", with: "-")
        let destination = projectsFolder.appendingPathComponent(baseName).appendingPathExtension("swift")
        do {
            try content.write(to: destination, atomically: true, encoding: .utf8)
            lastGeneratedProjectName = sanitized
            lastGeneratedContent = content
            lastGeneratedFilePath = destination.path
            generatedProjectCount += 1
            return destination
        } catch {
            return nil
        }
    }

    // 是否已有成功生成的工程文件；供代码编辑入口状态判断。
    var hasGeneratedProject: Bool {
        return !lastGeneratedFilePath.isEmpty
    }

    // 最近生成工程名称字符数；供模板生成结果占用估算。
    var lastGeneratedProjectNameCharacterCount: Int {
        return lastGeneratedProjectName.count
    }

    // 最近生成代码字符数；供模板生成结果与编辑页占用估算。
    var lastGeneratedContentCharacterCount: Int {
        return lastGeneratedContent.count
    }

    // 最近生成文件路径字符数；供模板生成结果排查占用估算。
    var lastGeneratedFilePathCharacterCount: Int {
        return lastGeneratedFilePath.count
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
