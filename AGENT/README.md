# AGENT workspace

Everything an AI agent needs to work on the deck editor WITHOUT reading
the whole project. Read order:

| File                      | Contents                                                  |
|---------------------------|-----------------------------------------------------------|
| [CODEBASE_MAP.md](CODEBASE_MAP.md)     | Task -> files-to-read map; scene tree reference; what NOT to read |
| [RULES.md](RULES.md)                   | Binding project rules (behavior, UI, code). Updated whenever a new rule is agreed |
| [SPECIFICATIONS.md](SPECIFICATIONS.md) | Specification of every established feature. Updated whenever a new spec is agreed |
| [CHECKPOINT.md](CHECKPOINT.md)         | Current state: what is established, what is next, what needs checking - THE status file |
| [ANIMATION-SPEC.md](ANIMATION-SPEC.md) | THE animation & list-flow rebuild specification (rev 3): every S/L/A/E/SH/P/T/R rule, THE ORDER OF PLAY (event -> resolving -> tween), the verification plan |
| [FLOW-AND-TWEEN-ORDER.md](FLOW-AND-TWEEN-ORDER.md) | The distilled pipeline map: the round-history defect analysis, the general flow mechanism (three streams + the projection), THE ORDER OF PLAY stages 0-8, and how order & tweens apply to a card / a bunch of cards in relation to their 3D meshes |
| [_temp_md/](_temp_md/)                 | Scratch space for per-round working notes (safe to clean) |

User-facing docs (`docs/`) and per-folder `_.md` files describe how the
app is used and configured; the files here describe how the app is BUILT
and what must not regress.

## Maintenance contract

- Changed a feature's behavior? Update its section in
  `SPECIFICATIONS.md`.
- Agreed on a new rule? Add it to `RULES.md`.
- Finished (or started) a work item? Move it in `CHECKPOINT.md`
  (Established / Next / Needs checking).
- Keep notes, transcripts and experiments in `_temp_md/`, not here.
