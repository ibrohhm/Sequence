import { mkdir, open, readFile, stat, writeFile } from "node:fs/promises";
import { basename, dirname, join, sep } from "node:path";
import { VaultError } from "./errors.ts";
import { applyOp, createChecklistText, flatten, isChecklist, parseChecklist, type Checklist, type ChecklistOp, type ItemRef, type MoveDirection } from "./checklists.ts";
import { locate, walk } from "./find.ts";
import { snapshotIfDirty, withVaultLock } from "./git.ts";
import { openDb } from "./slackdb.ts";
import { pickVault } from "./vaults.ts";
import { checkSize, commit, requireRepo, type WriteResult } from "./write.ts";
import type { DatabaseSync } from "node:sqlite";
import type { Vault } from "./vaults.ts";

type Row = { section: string | null; item: string | null; old_text: string | null; action: string };
type Spec = { op: ChecklistOp; row: (before: string, stem: string) => Row };
export type ToolArgs = { path: string; vault?: string; section?: string; item?: string; text?: string; title?: string; to?: string; after?: string; checked?: boolean; occurrence?: number; direction?: MoveDirection };
export type EditResult = WriteResult & { changed: boolean };

const utf8 = new TextDecoder("utf-8", { fatal: true });

/** Test seam: runs after each pre-write read of the file in an edit. */
export const hooks: { afterRead?: () => Promise<void> } = {};

async function readText(abs: string, rel: string): Promise<string> {
  try {
    return utf8.decode(await readFile(abs));
  } catch (e) {
    if (e instanceof TypeError) throw new VaultError(`${posix(rel)} is not UTF-8 text`);
    throw e;
  }
}

const stemOf = (rel: string) => basename(rel).replace(/\.md$/i, "");
const posix = (rel: string) => rel.split(sep).join("/");

function spec(tool: string, a: ToolArgs): Spec {
  const raw = a.section ?? null;
  const section = a.section === undefined ? null : flatten(a.section);
  const ref: ItemRef = { section: raw, item: a.item!, occurrence: a.occurrence ?? 0 };
  const item = flatten(a.item ?? "");
  const row = (action: string, r: Partial<Row> = {}): Spec["row"] => () => ({ section, item: null, old_text: null, action, ...r });
  switch (tool) {
    case "add_section":
      return { op: { op: "addSection", title: a.title!, after: a.after ?? null }, row: row("added", { section: flatten(a.title!) }) };
    case "add_item":
      return { op: { op: "addItem", section: raw, text: a.text!, after: a.after === undefined ? null : { section: raw, item: a.after, occurrence: a.occurrence ?? 0 } }, row: row("added", { item: flatten(a.text!) }) };
    case "set_checked":
      return { op: { op: "setChecked", ref, checked: a.checked! }, row: row(a.checked ? "checked" : "unchecked", { item }) };
    case "rename_item":
      return { op: { op: "renameItem", ref, to: a.to! }, row: row("renamed", { item: flatten(a.to!), old_text: item }) };
    case "rename_section":
      return { op: { op: "renameSection", section: a.section!, to: a.to! }, row: row("renamed", { section: flatten(a.to!), old_text: flatten(a.section!) }) };
    case "move_item":
      return { op: { op: "moveItem", ref, direction: a.direction! }, row: row("moved", { item }) };
    case "move_section":
      return { op: { op: "moveSection", section: a.section!, direction: a.direction! }, row: row("moved", { section: flatten(a.section!) }) };
    case "rename_checklist":
      return { op: { op: "renameTitle", title: a.title! }, row: (before, stem) => ({ section: null, item: null, old_text: parseChecklist(before, stem).title, action: "renamed" }) };
    case "delete_item":
      return { op: { op: "deleteItem", ref }, row: row("deleted", { item }) };
    case "delete_section":
      return { op: { op: "deleteSection", section: a.section! }, row: row("deleted", { section: flatten(a.section!) }) };
    default:
      throw new VaultError(`Unknown checklist tool: ${tool}`);
  }
}

function logRow(db: DatabaseSync, vault: Vault, rel: string, r: Row): void {
  db.prepare("INSERT INTO checklist_edits (vault, path, section, item, old_text, action, author, time) VALUES (?, ?, ?, ?, ?, ?, 'claude', ?)").run(vault.id, posix(rel), r.section, r.item, r.old_text, r.action, new Date().toISOString());
}

/** Slack-note slug: lowercase a-z/0-9 runs joined by "-", at most 50 characters, else fallback. */
export function slugify(title: string, fallback: string): string {
  let slug = "";
  for (const run of title.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean)) {
    const next = slug === "" ? run : `${slug}-${run}`;
    if (next.length > 50) {
      if (slug === "") slug = run.slice(0, 50);
      break;
    }
    slug = next;
  }
  return slug || fallback;
}

