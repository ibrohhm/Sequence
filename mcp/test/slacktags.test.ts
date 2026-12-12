import { test } from "node:test";
import assert from "node:assert/strict";
import { renderTaskFile, type TagMeta } from "../src/taskfile.ts";
import { listSlackTags } from "../src/slacktags.ts";
import { makeVault } from "./helpers.ts";

const meta = (id: string, over: Partial<TagMeta>): TagMeta => ({
  id, name: id, kind: "board", slack_list: "none", reactions: [], columns: ["Todo", "In progress", "Blocked", "Done"], position: 0, builtin: false, ...over,
});

test("listSlackTags returns the tag files in position order with parsed arrays", async () => {
  const v = await makeVault({
    ".sequence/tasks/saved.md": renderTaskFile(meta("saved", { name: "Saved", kind: "list", slack_list: "saved", columns: [], position: 1, builtin: true }), []),
    ".sequence/tasks/todo.md": renderTaskFile(meta("todo", { name: "Queue", slack_list: "todo", reactions: ["loading", "loading1"], position: 0, builtin: true }), []),
  });
  assert.deepEqual(await listSlackTags(v.path), [
    { id: "todo", name: "Queue", kind: "board", slack_list: "todo", reactions: ["loading", "loading1"], columns: ["Todo", "In progress", "Blocked", "Done"] },
    { id: "saved", name: "Saved", kind: "list", slack_list: "saved", reactions: [], columns: [] },
  ]);
});

test("a custom tag file is listed, ties on position break by id, and files without a tag line are ignored", async () => {
  const v = await makeVault({
    ".sequence/tasks/b.md": renderTaskFile(meta("b", { position: 2, reactions: ["ticket"] }), []),
    ".sequence/tasks/a.md": renderTaskFile(meta("a", { position: 2 }), []),
    ".sequence/tasks/notes.md": "# just notes\n",
    ".sequence/tasks/readme.txt": "ignored",
  });
  const tags = await listSlackTags(v.path);
  assert.deepEqual(tags.map((t) => t.id), ["a", "b"]);
  assert.deepEqual(tags[1].reactions, ["ticket"]);
});

test("a vault without a tasks folder has no tags", async () => {
  assert.deepEqual(await listSlackTags((await makeVault({})).path), []);
});
