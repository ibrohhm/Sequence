import SwiftUI

/// The Settings window's theme, read from the same UserDefaults key as `AppModel.theme`.
struct SettingsTheme {
    @AppStorage("theme") private var raw = "light"
    var theme: Theme { Theme(rawValue: raw) ?? .light }
}

/// A page title with an optional subtitle and trailing accessory.
struct SettingsPageHeader<Accessory: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: () -> Accessory
    private var theme: Theme { SettingsTheme().theme }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(theme.segmentTextSelected)
                if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(theme.segmentText).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            accessory()
        }
    }
}

extension SettingsPageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil) { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

/// A labelled card of rows; each row draws its own hairline (`settingsRowDivider`).
struct SettingsGroup<Trailing: View, Content: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    private var theme: Theme { SettingsTheme().theme }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.subtitleText)
                Spacer(minLength: 0)
                trailing()
            }
            VStack(spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 10).fill(theme.cardBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.cardBorder))
        }
    }
}

extension SettingsGroup where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

extension View {
    /// The hairline under a settings row; the last one sits on the group's border.
    func settingsRowDivider(_ theme: Theme) -> some View {
        overlay(alignment: .bottom) { Rectangle().fill(theme.cardBorder).frame(height: 1) }
    }
}

/// One row: a title, an optional muted detail line and a trailing control.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var trailing: () -> Trailing
    private var theme: Theme { SettingsTheme().theme }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.segmentTextSelected)
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(theme.subtitleText).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .settingsRowDivider(theme)
    }
}

/// A small rounded label, neutral or in a given colour pair.
struct SettingsChip: View {
    let text: String
    var colors: (fill: Color, text: Color)?
    private var theme: Theme { SettingsTheme().theme }

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(colors?.text ?? theme.chipText)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(colors?.fill ?? theme.chipFill))
    }
}
