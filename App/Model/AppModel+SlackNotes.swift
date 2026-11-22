import Foundation
import StudioCore

extension AppModel {
    /// Opens the task's note in this vault, creating it under slack-notes/ when it has none.
    func openSlackNote(for task: SlackTask, board: SlackTasksModel) {
        guard let root = rootFolder else { notice = "Open a vault to keep notes."; return }
        Task {
            let index = await Task.detached { SlackNote.index(root: root) }.value
            board.setNoteIndex(index, root: root)
            if let url = index[SlackNote.key(for: task)] {
                select(url)
                return
            }
            perform {
                let folder = root.appendingPathComponent(SlackNote.folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = LibraryOperations.uniqueName(SlackNote.fileName(title: SlackNote.title(for: task), number: task.number), in: folder)
                let url = folder.appendingPathComponent(name)
                try SlackNote.contents(for: task).write(to: url, atomically: true, encoding: .utf8)
                rescan()
                select(url)
                if session?.url == url { mode = .editPreview }
                var updated = index
                updated[SlackNote.key(for: task)] = url
                board.setNoteIndex(updated, root: root)
            }
        }
    }
}
