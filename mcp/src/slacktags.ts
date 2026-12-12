import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import { TASKS_DIR } from "./paths.ts";
import { parseTaskFile, type TagMeta, type TaskFileContent } from "./taskfile.ts";

export type TagRow = Omit<TagMeta, "position" | "builtin">;

export type TagFile = TaskFileContent & { text: string };

/** Every tag file of the vault with a `tag:` line, ordered by position then id. */
export async function readTagFiles(root: string): Promise<TagFile[]> {
  let names: string[];
  try {
    names = await readdir(join(root, TASKS_DIR));
  } catch {
    return [];
  }
  const files: TagFile[] = [];
  for (const name of names.filter((n) => n.endsWith(".md") && !n.startsWith(".")).sort()) {
    const text = await readFile(join(root, TASKS_DIR, name), "utf8").catch(() => undefined);
    const content = text === undefined ? null : parseTaskFile(text, name.slice(0, -3));
    if (content) files.push({ ...content, text: text! });
  }
  return files.sort((a, b) => a.tag.position - b.tag.position || (a.tag.id < b.tag.id ? -1 : a.tag.id > b.tag.id ? 1 : 0));
}

const row = ({ id, name, kind, slack_list, reactions, columns }: TagMeta): TagRow => ({ id, name, kind, slack_list, reactions, columns });

/** The vault's tags in page order. */
export async function listSlackTags(root: string): Promise<TagRow[]> {
  return (await readTagFiles(root)).map((f) => row(f.tag));
}
