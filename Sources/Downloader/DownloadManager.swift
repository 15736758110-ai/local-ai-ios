import Foundation
import Combine
import AudioToolbox

enum DownloadStatus: String, Codable {
    case waiting, downloading, paused, completed, failed, cancelled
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

    var fileNameCharacterCount: Int { return fileName.count }
    var sourceURLCharacterCount: Int { return sourceURL.count }
}

protocol DownloadManaging: ObservableObject {
    var tasks: [DownloadTask] { get }
    func enqueue(sourceURL: String, fileName: String, directory: String)
    func pause(id: UUID)
    func resume(id: UUID)
    func cancel(id: UUID)
    func retry(id: UUID)
    func removeTaskAndFile(id: UUID)
}

final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var tasks: [DownloadTask] = []
    private var backgroundTasks: [UUID: URLSessionDownloadTask] = [:]
    private var taskIdentifierMap: [Int: UUID] = [:]
    private var resumeDataMap: [UUID: Data] = [:]
    private var session: URLSession!
    private let store = JsonStore<DownloadTask>(fileName: "download_tasks")

    override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: "com.localaiapp.downloads")
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        tasks = store.load()
    }

    func enqueue(sourceURL: String, fileName: String, directory: String) {
        guard let url = URL(string: sourceURL) else { return }
        let task = DownloadTask(
            id: UUID(), fileName: fileName, sourceURL: sourceURL, savedDirectory: directory,
            progress: 0, speedBytesPerSecond: 0, status: .waiting,
            fileSizeBytes: 0, localPath: "", failureReason: ""
        )
        tasks.append(task)
        persist()
        startDownload(uuid: task.id, url: url, resumeData: nil)
    }

    func pause(id: UUID) {
        guard let task = backgroundTasks[id] else { return }
        task.cancel(byProducingResumeData: { [weak self] data in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if let data = data { self.resumeDataMap[id] = data }
                self.updateStatus(id: id, status: .paused)
            }
        })
        backgroundTasks[id] = nil
    }

    func resume(id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }) else { return }
        guard let url = URL(string: record.sourceURL) else { return }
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
        guard let record = tasks.first(where: { $0.id == id }) else { return }
        guard record.status == .failed || record.status == .cancelled else { return }
        guard let url = URL(string: record.sourceURL) else { return }
        resumeDataMap[id] = nil
        startDownload(uuid: id, url: url, resumeData: nil)
    }

    func localFileURL(id: UUID) -> URL? {
        guard let record = tasks.first(where: { $0.id == id }) else { return nil }
        guard !record.localPath.isEmpty else { return nil }
        let url = URL(fileURLWithPath: record.localPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func hasLocalFile(id: UUID) -> Bool { return localFileURL(id: id) != nil }

    func failureReasonText(id: UUID) -> String {
        guard let record = tasks.first(where: { $0.id == id }) else { return "" }
        return record.failureReason
    }

    var completedTaskCount: Int {
        var count = 0
        for task in tasks { if task.status == .completed { count += 1 } }
        return count
    }

    var activeTaskCount: Int {
        var count = 0
        for task in tasks { if task.status == .waiting || task.status == .downloading || task.status == .paused { count += 1 } }
        return count
    }

    var failedTaskCount: Int {
        var count = 0
        for task in tasks { if task.status == .failed || task.status == .cancelled { count += 1 } }
        return count
    }

    var totalDownloadByteCount: Int64 {
        var total: Int64 = 0
        for task in tasks { total += task.fileSizeBytes }
        return total
    }

    // 全部失败原因总字符数；供下载任务错误上下文占用估算。
    var totalFailureReasonCharacterCount: Int {
        var total = 0
        for task in tasks { total += task.failureReason.count }
        return total
    }

    func removeTaskAndFile(id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }) else { return }
        if !record.localPath.isEmpty { AppDirectories.removeFile(at: URL(fileURLWithPath: record.localPath)) }
        resumeDataMap[id] = nil
        backgroundTasks[id] = nil
        tasks.removeAll { $0.id == id }
        persist()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let uuid = taskIdentifierMap[downloadTask.taskIdentifier] else { return }
        guard let index = tasks.firstIndex(where: { $0.id == uuid }) else { return }
        let savedDirectory = tasks[index].savedDirectory
        let directory: URL
        if savedDirectory.isEmpty { directory = AppDirectories.downloads } else { directory = AppDirectories.root.appendingPathComponent(savedDirectory) }
        var fileName = tasks[index].fileName
        if fileName.isEmpty { fileName = downloadTask.response?.suggestedFilename ?? "downloaded-file" }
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
            if playSound { AudioServicesPlaySystemSound(1025) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let uuid = taskIdentifierMap[downloadTask.taskIdentifier] else { return }
        DispatchQueue.main.async {
            guard let index = self.tasks.firstIndex(where: { $0.id == uuid }) else { return }
            let progress = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
            self.tasks[index].progress = progress
            self.tasks[index].fileSizeBytes = totalBytesExpectedToWrite
            self.tasks[index].speedBytesPerSecond = bytesWritten
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let uuid = taskIdentifierMap[task.taskIdentifier] else { return }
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
        if let data = resumeData { downloadTask = session.downloadTask(withResumeData: data) } else { downloadTask = session.downloadTask(with: url) }
        taskIdentifierMap[downloadTask.taskIdentifier] = uuid
        backgroundTasks[uuid] = downloadTask
        updateStatus(id: uuid, status: .downloading)
        downloadTask.resume()
    }

    private func updateStatus(id: UUID, status: DownloadStatus) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].status = status
    }

    private func setFailureReason(id: UUID, reason: String) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].failureReason = reason
    }

    private func persist() { store.save(tasks) }
}
