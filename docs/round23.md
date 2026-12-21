# Round 23 - the owner's second live pass: seven defects, fixed (r73)

## What the owner reported (and what each turned out to be)

1. **"Cards returned to deck stay in hand instead of going to deck and
   return ... SO SHOULD BE THE RELATED 3D MESH TOO"** - THE FOCUS. The
   r73 probe reproduced it SYNTHETICALLY and caught the root cause
   live: `board_sync.animate_move` derived the whole flight from the
   card's CURRENT state (`card.loc`, `card.seq`). Because the engine
   applies WHOLE BATCHES at parse time (the state runs ahead), a leaver
   that the same batch's draw brings BACK already read `card.loc =
   HAND` when its own deck-return MOVE played - the playback flew the
   mesh to a HAND slot as an "arrival" and the deck NEVER received it.
   The fix (rule **L6**): the flight consumes the EVENT's own
   destination - `e["to"]` (the L1 instruction's `to_loc / to_seq`) -
   for the view stamping, the branch decision, the flight target, the
   pile ledger and the landing pose. The state's list semantics were
   already exact (verified since r71); the MESH now follows them.
   Together with rule **E1** (the chain's four VISIBLE phases: the
   departures -> every mesh lands INSIDE the pile -> the FULL tracked
   shuffle wiggle, 0.42 s, never the old 0.08 s stub -> the draws fly
   out after it), the composite flow now reads exactly as the owner
   ordered: removed from the hand list -> moved/added to the deck list
   (the mesh inside) -> the random shuffling VISIBLE -> the drawing.
2. **"spell/trap sending to grave happened after the first card of the
   event finished its tween and before the others"** - rule **R8**: the
   completion barrier had a hard budget that could silently EXPIRE and
   leak the half-finished group into the next event. It now RENEWS on
   every task completion (a liveness signature over the director
   channels, the card flights and the hand ledgers) and SNAPS a
   genuinely-stalled group - never a leak, never a hang.
3. **"in self duel mode, card textures of current player blacked out
   when switch view"** - rule **T4**: the perspective swing only
   re-laid the rows; the HELD/RIDING rows (queued departures, an active
   group, a queued shuffle or confirm - exactly the state during a
   mid-flow select prompt) never got a face refresh, so the
   previously-far side stayed covered toward the new viewer.
   `set_perspective` now re-faces BOTH rows (turning a face ON is
   always safe; turning OFF defers to the flight's completion).
4. **"some tweens and animations not respecting events and resolving
   order"** - codified as **THE ORDER OF PLAY** (spec rev 3 section
   4.5, reproduced in AGENT/ANIMATION-SPEC.md): the canonical stages
   0..8 from the engine stream to the drain reconcile.
5. **"remove speed selection list instant normal fast slow, and let it
   only by that value"** - rule **P5**: the gear list is GONE. ONE
   "Animation speed" slider (0.25x..3.00x, stored as the
   `duel_anim_speed` float; legacy int indices migrate once) scales
   EVERY animation - including the EMBEDDED effect / summon
   animations, which previously ran in REAL time and froze the board
   1.3-1.5 s each (the r71 probe's biggest dead spans). The duration
   factor is 1/speed; >= 200x is the instant / fast-forward path used
   by the headless probes and replay fast-forward. Additionally
   (**P6**) the backlog catch-up now compresses the echo WAITS (0.45 s
   cap) so a deep queue never starves behind serial echoes.
6. **"hand shuffling ... make players able to see where a card in hand
   even facedown"** - rule **SH5**: the resort rebuilt. ALL cards move
   horizontally STRAIGHT to the row's center SIMULTANEOUSLY (one
   delay, one 0.28 s span, arc 0 - the old per-card stagger and
   z-step stack were the leak), forming ONE indistinguishable stack
   (1.2 mm Y offsets only); the order changes under it; the deal-out
   goes by the new order. The probe measures the gather peak at 0.000
   worst |dx| from center.
7. **"hand shuffling happens when adding a card to hand before reveal
   it"** - rule **SH6**: a QUEUED or PLAYING MSG_CONFIRM_CARDS now
   holds every row solve (per-side confirm-pending markers, refreshed
   at enqueue / pop / lifecycle end). The arrival lands at the append
   edge, the row's other cards NEVER regroup while the reveal is
   pending, and the regroup lands through the drain settle AFTER the
   OK: add -> reveal -> confirm -> the regroup.

## The specification

`docs/animation-rebuild-spec.md` is now **Revision 3** (rev 2 archived
at `docs/archive/animation-rebuild-spec-r2.md`), and - per the owner's
request - the spec now lives in the agent workspace too:
**`AGENT/ANIMATION-SPEC.md`** (registered in AGENT/README.md, binding
rules summarized in AGENT/RULES.md, status in AGENT/CHECKPOINT.md).
Rev 3 adds: section 1.5 (the D6-D12 defect round), **section 4.5 THE
ORDER OF PLAY** (the owner's "tell in it the order of event, resolving,
tween animation"), the new rules L6 / E1 / R8 / T4 / P5 / P6 / SH5 /
SH6, and the rev 3 change log (section 16).

## Verification (the iron rule)

- `tests/all_scripts_check.gd`: **185/185 scripts, 0 failures, ZERO
  script errors** (the placeholder-substitution trap of rounds 66/67
  was checked explicitly - every changed file passes a standalone
  parse).
- `tests/r73_check.gd/.tscn` (NEW, the live probe at REAL Normal
  speed): **22/22 PASS** - the chain's four phases (the row exact, the
  meshes rest inside the pile, the wiggle a real tracked 0.59 s
  animation, the deals strictly after the wiggle, the identity
  round-trip), the burst barrier (the spell flies only after ALL
  tributes), T4 (the swing re-faces both ways, no dead quads), P5 (the
  factor plumbing + a 0.30 s flight landing in 0.15 s at 2.0x), SH5
  (the single center stack + one choreography), SH6 (the held row +
  the post-OK re-solve), and the log integrity (0 non-terminal, 0
  unconsumed, 0 UNPLAYABLE).
- Regressions: r72_check 16/16, r69_check 29/29 (the speed-scale
  checks now pass through the legacy-index migration), r55_ui_check
  19/19 (the resolve-beat check pins 1.0x first), format_check
  520/520, r70_probe (INSTANT) RESULT: PROBE DONE retries=0, r71_probe
  (NORMAL, real millennium + Reload scripts) STAYS-IN-HAND: none,
  FAR STUCK: none, retries=0.
- The r55/r70/r71 probes were adjusted to the new speed model (the
  previous-speed capture keeps the VARIANT instead of casting to int -
  an int write of a float 1.0 re-migrated to the old "Fast" index).
