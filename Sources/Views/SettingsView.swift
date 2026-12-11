import SwiftUI
import UniformTypeIdentifiers

// 设置页：语言、主题、浏览器显示开关、定位、通知、脚本管理、下载目录、版本更新、通用设置。
struct SettingsView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var scriptManager: ScriptManager
    @State private var showScriptImporter: Bool = false

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return version ?? "1.0"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(LocalizedKey.tabSettings.text) {
                    Picker(LocalizedKey.tabSettings.text, selection: $settings.appLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(LocalizedKey.tabModels.text) {
                    Picker(LocalizedKey.tabModels.text, selection: $settings.theme) {
                        Text(LocalizedKey.themeLight.text).tag(AppTheme.light)
                        Text(LocalizedKey.themeDark.text).tag(AppTheme.dark)
                        Text(LocalizedKey.themeSystem.text).tag(AppTheme.system)
                    }
                    .pickerStyle(.segmented)
                }

                Section(LocalizedKey.tabBrowser.text) {
                    Toggle(LocalizedKey.tabBrowser.text, isOn: $settings.showBrowserPage)
                    Toggle(LocalizedKey.useLocation.text, isOn: $settings.useLocation)
                    Toggle(LocalizedKey.dailyNews.text, isOn: $settings.dailyNewsEnabled)
                    Toggle(LocalizedKey.reduceMotion.text, isOn: $settings.reduceMotion)
                }

                Section(LocalizedKey.importScript.text) {
                    ForEach(scriptManager.scripts) { script in
                        HStack {
                            Text(script.name)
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

                Section(LocalizedKey.download.text) {
                    Text("\(LocalizedKey.downloadDirectory.text)：\(settings.defaultDownloadDirectory)")
                    Text("\(LocalizedKey.versionUpdate.text)：\(appVersion)")
                }
            }
            .navigationTitle(LocalizedKey.tabSettings.text)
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
        }
    }
}
