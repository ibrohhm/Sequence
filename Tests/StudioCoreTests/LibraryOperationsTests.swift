import Testing
import Foundation
@testable import StudioCore

private func tempFolder() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ops \(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Suite struct LibraryOperationsTests {
    /// A template must never overwrite an existing file of the same name.
    @Test func uniqueNameAddsNumberWhenTaken() throws {
        let folder = try tempFolder()
        #expect(LibraryOperations.uniqueName("sequence-diagram.puml", in: folder) == "sequence-diagram.puml")
        try "x".write(to: folder.appendingPathComponent("sequence-diagram.puml"), atomically: true, encoding: .utf8)
        #expect(LibraryOperations.uniqueName("sequence-diagram.puml", in: folder) == "sequence-diagram 2.puml")
        try "x".write(to: folder.appendingPathComponent("sequence-diagram 2.puml"), atomically: true, encoding: .utf8)
        #expect(LibraryOperations.uniqueName("sequence-diagram.puml", in: folder) == "sequence-diagram 3.puml")
    }

    @Test func createFileAppendsExtensionAndWritesStarter() throws {
        let folder = try tempFolder()
        let url = try LibraryOperations.createFile(named: "payment flow", in: folder)
        #expect(url.lastPathComponent == "payment flow.puml")
        #expect(try String(contentsOf: url, encoding: .utf8) == "@startuml\n@enduml\n")
    }

    @Test func createFileKeepsExistingDiagramExtension() throws {
        let url = try LibraryOperations.createFile(named: "x.wsd", in: try tempFolder())
        #expect(url.lastPathComponent == "x.wsd")
    }

    @Test func createFileRejectsExisting() throws {
        let folder = try tempFolder()
        _ = try LibraryOperations.createFile(named: "a", in: folder)
        #expect(throws: LibraryOperationError.alreadyExists) { try LibraryOperations.createFile(named: "a", in: folder) }
    }

    @Test func namesWithSlashOrEmptyAreInvalid() throws {
        let folder = try tempFolder()
        #expect(throws: LibraryOperationError.invalidName) { try LibraryOperations.createFile(named: "a/b", in: folder) }
        #expect(throws: LibraryOperationError.invalidName) { try LibraryOperations.createFolder(named: "  ", in: folder) }
    }

    @Test func createFolderMakesDirectory() throws {
        let url = try LibraryOperations.createFolder(named: "rfc", in: try tempFolder())
        var isDir: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue)
    }

    @Test func renameKeepsDirectory() throws {
        let folder = try tempFolder()
        let old = try LibraryOperations.createFile(named: "old", in: folder)
        let renamed = try LibraryOperations.rename(old, to: "new.puml")
        #expect(renamed.deletingLastPathComponent().path == folder.path)
        #expect(FileManager.default.fileExists(atPath: renamed.path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test func renameOntoExistingFails() throws {
        let folder = try tempFolder()
        let a = try LibraryOperations.createFile(named: "a", in: folder)
        _ = try LibraryOperations.createFile(named: "b", in: folder)
        #expect(throws: LibraryOperationError.alreadyExists) { try LibraryOperations.rename(a, to: "b.puml") }
    }

    @Test func deleteMovesItemOutOfFolder() throws {
        let folder = try tempFolder()
        let url = try LibraryOperations.createFile(named: "gone", in: folder)
        try LibraryOperations.delete(url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@Suite struct MarkdownCreateTests {
    @Test func createMarkdownFileKeepsMdExtensionAndWritesHeading() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("md \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = try LibraryOperations.createFile(named: "rfc.md", in: dir)
        #expect(url.lastPathComponent == "rfc.md")
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("# "))
    }
}

@Suite struct NewItemTargetTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nt \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.resolvingSymlinksInPath()
    }

    @Test func nothingSelectedTargetsTheRoot() throws {
        let root = try tempDir()
        #expect(LibraryOperations.targetFolder(for: nil, root: root) == root)
    }

    @Test func aSelectedFolderTargetsItself() throws {
        let root = try tempDir()
        let folder = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(LibraryOperations.targetFolder(for: folder, root: root) == folder)
    }

    @Test func aSelectedFileTargetsItsFolder() throws {
        let root = try tempDir()
        let folder = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("a.puml")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        #expect(LibraryOperations.targetFolder(for: file, root: root).path == folder.path)
    }

    @Test func aMissingSelectionFallsBackToTheRoot() throws {
        let root = try tempDir()
        #expect(LibraryOperations.targetFolder(for: root.appendingPathComponent("gone.puml"), root: root) == root)
    }
}

@Suite struct LibraryMoveTests {
    @Test func moveFileIntoFolder() throws {
        let root = try tempFolder()
        let file = try LibraryOperations.createFile(named: "a", in: root)
        let folder = try LibraryOperations.createFolder(named: "rfc", in: root)
        let moved = try LibraryOperations.move(file, into: folder)
        #expect(moved.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: moved.path))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func moveFolderKeepsItsContents() throws {
        let root = try tempFolder()
        let src = try LibraryOperations.createFolder(named: "src", in: root)
        let inner = try LibraryOperations.createFile(named: "x", in: src)
        let dest = try LibraryOperations.createFolder(named: "dest", in: root)
        let moved = try LibraryOperations.move(src, into: dest)
        #expect(FileManager.default.fileExists(atPath: moved.appendingPathComponent(inner.lastPathComponent).path))
    }

    @Test func moveIntoSameParentDoesNothing() throws {
        let root = try tempFolder()
        let file = try LibraryOperations.createFile(named: "a", in: root)
        #expect(try LibraryOperations.move(file, into: root) == file)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func moveFolderIntoItselfOrDescendantIsRejected() throws {
        let root = try tempFolder()
        let outer = try LibraryOperations.createFolder(named: "outer", in: root)
        let inner = try LibraryOperations.createFolder(named: "inner", in: outer)
        #expect(throws: LibraryOperationError.invalidMove) { try LibraryOperations.move(outer, into: outer) }
        #expect(throws: LibraryOperationError.invalidMove) { try LibraryOperations.move(outer, into: inner) }
    }

    @Test func moveRejectsNameClash() throws {
        let root = try tempFolder()
        let file = try LibraryOperations.createFile(named: "a", in: root)
        let folder = try LibraryOperations.createFolder(named: "f", in: root)
        _ = try LibraryOperations.createFile(named: "a", in: folder)
        #expect(throws: LibraryOperationError.alreadyExists) { try LibraryOperations.move(file, into: folder) }
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func relocatedMapsPathsInsideAMovedFolder() {
        let old = URL(fileURLWithPath: "/v/a")
        let new = URL(fileURLWithPath: "/v/b/a")
        #expect(LibraryOperations.relocated(URL(fileURLWithPath: "/v/a"), from: old, to: new) == new)
        #expect(LibraryOperations.relocated(URL(fileURLWithPath: "/v/a/x.puml"), from: old, to: new)?.path == "/v/b/a/x.puml")
        #expect(LibraryOperations.relocated(URL(fileURLWithPath: "/v/ab/x.puml"), from: old, to: new) == nil)
    }
}
