import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 设置页：语言、主题、浏览器显示开关、定位、通知、脚本管理、下载目录、版本更新、构建状态。
struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var scriptManager: ScriptManager
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var buildStatusManager: BuildStatusManager
    @State private var showScriptImporter: Bool = false
    @State private var showScriptPreview: Bool = false
    @State private var scriptPreviewText: String = ""
    @State private var showBuildRecords: Bool = false
    @State private var cacheCount = 0
    @State private var cacheCharacterCount = 0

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

    private var statusSummary: String {
        return "\(buildRecordCount)"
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
            ZStack {
                AppPalette.pageGradient(for: colorScheme)
                    .ignoresSafeArea()

                Form {
                Section(header: AppSectionTitle(text: LocalizedKey.language.text)) {
                    ForEach(AppLanguage.allCases) { language in
                        AppRowView(icon: "globe", title: language.displayName, subtitle: nil, showsChevron: false) {
                            if settings.appLanguage == language {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            settings.appLanguage = language
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                    descriptionText(.languageDesc)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.appearance.text)) {
                    ForEach(AppTheme.allCases) { theme in
                        AppRowView(icon: "sun.max", title: themeDisplayName(theme), subtitle: nil, showsChevron: false) {
                            if settings.theme == theme {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            settings.theme = theme
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                    descriptionText(.appearanceDesc)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.general.text)) {
                    settingRow(title: .showBrowserPage, description: .browserPageDesc, icon: "globe", isOn: $settings.showBrowserPage)
                    settingRow(title: .useLocation, description: .useLocationDesc, icon: "location", isOn: $settings.useLocation)
                    if !locationManager.cityName.isEmpty {
                        Text("\(LocalizedKey.location.text)：\(locationManager.cityName)")
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                    }
                    settingRow(title: .dailyNews, description: .dailyNewsDesc, icon: "newspaper", isOn: $settings.dailyNewsEnabled)
                    settingRow(title: .webSearch, description: .webSearchDesc, icon: "magnifyingglass", isOn: $settings.webSearchEnabled)
                    settingRow(title: .notification, description: .notificationDesc, icon: "bell", isOn: $settings.notificationEnabled)
                    settingRow(title: .completionSound, description: .completionSoundDesc, icon: "speaker.wave.2", isOn: $settings.completionSoundEnabled)
                    if settings.completionSoundEnabled {
                        Picker(selection: $settings.completionSoundID) {
                            ForEach(CompletionSoundOption.all) { option in
                                Text(option.name).tag(option.id)
                            }
                        } label: {
                            Text(LocalizedKey.completionSound.text)
                        }
                        .listRowBackground(AppPalette.groupedCard)
                        .onChange(of: settings.completionSoundID) { selectedID in
                            CompletionSoundPlayer.play(option: CompletionSoundOption.option(for: selectedID))
                        }
                    }
                    settingRow(title: .replyVoice, description: .replyVoiceDesc, icon: "waveform", isOn: $settings.replyVoiceEnabled)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.scriptManagement.text)) {
                    ForEach(scriptManager.scripts) { script in
                        AppRowView(icon: "curlybraces", title: script.name, subtitle: script.sourcePath, showsChevron: false) {
                            Toggle("", isOn: Binding(
                                get: { script.isEnabled },
                                set: { _ in scriptManager.toggleScript(id: script.id) }
                            ))
                            Button(LocalizedKey.delete.text, role: .destructive) {
                                scriptManager.removeScript(id: script.id)
                            }
                        }
                        .listRowBackground(AppPalette.groupedCard)
                        .onTapGesture {
                            scriptPreviewText = scriptManager.sourceText(id: script.id)
                            showScriptPreview = true
                        }
                    }
                    Button(LocalizedKey.importScript.text) {
                        scriptManager.importError = nil
                        showScriptImporter = true
                    }
                    .listRowBackground(AppPalette.groupedCard)
                    if let importError = scriptManager.importError, !importError.isEmpty {
                        Text(importError)
                            .font(.caption)
                            .foregroundColor(AppPalette.secondaryText)
                            .listRowBackground(AppPalette.groupedCard)
                    }
                }

                Section(header: AppSectionTitle(text: LocalizedKey.downloadBehavior.text)) {
                    TextField(LocalizedKey.downloadDirectory.text, text: Binding(
                        get: { settings.defaultDownloadDirectory },
                        set: { settings.defaultDownloadDirectory = SettingsStore.sanitizedDirectory($0) }
                    ))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .listRowBackground(AppPalette.groupedCard)
                    settingRow(title: .downloadMirrorEnabled, description: .downloadMirrorDesc, icon: "arrow.down.circle", isOn: $settings.downloadMirrorEnabled)
                    ForEach(Array(settings.downloadMirrors.enumerated()), id: \.element.id) { index, mirror in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(LocalizedKey.mirrorName.text, text: mirrorNameBinding(index))
                                .textFieldStyle(.plain)
                            TextField(LocalizedKey.mirrorURL.text, text: mirrorURLBinding(index))
                                .textFieldStyle(.plain)
                            HStack(spacing: 12) {
                                Toggle("", isOn: mirrorEnabledBinding(index))
                                    .labelsHidden()
                                Button {
                                    UIPasteboard.general.string = mirror.urlString
                                } label: {
                                    Text(LocalizedKey.copy.text)
                                }
                                Button(LocalizedKey.delete.text, role: .destructive) {
                                    settings.removeMirror(id: mirror.id)
                                }
                            }
                        }
                        .listRowBackground(AppPalette.groupedCard)
                    }
                    TextField(LocalizedKey.hfBaseURL.text, text: $settings.hfBaseURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .listRowBackground(AppPalette.groupedCard)
                    descriptionText(.hfBaseURLDesc)
                    Button {
                        settings.addMirror()
                    } label: {
                        AppRowView(
                            icon: "plus",
                            title: LocalizedKey.addMirror.text,
                            subtitle: "\(settings.downloadMirrors.count)",
                            showsChevron: true
                        ) {}
                    }
                    .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.versionTitle.text)) {
                    AppRowView(
                        icon: "info.circle",
                        title: "\(LocalizedKey.versionTitle.text)：\(appVersion)",
                        subtitle: LocalizedKey.updateUpToDate.text,
                        showsChevron: false
                    ) {}
                    .listRowBackground(AppPalette.groupedCard)
                    AppRowView(
                        icon: "archivebox",
                        title: LocalizedKey.clearCache.text,
                        subtitle: "\(cacheCount) 条 · \(cacheCharacterCount) 字符",
                        showsChevron: false
                    ) {
                        Button(LocalizedKey.clear.text) {
                            _ = MemoryManager.shared.clearTemporaryCache()
                            cacheCount = MemoryManager.shared.cachedTextCount
                            cacheCharacterCount = MemoryManager.shared.cachedTextCharacterCount
                        }
                        .disabled(cacheCount == 0 && cacheCharacterCount == 0)
                    }
                    .listRowBackground(AppPalette.groupedCard)
                }

                Section(header: AppSectionTitle(text: LocalizedKey.buildStatus.text)) {
                    Button {
                        showBuildRecords = true
                    } label: {
                        AppRowView(
                            icon: "hammer",
                            title: LocalizedKey.buildStatus.text,
                            subtitle: "\(buildRecordCount)",
                            showsChevron: true
                        ) {
                            Text(statusSummary)
                                .font(.caption)
                                .foregroundColor(AppPalette.secondaryText)
                        }
                    }
                    .listRowBackground(AppPalette.groupedCard)
                }
                }
                .scrollContentBackground(.hidden)
                .background(.clear)
            }
            .navigationTitle(LocalizedKey.tabSettings.text)
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(
                isPresented: $showScriptImporter,
                allowedContentTypes: [.data, .plainText, .json, .sourceCode],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        scriptManager.importScript(fileURL: url)
                    }
                case .failure(let failure):
                    scriptManager.importError = failure.localizedDescription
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
                cacheCount = MemoryManager.shared.cachedTextCount
                cacheCharacterCount = MemoryManager.shared.cachedTextCharacterCount
                if settings.useLocation {
                    locationManager.requestLocation()
                }
            }
            .onChange(of: settings.useLocation) { enabled in
                if enabled {
                    locationManager.requestLocation()
                }
            }
            .padding(.bottom, 72)
        }
    }

    private func settingRow(title: LocalizedKey, description: LocalizedKey, icon: String, isOn: Binding<Bool>) -> some View {
        AppRowView(icon: icon, title: title.text, subtitle: description.text, showsChevron: false) {
            Toggle("", isOn: isOn)
                .labelsHidden()
        }
        .listRowBackground(AppPalette.groupedCard)
    }

    private func mirrorNameBinding(_ index: Int) -> Binding<String> {
        return Binding(
            get: { settings.downloadMirrors[index].name },
            set: { newValue in
                let mirror = settings.downloadMirrors[index]
                settings.updateMirror(id: mirror.id, name: newValue, urlString: mirror.urlString, enabled: mirror.enabled)
            }
        )
    }

    private func mirrorURLBinding(_ index: Int) -> Binding<String> {
        return Binding(
            get: { settings.downloadMirrors[index].urlString },
            set: { newValue in
                let mirror = settings.downloadMirrors[index]
                settings.updateMirror(id: mirror.id, name: mirror.name, urlString: newValue, enabled: mirror.enabled)
            }
        )
    }

    private func mirrorEnabledBinding(_ index: Int) -> Binding<Bool> {
        return Binding(
            get: { settings.downloadMirrors[index].enabled },
            set: { newValue in
                let mirror = settings.downloadMirrors[index]
                settings.updateMirror(id: mirror.id, name: mirror.name, urlString: mirror.urlString, enabled: newValue)
            }
        )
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
            .onAppear {
                buildStatusManager.refreshRuns()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        buildStatusManager.refreshRuns()
                    } label: {
                        if buildStatusManager.isRefreshing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(buildStatusManager.isRefreshing)
                }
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
