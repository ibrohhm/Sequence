import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdir, readFile, writeFile, readdir } from "node:fs/promises";
import { join } from "node:path";
import { applyTaskOp, parseTaskFile, renderTaskFile, type TagMeta, type TaskFileOp, type TaskRecord } from "../src/taskfile.ts";
import { STANDARD_COLUMNS, getSlackTask, upsertSlackTask, type UpsertInput } from "../src/slacktasks.ts";
import { makeVault } from "./helpers.ts";

const NOW = new Date("2026-11-15T10:00:00Z");
const BASE: UpsertInput = {
  tag: "todo",
  channel_id: "C07R08WFC81",
  message_ts: "1794536057.965929",
  permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794536057965929",
  channel_name: "agent-network-eng",
  snippet: "Store internal_account_number from create product go-customer to poket_bank_accounts table.",
  replies: 0,
  last_reply: "1794536057.965929",
};
const ROOT_LINK = BASE.permalink;

const tagMeta = (id: string, over: Partial<TagMeta> = {}): TagMeta => ({
  id, name: id, kind: "board", slack_list: "none", reactions: [], columns: ["Todo", "In progress", "Blocked", "Done"], position: 9, builtin: false, ...over,
});
const TODO = tagMeta("todo", { name: "Queue", slack_list: "todo", reactions: ["loading", "loading1"], position: 0, builtin: true });
const SAVED = tagMeta("saved", { name: "Saved", kind: "list", slack_list: "saved", columns: [], position: 1, builtin: true });

const record = (over: Partial<TaskRecord>): TaskRecord => ({
  number: 1, channel_id: "C07R08WFC81", channel_name: null, thread_ts: "1794536057.965929", permalink: ROOT_LINK, status: "Todo", archived: false,
  tagged: "2026-11-14", synced: null, replies: null, replies_at_tag: null, summary_replies: null, last_reply: null, reactions: [], snippet: null,
  summary: null, next_action: null, ...over,
});

async function fresh(extra: { tags?: TagMeta[]; tasks?: Record<string, TaskRecord[]>; git?: boolean } = {}): Promise<string> {
  const tags = extra.tags ?? [TODO, SAVED];
  const files: Record<string, string> = {};
  for (const tag of tags) files[`.sequence/tasks/${tag.id}.md`] = renderTaskFile(tag, extra.tasks?.[tag.id] ?? []);
  return (await makeVault(files, { git: extra.git })).path;
}
const tagFile = (root: string, tag = "todo") => join(root, ".sequence", "tasks", `${tag}.md`);
const rows = async (root: string, tag = "todo") => parseTaskFile(await readFile(tagFile(root, tag), "utf8"), tag)!.tasks;
async function edit(root: string, tag: string, op: TaskFileOp): Promise<void> {
  await writeFile(tagFile(root, tag), applyTaskOp(op, await readFile(tagFile(root, tag), "utf8")));
}
const archive = (root: string, tag = "todo", thread = "1794536057.965929") => edit(root, tag, { op: "setArchived", channel_id: "C07R08WFC81", thread_ts: thread, archived: true });

test("creates a card", async () => {
  const root = await fresh();
  const r = await upsertSlackTask(root, BASE, NOW);
  assert.equal(r.action, "created");
  const [row] = await rows(root);
  assert.equal(row.thread_ts, "1794536057.965929");
  assert.equal(row.status, "Todo");
  assert.equal(row.archived, false);
  assert.equal(row.tagged, "2026-11-15");
  assert.equal(row.replies_at_tag, 0);
  assert.equal(row.last_reply, "2026-11-13T02:14:17Z");
  assert.ok(row.synced);
});

test("updates facts but keeps status and replies_at_tag", async () => {
  const root = await fresh();
  await upsertSlackTask(root, BASE, NOW);
  await edit(root, "todo", { op: "setStatus", channel_id: BASE.channel_id, thread_ts: "1794536057.965929", status: "Blocked" });
  const r = await upsertSlackTask(root, { ...BASE, replies: 3 }, new Date("2026-11-16T10:00:00Z"));
  assert.equal(r.action, "updated");
  const [row] = await rows(root);
  assert.equal(row.replies, 3);
  assert.equal(row.replies_at_tag, 0);
  assert.equal(row.status, "Blocked");
  assert.equal(row.tagged, "2026-11-15");
});

