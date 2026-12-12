import SwiftUI
import UniformTypeIdentifiers

// 设置页：语言、主题、浏览器显示开关、定位、通知、脚本管理、下载目录、版本更新、构建状态。
struct SettingsView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var scriptManager: ScriptManager
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var buildStatusManager: BuildStatusManager
    @State private var showScriptImporter: Bool = false
    @State private var showScriptPreview: Bool = false
    @State private var scriptPreviewText: String = ""
    @State private var showBuildRecords: Bool = false

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return version ?? "1.0"
    }

    // 当前脚本数量；供设置脚本分区状态展示。
    private var scriptCount: Int {
        return scriptManager.scripts.count
    }

    // 构建历史记录数量；供构建状态分区展示。
    private var buildRecordCount: Int {
        return buildStatusManager.records.count
    }

    // 当前定位城市字符数；供定位信息占用估算。
    private var cityCharacterCount: Int {
        return locationManager.cityName.count
    }

    // 应用版本号字符数；供版本信息展示占用估算。
    private var appVersionCharacterCount: Int {
        return appVersion.count
    }

    // 脚本预览文本字符数；供脚本预览占用估算。
    private var scriptPreviewTextCharacterCount: Int {
        return scriptPreviewText.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(LocalizedKey.language.text) {
                    ForEach(AppLanguage.allCases) { language in
                        Button {
                            settings.appLanguage = language
                        } label: {
                            HStack(spacing: 10) {
                                Text(language.displayName)
                                    .font(.body)
                                    .foregroundColor(AppPalette.primaryText)
                                Spacer()
                                if settings.appLanguage == language {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    descriptionText(.languageDesc)
                }

                Section(LocalizedKey.appearance.text) {
                    ForEach(AppTheme.allCases) { theme in
                        Button {
                            settings.theme = theme
                        } label: {
                            HStack(spacing: 10) {
                                Text(themeDisplayName(theme))
                                    .font(.body)
                                    .foregroundColor(AppPalette.primaryText)
                                Spacer()
                                if settings.theme == theme {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    descriptionText(.appearanceDesc)
                }

                Section(LocalizedKey.general.text) {
                    settingRow(title: .showBrowserPage, description: .browserPageDesc, isOn: $settings.showBrowserPage)
                    settingRow(title: .useLocation, description: .useLocationDesc, isOn: $settings.useLocation)
                    if !locationManager.cityName.isEmpty {
                        Text("\(LocalizedKey.location.text)：\(locationManager.cityName)")
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                    }
                    settingRow(title: .dailyNews, description: .dailyNewsDesc, isOn: $settings.dailyNewsEnabled)
                    settingRow(title: .notification, description: .notificationDesc, isOn: $settings.notificationEnabled)
                    settingRow(title: .completionSound, description: .completionSoundDesc, isOn: $settings.completionSoundEnabled)
                    settingRow(title: .backgroundRefresh, description: .backgroundRefreshDesc, isOn: $settings.backgroundRefreshEnabled)
                }

                Section(LocalizedKey.scriptManagement.text) {
                    ForEach(scriptManager.scripts) { script in
                        HStack {
                            Button {
                                scriptPreviewText = scriptManager.sourceText(id: script.id)
                                showScriptPreview = true
                            } label: {
                                Text(script.name)
                                    .foregroundColor(AppPalette.secondaryText)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { script.isEnabled },
                                set: { _ in scriptManager.toggleScript(id: script.id) }
                            ))
                            Button(LocalizedKey.delete.text, role: .destructive) {
                                scriptManager.removeScript(id: script.id)
                            }
                        }
                    }
                    Button(LocalizedKey.importScript.text) {
                        showScriptImporter = true
                    }
                }

                Section(LocalizedKey.githubAcceleration.text) {
                    settingRow(title: .githubAcceleration, description: .githubAccelerationDesc, isOn: $settings.githubAccelerationEnabled)
                }

                Section(LocalizedKey.versionTitle.text) {
                    Text("\(LocalizedKey.versionTitle.text)：\(appVersion)")
                    Text(LocalizedKey.updateUpToDate.text)
                    Text("\(LocalizedKey.memoryStatus.text)：\(MemoryManager.shared.cachedTextCount) 条 · \(MemoryManager.shared.cachedTextCharacterCount) 字符")
                }

                Section(LocalizedKey.developerMode.text) {
                    settingRow(title: .developerMode, description: .developerModeDesc, isOn: $settings.developerModeEnabled)
                }

                Section(LocalizedKey.buildStatus.text) {
                    Button {
                        showBuildRecords = true
                    } label: {
                        Label(LocalizedKey.buildStatus.text, systemImage: "hammer")
                    }
                }
            }
            .navigationTitle(LocalizedKey.tabSettings.text)
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(
                isPresented: $showScriptImporter,
                allowedContentTypes: [.fileURL],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        scriptManager.importScript(fileURL: url)
                    }
                case .failure:
                    break
                }
            }
            .sheet(isPresented: $showScriptPreview) {
                NavigationStack {
                    ScrollView {
                        Text(scriptPreviewText)
                            .padding()
                    }
                    .navigationTitle(LocalizedKey.importScript.text)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(LocalizedKey.copy.text) {
                                UIPasteboard.general.string = scriptPreviewText
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showBuildRecords) {
                BuildRecordsView()
            }
            .onAppear {
                if settings.useLocation {
                    locationManager.requestLocation()
                }
            }
            .onChange(of: settings.useLocation) { enabled in
                if enabled {
                    locationManager.requestLocation()
                }
            }
            .padding(.bottom, 88)
        }
    }

    private func settingRow(title: LocalizedKey, description: LocalizedKey, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title.text)
                    .font(.body)
                Text(description.text)
                    .font(.subheadline)
                    .foregroundColor(AppPalette.secondaryText)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
        }
        .frame(minHeight: 52)
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }

    private func themeDisplayName(_ theme: AppTheme) -> String {
        switch theme {
        case .light:
            return LocalizedKey.themeLight.text
        case .dark:
            return LocalizedKey.themeDark.text
        case .system:
            return LocalizedKey.themeSystem.text
        }
    }

    private func descriptionText(_ key: LocalizedKey) -> some View {
        Text(key.text)
            .font(.caption)
            .foregroundColor(AppPalette.secondaryText)
    }
}

// 构建历史记录列表：状态、分支、提交短号、日志摘要。
struct BuildRecordsView: View {
    @EnvironmentObject var buildStatusManager: BuildStatusManager

    var body: some View {
        NavigationStack {
            List(buildStatusManager.records) { record in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Run \(record.runNumber)")
                        Spacer()
                        Text(statusText(record.status))
                            .font(.caption)
                    }
                    Text("\(record.branch) · \(record.commitShort)")
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                    if !record.logSummary.isEmpty {
                        Text(record.logSummary)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                    }
                }
            }
            .navigationTitle(LocalizedKey.buildStatus.text)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedKey.clear.text) {
                        buildStatusManager.clearRecords()
                    }
                }
            }
        }
    }

    private func statusText(_ status: BuildRecord.BuildStatus) -> String {
        switch status {
        case .queued: return LocalizedKey.statusQueued.text
        case .running: return LocalizedKey.statusRunning.text
        case .succeeded: return LocalizedKey.statusCompleted.text
        case .failed: return LocalizedKey.statusFailed.text
        case .cancelled: return LocalizedKey.statusCancelled.text
        }
    }
}
