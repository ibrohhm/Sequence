import { VaultError } from "./errors.ts";
import { flatten } from "./checklists.ts";

export interface TagMeta {
  id: string;
  name: string;
  kind: "board" | "list";
  slack_list: "none" | "todo" | "saved";
  reactions: string[];
  columns: string[];
  position: number;
  builtin: boolean;
}

export interface TaskRecord {
  number: number | null;
  channel_id: string;
  channel_name: string | null;
  thread_ts: string;
  permalink: string;
  status: string;
  archived: boolean;
  tagged: string;
  synced: string | null;
  replies: number | null;
  replies_at_tag: number | null;
  summary_replies: number | null;
  last_reply: string | null;
  reactions: string[];
  snippet: string | null;
  summary: string | null;
  next_action: string | null;
}

export interface TaskFileContent { tag: TagMeta; tasks: TaskRecord[]; unreadable: number[] }

export type TaskFileOp =
  | { op: "setStatus"; channel_id: string; thread_ts: string; status: string }
  | { op: "setArchived"; channel_id: string; thread_ts: string; archived: boolean }
  | { op: "setThread"; channel_id: string; thread_ts: string; to: string }
  | { op: "setTag"; tag: TagMeta }
  | { op: "upsert"; task: TaskRecord }
  | { op: "append"; task: TaskRecord };

const FIELD_KEYS = ["link", "channel", "thread", "status", "archived", "tagged", "synced", "replies", "last reply", "reactions"];
const TAG_KEYS = ["tag", "kind", "slack_list", "reactions", "columns", "position", "builtin"];
const TITLE_LIMIT = 60;

const SPACE = "[ \\t\\u00A0\\u1680\\u2000-\\u200A\\u202F\\u205F\\u3000]";
const trim = (s: string) => s.replace(new RegExp(`^${SPACE}+|${SPACE}+$`, "g"), "");
const bare = (line: string) => (line.endsWith("\r") ? line.slice(0, -1) : line);
const blank = (line: string) => line.trim() === "";
const cr = (line: string) => (line.endsWith("\r") ? "\r" : "");
const splitList = (s: string) => s.split(",").map(trim).filter((x) => x !== "");
const toInt = (s: string) => (/^[+-]?\d+$/.test(s) ? Number(s) : null);
const isoDate = (s: string) => /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(Z|[+-]\d\d:?\d\d)$/.test(s) && !Number.isNaN(Date.parse(s));
const isoString = (s: string) => new Date(Date.parse(s)).toISOString().replace(".000Z", "Z");

function frontMatter(text: string): Map<string, string> {
  const lines = text.replaceAll("\r\n", "\n").split("\n").map(trim);
  const result = new Map<string, string>();
  if (lines[0] !== "---") return result;
  for (const line of lines.slice(1)) {
    if (line === "---") return result;
    const colon = line.indexOf(":");
    if (colon < 0) continue;
    const key = trim(line.slice(0, colon));
    if (key) result.set(key, trim(line.slice(colon + 1)));
  }
  return new Map();
}

function bodyStart(lines: string[]): number {
  if (trim(bare(lines[0] ?? "")) !== "---") return 0;
  const close = lines.findIndex((l, i) => i > 0 && trim(bare(l)) === "---");
  return close >= 0 ? close + 1 : 0;
}

function headingNumber(line: string): number | null {
  const text = bare(line);
  const m = /^## #([0-9]+)( |$)/.exec(text);
  return m ? Number(m[1]) : null;
}

interface Block { head: number; end: number; task: TaskRecord | null }

function blocks(lines: string[]): Block[] {
  const heads: number[] = [];
  let fenced = false;
  for (let i = bodyStart(lines); i < lines.length; i++) {
    const line = bare(lines[i]);
    if (trim(line).startsWith("```")) { fenced = !fenced; continue; }
    if (!fenced && line.startsWith("## ")) heads.push(i);
  }
  const seen = new Set<string>();
  const result: Block[] = [];
  heads.forEach((head, n) => {
    const number = headingNumber(lines[head]);
    if (number === null) return;
    const end = n + 1 < heads.length ? heads[n + 1] : lines.length;
    let task = parseTask(lines.slice(head, end), number);
    if (task) {
      const key = `${task.channel_id}/${task.thread_ts}`;
      if (seen.has(key)) task = null;
      else seen.add(key);
    }
    result.push({ head, end, task });
  });
  return result;
}

interface Layout { fields: Map<string, number>; fieldsEnd: number; snippet: [number, number] | null; summary: number | null; next: number | null }

function field(line: string): { key: string; value: string } | null {
  const text = bare(line);
  const colon = text.indexOf(":");
  if (!text.startsWith("- ") || colon < 0) return null;
  return { key: trim(text.slice(2, colon)), value: trim(text.slice(colon + 1)) };
}