test("skips archived rows", async () => {
  const root = await fresh();
  await upsertSlackTask(root, BASE, NOW);
  await archive(root);
  const r = await upsertSlackTask(root, { ...BASE, replies: 9 }, NOW);
  assert.equal(r.action, "archived");
  assert.equal((await rows(root))[0].replies, 0);
});

test("a reply hit keys to the thread root", async () => {
  const root = await fresh();
  await upsertSlackTask(root, {
    ...BASE,
    message_ts: "1794540000.000100",
    permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794540000000100?thread_ts=1794536057.965929&cid=C07R08WFC81",
  }, NOW);
  const all = await rows(root);
  assert.equal(all.length, 1);
  assert.equal(all[0].thread_ts, "1794536057.965929");
  assert.equal(all[0].permalink, ROOT_LINK);
});

test("an explicit thread_ts wins over the permalink query", async () => {
  const root = await fresh();
  await upsertSlackTask(root, {
    ...BASE,
    message_ts: "1794540000.000100",
    thread_ts: "1794530000.000001",
    permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794540000000100?thread_ts=1794536057.965929",
  }, NOW);
  assert.equal((await rows(root))[0].thread_ts, "1794530000.000001");
  assert.equal((await rows(root))[0].permalink, "https://amartha.slack.com/archives/C07R08WFC81/p1794530000000001");
});

