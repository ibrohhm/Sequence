import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { createChecklist, editChecklist, getChecklist, listChecklists, slugify } from "../src/checklisttools.ts";
import { VaultError } from "../src/errors.ts";
import { makeVault } from "./helpers.ts";

const git = (cwd: string, ...args: string[]) => execFileSync("git", args, { cwd, encoding: "utf8" }).trim();
const LIST = "---\nchecklist: true\n---\n# Launch\n\n## Prep\n- [ ] write docs\n- [x] book room\n\n## Ship\n- [ ] deploy\n";

async function setup(files: Record<string, string> = { "checklists/launch.md": LIST }) {
  const v = await makeVault(files, { git: true });
  return { v, head: () => git(v.path, "rev-parse", "HEAD"), read: (rel: string) => readFile(join(v.path, rel), "utf8") };
}

test("set_checked writes file and commits", async () => {
  const { v, read } = await setup();
  const r = await editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "write docs", checked: true });
  assert.equal(r.committed, true);
  assert.match(await read("checklists/launch.md"), /- \[x\] write docs/);
  assert.equal(git(v.path, "log", "-1", "--format=%s"), "mcp: set_checked checklists/launch.md");
});

test("set_checked to the state it already has commits nothing", async () => {
  const { v } = await setup();
  const head = git(v.path, "rev-parse", "HEAD");
  const r = await editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "book room", checked: true });
  assert.equal(r.committed, false);
  assert.equal(r.changed, false);
  assert.equal(git(v.path, "rev-parse", "HEAD"), head);
});

test("missing item errors without write", async () => {
  const { v, read } = await setup();
  const head = git(v.path, "rev-parse", "HEAD");
  await assert.rejects(editChecklist([v], "set_checked", { path: "checklists/launch.md", section: "Prep", item: "nope", checked: true }), VaultError);
  assert.equal(await read("checklists/launch.md"), LIST);
  assert.equal(git(v.path, "rev-parse", "HEAD"), head);
});

test("a file that is not a checklist is refused", async () => {
  const { v, head, read } = await setup({ "a/note.md": "# hi\n- [ ] x\n" });
  const before = head();
  await assert.rejects(editChecklist([v], "add_item", { path: "a/note.md", text: "y" }), /a\/note\.md is not a checklist/);
  await assert.rejects(getChecklist([v], "a/note.md"), /is not a checklist/);
  await assert.rejects(editChecklist([v], "add_item", { path: "../x.md", text: "y" }));
  assert.equal(await read("a/note.md"), "# hi\n- [ ] x\n");
  assert.equal(head(), before);
});

test("rename_item and rename_section rewrite the file", async () => {
  const { v, read } = await setup();
  await editChecklist([v], "rename_item", { path: "checklists/launch.md", section: "Prep", item: "write docs", to: "write the docs" });
  await editChecklist([v], "rename_section", { path: "checklists/launch.md", section: "Ship", to: "Release" });
  assert.equal(await read("checklists/launch.md"), LIST.replace("write docs", "write the docs").replace("## Ship", "## Release"));
});

