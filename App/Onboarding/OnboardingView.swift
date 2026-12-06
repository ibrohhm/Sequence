import SwiftUI
import StudioCore

/// First run on a Mac with no vaults: Welcome, vaults, then Slack sync setup (frames 11–13).
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel

    private var step: Int { model.onboardingStep ?? 1 }

    var body: some View {
        VStack(spacing: 8) {
            if let notice = model.notice {
                HStack(spacing: 12) {
                    Text("!").font(.system(size: 13, weight: .bold)).foregroundStyle(model.theme.attentionText)
                    Text(notice).font(.system(size: 12)).foregroundStyle(model.theme.segmentTextSelected).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button("Dismiss") { model.notice = nil }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.attentionFill))
            }
            Group {
                switch step {
                case 1: WelcomeStep()
                case 2: VaultStep()
                default: SlackStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(model.theme.frameBackground)
    }
}

/// Step dots, bottom left of every step.
private struct StepDots: View {
    @EnvironmentObject var model: AppModel
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { index in
                Capsule().fill(index == current ? model.theme.segmentTextSelected : model.theme.outlineStroke)
                    .frame(width: index == current ? 18 : 6, height: 6)
            }
        }
    }
}

private struct StepButton: View {
    @EnvironmentObject var model: AppModel
    let title: String
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium))
                .foregroundStyle(primary ? model.theme.panelBackground : model.theme.strongText)
                .padding(.horizontal, 14).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 7).fill(primary ? model.theme.segmentTextSelected : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(primary ? Color.clear : model.theme.outlineStroke))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The rounded panel each step sits in, with its footer row.
private struct StepPanel<Content: View, Footer: View>: View {
    @EnvironmentObject var model: AppModel
    let current: Int
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 10) {
                StepDots(current: current)
                Spacer()
                footer()
            }
        }
        .padding(.horizontal, 40).padding(.vertical, 32)
        .background(RoundedRectangle(cornerRadius: 12).fill(model.theme.panelBackground))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.theme.border))
    }
}

// MARK: Step 1

private struct WelcomeStep: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        StepPanel(current: 1) {
            VStack(spacing: 14) {
                Spacer()
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                Text("Welcome to Sequence").font(.system(size: 26, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                Text("Diagrams, notes and the Slack threads waiting on you,\nin one calm place on your Mac.")
                    .font(.system(size: 14)).foregroundStyle(model.theme.strongText).multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    tile("point.3.connected.trianglepath.dotted", "PlantUML, live", "Edit and see the diagram side by side")
                    tile("checkmark.circle", "Your tasks", "Local to-dos linked to files")
                    tile("list.bullet.rectangle", "Slack threads", "Tag with an emoji, sync on demand")
                }
                .frame(maxWidth: 640).padding(.top, 14)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } footer: {
            StepButton(title: "Get started", primary: true) { model.onboardingStep = 2 }
        }
    }

    private func tile(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(model.theme.segmentText)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
            Text(text).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
    }
}

// MARK: Step 2

private struct VaultStep: View {
    @EnvironmentObject var model: AppModel
    @State private var createNew = false
    @State private var newName = "Notes"
    @State private var candidates: [VaultCandidate] = []
    @State private var ticked: Set<URL> = []
    @State private var scanning = true

    var body: some View {
        StepPanel(current: 2) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Step 2 of 3").font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
                Text("Where do your diagrams live?").font(.system(size: 24, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                Text("A vault is any folder. Sequence shows its .puml and .md files and never moves them.")
                    .font(.system(size: 13)).foregroundStyle(model.theme.strongText)
                HStack(spacing: 12) {
                    choice("folder", "Open a folder", "Use files you already have", selected: !createNew) { createNew = false }
                    choice("folder.badge.plus", "Create a new vault", "Empty folder in ~/Documents/Sequence", selected: createNew) { createNew = true }
                }
                .padding(.top, 6)
                if createNew {
                    TextField("Vault name", text: $newName).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                } else {
                    found
                }
            }
        } footer: {
            StepButton(title: "Back") { model.onboardingStep = 1 }
            StepButton(title: "Continue", primary: true, action: proceed)
                .disabled(createNew ? newName.trimmingCharacters(in: .whitespaces).isEmpty : ticked.isEmpty)
        }
        .task { await scan() }
    }

