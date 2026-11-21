import Foundation

/// The vault's most recently opened files, newest first, by path.
public struct RecentFiles: Equatable {
    public static let cap = 5
    public private(set) var paths: [String]

    public init(paths: [String] = []) { self.paths = Array(paths.prefix(Self.cap)) }

    public mutating func opened(_ path: String) {
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        if paths.count > Self.cap { paths.removeLast(paths.count - Self.cap) }
    }

    /// Up to `limit` paths that still exist in the vault, without the open file.
    public func shown(excluding current: String?, among existing: Set<String>, limit: Int) -> [String] {
        Array(paths.filter { $0 != current && existing.contains($0) }.prefix(limit))
    }
}
