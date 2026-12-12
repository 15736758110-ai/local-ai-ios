import Foundation
import Combine

// 本机仓库改动记录：为后续 App 内提交到私有 GitHub 仓库预留变更清单。
// 第一版只保存文件路径、改动类型、代码字符数和提交说明；真实网络提交与鉴权在后续批次接入。
struct RepositoryChangeRecord: Identifiable, Codable {
    let id: UUID
    var relativePath: String
    var changeKind: ChangeKind
    var contentCharacterCount: Int
    var commitMessage: String
    var createdAt: Date

    enum ChangeKind: String, Codable {
        case added
        case modified
        case deleted
    }

    init(id: UUID = UUID(), relativePath: String, changeKind: ChangeKind, contentCharacterCount: Int, commitMessage: String, createdAt: Date = Date()) {
        self.id = id
        self.relativePath = relativePath
        self.changeKind = changeKind
        self.contentCharacterCount = contentCharacterCount
        self.commitMessage = commitMessage
        self.createdAt = createdAt
    }

    // 相对路径字符数；供改动清单元信息占用估算。
    var pathCharacterCount: Int {
        return relativePath.count
    }

    // 提交说明字符数；供改动清单元信息占用估算。
    var messageCharacterCount: Int {
        return commitMessage.count
    }
}

final class RepositoryChangeManager: ObservableObject {
    @Published var records: [RepositoryChangeRecord] = []
    private let store = JsonStore<RepositoryChangeRecord>(fileName: "repository_changes")

    init() {
        records = store.load()
    }

    func addRecord(relativePath: String, changeKind: RepositoryChangeRecord.ChangeKind, content: String, commitMessage: String) {
        guard isSafeRelativePath(relativePath) else {
            return
        }
        let record = RepositoryChangeRecord(
            relativePath: relativePath,
            changeKind: changeKind,
            contentCharacterCount: content.count,
            commitMessage: commitMessage
        )
        records.insert(record, at: 0)
        persist()
    }

    // 待提交改动只允许安全相对路径；禁止绝对路径、反斜杠、当前目录和上级目录跳转。
    private func isSafeRelativePath(_ path: String) -> Bool {
        if path.isEmpty || path.hasPrefix("/") || path.contains("\\") {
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

    // 模板生成文件批量登记为待提交改动；真实 GitHub 提交仍需后续接入网络与鉴权。
    func addGeneratedFiles(_ files: [GeneratedProjectFile], projectName: String) {
        for file in files {
            addRecord(
                relativePath: file.relativePath,
                changeKind: .added,
                content: file.content,
                commitMessage: "模板生成：\(projectName)"
            )
        }
    }

    func clearRecords() {
        records.removeAll()
        persist()
    }

    func removeRecord(id: UUID) {
        records.removeAll { $0.id == id }
        persist()
    }

    // 最近一条本机改动记录；供提交入口快速查看；无记录返回 nil。
    var latestRecord: RepositoryChangeRecord? {
        return records.first
    }

    // 改动记录总数；供仓库改动角标展示。
    var recordCount: Int {
        return records.count
    }

    // 新增改动数量；供后续分组提交与改动类型统计。
    var addedRecordCount: Int {
        return count(kind: .added)
    }

    // 修改改动数量；供后续分组提交与改动类型统计。
    var modifiedRecordCount: Int {
        return count(kind: .modified)
    }

    // 删除改动数量；供后续分组提交与改动类型统计。
    var deletedRecordCount: Int {
        return count(kind: .deleted)
    }

    // 全部改动代码字符总数；供待提交内容规模估算。
    var totalContentCharacterCount: Int {
        var total = 0
        for record in records {
            total += record.contentCharacterCount
        }
        return total
    }

    // 全部提交说明字符总数；供待提交元信息规模估算。
    var totalMessageCharacterCount: Int {
        var total = 0
        for record in records {
            total += record.messageCharacterCount
        }
        return total
    }

    private func count(kind: RepositoryChangeRecord.ChangeKind) -> Int {
        var count = 0
        for record in records {
            if record.changeKind == kind {
                count += 1
            }
        }
        return count
    }

    private func persist() {
        store.save(records)
    }
}