test("a board-added row keyed by a reply ts is re-keyed to the root", async () => {
  const root = await fresh({ tasks: { todo: [record({ thread_ts: "1794540000.000100", permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794540000000100", status: "In progress" })] } });
  await upsertSlackTask(root, { ...BASE, message_ts: "1794540000.000100", thread_ts: "1794536057.965929", replies: 4 }, NOW);
  const all = await rows(root);
  assert.equal(all.length, 1);
  assert.equal(all[0].thread_ts, "1794536057.965929");
  assert.equal(all[0].replies_at_tag, 4);
  assert.equal(all[0].status, "In progress");
  assert.equal(all[0].tagged, "2026-11-14");
  assert.equal(all[0].number, 1);
});

test("an archived row keyed by a reply ts is skipped", async () => {
  const root = await fresh({ tasks: { todo: [record({ thread_ts: "1794540000.000100", archived: true })] } });
  const r = await upsertSlackTask(root, { ...BASE, message_ts: "1794540000.000100", thread_ts: "1794536057.965929" }, NOW);
  assert.equal(r.action, "archived");
  assert.equal(r.thread_ts, "1794540000.000100");
  assert.equal((await rows(root))[0].thread_ts, "1794540000.000100");
});

test("fills a missing replies_at_tag on a root-keyed board-added row", async () => {
  const root = await fresh({ tasks: { todo: [record({})] } });
  const r = await upsertSlackTask(root, { ...BASE, replies: 2 }, NOW);
  assert.equal(r.action, "updated");
  assert.equal((await rows(root))[0].replies_at_tag, 2);
});

test("rejects bad input and writes nothing", async () => {
  const root = await fresh();
  const before = await readFile(tagFile(root), "utf8");
  for (const bad of [{ replies: -1 }, { replies: 1.5 }, { channel_id: "" }, { last_reply: "garbage" }]) {
    await assert.rejects(upsertSlackTask(root, { ...BASE, ...bad }, NOW), Error);
  }
  assert.equal(await readFile(tagFile(root), "utf8"), before);
});

test("stores snippets verbatim", async () => {
  const root = await fresh();
  const snippet = "it's \"quoted\"; '); DROP TABLE tasks;-- 🚀";
  await upsertSlackTask(root, { ...BASE, snippet }, NOW);
  assert.equal((await rows(root))[0].snippet, snippet);
});

test("rejects malformed or empty thread and message timestamps and writes nothing", async () => {
  const root = await fresh();
  const bad: Partial<UpsertInput>[] = [
    { thread_ts: "" },
    { thread_ts: "abc" },
    { message_ts: "abc" },
    { permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794540000000100?thread_ts=junk" },
  ];
  for (const b of bad) await assert.rejects(upsertSlackTask(root, { ...BASE, ...b }, NOW), Error);
  assert.equal((await rows(root)).length, 0);
});

test("last_reply accepts a Slack ts, an integer ts and ISO with a zone, and rejects the rest", async () => {
  const lastReply = async (value: string) => {
    const root = await fresh();
    await upsertSlackTask(root, { ...BASE, last_reply: value }, NOW);
    return (await rows(root))[0].last_reply;
  };
  assert.equal(await lastReply("1794536057"), "2026-11-13T02:14:17Z");
  assert.equal(await lastReply("2026-11-15T10:00:00+07:00"), "2026-11-15T03:00:00Z");
  assert.equal(await lastReply("2026-11-15T10:00:00Z"), "2026-11-15T10:00:00Z");
  const root = await fresh();
  for (const bad of ["5", "2026-11-15T10:00:00", "2026-11-15", "yesterday"]) {
    await assert.rejects(upsertSlackTask(root, { ...BASE, last_reply: bad }, NOW), Error, bad);
  }
  assert.equal((await rows(root)).length, 0);
});

const SUMMARY = { summary: "Vendor confirmed the retry window; fix in review.", next_action: "Check the fix PR and reply to Nafis" };

test("without a summary the result is stale", async () => {
  assert.equal((await upsertSlackTask(await fresh(), BASE, NOW)).summary_stale, true);
});

test("with a summary it is current and the row holds both texts", async () => {
  const root = await fresh();
  const r = await upsertSlackTask(root, { ...BASE, ...SUMMARY }, NOW);
  assert.equal(r.summary_stale, false);
  const [row] = await rows(root);
  assert.equal(row.summary, SUMMARY.summary);
  assert.equal(row.next_action, SUMMARY.next_action);
  assert.equal(row.summary_replies, 0);
});

test("new replies make it stale but keep the old text", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, ...SUMMARY }, NOW);
  const r = await upsertSlackTask(root, { ...BASE, replies: 3 }, NOW);
  assert.equal(r.summary_stale, true);
  const [row] = await rows(root);
  assert.equal(row.summary, SUMMARY.summary);
  assert.equal(row.summary_replies, 0);
});

test("a second call with the same replies stays current", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, ...SUMMARY }, NOW);
  assert.equal((await upsertSlackTask(root, BASE, NOW)).summary_stale, false);
});

test("a summary without a next action stores none", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, summary: "Done and dusted." }, NOW);
  assert.equal((await rows(root))[0].next_action, null);
});

test("rejects a next action without a summary, over-long or empty texts, and writes nothing", async () => {
  const root = await fresh();
  const bad: Partial<UpsertInput>[] = [
    { next_action: "Do it" },
    { summary: "x".repeat(301) },
    { summary: "ok", next_action: "y".repeat(201) },
    { summary: "" },
    { summary: "ok", next_action: "" },
  ];
  for (const b of bad) await assert.rejects(upsertSlackTask(root, { ...BASE, ...b }, NOW), Error);
  assert.equal((await rows(root)).length, 0);
});

test("an archived row reports summary_stale false and writes nothing", async () => {
  const root = await fresh();
  await upsertSlackTask(root, BASE, NOW);
  await archive(root);
  const r = await upsertSlackTask(root, { ...BASE, ...SUMMARY }, NOW);
  assert.equal(r.action, "archived");
  assert.equal(r.summary_stale, false);
  assert.equal((await rows(root))[0].summary, null);
});

