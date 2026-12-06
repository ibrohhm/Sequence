# Sidebar bookmarks

## Intent

Some files get reopened again and again. Recent only keeps the last few and drops them as other files are opened. Let the user pin files so they stay at the top of the sidebar.

## Goals

- Right-click a file in the sidebar: "Add Bookmark" / "Remove Bookmark". Files only, not folders.
- A "Bookmarks" section between the Jump to file field and Recent, in the order bookmarked, hidden when empty. Rows are the same file rows as Recent (file-type icon); click opens the file.
- A bookmarked file is not also listed in Recent.
- The open file still shows in Bookmarks (unlike Recent).
- Bookmarks follow renames and moves done in the sidebar (file or a parent folder); deleting the file drops it.
- Per vault, saved in UserDefaults `bookmarks` (`[vault root path: [file path]]`), like `recentFiles`.

## Non-goals

- Bookmarks inside a file (headings, lines), text highlights.
- Reordering by drag, a cap, a header star button, storing bookmarks in the vault folder.

## Approaches

1. **Per-vault path list in UserDefaults, like `RecentFiles` (picked).** Small, matches existing code, nothing written into the vault.
2. A file in the vault (e.g. `.sequence/bookmarks.json`). Rejected: adds a file to the user's notes and git.
3. Extended attributes / Finder tags on the files. Rejected: lost on git checkout and some syncs, harder to read.

## Calls made (builder's, approved by the user with the design)

- Rows keep the file-type icon rather than a bookmark icon, so a row reads the same in every section; the section label carries the meaning.
- No cap; files renamed or moved outside the app simply stop showing (filtered against the tree), like Recent.
