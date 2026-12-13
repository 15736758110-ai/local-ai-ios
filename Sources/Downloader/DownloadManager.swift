import Foundation
import Combine
import AudioToolbox

// 下载任务状态。
enum DownloadStatus: String, Codable {
    case waiting
    case downloading
    case paused
    case completed
    case failed
    case cancelled
}

struct DownloadTask: Identifiable, Codable {
    let id: UUID
    var fileName: String
    var sourceURL: String
    var savedDirectory: String
    var progress: Double
    var speedBytesPerSecond: Int64
    var status: DownloadStatus
    var fileSizeBytes: Int64
    var localPath: String
    var failureReason: String

    init(id: UUID = UUID(), fileName: String, sourceURL: String, savedDirectory: String, progress: Double, speedBytesPerSecond: Int64, status: DownloadStatus, fileSizeBytes: Int64, localPath: String, failureReason: String) {
        self.id = id
        self.fileName = fileName
        self.sourceURL = sourceURL
        self.savedDirectory = savedDirectory
        self.progress = min(1, max(0, progress))
        self.speedBytesPerSecond = max(0, speedBytesPerSecond)
        self.status = status
        self.fileSizeBytes = max(0, fileSizeBytes)
        self.localPath = localPath
        self.failureReason = failureReason
    }

    // 旧持久化记录经过解码时不会调用初始化器；读取后统一兜底数值范围和空白字符。
    func sanitized() -> DownloadTask {
        return DownloadTask(
            id: id,
            fileName: fileName.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceURL: sourceURL.trimmingCharacters(in: .whitespacesAndNewlines),
            savedDirectory: savedDirectory.trimmingCharacters(in: .whitespacesAndNewlines),
            progress: progress,
            speedBytesPerSecond: speedBytesPerSecond,
            status: status,
            fileSizeBytes: fileSizeBytes,
            localPath: localPath.trimmingCharacters(in: .whitespacesAndNewlines),
            failureReason: failureReason.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    // 下载文件名字符数；供任务清单占用与状态排查估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 下载来源地址字符数；供任务清单占用与上下文估算。
    var sourceURLCharacterCount: Int {
        return sourceURL.count
    }

    // 保存目录字符数；供下载任务元信息占用估算。
    var savedDirectoryCharacterCount: Int {
        return savedDirectory.count
    }

    // 本机保存路径字符数；供下载任务元信息占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }
}

// 下载器协议：后台下载、断点续传；任务可暂停 / 继续 / 取消 / 重试；
// 删除任务时同时删除本机原文件。
protocol DownloadManaging: ObservableObject {
    var tasks: [DownloadTask] { get }
    func enqueue(sourceURL: String, fileName: String, directory: String)
    func pause(id: UUID)
    func resume(id: UUID)
    func cancel(id: UUID)
    func retry(id: UUID)
    func removeTaskAndFile(id: UUID)
}

// 下载器实现：URLSession 后台下载；进度、速度、状态由代理回调更新；
// 完成后文件保存到本机下载目录，播放完成提示音；删除任务记录时一并删除原文件。
final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var tasks: [DownloadTask] = []

    var mirrorEnabled: Bool = false
    var mirrorPrefixes: [String] = []
    var defaultDirectory: String = AppDirectories.downloads.lastPathComponent

    private static let mirrorHosts: Set<String> = [
        "github.com",
        "raw.githubusercontent.com",
        "objects.githubusercontent.com",
        "codeload.github.com"
    ]
    private var backgroundTasks: [UUID: URLSessionDownloadTask] = [:]
    private var taskIdentifierMap: [Int: UUID] = [:]
    private var resumeDataMap: [UUID: Data] = [:]
    private var session: URLSession!
    private let store = JsonStore<DownloadTask>(fileName: "download_tasks")

    override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(
            withIdentifier: "com.localaiapp.downloads"
        )
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        tasks = store.load().map { $0.sanitized() }
    }

    func enqueue(sourceURL: String, fileName: String, directory: String) {
        let resolvedSourceURL = mirroredDownloadURL(sourceURL)
        guard let url = URL(string: resolvedSourceURL) else {
            return
        }
        guard isValidHTTPURL(url) else {
            return
        }
        guard isSafeRelativePath(directory) else {
            return
        }
        let safeName = safeFileName(fileName, fallback: url.lastPathComponent.isEmpty ? "downloaded-file" : url.lastPathComponent)
        let task = DownloadTask(
            id: UUID(),
            fileName: safeName,
            sourceURL: sourceURL,
            savedDirectory: directory,
            progress: 0,
            speedBytesPerSecond: 0,
            status: .waiting,
            fileSizeBytes: 0,
            localPath: "",
            failureReason: ""
        )
        tasks.append(task)
        persist()
        startDownload(uuid: task.id, url: url, resumeData: nil)
    }

