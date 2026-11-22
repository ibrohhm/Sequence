import Foundation
import Testing
@testable import StudioCore

@Suite struct VaultFinderTests {
    func root() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("finder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func put(_ root: URL, _ paths: [String]) throws {
        for path in paths {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "x".write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func names(_ found: [VaultCandidate]) -> [String] { found.map(\.url.lastPathComponent) }

    @Test func keepsFolderWithOneDiagram() throws {
        let r = try root()
        try put(r, ["docs/flow.puml"])
        #expect(names(VaultFinder.candidates(roots: [r], existing: [])).contains("docs"))
    }

    /// Code repos are full of a few README.md files; only a folder with real notes is a likely vault.
    @Test func dropsFolderWithFourNotesKeepsFive() throws {
        let r = try root()
        try put(r, (1...4).map { "repo/n\($0).md" } + (1...5).map { "notes/n\($0).md" })
        let found = names(VaultFinder.candidates(roots: [r], existing: []))
        #expect(found.contains("notes"))
        #expect(!found.contains("repo"))
    }

    @Test func sortsByCountAndCapsAtLimit() throws {
        let r = try root()
        for index in 1...10 { try put(r, (0..<index).map { "f\(index)/d\($0).puml" }) }
        let found = VaultFinder.candidates(roots: [r], existing: [], limit: 8)
        #expect(found.count == 8)
        #expect(found.first?.url.lastPathComponent == r.lastPathComponent)
        #expect(found[1].url.lastPathComponent == "f10")
    }

    @Test func existingVaultsAreNotOffered() throws {
        let r = try root()
        try put(r, ["docs/flow.puml"])
        let docs = r.appendingPathComponent("docs").standardizedFileURL.path
        #expect(!names(VaultFinder.candidates(roots: [r], existing: [docs])).contains("docs"))
    }

    @Test func skipsHiddenAndNodeModules() throws {
        let r = try root()
        try put(r, ["node_modules/x.puml", ".cache/y.puml"])
        #expect(VaultFinder.candidates(roots: [r], existing: []).isEmpty)
    }

    /// A huge root must never hang step 2: past its deadline it contributes nothing.
    @Test func rootPastDeadlineIsSkipped() throws {
        let r = try root()
        try put(r, ["docs/flow.puml"])
        #expect(VaultFinder.candidates(roots: [r], existing: [], deadline: 0).isEmpty)
    }

    @Test func labelWording() {
        let url = URL(fileURLWithPath: "/x")
        #expect(VaultCandidate(url: url, diagrams: 100, notes: 28).label == "128 diagrams & notes")
        #expect(VaultCandidate(url: url, diagrams: 0, notes: 42).label == "42 notes")
        #expect(VaultCandidate(url: url, diagrams: 17, notes: 0).label == "17 diagrams")
        #expect(VaultCandidate(url: url, diagrams: 1, notes: 0).label == "1 diagram")
    }
}
