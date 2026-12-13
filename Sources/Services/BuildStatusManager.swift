import Foundation
import Combine

// 构建状态管理：保存本机构建历史记录；App 内查看进度、成功 / 失败状态与日志摘要。
// 公开仓库通过 GitHub Actions 公开接口回读最近 main 分支构建记录；网络不可用时保留本机缓存。
final class BuildStatusManager: ObservableObject {
    @Published var records: [BuildRecord] = []
    @Published var isRefreshing: Bool = false
    let repositoryOwner = "15736758110-ai"
    let repositoryName = "local-ai-ios"
    private let store = JsonStore<BuildRecord>(fileName: "build_records")
    private let dateFormatter = ISO8601DateFormatter()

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

    // 从 GitHub Actions 公开接口拉取最近 main 分支构建；接口失败时不清空本机已有缓存。
    func refreshRuns(completion: ((Bool) -> Void)? = nil) {
        guard !isRefreshing else {
            completion?(false)
            return
        }
        guard let url = URL(string: "https://api.github.com/repos/\(repositoryOwner)/\(repositoryName)/actions/runs?per_page=10&branch=main") else {
            completion?(false)
            return
        }

        isRefreshing = true
        var request = URLRequest(url: url)
        request.setValue("local-ai-ios-app", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshing = false
                guard error == nil,
                      let httpResponse = response as? HTTPURLResponse,
                      httpResponse.statusCode == 200,
                      let data = data,
                      let decoded = try? JSONDecoder().decode(WorkflowRunsResponse.self, from: data) else {
                    completion?(false)
                    return
                }

                self.records = decoded.workflowRuns.map { self.makeRecord(from: $0) }
                self.persist()
                completion?(true)
            }
        }.resume()
    }

    private func makeRecord(from summary: WorkflowRunSummary) -> BuildRecord {
        let status = resolveStatus(status: summary.status, conclusion: summary.conclusion)
        let startedAt = date(from: summary.createdAt)
        let finishedAt = isFinishedStatus(status) ? date(from: summary.updatedAt) : nil
        let commitShort = String((summary.headSha ?? "").prefix(8))
        let conclusion = summary.conclusion ?? summary.status ?? ""
        let summaryText = [summary.name ?? "", conclusion].joined(separator: " · ")

        return BuildRecord(
            runNumber: String(summary.runNumber ?? 0),
            status: status,
            branch: summary.headBranch ?? "main",
            commitShort: commitShort,
            startedAt: startedAt,
            finishedAt: finishedAt,
            logSummary: summaryText,
            artifactName: nil
        )
    }

    private func resolveStatus(status: String?, conclusion: String?) -> BuildRecord.BuildStatus {
        guard let status = status else {
            return .queued
        }
        guard status == "completed" else {
            return status == "in_progress" ? .running : .queued
        }
        switch conclusion {
        case "success":
            return .succeeded
        case "failure":
            return .failed
        case "cancelled":
            return .cancelled
        default:
            return .running
        }
    }

    private func isFinishedStatus(_ status: BuildRecord.BuildStatus) -> Bool {
        switch status {
        case .succeeded, .failed, .cancelled:
            return true
        case .queued, .running:
            return false
        }
    }

    private func date(from string: String?) -> Date {
        guard let string = string, let date = dateFormatter.date(from: string) else {
            return Date()
        }
        return date
    }

    private func persist() {
        store.save(records)
    }
}

private struct WorkflowRunsResponse: Codable {
    let workflowRuns: [WorkflowRunSummary]

    enum CodingKeys: String, CodingKey {
        case workflowRuns = "workflow_runs"
    }
}

private struct WorkflowRunSummary: Codable {
    let name: String?
    let status: String?
    let conclusion: String?
    let headBranch: String?
    let headSha: String?
    let runNumber: Int?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case name
        case status
        case conclusion
        case headBranch = "head_branch"
        case headSha = "head_sha"
        case runNumber = "run_number"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}
