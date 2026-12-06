import Foundation
import SQLite3

/// The v6 `tags` and `tasks` tables an older build left in the Slack tasks database, with its two seeded tags.
enum LegacySlackSchema {
    static let sql = """
    CREATE TABLE tags (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      kind TEXT NOT NULL CHECK (kind IN ('board','list')),
      slack_list TEXT NOT NULL DEFAULT 'none' CHECK (slack_list IN ('none','todo','saved')),
      reactions TEXT NOT NULL DEFAULT '[]',
      columns TEXT NOT NULL DEFAULT '[]',
      position INTEGER NOT NULL,
      builtin INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE tasks (
      tag TEXT NOT NULL,
      channel_id TEXT NOT NULL,
      thread_ts TEXT NOT NULL,
      permalink TEXT NOT NULL,
      channel_name TEXT,
      snippet TEXT,
      replies INTEGER,
      replies_at_tag INTEGER,
      last_reply TEXT,
      tagged TEXT NOT NULL,
      synced TEXT,
      summary TEXT,
      next_action TEXT,
      summary_replies INTEGER,
      status TEXT NOT NULL DEFAULT '',
      archived INTEGER NOT NULL DEFAULT 0,
      number INTEGER,
      reactions TEXT,
      PRIMARY KEY (tag, channel_id, thread_ts)
    );
    CREATE UNIQUE INDEX tasks_number ON tasks(number);
    INSERT INTO tags (id, name, kind, slack_list, reactions, columns, position, builtin) VALUES
    ('todo', 'To-do', 'board', 'todo', '["loading","loading1"]', '["Todo","In progress","Blocked","Done"]', 0, 1),
    ('saved', 'Saved', 'list', 'saved', '[]', '[]', 1, 1);
    PRAGMA user_version = 6;
    """

    /// Creates the database at `path` with the legacy tables.
    static func create(at path: String) {
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        defer { sqlite3_close(db) }
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        precondition(result == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    }
}
