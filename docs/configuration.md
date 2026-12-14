# Configuration and Data Sources

Where the editor gets its data from, and every setting it persists.

## 1. Project layout

```
Deck-Editor/
├── project.godot            Godot 4.6 project (GL Compatibility renderer)
├── scenes/
│   ├── DeckEditor.tscn      MAIN SCENE - the whole editor
│   └── reusable_components/
│       ├── search_box.tscn    card search filters (docked + popup copy)
│       ├── card_preview.tscn  left preview pane (image, badges, texts)
│       ├── deck_card.tscn     one card slot (grid + list mode)
│       ├── Deck.tscn          deck panels area
│       └── deck_card_list_mode.tscn
├── gdscripts/               all scripts (see AGENT/CODEBASE_MAP.md)
├── assets/
│   ├── themes/              UI themes (docs: themes.md)
│   ├── wallpapers/          background wallpapers (docs: wallpapers.md)
│   └── audio/               music / sfx files
├── cdb/                     card databases - EVERY *.cdb file here is
│   │                       loaded and merged, whatever its name and
│   │                       however many there are
│   ├── cards.cdb            main (OCG/TCG) card database
│   └── cards-rush.cdb       Rush duel database
├── deck/                    bundled .ydk example decks (copied to user dir)
├── lflist.conf              ban lists
├── addons/godot-sqlite/     SQLite binding (GDSQLite)
├── docs/                    this documentation
├── AGENTS.md + AGENT/       AI agent workspace (code map, specs, rules)
└── _external_knowledge/     reference notes
```

Every asset folder also carries a `_.md` file describing its contents.

## 2. Card database (cdb)

- At startup the editor scans the cdb folders and loads EVERY `.cdb`
  file it finds - **the file names do not matter, and there is no
  practical limit on how many**:
  1. `cdb/` in the project folder
  2. `user://cdb/` (per-user extras; on file-name conflicts the project
     folder wins)
- Every file must use the standard ygopro cdb structure: `datas`
  (id, ot, alias, setcode, type, atk, def, level, race, attribute,
  category) and `texts` (id, name, desc, str1..str16) tables.
  - The column ORDER inside the tables may differ - the merge selects
    columns BY NAME.
  - Extra columns are ignored; missing `str` columns are simply left
    empty.
  - Files with a different structure (or corrupt files) are skipped
    with a console warning - they never break the editor.
- Instead of attaching every file at once (SQLite allows at most 10
  attached databases), all sources are MERGED into one unified
  database: `user://cdb_cache/merged.cdb` (each file is attached
  alone, copied in, detached - so any number of files merges).
- The merge result is CACHED: after the first start it is only
  rebuilt when a `.cdb` file is added, removed, changed - or could
  not be read last time (it is retried automatically on the next
  start). The console prints `cdb: merged N/M databases` after a
  rebuild and `cdb: merged cache up to date` when the cache is
  reused.
- `cards.cdb` (from either folder) is merged FIRST; if another file
  redefines a card id that already exists, the `cards.cdb` version
  wins.
- Two views unify the merged data for all queries:
  - `all_datas` - all card data
  - `all_texts` - all card texts
- All cards are preloaded into memory at startup (CardDatabase
  autoload) so lookups during browsing are dictionary reads.
- To update card data: add / replace / remove `.cdb` files freely and
  restart the editor - new cards become searchable immediately.

## 3. Ban lists (lflist.conf)

- Loaded from `user://lflist.conf` (user override) if present, otherwise
  the bundled `res://lflist.conf`.
- Both common formats are parsed:
  - Classic: `[Section Name]` header + `!id count` entries
  - Fork:    `!Section Name` header + `id count --card name` entries
- Each section becomes one selectable ban list in the ban list menu
  (funnel icon in the deck / search status bar). The selection persists
  (`ban_list` setting) and drives:
  - the search ban filter (Banned / Limited / Semi-Limited tri-states)
  - deck building limits (max copies per card, forbidden cards cannot
    be added; alternate artworks share the limit of their base card via
    the cdb `alias` field)

