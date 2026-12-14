# PORTING STATUS — ocgapi-rust

File-by-file tracker of the C++ -> Rust port. Update this file with
every porting round. "Ported" means behavior-faithful including the
quirks; "partial" lists exactly what is and is not in.

## Fully ported

| File (ygopro-core) | Lines | Rust | Notes |
|---|---|---|---|
| `ocgapi_constants.h` | 431 | `src/ocgapi_constants.rs` | auto-generated, 383 constants incl. `DUEL_MODE_*` compositions |
| `effect_constants.h` | 452 | `src/effect_constants.rs` | auto-generated, 412 constants incl. `effect_flag`/`effect_flag2` enums |
| `common.h` | 84 | `src/common.rs` | symbolic locations, `ActivityType`, `LOCATION_REASON`, `popcnt` |
| `bit.h` | 30 | `src/bit.rs` | `popcnt`, `has_invalid_bits` |
| `RNG/Xoshiro256.hpp` | 55 | `src/rng.rs` | **stream cross-verified against the compiled C++ header** |
| `progressivebuffer.h` | 61 | `src/progressive_buffer.rs` | incl. the LE `at<T>`/`set<T>` and bit accessors |
| `ocgapi_types.h` | 98 | `src/types.rs` + ABI structs | owned Rust forms + `#[repr(C)]` |
| `ocgapi.h` / `ocgapi.cpp` | 51/301 | `src/ocgapi.rs` | all 13 `OCG_*` functions, same return codes, `OCG_DuelNewCard` incl. team-deck branch |
| `duel.h` / `duel.cpp` | 125/198 | `src/duel.rs`, `src/msg.rs` | message outbox, `generate_buffer` (u32-size framing), `set_response`, `get_next_integer` (C++-verified distribution), data cache, callbacks, `duel_message` typed writers |
| `card.h` | 402 | `src/card.rs` | full data model: `card_state` (incl. `set0xff`, `is_location` symbolic), status bits, attacker maps, effect containers as `(code, EffectId)` entries |
| `card.cpp` (query part) | ~5000 (query layer) | `src/duel.rs::card_get_infos` | every QUERY_* section byte-faithful (incl. the always-sent `QUERY_IS_PUBLIC` hack) |
| `card.cpp` (getters, scriptless base) | — | `src/card.rs` | `get_code/get_type/get_base_attack/get_attack/get_base_defense/get_defense/get_level/get_rank/get_link/get_attribute/get_race/get_lscale/get_rscale/get_link_marker`, `get_info_location`, `is_extra_deck_monster`, `match_setcode` — exact base path (early returns + clamps); effect-modifying branches pending the interpreter |
| `group.h` | 55 | `src/group.rs` | container, ref handles, readonly/iterator-dirty flags |
| `effect.h` | 121 | `src/effect.rs` | full data model + non-script methods (`is_flag`, `check_count_limit` base, `dec/inc_count`, `recharge`, `get_speed`, `get_handler` chain, `get_client_mode`) |
| `field.h` (data model) | 800 | `src/field.rs` | `tevent`/`optarget`/`chain`/`player_info`/`field_effect`/`field_info`/`lpcost`/`return_card*`/`processor` state (incl. unit queues) |
| `field.cpp` (zone management) | ~700 (subset) | `src/field.rs` | `field::field`, `is_flag`, `has_separate_pzone`, `get_pzone_index`, `get_pzone_zones_flag`, `is_field_location_valid`, `is_location_useable` (incl. shared EM-zone mirroring), `get_field_card` (all symbolic locations), `reset_sequence`, `add_card` (incl. extra-deck/pendulum/fusion redirects + `extra_p_count`), `remove_card`, `shuffle` (deck/hand/extra with pendulum block), `reverse_deck`, `get_draw_count` base |
| `processor.cpp` (`field::process`) | — | `src/processor.rs` | the splice/invoke/step-increment loop, `RESTART` semantics, `needs_answer` statuses |
| `processor_unit.h` (subset) | 845 | `src/processor.rs` | `Startup`, `Turn`, `Draw`, `BattleCommand`, `SelectIdleCmd`, `SelectBattleCmd`, `PhaseEvent`, `RefreshLoc`, `RefreshRelay`, `Adjust` (struct + step + needs_answer) |
| `interpreter.h` / `interpreter.cpp` (+ `lua_obj.h`) | 134/728/116 | `src/interpreter.rs` (`scripts` feature) | Lua 5.4 via `mlua` (vendored): state creation + lib opening + dangerous-fn nil'ing, `register_card`/`register_effect`/`register_group`/`unregister_effect`/`collect`, `load_script`, `load_card_script` (`c%u.lua` pattern, `self_code`/`self_table` globals, `c<code>` table with the `Card` metatable chain incl. the alias window), the userdata model (`LuaCard`/`LuaGroup`/`LuaEffect` + `__index` chain, one userdata per object), `param_list` + `push_param`, `call_function`/`call_card_function`/`call_code_function`, `check_condition`, `get_function_value`, `check_matching` (Match callbacks), `call_coroutine` (thread map, FINISH/YIELD/ERROR), function-handle registry (`get/release_function_handle`), `no_action`/`call_depth` + `restore_assumes` hook, `ret_fail` |
| `scriptlib.cpp` / `scriptlib.h` (spine) | 79/374 | `src/scriptlib.rs` (`scripts` feature) | `push_card_lib`/`push_effect_lib`/`push_group_lib`/`push_duel_lib`/`push_debug_lib`, `check_action_permission`, the argument-unpacking layer (`check_param_count`, `lua_get<T>` int/bool/card/group/effect/function forms with the exact `Parameter %d should be "%s" but is "%s".` errors, `get_lua_type_name`, `card_or_group`), `field::filter_matching_card` (the Match-callback walker) and the base `field::add_effect(effect*, playerid)` / `card::add_effect` bookkeeping |
| `libduel.cpp` (central subset, 22 fns) | — | `src/scriptlib.rs` | `EnableGlobalFlag` (noop), `GetLP`, `GetFieldGroup(+Count)`, `GetFieldCard`, `CheckLocation`, `GetLocationCount`, `GetMZoneCount` (incl. the exclude-card/group swap), `GetMatchingGroup(+Count)`, `GetFirstMatchingCard`, `GetCurrentChain`, `GetChainInfo` (shape; CHAININFO switch TODO(ops)), `GetOperatedGroup`, `SetTargetCard` (shape, TODO(ops)), `Hint` (MSG_HINT incl. OPSELECTED flip), `RegisterFlagEffect` (+ aura registration), `GetFlagEffect`, `IsPlayerAffectedByEffect`, `SelectMatchingCard` (shape, TODO(ops)). Note: `GetSZoneCount` does not exist in this core version |
| `libcard.cpp` (central subset, 30 fns) | — | `src/scriptlib.rs` | `GetFieldID`, `GetCardID`, `GetTurnID`, `GetLocation`, `GetPreviousLocation`, `GetSequence`, `GetPosition`, `GetLevel`, `GetRank`, `GetLink`, `GetAttack`, `GetBaseAttack`, `GetDefense`, `GetBaseDefense`, `GetAttribute`, `GetRace`, `GetType` (base path), `GetOriginalType`, `IsCode`, `IsSetCard`, `IsFaceup`, `IsFacedown`, `IsAttackPos`, `IsDefensePos`, `IsPosition`, `IsControler`, `IsPreviousControler`, `IsOnField`, `IsLocation`, `IsRelateToChain` (base), `IsStatus`, `SetStatus`, `GetOwner`, `GetControler`, `GetReason`, `GetReasonPlayer`, `GetReasonCard`, `GetReasonEffect`, `RegisterEffect` |
| `libeffect.cpp` (central subset, 30 fns) | — | `src/scriptlib.rs` | `CreateEffect`, `GlobalEffect`, `GetFieldID`, `SetDescription`, `SetCode`, `SetRange`, `SetTargetRange`, `SetAbsoluteRange`, `SetCountLimit`, `SetReset`, `SetType`, `SetProperty`, `SetCategory`, `SetLabel`, `SetCondition`, `SetTarget`, `SetCost`, `SetOperation`, `SetValue`, `GetCode`, `GetType`, `GetRange`, `GetProperty`, `GetLabel`, `GetCategory`, `GetOwner`, `GetHandler`, `GetOwnerPlayer`, `GetHandlerPlayer`, `GetCondition`, `GetTarget`, `GetCost`, `GetOperation`, `GetValue`, `IsHasType`, `IsHasProperty` |
| `libgroup.cpp` (subset, 6 fns) | — | `src/scriptlib.rs` | `GetCount`, `GetFirst`, `GetNext` (iterator cursor), `IsContains`, `Clear`, `KeepAlive` |
| `libdebug.cpp` (subset, 3 fns) | — | `src/scriptlib.rs` | `Message`, `PrintStacktrace` (stub), `CardToStringWrapper` |
| `effect.cpp` (player/range helpers) | — | `src/effect.rs` | `get_handler_player`/`get_owner_player` (FIELD_ONLY/effect_owner forms), `is_target_player`, `in_range` (symbolic EM/MM normalization), `is_available` base path |
| `field.cpp` (count family base) | ~120 | `src/field.rs` | `get_useable_count` (fromex branch TODO(ops)), `get_useable_count_other`, `get_tofield_count`, `get_mzone_limit`, `get_szone_limit`, `get_forced_zones` base, `filter_field_card` (the Duel.GetFieldGroup body) |