test("the same thread under two tags is two independent cards", async () => {
  const root = await fresh();
  await upsertSlackTask(root, BASE, NOW);
  await upsertSlackTask(root, { ...BASE, tag: "saved" }, NOW);
  await edit(root, "todo", { op: "setStatus", channel_id: BASE.channel_id, thread_ts: "1794536057.965929", status: "Blocked" });
  await archive(root, "saved");
  assert.equal((await upsertSlackTask(root, { ...BASE, replies: 4 }, NOW)).action, "updated");
  assert.equal((await upsertSlackTask(root, { ...BASE, tag: "saved", replies: 4 }, NOW)).action, "archived");
  const todo = (await rows(root))[0];
  const saved = (await rows(root, "saved"))[0];
  assert.equal(todo.status, "Blocked");
  assert.equal(todo.replies, 4);
  assert.equal(saved.replies, 0);
});

test("an unknown tag throws and writes nothing", async () => {
  const root = await fresh();
  await assert.rejects(upsertSlackTask(root, { ...BASE, tag: "nope" }, NOW), /Unknown tag "nope"/);
  assert.deepEqual((await readdir(join(root, ".sequence", "tasks"))).sort(), ["saved.md", "todo.md"]);
});

test("a tag id that is not a plain file name is an unknown tag", async () => {
  const root = await fresh();
  await assert.rejects(upsertSlackTask(root, { ...BASE, tag: "../todo" }, NOW), /Unknown tag/);
});

test("a list tag stores no replies, an empty status, and is stale until summarized", async () => {
  const root = await fresh();
  const { replies: _omitted, ...noReplies } = BASE;
  const first = await upsertSlackTask(root, { ...noReplies, tag: "saved" }, NOW);
  assert.equal(first.summary_stale, true);
  const [row] = await rows(root, "saved");
  assert.equal(row.replies, null);
  assert.equal(row.replies_at_tag, null);
  assert.equal(row.status, "");
  const done = await upsertSlackTask(root, { ...noReplies, tag: "saved", summary: "A saved note." }, NOW);
  assert.equal(done.summary_stale, false);
  assert.equal((await upsertSlackTask(root, { ...noReplies, tag: "saved" }, NOW)).summary_stale, false);
});

test("next_action on a list tag is rejected and writes nothing", async () => {
  const root = await fresh();
  await assert.rejects(upsertSlackTask(root, { ...BASE, tag: "saved", summary: "S", next_action: "N" }, NOW), /list/);
  assert.equal((await rows(root, "saved")).length, 0);
});

test("a board tag without replies is rejected", async () => {
  const root = await fresh();
  const { replies: _omitted, ...noReplies } = BASE;
  await assert.rejects(upsertSlackTask(root, noReplies, NOW), /replies/);
  assert.equal((await rows(root)).length, 0);
});

test("a new board card starts in Todo whatever the tag's stored columns are", async () => {
  const root = await fresh({ tags: [tagMeta("review", { columns: ["Open", "Done"] })] });
  await upsertSlackTask(root, { ...BASE, tag: "review" }, NOW);
  assert.equal((await rows(root, "review"))[0].status, "Todo");
});

const OTHER = { message_ts: "1794540000.000100", permalink: "https://amartha.slack.com/archives/C07R08WFC81/p1794540000000100" };

test("new cards get consecutive numbers across tags and keep them on update", async () => {
  const root = await fresh();
  const a = await upsertSlackTask(root, BASE, NOW);
  const b = await upsertSlackTask(root, { ...BASE, tag: "saved" }, NOW);
  const c = await upsertSlackTask(root, { ...BASE, ...OTHER }, NOW);
  assert.deepEqual([a.number, b.number, c.number], [1, 2, 3]);
  assert.equal((await upsertSlackTask(root, { ...BASE, replies: 5 }, NOW)).number, 1);
  assert.equal((await rows(root)).find((r) => r.thread_ts === "1794536057.965929")!.number, 1);
});

