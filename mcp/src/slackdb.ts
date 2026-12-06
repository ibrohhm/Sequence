import { mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { DatabaseSync } from "node:sqlite";

export const CHECKLIST_EDITS_DDL = `CREATE TABLE IF NOT EXISTS checklist_edits (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  vault TEXT NOT NULL,
  path TEXT NOT NULL,
  section TEXT,
  item TEXT,
  old_text TEXT,
  action TEXT NOT NULL,
  author TEXT NOT NULL,
  time TEXT NOT NULL
)`;

/** The columns every board tag shares; the last one counts as done. */
export const STANDARD_COLUMNS = ["Todo", "In progress", "Blocked", "Done"];

export function dbPath(): string {
  return process.env.SEQUENCE_SLACK_DB ?? join(homedir(), "Library", "Application Support", "Sequence", "slack-tasks.db");
}

export function openDb(file: string = dbPath()): DatabaseSync {
  mkdirSync(dirname(file), { recursive: true });
  const db = new DatabaseSync(file);
  db.exec("PRAGMA busy_timeout = 5000");
  db.exec("PRAGMA journal_mode = WAL");
  db.exec(CHECKLIST_EDITS_DDL);
  return db;
}