## 4. Card images (pics folder)

- Resolved in this order:
  1. the explicit setting (header **Images** button / `pics_path`)
  2. `user://pics`, then `res://pics`
  3. `pics`, `Images` or `images` next to the executable (exported builds)
- Files are named `<card id>.jpg` (fallback `<card id>.png`).
- Missing images show the theme's card cover
  (`assets/themes/<theme>/textures/card_covers/cover.jpg`).
- Thumbnails load asynchronously (background threads, LRU-cached); the
  preview pane and the visible grid range are prioritized.

## 5. Decks (.ydk)

- Decks are read / written in the standard YGOPRO `.ydk` format:
  `#main`, `#extra`, `#side` sections with one card id per line.
- The deck folder: `user://decks` if it exists, otherwise the bundled
  `res://deck` (the example decks are copied to the user folder on first
  run). Save As / Rename sanitize names and keep the `.ydk` extension.

## 6. Persisted settings (user://settings.cfg)

Plain `key=value` lines; edit manually only while the editor is closed.

| Key                     | Meaning                                            | Values / default          |
|-------------------------|----------------------------------------------------|---------------------------|
| `theme`                 | active UI theme folder name                        | `default`                 |
| `wallpaper`             | active wallpaper folder name                       | first found / `None`      |
| `wallpaper_dim`         | dark overlay over the wallpaper                    | 0.0 - 0.85, default 0.35  |
| `music_enabled`         | background music on / off                          | 1 / 0                     |
| `music_track`           | selected music track                               | built-in ambient          |
| `music_volume`          | music volume                                       | 0.0 - 1.0                 |
| `sfx_enabled`           | interface sounds on / off                          | 1 / 0                     |
| `sfx_volume`            | interface sounds volume                            | 0.0 - 1.0                 |
| `search_box_mode`       | search box mode                                    | 0 = panel, 1 = popup      |
| `splitters_locked`      | lock the sliding splitters                         | 1 / 0                     |
| `ui_card_scale`         | card thumbnail scale                               | 0.5 - 2.0, default 1.0    |
| `ui_preview_icons_scale`| preview badges / numbers scale                     | 0.5 - 3.0, default 1.0    |
| `ui_preview_text_size`  | preview text font size                             | 8 - 48, default 18        |
| `ban_list`              | active ban list section name                       | "" (none)                 |
| `deck_layout`           | deck area layout mode                              | tabs / combined zones     |
| `pics_path`             | explicit card images folder                        | "" = auto-detect          |

## 7. Audio files

- Music: drop `.ogg` / `.mp3` / `.wav` into `assets/audio/music/`
  (or `user://audio/music/`). They appear in Settings -> Audio.
  Every music track loops automatically (background music never
  stops), whatever the file's own loop settings.
- Interface sounds: `assets/audio/sfx/` (or `user://audio/sfx/`) can
  override the built-in click / hover / add / remove / focus sounds by
  file name stem.

## 8. Autoloads (project.godot)

| Autoload                | Script                            | Role                              |
|-------------------------|-----------------------------------|-----------------------------------|
| `AppSettings`           | gdscripts/app_settings.gd         | persisted settings, pics folder   |
| `ThemeManager`          | gdscripts/theme_manager.gd        | theme registry + texture lookup   |
| `WallpaperManager`      | gdscripts/wallpaper_manager.gd    | background layer + registry       |
| `AudioManager`          | gdscripts/audio_manager.gd        | music + interface sounds          |
| `CardDatabase`          | gdscripts/search/CardDatabase.gd  | cdb access + card cache           |
| `CardThumbnailLoader`   | gdscripts/deck_card/ThumbnailLoader.gd | async card image loading     |
| `CardAsyncThumbnailLoader` | gdscripts/deck_card/AsyncThumbnailLoader.gd | async image loading (worker pool) |
| `YdkParser`             | gdscripts/ydk_parser.gd           | .ydk load / save / list           |
| `BanListManager`        | gdscripts/ban_list_manager.gd     | lflist parsing + limit lookups    |
