# The presentation pipeline: the general flow & the order of tween application

**Status: binding reference, distilled from the round history.** This file is
the SHORT canonical map of how a duel event becomes state, then presentation
instructions, then ORDERED tween animations on the 3D card meshes — for one
card and for a bunch of cards. The full law is
[ANIMATION-SPEC.md](ANIMATION-SPEC.md) (rev 3); this file exists because the
owner's feedback history (the round transcripts archived under `docs/`,
rounds 18–23) shows the SAME defect families returning every time any part of
this pipeline was left unspecified. Read this file before touching any tween,
list, shuffle, or mesh-transition code. If code and this file disagree, the
code is wrong.

---

## 1. What the round history taught (the analysis)

Across the owner's feedback rounds, eight distinct defect families recur.
Every one of them was eventually traced to ONE architectural mistake, not to
a bad tween configuration. The mapping below is the reason the pipeline in
sections 2–7 has its current shape:

| # | The family (as the owner reported it) | Root cause found | The rule that forbids it |
| --- | --- | --- | --- |
| 1 | "cards returned to deck stay in hand instead of going to deck and return" / "the drawn card appears in hand BEFORE the draw animation" / "hand-to-spell cards looped the resort 2–4 times" | playback RE-DERIVED identity, slot and route from the live state — which had ALREADY advanced past the event being played (the state runs ahead, whole batch at parse time). A same-batch redrawn card read `loc = HAND` at its own deck-return MOVE, so the mesh flew to a hand slot and the deck never received it. | L1, L2, L6, R5 |
| 2 | "spell/trap sends to grave after the FIRST card of the event finished, before the others" | the completion barrier had a HARD budget that silently expired and leaked the half-finished group into the next event | R8 (renewing barrier), P3 |
| 3 | "card textures black out" (on moves, at duel start, in self-duel on view switch) | meshes entered the scene with unbound materials; the perspective swing only re-laid resting rows and never re-faced held/flying rows | T1, T2, T3, T4 |
| 4 | "animations of an ordered series of events happen at once in parallel" (resolve + grave + draw together, tweens cancelling each other) | every event player started its own tweens independently; there was no single authority deciding WHEN the next animation may start | the sequence controller, L4 clusters, A3 dependencies, P3 barrier |
| 5 | "hand not rearranged realtime while adding/drawing; positions frozen mid-move, fixed only by the next event" | the row was solved AFTER the flight instead of WITH it; solves read the authoritative state (already advanced) instead of the presented one | A2, A8, L3 |
| 6 | "tweens don't use the same time separation; some faster some slower" | three competing speed sources: the gear list (instant/normal/fast/slow), the settings value, and real-time embedded effect animations | P5 (one speed value), P6, P1 |
| 7 | "the shuffle animation lets players see where a facedown card is" | the resort used per-card stagger + z-step stacks, so a facedown card was trackable from its slot into the stack and back | SH5 |
| 8 | "hand shuffles when a card is added BEFORE it is revealed" | nothing held the row while a confirm (reveal) was pending | SH6 |

Two structural lessons sit UNDER all eight:

- **The mesh was never the problem alone.** Lists, projection, instructions,
  and meshes were maintained by different subsystems with different opinions
  (five parallel bookkeeping paths through r71). Whenever one of them read a
  different moment of the duel than another, the visible symptom was a
  wrong flight, a stuck mesh, a double shuffle or a black face. The rebuild
  collapsed this into ONE instruction log + ONE projection + ONE director.
- **Time was being used as a synchronization mechanism.** Sleeps, timers,
  hard budgets and "wait N seconds then continue" guesses were the direct
  cause of the racing, the leaks and the gaps. The rebuilt pipeline
  synchronizes ONLY through declared dependencies and completion payloads;
  a duration is never a promise about ordering.

---

## 2. The general flow mechanism: three streams + one projection

Four structures exist, each with one job. They are NEVER merged:

```
(1) ENGINE EVENT STREAM        the authoritative ocgapi message order.
                               NOTHING may reorder it. (stage 0)

(2) PRESENTATION INSTRUCTION   exact visual operations (REMOVE / INSERT /
    STREAM (the L1 log)        SHUFFLE / REORDER / REVEAL), emitted at
                               APPLY time while the state still matches
                               the event, carrying the EXACT Card
                               objects + the event's own from/to slots.

(3) PresentedDuelState         the zone projections (hand, deck, grave,
    (the projection, L3)       extra, removed, field, overlay) — a pure
                               fold of CONSUMED instructions. The ONLY
                               thing playback and every layout solve read.

(4) ANIMATION DEPENDENCY       which instruction waits for which; groups
    GRAPH (clusters, L4/A3)     of tasks that start together; the
                               barrier that joins them. Built from
                               dependencies, NEVER from event types or
                               timers.
```

