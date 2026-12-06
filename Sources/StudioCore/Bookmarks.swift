import Foundation

/// Files the user pinned in a vault, in the order they were bookmarked, by path.
public struct Bookmarks: Equatable {
    public private(set) var paths: [String]

    public init(paths: [String] = []) { self.paths = paths }

    public func contains(_ path: String) -> Bool { paths.contains(path) }

    public mutating func toggle(_ path: String) {
        if contains(path) { paths.removeAll { $0 == path } } else { paths.append(path) }
    }

    /// Rewrites bookmarks for a renamed or moved file or folder.
    public mutating func remap(from old: String, to new: String) {
        let oldURL = URL(fileURLWithPath: old), newURL = URL(fileURLWithPath: new)
        paths = paths.map { LibraryOperations.relocated(URL(fileURLWithPath: $0), from: oldURL, to: newURL)?.path ?? $0 }
    }

    /// Drops the bookmark for `path` and for every file under it.
    public mutating func remove(under path: String) {
        paths.removeAll { $0 == path || $0.hasPrefix(path + "/") }
    }

    /// Bookmarked paths that still exist in the vault.
    public func shown(among existing: Set<String>) -> [String] {
        paths.filter { existing.contains($0) }
    }
}
