import Testing
import Foundation
@testable import StudioCore

private func tempRoot() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lib \(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func touch(_ root: URL, _ path: String) throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "x".write(to: url, atomically: true, encoding: .utf8)
}

@Suite struct LibraryScannerTests {
    @Test func scanIncludesOnlyDiagramAndMarkdownExtensions() throws {
        let root = try tempRoot()
        try touch(root, "a.puml"); try touch(root, "b.wsd"); try touch(root, "c.txt"); try touch(root, "d.md"); try touch(root, "e.mdx")
        #expect(try LibraryScanner.scan(root).map(\.name) == ["a.puml", "b.wsd", "d.md"])
    }

    @Test func scanHidesClaudeFilesUnlessAsked() throws {
        let root = try tempRoot()
        try touch(root, "CLAUDE.md"); try touch(root, "notes.md"); try touch(root, "agents/claude.md")
        #expect(try LibraryScanner.scan(root).map(\.name) == ["notes.md"])
        #expect(try LibraryScanner.scan(root, showClaudeFiles: true).map(\.name) == ["agents", "CLAUDE.md", "notes.md"])
    }

    @Test func fileCountCountsFilesInEveryFolderButNotFolders() throws {
        let root = try tempRoot()
        try touch(root, "a.puml"); try touch(root, "x/b.md"); try touch(root, "x/y/c.wsd"); try touch(root, "x/skip.txt")
        #expect(LibraryScanner.fileCount(try LibraryScanner.scan(root)) == 3)
    }

    @Test func scanOmitsFoldersWithNoSupportedFiles() throws {
        let root = try tempRoot()
        try touch(root, "docs/readme.txt"); try touch(root, "flows/pay.puml")
        #expect(try LibraryScanner.scan(root).map(\.name) == ["flows"])
    }

    @Test func scanKeepsNestedFoldersThatContainDiagrams() throws {
        let root = try tempRoot()
        try touch(root, "a/b/c/deep.pu")
        let tree = try LibraryScanner.scan(root)
        let deep = tree[0].children?[0].children?[0].children?[0]
        #expect(deep?.name == "deep.pu")
        #expect(deep?.isDirectory == false)
    }

    @Test func scanOrdersFoldersFirstThenCaseInsensitive() throws {
        let root = try tempRoot()
        try touch(root, "b.puml"); try touch(root, "A.puml"); try touch(root, "zeta/x.puml"); try touch(root, "Alpha/x.puml")
        #expect(try LibraryScanner.scan(root).map(\.name) == ["Alpha", "zeta", "A.puml", "b.puml"])
    }

    @Test func scanHandlesPathWithSpacesAndSkipsHiddenFolders() throws {
        let root = try tempRoot()
        try touch(root, "my flows/pay ment.puml"); try touch(root, ".git/hidden.puml")
        let tree = try LibraryScanner.scan(root)
        #expect(tree.map(\.name) == ["my flows"])
        #expect(tree[0].children?.map(\.name) == ["pay ment.puml"])
    }

    @Test func scanOfEmptyFolderIsEmpty() throws {
        #expect(try LibraryScanner.scan(try tempRoot()).isEmpty)
    }

    @Test func scanKeepsAnEmptyFolderSoANewFolderDoesNotVanish() throws {
        let root = try tempRoot()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("qris/new"), withIntermediateDirectories: true)
        try touch(root, "qris/a.puml")
        let tree = try LibraryScanner.scan(root)
        #expect(tree[0].children?.map(\.name) == ["new", "a.puml"])
        #expect(tree[0].children?[0].isDirectory == true)
    }

    @Test func scanStillOmitsFoldersHoldingOnlyUnsupportedItems() throws {
        let root = try tempRoot()
        try touch(root, "assets/logo.png"); try touch(root, "deps/pkg/index.js")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("empty"), withIntermediateDirectories: true)
        #expect(try LibraryScanner.scan(root).map(\.name) == ["empty"])
    }
}