The temporal model (binding, spec section 4.2): the state applies the WHOLE
engine batch at parse time — the state is AHEAD. The presentation follows
LATER, cluster by cluster, reading only instructions and the projection —
the presentation is BEHIND. This gap is legal and permanent. Every defect of
family 1 in section 1 was a subsystem closing that gap by guessing from the
live state; the only legal bridge is the L1 instruction, which freezes the
event's own truth at the instant of the mutation.

---

## 3. THE ORDER OF PLAY (the canonical stages 0–8)

The one ordering every part of the duel presentation obeys. Each stage of a
flow begins only when the previous stage of the SAME flow is done (the
barrier); INDEPENDENT branches overlap (L4). This is the owner's requested
"order of event, resolving, tween animation":

```
STAGE 0  THE ENGINE            the authoritative stream: CHAINING
         (ocgapi)              (activation), CHAIN_SOLVING, the effect's
                               MOVEs, SHUFFLE_DECK, DRAW, CHAIN_SOLVED,
                               the resolve MOVEs (field -> grave),
                               CHAIN_END ...  NOTHING may reorder these.

STAGE 1  STATE APPLY           the WHOLE batch applies at parse time:
         (S1/S2)               remove from the source list -> insert at
                               the engine's position -> the client
                               mirror shuffle -> the draw pops the
                               topmost same-code card. EACH event also
                               EMITS its L1 instructions + stream index
                               (L1). State is now AHEAD.

STAGE 2  ENQUEUE               the batch enters the paced queue;
                               textures prewarm (T1); the
                               pending/departing track and the
                               shuffle/confirm holds refresh (SH6).
                               Playback is now strictly the queue's
                               order.

STAGE 3  ONE LIFECYCLE AT A    the pump pops the head; the cluster
         TIME                  forms by dependency (L4); the event's
                               instructions fold into the
                               PresentedDuelState (arrivals join /
                               leavers drop / the order adopts).

STAGE 4  THE EVENT'S OWN       the event plays its OWN coroutine, in
         ANIMATION             ENGINE order: the activation echo (scaled,
                               compressible), the composite chain's
                               phases IN ORDER (E1, section 6), the
                               resolve move waits its echo then flies,
                               a CONFIRM plays its reveal and holds the
                               row's regroup for the OK (SH6), a hand
                               shuffle plays the SH5 choreography ONCE.

STAGE 5  THE BARRIER           the lifecycle is done only when EVERY
         (P3/R8)               task of its group completed (flights,
                               glides, flips, the tracked wiggle, the
                               echo, the ledgers). The stall budget
                               RENEWS on every task completion; only a
                               genuinely wedged group is SNAPPED —
                               never a silent leak, never a hang.

STAGE 6  FINALIZE + COMPLETE   the idempotent settle + the pile badge
                               pass; every instruction takes exactly ONE
                               terminal result (A4/R1).

STAGE 7  THE BEAT (P1/P2)      the disposable reading pause after the
                               cluster — compressed under backlog;
                               dependency waits never compress except
                               the P6 echo cap.

STAGE 8  DRAIN / RECONCILE     when the queue empties: the detector
         (R4)                  counts corrections (never visible); the
                               flush settle lands held shapes (the
                               post-confirm regroup lands HERE); the
                               prompt UI may take over.
```

The three granularities of "done" (P3): a TASK completes, a CLUSTER
completes, the SEQUENCE drains. Only the cluster barrier gates the next
dependent operation; independent branches never wait for each other.

---

## 4. ONE card, ONE event: how the order and the tween apply to its 3D mesh

The unit walkthrough. Take a single MOVE hand -> grave (any single-card list
operation follows the same shape). What happens to the LIST, the PROJECTION
and the MESH at each stage:

```
stage 1  LIST:     remove card_object from the hand list;
                   insert into the grave list at the engine's seq.
         LOG:      emit REMOVE(from hand slot) + INSERT(to grave seq),
                   both carrying THE SAME Card object + the event's
                   own to_loc / to_seq, and a dependency edge
                   REMOVE -> INSERT.
         MESH:     nothing yet. The mesh still rests in the hand row.

stage 3  PROJ:     the REMOVE folds: the card leaves the presented hand
                   membership, marked IN TRANSIT; the INSERT is pending.
         MESH:     still resting (the projection owns the slot, the
                   mesh follows).

stage 4  MESH:     REMOVE-FLIGHT starts: the flight controller claims
                   the mesh's world position (R2) and flies it out of
                   the row; the row's gap-close glide starts the SAME
                   instant (A2).
         in air:   the flight task OWNS the mesh (A6: a view is never
                   freed while a task holds it; the model lifetime, the
                   view lifetime and the task lifetime are separate).
                   The face follows T3 (blackout-safe transitions only).

stage 4  MESH:     INSERT-FLIGHT lands the mesh INSIDE the grave pile
         (later):  at the reported seq — flat, absorbed, nothing
                   hovering outside the pile (L6). The pile badge counts
                   it at ITS OWN landing (L5), never early.

stage 5  BARRIER:  the flight reports exactly one terminal result
                   (COMPLETED / SNAPPED / CANCELLED / SUPERSEDED /
                   OWNER_LOST / FAILED — A4). Only then may the next
                   dependent event start.
```

The binding mesh rules (the direct answers to the historical defects):

1. **The mesh reads the EVENT, not the state (L6).** The flight's target,
   the branch decision, the stamping, the pile ledger and the landing pose
   all consume the instruction's `to_loc / to_seq` — captured at apply time.
   Reading `card.loc` / `card.seq` at play time is FORBIDDEN; those values
   describe the FUTURE (the batch already applied), which is exactly how
   "the card stays in hand instead of going to deck" happened.
2. **The mesh is a consumer, never a decider.** It never mutates a list,
   never invents a target, never gates the sequence (R2's property
   ownership table is the mechanism: one property, one owner).
3. **Exactly once (R1).** One instruction -> one flight -> one terminal
   result. A re-received batch, a recovery pass, or a batch seam may never
   replay the flight (the double-shuffle / looped-resort family).
4. **Every failure has a defined landing (R7).** Missing view -> recreate
   from the instruction's Card reference; missing texture -> themed cover
   (T2); freed tween owner -> OWNER_LOST and the promise still drains;
   wedged group -> SNAP to the recorded final state. No failure may leave
   the mesh hovering or the scheduler waiting forever.
5. **The mesh enters the scene only with a valid face (T1/T2/T3).**
   Prewarm at enqueue; a not-yet-ready card flies with the themed cover and
   swaps the art in on arrival; only an essential REVEAL waits for the real
   artwork. A black quad is always a defect.
6. **A perspective switch re-faces every hand mesh (T4)** — resting rows,
   held rows AND flying cards: turning a face ON is always safe; turning
   one OFF defers to the flight's completion.

---

## 5. A BUNCH of cards, ONE event: the group tween

When one event moves several cards (a tribute burst, a mass send to grave,
a multi-draw), they form ONE animation group inside the event's cluster.
The owner's rule: the NEXT event's animation starts only after ALL of this
event's cards finished. Mechanically:

1. **Order of takeoffs:** engine order, with the settings-scaled stagger
   between members (all members scale by the ONE speed value, P5). The
   stagger is readability, never synchronization (A3).
2. **The row closes ONCE for the whole group** (A2): the remaining hand
   cards' gap-close is scheduled by the group's own last-takeoff dependency
   — never by a timer, never per member.
3. **Each mesh lands on its own instruction** (section 4 applies per card);
   the destination pile's badge counts each card at its own landing (L5).
4. **The barrier joins the WHOLE group (P3/R8):** the lifecycle completes
   only when every flight, glide, flip and ledger of the group reported a
   terminal result. The stall budget RENEWS on each completion, so a slow
   member extends the group; only a fully-stalled group (nothing completed
   for the whole scaled window) is SNAPPED. This is the exact fix for
   "the spell/trap went to the grave after the first card finished, before
   the others" — the next event's flight physically cannot start while a
   member of this group is still in the air.
5. **Independent groups overlap (L4/P3):** two UNRELATED operations
   (different sides, different zones, no dependency edge) never wait for
   each other's barrier — the queue advances both.

---

## 6. The composite chain (the canonical example: hand -> deck -> shuffle -> draw)

The most-reported defect in the history (reported four separate times) is
the searcher's return: cards go from hand to deck, the deck shuffles, and
(some of) the same cards are drawn back. It is ONE dependency-ordered
CLUSTER with FOUR visible phases (E1) — the choreography the owner dictated:

