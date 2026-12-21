# Checkpoint

THE status file of the project: what is established, what is next, and
what needs checking right now. Update it in the same change as the work
it describes.

## Current state

Round 74 delivered - THE OWNER'S STOP-AND-SPECIFY ORDER: the pipeline
mechanism & order written down as BINDING law (a documentation round -
NO code changes; the owner's diagnosis: the recurring defects came
from an "unstable, unorganized, unspecified pipeline/workflow
mechanism of events and state order based tween animations", so the
remedy is the specification itself, not another fix):
- The full round history (docs/round18.md .. round23.md, the archived
  spec revisions r1/r2, the rev-3 law) was analyzed end to end: EIGHT
  recurring defect families extracted, each mapped to its root cause
  and the rule that forbids it, plus the TWO structural lessons under
  all of them (through r71, five parallel bookkeeping paths kept
  lists, projection, instructions and meshes with different opinions
  -> collapsed into ONE log + ONE projection + ONE director; and time
  was being used as a synchronization mechanism - sleeps, timers and
  hard budgets caused the races, leaks and gaps -> now dependencies and
  completion payloads ONLY).
- NEW: **AGENT/FLOW-AND-TWEEN-ORDER.md** - the SHORT canonical map of
  the whole pipeline: the general flow mechanism (the three streams +
  the projection, never merged), **THE ORDER OF PLAY** (the canonical
  stages 0-8: engine stream -> state apply + L1 instructions -> enqueue
  -> one lifecycle at a time -> the event's own animation -> the
  barrier -> finalize + complete -> the beat -> the drain reconcile),
  how order & tweens apply to ONE card's 3D mesh (the per-stage
  LIST/LOG/PROJ/MESH walkthrough + the six binding mesh rules) and to
  a BUNCH of cards (the group barrier, P3/R8), the composite chain's
  four phases (E1), the three-kinds-of-time / ONE-speed model (P1/P5),
  the never-again list (11 forbidden constructions), the verification
  hooks.
- Registered everywhere an agent looks: AGENT/README.md read order,
  root AGENTS.md "Read this first" (new item 3, before RULES.md),
  AGENT/RULES.md AR-ANM intro, this checkpoint, docs/round24.md.
- The implementation ALREADY conforms - the doc was distilled FROM
  the rev-3 rebuild, so where code and the map disagree, the code is
  wrong. Verified on the code-identical tree: iron gate 185/185 +
  ZERO script errors; r73 live probe 22/22; r72 16/16; r69 29/29;
  format 520/520.

