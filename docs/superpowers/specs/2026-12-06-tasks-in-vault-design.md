# Slack tasks in the vault

## Intent

Files and checklists live in the vault as markdown; Slack tasks live only in the SQLite database (`slack-tasks.db`: `tasks`, `tags`). The user wants tasks in the vault too, as readable markdown that follows the vault like the other two features.

## Goals

- Each vault has a `tasks/` folder with **one `.md` file per tag**. The file's front matter holds the tag's settings; its body holds the tag's tasks.
- The list of tags is the set of tag files in `tasks/`. Adding a tag adds a file; deleting a tag deletes its file (to the Trash).
- **Tasks follow the vault**: the Tasks page shows the open vault's tags and tasks; switching vault switches the board.
- The `tasks` and `tags` tables are dropped after migration. `checklist_edits` stays (Claude's checklist change log, not task data).
- The Slack sync skill, the MCP tools (`list_slack_tags`, `get_slack_task`, `upsert_slack_task`), onboarding's tag creation, and the Slack note links keep working against the files.
- The user can edit tag files by hand. The app, MCP and sync change only the lines they own and never drop text they do not understand.

## Non-goals

- One file per task. Per-vault tag settings shared across vaults.
- Changing what the Tasks page looks like or how tasks are grouped and shown.
- Moving Slack notes (`slack-notes/`): they stay as they are, still linked by channel and thread in their front matter.

## Anti-goals

- Losing a task, a status, a summary or hand-written text during migration or a sync.
- A sync that rewrites a whole file and wipes edits made in the editor meanwhile.
- Duplicate task numbers within a vault.

## Approaches

1. **Full move, one file per tag, settings in front matter (picked by the user).** Everything readable and in git; the database keeps only the checklist log.
2. Split: Slack data (reply counts, reactions, snippets) stays in the database as a rebuildable cache; only user-owned fields go in the files. Less churn on sync, but two places to look. Not picked.
3. One file per task. Rejected by the user: too many files.
4. Tag settings in one `tasks/tags.md`. Rejected: two files to keep in step on every tag add or remove.

## Decided

- **Which vault:** per vault (the user's choice). The MCP tools and the sync skill take an optional `vault` (name or id, as the checklist tools do); without it they use the vault the app last had open.
- **Migration:** once, on first launch of the new version, the existing 57 tasks and 6 tags are written to `plantuml-flows/tasks/` (the work vault). The database is backed up first (`slack-tasks.db.bak-<date>`), then `tasks` and `tags` are dropped. If any write fails, nothing is dropped.
- **Empty vault:** a vault without `tasks/` shows an empty Tasks page with a "Create Queue and Saved" button that writes the two built-in tag files. No files are created silently.
- **Numbers** (`#42`) are unique within a vault: new number = highest number across that vault's tag files + 1.
- **A thread in two tags** is two tasks in two files, as today (the key stays tag + channel + thread).
- **Tag file front matter** (the user's choice):
  ```
  ---
  tag: Ticket Oncall
  kind: board            # board | list
  slack_list: none       # none | todo | saved
  reactions: ticket      # comma-separated emoji names
  columns: Todo, In progress, Blocked, Done
  position: 2
  builtin: false
  ---
  ```
  The tag id is the file name stem (`ticket-oncall.md` → `ticket-oncall`).

- **No git commits for task files** (the user's choice). The app, the MCP task tools and the sync only write `tasks/*.md`; changes stay in the working tree for the user to commit. Task tools do not require a git repo. Topic and checklist MCP writes keep their commit rule (out of scope). A "commit all vault changes" button is a possible later feature, not part of this design.
- **No orphans today:** all 57 tasks belong to `saved` (43), `todo` (10), `ticket-oncall` (2), `maria` (2); `multiplier` and `escalation` are empty. If migration ever meets a task whose tag row is missing, it still writes it, to `tasks/<tag id>.md` with default list settings.
- **Tag ids and file names are kept:** `todo.md` (name "Queue", built-in, `slack_list: todo`), `saved.md` (built-in), `ticket-oncall.md`, `maria.md`, `multiplier.md`, `escalation.md`. The empty-vault button writes `todo.md` ("Queue") and `saved.md`. New tags get a slug of their name as file stem (`-2` on a clash).
- **Migration target:** the vault registered as `plantuml-flows` in `vaults.json`, found by its id `4449187C-70AF-4702-B7D4-F734FE5217D1`. If it is missing or its folder is gone, skip migration, keep the tables, show a notice, retry on the next launch.
- **Default vault for MCP and the skill:** the app writes the open vault's id to `vaults.json` as `lastOpened` whenever the open vault changes; `list_slack_tags`, `get_slack_task` and `upsert_slack_task` use it when `vault` is omitted, else fail with "Open a vault in Sequence or pass vault".
- **Task identity in a hand-edited file:** a block whose `- channel:` or `- thread:` line is missing or unreadable is shown as-is (read-only) and never rewritten; when two blocks share tag + channel + thread, the first wins and later ones are shown as-is.
- **Tag files are normal files:** visible in the sidebar and to topic tools.
- **Unknown status:** a `status:` not in the tag's `columns` is kept as written and the card shows in the first column.

## Task format (proposal, builder may refine)

Each task is a `##` block, ordered by number:

```
## #42 Refund stuck e-wallet payment
- link: https://…slack.com/archives/C01/p1733…
- channel: C01 #payments
- thread: 1733480000.123400
- status: In progress
- archived: false
- tagged: 2026-12-01T03:00:00Z
- synced: 2026-12-05T08:00:00Z
- replies: 12 (at tag 9, summary at 11)
- last reply: 2026-12-05T07:55:00Z
- reactions: ticket, eyes

> snippet text, one line

Summary: …
Next: …

<anything else the user writes here is kept>
```

Rules: field lines (`- key: value`) right under the heading are owned by the app; the `>` snippet line, `Summary:` and `Next:` lines are owned by the sync; every other line in the block belongs to the user and is never rewritten or removed. The heading title is the snippet's first line, shortened; the user may rename it.

## Constraints

- Writers: the app (status, archive, add by link, tag edits), the MCP server (sync upserts), the user's editor. Edits are line-level against the current file text, read just before writing, like checklist edits (`Checklist.apply`), with the same line-ending and final-newline rules. A Swift and a TypeScript implementation share fixtures, as checklists do.
- The board must refresh when a tag file changes on disk (it polls `dataVersion` today; replace with the vault watcher or file modification dates).
- `SlackTaskStore` keeps the `checklist_edits` table and `defaultPath()`; the task and tag APIs move to a new vault-based store with the same operations: tags, saveTag, deleteTag, moveTag, tasks(tag:), tasks(tags:), setStatus, setArchived, add(link:tag:), plus upsert for MCP.

## Left to the builder

- Exact parsing of the task block and fixtures; how much of a malformed block to tolerate (a block that cannot be parsed is shown as-is and skipped, never rewritten).
- Where migration code lives and its tests (fixture database → expected files).
- Version bump: major (settings and storage format change), per CLAUDE.md.
- Docs: `slack-tasks.md`, `mcp.md`, `vaults.md`, `CLAUDE.md` layout line, the sync skill.
