# Specifications

Specification of every established feature. **When a feature's behavior
changes or a new feature is established, update its section here in the
same change.** Binding constraints that must never regress live in
[RULES.md](RULES.md) - this file describes how things WORK.

## S1. Card data layer

- `CardDatabase` (autoload) scans the cdb folders (`res://cdb`, then
  `user://cdb`) at startup and loads EVERY `*.cdb` file found, whatever
  its name and however many there are. All sources are MERGED into one
  unified database, `user://cdb_cache/merged.cdb`: each source is
  attached ALONE (attach, copy, detach), so SQLite's 10-attached-dbs
  limit can never be hit (R13).
- Merge order: `cards.cdb` first, then everything else alphabetically.
  Duplicate card ids resolve to the earlier file (`id` INTEGER PRIMARY
  KEY + INSERT OR IGNORE) - official data is never shadowed.
- Structure check per file against the STANDARD ygopro column set:
  `datas` needs all 11 standard columns; `texts` needs id / name /
  desc (str columns optional - missing ones stay NULL; extra columns
  ignored). Columns are selected BY NAME, so column order differences
  do not corrupt data; corrupt / foreign files are skipped with a
  warning and never break the editor.
- The merge is CACHED: `user://cdb_cache/manifest.json` (source
  path/size/mtime + MERGE_VERSION) lists ONLY the sources that
  actually merged. Unchanged sources open the cache directly (console:
  "cdb: merged cache up to date, opening it directly"); any added /
  removed / changed source - or one skipped last time - rebuilds it
  once (console: "cdb: merged N/M databases"). The manifest is
  deleted before a rebuild and written only after the merge loop
  (never by one-off merges); unreadable or invalid caches rebuild
  themselves. MERGE_VERSION is 2 since round 11 - round 10's merge
  SQL had a string-format bug (`"a(%s)" + "b %s %s" % [...]` formats
  only the second fragment because `%` binds tighter than `+`; the
  concatenation must be parenthesized first, see R13.3), and the
  bump flushes the empty caches that bug produced.
- TEMP views: `all_datas` / `all_texts` select the standard columns
  from the merged tables (R13) - all queries go through them.
- All cards are preloaded into an in-memory cache at startup
  (`_card_cache`, `_name_cache`, `_desc_cache`); runtime lookups are
  dictionary reads.
- Search SQL shape: `SELECT all_datas.id FROM all_datas JOIN all_texts ON
  all_datas.id=all_texts.id WHERE <conditions> GROUP BY all_datas.id
  ORDER BY all_texts.name` (see S3).

## S2. Search pipeline