    func pause(id: UUID) {
        guard let task = backgroundTasks[id] else {
            return
        }
        task.cancel(byProducingResumeData: { [weak self] data in
            guard let self = self else {
                return
            }
            DispatchQueue.main.async {
                if let data = data {
                    self.resumeDataMap[id] = data
                }
                self.updateStatus(id: id, status: .paused)
            }
        })
        backgroundTasks[id] = nil
    }

    func resume(id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }) else {
            return
        }
        let resolvedSourceURL = mirroredDownloadURL(record.sourceURL)
        guard let url = URL(string: resolvedSourceURL), isValidHTTPURL(url) else {
            return
        }
        let resumeData = resumeDataMap[id]
        startDownload(uuid: id, url: url, resumeData: resumeData)
        resumeDataMap[id] = nil
    }

    func cancel(id: UUID) {
        backgroundTasks[id]?.cancel()
        backgroundTasks[id] = nil
        resumeDataMap[id] = nil
        updateStatus(id: id, status: .cancelled)
        persist()
    }

    func retry(id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }) else {
            return
        }
        guard record.status == .failed || record.status == .cancelled else {
            return
        }
        let resolvedSourceURL = mirroredDownloadURL(record.sourceURL)
        guard let url = URL(string: resolvedSourceURL), isValidHTTPURL(url) else {
            return
        }
        resumeDataMap[id] = nil
        startDownload(uuid: id, url: url, resumeData: nil)
    }

    // 打开本机已下载文件；系统无法预览时由调用方走分享或文件清单。
    func localFileURL(id: UUID) -> URL? {
        guard let record = tasks.first(where: { $0.id == id }) else {
            return nil
        }
        guard !record.localPath.isEmpty else {
            return nil
        }
        let url = URL(fileURLWithPath: record.localPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    // 判断本机文件是否存在；供界面决定能否打开或预览。
    func hasLocalFile(id: UUID) -> Bool {
        return localFileURL(id: id) != nil
    }

    // 失败原因摘要：界面展示给用户定位下载中断原因；无原因时返回空字符串。
    func failureReasonText(id: UUID) -> String {
        guard let record = tasks.first(where: { $0.id == id }) else {
            return ""
        }
        return record.failureReason
    }

    // 下载任务状态摘要；供模型请求衔接后台下载进度、完成和失败或取消状态。
    func statusSummary() -> String {
        if tasks.isEmpty {
            return ""
        }
        return "任务总数 \(totalTaskCount)，进行中 \(activeTaskCount)，已完成 \(completedTaskCount)，失败或取消 \(failedTaskCount)"
    }

    // 全部下载任务数量；供下载分区角标展示。
    var totalTaskCount: Int {
        return tasks.count
    }

    // 已完成任务数量；供下载分区角标展示。
    var completedTaskCount: Int {
        var count = 0
        for task in tasks {
            if task.status == .completed {
                count += 1
            }
        }
        return count
    }

    // 进行中任务数量；供下载分区角标展示。
    var activeTaskCount: Int {
        var count = 0
        for task in tasks {
            if task.status == .waiting || task.status == .downloading || task.status == .paused {
                count += 1
            }
        }
        return count
    }

    // 失败或已取消任务数量；供下载分区角标展示。
    var failedTaskCount: Int {
        var count = 0
        for task in tasks {
            if task.status == .failed || task.status == .cancelled {
                count += 1
            }
        }
        return count
    }

    // 等待下载任务数量；供下载分区角标展示。
    var waitingTaskCount: Int {
        var count = 0
        for task in tasks {
            if task.status == .waiting {
                count += 1
            }
        }
        return count
    }

    // 已暂停任务数量；供下载分区角标展示。
    var pausedTaskCount: Int {
        var count = 0
        for task in tasks {
            if task.status == .paused {
                count += 1
            }
        }
        return count
    }

    // 已取消任务数量；供下载分区角标展示。
    var cancelledTaskCount: Int {
        var count = 0
        for task in tasks {
            if task.status == .cancelled {
                count += 1
            }
        }
        return count
    }

    // 下载任务记录的总文件字节数；供本地下载存储占用汇总展示。
    var totalDownloadByteCount: Int64 {
        var total: Int64 = 0
        for task in tasks {
            total += max(0, task.fileSizeBytes)
        }
        return total
    }

    // 全部失败原因总字符数；供下载任务错误上下文占用估算。
    var totalFailureReasonCharacterCount: Int {
        var total = 0
        for task in tasks {
            total += task.failureReason.count
        }
        return total
    }

    // 全部下载来源地址总字符数；供下载清单上下文占用估算。
    var totalSourceURLCharacterCount: Int {
        var total = 0
        for task in tasks {
            total += task.sourceURLCharacterCount
        }
        return total
    }

    // 全部下载文件名字符数；供下载清单元信息占用估算。
    var totalFileNameCharacterCount: Int {
        var total = 0
        for task in tasks {
            total += task.fileNameCharacterCount
        }
        return total
    }

    // 全部保存目录字符数；供下载清单元信息占用估算。
    var totalSavedDirectoryCharacterCount: Int {
        var total = 0
        for task in tasks {
            total += task.savedDirectoryCharacterCount
        }
        return total
    }

    // 全部本机保存路径字符数；供下载清单元信息占用估算。
    var totalLocalPathCharacterCount: Int {
        var total = 0
        for task in tasks {
            total += task.localPathCharacterCount
        }
        return total
    }

    // 删除任务记录并删除本机已下载的原文件。
    func removeTaskAndFile(id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }) else {
            return
        }
        if !record.localPath.isEmpty {
            AppDirectories.removeFile(at: URL(fileURLWithPath: record.localPath))
        }
        resumeDataMap[id] = nil
        backgroundTasks[id] = nil
        tasks.removeAll { $0.id == id }
        persist()
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let uuid = taskIdentifierMap[downloadTask.taskIdentifier] else {
            return
        }
        guard let index = tasks.firstIndex(where: { $0.id == uuid }) else {
            return
        }
        let savedDirectory = tasks[index].savedDirectory
        let directory: URL
        if savedDirectory.isEmpty {
            directory = AppDirectories.downloads
        } else {
            directory = AppDirectories.root.appendingPathComponent(savedDirectory)
        }
        let suggestedName = downloadTask.response?.suggestedFilename ?? "downloaded-file"
        let fileName = safeFileName(tasks[index].fileName, fallback: suggestedName)
        let destination = directory.appendingPathComponent(fileName)
        AppDirectories.removeFile(at: destination)
        try? FileManager.default.moveItem(at: location, to: destination)

        DispatchQueue.main.async {
            self.tasks[index].localPath = destination.path
            self.tasks[index].fileName = fileName
            self.tasks[index].status = .completed
            self.tasks[index].progress = 1
            self.tasks[index].failureReason = ""
            self.persist()
            let playSound = UserDefaults.standard.object(forKey: "completionSoundEnabled") as? Bool ?? true
            if playSound {
                AudioServicesPlaySystemSound(1025)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let uuid = taskIdentifierMap[downloadTask.taskIdentifier] else {
            return
        }
        DispatchQueue.main.async {
            guard let index = self.tasks.firstIndex(where: { $0.id == uuid }) else {
                return
            }
            let rawProgress = totalBytesExpectedToWrite > 0
                ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
                : 0
            let progress = min(1, max(0, rawProgress))
            self.tasks[index].progress = progress
            self.tasks[index].fileSizeBytes = max(0, totalBytesExpectedToWrite)
            self.tasks[index].speedBytesPerSecond = max(0, bytesWritten)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let uuid = taskIdentifierMap[task.taskIdentifier] else {
            return
        }
        if let error = error {
            DispatchQueue.main.async {
                self.updateStatus(id: uuid, status: .failed)
                self.setFailureReason(id: uuid, reason: error.localizedDescription)
                self.persist()
            }
        }
        taskIdentifierMap[task.taskIdentifier] = nil
        backgroundTasks[uuid] = nil
    }

    private func startDownload(uuid: UUID, url: URL, resumeData: Data?) {
        let downloadTask: URLSessionDownloadTask
        if let data = resumeData {
            downloadTask = session.downloadTask(withResumeData: data)
        } else {
            downloadTask = session.downloadTask(with: url)
        }
        taskIdentifierMap[downloadTask.taskIdentifier] = uuid
        backgroundTasks[uuid] = downloadTask
        updateStatus(id: uuid, status: .downloading)
        downloadTask.resume()
    }

    private func updateStatus(id: UUID, status: DownloadStatus) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            return
        }
        tasks[index].status = status
    }

    private func setFailureReason(id: UUID, reason: String) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            return
        }
        tasks[index].failureReason = reason
    }

    // 下载文件名去掉路径分隔符；为空时回退到备用文件名，避免下载任务写到目录外。
    private func safeFileName(_ name: String, fallback: String) -> String {
        let cleanedFallback = fallback
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        var result = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? cleanedFallback : result
    }

    private func mirroredDownloadURL(_ source: String) -> String {
        guard mirrorEnabled, let prefix = mirrorPrefixes.first, !prefix.isEmpty else {
            return source
        }
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let original = URL(string: trimmedSource),
              let host = original.host,
              DownloadManager.mirrorHosts.contains(host) else {
            return source
        }
        let base = prefix.hasSuffix("/") ? prefix : prefix + "/"
        return base + original.absoluteString
    }

    // 下载地址必须是 http/https，且不能缺少主机名。
    private func isValidHTTPURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme, scheme == "http" || scheme == "https" else {
            return false
        }
        guard let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    // 下载目录只允许安全相对路径；禁止绝对路径、反斜杠、当前目录和上级目录跳转。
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

    private func persist() {
        store.save(tasks)
    }
}
