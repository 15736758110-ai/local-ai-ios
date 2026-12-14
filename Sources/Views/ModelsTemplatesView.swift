import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 模型页：本地模型、远程模型配置、语音能力说明与下载任务。
struct ModelsTemplatesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var remoteModelStore: RemoteModelStore
    @EnvironmentObject var downloadManager: DownloadManager

    @State private var showModelImporter: Bool = false

    // 仅声明 GGUF 文件类型；导入逻辑会再次校验扩展名。
    private var modelImportContentTypes: [UTType] {
        return [UTType(filenameExtension: "gguf") ?? .data]
    }

    // 已安装模型数量；供模型分区状态展示。
    private var installedModelCount: Int {
        return modelManager.installedModels.count
    }

    // 模型仓库地址是否可提交下载；下载进行中禁止重复提交。
    private var canDownloadModel: Bool {
        let source = modelManager.modelSourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return !source.isEmpty && !modelManager.isModelDownloading
    }

    // 下载任务数量；供下载分区状态展示。
    private var downloadTaskCount: Int {
        return downloadManager.tasks.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppPalette.pageGradient(for: colorScheme)
                    .ignoresSafeArea()
                List {
                Section(header: AppSectionTitle(text: "模型")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("当前使用", systemImage: "sparkles")
                            .font(.caption.weight(.medium))
                            .foregroundColor(AppPalette.secondaryText)
                        if let activeModel = modelManager.installedModels.first(where: { $0.id == modelManager.activeModelId }) {
                            Text(activeModel.name)
                                .font(.headline)
                            Text(modelManager.predictionReady ? "已就绪，可以用于对话和 Agent" : "正在准备模型")
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                        } else {
                            Text("尚未加载模型")
                                .font(.headline)
                            Text("导入模型后，选择一个模型即可开始使用。")
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(AppPalette.groupedCard)

                    if modelManager.installedModels.isEmpty {
                        Text("还没有本地模型")
                            .font(.subheadline)
                            .foregroundColor(AppPalette.secondaryText)
                            .listRowBackground(AppPalette.groupedCard)
                    }

                    ForEach(modelManager.installedModels) { model in
                        let fileExists = FileManager.default.fileExists(atPath: model.localPath)
                        let loadDisabled = !model.isEnabled || !fileExists
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: model.id == modelManager.activeModelId ? "checkmark.circle.fill" : "cpu")
                                    .foregroundColor(model.id == modelManager.activeModelId ? AppPalette.accent : AppPalette.secondaryText)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(model.name)
                                        .font(.subheadline.weight(.semibold))
                                    Text(modelStatusText(model: model, fileExists: fileExists))
                                        .font(.caption)
                                        .foregroundColor(AppPalette.secondaryText)
                                }
                                Spacer()
                                Toggle(
                                    isOn: Binding(
                                        get: { model.isEnabled },
                                        set: { enabled in
                                            modelManager.setModelEnabled(id: model.id, enabled: enabled)
                                        }
                                    )
                                ) {
                                    EmptyView()
                                }
                                .labelsHidden()
                                .scaleEffect(0.85)
                            }
                            HStack(spacing: 10) {
                                Button(model.id == modelManager.activeModelId ? "正在使用" : "使用此模型") {
                                    modelManager.loadModel(id: model.id)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(loadDisabled || model.id == modelManager.activeModelId && modelManager.predictionReady)

                                if model.id == modelManager.activeModelId {
                                    Button("卸载") {
                                        modelManager.unloadModel()
                                    }
                                    .buttonStyle(.bordered)
                                }

                                Button("删除", role: .destructive) {
                                    modelManager.removeModel(id: model.id)
                                }
                                .buttonStyle(.bordered)
                            }
                            .font(.caption)
                        }
                        .padding(.vertical, 5)
                        .listRowBackground(AppPalette.groupedCard)
                    }

                    if let loadError = modelManager.loadError, !loadError.isEmpty {
                        Label(loadError, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundColor(.orange)
                            .listRowBackground(AppPalette.groupedCard)
                    }

                    Button {
                        modelManager.modelImportError = nil
                        showModelImporter = true
                    } label: {
                        Label("导入 GGUF 模型文件", systemImage: "square.and.arrow.down")
                    }
                    .listRowBackground(AppPalette.groupedCard)
                    Text("从 iPhone 文件 App 或 iCloud 云盘选择以 .gguf 结尾的模型文件。")
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                        .listRowBackground(AppPalette.groupedCard)

                    if let importError = modelManager.modelImportError, !importError.isEmpty {
                        Text(importError)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .listRowBackground(AppPalette.groupedCard)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("GGUF 模型", systemImage: "checkmark.seal")
                            .font(.subheadline.weight(.semibold))
                        Text("本应用本地模型统一使用 GGUF 格式，由 llama.cpp 和 Metal 加速运行。支持导入本地 .gguf 文件，也支持粘贴以 .gguf 结尾的直链下载。")
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                        Text("建议先选用 Q4_K_M 量化的小型中文模型。模型文件较大，请确保有足够存储空间和可用内存。")
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(AppPalette.groupedCard)

                    DisclosureGroup("从链接下载模型") {
                        TextField("粘贴 .gguf 文件直链", text: $modelManager.modelSourceURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            modelManager.downloadModel(from: modelManager.modelSourceURL)
                        } label: {
                            Label("开始下载", systemImage: "arrow.down.circle")
                        }
                        .disabled(!canDownloadModel)

                        if modelManager.isModelDownloading {
                            ProgressView(value: modelManager.modelDownloadProgress)
                            Text(modelManager.modelDownloadStatus)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                            Button("取消下载") {
                                modelManager.cancelModelDownload()
                            }
                        } else if let downloadError = modelManager.modelDownloadError, !downloadError.isEmpty {
                            Text(downloadError)
                                .font(.caption)
                                .foregroundColor(.orange)
                        } else if !modelManager.modelDownloadStatus.isEmpty {
                            Text(modelManager.modelDownloadStatus)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                        }
                        Text("只接受 GGUF 模型文件直链（URL 路径需以 .gguf 结尾）；仓库网页链接不能直接下载。")
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                    }
                    .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: "模型运行方式")) {
                    Label("聊天和 Agent 共用当前模型", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline)
                        .listRowBackground(AppPalette.groupedCard)
                    Label("同一时间只加载一个本地大模型，切换时自动释放旧模型", systemImage: "memorychip")
                        .font(.subheadline)
                        .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: "语音能力")) {
                    Label("语音输入：使用 iPhone 系统语音识别，将说话内容转换为文字", systemImage: "mic")
                        .font(.subheadline)
                        .listRowBackground(AppPalette.groupedCard)
                    Label("语音朗读：使用 iPhone 系统中文语音合成朗读回复", systemImage: "waveform")
                        .font(.subheadline)
                        .listRowBackground(AppPalette.groupedCard)
                    Text("当前版本使用系统语音服务，尚未提供可单独下载的本地语音模型。")
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                        .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.remoteModel.text)) {
                    Toggle(isOn: $remoteModelStore.enabled) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(LocalizedKey.remoteModel.text)
                            Text(LocalizedKey.remoteModelDesc.text)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                        }
                    }
                    .listRowBackground(AppPalette.groupedCard)

                    TextField(LocalizedKey.remoteServer.text, text: $remoteModelStore.baseURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .listRowBackground(AppPalette.groupedCard)

                    if let compatibleURL = remoteModelStore.compatibleBaseURL {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("OpenAI 兼容接口")
                                .font(.subheadline)
                            Text(compatibleURL)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                                .textSelection(.enabled)
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }

                    SecureField(LocalizedKey.remoteApiKey.text, text: $remoteModelStore.apiKey)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .listRowBackground(AppPalette.groupedCard)

                    TextField(LocalizedKey.remoteModelName.text, text: $remoteModelStore.modelName)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .listRowBackground(AppPalette.groupedCard)

                    Button {
                        remoteModelStore.testConnection()
                    } label: {
                        Text(remoteModelStore.isTesting ? LocalizedKey.remoteConnecting.text : LocalizedKey.testConnection.text)
                    }
                    .disabled(!remoteModelStore.isConfigured || remoteModelStore.isTesting)
                    .listRowBackground(AppPalette.groupedCard)

                    if remoteModelStore.isTesting {
                        Text(LocalizedKey.remoteConnecting.text)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                            .listRowBackground(AppPalette.groupedCard)
                    } else if let remoteError = remoteModelStore.lastError, !remoteError.isEmpty {
                        Text(remoteError)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                            .listRowBackground(AppPalette.groupedCard)
                    } else if !remoteModelStore.lastStatus.isEmpty {
                        Text(remoteModelStore.lastStatus)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                            .listRowBackground(AppPalette.groupedCard)
                    }
                }

                Section(header: AppSectionTitle(text: LocalizedKey.download.text)) {
                    ForEach(downloadManager.tasks) { task in
                        VStack(alignment: .leading, spacing: 8) {
                            AppRowView(
                                icon: "arrow.down.circle",
                                title: task.fileName,
                                subtitle: downloadMetaText(task),
                                showsChevron: false
                            ) {
                                Text(statusText(task.status))
                                    .font(.caption)
                                    .foregroundColor(AppPalette.secondaryText)
                            }
                            ProgressView(value: task.progress)
                            if let failureReason = failureReasonText(task), !failureReason.isEmpty {
                                Text(failureReason)
                                    .font(.caption)
                                    .foregroundColor(AppPalette.secondaryText)
                            }
                            downloadActions(for: task)
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                }
                }
                .scrollContentBackground(.hidden)
                .background(.clear)
                .onAppear {
                    modelManager.refreshModelList()
                }
            }
            .padding(.bottom, 72)
            .navigationTitle(LocalizedKey.tabModels.text)
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(
                isPresented: $showModelImporter,
                allowedContentTypes: modelImportContentTypes,
                allowsMultipleSelection: true
            ) { result in
                handleImport(
                    result: result,
                    importer: modelManager.importModel(fileURL:),
                    error: { modelManager.modelImportError = $0 }
                )
            }
        }
    }

    private func modelStatusText(model: MLModelInfo, fileExists: Bool) -> String {
        if !fileExists {
            return "文件缺失"
        }
        if !model.isEnabled {
            return "已停用"
        }
        if model.id == modelManager.activeModelId {
            return modelManager.predictionReady ? "已就绪" : "正在加载"
        }
        return "已安装"
    }

    private func downloadActions(for task: DownloadTask) -> some View {
        HStack(spacing: 12) {
            switch task.status {
            case .waiting, .downloading:
                Button(LocalizedKey.pause.text) {
                    downloadManager.pause(id: task.id)
                }
                Button(LocalizedKey.cancel.text, role: .destructive) {
                    downloadManager.cancel(id: task.id)
                }
            case .paused:
                Button(LocalizedKey.resume.text) {
                    downloadManager.resume(id: task.id)
                }
                Button(LocalizedKey.cancel.text, role: .destructive) {
                    downloadManager.cancel(id: task.id)
                }
            case .failed, .cancelled:
                Button(LocalizedKey.retry.text) {
                    downloadManager.retry(id: task.id)
                }
            case .completed:
                if let url = downloadManager.localFileURL(id: task.id) {
                    Button(LocalizedKey.open.text) {
                        // 本机文件预览入口由系统分享面板承接；系统无法预览时仍可分享文件地址。
                        UIPasteboard.general.url = url
                    }
                    ShareLink(item: url) {
                        Label(LocalizedKey.share.text, systemImage: "square.and.arrow.up")
                    }
                }
            }

            Button(LocalizedKey.delete.text, role: .destructive) {
                downloadManager.removeTaskAndFile(id: task.id)
            }
        }
    }

    private func downloadMetaText(_ task: DownloadTask) -> String {
        let size = ByteFormat.bytes(task.fileSizeBytes)
        let speed = ByteFormat.speed(task.speedBytesPerSecond)
        return size + " · " + speed
    }

    private func failureReasonText(_ task: DownloadTask) -> String? {
        return downloadManager.failureReasonText(id: task.id)
    }

    private func handleImport(result: Result<[URL], Error>, importer: (URL) -> Void, error: (String) -> Void) {
        switch result {
        case .success(let urls):
            for url in urls {
                importer(url)
            }
        case .failure(let failure):
            error(failure.localizedDescription)
        }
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

