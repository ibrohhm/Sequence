import { VaultError } from "./errors.ts";

export interface ChecklistItem { text: string; checked: boolean; line: number }
export interface ChecklistSection { title: string | null; line: number | null; items: ChecklistItem[] }
export interface Checklist { title: string; sections: ChecklistSection[] }
export interface ItemRef { section: string | null; item: string; occurrence?: number }
export type MoveDirection = "up" | "down" | "intoAbove" | "outToNext";
export type ChecklistOp =
  | { op: "setChecked"; ref: ItemRef; checked: boolean }
  | { op: "addItem"; section?: string | null; text: string; after?: ItemRef | null }
  | { op: "addSection"; title: string; after?: string | null }
  | { op: "renameItem"; ref: ItemRef; to: string }
  | { op: "renameSection"; section: string; to: string }
  | { op: "renameTitle"; title: string }
  | { op: "moveItem"; ref: ItemRef; direction: MoveDirection }
  | { op: "moveSection"; section: string; direction: MoveDirection }
  | { op: "deleteItem"; ref: ItemRef }
  | { op: "deleteSection"; section: string };

type Kind = { kind: "plain" } | { kind: "section" | "title"; name: string } | { kind: "item"; item: ChecklistItem };

const SPACE = "[ \\t\\u00A0\\u1680\\u2000-\\u200A\\u202F\\u205F\\u3000]";
const NEWLINE = "\\n\\r\\u000B\\u000C\\u0085\\u2028\\u2029";
const trim = (s: string) => s.replace(new RegExp(`^${SPACE}+|${SPACE}+$`, "g"), "");
const isBlankText = (s: string) => new RegExp(`^[${NEWLINE}]*(${SPACE}[${NEWLINE}]*)*$`).test(s);
export const flatten = (s: string) => s.split(new RegExp(`[${NEWLINE}]`)).map(trim).filter((l) => l !== "").join(" ");
const bare = (line: string) => (line.endsWith("\r") ? line.slice(0, -1) : line);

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

/** True when the front matter has `checklist: true`. */
export function isChecklist(text: string): boolean {
  return frontMatter(text).get("checklist") === "true";
}

function heading(line: string, prefix: number): string | null {
  const name = trim(line.slice(prefix));
  return name === "" ? null : name;
}

function parseItem(line: string, index: number): ChecklistItem | null {
  const rest = line.replace(/^[ \t]+/, "");
  if (rest.length < 6 || (rest[0] !== "-" && rest[0] !== "*")) return null;
  if (rest[1] !== " " || rest[2] !== "[" || rest[4] !== "]" || rest[5] !== " " || !" xX".includes(rest[3])) return null;
  return { text: rest.slice(6), checked: rest[3] !== " ", line: index };
}

function splitLines(text: string): string[] {
  return text.split("\n").map(bare);
}

function classify(lines: string[]): { bodyStart: number; kinds: Kind[] } {
  let start = 0;
  if (trim(lines[0] ?? "") === "---") {
    const close = lines.findIndex((l, i) => i > 0 && trim(l) === "---");
    if (close >= 0) start = close + 1;
  }
  const kinds: Kind[] = lines.map(() => ({ kind: "plain" }));
  let fenced = false;
  for (let i = start; i < lines.length; i++) {
    const line = lines[i];
    if (trim(line).startsWith("```")) { fenced = !fenced; continue; }
    if (fenced) continue;
    let name: string | null;
    let item: ChecklistItem | null;
    if (line.startsWith("## ") && (name = heading(line, 3)) !== null) kinds[i] = { kind: "section", name };
    else if (line.startsWith("# ") && (name = heading(line, 2)) !== null) kinds[i] = { kind: "title", name };
    else if ((item = parseItem(line, i))) kinds[i] = { kind: "item", item };
  }
  return { bodyStart: start, kinds };
}

/** Title, sections and items of a checklist file; `fileStem` names it when there is no `# ` heading. */
export function parseChecklist(text: string, fileStem: string): Checklist {
  let title: string | null = null;
  const sections: ChecklistSection[] = [{ title: null, line: null, items: [] }];
  classify(splitLines(text)).kinds.forEach((k, index) => {
    if (k.kind === "section") sections.push({ title: k.name, line: index, items: [] });
    else if (k.kind === "title") title ??= k.name;
    else if (k.kind === "item") sections[sections.length - 1].items.push(k.item);
  });
  if (sections[0].items.length === 0) sections.shift();
  return { title: title ?? fileStem, sections };
}

/** A new checklist file: front matter, title and one empty `##` group per section. */
export function createChecklistText(title: string, sections: string[]): string {
  return `---\nchecklist: true\n---\n# ${flatten(title)}\n\n` + sections.map((s) => `## ${flatten(s)}\n\n`).join("");
}

