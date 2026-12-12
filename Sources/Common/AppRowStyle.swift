import SwiftUI

// 统一列表行样式：蓝色圆形图标、标题/副标题、右侧状态与箭头，供设置、模型模板和历史清单复用。
struct AppRowIconView: View {
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(AppPalette.accent)
            .frame(width: 36, height: 36)
            .background(Circle().fill(AppPalette.iconBackground))
    }
}

struct AppRowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(AppPalette.secondaryText)
    }
}

struct AppSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundColor(AppPalette.secondaryText)
            .padding(.horizontal, 4)
    }
}

struct AppRowView<Trailing: View>: View {
    let icon: String
    let title: String
    let subtitle: String?
    let showsChevron: Bool
    @ViewBuilder var trailing: () -> Trailing

    init(icon: String, title: String, subtitle: String?, showsChevron: Bool, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.showsChevron = showsChevron
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 12) {
            AppRowIconView(icon: icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body)
                    .foregroundColor(AppPalette.primaryText)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(AppPalette.secondaryText)
                }
            }
            Spacer(minLength: 12)
            trailing()
            if showsChevron {
                AppRowChevron()
            }
        }
        .frame(minHeight: 52)
        .padding(.vertical, 8)
    }
}
