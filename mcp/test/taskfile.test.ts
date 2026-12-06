import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { VaultError } from "../src/errors.ts";
import { applyTaskOp, parseTaskFile, renderTaskFile, type TagMeta, type TaskRecord } from "../src/taskfile.ts";

const folder = join(import.meta.dirname, "..", "..", "Tests", "Fixtures", "tasks");
const text = (name: string) => readFileSync(join(folder, name), "utf8");
const lines = (s: string) => s.split("\n");

const tag: TagMeta = {
  id: "ticket-oncall", name: "Ticket Oncall", kind: "board", slack_list: "none", reactions: ["ticket"],
  columns: ["Todo", "In progress", "Blocked", "Done"], position: 2, builtin: false,
};

function task(number: number, thread = "1733500000.000100"): TaskRecord {
  const first = number === 1;
  return {
    number, channel_id: first ? "C01ABC" : "C02DEF", channel_name: first ? "payments" : null, thread_ts: first ? "1733480000.123400" : thread,
    permalink: `https://amartha.slack.com/archives/${first ? "C01ABC/p1733480000123400" : "C02DEF/p1733500000000100"}`,
    status: first ? "In progress" : "Todo", archived: !first, tagged: first ? "2026-12-01" : "2026-12-02", synced: first ? "2026-12-05T08:00:00Z" : null,
    replies: first ? 12 : null, replies_at_tag: first ? 9 : null, summary_replies: first ? 11 : null, last_reply: first ? "2026-12-05T07:55:00Z" : null,
    reactions: first ? ["ticket", "eyes"] : [], snippet: first ? "Refund stuck e-wallet payment\nsecond line of the thread" : "Callback retries",
    summary: first ? "Customer paid twice; refund pending vendor confirmation." : null, next_action: first ? "Ask vendor for the refund reference." : null,
  };
}

test("parses every Swift fixture", () => {
  const stems = readdirSync(folder).filter((f) => f.endsWith(".json")).map((f) => f.slice(0, -5));
  assert.ok(stems.length >= 6);
  for (const stem of stems) {
    const want = JSON.parse(text(`${stem}.json`));
    assert.deepEqual(parseTaskFile(text(`${stem}.md`), stem), want, stem);
  }
});

test("parse needs a tag in the front matter", () => {
  assert.equal(parseTaskFile("# nothing\n", "x"), null);
  assert.equal(parseTaskFile("---\nkind: board\n---\n", "x"), null);
});

test("renderTaskFile equals the shared Swift fixture", () => {
  assert.equal(renderTaskFile(tag, [task(1), task(2)]), text("rendered.md"));
});

test("renderThenParseRoundTrips", () => {
  const tasks = [task(1), task(2)];
  assert.deepEqual(parseTaskFile(renderTaskFile(tag, tasks), "ticket-oncall"), { tag, tasks, unreadable: [] });
});

test("render orders by number and shortens the title by code points", () => {
  const long = { ...task(2), snippet: "word ".repeat(30) };
  const emoji = { ...task(3), snippet: "😀".repeat(70) };
  const out = lines(renderTaskFile(tag, [emoji, long, task(1)])).filter((l) => l.startsWith("## "));
  assert.equal(out[0], "## #1 Refund stuck e-wallet payment");
  assert.ok(out[1].startsWith("## #2 word word"));
  assert.ok([...out[1]].length <= [..."## #2 "].length + 60);
  assert.equal(out[2], `## #3 ${"😀".repeat(59)}…`);
});

test("list tag omits empty status and unknown replies", () => {
  const list: TagMeta = { ...tag, name: "Saved", kind: "list", slack_list: "saved", reactions: [], columns: [], position: 1, builtin: true };
  const t = { ...task(2), status: "" };
  const out = renderTaskFile(list, [t]);
  assert.ok(!out.includes("- status:") && !out.includes("- replies:"));
  assert.deepEqual(parseTaskFile(out, "ticket-oncall")?.tasks, [t]);
});