test("an archived card reports its number and a gap is never reused", async () => {
  const root = await fresh();
  await upsertSlackTask(root, BASE, NOW);
  await archive(root);
  assert.equal((await upsertSlackTask(root, BASE, NOW)).number, 1);
  assert.equal((await upsertSlackTask(root, { ...BASE, tag: "saved" }, NOW)).number, 2);
});

test("a new number counts hand-written and fenced-out headings like the app does", async () => {
  const root = await fresh();
  await writeFile(tagFile(root, "saved"), (await readFile(tagFile(root, "saved"), "utf8")) + "\n## #7 hand written, no fields\n\n```\n## #99 inside a fence\n```\n");
  assert.equal((await upsertSlackTask(root, BASE, NOW)).number, 8);
});

test("getSlackTask returns the card with its tag name, or undefined", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, summary: "Waiting on vendor.", next_action: "Ping vendor" }, NOW);
  const task = (await getSlackTask(root, 1))!;
  assert.equal(task.number, 1);
  assert.equal(task.tag, "todo");
  assert.equal(task.tag_name, "Queue");
  assert.equal(task.status, "Todo");
  assert.equal(task.summary, "Waiting on vendor.");
  assert.equal(task.next_action, "Ping vendor");
  assert.equal(task.permalink, ROOT_LINK);
  assert.equal(task.archived, false);
  assert.equal(await getSlackTask(root, 99), undefined);
});

test("getSlackTask searches only the vault it is given", async () => {
  const a = await fresh();
  const b = await fresh();
  await upsertSlackTask(a, BASE, NOW);
  assert.equal(await getSlackTask(b, 1), undefined);
});

test("reactions are stored on a new card and replaced on update; leaving them out keeps them", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, reactions: ["loading"] }, NOW);
  assert.deepEqual((await rows(root))[0].reactions, ["loading"]);
  await upsertSlackTask(root, { ...BASE, reactions: ["loading", "ticket"] }, NOW);
  assert.deepEqual((await rows(root))[0].reactions, ["loading", "ticket"]);
  await upsertSlackTask(root, { ...BASE, replies: 2 }, NOW);
  assert.deepEqual((await rows(root))[0].reactions, ["loading", "ticket"]);
});

test("reaction names must be plain emoji names", async () => {
  const root = await fresh();
  for (const bad of [[""], [":loading:"], ["a b"], "loading"]) {
    await assert.rejects(upsertSlackTask(root, { ...BASE, reactions: bad as unknown as string[] }, NOW), /reactions/);
  }
  assert.equal((await rows(root)).length, 0);
});

test("get_slack_task returns the reactions as a list", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, reactions: ["ticket"] }, NOW);
  await upsertSlackTask(root, { ...BASE, thread_ts: "1794536057.111111", message_ts: "1794536057.111111", permalink: BASE.permalink.replace("965929", "111111") }, NOW);
  assert.deepEqual((await getSlackTask(root, 1))?.reactions, ["ticket"]);
  assert.deepEqual((await getSlackTask(root, 2))?.reactions, []);
});

test("upsertTouchesOnlyItsTagFile", async () => {
  const root = await fresh();
  const saved = await readFile(tagFile(root, "saved"), "utf8");
  await upsertSlackTask(root, BASE, NOW);
  assert.equal(await readFile(tagFile(root, "saved"), "utf8"), saved);
  assert.deepEqual((await readdir(join(root, ".sequence", "tasks"))).sort(), ["saved.md", "todo.md"]);
});

test("upsertReReadsFile: a hand edit made between two upserts survives the second", async () => {
  const root = await fresh();
  await upsertSlackTask(root, BASE, NOW);
  const text = (await readFile(tagFile(root), "utf8")).replace("- status: Todo", "- status: Blocked") + "\nMy own note about this.\n";
  await writeFile(tagFile(root), text);
  await upsertSlackTask(root, { ...BASE, replies: 2 }, NOW);
  const after = await readFile(tagFile(root), "utf8");
  assert.match(after, /- status: Blocked/);
  assert.match(after, /My own note about this\./);
  assert.equal((await rows(root))[0].replies, 2);
});