## Partially ported (scriptless-complete)

These run complete **without a script engine attached**; every branch
that consults effects/scripts resolves to the empty base exactly like
the C++ does when no effect matches — the effect-walking parts land
with the interpreter port.

| Area | Ported | Pending (needs interpreter) |
|---|---|---|
| `Startup` (processor.cpp) | initial draws (both players + tag lists), turn start | `raise_event(EVENT_STARTUP)` effect triggering |
| `Turn` (processor.cpp) | full step machine 0-20: per-turn status resets, `MSG_NEW_TURN`, draw/standby/M1/M2/end `MSG_NEW_PHASE`s, draw-phase turn draws (incl. `DUEL_DRAW_UNTIL_5`), battle entry, M2 skip rules, turn hand-off (`RESTART` + player flip) | `EVENT_PHASE_START`/`EVENT_PREDRAW`/`EVENT_TURN_END` triggering, `EFFECT_SKIP_*`/`EFFECT_BP_FIRST_TURN`/`EFFECT_MUST_ATTACK`, forced battle, 2nd-battle-phase restart path (response side) |
| `Draw` (operations.cpp) | the full message-emitting path: overdraw detection, previous-state stamping, hand add with reason, `MSG_DRAW` framing, `TIMING_DRAW|TIMING_TOHAND` hints | `EFFECT_PUBLIC` face-up draws, `adjust_instant` effect pass, deck-reverse check global |
| `IdleCommand` (processor.cpp) + `SelectIdleCmd` (playerop.cpp) | `to_bp`/`to_ep` computation (incl. first-turn rule), the complete `MSG_SELECT_IDLECMD` wire format (all five card lists + chains + bp/ep/shuffle bits), full response validation incl. `MSG_RETRY` | summonable/spsummonable/repositionable/msetable/ssetable lists (summon procedures + effect filters), `EFFECT_SKIP_M1/M2`, `EFFECT_CANNOT_EP` |
| `BattleCommand` (processor.cpp) + `SelectBattleCmd` (playerop.cpp) | attackable-list base (face-up attack position, no summon-turn), `to_m2`/`to_ep` computation, complete `MSG_SELECT_BATTLECMD` format, response validation, `MSG_RETRY` | attack declaration processing (operations), must-attack/first-attack, chain attacks, forced battle |
| Hand limit (end of turn) | the classic >6 rule incl. `REASON_RULE|REASON_DISCARD` | public-hand protection, effect-driven adjustments |

