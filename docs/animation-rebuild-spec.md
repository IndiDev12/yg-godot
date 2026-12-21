# Animation & list-flow rebuild specification - Revision 3

**Status: ESTABLISHED (r73, round 23).** Rev 2 was implemented as
round 72; the owner then reported seven remaining live defects (the
D6-D12 list in section 1.5) and rev 3 was written and implemented as
round 73 - see `docs/round23.md`, `AGENT/ANIMATION-SPEC.md` (the
agent-facing copy of this file), and `tests/r73_check.gd/.tscn` (the
live probe: 22/22 PASS). Every rev 2 rule stays in force; rev 3 adds
the new rules E1, L6, P5, P6, R8, SH5, SH6, T4 (and the resolved
D1 root cause) plus THE ORDER OF PLAY (section 4.5 - the owner's
explicit request) and the rev 3 change log (section 16). Rev 2 is
archived at `docs/archive/animation-rebuild-spec-r2.md`.

Structural changes in rev 2: new section 4 (the rebuilt
architecture - the presentation instruction system as the
foundation), new section 10 (robustness & ownership rules R1-R7),
the establishment order re-sequenced (section 11), the seven open
questions resolved into decisions (section 12), a temporal
verification suite added (V4, section 13), a tunables register
(section 14), and a change log (section 15). Rule IDs
(S / L / A / SH / P / T) are unchanged from rev 1, so earlier
discussion keeps its meaning. Rev 1 is archived at
`docs/archive/animation-rebuild-spec-r1.md`.

Review protocol (unchanged): the rebuild ("establishment") starts
only after your go, and each round's verification cites this file
rule-by-rule.

---

## 1. The reported defects (what the rebuild must fix)

- **D1 - the composite return flow.** A hand -> deck ->
  return-to-hand effect (searcher shuffles itself / a card back
  into the deck, then draws it back) reads wrong: the card stays in
  the hand visually instead of flying to the deck and returning.
  The required semantics, verbatim from the owner:

  > actually remove from hand list -> move/add to deck list ->
  > apply random shuffling -> then draw (remove from deck list ->
  > add to hand list)

- **D2 - blacked-out textures.** Some card meshes render black
  during these flows.

- **D3 - the dead time gap.** After the looped resorting was fixed,
  a time gap replaced it: a span where the row is frozen / nothing
  moves while the playback catches up.

- **D4 - spurious hand shuffles after revealed-card summons.** The
  hand may only shuffle when ocgapi itself commands it
  (MSG_SHUFFLE_HAND).

- **D5 - just-in-time displacement.** Hand cards must dynamically
  displace in parallel with the card movement when adding /
  drawing / moving cards out - not before, not after.

Owner's diagnosis (binding): the **list management** and the
**random resorting / shuffle mechanisms** of deck and hand are not
established correctly. The rebuild centers on making the client's
list operations and their animations exactly mirror the engine's
stream.

### 1.5 The round-73 defects (D6-D12, the owner's second live pass)

- **D6 - the composite return flow, STILL.** The returned cards
  "move to deck projected position by tween but not go inside and
  stay out until return to hand"; the binding semantics repeated:
  "actually removed from hand cards list, then moved/added to deck
  list (SO SHOULD BE THE RELATED 3D MESH TOO), then apply random
  shuffling then drawing". RESOLVED in r73 (see L6 + E1): the
  playback flew a leaver by its CARD'S CURRENT STATE - and because
  the whole batch applies at parse time, a leaver the draw brings
  back already read `card.loc = HAND` when its own deck-return MOVE
  played, so the mesh flew to a HAND SLOT as an "arrival" and NEVER
  entered the deck. The flight now consumes the EVENT's own
  destination (L2 applied for real).
- **D7 - the mid-group start.** A spell/trap's grave move started
  after the FIRST card of the same group finished its tween, before
  the others. Fixed by R8 (the barrier can no longer silently expire
  and leak a half-finished group).
- **D8 - the self-mode view-switch blackout.** The current player's
  card textures blacked out when the view switched for an effect
  (select hand cards to return to deck). Fixed by T4.
- **D9 - order violations.** "seems some tweens and animations not
  respecting events and resolving order" - covered by THE ORDER OF
  PLAY (4.5) + R8 + the chain's A3 edges.
- **D10 - the speed list.** The animations did not share one time
  separation; the owner ordered the Instant/Fast/Normal/Slow list
  REMOVED - a single value drives every tween and animation (P5).
- **D11 - the resort leak.** The hand shuffle let a viewer track a
  FACE-DOWN card; the owner's choreography: all cards move
  horizontally straight to the center, the order changes, each goes
  to its place by its order, ONE animation (SH5).
- **D12 - the shuffle-before-reveal.** Hand shuffling played when a
  card was ADDED, before the reveal; the order must be add ->
  reveal -> confirm -> the shuffle (SH6).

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

(All paths under `gdscripts/duel/`.)

Data flow per engine batch:

1. `DuelDriver._dispatch_messages` parses the whole buffer
   (`DuelMessages.parse`), **applies every event to the state
   immediately** (`state.apply_event(e)` - the state runs AHEAD),
   then emits `events_batch` (all events of the buffer at once).
2. The scene's timeline (`scene/timeline.gd`) hands the batch to
   the sequence controller (`seq.enqueue_batch`) - the
   presentation-only queue. `_process` pulses one event at a time
   through its lifecycle.
3. Playback never mutates the state; it animates against it and
   against the per-event identity tags the state apply stamped
   (`e["_cards"]`, `e["_moved_card"]`, `e["_depart_card"]` ...).

### 2.2 The state layer (event_apply.gd - what is CORRECT and stays)

- Zones are per-player arrays: `zones[p][LOCATION_*]`. List zones:
  HAND, DECK, GRAVE, EXTRA, REMOVED (append order matters);
  fixed-slot zones: MZONE / SZONE (null-padded slots); overlay (xyz
  materials) hosted on the host card.
- **Deck list semantics:** index 0 = BOTTOM, back = TOP. A MOVE
  into the deck inserts at the engine-reported `to.seq` (0 ->
  push_front, >= size -> append, else insert). The next draw pops
  the back.
- **MSG_SHUFFLE_DECK:** the client RANDOMIZES ITS OWN MIRROR
  (Fisher-Yates via `Array.shuffle()`), relabels `seq`, drops
  `known_face` - the engine's true permutation is unknowable (the
  deck is face-down), and duplicates are interchangeable, so a
  random mirror is the statistically faithful stand-in.
- **MSG_DRAW (draw-by-code, r69):** for each drawn code, find the
  TOPMOST same-code card in the deck list, REMOVE it from the list,
  APPEND it to the hand (newest = most-right arrival rank), re-stamp
  deck indices. Blind top-pop + code stamp remains only as a
  fallback.
- **MSG_MOVE:** remove from the source zone at the reported
  (con, loc, seq); on a code mismatch, resolve the RIGHT object by
  code in the same zone (the drifted-removal resolver, r68) or
  repair in place (engine is the authority); insert at the
  destination per the deck/hand/field rules above; stamp identity
  tags for playback.
- **MSG_SHUFFLE_HAND / SHUFFLE_EXTRA:** reorder the zone's Card
  objects to the engine's code list (`_reorder_from_codes`).

This layer already implements the owner's list semantics LITERALLY:
remove from hand list, add to deck list, shuffle the deck list,
draw = remove from deck list + add to hand list. **D1 is not a
state bug** - the defects live in the presentation machinery on
top.

### 2.3 The presentation layer (sequence controller + projection)

Per-event lifecycle (r65): QUEUED -> PREPARING -> STATE APPLICATION
(stage 3: the presented-hand projection adopts this event's
arrivals / departures / order) -> ANIMATING (stage 4: the event's
coroutine) -> WAITING (stage 5: the completion barrier over every
tracked animation of the group) -> FINALIZING (stage 6: idempotent
hand settle + pile badge pass) -> COMPLETED -> next event.

- **The central rule (owner-requested, r65):** an event may produce
  many PARALLEL animations, but the NEXT event starts only after
  the current event's animations all completed - a completion
  barrier between ordered events.
- **The presented-hand projection**
  (`sequence/presented_hand.gd`): the ordered list of hand cards
  whose presentation events have actually PLAYED. The authoritative
  state hand runs ahead; the projection is what the row solves
  against. Pending (in state, not yet presented) and departing
  (presented, already dropped by state) sets DERIVE from
  projection-vs-state at every solve.
- **The barrier** joins: the tween director's channels
  (flights/board/timers/echo), the legacy per-card flight query,
  and the hand arrival/departure ledger groups. Hard bound 5 s (+
  burst span) scaled by the playback speed; a skip request snaps
  the group.

### 2.4 The tween director (r66-r69 - the ONE registry)

