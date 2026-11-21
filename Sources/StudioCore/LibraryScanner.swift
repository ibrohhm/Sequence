import Foundation

public struct FileNode: Identifiable, Hashable {
    public let id: URL
    public let name: String
    public let isDirectory: Bool
    public var children: [FileNode]?

    public init(id: URL, name: String, isDirectory: Bool, children: [FileNode]? = nil) {
        self.id = id
        self.name = name
        self.isDirectory = isDirectory
        self.children = children
    }
}

public enum LibraryScanner {
    public static let diagramExtensions: Set<String> = ["puml", "plantuml", "pu", "wsd"]
    public static let markdownExtensions: Set<String> = ["md"]
    public static let extensions = diagramExtensions.union(markdownExtensions)

    /// Number of files in `nodes` and all their folders.
    public static func fileCount(_ nodes: [FileNode]) -> Int {
        nodes.reduce(0) { $0 + ($1.isDirectory ? fileCount($1.children ?? []) : 1) }
    }

    /// Returns the diagram and markdown files under `root`, with folders first and each group sorted A–Z ignoring case. A folder shows when it holds supported files or is empty; folders holding only other files are left out. `CLAUDE.md` files are left out unless `showClaudeFiles`.
    public static func scan(_ root: URL, showClaudeFiles: Bool = false) throws -> [FileNode] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        var folders: [FileNode] = []
        var files: [FileNode] = []
        for url in entries {
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isDirectory == true {
                if values.isSymbolicLink == true { continue }
                let children = try scan(url, showClaudeFiles: showClaudeFiles)
                let isEmpty = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).isEmpty
                if !children.isEmpty || isEmpty { folders.append(FileNode(id: url, name: url.lastPathComponent, isDirectory: true, children: children)) }
            } else if extensions.contains(url.pathExtension.lowercased()), showClaudeFiles || url.lastPathComponent.lowercased() != "claude.md" {
                files.append(FileNode(id: url, name: url.lastPathComponent, isDirectory: false))
            }
        }
        let byName: (FileNode, FileNode) -> Bool = { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return folders.sorted(by: byName) + files.sorted(by: byName)
    }
}