function layout(block: string[]): Layout {
  const found: Layout = { fields: new Map(), fieldsEnd: 0, snippet: null, summary: null, next: null };
  let i = 1;
  while (i < block.length && !blank(block[i]) && !bare(block[i]).startsWith(">")) {
    const key = field(block[i])?.key;
    if (key !== undefined && FIELD_KEYS.includes(key) && !found.fields.has(key)) found.fields.set(key, i);
    i++;
  }
  found.fieldsEnd = i;
  let j = i;
  while (j < block.length && blank(block[j])) j++;
  if (j < block.length && bare(block[j]).startsWith(">")) {
    let k = j;
    while (k < block.length && bare(block[k]).startsWith(">")) k++;
    found.snippet = [j, k];
  }
  for (let index = found.snippet?.[1] ?? i; index < block.length; index++) {
    const line = bare(block[index]);
    if (found.summary === null && line.startsWith("Summary:")) found.summary = index;
    if (found.next === null && line.startsWith("Next:")) found.next = index;
  }
  return found;
}

const valueAfter = (line: string, prefix: string) => trim(bare(line).slice(prefix.length));

function parseTask(block: string[], number: number): TaskRecord | null {
  const found = layout(block);
  const get = (key: string) => { const i = found.fields.get(key); return i === undefined ? undefined : field(block[i])?.value; };
  const channel = get("channel");
  const thread = get("thread");
  if (channel === undefined || thread === undefined || thread === "" || channel === "") return null;
  const space = channel.indexOf(" ");
  const channelId = space < 0 ? channel : channel.slice(0, space);
  const name = space < 0 ? "" : channel.slice(space + 1).replace(/^#+/, "");
  let replies: number | null = null, atTag: number | null = null, atSummary: number | null = null;
  let text = get("replies");
  if (text !== undefined) {
    const open = text.indexOf(" (");
    if (text.endsWith(")") && open >= 0) {
      for (const part of text.slice(open + 2, -1).split(",").map(trim)) {
        if (part.startsWith("at tag ")) atTag = toInt(part.slice(7));
        if (part.startsWith("summary at ")) atSummary = toInt(part.slice(11));
      }
      text = text.slice(0, open);
    }
    replies = toInt(text);
  }
  let snippet: string | null = null;
  if (found.snippet) {
    snippet = block.slice(found.snippet[0], found.snippet[1]).map((line) => {
      const body = bare(line).slice(1);
      return body.startsWith(" ") ? body.slice(1) : body;
    }).join("\n");
  }
  const summary = found.summary === null ? "" : valueAfter(block[found.summary], "Summary:");
  const next = found.next === null ? "" : valueAfter(block[found.next], "Next:");
  const lastReply = get("last reply");
  return {
    number, channel_id: channelId, channel_name: name === "" ? null : name, thread_ts: thread, permalink: get("link") ?? "",
    status: get("status") ?? "", archived: get("archived") === "true", tagged: get("tagged") ?? "", synced: get("synced") ?? null,
    replies, replies_at_tag: atTag, summary_replies: atSummary,
    last_reply: lastReply !== undefined && isoDate(lastReply) ? isoString(lastReply) : null,
    reactions: splitList(get("reactions") ?? ""), snippet, summary: summary === "" ? null : summary, next_action: next === "" ? null : next,
  };
}

/** The tag and tasks of a tag file named `id`; null when the front matter has no `tag:`. */
export function parseTaskFile(text: string, id: string): TaskFileContent | null {
  const meta = frontMatter(text);
  const name = meta.get("tag");
  if (!name) return null;
  const kind = meta.get("kind");
  const list = meta.get("slack_list");
  const tag: TagMeta = {
    id, name, kind: kind === "list" ? "list" : "board", slack_list: list === "todo" || list === "saved" ? list : "none",
    reactions: splitList(meta.get("reactions") ?? ""), columns: splitList(meta.get("columns") ?? ""),
    position: toInt(meta.get("position") ?? "") ?? 0, builtin: meta.get("builtin") === "true",
  };
  const tasks: TaskRecord[] = [];
  const unreadable: number[] = [];
  for (const block of blocks(text.split("\n"))) {
    if (block.task) tasks.push(block.task);
    else unreadable.push(block.head);
  }
  return { tag, tasks, unreadable };
}

function tagValues(tag: TagMeta): string[] {
  return [tag.name, tag.kind, tag.slack_list, tag.reactions.join(", "), tag.columns.join(", "), String(tag.position), String(tag.builtin)];
}

const tagLine = (key: string, value: string) => (value === "" ? `${key}:` : `${key}: ${value}`);

function frontMatterLines(tag: TagMeta): string[] {
  return ["---", ...TAG_KEYS.map((key, i) => tagLine(key, tagValues(tag)[i])), "---"];
}

function title(task: TaskRecord): string {
  const first = (task.snippet ?? "").split(/[\n\r\u000B\u000C\u0085\u2028\u2029]/).map(trim).find((l) => l !== "") ?? "";
  if (first === "") return "Slack thread";
  const chars = [...first];
  return chars.length > TITLE_LIMIT ? trim(chars.slice(0, TITLE_LIMIT - 1).join("")) + "…" : first;
}

function repliesValue(task: TaskRecord): string | null {
  if (task.replies === null) return null;
  const parts: string[] = [];
  if (task.replies_at_tag !== null) parts.push(`at tag ${task.replies_at_tag}`);
  if (task.summary_replies !== null) parts.push(`summary at ${task.summary_replies}`);
  return parts.length === 0 ? `${task.replies}` : `${task.replies} (${parts.join(", ")})`;
}

function fieldValues(task: TaskRecord): { key: string; value: string | null; clear: boolean }[] {
  const nonEmpty = (s: string | null) => (s === null || s === "" ? null : s);
  const channel = task.channel_name ? `${task.channel_id} #${task.channel_name}` : task.channel_id;
  const lastReply = task.last_reply !== null && isoDate(task.last_reply) ? isoString(task.last_reply) : null;
  return [
    { key: "link", value: nonEmpty(task.permalink), clear: false }, { key: "channel", value: channel, clear: false },
    { key: "thread", value: task.thread_ts, clear: false }, { key: "status", value: nonEmpty(task.status), clear: true },
    { key: "archived", value: task.archived ? "true" : "false", clear: false }, { key: "tagged", value: nonEmpty(task.tagged), clear: false },
    { key: "synced", value: nonEmpty(task.synced), clear: false }, { key: "replies", value: repliesValue(task), clear: false },
    { key: "last reply", value: lastReply, clear: false }, { key: "reactions", value: nonEmpty(task.reactions.join(", ")), clear: true },
  ];
}

function snippetLines(task: TaskRecord): string[] {
  const text = (task.snippet ?? "").trim();
  return text === "" ? [] : text.split(/\r\n|[\n\r\u000B\u000C\u0085\u2028\u2029]/).map((l) => (l === "" ? ">" : `> ${l}`));
}

function blockLines(task: TaskRecord): string[] {
  const lines = [`## #${task.number ?? 0} ${title(task)}`];
  for (const entry of fieldValues(task)) if (entry.value !== null) lines.push(`- ${entry.key}: ${entry.value}`);
  const snippet = snippetLines(task);
  if (snippet.length > 0) lines.push("", ...snippet);
  const summary = task.summary === null ? "" : flatten(task.summary);
  if (summary !== "") {
    lines.push("", `Summary: ${summary}`);
    const next = task.next_action === null ? "" : flatten(task.next_action);
    if (next !== "") lines.push(`Next: ${next}`);
  }
  return lines;
}

/** A whole tag file: front matter, then one block per task ordered by number. */
export function renderTaskFile(tag: TagMeta, tasks: TaskRecord[]): string {
  const lines = frontMatterLines(tag);
  const sorted = [...tasks].sort((a, b) => (a.number ?? Infinity) === (b.number ?? Infinity) ? 0 : (a.number ?? Infinity) < (b.number ?? Infinity) ? -1 : 1);
  for (const task of sorted) lines.push("", ...blockLines(task));
  return lines.join("\n") + "\n";
}

function setField(block: string[], key: string, value: string | null, nl: string): void {
  const found = layout(block);
  const i = found.fields.get(key);
  if (i !== undefined) {
    if (value === null) { block.splice(i, 1); return; }
    if (field(block[i])?.value !== value) block[i] = `- ${key}: ${value}` + cr(block[i]);
  } else if (value !== null) {
    const at = Math.max(FIELD_KEYS.indexOf(key), 0);
    const prior = Math.max(0, ...FIELD_KEYS.slice(0, at).map((k) => found.fields.get(k)).filter((n): n is number => n !== undefined));
    block.splice(prior + 1, 0, `- ${key}: ${value}` + nl);
  }
}

function insertParagraph(block: string[], at: number, lines: string[], atEOF: boolean, nl: string): void {
  const add = lines.map((l) => l + nl);
  if (at > 0 && !blank(block[at - 1])) add.unshift(nl);
  if (at < block.length ? !blank(block[at]) : !atEOF) add.push(nl);
  block.splice(at, 0, ...add);
}

function replaceLine(block: string[], i: number, line: string): void {
  if (bare(block[i]) !== line) block[i] = line + cr(block[i]);
}

function rewrite(block: string[], task: TaskRecord, atEOF: boolean, nl: string): void {
  if (task.number !== null && headingNumber(block[0]) !== task.number) {
    const rest = bare(block[0]).slice(4).replace(/^[0-9]+/, "");
    block[0] = `## #${task.number}${rest}` + cr(block[0]);
  }
  for (const entry of fieldValues(task)) if (entry.value !== null || entry.clear) setField(block, entry.key, entry.value, nl);
  const lines = snippetLines(task);
  if (lines.length > 0) {
    const found = layout(block);
    if (found.snippet) {
      const [from, to] = found.snippet;
      if (block.slice(from, to).map(bare).join("\n") !== lines.join("\n")) block.splice(from, to - from, ...lines.map((l) => l + nl));
    } else {
      insertParagraph(block, found.fieldsEnd, lines, atEOF, nl);
    }
  }
  const summary = task.summary === null ? "" : flatten(task.summary);
  if (summary === "") return;
  const next = task.next_action === null ? "" : flatten(task.next_action);
  const found = layout(block);
  const summaryLine = `Summary: ${summary}`;
  const nextLine = next === "" ? null : `Next: ${next}`;
  const { summary: s, next: n } = found;
  if (s !== null && n !== null) {
    replaceLine(block, s, summaryLine);
    if (nextLine) replaceLine(block, n, nextLine); else block.splice(n, 1);
  } else if (s !== null) {
    replaceLine(block, s, summaryLine);
    if (nextLine) block.splice(s + 1, 0, nextLine + nl);
  } else if (n !== null) {
    if (nextLine) replaceLine(block, n, nextLine); else block.splice(n, 1);
    block.splice(n, 0, summaryLine + nl);
  } else {
    insertParagraph(block, found.snippet?.[1] ?? found.fieldsEnd, nextLine ? [summaryLine, nextLine] : [summaryLine], atEOF, nl);
  }
}

class Doc {
  lines: string[];
  readonly trailing: boolean;
  readonly newline: string;

  constructor(text: string) {
    const parts = text.split("\n");
    this.trailing = parts[parts.length - 1] === "";
    if (this.trailing) parts.pop();
    const crlf = text.split("\r\n").length - 1;
    this.newline = crlf * 2 > text.split("\n").length - 1 ? "\r" : "";
    this.lines = parts;
    if (!this.trailing && this.lines.length > 0) this.lines[this.lines.length - 1] += this.newline;
  }

  render(): string {
    let out = this.lines.join("\n") + "\n";
    if (!this.trailing) {
      out = out.slice(0, -1);
      if (out.endsWith("\r")) out = out.slice(0, -1);
    }
    return out;
  }

  edit(channel: string, thread: string, change: (block: string[], nl: string, atEOF: boolean) => void): void {
    const block = blocks(this.lines.map(bare)).find((b) => b.task?.channel_id === channel && b.task?.thread_ts === thread);
    if (!block) throw new VaultError(`Task ${channel}/${thread} not found`);
    const part = this.lines.slice(block.head, block.end);
    change(part, this.newline, block.end === this.lines.length);
    this.lines.splice(block.head, block.end - block.head, ...part);
  }

  setTag(tag: TagMeta): void {
    const start = bodyStart(this.lines.map(bare));
    if (start === 0) {
      this.lines.unshift(...frontMatterLines(tag).map((l) => l + this.newline), this.newline);
      return;
    }
    let close = start - 1;
    const values = tagValues(tag);
    TAG_KEYS.forEach((key, k) => {
      const line = tagLine(key, values[k]);
      let i = -1;
      for (let j = 1; j < close; j++) if (bare(this.lines[j]).startsWith(key + ":")) { i = j; break; }
      if (i >= 0) replaceLine(this.lines, i, line);
      else { this.lines.splice(close, 0, line + this.newline); close++; }
    });
  }
}

/** Applies one edit to the file text; lines the app does not own, line endings and the final newline stay as they were. */
export function applyTaskOp(op: TaskFileOp, text: string): string {
  const doc = new Doc(text);
  switch (op.op) {
    case "setStatus":
      doc.edit(op.channel_id, op.thread_ts, (block, nl) => setField(block, "status", op.status === "" ? null : op.status, nl));
      break;
    case "setArchived":
      doc.edit(op.channel_id, op.thread_ts, (block, nl) => setField(block, "archived", op.archived ? "true" : "false", nl));
      break;
    case "setThread":
      doc.edit(op.channel_id, op.thread_ts, (block, nl) => setField(block, "thread", op.to, nl));
      break;
    case "upsert":
      doc.edit(op.task.channel_id, op.task.thread_ts, (block, nl, atEOF) => rewrite(block, op.task, atEOF, nl));
      break;
    case "append": {
      const last = doc.lines[doc.lines.length - 1];
      if (last !== undefined && !blank(last)) doc.lines.push(doc.newline);
      doc.lines.push(...blockLines(op.task).map((l) => l + doc.newline));
      break;
    }
    case "setTag":
      doc.setTag(op.tag);
      break;
  }
  return doc.render();
}