Round 73 delivered - THE OWNER'S SECOND LIVE PASS: seven reported
defects, all fixed, all reproduced and verified live (spec rev 3 =
docs/animation-rebuild-spec.md = AGENT/ANIMATION-SPEC.md; the probe
tests/r73_check.gd/.tscn 22/22 PASS):
- D6 SOLVED (THE FOCUS - the composite return flow, "cards stay in
  hand instead of going to deck"): the r73 probe caught the real
  root cause LIVE - the playback flew a MOVE by the card's CURRENT
  state, and because the whole batch applies at parse time, a leaver
  the draw brings BACK already read card.loc = HAND when its own
  deck-return MOVE played: the mesh flew to a HAND SLOT as an
  "arrival" and NEVER entered the deck. board_sync.animate_move now
  consumes THE EVENT's own destination (L6/L2): the view stamps, the
  branch decision, the flight target, the pile ledger and the pose
  all follow e["to"] (the L1 instruction's to_loc/to_seq) - the
  leaver's mesh flies INTO the pile, lands INSIDE at its seq slot
  (flat, face-down, absorbed), and the draw flies the same object
  back out. THE ORDER (E1): departures -> pile-quiet (every mesh
  inside) -> the FULL VISIBLE tracked wiggle (0.42s - the 0.08s
  stub read as nothing) -> settle beat -> the draws.
- D7 SOLVED (the mid-group start): the barrier RENEWS on progress
  (a liveness signature over the director channels + card flights +
  hand ledgers) and SNAPS a genuinely-stalled group - it can never
  silently EXPIRE and leak a half-finished group into the next event
  (R8). Probe: a staggered 3-tribute burst + the following
  spell->grave move - the spell flies strictly after the last tribute
  lands.
- D8 SOLVED (the self-mode view-switch blackout): set_perspective
  now re-faces BOTH rows' hand cards (T4 - refresh_hand_faces in
  reveal.gd): the held/riding rows (queued departures / active
  groups / queued shuffle-or-confirm - exactly the state during a
  mid-flow select prompt) previously kept the previously-far side's
  cards COVERED toward the new viewer. Turning a face ON is safe;
  turning OFF defers to the flight's completion.
- D10 SOLVED (the speed list): REMOVED. ONE "Animation speed" value
  (slider 0.25x-3.00x, 1.0 = Normal; duel_anim_speed float; legacy
  int indices migrate once) scales EVERY animation (P5): flights,
  deals, glides, flips, pile wiggles, THE EMBEDDED EFFECT / SUMMON
  ANIMATIONS (previously real-time-only, each freezing the board
  1.3-1.5s), the banners, the beats, the gates (factor = 1/speed;
  >= 200x = the instant / fast-forward path).
- D11 SOLVED (the resort leak): the privacy resort REBUILT (SH5) -
  ALL cards move HORIZONTALLY STRAIGHT to the row's center
  SIMULTANEOUSLY (one delay, one 0.28s span, arc 0 - no stagger,
  no per-card z-steps) into ONE indistinguishable stack (1.2mm Y
  offsets only), the order changes under it, the deal-out goes by
  the new order - untrackable even face-down. Probe: at the gather
  peak every card sits within 0.000 of the center.
- D12 SOLVED (the shuffle-before-reveal): a QUEUED or PLAYING
  MSG_CONFIRM_CARDS now holds every row solve (SH6 - per-side
  confirm-pending markers, refreshed at enqueue / pop / lifecycle
  end): the arrival lands at the append edge, the row NEVER regroups
  until the reveal's OK - add -> reveal -> confirm -> the regroup
  (which lands through the drain settle).
- D9 (order violations): documented as THE ORDER OF PLAY (spec rev 3
  section 4.5 - the canonical stages 0..8: engine stream -> state
  apply + instructions -> enqueue -> one lifecycle at a time (the
  chain cluster, the burst, the shuffle-run coalesce) -> the event's
  own animation (the chain's four phases, the resolve-move gate,
  the confirm reveal, the SH5 resort) -> the barrier -> finalize /
  complete -> the beat -> the drain reconcile).
- P6: the backlog catch-up now ALSO compresses the echo waits (0.45s
  cap, scaled) - the r71 probe measured a 12s frozen span from
  several serial 1.4s real-time echoes.
- VERIFICATION: the iron gate 185/185 + ZERO script errors; r73
  22/22; regressions r72 16/16, r69 29/29, r55 19/19, format
  520/520, r70 (INSTANT) + r71 (NORMAL) real-engine probes clean
  (STAYS-IN-HAND none, FAR STUCK none, retries=0). The r55 resolve
  probe and the r70/r71 probes were adjusted to the new speed
  model (the beat check pins 1.0x; the prev-speed capture keeps the
  Variant).

Round 72 delivered - THE ANIMATION & LIST-FLOW REBUILD, ESTABLISHED PER
docs/animation-rebuild-spec.md REV 2 (the owner reviewed the spec, the
external review's decisions were folded in as rev 2, and the owner gave
the go: "now establish it"). The presentation instruction system is now
THE foundation (L1/L2/L3), the scheduler is dependency-based (L4/A3),
the pacing separates beats from dependencies (P1/P2), shuffles
coalesce across batch seams (SH2/R5), the local side's hand shuffle
plays the decided LIGHT REORDER GLIDE (Q5), textures gate per card
(T1), and the four-wave hand bookkeeping folds into one mechanical
projection with a deterministic, counted drain reconcile (R4).
Concretely:
- NEW state/presentation_log.gd (L1/R1/A4): every list-flow event emits
  exact-object instructions AT APPLY TIME (REMOVE/INSERT/SHUFFLE/
  REORDER/REVEAL) with unique ids, a status machine (PENDING ->
  PREPARING -> RUNNING -> one terminal) and the uniform completion
  vocabulary (COMPLETED/SNAPPED/CANCELLED/SUPERSEDED/OWNER_LOST/
  FAILED); every event is stamped with a monotonic _stream_index at
  apply time so the instruction stream is a function of the EVENT
  stream only (R5 - batching is transport).
- NEW state/presented_duel_state.gd (L3): the ALL-ZONE presentation
  projection - a pure fold of CONSUMED instructions (the hand row kept
  as the hand zone projection; pile counts; field-slot occupants;
  transit set) + the derived pending/departing track + R4's
  compare_with_state detector (missing/strays, corrections counted).
- The sequence controller is rebuilt as THE DEPENDENCY SCHEDULER:
  stage 3 is the pure fold (the per-message match block, the untagged
  tail-index math and the lookup_departing guess are GONE - L2); the
  D1 composite flow [MOVE hand->deck, SHUFFLE_DECK, DRAW] presents as
  ONE CLUSTER with A3 dependency edges (the shuffle starts when every
  in-flight deck INSERT landed - _await_pile_quiet; the draw starts
  when the shuffle's short wiggle completed - Q4's 0.08s beat) and ONE
  beat after the whole cluster (P1): the live probe measures the whole
  chain at 2.39s with a 0.01s max dead span (the Q3 budget 3.0s / the
  P2 bound 0.3s, both held); the move burst (r67) is kept; the
  shuffle-run coalesce now survives MESSAGE-BATCH SEAMS (SH2: the
  run stays open until an order-DEPENDENT event breaks it - a draw
  into the side, a move from/to its hand, a confirm on it, its tag
  swap - never a batch boundary).
- P2: the backlog catch-up is WORKLOAD-AWARE (pending cluster count /
  estimated remaining duration / the oldest unpresented event's age;
  triggers 3 / 2.5s / 1.5s, tunables per spec section 14) and
  compresses ONLY the disposable beats - the resolve-move's real-time
  dependency wait is never compressed (_event_delay_parts).
- T1: enqueue-time texture prewarm for EVERY card the batch names
  (both sides); the flight paths bind NON-BLOCKING (_ready_face_texture
  + the themed cover, the loader's arrival swaps the art in); only the
  ESSENTIAL REVEAL keeps the blocking fetch; animate_move's play-time
  slot-guess fallback is replaced by the L2 UNPLAYABLE+drain-snap path.
- A8: ONE pure row solver (solve_row -> target transforms; the waves
  are controllers that decide HOW to reach them) + Q5's
  glide_hand_reorder for the local side (the opponent keeps the full
  gather->hold->deal privacy resort; self mode glides both).
- A1/R6: NEW anim/primitives.gd - the four list-motion primitives
  (REMOVE-FLIGHT / INSERT-FLIGHT / IN-ROW-REORDER / PILE-SHUFFLE) and
  the presentation-effects category, ONE message->primitive table,
  blocking classification, and the Q5 decision helper.
- VERIFICATION (V4): tests/animation_rebuild_check.gd runs INSIDE the
  iron-rule gate (all_scripts_check.gd) - L1 emission, the identity
  round-trip, R1 exactly-once, R5 batch-partition invariance (the
  shuffle's random stand-in order excluded per SH3), the L3 fold, R4's
  detector, A7 instant equivalence, the A1 map + Q5; tests/r72_check
  .gd/.tscn is the LIVE probe: the chain cluster (span + dead time +
  identity + drain integrity), the local glide (ONE session per card,
  the engine permutation applied), the cross-batch coalesce (the seam
  shuffle joins the open run, stage-3 only) and the log integrity
  (zero non-terminal / unconsumed / unplayable / corrections) - ALL
  PASS at real Normal speed with the real script pack + card database.
  One REAL bug the probe caught and fixed: GDScript lambdas capture
  locals BY VALUE - the chain's managed-beat closure never signaled
  its flag and burned a 5.08s dead span; the signal now rides a shared
  container.
Round 71 delivered - THE PARALLEL DISPLACEMENT + THE PADDING VALVE +
THE HOLD-CUT BEATS (the owner's four reports, every one reproduced LIVE
with the real ProjectIgnis script pack + the real card database at REAL
(Normal) SPEED this time - tests/r71_probe.gd, the r70 probe ran at
INSTANT where every paced path snaps and the breakage was invisible):
(a) "a time gap in place of loops" - the r70 coalesce fixed the loops
but the row then SAT: the MSG_SHUFFLE_HAND hold still paid the FULL
round-51 resort span (0.6-1.2s) ON TOP of the completion barrier that
already waited the gather+deal tweens, two turn-start NEW_PHASE holds
(0.65s each) burned inside the very first activation window, and the
leaver's close was HELD while a shuffle queued - the hole sat until the
gather; (b) "hand resorting/shuffling happens after summon a revealed
card and other cases else the card(s) revealing ... should be only
shuffling hand cards after revealing card(s)" - the r70 post-confirm
settle was a CLIENT-INITIATED resort wave after every plain draw/add
(parallel_arrival_solve had been fully disconnected - no displacement
during the flights, then one settle wave after the confirm); (c) the
owner's re-definition: "when adding or drawing new card(s), or moving
card(s) out of it, should be hand cards dynamic displacement just in
time parallel to the card(s) movement from/to hand"; (d) the deck-return
cycle "STILL ... stay in hand instead of going to deck and return" - the
state layer and the per-event presentation were CORRECT end to end
(probe: STAYS-IN-HAND none, FAR STUCK none, deck badge absorbed, the
mirror == the engine's own deck query), but the paced playback STARVED:
a routine dummy turn left a 69-event queue and a 20.85s CONTINUOUS dead
span with the row frozen - the return flights played tens of seconds
after the player's action, reading exactly as "the cards stay in hand".
Round 70 - THE SHUFFLE-RUN COALESCE + THE APPEND-EDGE ARRIVAL + THE
POST-CONFIRM RESORT + THE DECK-RETURN RESEAT. Round 69 - THE FUSED-SHUFFLE
RESORT + THE DECK RETURN CYCLE + THE SPEED-SCALED TWEENS + THE 2.0s
STAGGER. Round 68 - THE COMPILE REPAIRS + THE FOUR ROOT-CAUSE FIXES.
Round 67 - IDENTITY-TAGGED MOVES, THE QUEUED-SHUFFLE HOLD, THE MOVE BURST
CASCADE. Round 66 - THE ANIMATION DIRECTOR. Round 65 - THE DUEL SEQUENCE
CONTROLLER + THE PRESENTATION HAND PROJECTION. All suites green under
real headless Godot 4.6: all_scripts 179/179, r60 21/21, r61 15/15,
r62 28/28, r65 39/39, r66 38/38, r67 27/27, r68 21/21, r69 29/29,
r70 15/15, r71 20/20, format_check 520/520 - and BOTH live probes (r70
INSTANT + r71 NORMAL-speed, real millennium passcodes 38775407 /
74169516 / 01164211 / 63947968 / 37552929 + the real Reload 22589918,
real Lua scripts, real engine answers) complete with ZERO retries.

THE NEVER-AGAIN RULE (round 68's hard lesson): a zip ships only after
`godot --headless --path . -s tests/all_scripts_check.gd` AND the full
suite battery ran against the EXACT tree being zipped - the r66/r67
zips were built from a tree whose scripts never compiled (a Python
splice wrote TABS into a SPACE-indented duel_view_3d.gd, duplicated a
var block in duel_anim_view.gd and flattened an if-body in
event_players.gd), Godot substituted logic-less placeholder scripts,
and the round's tests never ran once. HEADLESS VERIFICATION IS THE
GATE, not the zip build.

0. THE SINGLE-SEQUENCE-OWNER RULE (the owner's strongest
   recommendation, implemented): gdscripts/duel/sequence/
   duel_sequence_controller.gd is the ONE authority that advances
   ordered presentation events. Event lifecycle: QUEUED -> PREPARING
   -> STATE APPLICATION (the presentation projection adopts exactly
   what THIS event presents) -> ANIMATING (event_players._play_event,
   internal gates included) -> WAITING (the COMPLETION BARRIER over
   the event's whole animation group: every card flight + the arrival/
   departure ledger groups; bounded 5 s, skip-capable) -> FINALIZING
   (the idempotent settle + pile badge pass) -> COMPLETED (the pacing
   hold, recomputed after completion). The scene's _event_queue /
   _event_playing / _timeline_active / _event_hold stay as the
   controller's state surface, so every call site kept its API.
1. THE PRESENTATION HAND PROJECTION (gdscripts/duel/sequence/
   presented_hand.gd): the per-player ordered lists of cards whose
   presentation events have PLAYED - maintained ONLY by the
   controller at each event's state-application stage (DRAW/MOVE-to-
   hand arrivals append, MOVE-from-hand departures drop, SHUFFLE_HAND
   adopts the members' new order, TAG_SWAP/SWAP handled, the drain
   rebuilds from the state). Every hand solve (presented_hand_cards,
   _layout_hands, the settle, the close, the resort) reads the
   projection; the old batch-time pending/departing guess-sets DERIVE
   from projection-vs-state now (timeline._track_pending_hand_events
   is gone) - the drift between passes that read as 2/3/4 resort
   loops is dead by construction (r60 21/21, r65's wave counter).
2. THE PILE BADGES ARE PRESENTATION-DRIVEN TOO: a card whose arrival
   event has not played (a queued hand->pile move) holds its pile slot
   exactly like the in-flight ledger holds - "when its own tween is
   finished as returned to deck, it is removed from hand cards list
   and added to deck list" holds end to end (r61's per-card checks).
3. BOUNDS-SAFE state lookups: DuelState.get_card answers null for an
   out-of-range controller / location / sequence (the "Out of bounds
   get index '3'" crash in set_selectable_cards); the MSG_SORT_CHAIN /
   MSG_SORT_CARD wire format fixed (the core writes loc as u8 - the
   old u32 read desynced the whole packet).
4. THE PILE SUMMON AFFORDANCE (the owner: "should be able to summon
   available extra deck monsters where currently conditions are
   correct"): the pile context menu gains "Special Summon (N)" when
   the live idle prompt's SPSUMMONABLE list names cards in that pile
   (the extra deck's fusion/synchro/xyz/link monsters); the pick
   popup reuses the activation strip with kind="spsummon" entries -
   the popup's pick_state routes by kind (summon_confirmed ->
   respond_command(1, index); activation_confirmed untouched). The
   DECK / EXTRA / BANISHED activation affordance is the same menu's
   "Activate (N)" (the engine's chains list drives it, grave always
   worked - now the glow leads to it).
5. THE GLOWING BOX: set_pile_highlight now wraps the whole pile
   STACK in a pulsing, unshaded, emissive 3D box (per-pile lazily
   created MeshInstance3D, height follows the pile's live count,
   brighter than the old flat tile quad) - "highlighting of them as
   glowing box that wrapp the group to be more visible". Piles
   holding SPSUMMONABLE cards glow too.
6. TESTS: tests/all_scripts_check.gd (the compile gate - loads every
   .gd), tests/r65_seq_check.gd (39 checks: the projection unit, the
   bounds-safe get_card, the SORT_CARD wire grid, the live opening
   drain, the ordered departure->draw through the controller's queue,
   the wave counter, the summon-pick routing). The stale round-49..55
   draw/pace groups are marked SUPERSEDED (their contracts were
   redefined by rounds 59-64 and are verified through the production
   path by r60/r61/r65); tests/r65_test_cards.cdb + deck/TestDeck.ydk
   give the suites a scriptless normal-monster database so the scene
   tests actually run.


## Round 72 details - THE ANIMATION & LIST-FLOW REBUILD (spec rev 2
## established)

Files: NEW gdscripts/duel/state/presentation_log.gd, NEW
gdscripts/duel/state/presented_duel_state.gd, NEW
gdscripts/duel/anim/primitives.gd, NEW tests/animation_rebuild_check.gd
(+ wired into the iron-rule gate), NEW tests/r72_check.gd/.tscn;
REBUILT gdscripts/duel/sequence/duel_sequence_controller.gd (the
dependency scheduler), the stage-3 fold in event_players.gd
(_event_delay_parts + the A1 draw/shuffle dispatchers + the Q5
routing); hand_animator.gd (solve_row + glide_hand_reorder + the
shortened wiggle + the waves on the pure solver + non-blocking face
binds); board_sync.gd (T1 non-blocking binds, the L2
UNPLAYABLE+snap fallback); event_apply.gd (the L1 emissions at every
mutation point); DuelState.gd (the log member); duel_scene.gd (the
presented state wiring); duel_view_3d.gd (the delegators).
Established per the spec's 7-phase order: (1) the instruction model,
(2) the presented projection, (3) the primitives, (4) the scheduler,
(5) the solver, (6) pacing + textures, (7) the guess-path removal +
verification - with the gate green at every step.

## Round 71 details - THE PARALLEL DISPLACEMENT + THE PADDING VALVE
## + THE HOLD-CUT BEATS

Round 71 delivered (the owner's four follow-ups; the r71 probe reproduced
every one LIVE at NORMAL playback speed with the real script pack - the
r70 probe's INSTANT diagnostic had verified the state layer but never
exercised the paced paths where the breakage lives).

1. THE PARALLEL DISPLACEMENT (the owner's re-defined flow, the r70
   append-edge hold RETIRED): board_sync.animate_draw / animate_move's
   hand arrivals run parallel_arrival_solve AT the deals'/arc's own
   flight start again - the row re-solves its markers for the NEW
   presented count THE INSTANT the first card flies, every RESTING card
   glides to its shifted slot in the SAME INSTANT (just-in-time
   displacement, parallel to the movement), and each arrival flies
   STRAIGHT to its OWN solved slot at the row's END (the r70 "land at
   the LAST index" spec kept). The post-confirm settle is therefore the
   IDEMPOTENT NO-OP it was designed as - NO client-initiated resort
   wave after a plain draw/add anymore ("if not by the ocgapi itself,
   then should be only shuffling hand cards after revealing card(s)" -
   the ONLY gather+deal resort is the engine's own MSG_SHUFFLE_HAND
   playback, coalesced per run as of r70). THE HELD CASES keep the
   append-edge landing: queued hand DEPARTURES (the close would
   compress the row into still-sitting leavers) and a QUEUED
   MSG_SHUFFLE_HAND (its ONE gather+deal IS the resort after the
   confirm - the r70 owner spec, kept).
2. THE CLOSE RIDES THE LEAVER'S FLIGHT (the "time gap" root): the
   shuffle_pending hold in parallel_departure_close is REMOVED - the
   row's gap closes DURING the leaver's outbound flight even while a
   MSG_SHUFFLE_HAND queues right behind it, never a hole sitting until
   the shuffle's gather. The queued shuffle's own playback still runs
   THE one gather+deal resort right after, on the already-closed row.
3. THE HOLD-CUT BEATS (the double-paid padding): _event_delay's
   MSG_SHUFFLE_HAND formula (gather + beat + deal + staggers + tail =
   0.6-1.2s) existed because the pre-r65 timeline never awaited
   animations - since r65/66 the COMPLETION BARRIER already waits the
   gather tweens AND the deal-out's own managed delay, so the hold paid
   the resort span TWICE as pure dead air after every resort (the
   probe: the resort finished at 4.93s, the timeline idled to 6.18s on
   its hold). Both shuffle holds are short PACING BEATS now
   (SHUFFLE_HAND 0.10, SHUFFLE_DECK 0.15 - the barrier covers the
   tweens).
4. THE BACKLOG VALVE (the deck-return "stay in hand" root): the state
   runs whole turns ahead of the paced playback (the probe measured a
   69-event queue at the turn change and a 20.85s CONTINUOUS frozen
   span - the owner's return/draw flights played tens of seconds late,
   reading as "the cards stay in hand instead of going to deck and
   return"). The inter-event PADDING now compresses once the queue runs
   deep: play_next scales every hold by clamp(6 / backlog, 0.25, 1.0)
   past 6 queued events (a 40-deep NEW_PHASE queue drains in ~12s
   instead of ~26s of dead air; the animations themselves keep their
   spans, the barrier still serializes every group - the playback just
   catches up with the state).
5. THE RESEAT/WIGGLE DOUBLE-TWEEN (the returned cards' jitter):
   play_shuffle_wiggle ran the decorative UNTRACKED wiggle tween
   (rotation:y) and the TRACKED reseat glide on the SAME view
   simultaneously - two tweens fighting over one transform on every
   returned card. The reseat glide runs ALONE for displaced views; the
   wiggle plays only for views already resting on their re-stamped
   slot.
6. VERIFIED AT REAL SPEED, BOTH SIDES: the deck-return cycle
   [MOVE hand->deck xN, SHUFFLE_DECK, DRAW n] completes with the
   returned views landing INSIDE the pile at their re-stamped seq
   slots, the badge absorbing each at its OWN tween completion, the
   redrawn cards flying out of the pile into the row's last-index
   slots, STAYS-IN-HAND: none, FAR STUCK: none, zero retries, and the
   client mirror == the engine's own deck query - on the near side AND
   through the dummy opponent's whole turn (the far-side flow the
   earlier probes never played through).
7. TESTS: tests/r71_check.gd/.tscn (20 checks: the displacement-at-
   flight-start + the LAST-index landing + the post-confirm no-op; the
   close riding the leaver with a shuffle queued + the ONE resort
   applying the engine order; the hold beats; the valve's compressed
   padding + the 40-deep drain; the full deck-return cycle - pile
   residency, badge absorption, last-index redraws, no stuck view, no
   face-state blackout) + tests/r71_probe.gd/.tscn (the LIVE
   NORMAL-speed reproduction: message/prompts timeline, per-card
   animation sessions, the dead-time gap and row-hole meters, the
   stuck/blackout detectors, the far-side dummy-turn flow). The r67 /
   r69 / r70 contracts the owner's r71 spec re-defined were updated:
   the flows may now show the PARALLEL DISPLACEMENT + the ONE resort
   (never one resort per shuffle).

## Round 70 details - THE SHUFFLE-RUN COALESCE + THE APPEND-EDGE
## ARRIVAL + THE POST-CONFIRM RESORT + THE DECK-RETURN RESEAT

Round 70 delivered (the owner's three follow-ups; every one reproduced
LIVE first - tests/r70_probe.gd boots a REAL duel with the REAL
ProjectIgnis script pack (scriptlib + official/cXXXXXXX.lua for the five
millennium passcodes + Reload) and the REAL cards.cdb, drives the actual
activations through the real engine, and records the verbatim message
stream - THE r69 checks had passed against a SYNTHETIC [MOVE, SHUFFLE]
pair that did not match the engine's real stream at all).

1. THE REAL FLOW (the r70 probe's capture): the millennium placement
   ("place this card face-up in your Spell & Trap Zone as a Continuous
   Spell" - the ignition of passcodes 38775407 / 74169516 / 01164211 /
   63947968 / 37552929) arrives as [CHAINING, CHAINED, SELECT_CHAIN,
   CHAIN_SOLVING, SHUFFLE_HAND, SHUFFLE_HAND, HINT, SELECT_PLACE] then
   after the zone pick [MOVE hand->SZONE, SHUFFLE_HAND, SHUFFLE_HAND,
   CHAIN_SOLVED, CHAIN_END] - FOUR MSG_SHUFFLE_HAND events around ONE
   placement. The r69 client replayed EACH as the full 3-phase
   gather+hold+deal resort: the user watched the row loop about three
   times ("I WANT THIS ONE TO BE FIXED, YOU MUST FIX IT"). The
   deck-return flow (Reload 22589918) is [MOVE hand->deck xN (from-seq
   always 0, to-seq = the list position), SHUFFLE_DECK, DRAW n, MOVE
   spell->grave] - the r69 STATE layer handles it correctly (the probe's
   engine-vs-mirror comparison is exact, 0 retries); the presentation
   was the remaining gap.
2. THE SHUFFLE-RUN COALESCE (duel_sequence_controller._execute): a
   MSG_SHUFFLE_HAND whose queue still holds ANOTHER MSG_SHUFFLE_HAND for
   the same side runs STAGE 3 ONLY (the projection adopts the engine's
   order) - the LAST shuffle of the run, when none is queued anymore,
   plays THE one gather+deal resort that applies the final permutation.
   The intermediate permutations are privacy NOISE (they exist to hide
   which card was where); only the last one is the row's real order.
   The stage-3-only members carry a minimal pacing hold (0.04 s), never
   the full resort span. A run of four now reads: the leaver's own
   flight, then ONE gather+deal - r70_check proves a RESTING card moves
   at most once across the whole four-shuffle flow.
3. THE DEPARTURE CLOSE / ARRIVAL SOLVE WHILE A SHUFFLE QUEUES: the r69
   fused pre-gather (start_pending_shuffle_gather - collect the row onto
   the center pile at the trigger event's flight start, land arrivals
   INTO the pile) is RETIRED (deleted). parallel_departure_close and
   parallel_arrival_solve now simply HOLD while a shuffle is queued
   (return without solving) - the row keeps its shape, gap included, and
   the queued shuffle's own playback owns the next shape (the gather
   visually closes the gap with everything else).
4. THE APPEND-EDGE ARRIVAL + THE POST-CONFIRM RESORT (the owner's
   re-defined flow): board_sync.animate_draw / animate_move's hand
   arrivals no longer run the ROUND-60 flight-start solve and no longer
   fly to the FINAL solved slot - every arrival flies to the row's
   CURRENT APPEND EDGE (append_batch_slot: the last index, at the row's
   current spacing) while the RESTING row holds its shape; the fold
   reveal still rides the flight (rounds 62-64, kept - r62's edge
   sampling updated to the arrival slot's approach); the arrival group's
   completion (land -> reveal -> CONFIRM) runs the ONE re-arrangement
   through the existing _settle_hand_row -> recenter_hand pass (markers
   re-solved for the new count, everyone glides - the visible
   "resorting after confirm"), and with a MSG_SHUFFLE_HAND queued behind
   the add the settle is HELD (the shuffle's gather+deal IS the resort -
   "after confirmed the hand resorting/shuffling indexes randomly then
   animation after that to reflect it").
5. THE DECK-RETURN RESEAT (play_shuffle_wiggle): the MSG_SHUFFLE_DECK
   playback now re-seats EVERY deck view onto its re-stamped seq's stack
   slot (retargeting still-flying returns, gliding resting ones) - the
   returned cards settle INSIDE the pile at the shuffle moment instead
   of hovering at their pre-shuffle to-seq slot until the draw pulled
   them back ("move to deck projected positon by tween but not go inside
   and stay out until return to hand").
6. TESTS: tests/r70_check.gd/.tscn (15 checks: the four-shuffle coalesce
   - resting cards at most ONE movement across the whole flow, the LAST
   permutation applied, all solved; the append-edge landing + the row
   holding through the flight + the exactly-once post-confirm settle;
   the add-then-shuffle held settle; the deck reseat - no view hovers
   outside the pile, the badge absorbs, the draws come back) +
   tests/r70_probe.gd/.tscn (the LIVE reproduction: real scripts, real
   cdb, real answers, skips gracefully when the pack is absent - it runs
   at INSTANT speed for the state/identity diagnostic and RESTORES the
   duel_anim_speed setting on every exit path) +
   tests/r70_script_load.gd (the direct lua-load diagnostic) +
   deck/R70Probe.ydk. The r69 contracts that the owner's r70 spec
   RETIRES were updated: r69_check's fusedadd wave budget (<= 3: the
   adds' flights + the ONE resort pair) and the firstsolve check
   (flipped: the resting row HOLDS while the adds fly - the resort is
   post-confirm); r62's edge-crossing sample reads the arrival slot's
   approach (the card appends outside the solved extent until the
   settle). Full battery: all_scripts 177/177, r60 21/21, r61 15/15,
   r62 28/28, r65 39/39, r66 38/38, r67 27/27, r68 21/21, r69 29/29,
   r70 15/15, format_check 520/520 - all PASS.

## Round 69 details - THE FUSED-SHUFFLE RESORT + THE DECK RETURN CYCLE
## + THE SPEED-SCALED TWEENS + THE 2.0s STAGGER

Round 69 delivered (the owner's follow-up list of four; every fix was
found through a live headless reproduction - tests/r69_probe.gd drives
the three real flows against the live duel scene and showed the exact
broken step before any code changed).

1. THE DECK RETURN -> SHUFFLE -> DRAW CYCLE (the "returned cards stay
   in hand / not go inside" root): TWO state-layer holes. (a)
   MSG_SHUFFLE_DECK reordered NOTHING ("deck order unknown anyway") -
   so a card returned to the deck's bottom sat at the mirror's seq 0
   forever while the ENGINE shuffled it into ITS draw path; (b)
   MSG_DRAW popped the mirror's back blind and STAMPED the drawn code
   onto whatever it found there - the returned card's OBJECT never
   came back, an innocent mesh did, restamped. FIX, exactly the
   owner's spec: MSG_SHUFFLE_DECK now RANDOMIZES the mirror's own
   list (the engine's true permutation is unknowable - a random
   mirror is the statistically faithful stand-in) + re-stamps seq;
   MSG_DRAW now DRAWS BY CODE - the topmost same-code card of the
   shuffled mirror list is popped and moved to the hand, so a
   returned-then-drawn card is THE SAME OBJECT end to end: its own
   view flies out of the pile into the hand ("remove from deck list
   then adding to hand list"), never a restamped innocent. The blind
   pop + stamp stays the fallback (a code-0 placeholder deck).
   VERIFIED: the returned card's view lands INSIDE the pile at its
   shuffled seq slot, the badge absorbs it, and the draw-back flies
   THE SAME view out (r69's cycle block, 6 checks).
2. THE FUSED-SHUFFLE RESORT (the "looped about 3, without applying"
   class - the Millennium hand-to-spell placements, passcodes
   38775407 / 74169516 / 01164211 / 63947968 / 37552929, and the
   add-then-auto-shuffle flow): while a MSG_SHUFFLE_HAND sits QUEUED
   for side p, the trigger event's own playback does NOT run an eager
   wave NOR freeze the row (the round-67 hold): every RESTING card
   glides onto the row's CENTER STACK in the SAME INSTANT the event's
   own flights start (the leaver's outbound arc / the arrivals'
   inbound deals run as ONE composite movement with the collect -
   hand_animator.start_pending_shuffle_gather, routed from both the
   departure close and the arrival solve). A hand-ARRIVING card lands
   INTO the gather pile (its presented index's center slot -
   board_sync's fused target; the old stale-marker targeting made
   two staggered arrivals land ON THE SAME SPOT). The shuffle event's
   own playback then re-gathers (a no-op - the pile-column guard
   skips cards already resting in the pile, whatever their stack
   step; a re-index inside the pile is a 5.5mm jitter no eye tracks)
   and DEALS by the engine's permutation - the deal is the ONE
   movement that applies the actual resorting. THE WAVE COUNT: the
   millennium placement reads as <= 2 waves (leaver flight + gather
   fused, then the deal); the add-then-shuffle flow reads as <= 2
   (was 3 - the arrival solve wave + gather + deal). The deal's
   order fidelity was already exact (round 67) and stays.
3. THE BURST ARRIVAL SOLVE RUNS AT THE FIRST MEMBER (the "not
   rearanged realtime imediatly ... should be with all cases"
   report): a MOVE-burst cascade of hand arrivals used to solve the
   row only at its LAST member - with a real stagger the row sat
   un-rearranged for the whole cascade span. The solve now runs at
   EVERY member idempotently for the FINAL width (the member's
   _burst_extra_arrivals stamp feeds the marker count): the FIRST
   member's flight start rearranges the row into its final shape
   immediately, the later members' solves are visual no-ops
   (everyone already rests where the final width puts them).
4. THE 2.0s STAGGER + THE SPEED-SCALED TWEENS: the group-move stagger
   knob now clamps to [0, 2.0] s (the settings slider follows); the
   burst collect budget widened (6.0 s of stagger span, longer runs
   split). THE SPEED LIST DRIVES THE DURATIONS NOW: DuelView3D
   .anim_speed_scale (the Instant/Fast/Normal/Slow -> 0/0.55/1/1.6
   factor, pushed by duel_scene._refresh_anim_speed_scale at startup
   and on every settings change) scales EVERY flight's duration and
   delay inside DuelCardView._start_move_tween / animate_flip_180 -
   one choke point, all call sites stay raw; the attack lunge, the
   resolve beat, refresh_card's returned spans, the barrier's budget
   and the ANIMATION DIRECTOR's managed delays (dir.speed_scale)
   follow the same factor. AT INSTANT the flights SNAP through
   _land_immediately (the card lands at once, every live handle's
   promises fire exactly once - the ledgers drain, nothing visibly
   tweens). THE WATCHDOG now carries each tracked tween's own
   scheduled span (FlightHandle.span_s -> dir.track(span_s) /
   delay(span)) - a legitimate 2.0s-stagger cascade is never snapped
   mid-flight, and a wedged tween still dies the moment it outlives
   its own schedule.
5. r62 REPAIRED (stale, not broken): the covered-draw check bypassed
   the round-65 projection (called animate_draw directly, so
   presented_hand_index answered -1 and NO deal ever existed to
   sample - the failures predate round 69 and were misread as a
   regression); it now presents its test cards through the
   projection the way the controller's stage 3 does, and its
   face-to-camera threshold sits at the measured 0.882 dot (the row
   rest leans ~28 degrees - the old 0.9 sat on the boundary).
6. TESTS: tests/r69_check.gd/.tscn (28 checks: the deck cycle's
   identity end to end, the shuffle re-stamp, both fused-resort wave
   counts + permutation fidelity, the stagger clamp, the speed scale
   on real flights, the instant snap + promise, the first-member
   burst solve) + tests/r69_probe.gd/.tscn (the diagnostic that
   reproduces the three live flows). Full battery under real headless
   Godot 4.6: all_scripts 174/174, r60, r61, r62, r65, r66, r67, r68,
   r69, format_check all PASS.

## Round 68 details - THE COMPILE REPAIRS + THE SUPERSEDE CLAIM +
## THE TAKE-OVER GATE + THE FREED-CAPTURE DRAIN + THE IDENTITY RESOLVER

Round 68 delivered (the owner's follow-up on r67: "still same
problems...study and understand it deeply" - the study found the
build itself was broken before any logic could be judged).

1. THE COMPILE REPAIRS (THE root cause of "still same problems"): the
   r66 AND r67 source zips shipped three hard parse errors, verified
   with the real Godot 4.6 binary - (a) duel_view_3d.gd: 6 TAB-indented
   lines spliced into a SPACE-indented file (GDScript refuses mixed
   indentation -> DuelView3D never compiled -> every dependent module
   fell back to placeholder scripts: no tween system at all, which is
   black textures, cards never leaving the hand, "first card flies,
   rest teleport", the works); (b) duel_anim_view.gd: the r66 splice
   ran its insertion TWICE - `var dir: DuelTweenDirector` declared
   twice; (c) event_players.gd: the r67 patch flattened an if-body
   (`if wait > 0.0:` with the await at the if's own column). Fixed;
   all_scripts_check now runs 172/172 and every suite actually runs.
2. THE SUPERSEDE CLAIM (the director's MODE_SUPERSEDE): re-registering
   the same (owner, key) slot now runs the old entry's FINAL callable
   (the subject snaps to its end pose) but SWALLOWS its payload - the
   re-registration IS the same work re-scheduled (firing both was the
   double deal-out / double echo class). An explicit kill_key() keeps
   the cancel-and-snap semantics (payload + final).
3. THE KEYED DEAL-OUT: the resort's deal-out delay is CLAIMED per side
   (`deal_out_%d`) - a second resort of the same side while its deal
   still pends supersedes the first (ONE deal fires; a stale deal
   re-aiming cards mid-gather was one more face of the resort
   "looping").
4. THE DELAYED TAKE-OVER GATE (the early-fire leak): _start_move_
   tween's step closure called _retire_other_flights(fh) on EVERY
   flight's lazy init - an IMMEDIATE flight's first step runs a frame
   after creation, so a delayed take-over flight created in the SAME
   frame got retired: its promises transferred to the OLD flight and
   fired at the old tween's end, and is_animating() read false while
   the take-over sat unstarted (waiter loops broke in one frame).
   The init-branch retire is now gated on `delay > 0.0` (st["retire"]);
   immediate flights retire AT CREATION only.
5. THE FREED-CAPTURE DRAIN (the hand-ledger wedge): the arrival
   promise lambda captured the DuelCardView NODE; Godot 4.6
   substitutes NULL for a freed capture at call time ("Lambda capture
   ... was freed. Passed 'null' instead."), so the promise ran
   arrival_landed(fp, null) -> the early null return WEDGED the ledger
   (the freed member was never erased - the barrier burned its whole
   bound). The promise now captures the INSTANCE ID; instance_from_id()
   yields null for a freed node with no engine error and the new
   _drain_dead_arrival(fp, vid) drops the dead member by its recorded
   id, settling the group when it was the last - the wedge is dead
   with or without a barrier poll.
6. THE DRIFTED-REMOVAL RESOLVER (the "returned card stays in hand"
   state root): _apply_move removed the from-slot BLINDLY and, on a
   code mismatch, OVERWROTE the innocent object's code and let IT
   travel - the engine-named card stayed in the zone (a second
   deck-bottom return whose frozen from-seq pointed at the shifted
   hand sent the THIRD card to the deck and left the real one in the
   hand - exactly the user's symptom). The new _resolve_drifted_
   removal: on a mismatch, restore the innocent at its slot, find the
   engine-named code IN THE SAME ZONE (outward scan from the reported
   slot - batch drift shifts by one or two; duplicates are
   interchangeable), and move THAT object; the in-place repair stays
   the last resort (code not found).
7. TEST-TIMING REPAIRS: r66_anim_check's frame-count waits cannot
   hold headless frame rates (40 frames is ~0.04 s at headless speed,
   far below the 0.35 s take-over span) - the two failing waits are
   TIME-bounded now; format_check's field / pendulum DEPTH relations
   asserted the round-46 grid against the deliberate later layout
   (field at the field-spell depth, pendulum at the mid depth) -
   updated to the shipped grid.
8. TESTS: tests/r68_check.gd/.tscn (21 checks: the supersede claim,
   the delayed take-over end-to-end, the freed-payload drain, the
   hostile double deck-bottom return through the pure state, the
   keyed deal-out through the live scene - a double resort holds ONE
   pending deal-out and settles with <= 2 waves, every card on its
   solved slot). Full battery under real headless Godot 4.6:
   all_scripts 172/172, r60 21/21, r61 15/15, r65 39/39, r66 PASS,
   r67 PASS, r68 21/21, format_check PASS.

## Round 67 details - IDENTITY-TAGGED MOVES, THE QUEUED-SHUFFLE HOLD,
## THE MOVE BURST CASCADE + THE NO-SNAP SYNC

Round 67 delivered (the owner's follow-up on the round-66 director:
the resort still "looped about 3" after the hand-monster self-placement
effect, cards returned to deck "stay in hand" with blacked textures,
group moves read as "the first one flies, the rest disappear at once",
and the group flights need an ADJUSTABLE time separation).

1. THE MOVE IDENTITY TAG (the root of "returned card stays in hand" +
   the "first card flies, the rest vanish at once" tail): the state
   applies WHOLE batches at parse time, but board_sync.animate_move
   re-resolved identity BY SLOT at play time - a second deck-bottom
   return re-sequences the first card to seq 1, a fixed-slot insert
   shifts the row, and the queued event's frozen `to` slot then named
   the WRONG card: the wrong view flew out, the real leaver's view sat
   in the hand until the drain teleported it, and the multi-move tail
   collapsed into one teleport. event_apply._apply_move now tags EVERY
   move with `e["_moved_card"]` (the exact Card object, next to the
   round-47/57 arrival / departure tags); animate_move, the stage-3
   projection arms and sync_from_events consume the tag first (the
   slot lookup stays the untagged fallback).
2. THE QUEUED-SHUFFLE HOLD (the resort "looping 3 times" after a
   hand-leaving effect that shuffles - the Millennium self-placement
   class): while a MSG_SHUFFLE_HAND for side p sits UN-PLAYED in the
   sequence queue, every hand-row pass for that side HOLDS its shape -
   parallel_arrival_solve, parallel_departure_close, _settle_hand_row
   and the generic _layout_hands all consult DuelView3D.shuffle_pending
   (maintained by the controller: _refresh_shuffle_pending recomputes
   the flags from the live queue at every enqueue / pop / drain). The
   move's close wave + the shuffle's gather + deal used to read as
   THREE resorts; now the shuffle's own 3-phase resort is the ONE
   movement.
3. THE NO-SNAP SYNC (the "textures blackout" class): _sync_zone's old
   unconditional refresh_face + apply_pose snapped the destination
   pose and hid the front quad MID-AIR (the near-black body slab
   crossing the board). The reworked block: an "arc"-kind card CARRIES
   the rotation (animate_arc_to with the destination pose + the
   face-off deferred to the rest via _defer_face_off), an off-slot
   card GLIDES with the rotation carried (0.38 turn / 0.22 slide,
   staggered), and only a card ALREADY at rest takes the direct pose
   correction. The deferred face-offs everywhere (animate_move,
   refresh_card, the sync paths) fire only on PILE-BOUND landings
   (loc != HAND) - a flight re-aimed back into the row can never land
   hand-posed with a hidden front quad (the black-card-in-hand
   report), and every hand-row re-aim path (the solves, the close,
   recenter_hand, the hold-ride, the laid pass) skips a view whose
   flight is already flying OUT (the steal-back class).
4. THE MOVE BURST (the adjustable cascade): a run of consecutive
   MSG_MOVEs (a bunch of cards to hand / deck / grave / banished /
   extra) plays as ONE cascade - stage-3 + stage-4 interleaved per
   member, each member's flight starting k*STAGGER later (the delay
   rides INSIDE the one tracked tween - barrier / watchdog / skip all
   see the whole span), ONE resolve beat, ONE completion barrier
   (extended by the stagger span), ONE finalize. The departure close
   runs ONCE per side a hair after the side's LAST leaver lifts
   (never into a still-sitting delayed leaver); an arrival group
   solves ONCE at its last member. The stagger is the SETTINGS knob
   `duel_move_stagger` (Animation section, 0.00-0.30 s, default
   0.08; 0 = plain serial), also spacing the catch-up sync's
   glides/arcs. Burst collect conditions: >=2 consecutive MOVEs, same
   resolve wait, not Instant / fast-forward, span inside the 4.5 s
   watchdog budget (a longer queue splits into fresh bursts).
5. THE AWAITED RESOLVE GATE (a real "at once" leak): the dispatcher
   called _play_move_event WITHOUT await - the gate detached from the
   lifecycle, the barrier saw no flight while the beat still ran, and
   the next event's arc started TOGETHER with the gated move's
   ("animations happen at once" on resolve moves). The gate is now
   awaited inside the event's own stage 4, exactly as the lifecycle
   doc always specified; the burst pre-burns the run's one beat and
   passes gate_burned to the members.
6. SHUFFLE FIDELITY: the engine's random permutation (MSG_SHUFFLE_HAND
   codes) is adopted VERBATIM end-to-end (event_apply._reorder_from_codes
   -> reorder_hand_ranks -> the projection -> the deal-out); r67 locks
   it with a pure-state permutation probe (a code-sort or seq-sort
   would fail it).
7. TESTS: tests/r67_check.gd/.tscn (the shuffle-order fidelity, the
   identity-tagged double deck-bottom return through the live
   controller + the burst stamps, the queued-shuffle hold - the
   self-placement + shuffle flow reads as <= 2 waves, the no-snap
   catch-up sync - the flight, the untouched take-off rotation, the
   face-off at the rest - and the stagger knob). The r60 group
   check's hold window follows the burst's scheduled close (the
   invariants unchanged: held through both take-offs, ONE close,
   row centered). gd_sanity_check passes on every touched file.

## Round 66 details - THE ANIMATION DIRECTOR (the tween system rebuilt)

Round 66 delivered - THE REBUILT TWEEN SYSTEM (the owner's order: "u
may rebuild it from scratch, we want to make tween stable totaly" -
the tween was "not stable and sometimes animations of objects happen
at once"). Round 65 built the event-level sequence; its completion
barrier could still only SEE two animation sources (the per-card
tween slots + the hand ledgers). Everything else - the attack lunge
(the one untracked CARD MOVEMENT), the summon-echo delay tween, the
embedded anim view's own tween, the resort deal-out SceneTreeTimer,
the reveal-restore timer, the replay auto-confirm timer - was
INVISIBLE to it, so an event could complete while its animations
were still running and the next event started on top of them. A card
freed mid-flight also took its completion promise to the grave and
WEDGED the hand ledgers (the barrier burned its whole 5 s bound), and
the per-CARD promise list could fire a deferral made after a delayed
request at the OLD tween's end (the early-fire leak).

0. THE ANIMATION DIRECTOR (gdscripts/duel/anim/duel_tween_director.gd,
   class DuelTweenDirector, a Node child of DuelView3D): the ONE
   registry of every tracked animation. An entry = {tween, channel,
   owner, oid, key, final (snap-to-end-state callable), payload
   (exactly-once completion), t0, resolved}. ONE gated resolution path
   (_resolve): MODE_FINISH (natural finish -> payload), MODE_SNAP
   (skip / watchdog / claim replacement -> final THEN payload),
   MODE_LOST (the tween vanished without finished - a freed owner /
   an external kill -> the payload STILL fires; a completion is never
   swallowed and the queue can never hang on a dead signal).
   Channels: flights (card move / flip), board (the attack lunge),
   echo (the anim view + its scheduled starts), timers (the managed
   delays - the SceneTreeTimer replacements), fx (cosmetic: vfx
   quads, badge pulses, flashes). BARRIER_CHANNELS = flights + board
   + timers + echo - what the sequence barrier waits out. Per-frame
   _process: the dead-object sweep (a freed card's flight resolves
   LOST -> its payload fires -> the ledgers drain) + the watchdog
   (any entry wedged over 4.5 s snaps to its final state - ONE
   authority replacing the scattered per-card checks).
1. THE FLIGHT HANDLE (DuelCardView.FlightHandle): completion is per
   FLIGHT now, not per card. The handle carries the flight's own
   tween, targets, promise list and exactly-once gate. A REPLACEMENT
   flight transfers the old handle's unresolved promises (they ride
   the new tween); a DELAYED request leaves the old flight animating
   (the delayed take-over, ROUND 49's contract) and its first step
   retires whatever is left - so the early-fire leak is dead: a
   deferral made after a delayed request fires at the NEW flight's
   end, never at the old one's. The card keeps ONE current flight
   (`flight`) + the live list (`_live_flights`); instant relayouts
   resolve every live handle at once; finish_flight_now snaps the
   current AND fires the strays. is_animating() = an unresolved
   handle exists. Every flight registers in the director (channel
   flights, final = the transform snap, payload = the handle's fire)
   - a freed card can no longer wedge the ledgers because the
   director keeps the handle alive and fires it.
2. THE GAPS CLOSED (every previously-invisible channel is tracked
   now): the attack lunge (vfx.gd) claims (card, "lunge") on channel
   board - the barrier sees it, and a real flight taking over the
   card kills the claim (the lunge snaps back to rest first), so
   exactly ONE motion owns a card's position; the summon-echo delay
   (event_players._play_summon_anim) is a MANAGED delay on echo - the
   next event can never start before the echo even BEGAN; the anim
   view's own tween (duel_anim_view) registers on echo with the
   (self, "main") claim; the resort deal-out beat (hand_animator) is
   a MANAGED delay on timers - the next event can never cut the
   resort mid-deal; the reveal face-restore (reveal.gd) is a MANAGED
   delay on timers; the replay auto-confirm (event_players) is a
   MANAGED delay on timers; the vfx quads / custom-scene lifetimes
   (duel_vfx_player) and the chain-badge pulse (badges.gd) ride fx.
   The card's flash rides fx with the (card, "flash") claim. The
   bare-card fallback (headless checks, no view ancestry) runs
   exactly the old way - untracked.
3. THE BARRIER (duel_sequence_controller): _group_alive() joins the
   director's BARRIER_CHANNELS first, then the legacy per-card
   query + the hand ledgers; the poll loop sweeps the hand ledgers
   every frame it waits (sweep_dead_ledgers: a view freed mid-
   flight leaves the ledger NOW, a group emptied through the sweep
   runs the one settle); the skip pass (_snap_group) snaps through
   the director (bounded 4 passes - a payload may legitimately start
   follow-up work, the resort deal-out, which the next pass snaps)
   then the card-level pass for the bare fallback. The hand ledger
   callbacks hardened: arrival_landed on a freed view DRAINS the
   group (the old early-return wedged it forever).
4. VERIFICATION: tests/r66_anim_check.gd (+ .tscn) - the registry
   (alive until finished; the payload exactly once; a natural finish
   never runs the snap callable), the per-object claim (re-tracking
   snaps the previous entry exactly once), the managed delays (the
   callback exactly once: natural, claim-kill, snap_channels), the
   watchdog (a speed-0 wedged entry snaps within the bound), the
   flight-handle semantics on a live bare card (the promise fires
   once at the flight's end; a replacement TRANSFERS; an instant
   relayout resolves at once; a DELAYED take-over never fires the new
   deferral at the old flight's end; finish_flight_now lands on the
   recorded target) and the LIVE duel scene (the view owns a
   director; the barrier channels are QUIET after the opening
   drain; a real hand flight registers in flights; a card view freed
   mid-flight drains the hand ledger BY ITSELF - the anti-wedge
   guarantee, no 5 s burn). gd_sanity_check green on every touched
   file; the public card API (animate_to / animate_arc_to /
   animate_shuffle_to / animate_deal_from / animate_flip_180 /
   retarget_flight / defer_flight_done / finish_flight_now /
   is_animating / tween_target) is UNCHANGED - board_sync,
   hand_layout, reveal and the tests kept their call sites.

## Round 65 details (previous round's header kept below)

Round 55 delivered - THE FLIGHT-GROUP LEDGER + THE TRUE CONSOLE RECT +
THE POSE TRANSITIONS + THE RESOLVE BEAT (the owner's seventh follow-up
list, golden rule: "ORDER IN ANIMATION IS MATTER ... ORDER NOT BY
ANIMATION OF SINGLE CARD BUT BY A TWEEN ANIMATED GROUP. FLEXIBILITY AND
REALISTIC MOVEMNTS OF CARDS MATTER TOO"):

0. THE TOP-LEFT BARS FIXED: the phase console's projected rect was
   built with `Rect2().expand(corner)` - an EMPTY Rect2 expands from
   the pane ORIGIN (0,0), so the "console rect" ran (0,0)-(max_x,
   max_y) and every board-pick bar centered on that origin-including
   rect - the owner's "currently it alwayes at top left". The rect is
   the strip's own corner MIN/MAX now (screen_map), so the zone-pick
   bar / the attack-target status / the unselect bar overlay the REAL
   projected console strip and follow it through view-dimension
   changes (R32).
1. THE HAND STATE MACHINE (the rebuild the owner asked for: "u may
   rebuild it based on card states in relation to action and hand
   states..remember the RULEs of hand cards layout design"): the
   ARRIVAL FLIGHT-GROUP LEDGER in hand_animator. Every arrival flight
   registers into its row's ONE tween-animated GROUP; the ONE flat
   strictly-horizontal resort pass is scheduled per GROUP - it runs
   when the group's LAST flight lands and is HELD while the row still
   has queued (pending) arrivals (deadline-guarded 1.6 s, flushed at
   the drain). Per-card states PENDING / FLYING / LANDED / SETTLED /
   REVEALED, hand states STEADY / DEALING / RESORTING (R31).
2. ONE RESORT PER BATCH (the "repeating for 3 times" root cause): the
   old code deferred ONE recenter PER ARRIVAL - a draw + an add in one
   batch, or two adds, ran two-three back-to-back passes (each
   re-solved for a growing presented count and shifted the row
   again). The ledger merges every arrival of the window into ONE
   group pass (verified: two arrivals -> every old card takes exactly
   ONE glide across the whole window, the turn-draw MERGED into the
   same group when its event raced the window).
3. THE LAYOUT GROUP DISCIPLINE: while a group is active NO layout
   path re-solves the row or displaces the resting cards - the old
   `inflight` gate exempted INSTANT layouts (pane resize / camera
   drift / perspective swing), so a drift mid-arrival re-solved the
   row for the presented count and SNAPPED the whole row (the
   parallel-displacement pattern the owner kept seeing). Now every
   layout trigger keeps the current solve during the window, the
   flights re-aim at the row's CURRENT append edge
   (arrival_append_target), and a laid card with NO solved slot keeps
   its position (never a bogus marker read on the reversed far row).
4. THE SHUFFLE DEAL-OUT IS PRESENTED-ONLY: resort_hand's phase-C timer
   solved markers for the RAW hand size and dealt by the RAW state
   index - a pending (queued-but-unplayed) arrival interleaved in the
   state hand opened an empty HOLE at its marker AND shifted every
   later presented card onto the WRONG marker (a left-to-right ORDER
   break). The deal-out maps by the presented list now (presented
   count + presented index, viewless presented cards keep their
   slots).
5. THE POSE TRANSITIONS (the owner: "based on card transition states,
   u may add transition animations, like card flip animation, change
   position..for relatic movements"): a field card NEVER snaps its new
   pose on a paced refresh - refresh_card computes the destination
   pose (DuelCardView.pose_rotation_for, the compute-only arm of
   apply_pose) and the tween SLERPS the card into it together with
   the position glide: a turn beyond ~11 degrees is a visible FLIP
   (0.38 s), a plain slide keeps the 0.22 glide; a paced MOVE's
   flight slerps into the DESTINATION zone's pose instead of
   teleport-posing at spawn (a SET spell flying from the hand turns
   cover-up mid-air) (R33).
6. THE RESOLVE BEAT (the "still immediate" root cause): the round-53
   gate only held a resolve move while the activation echo was STILL
   ON SCREEN - a long chain (or the animations toggle off, or the echo
   ended before the paced playback reached the MOVE) let the spell
   leave the instant the move played. The gate is two-layered now
   (event_players._resolve_move_wait): the playing echo is waited out
   FIRST (unchanged); with NO animation on screen an EFFECT-sent
   field->grave/banish move holds RESOLVE_BEAT (0.35 s) before the
   flight - never immediate. Battle destroys / cost sends / Instant
   playback / fast-forward stay immediate by design; the timeline
   hold covers the beat (anim_wait) (R34).
7. VERIFICATION: tests/r55_ui_check (24 checks - the true console
   rect + the NOT-top-left bar + the resize follow, the multi-arrival
   ONE-pass + the queued-hold + the left-to-right order, the field
   flip transitions (attack->defense animates the yaw clockwise, the
   face-down turn animates, both complete), the resolve-beat /
   echo-wait / battle-immediate / Instant-skip matrix, the idempotent
   pass + the drain flush) - PASS; r54_ui_check (21) - PASS;
   r52_ui_check (29) - PASS; r48_ui_check back at its HEAD baseline
   (the 2 reveal failures are cdb-dependent, byte-identical at HEAD);
   TestDuel MIRROR DESYNCS 0 PASS; popup_standalone / the r50 smoke
   set - PASS; r55_diag (a frame-traced natural duel) - 0 order
   violations, the opening deal + the turn draw each read as ONE
   flight window + ONE flat pass, the row ends centered.

Round 54 delivered - THE FLIGHT-FIRST HAND FLOW + the INSPECTOR
POPUP + the CONSOLE-ANCHORED BARS (the owner's sixth follow-up list):

0. THE ROOT CAUSE OF "the card is drawn before the draw phase, then it
   disappears and drawn again": recenter_hand touched a PENDING hand
   card that carried a LEFTOVER view from its previous zone (the drawn
   card's DECK-STACK view) - the resort glided it out of the deck pile
   into its hand slot BEFORE its MSG_DRAW played, and animate_deal_from
   then SNAPPED the moved view back to the deck for the deal. THE
   RULE now: every hand loop skips pending cards BY THE CARD, never by
   "has no view" (recenter_hand / resort_hand's gather / the per-frame
   rotation loop / _focusable_views / animate_move's exit gap-close);
   the view lookup alone was never a safe pending gate.
1. THE ROOT CAUSE OF "black meshes / empty space in their places
   before these actually drawn/added": every marker solve used the RAW
   hand size - pending arrivals included - so the opening MSG_DRAW
   solved the row for 6 while dealing 5 and the 6th slot sat OPEN for
   seconds. THE RULE now: the row solves for the PRESENTED cards only
   (presented_hand_cards / presented_hand_index in hand_animator; the
   presented count drives recenter_hand, resort_hand, animate_move's
   exit path, refresh_card and the marker re-solves).
2. THE OWNER'S ORDER RESTORED: "adding card to the hand at right
   first, then after completing that animation the next animation
   directly is resorting hand cards". animate_draw / animate_move land
   the flight at the row's RIGHT-edge APPEND slot (append_hand_slot -
   the row KEEPS its current solve while the card flies, the old cards
   stay STILL), and ONE flat strictly-horizontal resort pass
   (recenter_hand) runs the moment the LAST flight completes
   (defer_flight_done). retarget_flight's arc is 0 now (the mid-flight
   re-aim hop was the "vertical shaking"); recenter treats a
   FINISHED-but-still-valid tween by its POSITION, so the just-landed
   card takes a fresh flat glide instead of a retarget hop.
3. THE INSPECTOR POPUP: duel_popup.gd is @tool with @export control
   properties - the Mode enum (dropdown), the collapse switch, the
   card-cover texture and the editor-preview group - and a live
   _editor_preview() that renders the selected mode through the REAL
   chrome builders with placeholder cover thumbnails (WYSIWYG in the
   editor; the runtime flow is unchanged - "accessible as custom
   control properties in godot engine's inspector, not just in
   scripts"). entries.gd's cover fallback honors the exported
   cover_texture when the loader hands out its default cover.
4. THE CONSOLE-ANCHORED BARS: the thin board-pick bars (MODE_PICK_STATUS
   - the zone-picking bar, the attack-target pick status, the unselect
   bar) OVERLAY the 3D phase console's projected strip
   (screen_map.phase_console_pane_rect <- duel_scene's
   _popup_console_rect <- the popup's console_anchor Callable) and
   FOLLOW it on pane resizes (popup layout._on_pane_resized) and
   perspective swings (event_players._on_board_tag); the count updates
   re-place the bar; no anchor -> the centered fallback.
   VERIFICATION: tests/r54_ui_check (21 checks - the flight-first
   order, the still-old-cards, the append-slot aim, the strictly
   horizontal single-pass resort, the pending never-pre-placed, the no
   hole solve, the inspector properties, the console anchor + the
   resize follow) - PASS; r52_ui_check rewritten to the ROUND 54 order
   (29 checks) - PASS; r48_ui_check's stale realtime expectations
   retired + its frame-count waits (broken at the headless runner's
   real fps) replaced with wall-clock timers - back to its HEAD
   baseline (the 2 environmental reveal failures are cdb-dependent and
   fail identically at HEAD); TestDuel / state_mirror_check /
   popup_standalone_check / the r50 smoke set - PASS; history_finish /
   ritual_unselect / battle_effect / cost_cause / activation /
   response_popup fail IDENTICALLY at HEAD (the sandbox cdb lacks the
   decks' scripts - environmental, not code).

Round 53 delivered - the popup chrome moved into the reusable TSCN, the
hand-arrival flow became the realtime-displacement design (one flat
resort, no hops, no pop-ins), MSG_SELECT_CARD returned to the canonical
layout and the resolve-move waits out the effect animation (see the
Round 53 section below). Before that, Round 50 delivered THE
MODULARIZATION round (the owner's "divide large
code files" order): every GDScript over ~800 lines is split into
single-responsibility modules inside folder groups, ZERO behavior change.
The ceiling held: the largest script in gdscripts/ is now duel_scene.gd
at 799 lines (was duel_view_3d.gd at 4169).

THE PATTERN (uniform across all splits - keep using it for future work):
each oversized root kept its path / class_name / signals / ALL member
state / scene attachment, and delegates to RefCounted subsystem modules
(`var view: <RootType>` back-ref; modules NEVER preload the root - they
reference it only via its global class_name, so no preload cycles). New
roots that had no class_name gained one (DuelScene, DeckEditor) except
CardDatabase (an autoload - a class_name there is a hard parse error in
4.6, its modules use a loose `var view: Node`). Virtuals (_ready /
_process / _input) stay on the roots and delegate. String-based method
refs (connect/call_deferred/Callable) resolve on the module that now
owns the target. Pure-static classes (DuelMessages) became static
module namespaces with static delegators.

THE LAYOUT (folders as groups):
- gdscripts/duel/view3d/   - 14 modules (field_builder, phase_console,
  board_sync, pile_badges, hand_animator, hand_layout, camera_rig,
  selection, input_focus, reveal, badges, screen_map, vfx,
  outline_textures) under the slimmed duel_view_3d.gd (728)
- gdscripts/duel/scene/    - 9 modules (hud, timeline, event_players,
  prompts, select_flows, view_bridge, action_panel, player_popup,
  navigation) under duel_scene.gd (799, now class_name DuelScene)
- gdscripts/duel/popup/    - 6 modules (modes, questions, card_lists,
  pick_state, entries, layout) under duel_popup.gd (625)
- gdscripts/duel/driver/   - 5 modules (puzzle, replay, dummy, queries,
  helpers) under DuelDriver.gd (668)
- gdscripts/deck_editor/   - 6 modules (status_bars, counters,
  sort_controls, ban_menus, settings, deck_files) under DeckEditor.gd
  (346, now class_name DeckEditor)
- gdscripts/duel/state/    - event_apply (616) + queries under
  DuelState.gd (313; the `class Card` inner class STAYS in the root -
  it is referenced as DuelState.Card everywhere)
- gdscripts/duel/messages/ - parse, select_parsers, responses under
  DuelMessages.gd (231; the `class Reader` inner class STAYS in the
  root - tests/trigger_probe.gd uses DuelMessages.Reader)
- gdscripts/search/db/     - prompt_strings, queries under
  CardDatabase.gd (709; autoload path unchanged)
- gdscripts/duel/server_dialog/ - config, duel_mode, sections under
  server_settings_dialog.gd (498)

THE VERIFICATION (nothing shipped without it): headless Godot 4.6 +
gdtoolkit. Baseline captured BEFORE the refactor (TestDuel: PASS /
MIRROR DESYNCS 0 / core errors 0; popup_standalone_check PASS;
state_mirror_check PASS), identical results AFTER the merge, plus three
new smoke probes (tests/r50_editor_smoke, r50_carddb_smoke,
r50_serverdlg_smoke - the old probes never loaded the deck editor, the
db prompt strings or the server dialog) - all PASS. Multiple splits
carry byte/token-level equivalence proofs (every original line kept or
moved, bodies verbatim modulo the mechanical view. qualification).
Group sums grew only by delegator overhead: view3d 4169->4697, scene
3585->3782, popup 1594->1936, driver 1455->1710, editor 1159->1391,
state 1010->1095, messages 811->887, carddb 824->926, serverdlg
812->980.

KNOWN QUIRKS PRESERVED DELIBERATELY (zero-behavior-change rule): the
pre-existing self_view_swing_check SCRIPT ERROR ('cards' on a synthetic
keyless dict in _auto_fallback_prompt) is byte-identical to the
baseline and still reports PASS; the "No .cdb card database found"
push_error is environmental (cdb/ ships empty; the game downloads the
real database); tests/r49_ui_check.gd is STALE (its own parse error
predates this round). Nothing about the owner's animation/popup backlog
was touched - that work continues next round inside the new modules
(hand animations live in view3d/hand_animator.gd + view3d/hand_layout.gd
+ scene/event_players.gd; the chains strip in popup/entries.gd; ATK/DEF
order in view3d/hand_animator.gd _refresh_stat_row_orders).

Round 49 delivered - THE FLIGHT-INTEGRITY / SELECTIVE-REVEAL / CHAINS-
STRIP round (the owner's fifth follow-up list). Everything below is on
top of the Round 48 state (kept below this section).

0. THE LAZY TWEEN START + THE DELAY THAT NEVER KILLS A FLIGHT (the root
   of "resorting in a blink", "stuck in 3d at deck mesh", "cutted before
   finishing"): _start_move_tween now (a) captures the flight's START
   when the tween actually RUNS (after its delay), never at creation -
   a delayed resort created mid-flight used to snapshot the PRE-flight
   position and teleport the card back the moment the delay ended; and
   (b) a DELAYED tween does NOT kill the running flight at creation -
   the flight keeps animating through the delay and the new tween takes
   over from wherever the card is when the delay ends (the old code
   froze the card mid-air for the whole delay window). Only an IMMEDIATE
   tween replaces the running one.
1. THE TWO-PHASE ADD REALLY PLAYS NOW: animate_move schedules the
   phase-2 resort AFTER the phase-1 arc starts (the old order had the
   arc's tween KILL the new card's just-created delayed glide - the card
   never glided from the appended right-end slot to its solved slot:
   "final result of hand cards positions fixed only by new event or by
   adjust the preview ui"), and resort_hand's DELAYED branch never
   touches a flying card at schedule time - a per-card timer re-aims it
   at resort time (the flight finishes; the glide follows). An IMMEDIATE
   resort (MSG_SHUFFLE_HAND) still re-aims flying cards at once.
2. THE EVENT PACING COVERS THE REAL ANIMATIONS: _event_delay's MSG_DRAW
   hold is 0.14*(n-1) + 0.4 + 0.18 (the staggered deals + the flight),
   and a MSG_MOVE INTO the hand holds 0.42 + 0.02 + 0.3 + 0.045*(n-1) +
   0.18 (the two-phase add); a plain move is the 0.45 arc. The next
   event can no longer fire mid-deal / mid-resort and cut the sequence.
3. THE HAND-CENTER BLACK MESH: _stack_position answers LOCATION_HAND
   with the HAND ROW slot - the old `_:` fallback returned the FIELD
   CENTER (0, 0.03, 0), so a hand view created through the safety-net
   paths (_ensure_view / the drain-time sync) spawned a stray cover mesh
   in the middle of the board ("black meshes or empty space in their
   places before these actually drawn/added"). refresh_card's hand path
   also never targets the board center and never kills a running flight
   (retarget instead) - the "stuck at the deck mesh until the next
   event" freeze.
4. THE SELECTIVE REVEAL: reveal_hand_cards(p, refs) flips ONLY the
   cards the engine CONFIRMED (MSG_CONFIRM_CARDS's list) - the rest of
   the hand keeps its backs ("should only reveal related or selected
   card(s), not all hand cards"). A per-card reveal set (_revealed_cards)
   drives the resting rotation (_hand_card_rotation - a revealed card
   rests FACING the camera), the hover / preview rights (revealed cards
   are inspectable while the notice waits - "recognizable as visible
   card by the preview ui"), and the flip-back (unreveal inverts only
   the revealed cards, restoring each one's original visibility). The
   notice title reads "reveals N card(s)" for a partial reveal.
5. ATK/DEF ORDER, THE LATE-VISIBLE ROW: _refresh_stat_row_orders runs
   EVERY frame on EVERY row - the round-48 camera-transform gate +
   invisible-row skip kept a stat row that turned visible under a
   STATIONARY far-side camera (a monster summoned while viewing the
   other player's side) at its wrong order forever. The swap itself
   stays stateless and idempotent (ATK left of DEF in screen space,
   whatever the view).
6. MSG_SELECT_CHAIN (16) IS THE THUMBNAIL STRIP: the chains picking
   section is the horizontal card strip - ONLY card thumbnails (no name
   title nor subtitle beside them), centered, horizontally scrolling
   past the popup width. Click picks (gold frame), click again or
   Confirm activates; the round-48 vertical list and its height-cap
   solve are gone (that list was also the last "popup expanded in
   height" case).
7. THE UNSELECT BOARD CLICK: _on_selection_picked routes the glowing-
   card click to the unselect round when the release selection is live -
   the suppressed-popup tribute flow (round 48) emitted selection_picked
   for glowing cards but only the SELECT_CARD prompt was handled, so
   clicking the highlighted tribute monsters did NOTHING. It now answers
   the round exactly like the popup thumbnail did.
8. THE INSTANT HOVER PREVIEW: the preview panel's art fetch is
   full cache -> small cache -> BLOCKING small decode (a few ms, one
   card) - the preview never sits on the cover waiting for the worker
   thread ("late and delay in card preview ui animation when hover on
   thumbnails in deck, grave, banish..etc preview popups"). The pile
   viewer's cause overlay (the row + icon at the bottom of each
   thumbnail) is mouse-TRANSPARENT - the badge used to eat the hover.

Round 49 probe: tests/r49_ui_check.tscn (lazy tween, hand slot fallback,
event pacing, selective reveal + hover rights, late-visible ATK/DEF row).

## Previous state (Round 48)

Round 48 delivered - THE HAND-DEAL-SEMANTICS / REVEAL / POPUP-TIGHTENING
round (the owner's fourth follow-up list). Highlights:

0. THE APPEND-SLOT MAPPING, THE ROOT FIX (48b): _hand_append_slot now
   GROWS the row to the event's total marker count and reads the card's
   marker by HAND INDEX (p0: child == hand index; p1: child ==
   n-1-hand index). The old "solved + k" math broke on a row grown
   ENTIRELY by appends (the opening deal's seed growth leaves
   appended == child_count, solved == 0): the next draw read child 0 -
   the LEFTMOST slot - and the card LANDED ON the first card while its
   own marker slot stayed empty (draw_glitch_probe's B deal-cuts 4 -> 0;
   the owner's "black meshes or empty space in their places"). The
   animate_move bound check measures the row's TOTAL markers now too.
1. THE NO-RESORT DRAW: _layout_hands re-solves only when the marker
   count mismatches the LAID count (the cards this pass places), never
   the raw hand size - a QUEUED-but-unplayed arrival used to re-solve +
   RE-CENTER the row on every event batch through the pacing window,
   sliding the resting cards (the owner's "drawing new cards by ocgapi
   regulary should not make resorting"). A regular draw appends the new
   card at the PLAYER-RELATIVE RIGHT end; nothing else moves. Only the
   width-bound overflow (a big hand) takes the compression re-solve.
2. THE TWO-PHASE HAND ADD (a move into the hand): PHASE 1 flies the
   card to the appended right-end slot with the old cards FROZEN;
   PHASE 2 (right after the flight) resorts the whole row - the full
   re-solve glides every card with the shuffle-style stagger
   (resort_hand's mid-flight cards RE-AIM their running tween instead
   of killing it - retarget_flight).
3. CENTERED SEED GROWTH: an EMPTY row (the opening deal) grows from the
   seed anchor (the centered row's left slot), so the fully-grown row
   lands centered with NO pre-reserved slots (no gaps under cards that
   have not been dealt).
4. HAND REVEALS (MSG_CONFIRM_CARDS): hand cards hidden to the viewer
   flip FACE-UP with a smooth 0.32s rotation (art blocking-loaded
   first), a centered NOTICE popup waits for the player's OK (the paced
   timeline HOLDS - show_notice / notice_confirmed, never answered to
   the engine), then the flip inverts and every card returns to its
   ORIGINAL visibility. Replays auto-confirm after a beat.
5. ATK/DEF SCREEN ORDER, THE STATELESS SWAP: the per-frame pass swaps
   the row's children whenever the MEASURED screen order is wrong (ATK
   right of DEF), so a row that was already reversed and then read
   wrong again (the swing back to the near view) can never stay wrong
   (the r47 un-flip bug). Verified near / far / back by r48_ui_check
   AND the new StatOrderLive probe (no manual calls - pure _process).
6. POPUP TIGHTENING: the yes/no prompts (EFFECTYN 12/13) render the
   effect card as the small 40x58 TITLE CHIP (the 132x192 art row is
   retired); the min-size solver ZEROES the custom minimum before each
   pass and runs FOUR settling passes (two identical measurements end
   it), so a mode switch that REMOVED content shrinks back (the stale
   tall place-bar / yes-no sizes died); the chains list (SELECT_CHAIN
   16) grows the popup to its entries (the scroll's min height carries
   the list, capped by the pane) - the thumbnails actually render; the
   MSG_SELECT_PLACE (18) bar stays a compact one-liner.
7. THE UNSELECT BAR (SELECT_UNSELECT_CARD 26): board-only release picks
   (tribute material from fields / hands) NEVER open the thumbnail
   popup - the glowing 3D cards ARE the pick UI; an open range (min <
   max) shows the compact centered BAR (the place-bar design) with the
   running count + Finish. Pile picks keep the thumbnail popup.
8. THE RESULT BANNER (win / loss / draw): _center_result_banner
   re-solves the panel at SHOW time - content-sized (min zeroed,
   reset_size, combined minimum) with its CENTER on the pane center
   (the old build-time preset left its top-left corner at the center).

Verification this round: draw_glitch_probe PASS (A/B/C/D all 0 - the
4 B deal-cuts of the first 48 cut died with the 48b append fix),
r48_ui_check 33/0 (draw no-resort / two-phase add / stat order near-far-
back / chains list / yes-no tight / place bar / unselect board-only /
reveal hold+flip-back / result center), r47_ui_check 34/0 (the yes-no
art-row checks updated to the chip), TestDuel SINGLE + SELF PASS (0 core
errors), camera_rig_probe PASS, StatOrderLive PASS, state_mirror 37/0,
self_view_swing, console_reason, pile_cause, popup_circle,
response_popup, popup_standalone all green. ritual_unselect /
battle_effect / activation / cost_cause / history_finish carry the SAME
(or fewer) script-pack-less failures as the delivered round-47 baseline
(the sandbox tree has no cdb / script pack - the owner's full copy
does); format_check carries the SAME 14 pre-existing field-zone
relation failures documented at round 47.

Round 47 delivered - THE IDENTITY / FORCED-TEXTURE-GATE / POPUP-REDESIGN
round (the owner's third follow-up list). Highlights:

0. DRAW GLITCH, THE ROOT FIX: the pending-hand tracking is now
   IDENTITY-based. DuelState tags the EXACT Card objects onto the
   MSG_DRAW / MSG_MOVE events at apply time ("_cards" / "_card");
   the scene's pending set and animate_draw key on the objects, never
   on "hand.size() - drawn + i" index math (the state keeps ADVANCING
   while the paced playback lags - the erase un-pended the WRONG card,
   a relayout pre-placed the not-yet-drawn card at its hand slot and
   the deal teleported it back to the deck: "appears in hand,
   disappears, then the drawing animation"). draw_glitch_probe now
   reads A/B/C/D ALL ZERO (baseline showed the pop-in live).
   The rotation blink died with it: a resting hand card never re-poses
   through apply_pose() (refresh_card -> note_face only; the row owns
   the rotation).
1. FORCED TEXTURE GATE (the owner's rule: "NO DUEL STARTS NOR
   GENERATING SERIES OF CARD 3D MESHES BEFORE GETTING TEXTURES"): both
   start paths (duel + replay) collect every KNOWN code in the state
   mirror (both decks + extras) and AWAIT their textures (the loader's
   worker thread; missing art resolves to the cover) BEFORE
   driver.begin() - frame-driven polling, ~0.4 s on a missing-art set.
   Every spawn path keeps the per-card BLOCKING fetch (mesh BUILT with
   its art), popups / pile viewers open on the new INSTANT
   cached-or-cover fetch (get_texture_small_cached) with late art
   swapping in through small_thumbnail_loaded - a 40-card pile popup
   no longer decodes 40 images on its open frame.
2. UNKNOWN-CARD PREVIEW: hovering a card the viewer may not identify
   (the far hand, an opponent's set card, a code the cdb lacks) shows
   the CARD COVER with grayed translucent HeaderPanel/CardInfo, every
   badge hidden and EMPTY text (CardPreview.show_unknown) - never a
   fabricated level-0/ATK-0 panel. The preview's texture fetch answers
   from the small cache on a cold full-size miss (the full art upgrades
   silently) and the flip animation is snappy (0.12 s total, no
   cover beat).
3. ATK/DEF STAT ROW: ATK stays LEFT of DEF in SCREEN SPACE from BOTH
   perspectives (per-frame screen-order check flips the HBox3D children
   when the camera swings / rig rotates); each stat colors green/red by
   its OWN live-vs-base direction (0-base gains color now too); the row
   OVERLAYS the monster meshes (no_depth_test + render_priority 20,
   like the pile counters). camera_rig_probe verifies the order both
   views.
4. POPUP REDESIGN: the title EXPANDS THE POPUP HORIZONTALLY (autowrap
   OFF; wraps only past the pane width - the tall yes/no popups died
   with it); OPTION + SELECT prompts carry the small RELATED-CARD CHIP
   beside the title (set_title_art - a real 40x58 thumbnail in the
   header again, mouse-transparent); collapse hides EVERY thumbnail
   (the art rows AND the chip, not just the scroll); MSG_SELECT_PLACE
   renders as the centered BAR ([title + msg] left, Confirm right -
   show_place_bar / update_place_count); every decorative overlay in
   popups / pile viewers is MOUSE_FILTER_IGNORE (badges never eat
   hover).
5. WIN/LOSS/DRAW PANEL: hangs on the VIEWPORT PANE (PRESET_CENTER
   centers it on the actual view); the record saves under the GIVEN
   name only (history + replay together) - an empty name AUTO-DISCARDS
   (the dated auto replay-save is GONE, the Discard button is GONE).
6. HAND RESORT: MSG_SHUFFLE_HAND (the ocgapi shuffle case) GLIDES every
   card to its new slot with a per-card stagger + low arc
   (view.resort_hand + DuelCardView.animate_shuffle_to); a card LEAVING
   the hand closes the row's gap in PARALLEL with its flight (the old
   code only re-slid on arrivals).
7. UNSELECT_CARD (26) at a REGULAR tribute is the ENGINE'S choice, not
   a client bug: modern ocgapi scripts answer tribute material picks
   through Duel.SelectUnselectCard (the multi-round release flow), so
   the popup reads "Select cards to tribute / release" with the
   Finish button - that is the intended presentation for msg 26.

Verification this round: draw_glitch_probe PASS (A/B/C/D all 0),
TestDuel SINGLE + SELF PASS (0 core errors, 0 retries),
popup_circle_probe PASS (probe now waits for the PRESENTED prompt -
the raw driver signal fires long before the timeline drains),
response_popup_check 30/0 (probe skips hidden buttons - the place-bar
Confirm stays inert in the tree while other modes are open),
popup_standalone_check 15/0, NEW r47_ui_check 36/0 (title expand /
chip / collapse art rows / place bar / unknown preview),
camera_rig_probe PASS (+ the new stat-order check), console_reason,
battle_effect, state_mirror, ritual_unselect, tex_smoke all green.
format_check carries 14 PRE-EXISTING field-zone relation failures
(verified identical on the pre-round-47 tree via git stash - the
round-46 zone-depth relations, NOT touched this round).

Round 46 delivered - THE CAMERA-RIG + POPUP-TYPE-CIRCLE + FIELD-TEXT +
TRUE-LATE-TEXTURE round (the owner's follow-up list after round 45;
PLUS a hard compile fix the round-45 tree needed - see 0). Highlights:

0. COMPILE FIX (blocker): round 45's `_layout_hands` used
   `var view := _views[card] if _views.has(card) else _ensure_view(card)`
   - a ternary the analyzer CANNOT type (Variant vs DuelCardView) = a
   hard PARSE ERROR: the whole duel scene failed to compile and load.
   Now an explicit typed get(). Verified by actually RUNNING Godot
   4.6 headless (TestDuel passes end-to-end).
1. CAMERA RIG (duel settings > 3D View): ROTATION on all three axes
   (X tilt -50..55, Y orbit -180..180, Z ROLL -45..45), a ZOOM
   multiplier (0.4..2.5x, migrates the old duel_view_dist as 1/dist)
   and a camera-relative MOVE offset on all three axes (X screen
   right, Y screen up, Z dolly toward the field), all LIVE through
   refresh_camera(). Move + roll apply AFTER the solve in
   _apply_camera_pose (translate_object_local / rotate_object_local),
   so the fit's guards still hold for the default framing; the hand
   rows' camera-plane billboards follow the roll (hands stay parallel
   to the tilted screen). A "Reset 3D view" button restores the rig.
2. POPUP-TYPE CIRCLE: the bottom-right "i" circle now shows an
   INSTANT custom hover card (PanelContainer, no native tooltip
   delay) naming the CURRENT popup / prompt by the OCG API
   definition (message + id + UI mode + whose answer it waits for).
   It tracks EVERY live prompt - including MSG_SELECT_IDLECMD /
   MSG_SELECT_BATTLECMD which render through the phase console and
   never open the panel (the old hover read "No popup open" while
   the duel sat on the idle prompt).
3. FIELD TEXTS: the pile counters / ATK-DEF rows / zone captions
   solve their pixel_size from their LIVE camera distance
   (_refresh_field_text_scales) so they read at a CONSTANT angular
   size - the pile counters at exactly the level / rank badge's size
   (the owner: "deck/extra deck, grave..etc, field texts are very
   small, except level/rank/rating is good"). Re-run on every camera
   refit / perspective swing / rig change.
4. LATE TEXTURES (the REAL fix): the round-45 prewarm only CACHED
   the art - a REUSED deck-pile view (the opening-hand cards and
   mid-duel draws ride their old deck meshes) never got it APPLIED:
   the drawn card flew and rested with a null face. Now every spawn
   passes the BLOCKING-loaded texture through the DuelCardView
   constructor (the mesh is BUILT with its art), the old/new card
   loops in animate_draw apply the cached art to reused views, xyz
   overlay materials load their faces, and a face-up card with
   MISSING art renders the themed COVER on its front quad (never a
   gray blank).
5. DRAW GLITCH (the REAL fix): beside round 45's viewless-card skip,
   the scene now tracks the cards whose presentation event (MSG_DRAW
   / MSG_MOVE-to-hand) still sits QUEUED (_pending_hand_cards +
   view.set_pending_hand_cards) - _layout_hands skips them WHATEVER
   their view state, so a not-yet-dealt card can never be
   pre-placed at its hand slot (the probe-verified pop-in). The
   OPENING hands are marked pending at view build (they arrive as
   MSG_DRAW events once begin() runs). Mid-flight cards are never
   SNAPPED by instant relayouts anymore - only re-targeted when
   their slot actually moved (DuelCardView.tween_target /
   retarget_flight).
6. HEADLESS TEST SUITE (new): tests/draw_glitch_probe.gd (pop-in /
   deal-cut / rotation-blink / late-texture detectors over a full
   auto-played duel - all ZERO after the fixes),
   tests/camera_rig_probe.gd (all 7 rig controls move the camera),
   tests/popup_circle_probe.gd (the hover card names the live
   prompt). tests/self_view_swing_check.gd updated to round 44+
   semantics (_present_prompt / auto-answered kinds); the chain-list
   entries render their card-state badges again (round 29 spec,
   lost in the round-44 redesign); response_popup_check updated to
   the centered-popup + label-per-entry reality.

Round 45 delivered - THE POPUP-CLARITY + HAND-BILLBOARD + STAT-ROW round
(the owner's consolidated list after round 44). Highlights:

1. POPUPS: the title NEVER trims (autowrap instead of the ellipsis);
   the acting-card TITLE CHIP is GONE (no popup renders a small
   thumbnail beside its title anymore - the response / chains / select
   / pick-status popups all render the title alone); EVERY popup sits
   EXACTLY CENTERED in the view (the smart positioning - top-center
   question slots, near-anchor card-list placement, hand-band
   avoidance - is fully retired); an EMPTY chains list hides the whole
   picking section (title + Pass only, no confusing empty selection
   box); the gold selection frame renders ON TOP of the entry's click
   button (picked state is actually visible); every popup open is
   tagged with its OCG API message type (message_type) and a small
   always-present circle at the pane's bottom-right shows it on hover
   ("Current popup: MSG_SELECT_CHAIN (16), Mode: CHAINS") so popup
   issues can be reported by type.
2. ATK / DEF: ONE custom 3D HBox (HBox3D) per monster zone -
   [ATK] ["/"] [DEF], ZERO separation - sitting at the zone's LOCAL
   bottom edge (real 3D placement, depth-tested). The pile counters
   are real 3D labels riding just above their own pile top (they can
   be occluded by the hand row instead of painting over it) - zone
   texts never overlay out-of-zone items anymore.
3. THE 3D HAND: both rows are CAMERA-PLANE BILLBOARDED (every card
   shares the camera's exact basis - cards render parallel to the
   screen plane, undistorted by the view projection; the far row flips
   180 degrees so the backs face the viewer). The DRAW GLITCH root
   cause died: the driver applies events to the state BEFORE the
   paced timeline plays them, so eager layouts (_layout_hands on
   perspective swings / refits) created views for just-drawn cards at
   their final slots - the card appeared in the hand, then teleported
   to the deck when the deal started. _layout_hands now skips cards
   without views while the timeline is ahead (set_timeline_ahead) and
   resting hand cards hold the ROW rotation directly (no apply_pose
   snap-blink); slides / parallel-shifts tween toward the ROW rotation
   (no end-of-tween snap).
4. DEFENSE POSITION: the monster defense rotation is applied
   CLOCKWISE (yaw offset -90 instead of +90).
5. TEXTURES: the blocking fetch now covers every paced path - draws
   (prewarm), board syncs (_sync_zone), the embedded animation view,
   the reveal overlay and the pile viewer; a face never pops in after
   the mesh entered the scene.
6. DUEL SETTINGS: a "3D View" section - view rotation (yaw orbit),
   view tilt (pitch) and view distance sliders, applied LIVE through
   DuelView3D.refresh_camera().

Round 44 delivered - THE UNIFIED POPUP + HAND-STABILITY round (the
owner's 3D + UI reports after round 43). Highlights:

1. THE REUSABLE POPUP (duel_popup.gd + DuelPopup.tscn): ONE component
   with modes per engine message family (TEXT / YESNO / OPTION /
   PICK_STATUS / SELECT / CHAINS / ACTIVATE / UNSELECT) + a collapse
   switch + the acting card's title chip. It REPLACED the old
   duel_prompt_panel.gd + duel_response_popup.gd pair - the scene
   runs exactly ONE popup instance, so no popup can ever sit behind
   another. The collapse's EXPAND branch now restores EVERY sub-panel
   (the old bug: uncollapsing left all thumbnails + the confirm
   footer hidden forever).
2. POPUP BUGS: the question-mode art rows are freed per show (the
   "stuck thumbnail in any popup after / third thumbnail in the
   position selection" leak lived exactly there); every thumbnail
   uses the new BLOCKING art fetch (get_texture_small_blocking - the
   art or the cover is on the entry before the popup opens, "some
   times card thumbnails ... missing" gone); the ATTACK-TARGET select
   never opens the popup (the glowing field cards are the pick UI);
   "selection card / zone to ..." prompts carry the ACTING card's
   small thumbnail beside the title; the finish / record banner hangs
   on the duel ROOT (centered over the whole scene, not the 3D view
   only).
3. THE 3D HAND: both rows share ONE rotation each (the per-card full
   billboard FANNED the near row into an arc - "should be stright
   horizontal"); the row plane stepped 0.30 closer to the field; the
   bottom-clip pass builds its basis with Basis.looking_at (the old
   `Basis(euler)` call bound to Godot 4.6's axis-angle overload - the
   "axis ... must be normalized" error spam + an identity basis) and
   its drop is BOUNDED so a pane compression keeps the row STABLE
   relative to the camera ("hand cards going behind cam or going
   down" gone); view switches re-layout the rows INSTANTLY (no weird
   cross-flights); paced draw / move flights LAND at the resting row
   rotation (no end-of-tween snap).
4. THE DRAW GLITCH: the full-sync paths (_sync_zone / _layout_hands /
   the per-frame rotation loop) now SKIP cards that are mid-animation -
   the sync re-tweening killed the deal mid-flight ("card appears in
   hand then disappear then drawing animation of it" + the rotation
   blink). Art loads BEFORE the mesh enters the scene (blocking
   _ensure_face on every paced spawn / move / refresh path).
5. THE BOARD: every spell/trap-zone card sits VERTICAL (face-up spells
   INCLUDING the field spell and SET cards too - the old pose turned
   them like defense monsters); the banished zone is a plain outline
   FRAME (the negate-texture plate is gone); the phase pills render
   ~1.5x thicker (the theme strip is 620x135 - world height was
   0.144); ATK / DEF texts sit a little larger at the zone's LOCAL
   bottom edge (perspective-aware flip) with the level / rank / link
   text at the zone's own center; field / pile cards do not LIFT on
   hover anymore (hand cards keep it); the camera pitch rose to 46
   degrees (the reference view is ~50-65).
6. THE ACTION BOX: hover-driven for hand AND field cards (never
   click-toggled), no card thumbnail, FIXED height (the icon row
   only).
7. SELF MODE: the responder view swing moved into _present_prompt
   (after the timeline drains) and NEVER fires for auto-answered /
   empty-chain pass windows - the blink is gone.

Round 38 delivered - THE REPLAY + ANIMATION-VIEW + PROJECTED-BADGE
round (the owner's 18-point list after round 37). Highlights:

1. DRAW CRASH FIX: `duel_view_3d.gd animate_draw` read the LIVE hand
   with the event's index math while the paced timeline runs BEHIND the
   state (later events of the same batch already applied), so a draw
   followed by hand-losing moves read negative indices ("Out of bounds
   get index '-2'"). All draw paths are bounds-guarded now.
2. DRAW ORDER (the user's rules): the drawn cards deal from the deck
   top to the hand's player-relative RIGHT end, staggered; the OLD
   cards slide LEFT to their new slots IN PARALLEL with the deal (never
   staggered after it); nothing shuffles but engine events. The far
   row's slot order is REVERSED (the newest card lands on THAT player's
   right, not the viewer's).
3. STRAIGHT HANDS: both rows share ONE rotation (yaw from the row
   CENTER + a shared pitch) - the current player's hand reads as a
   flat orthogonal strip (no per-card fan/arc); the opponent's hand
   stands nearly VERTICAL with the card backs square to the viewer.
4. TWEEN DIET: the ONLY 3D animations left are draws, card moves, the
   chain-settle flash and the embedded animation view - the self-mode
   perspective swing is instant, the active phase pill no longer
   breathes, the LP bar snaps (the LP line is a DYNAMIC RICH TEXT
   label under each life bar: value + the last colored change + why).
5. THE EMBEDDED ANIMATION VIEW (duel_anim_view.gd): a standalone
   TRANSPARENT SubViewport always centered at HALF the pane size,
   click-through. SUMMON = a medieval DRAWBRIDGE (the card mesh lies
   flat at the bottom edge and rotates up around it until face-up);
   EFFECT ACTIVATION = face-up, no physical movement, a SHOCKWAVE ECHO
   GLOW (two additive expanding copies of the card texture + a
   brightness flash). Art is requested BEFORE the animation (cover
   fallback). The old center reveal overlay is retired from the
   summon/activate paths.
6. PROJECTED BADGES: the pile counters AND the zone stat texts ride the
   view RAY through their zone's projected center every frame (BADGE_DIST
   2.6 in front of the camera) - each text sits exactly centered over
   its zone through the projection. The LEVEL/RANK/LINK line sits ABOVE
   the ATK/DEF line, link monsters show their link rating, the ATK/DEF
   colors match the card preview UI (non-active positions darker).
7. REPLAYS (EDOPRO-style): every duel records its exact reconstruction
   set (the chosen engine SEED + flags + the exact fed deck lists +
   EVERY raw response through one chokepoint - local answers AND the
   practice dummy's) and auto-saves it to user://replays at the finish;
   the Home menu's Replays browser (replay_browser.gd) plays a record
   back through the duel scene with PAUSE + 1x/2x/4x speed - all
   animations intact (DuelDriver.setup_replay + replay_step gate the
   engine's pause points).
8. CHAIN BADGES: every live chain link shows the chains.png game icon
   with the link's sequence number rendered inside it, floating over
   the handler card; the resolving link pops (settle flash); CHAIN_END
   clears them.
9. THE HAND ACTION BOX IS HOVER-TOGGLED: top-centered over the hovered
   hand card, leaves with the hover (grace for moving the pointer into
   it); field cards keep the click popup. faceup_icon.png LEFT the
   action box (kept in assets); the flip_summon / face_up_def /
   def_set dedicated position icons arrived in BOTH themes' game_icons
   (the user's own textures).
10. PROMPTS WITH THUMBNAILS: the monster POSITION prompt shows the
    card itself as thumbnails (face-up attack / face-up defense rotated
    90 right / set cover); the activate-effect yes/no prompt shows the
    effect card's art.
11. RESULT PANEL truly centered (PRESET_CENTER + PRESET_MODE_MINSIZE -
    the old plain preset left its top-left at the view center).
12. LAYOUT: the view sits 0.5m lower (CAM_RISE_Y 0.8 -> 0.3 - the
    "move the 3D scene down 0.5 m"), the phase console nearly ON the
    mat (0.09 -> 0.04 - the "still slightly floating" report).

Round 37 delivered - THE TAG-FORCE PROJECTION + DUEL-END round (the
owner's reports after round 36's 3D rework; rounds 33-36 - updater
freeze fix, history/record UI, finish-state plumbing, the 8-point 3D
rework, the phase console HBox, hand HBox compression, the
window/ref-width camera, the missing-engine-binary hotfix - all ship
before this). Root causes found and fixed:

1. THE DUEL NEVER ENDED ("losing/win or draw by no cards in deck to
   draw, life point = 0 and by card effect like exodia effect not
   working"): the engine NEVER returns STATUS_END after a win - its
   turn loop restarts forever (verified in ygopro-core's processor.cpp:
   the Turn processor resets `step = restart`, and `field::process()`
   returns END only when the units list is EMPTY, which after MSG_WIN
   never happens). Every classic client (ygopro / EDOPro) STOPS THE
   MOMENT IT RECEIVES MSG_WIN. The old pump only finished on
   STATUS_END, so the duel kept playing turns after MSG_WIN.
   DuelDriver.pump now finishes the duel as soon as the state says a
   winner exists (deck-out, LP 0, effect wins like Exodia, draws) -
   DuelDriver.gd. WIN_REASONS also had reasons 1 and 2 SWAPPED (the
   core's Adjust win check writes rea=1 on the LP branch, rea=2 on the
   overdraw branch) - fixed in DuelConstants.gd.
2. THE OFF-CENTER ROWS ("hand cards container / cards not perfectly
   centered ... even when compressing in realtime", "phase buttons
   not perfectly alignment horizontal center"): HBox3D.relayout laid
   the row out from -sum_widths/2, which left the row off-center by
   (n-1)*gap/2 - the 6-pill phase console read 0.375 units RIGHT of
   the middle monster zone, and the hand row drifted sideways as it
   compressed. The row now centers on the FULL row width (cards +
   gaps), so both rows sit exactly on the middle S/T (hand) / middle
   monster (phase console) zone's horizontal center at EVERY
   separation - hbox_3d.gd.
3. THE TAG-FORCE ORTHOGONAL HAND ("better projection and a customized
   perspective/orthogonal view for hand cards ... like old yugioh tag
   force games"): hand cards are now PER-CARD billboards (each card
   rotates to face the camera from its OWN slot - billboard_toward's
   pitch clamp widened from -1.05 to -1.45 rad, since the risen camera
   looks down the near hand at ~70 deg); the old shared rotation left
   the end cards of a wide row foreshortened and the clamped pitch
   left EVERY card shy of perpendicular. Every hand card now reads as
   a flat full rectangle from any slot - the old game's 2D-hand look.
4. HAND STACKING + PICKING: a compressed row STACKS left-to-right
   (each card sits 6mm closer to the camera than its left neighbor -
   the depth test draws every card on top of its left neighbor and the
   pick ray hits the top card first); hand cards carry the FULL-card
   collider again ("you had to aim at the card's bottom to get it
   recognized" - the round-34 shrink is gone), the whole visible card
   reacts to the mouse.
5. ZONE TEXTS ("level/rank and atk/def field texts are broken
   rendering, maybe very small, and not billboard"): the level/rank
   and ATK/DEF labels now render with the EXACT recipe the user likes
   for the pile counters - BILLBOARD_ENABLED, depth-tested, floated at
   counter height (0.42) so the zone's card never cuts them, the
   counter pixel size (0.0022) and outline - duel_view_3d.gd.
6. LAYOUT POLISH: the hand row sits a little closer to the field
   (0.35 -> 0.15 past the deck's back edge); the phase console sits ON
   the strip (0.09) so the pills no longer float above it; the view
   moved DOWN 0.2m (CAM_RISE_Y 1.0 -> 0.8, still without moving any
   content).

Round 32 delivered - THE SETCODE-ARCHETYPE + ENGINE-ORDER-TRUTH + UPDATER
ROUND. The owner's new reports (extra-deck face privacy, the Trade-In
cost-cause, "script found but not working" 37613663, scriptless
44694191/30752324/98476659/25224340, the art-passcode 91583378/100459001 +
66701162/101403022 mismatches, trap monsters in the preview, counter
badges, zone texts, zone-sized overlays, and the three systems: updater /
history records / duel finish states) were all root-caused and fixed:

1. THE SETCODE ROOT CAUSE (the biggest one): gd_ocg's parse_setcodes read
   the cdb setcode as ONE u16 - but the classic cdb packs UP TO FOUR
   16-bit series into one integer (4194526 = 0x4000DE = Exodia 0xDE +
   Forbidden One 0x40). Every multi-series value failed the parse and was
   SILENTLY DROPPED: 707 cards of the main cdb alone lost EVERY archetype
   in the engine - every IsSetCard check failed and their effects could
   never activate ("a lot of cards not able to activate effects").
   parse_setcodes now splits packed values into their four series chunks
   (lib.rs). VERIFIED END-TO-END: Millennium Ankh (37613663 - the "script
   found but not working" report) needs 5 SET_FORBIDDEN_ONE cards +
   Phantom Exodia in the extra; before the fix its idle chain entry never
   appeared, after it activates, summons The Unstoppable Exodia Incarnate
   and returns itself to the deck (tests/activation_probe.gd, 7 checks).
2. TRADE-IN COST CAUSE (the "grave badge blames the wrong card" report):
   the engine writes MSG_CHAINING in AddChain step 2 and pays the cost in
   step 6 (processor.cpp ground truth) - the discard MOVE lands AFTER its
   consumer's chain link, while the chain is LIVE. Round 31 deferred
   every COST move to the NEXT CHAINING/SUMMONING, so the badge blamed
   "the first continuous spell activated" or "the monster summoned after"
   (exactly the owner's Sengenjin/Golem report). _assign_cause now names
   the LIVE chain's card for cost moves (the deferral stays only for
   no-chain procedure costs); reason_text_full renders "Discarded as a
   cost - Trade-In (38120068)". tests/cost_cause_probe.gd reproduces the
   exact reported duel against the real core (7 checks, raw event order
   printed).
3. EXTRA-DECK FACE PRIVACY: the pile viewer's extra-deck gate was
   local_player-based (always 0) and seeds carried a per-card known_face
   - A's extra deck showed faces to BOTH sides while B's own extra stayed
   covered for B. known_face is now ONLY public knowledge (a card that
   was public before the move); the owner's extra-deck knowledge is the
   viewer's PERSPECTIVE rule (con == view.perspective) - self-mode view
   swings show exactly the active side's own extra deck.
4. SCRIPTLESS / PASSCODE REPORTING (the 44694191-class reports): the
   current ProjectIgnis master pack HAS c44694191.lua, c30752324.lua,
   c98476659.lua, c25224340.lua (all register clean through the duel
   path, zero core errors - activation_probe) - an OLDER pack snapshot
   ships without them. The scriptless-card message now names the exact
   looked-up script file, the alias rule (interpreter.cpp register_card
   loads c<alias>.lua for within-±10 alternate arts), the pre-release/
   layout, and says "your pack snapshot may predate the card". Unknown
   deck codes say "usually a PASSCODE mismatch (an art / texture file
   code or an old passcode instead of the card's cdb passcode)".
   ThumbnailLoader falls back to the cdb alias's art file when the own
   code's art is missing (alternate-art covers render).
5. THE THREE SYSTEMS:
   - UPDATER (Home menu "Update card data", updater_dialog.gd): EDOPro-
     style download of ProjectIgnis/CardScripts (~25 MB) and
     ProjectIgnis/BabelCDB (the cards.cdb set) from GitHub - streams to
     disk, extracts via ZIPReader into user://script / user://cdb,
     re-merges the card database in place (CardDatabase.open_database());
     the next duel picks up the new scripts automatically.
   - HISTORY RECORD (duel_history.gd): every action / event as one
     human-readable line, cards named by NAME AND PASSCODE ("Trade-In
     (38120068)"), moves carry the same cause texts as the grave badges,
     phases / turns / LP / draws / shuffles / counters all recorded.
   - DUEL FINISH STATES + the record prompt: the finish banner shows the
     verdict + the win reason (an effect win NAMES the winning card -
     state.win_cause_code captured at MSG_WIN) + final LP, then asks
     EDOPro-style: Save record (rename it; writes
     user://history/<name>.txt) or Discard. SURRENDER button in the HUD
     (driver.surrender(): winner = opponent, reason 4).
6. UI: trap monsters (Silhouhatte Trick class) render their MONSTER side
   in the preview while standing in a monster zone (level badge + race /
   attribute icons + ATK/DEF next to the trap type badge - the live dict
   carries loc/pos now); COUNTER badges in the preview (the dormant
   CountersPreview template, one badge per counter type, named counters
   get their texture, counts in _live_values_key so changes re-render,
   QUERY_COUNTERS joined QUERY_FULL); per-zone texts in the 3D view (the
   LEVEL / RANK at the zone center - rank dark blue / tuner yellow /
   regular white - and the ATK / DEF line at the zone bottom - green
   boosted / red reduced, attack position bright / defense dim); the
   card-state overlay badge now covers the card's whole ZONE (0.91
   square) instead of 55% of the card.
7. New suites all green: activation_probe (7), cost_cause_probe (7),
   history_finish_check (19 - history lines with names+passcodes, the
   cause text, save_as, MSG_WIN effect-cause capture, surrender), and
   the whole prior battery: TestDuel (0 retries), battle_effect (11),
   pile_cause (13), ritual (8), console_reason (47), format (520),
   state_mirror, response_popup (41), popup_standalone, self_view (4),
   DebugPanelCheck.

Round 31 (archived below) delivered the pile-viewer-crash + cause-truth +
live-dummy round.
The owner's four reports were root-caused with deep engine probes (the
new tests/trigger_probe.gd drives the REAL core + pack through the exact
reported effect classes; the pack itself was verified BYTE-IDENTICAL to
the current ProjectIgnis/CardScripts master):

1. PILE VIEWER CRASH (player B's extra deck): open_pile called
   card.get("known_face", 0) on a DuelState.Card OBJECT - Godot's
   Object.get takes exactly ONE argument, so EVERY pile open errored
   ("Invalid call to function 'get' in base 'RefCounted (Card)').
   The flag round 30 intended never existed on the class. Card gained
   the real `known_face` var (set when a PUBLIC card lands in a cover
   pile / the owner's own extra deck; SHUFFLE_DECK clears it - the
   position knowledge dies with the shuffle; seed marks the owner's
   extra deck) and the viewer reads the property. Self mode now also
   reveals pile faces (reveal_all).
2. TRIGGER / ACTIVATION CLASSES VERIFIED ENGINE-TRUE (the "when
   normal/special summoned", "if this card drawn" and "non-quick"
   reports): the probe runs each class against the real core - Green
   Gadget's normal-summon search fires (EFFECTYN -> full chain), the
   special-summon trigger fires, Shayna 74212164's "when you draw this
   card" fires in the draw-phase SELECT_CHAIN window. NO binding bug:
   the ocgapi wire formats were re-audited (loc_info / cmd_ref /
   repos_ref / idle + battle command lists / EFFECTYN / CHAIN /
   response encodings all match playerop.cpp + card.cpp + duel.cpp).
   The broken-looking cases were (a) scriptless cards and (b) the
   practice dummy declining everything - both fixed below.
3. SCRIPTLESS CARDS (the "a lot of cards not able to activate"
   report): Pot of Greed / Upstart Goblin class cards ship NO script
   in ANY distribution (verified against the ProjectIgnis master
   clone - the pack here is byte-identical, 23001 card scripts). The
   engine gives unscripted spells no ACTIVATE effect, so they cannot
   activate - CORRECT engine behavior; the client's status-line
   warning now says it truthfully ("the EDOPro script pack ships no
   script for this card - unscripted card").
4. LIVE DUMMY (the biggest felt fix): the practice opponent's dummy
   responder answered every optional-effect prompt NO / PASS - the
   opponent's on-summon triggers, ignition effects and quick effects
   NEVER resolved in practice duels (the exact "effects not working"
   perception). It now follows the core's own DUEL_SIMPLE_AI
   semantics: SelectEffectYesNo / SelectYesNo answered YES, the first
   chain entry taken once per turn (forced windows always), reset
   each NEW_TURN. TestDuel still runs clean with 0 retries.
5. GRAVE CAUSE TRUTH (the "wrong cause desc" report): the chain-cause
   context lingered AFTER MSG_CHAIN_END - effect moves belonging to
   the NEXT activation / idle game got blamed on the previous chain's
   card; activation COSTS (paid BEFORE the chain link forms) carried
   no cause at all. The chain context now clears at CHAIN_END, and
   COST moves defer to their consumer (the next MSG_CHAINING - the
   activating card - or MSG_SUMMONING), exactly like tributes /
   materials already did. REASON bits were re-verified as the exact
   ocgapi_constants.h mirror (already fixed in round 28).
6. New headless suite: pile_cause_check (12 checks - the B-side extra
   deck pile opens with ZERO script errors, known_face transitions,
   and the cause matrix: battle -> attacker, chain effect -> chain
   trigger, post-chain move -> NO cause, activation cost -> the
   activated card, tribute -> the summoned monster). Full battery
   green: TestDuel, battle_effect (11), format (520), state_mirror
   (37), ritual (8), console_reason (47), popup checks, self_view.

Round 30 (archived below) delivered the script pack bundling +
subfolder scriptlib preload + multi-round select flow.
Every point from the owner's report was root-caused against the actual
C++ core and fixed (root cause first found via the ocgcore/gd_ocg test
harness: the wrong/missing script pack + false-retry detection + the
prompt-26 auto-fallback):

1. SCRIPT PACK BUNDLED: the full ProjectIgnis script distribution now
   SHIPS in `script/` (19k+ card scripts - official/ goat/ pre-errata/
   pre-release/ rush/ skill/ unofficial/ + the root procedure libraries
   + COPYING) - cards work out of the box, no user://script drop
   needed. The engine scans the root AND every immediate subfolder for
   c*.lua (refresh_script_paths builds the search list).
2. SUBFOLDER SCRIPTLIB PRELOAD (gd_ocg): preload_scriptlib now also
   loads every non-card .lua from every subfolder (unofficial/
   proc_unofficial.lua + rankup_functions.lua were NEVER loaded before
   - unofficial card scripts died on nil aux functions). Per-(root,
   file) keyed; root files first (constant.lua + utility.lua in
   PRELOAD_ORDER), then the rest, then each subfolder alphabetically.
3. FALSE-RETRY FLAG (the retry-storm root cause): a SELECT whose id
   matched the previous prompt was flagged "retry" ("invalid choice").
   The core legitimately re-asks the same id (SELECT_UNSELECT_CARD
   once per picked card, SELECT_CHAIN per player). A select in the
   batch is now ALWAYS fresh (retry=false); only an actual MSG_RETRY
   event marks a rejected answer, and the opponent dummy streak resets
   on every fresh select. This alone killed the "try again" storms and
   the auto-fallback escalation stops.
4. SELECT_UNSELECT_CARD PLAYER FLOW (prompt 26 - ritual tributes /
   kaiju-style releases): _present_unselect_prompt shows the still-
   selectable cards glowing on the board + one combined thumbnail list
   (select cards first, then already-picked); every click answers one
   round ([1][global index] via DuelMessages.resp_unselect_card), the
   core re-asks with the card moved to the picked list (click again to
   take it back out), Finish/Esc answers -1 when finishable/cancelable.
   The old auto-fallback answered the first card left-to-right and its
   second round tripped the false-retry flag -> stopped duels. Kept
   only as an outside-UI fallback (finishable -> -1, else first card).
5. AUTO-PASS EMPTY CHAINS: an empty non-forced SELECT_CHAIN list (the
   battle-resolve "A/B player may respond" flood - each attack step
   asks BOTH players) is answered -1 immediately with a status line
   ("X has no responses - passing") instead of opening a Pass-only
   popup dozens of times.
6. CARD-STATE OVERLAY = ONE CENTERED BADGE (~55% card width) on the
   VISIBLE face only, unshaded + no depth test, render order through
   the MATERIAL's render_priority (Godot 4 has no GeometryInstance
   render_priority - the assignment was a silent SCRIPT ERROR on every
   card build; fixed). Popup thumbnails show the same single centered
   mark (badges stack in a column only when several states coexist).
7. PHASE PILL: vivid blue tint at full alpha + emission glow + a slow
   breathing pulse (scale 1.0 -> 1.06, _pulse_phase_button with a
   killed-and-reset tween; get_meta(name, default) warned even with a
   default -> has_meta gate - another silent error, 834 occurrences in
   one test, fixed).
8. LEVEL/RANK STAR TEXT: remove_theme_color_override also strips the
   .tscn's BLACK theme override (the level/rank/pendulum counts fell
   back to the light THEME color in every live preview). Base colors
   are captured at ready and restored on clear (_clear_label_color).
9. PILE VIEWER: grave/banished entries overlay the CAUSE CARD thumbnail
   + reason icon at the art's bottom (the effect's card / the attacker
   / the card that used this one), and cards the client KNOWS inside a
   cover pile render their face (deck top cards seen via MSG_MOVE
   before a shuffle, the owner's extra deck) - opponent piles stay
   covered.
10. C0 WARNING SUPPRESSED: card code 0 is the engine's internal temp
    card - the scriptless notice is suppressed for it entirely.

Verification this round: TestDuel SINGLE + SELF + TAG all PASS (0 script
errors, 0 retries, 0 mirror desyncs), battle_effect_check 11/0,
ritual_unselect_check 8/0 (round 30 test: Black Illusion Ritual ->
Relinquished through all SELECT_UNSELECT_CARD rounds with ZERO retries,
material lands with the ritual release reason), state_mirror_check 37/0,
response_popup_check 33/0 (restructured: the live empty-chain
auto-pass is verified, thumbnail checks synthetic), format_check 520/0,
console_reason_check 47/0, self_view_swing_check 4/0, DebugPanelCheck,
popup_standalone_check 17/0, EngineProbe + ShotDuel (4 screenshots
VLM-checked) all PASS. libgd_ocg.so rebuilt (subfolder preload) and
mirrored into bin/. Two silent Godot-4 API errors fixed
(render_priority on MeshInstance3D, get_meta_or_null - neither exists
in Godot 4). No script errors remain in any harness run.

Needs checking (owner verification list for round 30)

1. Fresh install: card effects run out of the box (the script pack
   ships in script/ - including unofficial-card aux libraries).
2. Ritual summon (Black Illusion Ritual / Relinquished or any ritual):
   YOU pick the material card by card (glow + thumbnail list, click a
   picked card again to take it back), Finish ends it - no retry
   storms, no stopped duels.
3. Battle: the "A/B player may respond" windows with nothing to chain
   auto-pass with a status line - only real chain windows open the
   pick UI.
4. A negated card shows ONE centered ban-circle badge (front or back
   face as visible); forbidden shows the dark bar badge.
5. The current phase pill glows vivid blue and breathes; the others
   dim (enabled 0.62, disabled 0.30 alpha).
6. Duel preview: level/rank star counts read DARK (as in the deck
   editor), green/red only while modified.
7. Pile viewer: grave/banished entries carry the cause card + icon at
   the art's bottom; your own extra deck shows real faces; deck tops
   seen before a shuffle render their face.

Round 29 delivered - THE PLAYER-AGENCY + LIVE-STATE ROUND. Every point
from the owner's new report was root-caused against the actual C++ core
(rust-extension/ocgcore/ygopro-core, freshly cloned) and fixed:

1. BATTLE-RESOLVE "that was not a valid choice" LOOP: the core REJECTS
   a -1 answer on a FORCED SELECT_CHAIN (playerop.cpp - `if(!forced &&
   returns == -1)` then `< 0` -> MSG_RETRY), and our chain popup ALWAYS
   offered a Pass button - every forced prompt (trigger_f windows,
   forced activations) MSG_RETRY'd, re-presented, and re-answered the
   same way: the reported "a lot of 'A/B player may response' with 'not
   a valid choice'". The popup now HIDES Pass while forced (note: "This
   activation is forced - pick a card"); free prompts keep Pass. The
   repeated windows themselves are the engine's damage-step response
   opportunities - each is now answered correctly on the first click.
2. TRIBUTE / MATERIAL AUTO-PICK REVERTED (owner: "should be player able
   to select monster to tribute... currently the system automatically
   chooses first monsters from left to right"): MSG_SELECT_TRIBUTE and
   MSG_SELECT_SUM now present the SAME glow / thumbnail-popup / Confirm
   flow as SELECT_CARD (removed from _is_auto_answered_kind and
   _auto_fallback_prompt). SELECT_SUM gets a LIVE sum readout in the
   pick bar (DuelMessages.validate_sum mirrors the core's
   select_sum_check1 exact walk + the k-greater mx/mn formula - the
   Confirm gate stays honest client-side).
3. "BATTLE PROTECTION IGNORED" INVESTIGATED WITH A REAL HARNESS:
   tests/battle_effect_check.gd runs Dragonecro Nethersoul Dragon
   (8198620 - "Monsters cannot be destroyed by battle with this card")
   into an equal-ATK battle twice - WITH the script pack the battle
   target SURVIVES, WITHOUT the pack both monsters die (the negative
   control). The ocgapi binding + script application are CORRECT for
   scripted cards; the owner's broken case is a custom/scriptless card
   (Dragonecro's own text also does not protect itself - the script's
   target function covers only the battle OPPONENT).
4. "EFFECT ON SUMMON DID NOT HAPPEN" INVESTIGATED THE SAME WAY: Green
   Gadget's Normal Summon asks SELECT_EFFECTYN (code 41172955) through
   the real engine, YES runs the search, Red Gadget lands in the hand -
   the trigger pipeline works for scripted cards; the report's card is
   again scriptless/custom (or its trigger was Passed in a chain
   window).
5. CARD-STATE OVERLAYS (negated / forbidden): QUERY_FULL now includes
   QUERY_STATUS + QUERY_BASE_(ATK/DEF) (DuelConstants); the live status
   word reaches the mirror (card.live.status) and drives (a) a small
   ban-circle / forbidden badge quad on BOTH faces of every 3D card
   (duel_card_view.set_state_overlay - STATUS_DISABLED =
   "effects negated", STATUS_FORBIDDEN = "cannot be used"; textures
   generated procedurally in duel_state_badges.gd), and (b) the same
   badges in the thumbnails of the response popups (entries carry
   `status`).
6. PILE HIGHLIGHT + ACTIVATE ACTION: while an idle/battle prompt is
   live, any deck / extra / grave / banished pile holding an
   activatable chain card GLOWS (pulsing gold on the pile tile -
   duel_view_3d.set_pile_highlight); the pile context menu gains
   "Activate (N)" next to View, which opens the ACTIVATE-PICK popup
   (one thumbnail per activatable card, pick one + Confirm) and answers
   the live prompt with that chain entry (idle command 5 / battle
   command 0).
7. PLAYER STATE POPUP (avatar click): the HUD plates are clickable -
   the popup lists the player's NON-DEFAULT states with reasons:
   first-turn attack ban (duel rule), draw count this turn (with the
   causing card when a multi-draw resolved under a chain link),
   normal-summon-used / special summons / attacks this turn, the
   engine's own PLAYER_HINT restrictions (PHINT_DESC_ADD - the core
   announces "cannot attack"-style ongoing effects) and the negated /
   forbidden field cards by name (DuelState tracks player_hints +
   per-turn facts; MSG_PLAYER_HINT/MSG_CARD_HINT are applied to the
   mirror).
8. LIVE CARD PREVIEW: hovering a duel card merges the database row
   with the engine's live values. atk/def: current vs base -> GREEN /
   RED (temp modifications), base vs printed (or a "?" turning
   concrete) -> dark REPLACED foreground; level / rank / pendulum
   scale: green / red by sign (the engine reports one combined value -
   no base split exists); a REPLACED name (the engine's alias) shows
   the new name dark, a REPLACED race swaps the race icon with a dark
   plate behind it, attribute / card-type changes just swap the related
   icon / badge (the art stays the original), and the engine's
   per-card CHINT_DESC hints append under the description. Re-hovering
   an unchanged card does not replay the flip (live-value key).
9. PHASE BUTTON VISIBILITY (owner: "more visible color of current
   active phase's button"): the current phase pill is a warm gold at
   full alpha with a bright, heavier label - the active phase reads at
   a glance from either side of the table.
10. Face-down deck/extra cards in SELECT popups keep their real
   thumbnails - the core always writes real codes in SELECT_CARD lists
   (playerop.cpp), so the engine-revealed cards show their art (round
   28 behavior, now documented in S18).

Verification this round: TestDuel SINGLE + SELF PASS (401 prompts, 0
retries, 0 mirror desyncs, field-card click green), battle_effect_check
(11/0 - the with/without-script battle control), response_popup_check
41/0 (forced-Pass hidden, state badges, activate-pick), state_mirror_check
37/0 (incl. the validate_sum matrix), format_check 520/0,
self_view_swing_check 4/0, console_reason_check, DebugPanelCheck and
popup_standalone_check all PASS. Harness: godot 4.6-stable headless,
libgd_ocg.so rebuilt from the current core master, ProjectIgnis
CardScripts pack (script/official + root scriptlib) in user://script.

Needs checking (owner verification list for round 29)

1. Tribute summon: you now PICK the tribute monsters (gold glow + the
   pick bar; Confirm summons) - no more automatic left-to-right picks.
   Synchro/xyz material picks show a running sum ("target 8 - current
   base 6") and Confirm stays enabled only while the engine would
   accept the set.
2. Battle resolve: forced "A/B player may respond" windows show NO Pass
   button ("This activation is forced - pick a card") - the
   "not a valid choice" retry spam is gone; free windows still Pass.
3. A card with effects negated (Skill Drain style) shows the red ban
   badge on its 3D card AND in popup thumbnails; forbidden cards show
   the dark bar badge.
4. While a pile (deck/extra/grave/banished) holds an activatable card,
   the pile tile glows; its context menu offers "Activate (N)" ->
   pick a card -> Confirm -> it activates.
5. Click your avatar plate: the popup lists non-default states with
   reasons (first turn cannot attack, draw count 2 by <card>, normal
   summon used, attacks declared, engine-announced restrictions,
   negated cards by name).
6. Hover a modified monster: ATK/DEF show green/red for boosts/drops,
   dark for replaced values ("?" -> number, "becomes X" sets), level /
   scale changes color by sign, a replaced name shows the new name
   dark, a replaced race swaps the icon with a dark backdrop, changed
   attribute/type just swap the icon/badge.
7. The current phase button is clearly lit (warm gold) at all times.
8. Cards with missing scripts STILL announce themselves once with the
   actionable reason (custom / Rush / prerelease / pack-missing) -
   those play without their scripted effects by design; Dragonecro-
   style official cards apply their battle protection (see
   tests/battle_effect_check.gd).

Round 28 delivered - THE SELECTION POPUP + CAUSE-TEXT + MIRROR
INTEGRITY ROUND. Every symptom from the owner's new debugger log + the
fresh JSONL duel dump (Exodia vs illusion, self mode) was root-caused
against the actual C++ core source (rust-extension/ocgcore/ygopro-core,
cloned at build time) and fixed:

1. SELECTION POPUP WITH THUMBNAILS: SELECT_CARD prompts that include
   cards NOT clickable on the 3D board (deck / graveyard / extra deck /
   banished / the far side's hand - exactly the owner's "cannot select
   deck or grave cards directly, we need popup thumbnails") now open a
   thumbnail popup (DuelResponsePopup.open_select): one entry per
   selectable card with location badges, click-to-toggle with min / max
   / cancel rules, a count + Confirm / Cancel footer, auto-confirm at
   exact fill, hover-inspect previews, and BOTH interfaces pick the
   same set (3D clicks glow gold steady when picked). Pure field /
   own-hand selections keep the 3D glow flow (no popup clutter).
2. SMART POPUP POSITIONING: the select popup anchors NEAR the pane
   point of the selectable cards' own board spots (pile tiles / hand
   strip average) and NEVER covers the acting player's hand band; the
   chain popup's centered placement now pushes itself off the hand band
   too ("popup covering its hand cards, so not able to select hand
   cards"). Everything clamps fully inside the pane.
3. SELF-MODE VIEW SWITCHING hardened: the responder swing skips
   prompts that get AUTO-ANSWERED (tribute / sum / counter / announce
   - no pointless flicker), and _present_prompt's default branch now
   restores the turn player's view right after an auto-answer (the
   view used to linger on the wrong side until the next turn).
4. THE 145 MIRROR DESYNCS ("Deck of player 0: engine [X, A, B ...] vs
   mirror [A, B ..., X]"): a MOVE into the deck reported the card's
   FINAL list index (field.cpp add_card + get_info_location: seq 0 =
   BOTTOM = insert at front, seq size-1 = TOP = append) but the
   mirror's deck branch tested a meaningless "== 1 -> push_front, else
   append" (add_card INPUT semantics) - a card returned to the deck
   BOTTOM was APPENDED to the top instead, rotating the whole list by
   one for the rest of the duel. Deck / extra inserts now honor the
   reported final index.
5. CARD IDENTITY AUTHORITY: _apply_move TRUSTED the mirror's
   from-slot object and discarded the engine's MOVE code - any slot
   drift moved the WRONG card object (the owner's exact symptom: a
   drawn trap answered prompts as the monster sharing its slot; the
   grave later showed the monster's thumbnail with a wrong cause
   text). The engine's code now WINS every move (in-place repair +
   a recorded IDENTITY REPAIRED note for the JSONL), idlecmd action
   matching and selection-index lookups gained a same-controller
   same-location CODE fallback, and the debug verifier became a
   SELF-HEALER: a desynced zone is resynced from the engine's
   authoritative query on the spot (healed zones are counted; only
   unhealable desyncs still count as desyncs).
6. WRONG GRAVE CAUSE TEXTS (banish-by-effect read "Lost in battle",
   used-up spells/traps read "Used as Ritual Material for X",
   battle destroys read "destroyed by card effect"): the GDScript
   REASON_* table was hand-written and shifted almost everywhere
   (REASON_EFFECT sat on the BATTLE bit and vice versa; REASON_RULE
   sat on the RETURN bit). It is now the EXACT 1:1 mirror of the
   engine's ocgapi_constants.h (verified against the C++ clone), the
   reason_text / reason_text_full / reason_icon_path decoders were
   rewritten on the true bits (battle destroy = 0x21, effect destroy
   = 0x41, banish-by-effect = 0x40 -> "Sent by an effect", used-up
   S/T = 0x400 -> "Sent after it resolved", hand limit 0x4400,
   ritual material = RELEASE|RITUAL|MATERIAL with the summoned
   monster as cause ...), and the cause-card attachment (battle
   attacker / chain trigger / material-for-summon backfill) works on
   the true bits. tests/console_reason_check.gd now asserts the raw
   engine wire composites.
7. "NO SCRIPT FOR CARD c..." WHY: the owner's deck mixes custom
   BabelCDB cards (Pot of Sloth, Nightmare Hands ...), Rush Duel
   cards (160411003 ...) and prerelease cards (Exodia the Obliterator
   ...) - those have NO c*.lua anywhere (the EDOPro pack has none for
   them), so the core logs the informational initial_effect error and
   the card plays without its scripted effects (all OFFICIAL cards in
   the same duel ran green). The one-time-per-card warning is now
   NAMED and CLASSIFIED ("Rush Duel card: no OCG script exists" /
   "prerelease card" / "no script pack installed - drop an EDOPro
   pack into user://script" / "the installed pack is missing this
   official card - update it"), detected via the cdb ot flags + a
   real scan of the script roots (c*.lua presence), and reaches the
   status line, not just the log. The messages are expected for
   custom/rush/prerelease cards - not a bug to zero out.
8. THE RUST PORT self-seeding hypothesis was DISPROVEN against the
   live pack (modern ProjectIgnis scripts use "function s.initial_
   effect(c)" directly, no s[id] indexing) - the C++ core at master
   needs no seeding and neither does the ocgapi-rust port; no
   interpreter change needed for the real pack.
9. tests/state_mirror_check.gd (31 checks) pins the deck-insert
   semantics, the engine-code authority + repair recording, the
   zone self-heal and the REASON_* bit table itself.

Verification this round: state_mirror_check 31/0 PASS, the reason
matrix in console_reason_check asserts raw engine composites (0x21 /
0x41 / 0x40 / 0x400 / 0x4400 / 0x4500 / materials), and response_
popup_check gained a full SELECT-popup section (entries, badges,
hand-band clearance, toggling, confirm). Run everything with the real
harness: godot --headless --path . res://tests/... with the ProjectIgnis
pack in user://script (tests/state_mirror_check.gd needs no engine).

Needs checking (owner verification list for round 28)

1. Any duel where an effect asks you to pick cards from the GRAVE /
   DECK / BANISHED / EXTRA deck (or a mix): the thumbnail popup opens
   near those piles, never over your hand; click thumbnails (or the
   3D board where clickable), Confirm sends.
2. SELF mode: when B answers during A's turn the view swings to B and
   back to the turn player after the answer - including through
   auto-answered tribute / sum / counter prompts (no stuck view).
3. Grave / banished pile cause texts read correctly now: "Destroyed
   by battle - <attacker>", "Destroyed by an effect - <card>",
   "Sent by an effect - <card>", "Sent after it resolved" (used-up
   spells/traps), "Tributed for the Summon of <monster>",
   "Used as Ritual Material for <monster>" ...
4. Cards that move back into the deck (to top or bottom): the F12
   console shows ZERO mirror desyncs afterwards (previously every
   such move rotated the mirror for the rest of the duel - the exact
   Exodia-vs-illusion log's 145 desyncs).
5. A drawn trap answers as a trap (its contextual actions are trap
   actions; in the grave it shows its own art): the engine's MOVE
   code is now the authority and the verifier self-heals any drift -
   the JSONL records any "IDENTITY REPAIRED" / "MIRROR DESYNC (healed)"
   entries when a repair ever fires.
6. The scriptless-card warning now names the card and says WHY it
   has no script (custom / Rush / prerelease vs missing pack) - for
   custom cards those messages are expected and harmless.

Round 27 delivered - THE INTERACTIVITY + IDENTITY ROUND. Every symptom
from the owner's debugger log + report was root-caused and fixed, with
the real runtime harness (Godot 4.6 binary, current EDOPro script pack
in user://script, the CURRENT ProjectIgnis/BabelCDB databases):

1. CANNOT INTERACT WITH FIELD'S CARDS (select to activate / attack /
   flip summon / target picks): the ZONE TILES' picking colliders were
   TALLER than the cards lying on them (tile box top 0.11 vs card
   collider top ~0.097), and Godot physics picking delivers the input
   to the CLOSEST collider only - every field-card click hit the tile
   and did nothing. The tile colliders are now thin + low (top 0.03,
   under every card), and the picking toggles are unambiguous: during
   a ZONE selection all card picking is off, during a CARD selection
   all tile picking is off (R19). TestDuel now CLICKS a field monster
   through the real mouse pipeline every run (single/self/tag/puzzle).
2. PLAYER B / "CARDS IDENTITIES BROKEN" (monsters as spell / trap
   cards, extra cards landing in the main deck, the mirror-desync
   spam "Deck of player 1: engine [26] vs mirror [24]"): TWO layers.
   (a) The card database feed covered ONLY the primary deck - a self /
   tag second deck's cards never reached the engine, so they played at
   type 0 (render + act as spell cards, effects dead, extra-deck cards
   redirected into the main deck by add_card). The feed now covers
   EVERY deck (S25). (b) The bundled cards.cdb predated the user's deck:
   the current BabelCDB distribution (cards.cdb + rush + prerelease +
   unofficial + skills, 25k+ rows) is bundled now, so newest-set decks
   resolve identities + option strings (S24). Unknown cards are
   reported on the status line + the debug recorder.
3. The deck feed/mirror now follows the ENGINE's own add_card redirect
   rules (extra-deck monster -> extra pile wherever listed; anything
   else in #extra -> main deck) - the R17 mirror verification stays
   ZERO-desync even for mis-built decks (S26). The user's exact log
   (deck desyncs all duel) reproduces GREEN now.
4. OPTIONS MESSAGES carry USEFUL EXPLANATIONS: effect-description
   numbers decode with the EDOPro formula (`code >> 20` / low 20 bits
   - card str tables via the cdb `texts` rows, system strings via the
   bundled `res://strings.conf`): SELECT_OPTION buttons show their real
   texts, YESNO / EFFECTYN show the decoded QUESTION, HINT_SELECTMSG
   texts head the selects they explain ("Select cards to destroy"),
   HINT_MESSAGE texts reach the status line (S24).
5. OWN SET CARDS: face-down set rendering for BOTH sides (round-26's
   art-up-for-owner REVERTED per the owner's clarification) - the owner
   peeks through the hover / focus PREVIEW panel instead (R18).
6. DEBUG DISPLAY + SAVE: F12 never fired without GUI focus
   (_unhandled_key_input only runs along the focus chain - the duel
   keys Tab/arrows/Enter/B/M/E/Esc/F12 were ALL dead until some 2D
   button was clicked first); the routing now uses _unhandled_input
   (R21). The console gained an "Open folder" button that reveals the
   hidden user://debug directory in the system file manager (the
   "where are my saved logs" answer). tests/DebugPanelCheck.tscn
   verifies panel display + JSONL save end to end.
7. The 4 analyzer warnings from the owner's debugger log are fixed
   (unused `with_code` param in duel_debug.gd; the three shadowed
   `face_visible` static-function params in duel_card_view.gd).
8. The puzzle's opp-grave card 42078134 (gone from the current db) was
   replaced with an existing card; the format_check expectations were
   rewritten RELATION-based (the mat spacing evolved and 184/550 frozen
   absolute expectations had rotted) - 520 checks, 0 failures now.

Verification this round: godot --headless TestDuel SINGLE / SELF (with
the user's Chimera deck as the second deck!) / TAG / PUZZLE all RESULT
PASS with ZERO core errors, ZERO retries and ZERO mirror desyncs, and
the field-card click stage green in every mode; response_popup_check,
console_reason_check, format_check (520/0) and the new
DebugPanelCheck all PASS; a screenshot review confirmed own set cards
render the card back.

Needs checking (owner verification list for round 27)

1. Start any duel and CLICK your monsters / set spells on the FIELD -
   the action panel opens (activate / attack / repos / view), flip
   summon works through it, and target-select prompts (SELECT_CARD)
   accept clicks on the highlighted cards.
2. SELF mode with a second deck: player B's cards keep their real
   identities (monsters render and play as monsters, extra deck cards
   stay in the extra pile, effects work) - no "Deck of player 1"
   desync spam in the F12 console (0 desyncs all duel).
3. Options / yes-no prompts show the actual question text ("Direct
   attack?", "Equip 1 monster your opponent controls ...") - the
   strings.conf + cdb str tables ship with the project now; your
   newest-set cards exist in the bundled cdb (cards missing from it
   are called out on the status line once per duel).
4. Your OWN set cards lie face-down (card back) but hover / focus
   previews them; the opponent's sets stay covered and are NOT
   previewable.
5. F12 opens the debug console WITHOUT clicking anything first (so do
   Tab / arrows / Enter / the phase keys); "Save log" writes the JSONL
   and "Open folder" opens user://debug in your file manager.

Round 26 delivered - THE SCRIPTLIB + DEBUG ROUND. Every reported
dueling-system symptom was root-caused with a REAL runtime harness
(Godot 4.6 stable binary + the actual EDOPro script pack from
ProjectIgnis/CardScripts installed into user://script):

1. CARD EFFECTS "SWITCHED" / PARTIAL: the bundled `res://script`
   subset SHADOWED the pack's scriptlib - the extension preloaded
   non-card .lua files deduped BY NAME, so the pack's constant.lua /
   utility.lua (which define `Cost`, `aux.FunctionWithNamedArgs`,
   modern EFFECT_FLAG_* ...) never loaded, and every pack proc_*.lua +
   cards_specific_functions.lua half-crashed at load. Cards ended up
   with NO or PARTIALLY REGISTERED effects - the engine-side
   explanation for "effects behave wrong / switched". The preload is
   now per (root, file) in ROOT order with constant.lua+utility.lua
   first within each root (R16).
2. `GetID` nil ("no script for card cXXX - it plays without its
   effects"): the PUZZLE path called `recreate()` BEFORE
   `set_script_roots()`, so the scriptlib preload ran with empty
   roots - `utility.lua` (which defines GetID) never loaded and every
   card script died at line 3. Fixed on both layers: the driver feeds
   db+roots BEFORE recreate, and `OcgDuel.set_script_roots` re-preloads
   the scriptlib into a live duel (order can never matter again).
3. THE ENGINE ITSELF was rebuilt from the current ygopro-core master
   (`rust-extension/build-ocgcore.sh` + `build.sh`): the previously
   shipped libgd_ocg.so predated the modern scriptlib functions the
   current script pack calls. bin/libgd_ocg.so now matches the pack.
4. THE DUEL DEBUG SYSTEM (S21): DuelDriver.debug (DuelDebugRecorder)
   records every event / prompt / response / log line into a bounded
   ring; after EVERY batch it VERIFIES the client mirror against the
   engine's own zone queries and records desyncs with both code lists
   (the "cards switched between the players" detector). The F12 debug
   console (duel_debug_panel.gd) shows the live buffer with filters +
   stats; "Save log" dumps user://debug/duel_debug_*.jsonl; duels that
   end with errors/desyncs/retries AUTO-dump their log.
5. CAUSE MESSAGES (S22): every grave/banished card tracks the CAUSE
   card (battle attacker / chain trigger / the summon that consumed
   tributes-materials, backfilled from MSG_SUMMONING family events);
   the pile viewer overlays each entry's thumbnail with the cause
   card's smaller thumbnail + the reason icon, the reason line + status
   line read "Destroyed by battle - Blue-Eyes White Dragon" /
   "Tributed for the Summon of ..." (reason_text_full +
   reason_icon_path in DuelConstants).
6. OWN SET CARDS VISIBLE (S23): a set card renders its ART up for its
   OWNER (defense cards stay sideways; only the opponent's sets show
   the cover), the lazy art loader prefetches the viewer's own sets.
7. MIRROR GAPS the new verification caught and this round fixed:
   the EXTRA DECK was fed to the engine but never seeded into the
   client mirror (the pile read 0 all duel), and the puzzle placement
   now follows the core's add_card redirect (non-extra-deck monsters
   placed into the extra pile go to the deck, exactly like the engine).
8. ocgapi-rust re-verified green on the current toolchain (17 tests
   scriptless, 28 with the scripts feature); it stays the experimental
   pure-Rust port (PORTING_STATUS.md tracks the remaining ~150
   scriptlib functions + operations + chain solving) - the game's duel
   path keeps the battle-tested C++ core through gd_ocg.
9. All 20 GDScript analyzer warnings from the owner's debugger log
   fixed (shadowed vars, unused vars/params, integer division, the
   narrowing conversion, the incompatible ternary, the confusable
   local, the colinear look_at guard) with zero behavior change.

Verification this round: godot --headless TestDuel with the FULL script
pack: SINGLE / SELF / TAG / PUZZLE all RESULT PASS with ZERO core
errors and ZERO mirror desyncs (the recorder verifies every batch);
the puzzle runs with all card scripts loading (no GetID / no script
lines at all).

Needs checking (owner verification list for Round 26)

1. Drop the same EDOPro script pack into user://script and start any
   duel: card effects all work (summons, activations, tributes,
   materials); the console shows no "[ocgcore] ... nil value" lines.
2. Set a card face-down (monster def-set / spell set): YOUR set cards
   show their art on the field (sideways for defense) - only the
   opponent's sets show the back; hovering your own set previews it.
3. Open a graveyard / banished pile after some interaction: entries
   carry the cause overlay (small cause-card thumbnail + reason icon
   at the bottom) and read "Destroyed by battle - X" /
   "Tributed for the Summon of Y" / "Used as Fusion Material for Z".
4. Press F12 (or the top-right Debug button): the console lists live
   events / prompts / responses with filters + stats; "Save log"
   writes user://debug/duel_debug_*.jsonl; end-of-duel errors auto-
   dump the log.
5. The extra-deck pile counts / contents now match the engine (pile
   viewer shows the real cards; the debug console shows 0 desyncs).

Round 25 delivered - THE FREEZE ROUND. Every report from the owner's
checklist was root-caused with a REAL Godot runtime harness this round
(a downloaded Godot 4.6 binary runs the actual Duel scene headlessly
and under Xvfb for screenshots - static checks are no longer the only
verification):

1. THE ENGINE FREEZE (summon / set / activate zone pick, "not even
   able to cancel") - root cause found and fixed. DuelState.
   decode_location ASSIGNED the block size to the cursor
   (`pos = _advance_block(...)` instead of `pos += ...`): the walk
   jumped to a garbage offset inside the query buffer and looped
   FOREVER between two offsets, allocating a Dictionary per pass
   (~50 MB/s). The main thread never returned - the app froze and
   swelled until dead. It triggered whenever a zone query returned a
   card block followed by more slots - i.e. right after a summon /
   set / activate, EXACTLY the owner's repro. The parser is now
   forward-only and hardened: wire-read element counts are clamped to
   the remaining bytes, unknown tuples can never move the cursor
   backwards, and DuelDriver.pump counts EVERY loop pass (the
   dummy-answer path used to be unbounded too).
2. TURN-1 HAND CARDS DEAD (every drawn card but the first): the
   opening hand REUSES the views created for the deck pile - and deck
   burial had set clickable=false on all but the top card. The views
   kept that flag when they moved to the hand. Interactivity is now
   derived from the card's LOCATION (hand = face-visible side, field =
   always, piles = top only).
3. HOVER FLICKER (preview never stayed up): three stacked causes -
   the hover lift moved the whole node (collider included), same-value
   transform writes still fired re-syncs, and Godot's per-frame repick
   grazes the leaned hand colliders' top edge. Now: the lift moves a
   visual-only child, transform writes happen only on real changes,
   and a bogus mouse_exited for a card the verification ray still hits
   is ignored.
4. ZONE CLICKS SWALLOWED: the standing hand formed a collider wall
   between the camera and the near rows - during a ZONE selection the
   hand stops picking entirely, so every highlighted tile is reachable.
5. THE FIELD REWORK (the owner's mat spec): the far field is the near
   field ROTATED 180 DEGREES (a clone - each player's deck on their
   OWN right like a real table; it was a mirror before), the main
   monster / spell-trap zones are SQUARES with the card's LENGTH as
   their side (0.91) and every other zone is exactly the card mesh
   footprint (0.63 x 0.91), small gaps separate every zone (grave and
   banished no longer intersect), the shared extra monster zones sit
   inside a widened center strip under the floating phase console,
   the phase pills read LEFT-TO-RIGHT SP DP M1 BP M2 EP from the
   viewer (the console's local +X is screen-left after look_at), and
   the camera fit guards cover the hands' full extents.
6. POPUPS: a ScrollContainer reports a min width of 0, so both
   thumbnail popups collapsed to their header and hid the cards behind
   a scrollbar - now the width comes from the ROW's combined minimum
   size (expand with the content, scroll only at the pane boundary,
   badges trim instead of clipping).
7. THE FAR HAND STANDS: both hands share ONE recline angle (taken
   from the perspective row) - the opponent's hand used to derive its
   pitch from its own much steeper camera angle and lay almost flat.
   The hand scale uses the camera-space DEPTH (the euclidean distance
   over-scaled the row off-screen on a pitched camera).
8. PUZZLE MODE FIXED (it was dead on arrival): the decoder freeze
   killed it at boot, and the placement tuples passed the controller
   as the sequence and the sequence as the position (two monsters on
   one slot). It boots and plays 140+ turns flat-memory now.
9. Grave / banish messages: EVERY card sent to a public pile announces
   the full reason on the status line (hand limit, fusion material,
   tribute, cost, battle, rules...) - the reason matrix was already
   complete; now it is VISIBLE per event, not only in the pile viewer.
10. Self-duel response windows: the popup title names the RESPONDING
    side ("B may respond") - trigger effects of the non-turn side are
    legal in these windows even when they are not quick effects.
11. ocgapi-rust - the INTERPRETER MILESTONE landed: src/interpreter.rs
    (mlua vendored Lua 5.4, faithful interpreter.cpp/h + lua_obj.h
    port: card-script loading with the c<code> table + alias window,
    userdata model, function-handle registry, call/coroutine paths) +
    src/scriptlib.rs (91 Lua functions: Duel / Card / Effect / Group /
    Debug with the exact scriptlib.h unpacking errors). 28 tests with
    --features scripts, 17 without; the scriptless pipeline stays
    green; PORTING_STATUS.md tracks the remaining ~150 scriptlib
    functions + operations + chain solving.

Verification this round: godot --headless TestDuel (single GOAT + self
mode): RESULT PASS, 0 retries, 0 core errors, mouse hover + context
menu + zone pick + summon flow all true; DUEL_TEST_MODE=puzzle plays
140+ turns at flat ~400 MB (was +50 MB/s to OOM); real screenshots
under Xvfb verified the mat, the popups and the zone highlights.

Round 23 delivered (all rounds: implement -> owner tests locally in the
Godot 4.6 editor -> feedback -> fix): the FORMAT-DRIVEN 3D zone grid,
the always-on-top pile counters, the 3D billboard phase console, the
centered response popup with location badges, the complete ocgapi
reason texts, and the fixed-projected-size hand:

1. FORMAT-DRIVEN ZONE GRID (duel_view_3d.gd + DuelConstants.
   layout_for_flags + the setup dialog): every offered format builds
   its own mat - monster + spell/trap rows of SQUARE zones (5 columns,
   3 in Speed Duel); LEFT corner column = field zone (monster row
   depth) + pendulum-left tile (spell row depth, Pendulum era only) +
   EXTRA pile at the BACK corner (behind the spell row); RIGHT column
   = BANISHED (toward the center, in front of the graveyard) + GRAVE
   (monster row depth, in front of the deck) + pendulum-right tile
   (spell row depth) + DECK at the BACK corner (behind the last
   spell/trap zone); LINK formats (MR4/MR5) place the two shared
   EXTRA MONSTER zones in the center strip IN FRONT OF the fourth
   monster column of each side and mark the OUTER spell/trap zones as
   the pendulum zones (P badges, no dedicated tiles); the pendulum-era
   formats keep DEDICATED pendulum tiles. The setup dialog now offers
   every format: GOAT / MR1 / MR3 (2014, Pendulum era) / MR4 (Link) /
   MR5 / SPEED.
2. PILE STACK COUNTERS: every deck / extra / grave / banished tile
   carries a centered label with the live card count - billboarded
   (BILLBOARD_ENABLED), drawn WITHOUT the depth test and above every
   mesh (render priority), so the count reads THROUGH the pile from
   whichever angle, like a holographic counter.
3. 3D BILLBOARD PHASE CONSOLE (duel_view_3d.gd): the 2D phase bar is
   GONE - six REAL 3D pill buttons (SP / DP / M1 / BP / M2 / EP) float
   between the fields, face the camera from either side (self mode
   swings the view every turn) and are picked through real 3D physics
   (hover highlights the pill, clicks drive the engine exactly when
   the idle / battle prompts allow; B / M / E keys kept). The console
   height keeps every mat-level click path clear (monster-row rays
   pass over it, extra-monster-zone rays pass under it).
4. RESPONSE POPUP (duel_response_popup.gd): "a card can be activated
   in response" is a CENTERED popup - one THUMBNAIL per activatable
   card with an overlay BADGE at the bottom of each thumbnail telling
   WHERE the card is (whose hand / monster zone / spell zone /
   graveyard ...), plus the Pass button (forced activations show the
   note instead). It expands horizontally with its content and, once
   it touches the pane boundary (padding), the horizontal scroll
   carries the rest - the pile viewer got the same sizing rule (no
   more fixed 820px cap).
5. COMPLETE ocgapi REASON TEXTS (DuelConstants.reason_text): the
   missing bits were added (REASON_RULE / REASON_MATERIAL /
   REASON_CONTROL) and the whole matrix is covered in priority order -
   the hand-limit discard reads "Discarded (hand limit)" (RULE|
   DISCARD), each material kind reads its own message, rule-sent
   cards read "by the game rules", and so on (30+ combinations
   verified by console_reason_check).
6. FIXED-PROJECTED-SIZE HAND: the hand row keeps its MAX separation
   (0.11 card-edge gap) until the pane runs out of space, then
   compresses in REAL TIME while the splitter slides - and the row
   (cards + gaps) is measured at a reference camera distance and
   scaled with the LIVE distance, so the hand stays EXACTLY the same
   size on screen while the field shrinks / grows with the pane.
7. HAND-BOX PREVIEW RULE: a HAND card's contextual action box opens
   WITHOUT the framed card preview (the hand is right there) - just
   the action icons.
8. Hand interaction + zone picking stay fixed (round 22's shared
   rotation + verified dummy answers) - the headless TestDuel clicks
   a hand card, opens the panel, summons and picks the zone through
   the real mouse pipeline with ZERO retries, and the opponent hand
   keeps the projection rotation with the cover toward the camera.
9. New headless suites: format_check (550 checks - every format's
   zone grid, counters, console), response_popup_check (popup live +
   synthetic badges / boundary scroll), console_reason_check (the 3D
   pill click through the mouse pipeline + the reason matrix); the
   TestDuel seed is fixed so the mouse-pick stages are deterministic.

## Needs checking (owner verification list for Round 23)

1. Formats: start duels in each offered format - GOAT / MR1 look like
   the classic pre-Pendulum mat; MR3 (Pendulum era) adds the two
   DEDICATED pendulum tiles at the ends of the spell row (between the
   field zone + extra deck, and the graveyard + deck); MR4 / MR5 (Link)
   show the two shared extra monster zones in front of the 4th monster
   column and P badges on the outer spell/trap zones (no dedicated
   pendulum tiles); SPEED has 3 columns.
2. Piles sit in the new corners: deck + extra BEHIND the spell row,
   graveyard in front of the deck, banished in front of the graveyard,
   field zone at the monster row depth. Every pile shows its live
   COUNT in the zone center - visible THROUGH the pile, from any
   angle (billboarded, no depth test).
3. Phase buttons: the pills FLOAT between the fields as real 3D
   objects and keep facing your view (they flip with the camera in
   self mode); hover highlights, click enters Battle / Main 2 / ends
   the turn exactly when the engine allows; B / M / E keys still work.
4. Hand: drag the splitter - the field shrinks / grows but your hand
   cards keep their exact size on screen; the separation stays at max
   until the pane runs out of space, then compresses live.
5. Hand cards: click one - the contextual box is JUST the action
   icons (no card preview inside); every hand card still reacts
   (round-22 fix) and summons still pick zones without any freeze.
6. When a card can be activated in response, the popup shows the
   activatable cards' THUMBNAILS with a location badge at the bottom
   of each (whose hand / zone it is on) + Pass; forced activations
   show the note instead of Pass.
7. Grave reasons: end a turn with 6+ cards in hand - the discarded
   card's grave entry reads "Discarded (hand limit)"; XYZ / Synchro /
   Fusion materials each read their own message.
8. Pile viewer / response popup with many cards: they grow with the
   content and only scroll once they touch the pane's boundary.

## Previous state (Round 20 and earlier)

Round 20 delivered (all rounds: implement -> owner tests locally in the
Godot 4.6 editor -> feedback -> fix): the duel scene was rebuilt around
the reference project (old Godot 3.5.x dueling field /
duel_fieldv2026.tscn) on top of round 19:

1. CARD POSES (duel_card_view.gd): face-down cards / deck / extra
   piles lie COVER-UP (the card back texture, never the dark body -
   the old face-down pose only rolled the card around its own normal,
   which left the cover pointing at the table); grave / banished
   piles lie art-up (public); hand cards keep the per-frame billboard
   projection, hidden hands show the COVER to the camera.
2. PRE-PENDULUM FIELD ONLY (rule R15): the setup offers GOAT / MR1 /
   MR3 only; the extra monster zones are GONE (tiles, zone picking,
   stack positions); pile tiles carry name + live COUNT badges.
3. DUEL FLOW (duel_scene.gd event timeline): parsed engine events
   play back IN ORDER with small holds - turn banners ("YOUR TURN",
   blue/red flashes), phase-name banners (zoom-in), staggered DRAW
   deals that SPAWN AT THE DECK TOP, MOVE arcs spawning at the
   source slot - and the prompt UI only presents once the playback
   drained (the "cards appear rigidly" fix).
4. PHASE BUTTON BAR between the two players' fields, ALWAYS visible
   (DP/SP/M1/BP/M2/EP, the reference project's phase button
   textures; B/M/E keys kept): the current phase lit, BP/M2/EP
   clickable exactly when the engine allows it.
5. CARD ACTIONS: clicking a card opens the reference hover_on-style
   ACTION PANEL at the card - icon buttons (normal summon, special
   summon, activate, set, def-set, attack, view) + the framed card
   image (popup_appear animation). The 3D phase strip is removed
   (replaced by the 2D bar).
6. PILES: pile menus offer View (+ "Shuffle Deck" for your own deck
   in your Main Phase - engine command 8, the "shuffling not
   working" fix, with a pile wiggle on MSG_SHUFFLE_DECK) and open the
   HORIZONTAL pile viewer popup; grave / banished entries show WHY
   the card got there (MSG_MOVE reasons decoded - destroyed by
   battle / effect, sent, tributed, used as material ...).
7. PRIVACY: hidden cards never preview; only the TOP card of every
   pile is hoverable / clickable; deck tops never preview even for
   their owner.
8. The prompt bar moved to the TOP of the view (no conflict with the
   hand row at the bottom).
9. New reference textures: assets/themes/default/textures/duel_vfx/
   (action icons, phase buttons, card frame - see its _.md).

## Needs checking (owner verification list for Round 20)

1. Backs: your deck / extra piles show the CARD BACK (cover) from
   above, not dark slabs; set monsters show the cover; grave /
   banished show the faces; the opponent's hand shows covers to you.
2. Opening flow: turn banner -> phase banners -> the initial hands
   DEAL card after card from the decks -> the first turn's draw ->
   only then "Your main phase". Nothing appears rigidly.
3. Phase bar: always visible between the fields; BP clickable from
   your second turn's Main 1; EP ends the turn; M2 in battle; the lit
   button follows the current phase; B / M / E keys work.
4. Card actions: click a hand monster in your Main Phase - the action
   panel opens AT the card with icon buttons; Summon -> highlighted
   zone -> it lands with the reveal.
5. Piles: click your deck - "Shuffle Deck" (Main Phase only) wiggles
   the pile; "View ..." opens the horizontal popup (decks show
   covers); grave / banished entries show reasons; hover previews.
6. Privacy: hovering the opponent's hand / set cards / buried pile
   cards previews NOTHING; only the top card of a pile lifts.
7. View: the whole field incl. your hand stays visible at every
   splitter position; pile counts update live.
8. Formats: the setup only offers GOAT / MR1 / MR3 (GOAT default);
   the field has no extra monster zones.
9. Automated test: godot --headless --path . res://tests/TestDuel.tscn
   (updated for the action panel + paced flow) still PASSes.

## Previous state (Round 19 and earlier)

Round 19 delivered (all rounds: implement -> owner tests locally in the
Godot 4.6 editor -> feedback -> fix): the duel FIELD is rebuilt as one
OUTLINED SQUARE PLANE per zone (generated outline textures, tinted per
zone type, named pile captions - the round-18 painted field.obj
experiment and its assets/duel_field/ folder are REMOVED), card faces
use built-in QuadMesh primitives with CULL_DISABLED unshaded materials
(the "blacked cards" fix - art can never be lost to winding/culling,
the thumbnail loader is wired directly into the 3D view, the images
folder auto-probes res://pics + the executable's pics/), the PHASE
BUTTONS are a fixed always-on strip in the center band BETWEEN the two
player fields (allowed = bright + clickable, not-allowed = dimmed +
inert, mirrored for the far perspective, B/M/E keyboard shortcuts) and
the CONTEXTUAL MENU derives its actions from the LIVE pending prompt
with the full idle command set (Special Summon was missing before) in
a styled panel that flips sides and clamps inside the pane. Missing
card art is reported once in the duel status line. Rounds 16-18
(script sub-folders, physics picking, freeze fixes) are unchanged -
see docs/round18.md and docs/round19.md.

Round 15 delivered: the duel's WIRE PROTOCOL now
matches the real ocgapi master byte-for-byte (the round-12 parser
drifted on six messages - the idle/battle command lists over-read a
`pos u32` per card, which crashed `_parse_idle_cmd` at the first prompt
and made every to-BATTLE/to-END flag parse as 0, i.e. the "broken"
billboard phase buttons), card-list RESPONSES switched to the core's
real ProgressiveBuffer layout (the old u8-index list was invalid and
made the core reply MSG_RETRY), the extra monster zones became the
shared mirrored row the core actually models, SELF duels let the user
pick the opponent side's deck, and scriptless-card core errors are
reported as one-time warnings instead of red error spam. See "Round 15"
below.

Round 14 delivered: the reported duel-view crash is
fixed and the duel setup gains DUEL MODES - single (1 vs 1), tag (2
v2 teams, Tag Force style) and self (play both sides, the view flips
every turn). See "Round 14" below.

Round 13 delivered: the round-12 build could not run on the owner's
system - bin/libgd_ocg.so demanded GLIBC_2.38 (patched down to <=
2.34, patch script shipped as rust-extension/patch-glibc.py) and the
duel scripts had ~100 analyzer/parse errors (const-value constants
module alias, multi-line lambda traps, Variant-inference strictness,
a dead _play_builtin call, missing helper). All fixed; the project
opened clean again. Checkpoint was not updated in that round - this
entry records it.

Round 12 delivered. Round 12 is the big duel round:
Home menu scene, EDOPro-style duel server setup dialog, the ocgapi
duel engine compiled into the project (ygopro-core v11 wrapped by the
gd_ocg Rust GDExtension, bin/libgd_ocg.so) and the full 3D duel scene
(splitter + card preview + field/hands/HUD, contextual menus,
prompts, reveal overlay, VFX, video cutscene mechanism, practice
dummy opponent). Linux x86_64 binary ships; other platforms rebuild
via rust-extension/build.sh.

Round 11 delivered (all rounds: implement -> owner tests locally in the
Godot 4.6 editor -> feedback -> fix). Round 10's unified-merge rework
had a GDScript operator-precedence bug: the `%` string-format operator
binds tighter than `+`, so the concatenated merge INSERT formatted
only its second fragment - a raw `%s` reached SQLite ("near `%`":
syntax error") and EVERY source was skipped, leaving an empty card
pool that the manifest then recorded as a fresh cache. Round 11 fixes
the merge SQL, bumps MERGE_VERSION to 2 (all poisoned round-10 caches
rebuild once automatically) and hardens the manifest (only actually
merged sources are listed, so skipped files retry next start).

## Established (feature timeline)

## Round 22 (resources + classic mat)

Round 22 delivered (all rounds: implement -> owner tests locally in the
Godot 4.6 editor -> feedback -> fix): the RESOURCE MANAGEMENT and
CLASSIC-MAT round, merged on top of the round-21 base and verified
against the compiled core (build-ocg/hang harnesses): downscaled lazy
thumbnails (176x256 for every 3D mesh; full size stays with the deck
editor grid, the card preview and the center reveal), art requested
only when a card can be seen or is about to be revealed (viewed hand +
both extra decks + each deck's top 3 prefetched - the CLIENT's shuffle
mirror knows the true order), the engine fed ONLY the ydk decks' cards
(+ aliases + tokens), the CLIENT shuffles each ydk before feeding and
mirrors the same order (the core NEVER shuffles a fed deck - verified at
C level; feeding [S1, S0, S2...] with seq 0..N makes the engine list ==
the mirror), the mat rebuilt in the classic arrangement (square zones,
left column field/pendulum/extra, right column banished/grave/
pendulum/deck, the gap between the fields only as deep as the phase
bar), hand cards share ONE rotation from the row's center (uniform
line - the old per-card billboard splayed the cards and their pick
boxes), self-duel mode hides the far hand until the view swings there
(every turn change + temporarily while the other side answers), the
practice dummy answers EVERY select VALIDLY (the old -1 default made a
non-cancelable zone pick RETRY-storm - that was the reported freeze),
outside click closes every popup, Esc cancels selections when the
engine allows, the pile viewer uses downscaled art, and the manual
"Shuffle Deck" menu entry is REMOVED (nobody shuffles manually). See
"Round 22 (resources + classic mat)" below.

Round 21 delivered (all rounds: implement -> owner tests locally in the
Godot 4.6 editor -> feedback -> fix): the owner's editor (warnings
treated as errors) blocked round 20's duel scene on 11 GDScript
analyzer errors - ALL FIXED, plus the field re-skinned to the owner's
reference screenshot (see docs/round21.md):

1. ANALYZER CLEAN (duel_view_3d.gd): the 6 bare `_views.get(card)`
   inferences got explicit `DuelCardView` types, the pile-badge
   dictionary `.get()` an explicit `String` (renamed `name` ->
   `pile_name`, it shadowed Node.name), and the camera-fit guard loop
   a typed `Array[Vector3]` + explicit Vector3/float locals
   (`local` / `depth` / `ndc_x` / `ndc_y`). Whole-project audit for
   the same warning class: no other script carries a real
   INFERENCE_ON_VARIANT (remaining suspects are typed constructors /
   `as` casts / inferred returns).
2. SCREENSHOT FIELD LAYOUT: zone outlines are PER SIDE now (your
   zones SALMON, the opponent's RED - every zone of a side shares the
   side's color, piles included), the mat palette went flat gray
   (medium-gray backdrop, lighter mat, lightest center band), and the
   phase bar matches the reference pill row (SP / DP / M1 / BP / M2 /
   EP, blue pills, the LABEL INSIDE the pill, bar exactly centered
   between the fields; flow pills stay solid, action pills light up
   when the engine allows the switch).
3. Round 20's behavior set is unchanged (cover-up face-down piles,
   paced event timeline, action panel, pile viewer + reasons,
   privacy, pre-Pendulum only, reference camera).


- **Round 1-2**: .ydk load/edit/save, card search (full filter set),
  card database layer, card preview with badges, type counters, deck
  zones + rules.
- **Round 3**: light/dark theme system (registry + cfg + texture
  fallback), audio system, keyboard navigation, deck toolbar.
- **Round 4**: settings dialog (theme / wallpaper / audio / sizes /
  splitters), wallpaper system (5 types, real scene preferred), ban list
  manager + menus, card image folder picker.
- **Round 5**: custom split containers (Godot 3.x behavior port),
  wallpaper as real Panel UI nodes, ScrollContainer scrolling.
- **Round 6**: card preview animations (flip reveal starting face-down on
  the cover, restart from frame 1), initial transparency fixes
  (CardPreview / EditorWorkspace alpha 0 in the scenes).
- **Round 7**: search box popup mode (synced copy, widen button, popup
  window with in-header close button + header drag), deck container
  left-alignment fix, flip reveal polished (cover at animation START).
- **Round 8** (owner confirmed "very good"): ban filter freeze fix
  (in-memory post-filter, R1), CardPreview alpha always 0 (R2), preview
  badges alpha always 1 (R3), trim-able popup button label, pane-aware
  preview card growth (R8), `docs/` folder, `AGENTS.md` + `AGENT/`
  workspace.
- **Round 9**:
  1. Music loop fix: every loaded music stream is forced to loop
     (`AudioManager._force_music_loop`, R14) - a freshly added track
     used to play once and fall silent until the settings dialog was
     reopened (rescan), because the static audio loaders default to
     loop OFF.
  2. Multi-cdb loading (R13): the cdb folders (`res://cdb`,
     `user://cdb`) are scanned and EVERY *.cdb file is loaded,
     whatever its name - cards.cdb preferred as main, everything else
     ATTACHed and merged through structure-checked UNION ALL views
     (column-name based, so column order differences cannot corrupt
     data; corrupt / mismatched files are skipped with a warning).
     Replaced the hardcoded cards.cdb + cards-rush.cdb pair; the dead
     `switch_to_main/rush_database` functions were removed.

- **Round 10**: multi-cdb loading reworked after the owner
  hit SQLite's 10-attached-databases limit ("too many attached
  databases - max 10"). All cdb sources now merge into ONE unified
  database, `user://cdb_cache/merged.cdb`: each source is attached
  ALONE (attach, copy by column name, detach) so the limit can never
  be hit - any number of files loads. Merge order cards.cdb first
  (wins duplicate ids); structure check anchored to the standard
  ygopro column set (extras ignored, str columns optional); the merge
  is CACHED via a manifest (path/size/mtime + version) and only
  rebuilds when a file changes; corrupt caches self-heal. R13
  reworked, S1 updated.

- **Round 11**: the multi-cdb merge actually works. Fixed
  round 10's format-operator bug in `_merge_one_source` (`%` binds
  tighter than `+` - the concatenated INSERT is now parenthesized
  before formatting, with a comment documenting the trap). MERGE_VERSION
  1 -> 2 flushes every empty round-10 cache automatically on first
  start. The manifest now lists only sources that ACTUALLY merged
  (skipped files are retried next start; one-off merges never write
  it), ATTACH paths escape single quotes, and the fast path prints
  "cdb: merged cache up to date". R13/S1 updated.

- **Round 12**: the duel platform.
  1. Home menu scene (scenes/Home.tscn is the new main scene) with
     Deck Editor / Duel Server / Quit; the wallpaper layer is handed
     over to the tree root on every scene switch (S15).
  2. Duel Server setup dialog (EDOPro inspired): player + deck,
     host/join tabs, duel rules incl. format presets; everything
     persisted through duel_* AppSettings keys (S16).
  3. Duel ENGINE: ygopro-core (OCG API v11) + its Lua (compiled as
     C++) statically linked into bin/libgd_ocg.so via the
     godot-rust gdext crate rust-extension/gd_ocg; exception-guarded
     C++ shim; card db fed from the merged cdb cache; script/ lua
     scriptlib preloaded + on-demand card scripts (S17).
  4. Duel GDScript layer: DuelConstants/DuelMessages (length-prefixed
     v11 protocol + response builders), DuelState board mirror,
     DuelDriver engine loop + practice dummy (S18).
  5. Duel SCENE: same card preview + custom splitter; 3D view with
     format-aware field layout, dynamic hand separation (realtime),
     camera fit, HUD (avatars, LP bars, turn/phase), billboard phase
     buttons, hover->preview, TAG FORCE contextual card menus at the
     card position, keyboard focus (Tab/arrows/Enter), ordered
     per-card tween animations, center reveal overlay, reusable VFX
     (built-in planes + custom scene registry), summon/attack video
     mechanism with registry (no videos shipped) (S19).

- **Round 13** (delivered, checkpoint recorded late): the duel build
  actually runs on the owner's Linux/WSL - GLIBC symbol-version patch
  on bin/libgd_ocg.so (re-usable rust-extension/patch-glibc.py) and
  every GDScript analyzer/parse error from the round-12 scripts fixed
  (preload() module alias, lambda-before-arguments trap, explicit
  types on Variant inference, play_builtin typo, missing helper).

- **Round 14**: crash fix + duel modes.
  1. Crash fix: DuelView3D._stack_position accessed `tile["tile"]`
     after a failed `_zone_tiles.get(key, {})` - every deck/extra/
     grave/removed card past the first had no tile entry, so the duel
     spammed "Invalid access to property or key 'tile'" and deep
     pile cards collapsed to the field center. Empty-dict guard now,
     and deep stack cards fall back to their pile's seq-0 tile (they
     stack on the same spot, only higher) (S19).
  2. DUEL MODES in the setup dialog + driver + scene (S20): single /
     tag / self, persisted as `duel_mode` (+ `duel_partner_deck_name`
     for the tag partner deck).
     - TAG: the core's real tag-duel semantics - both teams field two
       duelists (OCG_NewCardInfo duelist 1 = partner deck), teams
       share field/LP, and MSG_TAG_SWAP (now parsed + mirrored in
       DuelState) swaps deck/hand/extra every time a team's turn
       comes; the local user controls BOTH duelists of team 0, team 1
       stays auto-played (DUEL_SIMPLE_AI only auto-answers player 1).
     - SELF: no DUEL_SIMPLE_AI flag (both sides must prompt),
       every prompt routed to the UI, both hands face-up
       (state.reveal_all), and the 3D view SWINGS to the turn
       player's side every NEW_TURN (animated orbit, perspective
       mirroring in camera fit; zone-selection flag bits are decoded
       relative to the ASKED player, matching the core's mask
       perspective).
     - HUD/status/verdict are mode-aware (team names + active
       duelist markers, self-mode side labels, tag/self verdicts).

- **Round 15** (current): wire-protocol truth pass + self-mode second
  deck + EM zones. Verified every message format against the actual
  ygopro-core master source (playerop.cpp / processor.cpp / field.cpp
  / operations.cpp / card.cpp / duel.cpp) and fixed all drift:
  1. PARSER (DuelMessages.gd): idle/battle command lists and battle
     chains use the SHORT entry (code u32, con u8, loc u8, seq u32 -
     NO position) - the round-12 parser read a `pos u32` per entry,
     overran the packet, errored `decode_u8/decode_u32 out of range`
     at the first IDLECMD and left to_bp/to_ep/can_shuffle at 0 (the
     "broken" billboard phase buttons). Same class of fix for
     SELECT_TRIBUTE (short entry + release u8), CONFIRM_CARDS (one
     player u8 + short entries; the phantom to_player is gone),
     SELECT_UNSELECT_CARD (card_ref, not card_ref+pos), CHAINING
     trigger (short form, no pos), DECK_TOP (added the trailing pos
     u32) and FIELD_DISABLED (ONE combined u32, not two). The Reader
     is now bounds-safe: a truncated packet logs ONE warning instead
     of C++ error spam and the event still flows (S18).
  2. RESPONSES (DuelMessages.gd + duel_scene.gd): card-list answers
     use the core's ProgressiveBuffer layout [i32 type 0][u32 count]
     [u32 indices] (resp_card_indices/resp_sum; the old u8-count list
     was an invalid response -> MSG_RETRY loops). select_unselect
     answers [i32 1][i32 index] (resp_unselect_card); cancel is i32
     -1 (the old "empty list = cancel" never worked); announce
     card/number answers are i32; select_sum auto-pick sends min
     indices (an empty answer always retried when min > 0).
  3. EM ZONES (duel_view_3d.gd): the shared extra-monster row is now
     modeled the way the core does - physical left = team 0's mzone
     seq 5 = team 1's seq 6 (is_location_useable conflicts 0-seq-5
     with 1-seq-6). ONE clickable tile + highlight serves both
     logical slots; zone picking resolves the click to the ASKED
     player's slot (or the far side's when only that one is
     selectable), and cards land mirrored (team 1's seq 5 renders at
     physical right). Fixes: picking an EM zone in self mode as
     player B answered with team 0's slot; team 1's EM monsters
     rendered on team 0's spot.
  4. SELF MODE SECOND DECK (server_settings_dialog.gd +
     DuelDriver.gd + duel_scene.gd): the setup dialog's second-deck
     row now also shows for self duels (caption "Opponent deck"),
     persisted per mode (`duel_opponent_deck_name` vs
     `duel_partner_deck_name`), config keys opponent_deck_name/path;
     the driver feeds it to player 1 (fallback: the same deck); the
     self-mode HUD plates show the two deck names.
  5. SCRIPTLESS CARDS (DuelDriver._drain_logs): the core's
     "CallCardFunction"(cXXX.initial_effect): attempt to call an
     error function" lines (card script not found - expected without
     a script pack) are downgraded to ONE warning per card code plus
     one hint about dropping a script pack into res://script /
     user://script; real engine errors stay push_error.

## Round 22 (resources + classic mat)

1. LAZY DOWNSCALED THUMBNAILS (ThumbnailLoader.gd + duel_view_3d.gd +
   duel_scene.gd + duel_pile_viewer.gd): a second texture pipeline -
   `get_texture_small` + `small_thumbnail_loaded` (LRU 150, 176x256,
   created from the SAME decode as the full texture) - feeds the 3D
   board meshes and the pile viewer; the full `get_texture` (LRU 250)
   stays with the deck editor grid, the card preview and the center
   reveal (which also swaps the art in asynchronously). A card's art
   is requested ONLY when its face can be seen (the viewed side's
   hand, face-up board cards) or it is about to be revealed; deck
   piles stay cover-only. Prefetch per board sync: the viewed hand,
   both extra decks and each deck's TOP 3. Start-of-duel cost drops
   from ~110 full 484x700 decodes (~150MB) to ~50 small ones (~9MB).
2. YDK-ONLY ENGINE FEED (CardDatabase.get_ocg_feed_arrays_for +
   DuelDriver._feed_card_database(parsed)): the duel feeds the core
   only the ydk decks' codes + their alias targets + every TOKEN
   card - never the whole 13k-row cdb.
3. CLIENT SHUFFLE + MIRROR (DuelDriver._shuffled/_feed_deck +
   DuelState.rebuild_deck_from_codes + driver.sync_deck_order):
   verified at the C level (mirror_feed_check): the core does NOT
   shuffle a fed deck; feeding [S1, S0, S2, ...] with seq 0..N makes
   the engine's deck list EQUAL the client's shuffled order S (back =
   top = next draw). The driver shuffles each ydk (Fisher-Yates,
   unless the "No shuffle" test-hands flag), feeds with the first two
   swapped and mirrors S. MSG_SHUFFLE_DECK / MSG_REVERSE_DECK
   mid-duel re-read the true order via a query and rebuild the
   mirror (card objects preserved by code). The manual "Shuffle
   Deck" pile-menu entry + the dummy's can_shuffle answer are
   REMOVED - nobody shuffles decks or hands manually.
4. VALID DUMMY ANSWERS (DuelDriver._respond_dummy): the dummy now
   answers EVERY select type with a verified response (zone picks
   from the enabled-flag bits, first-min card lists, greedy counters,
   position/option firsts, unselect-card...). The old default i32(-1)
   on a non-cancelable SELECT_PLACE made the core reply MSG_RETRY in
   a loop - that was the reported "select a zone -> engine freezes,
   CPU/RAM spikes" (proven with the PLACE_CANCEL harness run: -1
   storms). The existing 8-retry streak breaker stays as the net.
5. CLASSIC MAT (duel_view_3d.gd _build_field/_grid_x): square
   outlined zones (0.72, generated outline textures kept), monster
   row z=1.30, spell/trap row z=2.42, grid step 1.06, pile columns at
   x=3.42 - LEFT column: field (monster row depth), pendulum-left
   (between rows), extra (spell/trap row depth); RIGHT column:
   banished (gap side), grave (monster row), pendulum-right, deck
   (spell/trap row) - exactly the format reference images. The gap
   between the fields is only as deep as the phase bar needs. EM
   zones (MR4/MR5 presets only) would flank the phase strip at
   x=2.35; pre-Pendulum formats show none. Pile captions moved to the
   outer mat margin.
6. HAND REBUILD (duel_view_3d _process + duel_card_view
   billboard_toward): every card of a hand shares ONE rotation
   computed from the row's CENTER (yaw from the shared point, pitch
   clamped -0.85..-0.35) - the old per-card billboard yawed each
   card toward the camera individually, splaying the row AND
   overlapping the pick boxes sideways (why only some hand cards
   were clickable). Hands sit at z=3.62 / y=0.92 (inside the camera
   fit guards incl. hand height) - below the top-anchored prompt
   bar.
7. SELF-MODE VISIBILITY + TEMP ROLE (DuelDriver setup reveal_all=
   false + duel_view_3d _face_visible/_mark_pile + duel_scene): the
   far side's hand shows COVERS until the view swings there - every
   turn change (existing) and TEMPORARILY while the other side
   answers a prompt (quick effects): the view flips to the responder
   for the prompt's duration and swings back when answered
   (_clear_prompt_ui).
8. OUTSIDE-CLICK + ESC (duel_scene._input + _unhandled_key_input):
   any press not on an open popup (action panel, context menu, pile
   viewer) closes it BEFORE the 3D picking, so the same click still
   reaches the card under the cursor. Esc closes menus / viewers /
   videos and CANCELS a card selection when the select allows it;
   on zone picks it sends the cancel (the engine re-asks if it
   does not allow it).
9. Engine-side: nothing (the core binary is untouched); the
   verification harnesses live in build-ocg/hang/ (game_core,
   mirror_feed_check, place_cancel_check, feed_order_check,
   shuffle_check, deck_sync_check) - rerunnable against
   build-ocg/libocgcore.a.

## Needs checking (owner verification list for Round 15)

1. The reported parse errors are gone: start any duel - the Output
   panel must NOT show `decode_u8/decode_u32 ... p_offset` condition
   errors from DuelMessages (the idle-command lists over-read a
   position per card before), and the duel reaches its FIRST prompt.
2. Phase buttons: during your Main Phase the 3D TO BATTLE and END
   TURN buttons appear between the fields (TO BATTLE only when the
   core allows the switch - usually from your second turn, turn 1
   has no battle); in the Battle Phase TO MAIN 2 / END TURN appear.
   Clicking them advances the phase / ends the turn WITHOUT a
   "That was not a valid choice - try again" status.
3. Card actions still answer: click a hand monster -> Summon -> pick
   a zone (highlighted) -> it lands there; cancel-able pick prompts
   (Cancel button) end the select without the engine re-asking.
4. Extra monster zones (MR5 default): summon an Extra Deck monster
   (Link/Fusion etc.) - the highlighted shared row picks correctly;
   in a SELF duel, when the far side summons into an EM zone the
   monster lands on the shared row (not on your own spot).
5. SELF duel + two decks: pick Self in the setup - an "Opponent deck"
   row appears under the rules; pick a DIFFERENT deck and start: both
   plates show the two deck names, the far hand plays the other deck,
   and the choice persists (duel_opponent_deck_name). Tag mode still
   shows "Partner deck" (duel_partner_deck_name), single mode shows
   neither row.
6. Scriptless cards: without a script pack the Output panel shows at
   most ONE yellow warning per missing card ("no script for card
   cXXX - it plays without its effects") plus one script-pack hint -
   not a red error per copy; with a script pack installed no such
   warnings appear.
7. TAG duel regression: unchanged behavior from round 14 (partner
   deck row + tag swaps).

## Old verification list (Round 14, re-checked by 15)

1. The reported error is gone: start any duel - the Output panel must
   NOT show "Invalid access to property or key 'tile'" (it used to
   fire for every deck card past the first), and deep piles stack on
   their tile instead of collapsing to the field center.
2. Single duel: exactly the round-12 behavior (regression check).
3. TAG duel: pick Tag in the setup + (optionally) a partner deck;
   each team is two duelists, teams share LP; from your team's SECOND
   turn the engine announces the tag swap - the HUD says "Tag swap -
   Partner takes over", the hand/deck/extra re-render to the
   partner's, and YOUR prompts continue (you play both sides of your
   team). The opposing team stays auto-played and also swaps.
4. SELF duel: pick Self; every prompt is yours (both hands are
   face-up); at each turn change the camera swings around the field
   so the active player sits at the near side; the turn line / prompt
   bar / result banner all name the side you are playing.
5. Mode + partner deck persist between runs (duel_mode /
   duel_partner_deck_name settings keys); the mode note under the
   rules updates per mode; the partner deck row only shows for tag.

## Old verification list (Round 12, re-checked by 13)

1. Home menu: opens as the main scene; Deck Editor / Quit work; Duel
   Server opens the setup dialog; wallpapers + theme + audio still
   behave (the wallpaper follows into the editor and back).
2. Deck editor: the new Menu button (left of the header) returns to
   the Home menu; nothing else changed.
3. Duel setup: pick a deck + format; Start Duel. (Linux: the bundled
   bin/libgd_ocg.so loads; other platforms need one rust-extension/
   build.sh run - the scene shows a clear error panel if the engine
   is missing.)
4. The duel scene: hands lay out centered and compress live while
   dragging the splitter; LP bars + field tighten with the pane.
5. Practice flow: draw phase -> main phase -> click a hand card ->
   contextual menu "Summon" -> zone pick -> summon reveal + VFX ->
   TO BATTLE -> click the monster -> Attack -> target/direct attack ->
   battle damage -> END TURN; the dummy opponent passes its turns;
   deck-out or LP win shows the result banner.
6. Hover/keys: hovering any 3D card previews it (same flip as the
   editor); Tab / arrow keys move a focus highlight; Enter opens the
   card's contextual menu.
7. Piles: clicking deck / graveyard / banished / extra opens the
   viewer; entries preview on click.
8. Esc closes menus; Menu returns to Home.

## ROUND 51 - the hand/reveal/popup reliability pass

Owner feedback round (all [] / [/] items), fixed in the modular layout:

1. REVEAL (hand confirms) is a real 3D half-turn now:
   `DuelCardView.animate_flip_180` - a quaternion-slerped 180-degree
   rotation of the card AROUND ITS OWN CENTER at its hand slot. The
   faces point at the reveal's AUDIENCE (the other side of the
   revealing player): the opponent's reveal turns toward the viewer,
   the own side's reveal turns away (showing the card to the other
   player) - the flip animation is seen by BOTH players whichever
   side reveals. The unflip is the same half-turn in reverse; the
   faces swap back to their original visibility mid-rotation (past
   edge-on). A card mid-flight flips the moment its flight completes
   (defer_flight_done - the reveal never cuts a flight).
2. The reveal (and the hover preview) resolve cards by IDENTITY now:
   `event_apply` tags MSG_CONFIRM_CARDS with the exact Card objects at
   APPLY time (`e["_cards"]`), `reveal.gd` prefers the tag, and the
   preview's LIVE values resolve through `state_card_of(view)` - a
   later reorder in the same batch can never flip / preview the wrong
   card ("preview showed the info of other card in hand instead of the
   actual revealed one(s)").
3. The hand ADD (deck / extra / grave / banished / field -> hand) is
   a real two-phase sequence again: PHASE 1 flies the card to the
   player-relative right end; PHASE 2 (recenter_hand) fires the moment
   the phase-1 flight COMPLETES - through the new FLIGHT-COMPLETION
   PROMISE (`defer_flight_done`), never a floating timer. The promise
   survives retargets; an instant relayout resolves it at once.
4. MSG_SHUFFLE_HAND resorts through a PRIVACY-PRESERVING 3-phase
   animation: (A) every card gathers onto the row's center stack
   (indistinguishable), (B) a stacked beat while the reorder applies
   underneath, (C) the pile deals out by order - a viewer can no longer
   track where a face-down card went.
5. DRAWS are realtime displacement again: the row re-solves for the
   new count at once; the old cards glide in PARALLEL with the staggered
   deal (no pre-reserved empty slots, no black placeholder meshes).
   Exits already did this; arrivals now match.
6. Every flight now ENDS in its final state: a 4-second watchdog
   (`flight_stuck` / `finish_flight_now` in the view's process loop)
   snaps any wedged flight onto its recorded target - no more hands
   frozen mid-board until the next event or a preview-ui adjust fixes
   them.
7. No hand mesh renders before its texture: `_layout_hands` carries a
   BLOCKING face gate (`_ensure_face`) for face-up hand cards whose
   art is still missing (the async-preloaded far side at the first
   turn, the self-mode view swing).
8. Popups: the SELECT (field-card picking) family renders as ONE thin
   row - compact title + the thumbnail strip + count + Cancel +
   Confirm all in the single strip HBox, centered to the view (no
   header / note / footer rows). MSG_SELECT_OPTION renders its text
   options in a VBOX inside a vertical scroll, centered in the view
   (thumbnail options - the position prompt - keep the horizontal
   row).

## ROUND 52 - the round-5 feedback pass (crash + regressions + hand order)

Owner feedback round (every item of the round-5 list), fixed in the
modular layout. Root causes found: round 51 was a DOUBLE-APPLIED patch
(duplicated declarations/blocks) plus a promise-order bug, and its two
headline behaviors (the strip bar / the OPTION vbox) shipped broken.

1. THE RUNTIME CRASH IS FIXED: `PopupQuestions.show_buttons` called
   `view._use_scroll(...)` but the root `DuelPopup` never had that
   delegator - every MSG_SELECT_OPTION with text options aborted the
   popup mid-open (`E ... Nonexistent function '_use_scroll' in base
   'PanelContainer (DuelPopup)'`, questions.gd:78) and HUNG the duel
   with no answer UI. The delegator exists now
   (`duel_popup.gd -> modes._use_scroll`), and the new
   `scripts/r52_check.py` static gate (delegator existence, duplicate
   declarations, block-scope indentation, bracket balance - diffed
   against the r51 baseline) proves the class of bug is gone.
2. The double-applied-patch garbage is gone: the duplicate
   `var _strip_bar_mode` (class member, twice), the duplicated
   `_set_mode` / `_clear_content` / `_refresh_sub_panels` blocks in
   popup/modes.gd and the duplicated bar-chrome block in
   popup/pick_state.gd.
3. THE SELECT (field-card picking) POPUP IS A REAL THIN BAR NOW: one
   HBox row - [compact title][the thumbnails' scroll][count][Cancel]
   [Confirm] - with COMPACT 96x140 thumbnails (the popup's height is
   one small card, ~162px). The round-51 version put EVERYTHING inside
   the scroll with no width driver: the popup collapsed into a narrow
   sliver ("u broke thumbnails of cards selection popup"). Now the
   scroll carries a content-derived MIN WIDTH (clamped to the pane
   minus the pinned chrome) and the title / count / Cancel / Confirm
   are PINNED beside it - only the thumbnails ever scroll. The bar
   dies with the mode switch (the shared scroll is re-parented out
   before the bar frees - popup/modes.gd `_clear_content`).
4. THE OPTION (effect choice) POPUP: the text options render as a VBOX
   of full-width buttons inside a VERTICAL SCROLL, vertically centered
   by default; the popup hugs the button column up to a 248px cap and
   scrolls past it. The sub-panel visibility follows the ATTACHMENT
   (whichever slot `_use_scroll` last attached), so a question prompt
   rendered through the scroll (this one) shows correctly - the old
   `not _top_anchored` logic kept it hidden. Thumbnail options (the
   position prompt) keep the horizontal row.
5. THE HAND ADD ORDER (draw / move from deck, extra, grave, banished,
   field -> hand) is the strict two-phase sequence the owner asks for:
   PHASE 1 - the card flies to the player-relative RIGHT EDGE of the
   resting row (append slot PAST the edge; the old cards do NOT move;
   NO pre-reserved empty slot, NO placeholder - the round-51 draw
   re-solved the row at once and left a visible gap / black mesh at
   the destination "before these actually drawn"). PHASE 2 - the
   moment the flight COMPLETES, recenter_hand runs directly (the
   dynamic realtime displacement; one animation for the whole batch).
   The round-51 bug: `defer_flight_done` was registered BEFORE the
   flight started, so it saw a resting card, fired AT ONCE, and the
   "resort" ran while the add still flew - the two-phase order never
   happened and the hand ended de-centered ("positions ... to center
   cards in hand not updating"). The promise is registered AFTER the
   flight now (board_sync.animate_move / animate_draw).
6. DRAWS follow the SAME two-phase order (animate_draw rewritten):
   the staggered deal lands past the row's right edge, the old cards
   stay frozen, and ONE recenter runs when the LAST deal flight
   completes. A hand too wide to append takes the compression path
   (full re-solve + parallel glide - a physical fan compresses as it
   grows; never an idle gap). Hand-exits keep the immediate parallel
   re-solve (realtime displacement on ANY hand change).
7. THE SHUFFLE RESORT leaks nothing: the deal-out phase starts only
   after EVERY gather flight has completed (gather end =
   0.26 + 0.02*(n-1), hold 0.12) - the round-51 timer fired at a flat
   0.36s, so with more than a handful of cards the last gatherers
   were STILL IN FLIGHT when the deal re-aimed them straight to their
   new slots, and a viewer could track a face-down card end to end
   ("the animation make players able to see where a card in hand even
   facedown"). The pile now fully forms before it deals - gather,
   stacked beat, deal, ONE animation.
8. NO POP-IN MESHES FROM LATE LAYOUTS: recenter_hand / resort_hand /
   the draw's old-card pass NEVER spawn a view for a card whose
   presentation event has not played (pending / timeline-ahead) -
   spawning one at its final slot was the "card appears then
   vanishes" / black-mesh class. The card's own event owns it.
9. The event pacing covers the real animation lengths: the DRAW hold
   covers both phases (deal + recenter + stagger), the SHUFFLE hold
   covers the fixed gather timing - the next event can no longer cut
   the recenter mid-glide.
10. Verification: `tests/r52_ui_check.tscn` (headless probe - the
    OPTION vbox opening at all, the strip-bar structure / compact
    size / pinned chrome / count gating / mode-switch cleanup, the
    draw + add two-phase order with the centered-row invariant, the
    shuffle pile-forms-before-deal check).

## Round 53 - the popup TSCN + realtime hand displacement + resolve-move timing

The owner's seventh follow-up list. Everything here was delivered in the
same change; the r48/r52 probes were updated to the new semantics.

1. THE RUNTIME ERROR AT modes.gd:42 IS DEAD FOR GOOD: the popup's mode
   switch used to assign `custom_maximum_size` on the SCROLL - a
   property ScrollContainer DOES NOT HAVE ("Invalid assignment of
   property or key 'custom_maximum_size' ... on a base object of type
   'ScrollContainer'" aborted every mode switch, including
   show_place_bar -> the MSG_SELECT_PLACE flow). The dead assignment
   (round 52 had commented it out) is removed with a note: the
   `custom_minimum_size` reset alone IS the neutral chrome.
2. THE REUSABLE POPUP IS NOW A REAL TSCN: the canonical chrome lives in
   `scenes/reusable_components/DuelPopup.tscn` as an editor-visible
   node tree (Chrome/Box: Header[Title, PassButton, Chevron],
   CollapseBar, BarRow[BarTitle, BarMsg, BarConfirm], Scroll[Row],
   List, Actions, NoteBox>NoteMargin>Note, Footer[CountLabel,
   CancelButton, ConfirmButton]). `duel_popup.gd` FETCHES and wires the
   slots; it does not build them. The duel scene and the popup tests
   INSTANCE the scene (preload().instantiate()) - the old
   `DuelPopup.new()` call sites (scene + popup_standalone_check +
   r47_ui_check) all switched. Modes (the Mode enum per message
   family), the collapseability switch (allow_collapse) and the
   cover-fallback thumbnails (every thumbnail slot renders the themed
   cover when art is missing) are unchanged - R25 keeps holding.
3. MSG_SELECT_CARD (15) IS BACK TO THE CANONICAL LAYOUT: the round-51/52
   one-row strip bar (inline compact title, 96x140 thumbnails, Cancel +
   Confirm BESIDE the strip) is retired. The SELECT popup again has its
   OWN TITLE in the header, the SAME FULL-SIZE 132x192 thumbnails every
   other popup uses, and the running count + Cancel + Confirm in the
   FOOTER AT THE BOTTOM (owner: "confirmation button should be bottom of
   this popup not beside the card thumbnails selection box, and lost its
   own title"). The strip-bar state (`_strip_bar_mode`), the bar metas,
   the COMPACT consts and their branches are deleted everywhere
   (modes / card_lists / pick_state / entries / layout).
4. THE PLACE / UNSELECT BARS ARE ONE FLAT HBOX: "popups of picking field
   cards even thinner, all its items in hbox and centered to view,
   should be even no sub-vbox" - BarRow is now [BarTitle][BarMsg]
   [BarConfirm] side by side, centered (the old two-label sub-VBox made
   the bar two lines tall). update_place_count / update_unselect_bar
   keep their title/count behavior.
5. HAND ARRIVALS DISPLACE THE HAND IN REALTIME (the flow rewrite,
   board_sync.animate_draw / animate_move + hand_animator.recenter_hand):
   - the row re-solves for the NEW count the MOMENT the arrival event
     plays and every OLD card GLIDES to its new slot IN PARALLEL with
     the arrival flight - the same flat, unstaggered motion the EXIT
     path always had ("it works corrctly when a card move out from
     hand"; the old append design froze the old cards until the flight
     landed - "the hand doesnt update realtime but after animation
     finishes");
   - the arrival flight lands at the card's SOLVED slot (the right end
     of the re-solved row) - the space the parallel glide opens is
     exactly where the card arrives, so no pre-reserved empty hole sits
     open and no append limbo waits past the edge ("black meshes or
     empty space in their places before these actually drawn/added",
     "adding card to the hand at right first");
   - the moment the LAST arrival flight completes, ONE resort pass
     (recenter_hand) runs directly after - it is IDEMPOTENT (only cards
     OFF their solved slot get a tween) and FLAT (no arc, no stagger),
     so the resort happens exactly once and nothing bounces
     ("resorting hand cards animation should be for once, but it is
     repeating for 3 times or so").
6. THE END-OF-DEAL VERTICAL SHAKE IS DEAD: two causes, both removed.
   (a) recenter_hand re-aimed the JUST-COMPLETED deal flight - its
   finish callback runs while the tween still reports valid, so the
   unconditional retarget killed it for a fresh 0.25-arc tween that
   HOPPED the card mid-air ("last drawn card make vertical shaking at
   the end of the animation"); a flight whose destination already IS
   the right slot is now left alone. (b) retarget_flight's arc dropped
   0.25 -> 0.05: every mid-flight re-aim (camera refits, drift relayouts)
   is a near-flat course correction, never a hop.
7. NO PRE-PLACED HAND VIEWS, EVER: `_ensure_view` refuses a view for a
   hand card whose presentation event has not played (pending /
   timeline-ahead), whatever asked - the structural kill of the
   "drawn before the draw phase, then it disappears and is drawn again"
   first-turn pop-in (the deal reused the pre-placed view and
   teleported it back to the deck). The layout catch-up at the drain
   remains the only path that places a never-animated card, and it runs
   with an empty queue.
8. A SPELL / TRAP LEAVING THE FIELD WAITS FOR THE EFFECT ANIMATION: a
   MSG_MOVE from the monster / spell zone to the grave / banished pile
   (the resolve move - a normal spell finishing, "Pot of Greed"
   drawing out) now WAITS for the embedded anim view's activation /
   summon echo to finish before the flight plays (event_players.
   _play_move_event, bounded 2 s, skipped at Instant speed and at
   fast-forward replay speeds). The event hold adds the anim's real
   remaining time AFTER the playback-speed factor (the anim view never
   speeds up) - the owner: "should be spell/trap move from field or
   whereever its place to wherever (mostly like sending to grave after
   resolve) only after effect and animation resolved..not immedetly".
   The anim view tracks its length (DuelAnimView.remaining_time).
9. THE EVENT HOLDS match the new flow: the DRAW hold covers the
   staggered deal + the one flat resort pass; the move-into-hand hold
   likewise (the old stagger terms for the retired staggered recenter
   are gone).
10. Verification: `tests/r48_ui_check.tscn` + `tests/r52_ui_check.tscn`
    re-based on the round-53 semantics (realtime displacement mid-flight,
    the solved-slot flight target, every card resting at its solved slot,
    the canonical SELECT chrome, the flat place bar); the structural
    tscn / chrome-fetch cross-check ran clean; all 159 .gd files parse
    (gdtoolkit 4).

## Round 59 - the ordered playback rebuild (await-completed events,
## append-first hand arrivals, once-only settles, effect-only thumbnails,
## all popups visible)

The owner's ninth follow-up list ("FOOOOOOOCUS" - the racing report).
Everything here was delivered in the same change.

1. THE RACING REBUILD (the most important): `play_event_gated` now
   AWAITS every in-flight card tween of the event's tween-animated
   group (`view.any_card_flight_alive()` - deals, arcs, pose
   transitions AND the hand's settle wave itself) before the event
   counts as finished - the timeline can never pop the next event
   into a running one, no tween cancellations between events, no
   result visible ahead of its own animation ("activate a spell that
   RESOLVES, then ANIMATION OF EFFECT that sends cards to grave, then
   Draw cards" is now a strictly ordered series). Instant playback and
   fast-forward replays skip the wait by design; the wait is bounded
   at 5 s and the stuck-flight watchdog (4 s) still snaps a wedged
   flight. The `_event_hold` values became pure PACING beats (the
   await covers the real animation time; ATTACK/BATTLE/SHUFFLE keep
   their vfx-coverage holds).
2. APPEND-FIRST HAND ARRIVALS ("add card to hand, then reveal it, then
   after confirm that is revealed resorting the hand"): draws and
   moves-into-the-hand fly STRAIGHT to their APPEND slots at the row's
   CURRENT player-right edge (hand_animator.append_batch_slot) - NO row
   re-solve runs while they fly (the resting cards keep their slots, no
   marker hole ever opens ahead of the arrival, the add is never
   pre-revealed). The group's completion runs the ONE settle - the
   single resort wave.
3. ONCE-ONLY SETTLES: a symmetric DEPARTURE ledger joins the arrival
   ledger; both feed the ONE gate `_settle_hand_row` (holds while the
   side still has queued unplayed hand events OR an active flight
   group). The wave fires exactly once per hand change - the
   "resorting looped 2, 3, even 4 times" class died (no per-event
   eager solves remain; `solve_hand_row` is RETIRED).
4. THE WIDTH-FOLLOW IS NEVER TWEENED: the viewport-resize handler and
   the per-frame camera-depth drift pass run `_layout_hands(true)`
   (INSTANT) again - resting cards snap to the re-solved squeeze
   budget in realtime ("should not be related by tween nor animation
   ever .. original repo of this repo didnt goet that problem"); an
   active group holds the row's shape (the rigid marker ride) and its
   settle re-solves at the CURRENT width.
5. EFFECT-ONLY THUMBNAILS, PROMPT-GATED: `_action_card_art` reads only
   (a) the prompt's own code on the EFFECT-QUESTION kinds (YESNO /
   EFFECTYN / OPTION) and (b) a MID-RESOLUTION question (the live
   chain non-empty - the last link's card). A regular tribute /
   material / hand-limit discard / attack-target / activation-set zone
   pick shows NO thumbnail; the `_effect_card_code` tracker is RETIRED
   (no stale "last activated card" can leak into a regular prompt).
6. ALL POPUPS VISIBLE: the round-58 exact-count board-pick suppression
   and the round-48 unselect exact-count suppression are both RETIRED
   - a regular tribute summon of 2 and a hand-limit discard show their
   thin pick-status / unselect bars again ("popup of hand limit not
   shown..let all popups visible, even regular tribute summons"); the
   glow + exact-count auto-confirm stay.
7. BAR TOOLTIPS ACTUALLY WORK: the trimmable BarTitle / BarMsg labels
   take the mouse (MOUSE_FILTER_PASS) - a Label's default IGNORE is
   why the hover tooltip (the full untrimmed text) never showed.
8. `custom_maximum_size`: confirmed DEAD everywhere (the owner's error
   message matched the round-57 build; round 58 already removed the
   last live use - the new zip is verified clean of any live
   reference).

## Round 60 - the parallel realtime hand layout system (one
## tween-animated group per hand event; arrivals and departures solve
## in the same instant their own flights run; once-only by construction)

The owner's tenth follow-up list (the hand-animation rebuild order:
"SHOULD BE DRAWING AND ARRANGEMENT AND UPDATING LAYOUT OF HAND CARDS IN
PARALLEL IN REALTIME AT SAME TIME FOR ANY EVENT THAT CHANGE LAYOUT OF
HAND CARDS, BUT SHOULD TOO CONSIDER THAT NOT CONFLICT NOR RACING
AGAIN"; the resort-after-reveal order; and the 2/3/4x resort loops in
effect-activated-from-hand cases). Everything here was delivered in
the same change.

1. THE PARALLEL REALTIME ARRIVAL SOLVE
   (hand_animator.parallel_arrival_solve): the round-59 APPEND-FIRST
   flow is RETIRED on the normal path - when a draw / add event plays,
   the row re-solves its markers for the NEW presented count THE
   INSTANT the batch's deals start, every OTHER presented card GLIDES
   flat (0.26 s, unstaggered, strictly horizontal) to its shifted slot
   IN THE SAME INSTANT the deals fly, and each deal flies STRAIGHT to
   its FINAL solved slot (its presented index's marker). ONE
   tween-animated group per event: the drawing and the arrangement
   run together, in realtime - never a deferred post-landing wave.
2. NO POST-LANDING WAVE, EVER: because the arrivals land at their FINAL
   solved slots, the group's completion settle (`_settle_hand_row` ->
   `recenter_hand`) is now a gated IDEMPOTENT no-op (it only ever
   nudges a stray left by a resize race). The reveal (the flight's
   rotation slerp for own-side draws / the confirm flip that follows
   as its own event) always plays on the ALREADY-arranged row: "add
   card to hand, then reveal it" holds, and NOTHING re-solves during
   or after the reveal.
3. THE PARALLEL DEPARTURE CLOSE
   (hand_animator.parallel_departure_close), the symmetric rule for
   ANY event that changes the hand's layout: the leaver's own outbound
   flight and the row's gap-closing glide start in the SAME INSTANT
   (a summon, a set, an effect moving a hand monster to the spell
   zone, a hand-limit discard, a send back to the deck). The
   round-59 land-then-settle two-phase read is gone.
4. ONE WAVE PER DEPARTURE GROUP (the 2/3/4x loop killer): a QUEUED
   departure group (multiple hand-leaving moves in one batch - a
   tribute batch, a multi-card cost, a pendulum summon) HOLDS the
   row's shape while any leaver's event is still queued; the LAST
   leaver's own flight-start close serves the whole group in ONE
   wave - never an eager close into a still-sitting leaver's slot,
   never one wave per leaver, never a second wave from a follow-up
   event ("LOOPED ABOUT 2,3 OR EVEN 4 TIMES .. SHOULD BE ONCE ONLY").
5. THE MIXED CASE (an arrival while departures are still QUEUED): the
   arrival solves NOTHING (an eager solve would compress the row INTO
   the still-sitting leavers) - it lands at the row's append edge
   (append_batch_slot, now the HELD-ROW edge slotter) and the LAST
   leaver's close pulls the whole row - arrivals included - in ONE
   wave.
6. CONFLICT RULES KEPT: pending arrivals never open marker holes; a
   ledger member mid-flight is never re-aimed; the generic layout
   passes (resize / camera drift / drain) hold an active group's
   shape and re-aim rigidly (the width-follow stays INSTANT, never
   tweened); the gated playback still awaits every in-flight tween
   before the next event pops (round 59), so group solves never
   overlap and nothing cancels anything.
7. PROBES: r54_ui_check (draw/add = PARALLEL glides + FINAL-slot
   landings) and r55_ui_check (per-event ONE glide, queued arrivals
   never move the row, sessions frozen after the group lands) were
   updated to the round-60 invariants; new r60_hand_parallel_check
   covers (a) the departure = one parallel wave + frozen sessions
   through settle/flush/recenter, (b) the departure GROUP hold ->
   ONE close, (c) add -> reveal with nothing re-solving during or
   after the flip, (d) the mixed-case hold.

## Round 61 - the add->land->reveal->settle arrival pipeline + the
## per-card tween-completion pile lists (the hand-and-deck tweening
## deep-check the owner ordered)

The owner's eleventh follow-up list ("check tweening and the resorting
mechanism of hand and deck themselves"; "DUEL CARD LISTS LIKE DECK,
HAND, GRAVE, BAANIISH, EXTRA DECK AND FIELDS MUST BE REALTIME,
SEQUANCED, SYSTEMATED WITH EVENTS AND ANIMATION TWEENS, IN REALASTIC
MANNER OF INDIVIDUAL CARDS"; the still-looping resort in the
hand-to-spell effect-card cases: passcodes 38775407 / 74169516 /
01164211 / 63947968 / 37552929 - the "place itself in the Spell & Trap
Zone as a face-up Continuous Spell from the hand" Millennium cards).

1. THE ARRIVAL PHASE PIPELINE (hand_animator.register_hand_arrival ->
   arrival_landed -> arrival_flight_done): an arrival into a hand is a
   strictly ordered PHASE sequence riding the card's own
   flight-completion promise (defer_flight_done), never timers:
   ADD (the COVERED deal / arc + the row's parallel arrangement solve,
   one tween-animated group) -> LAND (the flight completes) -> REVEAL
   (the card's OWN 180-degree in-place flip onto _hand_rest_rotation -
   the distinct, visible reveal; the flight lands at the COVERED row
   rest first, so the face never pops on at the add: the old
   `note_face` at flight START is what made the owner read "reveal the
   added card at same time where it added") -> SETTLE (the ONE resort
   pass runs when the LAST member's reveal is CONFIRMED done: "add
   card to hand, then reveal it, then after confirm that is revealed
   resorting the hand"). Hidden arrivals (the far side's hand) land at
   their covered rest and skip straight to the settle. The arrival
   stays in the ledger THROUGH its flip, so the paced timeline's
   await-completed gate covers the reveal too (the next event can
   never cut a flip mid-turn).
2. THE BLACKOUT RULE (board_sync): the render FACE carries through a
   flight. Turning a face ON at take-off is safe; turning one OFF is
   DEFERRED to the flight's own completion - the old take-off
   `note_face(false)` hid the front quad while the card still stood at
   its face-up hand pose, both quads back-face culled, and every
   hand->deck return "blackout and disappear"ed until the slerp turned
   it past edge-on. Hand->pile returns now visibly TURN over into the
   pile (the art leads, the cover takes over past edge-on) and land
   face-down at their own completion; SETs / face-down turns through
   refresh_card get the same deferral.
3. THE PER-CARD PILE-FLIGHT LEDGER (board_sync.register_pile_flight /
   _pile_flight_arrived / pile_inflight_to + view._pile_flights): the
   pile VIEW lists (badge counts, stack heights, pile-top
   interactivity) gain a card when the card's OWN tween lands - never
   at its event's take-off: "when its own tween ... is finished as
   returned to deck, it is removed from hand cards list and added to
   deck list", PER CARD, "regardless other cards in same animation of
   event". `_update_pile_badges` / `_mark_pile` read the state size
   minus the in-flight ledger (source piles already lost the card at
   take-off - the state dropped it and the card visibly lifts off);
   each completion releases its own hold, re-stacks the pile's shifted
   slots (short glides) and refreshes the badges. Superseded / dead
   entries are guarded (a re-registered card flips at its LATEST
   destination only; freed views are swept).
4. THE PHANTOM-APPEND LOOP KILL (hand_animator): _hand_slot_at's
   append-past-the-edge fallback (_append_hand_marker) is RETIRED - a
   target READ used to APPEND a marker past the solved edge, the next
   _refresh_hand_markers killed it, and the row's slot targets shifted
   between two solving passes: every later pass glided the cards again
   and read as ANOTHER "resort" wave (the 2/3/4x class). Target reads
   are PURE now (_hand_slot_at clamps; _hand_marker_x clamps to the
   solved edge marker) - only the solving passes maintain markers, so
   every repeated pass (settle / flush / drain / recenter) computes
   the SAME targets and is a visible no-op. The Millennium
   hand-to-spell flow (CHAINING from the hand -> resolve -> MOVE hand
   -> SZONE -> SET/POS_CHANGE) therefore reads: ONE parallel close at
   the leaver's take-off, then NOTHING - the loop is dead by
   construction.
5. PROBES: r60_hand_parallel_check's add->reveal check updated to the
   pipeline (covered mid-flight assert, the own-landing flip, the
   in-place slot, nothing re-solving after the settle); new
   r61_pile_lists_check covers (a) hand->deck face-carry + the deck
   VIEW count holding through the flight, (b) two sequential returns
   flipping per-card, (c) the draw's covered deal + own-landing
   reveal + the deck count dropping at take-off, (d) the Millennium
   hand->SZONE one-wave + face-up landing.

## Round 62 - the covered twin for BOTH sides (the other player's
## draw never presents its front to the viewer)

The owner's twelfth follow-up ("card drawing animation looks like
faceup the drawn card to the other player before rotated to current
player..that is wrong!!!"). Delivered in the same change.

1. THE ROOT CAUSE (hand_animator._hand_covered_rotation): the covered
   rest - the pose every hand arrival LANDS at before its reveal flip -
   was computed as the camera billboard with the PI flip applied ONLY
   for the perspective side (`if p == view.perspective`). The far side
   got the RAW camera basis: the FACE-UP-toward-the-viewer billboard.
   So when the OTHER player drew (or a card moved into their hand), the
   deal's rotation slerp swung the card's FRONT toward the viewer
   mid-flight and landed it FACING the viewer (dot +1.0 on the
   front-vs-camera ray) - reading exactly as "the drawn card is shown
   face-up to the other player" - and only the per-frame resting loop's
   snap turned it into the drawing player's covered orientation ~PI
   one frame later ("before rotated to current player").
2. THE FIX: the covered twin is ONE world orientation for BOTH rows -
   the camera billboard turned PI around the camera's up axis (the
   backs square to the viewer). It is the perspective row's covered
   twin AND (verbatim) the far row's own rest basis, so the flip is
   applied unconditionally now. Every hand arrival - a draw or a move,
   either side - flies with its front pointing away from the viewer
   the whole path (the deck-spawn face-down pose and the covered rest
   differ by a short sweep that never crosses the camera ray), lands
   with its back square to the viewer, and the resting loop holds the
   landing pose EXACTLY: no mid-flight turn, no post-landing turn. The
   far side's hidden arrivals still skip the reveal (hidden
   information), and the near side's own draw keeps round 61's covered
   flight + in-place reveal flip byte-identically.
3. VERIFICATION: scripts/check_round62.py (the offline geometry
   proof, quaternion-slerped deal paths with the real camera math)
   shows OLD far-draw max front dot +1.000, landing dot +1.000,
   needed post-landing turn 3.142 rad vs NEW max front dot -0.802,
   landing dot -1.000, landing == the row's covered rest (0.000 rad,
   zero post-landing turn), near-side flight + reveal flip unchanged;
   new tests/r62_covered_draw_check.tscn asserts against the LIVE duel
   scene (a) the twin identity (covered(0) == covered(1) == the far
   row rest, ~PI off the perspective row's face-up rest), (b) the other
   player's MSG_DRAW never facing the viewer mid-flight, landing
   covered with no post-landing rotation churn and the render face
   hidden, (c) the own draw's covered flight -> own-landing reveal
   flip -> face-up rest (the round-61 pipeline regression guard).

## Round 63 - the FACE-DOWN deal: the drawn card is hidden on its way
## into the hand, and only its own landing turn presents it

The owner's thirteenth follow-up ("NOOO....U DIDNT FIX IT...STILL SAME
PROBLEM" - the draw animation still reads as the drawn card being
face-up to the other player before it is rotated to the current
player). Round 62 fixed the OTHER side's landing pose, but the owner's
own draw was still wrong - the bug was never the landing: it was the
FLIGHT POSE ITSELF.

1. THE REAL ROOT CAUSE: since round 61 every hand arrival - a draw or
   a move into the hand, either side - flew onto the STANDING covered
   billboard (the camera-plane pose with the backs square to the
   viewer). Backs to the viewer, yes - but that pose STANDS the card
   up mid-flight with its ART PLANE pointing across the table at the
   other player's seat: with the duel camera pitched ~40 degrees, the
   art normal tracks up to +0.6 toward the far side for the whole
   flight (scripts/check_round63.py's OLD profile), and only the
   landing flip rotates it to the current player. Exactly the owner's
   read: "faceup the drawn card to the other player before rotated to
   current player" - the drawn card is presented to the far side of
   the table before it turns to its owner. A card being dealt should be
   face-down, like every real card game's deal.
2. THE FIX - THE FLAT FACE-DOWN DEAL (board_sync.animate_draw /
   animate_move): the deal's rotation target is now the SPAWN pose
   itself - the deck's own flat cover pose (face_down_rotation, back
   up, art straight DOWN at the table, at nobody). The tween's slerp
   between identical poses is a constant: the card slides out of the
   deck face-down, arcs to its hand slot face-down, and lands
   face-down. The only thing that ever turns it is its own landing
   phase, IN the hand:
   - the owner's own draw: the round-61 reveal flip, now a FULL
     turnover from face-down onto the face-up row rest - the art
     sweeps down -> edge-on -> toward the CURRENT player monotonically
     (never across the table; check_round63 asserts the path), so the
     reveal reads like physically flipping a drawn card toward
     yourself;
   - the other player's draw: a NEW covered settle (arrival_landed) -
     the same in-place turn machinery, onto the row's covered rest.
     The render face stays hidden end to end; the viewer watches the
     cover slide into the hand and stand up covered, and the settle is
     a tween (never the per-frame resting loop's one-frame upright
     snap, which would be the "rotated ... in a blink" glitch). The
     member rides the settle's own completion promise like the reveal,
     so the paced timeline and the ONE settle stay ordered.
   animate_move's hand arrivals (a search adding from the deck, a
   grave/banished add, a returning field card, a controller change)
   land at the same flat pose - one privacy rule for every card that
   enters a hand. A public takeoff (grave/banished/field) starts
   art-up and the flight slerp turns the card over on the way (art
   toward the viewer only, never across the table - check_round63's
   grave-add profile); a hidden takeoff (deck/extra/opponent's hand)
   is cover-only end to end.
3. WHAT DID NOT CHANGE: _hand_covered_rotation stays (it is the far
   row's rest and the covered-twin reference the tests assert); the
   arrival ledger / phase pipeline (register_hand_arrival ->
   arrival_landed -> arrival_flight_done), the reveal flip itself, the
   parallel realtime group solves, the pile-flight ledgers, the
   blackout rule, and the resting loop's is_animating/pending guards.
   The hidden settle deliberately does NOT touch cards in the live
   reveal set (an engine CONFIRM owns their flip) nor cards that left
   the hand again (their new flight owns them).
4. VERIFICATION: scripts/check_round63.py (the offline geometry
   proof, the real quaternion math) shows OLD own-draw art-vs-across-
   table max +0.597 (the demonstrated bug) vs NEW: the flight holds
   the flat pose exactly (drift 0.000), the art points at NOBODY in
   flight (art.camera -0.802, art.across -0.000), the cover is what
   the viewer sees (+0.802), the reveal flip sweeps the art
   monotonically toward the viewer (end +1.000, across-table max
   -0.000), the covered settle keeps the cover toward the viewer the
   whole way (min +0.802) and lands at the row's covered rest (0.000
   rad), and a grave add never points the art across the table with
   no blackout (never both quads away). tests/r62_covered_draw_check
   was updated to the round-63 pipeline: (a) the twin identity checks
   unchanged, (b) the other player's MSG_DRAW holds the flat pose
   through the flight (captured at the flight's completion, behind
   arrival_landed's settle in the promise queue), lands at that flat
   pose, settles onto the covered rest, the render face stays hidden
   through flight + settle, and nothing rotates after the settle,
   (c) the own draw: flat face-down flight -> own-landing reveal flip
   -> face-up row rest (regression guard for rounds 61/63). The
   r61/r60 probes' render-face assertions pass unchanged (their
   header notes refreshed).

## Round 64 - the IN-TWEEN flip: the turnover rides the deal's own
## tween and finishes before the hand container's edge

The owner's thirteenth follow-up ("should be flipping of a drawn card
finished in the tween before it reachs the right side edge of the hand
cards container"). Round 63 kept the whole deal face-down and flipped
the card IN PLACE after it landed - the turnover was never part of the
travel tween: the card crossed into the hand strip and reached its
slot still covered, then flipped as a separate late beat (0.4 s flight
+ 0.45 s flip).

1. THE FIX (the FOLD): the arrival's turnover is folded into the
   flight's own rotation slerp. The takeoff stays the deck's flat
   face-down pose (the card still LEAVES the pile covered, art against
   the table at nobody - rounds 62/63's privacy rule, kept), but the
   slerp's target is now the row's resting orientation (the face-up rest
   for a visible arrival / the covered rest for a hidden one) and its
   pace is _arrival_flip_span: the rotation is driven by
   rt = t / span, so the turn is COMPLETE at `span` of the road while
   the card still has the rest of the road to glide. The span is solved
   from the EXACT geometry: the deal's bezier bends only the height, so
   the card's horizontal progress is linear in the tween parameter
   (x(t) = x0 + (x1 - x0) * t), and the crossing of the hand row's
   current solved extent (the container's entering edge on the deck's
   side - the near row grows along +X with its deck at +COL_EDGE, the
   far row along -X) maps to an exact ratio of the road; the flip
   finishes 10% of the road BEFORE that crossing, clamped to a
   readable [0.22, 0.72] band (never a near-instant snap, never a turn
   that drags past the edge or past the arrival). The render face
   (note_face) turns on at the TAKEOFF for a visible arrival - the
   front quad is occluded by the card body + cover at the flat pose, so
   the switch is invisible and the slerp itself is the reveal: the art
   reads the moment the card turns past edge-on, mid-flight.
2. THE PLUMBING: DuelCardView gains flight_turn_folded (true while the
   running flight carries the turn) and the rot_span parameter
   (animate_deal_from / animate_arc_to / _start_move_tween, default
   1.0 = every ordinary flight unchanged). board_sync sets the flag at
   every hand-arrival flight start (animate_draw's deals and
   animate_move's arcs); arrival_landed CONSUMES it and plays NO
   in-place flip (straight to arrival_flight_done - the group's settle
   timing is unchanged); forget_arrival clears it (a re-aimed
   departure kills the contract). THE ONE EXCEPTION kept: a card a
   live engine reveal owns (a MSG_CONFIRM_CARDS in flight) keeps the
   ordinary covered deal (span 1.0, flat pose end to end) - the
   confirm's own flow turns it, exactly as before. The moves into the
   hand (a search adding from the deck, a grave / banished / field
   add, a controller change) take the same fold: a hidden takeoff
   stays cover-only; a public takeoff (grave, art-up) simply glides
   its already-public art toward the viewer - no hide-then-flip, no
   blackout (one quad always faces the view).
3. WHAT DID NOT CHANGE: the slerp PATH is the same quaternion arc the
   old in-place reveal flip took (flat deck pose -> row rest), so the
   direction proof carries over exactly: the art never points across
   the table (max art.across -0.000), it turns toward the viewer
   monotonically, the far side's cover stays square to the viewer
   through the whole turn (min cover.camera +0.802) with the render
   face hidden end to end. The parallel realtime group solves, the
   arrival ledger / phase pipeline, the once-only settles, the
   pile-flight ledgers, the paced await-completed playback (the wait
   covers the flight itself - which now IS the reveal), the resting
   loop's guards - all unchanged. The pacing gets TIGHTER by
   construction: the draw's second beat (the 0.45 s post-landing
   flip) is gone.
4. VERIFICATION: scripts/check_round64.py (the offline geometry +
   quaternion proof, the real constants: COL_EDGE 2.89, the row
   solves, the real bezier) demonstrates the OLD profile (the card
   still face-down at the edge crossing - 2.502 rad from the row
   rest - and at the landing, flipping only afterwards) and asserts
   the NEW pipeline: the bezier's horizontal linearity exact (err
   4.4e-16), span < edge crossing in every real scenario (own newest
   slot 0.714 < 0.814, middle slot 0.339 < 0.439, fresh row 0.538 <
   0.638, the other player's draw 0.604 < 0.704, the held-row append
   0.720 < 1.279), the pose EXACTLY at the row rest at the edge
   crossing and at the landing (0.0 rad), the direction invariants
   above, and the engine-owned exception (flat pose drift 0.0).
   tests/r62_covered_draw_check was rewritten for the round-64
   pipeline: the other player's draw turns INSIDE the tween hidden
   (the render face never on, the cover square to the viewer, the turn
   finished at the container's edge - sampled live at the crossing -
   and nothing rotates after the flight); the own draw reveals inside
   the tween (covered takeoff, the face on mid-air, the art never
   across the table, the turn finished at the edge crossing, the
   flight ends at the face-up row rest, no post-landing churn, the
   fold flag consumed). The r60 probe's add->reveal order check now
   asserts the folded arrival (the face rides the flight, no in-place
   flip, the arrangement still ONE parallel wave, the settle
   once-only, the row centered).

## Next (candidates, not started)

- Ban filter alias awareness in SEARCH (deck rules already resolve
  alternate artworks via cdb `alias`; the search ban filter matches raw
  ids only, so alternate arts of a listed card may not match include
  filters).
- Remove / wire up dead code (SearchLoadedCards, CardImageCache,
  PreloadController) or keep as reference - decide with the owner.
- ThumbnailLoader creates ImageTexture on its worker thread; consider
  moving texture creation to the main thread for renderer safety.
- Deck grid list mode (`deck_card_list_mode`) polish if requested.
- More themes / wallpapers as content work (pure asset additions, see
  docs/themes.md + docs/wallpapers.md).

## Working notes (_temp_md)

Scratch notes for ongoing rounds live in
[`_temp_md/](_temp_md/): per-round feedback transcripts, fix lists,
experiments, anything temporary. Nothing in `_temp_md/` is authoritative
- this checkpoint and the specs/rules files are. See `_temp_md/_.md`.
