# Project rules

Binding rules for the deck editor. Every rule here was explicitly agreed
with the project owner - violating one is a regression even if the code
"works". **When a new rule is agreed, add it here in the same change**
(and reference it from `CHECKPOINT.md`).

## R1. Ban filters never touch the SQL

Ban-list filtering (Banned / Limited / Semi-Limited tri-states) is applied
IN MEMORY after the search query (`SearchBox._filter_ban_states`).
Generating SQL with one term per card id (OR chains for includes, `!=`
AND chains for excludes) froze the editor for 1-2 minutes when include
and exclude were combined - never reintroduce that shape
(`SearchConditions.gd` carries a reminder note).

## R2. CardPreview panel alpha is always 0

The CardPreview root panel's `self_modulate` alpha is ALWAYS 0 (fully
transparent) in every theme, in both `DeckEditor.tscn` and
`card_preview.tscn`, and at runtime (`DeckEditor._apply_theme_panelling`
hardcodes it). The panel background must never become visible; only the
badges bar, name header and description inside it show.

## R3. Preview properties badges alpha is always 1

The `CardProperiesBadgesBar` and its badge panels are ALWAYS fully opaque
(`self_modulate` alpha 1) in every theme, so the badge icons stay clearly
visible. Not themeable (no `badges_alpha` cfg key anymore).

## R4. Search box popup mode - exact spec

When the search box mode is POPUP:

1. The DOCKED search box stays in the scene tree, HIDDEN.
2. Its original place is taken by a wide "Card Search" button
   (expand-fill, icon + text, tooltip). Its label must be TRIM-ABLE:
   `text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS` so it
   shrinks with an ellipsis on narrow columns.
3. Clicking the button opens a borderless themed Window containing a
   SYNCED COPY of the whole search box inside a vertical ScrollContainer.
4. The popup window has an in-content themed header ("Card Search" title)
   with the Close button INSIDE the header, on the right. The header is
   also the window drag grip.
5. Closing the popup only HIDES it (button re-opens it, filters kept).
   Only the Settings switch returns to panel mode.
6. Every filter change in the popup is mirrored into the docked box via
   signal-free state capture/apply (`SearchBox.capture_state` /
   `apply_state`) so both stay in sync and switching modes loses nothing.
7. The popup background is a solid themed backdrop (desktop never shows
   through), restyled on theme changes.

## R5. Wallpaper system rules

1. The preferred wallpaper form is a REAL UI scene (`wallpaper.tscn`,
   e.g. the bundled crimson-glow Panel) instanced behind the editor - not
   a texture on a generated node.
2. `wallpaper.cfg` is a GUIDE (display name, description, content
   pointers) - it must keep supporting ALL FIVE content types:
   scene / panel / image / video (.ogv) / shader (canvas_item + TIME).
3. The registry must pick up any wallpaper folder dropped into
   `assets/wallpapers/` or `user://wallpapers/` when the settings dialog
   reopens.
4. A dim overlay (0-85%) always sits between the wallpaper and the UI.

## R6. CustomSplitContainer behavior contract

`custom_split_container.gd` is a Godot 4.6 port of a Godot 3.x splitter.
It must keep: side-by-side full-height layout of VISIBLE children only,
colored splitter bars with hover highlight + H-resize cursor, draggable
bars with extra grab padding, minimum-size clamping (children never shrink
below their minimums), drag ratio persistence across window resizes, and
automatic re-flow when children are added / removed / hidden. The
"Lock panel splitters" setting works by setting mouse_filter to IGNORE.

## R7. Card preview flip animation

1. Every reveal STARTS face-down on the card back cover
   (`textures/card_covers/cover.jpg`), then flips over to reveal the face
   ("turning the card over"), with a short face-down beat first.
2. Hovering a NEW card while a flip is still running kills the tween and
   starts a FRESH flip from the FIRST frame - never a hard cut to the end
   state.
3. Re-hovering the card that is already fully shown does nothing.

## R8. Preview card growth

