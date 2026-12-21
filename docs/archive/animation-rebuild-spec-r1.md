# Animation & list-flow rebuild specification

**Status: DRAFT FOR OWNER REVIEW.** Nothing in this document is
implemented yet. It describes (A) the mechanisms that exist today
(through r71), (B) why the reported defects still happen, and (C) the
rule set the rebuilt tweening / state-animation system will follow.

Review protocol: every numbered rule in sections 4-8 is independently
acceptable or editable. Mark each one ACCEPT or EDIT (with the edit);
answer the open questions in section 10. The rebuild ("establishment")
starts only after your go, and it will cite this file rule-by-rule in
each round's verification.

---

## 1. The reported defects (what the rebuild must fix)

- **D1 - the composite return flow.** A hand -> deck -> return-to-hand
  effect (searcher shuffles itself / a card back into the deck, then
  draws it back) reads wrong: the card stays in the hand visually
  instead of flying to the deck and returning. The required semantics,
  verbatim from the owner:

  > actually remove from hand list -> move/add to deck list -> apply
  > random shuffling -> then draw (remove from deck list -> add to
  > hand list)

- **D2 - blacked-out textures.** Some card meshes render black during
  these flows.

- **D3 - the dead time gap.** After the looped resorting was fixed, a
  time gap replaced it: a span where the row is frozen / nothing moves
  while the playback catches up.

- **D4 - spurious hand shuffles after revealed-card summons.** The hand
  may only shuffle when ocgapi itself commands it (MSG_SHUFFLE_HAND).

- **D5 - just-in-time displacement.** Hand cards must dynamically
  displace in parallel with the card movement when adding / drawing /
  moving cards out - not before, not after.

Owner's diagnosis (binding): the **list management** and the **random
resorting / shuffle mechanisms** of deck and hand are not established
correctly. The rebuild centers on making the client's list operations
and their animations exactly mirror the engine's stream.

---

## 2. Current architecture (as built through r71)

### 2.1 The five layers

```
L0  ENGINE      bin/libgd_ocg.so (ocgcore port, GDExtension)
L1  DRIVER      DuelDriver.gd          duel.process() -> message buffer
L2  STATE       DuelState + state/event_apply.gd   the board mirror
L3  SEQUENCE    sequence/duel_sequence_controller.gd + presented_hand.gd
L4  VIEW        view3d/board_sync.gd, hand_animator.gd, duel_card_view.gd
                + anim/duel_tween_director.gd (the ONE tween registry)
```

Data flow per engine batch:

1. `DuelDriver._dispatch_messages` parses the whole buffer
   (`DuelMessages.parse`), **applies every event to the state
   immediately** (`state.apply_event(e)` - the state runs AHEAD), then
   emits `events_batch` (all events of the buffer at once).
2. The scene's timeline (`scene/timeline.gd`) hands the batch to the
   sequence controller (`seq.enqueue_batch`) - the presentation-only
   queue. `_process` pulses one event at a time through its lifecycle.
3. Playback never mutates the state; it animates against it and
   against the per-event identity tags the state apply stamped
   (`e["_cards"]`, `e["_moved_card"]`, `e["_depart_card"]` ...).

### 2.2 The state layer (event_apply.gd - what is CORRECT and stays)

- Zones are per-player arrays: `zones[p][LOCATION_*]`. List zones:
  HAND, DECK, GRAVE, EXTRA, REMOVED (append order matters); fixed-slot
  zones: MZONE / SZONE (null-padded slots); overlay (xyz materials)
  hosted on the host card.
- **Deck list semantics:** index 0 = BOTTOM, back = TOP. A MOVE into
  the deck inserts at the engine-reported `to.seq` (0 -> push_front,
  >= size -> append, else insert). The next draw pops the back.
- **MSG_SHUFFLE_DECK:** the client RANDOMIZES ITS OWN MIRROR (Fisher-
  Yates via `Array.shuffle()`), relabels `seq`, drops `known_face` -
  the engine's true permutation is unknowable (the deck is face-down),
  and duplicates are interchangeable, so a random mirror is the
  statistically faithful stand-in.
