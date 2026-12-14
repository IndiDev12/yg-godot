# Round 19 - the field rebuilt as outlined zones + working phase
# buttons + a real contextual menu

## What was reported after round 18

1. The duel field's layout read as "totally broken" and the zone
   texturing was wrong: the painted `field.obj` mesh relied on
   `load()` of textures that were never editor-imported, so the mat
   fell back to a flat dark gray and its hand-tuned scale/offset had
   nothing to anchor to.
2. Cards still showed the dark cover instead of their art ("blacked").
3. The phase buttons "between players fields" were not established
   (they floated above the far edge and only ever appeared when a
   transition happened to be allowed, so most of the time they simply
   were not there).
4. The contextual card menu's actions were incomplete (Special Summon
   missing), its position/layout were off and the flow did not feel
   like it worked.

## The field: one outlined square plane per zone

The OBJ mesh, the painted texture and the pile icon textures are gone
(`assets/duel_field/` is no longer referenced). Each zone is now a
flat `PlaneMesh` wearing a GENERATED outline texture (runtime
`Image` -> `ImageTexture`: white border + corner accents + faint
fill), tinted per zone type - amber monster zones, teal spell zones,
green pendulum zones, gold extra monster zones, violet field zone,
neutral piles with DECK / EXTRA / GRAVE / BANISH captions on the mat.
Nothing can fail to import, nothing needs lighting, and every cell is
readable at any zoom. The mat itself is a two-tone unshaded plane pair
(dark void + green mat + lighter center band). Every material in the
scene remains UNSHADED direct albedo - no lights, no PBR.

## The cards: QuadMesh faces, never blacked

- Card faces are Godot's built-in `QuadMesh` primitives (guaranteed
  winding + UVs) with `CULL_DISABLED` materials - a winding/culling
  edge case can never blank the art again, from any viewing angle.
- The thumbnail pipeline is wired DIRECTLY into the 3D view
  (`DuelView3D` listens to `CardThumbnailLoader.thumbnail_loaded`
  itself), so every loaded texture reaches every matching card face
  even if the scene-side listener is busy.
- The images folder auto-probes `res://pics`, the executable's `pics/`
  and `../pics/` when neither the setting nor the default path exists -
  dropping a `pics` folder next to the game just works.
- When most card faces fall back to the cover (missing images), the
  duel HUD now SAYS so once: "Card art not found for N cards - set
  your images folder in the editor's Settings" instead of silently
  looking like black cards.
- Face visibility is zone-aware now: deck / extra stacks always show
  covers, grave / banish are public, your hand faces you.

## The phase buttons: a real strip between the fields

TO BATTLE / TO MAIN 2 / END TURN sit as a fixed vertical strip in the
center band BETWEEN the two player fields (right of the extra monster
zones), billboarded to always face your view. While YOUR command
prompt is live the whole strip is ALWAYS VISIBLE - allowed buttons are
bright gold and clickable, not-allowed ones are dimmed and inert (no
more buttons that silently never appear). The strip mirrors itself
when the self-duel camera swings to the far side. Keyboard shortcuts:
**B** = to battle, **M** = to main 2, **E** = end turn.

## The contextual menu: complete actions, proper placement

- Actions are derived from the LIVE pending prompt straight out of the
  driver (never a stale copy) and now cover the FULL idle command set:
  **Summon, Special Summon (extra deck), Set monster, Set card, Change
  position, Activate** + **Attack / Activate** in battle + **View**.
  ("Special Summon" was missing entirely before - extra deck monsters
  could never hit the field through the menu.)
- The menu is a styled dark rounded panel with a gold header (the card
  or pile name), full-width action rows with hover/press styling.
- It flips to the LEFT of the card when the card sits in the right
  half of the pane and clamps itself fully inside the pane - no more
  menus floating off-position.

## Also

- `DuelMessages`, the driver freeze guards, the 7-byte reposition
  entries, `physics_object_picking` on the duel viewport and the
  click-through prompt bar all remain from round 18 (regression-free
  base).
- The hand billboarding, hover/focus lifts, selection glow, zone
  highlighting, camera fit and splitter responsiveness are unchanged.

## Verify (60 seconds)

1. Start a duel: outlined zone squares cover the whole mat (amber
   monster row, teal spell row, gold shared EM row, named piles), no
   dark-gray void where the painted mat used to be.
2. Card art shows on every face-up card you can see (your hand, your
   field, both graves). If the images folder is missing the status
   line tells you exactly that.
3. The phase strip is there between the fields during your whole
   turn - TO BATTLE lights up in main phase, TO MAIN 2 + END TURN in
   battle phase; dimmed buttons never respond. B / M / E keys work.
4. Click a hand monster: the menu opens next to it with Summon; click
   an extra-deck-capable card: Special Summon appears; click your
   monster in battle: Attack appears. Every action actually plays out
   on the board.