The preview card image keeps its 24:35 aspect ratio: its height follows
the preview pane width (`width / ratio`). The height is capped at what
the pane can really offer (pane height minus the CardInfo minimum), so
the card keeps growing with the pane width until it fills the pane - it
must never stop at an arbitrary fraction of the viewport, and never
shrink below the base 120x175 minimum from the scene.

## R9. Theme system rules

1. A theme = folder in `assets/themes/` or `user://themes/` with exactly
   one `*.tres` Theme resource, optional `theme.cfg`
   (`name`, `dark`, `panel_alpha`, `desc_alpha`), and `textures/`
   overrides falling back to the `default` theme by identical path.
2. `panel_alpha` / `desc_alpha` are themeable; R2/R3 alphas are not.
3. Never assign `Window.theme` directly anywhere - popup windows inherit
   the theme from the scene root; an explicit Window theme breaks that.
4. All contrast helpers key off `dark` (explicit cfg key or
   auto-detected from the Panel background luminance).

## R10. Documentation and folder hygiene

1. Every asset / docs folder carries a `_.md` describing its contents -
   keep them updated when the folders change.
2. User-facing how-to / configuration docs live in `docs/`.
3. Agent-facing map / specs / rules / checkpoint live in `AGENT/`.
4. Scratch working notes go to `AGENT/_temp_md/` (see its `_.md`), never
   into docs or specs.
5. When a new spec or rule is agreed, update
   `AGENT/SPECIFICATIONS.md` / `AGENT/RULES.md` and `AGENT/CHECKPOINT.md`
   in the same change.

## R11. Delivery packaging

Deliveries are complete ZIP archives of the project (e.g.
`Deck-Editor-round<N>.zip`) that must download and extract cleanly - the
owner tests locally in the Godot 4.6 editor. Keep the archive
self-contained (project file, scenes, scripts, assets, cdb, lflist,
docs; no `.godot/` cache, no `.git/`).

## R12. Data / environment facts