## Pending (next rounds)

1. **scriptlib remainder** — the ~150 unported `libduel.cpp` / `libcard.cpp`
   / `libeffect.cpp` / `libgroup.cpp` functions. Remaining by file:
   - `libduel.cpp`: the operation wrappers (`Sendto*`, `Remove*`, `Destroy`,
     `Release`, `Draw`, `Damage`, `Recover`, `Equip`, `SpecialSummon*`,
     `Summon`, `SetPosition`, `MoveToField`, `ReturnToField`, ...), the
     select prompts (`SelectCard*` beyond the shape, `SelectOption*`,
     `SelectPlace*`, `SelectChain*`, `SelectPosition*`, `SelectTribute*`,
     `Confirm*`), `Chain*` registry (`ChainOperation`, `ChainCondition`,
     `ChainCost`, `RegisterChainDisableStruct`...), `GlobalEffect*` /
     `CopyEffect` paths, `Is*` checks family (`IsCanAddCounter`,
     `IsPlayerCanDraw`, ...), `Get*Group` release/tribut/summon material
     builders, `Check*` condition family, `Swap*`, `Announce*`, coin/dice/
     toss, tag helpers.
   - `libcard.cpp`: `GetCode` (summon-code form), `GetSetCard`/`GetOriginal*`
     family, synchro/ritual levels, link/column helpers, `GetMutualLinked*`,
     `GetColumn*`, previous-state getters beyond the ported subset,
     `Is*` checks (summonability, `IsCanTurnSet`, ...), counters
     (`AddCounter`/`GetCounter`/`RemoveCounter`), `CopyEffect`/
     `ReplaceEffect`/`GetEffectCount`, relations, `SetString`,
     `assumes`, trap-monster bits.
   - `libeffect.cpp`: `Clone`, `Reset`, `SetActiveOperation` bits,
     `GetActiveType` (effect-walking), `IsActiveType`, `SetLabelObject`,
     `GetFieldIDOfActive`, `IsActivated` checks.
   - `libgroup.cpp`: the `Filter*`/`Match`/`Select*`/`RandomSelect`/
     `CheckWithSumEqual` family, `GetMin/MaxGroup`, `GetSum`, bitwise
     helpers, `Remove`, `Search`, `Split`, `__sub`/`__len`/`__eq`.
   - `libdebug.cpp`: `AddCard`, `SetPlayerInfo`, `PreSummon`, `PreEquip`,
     `PreSetTarget`, `PreAddCounter`, `ReloadFieldBegin/End`,
     `SetAIName`, `PlayerHint`, `ReloadFieldEnd`.
