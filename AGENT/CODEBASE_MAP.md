# Codebase map

Which files to read (and which to skip) for a given task. All paths
relative to the project root. Scripts live in `gdscripts/`, scenes in
`scenes/`.

## Task -> files

### Card search (filters, results, performance)
- `gdscripts/search/SearchBox.gd` - the filter panel controller: wiring,
  query assembly, ban post-filter (`_filter_ban_states`), state
  capture/apply (popup sync)
- `gdscripts/search/SearchConditions.gd` - SQL condition builders
- `gdscripts/search/SearchQueryExecutor.gd` - SQL + per-query cache
- `gdscripts/search/SearchMaps.gd` - all value maps (attributes, races,
  types, ban states, link arrows, compare modes)
- `gdscripts/search/SearchControlUtils.gd` - tri-state / control reading
  helpers
- `gdscripts/search/{Monster,Spell,Trap}SearchCollector.gd` - collect
  filter values from the three tab panels
- `gdscripts/search/SearchVisibility.gd` - tab / checkbox visibility logic
- `gdscripts/search/CardDatabase.gd` - cdb folder scan (every *.cdb
  loads, names and count irrelevant), merge into ONE unified cached
  database (one-at-a-time attach, so no SQLite attach limit),
  all_datas/all_texts views, in-memory card cache (R13)
- `scenes/reusable_components/search_box.tscn` - the filter UI tree

### Search results grid
- `gdscripts/VisualGrid.gd` - virtual scrolling grid (7x12 slots, wheel +
  keyboard navigation, sort, availability darkening, thumbnail range)
- `gdscripts/deck_card/deck_card.gd` + `deck_card/` helpers - one card
  slot (setup, ban/OT tags, hover signal, textures)

### Card preview (left pane)
- `gdscripts/card_preview.gd` - badges, header tint, texts, ATK/DEF,
  description scrolling, theme colors
- `gdscripts/card_preview_texture.gd` - aspect-locked sizing (pane-aware
  cap) + flip reveal animation
- `scenes/reusable_components/card_preview.tscn` - preview UI tree

### Search box popup mode
- `gdscripts/DeckEditor.gd` - `_set_search_box_mode`, `_build_search_popup`,
  `_sync_search_state`, `_update_search_open_button`,
  `_wire_popup_header_drag`, `_style_popup_background`
- plus the SearchBox state capture/apply functions above

### Deck editing (zones, rules, layout)
- `gdscripts/deck_panels_container.gd` - zone container: add/remove,
  deck rules, tabs vs combined layouts, counters
- `gdscripts/deck_card/DeckRules.gd` - copy / zone limits
- `gdscripts/DeckEditHeader.gd` - deck selector + tool buttons
- `gdscripts/ydk_parser.gd` - .ydk load/save/list/rename/delete
- `gdscripts/card_sorter.gd` - sorting keys
- `scenes/DeckEditor.tscn` (deck sections), `scenes/reusable_components/Deck.tscn`

### Root scene wiring / status bars / type counters / modals
- `gdscripts/DeckEditor.gd` - root script: everything that connects the
  subsystems (search grid, status bars, counters, ban menus, sort
  controls, deck file dialogs, settings button, theme panelling,
  splitters lock, card/preview scale settings)

### Splitter container
- `gdscripts/custom_split_container.gd` - CustomSplitContainer (used for
  BOTH nested HSplitContainers; Godot 3.x behavior must be preserved)

### Themes
- `gdscripts/theme_manager.gd` - registry, cfg parsing, texture fallback
- `assets/themes/<name>/new_theme.tres` - the Theme resources
- `assets/themes/_.md` + `docs/themes.md` - structure + authoring guide
- theme REACTIONS in consumers: `_on_theme_changed` handlers
  (DeckEditor.gd, card_preview.gd, settings_dialog.gd, TriStateButton.gd,
  deck_card scripts)

### Wallpapers
- `gdscripts/wallpaper_manager.gd` - registry, layer, five content types,
  dim overlay
- `assets/wallpapers/crimson-glow/` - reference scene wallpaper
- `assets/wallpapers/_.md` + `docs/wallpapers.md`

### Settings
- `gdscripts/app_settings.gd` - persisted key/value store, pics folder
- `gdscripts/settings_dialog.gd` - the settings dialog (sections mirror
  the docs table)
- applied in `DeckEditor.gd` (`_apply_persisted_ui_settings`,
  `_apply_preview_*`, `_apply_card_scale`, `_apply_splitters_locked`)

### Audio
- `gdscripts/audio_manager.gd` - music player (all tracks forced to
  loop, R14) + global interface sounds (auto-hooks every Button
  click/hover)

### Ban lists
- `gdscripts/ban_list_manager.gd` - lflist parsing, limit lookups (alias
  aware), ban_list_changed signal

### Card images (thumbnails)
- `gdscripts/deck_card/ThumbnailLoader.gd` - autoload
  CardThumbnailLoader: background thread, LRU cache, active-range drops
- `gdscripts/deck_card/AsyncThumbnailLoader.gd` - worker-pool loader
  (autoload CardAsyncThumbnailLoader)
- `gdscripts/deck_card/CardImageCache.gd` - legacy res:// loader (unused)

## Scene tree quick reference (scenes/DeckEditor.tscn)

