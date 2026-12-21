# Round 24 - the owner's stop-and-specify order: the flow & the order written down (r74)

## What the owner directed

STOP all fixes and features. The recurring pattern - "mistakes keep
recurring due to unstable, unorganized, unspecified pipeline/workflow
mechanism of events and state order based tween animations" - was
judged a SPECIFICATION gap, not a code gap. The md history under
`docs/` (round18 .. round23 plus the archived spec revisions) is
"like a history of mistakes and problems over rounds": analyze it,
then write the GENERAL FLOW MECHANISM AND ORDER into the AGENT folder,
including HOW ORDER AND TWEEN ANIMATION APPLY to a card / a bunch of
cards at event tween, in relation to the 3D meshes of the cards.

## The analysis (what the history actually shows)

Eight defect families recur across the rounds. Every one was traced
to ONE architectural mistake - never to a bad tween configuration:

1. **The returned-card family** ("stays in hand instead of going to
   deck", "the drawn card appears before the draw animation", "looped
   the resort 2-4 times") - playback re-derived identity, slot and
   route from the LIVE state, which had already advanced past the
   event being played. Forbidden by L1/L2/L6/R5.
2. **The mid-group leak** ("the spell went to grave after the FIRST
   card finished, before the others") - a hard barrier budget that
   silently expired. Forbidden by R8/P3.
3. **The blackout family** (textures black on moves, at duel start, on
   the self-duel view switch) - unbound materials and a perspective
   swing that only re-laid resting rows. Forbidden by T1-T4.
4. **The parallel pileup** ("animations of an ordered series happen at
   once in parallel", tweens cancelling each other) - every event
   player started tweens independently, with no single authority on
   WHEN the next animation may start. Forbidden by the sequence
   controller + L4 clusters + A3 dependencies + the P3 barrier.
5. **The frozen row** ("hand not rearranged realtime while
   adding/drawing") - the row was solved AFTER the flight instead of
   WITH it, from the authoritative (already-advanced) state. Forbidden
   by A2/A8/L3.
6. **The uneven pacing** ("some tweens faster, some slower") - three
   competing speed sources. Forbidden by P5/P6/P1.
7. **The trackable shuffle** ("players can see where a facedown card
   is") - per-card stagger + z-step stacks. Forbidden by SH5.
8. **The shuffle-before-reveal** - nothing held the row while a
   confirm was pending. Forbidden by SH6.

Two structural lessons sit UNDER all eight: the mesh was never the
problem alone - through r71 five parallel bookkeeping paths kept
lists, projection, instructions and meshes with different opinions,
and every visible defect was one path reading a different moment of
the duel than another (the rebuild collapsed them into ONE log + ONE
projection + ONE director); and time was being used as a
SYNCHRONIZATION mechanism - sleeps, timers and hard budgets were the
direct cause of the races, the leaks and the gaps (the rebuild
synchronizes ONLY through declared dependencies and completion
payloads; a duration is never a promise about ordering).

## The deliverable

**`AGENT/FLOW-AND-TWEEN-ORDER.md`** - the SHORT canonical map,
BINDING (where code and it disagree, the code is wrong):

- section 1: the eight-family analysis table (each family -> root
  cause -> the rule that forbids it) + the two structural lessons;
- section 2: the general flow mechanism - the ENGINE EVENT STREAM,
  the PRESENTATION INSTRUCTION STREAM (the L1 log), the
  PresentedDuelState projection, the ANIMATION DEPENDENCY GRAPH; four
  structures, four jobs, NEVER merged; the state runs AHEAD (whole
  batch at parse time), the presentation follows LATER - the only
  legal bridge is the L1 instruction;
- section 3: **THE ORDER OF PLAY** - the canonical stages 0-8 from
  the engine stream to the drain reconcile (the owner's requested
  "order of event, resolving, tween animation");
- section 4: ONE card, ONE event - the per-stage LIST / LOG / PROJ /
  MESH walkthrough, and the six binding mesh rules (the mesh reads
  the EVENT not the state; the mesh is a consumer never a decider;
  exactly once; every failure has a defined landing; valid faces
  only; the swing re-faces every hand mesh);
- section 5: a BUNCH of cards, ONE event - the group tween: engine
  takeoff order, the row closes ONCE, each mesh lands on its own
  instruction, the barrier joins the WHOLE group, independent groups
  overlap;
- section 6: the composite chain (hand -> deck -> shuffle -> draw) -
  the four visible phases of E1, the committed permutation, the
  identity round-trip;
- section 7: time - the three kinds of time (duration / dependency
  wait / reading beat), ONE speed value (P5), backlog compression,
  the instant path;
- section 8: the never-again list - eleven forbidden constructions,
  each naming the defect family it bans;
- section 9: the verification hooks (the iron gate, the live probe,
  the history pointers).

Registered everywhere an agent looks: `AGENT/README.md` read order,
root `AGENTS.md` "Read this first" (new item 3, before RULES.md),
`AGENT/RULES.md` AR-ANM intro, `AGENT/CHECKPOINT.md`, this file.

## What changed in code

NOTHING. The tree is code-identical to the r73 drop - only
agent-facing md files differ (AGENTS.md, AGENT/README.md,
AGENT/RULES.md, AGENT/CHECKPOINT.md, docs/round24.md and the new
AGENT/FLOW-AND-TWEEN-ORDER.md). The map was distilled FROM the
implemented rev-3 rebuild: it describes what the code does, so any
future deviation becomes a DECLARED regression against a written
order instead of a fresh surprise.

## Verification (the iron rule, re-run on the unchanged tree)

- `tests/all_scripts_check.gd`: **185/185 scripts, 0 failures, ZERO
  script errors**.
- `tests/r73_check.tscn` (the live probe at REAL Normal speed):
  **22/22 PASS** - the chain's four phases, the burst barrier, the
  swing re-facing, the one speed factor, the center-stack resort, the
  confirm hold, the log integrity.
- Regressions: r72_check 16/16, r69_check 29/29, format_check
  520/520 - all RESULT: PASS.
- The r70/r71 real-engine probes were not re-run: zero code files
  changed since the r73 drop that last ran them clean (verified by
  timestamp audit - only the md files above postdate that drop).
