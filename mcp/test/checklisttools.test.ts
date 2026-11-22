import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createChecklist, editChecklist, getChecklist, listChecklists, slugify } from "../src/checklisttools.ts";
import { openDb } from "../src/slackdb.ts";
import { VaultError } from "../src/errors.ts";
import { makeVault } from "./helpers.ts";

const git = (cwd: string, ...args: string[]) => execFileSync("git", args, { cwd, encoding: "utf8" }).trim();
const LIST = "---\nchecklist: true\n---\n# Launch\n\n## Prep\n- [ ] write docs\n- [x] book room\n\n## Ship\n- [ ] deploy\n";

async function setup(files: Record<string, string> = { "checklists/launch.md": LIST }) {
  process.env.SEQUENCE_SLACK_DB = join(await mkdtemp(join(tmpdir(), "cl-db-")), "t.db");
  const v = await makeVault(files, { git: true });
  const rows = () => {
    const db = openDb();
    try {
      return db.prepare("SELECT vault, path, section, item, old_text, action, author, time FROM checklist_edits ORDER BY id").all() as Record<string, string | null>[];
    } finally {
      db.close();
    }
  };
  return { v, rows, read: (rel: string) => readFile(join(v.path, rel), "utf8") };
}

test("set_checked writes file, logs row, commits", async () => {
  const { v, rows, read } = await setup();
  const r = await editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "write docs", checked: true });
  assert.equal(r.committed, true);
  assert.match(await read("checklists/launch.md"), /- \[x\] write docs/);
  assert.equal(git(v.path, "log", "-1", "--format=%s"), "mcp: set_checked checklists/launch.md");
  const [row] = rows();
  assert.deepEqual({ ...row, time: typeof row.time }, { vault: v.id, path: "checklists/launch.md", section: "Prep", item: "write docs", old_text: null, action: "checked", author: "claude", time: "string" });
  assert.ok(!Number.isNaN(Date.parse(row.time!)));
});

test("set_checked to the state it already has logs and commits nothing", async () => {
  const { v, rows } = await setup();
  const head = git(v.path, "rev-parse", "HEAD");
  const r = await editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "book room", checked: true });
  assert.equal(r.committed, false);
  assert.equal(rows().length, 0);
  assert.equal(git(v.path, "rev-parse", "HEAD"), head);
});

test("missing item errors without log or write", async () => {
  const { v, rows, read } = await setup();
  const head = git(v.path, "rev-parse", "HEAD");
  await assert.rejects(editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "nope", checked: true }), VaultError);
  assert.equal(rows().length, 0);
  assert.equal(await read("checklists/launch.md"), LIST);
  assert.equal(git(v.path, "rev-parse", "HEAD"), head);
});

test("a file that is not a checklist is refused", async () => {
  const { v, rows } = await setup({ "a/note.md": "# hi\n- [ ] x\n" });
  await assert.rejects(editChecklist([v], "add_item", { path: "a/note.md", text: "y" }), /a\/note\.md is not a checklist/);
  await assert.rejects(getChecklist([v], "a/note.md"), /is not a checklist/);
  await assert.rejects(editChecklist([v], "add_item", { path: "../x.md", text: "y" }));
  assert.equal(rows().length, 0);
});

test("rename_item logs old_text, rename_section uses the new title", async () => {
  const { v, rows } = await setup();
  await editChecklist([v], "rename_item", { path: "checklists/launch.md", section: "Prep", item: "write docs", to: "write the docs" });
  await editChecklist([v], "rename_section", { path: "checklists/launch.md", section: "Ship", to: "Release" });
  const [a, b] = rows();
  assert.deepEqual([a.action, a.section, a.item, a.old_text], ["renamed", "Prep", "write the docs", "write docs"]);
  assert.deepEqual([b.action, b.section, b.item, b.old_text], ["renamed", "Release", null, "Ship"]);
});