    private func choice(_ symbol: String, _ title: String, _ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(model.theme.segmentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                    Text(text).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.square.fill" : "square").foregroundStyle(model.theme.segmentTextSelected)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? model.theme.segmentTextSelected : model.theme.cardBorder, lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var found: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Found on this Mac").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.subtitleText)
            VStack(spacing: 0) {
                if scanning && candidates.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("Looking in Documents, Desktop and your project folders…") }
                        .font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).padding(14)
                } else if candidates.isEmpty {
                    Text("Nothing found. Choose a folder below.").font(.system(size: 12)).foregroundStyle(model.theme.subtitleText).padding(14)
                }
                ForEach(Array(candidates.enumerated()), id: \.element.url) { index, candidate in
                    if index > 0 { Divider().overlay(model.theme.cardBorder) }
                    Button { toggle(candidate.url) } label: {
                        HStack {
                            Text(candidate.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.system(size: 12, design: .monospaced)).foregroundStyle(model.theme.segmentTextSelected)
                            Spacer()
                            Text(candidate.label).font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
                            Image(systemName: ticked.contains(candidate.url) ? "checkmark" : "circle").font(.system(size: 11))
                                .foregroundStyle(ticked.contains(candidate.url) ? model.theme.segmentTextSelected : model.theme.outlineStroke).frame(width: 16)
                        }
                        .padding(.horizontal, 14).frame(height: 38)
                        .background(ticked.contains(candidate.url) ? model.theme.selectedRow : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
            Button("Choose another folder…", action: chooseFolder).buttonStyle(.plain)
                .font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
        }
    }

    private func toggle(_ url: URL) {
        if ticked.contains(url) { ticked.remove(url) } else { ticked.insert(url) }
    }

    private func scan() async {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = VaultFinder.defaultRoots.map { home.appendingPathComponent($0) }
        let existing = Set(model.vaults.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        let found = await Task.detached(priority: .userInitiated) { VaultFinder.candidates(roots: roots, existing: existing) }.value
        candidates = found
        if ticked.isEmpty, let first = found.first { ticked = [first.url] }
        scanning = false
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use as Vault"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !candidates.contains(where: { $0.url == url }) { candidates.append(VaultCandidate(url: url, diagrams: 0, notes: 0)) }
        ticked.insert(url)
    }

    /// Registers the ticked folders (or creates the vault) and opens the biggest one; moves on to step 3 only once a vault is open.
    private func proceed() {
        model.notice = nil
        if createNew {
            model.createVault(named: newName.trimmingCharacters(in: .whitespaces))
        } else {
            let chosen = candidates.filter { ticked.contains($0.url) }.sorted { $0.total > $1.total }.map(\.url)
            do {
                try VaultStore.shared.update { list in for url in chosen.dropFirst() { _ = list.add(folder: url) } }
            } catch {
                model.notice = "Could not add the other folders: \(error.localizedDescription)"
            }
            if let first = chosen.first { model.openRoot(first) }
        }
        if model.rootFolder != nil { model.onboardingStep = 3 }
    }
}

// MARK: Step 3

private struct SlackStep: View {
    @EnvironmentObject var model: AppModel
    @State private var claude: SetupStatus?
    @State private var node: SetupStatus?
    @State private var workbench: SetupStatus?
    @State private var server: SetupStatus?
    @State private var skill: SetupStatus?
    @State private var claudeURL: URL?
    @State private var nodeURL: URL?
    @State private var fixError: [String: String] = [:]
    @State private var fixing: Set<String> = []
    @State private var review = true
    @State private var bugs = false

    private let check = SetupCheck(run: SetupCheck.liveRunner(), home: FileManager.default.homeDirectoryForCurrentUser)
    private var serverScript: URL { AppResources.url("mcp/dist/index.js") }
    private var bundledSkill: URL { AppResources.url("mcp/skills/sync-slack-tasks") }

    var body: some View {
        StepPanel(current: 3) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Step 3 of 3  ·  optional").font(.system(size: 12)).foregroundStyle(model.theme.subtitleText)
                Text("Track Slack threads as tasks").font(.system(size: 24, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                Text("React to a thread with an emoji and press Sync. Claude Code reads it and writes the task here.")
                    .font(.system(size: 13)).foregroundStyle(model.theme.strongText)
                Text("Checking your setup").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.subtitleText).padding(.top, 6)
                VStack(spacing: 0) {
                    row("Claude Code", claude, fixKey: nil)
                    Divider().overlay(model.theme.cardBorder)
                    row("Node", node, fixKey: nil)
                    Divider().overlay(model.theme.cardBorder)
                    row("Slack access", workbench, fixKey: nil)
                    Divider().overlay(model.theme.cardBorder)
                    row("Sequence MCP server", server, fixKey: "server")
                    Divider().overlay(model.theme.cardBorder)
                    row("Claude sync instructions", skill, fixKey: "skill")
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
                Text("Start with these tags").font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.subtitleText).padding(.top, 6)
                HStack(spacing: 12) {
                    tagTile("⌛", "To-do", "Slack To-dos + loading reaction", on: .constant(true), locked: true)
                    tagTile("👀", "Review", "eyes reaction", on: $review, locked: false)
                    tagTile("🐛", "Bugs", "bug reaction", on: $bugs, locked: false)
                }
            }
        } footer: {
            Button("Skip for now") { finish(createTags: false) }.buttonStyle(.plain)
                .font(.system(size: 13)).foregroundStyle(model.theme.subtitleText).padding(.trailing, 6)
            StepButton(title: "Back") { model.onboardingStep = 2 }
            StepButton(title: "Finish", primary: true) { finish(createTags: true) }
        }
        .task { await runChecks() }
    }

    private func row(_ title: String, _ status: SetupStatus?, fixKey: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(model.theme.segmentTextSelected)
                    Text(detail(status)).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if let fixKey, case .needsYou = status { fixButton(fixKey) }
                chip(status)
            }
            if let fixKey, case .needsYou = status {
                Text(command(for: fixKey)).font(.system(size: 11, design: .monospaced)).foregroundStyle(model.theme.subtitleText)
                    .textSelection(.enabled).lineLimit(2)
            }
            if let fixKey, let error = fixError[fixKey] {
                Text(error).font(.system(size: 11)).foregroundStyle(model.theme.attentionText).textSelection(.enabled).lineLimit(3)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func detail(_ status: SetupStatus?) -> String {
        switch status {
        case .ready(let text), .needsYou(let text): return text
        case .couldNotCheck: return "Couldn't check. Retry in a moment."
        case nil: return "Checking…"
        }
    }

    @ViewBuilder private func chip(_ status: SetupStatus?) -> some View {
        switch status {
        case .ready: SetupChip(text: "✓ Ready", colors: model.theme.statusColors(SlackColumns.done))
        case .needsYou: SetupChip(text: "Needs you", colors: (model.theme.attentionFill, model.theme.attentionText))
        case .couldNotCheck:
            Button("Retry") { Task { await runChecks() } }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.theme.strongText)
        case nil: ProgressView().controlSize(.mini)
        }
    }

    private func fixButton(_ key: String) -> some View {
        let blocked = key == "server" && (claudeURL == nil || !isReady(node))
        return Button { Task { await fix(key) } } label: {
            Group {
                if fixing.contains(key) { ProgressView().controlSize(.mini) } else { Text("Fix") }
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.strongText)
            .padding(.horizontal, 10).frame(height: 24)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(model.theme.outlineStroke))
        }
        .buttonStyle(.plain)
        .disabled(blocked || fixing.contains(key))
        .help(blocked ? "Needs Claude Code and Node first" : "Run the command below")
    }

    private func isReady(_ status: SetupStatus?) -> Bool {
        if case .ready = status { return true }
        return false
    }

    /// The exact command a Fix runs, shown before it runs.
    private func command(for key: String) -> String {
        if key == "skill" { return "ln -s \(bundledSkill.path) ~/.claude/skills/sync-slack-tasks" }
        let add = "claude " + SetupCheck.mcpAddArguments(node: nodeURL ?? URL(fileURLWithPath: "node"), server: serverScript).joined(separator: " ")
        if case .needsYou("Points at a missing file") = server { return "claude " + SetupCheck.mcpRemoveArguments().joined(separator: " ") + " && " + add }
        return add
    }

    private func fix(_ key: String) async {
        fixing.insert(key)
        defer { fixing.remove(key) }
        fixError[key] = nil
        if key == "skill" {
            do { try check.linkSkill(from: bundledSkill) } catch { fixError[key] = error.localizedDescription }
            skill = check.skill()
            return
        }
        guard let claudeURL, let nodeURL else { return }
        let run = SetupCheck.liveRunner()
        if case .needsYou("Points at a missing file") = server {
            _ = await run(claudeURL, SetupCheck.mcpRemoveArguments())
        }
        let reply = await run(claudeURL, SetupCheck.mcpAddArguments(node: nodeURL, server: serverScript))
        if reply == nil { fixError[key] = "claude did not answer in time." } else if let reply, reply.status != 0 {
            fixError[key] = reply.err.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        server = await check.mcpServer(claude: claudeURL)
    }

    private func runChecks() async {
        claude = nil; node = nil; workbench = nil; server = nil; skill = nil
        claudeURL = try? ToolLocator(searchDirs: ToolLocator.claudeDirs).claude()
        nodeURL = try? ToolLocator(searchDirs: ToolLocator.nodeDirs).node()
        claude = claudeURL.map { .ready($0.path) } ?? .needsYou("Install Claude Code and sign in (claude.com/claude-code)")
        skill = check.skill()
        node = await check.node(nodeURL)
        guard let claudeURL else {
            workbench = .needsYou("Needs Claude Code first")
            server = .needsYou("Needs Claude Code first")
            return
        }
        async let slack = check.workbench(claude: claudeURL)
        async let mcp = check.mcpServer(claude: claudeURL)
        workbench = await slack
        server = await mcp
    }

    private func tagTile(_ glyph: String, _ name: String, _ source: String, on: Binding<Bool>, locked: Bool) -> some View {
        Button { if !locked { on.wrappedValue.toggle() } } label: {
            HStack(spacing: 10) {
                Text(glyph)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.segmentTextSelected)
                    Text(source).font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                }
                Spacer()
                Image(systemName: on.wrappedValue ? "checkmark.square.fill" : "square").foregroundStyle(model.theme.segmentTextSelected)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(model.theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.theme.cardBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(locked ? "To-do is built in" : "")
    }

    /// Creates the ticked starter tags (when finishing) and leaves onboarding for Home.
    private func finish(createTags: Bool) {
        if createTags, let root = model.rootFolder, LaunchMigration.blocksTagFiles(in: root) {
            model.notice = LaunchMigration.blockedMessage
        } else if createTags, let root = model.rootFolder {
            let store = VaultTaskStore(root: root)
            do { try store.createBuiltins() } catch { model.notice = "Could not create the built-in tags: \(error.localizedDescription)" }
            let existing = (try? store.tags()) ?? []
            let chosen = [review ? StarterTags.review : nil, bugs ? StarterTags.bugs : nil].compactMap { $0 }
            for (offset, tag) in StarterTags.missing(chosen, existing: existing).enumerated() {
                var placed = tag
                placed.position = existing.count + offset
                do { try store.saveTag(placed) } catch { model.notice = "Could not create the \(tag.name) tag: \(error.localizedDescription)" }
            }
        }
        if createTags, model.rootFolder == nil { model.notice = "Open a vault to create the tags." }
        model.onboardingStep = nil
    }
}

private struct SetupChip: View {
    let text: String
    let colors: (fill: Color, text: Color)

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(colors.text)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(colors.fill))
    }
}
