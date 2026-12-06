# Diagram style setting

## Intent

PlantUML's stock look (lavender boxes, heavy black `alt` frame, repeated footer participants) reads as plain next to the docs-style markdown pages. Let the user pick a house style for every diagram from Settings.

## Goals

- Settings > General > Appearance gets a "Diagram style" picker with four options: **Default** (stock PlantUML), **Calm**, **Pastel**, **Bold**. Mockup: `~/personal/figcraft/sequence.figcraft` frame **33 · PlantUML style options** (real renders of each).
- The chosen style applies everywhere a diagram is drawn: diagram viewer, diagrams in markdown preview, Copy Image, Export SVG/PNG, PDF export.
- A `skinparam` (or `<style>`) written in a diagram file still wins over the chosen style.
- Changing the setting re-renders the open diagram or markdown page.

## Non-goals

- Dark-mode diagram styles: diagrams stay on their white card in both themes.
- Per-file or per-vault styles, a custom style editor.
- Writing the style into `.puml` files.

## Anti-goals

- Error messages pointing at the wrong line.
- Exports that look different from the preview.

## Approaches

1. **`-config` style file (picked).** The app writes the chosen style's lines to a file and passes `-config <file>` to PlantUML (live `-pipe` session and one-shot PNG export). Checked on the bundled 1.2026.9: style applies, error line numbers stay correct, file `skinparam` overrides it. Cost: changing the style restarts the pipe process once.
2. Prepend style lines to the source. Rejected: error line numbers shift by ~40 unless corrected.
3. Restyle the SVG with CSS. Rejected: cannot hide the footbox or change shapes; PNG export stays stock.

## Design

- `DiagramStyle` enum in StudioCore (`default`, `calm`, `pastel`, `bold`) with a `config: String?` (nil for `default`) holding the skinparam lines from frame 33: Helvetica Neue 13pt, `hide footbox`, left-aligned messages, no shadows (Bold: shadows), plus per-style colours for participants, actors, databases, queues, arrows, lifelines, groups (`alt`/`loop`), notes and dividers.
- `PlantUMLRenderer` and `exportPNG` take the style; when it has a config, the app writes it to a file in Application Support and adds `-config <path>` to the Java arguments. The live session restarts when the style differs from the one it started with.
- Setting stored in `@AppStorage("diagramStyle")`; **new installs start on Default** so nothing changes until the user picks (builder's call, flagged for the user).
- Picker is a row in the existing Appearance group, matching the Theme row's look; each option shows its name only.

## Left to the builder

- Exact colour values (start from frame 33's renders), file location for the config, how AppModel passes the style to the renderer.
- Tests: `DiagramStyle.default.config == nil`; every other style's config contains `hide footbox`; renderer arguments include `-config` only for non-default styles.
- Docs: `docs/features/diagrams.md` and `docs/features/shell.md` (settings), bump `VERSION` minor.
