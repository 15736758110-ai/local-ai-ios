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
    @Published var lastManifestFilePath: String = ""
    @Published var lastProjectConfigFilePath: String = ""
    @Published var lastProjectConfigContent: String = ""
    @Published var generatedFiles: [GeneratedProjectFile] = []
    @Published var generatedValidationIssues: [String] = []
    @Published var generatedProjectCount: Int = 0
    @Published var importError: String?
    private let store = JsonStore<TemplateInfo>(fileName: "installed_templates")

    init() {
        refreshTemplateList()
    }

    func importTemplate(fileURL: URL) {
        importError = nil
        let extensionName = fileURL.pathExtension.lowercased()
        let allowedExtensions = ["swift", "json", "zip", "txt", "plist"]
        guard allowedExtensions.contains(extensionName) else {
            importError = "模板仅支持 Swift、JSON、TXT、Plist 或 ZIP 文件"
            return
        }
        do {
            _ = try AppDirectories.copyFile(from: fileURL, to: AppDirectories.templates)
            refreshTemplateList()
        } catch {
            importError = error.localizedDescription
            refreshTemplateList()
        }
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

    // 把多文件拼装结果写入本机工程目录，供代码编辑区与后续提交流程读取。
    @discardableResult
    func saveAssembledProject(projectName: String, files: [GeneratedProjectFile]) -> URL? {
        guard !files.isEmpty else {
            return nil
        }
        let projectFiles = defaultProjectFiles(files: files)
        let issues = validationIssues(for: projectFiles)
        guard issues.isEmpty else {
            generatedValidationIssues = issues
            return nil
        }
        generatedValidationIssues = []

        let fileManager = FileManager.default
        let projectsFolder = AppDirectories.projects
        let sanitized = projectName.isEmpty ? "LocalApp" : projectName
        let baseName = sanitized.replacingOccurrences(of: " ", with: "-")
        let projectFolder = projectsFolder.appendingPathComponent(baseName)

        do {
            try fileManager.createDirectory(at: projectFolder, withIntermediateDirectories: true)
            var firstFilePath = ""
            var joinedContent = ""
            for file in projectFiles {
                let destination = projectFolder.appendingPathComponent(file.relativePath)
                let parentFolder = destination.deletingLastPathComponent()
                try fileManager.createDirectory(at: parentFolder, withIntermediateDirectories: true)
                try file.content.write(to: destination, atomically: true, encoding: .utf8)
                if firstFilePath.isEmpty {
                    firstFilePath = destination.path
                }
                if !joinedContent.isEmpty {
                    joinedContent += "\n\n"
                }
                joinedContent += file.content
            }
            let configContent = projectConfigurationContent(projectName: sanitized)
            let configFile = GeneratedProjectFile(
                relativePath: "project.yml",
                content: configContent,
                language: "yaml"
            )
            var savedFiles = projectFiles
            savedFiles.append(configFile)
            let configURL = projectFolder.appendingPathComponent("project.yml")
            try configContent.write(to: configURL, atomically: true, encoding: .utf8)

            generatedFiles = savedFiles
            lastGeneratedProjectName = sanitized
            lastGeneratedContent = joinedContent
            lastGeneratedFilePath = firstFilePath
            lastProjectConfigContent = configContent
            lastProjectConfigFilePath = configURL.path
            let manifest = GeneratedProjectManifest(projectName: sanitized, files: savedFiles)
            let manifestURL = projectFolder.appendingPathComponent("manifest.json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            if let manifestData = try? encoder.encode(manifest) {
                try? manifestData.write(to: manifestURL)
                lastManifestFilePath = manifestURL.path
            }
            generatedProjectCount += 1
            return projectFolder
        } catch {
            return nil
        }
    }

    // 单文件兼容入口：旧调用继续生成 ContentView.swift。
    @discardableResult
    func saveAssembledProject(projectName: String, content: String) -> URL? {
        let file = GeneratedProjectFile(
            relativePath: "ContentView.swift",
            content: content,
            language: "swift"
        )
        return saveAssembledProject(projectName: projectName, files: [file])
    }

    // 模板未提供首页、App 入口或 Info.plist 时，补入最小骨架文件，避免生成工程缺少入口与包元信息。
    private func defaultProjectFiles(files: [GeneratedProjectFile]) -> [GeneratedProjectFile] {
        var result = files
        if !result.contains(where: { $0.relativePath == "ContentView.swift" }) {
            result.append(
                GeneratedProjectFile(
                    relativePath: "ContentView.swift",
                    content: defaultContentViewSource(),
                    language: "swift"
                )
            )
        }
        if !result.contains(where: { $0.relativePath.hasSuffix("App.swift") }) {
            result.append(
                GeneratedProjectFile(
                    relativePath: "App/LocalGeneratedApp.swift",
                    content: defaultAppEntrySource(),
                    language: "swift"
                )
            )
        }
        if !result.contains(where: { $0.relativePath == "Resources/Info.plist" }) {
            result.append(
                GeneratedProjectFile(
                    relativePath: "Resources/Info.plist",
                    content: defaultInfoPlistSource(),
                    language: "plist"
                )
            )
        }
        return result
    }

    private func defaultContentViewSource() -> String {
        return """
        import SwiftUI

        struct ContentView: View {
            var body: some View {
                Text("本地生成工程")
            }
        }
        """
    }

    private func defaultAppEntrySource() -> String {
        return """
        import SwiftUI

        @main
        struct LocalGeneratedApp: App {
            var body: some Scene {
                WindowGroup {
                    ContentView()
                }
            }
        }
        """
    }

    private func defaultInfoPlistSource() -> String {
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
            <key>CFBundleDisplayName</key>
            <string>Local App</string>
            <key>CFBundleIdentifier</key>
            <string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
            <key>CFBundleExecutable</key>
            <string>$(EXECUTABLE_NAME)</string>
            <key>CFBundlePackageType</key>
            <string>APPL</string>
            <key>CFBundleShortVersionString</key>
            <string>1.0.0</string>
            <key>CFBundleVersion</key>
            <string>1</string>
            <key>UILaunchScreen</key>
            <dict/>
        </dict>
        </plist>
        """
    }

    // 生成子工程的 XcodeGen 配置骨架；入口文件、包元信息和资源引用仍需后续按具体模板补齐。
    private func projectConfigurationContent(projectName: String) -> String {
        let targetName = projectTargetName(from: projectName)
        let bundleIdentifier = "com.localaiapp." + targetName.lowercased()
        return """
        name: "\(targetName)"
        options:
          bundleIdPrefix: com.localaiapp
          deploymentTarget:
            iOS: "16.0"
        targets:
          \(targetName):
            type: application
            platform: iOS
            bundleId: \(bundleIdentifier)
            sources:
              - .
            settings:
              base:
                SWIFT_VERSION: "5.0"
                INFOPLIST_FILE: Resources/Info.plist
                CODE_SIGNING_ALLOWED: "NO"
        """
    }

    // 把工程名整理为配置文件可使用的目标名；非字母数字字符统一替换为连字符，数字开头补下划线。
    private func projectTargetName(from projectName: String) -> String {
        let base = projectName.isEmpty ? "LocalApp" : projectName
        var result = ""
        for character in base {
            if character.isLetter || character.isNumber {
                result.append(character)
            } else {
                result.append("-")
            }
        }
        if result.isEmpty {
            result = "LocalApp"
        }
        if let first = result.first, first.isNumber {
            result = "_" + result
        }
        return result
    }

    // 校验生成文件相对路径：禁止绝对路径、反斜杠、空目录、当前目录和上级目录跳转。
    private func isSafeRelativePath(_ path: String) -> Bool {
        if path.hasPrefix("/") || path.contains("\\") {
            return false
        }
        let components = path.components(separatedBy: "/")
        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                return false
            }
        }
        return true
    }

    // 汇总生成文件的路径、内容与重复项校验问题；供多文件工程生成前排查。
    private func validationIssues(for files: [GeneratedProjectFile]) -> [String] {
        var issues: [String] = []
        var seen: Set<String> = []
        for file in files {
            if file.relativePath.isEmpty {
                issues.append("生成文件路径为空")
                continue
            }
            if !isSafeRelativePath(file.relativePath) {
                issues.append("生成文件路径不安全：\(file.relativePath)")
            }
            if file.content.isEmpty {
                issues.append("生成文件内容为空：\(file.relativePath)")
            }
            if file.language.isEmpty {
                issues.append("生成文件语言标识为空：\(file.relativePath)")
            }
            if seen.contains(file.relativePath) {
                issues.append("生成文件路径重复：\(file.relativePath)")
            }
            seen.insert(file.relativePath)
        }
        return issues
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

    // 最近生成清单文件路径字符数；供工程清单排查占用估算。
    var lastManifestFilePathCharacterCount: Int {
        return lastManifestFilePath.count
    }

    // 最近生成工程配置文件路径字符数；供子工程配置排查占用估算。
    var lastProjectConfigPathCharacterCount: Int {
        return lastProjectConfigFilePath.count
    }

    // 最近生成工程配置内容字符数；供子工程配置规模估算。
    var lastProjectConfigContentCharacterCount: Int {
        return lastProjectConfigContent.count
    }

    // 本次生成的工程文件数量；供多文件工程清单角标展示。
    var generatedFileCount: Int {
        return generatedFiles.count
    }

    // 本次生成全部代码字符总数；供工程代码规模估算。
    var totalGeneratedContentCharacterCount: Int {
        var total = 0
        for file in generatedFiles {
            total += file.contentCharacterCount
        }
        return total
    }

    // 本次生成全部相对路径字符总数；供工程文件清单元信息占用估算。
    var totalGeneratedPathCharacterCount: Int {
        var total = 0
        for file in generatedFiles {
            total += file.pathCharacterCount
        }
        return total
    }

    // 生成文件校验问题数量；供多文件工程生成前状态展示。
    var generatedValidationIssueCount: Int {
        return generatedValidationIssues.count
    }

    // 生成文件校验问题总字符数；供校验信息规模估算。
    var totalGeneratedValidationIssueCharacterCount: Int {
        var total = 0
        for issue in generatedValidationIssues {
            total += issue.count
        }
        return total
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