2. **libduel / libcard / libgroup / libeffect / libdebug glue remainder** —
   ports mechanically; the registration table + unpacking layer is in place
   (`scriptlib.rs`).
3. **operations.cpp** (6191) — the effect operation units (Destroy,
   SendTo, SummonRule, SpSummon, Equip, Draw-op tail, ChangePos, ...).
4. **processor.cpp remainder** — chain solving (PointEvent, QuickEffect,
   AddChain, SortChain, SolveChain, SolveContinuous, Adjust,
   TrapMonsterAdjust), select prompts (SelectCard, SelectPlace,
   SelectChain, SelectOption, ...).
5. **playerop.cpp remainder** — the other select prompts' message
   formats + response parsers.
6. **card.cpp remainder** — effect-walking getters (the ported getters
   resolve the base path only), filter_* family, summonability checks
   (is_summonable/is_can_be_summoned/...), fusion/synchro/xyz/link
   material checks, relations/counters.
7. **field.cpp remainder** — the full effect registry (`add_effect`
   tails: disable-check list, oath, CLIENT_HINT messages), get_useable_
   count fromex rule-4 path, tribute checks, event lists, adjust passes.
8. **Interpreter gaps** (marked TODO in `src/interpreter.rs` /
   `src/scriptlib.rs`): `luaL_traceback` bodies for `print_stacktrace`,
   the `deleted` userdata sentinel, the INDEX param form (used by
   operation units), the out-of-range `SetValue` closure, weak group
   references, `is_capable_be_effect_target` in `filter_matching_card`.
9. Tag relay (tag_swap, next_player, RefreshRelay body).

## Feature builds

| Config | Command | Tests |
|---|---|---|
| scriptless (default) | `cargo test` | 17 (8 unit + 9 engine) |
| with scripts | `cargo test --features scripts` | 28 (8 unit + 9 engine + 11 interpreter) |

`OCG_CreateDuel` attaches the Lua interpreter automatically when the
`scripts` feature is compiled in (mirroring the C++ constructor); the
scriptless build keeps the `ScriptlessEngine` placeholder.

## Verification ledger

| What | How |
|---|---|
| RNG stream + integer distribution | frozen vectors from a binary compiled against the real `RNG/Xoshiro256.hpp` |
| Startup/turn/draw flow + message framing | `cargo test --test engine` |
| Query byte layouts | `cargo test --test engine` (section-by-section parse) |
| Zone rules (EM mirroring, redirects) | `cargo test --test engine` |
| Interpreter creation + lib tables + dangerous-fn nil'ing | `cargo test --features scripts --test interpreter` |
| Card script lifecycle (`c<code>.lua`, alias window, `initial_effect` -> `Effect.CreateEffect` -> `RegisterEffect`, error-not-fatal) | `cargo test --features scripts --test interpreter` |
| scriptlib dispatch round-trips (`GetLocationCount`/`GetMZoneCount` on seeded fields, Match callbacks via `GetMatchingGroup`, `Hint` bytes, `RegisterFlagEffect`->`GetFlagEffect`/`IsPlayerAffectedByEffect`, effect function handles) | `cargo test --features scripts --test interpreter` |
| 3-turn smoke with prompts + responses | `cargo run --bin smoke` (also `--features scripts`) |
