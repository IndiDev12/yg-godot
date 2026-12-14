# Round 18 - engine fixes + the reference duel field

## What broke before (and why)

Moving the EDOPro script pack (official/goat/rush/... subfolders) into
`user://script` made the duel **freeze on start**. Three stacked causes:

1. **`is_card_script_name` bug (gd_ocg)** - the check ran over the file
   name INCLUDING `.lua`, so "c12345.lua" never matched "c + digits".
   `preload_scriptlib` then force-loaded ALL ~22 000 card scripts at
   duel creation, each OUTSIDE the core's card-script context
   (`self_table`/`self_code` unset) -> the "attempt to index a nil
   value (local 's')" error spam, a multi-second start stall and cards
   left without effects. Fixed in the Rust source (the ".lua" suffix
   is stripped before the match); the extension was rebuilt (with two
   new core patches, below).
2. **Invalid responses -> MSG_RETRY storm** - the practice dummy
   answered every select with `-1`, which the core rejects for
   non-cancelable selects (UNSELECT_CARD expects `[1][idx]`/`[-1][-1]`,
   TRIBUTE/COUNTER/SUM/ANNOUNCE_* need their real formats). Each
   rejection re-asks; the pump loop had no guard on that path and the
   RETRY-only buffers (65 535 packets per spin) ballooned the heap
   until the OS killed the process (the 2.9 GB OOM). The dummy now
   sends core-verified answers for the command prompts (idle / battle
   / forced chains), retries are counted even when the select is
   re-sent, and the pump loop has hard caps (iterations, wall-clock,
   duel budget): a rejected auto-answer escalates - cancel once, then
   end the duel with a visible message instead of spinning forever.
3. **Driver re-entrancy** - the scene's auto-answers ran during
   `prompt_ready` emission and re-entered `pump()`, recursing one frame
   per engine answer. Responses arriving mid-emit are now consumed by
   the running loop (`_pump_dirty`).

Also fixed: a message-parse bug (the id was read twice, desyncing every
event), `MSG_SELECT_UNSELECT_CARD` responses (mode 0 is invalid for
this core), ANNOUNCE_RACE/ATTRIB popcounts, ANNOUNCE_CARD needing a
real card code (CardDatabase lookup), the idle-prompt reposition list
reading 7-byte entries (a 10-byte read desynced the packet, garbled the
phase flags and locked the duel into an endless MSG_RETRY loop), and
RETRY storms are folded into one event in `DuelMessages.parse`.

## Core patches (rebuilt libocgcore.a + libgd_ocg.so)

- **Lua instruction budget** - a count hook (re-armed per script load /
  coroutine resume) errors after ~134M instructions, so an infinite
  Lua loop in a card script aborts that effect instead of freezing the
  app.
- **Event-cycle guard** - the OCG_DuelProcess do-while caps at 50k
  iterations / 2 s (it only spins when NO message is produced).

The binary is statically linked (the whole ocgcore + its Lua live
inside `bin/libgd_ocg.so`, guarded through the exception-safe
`gd_shim.cpp` wrappers) and glibc-patched down to 2.2.5-era symbol
versions, so it loads on Ubuntu 22.04 / WSL and newer.

## Script packs: sub-folders are searched now

`c<passcode>.lua` card scripts load ON DEMAND (never force-preloaded),
searched in this order:

1. the ROOT of every script root (`res://script`, `user://script`) -
   flat layout
2. every ONE-LEVEL sub-folder of the roots (EDOPro pack layout:
   `official/`, `goat/`, `non-official/`, `pre-errata/`, `pre-release/`,
   `rush/`, `skill/`, `unofficial/`, ...)

The shared scriptlib (`constant.lua`, `utility.lua`, the
`proc_*.lua`/`procedure.lua` family) is preloaded from the ROOTS only
(one shared scriptlib - sub-folder helper files are deliberately NOT
preloaded, each pack folder carries its own and mixing them would
clash). So you can drop a full EDOPro script pack into `user://script`
EITHER flattened or with its sub-folders intact - both work, and a
flat `script/c123.lua` wins over a `script/official/c123.lua`.

## The reference duel field (old Godot 3.5 project port)

`duel_view_3d.gd` renders the field the way the old
`old_godot_3.5.x_dueling_field` project (duel_fieldv2026.tscn) looks,
but fully in 3D - no 2D card layers, no 3D/2D switching:

- **the old repo's finished field mesh** (`assets/duel_field/field.obj`
  - parsed at runtime by a minimal OBJ loader, no editor import
  needed) with its painted texture (`field_texture.png`), scaled to
  cover the board
- **NO lights at all** - every material in the scene is UNSHADED
  direct albedo texture (the old repo's `Material.*` are
  `flags_unshaded` too). No PBR, no physical lighting: the textures
  are the whole look, at full brightness (the "dark field items" fix)
- the interactive zone tiles sit on top of the painted mat (hover
  highlight, click picking - same as before)
- **hand cards are billboards** - every frame each hand card rotates to
  present its face to the camera (the old game's 2D hand look),
  wherever the camera is
- **pile icons** - the old repo's deck / extra / grave / removed icons
  are painted under each card stack
- **the phase strip** - TO BATTLE / TO MAIN 2 / END TURN as real 3D
  billboarded buttons wearing the old repo's phase-button texture,
  floating above the far field edge; each only appears while the live
  engine prompt actually allows that transition (the old game's
  always-lit SP/DP/MP1/BP/MP2/EP row, but honest)
- pop-ups and the card info panel stay 2D UI, exactly as before

## Testing

```
godot --headless --path . res://tests/TestDuel.tscn
```

boots the REAL duel scene with the Gem-Knight deck: synthetic mouse
hover + click through the full input pipeline (window -> gui picking ->
SubViewportContainer -> SubViewport -> 3D physics picking), the
contextual menu opens, a summon is placed through a zone click, then
the duel auto-plays while counting RETRY loops and core errors, and a
PASS/FAIL summary is printed. `DUEL_TEST_MODE=self|tag` runs the other
duel modes.

## Known issue (next round)

A rare deep-turn state (~turn 8-9 with a fully scripted deck) can make
the core enter a slow event cycle inside ONE process() call: the app
freezes and the core's own heap grows until OOM. The driver budgets
(10 s burst / 30 s engine / 400 prompts / 256 KB query blocks) end the
duel cleanly in the message-loop variants, but the single-call hang
needs a core-level repro. `DUEL_DEBUG_RAW=1` env dumps pump/batch
traffic in the driver to capture one when it happens.
