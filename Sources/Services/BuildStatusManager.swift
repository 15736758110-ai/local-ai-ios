import Foundation
import Combine

// 构建状态管理：保存本机构建历史记录；App 内查看进度、成功 / 失败状态与日志摘要。
// 流水线真实状态回读依赖 GitHub API，第一版预留记录模型与界面入口。
final class BuildStatusManager: ObservableObject {
    @Published var records: [BuildRecord] = []
    private let store = JsonStore<BuildRecord>(fileName: "build_records")

    init() {
        records = store.load()
    }

    func addRecord(_ record: BuildRecord) {
        records.insert(record, at: 0)
        persist()
    }

    func clearRecords() {
        records.removeAll()
        persist()
    }

    func removeRecord(id: UUID) {
        records.removeAll { $0.id == id }
        persist()
    }

    // 最近一条构建记录：供首页或状态入口快速查看上次结果；无记录返回 nil。
    var latestRecord: BuildRecord? {
        return records.first
    }

    // 构建历史记录数量；供构建分区角标展示。
    var recordCount: Int {
        return records.count
    }

    // 已完成构建记录数量；供构建分区角标展示。
    var finishedRecordCount: Int {
        var count = 0
        for record in records {
            if record.isFinished {
                count += 1
            }
        }
        return count
    }

    // 未结束构建记录数量；供构建分区角标展示。
    var unfinishedRecordCount: Int {
        return records.count - finishedRecordCount
    }

    // 全部构建日志摘要总字符数；供构建历史上下文占用估算。
    var totalLogCharacterCount: Int {
        var total = 0
        for record in records {
            total += record.logCharacterCount
        }
        return total
    }

    private func persist() {
        store.save(records)
    }
}
