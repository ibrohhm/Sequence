# Slack notes (redesign phase 11)

Mockups: `~/personal/figcraft/sequence.figcraft` frames 17 "Slack · Save as note" (3676 / light 3963) and 18 "Saved Slack note" (3874 / light 4161). This design keeps frame 18's file view and "From Slack" bar. It drops frame 17's dialog and the Claude-written summary.

## Why

The user wants notes for themselves about a Slack thread: a reminder of what they need to remember or do. The note is the user's own text, not a summary of the thread. They see it again when they click the task card. Today a card click does nothing.

## Goals

- Clicking a Slack task card opens that task's note. If the task has no note yet, it creates one and opens it for editing.
- The note is a normal markdown file in the vault that is open, linked to its thread through front matter.
- When a note is open, a "From Slack" bar sits above it, with thread facts and Open thread.
- Cards that have a note show a small note icon.

## Non-goals

- Claude reading the thread or writing the note. No preview, no Summary/Decisions/Participants sections, no "Update note".
- Frame 17's save dialog (title, save to, include checkboxes).
- "Mark the task ★ Important" (needs phase 8).
- Time-based reminders or notifications.
- Notes for Mine tasks (phase 8, unmerged).
- A fixed notes-vault setting. The user decided to use the vault that is open, and accepted the gap below.

## Anti-goals

- Losing a note's link to its task when the user renames or moves the file inside the vault.
- Creating a second note for a task that already has one in the open vault.
- Writing anything into the Slack database for this feature (schema stays v6; avoids clashing with `feat/mine-tasks`' v7).

## Approaches

- A. A task detail panel (frame 09) with a Notes field stored in the database, built after merging `feat/mine-tasks`. Rejected for now: needs the phase 8 merge first.
- B. A Slack-only panel on `main` with notes in a new DB column. Rejected: a schema v7 here would clash with `feat/mine-tasks`' v7, and phase 8b would build a second panel.
- **C. Notes as markdown files in the vault (chosen by the user).** Searchable, visible to the vault MCP tools, editable like any note. Cost: a note lives in one vault. Clicking the task while another vault is open will not find it and will create a new note there (accepted by the user).

## Behaviour

### The note file

- Front matter at the top, then a title heading:
  ```
  ---
  slack: <task permalink>
  task: <number>
  replies: <task.replies at creation, omitted when unknown>
  ---
  # <title>

  ```
- Title: the task's `summary` if set, else the first line of `snippet`, else "Slack thread"; trimmed to one line.
- Path: `<vault root>/slack-notes/<number>-<slug>.md` (slug from the title: lowercase, a–z/0–9 joined by `-`, at most 50 characters; no number → no `<number>-` prefix). Creates `slack-notes/` if missing. Uses `LibraryOperations.uniqueName` on collision.
- The markdown preview already strips front matter (`MarkdownPreparer`).

### Finding a task's note

- A note belongs to a task when its front matter's `slack:` value parses (`SlackLink.parse`) to the same channel ID and thread ts as the task's permalink. The match is on that pair, not the exact URL string, so a different form of the same link still matches.
- The finder scans every `.md` file in the open vault (via `LibraryScanner`, which skips hidden files). It reads only the front matter, meaning the first lines up to the closing `---`, capped at 4 KB per file. Result: a map from (channel, thread) to file URL. When two files claim the same thread, the one modified most recently wins.
- Built off the main thread when the Tasks page appears and after a note is created. A file created by hand while the page is open shows its icon next time the page appears (left as is; the 3 s DB poll does not rescan files).

### Clicking a card

- Applies everywhere a task shows: board cards, list cards and Archived rows (builder's call from review); each gets the note icon too.
- Before creating, the click rebuilds the index off the main thread (builder's call from review), so a note made while the page was open (by hand or by the vault MCP tools) is found and no duplicate is made.
- A click on the card body (not on its buttons, menu, or a drag) opens the note: it leaves Tasks and selects the file, which opens it in the normal file view.
- No note yet: the click creates the file as above, selects it, and opens it in Split mode (`ViewMode.editPreview`, builder's call from review, so the bar shows while writing) with the caret at the end.
- No vault open in the window: notice "Open a vault to keep notes." and nothing else happens.
- The pointer stays a hand over a card (already the case).
- Cards with a note show an outlined note icon (SF Symbol `note.text`, muted) in the footer, next to the number. Help text: "Has a note".

### The "From Slack" bar (frame 18)

- Shown above the markdown content in Read and Split modes (not plain Edit) for any `.md` file whose front matter has a parsable `slack:` link.
- Contents: `#` glyph, "From Slack · #<channel> · Task #<number>", an "N new" attention chip with a muted "since you last opened this note" when N > 0, and an **Open thread ↗** button that opens the permalink.
- **N new (user's choice: since last opened).** Baseline = the replies count saved when the note was last opened (UserDefaults `slackNoteSeenReplies`, a dictionary keyed `<channel>/<thread>`), else front matter `replies`, else no chip. N = task's current `replies` − baseline. When a note is opened (selected), the bar computes N for that viewing, then saves the current `replies` as the new baseline, so the next open starts from zero. The note file is never rewritten for this.
- The task data comes from the Slack DB: any tag, archived included, matched by channel/thread. When no task matches, the bar shows "From Slack" plus Open thread only. When several tags hold the same thread, use the highest number.
- Styling per frame 18 with `Theme` tokens (rounded bordered strip, 2-new chip in the attention tint).

## Logic in StudioCore (test first)

- `SlackNote` (or similar):
  - `frontMatter(_ text: String) -> [String: String]`: simple `key: value` lines between the opening and closing `---`.
  - `link(in text:) -> SlackLink?`.
  - `fileName(title:number:) -> String` (slug rules).
  - `title(for task: SlackTask) -> String`.
  - `contents(for task:) -> String`: the exact front matter plus heading.
  - `newReplies(baseline:taskReplies:) -> Int?` and the baseline rule (seen value, else front matter, else nil).
  - `index(root: URL) -> [key: URL]`, with the newest-modified rule.
- Tests use temp folders and fixed strings. They cover: a renamed or moved note is still found; a note in a hidden folder is ignored; a file without front matter or with a broken link is ignored; two notes for one thread picks the newest; a slug with emoji or punctuation; a long title is cut at 50; a task with no number.

## Docs

`docs/features/slack-tasks.md` (card click, note icon, notes, bar), `docs/features/editor.md` or `diagrams.md` for the bar if it lives in the markdown view, redesign plan tick for phase 11 with a note on what changed from frames 17/18. VERSION minor per app commit.

## Left to the builder

- Where the bar view lives (`MarkdownPane` wrapper or `MainView`), and how the model passes the matched task in.
- How the card distinguishes a click from a drag (SwiftUI `onTapGesture` with `.draggable` works together).
- Exact spacing per frame 18.