- Godot 4.6, GL Compatibility renderer, GDScript only (no C#).
- Card data: ygopro `cdb` databases queried through godot-sqlite; every
  `*.cdb` in the cdb folders is loaded and merged (R13); all cards
  preloaded into memory at startup.
- Ban lists: `lflist.conf` (classic + fork formats); card limits respect
  the cdb `alias` field (alternate arts share limits).
- Card images: external pics folder (`<id>.jpg` / `.png`), async loaded,
  LRU cached, card cover fallback.
- The project is iterated in rounds: implement -> owner tests locally ->
  feedback -> fix. Regressions reported by the owner take priority.

## R13. Card database folder scanning

1. EVERY `*.cdb` file in `res://cdb/` and `user://cdb/` is loaded at
   startup, whatever its file name and HOWEVER MANY there are - no
   name is hardcoded except the PREFERENCE for `cards.cdb` to be
   merged FIRST (so it wins duplicate card ids).
2. SQLite allows at most 10 ATTACHed databases per connection, so the
   files are NEVER all attached at once: all sources are MERGED into
   one unified database (`user://cdb_cache/merged.cdb`), each source
   attached ALONE (attach, copy, detach) - the limit can never be
   reached. The merge is CACHED: the manifest (path/size/mtime +
   MERGE_VERSION) lists ONLY the sources that ACTUALLY merged, so it
   re-runs when a source file was added, removed, changed - or was
   skipped last time (a transient failure like a locked file is
   retried, never cached). A half-finished merge is never treated as
   complete: the manifest is deleted first, written only after the
   merge loop, and never by one-off merges. When MERGE LOGIC changes,
   bump MERGE_VERSION so existing caches rebuild once.
3. SQL built from concatenated string fragments must be PARENTHESIZED
   before the GDScript `%` format operator is applied - `%` binds
   TIGHTER than `+`, so `"a(%s)" + "b %s" % [...]` formats only the
   second fragment and leaks a raw `%s` into the query (round 11's
   bug). Write `("a(%s)" + "b %s") % [...]`.
4. Structure check against the STANDARD ygopro column set (constants,
   not anchored to any one file): `datas` needs all standard columns,
   `texts` needs id/name/desc (str columns optional, extra columns
   ignored). Columns are selected BY NAME, so column order differences
   cannot corrupt data. A file that is corrupt, not a database, or
   lacks the required columns is SKIPPED with a warning - it must
   never block or corrupt the editor.
5. On file-name conflicts between the folders, `res://cdb/` wins.
6. All queries go through the `all_datas` / `all_texts` TEMP views
   over the merged tables.

## R14. Background music always loops

Every music track - built-in, imported project file, or loose
`user://` file, ogg / mp3 / wav - is forced to LOOP at load time
(`AudioManager._force_music_loop`). Never rely on the file's own or
the import system's loop settings. SFX stay one-shot (never looped).

## R15. Duel formats are pre-Pendulum only

The duel setup offers ONLY rule sets from BEFORE the Pendulum era:
GOAT (2005), Master Rule 1 (2000) and Master Rule 3 (2011). The field
is the classic 5 monster / 5 spell zone layout per player - NO extra
monster zones, no pendulum zones. The MR4/MR5 presets stay in
`DuelConstants.FORMAT_FLAGS` for future rounds but must not appear in
the setup dialog until the owner asks for them.

## R15. Duel resource management (round 22, owner-mandated)

1. Board card meshes use the DOWNSCALED textures
   (`ThumbnailLoader.get_texture_small`, 176x256); full-size
   `get_texture` stays reserved for the deck editor grid, the card
   preview and the center reveal. A duel NEVER decodes a full-size
   image just to show a card on the field.
2. Card art loads LAZILY: a card's texture is requested only when its
   face can be seen (viewed side's hand, face-up board cards) or when
   it is about to be revealed. SET CARDS render the cover for BOTH
   sides (S23 round 27 revision) - no 3D art is loaded for own sets;
   the owner peeks through the hover / focus PREVIEW panel (card
   database, not the 3D texture). Deck piles stay cover-only.
   Prefetch per sync: viewed hand + both extra decks + the top 3 of
   each deck.
3. The duel engine is fed ONLY the cards of EVERY ydk the duel loads
   (primary + self-mode opponent + tag partner; alias targets + every
   token) via `CardDatabase.get_ocg_feed_arrays_for` - never the whole
   cdb. A deck left out of the feed plays at type 0 (broken
   identities) - the round-27 "player B" rule.
4. The CLIENT shuffles the ydk before feeding and mirrors the SAME
   order, resolved through the ENGINE's add_card redirect rules
   (extra-deck monsters -> extra pile whichever section lists them;
   non-extra cards listed in #extra -> main deck) so the feed and the
   mirror stay equal to the engine zone-by-zone (R17). (verified at
   the C level: the core never shuffles a fed deck; feeding
   [S1, S0, S2...] with seq 0..N makes the engine list == the mirror;
   draws pop the mirror's back). Shuffle effects resync via query.
   NOBODY shuffles decks or hands manually - the
   manual Shuffle Deck entry and the dummy's shuffle answer are
   forbidden.
5. Every dummy (practice opponent) response must be VALID - a rejected
   answer makes the core reply MSG_RETRY in a loop (the reported
   zone-pick freeze). Formats verified with build-ocg/hang/game_core.

## R16. The scriptlib must be complete and ordered (round 26)

The engine's lua environment gets EVERY non-card `.lua` of EVERY
script root preloaded (per-(root, file) dedupe - never per file name:
the bundled res://script subset must not shadow the pack's
constant.lua / utility.lua), constant.lua + utility.lua first within
each root, and the preload runs inside OCG_CreateDuel -
`set_script_roots` re-preloads into a live duel so the caller's order
can never leave `GetID` undefined. A card script that fails at load
leaves the card with NO effects (or worse, half-registered ones) -
treat any "attempt to call a nil value" from a card script as an
environment bug, not as a missing script.

## R18. Set cards are face-down to everyone; the owner peeks via preview (round 27, owner-mandated)

1. A set card on the field renders its COVER for BOTH sides - the
   owner's sets included (owner: "it should be face-down set if these
   are but can see their preview when hover or focus on them").
2. The owner's knowledge lives in the PREVIEW GATE, not the render:
   own field cards (incl. sets) are previewable on hover / keyboard
   focus; the opponent's only when face-up. Round 26's
   art-up-for-owner rendering is REVERTED.

## R19. Field cards must win the pick ray over their zone tiles (round 27)

Zone tile colliders stay BELOW the card colliders (thin, low boxes -
the card lying on the tile is the closer collider and receives the
click / hover). During a ZONE selection all card picking is off
(cards would swallow the ray aimed at the tiles); during a CARD
selection the tiles' picking is off. A taller tile collider eating
every field-card click was the round-27 "cannot interact with
field's cards" root cause - never raise the tiles above the cards.

## R20. The deck feed mirrors the engine, and the engine is fed every deck (round 27)

See S25/S26: the card database feed covers every deck in the config,
and the feed/mirror resolution follows the engine's add_card
redirects exactly (R17 zero-desync holds for mis-built decks too).

## R21. F12 and duel keys work without GUI focus (round 27)

Duel keyboard routing goes through `_unhandled_input` (not
`_unhandled_key_input` - that one only fires along the GUI focus
chain and the duel scene has no focused control by default: F12,
Tab / arrows / Enter / B / M / E / Esc were all dead until a 2D
button happened to be clicked). The debug console always opens via
F12, the top-right Debug button, and its "Open folder" button
reveals user://debug in the system file manager (the saved JSONL
files live in the hidden user:// directory).

## R17. The mirror is verified, not trusted (round 26)

The duel debug recorder (DuelDriver.debug) compares the client's
board mirror against the engine's own zone queries after every
message batch. A duel release is only considered clean when single /
self / tag / puzzle TestDuel runs report ZERO desyncs and zero core
errors; the JSONL auto-dump (user://debug/) is the reproduction case
whenever a desync exists. Never disable the verification to "fix" a
report - fix the mirror.

## R22. The player answers every decision the engine asks THEM (round 29)

Tribute summons (SELECT_TRIBUTE) and synchro/xyz/ritual material
picks (SELECT_SUM) are answered by the PLAYER through the glow /
thumbnail-popup / Confirm flow - never auto-picked "first monsters
left to right". The only auto-answered prompts left are the ones
with no dedicated UI yet (counters, sorts, unselect, announces -
documented in docs/duels.md), and every auto-answer must stay VALID
(a rejected answer MSG_RETRY-loops the engine).

## R23. Forced chain prompts never offer Pass (round 29)

The core REJECTS a -1 answer while MSG_SELECT_CHAIN is forced
(playerop.cpp: `if(!forced && returns == -1) return TRUE` then
`< 0` -> MSG_RETRY). The chain popup hides the Pass button while
forced and says "This activation is forced - pick a card"; free
prompts keep Pass. Never re-introduce a cancel path on a forced
select - it reproduces the battle-resolve "not a valid choice"
retry loop.

## R24. Card art is loaded BEFORE it is shown (round 44)

Every paced 3D spawn / move / refresh path and every popup thumbnail
uses CardThumbnailLoader.get_texture_small_blocking (main thread): the
art - or the themed COVER when the file is missing / fails to decode -
is applied BEFORE the mesh enters the scene or the transition starts.
A texture popping in mid-animation is a bug. Bulk prefetches (deck
tops, pile viewers) keep the ASYNC path.

## R25. ONE duel popup instance, one canonical chrome (round 44)

The duel scene owns exactly ONE DuelPopup (scenes/reusable_components/
DuelPopup.tscn): every engine prompt UI runs through it (question
modes + card-list modes). Never add a second prompt panel beside it -
the "popup behind a popup" class of bugs died with the merge. The
attack-target SELECT_CARD is answered on the 3D board alone (the
glowing monsters are the pick UI) - no popup for it.

## R26. Hand rows are STRAIGHT shared-rotation strips (round 44)

Both hand rows share ONE rotation each (near: HAND_RECLINE + the row
center yaw; far: standing backs square to the viewer). No per-card
billboarding (it fanned the row into an arc), and the paced flights
target `_hand_rest_rotation` so they land exactly where the per-frame
loop holds the card (no end-of-tween snap). Sync paths never re-tween
a card that is mid-animation - only the event's own paced handler
retargets it.

## R27. Popups center exactly; titles never trim; no title thumbnails (round 45)

EVERY DuelPopup placement is an exact pane center (`_apply_placement` ->
`_center_now`): the smart positioning (CENTER_TOP question slots,
near-anchor placement, hand-band avoidance) is retired - never
reintroduce anchor / hand-band logic. The popup title autowraps instead
of trimming (no `clip_text` / `OVERRUN_TRIM_ELLIPSIS` on the title), and
NO popup mode renders a thumbnail beside the title (the title chip API is
a kept-but-ignored no-op). An empty chains list hides the picking
section entirely (title + Pass, no empty selection box).

## R28. ATK/DEF is one zero-separation 3D HBox at the zone's local bottom edge (round 45)

Every monster zone's stat line is ONE HBox3D - [ATK] ["/"] [DEF] with
`separation = 0` - positioned at the zone's LOCAL bottom edge (the edge
nearest the zone's owner). Pile counters are real depth-tested 3D labels
above their own pile top (they ride the stack height, never the view
ray): zone texts never float over out-of-zone items (the hand row).

## R29. Hand cards billboard through the CAMERA PLANE (round 45)

Both hand rows' shared rotation IS the camera's basis (card.rotation =
camera rotation - the standard camera-plane alignment; the far row flips
PI around the camera's up so the backs face the viewer). Never go back
to per-card look-at billboards (fan) or fixed 3D recline angles (skew).
While the paced timeline is behind the state (`set_timeline_ahead`),
hand cards without views stay off-board until their DRAW / MOVE event
plays - never eagerly create views at final hand slots (the
appear-then-teleport draw glitch).

## R30. Monster defense rotation is CLOCKWISE (round 45)

`DuelCardView.board_rotation` applies POS_DEFENSE as a yaw offset of
MINUS 90 degrees (clockwise from each side's own view of the table).
Never flip the sign back.

## R31. Hand arrivals are ONE tween-animated GROUP (round 55/61,
   owner-mandated)

The owner's golden rule: "ORDER IN ANIMATION IS MATTER, TWEEN
ANIMATIONS NEED MORE FOCUS AND UNDERSTANDING, ORDER NOT BY ANIMATION
OF SINGLE CARD BUT BY A TWEEN ANIMATED GROUP. FLEXIBILITY AND
REALISTIC MOVEMNTS OF CARDS MATTER TOO".
1. Every arrival into a hand row (MSG_DRAW deals, MSG_MOVE into the
   hand) is REGISTERED in the row's arrival flight-group ledger
   (hand_animator) when its flight starts.
2. The ONE flat resort pass (recenter_hand) is scheduled per GROUP
   and runs ONLY after the group's last member's REVEAL is confirmed
   (round 61: the arrival phases are ADD -> LAND -> REVEAL -> SETTLE,
   each riding the card's own flight-completion promise - the covered
   flight lands first, the in-place reveal flip plays at the landing,
   the settle applies the solved layout afterwards; a hidden arrival
   - the far side's hand - lands covered and settles directly). Held
   while the row still has QUEUED arrivals (cards whose presentation
   event has not played yet; deadline-guarded at 1.6 s). A draw + an
   add in one batch, or two adds back to back, produce exactly ONE
   visible resort - NEVER one recenter per arrival.
3. While a group is active NO layout path re-solves the row or
   displaces the resting cards (pane resizes and camera-drift
   included): the flights re-aim at the row's CURRENT append edge
   (`arrival_append_target`) and the group's pass re-solves everyone
   after the last landing. The pass never re-aims a group member
   mid-air either.
4. Per-card hand states: PENDING (no view, no marker, nothing touches
   it) / FLYING (in the ledger) / LANDED (at its append slot, awaiting
   the pass) / SETTLED (at its solved slot - the pass is idempotent)
   / REVEALED. Hand states: STEADY / DEALING / RESORTING.
5. The left-to-right row order IS the engine state order (the near
   player's index 0 is the leftmost); every pass and shuffle deal-out
   maps by the PRESENTED index, never the raw state index.

## R32. Board-pick bars overlay the TRUE projected console strip (round 55)

The thin bars (MODE_PICK_STATUS: zone picking, attack-target status,
unselect) center on the phase console's projected rect as built from
the strip's own corner MIN/MAX - never on a rect that includes the
pane ORIGIN (`Rect2().expand(point)` pins the top-left at (0,0) -
the "always at top left" regression). No usable anchor -> the exact
pane center.

## R33. Pose changes TRANSITION, they never snap (round 55)

1. A paced field-card refresh (POS_CHANGE / SET / flip-summon /
   summon) computes the destination pose (pose_rotation_for) and
   ANIMATES the rotation through the tween (quaternion slerp with the
   position glide in ONE tween): a turn beyond ~11 degrees reads as a
   FLIP (0.38 s), anything else keeps the 0.22 s slide. apply_pose()
   stays the SNAP path for spawns and drain-time syncs only.
2. A paced MOVE never snaps the destination pose onto the mesh at
   spawn: the flight slerps into the destination zone's own pose (a
   SET spell flying from the hand turns cover-up mid-air).

## R34. Resolve moves leave AFTER the resolve - never immediately (round 53/55)

A field card (MZONE/SZONE) sent to the grave / banished pile waits:
(1) a playing embedded effect animation out first (the activation
echo), then (2) when no animation is on screen (off / already ended),
an EFFECT-sent move (REASON_EFFECT) holds the RESOLVE BEAT
(RESOLVE_BEAT = 0.35 s) before the flight. Battle destroys
(REASON_BATTLE) and cost sends keep their own pacing; Instant playback
and fast-forward replays skip the whole gate by design.

## R35. The render FACE carries through a flight (round 61, owner-mandated)

Turning a face ON at take-off is safe (the art shows while the card
turns); turning a face OFF is DEFERRED to the flight's own completion
(defer_flight_done -> note_face(false)) - NEVER a take-off face-off:
hiding the front quad while the card still stands at its face-up pose
back-face-culls BOTH quads and the card "blackout and disappear"s
(the hand->deck return class). Hand arrivals land COVERED
(_hand_covered_rotation) and flip face-up IN PLACE at their own
landing (R31's reveal phase) - never a face popped on at the add.

## R37. The hand displaces IN PARALLEL; only the engine shuffles; the
## padding is valved (round 71, owner-mandated)

"WHEN ADDING OR DRAWING NEW CARD(S), OR MOVING CARD(S) OUT OF IT,
SHOULD BE HAND CARDS DYNAMIC DISPLACEMENT JUST IN TIME PARALLEL TO THE
CARD(S) MOVEMENT FROM/TO HAND ... IF NOT BY THE OCGAPI ITSELF, THEN
SHOULD BE ONLY SHUFFLING HAND CARDS AFTER REVEALING CARD(S)":

1. ONLY a MSG_SHUFFLE_HAND playback runs the gather+deal privacy resort
   (coalesced per run - r70). NO client-initiated resort wave exists:
   after a plain draw / add the post-confirm settle is the idempotent
   no-op (it must move NOTHING). Never re-add a client-side
   "re-arrangement" pass after arrivals.
2. Arrivals land at the row's END (the LAST index) and the RESTING row
   re-solves + glides to the new-count slots in the SAME INSTANT the
   arrival's own flight starts (parallel_arrival_solve at the flight
   start - the r70 append-edge hold is retired). The append-edge
   landing stays ONLY for the held cases: queued hand departures, or a
   QUEUED MSG_SHUFFLE_HAND (its own resort owns the shape).
3. A departure's gap-close rides the leaver's own outbound flight -
   NEVER held for a queued shuffle (the hole sitting until the gather
   was the owner's "a time gap in place of loops").
4. THE PADDING VALVE: inter-event pacing holds compress (factor
   clamp(6 / backlog, 0.25, 1.0)) once more than 6 events sit queued -
   the state runs whole turns ahead of the paced playback, and serial
   full-size holds starved it until hand events played tens of seconds
   late (the deck-return "stay in hand" report). The animations
   themselves never compress; the completion barrier still serializes
   every group.
5. An event whose animations the COMPLETION BARRIER already waits
   (the shuffle's gather+deal, the deck reseat glides) holds only a
   short pacing beat afterwards (0.10-0.15s) - never the animation's
   own span again on top of the barrier.

## R36. Pile VIEW lists flip at the card's OWN tween completion
(round 61, owner-mandated)

"DUEL CARD LISTS LIKE DECK, HAND, GRAVE, BANISH, EXTRA DECK AND
FIELDS MUST BE REALTIME, SEQUENCED, SYSTEMATIZED WITH EVENTS AND
ANIMATION TWEENS, IN A REALISTIC MANNER OF INDIVIDUAL CARDS": a pile's
VIEW membership - the badge count, the stack height, the pile-top
interactivity - gains a card when the card's OWN tween lands (the
per-card pile-flight ledger, board_sync.register_pile_flight), never
at its event's take-off and never as a batch flip; `_update_pile_badges`
/ `_mark_pile` read the state size minus the in-flight ledger. Source
piles lose the card at take-off (the state dropped it, the card
visibly lifts off). Hand-TARGET reads are PURE (`_hand_slot_at` /
`_hand_marker_x` clamp and never mutate the row): the retired
_append_hand_marker phantom-append is what looped the resort 2/3/4x
- never reintroduce a mutating target read.

## AR-ANM (round 73 - the animation & list-flow binding rules)

The full specification lives in [ANIMATION-SPEC.md](ANIMATION-SPEC.md)
(= docs/animation-rebuild-spec.md, rev 3). The SHORT canonical map of the
same law - the round-history defect analysis, the general flow mechanism
(three streams + the projection), THE ORDER OF PLAY stages 0-8, and how
order & tweens apply to one card's / a bunch of cards' 3D meshes at
event tween - lives in
[FLOW-AND-TWEEN-ORDER.md](FLOW-AND-TWEEN-ORDER.md) (round 74,
owner-mandated). Read the short map first; if the code and it disagree,
the code is wrong. These are the OWNER-BINDING rules agreed in round 73 -
violating one is a regression even if the code "works":

1. **The mesh IS the list (L6).** Every MOVE playback consumes the
   EVENT's own destination (`e["to"]`) - never the card's current
   (batch-advanced) state. A returned card's mesh must land INSIDE
   the destination pile, absorbed, before the next phase may run.
2. **The composite return chain reads as four phases (E1):** the
   departures -> the meshes land INSIDE the deck -> the VISIBLE
   full tracked shuffle wiggle -> the draws fly out. The shuffle is
   never a 0.08s stub, and the draws wait the wiggle's end.
3. **The barrier never leaks (R8).** An event's group completes (or
   snaps) before the next event starts - the budget renews on every
   task completion; expiry snaps the group; a silent leak is a
   defect.
4. **ONE speed value (P5).** There is no Instant/Fast/Normal/Slow
   list. The single `duel_anim_speed` float multiplier scales EVERY
   animation - the embedded effect / summon animations included.
   Never add a new unscaled animation span.
5. **The privacy resort is untrackable (SH5).** Hidden-hand shuffles
   gather ALL cards simultaneously, horizontally straight, into ONE
   indistinguishable center stack; the order changes under the
   stack; the deal-out goes by the new order. No per-card stagger
   or z-step may exist during the gather/stack.
6. **add -> reveal -> confirm -> the regroup (SH6).** A queued or
   playing hand CONFIRM holds every row solve; the row regroups
   only after the reveal's OK.
7. **The view switch re-faces (T4).** set_perspective refreshes the
   face + rotation state of BOTH rows' hand cards, the held/riding
   rows included.
8. **The order of play is canonical (spec 4.5).** Engine stream ->
   state apply + L1 instructions -> enqueue -> one lifecycle at a
   time (clusters) -> the event's own animation -> the barrier ->
   finalize + complete -> the beat -> the drain reconcile. Nothing
   reorders the engine's stream.