```
engine:  MOVE(hand->deck) xN, SHUFFLE_DECK, DRAW xN
state:   each card leaves the hand list + joins the deck list at the
         reported seq; the deck mirror shuffles (Fisher-Yates, the true
         permutation is unknowable); the draw pops the topmost same-code
         card back into the hand list            (stage 1, commits first)
mesh:    phase 1  the departures cascade out of the row
                  (the row closes in parallel, A2)
         phase 2  each returned mesh lands INSIDE the deck pile at its
                  seq slot — the pile-quiet edge: phase 3 cannot start
                  while any deck INSERT is still in flight (A3)
         phase 3  the VISIBLE, FULL, TRACKED pile wiggle (0.42 s base,
                  speed-scaled) — a real registered animation the
                  barrier and the draw's dependency both see; never a
                  stub, never cut. The shuffle READS.
         phase 4  the draws fly out of the pile (they waited the
                  wiggle's END + the settle beat) into the row, which
                  displaces just-in-time (A2/SH6)
```

Binding notes on the chain:

- The logical permutation is COMMITTED at stage 1, before any draw resolves
  (SH3): the visual animation NEVER determines the order; the dependency
  edge does. A shortened wiggle may not reorder anything.
- The identity round-trip holds by construction: the SAME Card objects that
  left the hand are the ones drawn back (L1 carries the references; the
  probes assert it).
- The chain may not be SPLIT by pacing or by a batch seam (L4, R5): a
  shuffle run coalesces across message-batch boundaries until an
  order-dependent event breaks it (SH2).

---

## 7. Time: three kinds, ONE speed

- **Three kinds of time, never mixed (P1):** animation DURATION (real
  movement), dependency WAIT (A3 — the only synchronization), reading BEAT
  (an intentional, declared, disposable pause). A beat is never a
  synchronization mechanism.
- **ONE speed value (P5):** a single "Animation speed" multiplier
  (0.25x .. 3.00x, factor = 1/speed) scales EVERY animation — flights,
  deals, resort waves, flips, pile wiggles, the EMBEDDED effect/summon
  echoes, banners, beats, gates. The instant/normal/fast/slow gear list is
  GONE; >= 200x is the instant/fast-forward path. Live speed changes
  rescale remaining durations IN PLACE; nothing restarts from its origin.
- **Backlog compresses only disposable time (P2/P6):** workload-aware
  catch-up compresses beats, decorative delays and the echo wait (0.45 s
  clamp) — NEVER card movements, dependency edges or ordering. Acceptance:
  while eligible pending work exists, no unintended idle interval above
  ~0.3 s at Normal speed.
- **The instant path runs the sequence, minus the durations (A7):** every
  state transition, instruction, and dependency executes in the exact
  Normal-speed order; each step simply lands at once. The sequence is never
  skipped.

---

## 8. The never-again list

Each line is a historical defect family, forbidden by construction:

1. Never derive a card's identity, slot or route from the live state at
   play time (L2/L6) — the "stays in hand / appears before the draw /
   wrong-card flight" family.
2. Never synchronize dependent operations with sleeps, timers or budgets
   (A3/R8) — the "racing / half-finished group leaked" family.
3. Never let a mesh enter the scene, or a face turn visible, without a
   bound texture (T1/T2/T3) — the "blacked out" family.
4. Never open the barrier while any member of the group is still in the
   air (P3/R8) — the "grave after the first card" family.
5. Never invent a shuffle client-side, and never let a batch seam or a
   reveal/summon trigger one (SH1/SH2/A9/R5) — the "looped resort 2–4
   times" family.
6. Never let a shuffle animation be trackable for a facedown card (SH5):
   one simultaneous straight gather to ONE indistinguishable center
   stack, the order changes under it, the deal goes by the new order,
   ONE choreography.
7. Never regroup a row while a reveal is pending (SH6): add -> reveal ->
   confirm -> THEN the regroup, landing through the drain settle.
8. Never solve a row from the authoritative state or after the fact
   (A2/A8/L3): solves read the projection and run WITH the movement.
9. Never serve two speed sources (P5) — one multiplier, everything scales.
10. Never free a view mid-flight or lose a promise on owner loss (A6/A4).
11. Never make the drain reconcile visible (R4/A8): corrections are
    counted, never shown as a regroup.

---

## 9. Verification hooks

- `tests/all_scripts_check.gd` — the iron gate (script compile pass + the
  rebuild logic suite: instruction emission, identity round-trip,
  exactly-once consumption, batch-partition invariance, the projection
  fold, the drain detector, instant equivalence).
- `tests/r73_check.tscn` — the LIVE probe (real engine, real speed): the
  chain's four phases, the burst barrier, the swing re-facing, the one
  speed factor, the center-stack resort, the confirm hold, log integrity.
- History: `docs/round18.md` .. `docs/round23.md` and the archived spec
  revisions (`docs/archive/`) record each defect family and its fix round.
