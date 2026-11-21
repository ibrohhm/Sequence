import SwiftUI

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
            }
            SettingsGroup(title: "Sidebar") {
                SettingsRow(title: "Show folder icons") { toggle($showFolderIcons) }
                SettingsRow(title: "Show file icons") { toggle($showFileIcons) }
                SettingsRow(title: "Show CLAUDE.md files") { toggle($showClaudeFiles) }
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
