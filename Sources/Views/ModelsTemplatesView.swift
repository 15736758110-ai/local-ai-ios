import SwiftUI
import UniformTypeIdentifiers

// 模型 / 模板页：Core ML 模型管理、模板管理、下载任务、本地文件入口。
struct ModelsTemplatesView: View {
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var templateManager: TemplateManager
    @EnvironmentObject var downloadManager: DownloadManager

    @State private var showModelImporter: Bool = false
    @State private var showTemplateImporter: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section(LocalizedKey.tabModels.text) {
                    ForEach(modelManager.installedModels) { model in
                        Button {
                            modelManager.loadModel(id: model.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(model.name)
                                    Text(model.fileSizeBytesByteText)
                                        .font(.caption)
                                        .foregroundColor(AppPalette.secondaryText)
                                }
                                Spacer()
                                Text(model.version)
                            }
                        }
                    }
                    Button(LocalizedKey.importModel.text) {
                        showModelImporter = true
                    }
                }

                Section(LocalizedKey.importTemplate.text) {
                    ForEach(templateManager.templates) { template in
                        Text(template.name)
                    }
                    Button(LocalizedKey.importTemplate.text) {
                        showTemplateImporter = true
                    }
                }

                Section(LocalizedKey.download.text) {
                    ForEach(downloadManager.tasks) { task in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(task.fileName)
                                Spacer()
                                Text(statusText(task.status))
                                    .font(.caption)
                                    .foregroundColor(AppPalette.secondaryText)
                            }
                            ProgressView(value: task.progress)
                            HStack {
                                if task.status == .completed, let url = localFileURL(task) {
                                    ShareLink(item: url) {
                                        Label(LocalizedKey.share.text, systemImage: "square.and.arrow.up")
                                    }
                                }
                                Button(LocalizedKey.delete.text, role: .destructive) {
                                    downloadManager.removeTaskAndFile(id: task.id)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(LocalizedKey.tabModels.text)
            .fileImporter(
                isPresented: $showModelImporter,
                allowedContentTypes: [.fileURL],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result: result, importer: modelManager.importModel(fileURL:))
            }
            .fileImporter(
                isPresented: $showTemplateImporter,
                allowedContentTypes: [.fileURL],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result: result, importer: templateManager.importTemplate(fileURL:))
            }
        }
    }

    private func handleImport(result: Result<[URL], Error>, importer: (URL) -> Void) {
        switch result {
        case .success(let urls):
            if let url = urls.first {
                importer(url)
            }
        case .failure:
            break
        }
    }

    private func localFileURL(_ task: DownloadTask) -> URL? {
        guard !task.localPath.isEmpty else {
            return nil
        }
        let url = URL(fileURLWithPath: task.localPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    private func statusText(_ status: DownloadStatus) -> String {
        switch status {
        case .waiting, .downloading:
            return LocalizedKey.statusDownloading.text
        case .paused:
            return LocalizedKey.statusPaused.text
        case .completed:
            return LocalizedKey.statusCompleted.text
        case .failed:
            return LocalizedKey.statusFailed.text
        case .cancelled:
            return LocalizedKey.statusCancelled.text
        }
    }
}

private extension Int64 {
    var fileSizeBytesByteText: String {
        if self < 1024 {
            return "\(self) B"
        }
        let kilobytes = Double(self) / 1024.0
        if kilobytes < 1024 {
            return String(format: "%.1f KB", kilobytes)
        }
        let megabytes = kilobytes / 1024.0
        return String(format: "%.1f MB", megabytes)
    }
}
