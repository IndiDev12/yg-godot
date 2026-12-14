# Themes

How the theme system works, how to edit a theme and how to create a new
one. Short version: a theme is a folder with one `*.tres` Theme resource,
an optional `theme.cfg`, and only the textures you want to override.

## 1. Concept

- A theme is a **folder** inside `assets/themes/` (bundled) or
  `user://themes/` (user-added, survives editor updates).
- The folder name is the theme's id; the display name comes from
  `theme.cfg`.
- The folder must contain **exactly one `*.tres` Theme resource**. It is
  applied to the whole editor scene (panels, bars, buttons, menus,
  tooltips, dialogs, scrollbars, splits, text colors) - including popup
  windows, which inherit the scene root theme.
- Every texture the editor can show is looked up relative to the theme
  root as `textures/<subfolder>/<name>.png`. **Missing textures
  automatically fall back to the `default` theme**, so a new theme only
  needs the textures it actually wants to change.
- The registry re-scans the folders every time the Settings dialog opens:
  drop a new theme folder in and it appears in Settings -> Theme with no
  restart. The selection persists (`theme` setting).

```
assets/themes/
├── default/          dark theme - the fallback root for ALL textures
│   ├── new_theme.tres
│   ├── theme.cfg
│   └── textures/...
└── light/            light theme - same structure, light palette
    ├── new_theme.tres
    ├── theme.cfg
    └── textures/...
```

## 2. theme.cfg reference (optional)

```ini
[theme]
name=My Theme         ; display name in Settings (default: folder name)
dark=true             ; brightness hint for the contrast helpers.
                      ; When absent it is auto-detected from the Panel
                      ; background luminance (< 0.5 = dark)
panel_alpha=0.5       ; self_modulate alpha of the deck + search panels
                      ; (how much the wallpaper shines through them)
desc_alpha=0.45       ; self_modulate alpha of the card description panel
```

### Fixed alpha rules (NOT themeable)

Two alphas are **fixed project rules** and cannot be configured per
theme (enforced in `DeckEditor._apply_theme_panelling()`):

1. The **CardPreview panel itself is always fully transparent**
   (`self_modulate` alpha 0) in every theme - only its contents (badges,
   name header, description) show; the wallpaper shines through.
2. The **preview properties badges are always fully opaque** (alpha 1)
   in every theme - the badge icons must stay clearly visible.

### What `dark` drives

All contrast helpers react to it (counter chips, type badge outlines,
tri-state filter buttons, ATK/DEF box, description backdrop, popup window
background, hint texts): dark themes get light text on dark panels, light
themes dark text on light panels. Set it explicitly whenever your panel
background brightness could be misdetected.

## 3. Editing an existing theme

1. Open `assets/themes/<theme>/new_theme.tres` in the Godot editor
   (or edit the styleboxes / colors in the inspector).
2. Adjust `theme.cfg` values if needed.
3. Replace individual textures under `textures/` - keep the exact file
   names (see the reference below).
4. Reload the project (or just reopen Settings) and re-select the theme.

## 4. Creating a new theme

### A. Full theme (recommended)

1. Copy `assets/themes/light/` (or `default/`) to a new folder name,
   e.g. `assets/themes/mytheme/`.
2. Rename / replace the `*.tres` inside - keep exactly one Theme resource
   in the folder. Tweak its panels, buttons, text colors...
3. Edit `theme.cfg`: set `name`, `dark`, `panel_alpha`, `desc_alpha`.
4. Delete every texture you do NOT want to override - the fallback to
   `default` fills the gaps. Restyle the ones you keep.
5. Open Settings -> Theme and pick your theme.

### B. Minimal theme (texture-only overrides)

A folder with just a `.tres` copied from `default` and, say, a single
`textures/card_covers/cover.jpg` is a valid theme: everything else falls
back. Useful for quick card-back / icon reskins.

### C. User themes (no project access)

Copy the folder into `user://themes/` (next to the exported game's user
data) instead of `assets/themes/`. Same rules, picked up automatically.

## 5. Texture reference

All paths relative to the theme root. `default` ships all of them; other
themes override freely.

| Folder                              | Used for                                        |
|-------------------------------------|-------------------------------------------------|
| `textures/attributes/`              | spell / trap / monster attribute icons (`dark.png`, `divine.png`, `earth.png`, `fire.png`, `light.png`, `water.png`, `wind.png`, `spell.png`, `trap.png`) |
| `textures/card_covers/`             | `cover.jpg` - card back (flip animation start) and missing-image placeholder |
| `textures/counters/`                | duel counter icons (not used by the editor UI yet) |
| `textures/game_icons/`              | in-game icons (atk / def / link / tribute ...)  |
| `textures/icons/`                   | toolbar + status bar UI icons (`grid.png`, `format-list-text.png`, `table-pivot.png`, `table-row.png`, `table-row-height.png`, `table-row-plus-after.png`, `table.png`, `pencil-box.png`, `delete-outline.png`, `checkbox-marked.png`, `clipboard-check-multiple.png`) |
| `textures/level_rank_pendulum_links/` | level / rank stars, pendulum scale, link arrows (`level.png`, `rank.png`, `pendulum_scale.png`, `tl|t|tr|l|r|bl|b|br.png` + `_active.png` variants) |
| `textures/monster_card_subtype/`    | monster subtypes (tuner, union, toon, spirit, gemini, flip, special-sumon, and combinations) |
| `textures/monster_card_type/`       | card type badges (normal, effect, ritual, fusion, synchro, xyz, link, token + `_p` pendulum variants, spell, trap) |
| `textures/monster_types/`           | monster races (warrior, dragon, spellcaster, ... incl. hyphenated names like `beast-warrior.png`) |
| `textures/spell_trap_types/`        | spell / trap properties (continuous, counter, equip, field, quick-play, ritual) |

Texture lookup helper: `ThemeManager.get_texture("textures/<path>")`
(fallback built in) and `ThemeManager.get_icon("icon-name")`.

## 6. Rules recap

1. Exactly one `*.tres` Theme resource per theme folder.
2. Keep the `textures/` subfolder and file names identical between
   themes - the fallback matches by path.
3. `panel_alpha` / `desc_alpha` are themeable; the CardPreview panel
   alpha (always 0) and badges alpha (always 1) are not.
4. Never assign `Window.theme` directly anywhere - an explicit theme on a
   Window breaks inheritance and the window falls back to Godot's gray
   palette (the theme must propagate from the scene root).
