import SwiftUI

// 通用主题：白天 / 黑夜双主题，浏览器框架跟随 App 当前主题。
enum AppTheme: String, CaseIterable, Identifiable {
    case light
    case dark
    case system

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

// 界面配色占位规范：低饱和、低对比、护眼；主色用于按钮、选中态、链接。
struct AppPalette {
    static let background = Color(uiColor: .systemBackground)
    static let secondaryBackground = Color(uiColor: .secondarySystemBackground)
    static let cardBackground = Color(uiColor: .tertiarySystemBackground)
    static let primaryText = Color(uiColor: .label)
    static let secondaryText = Color(uiColor: .secondaryLabel)
    static let accent = Color.accentColor
    static let danger = Color(uiColor: .systemRed)
}
