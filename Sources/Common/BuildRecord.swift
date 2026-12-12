import Foundation

// 云端打包构建状态记录：App 内查看构建进度、成功 / 失败状态与日志入口。
// 第一版流水线由 GitHub Actions 触发；本模型在本机保存历史记录，供设置或构建页展示。
struct BuildRecord: Identifiable, Codable {
    let id: UUID
    var runNumber: String
    var status: BuildStatus
    var branch: String
    var commitShort: String
    var startedAt: Date
    var finishedAt: Date?
    var logSummary: String
    var artifactName: String?

    enum BuildStatus: String, Codable {
        case queued
        case running
        case succeeded
        case failed
        case cancelled
    }

    init(id: UUID = UUID(), runNumber: String, status: BuildStatus, branch: String, commitShort: String, startedAt: Date, finishedAt: Date? = nil, logSummary: String, artifactName: String? = nil) {
        self.id = id
        self.runNumber = runNumber
        self.status = status
        self.branch = branch
        self.commitShort = commitShort
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.logSummary = logSummary
        self.artifactName = artifactName
    }

    // 构建是否已结束：成功、失败、取消均视为结束；排队与构建中未结束。
    var isFinished: Bool {
        switch status {
        case .succeeded, .failed, .cancelled:
            return true
        case .queued, .running:
            return false
        }
    }

    // 日志摘要字符数；供构建记录占用估算。
    var logCharacterCount: Int {
        return logSummary.count
    }

    // 构建耗时秒数；未结束时返回 0。
    var durationSeconds: Double {
        guard let finishedAt = finishedAt else {
            return 0
        }
        return finishedAt.timeIntervalSince(startedAt)
    }
}