Every tracked animation lives in one list with its channel, owner,
per-object claim key ("`<oid>/<key>`"), final-state callable and its
EXACTLY-ONCE completion payload. Resolution modes: FINISH (natural),
SNAP (skip / watchdog / claim replacement), LOST (freed owner - the
payload still fires), SUPERSEDE (a same-slot re-claim: final state
applies, payload swallowed - the double-fire fix). Watchdog 4.5 s +
the tween's own scheduled span. Managed delays replace
SceneTreeTimers (cancellable, snappable, visible to the barrier).
Speed gears: Instant / Fast / Normal / Slow = 0 / 0.55 / 1 / 1.6
scaling every managed span and (through the two card-view
chokepoints) every flight.

### 2.5 The flight + hand-row machinery

- **Flights** (`duel_card_view.gd`): `animate_arc_to` /
  `animate_deal_from` / `animate_shuffle_to` / `animate_flip_180`
  all funnel into `_start_move_tween`; `_land_immediately` is the
  Instant path; FlightHandle promises feed the barrier;
  `defer_flight_done` queues post-landing work (the deferred
  face-off).
- **The folded turnover (r64):** a drawn / added card's reveal
  rides the deal flight's own rotation slerp and completes strictly
  BEFORE the card crosses the hand container's entering edge.
- **The blackout rule (r61):** a render face turns ON at takeoff,
  but turns OFF only at flight completion (deferred) - never
  mid-pose with both quads culled.
- **Just-in-time displacement (r71):** on a draw / hand-add, the row
  re-solves its markers for the new presented count at the instant
  the deals start, and every RESTING card glides to its shifted
  slot in parallel with the arrivals' flights; on a hand departure,
  the leaver's outbound arc and the row's gap-closing glide start in
  the same instant. Held cases (queued same-row departures / a
  queued MSG_SHUFFLE_HAND) keep the append-edge landing instead.
- **The privacy resort (r51):** MSG_SHUFFLE_HAND plays
  gather-to-center-stack -> hold beat -> deal-out-by-order, so the
  permutation is not trackable. The shuffle-run coalesce (r70): a
  RUN of same-side MSG_SHUFFLE_HANDs plays stage-3 only for all but
  the LAST, which plays the one resort.
- **The move burst (r67):** a consecutive run of MSG_MOVEs plays as
  one cascade (per-card `k * stagger` delayed takeoffs, one close
  per departed side, one barrier over the span).
- **The pile-flight ledger (r61):** the destination pile's badge
  count gains the card only when its OWN flight finishes; the source
  pile marks at takeoff.

### 2.6 The pacing model (the current beat table)

