import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, readFile, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { CHECKLIST_EDITS_DDL, STANDARD_COLUMNS, dbPath, openDb } from "../src/slackdb.ts";

async function tmpFile(): Promise<string> {
  return join(await mkdtemp(join(tmpdir(), "slackdb-")), "nested", "deeper", "slack-tasks.db");
}

test("openDb creates the missing parent folder and the file", async () => {
  const file = await tmpFile();
  openDb(file).close();
  assert.ok((await stat(file)).isFile());
});

test("openDb sets WAL mode", async () => {
  const db = openDb(await tmpFile());
  assert.equal((db.prepare("PRAGMA journal_mode").get() as { journal_mode: string }).journal_mode, "wal");
  db.close();
});

test("openDb creates only checklist_edits", async () => {
  const db = openDb(await tmpFile());
  const names = (db.prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'").all() as { name: string }[]).map((r) => r.name);
  assert.deepEqual(names, ["checklist_edits"]);
  db.close();
});

test("dbPath honours SEQUENCE_SLACK_DB and has a default", () => {
  const saved = process.env.SEQUENCE_SLACK_DB;
  try {
    process.env.SEQUENCE_SLACK_DB = "/tmp/custom.db";
    assert.equal(dbPath(), "/tmp/custom.db");
    delete process.env.SEQUENCE_SLACK_DB;
    assert.ok(dbPath().endsWith("Application Support/Sequence/slack-tasks.db"));
  } finally {
    if (saved === undefined) delete process.env.SEQUENCE_SLACK_DB; else process.env.SEQUENCE_SLACK_DB = saved;
  }
});

test("the Swift column constant equals STANDARD_COLUMNS", async () => {
  const swift = await readFile(join(import.meta.dirname, "..", "..", "Sources", "StudioCore", "SlackColumns.swift"), "utf8");
  const match = /static let all(?::\s*\[String\])?\s*=\s*\[([^\]]*)\]/.exec(swift);
  assert.ok(match, "SlackColumns.swift must define static let all");
  const names = [...match[1].matchAll(/"([^"]*)"/g)].map((m) => m[1]);
  assert.deepEqual(names, STANDARD_COLUMNS);
});

test("the checklist_edits DDL matches the Swift text", async () => {
  const swift = await readFile(join(import.meta.dirname, "..", "..", "Sources", "StudioCore", "SlackTaskStore.swift"), "utf8");
  const match = /static let checklistEditsDDL = """\n([\s\S]*?)"""/.exec(swift);
  assert.ok(match, "SlackTaskStore.swift must define static let checklistEditsDDL");
  assert.equal(match[1].replace(/\s+/g, " ").trim(), CHECKLIST_EDITS_DDL.replace(/\s+/g, " ").trim());
});

test("openDb creates checklist_edits when it is missing", async () => {
  const file = await tmpFile();
  openDb(file).close();
  const db = openDb(file);
  const names = (db.prepare("PRAGMA table_info(checklist_edits)").all() as { name: string }[]).map((c) => c.name);
  assert.deepEqual(names, ["id", "vault", "path", "section", "item", "old_text", "action", "author", "time"]);
  db.close();
});
