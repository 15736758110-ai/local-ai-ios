import Foundation

// 本地文件统一管理：模型、模板、脚本、下载资源、生成工程文件在本机文件夹归类；
// 提供跨目录的元信息条目，供模型 / 模板板块的文件列表集中查看与操作。
struct CatalogEntry: Identifiable, Codable {
    let id: UUID
    var name: String
    var category: FileCategory
    var localPath: String
    var byteCount: Int64
    var modifiedAt: Date

    enum FileCategory: String, Codable {
        case model
        case template
        case script
        case download
        case project
        case media
    }

    init(id: UUID = UUID(), name: String, category: FileCategory, localPath: String, byteCount: Int64, modifiedAt: Date) {
        self.id = id
        self.name = name
        self.category = category
        self.localPath = localPath
        self.byteCount = byteCount
        self.modifiedAt = modifiedAt
    }

    // 文件名字符数；供文件清单占用与状态排查估算。
    var nameCharacterCount: Int {
        return name.count
    }

    // 本机路径字符数；供文件清单上下文占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }

    // 分类标识字符数；供文件清单元信息占用估算。
    var categoryRawValueCharacterCount: Int {
        return category.rawValue.count
    }
}

// 扫描各业务目录，汇总为统一文件清单；不递归系统目录，只覆盖沙盒内固定子文件夹。
enum FileCatalogScanner {
    static func scan() -> [CatalogEntry] {
        var entries: [CatalogEntry] = []

        entries.append(contentsOf: scanFolder(AppDirectories.models, category: .model))
        entries.append(contentsOf: scanFolder(AppDirectories.templates, category: .template))
        entries.append(contentsOf: scanFolder(AppDirectories.scripts, category: .script))
        entries.append(contentsOf: scanFolder(AppDirectories.downloads, category: .download))
        entries.append(contentsOf: scanFolder(AppDirectories.projects, category: .project))
        entries.append(contentsOf: scanFolder(MediaDirectories.images, category: .media))
        entries.append(contentsOf: scanFolder(MediaDirectories.videos, category: .media))
        entries.append(contentsOf: scanFolder(MediaDirectories.exports, category: .media))
        entries.append(contentsOf: scanFolder(AppDirectories.exports, category: .media))
        entries.append(contentsOf: scanFolder(MediaDirectories.directory(for: .audio), category: .media))

        entries.sort { $0.modifiedAt > $1.modifiedAt }
        return entries
    }

    // 文件清单总字节数；供本地存储占用汇总展示。
    static func totalByteCount(in entries: [CatalogEntry]) -> Int64 {
        var total: Int64 = 0
        for entry in entries {
            total += entry.byteCount
        }
        return total
    }

    // 按分类统计条目数量；供文件清单分区角标使用。
    static func count(of category: CatalogEntry.FileCategory, in entries: [CatalogEntry]) -> Int {
        var count = 0
        for entry in entries {
            if entry.category == category {
                count += 1
            }
        }
        return count
    }

    private static func scanFolder(_ folder: URL, category: CatalogEntry.FileCategory) -> [CatalogEntry] {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var result: [CatalogEntry] = []
        for url in contents {
            var size: Int64 = 0
            var modified = Date()
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]) {
                guard values.isRegularFile ?? true else { continue }
                if let fileSize = values.fileSize {
                    size = Int64(fileSize)
                }
                if let date = values.contentModificationDate {
                    modified = date
                }
            }
            let entry = CatalogEntry(
                name: url.lastPathComponent,
                category: category,
                localPath: url.path,
                byteCount: size,
                modifiedAt: modified
            )
            result.append(entry)
        }
        return result
    }
}
