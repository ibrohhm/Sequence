import Foundation
import StudioCore

extension AppModel {
    /// Opens the task's note in this vault, creating it under slack-notes/ when it has none.
    func openSlackNote(for task: SlackTask, board: SlackTasksModel) {
        guard let root = rootFolder else { notice = "Open a vault to keep notes."; return }
        let key = SlackNote.key(for: task)
        guard slackNotesOpening.insert(key).inserted else { return }
        Task {
            defer { slackNotesOpening.remove(key) }
            let index = await Task.detached { SlackNote.index(root: root) }.value
            board.setNoteIndex(index, root: root)
            if let url = index[key] {
                if session?.url == url {
                    showTasks = false
                    showFlows = false
                    showChecklists = false
                    showHome = false
                } else {
                    select(url)
                }
                return
            }
            perform {
                let folder = root.appendingPathComponent(SlackNote.folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = LibraryOperations.uniqueName(SlackNote.fileName(title: SlackNote.title(for: task), number: task.number), in: folder)
                let url = folder.appendingPathComponent(name)
                try SlackNote.contents(for: task).write(to: url, atomically: true, encoding: .utf8)
                rescan()
                openInSplit = url
                select(url)
                var updated = index
                updated[key] = url
                board.setNoteIndex(updated, root: root)
            }
        }
    }
}

/// What the "From Slack" bar shows for one open note.
struct SlackNoteInfo: Equatable {
    let url: URL
    let permalink: String
    let channel: String?
    let number: Int?
    let newReplies: Int?
}

extension AppModel {
    /// Reads the note's Slack link and its task, then marks the task's replies as seen.
    func loadSlackNoteInfo(url: URL, text: String) -> SlackNoteInfo? {
        let front = SlackNote.frontMatter(text)
        guard let key = SlackNote.key(forNote: text), let permalink = front["slack"] else { return nil }
        let store = try? SlackTaskStore()
        let tagIDs = (try? store?.tags().map(\.id)) ?? []
        let task = ((try? store?.tasks(tags: tagIDs, includeArchived: true)) ?? [])
            .filter { SlackNote.key(for: $0) == key }
            .max { ($0.number ?? -1) < ($1.number ?? -1) }
        guard let task else { return SlackNoteInfo(url: url, permalink: permalink, channel: nil, number: nil, newReplies: nil) }
        var seen = defaults.dictionary(forKey: "slackNoteSeenReplies") as? [String: Int] ?? [:]
        let baseline = SlackNote.baseline(seen: seen[key], frontMatterReplies: front["replies"])
        let new = SlackNote.newReplies(baseline: baseline, taskReplies: task.replies)
        if let replies = task.replies {
            seen[key] = replies
            defaults.set(seen, forKey: "slackNoteSeenReplies")
        }
        return SlackNoteInfo(url: url, permalink: task.permalink, channel: task.channelName.map { "#\($0)" } ?? task.channelID, number: task.number, newReplies: new)
    }
}
