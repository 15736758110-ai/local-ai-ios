import SwiftUI

// 设置页仅保留：语言、外观、版本信息、自动更新。
struct SettingsView: View {
    @Environment(\\.colorScheme) private var colorScheme
    @EnvironmentObject var settings: SettingsStore
    @AppStorage("automaticUpdatesEnabled") private var automaticUpdatesEnabled = true

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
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

                    Section(header: AppSectionTitle(text: LocalizedKey.versionTitle.text)) {
                        AppRowView(
                            icon: "info.circle",
                            title: "Local AI",
                            subtitle: "版本：\\(appVersion)（\\(buildNumber)）",
                            showsChevron: false
                        ) {}
                        .listRowBackground(AppPalette.groupedCard)
                    }

                    Section(header: AppSectionTitle(text: "自动更新")) {
                        Toggle(isOn: $automaticUpdatesEnabled) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("自动检查更新")
                                Text("开启后保存自动更新偏好；自动下载安装流程尚未接入。")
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
            .padding(.bottom, 72)
        }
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
