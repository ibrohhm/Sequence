import Foundation

/// The vault's hidden `.sequence` folder, which holds the app's own files.
public enum SequenceFolder {
    public static let name = ".sequence"

    /// Where the vault's tag files live.
    public static func tasks(in root: URL) -> URL { root.appendingPathComponent(name).appendingPathComponent("tasks", isDirectory: true) }

    /// Where new checklists go.
    public static func checklists(in root: URL) -> URL { root.appendingPathComponent(name).appendingPathComponent("checklists", isDirectory: true) }

    /// Moves Sequence's files from the old root `tasks/` and `checklists/` folders into `.sequence`; returns the paths left behind because the target exists.
    public static func migrate(root: URL) throws -> [String] {
        try move(from: root.appendingPathComponent("tasks"), to: tasks(in: root), where: isTagFile)
            + move(from: root.appendingPathComponent("checklists"), to: checklists(in: root), where: Checklist.isChecklist)
    }

    // A user's own note may have `tag:`; the app always writes all three keys.
    private static func isTagFile(_ text: String) -> Bool {
        let meta = SlackNote.frontMatter(text.replacingOccurrences(of: "\r\n", with: "\n"))
        return !(meta["tag"] ?? "").isEmpty && meta["kind"] != nil && meta["slack_list"] != nil
    }

    private static func move(from old: URL, to new: URL, where matches: (String) -> Bool) throws -> [String] {
        let fm = FileManager.default
        guard (try? fm.attributesOfItem(atPath: old.path)[.type] as? FileAttributeType) == .typeDirectory else { return [] }
        var left: [String] = [], moved = false
        for file in try fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil, options: .skipsHiddenFiles).sorted(by: { $0.path < $1.path }) {
            guard file.pathExtension == "md", let text = try? String(contentsOf: file, encoding: .utf8), matches(text) else { continue }
            let target = new.appendingPathComponent(file.lastPathComponent)
            if fm.fileExists(atPath: target.path) { left.append("\(old.lastPathComponent)/\(file.lastPathComponent)"); continue }
            try fm.createDirectory(at: new, withIntermediateDirectories: true)
            try fm.moveItem(at: file, to: target)
            moved = true
        }
        if moved, try fm.contentsOfDirectory(atPath: old.path).allSatisfy({ $0 == ".DS_Store" }) { try fm.removeItem(at: old) }
        return left
    }
}