test("upsertKeepsUserLines: hand-written lines in the block and the file are kept", async () => {
  const root = await fresh();
  await upsertSlackTask(root, { ...BASE, ...SUMMARY }, NOW);
  const first = await readFile(tagFile(root), "utf8");
  const edited = first.replace(/\n$/, "") + "\n\nUser paragraph stays.\n\n## #50 Hand written block\n- channel: C9\n";
  await writeFile(tagFile(root), edited.replace("\n## #1 ", "\n<!-- mine -->\n\n## #1 "));
  await upsertSlackTask(root, { ...BASE, replies: 5 }, NOW);
  const after = await readFile(tagFile(root), "utf8");
  assert.match(after, /User paragraph stays\./);
  assert.match(after, /## #50 Hand written block\n- channel: C9\n/);
  assert.match(after, /<!-- mine -->/);
  assert.match(after, /Summary: Vendor confirmed/);
});

test("worksInNonGitVault", async () => {
  const root = await fresh({ git: false });
  assert.equal((await upsertSlackTask(root, BASE, NOW)).action, "created");
  assert.equal((await rows(root)).length, 1);
});

test("writesNoGitCommit", async () => {
  const root = await fresh({ git: true });
  const log = () => execFileSync("git", ["log", "--oneline"], { cwd: root, encoding: "utf8" });
  const before = log();
  await upsertSlackTask(root, BASE, NOW);
  await upsertSlackTask(root, { ...BASE, replies: 3 }, NOW);
  assert.equal(log(), before);
  assert.match(execFileSync("git", ["status", "--porcelain"], { cwd: root, encoding: "utf8" }), /\.sequence/);
});

test("a vault without a tasks folder has no tags", async () => {
  const root = (await makeVault({})).path;
  await assert.rejects(upsertSlackTask(root, BASE, NOW), /Unknown tag "todo"/);
  assert.equal(await getSlackTask(root, 1), undefined);
  await mkdir(join(root, ".sequence", "tasks"), { recursive: true });
  assert.equal(await getSlackTask(root, 1), undefined);
});

const thread = (n: number) => ({ ...BASE, message_ts: `1794540000.00000${n}`, permalink: `https://amartha.slack.com/archives/C07R08WFC81/p179454000000000${n}` });

test("concurrent creates in one tag file keep every card and number them apart", async () => {
  const root = await fresh();
  const results = await Promise.all([1, 2, 3, 4].map((n) => upsertSlackTask(root, thread(n), NOW)));
  assert.equal((await rows(root)).length, 4);
  assert.deepEqual(results.map((r) => r.number).sort(), [1, 2, 3, 4]);
});

test("concurrent creates in different tag files get distinct numbers", async () => {
  const root = await fresh();
  const results = await Promise.all([upsertSlackTask(root, thread(1), NOW), upsertSlackTask(root, { ...thread(2), tag: "saved" }, NOW), upsertSlackTask(root, thread(3), NOW)]);
  assert.equal(new Set(results.map((r) => r.number)).size, 3);
  assert.equal((await rows(root)).length + (await rows(root, "saved")).length, 3);
});

test("a failed upsert does not block the next one", async () => {
  const root = await fresh();
  const [bad, ok] = await Promise.allSettled([upsertSlackTask(root, { ...BASE, replies: -1 }, NOW), upsertSlackTask(root, BASE, NOW)]);
  assert.equal(bad.status, "rejected");
  assert.equal(ok.status, "fulfilled");
});

test("the Swift column constant equals STANDARD_COLUMNS", async () => {
  const swift = await readFile(join(import.meta.dirname, "..", "..", "Sources", "StudioCore", "SlackColumns.swift"), "utf8");
  const match = /static let all(?::\s*\[String\])?\s*=\s*\[([^\]]*)\]/.exec(swift);
  assert.ok(match, "SlackColumns.swift must define static let all");
  const names = [...match[1].matchAll(/"([^"]*)"/g)].map((m) => m[1]);
  assert.deepEqual(names, STANDARD_COLUMNS);
});
