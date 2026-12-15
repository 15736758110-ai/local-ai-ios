import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 模型页：本地 GGUF 模型与局域网模型配置。
struct ModelsTemplatesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @EnvironmentObject var modelManager: ModelManager
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var remoteModelStore: RemoteModelStore

    @State private var showModelImporter: Bool = false

    // 已安装模型数量；供模型分区状态展示。
    private var installedModelCount: Int {
        return modelManager.installedModels.count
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

                    if !modelManager.modelImportStatus.isEmpty {
                        HStack(spacing: 6) {
                            if modelManager.modelImportStatus.hasPrefix("正在导入") {
                                ProgressView()
                            }
                            Text(modelManager.modelImportStatus)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                }

                Section(header: AppSectionTitle(text: "功能开关")) {
                    Toggle("语音输入", isOn: $settings.voiceInputEnabled)
                    Toggle("语音朗读", isOn: $settings.replyVoiceEnabled)
                    Toggle("Agent 智能执行", isOn: $settings.agentEnabled)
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
            .sheet(isPresented: $showModelImporter) {
                GGUFDocumentPicker { urls in
                    guard let url = urls.first else { return }
                    modelManager.importModel(fileURL: url)
                }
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


}



// 使用 UIKit 原生文档选择器打开外部模型文件。
// 单选 + asCopy:false 避免 SwiftUI 多选模式和系统预复制数 GB 文件导致的卡顿/无响应。
private struct GGUFDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // GGUF 没有系统内置 UTI；Info.plist 注册的导入类型让文件提供器能按 .gguf 扩展名识别。
        // 同时保留通用数据/项目类型，兼容尚未正确标注 UTI 的云盘文件。
        let ggufType = UTType(importedAs: "com.localaiapp.gguf-model", conformingTo: .data)
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [ggufType, .data, .item],
            asCopy: false
        )
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick([])
        }
    }
}
