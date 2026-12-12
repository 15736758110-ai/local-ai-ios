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

    // 主题选项数量；供设置页主题状态展示。
    static var themeOptionCount: Int {
        return allCases.count
    }
}

// 界面配色占位规范：低饱和、低对比、护眼；主色用于按钮、选中态、链接。
struct AppPalette {
    static let background = Color(uiColor: .systemBackground)
    static let secondaryBackground = Color(uiColor: .secondarySystemBackground)
    static let cardBackground = Color(uiColor: .tertiarySystemBackground)
    static let groupedCard = Color(uiColor: .secondarySystemGroupedBackground)
    static let primaryText = Color(uiColor: .label)
    static let secondaryText = Color(uiColor: .secondaryLabel)
    static let accent = Color.accentColor
    static let danger = Color(uiColor: .systemRed)
    static let iconBackground = Color(red: 0.08, green: 0.24, blue: 0.46)
    static let pageTopDark = Color(red: 0.02, green: 0.03, blue: 0.07)
    static let pageBottomDark = Color(red: 0.03, green: 0.14, blue: 0.32)
    static let pageTopLight = Color(red: 0.95, green: 0.97, blue: 1.0)
    static let pageBottomLight = Color(red: 0.88, green: 0.93, blue: 1.0)

    static func pageGradient(for scheme: ColorScheme) -> LinearGradient {
        let top = scheme == .dark ? pageTopDark : pageTopLight
        let bottom = scheme == .dark ? pageBottomDark : pageBottomLight
        return LinearGradient(
            colors: [top, bottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
