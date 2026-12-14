# ocgapi-rust

A faithful **Rust port of the EDOPro ygopro-core duel engine** (the
"ocgapi", OCG API v11) — <https://github.com/edo9300/ygopro-core>.

```
The engine that drives the project's duels, ported from C/C++ to
fully Rust: no raw pointers, no manual memory management, no
undefined behavior — the same wire protocol, driven by a memory-safe
core.
```

## Layout — 1:1 module mirror of the C++ sources

| C++ source (ygopro-core) | Rust module | Status |
|---|---|---|
| `ocgapi_constants.h` | `src/ocgapi_constants.rs` | **auto-generated** (383 consts) |
| `effect_constants.h` | `src/effect_constants.rs` | **auto-generated** (412 consts) |
| `common.h` | `src/common.rs` | **ported** |
| `bit.h` | `src/bit.rs` | **ported** |
| `RNG/Xoshiro256.hpp` | `src/rng.rs` | **ported + C++-cross-verified** |
| `progressivebuffer.h` | `src/progressive_buffer.rs` | **ported** |
| `ocgapi_types.h` | `src/types.rs` (owned) + ABI structs in `src/ocgapi.rs` | **ported** |
| `ocgapi.h/.cpp` | `src/ocgapi.rs` | **ported** (all 13 `OCG_*` exports) |
| `duel.h/.cpp` | `src/duel.rs` + `src/msg.rs` | **ported** (arenas, data cache, message queue, buffers) |
| `card.h` + query/state parts of `card.cpp` | `src/card.rs` | **ported** (data model + full query layer) |
| `group.h` | `src/group.rs` | **ported** |
| `effect.h` + non-script methods of `effect.cpp` | `src/effect.rs` | **ported** |
| `field.h` + zone management of `field.cpp` | `src/field.rs` | **ported** (zones, piles, shuffle, useable checks) |
| `processor_unit.h` | `src/processor.rs` (`ProcessorUnit`) | **partially ported** (scriptless units) |
| `processor.cpp` / `playerop.cpp` / `operations.cpp` | `src/processor.rs` | **partially ported** (startup, turn machine, draw, idle/battle prompts; see PORTING_STATUS.md) |
| `interpreter.cpp` / `scriptlib.cpp` / `libduel.cpp` / ... | — | **pending** (Lua script engine port; see PORTING_STATUS.md) |

## Memory-model translation (the point of the port)

| C++ (raw pointer web) | Rust (arena + newtype ids) |
|---|---|
| `std::unordered_set<card*> cards` | `Vec<Card>` + `CardId(u32)` |
| `card*` members (reason/equip/overlay/...) | `CardId` handles (`CardId::NONE`) |
| `std::unordered_set<effect*> effects` | `Vec<Effect>` + `EffectId(u32)` |
| `owned_lua<group>` | `Vec<Group>` + `GroupId(u32)` |
| `field* game_field` | owned `Field` value in `Duel` |
| `interpreter* lua` | `Box<dyn ScriptEngine>` (scriptless default) |
| `duel::~duel()` manual deletes | `Drop` is trivial — arenas own everything |

Every cross-reference is an index into an owned arena with bounds-checked
access — the use-after-free / dangling-pointer / double-free bug classes
of the C core are impossible by construction, which is exactly the
"better memory safety, debugging, fewer potential errors" goal.

## The C ABI is preserved exactly

`src/ocgapi.rs` exports every `OCG_*` function of `ocgapi.h` with the
same names, signatures and return codes (`#[no_mangle] extern "C"`),
built as `staticlib`/`cdylib`. A client linked against the C++ ocgapi
(e.g. the `gd_ocg` GDExtension of this project) can link against
**this** core instead, with zero call-site changes:

- `OCG_GetVersion`, `OCG_CreateDuel`, `OCG_DestroyDuel`
- `OCG_DuelNewCard`, `OCG_StartDuel`, `OCG_DuelProcess`
- `OCG_DuelGetMessage`, `OCG_DuelSetResponse`, `OCG_LoadScript`
- `OCG_DuelQueryCount`, `OCG_DuelQuery`, `OCG_DuelQueryLocation`, `OCG_DuelQueryField`

## Verification (all runnable, all green)

- `cargo test` — 17 tests:
  - **RNG parity with the compiled C++ core**: the `Xoshiro256StarStar`
    stream and the `get_next_integer(1, 10)` distribution loop were
    verified against a program built from the actual
    `ygopro-core/RNG/Xoshiro256.hpp` and frozen as test vectors.
  - **Engine pipeline**: create → 40-card decks → start → initial draws
    (one `MSG_DRAW` per `process` call, exactly like the C++ loop) →
    turn machine → first `MSG_SELECT_IDLECMD` → response →
    `MSG_NEW_TURN` (player 1) → player 1's turn draw.
  - **Query layouts**: card/pile/field query byte layouts parsed and
    asserted section-by-section (including the always-sent
    `QUERY_IS_PUBLIC` quirk of the C++ core and the `int16 0`
    empty-slot markers).
  - **Zone rules**: shared extra-monster-zone mirroring
    (team 0 seq 5 ↔ team 1 seq 6), symbolic location resolution,
    extra-deck / pendulum / fusion redirections in `add_card`.
- `cargo run --bin smoke` — a scripted 3-turn duel printing the whole
  message stream (`MSG_DRAW`, `MSG_NEW_TURN`, `MSG_NEW_PHASE`,
  `MSG_HINT`, `MSG_SELECT_IDLECMD`, `MSG_SELECT_BATTLECMD`) with
  turn alternation, per-turn draws and the battle → M2 → end chain.

```console
$ cargo run --release --bin smoke
ocgapi-rust smoke — MR5, 40 + 40 cards, seed 11/22/33/44
deck counts: 40 / 40
process[00] status=Continue packets=[90]   <- p0 draws 5 (MSG_DRAW)
process[01] status=Continue packets=[90]   <- p1 draws 5
process[02] status=Continue packets=[40]   <- MSG_NEW_TURN (turn 1)
process[03] status=Continue packets=[41,2] <- draw phase + hint
process[06] status=Awaiting packets=[11]   <- MSG_SELECT_IDLECMD (M1)
...
process[15] status=Awaiting packets=[10]   <- MSG_SELECT_BATTLECMD
process[19] status=Continue packets=[40]   <- MSG_NEW_TURN (turn 3)
three full turns completed — engine loop verified
final counts p0: deck=35 hand=5 | p1: deck=34 hand=6
```

## Regenerating the constants

`src/ocgapi_constants.rs` and `src/effect_constants.rs` are generated
from the upstream headers (expressions, casts, octal literals, enums
included) so they can never drift:

```bash
python3 tools/convert_consts.py
```

## License

AGPL-3.0-or-later, same as ygopro-core (see `LICENSE` and
`THIRD_PARTY.md`).
