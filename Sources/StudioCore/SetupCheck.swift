import Foundation

public enum SetupStatus: Equatable, Sendable {
    case ready(String), needsYou(String), couldNotCheck
}

/// Runs a tool with arguments; nil when it timed out or could not start.
public typealias CommandRunner = @Sendable (URL, [String]) async -> (status: Int32, out: String, err: String)?

/// Checks, and fixes where it can, the Claude Code setup that Slack sync needs.
public struct SetupCheck: Sendable {
    public static let serverName = "sequence-vaults"
    public static let skillName = "sync-slack-tasks"
    public static let workbenchArguments = ["mcp", "get", "workbench"]
    public static let mcpGetArguments = ["mcp", "get", serverName]
    static let minimumNode = [22, 5]

    private let run: CommandRunner
    private let home: URL

    public init(run: @escaping CommandRunner, home: URL) {
        self.run = run
        self.home = home
    }

    public static func mcpAddArguments(node: URL, server: URL) -> [String] {
        ["mcp", "add", "--scope", "user", serverName, "--", node.path, server.path]
    }

    public static func mcpRemoveArguments() -> [String] {
        ["mcp", "remove", "--scope", "user", serverName]
    }

    public func node(_ url: URL?) async -> SetupStatus {
        guard let url else { return .needsYou("Install Node 22.5 or newer (brew install node)") }
        guard let reply = await run(url, ["--version"]) else { return .couldNotCheck }
        let version = reply.out.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = version.dropFirst().split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 2 else { return .couldNotCheck }
        let tooOld = parts[0] < Self.minimumNode[0] || (parts[0] == Self.minimumNode[0] && parts[1] < Self.minimumNode[1])
        return tooOld ? .needsYou("Node \(version) is too old") : .ready("\(url.path) · \(version)")
    }

    public func workbench(claude: URL) async -> SetupStatus {
        guard let reply = await run(claude, Self.workbenchArguments) else { return .couldNotCheck }
        return reply.status == 0 ? .ready("Slack is read through Workbench") : .needsYou("Add the Workbench MCP server to Claude Code and sign in.")
    }

    /// Ready only when the registered server's script exists on this Mac.
    public func mcpServer(claude: URL) async -> SetupStatus {
        guard let reply = await run(claude, Self.mcpGetArguments) else { return .couldNotCheck }
        guard reply.status == 0 else { return .needsYou("Not registered") }
        let lines = reply.out.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let command = lines.first { $0.hasPrefix("Command:") }.map { String($0.dropFirst("Command:".count)).trimmingCharacters(in: .whitespaces) } ?? ""
        let args = lines.first { $0.hasPrefix("Args:") }.map { String($0.dropFirst("Args:".count)).trimmingCharacters(in: .whitespaces) } ?? ""
        let shown = [command, args].filter { !$0.isEmpty }.joined(separator: " ")
        // Whole values first (paths may hold spaces), then any absolute path among the words.
        let paths = ([command, args] + (command + " " + args).split(separator: " ").map(String.init)).filter { $0.hasPrefix("/") }
        if paths.isEmpty || paths.contains(where: { FileManager.default.fileExists(atPath: $0) }) { return .ready(shown) }
        return .needsYou("Points at a missing file")
    }

    private var skillURL: URL { home.appendingPathComponent(".claude/skills/\(Self.skillName)") }

    public func skill() -> SetupStatus {
        let path = skillURL.path
        if FileManager.default.fileExists(atPath: skillURL.appendingPathComponent("SKILL.md").path) { return .ready(path) }
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil { return .needsYou("Points at a missing folder") }
        return .needsYou("Not installed yet")
    }

    /// Links the skill into ~/.claude/skills, replacing only a dangling symlink; a real folder there is left alone and throws.
    public func linkSkill(from source: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: skillURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? fm.destinationOfSymbolicLink(atPath: skillURL.path)) != nil, !fm.fileExists(atPath: skillURL.path) {
            try fm.removeItem(at: skillURL)
        }
        try fm.createSymbolicLink(at: skillURL, withDestinationURL: source)
    }

    /// Runs commands in a temp folder and gives up after `timeout` seconds.
    public static func liveRunner(timeout: TimeInterval = 15) -> CommandRunner {
        { tool, arguments in
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async {
                    let process = Process()
                    process.executableURL = tool
                    process.arguments = arguments
                    process.currentDirectoryURL = FileManager.default.temporaryDirectory
                    let out = Pipe(), err = Pipe()
                    process.standardOutput = out
                    process.standardError = err
                    process.standardInput = FileHandle.nullDevice
                    do { try process.run() } catch { return continuation.resume(returning: nil) }
                    let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                    var errData = Data()
                    let errDone = DispatchSemaphore(value: 0)
                    DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); errDone.signal() }
                    let outData = out.fileHandleForReading.readDataToEndOfFile()
                    errDone.wait()
                    process.waitUntilExit()
                    timer.cancel()
                    guard process.terminationReason == .exit else { return continuation.resume(returning: nil) }
                    continuation.resume(returning: (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self)))
                }
            }
        }
    }
}

/// The tags step 3 offers besides the built-in To-do.
public enum StarterTags {
    public static let review = SlackTag(id: "review", name: "Review", kind: .board, slackList: .none, reactions: ["eyes"], columns: SlackColumns.all, position: 0, builtin: false)
    public static let bugs = SlackTag(id: "bugs", name: "Bugs", kind: .board, slackList: .none, reactions: ["bug"], columns: SlackColumns.all, position: 0, builtin: false)

    public static func missing(_ chosen: [SlackTag], existing: [SlackTag]) -> [SlackTag] {
        let have = Set(existing.map(\.id))
        return chosen.filter { !have.contains($0.id) }
    }
}