1. `SearchBox._execute_search` reads every filter control:
   - text + Name/Description tri-states (LIKE / NOT LIKE, OR-combined)
   - OT tri-states (bitmask include / exclude)
   - main type checkboxes Monster/Spell/Trap -> one AND block per checked
     type (type bit + the tab's collector conditions), blocks OR-combined
   - ban tri-states -> collected, but NOT turned into SQL (R1)
2. `SearchConditions` builds the SQL fragments; `SearchQueryExecutor`
   executes with a per-SQL-string cache.
3. `SearchBox._filter_ban_states` filters the returned ids in memory
   against the active ban list table (include: keep ids whose state is
   included; exclude-only: drop ids whose state is excluded; ids outside
   the list count as unlimited=3).
4. `search_finished(ids)` is emitted; consumers: result count label,
   VisualGrid.set_results (virtual grid refresh), (popup copy also
   forwards to the grid).
5. Every user change of any filter control re-runs the search while the
   master search toggle is on; filter state changes also emit
   `state_changed_by_user` for the popup sync (R4).

## S3. Search UI

- Foldable filter groups (FoldableContainer); text row; master search
  toggle; Monster/Spell/Trap checkboxes + tab strip switching the visible
  panel; per-tab filter controls (OptionButton compare modes, LineEdit
  values, tri-state grids for attributes / races / subtypes / link
  arrows); ban tri-states (Banned / Limited / Semi-Limited); OT
  tri-states (OCG / TCG / ...).
- Tri-state buttons cycle OFF -> include (+) -> exclude (-) -> OFF, with
  tinted backgrounds per state and theme-aware colors; filter button
  labels are trim-able (`text_overrun_behavior`).
- Ban list selection: MenuButton in the deck AND search status bars;
  changing it persists and refreshes searches/deck rules.

## S4. Search results grid (VisualGrid)

- Virtual grid: up to 7 rows x 12 columns of live card slots; results
  beyond the window are virtual - scrolling shifts result indices into
  the slots (delta-row updates for single-row scrolls, full refresh for
  jumps).
- Custom VScrollBar (row steps); mouse wheel + keyboard navigation with
  focus frames; focused-card edge navigation scrolls the grid and keeps
  focus on the cards.
- Sorting: independent search-side sort (key + direction) applied to the
  result data; deck side has its own.
- Availability: results that cannot be added anymore (limits reached)
  are darkened via the availability checker from DeckEditor.
- Thumbnail loading is range-limited: only the visible window + buffer
  (~100 ids) is kept loading; scrolling drops out-of-range loads
  (`CardThumbnailLoader.set_active_range`).

## S5. Card preview

- Hover any card -> `update_preview(card_data)`; same card re-hover does
  nothing.
- Image: `card_preview_texture.gd` - aspect-locked growth (R8) + flip
  reveal animation (R7).
- Badges bar (right of the image, vertical, scrollable): level / rank
  (rank icon for xyz), pendulum scale (single number: max of both
  scales), link arrows 3x3 grid with active highlighting + count,
  attribute + race, spell / trap attribute + type. Visibility per card
  kind; textures via ThemeManager with default-theme fallback.
- Header: card name (RichTextLabel, god-card BBCode effects: Obelisk
  shake/blue, Slifer wave/red, Ra pulse/gold) + ATK/DEF row (hidden DEF
  for links, "?" for negative). Header self_modulate tinted by card type
  (god cards / link / xyz / synchro / fusion / ritual / spell / trap /
  token / normal / effect).
- Description: RichTextLabel (fit_content, wheel passed to the outer
  ScrollContainer), focusable with bright focus frame + keyboard
  scrolling (Up/Down/PageUp/PageDown/Home/End).
- Panel colors (ATK/DEF box, description backdrop) follow theme
  brightness on theme change.
- Fixed alphas: R2 (panel 0) and R3 (badges 1). Description alpha =
  theme `desc_alpha`.

## S6. Deck editing

- Zones: main (max 60) / extra (max 15) / side (max 15). Adds from search
  results auto-zone by card type (fusion/synchro/xyz/link -> extra);
  right click -> side.
- Deck rules (`DeckRules`): 3-copy rule, zone caps, ban list limits
  (alias-aware).
- Layout modes: tabs (Main/Extra/Side) or combined side-by-side zones
  (main+side, main+extra, side+extra, all) - selector in the deck status
  bar, persisted (`deck_layout`).
- Deck cards: click to remove (with confirmation-less removal + undo-able
  via re-adding), ban/OT tags, hover -> preview, keyboard navigable.
- Deck toolbar: New, Clear, Save, Save As, Rename (+ deck selector);
  themed modals for names and overwrite confirmation.
- Status bars: deck zone counts, type badges + bar chart counters
  (per type), sort controls, layout selector, ban list menu, Settings
  button; search status bar: result count, sort, ban list menu.

## S7. .ydk deck files

- Standard YGOPRO format (`#main` / `#extra` / `#side`, one id per line).
- Deck dir: `user://decks` if present (bundled example decks are copied
  there on first run), else `res://deck`.
- List / load / save / rename / delete via `YdkParser`; names sanitized;
  `decks_changed` signal refreshes the selector.

## S8. Search box popup mode

Exact spec: see R4. Implementation lives in `DeckEditor.gd`
(`_set_search_box_mode` / `_build_search_popup` / `_sync_search_state` /
`_update_search_open_button` / `_wire_popup_header_drag` /
`_style_popup_background`) + `SearchBox.capture_state` / `apply_state`.

## S9. Themes

- Registry scan of `assets/themes/` + `user://themes/` (folders with
  exactly one `.tres`); re-scan when the settings dialog opens; the
  current theme survives rescan or falls back to default.
- The Theme resource is assigned to the scene root (propagates into
  windows); texture lookups fall back to the default theme by path;
  lookups are cached per theme.
- `theme.cfg`: `name`, `dark`, `panel_alpha`, `desc_alpha` (R2/R3 fixed).
- Theme consumers react to `ThemeManager.theme_changed`: panel alphas,
  counter chips, type badges, popup background, TriStateButtons colors,
  preview internal panels, settings dialog hints.
- Full authoring guide: `docs/themes.md`; structure doc:
  `assets/themes/_.md`.

## S10. Wallpapers

- Layer inserted as first child of the scene root (full rect, mouse
  ignore); rebuilt on wallpaper change; dim overlay on top (persisted
  0-85%).
- Registry: folders in `assets/wallpapers/` + `user://wallpapers/` with
  `wallpaper.tscn` and/or `wallpaper.cfg`; five content types (scene /
  panel / image / video / shader); fallback to a flat dark panel on
  failure (R5).
- Full authoring guide: `docs/wallpapers.md`; `assets/wallpapers/_.md`.

## S11. Splitter containers

- Two nested `CustomSplitContainer`s structure the layout (preview |
  workspace; deck | search) - contract in R6.
- The search header split is a built-in VSplitContainer.
- Splitters lockable via settings (mouse_filter).

## S12. Audio

- Background music: single player, track list from
  `assets/audio/music/` + `user://audio/music/` (+ built-in ambient),
  volume / on-off persisted. EVERY music track is forced to loop at
  load time (`AudioManager._force_music_loop`, R14) - the static
  loaders default to loop OFF and import options are unreliable, so
  the loop flag is set explicitly for ogg / mp3 / wav.
- Interface sounds: global click (every Button press) + hover via
  scene-tree node hooks, add/remove/focus events; volume / on-off
  persisted; `assets/audio/sfx/` overrides by file stem. SFX are
  one-shot (never looped).

## S13. Settings

- `AppSettings`: `user://settings.cfg`, plain key=value lines, saved on
  every change. Full key table: `docs/configuration.md`.
- Settings dialog (themed, in-scene, backdrop click / Esc to close):
  Theme, Wallpaper + dim, Audio, Search box mode, Panels (splitter
  lock), UI sizes (preview text size, preview icons scale, card
  thumbnail scale). Card images folder picked from the deck header
  ("Images" button).

## S14. Keyboard navigation

- Focusable regions with bright focus frames: deck grids, search results
  grid, card description.
- Arrows walk cards; edge navigation scrolls the virtual grid and keeps
  focus; at scroll limits the events leave the grid so focus flows
  between regions; PageUp/Down/Home/End scroll; wheel scrolls.
- Description keyboard scrolling with focus frame (S5).

## S15. Home menu scene
`scenes/Home.tscn` is the app's main scene (project.godot). Wallpaper
layer + theme panelling like the editor; three buttons: Deck Editor
(scene switch), Duel Server (opens ServerSettingsDialog), Quit. The
wallpaper layer is REPARENTED to the tree root on every scene switch
(the WallpaperManager attaches it exactly once at startup - without
the hand-off the next scene would lose its background); the same
hand-off lives in DeckEditor's Menu button and the duel scene's Menu.

## S16. Duel Server dialog (server_settings_dialog.gd)
EDOPro-inspired in-scene modal overlay (NOT a Window - same pattern as
the settings dialog, rule R9.3). Shared player fields (nickname +
deck dropdown with Refresh), Host/Join tabs (port, room password /
IP, port), duel rules (duel MODE dropdown - see S20 - with the
tag-only partner-deck dropdown, format dropdown with data values
MR5/MR4/MR3/MR1/GOAT/SPEED/RUSH, LP, starting hand, draw per turn,
first-turn-attack + no-shuffle flags). Persists via AppSettings keys
`duel_*` (see docs/duels.md). API: `open()/close()`, signals
`start_duel_requested(config)` + `cancelled`; the config keys are the
contract consumed by DuelDriver.setup (docs/duels.md documents the
user-facing side).

## S17. Duel engine bridge (gd_ocg GDExtension)
ygopro-core (OCG API v11) statically linked (with its Lua 5.4 compiled
AS C++ for stack unwinding) into `bin/libgd_ocg.so` through the Rust
crate `rust-extension/gd_ocg` (godot-rust/gdext, api-4-6, lean class
set). GDScript must NEVER reference the `OcgDuel` type name directly -
`DuelDriver` instantiates it via `ClassDB.instantiate("OcgDuel")` so
every script still parses when the binary is missing (other
platforms). The extension auto-answers nothing - all duel logic lives
in the GDScript layer. Rebuild: `rust-extension/build.sh` (see
rust-extension/_.md). The card DB is fed from the merged cdb cache
(CardDatabase.get_ocg_feed_arrays -> OcgDuel.feed_cards_batch); raw
cdb level packing is split in Rust (level/lscale/rscale) exactly like
the preview does; link markers come from the def column for TYPE_LINK.

SCRIPTLIB PRELOAD (the S17.1 rules, hard-won): every script ROOT's
non-card `.lua` files preload into each new duel in ROOT order
(`res://script` first, then the user's pack), `constant.lua` +
`utility.lua` FIRST within each root, then the rest alphabetically.
Dedupe is per (root, file) - NOT per file name: name-dedupe let the
bundled subset SHADOW the pack's `constant.lua`/`utility.lua`, and
every pack script then half-crashed at load (`Cost`, `aux.
FunctionWithNamedArgs`, `EFFECT_FLAG_CANNOT_NEGATE` nil) leaving cards
with partially registered effects. `utility.lua` defines the `GetID`
global every card script calls on its FIRST line, so the preload must
happen inside OCG_CreateDuel - `OcgDuel.set_script_roots` re-preloads
the scriptlib whenever roots arrive on an already-created duel, making
the caller-side order irrelevant (the puzzle path fed roots after
recreate and every card played without its effects). `OCG_LoadScript`
loads buffers into the duel's lua state via the guarded shim; card
scripts `c*.lua` load ON DEMAND through the scriptReader callback
(root folder first, then one-level sub-folders - EDOPro pack layout).

## S21. Duel debug system (round 26)
The duel carries a `DuelDebugRecorder` (DuelDriver.debug) that records
EVERY parsed engine event (compact summary + the interesting fields),
every select prompt, every response (byte count + leading hex), every
core log line, and the live turn/phase context into a bounded ring
buffer (8000 entries). After EVERY message batch it VERIFIES the
client mirror against the engine's own zone queries (QUERY_CODE lists
for deck/hand/grave/banished/extra/mzone/szone of both players;
mirror slots holding code 0 = "unknown by design", the tag-partner
deck placeholders, never mismatch) and records any desync with both
code lists - the exact detector for "cards or effects switched
between the players". The debug CONSOLE (duel_debug_panel.gd, F12 or
the top-right Debug button) shows the buffer live (colored by kind,
filter buttons all/desync/log/prompt/response/event, stats header);
"Save log" dumps the session to `user://debug/duel_debug_<stamp>.
jsonl` (one JSON object per line, meta line with config + stats), and
a duel that ends with core errors / desyncs / retry loops AUTO-dumps
its log so the reproduction case lands on disk by itself.

