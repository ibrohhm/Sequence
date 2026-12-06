import SwiftUI
import StudioCore

enum SettingsTab: String, CaseIterable { case general, vaults, slack, about }

/// The Settings window (⌘, and the rail gear): a page list on the left and the page in a rounded panel.
struct SettingsView: View {
    @AppStorage("settingsTab") private var tab = SettingsTab.general.rawValue
    @AppStorage("theme") private var rawTheme = "light"
    private var theme: Theme { Theme(rawValue: rawTheme) ?? .light }

    private let top: [(SettingsTab, String, String)] = [(.general, "General", "gearshape"), (.vaults, "Vaults", "folder"), (.slack, "Slack", "number")]

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(top, id: \.0) { item in navRow(item.0, item.1, item.2) }
                Spacer(minLength: 0)
                navRow(.about, "About", "info.circle")
            }
            .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 10)
            .frame(width: 220)
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(theme.panelBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border))
                .padding(.trailing, 8).padding(.bottom, 8)
        }
        .frame(width: 860, height: 640)
        .background(theme.frameBackground)
        .preferredColorScheme(theme.colorScheme)
    }

    @ViewBuilder private var page: some View {
        switch SettingsTab(rawValue: tab) ?? .general {
        case .general: ScrollView { GeneralSettings().padding(.horizontal, 32).padding(.vertical, 28) }
        case .vaults: VaultsView().scrollContentBackground(.hidden)
        case .slack: ScrollView { SlackSettingsView().padding(.horizontal, 32).padding(.vertical, 28) }
        case .about: AboutView().scrollContentBackground(.hidden)
        }
    }

    private func navRow(_ item: SettingsTab, _ title: String, _ symbol: String) -> some View {
        let selected = tab == item.rawValue
        return Button { tab = item.rawValue } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 16)
                    .foregroundStyle(selected ? theme.iconActive : theme.iconMuted)
                Text(title).font(.system(size: 13)).foregroundStyle(selected ? theme.segmentTextSelected : theme.rowText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? theme.selectedRow : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct GeneralSettings: View {
    @AppStorage("theme") private var rawTheme = "light"
    @AppStorage("aiEditorEnabled") private var aiEnabled = true
    @AppStorage("showFolderIcons") private var showFolderIcons = true
    @AppStorage("showFileIcons") private var showFileIcons = true
    @AppStorage("showClaudeFiles") private var showClaudeFiles = false
    @AppStorage("appIcon") private var appIcon = AppIconStyle.standard.rawValue
    @AppStorage("diagramStyle") private var diagramStyle = DiagramStyle.standard.rawValue
    @AppStorage(MarkdownView.outlineKey) private var showOutline = true
    private var theme: Theme { Theme(rawValue: rawTheme) ?? .light }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsPageHeader(title: "General")
            SettingsGroup(title: "Appearance") {
                SettingsRow(title: "Theme") {
                    HStack(spacing: 4) {
                        themeButton(.light, symbol: "sun.max")
                        themeButton(.dark, symbol: "moon")
                    }
                }
                SettingsRow(title: "Diagram style", detail: "How PlantUML diagrams look everywhere, including exports. A skinparam in the file still wins.") {
                    HStack(spacing: 4) { ForEach(DiagramStyle.allCases, id: \.self) { styleButton($0) } }
                }
                SettingsRow(title: "App icon", detail: "The Dock icon while Sequence is open.") {
                    HStack(spacing: 6) { ForEach(AppIconStyle.allCases, id: \.self) { iconButton($0) } }
                }
            }
            SettingsGroup(title: "Sidebar") {
                SettingsRow(title: "Show folder icons") { toggle($showFolderIcons) }
                SettingsRow(title: "Show file icons") { toggle($showFileIcons) }
                SettingsRow(title: "Show CLAUDE.md files") { toggle($showClaudeFiles) }
            }
            SettingsGroup(title: "Markdown") {
                SettingsRow(title: "Show table of contents", detail: "The section list on the right of the markdown preview, in windows at least 900pt wide.") {
                    toggle($showOutline)
                }
            }
            SettingsGroup(title: "AI editor") {
                SettingsRow(title: "Show AI editor",
                            detail: "The prompt bar at the bottom of each file (⌘K focuses it). It sends the file's text to Claude Code to apply your change.") {
                    toggle($aiEnabled)
                }
            }
        }
    }

    private func toggle(_ value: Binding<Bool>) -> some View {
        Toggle("", isOn: value).toggleStyle(.switch).labelsHidden().controlSize(.small)
    }

    private func iconButton(_ style: AppIconStyle) -> some View {
        let selected = AppIconStyle(stored: appIcon) == style
        return Button {
            appIcon = style.rawValue
            style.apply()
        } label: {
            Image(nsImage: style.image).resizable().frame(width: 40, height: 40)
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 11).strokeBorder(selected ? theme.accent : Color.clear, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(style.title)
    }

    private func styleButton(_ style: DiagramStyle) -> some View {
        let selected = DiagramStyle(stored: diagramStyle) == style
        return Button { diagramStyle = style.rawValue } label: {
            Text(style.title).font(.system(size: 12))
                .foregroundStyle(selected ? theme.accent : theme.rowText)
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(selected ? theme.selectedRow : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func themeButton(_ option: Theme, symbol: String) -> some View {
        let selected = rawTheme == option.rawValue
        return Button { rawTheme = option.rawValue } label: {
            Image(systemName: symbol).font(.system(size: 14))
                .foregroundStyle(selected ? theme.accent : theme.iconMuted)
                .frame(width: 32, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(selected ? theme.selectedRow : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(option == .dark ? "Dark" : "Light")
    }
}

extension OpenSettingsAction {
    /// Opens the Settings window on `tab`.
    func callAsFunction(tab: SettingsTab) {
        UserDefaults.standard.set(tab.rawValue, forKey: "settingsTab")
        self()
    }
}

extension AppIconStyle {
    /// The icon image: the chosen resource, or the bundle's own icon.
    var image: NSImage {
        resource.flatMap { NSImage(contentsOf: AppResources.url($0)) } ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }

    /// Sets the Dock icon; the default clears the override.
    func apply() {
        NSApp.applicationIconImage = resource.flatMap { NSImage(contentsOf: AppResources.url($0)) }
    }
}