- **MSG_DRAW (draw-by-code, r69):** for each drawn code, find the
  TOPMOST same-code card in the deck list, REMOVE it from the list,
  APPEND it to the hand (newest = most-right arrival rank), re-stamp
  deck indices. Blind top-pop + code stamp remains only as a
  fallback.
- **MSG_MOVE:** remove from the source zone at the reported
  (con, loc, seq); on a code mismatch, resolve the RIGHT object by
  code in the same zone (the drifted-removal resolver, r68) or repair
  in place (engine is the authority); insert at the destination per
  the deck/hand/field rules above; stamp identity tags for playback.
- **MSG_SHUFFLE_HAND / SHUFFLE_EXTRA:** reorder the zone's Card
  objects to the engine's code list (`_reorder_from_codes`).

This layer already implements the owner's list semantics LITERALLY:
remove from hand list, add to deck list, shuffle the deck list, draw =
remove from deck list + add to hand list. **D1 is not a state bug -**
the defects live in the presentation machinery on top.

### 2.3 The presentation layer (sequence controller + projection)

Per-event lifecycle (r65): QUEUED -> PREPARING -> STATE APPLICATION
(stage 3: the presented-hand projection adopts this event's arrivals /
departures / order) -> ANIMATING (stage 4: the event's coroutine) ->
WAITING (stage 5: the completion barrier over every tracked animation
of the group) -> FINALIZING (stage 6: idempotent hand settle + pile
badge pass) -> COMPLETED -> next event.

- **The central rule (owner-requested, r65):** an event may produce
  many PARALLEL animations, but the NEXT event starts only after the
  current event's animations all completed - a completion barrier
  between ordered events.
- **The presented-hand projection** (`sequence/presented_hand.gd`):
  the ordered list of hand cards whose presentation events have
  actually PLAYED. The authoritative state hand runs ahead; the
  projection is what the row solves against. Pending (in state, not
  yet presented) and departing (presented, already dropped by state)
  sets DERIVE from projection-vs-state at every solve.
- **The barrier** joins: the tween director's channels
  (flights/board/timers/echo), the legacy per-card flight query, and
  the hand arrival/departure ledger groups. Hard bound 5 s (+ burst
  span) scaled by the playback speed; a skip request snaps the group.

### 2.4 The tween director (r66-r69 - the ONE registry)

Every tracked animation lives in one list with its channel, owner,
per-object claim key ("`<oid>/<key>`"), final-state callable and its
EXACTLY-ONCE completion payload. Resolution modes: FINISH (natural),
SNAP (skip / watchdog / claim replacement), LOST (freed owner - the
payload still fires), SUPERSEDE (a same-slot re-claim: final state
applies, payload swallowed - the double-fire fix). Watchdog 4.5 s +
the tween's own scheduled span. Managed delays replace SceneTreeTimers
(cancellable, snappable, visible to the barrier). Speed gears:
Instant / Fast / Normal / Slow = 0 / 0.55 / 1 / 1.6 scaling every
managed span and (through the two card-view chokepoints) every flight.

### 2.5 The flight + hand-row machinery

- **Flights** (`duel_card_view.gd`): `animate_arc_to` /
  `animate_deal_from` / `animate_shuffle_to` / `animate_flip_180` all
  funnel into `_start_move_tween`; `_land_immediately` is the Instant
  path; FlightHandle promises feed the barrier; `defer_flight_done`
  queues post-landing work (the deferred face-off).
- **The folded turnover (r64):** a drawn / added card's reveal rides
  the deal flight's own rotation slerp and completes strictly BEFORE
  the card crosses the hand container's entering edge.
- **The blackout rule (r61):** a render face turns ON at takeoff, but
  turns OFF only at flight completion (deferred) - never mid-pose
  with both quads culled.
- **Just-in-time displacement (r71):** on a draw / hand-add, the row
  re-solves its markers for the new presented count at the instant the
  deals start, and every RESTING card glides to its shifted slot in
  parallel with the arrivals' flights; on a hand departure, the
  leaver's outbound arc and the row's gap-closing glide start in the
  same instant. Held cases (queued same-row departures / a queued
  MSG_SHUFFLE_HAND) keep the append-edge landing instead.
- **The privacy resort (r51):** MSG_SHUFFLE_HAND plays
  gather-to-center-stack -> hold beat -> deal-out-by-order, so the
  permutation is not trackable. The shuffle-run coalesce (r70): a RUN
  of same-side MSG_SHUFFLE_HANDs plays stage-3 only for all but the
  LAST, which plays the one resort.
- **The move burst (r67):** a consecutive run of MSG_MOVEs plays as
  one cascade (per-card `k * stagger` delayed takeoffs, one close per
  departed side, one barrier over the span).
- **The pile-flight ledger (r61):** the destination pile's badge count
  gains the card only when its OWN flight finishes; the source pile
  marks at takeoff.

### 2.6 The pacing model (the current beat table)

Per-event holds AFTER the barrier (event_players._event_delay): turn
banner 1.0 s, phase banner 0.65 s, draw 0.12 s, move 0.10 s,
pos/set 0.10 s, summoning family 0.2 s, chaining 0.2 s, attack 0.62 s,
battle 0.4 s, shuffle-deck 0.15 s, shuffle-hand 0.10 s, default
0.04 s. A resolve move (field -> grave/banish after a chain) waits the
embedded effect animation + a 0.35 s resolve beat. The **r71 backlog
valve** compresses holds once > 6 events are queued
(`hold *= clamp(6/backlog, 0.25, 1)`), because the r71 probe measured a
**69-event queue at the turn change - a 20.85 s continuous dead
span** while full-size holds burned serially (the owner's D3).

---

## 3. Why the defects still happen (failure analysis)

**A. Two models, one projection - and both still guess.**
The state applies whole batches instantly; the playback plays events
one by one LATER against an already-advanced state. r67/r68 pinned
identity with apply-time tags, but guess-paths remain on BOTH sides:
the STATE still resolves drift with heuristics (the drifted-removal
resolver picking a same-code duplicate by slot proximity, the
in-place code repair, the blind deck pop) - and when a duplicate is
picked, the object whose view sits in the hand is NOT the object the
state now holds; the PLAYBACK still falls back to slot lookups and
index math when a tag is missing (`_card_key_from_loc`, the untagged
draw's `hand.size() - drawn + i` tail math). In composite flows
(return-to-deck chains are the batch-heaviest streams - MOVE +
SHUFFLE + DRAW + banner events interleaved) these paths activate:
the engine-named card's view stays in the row while another object
"arrives" (D1's "stays in hand", sometimes with a stale/unbound
mesh - D2).

**B. The pacing model serializes dead air.** The composite chain is 3+
events; each pays its own barrier + hold; the engine runs whole turns
ahead (measured: 69 events queued). The valve only compresses after
backlog > 6 and only the padding - the row still sits frozen until the
chain's turn comes (D3, and the visible half of D1: the card "stays in
hand" while its return chain is queued behind banners).

**C. Hand-row bookkeeping is spread across five subsystems** (the
projection, the derived pending/departing track, the arrival /
departure ledgers, the held-shape cases, the drain reconcile), each
with its own triggers for holding / re-solving the row. Their
interactions produce the residual anomalies: a held shape released
late, a solve at drain that visibly regroups. For D4 specifically the
r70 coalesce already merges a same-side shuffle run across
intervening QUEUED events, but it is scoped to the CURRENT batch's
queue: a privacy run the engine splits across MESSAGE-BATCH seams (the
queue drains between batches, releasing the hold) fires one full
resort per batch. And the ENGINE itself sends privacy
MSG_SHUFFLE_HAND runs around the act that made a card public - those
are ocgapi-commanded, but the client plays the full gather+deal
resort for the LAST of the run even when the side is the LOCAL
player whose hand is already face-up to the viewer - visually
indistinguishable from a spurious client shuffle (see open question
Q5).

**D. Texture timing.** Draw prewarm is BLOCKING only for the
perspective side; the other side gets an async preload. Composite
flows can flip a card's render face on before its art landed (a spawn
-at-source fallback, a snap pass, an instant-landing path) - both
quads culled or an unbound material for a few frames (D2).

**E. Patch accretion.** r60-r71 each fixed one symptom by adding one
mechanism (11 layered mechanisms). Each is individually tested; their
INTERACTIONS are no longer fully predictable - which is why the
rebuild-on-one-rule-set is the right engineering call.

---

## 4. REBUILD RULES - state & list flow (S / L)

The state layer's list semantics stay EXACTLY as they are (section
2.2 implements the owner's semantics literally). The rebuild changes
what the PLAYBACK consumes:

- **S1 - one source of truth.** The engine is the sole authority. The
  state mutates at APPLY time, whole batch at once (as today). No
  animation ever mutates the state. ACCEPT/EDIT: ____

- **S2 - the owner's list semantics (binding).** For every zone
  operation the client mirror performs the literal engine steps:
  remove from the source list -> insert into the destination list at
  the engine-reported position -> apply the random shuffle when
  MSG_SHUFFLE_DECK arrives (client-side Fisher-Yates; the true
  permutation is unknowable) -> draw = pop the topmost same-code card
  from the deck list and append it to the hand list. This is the
  existing event_apply behavior and it is kept verbatim.
  ACCEPT/EDIT: ____

- **L1 - the presentation instruction log (NEW, the core of the
  rebuild).** At apply time, while the state still matches this
  event's stream position, every list-flow event emits a
  PRESENTATION INSTRUCTION alongside the state mutation, capturing the
  exact Card objects and the list operation: `{op: REMOVE | INSERT |
  SHUFFLE | REORDER | REVEAL, card(s), side, from_slot, to_slot,
  event_ref}`. Instructions are built by the same code that mutates
  the state (event_apply) - never by the playback. ACCEPT/EDIT: ____

- **L2 - playback consumes instructions only.** Re-deriving identity,
  order, or slots from the live state at play time is FORBIDDEN in
  the rebuilt playback. This deletes the whole drift-guess family
  (slot lookups, the play-time drifted-removal resolver, blind pops,
  index math). Where an instruction cannot be built at apply time the
  event is marked UNPLAYABLE and the drain reconcile snaps that zone
  from the engine's authoritative lists (the existing resync
  machinery) - a visible teleport at drain instead of a mid-flow
  wrong-object animation. ACCEPT/EDIT: ____

- **L3 - the projection folds mechanically.** The presented-hand
  projection becomes a pure fold of consumed instructions: an INSERT
  that played = a member; a REMOVE that played = a departure; a
  REORDER / SHUFFLE that played = the new order. No parallel
  bookkeeping that can disagree with what played. ACCEPT/EDIT: ____

- **L4 - composite chains read as one chain.** The engine's stream
  order IS the playback order. A directly dependent run
  (MOVE hand->deck -> SHUFFLE_DECK -> DRAW) is presented as ONE
  CLUSTER with internal dependency ordering (rule A3); the cluster
  may not be split by pacing. The state application of each member
  still happens at its own stage-3 moment (arrivals join / leavers
  drop exactly when their own flight starts - the projection rules
  stay). ACCEPT/EDIT: ____

- **L5 - pile badges follow instruction completion.** The pile-flight
  ledger stays as the badge-level application of this rule: a
  destination pile counts the card when its own flight lands; the
  source pile marks at takeoff. ACCEPT/EDIT: ____

---

## 5. REBUILD RULES - animation (A)

- **A1 - four motion primitives.** Exactly four, and every engine
  message maps to 0..n of them through ONE table:
  1. REMOVE-FLIGHT - a card leaves a list/zone (hand out, to deck /
     grave / field / banish / overlay);
  2. INSERT-FLIGHT - a card enters a list/zone (draw, add to hand,
     return to deck top/bottom, summon from hand);
  3. IN-ROW REORDER GLIDE - a member changes slot within the hand;
  4. PILE SHUFFLE - a privacy-respecting pile animation (deck wiggle;
     hand gather-hold-deal).
  No other motion primitive may exist; everything else (banners,
  reveals, lunges, VFX) is cosmetic layer on top, tracked by the
  director but never a list operation. ACCEPT/EDIT: ____

- **A2 - just-in-time displacement (owner's binding rule, D5).** The
  remaining hand cards' re-solve glide and the moving card's flight
  start at the SAME instant, both directions:
  - INSERT into a hand: the row re-solves for the new count the
    instant the arrival's flight starts; every resting card glides to
    its shifted slot in parallel;
  - REMOVE from a hand: the leaver's outbound flight and the row's
    gap-closing glide start in the same instant;
  - a REMOVE group (a burst cascade): ONE close for the whole group,
    scheduled by the group's own last-takeoff dependency (r67's
    semantics), never by a timer;
  - exceptions (the held cases): while a REORDER/SHUFFLE for that row
    is still queued, or while same-row REMOVE members of the same
    cluster have not lifted yet, the row holds its shape - and the
    hold releases at the FIRST flight of the next operation on that
    row, never on a timer.
  ACCEPT/EDIT: ____

- **A3 - dependency ordering, not timers.** Instructions start when
  their dependencies end, through the director's completion payloads:
  - a SHUFFLE of a pile starts when every in-flight INSERT into that
    pile has landed (or at once if none);
  - a DRAW from a shuffled deck starts when the shuffle's animation
    ends (the engine stream itself is the order; the dependency makes
    it seamless);
  - a resolve move (field -> grave/banish after a chain) keeps the
    r53/r55 rule: it waits the embedded effect animation, then a
    0.35 s resolve beat;
  - NO fixed sleep between engine events anywhere in the playback.
  ACCEPT/EDIT: ____

- **A4 - one director (kept as-is).** The r66-r69 tween director is
  reused without rebuild: channels, claims, exactly-once payloads,
  watchdog, snap/skip, speed scaling. It is the ONE registry; the
  rebuild only changes WHAT registers into it. ACCEPT/EDIT: ____

- **A5 - flight geometry (kept).** Bezier arcs, the folded turnover
  (reveal rides the deal flight, completes before the container's
  edge), the slerp-to-destination-pose transition rule, the deferred
  face-off blackout rule, the speed scaling at the two chokepoints -
  all carried over from the current card view. ACCEPT/EDIT: ____

- **A6 - view lifecycle.** A view is created at its card's first
  instruction and released only at the drain reconcile or by a
  superseding instruction with release-capture. Never freed
  mid-flight; a freed view's promises still drain (kept).
  ACCEPT/EDIT: ____

- **A7 - the instant path.** Playback speed factor 0 (Instant) and
  fast-forward replays: every instruction lands immediately at its
  recorded end state; beats vanish; the state stays exact.
  ACCEPT/EDIT: ____

- **A8 - one row solver.** A single function
  `solve_row(side, members, in_flight)` computes every resting slot;
  every caller (insert, remove, reorder, drain, resize) goes through
  it; it is idempotent (repeated calls are visual no-ops - the
  anti-loop guarantee). ACCEPT/EDIT: ____

- **A9 - no client-synthesized motion.** Beyond the four primitives
  the client may not invent list motion. Anything that visually
  regroups, reorders or reshuffles a row without an engine message
  behind it is a defect by definition (the mechanical half of D4).
  ACCEPT/EDIT: ____

---

## 6. REBUILD RULES - shuffle (SH)

- **SH1 - ocgapi-commanded only (owner's rule, D4).** The hand resort
  animation plays ONLY for MSG_SHUFFLE_HAND. No shuffle or resort
  after reveals, confirms, summons, drains, or any client-side
  trigger. The drain reconcile must land cards on their solved slots
  without a visible regroup (idempotent solver, rule A8).
  ACCEPT/EDIT: ____

- **SH2 - the shuffle-run coalesce, generalized across batch seams.**
  All MSG_SHUFFLE_HAND of one side collapse to the LAST one (the
  engine's final permutation); intermediate ones adopt the order
  silently (stage-3 only). The r70 rule already merges a run across
  intervening QUEUED events; the rebuild extends the window ACROSS
  message-batch seams while the same presentation chain is unbroken
  (the queue draining between two batches of one run no longer fires
  a second resort). ACCEPT/EDIT: ____

- **SH3 - deck shuffle.** State: client-side Fisher-Yates (S2).
  Visual: the pile wiggle only - no per-card flights (the deck is
  face-down; per-card motion would leak the permutation). If a DRAW
  follows in the same cluster, the wiggle may shorten but the state
  shuffle always applies before the draw pops (A3). ACCEPT/EDIT: ____

- **SH4 - hand shuffle choreography.** Gather-to-center -> hold ->
  deal-by-order stays (privacy); the gather never steals a card whose
  REMOVE flight is already in the air (leavers keep their course).
  ACCEPT/EDIT: ____

---

## 7. REBUILD RULES - pacing (P)

- **P1 - reading beats, per cluster.** Holds shrink to a small beat
  AFTER the cluster's barrier, not per single event. Proposed table
  (tune with the owner): turn banner 0.9, phase banner 0.45, draw
  cluster 0.08, move cluster 0.08, summon 0.2, attack 0.55, battle
  0.35, shuffle cluster 0.10 (barrier covers the resort itself),
  default 0.04. ACCEPT/EDIT: ____

- **P2 - the backlog catch-up replaces the valve.** While more than K
  events are queued (propose K = 4), every beat compresses to the
  minimum (0.02 s) and banners shorten - the playback visibly catches
  up (cards keep MOVING; nothing sits frozen). The barrier still
  serializes each cluster's own group. Acceptance bound: while events
  remain queued, no continuous span where nothing on the board moves
  may exceed ~0.3 s (Normal speed), measured by the headless probe.
  ACCEPT/EDIT: ____

- **P3 - the barrier stays authoritative.** The owner's central rule
  is kept: the next cluster starts only after the current cluster's
  animations completed. Clusters are formed by DIRECT dependency
  (L4); unrelated zones may not be batched into one cluster just to
  serialize (two independent moves of different sides stay separate
  clusters that the queue advances promptly). ACCEPT/EDIT: ____

- **P4 - speed gears scale everything.** Instant / Fast / Normal /
  Slow = 0 / 0.55 / 1 / 1.6 scale every flight, delay and beat through
  the director (kept). Replays: 1x uses the same gears; fast-forward
  uses the instant path. ACCEPT/EDIT: ____

---

## 8. REBUILD RULES - textures (T)

- **T1 - batch prewarm.** At ENQUEUE time, every card named by the
  batch (BOTH sides - not just the perspective side) requests its
  texture before the batch's first instruction starts; the art (or
  the themed cover fallback) resolves before any mesh of that card
  enters the visible path. The duel-start texture gate (r47) stays.
  ACCEPT/EDIT: ____

- **T2 - never an unbound material.** A face quad renders only with
  a bound texture (art or cover); the blocking fetch covers the
  perspective-critical moments; the cover is always the fallback.
  ACCEPT/EDIT: ____

- **T3 - face visibility changes only at the three sanctioned
  moments:** takeoff (turn ON), landing (turn OFF, deferred - the
  blackout rule), or a REVEAL instruction. Any path that would cull
  both quads mid-pose is a defect. Acceptance: zero black quads
  across the probe suite (V2). ACCEPT/EDIT: ____

---

## 9. Migration map (what is kept / rebuilt / new)

| File | Disposition |
| --- | --- |
| `duel/DuelDriver.gd`, `duel/DuelMessages.gd` | KEPT as-is |
| `duel/state/event_apply.gd` (state mutations) | KEPT; ADDS the instruction emission (L1) alongside each mutation |
| `duel/anim/duel_tween_director.gd` | KEPT as-is (A4) |
| `duel/duel_card_view.gd` (flight core, chokepoints, folded turnover) | KEPT (A5) |
| `duel/view3d/reveal.gd`, `pile_badges.gd`, `camera_rig.gd`, `field_builder.gd` | KEPT |
| `duel/sequence/duel_sequence_controller.gd` | REBUILT -> the CLUSTER SCHEDULER (dependency graph per L4/A3; the barrier stays) |
| `duel/sequence/presented_hand.gd` | REBUILT -> mechanical fold of consumed instructions (L3) |
| `duel/scene/event_players.gd` | REBUILT -> the instruction -> primitive dispatch table (A1) + the beat table (P1) |
| `duel/view3d/board_sync.gd` (`animate_draw` / `animate_move`) | REBUILT -> the four primitive emitters |
| `duel/view3d/hand_animator.gd` | REBUILT -> ONE row solver (A8) + the two ledgers (kept semantics) + the resort (SH4) |
| `duel/scene/timeline.gd` (pacing loop) | REBUILT -> cluster pump + backlog catch-up (P2) |
| NEW: `duel/state/presentation_log.gd` | The instruction builder + log (L1/L2) |
| NEW: `duel/anim/primitives.gd` | The four primitives + the message->primitive mapping table (A1) |
| `duel/state/event_apply.gd` drift machinery (resolver / in-place repair) | STATE-level only (kept there); removed from playback paths (L2) |

Establishment order (proposed): (1) presentation log + primitive
emitters for DRAW/MOVE/SHUFFLE; (2) cluster scheduler + beats; (3) row
solver + displacement; (4) drain reconcile cleanup; (5) probes +
owner round. Each step keeps `tests/all_scripts_check.gd` green
headless before any zip.

---

## 10. Open questions for the owner

- **Q1 - beat table.** The P1 values (turn 0.9, phase 0.45, draw /
  move 0.08, ...) - acceptable, or tighter / looser?
- **Q2 - backlog threshold.** K = 4 queued events triggers full
  catch-up compression. Good value?
- **Q3 - composite cluster wall-clock target.** Proposed acceptance:
  the full return flow (discard -> deck -> shuffle -> draw) completes
  <= 3.0 s at Normal speed with zero dead frames > 0.3 s. Accept?
- **Q4 - deck wiggle before an immediate draw.** Keep a short wiggle
  (0.15 s) when the draw follows in the same cluster, or skip the
  wiggle so the chain reads as one motion? (Recommend: keep the short
  wiggle - the shuffle is game-relevant information.)
- **Q5 - the local side's privacy resorts.** When ocgapi sends
  MSG_SHUFFLE_HAND for the LOCAL side (its hand already face-up to
  the viewer) around a reveal: play the full gather+deal resort, a
  light reorder glide, or adopt the order silently? (Recommend: light
  reorder glide for the local side; full gather+deal for the
  opponent's side, where the privacy matters.)
- **Q6 - held-case landings.** While a shuffle is queued, arrivals
  keep the append-edge landing (current behavior) - keep, or let them
  join the gather pile? (Recommend: keep append-edge - simpler and
  the shuffle's deal re-solves everything anyway.)
- **Q7 - move-burst stagger.** Keep the r67 cascade stagger for
  multi-card moves (clamped 0 - 2.0 s as now)? (Recommend: keep.)

---

## 11. Verification plan (V)

- **V1 - the iron rule stays.** Every rebuild round ends with
  `godot --headless --path . -s tests/all_scripts_check.gd` fully
  green on the EXACT tree to be zipped; no zip before that.
- **V2 - real-script composite probes (new, permanent).** A headless
  live-duel probe that activates REAL ProjectIgnis Lua scripts
  (fetched per GET-SCRIPTS.md) for the composite flow class - e.g.
  Thunder Dragon (discard -> deck -> draw the same code back), a
  searcher that returns itself to the deck and re-draws, Pot of Greed
  (plain multi-draw), Reckless Greed - asserting at every step:
  - the state lists are exact (hand count, deck count, the SAME Card
    object that left the hand is the one that returns - identity
    round-trip);
  - every presentation instruction was consumed; none unplayable;
  - no director entry wedges; every ledger drains;
  - no view ever renders with an unbound material (black quad sweep);
  - the wall-clock bound of Q3.
- **V3 - the owner's live checklist mapped rule-by-rule.** Each owner
  report class (D1-D5) gets a standing reproduction card; a round is
  done when its rules pass headless AND the owner's live test reads
  right.
