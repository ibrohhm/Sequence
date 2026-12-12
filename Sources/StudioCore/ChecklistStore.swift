import Foundation

/// Store failures other than edit errors.
public enum ChecklistStoreError: Error, Equatable {
    /// The file is not valid UTF-8, so it is left untouched.
    case notUTF8
}

/// A checklist file found in a vault.
public struct ChecklistEntry: Equatable, Sendable {
    public var url: URL
    public var relPath: String
    public var checklist: Checklist
    public var modified: Date
    public init(url: URL, relPath: String, checklist: Checklist, modified: Date) {
        self.url = url; self.relPath = relPath; self.checklist = checklist; self.modified = modified
    }
}

/// Finds, edits and creates checklist files.
public enum ChecklistStore {
    /// Every checklist under `root`, newest first; a file counts when its first 4096 bytes carry `checklist: true`.
    public static func index(root: URL) -> [ChecklistEntry] {
        guard let nodes = try? LibraryScanner.scan(root, showClaudeFiles: true) else { return [] }
        let own = (try? LibraryScanner.scan(SequenceFolder.checklists(in: root), showClaudeFiles: true)) ?? []
        let prefix = root.resolvingSymlinksInPath().path + "/"
        var entries: [ChecklistEntry] = []
        for url in files(nodes + own) where url.pathExtension.lowercased() == "md" {
            guard Checklist.isChecklist(head(url)), let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { continue }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let resolved = url.resolvingSymlinksInPath().path
            let relPath = resolved.hasPrefix(prefix) ? String(resolved.dropFirst(prefix.count)) : url.lastPathComponent
            let checklist = Checklist.parse(text, fileStem: url.deletingPathExtension().lastPathComponent)
            entries.append(ChecklistEntry(url: url, relPath: relPath, checklist: checklist, modified: modified))
        }
        return entries.sorted { $0.modified > $1.modified }
    }

    /// Re-reads the file, applies the edit and writes it atomically when the text changed; throws with the file untouched, including `ChecklistStoreError.notUTF8` for a non-UTF-8 file.
    public static func apply(_ op: ChecklistOp, at url: URL) throws -> Checklist {
        try edit(at: url) { try Checklist.apply(op, to: $0) }
    }

    /// Like `apply`, for any text change, e.g. a multi-line paste written in one go.
    public static func edit(at url: URL, _ change: (String) throws -> String) throws -> Checklist {
        guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else { throw ChecklistStoreError.notUTF8 }
        let updated = try change(text)
        if updated != text { try updated.write(to: url, atomically: true, encoding: .utf8) }
        return Checklist.parse(updated, fileStem: url.deletingPathExtension().lastPathComponent)
    }

    /// Writes an empty checklist to `.sequence/checklists/<slug>.md`, adding `-2`, `-3` on a name clash.
    public static func create(title: String, root: URL) throws -> URL {
        let folder = SequenceFolder.checklists(in: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let slug = Checklist.slug(title)
        var url = folder.appendingPathComponent(slug + ".md")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(slug)-\(n).md")
            n += 1
        }
        try Checklist.create(title: title, sections: []).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func files(_ nodes: [FileNode]) -> [URL] {
        nodes.flatMap { $0.isDirectory ? files($0.children ?? []) : [$0.id] }
    }

    private static func head(_ url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        return String(decoding: (try? handle.read(upToCount: 4096)) ?? Data(), as: UTF8.self)
    }
}