test("upsertKeepsUserLines", () => {
  const input = text("user-lines.md");
  const t = { ...parseTaskFile(input, "user-lines")!.tasks[0], replies: 9, summary: "New summary.", next_action: "New next.", summary_replies: 9 };
  const output = applyTaskOp({ op: "upsert", task: t }, input);
  const expected = input
    .replace("- replies: 4 (at tag 4)", "- replies: 9 (at tag 4, summary at 9)")
    .replace("Summary: Old summary.", "Summary: New summary.")
    .replace("Next: Old next.", "Next: New next.");
  assert.equal(output, expected);
  assert.deepEqual(parseTaskFile(output, "user-lines")!.tasks, [t]);
});

test("upsert is a no-op when nothing changed", () => {
  const input = text("user-lines.md");
  assert.equal(applyTaskOp({ op: "upsert", task: parseTaskFile(input, "user-lines")!.tasks[0] }, input), input);
});

test("upsert adds missing lines and keeps a renamed title", () => {
  const input = text("list-tag.md").replace("## #7 Read the incident notes", "## #7 My own title");
  const t = { ...parseTaskFile(input, "list-tag")!.tasks[0], number: 12, status: "Todo", synced: "2026-12-06T01:00:00Z", summary: "Notes summary.", next_action: "Read them." };
  const output = applyTaskOp({ op: "upsert", task: t }, input);
  assert.ok(output.includes("## #12 My own title\n"));
  assert.ok(output.includes("- status: Todo\n- archived: false\n"));
  assert.ok(output.includes("- synced: 2026-12-06T01:00:00Z\n- replies:"));
  assert.ok(output.endsWith("> Read the incident notes\n\nSummary: Notes summary.\nNext: Read them.\n"));
  assert.deepEqual(parseTaskFile(output, "list-tag")!.tasks, [t]);
});

test("upsert of a missing task throws not found", () => {
  assert.throws(() => applyTaskOp({ op: "upsert", task: task(2, "9.9") }, text("basic.md")), (e) => e instanceof VaultError && e.message === "Task C02DEF/9.9 not found");
});

test("setStatus changes one line", () => {
  const input = text("basic.md");
  const output = applyTaskOp({ op: "setStatus", channel_id: "C01ABC", thread_ts: "1733480000.123400", status: "Done" }, input);
  assert.equal(output, input.replace("- status: In progress", "- status: Done"));
});

test("setArchived changes one line", () => {
  const input = text("basic.md");
  const output = applyTaskOp({ op: "setArchived", channel_id: "C02DEF", thread_ts: "1733500000.000100", archived: false }, input);
  assert.equal(output, input.replace("- archived: true", "- archived: false"));
});

test("setStatus adds a missing line and throws when the task is absent", () => {
  const input = text("list-tag.md");
  const output = applyTaskOp({ op: "setStatus", channel_id: "C09XYZ", thread_ts: "1733600000.000200", status: "Blocked" }, input);
  assert.equal(output, input.replace("- archived: false", "- status: Blocked\n- archived: false"));
  assert.throws(() => applyTaskOp({ op: "setStatus", channel_id: "C09XYZ", thread_ts: "0.0", status: "Done" }, input), VaultError);
});

test("unreadable block is left alone", () => {
  const input = text("unreadable.md");
  assert.deepEqual(parseTaskFile(input, "unreadable")!.unreadable, [10]);
  const output = applyTaskOp({ op: "setStatus", channel_id: "C02DEF", thread_ts: "1733500000.000100", status: "Done" }, input);
  assert.deepEqual(lines(output).slice(10, 18), lines(input).slice(10, 18));
  assert.equal(output, input.replace("- status: Todo\n- archived: false\n- tagged", "- status: Done\n- archived: false\n- tagged"));
});