test("section and checklist ops log with null item", async () => {
  const { v, rows, read } = await setup();
  const p = "checklists/launch.md";
  await editChecklist([v], "add_section", { path: p, title: "Later" });
  await editChecklist([v], "move_section", { path: p, section: "Later", direction: "up" });
  await editChecklist([v], "delete_section", { path: p, section: "Later" });
  await editChecklist([v], "rename_checklist", { path: p, title: "Launch 2" });
  assert.deepEqual(rows().map((r) => [r.action, r.section, r.item, r.old_text]), [
    ["added", "Later", null, null],
    ["moved", "Later", null, null],
    ["deleted", "Later", null, null],
    ["renamed", null, null, "Launch"],
  ]);
  assert.match(await read(p), /# Launch 2/);
});

test("add_item, move_item and delete_item log the item", async () => {
  const { v, rows } = await setup();
  const p = "checklists/launch.md";
  await editChecklist([v], "add_item", { path: p, section: "Prep", text: "  hire\nme ", after: "write docs" });
  await editChecklist([v], "move_item", { path: p, section: "Prep", item: "hire me", direction: "up" });
  await editChecklist([v], "delete_item", { path: p, section: "Prep", item: "hire me" });
  assert.deepEqual(rows().map((r) => [r.action, r.section, r.item]), [["added", "Prep", "hire me"], ["moved", "Prep", "hire me"], ["deleted", "Prep", "hire me"]]);
});

test("a move that changes nothing logs nothing", async () => {
  const { v, rows } = await setup();
  await editChecklist([v], "move_item", { path: "checklists/launch.md", section: "Prep", item: "write docs", direction: "up" });
  assert.equal(rows().length, 0);
});

test("create_checklist puts file under checklists/, dedupes and logs", async () => {
  const { v, rows, read } = await setup({ "a/x.md": "x" });
  const r = await createChecklist([v], "BRI VA refund window!", ["Prep"]);
  assert.equal(r.path, "checklists/bri-va-refund-window.md");
  assert.match(await read(r.path), /^---\nchecklist: true\n---\n# BRI VA refund window!\n\n## Prep\n/);
  const r2 = await createChecklist([v], "BRI VA refund window!");
  assert.equal(r2.path, "checklists/bri-va-refund-window-2.md");
  assert.equal((await createChecklist([v], "BRI VA refund window!")).path, "checklists/bri-va-refund-window-3.md");
  assert.equal(git(v.path, "log", "-1", "--format=%s"), "mcp: create checklists/bri-va-refund-window-3.md");
  assert.deepEqual([rows()[0].action, rows()[0].section, rows()[0].item, rows()[0].path], ["added", null, null, "checklists/bri-va-refund-window.md"]);
});

test("slugify matches SlackNote.slug", () => {
  assert.equal(slugify("BRI VA refund window!", "checklist"), "bri-va-refund-window");
  assert.equal(slugify("🔥!!", "checklist"), "checklist");
  assert.equal(slugify("a".repeat(60), "checklist"), "a".repeat(50));
  assert.equal(slugify(`${"a".repeat(30)} ${"b".repeat(30)}`, "checklist"), "a".repeat(30));
});

test("list_checklists ignores non-checklist md, hidden dirs, newest first", async () => {
  const { v } = await setup({ "n/note.md": "# hi\n", ".hid/c.md": LIST, "checklists/launch.md": LIST, "p/other.md": "---\nchecklist: true\n---\n# Other\n- [x] a\n- [ ] b\n" });
  const old = new Date(Date.now() - 100000);
  await import("node:fs/promises").then((f) => f.utimes(join(v.path, "checklists/launch.md"), old, old));
  assert.deepEqual(await listChecklists([v]), [
    { path: "p/other.md", title: "Other", done: 1, total: 2 },
    { path: "checklists/launch.md", title: "Launch", done: 1, total: 3 },
  ]);
});

test("get_checklist parses the file", async () => {
  const { v } = await setup();
  const c = await getChecklist([v], "checklists/launch.md");
  assert.equal(c.title, "Launch");
  assert.equal(c.sections[0].items[1].checked, true);
});

test("a user save during the edit survives alongside the op", async () => {
  const { v, read } = await setup();
  const { hooks } = await import("../src/checklisttools.ts");
  hooks.afterRead = async () => {
    hooks.afterRead = undefined;
    await writeFile(join(v.path, "checklists/launch.md"), LIST.replace("- [ ] deploy", "- [x] deploy"));
  };
  await editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "write docs", checked: true });
  const text = await read("checklists/launch.md");
  assert.match(text, /- \[x\] write docs/);
  assert.match(text, /- \[x\] deploy/);
});

test("a file that keeps changing is refused without log or write", async () => {
  const { v, rows } = await setup();
  const { hooks } = await import("../src/checklisttools.ts");
  let n = 0;
  hooks.afterRead = async () => {
    await writeFile(join(v.path, "checklists/launch.md"), LIST + `- [ ] x${n++}\n`);
  };
  try {
    await assert.rejects(editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "write docs", checked: true }), /changed while editing/);
  } finally {
    hooks.afterRead = undefined;
  }
  assert.equal(rows().length, 0);
});

test("non-UTF-8 file is refused untouched and unlogged; list skips it", async () => {
  const { v, rows } = await setup();
  const bad = Buffer.concat([Buffer.from("---\nchecklist: true\n---\n# Bad\n\n- [ ] caf"), Buffer.from([0xe9]), Buffer.from("\n")]);
  await writeFile(join(v.path, "checklists/bad.md"), bad);
  await assert.rejects(editChecklist([v], "add_item", { path: "checklists/bad.md", text: "y" }), /checklists\/bad\.md is not UTF-8 text/);
  assert.deepEqual(await readFile(join(v.path, "checklists/bad.md")), bad);
  assert.equal(rows().length, 0);
  assert.deepEqual((await listChecklists([v])).map((c) => c.path), ["checklists/launch.md"]);
});

test("rows log trimmed section names", async () => {
  const { v, rows } = await setup();
  await editChecklist([v], "add_item", { path: "checklists/launch.md", section: " Prep ", text: "pack " });
  assert.equal(rows()[0].section, "Prep");
});
