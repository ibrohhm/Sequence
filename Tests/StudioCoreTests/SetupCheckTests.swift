import Foundation
import Testing
@testable import StudioCore

@Suite struct SetupCheckTests {
    let claude = URL(fileURLWithPath: "/c/claude")

    func home() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func check(_ reply: (status: Int32, out: String, err: String)?, home: URL? = nil) throws -> SetupCheck {
        SetupCheck(run: { _, _ in reply }, home: try home ?? self.home())
    }

    func scriptFile() throws -> URL {
        let url = try home().appendingPathComponent("index.js")
        try "x".write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func nodeReadyWithVersion() async throws {
        let status = try await check((0, "v22.11.0\n", "")).node(URL(fileURLWithPath: "/n/node"))
        #expect(status == .ready("/n/node · v22.11.0"))
    }

    /// The server uses node:sqlite, which older Node versions do not have; such a Node must never read Ready.
    @Test func nodeOlderThan22_5IsTooOld() async throws {
        #expect(try await check((0, "v20.1.0", "")).node(URL(fileURLWithPath: "/n/node")) == .needsYou("Node v20.1.0 is too old"))
        #expect(try await check((0, "v22.4.9", "")).node(URL(fileURLWithPath: "/n/node")) == .needsYou("Node v22.4.9 is too old"))
    }

    @Test func nodeMissingNeedsYou() async throws {
        #expect(try await check((0, "", "")).node(nil) == .needsYou("Install Node 22.5 or newer (brew install node)"))
    }

    @Test func timeoutIsCouldNotCheck() async throws {
        #expect(try await check(nil).workbench(claude: claude) == .couldNotCheck)
        #expect(try await check(nil).mcpServer(claude: claude) == .couldNotCheck)
    }

    @Test func workbenchRegisteredIsReady() async throws {
        #expect(try await check((0, "workbench:\n", "")).workbench(claude: claude) == .ready("Slack is read through Workbench"))
        #expect(try await check((1, "", "not found")).workbench(claude: claude) == .needsYou("Add the Workbench MCP server to Claude Code and sign in."))
    }

    @Test func mcpReadyWhenScriptExists() async throws {
        let script = try scriptFile()
        let status = try await check((0, "sequence-vaults:\n  Command: /n/node\n  Args: \(script.path)\n", "")).mcpServer(claude: claude)
        #expect(status == .ready("/n/node \(script.path)"))
    }

    /// A config copied from another Mac can name a repo that is not here; sync would fail, so it is not Ready.
    @Test func registeredButMissingScriptNeedsYou() async throws {
        let status = try await check((0, "sequence-vaults:\n  Command: node\n  Args: /gone/repo/mcp/dist/index.js\n", "")).mcpServer(claude: claude)
        #expect(status == .needsYou("Points at a missing file"))
    }

    /// A working registration must never be reported broken: Fix would remove it.
    @Test func scriptPathWithSpacesIsReady() async throws {
        let dir = try home().appendingPathComponent("My Repo/mcp/dist")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("index.js")
        try "x".write(to: script, atomically: true, encoding: .utf8)
        let status = try await check((0, "sequence-vaults:\n  Command: node\n  Args: \(script.path)\n", "")).mcpServer(claude: claude)
        #expect(status == .ready("node \(script.path)"))
    }

    @Test func registrationWithoutAPathWeCanCheckIsLeftAlone() async throws {
        let status = try await check((0, "sequence-vaults:\n  Command: sequence-mcp\n  Args: \n", "")).mcpServer(claude: claude)
        #expect(status == .ready("sequence-mcp"))
        let mjs = try home().appendingPathComponent("server.mjs")
        try "x".write(to: mjs, atomically: true, encoding: .utf8)
        #expect(try await check((0, "  Command: node\n  Args: \(mjs.path)\n", "")).mcpServer(claude: claude) == .ready("node \(mjs.path)"))
    }

    @Test func mcpNotRegisteredNeedsYou() async throws {
        #expect(try await check((1, "", "No MCP server found")).mcpServer(claude: claude) == .needsYou("Not registered"))
    }

    @Test func mcpAddArgumentsAreExact() {
        #expect(SetupCheck.mcpAddArguments(node: URL(fileURLWithPath: "/n/node"), server: URL(fileURLWithPath: "/a/index.js"))
                == ["mcp", "add", "--scope", "user", "sequence-vaults", "--", "/n/node", "/a/index.js"])
        #expect(SetupCheck.mcpRemoveArguments() == ["mcp", "remove", "--scope", "user", "sequence-vaults"])
    }

    @Test func realSkillFolderIsReadyAndKept() throws {
        let h = try home()
        let skill = h.appendingPathComponent(".claude/skills/sync-slack-tasks")
        try FileManager.default.createDirectory(at: skill, withIntermediateDirectories: true)
        try "x".write(to: skill.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        let check = SetupCheck(run: { _, _ in nil }, home: h)
        #expect(check.skill() == .ready(skill.path))
        #expect(throws: (any Error).self) { try check.linkSkill(from: h) }
        #expect(FileManager.default.fileExists(atPath: skill.appendingPathComponent("SKILL.md").path))
    }

    @Test func danglingSkillLinkIsReplaced() throws {
        let h = try home()
        let skills = h.appendingPathComponent(".claude/skills")
        try FileManager.default.createDirectory(at: skills, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: skills.appendingPathComponent("sync-slack-tasks"), withDestinationURL: h.appendingPathComponent("gone"))
        let check = SetupCheck(run: { _, _ in nil }, home: h)
        #expect(check.skill() == .needsYou("Points at a missing folder"))
        let source = h.appendingPathComponent("bundle/sync-slack-tasks")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "x".write(to: source.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        try check.linkSkill(from: source)
        if case .ready = check.skill() {} else { Issue.record("expected ready after linking") }
    }

    @Test func linkSkillCreatesSkillsFolder() throws {
        let h = try home()
        let source = h.appendingPathComponent("bundle/sync-slack-tasks")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "x".write(to: source.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        let check = SetupCheck(run: { _, _ in nil }, home: h)
        #expect(check.skill() == .needsYou("Not installed yet"))
        try check.linkSkill(from: source)
        if case .ready = check.skill() {} else { Issue.record("expected ready after linking") }
    }

    @Test func starterTagsSkipExisting() {
        let missing = StarterTags.missing([StarterTags.review, StarterTags.bugs], existing: [StarterTags.review])
        #expect(missing.map(\.id) == ["bugs"])
        #expect(StarterTags.review.reactions == ["eyes"] && StarterTags.bugs.reactions == ["bug"])
        #expect(StarterTags.review.kind == .board)
    }
}

@Suite struct LiveRunnerTests {
    /// A CLI whose child keeps the output pipe open must still give up at the timeout instead of spinning forever.
    @Test func timeoutReturnsEvenWhenAChildHoldsThePipe() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let exe = dir.appendingPathComponent("slow")
        try "#!/bin/sh\nsleep 30 &\nsleep 30\n".write(to: exe, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        let started = Date()
        let reply = await SetupCheck.liveRunner(timeout: 0.5)(exe, [])
        #expect(reply == nil)
        #expect(Date().timeIntervalSince(started) < 10)
    }
}