```
Control (DeckEditor.gd)
└── HSplitContainer (CustomSplitContainer)
    ├── CardPreview (card_preview.tscn instance)
    │   └── PreviewContainer
    │       ├── HBoxContainer
    │       │   ├── CardPreviewTexture (card_preview_texture.gd)
    │       │   └── ScrollContainer/CardProperiesBadgesBar
    │       └── CardInfo
    │           ├── HeaderPanel/CardProperties (name, ATK/DEF)
    │           └── CardDescription/ScrollContainer/RichTextLabel
    └── EditorWorkspace (PanelContainer)
        └── HSplitContainer (CustomSplitContainer)
            ├── Deck (Deck.tscn instance)
            │   ├── Header (DeckEditHeader.gd)
            │   └── DeckPanelsContainer (deck_panels_container.gd)
            │       ├── MainDeckCardsGrid ...
            │       └── (extra / side grids)
            └── VBoxContainer
                ├── VSplitContainer (built-in)
                │   ├── Header/SearchBox (search_box.tscn)
                │   └── Search (VisualGrid.gd)
                └── Status (search status bar)
```

Wallpaper layer: inserted at runtime as the FIRST child of the root
Control by WallpaperManager.

## What you do NOT need to read

- `assets/**` texture files and `*.import` files (only their `_.md`
  descriptions and `docs/themes.md`)
- `addons/godot-sqlite/` internals (SQLite binding; treat
  `db.query(sql) -> bool` + `db.query_result` as the API)
- `.godot/` (editor cache), `*.uid` files
- `deck/*.ydk` (sample data), `lflist.conf` (data; format described in
  `docs/configuration.md`)
- `_external_knowledge/`, `gdscripts/deck_grid_test.gd`,
  `scenes/deck_grid_test.gd` (experiments / test scenes)
- Dead code kept for reference: `gdscripts/deck_card/SearchLoadedCards.gd`,
  `gdscripts/deck_card/CardImageCache.gd`,
  `gdscripts/search/PreloadController.gd` (never instantiated),
  `gdscripts/search_cards_panel.gd`, `gdscripts/overlap_hflow.gd`

### Home menu / duel platform (round 12)
- `scenes/Home.tscn` + `gdscripts/home_menu.gd` - the main scene:
  navigation buttons, wallpaper layer hand-off on scene switches
- `gdscripts/duel/server_settings_dialog.gd` +
  `scenes/duel/ServerSettingsDialog.tscn` - duel setup popup (config
  dictionary contract + AppSettings keys: S16). Formats are
  PRE-PENDULUM ONLY (rule R15: GOAT / MR1 / MR3)
- `gdscripts/duel/DuelConstants.gd` - ocgapi constants + DUEL_MODE
  presets + layout_for_flags + MSG_MOVE reason decoding (KEEP IN SYNC
  with ocgapi_constants.h)
- `gdscripts/duel/DuelMessages.gd` - message parser + response
  builders (wire format: S18)
- `gdscripts/duel/DuelState.gd` - board mirror + query decoders +
  per-card pile move reasons (grave / banished viewer)
- `gdscripts/duel/DuelDriver.gd` - engine loop, dummy opponent,
  prompts; the ONLY file that touches the OcgDuel extension
- `gdscripts/duel/duel_scene.gd` + `scenes/Duel.tscn` - duel root:
  HUD (phase button bar, LP plates), the PACED EVENT TIMELINE (turn /
  phase banners, draw deals, move arcs - prompt UI waits for the
  drain), pile menus + viewer, videos
- `gdscripts/duel/duel_view_3d.gd` - 3D world (outlined zone tiles,
  piles + name/count badges, camera fit incl. the hand, billboard
  hands, spawn-at-source draw/move flights, focus, selection modes)
- `gdscripts/duel/duel_card_view.gd` - one 3D card (QuadMesh faces +
  tween slot; pose rules: face-down = cover-up, hand = camera-facing;
  hoverable/clickable/preview gating for pile privacy)
- `gdscripts/duel/duel_card_action_panel.gd` - the hover_on-style card
  action panel (summon / sp summon / activate / set / def set /
  attack / view icon buttons)
- `gdscripts/duel/duel_pile_viewer.gd` - the horizontal pile viewer
  popup (card scroll + grave / banished reasons)
- `gdscripts/duel/duel_banner_vfx.gd` - turn / phase screen banners
  (the reference turn_change / phase_change animations)
- `gdscripts/duel/duel_vfx_player.gd` / `duel_reveal_overlay.gd` -
  VFX registry + center reveal overlay
- `gdscripts/duel/video_cutscenes.gd` - videos/ scanning + playback
- `gdscripts/duel/duel_contextual_menu.gd` - the pile context menu
  (View / Shuffle)
- `gdscripts/duel/duel_popup.gd` +
  `scenes/reusable_components/DuelPopup.tscn` - THE reusable duel
  popup: every engine prompt UI (question modes + the card-list
  modes) runs through it (ROUND 44 - replaced the old
  duel_prompt_panel.gd + duel_response_popup.gd pair)
- `gdscripts/duel/duel_session.gd` - config hand-off Home -> Duel
- `rust-extension/` - the gd_ocg GDExtension crate + build scripts
  (see rust-extension/_.md); `bin/` - the compiled engine binary
- `gdscripts/search/CardDatabase.gd::get_ocg_feed_arrays` - feeds the
  engine's card database from the merged cdb cache
- `script/` - lua scriptlib for the engine (root flat + one-level
  sub-folder packs); `videos/` - cutscenes;
  `assets/themes/default/textures/duel_vfx/` - the reference
  project's duel UI textures (action icons, phase buttons, frames)