test("duplicate block first wins", () => {
  const input = text("duplicate.md");
  const parsed = parseTaskFile(input, "duplicate")!;
  assert.deepEqual(parsed.tasks.map((t) => t.number), [6]);
  assert.deepEqual(parsed.unreadable, [20]);
  const output = applyTaskOp({ op: "setStatus", channel_id: "C01ABC", thread_ts: "1733480000.123400", status: "Blocked" }, input);
  assert.equal(output, input.replace("- status: In progress", "- status: Blocked"));
});

test("keeps CRLF and a missing final newline", () => {
  const input = text("crlf.md");
  const count = (s: string, sep: string) => s.split(sep).length - 1;
  assert.ok(!input.endsWith("\n"));
  const status = applyTaskOp({ op: "setStatus", channel_id: "C01ABC", thread_ts: "1733480000.123400", status: "Done" }, input);
  assert.equal(status, input.replace("- status: In progress", "- status: Done"));
  const t = { ...parseTaskFile(input, "crlf")!.tasks[1], synced: "2026-12-06T01:00:00Z", summary: "Fresh." };
  const upserted = applyTaskOp({ op: "upsert", task: t }, input);
  assert.ok(!upserted.endsWith("\n"));
  assert.equal(count(upserted, "\r\n"), count(upserted, "\n"));
  assert.ok(upserted.endsWith("> Callback retries\r\n\r\nSummary: Fresh."));
  const appended = applyTaskOp({ op: "append", task: task(9, "5.5") }, input);
  assert.ok(!appended.endsWith("\n"));
  assert.equal(count(appended, "\r\n"), count(appended, "\n"));
  assert.equal(parseTaskFile(appended, "crlf")!.tasks.length, 3);
});

test("append adds a block at the end with a blank line", () => {
  const input = text("basic.md");
  const output = applyTaskOp({ op: "append", task: task(3, "7.7") }, input);
  assert.ok(output.startsWith(input + "\n## #3 Callback retries\n"));
  assert.ok(output.endsWith("> Callback retries\n"));
  assert.deepEqual(parseTaskFile(output, "basic")!.tasks.map((t) => t.number), [1, 2, 3]);
});

test("setTag rewrites only the front matter", () => {
  const input = text("basic.md");
  const t = { ...parseTaskFile(input, "basic")!.tag, name: "Renamed", reactions: ["ticket", "bug"], position: 5 };
  const output = applyTaskOp({ op: "setTag", tag: t }, input);
  assert.deepEqual(lines(output).slice(8), lines(input).slice(8));
  assert.equal(lines(output)[1], "tag: Renamed");
  assert.deepEqual(parseTaskFile(output, "basic")!.tag, t);
});

test("setTag keeps unknown front matter keys", () => {
  const input = "---\ntag: A\ncustom: keep me\nkind: board\n---\n";
  const t = { ...parseTaskFile(input, "a")!.tag, builtin: true };
  const output = applyTaskOp({ op: "setTag", tag: t }, input);
  assert.ok(output.includes("custom: keep me\n"));
  assert.deepEqual(parseTaskFile(output, "a")!.tag, t);
});

test("setTagInsertsMissingKeysInOrder", () => {
  const input = "---\ntag: A\n---\n\n## #1 X\n";
  const t: TagMeta = { id: "a", name: "A", kind: "list", slack_list: "saved", reactions: ["r"], columns: ["Todo"], position: 3, builtin: true };
  const output = applyTaskOp({ op: "setTag", tag: t }, input);
  assert.equal(output, "---\ntag: A\nkind: list\nslack_list: saved\nreactions: r\ncolumns: Todo\nposition: 3\nbuiltin: true\n---\n\n## #1 X\n");
});

test("setThread changes only the thread line of the block", () => {
  const input = "---\ntag: A\n---\n\n## #1 X\n- channel: C1\n- thread: 1.1\n- status: Todo\n\nmine\n";
  const output = applyTaskOp({ op: "setThread", channel_id: "C1", thread_ts: "1.1", to: "2.2" }, input);
  assert.equal(output, input.replace("thread: 1.1", "thread: 2.2"));
});
