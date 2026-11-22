import Foundation

/// A folder that looks like a vault, with its supported file counts.
public struct VaultCandidate: Equatable, Sendable {
    public let url: URL
    public let diagrams: Int
    public let notes: Int

    public init(url: URL, diagrams: Int, notes: Int) {
        self.url = url
        self.diagrams = diagrams
        self.notes = notes
    }

    public var total: Int { diagrams + notes }

    public var label: String {
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if diagrams > 0 && notes > 0 { return "\(total) diagrams & notes" }
        return diagrams > 0 ? count(diagrams, "diagram") : count(notes, "note")
    }
}

/// Finds likely vault folders in a few known places, never the whole disk.
public enum VaultFinder {
    public static let defaultRoots = ["Documents", "Desktop", "personal", "amartha-dock", "Developer", "Projects", "code"]

    /// Each root and its direct children holding at least one diagram or five notes, biggest first.
    /// A root whose scan runs past `deadline` seconds contributes nothing more.
    public static func candidates(roots: [URL], existing: Set<String>, deadline: TimeInterval = 3, limit: Int = 8) -> [VaultCandidate] {
        var found: [VaultCandidate] = []
        for root in roots where FileManager.default.fileExists(atPath: root.path) {
            let stop = Date().addingTimeInterval(deadline)
            let children = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let folders = [root] + children.filter { $0.lastPathComponent != "node_modules" && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            for folder in folders {
                guard let counts = count(folder, until: stop) else { break }
                let candidate = VaultCandidate(url: folder, diagrams: counts.diagrams, notes: counts.notes)
                if (candidate.diagrams >= 1 || candidate.notes >= 5), !existing.contains(folder.standardizedFileURL.path) { found.append(candidate) }
            }
        }
        return Array(found.sorted { $0.total != $1.total ? $0.total > $1.total : $0.url.path < $1.url.path }.prefix(limit))
    }

    /// Supported files under `folder`, skipping hidden items and node_modules; nil once `stop` passes.
    private static func count(_ folder: URL, until stop: Date) -> (diagrams: Int, notes: Int)? {
        guard Date() < stop, let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        var diagrams = 0, notes = 0
        for case let url as URL in walker {
            if Date() >= stop { return nil }
            if url.lastPathComponent == "node_modules" { walker.skipDescendants(); continue }
            let ext = url.pathExtension.lowercased()
            if LibraryScanner.diagramExtensions.contains(ext) { diagrams += 1 } else if LibraryScanner.markdownExtensions.contains(ext) { notes += 1 }
        }
        return (diagrams, notes)
    }
}
