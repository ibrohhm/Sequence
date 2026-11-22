# Redesign plan: apply sequence.figcraft mockups

Source: `~/personal/figcraft/sequence.figcraft` (one page, 33 frames, dark + light pairs).
One session = one phase. Each phase: read feature doc, inspect frame (dark id, light id), apply, build, commit, tick box here.

## Phase order

- [x] **1. Theme tokens** — `App/Theme.swift`. Pull colors/radii/fonts from frames 01 (id 2) + 03 (id 300). Frame bg `#121214`/`#EDEDF0`, border `#2A2A2F`/`#D9D9DE`. Everything else depends on this.
- [x] **2. Shell** — `RootView`, `IconRail`, `PageHeader`, `ChromeButtons`. Rail icons + badge, rounded panel cards, header with title/breadcrumb + Read/Split/Edit + Export. Frames 01/03. Doc: `shell.md`.
- [x] **3. Sidebar** — `SidebarView`. Vault switcher, "Jump to file ⌘P", Recent + Files sections. Frames 01/03. Doc: `sidebar.md`.
- [x] **4. Editor + diagram pane** — `MainView`, `CodeEditor`, `DiagramWebView`. Status bar (render time, Ln/Col, ⌘S), zoom + Copy image pill. Frames 01/03. Docs: `editor.md`, `diagrams.md`.
- [x] **5. Tasks · From Slack** — `SlackTasksView`. Frames 02 (5716) / 04 (5905), sync-failed 16 (3251/3620). Restyle only. Doc: `slack-tasks.md`.
- [x] **6. Settings · Slack** — `SettingsView`, `SlackTagsEditorView`. Frames 05 (1494) / 06 (1640). Doc: `vaults.md`.
- [x] **7. Hardening states** — frames 21–24 (6740, 6985, 7189, 7435): long text, sync states, offline, add-field validation. Apply to existing Tasks views. Done: paging, add-field validation, duplicate link, cancel sync, offline, undo archive. Deferred: per-thread failures, read progress, sign-in expired (need sync to report them).

## New features (brainstorm + spec first, ~2 sessions each)

- [ ] **8. Tasks unified + Mine + first run** — frames 20 (5342/5529), 09/10 (2592/2757), 15 (3204/3573). Local "Mine" tasks storage, task detail. Builds on phase 5. Doc: `slack-tasks.md`.
- [x] **9. Home + empty vault** (spec/plan 2026-11-22-home; Mine row, overdue and typed tasks wait for 8a) — frames 07/08 (1814/2274), 14 (3102/3471). Recent files, vault stats. Doc: `shell.md`.
- [x] **10. Onboarding 1–3** (spec/plan 2026-11-22-onboarding) — frames 11–13 (2938/2978/3032 + light 3307/3347/3401). First-run state, vault + Slack setup. Needs phase 9. Doc: `vaults.md`.
- [x] **11. Slack save as note + saved note** (spec/plan 2026-11-22-slack-notes; built as the user's own notes, not Claude summaries; no frame 17 dialog) — frames 17/18 (3676/3874 + light 3963/4161). Doc: `slack-tasks.md`.

## Any time

- [x] App icon — frame 19 (4952), swap `App/Resources/AppIcon.icns`.

## Notes

- UI unverifiable via screenshot here; check each build by eye.
- Inspect frames with `get_node` per subtree, not `inspect_document` deep (4455 layers).
