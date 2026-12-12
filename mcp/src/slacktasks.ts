import { readdir, readFile, rename, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { TASKS_DIR } from "./paths.ts";
import { readTagFiles } from "./slacktags.ts";
import { applyTaskOp, parseTaskFile, type TaskRecord } from "./taskfile.ts";

/** The columns every board tag shares; the last one counts as done. */
export const STANDARD_COLUMNS = ["Todo", "In progress", "Blocked", "Done"];

export type UpsertInput = {
  tag: string;
  channel_id: string;
  message_ts: string;
  thread_ts?: string;
  permalink: string;
  channel_name: string;
  snippet: string;
  replies?: number;
  last_reply: string;
  summary?: string;
  next_action?: string;
  reactions?: string[];
};

export type UpsertResult = { action: "created" | "updated" | "archived"; channel_id: string; thread_ts: string; summary_stale: boolean; number: number | null };

function iso(date: Date): string {
  return date.toISOString().replace(/\.\d{3}Z$/, "Z");
}

const SLACK_TS = /^\d+\.\d+$/;
const ISO_WITH_ZONE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$/;

function lastReplyIso(value: string): string {
  let date: Date;
  if (/^\d{9,}(\.\d+)?$/.test(value)) date = new Date(Math.floor(Number(value)) * 1000);
  else if (ISO_WITH_ZONE.test(value)) date = new Date(value);
  else throw new Error(`last_reply must be a Slack ts or an ISO time with a zone: ${value}`);
  if (Number.isNaN(date.getTime())) throw new Error(`last_reply is not a valid time: ${value}`);
  return iso(date);
}

function validate(input: UpsertInput): URL {
  for (const key of ["tag", "channel_id", "message_ts", "permalink", "channel_name"] as const) {
    if (typeof input[key] !== "string" || input[key].trim() === "") throw new Error(`${key} must be a non-empty string`);
  }
  if (!SLACK_TS.test(input.message_ts)) throw new Error(`message_ts must look like 1794536057.965929: ${input.message_ts}`);
  if (typeof input.snippet !== "string") throw new Error("snippet must be a string");
  if (input.replies !== undefined && (!Number.isInteger(input.replies) || input.replies < 0)) throw new Error("replies must be a non-negative integer");
  if (input.summary !== undefined && (typeof input.summary !== "string" || input.summary.trim() === "" || input.summary.length > 300)) {
    throw new Error("summary must be a non-empty string of at most 300 characters");
  }
  if (input.next_action !== undefined) {
    if (input.summary === undefined) throw new Error("next_action needs a summary");
    if (typeof input.next_action !== "string" || input.next_action.trim() === "" || input.next_action.length > 200) {
      throw new Error("next_action must be a non-empty string of at most 200 characters");
    }
  }
  if (input.reactions !== undefined && (!Array.isArray(input.reactions) || input.reactions.some((r) => typeof r !== "string" || !/^[a-z0-9_+-]+$/i.test(r)))) {
    throw new Error("reactions must be a list of emoji names without colons, such as [\"ticket\"]");
  }
  try {
    return new URL(input.permalink);
  } catch {
    throw new Error(`permalink is not a valid URL: ${input.permalink}`);
  }
}

async function highestNumber(root: string): Promise<number> {
  let highest = 0;
  let names: string[] = [];
  try {
    names = await readdir(join(root, TASKS_DIR));
  } catch {
    return 0;
  }
  for (const name of names.filter((n) => n.endsWith(".md") && !n.startsWith("."))) {
    const text = await readFile(join(root, TASKS_DIR, name), "utf8").catch(() => "");
    let fenced = false;
    for (const line of text.split(/\r\n|[\n\r\u000B\u000C\u0085\u2028\u2029]/)) {
      if (line.trim().startsWith("```")) { fenced = !fenced; continue; }
      const digits = !fenced && line.startsWith("## #") ? /^[0-9]+/.exec(line.slice(4))?.[0] : undefined;
      if (digits) highest = Math.max(highest, Number(digits));
    }
  }
  return highest;
}

let writes = 0;
const queues = new Map<string, Promise<unknown>>();

async function save(file: string, text: string): Promise<void> {
  const temp = `${file}.${process.pid}.${writes++}.tmp`;
  await writeFile(temp, text);
  await rename(temp, file);
}

/** Creates or updates one thread's task in its tag file under the vault's .sequence/tasks folder; no git commit. Calls on one vault run one at a time. */
export function upsertSlackTask(root: string, input: UpsertInput, now: Date = new Date()): Promise<UpsertResult> {
  const run = (queues.get(root) ?? Promise.resolve()).then(() => upsert(root, input, now));
  const tail = run.catch(() => undefined);
  queues.set(root, tail);
  void tail.then(() => { if (queues.get(root) === tail) queues.delete(root); });
  return run;
}

async function upsert(root: string, input: UpsertInput, now: Date): Promise<UpsertResult> {
  const link = validate(input);
  const lastReply = lastReplyIso(input.last_reply);
  const threadTs = input.thread_ts !== undefined ? input.thread_ts : (link.searchParams.get("thread_ts") ?? input.message_ts);
  if (!SLACK_TS.test(threadTs)) throw new Error(`thread_ts must look like 1794536057.965929: ${threadTs}`);
  const permalink = `${link.origin}/archives/${input.channel_id}/p${threadTs.replace(".", "")}`;
  const channel = input.channel_id;
  const synced = iso(now);
  const unknown = new Error(`Unknown tag "${input.tag}"`);
  if (/[\\/]/.test(input.tag) || input.tag.startsWith(".")) throw unknown;

  const highest = await highestNumber(root);
  const file = join(root, TASKS_DIR, `${input.tag}.md`);
  const text = await readFile(file, "utf8").catch(() => undefined);
  const content = text === undefined ? null : parseTaskFile(text, input.tag);
  if (text === undefined || !content) throw unknown;
  const isList = content.tag.kind === "list";
  if (isList && input.next_action !== undefined) throw new Error("next_action is not used on list tags");
  if (!isList && input.replies === undefined) throw new Error("replies is required for a board tag");
  const replies = input.replies ?? null;
  const result = (action: UpsertResult["action"], ts: string, task: TaskRecord | undefined): UpsertResult => ({
    action, channel_id: channel, thread_ts: ts, number: task?.number ?? null,
    summary_stale: task !== undefined && action !== "archived" && (task.summary === null || (!isList && task.summary_replies !== task.replies)),
  });
  const find = (ts: string) => content.tasks.find((t) => t.channel_id === channel && t.thread_ts === ts);

  let current = text;
  let row = find(threadTs);
  if (!row && input.message_ts !== threadTs) {
    const alt = find(input.message_ts);
    if (alt?.archived) return result("archived", input.message_ts, alt);
    if (alt) {
      current = applyTaskOp({ op: "setThread", channel_id: channel, thread_ts: input.message_ts, to: threadTs }, current);
      row = alt;
    }
  }
  if (row?.archived) return result("archived", threadTs, row);

  const withSummary = input.summary !== undefined;
  let task: TaskRecord;
  let action: UpsertResult["action"];
  if (row) {
    action = "updated";
    task = {
      ...row, thread_ts: threadTs, permalink, channel_name: input.channel_name, snippet: input.snippet, replies, last_reply: lastReply, synced,
      replies_at_tag: row.replies_at_tag ?? replies, number: row.number ?? highest + 1, reactions: input.reactions ?? row.reactions,
      ...(withSummary ? { summary: input.summary!, next_action: input.next_action ?? null, summary_replies: replies } : {}),
    };
    current = applyTaskOp({ op: "upsert", task }, current);
  } else {
    action = "created";
    task = {
      number: highest + 1, channel_id: channel, channel_name: input.channel_name, thread_ts: threadTs, permalink,
      status: isList ? "" : STANDARD_COLUMNS[0], archived: false, tagged: synced.slice(0, 10), synced, replies, replies_at_tag: replies,
      summary_replies: withSummary ? replies : null, last_reply: lastReply, reactions: input.reactions ?? [], snippet: input.snippet,
      summary: input.summary ?? null, next_action: withSummary ? (input.next_action ?? null) : null,
    };
    current = applyTaskOp({ op: "append", task }, current);
  }
  if (current !== text) await save(file, current);
  return result(action, threadTs, task);
}

export type SlackTaskRow = {
  number: number;
  tag: string;
  tag_name: string | null;
  status: string;
  archived: boolean;
  channel_id: string;
  channel_name: string | null;
  thread_ts: string;
  permalink: string;
  snippet: string | null;
  summary: string | null;
  next_action: string | null;
  replies: number | null;
  replies_at_tag: number | null;
  last_reply: string | null;
  tagged: string;
  synced: string | null;
  reactions: string[];
};

/** The task numbered `number` in the vault's tag files, with its tag's name. */
export async function getSlackTask(root: string, number: number): Promise<SlackTaskRow | undefined> {
  for (const { tag, tasks } of await readTagFiles(root)) {
    const t = tasks.find((x) => x.number === number);
    if (t) {
      return {
        number, tag: tag.id, tag_name: tag.name, status: t.status, archived: t.archived, channel_id: t.channel_id, channel_name: t.channel_name,
        thread_ts: t.thread_ts, permalink: t.permalink, snippet: t.snippet, summary: t.summary, next_action: t.next_action, replies: t.replies,
        replies_at_tag: t.replies_at_tag, last_reply: t.last_reply, tagged: t.tagged, synced: t.synced, reactions: t.reactions,
      };
    }
  }
  return undefined;
}