interface Sec { title: string | null; head: number | null; start: number; end: number }

class Doc {
  lines: string[];
  readonly trailing: boolean;
  readonly newline: string;
  readonly bodyStart: number;
  readonly kinds: Kind[];

  constructor(text: string) {
    const parts = text.split("\n");
    this.trailing = parts[parts.length - 1] === "";
    if (this.trailing) parts.pop();
    const crlf = text.split("\r\n").length - 1;
    this.newline = crlf * 2 > text.split("\n").length - 1 ? "\r" : "";
    this.lines = parts;
    if (!this.trailing) this.lines[this.lines.length - 1] += this.newline;
    ({ bodyStart: this.bodyStart, kinds: this.kinds } = classify(this.lines.map(bare)));
  }

  fresh = (line: string): string => line + this.newline;
  isBlank = (i: number): boolean => isBlankText(this.lines[i]);
  set(i: number, text: string): void { this.lines[i] = text + (this.lines[i].endsWith("\r") ? "\r" : ""); }

  render(): string {
    let out = this.lines.join("\n") + "\n";
    if (!this.trailing) {
      out = out.slice(0, -1);
      if (out.endsWith("\r")) out = out.slice(0, -1);
    }
    return out;
  }

  get sections(): Sec[] {
    const heads = this.kinds.flatMap((k, i) => (k.kind === "section" ? [i] : []));
    const result: Sec[] = [{ title: null, head: null, start: this.bodyStart, end: heads[0] ?? this.lines.length }];
    heads.forEach((h, n) => {
      const k = this.kinds[h] as { name: string };
      result.push({ title: k.name, head: h, start: h + 1, end: n + 1 < heads.length ? heads[n + 1] : this.lines.length });
    });
    return result;
  }

  section(title: string | null | undefined): Sec {
    const name = title == null ? null : trim(title);
    const sec = this.sections.find((s) => s.title === name);
    if (!sec) throw new VaultError(`Section "${name ?? ""}" not found`);
    return sec;
  }

  items(sec: Sec): number[] {
    const out: number[] = [];
    for (let i = sec.start; i < sec.end; i++) if (this.kinds[i].kind === "item") out.push(i);
    return out;
  }

  find(ref: ItemRef): number {
    const sec = this.section(ref.section);
    const want = trim(ref.item);
    const hits = this.items(sec).filter((i) => trim((this.kinds[i] as { item: ChecklistItem }).item.text) === want);
    const n = ref.occurrence ?? 0;
    if (n < 0 || n >= hits.length) throw new VaultError(`Item "${want}" not found` + (sec.title !== null ? ` in section "${sec.title}"` : ""));
    return hits[n];
  }

  indent(i: number): number { return this.lines[i].length - this.lines[i].replace(/^[ \t]+/, "").length; }

  blockEnd(i: number): number {
    let j = i + 1;
    while (j < this.lines.length && this.kinds[j].kind === "plain" && !this.isBlank(j) && this.indent(j) > this.indent(i)) j++;
    return j;
  }

  tightEnd(from: number, to: number): number {
    let end = to;
    while (end > from && this.isBlank(end - 1)) end--;
    return end;
  }

  afterHeading(sec: Sec): number {
    if (sec.head !== null) return sec.head + 1;
    for (let i = this.bodyStart; i < sec.end; i++) if (this.kinds[i].kind === "title") return i + 1;
    return this.bodyStart;
  }

  endOfItems(sec: Sec): number {
    const last = this.items(sec).at(-1);
    return last === undefined ? this.afterHeading(sec) : this.blockEnd(last);
  }

  itemTarget(i: number, dir: MoveDirection): number | null {
    const all = this.sections;
    const sec = all.find((s) => s.start <= i && i < s.end)!;
    const siblings = this.items(sec);
    const pos = siblings.indexOf(i);
    const nav = all.filter((s) => s.head !== null || this.items(s).length > 0);
    const at = nav.findIndex((s) => s.head === sec.head);
    switch (dir) {
      case "up": return pos > 0 ? siblings[pos - 1] : null;
      case "down": return pos + 1 < siblings.length ? this.blockEnd(siblings[pos + 1]) : null;
      case "intoAbove": return at > 0 ? this.endOfItems(nav[at - 1]) : null;
      case "outToNext": return at + 1 < nav.length ? (this.items(nav[at + 1])[0] ?? this.afterHeading(nav[at + 1])) : null;
    }
  }

  move(s: number, e: number, target: number): void {
    const block = this.lines.splice(s, e - s);
    this.lines.splice(target > e ? target - block.length : target, 0, ...block);
  }
}

