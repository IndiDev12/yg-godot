# AGENT workspace

Everything an AI agent needs to work on the deck editor WITHOUT reading
the whole project. Read order:

| File                      | Contents                                                  |
|---------------------------|-----------------------------------------------------------|
| [CODEBASE_MAP.md](CODEBASE_MAP.md)     | Task -> files-to-read map; scene tree reference; what NOT to read |
| [RULES.md](RULES.md)                   | Binding project rules (behavior, UI, code). Updated whenever a new rule is agreed |
| [SPECIFICATIONS.md](SPECIFICATIONS.md) | Specification of every established feature. Updated whenever a new spec is agreed |
| [CHECKPOINT.md](CHECKPOINT.md)         | Current state: what is established, what is next, what needs checking - THE status file |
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
