import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 模型 / 模板页：Core ML 模型管理、模板管理、下载任务、本地文件清单、媒体素材入口。
struct ModelsTemplatesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var remoteModelStore: RemoteModelStore
    @EnvironmentObject var templateManager: TemplateManager
    @EnvironmentObject var downloadManager: DownloadManager
    @EnvironmentObject var repositoryChangeManager: RepositoryChangeManager

    @State private var showModelImporter: Bool = false
    @State private var showTemplateImporter: Bool = false
    @State private var showPreview: Bool = false
    @State private var previewText: String = ""
    @State private var showEditor: Bool = false
    @State private var editorCode: String = ""
    @State private var editorFileName: String = "ContentView.swift"
    @State private var editorLanguage: String = "swift"
    @State private var editorPath: String = ""
    @State private var mediaAssets: [MediaAsset] = []
    @State private var fileCatalog: [CatalogEntry] = []
    @State private var showRepositoryChanges: Bool = false

    // 模型可选择目录包或普通文件；模板只选择文本、代码或 JSON 文件。
    private var modelImportContentTypes: [UTType] {
        return [.folder, .package, .data]
    }

    private var templateImportContentTypes: [UTType] {
        return [.data, .plainText, .json, .sourceCode]
    }

    // 已安装模型数量；供模型分区状态展示。
    private var installedModelCount: Int {
        return modelManager.installedModels.count
    }

    // 已安装模板数量；供模板分区状态展示。
    private var templateCount: Int {
        return templateManager.templates.count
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

    // 本地媒体素材数量；供媒体分区状态展示。
    private var mediaAssetCount: Int {
        return mediaAssets.count
    }

    // 文件清单条目数量；供文件分区状态展示。
    private var fileEntryCount: Int {
        return fileCatalog.count
    }

    // 预览文本字符数；供模板预览占用估算。
    private var previewTextCharacterCount: Int {
        return previewText.count
    }

    // 编辑器代码字符数；供代码编辑入口占用估算。
    private var editorCodeCharacterCount: Int {
        return editorCode.count
    }

    // 编辑器文件名字符数；供代码编辑入口元信息占用估算。
    private var editorFileNameCharacterCount: Int {
        return editorFileName.count
    }

    // 编辑器语言标识字符数；供代码编辑入口元信息占用估算。
    private var editorLanguageCharacterCount: Int {
        return editorLanguage.count
    }

    // 编辑器本机路径字符数；供代码编辑入口元信息占用估算。
    private var editorPathCharacterCount: Int {
        return editorPath.count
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
                        let missingComponents = modelManager.missingAnemllComponents(for: model)
                        let loadDisabled = !model.isEnabled || !fileExists || !missingComponents.isEmpty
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
                        Label("导入本地模型", systemImage: "square.and.arrow.down")
                    }
                    .listRowBackground(AppPalette.groupedCard)

                    if let importError = modelManager.modelImportError, !importError.isEmpty {
                        Text(importError)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .listRowBackground(AppPalette.groupedCard)
                    }

                    DisclosureGroup("从链接下载模型") {
                        TextField("粘贴模型下载地址", text: $modelManager.modelSourceURL)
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
                        Text(LocalizedKey.modelDownloadHint.text)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                    }
                    .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: "运行方式")) {
                    Label("聊天和 Agent 共用当前模型", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline)
                        .listRowBackground(AppPalette.groupedCard)
                    Label("同一时间只加载一个本地大模型，切换时自动释放旧模型", systemImage: "memorychip")
                        .font(.subheadline)
                        .listRowBackground(AppPalette.groupedCard)
                    Label("语音相关能力按需使用，避免长期占用运行内存", systemImage: "waveform")
                        .font(.subheadline)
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

                Section(header: AppSectionTitle(text: LocalizedKey.importTemplate.text)) {
                    ForEach(templateManager.templates) { template in
                        let missingCount = templateManager.missingParameterCount(
                            templateId: template.id,
                            parameters: [:]
                        )
                        let complete = templateManager.assembledIsComplete(
                            projectName: "LocalApp",
                            templateId: template.id,
                            parameters: [:]
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            AppRowView(
                                icon: "square.and.pencil",
                                title: template.name,
                                subtitle: templateCategoryText(template: template, missingCount: missingCount, complete: complete),
                                showsChevron: false
                            ) {}
                            HStack(spacing: 12) {
                                Button(LocalizedKey.assemble.text) {
                                    buildPreview(template.id)
                                }
                                .disabled(!complete)
                                Button(LocalizedKey.delete.text, role: .destructive) {
                                    templateManager.removeTemplate(id: template.id)
                                }
                            }
                            .font(.caption)
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                    Button {
                        templateManager.importError = nil
                        showTemplateImporter = true
                    } label: {
                        AppRowView(
                            icon: "square.and.arrow.down",
                            title: LocalizedKey.importTemplate.text,
                            subtitle: "\(templateCount)",
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
                    if let importError = templateManager.importError, !importError.isEmpty {
                        Text(importError)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                            .listRowBackground(AppPalette.groupedCard)
                    }
                }

                Section(header: AppSectionTitle(text: LocalizedKey.codeEditor.text)) {
                    Button {
                        editorCode = ""
                        editorFileName = "ContentView.swift"
                        editorLanguage = "swift"
                        editorPath = ""
                        showEditor = true
                    } label: {
                        AppRowView(
                            icon: "curlybraces",
                            title: LocalizedKey.codeEditor.text,
                            subtitle: nil,
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.repositoryChanges.text)) {
                    Button {
                        showRepositoryChanges = true
                    } label: {
                        AppRowView(
                            icon: "folder.badge.gearshape",
                            title: LocalizedKey.repositoryChanges.text,
                            subtitle: "\(repositoryChangeManager.recordCount)",
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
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

                Section(header: AppSectionTitle(text: LocalizedKey.media.text)) {
                    Button {
                        mediaAssets = scanMediaAssets()
                    } label: {
                        AppRowView(
                            icon: "photo.stack",
                            title: LocalizedKey.media.text,
                            subtitle: "\(mediaAssets.count)",
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
                    ForEach(mediaAssets) { asset in
                        AppRowView(
                            icon: "photo",
                            title: asset.fileName,
                            subtitle: "\(assetTypeText(asset.assetType)) · \(ByteFormat.bytes(asset.byteCount))",
                            showsChevron: false
                        ) {}
                        .listRowBackground(AppPalette.groupedCard)
                    }
                }

                Section(header: AppSectionTitle(text: LocalizedKey.view.text)) {
                    Button {
                        fileCatalog = FileCatalogScanner.scan()
                    } label: {
                        AppRowView(
                            icon: "folder",
                            title: LocalizedKey.fileCatalog.text,
                            subtitle: "\(fileCatalog.count)",
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
                    ForEach(fileCatalog) { entry in
                        AppRowView(
                            icon: "folder",
                            title: entry.name,
                            subtitle: "\(categoryText(entry.category)) · \(ByteFormat.bytes(entry.byteCount))",
                            showsChevron: false
                        ) {}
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
            .fileImporter(
                isPresented: $showTemplateImporter,
                allowedContentTypes: templateImportContentTypes,
                allowsMultipleSelection: false
            ) { result in
                handleImport(
                    result: result,
                    importer: templateManager.importTemplate(fileURL:),
                    error: { templateManager.importError = $0 }
                )
            }
            .sheet(isPresented: $showPreview) {
                NavigationStack {
                    ScrollView {
                        Text(previewText)
                            .padding()
                    }
                    .navigationTitle(LocalizedKey.templatePreview.text)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            HStack(spacing: 14) {
                                Button(LocalizedKey.copy.text) {
                                    UIPasteboard.general.string = previewText
                                }
                                ShareLink(item: previewText) {
                                    Label(LocalizedKey.share.text, systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showEditor) {
                CodeEditorView(code: editorCode, fileName: editorFileName, language: editorLanguage, localPath: editorPath)
            }
            .sheet(isPresented: $showRepositoryChanges) {
                RepositoryChangesView(manager: repositoryChangeManager)
            }
        }
    }

    private func modelStatusText(model: MLModelInfo, fileExists: Bool) -> String {
        if !fileExists {
            return "模型文件缺失"
        }
        if modelManager.modelIsUnsupported(model) {
            if model.id == modelManager.activeModelId && modelManager.predictionReady {
                return "可推理"
            }
            if model.id == modelManager.activeModelId {
                return "ANEMLL 编排加载中"
            }
            return "可加载 · ANEMLL 本地编排"
        }
        if !model.isEnabled {
            return "已停用"
        }
        if model.id == modelManager.activeModelId && modelManager.predictionReady {
            return "可推理"
        }
        return "等待加载"
    }

    private func templateCategoryText(template: TemplateInfo, missingCount: Int, complete: Bool) -> String {
        if complete {
            return "\(template.category) · 参数完整"
        }
        return "\(template.category) · 缺少 \(missingCount) 个参数"
    }

    private func buildPreview(_ id: String) {
        let complete = templateManager.assembledIsComplete(
            projectName: "LocalApp",
            templateId: id,
            parameters: [:]
        )
        guard complete else {
            previewText = "模板仍缺少参数，请先补全占位符后再拼装。"
            showPreview = true
            return
        }
        let result = templateManager.assemble(projectName: "LocalApp", templateId: id, parameters: [:])
        if !result.isEmpty {
            if let savedURL = templateManager.saveAssembledProject(projectName: "LocalApp", content: result) {
                editorCode = result
                editorFileName = savedURL.lastPathComponent
                editorLanguage = savedURL.pathExtension.isEmpty ? "swift" : savedURL.pathExtension
                editorPath = savedURL.path
                repositoryChangeManager.addGeneratedFiles(
                    templateManager.generatedFiles,
                    projectName: templateManager.lastGeneratedProjectName
                )
            }
        }
        previewText = result.isEmpty ? "(模板内容为空)" : result
        showPreview = true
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

    private func categoryText(_ category: CatalogEntry.FileCategory) -> String {
        switch category {
        case .model: return LocalizedKey.tabModels.text
        case .template: return LocalizedKey.importTemplate.text
        case .script: return LocalizedKey.importScript.text
        case .download: return LocalizedKey.download.text
        case .project: return LocalizedKey.codeEditor.text
        case .media: return LocalizedKey.media.text
        }
    }

    private func scanMediaAssets() -> [MediaAsset] {
        var result: [MediaAsset] = []
        let directories = [
            MediaDirectories.images,
            MediaDirectories.videos,
            MediaDirectories.exports,
            MediaDirectories.directory(for: .audio)
        ]
        for directory in directories {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for url in contents {
                var size: Int64 = 0
                if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let fileSize = values.fileSize {
                    size = Int64(fileSize)
                }
                let type = mediaType(for: url.pathExtension)
                let asset = MediaAsset(
                    fileName: url.lastPathComponent,
                    assetType: type,
                    localPath: url.path,
                    byteCount: size,
                    orderIndex: result.count,
                    durationSeconds: 0
                )
                result.append(asset)
            }
        }
        return result
    }

    private func mediaType(for extensionName: String) -> MediaAsset.AssetType {
        let audioExtensions = ["mp3", "wav", "m4a", "aac"]
        let videoExtensions = ["mp4", "mov", "m4v", "avi", "webm"]
        if audioExtensions.contains(extensionName.lowercased()) {
            return .audio
        }
        if videoExtensions.contains(extensionName.lowercased()) {
            return .video
        }
        return .image
    }

    private func assetTypeText(_ type: MediaAsset.AssetType) -> String {
        switch type {
        case .image: return LocalizedKey.media.text
        case .video: return LocalizedKey.media.text
        case .audio: return LocalizedKey.media.text
        }
    }
}

// 模板生成文件的本机改动清单：支持查看、单条删除和清空；真实 GitHub 提交仍待后续接入。
private struct RepositoryChangesView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var manager: RepositoryChangeManager
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        NavigationStack {
            List {
                if manager.records.isEmpty {
                    Text(LocalizedKey.repositoryChangesEmpty.text)
                        .font(.subheadline)
                        .foregroundColor(AppPalette.secondaryText)
                        .listRowBackground(AppPalette.groupedCard)
                } else {
                    ForEach(manager.records) { record in
                        VStack(alignment: .leading, spacing: 8) {
                            AppRowView(
                                icon: changeKindIcon(record.changeKind),
                                title: record.relativePath,
                                subtitle: changeKindText(record.changeKind) + " · \(record.contentCharacterCount) 字",
                                showsChevron: false
                            ) {}
                            Text(record.commitMessage.isEmpty ? LocalizedKey.repositoryChangesEmpty.text : record.commitMessage)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                            Text(Self.dateFormatter.string(from: record.createdAt))
                                .font(.caption2)
                                .foregroundColor(AppPalette.secondaryText)
                        }
                        .listRowBackground(AppPalette.groupedCard)
                        .swipeActions {
                            Button(LocalizedKey.delete.text, role: .destructive) {
                                manager.removeRecord(id: record.id)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(LocalizedKey.repositoryChanges.text)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(LocalizedKey.cancel.text) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedKey.delete.text, role: .destructive) {
                        manager.clearRecords()
                    }
                    .disabled(manager.records.isEmpty)
                }
            }
        }
    }

    private func changeKindText(_ kind: RepositoryChangeRecord.ChangeKind) -> String {
        switch kind {
        case .added:
            return LocalizedKey.changeAdded.text
        case .modified:
            return LocalizedKey.changeModified.text
        case .deleted:
            return LocalizedKey.changeDeleted.text
        }
    }

    private func changeKindIcon(_ kind: RepositoryChangeRecord.ChangeKind) -> String {
        switch kind {
        case .added:
            return "plus.circle"
        case .modified:
            return "pencil.circle"
        case .deleted:
            return "trash.circle"
        }
    }
}