/** Applies one edit to the file text; every other line, its ending and the final newline stay as they were. */
export function applyOp(op: ChecklistOp, text: string): string {
  const doc = new Doc(text);
  switch (op.op) {
    case "setChecked": {
      const i = doc.find(op.ref);
      const at = doc.indent(i) + 3;
      doc.lines[i] = doc.lines[i].slice(0, at) + (op.checked ? "x" : " ") + doc.lines[i].slice(at + 1);
      break;
    }
    case "addItem": {
      const after = op.after ?? null;
      if (after) {
        const want = op.section == null ? null : trim(op.section);
        const have = after.section == null ? null : trim(after.section);
        if (want !== have) {
          const q = (s: string | null) => (s === null ? "(none)" : `"${s}"`);
          throw new VaultError(`After item is in section ${q(have)} but section is ${q(want)}`);
        }
        const i = doc.find(after);
        const bullet = trim(doc.lines[i].slice(doc.indent(i)))[0];
        doc.lines.splice(doc.blockEnd(i), 0, doc.fresh(doc.lines[i].slice(0, doc.indent(i)) + `${bullet} [ ] ` + flatten(op.text)));
      } else {
        const sec = doc.section(op.section);
        doc.lines.splice(doc.endOfItems(sec), 0, doc.fresh("- [ ] " + flatten(op.text)));
      }
      break;
    }
    case "addSection": {
      const name = flatten(op.title);
      if (name === "") throw new VaultError("Title is empty");
      if (doc.sections.some((s) => s.title === name)) throw new VaultError(`Section "${name}" already exists`);
      let at: number;
      if (op.after == null) at = doc.tightEnd(0, doc.lines.length);
      else {
        const sec = doc.section(op.after);
        at = doc.tightEnd(sec.head!, sec.end);
      }
      const block = at > 0 ? ["", "## " + name] : ["## " + name];
      if (at < doc.lines.length && !doc.isBlank(at)) block.push("");
      doc.lines.splice(at, 0, ...block.map(doc.fresh));
      break;
    }
    case "renameItem": {
      const i = doc.find(op.ref);
      doc.set(i, doc.lines[i].slice(0, doc.indent(i) + 6) + flatten(op.to));
      break;
    }
    case "renameSection": {
      const name = flatten(op.to);
      if (name === "") throw new VaultError("Title is empty");
      const sec = doc.section(op.section);
      if (name !== sec.title && doc.sections.some((s) => s.title === name)) throw new VaultError(`Section "${name}" already exists`);
      doc.set(sec.head!, "## " + name);
      break;
    }
    case "renameTitle": {
      const name = flatten(op.title);
      if (name === "") throw new VaultError("Title is empty");
      const i = doc.kinds.findIndex((k) => k.kind === "title");
      if (i >= 0) doc.set(i, "# " + name);
      else {
        const block = ["# " + name];
        if (doc.bodyStart < doc.lines.length && !doc.isBlank(doc.bodyStart)) block.push("");
        doc.lines.splice(doc.bodyStart, 0, ...block.map(doc.fresh));
      }
      break;
    }
    case "moveItem": {
      const i = doc.find(op.ref);
      const target = doc.itemTarget(i, op.direction);
      if (target === null) return text;
      doc.move(i, doc.blockEnd(i), target);
      break;
    }
    case "moveSection": {
      const sec = doc.section(op.section);
      const named = doc.sections.filter((s) => s.head !== null);
      const pos = named.findIndex((s) => s.head === sec.head);
      const pair = op.direction === "up" ? pos - 1 : op.direction === "down" ? pos : -1;
      if (pair < 0 || pair + 1 >= named.length) return text;
      const a = named[pair], b = named[pair + 1];
      const a1 = doc.tightEnd(a.head!, a.end), b1 = doc.tightEnd(b.head!, b.end);
      const l = doc.lines;
      doc.lines = [...l.slice(0, a.head!), ...l.slice(b.head!, b1), ...l.slice(a1, b.head!), ...l.slice(a.head!, a1), ...l.slice(b1)];
      break;
    }
    case "deleteItem": {
      const i = doc.find(op.ref);
      doc.lines.splice(i, doc.blockEnd(i) - i);
      break;
    }
    case "deleteSection": {
      const sec = doc.section(op.section);
      const gone = new Set([sec.head!]);
      for (const i of doc.items(sec)) for (let j = i; j < doc.blockEnd(i); j++) gone.add(j);
      doc.lines = doc.lines.filter((_, i) => !gone.has(i));
      break;
    }
  }
  return doc.render();
}
