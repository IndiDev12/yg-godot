# AGENTS.md

Entry point for AI agents (and humans in a hurry) working on THIS project.
The standard-convention name of this file is `AGENTS.md` - most coding
agents look for it automatically at the repository root.

## What this project is

A YGOPRO card deck editor built with **Godot 4.6** (App UI, GL
Compatibility renderer, GDScript). Single main scene
`scenes/DeckEditor.tscn`; SQLite (`addons/godot-sqlite`) reads the bundled
ygopro `cdb` card databases. NOT a web project - no Next.js, no npm.

## Read this first (in order)

1. `AGENT/README.md` - what lives in the agent workspace
2. `AGENT/CODEBASE_MAP.md` - which files to read for which task
   (so you never have to read the whole project)
3. `AGENT/FLOW-AND-TWEEN-ORDER.md` - THE binding pipeline map, distilled
   from the round-history defect analysis: the general flow mechanism
   (engine events -> state -> presentation instructions -> ORDERED tween
   animations on the 3D meshes), THE ORDER OF PLAY (stages 0-8), how
   order & tweens apply to one card / a bunch of cards at event tween,
   and the never-again list. Read it BEFORE touching any tween, list,
   shuffle, or mesh-transition code; if code and this file disagree,
   the code is wrong.
4. `AGENT/RULES.md` - binding project rules (behavior + code rules)
5. `AGENT/SPECIFICATIONS.md` - specification of every established feature
6. `AGENT/CHECKPOINT.md` - what is established, what is next, what needs
   checking right now

User-facing documentation lives in `docs/` (usage, configuration, themes,
wallpapers) - `AGENT/` files reference it instead of duplicating it.

## The 10 rules that matter most

1. Ban-list filters are applied IN MEMORY (`SearchBox._filter_ban_states`),
   never as SQL - SQL id chains froze the editor for minutes.
2. The CardPreview panel's `self_modulate` alpha is ALWAYS 0; the preview
   properties badges' alpha is ALWAYS 1 - fixed rules, not themeable.
3. The popup search mode has an exact spec (see
   `AGENT/SPECIFICATIONS.md` section "Search box popup mode") - follow it
   to the letter when touching it.
4. Wallpapers: a real `wallpaper.tscn` UI scene is the preferred form; a
   `wallpaper.cfg` is only a guide and must keep supporting all five
   content types (scene / panel / image / video / shader).
5. `CustomSplitContainer` must keep its full Godot 3.x behavior (draggable
   bars, hover highlight, minimum-size clamping, ratio persistence).
6. The card preview flip animation always STARTS on the card back cover
   and restarts from the FIRST frame when a new card is hovered mid-flip.
7. The preview card image grows with the preview pane width (aspect
   locked) until it fills the pane; it never shrinks below its base
   120x175 minimum.
8. Never assign `Window.theme` directly - it breaks theme inheritance for
   popup windows (the theme must propagate from the scene root).
9. Every asset folder carries a `_.md` describing its contents; keep them
   updated when asset folders change.
10. When a new spec or rule is agreed, update
    `AGENT/SPECIFICATIONS.md` / `AGENT/RULES.md` and note it in
    `AGENT/CHECKPOINT.md` in the same change.

## Working notes

Per-round scratch notes (feedback transcripts, fix lists, experiments) go
into `AGENT/_temp_md/` - see its `_.md`. Keep `AGENT/CHECKPOINT.md` as the
single source of truth for project state.
