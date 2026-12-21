# Round 22 - the animation & list-flow rebuild, established (r72)

## What the owner decided

The owner reviewed the rebuild specification (rev 1) plus an external
review, the review's per-rule decisions were folded into the spec as
REV 2 (`docs/animation-rebuild-spec.md`), and the owner gave the go:
"now establish it".

## What was established (rule by rule, per the spec's 7-phase order)

1. **The presentation instruction model (L1/R1/A4/R5)** - NEW
   `gdscripts/duel/state/presentation_log.gd`. Every list-flow event
   emits exact-object instructions AT APPLY TIME (built by the same
   code that mutates the state - `event_apply.gd` now emits
   REMOVE/INSERT for every draw and move, SHUFFLE for the deck /
   hand / extra shuffles, REORDER for tag swaps and swaps, REVEAL for
   confirms), each carrying a unique id, the source event, the exact
   Card references, a status machine (PENDING -> PREPARING -> RUNNING
   -> exactly ONE terminal) and the uniform completion vocabulary
   (COMPLETED / SNAPPED / CANCELLED / SUPERSEDED / OWNER_LOST /
   FAILED). Every applied event is stamped with a monotonic
   `_stream_index` so the instruction stream is a function of the
   ENGINE event stream only - batching is transport (R5).
2. **The presented duel state (L3/R4)** - NEW
   `gdscripts/duel/state/presented_duel_state.gd`: the ALL-ZONE
   presentation projection as a pure fold of CONSUMED instructions
   (the proven hand-row projection kept as the hand zone; pile counts;
   presented field-slot occupants; the transit set), the derived
   pending/departing track (exact by construction), and the drain
   DETECTOR (`compare_with_state`) whose corrections are counted,
   never visible as a regroup.
3. **The primitives (A1/R6/Q5)** - NEW
   `gdscripts/duel/anim/primitives.gd`: the four list-motion
   primitives (REMOVE-FLIGHT / INSERT-FLIGHT / IN-ROW-REORDER /
   PILE-SHUFFLE), the presentation-effects category (flip, reveal,
   activation, summon, attack, battle, banner - never list
   operations), the ONE message->primitive table, the blocking
   classification, and the Q5 decision (the LOCAL side's hand
   shuffle plays the LIGHT REORDER GLIDE - the opponent keeps the
   full privacy resort; self mode glides both sides).
4. **The dependency scheduler (L4/A3/P1/P2/P3/SH2)** - REBUILT
   `gdscripts/duel/sequence/duel_sequence_controller.gd`:
   - stage 3 is the PURE FOLD of the event's instructions (L2 kills
     the per-message match block, the untagged-draw tail-index math
     and the lookup_departing slot guess - `animate_move`'s play-time
     slot fallback is now the UNPLAYABLE + drain-snap path);
   - the D1 composite flow [MOVE hand->deck, SHUFFLE_DECK, DRAW]
     presents as ONE CLUSTER: the shuffle starts when every in-flight
     deck INSERT landed (`_await_pile_quiet`), the draw starts when
     the shuffle's shortened wiggle (Q4, 0.08s) completed, ONE barrier
     and ONE beat close the cluster (P1);
   - the shuffle-run coalesce survives MESSAGE-BATCH SEAMS (SH2):
     the per-side run marker stays open until an order-DEPENDENT
     event breaks it (a draw into the side, a move from/to its hand,
     a confirm on it, its tag swap) - never a batch boundary (R5);
   - the backlog catch-up is WORKLOAD-AWARE (P2): pending cluster
     count / estimated remaining duration / the oldest unpresented
     event's age (triggers 3 / 2.5s / 1.5s, tunables per spec
     section 14), compressing ONLY disposable beats - the
     resolve-move's real-time dependency wait is never compressed
     (`_event_delay_parts`).
5. **The hand layout solver (A8/Q5)** - `hand_animator.gd`: ONE pure
   `solve_row` (returns target transforms; starts no tweens), the
   arrival / departure waves are controllers over it, and
   `glide_hand_reorder` plays the local side's decided light glide
   following the engine's exact permutation.
6. **Pacing + textures (T1)** - enqueue-time prewarm of EVERY card
   the batch names (both sides); the flight paths bind NON-BLOCKING
   (`_ready_face_texture` + the themed cover; the loader's arrival
   swaps the art in); only the ESSENTIAL REVEAL keeps the blocking
   fetch; `play_shuffle_wiggle` gained the shortened variant.
7. **The guess-path removal + verification (L2/R7/V4)** - the legacy
   play-time identity reconstruction is gone from the playback paths
   (kept only inside the STATE's drift machinery, where the engine is
   the authority), and the verification is permanent:
   - `tests/animation_rebuild_check.gd` runs INSIDE the iron-rule
     gate (`all_scripts_check.gd` now runs it after the compile
     pass): L1 emission, the identity round-trip, R1 exactly-once,
     R5 batch-partition invariance (the shuffle's random stand-in
     order excluded per SH3), the L3 fold, R4's detector, A7 instant
     equivalence, the A1 map + the Q5 decision.
   - `tests/r72_check.gd` + `.tscn` is the LIVE probe (real engine,
     real script pack, real card database, Normal speed): the chain
     cluster (2.39s span vs the 3.0s Q3 budget; 0.01s max dead span
     vs the 0.3s P2 bound; the identity round-trip; the projection ==
     the state at drain), the local glide (ONE session per card; the
     engine permutation applied), the cross-batch coalesce (the seam
     shuffle joins the open run, stage-3 only), and the log integrity
     (zero non-terminal / never-consumed / UNPLAYABLE / corrections).
     ALL PASS.

## A real bug the probe caught (and its fix)

GDScript lambdas capture locals BY VALUE: the chain's managed-beat
closure set its own copy of the `done` flag and the outer loop never
saw it, burning the full 5.08s budget as a dead span. The signal now
rides a shared container (`{"done": false}` the closure writes into).
The chain's close was also deduplicated (all chain leavers skip the
immediate close; the ONE scheduled close serves the row, the burst's
own pattern).

## What the owner should check live

- The searcher / return-to-deck composite flow (discard -> deck ->
  shuffle -> draw): one motion, no frozen gap, the card visibly
  leaves the hand and the drawn card comes back out of the pile.
- The local hand after a reveal: a light glide to the engine's
  order, never a gather-to-center resort.
- Deep turn changes under catch-up: the beats compress but the
  movements keep their spans; no 20s frozen rows.