Per-event holds AFTER the barrier (event_players._event_delay):
turn banner 1.0 s, phase banner 0.65 s, draw 0.12 s, move 0.10 s,
pos/set 0.10 s, summoning family 0.2 s, chaining 0.2 s, attack
0.62 s, battle 0.4 s, shuffle-deck 0.15 s, shuffle-hand 0.10 s,
default 0.04 s. A resolve move (field -> grave/banish after a
chain) waits the embedded effect animation + a 0.35 s resolve beat.
The **r71 backlog valve** compresses holds once > 6 events are
queued (`hold *= clamp(6/backlog, 0.25, 1)`), because the r71 probe
measured a **69-event queue at the turn change - a 20.85 s
continuous dead span** while full-size holds burned serially (the
owner's D3).

---

## 3. Why the defects still happen (failure analysis)

The adopted diagnosis: the defect is no longer a Tween
synchronization problem alone. It is the INTERACTION of seven
layers: (1) engine event ordering, (2) state mutation and card
identity, (3) presentation instructions, (4) animation
dependencies, (5) hand-list projection and layout, (6) resource
readiness and rendering, (7) queue pacing. r60-r71 patched these
layers one at a time; each patch works alone, but the interactions
between the patches are no longer predictable. Sections 4-10
therefore specify the rebuild as ONE system, with the presentation
instruction system as its foundation.

**A. Two models, one projection - and both still guess.**
The state applies whole batches instantly; the playback plays events
one by one LATER against an already-advanced state. r67/r68 pinned
identity with apply-time tags, but guess-paths remain on BOTH
sides: the STATE still resolves drift with heuristics (the
drifted-removal resolver picking a same-code duplicate by slot
proximity, the in-place code repair, the blind deck pop) - and when
a duplicate is picked, the object whose view sits in the hand is
NOT the object the state now holds; the PLAYBACK still falls back to
slot lookups and index math when a tag is missing
(`_card_key_from_loc`, the untagged draw's `hand.size() - drawn +
i` tail math). In composite flows (return-to-deck chains are the
batch-heaviest streams - MOVE + SHUFFLE + DRAW + banner events
interleaved) these paths activate: the engine-named card's view
stays in the row while another object "arrives" (D1's "stays in
hand", sometimes with a stale/unbound mesh - D2).

**B. The pacing model serializes dead air.** The composite chain is
3+ events; each pays its own barrier + hold; the engine runs whole
turns ahead (measured: 69 events queued). The valve only compresses
after backlog > 6 and only the padding - the row still sits frozen
until the chain's turn comes (D3, and the visible half of D1: the
card "stays in hand" while its return chain is queued behind
banners).

**C. Hand-row bookkeeping is spread across five subsystems** (the
projection, the derived pending/departing track, the arrival /
departure ledgers, the held-shape cases, the drain reconcile), each
with its own triggers for holding / re-solving the row. Their
interactions produce the residual anomalies: a held shape released
late, a solve at drain that visibly regroups. For D4 specifically
the r70 coalesce already merges a same-side shuffle run across
intervening QUEUED events, but it is scoped to the CURRENT batch's
queue: a privacy run the engine splits across MESSAGE-BATCH seams
(the queue drains between batches, releasing the hold) fires one
full resort per batch. And the ENGINE itself sends privacy
MSG_SHUFFLE_HAND runs around the act that made a card public - those
are ocgapi-commanded, but the client plays the full gather+deal
resort for the LAST of the run even when the side is the LOCAL
player whose hand is already face-up to the viewer - visually
indistinguishable from a spurious client shuffle (resolved as Q5,
section 12).

**D. Texture timing.** Draw prewarm is BLOCKING only for the
perspective side; the other side gets an async preload. Composite
flows can flip a card's render face on before its art landed (a
spawn-at-source fallback, a snap pass, an instant-landing path) -
both quads culled or an unbound material for a few frames (D2).

**E. Patch accretion.** r60-r71 each fixed one symptom by adding one
mechanism (11 layered mechanisms). Each is individually tested;
their INTERACTIONS are no longer fully predictable - which is why
the rebuild-on-one-rule-set is the right engineering call.

---

## 4. The rebuilt architecture (rev 2: the presentation instruction system is the foundation)

The overarching architectural decision of rev 2: **the
presentation instruction system is THE foundation of the rebuild;
the animation system is one consumer of it.** Playback must consume
exact presentation instructions generated at the same time as the
state mutations, rather than reconstructing card identity and
positions later. Everything downstream (scheduling, animation,
layout, reconciliation) reads those instructions and their
presented fold - never the authoritative state.

The pipeline:

```
ENGINE EVENT STREAM                authoritative message order
        |
STATE MUTATION + INSTRUCTION      exact object identity and
GENERATION                         list operations (S2, L1)
        |
AUTHORITATIVE STATE               the actual duel state (S1)
        |
PRESENTATION LOG                   exact visual instructions
                                   (L1, L2, R1)
        |
PRESENTED DUEL STATE              mechanical fold of CONSUMED
                                   instructions into zone
                                   projections (L3)
        |
DEPENDENCY SCHEDULER               clusters, parallel groups,
                                   completion barriers (L4, P3, R3)
     |                 |
LIST MOTION         PRESENTATION EFFECTS
flights, reorder,   reveal, flip, summon, attack,
shuffle (A1)         camera, VFX (A1)
     |                 |
TWEEN DIRECTOR + RESOURCE CONTROLLER
execution, ownership, completion, cancellation,
resource readiness (A4, R2, T1)
        |
3D DUEL PRESENTATION
```

### 4.1 Three streams, never one structure

| Concept | Responsibility |
| --- | --- |
| Engine event stream | the original authoritative order of occurrences |
| Presentation instruction stream | the exact visual operations generated from those events |
| Animation dependency graph | which visual operations must wait for which |

These three are carried in SEPARATE structures and must not be
merged: one engine event may produce several instructions; one
instruction may produce several parallel animation tasks; one
cluster may span several engine events and contain several parallel
animation groups. Collapsing them back into "the event queue" is
precisely the rev 1 mistake.

Example - the D1 composite chain through the three streams:

```
ENGINE EVENTS:            MOVE hand -> deck
                         SHUFFLE_DECK
                         DRAW card

PRESENTATION INSTRUCTIONS (built at apply time, exact objects):
                         REMOVE card_object from HAND
                         INSERT card_object into DECK
                         SHUFFLE DECK
                         REMOVE card_object from DECK
                         INSERT card_object into HAND

ANIMATION DEPENDENCIES:  hand departure
                              ↓
                         deck arrival
                              ↓
                         deck shuffle
                              ↓
                         draw flight (starts together with
                         hand displacement)
                              ↓
                         hand arrival
```

### 4.5 THE ORDER OF PLAY (rev 3, the owner's explicit request:
"tell in it the order of event, resolving, tween animation..etc")

The ONE canonical ordering every part of the duel presentation
obeys. Each numbered stage begins only when the previous stage of
the SAME flow is done (the barrier, P3/R8); INDEPENDENT branches
overlap (L4).

```
STAGE 0  THE ENGINE (ocgapi)          the authoritative message
                                      stream, in exact order:
                                      [CHAINING (activation),
                                       CHAIN_SOLVING, the effect's
                                       MOVEs, SHUFFLE_DECK, DRAW,
                                       CHAIN_SOLVED, the resolve
                                       MOVEs (field -> grave),
                                       CHAIN_END, ...]
                                      NOTHING may reorder these.

STAGE 1  STATE APPLY (S1/S2)          the WHOLE batch applies at
                                      parse time (the state runs
                                      AHEAD): remove from the source
                                      list -> insert at the engine's
                                      position -> the client mirror
                                      shuffle -> the draw pops the
                                      topmost same-code card. Each
                                      event also EMITS its L1
                                      instructions + stream index.

STAGE 2  ENQUEUE                       the batch enters the paced
                                      queue; textures prewarm; the
                                      pending/departing track and
                                      the shuffle/confirm holds
                                      refresh. Playback is now
                                      strictly the queue's order.

STAGE 3  ONE LIFECYCLE AT A TIME       the pump pops the head:
                                      - a dependency-linked RETURN
                                        CHAIN [MOVE hand->deck xN,
                                        SHUFFLE_DECK, DRAW] is ONE
                                        cluster (L4);
                                      - a run of same-wait MOVEs is
                                        one cascade (the burst);
                                      - a same-side shuffle RUN
                                        coalesces to its last member
                                        (SH2).
                                      Stage 3 of the lifecycle folds
                                      the event's instructions into
                                      the PresentedDuelState (the
                                      arrivals join / the leavers
                                      drop / the order adopts).

STAGE 4  THE EVENT'S OWN ANIMATION     each event plays its OWN
                                      coroutine, in ENGINE order:
                                      - the CHAINING activation echo
                                        (scaled by P5, compressible
                                        under backlog, P6);
                                      - the composite chain's phases
                                        IN ORDER (E1):
                                        (1) the departures cascade
                                            out of the hand (the row
                                            closes in parallel);
                                        (2) each returned mesh lands
                                            INSIDE the deck pile (the
                                            A3 pile-quiet edge waits
                                            every in-flight INSERT);
                                        (3) the VISIBLE shuffle
                                            (the full tracked pile
                                            wiggle - never a stub);
                                        (4) the draws fly out of the
                                            pile (the row displaces
                                            just-in-time);
                                      - the resolve move (field ->
                                        grave) waits the echo (A3,
                                        bounded) then flies;
                                      - a CONFIRM plays its reveal
                                        flip + notice and the row's
                                        regroup waits for the OK
                                        (SH6);
                                      - a hand shuffle plays the SH5
                                        choreography, ONCE.

STAGE 5  THE BARRIER (P3/R8)          the lifecycle is done only
                                      when EVERY task of its group
                                      completed (flights, glides,
                                      flips, the tracked wiggle, the
                                      echo, the ledger groups). The
                                      budget RENEWS on every task
                                      completion; a true stall SNAPS
                                      the group (never a silent leak
                                      into the next event).

STAGE 6  FINALIZE + COMPLETE          the idempotent settle + the
                                      pile badge pass; every
                                      instruction takes exactly ONE
                                      terminal result (A4/R1).

STAGE 7  THE BEAT (P1/P2)             the disposable reading pause
                                      after the cluster - compressed
                                      under backlog; dependency
                                      waits never compress except
                                      the P6 echo cap.

STAGE 8  DRAIN / RECONCILE (R4)       when the queue empties: the
                                      detector counts corrections;
                                      the flush settle lands any held
                                      shape (the post-confirm regroup
                                      lands HERE); the prompt UI may
                                      take over.
```

The composite return flow through the stages (the D1/D6 reference):

```
engine: MOVE(hand->deck) xN, SHUFFLE_DECK, DRAW xN
state:  each card leaves the hand list + joins the deck list at the
        reported seq; the deck mirror shuffles; the draw pops the
        topmost same-code card back into the hand list
mesh:   phase 1 the leavers fly out of the row (parallel close)
        phase 2 each mesh lands INSIDE the pile at its seq slot
        phase 3 the full pile wiggle - the shuffle READS
        phase 4 the same meshes fly out of the pile into the row
```

### 4.2 State-ahead, presentation-ahead (the temporal model, kept)

The engine state advances through whole batches immediately (S1);
presentation consumes instructions later, cluster by cluster. This
model is RETAINED - but the presentation projection is now a
first-class model for EVERY zone, not a helper for the hand: the
`PresentedDuelState` (rule L3). All layout and position decisions
read the presented state; the authoritative state is consulted only
by gameplay queries and by the drain reconciliation (R4). This
removes rev 1's inconsistency where the hand could represent an
earlier presentation moment while deck / grave represented the
latest engine state.

---

## 5. REBUILD RULES - state & list flow (S / L)

The state layer's list semantics stay EXACTLY as they are (section
2.2 implements the owner's semantics literally). The rebuild changes
what the PLAYBACK consumes:

- **S1 - one source of truth.** The engine is the sole authority.
  The state mutates at APPLY time, whole batch at once (as today).
  No animation ever mutates the state.
  Rev 2: ACCEPT, unchanged.

- **S2 - the owner's list semantics (binding).** For every zone
  operation the client mirror performs the literal engine steps:
  remove from the source list -> insert into the destination list at
  the engine-reported position -> apply the random shuffle when
  MSG_SHUFFLE_DECK arrives (client-side Fisher-Yates; the true
  permutation is unknowable) -> draw = pop the topmost same-code
  card from the deck list and append it to the hand list. This is
  the existing event_apply behavior and it is kept verbatim.
  Rev 2: ACCEPT, unchanged.

- **L1 - the presentation instruction log (NEW, the core of the
  rebuild).** At apply time, while the state still matches this
  event's stream position, every list-flow event emits PRESENTATION
  INSTRUCTIONS alongside the state mutation - built by the same
  code that mutates the state (event_apply), never by the playback.
  Each instruction is a self-contained record:

  ```
  {
    instruction_id : unique, monotonically increasing
    source_event_id: the engine event that produced it
    op             : REMOVE | INSERT | SHUFFLE | REORDER | REVEAL
    cards          : the EXACT Card object references
    side           : which player's zone
    from_slot      : source position / slot
    to_slot        : destination position / slot
    dependencies   : instruction_ids this one must wait for
    status         : PENDING | PREPARING | RUNNING
                     | COMPLETED | SNAPPED | CANCELLED | UNPLAYABLE
  }
  ```

  The unique instruction IDs and the explicit source-event reference
  make it possible to DETECT the rev 1 failure classes directly:
  duplicate instruction consumption, missing instructions, wrong
  execution order, repeated animations, superseded or canceled
  instructions. Exactly-once consumption of this record is rule R1.
  Rev 2: ACCEPT + instruction IDs, source-event references, status
  field added (review decision on L1).

- **L2 - playback consumes instructions only.** Re-deriving
  identity, order, or slots from the live state at play time is
  FORBIDDEN in the rebuilt playback. This deletes the whole
  drift-guess family (slot lookups, the play-time drifted-removal
  resolver, blind pops, index math). Recovery for an instruction
  that cannot be built, aimed, or completed is defined ONLY by the
  fallback table of rule R7 - never by guessing from live state.
  Where an instruction cannot be built at apply time the event is
  marked UNPLAYABLE and the drain reconcile snaps that zone from
  the engine's authoritative lists (the existing resync machinery)
  - a visible teleport at drain instead of a mid-flow
  wrong-object animation.
  Rev 2: ACCEPT + recovery behavior defined via R7 (review decision
  on L2).

- **L3 - PresentedDuelState: the projection folds mechanically, for
  EVERY zone.** `presented_hand.gd` generalizes into a
  **PresentedDuelState** whose zone projections (hand, deck,
  grave, extra, removed, field slots, overlay) are a pure fold of
  CONSUMED instructions: an INSERT that played = a member; a REMOVE
  that played = a departure; a REORDER / SHUFFLE that played = the
  new order; a field-slot INSERT that played = the slot's presented
  occupant. Each zone projection tracks: presented membership,
  presented order, presented positions in fixed-slot zones, cards
  in transit, cards awaiting presentation, and cards whose gameplay
  state has advanced while their visual transition has not
  finished. No parallel bookkeeping that can disagree with what
  played; no zone mixes presented state with authoritative state
  (rev 1 left deck / grave on authoritative lookups - that
  inconsistency is removed). Every layout solve reads the
  PresentedDuelState only (A2 / A8); the drain reconcile compares
  it against the authoritative state (R4).
  Rev 2: EDIT folded in - generalized from hand-only to all zones
  (review decision on L3).

- **L4 - clusters are dependency boundaries, not event runs.** The
  engine's stream order IS the playback order, but three structures
  stay distinct (section 4.1): an EVENT is an engine-originated
  occurrence; a CLUSTER is a collection of presentation operations
  connected by EXPLICIT execution dependencies, with independent
  branches allowed to run in parallel; an ANIMATION GROUP is a set
  of parallel animation tasks inside a cluster. One cluster may
  contain several engine events and several parallel animation
  groups. The directly dependent run (MOVE hand->deck ->
  SHUFFLE_DECK -> DRAW) is ONE cluster with internal dependency
  ordering (rule A3) and may not be split by pacing; two UNRELATED
  operations (for example both players move a card to the grave in
  the same batch) stay separate branches - a cluster only waits for
  operations that genuinely depend on it, and never holds
  unrelated visual activity hostage. The state application of each
  member still happens at its own stage-3 moment (arrivals join /
  leavers drop exactly when their own flight starts - the
  projection rules stay).
  Rev 2: EDIT folded in - clusters defined by dependencies, not by
  consecutive event types (review decision on L4).

- **L6 - THE MESH IS THE LIST (rev 3, D6's binding half).** Every
  list-flow mutation has a MESH-level counterpart bound to the same
  instruction, and the mesh reads THE EVENT's own destination -
  never the card's current (already-advanced) state:
  - a card REMOVED from a hand list flies OUT of the row that
    instant (the row's gap-close runs in parallel - A2);
  - a card INSERTED into a pile list lands INSIDE the pile at its
    engine-reported seq slot, flat, face-down - absorbed; the badge
    ledger releases on its own landing (L5); nothing hovers outside;
  - a card INSERTED into a hand list deals out of its pile into the
    row (the folded turnover if its face is visible);
  - a SHUFFLE re-seats the pile's meshes onto the re-stamped slots
    (the wiggle itself - E1);
  - a DRAW removes from the deck list and adds to the hand list -
    the mesh flies the same trip. The r73 probe caught the violation
    live: a same-batch redrawn leaver's MOVE read card.loc = HAND
    (the batch applied ahead) and flew the mesh to a hand SLOT -
    "stays in hand instead of going to deck"; the flight now
    consumes the event's `to` (the L1 instruction's to_loc/to_seq).
- **L5 - pile badges follow instruction completion.** The
  pile-flight ledger stays as the badge-level application of this
  rule: a destination pile counts the card when its own flight
  lands; the source pile marks at takeoff.
  Rev 2: ACCEPT, unchanged.

---

## 6. REBUILD RULES - animation (A)

- **A1 - four LIST-MOTION primitives, plus a separate effects
  category.** Exactly four primitives may touch list membership or
  order, and every engine message maps to 0..n of them through ONE
  table:
  1. REMOVE-FLIGHT - a card leaves a list/zone (hand out, to deck /
     grave / field / banish / overlay);
  2. INSERT-FLIGHT - a card enters a list/zone (draw, add to hand,
     return to deck top/bottom, summon from hand);
  3. IN-ROW REORDER GLIDE - a member changes slot within the hand;
  4. PILE SHUFFLE - a privacy-respecting pile animation (deck
     wiggle; hand gather-hold-deal).
  No other list-motion primitive may exist. Everything else visual
  is a **presentation effect** - flip, reveal, activation, summon,
  attack, destruction, camera, VFX - an independently tracked,
  separately declared effect that attaches to an instruction, an
  event, or an animation group. Effects never mutate list
  membership or order, never feed the projection, and never gate
  list motion unless explicitly declared blocking (R6). The
  director tracks effects like any animation; the list system stays
  deterministic.
  Rev 2: EDIT folded in - list primitives vs presentation effects
  split into two explicit categories (review decision on A1).

- **E1 - the composite chain's four VISIBLE phases (rev 3, D1/D6).**
  The owner's binding order is the CHOREOGRAPHY, not just the state
  semantics: remove from hand -> move/add to deck (the mesh goes
  INSIDE) -> apply the random shuffling -> then draw. Each phase
  must READ:
  1. the departures cascade out of the row (the parallel close in
     the same instant, A2);
  2. the pile-quiet edge: the shuffle phase starts only when every
     in-flight deck INSERT landed (A3) - each mesh inside the pile;
  3. the shuffle is a REAL, VISIBLE, TRACKED pile animation (the
     FULL wiggle, 0.42 s base, speed-scaled - the 0.08 s stub read
     as nothing and the cards appeared to bounce off the deck);
     registered in CH_BOARD so the barrier and the draw's dependency
     both see it (the old untracked rotation tween could be cut);
  4. the draws wait the wiggle's END (plus a 0.10 s settle beat) and
     fly out of the pile (SH3 holds: the state permutation already
     committed at apply time).
- **A2 - just-in-time displacement (owner's binding rule, D5).**
  The remaining hand cards' re-solve glide and the moving card's
  flight start at the SAME instant, both directions:
  - INSERT into a hand: the row re-solves for the new count the
    instant the arrival's flight starts; every resting card glides
    to its shifted slot in parallel;
  - REMOVE from a hand: the leaver's outbound flight and the row's
    gap-closing glide start in the same instant;
  - a REMOVE group (a burst cascade): ONE close for the whole group,
    scheduled by the group's own last-takeoff dependency (r67's
    semantics), never by a timer;
  - exceptions (the held cases): while a REORDER / SHUFFLE for that
    row is still queued, or while same-row REMOVE members of the
    same cluster have not lifted yet, the row holds its shape - and
    the hold releases at the FIRST flight of the next operation on
    that row, never on a timer.
  Every layout solve reads the PRESENTED state (L3), never the
  authoritative state, and classifies each card as RESTING /
  INCOMING / OUTGOING / SHUFFLE-HELD: an incoming card is never
  counted twice; an outgoing card never occupies a resting slot.
  Rev 2: ACCEPT + projection-only solves + the card-class table
  added (review decisions on A2).

- **A3 - dependency ordering, not timers.** Every animation
  operation DECLARES its dependencies and completion conditions:

  ```
  draw card:
      requires       : [deck_shuffle_completed]
      starts         : [card_flight, hand_displacement]
      completes_when : [card_flight_completed,
                        hand_displacement_completed]
  ```

  Instructions start when their dependencies end, through the
  director's completion payloads:
  - a SHUFFLE of a pile starts when every in-flight INSERT into that
    pile has landed (or at once if none);
  - a DRAW from a shuffled deck starts when the shuffle completes -
    the engine stream itself is the order; the dependency edge makes
    it seamless;
  - a resolve move (field -> grave/banish after a chain) keeps the
    r53/r55 rule: it waits the embedded effect animation, then a
    0.35 s resolve beat.
  What is forbidden: ARBITRARY SLEEPS USED AS SYNCHRONIZATION
  between dependent operations. An explicit, declared delay is legal
  when it is an intentional presentation beat (P1's beat table) -
  the resolve beat above, or a short activation hold. Tween
  completion and dependency completion are the only synchronization
  mechanisms between dependent operations.
  Rev 2: ACCEPT + explicit dependency declarations + the
  sleep-vs-beat distinction folded in (review decision on A3).

- **A4 - one director, one completion vocabulary (kept, extended).**
  The r66-r69 tween director is reused without rebuild: channels,
  claims, exactly-once payloads, watchdog, snap/skip, speed scaling.
  It is the ONE registry; the rebuild only changes WHAT registers
  into it. Rev 2 addition: every tracked task resolves through ONE
  completion result vocabulary -

  ```
  COMPLETED    natural finish; final visual state applied
  SNAPPED       skip / watchdog / claim replacement; final state
               applied instantly
  CANCELLED     explicitly canceled; defined fallback state applied
               (R3)
  SUPERSEDED    a same-slot re-claim won; final state applied,
               payload swallowed (the double-fire fix)
  OWNER_LOST    the owner was freed; the payload still fires; view
               state resolved by R7
  FAILED        unexpected error; fallback state + report (R7)
  ```

  A waiting sequence learns exactly two things: that the task
  finished, and whether its final visual state was applied. (The
  current FINISH / SNAP / LOST / SUPERSEDE modes map onto this
  vocabulary; CANCELLED and FAILED become explicit outcomes.)
  Rev 2: ACCEPT + the uniform completion results added (review
  decision on A4).

- **A5 - flight geometry (kept).** Bezier arcs, the folded turnover
  (reveal rides the deal flight, completes before the container's
  edge), the slerp-to-destination-pose transition rule, the deferred
  face-off blackout rule, the speed scaling at the two chokepoints -
  all carried over from the current card view. Working geometry is
  not rebuilt for its own sake.
  Rev 2: ACCEPT, unchanged.

- **A6 - view lifecycle: three lifetimes, explicit ownership.** A
  card has a MODEL lifetime (the state's Card object - state
  business, never touched by playback), a VIEW lifetime (the 3D
  card view), and a TASK lifetime (an animation task). They are not
  identical: a card can leave a zone logically while its view is
  still flying to another zone. A view is created at its card's
  first instruction; while ANY animation task holds a reference,
  the view is not freed (explicitly owned / reference-counted by
  the task); it is released only at the drain reconcile or by a
  superseding instruction with release-capture. Never freed
  mid-flight; a freed view's promises still drain (kept).
  Rev 2: EDIT folded in - model / view / task lifetime split +
  explicit task ownership (review decision on A6).

- **A7 - the instant path runs the sequence, minus the durations.**
  Playback speed factor 0 (Instant) and fast-forward replays do NOT
  bypass anything: every state transition, every instruction
  consumption, every dependency edge executes in the exact
  Normal-speed order - each step simply lands immediately at its
  recorded end state, beats vanish, the state stays exact. The
  sequence is never skipped; only the durations are eliminated.
  Rev 2: ACCEPT + "never bypass the sequence" made explicit
  (review decision on A7).

- **A8 - one row solver, a PURE calculation.** A single function

  ```
  solve_row(side, presented_members, incoming, outgoing,
            selected, layout_parameters) -> target_transforms
  ```

  computes every resting slot from the presented membership (L3).
  It starts NO tweens and touches no views - it returns target
  transforms, and the animation controller decides how to reach
  them. Every caller (insert, remove, reorder, drain, resize) goes
  through it; it is idempotent (repeated calls are visual no-ops -
  the anti-loop guarantee).
  Rev 2: ACCEPT + pure-function form (targets out, no side
  effects) per review decision on A8.

- **A9 - no client-synthesized motion.** Beyond the four primitives
  the client may not invent list motion. Anything that visually
  regroups, reorders or reshuffles a row without an engine message
  behind it is a defect by definition (the mechanical half of D4).
  One nuance, made explicit: ordinary layout displacement caused by
  a legitimate insertion or removal (A2) is NOT an independent
  shuffle - it is the necessary consequence of the list operation,
  and never counts as, or triggers, a shuffle.
  Rev 2: ACCEPT + the displacement-is-not-a-shuffle nuance (review
  decision on A9).

---

## 7. REBUILD RULES - shuffle (SH)

- **SH1 - ocgapi-commanded only (owner's rule, D4).** The hand
  resort animation plays ONLY for MSG_SHUFFLE_HAND. There is no
  shuffle - full or partial - because a card was revealed, a card
  was summoned, a confirm was shown, the hand resized, a batch
  finished, or a state reconciliation occurred. A legitimate layout
  adjustment (A2 / A9) is not a shuffle. The drain reconcile must
  land cards on their solved slots without a visible regroup
  (idempotent solver, A8).
  Rev 2: ACCEPT; the non-trigger list expanded (review decision on
  SH1).

- **SH2 - shuffle-run coalescing by dependency, across batch
  seams.** All MSG_SHUFFLE_HAND of one side collapse to the LAST
  one (the engine's final permutation); intermediate ones adopt the
  order silently (stage-3 only). WHEN they may coalesce is decided
  by the presentation chain - not by a time window and not by batch
  boundaries:
  - consecutive same-side SHUFFLE instructions coalesce when no
    intervening instruction DEPENDS on the intermediate order;
  - if an intervening instruction does depend on the intermediate
    order, the shuffle must be presented before it;
  - a message-batch seam NEVER terminates a logical run (rule R5) -
    the queue draining between two batches of one run no longer
    fires a second resort.
  Rev 2: EDIT folded in - dependency + privacy semantics replace
  time-window and batch scoping (review decision on SH2).

- **SH3 - deck shuffle: state commits before the draw resolves.**
  State: client-side Fisher-Yates (S2). Visual: the pile wiggle
  only - no per-card flights (the deck is face-down; per-card
  motion would leak the permutation). The logical permutation is
  COMMITTED in the state before any subsequent draw resolves, even
  when the wiggle is shortened or skipped; the visual animation
  never determines the actual card order. If a DRAW follows in the
  same cluster, the wiggle may shorten (a short wiggle is kept -
  the shuffle is game-relevant information: Q4), but the ordering
  comes from the A3 dependency edge, never from the animation
  length.
  Rev 2: ACCEPT + commit-before-resolve made explicit (review
  decision on SH3).

- **SH4 - hand shuffle choreography, with per-category handling.**
  Gather-to-center -> hold -> deal-by-order stays (privacy). The
  gather never steals a card whose REMOVE flight is already in the
  air (leavers keep their course). Card handling per category:

  | Card category | Behavior |
  | --- | --- |
  | RESTING | joins the gather |
  | INCOMING | finishes its current insertion (append-edge, Q6) or joins the gather - only if an explicit dependency says so |
  | OUTGOING | continues its departure; never captured back |
  | SELECTED | selection is cleared or transferred per the interaction policy when the gather starts |

  Rev 2: ACCEPT + the category table added (review decision on
  SH4).

- **SH5 - the privacy resort choreography, REDEFINED (rev 3, D11).
  The owner's spec: "hand cards all move horizontal STRAIGHT to the
  center of the hand container, cards changing their orders then each
  goes to its place by its order, animation for once." The old
  staggered gather + per-card z-step stack LET A VIEWER TRACK A
  FACE-DOWN CARD from its slot into the pile and back. The new
  choreography:
  - the GATHER: every presented card glides STRAIGHT (horizontal,
    arc 0) SIMULTANEOUSLY - one delay, one span (0.28 s base), no
    per-card stagger - to the row's EXACT center: a single
    indistinguishable stack (microscopic per-card Y offsets, 1.2 mm,
    invisible at any camera angle);
  - the ORDER CHANGES under the stack (the projection adopted the
    engine's permutation at stage 3);
  - the DEAL: each card flies out of the identical stack to its
    NEW-ORDER slot, lightly staggered for readability - untrackable
    because every card starts from the same place;
  - ONE animation: the run coalesce (SH2) + the idempotent solver
    guarantee no second wave (A8/A9 stay).
  Privacy applies where the hand is HIDDEN from the viewer; the
    local face-up side keeps the Q5 light glide (its identity is
    public anyway).
- **SH6 - add -> reveal -> confirm -> THEN the shuffle (rev 3,
  D12).** While a MSG_CONFIRM_CARDS (a reveal of side p's hand cards)
  is QUEUED or PLAYING, the row's displacement holds: an arrival
  lands at the append edge, no solve / settle / layout pass regroups
  the row, and the presented shape stays until the reveal's OK - the
  regroup lands through the drain settle AFTER the confirmation.
  Implementation: per-side confirm-pending markers (refreshed at
  every enqueue, pop AND lifecycle end), consulted by every
  held-shape check (the arrival's landing, the settle gate, the
  generic layout pass).

---

## 8. REBUILD RULES - pacing (P)

- **P1 - three kinds of time, never mixed.** Pacing separates:

  | Type | Purpose |
  | --- | --- |
  | animation duration | actual card movement and visual effects |
  | dependency wait | waiting for another operation (A3) |
  | reading beat | an INTENTIONAL, declared pause for readability |

  A beat is optional presentation time, never a synchronization
  mechanism. Beats attach to CLUSTERS (a small beat AFTER the
  cluster's barrier, not per single event) and are compressible
  under backlog (P2). Values live in the tunables register (section
  14) and are PROVISIONAL - tuned in owner rounds. Example, spell
  activation: animation 0.45 s; dependency wait: until the
  activation completes; reading beat: 0.10 s.
  Rev 2: EDIT folded in - duration / wait / beat separation; values
  moved to the tunables register (review decisions on P1 and Q1).

- **P2 - workload-aware backlog catch-up (replaces the r71 valve).**
  Backlog is measured by WORKLOAD, not event count alone: pending
  cluster count, estimated remaining presentation duration, age of
  the oldest unpresented event, and whether board activity is
  currently visible. A queue of two complex events can engage
  catch-up; a queue of four trivial ones may not - hence
  workload, not count. When catch-up engages it compresses ONLY
  disposable time: reading beats, decorative delays, nonessential
  transition holds, repeated banners. It NEVER shortens essential
  card movements, dependency edges, or ordering. The barrier still
  serializes each cluster's own group.
  Acceptance bound (rev 2 wording): **while pending presentation
  work exists and is ELIGIBLE to execute, no unintended idle
  interval may exceed ~0.3 s at Normal speed**, measured by the
  headless probe. Legitimate pauses - waiting for user input,
  declared cinematic holds - are excluded by definition.
  Rev 2: EDIT folded in - workload metrics + the tightened
  dead-time criterion (review decision on P2).

- **P3 - the barrier stays authoritative - for dependencies.** The
  owner's central rule is kept: within one dependency-ordered chain,
  the next operation starts only after the current operation's
  animations completed. Three completion granularities are
  distinguished: individual TASK completion, CLUSTER completion,
  SEQUENCE completion. Clusters are formed by DIRECT dependency
  (L4); INDEPENDENT branches overlap - two unrelated moves
  (different sides / zones) run in parallel and the queue advances
  both promptly; neither waits for the other's barrier.
  Rev 2: ACCEPT + independent-branch overlap made explicit (review
  decision on P3).

- **P4 - speed gears scale everything, including live changes.**
  Instant / Fast / Normal / Slow = 0 / 0.55 / 1 / 1.6 scale every
  flight, delay and beat through the director (kept). Replays: 1x
  uses the same gears; fast-forward uses the instant path. Speed
  changes DURING an active animation have defined behavior: a gear
  change among Normal / Fast / Slow rescales the REMAINING duration
  in place (an animation never restarts from its original
  position); any gear -> Instant snaps every active task to its
  final state and reports completion (A4's SNAPPED path).
  Rev 2: ACCEPT + live speed-change behavior defined (review
  decision on P4).

- **P5 - THE ONE SPEED VALUE (rev 3, D10).** The Instant / Fast /
  Normal / Slow list is GONE. The duel settings carry a single
  "Animation speed" MULTIPLIER (the slider: 0.25x .. 3.00x; 1.0 =
  Normal) and EVERY animation scales by it - card flights, deals,
  resort waves, flips, pile wiggles, the EMBEDDED effect / summon
  animations (previously real-time-only, each freezing the board
  1.3-1.5 s), the banners, the reading beats, the gates. The
  duration factor = 1 / speed; a legacy stored int index migrates
  to the nearest multiplier once. Speed >= 200x is the instant /
  fast-forward path (the headless probes and replay fast-forward;
  the slider never reaches it). Live gear changes rescale the
  remaining durations in place (P4, kept).
- **P6 - backlog compresses the echo wait too (rev 3, D1's
  starvation half).** The embedded effect animation is a
  PRESENTATION overlay (R6), not a dependency: while the workload
  catch-up is engaged (P2), an echo wait clamps to 0.45 s (scaled)
  - a deep queue must not starve behind several 1.4 s echoes in a
  row (the r71 probe measured a 12 s frozen span from exactly
  this). The echo ITSELF now scales with the one speed value (P5),
  so the normal case stays short; the resolve beat floor survives.

---

## 9. REBUILD RULES - textures (T)

- **T1 - prewarm early, gate per card.** At ENQUEUE time, every
  card named by the batch (BOTH sides - not just the perspective
  side) requests its texture; the duel-start texture gate (r47)
  stays. But texture readiness is a PER-CARD dependency of that
  card's own visual task (A3) - NOT a batch-blocking gate: a ready
  card begins its flight; a not-yet-ready card begins with the
  themed cover fallback bound (T2) and swaps when the art lands;
  ONLY when the artwork is essential to the moment itself - a
  REVEAL whose meaning is the face - does that specific instruction
  wait for the real texture. No unrelated texture download can
  hold the presentation sequence hostage.
  Rev 2: EDIT folded in - per-card resource dependencies + fallback
  instead of full-batch blocking (review decision on T1).

- **T2 - never an unbound material.** A face quad renders only with
  a bound texture (art or cover); the fallback is ALWAYS a valid
  themed card cover or another intentional placeholder - never an
  unbound material. The blocking fetch covers the
  perspective-critical moments.
  Rev 2: ACCEPT, wording tightened (review decision on T2).

- **T3 - face visibility changes only at the three sanctioned
  moments:** takeoff (turn ON), landing (turn OFF, deferred - the
  blackout rule), or a REVEAL instruction. Any path that would cull
  both quads mid-pose is a defect. Visibility transitions are
  IDEMPOTENT: applying the same visibility operation twice yields
  no black frame and no invalid intermediate pose. Acceptance: zero
  black quads across the probe suite (V2 / V4).
  Rev 2: ACCEPT + idempotence requirement added (review decision on
  T3).

- **T4 - the perspective swing re-faces EVERY hand card (rev 3,
  D8).** A self-mode view switch must refresh the face + rotation
  state of BOTH rows' hand cards - the laid pass, the held/riding
  rows AND (safely) flying cards: turning a face ON is always safe
  (T3); turning one OFF defers to the flight's completion. The
  swing previously only re-laid the rows - a held row (queued
  departures / an active group / a queued shuffle or confirm -
  exactly the state during a mid-flow select prompt) kept the
  previously-far side's cards COVERED toward the new viewer: the
  "current player's card textures black out on view switch"
  report.

---

## 10. REBUILD RULES - robustness & ownership (R, NEW in rev 2)

These rules address failure cases that could otherwise survive the
rebuild. They are requirements, not suggestions.

- **R1 - exactly-once instruction consumption.** Every instruction
  carries its ID, source event, dependencies and status (L1). It
  advances PENDING -> PREPARING -> RUNNING -> exactly ONE terminal
  status (COMPLETED / SNAPPED / CANCELLED / UNPLAYABLE). An
  instruction never executes twice - not on a re-received event
  batch, not during a recovery operation, not across a batch seam
  (R5). At any moment the log can answer: which instructions ran,
  which are pending, which were superseded / canceled / unplayable,
  and whether any expected instruction is missing.

- **R2 - explicit animation ownership per property.** No two
  controllers animate the same property at the same time without an
  explicit composition rule:

  | Property | Owner |
  | --- | --- |
  | card world position | flight controller |
  | hand slot position | hand layout controller |
  | selection offset | card presentation controller |
  | card visibility | card presentation controller |
  | material readiness | resource controller |

  The director's per-object claim key is the enforcement
  mechanism: a claim IS the ownership token, and claims may only be
  taken over through A4's SUPERSEDED path.

- **R3 - cancellation is a first-class outcome.** For every
  cancellation (skip, snap, supersede, owner loss, failure):
  1. the task reports its final outcome (A4's vocabulary);
  2. the affected card reaches a DEFINED visual state (R7's
     fallback table - never an undefined pose);
  3. the completion barrier receives the result;
  4. the sequence continues or enters recovery;
  5. no waiting task remains indefinitely - a killed tween never
     leaves an event waiting for a signal that will never arrive.
     The watchdog remains the last-resort guarantee.

- **R4 - deterministic, invisible reconciliation.** The drain
  reconcile is a SAFETY NET, not an ordinary step of presentation.
  It: compares the PresentedDuelState against the authoritative
  state; detects missing, duplicated or misplaced cards; snaps ONLY
  what normal instructions could not recover; and REPORTS every
  correction (counted by the probes, V2 / V4). It must never create
  a visible shuffle or regroup (A8's idempotent solver guarantees
  the no-op case).

- **R5 - batching must not change presentation semantics.** The
  logical instruction stream is a function of the ENGINE event
  stream only. The same events arriving in one batch, two batches,
  or several smaller batches produce the same instructions in the
  same order, the same final card identities, and the same terminal
  presentation state; only explicitly permitted timing (backlog
  pacing, resource readiness) may differ. Batch boundaries are
  transport details - never gameplay or presentation boundaries.
  Enforced by V4's batch-partition invariance probe.

- **R6 - blocking vs nonblocking effects.** A presentation effect
  (A1) declares whether it holds the sequence:

  | Operation | Suggested behavior |
  | --- | --- |
  | card leaving a hand | blocking |
  | card entering a hand | blocking |
  | deck shuffle before a draw | blocking |
  | required reveal | blocking |
  | essential summon presentation | blocking |
  | decorative particles | usually nonblocking |
  | background ambience | nonblocking |
  | camera flourish | configurable |

  A nonblocking effect is still tracked and cleaned up by the
  director - it simply does not gate the next dependent operation.
  Cosmetic effects never delay the duel.

- **R7 - every failure has a defined fallback.**

  | Failure | Fallback |
  | --- | --- |
  | missing card view | recreate the view from the exact card reference in the instruction |
  | texture unavailable | themed cover fallback (T1 / T2) |
  | tween owner freed | complete the task with a recovery outcome (OWNER_LOST); promises drain |
  | invalid instruction | mark UNPLAYABLE and reconcile at drain |
  | animation timeout | snap to the defined final transform |
  | missing destination | recover from the authoritative state |

  No failure may leave the sequence scheduler wedged; every
  fallback maps to an A4 completion result so waiters always
  resolve.

- **R8 - the barrier NEVER LEAKS (rev 3, D7).** The old hard budget
  (5 s + extra) could silently EXPIRE while cards of the group were
  still mid-tween - the next event started on top of them ("the
  spell/trap grave move started after the FIRST card finished,
  before the others"). The barrier now:
  1. RENEWS its stall budget on every task COMPLETION (a liveness
     signature over all barrier surfaces - the director channels,
     the per-card flights, the hand ledger groups);
  2. the budget only runs out when NOTHING completed for the whole
     stall window (6 s + extra, scaled) - a genuinely wedged group;
  3. on expiry it SNAPS the group (every in-flight member lands on
     its recorded final state, every ledger drains, the
     instructions complete SNAPPED) - the lifecycle still ends
     exact: never a silent leak, never a hang.

---

## 11. Migration map (what is kept / rebuilt / new)

| File | Disposition |
| --- | --- |
| `gdscripts/duel/DuelDriver.gd`, `gdscripts/duel/DuelMessages.gd` | KEPT as-is |
| `gdscripts/duel/state/event_apply.gd` (state mutations) | KEPT; ADDS the instruction emission (L1) alongside each mutation |
| `gdscripts/duel/state/event_apply.gd` drift machinery (resolver / in-place repair) | STATE-level only (kept there); removed from playback paths (L2) in phase 7 |
| `gdscripts/duel/anim/duel_tween_director.gd` | KEPT; ADDS the uniform completion vocabulary (A4) |
| `gdscripts/duel/duel_card_view.gd` (flight core, chokepoints, folded turnover) | KEPT (A5) |
| `gdscripts/duel/view3d/reveal.gd`, `pile_badges.gd`, `camera_rig.gd`, `field_builder.gd` | KEPT |
| `gdscripts/duel/sequence/duel_sequence_controller.gd` | REBUILT -> the DEPENDENCY SCHEDULER (clusters, parallel groups, barriers, cancellation - L4 / A3 / P3 / R3) |
| `gdscripts/duel/sequence/presented_hand.gd` | REBUILT -> PresentedHand: one zone projection inside the NEW PresentedDuelState (L3) |
| `gdscripts/duel/scene/event_players.gd` | REBUILT -> the instruction -> primitive / effect dispatch table (A1) + blocking declarations (R6) + beats (P1) |
| `gdscripts/duel/view3d/board_sync.gd` (`animate_draw` / `animate_move`) | REBUILT -> the four primitive emitters |
| `gdscripts/duel/view3d/hand_animator.gd` | REBUILT -> the animation controller driving the PURE row solver (A8) + the two ledgers (kept semantics) + the resort (SH4) |
| `gdscripts/duel/scene/timeline.gd` (pacing loop) | REBUILT -> cluster pump + workload catch-up (P2) |
| NEW: `gdscripts/duel/state/presentation_log.gd` | the instruction builder + log + status machine (L1 / L2 / R1) |
| NEW: `gdscripts/duel/state/presented_duel_state.gd` | the all-zone presented projections + drain comparison (L3 / R4) |
| NEW: `gdscripts/duel/anim/primitives.gd` | the four list-motion primitives + the message -> primitive mapping table (A1) |

### 11.1 Establishment order (rev 2, re-sequenced per review)

1. **Presentation instruction model.** Create the instruction
   schema, IDs, identity references and operation types
   (`presentation_log.gd`). Verify that real engine batches
   generate exact instructions. Log-only: nothing visual changes.
2. **Presented state projection.** Implement the mechanical fold
   for all relevant zones (`presented_duel_state.gd`). Verify the
   projection reconstructs the engine stream correctly. Still no
   visual change.
3. **Animation primitives.** Implement the four list-motion
   primitives and their completion reporting (`primitives.gd`).
4. **Dependency scheduler.** Build the cluster scheduler, parallel
   groups, completion barriers and cancellation handling (rebuild
   of the sequence controller).
5. **Hand layout solver.** Integrate just-in-time displacement and
   the shuffle choreography (rebuild of the hand animator on the
   pure solver).
6. **Pacing and texture readiness.** Add workload backlog
   handling, beats, speed gears and per-card resource dependencies
   (rebuild of the timeline pump).
7. **Drain reconciliation and verification.** Remove the legacy
   guess paths from playback (L2), run all composite-flow tests and
   the complete regression suite.

Rationale (review): the animation system is never built around an
unverified presentation model - otherwise we would recreate the
current situation where every subsystem works individually but their
interactions are unpredictable. Each phase keeps
`tests/all_scripts_check.gd` green headless before any zip (V1);
the legacy paths stay as working fallbacks until the phase that
replaces them is proven, and are only deleted in phase 7.

---

## 12. Design decisions on the seven open questions (rev 2)

Rev 1 left seven questions open (Q1-Q7). The review returned a
decision on each; they are now part of the rules:

- **Q1 - beat table -> DECIDED: provisional, cluster-level,
  compressible.** The values are NOT final specification; they are
  tunable defaults (section 14), attached to clusters (P1) and
  compressed under backlog (P2). Final numbers are tuned in owner
  rounds with measured data.

- **Q2 - backlog threshold -> DECIDED: workload, not event count.**
  The catch-up trigger is the workload metric set of P2 (pending
  cluster count, estimated remaining duration, oldest unpresented
  event age, visible board activity). Proposed initial trigger
  values are in section 14, marked provisional.

- **Q3 - composite wall-clock target -> DECIDED: accept WITH
  CONDITION.** The <= 3.0 s at Normal speed benchmark stays, as a
  benchmark of the ENTIRE composite flow
  hand -> deck -> shuffle -> draw -> hand, measured by:
  total presentation duration; time between first departure and
  final arrival; longest unintended idle interval; card identity
  round-trip; number of animation cancellations; number of
  reconciliation corrections. CONDITION: correct card identity and
  ordering are NEVER sacrificed to satisfy the three-second target.

- **Q4 - deck wiggle before an immediate draw -> DECIDED: keep the
  short wiggle.** The shuffle is game-relevant information; the
  state permutation commits before the draw resolves regardless
  (SH3). Normal 0.15 s, shortened-before-draw variant in the
  tunables register.

- **Q5 - local hand privacy resort -> DECIDED: light reorder glide
  locally, full gather -> hold -> deal for the opponent.** The
  local hand is already face-up to the viewer; a full resort reads
  as a spurious shuffle (the visible half of D4). CONDITION: the
  local glide must still FOLLOW the engine-provided permutation -
  it must never invent a new order.

- **Q6 - held-case landings -> DECIDED: keep append-edge landing.**
  Arrivals during a queued shuffle keep the append-edge landing;
  the dependency is now explicit in the SH4 category table
  (INCOMING row).

- **Q7 - move-burst stagger -> DECIDED: keep, bounded and
  backlog-aware.** The r67 cascade stagger stays; hard clamp
  [0.0, 2.0] s, configurable, and compressed by the P2 backlog
  system. Values in section 14.

---

## 13. Verification plan (V)

- **V1 - the iron rule stays.** Every rebuild round ends with
  `godot --headless --path . -s tests/all_scripts_check.gd` fully
  green on the EXACT tree to be zipped; no zip before that.

- **V2 - real-script composite probes (permanent).** A headless
  live-duel probe that activates REAL ProjectIgnis Lua scripts
  (fetched per GET-SCRIPTS.md) for the composite flow class - e.g.
  Thunder Dragon (discard -> deck -> draw the same code back), a
  searcher that returns itself to the deck and re-draws, Pot of
  Greed (plain multi-draw), Reckless Greed - asserting at every
  step:
  - the state lists are exact (hand count, deck count, the SAME
    Card object that left the hand is the one that returns -
    identity round-trip);
  - every presentation instruction was consumed exactly once
    (R1); none unplayable unless flagged and reconciled;
  - no director entry wedges; every ledger drains;
  - no view ever renders with an unbound material (black quad
    sweep);
  - the Q3 wall-clock bound, measured with Q3's metric set.

- **V3 - the owner's live checklist mapped rule-by-rule.** Each
  owner report class (D1-D5) gets a standing reproduction card; a
  round is done when its rules pass headless AND the owner's live
  test reads right.

- **V4 - temporal correctness suite (NEW in rev 2, headless).**
  Final-state assertions are not enough; the suite also verifies
  TEMPORAL correctness:

  | Test | What it verifies |
  | --- | --- |
  | identity round-trip | the same card object leaves and returns |
  | instruction ordering | no instruction executes before its dependencies |
  | parallel completion | an event waits for every required task |
  | batch seam | splitting an event stream does not change results (R5) |
  | duplicate IDs | same-code cards remain correctly identified |
  | shuffle privacy | no opponent-hand permutation leak; no local full resort (Q5) |
  | just-in-time displacement | hand moves simultaneously with arrivals / departures |
  | cancellation | no barrier or tween-registry leaks; zero RUNNING instructions and zero pending waiters after playback |
  | instant playback | same final state and order as Normal, without visual durations (A7) |
  | speed changes | animations stay consistent through live gear changes (P4) |
  | texture readiness | zero unbound or black card faces (T1-T3) |
  | reconciliation | no visible regrouping; corrections counted (R4) |
  | backlog | no unintended dead-time spans beyond the P2 bound |

  **Special test 1 - randomized execution timing.** Run the same
  composite flow with deliberately varied animation durations
  (e.g. card A flight 0.20 s, card B flight 0.75 s, card C flight
  0.40 s, hand layout 0.55 s), repeated over N seeded permutations.
  The next dependent operation must wait for the LONGEST required
  task. This catches race conditions that stay hidden when every
  tween happens to have the same duration.

  **Special test 2 - batch partition invariance.** Take one
  recorded engine event stream and replay it under three different
  batch partitionings:

  ```
  Run A: [ MOVE, SHUFFLE, DRAW ]
  Run B: [ MOVE ] [ SHUFFLE, DRAW ]
  Run C: [ MOVE, SHUFFLE ] [ DRAW ]
  ```

  The resulting presentation instructions and final card
  identities must be equivalent; visual timing may differ only
  where explicitly permitted (P2 backlog pacing, T1 resource
  readiness). This is the executable form of R5.

---

## 14. Tunables register (all values PROVISIONAL - tuned in owner rounds)

One table the code reads; changing a value must not change any
rule above.

| Tunable | Initial value | Governs |
| --- | --- | --- |
| cluster beat: turn banner | 0.90 s | P1 |
| cluster beat: phase banner | 0.45 s | P1 |
| cluster beat: draw cluster | 0.08 s | P1 |
| cluster beat: move cluster | 0.08 s | P1 |
| cluster beat: summon | 0.20 s | P1 |
| cluster beat: attack | 0.55 s | P1 |
| cluster beat: battle | 0.35 s | P1 |
| cluster beat: shuffle cluster | 0.10 s | P1 |
| cluster beat: default | 0.04 s | P1 |
| resolve beat (field -> grave after chain) | 0.35 s (r53/r55, kept) | A3 / P1 |
| deck wiggle | 0.15 s; shortened-before-draw variant 0.08 s | SH3 / Q4 |
| move-burst stagger | per-card, hard clamp [0.0, 2.0] s, backlog-compressed | Q7 |
| backlog catch-up trigger (proposed) | pending_clusters >= 3 OR estimated_remaining >= 2.5 s OR oldest_event_age >= 1.5 s | P2 |
| beat floor under catch-up | 0.02 s | P2 |
| dead-time bound (Normal speed) | 0.30 s unintended idle | P2 / Q3 |
| composite flow benchmark | <= 3.0 s at Normal | Q3 |
| barrier hard bound | 5 s + burst span, speed-scaled (kept) | P3 |
| watchdog | 4.5 s + tween's planned span (kept) | A4 / R3 |
| speed gears | Instant / Fast / Normal / Slow = 0 / 0.55 / 1 / 1.6 (kept) | P4 |

The backlog trigger values are first proposals - they are to be
calibrated with the V4 backlog probe's measurements in the first
owner round, then fixed here.

---

## 15. Rev 2 change log (rev 1 -> rev 2, per the review's approval matrix)

| Rule | Review verdict | Change folded into rev 2 |
| --- | --- | --- |
| S1 | ACCEPT | none |
| S2 | ACCEPT | none |
| L1 | ACCEPT + edits | instruction IDs, source-event references, dependencies + status fields (with R1) |
| L2 | ACCEPT + edits | recovery behavior defined via R7's fallback table |
| L3 | EDIT | generalized to PresentedDuelState - projections for ALL zones |
| L4 | EDIT | clusters defined by explicit execution dependencies; events / clusters / animation groups distinguished; independent branches parallel |
| L5 | ACCEPT | none |
| A1 | EDIT | list-motion primitives separated from the presentation-effects category (effects tracked independently, blocking per R6) |
| A2 | ACCEPT + edits | every solve reads the presented projection; resting / incoming / outgoing / shuffle-held classification |
| A3 | ACCEPT + edits | declared requires / starts / completes_when; sleep-as-sync forbidden, intentional declared beats allowed |
| A4 | ACCEPT + edits | uniform completion vocabulary (COMPLETED / SNAPPED / CANCELLED / SUPERSEDED / OWNER_LOST / FAILED) |
| A5 | ACCEPT | none |
| A6 | EDIT | card model / card view / animation task lifetimes split; explicit task ownership of views |
| A7 | ACCEPT | "runs the sequence, minus the durations" wording; never bypasses the sequence |
| A8 | ACCEPT + edits | pure calculation: solve_row(...) -> target_transforms; controller drives |
| A9 | ACCEPT | layout displacement from a legitimate insert/remove is not an independent shuffle |
| SH1 | ACCEPT | non-trigger list expanded (resize, batch end, reconciliation) |
| SH2 | EDIT | coalescing decided by presentation-chain dependencies + privacy semantics; batch seams never end a run (R5) |
| SH3 | ACCEPT + edits | permutation committed before the draw resolves; visual never determines order |
| SH4 | ACCEPT + edits | per-category handling table (resting / incoming / outgoing / selected) |
| P1 | EDIT | three kinds of time (duration / dependency wait / beat); beats cluster-level, provisional values in section 14 |
| P2 | EDIT | workload-aware backlog (clusters, remaining duration, oldest event age, board activity); compress disposable time only; dead-time criterion tightened ("eligible to execute") |
| P3 | ACCEPT + edits | independent branches overlap; task / cluster / sequence completion distinguished |
| P4 | ACCEPT + edits | live speed changes defined: rescale remaining duration; -> Instant snaps and reports completion |
| T1 | EDIT | prewarm early but readiness is a per-card dependency; cover fallback; essential-reveal waits |
| T2 | ACCEPT | none (wording tightened) |
| T3 | ACCEPT | visibility transitions idempotent |

New in rev 2 (no rev 1 counterpart): section 4 (the three-stream
architecture with the instruction system as foundation), R1-R7,
the re-sequenced 7-phase establishment order, Q1-Q7 resolved into
decisions, the V4 temporal suite with randomized-timing and
batch-partition probes, the tunables register, and this change
log.

## 16. Rev 3 change log (rev 2 -> rev 3, round 73)

| Rule | Origin | Change folded into rev 3 |
| --- | --- | --- |
| D6/L6 | the owner's report 1 | the mesh IS the list: the flight consumes the EVENT's destination (a same-batch redrawn leaver flew to a hand slot before - "stays in hand") |
| E1 | the owner's report 1 | the chain's four visible phases; the FULL tracked wiggle (the 0.08 s stub is gone); the draws wait the wiggle's end |
| R8 | the owner's report 2 | the barrier renews on progress and snaps on a true stall - it can never leak a half-finished group into the next event |
| T4 | the owner's report 3 | the perspective swing re-faces every hand card (the held rows included) - the self-mode blackout |
| D9/4.5 | the owner's report 4 | THE ORDER OF PLAY - the canonical stages 0-8 (events, resolving, tween animation) |
| P5 | the owner's report 5 | THE ONE SPEED VALUE - the gear list is removed; a single multiplier scales every animation (the embedded echoes included) |
| SH5 | the owner's report 6 | the privacy resort: simultaneous straight horizontal gather to ONE indistinguishable center stack, order change under it, deal by order - untrackable face-down |
| SH6 | the owner's report 7 | add -> reveal -> confirm -> the regroup; the queued/playing confirm holds every row solve |
| P6 | r71's measurement | the backlog catch-up compresses the echo waits (the 12 s frozen span) |

Verification (rev 3): the iron gate 185/185 + zero script errors;
tests/r73_check.gd/.tscn 22/22 (the chain's four phases with the
mesh-inside-the-pile and wiggle-then-draw edges, the burst barrier,
T4's swing re-face, P5's factor plumbing and scaled flight, SH5's
single stack, SH6's held row, the log integrity); regressions r72
16/16, r69 29/29, r55 19/19, format 520/520, the r70 INSTANT and
r71 NORMAL real-engine probes (STAYS-IN-HAND none, FAR STUCK none,
zero retries).