test("section and checklist ops each commit", async () => {
  const { v, read } = await setup();
  const p = "checklists/launch.md";
  await editChecklist([v], "add_section", { path: p, title: "Later" });
  await editChecklist([v], "move_section", { path: p, section: "Later", direction: "up" });
  await editChecklist([v], "delete_section", { path: p, section: "Later" });
  await editChecklist([v], "rename_checklist", { path: p, title: "Launch 2" });
  assert.deepEqual(git(v.path, "log", "-4", "--format=%s").split("\n"), [
    `mcp: rename_checklist ${p}`, `mcp: delete_section ${p}`, `mcp: move_section ${p}`, `mcp: add_section ${p}`,
  ]);
  const text = await read(p);
  assert.match(text, /^# Launch 2$/m);
  assert.doesNotMatch(text, /Later/);
});

test("add_item, move_item and delete_item edit the item", async () => {
  const { v, read } = await setup();
  const p = "checklists/launch.md";
  await editChecklist([v], "add_item", { path: p, section: "Prep", text: "  hire\nme ", after: "write docs" });
  assert.match(await read(p), /- \[ \] write docs\n- \[ \] hire me\n/);
  await editChecklist([v], "move_item", { path: p, section: "Prep", item: "hire me", direction: "up" });
  assert.match(await read(p), /## Prep\n- \[ \] hire me\n- \[ \] write docs\n/);
  await editChecklist([v], "delete_item", { path: p, section: "Prep", item: "hire me" });
  assert.equal(await read(p), LIST);
});

test("a move that changes nothing commits nothing", async () => {
  const { v, head } = await setup();
  const before = head();
  const r = await editChecklist([v], "move_item", { path: "checklists/launch.md", section: "Prep", item: "write docs", direction: "up" });
  assert.equal(r.changed, false);
  assert.equal(head(), before);
});

test("create_checklist puts file under .sequence/checklists/ and dedupes", async () => {
  const { v, read } = await setup({ "a/x.md": "x" });
  const r = await createChecklist([v], "BRI VA refund window!", ["Prep"]);
  assert.equal(r.path, ".sequence/checklists/bri-va-refund-window.md");
  assert.match(await read(r.path), /^---\nchecklist: true\n---\n# BRI VA refund window!\n\n## Prep\n/);
  const r2 = await createChecklist([v], "BRI VA refund window!");
  assert.equal(r2.path, ".sequence/checklists/bri-va-refund-window-2.md");
  assert.equal((await createChecklist([v], "BRI VA refund window!")).path, ".sequence/checklists/bri-va-refund-window-3.md");
  assert.equal(git(v.path, "log", "-1", "--format=%s"), "mcp: create .sequence/checklists/bri-va-refund-window-3.md");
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

test("a file that keeps changing is refused without commit", async () => {
  const { v, head } = await setup();
  const before = head();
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
  assert.equal(head(), before);
});

test("non-UTF-8 file is refused untouched; list skips it", async () => {
  const { v } = await setup();
  const bad = Buffer.concat([Buffer.from("---\nchecklist: true\n---\n# Bad\n\n- [ ] caf"), Buffer.from([0xe9]), Buffer.from("\n")]);
  await writeFile(join(v.path, "checklists/bad.md"), bad);
  await assert.rejects(editChecklist([v], "add_item", { path: "checklists/bad.md", text: "y" }), /checklists\/bad\.md is not UTF-8 text/);
  assert.deepEqual(await readFile(join(v.path, "checklists/bad.md")), bad);
  assert.deepEqual((await listChecklists([v])).map((c) => c.path), ["checklists/launch.md"]);
});

test("a padded section name finds the section", async () => {
  const { v, read } = await setup();
  await editChecklist([v], "add_item", { path: "checklists/launch.md", section: " Prep ", text: "pack " });
  assert.match(await read("checklists/launch.md"), /- \[x\] book room\n- \[ \] pack\n\n## Ship/);
});

test("checklists in .sequence are listed and editable, its tasks are not reachable", async () => {
  const own = ".sequence/checklists/own.md";
  const { v, read } = await setup({ [own]: LIST, ".sequence/tasks/todo.md": LIST, ".sequence/checklists/.hid.md": LIST });
  assert.deepEqual((await listChecklists([v])).map((c) => c.path), [own]);
  await editChecklist([v], "add_item", { path: own, section: "Prep", text: "pack" });
  assert.match(await read(own), /- \[ \] pack/);
  await assert.rejects(getChecklist([v], ".sequence/tasks/todo.md"), VaultError);
  await assert.rejects(getChecklist([v], ".sequence/checklists/.hid.md"), VaultError);
  await assert.rejects(getChecklist([v], ".sequence/checklists/../tasks/todo.md"), VaultError);
});