/** Apply one checklist edit tool to a file: log row first, then write and commit; no-ops change nothing. */
export async function editChecklist(vaults: Vault[], tool: string, a: ToolArgs): Promise<EditResult> {
  const { op, row } = spec(tool, a);
  const { vault, abs, rel } = await locate(vaults, a.path, a.vault);
  await requireRepo(vault);
  return withVaultLock(vault, async () => {
    const first = await readText(abs, rel);
    if (!isChecklist(first)) throw new VaultError(`${a.path} is not a checklist`);
    if (applyOp(op, first) === first) return { path: rel, committed: false, snapshot: false, changed: false };
    const { committed: snapshot } = await snapshotIfDirty(vault, rel);
    const read = async () => {
      const text = await readText(abs, rel);
      await hooks.afterRead?.();
      return text;
    };
    let before = await read();
    let after = applyOp(op, before);
    for (let attempt = 0; ; attempt++) {
      const now = await read();
      if (now === before) break;
      if (attempt > 0) throw new VaultError(`${a.path} changed while editing; retry`);
      before = now;
      after = applyOp(op, before);
    }
    if (after === before) return { path: rel, committed: false, snapshot, changed: false };
    checkSize(after);
    const db = openDb();
    try {
      logRow(db, vault, rel, row(before, stemOf(rel)));
    } finally {
      db.close();
    }
    if ((await readText(abs, rel)) !== before) throw new VaultError(`${a.path} changed while editing; retry`);
    await writeFile(abs, after);
    return { ...(await commit(vault, rel, tool, snapshot)), changed: true };
  });
}

/** Create checklists/<slug>.md (-2, -3 on a clash) and log an added row. */
export async function createChecklist(vaults: Vault[], title: string, sections: string[] = [], vaultName?: string): Promise<WriteResult> {
  const vault = pickVault(vaults, vaultName);
  if (!flatten(title)) throw new VaultError("Title is empty");
  const text = createChecklistText(title, sections);
  checkSize(text);
  await requireRepo(vault);
  const slug = slugify(title, "checklist");
  return withVaultLock(vault, async () => {
    let rel = join("checklists", `${slug}.md`);
    for (let n = 2; await stat(join(vault.path, rel)).then(() => true, () => false); n++) rel = join("checklists", `${slug}-${n}.md`);
    await mkdir(dirname(join(vault.path, rel)), { recursive: true });
    const db = openDb();
    try {
      logRow(db, vault, rel, { section: null, item: null, old_text: null, action: "added" });
    } finally {
      db.close();
    }
    await writeFile(join(vault.path, rel), text, { flag: "wx" });
    return commit(vault, rel, "create", false);
  });
}

/** Title, sections and items of one checklist file. */
export async function getChecklist(vaults: Vault[], input: string, vaultName?: string): Promise<Checklist> {
  const { abs, rel } = await locate(vaults, input, vaultName);
  const text = await readText(abs, rel);
  if (!isChecklist(text)) throw new VaultError(`${input} is not a checklist`);
  return parseChecklist(text, stemOf(rel));
}

/** Checklists in a vault, newest modified first, with done and total item counts. */
export async function listChecklists(vaults: Vault[], vaultName?: string): Promise<{ path: string; title: string; done: number; total: number }[]> {
  const vault = pickVault(vaults, vaultName);
  const found: { path: string; title: string; done: number; total: number; mtime: number }[] = [];
  for (const rel of (await walk(vault.path)).filter((r) => r.toLowerCase().endsWith(".md"))) {
    const abs = join(vault.path, rel);
    const handle = await open(abs, "r");
    let head: string;
    try {
      const buf = Buffer.alloc(4096);
      const { bytesRead } = await handle.read(buf, 0, 4096, 0);
      head = buf.subarray(0, bytesRead).toString("utf8");
    } finally {
      await handle.close();
    }
    if (!isChecklist(head)) continue;
    let text: string;
    try {
      text = utf8.decode(await readFile(abs));
    } catch {
      continue;
    }
    const parsed = parseChecklist(text, stemOf(rel));
    const items = parsed.sections.flatMap((s) => s.items);
    found.push({ path: posix(rel), title: parsed.title, done: items.filter((i) => i.checked).length, total: items.length, mtime: (await stat(abs)).mtimeMs });
  }
  return found.sort((x, y) => y.mtime - x.mtime).map(({ mtime: _, ...rest }) => rest);
}
