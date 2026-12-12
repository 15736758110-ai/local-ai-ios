import Foundation

// 模板生成工程清单：记录工程名、生成文件列表和生成时间。
// 清单先保存为本机 JSON；后续完整 Xcode 工程生成可按清单补齐目录、入口文件和资源引用。
struct GeneratedProjectManifest: Identifiable, Codable {
    let id: UUID
    var projectName: String
    var files: [GeneratedProjectFile]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        projectName: String,
        files: [GeneratedProjectFile],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.projectName = projectName
        self.files = files
        self.createdAt = createdAt
    }

    // 清单内工程文件数量；供多文件工程清单角标展示。
    var fileCount: Int {
        return files.count
    }

    // 清单内全部代码字符总数；供工程代码规模估算。
    var totalContentCharacterCount: Int {
        var total = 0
        for file in files {
            total += file.contentCharacterCount
        }
        return total
    }

    // 清单内全部相对路径字符总数；供工程清单元信息占用估算。
    var totalPathCharacterCount: Int {
        var total = 0
        for file in files {
            total += file.pathCharacterCount
        }
        return total
    }

    // 工程名字符数；供清单元信息占用估算。
    var projectNameCharacterCount: Int {
        return projectName.count
    }
}