## S22. Cause tracking on pile moves (round 26)
Every card that lands in the grave / banished pile carries a cause:
`move_reason` (the MSG_MOVE reason bitmask, always) plus `cause_code`
(the card whose action sent it) resolved by DuelState from the ORDERED
event stream: battle destroys name the current battle's attacker
(MSG_BATTLE), effect moves name the live chain's triggering card
(MSG_CHAINING), and tribute / material moves WAIT for the summon that
consumes them (MSG_MOVE arrives before MSG_SUMMONING / MSG_SPSUMMONING
- the cause is backfilled when that event lands). Rule-driven moves
(hand limit) carry no cause card. The texts come from
DuelConstants.reason_text_full ("Destroyed by battle - Blue-Eyes
White Dragon", "Tributed for the Summon of ...", ...), the reason
ICON from reason_icon_path (battle_destroyed / destroyed / tribute /
fusion / synchro / xyz / ritual / link / hand / sended icons). The
pile viewer overlays each grave / banished entry's thumbnail with the
CAUSE: the cause card's smaller thumbnail + the reason icon on a dim
backdrop at the bottom of the art; the status line's pile
announcements use the same full text.

## S23. Set cards render face-down to EVERYONE - the owner peeks via preview (round 27 revision)

A set card on the field renders its COVER up for BOTH sides - the
owner's sets too (owner request, round 27: "it should be face-down set
if these are but can see their preview when hover or focus on them").
The owner still KNOWS the card: hovering OR keyboard-focusing it opens
the card preview (the preview_ok gate is `card.con == perspective` for
field cards - NOT the rendered face), and the action panel still opens
on click. `_face_visible` for MZONE/SZONE is exactly the card's own
POS_FACEUP bit. The lazy 3D art loader no longer prefetches own set
cards (nothing renders their art in 3D; the preview panel reads the
card database instead). Reverts round 26's art-up-for-owner rendering.

## S24. Card string tables / system strings decode prompt texts (round 27)

The engine's u64 effect-description numbers decode into human text
with the EDOPro client's exact formula: `code = desc >> 20`,
`stringid = desc & 0xfffff`; code 0 = a SYSTEM string, otherwise the
str{stringid+1} column of that card's `texts` row. The system strings
come from the classic `strings.conf` format (`!system <index> <text>`)
bundled at `res://strings.conf` (user://strings.conf overrides) and
loaded by CardDatabase (`get_sys_string`, `get_card_string`,
`decode_description`). Consumers:
- MSG_SELECT_OPTION buttons show each option's decoded text (the card
  name is substituted into [%ls] placeholders),
- MSG_SELECT_YESNO / MSG_SELECT_EFFECTYN show the decoded question
  (falling back to "Use the effect of <card>?"),
- HINT_SELECTMSG (MSG_HINT type 3) texts become the header of the
  select that follows ("Select cards to destroy" ...), HINT_MESSAGE
  (type 2) texts reach the status line.
The new cdb set (ProjectIgnis/BabelCDB distribution, all its files in
res://cdb/) carries the current str tables + every current card
(25k+ rows across cards.cdb + prerelease/unofficial/skill files), so
newest-set decks resolve identities and option texts.

## S25. The whole card database feeds EVERY deck (round 27)

The engine's card database feed covers EVERY deck the duel will load:
the primary deck, the SELF mode opponent's second deck and the TAG
partner deck (parsed once in setup, `_feed_card_database` takes the
array). A deck missing from the feed left every card at type 0 -
monsters rendered/played as spell cards, extra-deck cards got
redirected into the main deck by the engine, effects dead ("player B
cards have broken identities"). Cards unknown to the loaded cdb are
reported once on the status line + the debug recorder (they still feed
type 0 - the warning names the codes and the fix: drop a newer
cards.cdb into user://cdb).

## S26. Deck feed/mirror follows the engine's add_card redirects (round 27)

The client feeds and mirrors the deck lists through the ENGINE's own
redirect rules (field.cpp add_card): an extra-deck monster
(fusion/synchro/xyz/link; fusion spells included) lands in the EXTRA
pile whichever ydk section lists it, everything else listed in the
`#extra` section lands in the MAIN deck. The resolver
(`_engine_lists_in_extra`) reads the cdb type bits; the feed and the
client mirror use the SAME resolved lists, so the R17 mirror
verification stays zero-desync even for decks with misplaced cards.
Tag partners are fed but stay placeholder in the mirror until
MSG_TAG_SWAP (S20).

## S27. THE reusable duel popup (round 44)

ONE control node - `scenes/reusable_components/DuelPopup.tscn` +
`gdscripts/duel/duel_popup.gd` (class_name DuelPopup) - owns the
canonical popup chrome for EVERY engine prompt UI. It REPLACED the old
duel_prompt_panel.gd (the top question bar) + duel_response_popup.gd
(the centered response popup); the duel scene instantiates exactly ONE
popup, so no popup can ever stack behind another.

- MODES (one per engine message family): TEXT / YESNO (SELECT_YESNO +
  EFFECTYN) / OPTION (SELECT_OPTION + the POSITION prompt's thumbnail
  buttons) / PICK_STATUS (board-only picks + SELECT_PLACE / DISFIELD)
  / SELECT (SELECT_CARD / TRIBUTE / SUM thumbnail strip) / CHAINS
  (SELECT_CHAIN vertical effect list) / ACTIVATE (the pile activation
  single-pick) / UNSELECT (SELECT_UNSELECT_CARD). Question modes sit
  TOP-CENTER under the status line and are click-through; card-list
  modes sit near their board anchor (never over the acting hand band)
  or centered.
- THUMBNAILS always use CardThumbnailLoader.get_texture_small_blocking
  - the art (or the themed COVER when the file is missing / fails to
  decode) is on the entry BEFORE the popup opens. No late-arrival
  swapping, no missing thumbnails.
- The TITLE CHIP: `set_title_art()` / the open_* `title_art` params
  plant the ACTING card's small thumbnail beside the title (the duel
  scene tracks `_action_card_code` from the action-box picks and the
  engine's SUMMONING / SET / CHAINING events) so a "selection card /
  zone to ..." prompt never loses the card being acted on.
- COLLAPSE: `allow_collapse` (the switch) + the slim bar (short title
  + expand) parked at the view center; the EXPAND branch restores
  EVERY sub-panel (content, note, footer, pass) - the round-43 bug
  left the thumbnails + confirm hidden after uncollapsing.
- The content area holds EXACTLY ONE container at a time (the scroll
  with the strip / list, or the buttons row); the inactive container
  is DETACHED, and every show clears ALL content (the round-44 "stuck
  thumbnail" leak lived in the old prompt bar's never-freed art rows).
- Signals: the question family (option_picked / yes_no_picked /
  cancel_pressed / confirm_pressed / made_choice) + the card-list
  family (card_inspected / selection_toggled / selection_confirmed /
  selection_cancel_requested / activation_confirmed /
  unselect_entry_picked / unselect_finished) - the duel scene wires
  them exactly like the two retired components did.

## S18. Duel message wire format
OcgDuel.get_message() buffers are a sequence of `[u32 size][u8 id]
[payload...]` LITTLE-ENDIAN packets (NOT the classic back-to-back
stream). Formats were verified line-by-line against the ygopro-core
master writers (playerop/processor/field/operations/card/duel .cpp):
locations come as loc_info (con u8, loc u8, seq u32, pos u32) in
MOVE/SET/SUMMONING/CHAINING handler/ATTACK/BATTLE and the
select-card entry (code u32 + loc_info), but the idle/battle
COMMAND lists use a SHORT entry (code u32, con u8, loc u8, seq u32 -
NO position) with chains adding desc u64 + mode u8, battle
attackable being code u32 + con u8 + loc u8 + seq u8 + direct u8,
tribute entries short + release u8, confirm_cards being u8 player +
short entries, CHAINING trigger being con u8 + loc u8 + seq u32, and
FIELD_DISABLED one combined u32 (P0 mask low 16, P1 high 16).
Responses (DuelMessages.resp_*): idle/battle commands
`(index << 16) | command` (0 summon, 1 spsummon... 6 to bp, 7 to ep;
battle: 0 activate chain, 1 attack, 2 to m2, 3 to ep), card lists
use the core's ProgressiveBuffer layout `[i32 type=0][u32 count]
[u32 indices...]` (empty list = confirm-without-picks for min==0,
i32 -1 = cancel), unselect_card `[i32 1][i32 index]` per round,
zones per pick `(owner_con u8, loc u8, seq u8)` triples (bit layout
of the place flag: bits 0-6 own mzone, 8-15 own szone, 16-31
opponent's), counters u16 per card, announce race u64 / others i32.
HARD FACTS (round 29, from the core's playerop.cpp): (a) SELECT_CHAIN
REJECTS -1 while `forced` (`if(!forced && returns == -1) return TRUE`
then `< 0` -> MSG_RETRY - a Pass on a forced prompt retry-loops;
the chain popup hides Pass while forced); (b) SELECT_CARD lists
ALWAYS carry the REAL card code (the core reveals face-down deck /
extra cards it lists - popup thumbnails show their art); (c) the
k-greater SELECT_SUM response check ignores count bounds (only the
mx/mn formula); (d) the k-greater OVERLAPPING reject rule: a pick set
whose min-total minus its smallest contribution still reaches acc is
REJECTED (overshoot). The core emits NO MSG_START/UPDATE_DATA/
UPDATE_CARD - the client mirrors the board from the event stream and
queries (QUERY_BASIC/QUERY_FULL flag sets, tuple format `u16 size +
u32 flag + payload` ending at QUERY_END; QUERY_IS_PUBLIC is ALWAYS
written regardless of flags). QUERY_FULL now also carries
QUERY_STATUS (the live card-state word: STATUS_DISABLED = effects
negated -> the 3D overlay badges, STATUS_FORBIDDEN = cannot be used)
and QUERY_BASE_ATTACK/BASE_DEFENSE (the preview's increased-vs-
replaced split). Extra monster zones: physical left = P0's mzone seq 5
= P1's seq 6 (is_location_useable conflicts 0-seq-5 with 1-seq-6), so
the shared row renders ONE clickable tile serving both players'
mirrored slots and picks resolve to the ASKED player's slot.

## S19. Duel scene (scenes/Duel.tscn + gdscripts/duel/*)
Splitter (CustomSplitContainer, same behavior rules R6) with the deck
editor's CardPreview instance (R2 alpha-0 rule applies) and the 3D
pane (SubViewportContainer + SubViewport own world). Board state
mirror = DuelState (slots identified by con/loc/seq; deck lists use
seq 0 = top/back, 1 = bottom/front; cards remember their pile move
REASON for the grave/banished viewer); DuelDriver runs the engine and
is the ONLY code allowed to talk to the extension. Dummy practice
opponent: idle/battle prompts answered to-EP/first-valid; other
player-1 selects use the core's DUEL_SIMPLE_AI flag. The EVENT
TIMELINE in duel_scene.gd plays parsed events back in order (turn /
phase banners via duel_banner_vfx.gd, staggered draw deals, move
arcs that spawn at the source) with per-event holds; the prompt UI
presents only after the playback drained. The 3D view owns the
dynamic hand layout (central alignment, preferred separation until
the pane's visible width runs out, then shrink into overlap -
recomputed on every viewport resize for realtime splitter response),
the camera (reference view: fov 45, ~53 deg down, look target biased
toward the near player; distance iteratively re-fit so the whole
field incl. the near hand fits any pane aspect), the outlined square
zone tiles + pile name/count badges, the card pose rules (face-down =
cover-up, piles: deck/extra cover-up + grave/banished art-up, hand =
standing + per-frame camera-facing billboard), per-card single tween
slots (new animations replace running ones - never conflict), the
reveal overlay (cover flip first - same spirit as rule R7) and the
VFX/custom registry (scenes/duel/vfx/custom/<event>.tscn overrides).
HUD: LP plates, turn / phase line, the ALWAYS-VISIBLE phase button
bar between the fields (DP/SP/M1/BP/M2/EP - BP/M2/EP answer the live
idle/battle prompt; B/M/E keys; the CURRENT phase pill renders warm
gold at full alpha - round 29), the status line and the prompt bar at
the TOP of the view (the bottom belongs to the hand). Card
interactions: the hover_on-style ACTION PANEL at the card (summon /
sp summon / activate / set / def-set / attack / view icon buttons -
only engine-allowed actions), pile context menus (View + "Activate
(N)" whenever the live idle/battle chain list holds a card in THAT
pile - round 29) opening the HORIZONTAL pile viewer popup (reasons
for grave/banished; covers for deck + opponent's extra). PRIVACY:
hidden cards never preview; only the top card of a pile is
hoverable/clickable; deck tops never preview.
ROUND 29 (player agency + live state):
- SELECT_TRIBUTE / SELECT_SUM present the player-facing glow /
  thumbnail-popup / pick-bar / Confirm flow (NO auto-answer - the old
  behavior picked the first monsters left-to-right); SELECT_SUM shows
  a live sum readout and Confirm is gated by
  DuelMessages.validate_sum (the core's own SelectSum response math).
- SELECT_CHAIN popups hide Pass while forced (the core rejects -1 ->
  MSG_RETRY - S18 fact).
- Card-state overlays: every 3D card carries a status badge quad
  (both faces) from QUERY_STATUS (STATUS_DISABLED = red ban circle,
  STATUS_FORBIDDEN = dark bar; textures from duel_state_badges.gd);
  response-popup thumbnails badge the same states.
- Activatable piles: while an idle/battle prompt is live, pile tiles
  holding a chain card pulse gold; the pile context menu's
  "Activate (N)" opens the ACTIVATE-PICK popup (single pick +
  Confirm -> respond_command(5 / 0, chain_index)).
- Player state popup: the HUD plates are clickable - non-default
  states + reasons (first turn attack ban, draw count with cause card,
  summons/attacks this turn, engine PLAYER_HINT restrictions, negated
  cards by name). DuelState tracks player_hints (PHINT_DESC_ADD /
  REMOVE), per-turn facts and per-card CHINT hints.
- LIVE preview: hovering a duel card merges db + live query values -
  atk/def green/red for temp modifications, dark for replaced values
  ("?" turning concrete / base set), level/rank/scale green/red by
  sign, replaced name (alias) dark, replaced race swaps the icon with
  a dark backdrop, attribute/type changes swap the related badge, and
  per-card CHINT hint texts append under the description.
Formats are pre-Pendulum only (rule R15). Videos:
videos/<passcode>-summon|attack.ogv + user://videos/registry.json,
click-skippable, non-blocking. Keyboard: Tab/arrows/Enter focus +
Escape. Panel positions = camera.unproject of the card, scaled
into pane coordinates.

## S20. Duel modes (single / tag / self)
The setup dialog's "Duel mode" picks the practice duel layout; the
config key `mode` (`single` / `tag` / `self`, constants + labels in
DuelConstants MODE_*) flows through DuelSession into DuelDriver.setup.

- **SINGLE**: the classic 1 vs 1. Both sides play the selected deck;
  player 0 is local, player 1 auto-played (idle/battle answered by
  the driver's dummy, complex selects by the core's
  DUEL_SIMPLE_AI flag).
- **TAG (2 vs 2, Tag Force style)**: the core's real tag-duel
  semantics - OCG_NewCardInfo `duelist 1` cards land in a team's
  tag-partner lists (`extra_lists_main/hand/extra`); each TEAM (0/1)
  shares one field + LP; on every NEW_TURN past the first the core
  emits MSG_TAG_SWAP for the turn team (u8 player, u32 main/extra/
  extra_p/hand counts, u32 decktop, then hand (code,pos) pairs, then
  extra (code,pos) pairs - DuelMessages parses it, DuelState mirrors
  it: new hand/extra from the contents, new deck as face-down
  placeholders that MSG_DRAW assigns real codes to; active_duelist
  flips per team). Team 0 = the local team: BOTH of its duelists are
  played by the user (prompts stay addressed to player 0). Team 1
  stays fully auto-played. Deck feeding: duelist 0 = the selected
  deck, duelist 1 = the partner deck (config partner_deck_path,
  default = the selected deck) for BOTH teams.
- **SELF**: the user plays both sides. DUEL_SIMPLE_AI is NOT set (the
  core would eat player 1's selects); the driver routes EVERY prompt
  to the UI; DuelState.reveal_all keeps both hands face-up; on every
  NEW_TURN the 3D view swings around the field (animated orbit, ~0.6s,
  perspective mirrored in the camera fit) so the turn player sits at
  the near side. Zone-selection flags (SELECT_PLACE/DISFIELD) are
  decoded relative to the ASKED player (set_zone_selection's
  for_player) because the core builds the disabled mask from that
  player's perspective; responses stay absolute (con/loc/seq). The
  setup dialog shows an "Opponent deck" row for self duels (persisted
  as duel_opponent_deck_name, kept separate from the tag
  duel_partner_deck_name): the driver feeds it to player 1 (default =
  the same deck), and the HUD plates show the two deck names so the
  sides stay distinguishable while the view flips.
- HUD/status/verdicts are mode-aware: team plates show "You &
  Partner" vs "Opponents A & B" with the active duelist in the turn
  line, self mode labels the sides "(A)/(B)" and every verdict says
  which side/team won.


## S28. Round 47 - identity pending-hands, forced texture gate, popup redesign

**Identity-based pending hands.** `DuelState._apply_draw` tags the exact
Card objects onto the event (`e["_cards"]`), `_apply_move` tags the moved
card (`e["_card"]`); `duel_scene._track_pending_hand_events` /
`_untrack_pending_hand_event` and `duel_view_3d.animate_draw` key on those
objects. NEVER re-introduce `hand.size() - drawn + i` index math for the
pending set or the erase - the state runs AHEAD of the paced playback and
the indices drift (the pop-in glitch this round finally killed).

**Forced texture gate.** Both duel start paths await
`_await_card_series(_known_card_series())` BEFORE `driver.begin()` - every
known code (both decks + extras, from the state mirror) resolves to its
texture (cover for missing art) first. Popups / pile viewers open through
`CardThumbnailLoader.get_texture_small_cached` (instant cache-or-cover;
late art swaps in via `small_thumbnail_loaded`). The 3D spawn paths keep
the per-card BLOCKING fetch (the mesh is BUILT with its art).

**Unknown-card preview.** `CardPreview.show_unknown()` - cover texture,
grayed translucent HeaderPanel/CardInfo, every badge hidden, empty text.
The duel scene routes any not-`preview_ok` hover there; a code the cdb
lacks also routes there (no fabricated "Card N" rows).

**ATK/DEF stat row.** ATK is always LEFT of DEF in SCREEN SPACE (the
per-frame `_refresh_stat_row_orders` screen-order check re-orders the
HBox3D children under any camera); per-stat green/red whenever the live
value differs from its base; no-depth-test + render_priority 20 so the
row overlays the monster meshes.

**Popup chrome.** The title never autowraps (the popup expands
horizontally; wrapping only past the pane width - `_center_now`);
OPTION / SELECT prompts may set a small related-card chip
(`set_title_art`); collapse hides ALL thumbnails (art rows + chip);
MSG_SELECT_PLACE renders through `show_place_bar` / `update_place_count`
(centered bar: title + msg left, Confirm right). ROUND 55: the board-pick bars
(MODE_PICK_STATUS - zone pick, attack-target status, unselect) center
on the phase console's projected rect built from the strip's own
corner MIN/MAX (never an origin-including rect), and follow the
console through pane resizes and perspective swings; no usable anchor
falls back to the exact pane center.

**Record keeping.** The win/loss/draw panel saves BOTH the history record
and the replay under the GIVEN name only (`driver.save_replay_as`);
empty name = auto-discard (`driver.discard_replay`); no dated auto-save,
no Discard button. The panel hangs on the viewport pane.

**Hand resort.** MSG_SHUFFLE_HAND goes through `view.resort_hand`
(staggered low-arc glides, THREE phases: gather onto the center stack,
the stacked beat, the deal-out BY ORDER - the deal-out maps the
PRESENTED list, never the raw state hand); hand DEPARTURES re-slide the
row in parallel with the flight. Hand ORDER itself stays
engine-authoritative (the round-1 no-client-sort rule) - only
MSG_SHUFFLE_HAND / the ocgapi reorder events change it.

**Round 71 - THE PARALLEL DISPLACEMENT + THE PADDING VALVE (the
owner's re-defined hand flow).** Drawn / added cards land at the row's
END (the LAST index) while the RESTING row re-solves and glides to the
new-count slots IN THE SAME INSTANT the arrival's own flight starts
(board_sync's deals / arcs call hand_animator.parallel_arrival_solve at
flight start); after the reveal + confirm NOTHING moves again (the
settle is the idempotent no-op - the r70 append-edge hold and its
post-confirm settle wave are RETIRED; the append-edge landing stays
only for the held cases: queued hand departures, or a QUEUED
MSG_SHUFFLE_HAND whose own ONE gather+deal resort owns the shape). A
departure's gap-close rides the leaver's own flight (never held for a
queued shuffle). ONLY a MSG_SHUFFLE_HAND playback runs the privacy
gather+deal (coalesced per run). The inter-event pacing holds are
short beats (the completion barrier already waits every tracked tween -
the shuffle/deck holds are 0.10-0.15s) and COMPRESS once more than 6
events sit queued (the backlog valve: factor clamp(6 / backlog, 0.25,
1.0)) so the paced playback catches up with the state - the state runs
whole turns ahead, and unvalved serial padding starved hand events
until they played tens of seconds late (the deck-return "stay in hand"
report). The shuffled deck's reseat glide and the decorative wiggle
never run on the same view at once.

**Round 55 - the ARRIVAL FLIGHT-GROUP LEDGER (the hand state
machine).** Every arrival into a hand row (a MSG_DRAW deal, a
MSG_MOVE into the hand) registers its flight into the row's ONE
tween-animated group (hand_animator's ledger); the ONE flat resort
pass (`recenter_hand`) is scheduled per GROUP - it fires when the
group's LAST flight lands, held while the row still has QUEUED
(pending) arrivals, deadline-guarded at 1.6 s and flushed at the
timeline drain (`flush_arrival_group`). While a group is active no
layout path re-solves the row or displaces the resting cards (resizes
/ camera drift included); in-flight members re-aim at the row's
CURRENT append edge (`arrival_append_target`) and a laid card with no
solved slot keeps its position. Per-card states: PENDING / FLYING /
LANDED / SETTLED / REVEALED.

**Round 65 - THE DUEL SEQUENCE CONTROLLER (the single-sequence-owner
rule).** `gdscripts/duel/sequence/duel_sequence_controller.gd` is the
ONE authority that advances ordered presentation events: the parsed
batches land in ITS queue (`enqueue_batch`), and every event runs the
lifecycle QUEUED -> PREPARING -> STATE APPLICATION -> ANIMATING
(event_players._play_event) -> WAITING (the COMPLETION BARRIER over
the event's whole animation group - every card flight plus the
arrival / departure ledger groups, bounded 5 s, a skip pass
`snap_all_flights` fast-forwards the current group) -> FINALIZING
(the idempotent hand settle + the pile badge pass) -> COMPLETED (the
pacing hold, recomputed after completion). An event may run many
parallel animations, but the NEXT event starts only after the current
event's group completed - activation -> resolve -> send-to-grave ->
draw is an ORDERED sequence, never a parallel race. The scene's
`_event_queue / _event_playing / _timeline_active / _event_hold`
remain as the controller's state surface (every call site kept its
API); `DuelScene.seq` is the controller instance.

**Round 65 - THE PRESENTATION HAND PROJECTION (gameplay state vs
presentation state).** `gdscripts/duel/sequence/presented_hand.gd`
keeps, per player, the ORDERED list of hand cards whose presentation
events have PLAYED - maintained ONLY by the controller at each
event's state-application stage (arrivals append / departures drop /
MSG_SHUFFLE_HAND adopts the members' new order / TAG_SWAP + SWAP
handled / the drain rebuilds from the state hand). Every hand solve -
`presented_hand_cards` / `_layout_hands` / the parallel arrival solve
/ the departure close / the resort / the idempotent settle - reads the
projection (a projection member the state hand dropped keeps its slot
until its own event plays - the held-row semantics fall out of the
model; a not-yet-presented card is invisible to every solve). The
pending / departing dictionaries the view guards consume DERIVE from
projection-vs-state at every refresh (`_refresh_hand_track`) - the
round-46..57 batch-time tracking with its index fallbacks is retired,
killing the between-passes drift that read as 2/3/4 resort loops. The
pile badges are presentation-driven too: a queued hand->pile move
holds its pile slot exactly like an in-flight hold ("when its own
tween is finished as returned to deck, it is removed from hand cards
list and added to deck list").

**Round 65 - THE PILE SUMMON AFFORDANCE + THE GLOWING BOX.** The pile
context menu gains "Special Summon (N)" whenever the live idle
prompt's SPSUMMONABLE list names cards in that pile (the only reach
into the extra deck's fusion / synchro / xyz / link monsters); the
pick reuses the activation strip with kind="spsummon" entries and the
popup routes the answer by kind (`summon_confirmed` ->
respond_command(1, index)). Deck / extra / banished activations use
the same menu's "Activate (N)" (the engine's chains list drives it).
The pile highlight is now a pulsing unshaded emissive 3D BOX wrapping
the whole pile stack (height follows the pile's live count) - piles
holding spsummonable cards glow as well. `DuelState.get_card` is
BOUNDS-SAFE (out-of-range controller / location / sequence answer
null), and the MSG_SORT_CHAIN / MSG_SORT_CARD wire format reads loc
as ONE byte (the core writes code u32, con u8, loc u8, seq u32).

**Round 55 - the POSE TRANSITIONS.** `DuelCardView.pose_rotation_for`
is the compute-only pose arm (apply_pose delegates to it and stays the
snap path). A paced field refresh (POS_CHANGE / SET / summon family)
glides position AND slerps rotation in ONE tween - a pose turn beyond
~11 degrees runs as a 0.38 s FLIP; a paced MOVE's flight slerps into
the destination zone's pose (never a pose snap at spawn).

**Round 55 - the RESOLVE-MOVE gate.** A field card sent to the grave /
banished pile waits out a PLAYING embedded effect animation first;
with none on screen an EFFECT-sent move holds RESOLVE_BEAT (0.35 s)
before the flight (battle destroys / cost sends / Instant playback /
fast-forward replays are immediate by design; the timeline's
anim_wait covers the whole gate).

**Round 69 - THE DECK RETURN CYCLE.** MSG_SHUFFLE_DECK randomizes the
MIRROR's own deck list (the engine's true permutation is unknowable -
a random mirror is the statistically faithful stand-in) and re-stamps
seq; MSG_DRAW DRAWS BY CODE - the topmost same-code card of the
shuffled mirror list is popped and moved to the hand (the blind
top-pop + code stamp stays the fallback for rebuilt placeholder
decks), so a card returned to the deck and drawn back is THE SAME
OBJECT end to end: its own view flies out of the pile into the hand
("removed from hand cards list -> added to deck list -> random
shuffling -> remove from deck list -> added to hand list").

**Round 69 - THE FUSED-SHUFFLE RESORT.** While a MSG_SHUFFLE_HAND
sits QUEUED for side p, the trigger event's playback (the hand-leaving
move's close / the hand-arriving move's or draw's solve) starts the
privacy resort's GATHER in the SAME INSTANT the event's own flights
start (hand_animator.start_pending_shuffle_gather): the row collects
onto the center pile as ONE composite movement with the leaver's
outbound arc / the arrivals' inbound deals; a hand-arriving card lands
INTO the gather pile (its presented index's center slot). The shuffle
event's own playback re-gathers as an invisible no-op (the
pile-column guard skips cards already resting in the pile - a
re-index inside the pile is a 5.5 mm stack jitter) and DEALS by the
engine's permutation: the deal is the ONE movement that applies the
actual resorting. The whole flow reads as <= 2 waves (was 3).

**Round 69 - THE SPEED-SCALED TWEEN SYSTEM + THE 2.0s STAGGER.** The
duel settings' playback list (Instant / Fast / Normal / Slow ->
0 / 0.55 / 1 / 1.6) drives the DURATIONS now, not just the pacing:
DuelView3D.anim_speed_scale (pushed at startup and on every settings
change) scales every flight's duration AND delay inside
DuelCardView._start_move_tween / animate_flip_180 (one choke point;
call sites stay raw); the attack lunge, the resolve beat,
refresh_card's returned spans, the sequence barrier's budget and the
animation director's managed delays (dir.speed_scale) follow the same
factor. AT INSTANT the flights SNAP (DuelCardView._land_immediately:
the card lands at once, every live handle's promises fire exactly
once). The group-move stagger knob clamps to [0, 2.0] s (the slider
follows; the burst collect budget widened to 6.0 s of stagger span),
and the animation director's watchdog carries each tracked tween's
own scheduled span (FlightHandle.span_s) - a legitimate long cascade
is never snapped mid-flight. The MOVE-burst arrival solve runs at the
FIRST member for the FINAL width (idempotent at the later members), so
a staggered cascade rearranges the row the instant its first card's
flight starts.

**Round 73 - THE ONE SPEED VALUE (spec rev 3, rule P5).** The
Instant / Fast / Normal / Slow playback LIST is REMOVED. The duel
settings carry a single "Animation speed" MULTIPLIER (an HSlider,
0.25x..3.00x, step 0.05, stored as the `duel_anim_speed` FLOAT; a
legacy stored int index migrates once through the scene's
_anim_speed_value mapping 0/1/2/3 -> 1000/1.8/1.0/0.625). The
duration factor is 1 / speed (DuelScene._anim_speed_factor), pushed
to the view AND the embedded anim view AND the banners; >= 200x is
the instant / fast-forward path (the headless probes and the replay
fast-forward use it; the slider never reaches it). EVERY animation
scales by the one factor - the card flights, the resort waves, the
flips, the pile wiggles, THE EMBEDDED EFFECT / SUMMON ANIMATIONS
(duel_anim_view, previously real-time-only - each froze the board
1.3-1.5 s), the turn / phase banners, the reading beats, the gates
and the barrier's stall bound. The full rule set for the round
(L6/E1/R8/T4/SH5/SH6 + THE ORDER OF PLAY) lives in
ANIMATION-SPEC.md (the agent-facing copy of the rev 3 rebuild
specification).
