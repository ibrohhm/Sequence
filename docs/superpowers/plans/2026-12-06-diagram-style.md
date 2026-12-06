# Diagram Style Setting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Settings picker (Default / Calm / Pastel / Bold) that restyles every PlantUML render through a `-config` file.

**Architecture:** `DiagramStyle` (StudioCore) owns each style's skinparam text and writes it to a config file. `PlantUMLRenderer.render` and `exportPNG` take an optional config URL and pass `-config <path>`; the pipe session restarts when the config changes. `AppModel` reads `diagramStyle` from UserDefaults, passes the URL, and re-renders when the setting changes.

**Tech Stack:** Swift, SwiftUI, Swift Testing, PlantUML 1.2026.9 (bundled).

**Spec:** `docs/superpowers/specs/2026-12-06-diagram-style-design.md`

## Global Constraints

- Setting key `diagramStyle`; raw values `default`, `calm`, `pastel`, `bold`; titles "Default", "Calm", "Pastel", "Bold"; unknown/missing = Default.
- Default passes no `-config` (stock PlantUML, unchanged behaviour).
- Colours are the frame 33 values (scratch renders: calm/pastel/bold `.puml` preambles), minus `skinparam dpi` and the removed `ParticipantPadding`.
- Renderer stays one serialized `-pipe` process; keep `analyze` and `PLANTUML_SECURITY_PROFILE=LEGACY`.
- `./test.sh` before commit; `VERSION` 1.61.0 → 1.62.0; update `docs/features/diagrams.md` and `vaults.md` (Settings window).

## Review Focus

- Switching style while a diagram is open: next render uses the new style (session restart), no stale SVG. → Task 2 test `restartsSessionWhenConfigChanges`.
- A diagram's own `skinparam` beats the style. → Task 2 test `fileSkinparamOverridesConfig`.
- Error line numbers unchanged with a style on. → Task 2 test `errorLineIgnoresConfig`.
- Config file missing/deleted after start: rewrite before each render rather than crash. → Task 1 `writeConfig` is idempotent and called per render.
- PNG export uses the same style. → Task 2 test `exportPNGUsesConfig`.

---

### Task 1: `DiagramStyle`

**Files:** Create `Sources/StudioCore/DiagramStyle.swift`; Test `Tests/StudioCoreTests/DiagramStyleTests.swift`

**Interfaces — Produces:**
- `public enum DiagramStyle: String, CaseIterable, Sendable { case standard = "default", calm, pastel, bold }`
- `init(stored: String?)`, `var title: String`, `var config: String?`
- `func writeConfig(in directory: URL) throws -> URL?` — nil for `.standard`; else writes `diagram-style-<raw>.config`, returns its URL.

- [ ] Tests: `init(stored:)` maps unknown/nil to `.standard`; `.standard.config == nil`; each other style's config contains `hide footbox` and `skinparam defaultFontName`; `writeConfig` returns nil for standard, writes readable file with `config` text for calm, and overwrites on a second call.
- [ ] Run `./test.sh` → fails (no type). Implement. Run → passes.

### Task 2: Renderer `-config`

**Files:** Modify `Sources/StudioCore/PlantUMLRenderer.swift`; Test `Tests/StudioCoreTests/PlantUMLRendererTests.swift`

**Interfaces — Produces:** `render(_ source: String, baseDirectory: URL, config: URL? = nil) async -> RenderResult`; `exportPNG(source:baseDirectory:javaURL:jarURL:dotURL:config: URL? = nil)`. `PipeSession` keeps its `config`; `currentSession` reuses only when base and config match.

- [ ] Tests (calm config from Task 1 in a temp dir): note diagram renders with `#FFF8F1`; with `skinparam NoteBackgroundColor #00FF00` in source → `#0F0`; render default then calm on same renderer → second SVG has `#FFF8F1` (`restartsSessionWhenConfigChanges`); syntax error on line 3 reports `line 3` (`errorLineIgnoresConfig`); `exportPNG` with calm config returns PNG data different from without (`exportPNGUsesConfig`).
- [ ] Run → fail. Add `["-config", path]` before the existing extra args. Run → pass.

### Task 3: App wiring, Settings, docs

**Files:** Modify `App/Model/AppModel.swift`, `App/Settings/SettingsView.swift`, `docs/features/diagrams.md`, `docs/features/vaults.md`, `VERSION`.

- [ ] `AppModel`: stored `diagramStyle` read in `init`; defaults sink re-renders (`scheduleRender(debounce: false)`) when it changes; `styleConfig()` writes via `DiagramStyle.writeConfig(in: Application Support/Sequence)`; pass to both `render` calls and `exportPNG`.
- [ ] Settings > General > Appearance: "Diagram style" row with detail "How PlantUML diagrams look everywhere, including exports. A skinparam in the file still wins."; four text segment buttons styled like the theme buttons.
- [ ] Docs + VERSION 1.62.0; `./test.sh`; quit, `./build-app.sh`, open. UI unverified (no screenshots).
