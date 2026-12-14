//! Port of the processor state machine (`processor_unit.h` +
//! `field::process()` + the startup/turn/idle processors of
//! `processor.cpp` / `playerop.cpp` / `operations.cpp`).
//!
//! The C++ stores `std::variant<...processor_unit...>` nodes in two lists
//! (`core.units` / `core.subunits`). The Rust port keeps the same
//! two-queue machine with an enum of units; each unit has a `step`
//! counter and a `needs_answer` flag exactly like
//! `Process<needs_answer>`. Sub-units splice to the front, matching
//! `core.units.splice(core.units.begin(), core.subunits)`.
//!
//! Ported units (scriptless-complete, the effect-driven branches
//! resolve to empty with no interpreter attached):
//! `Startup`, `Turn`, `Draw`, `SelectIdleCmd`, `SelectBattleCmd`,
//! `PhaseEvent`, `RefreshLoc`, `RefreshRelay`, `Adjust`.
//! The remaining units (chain solving, summon rules, ...) are tracked
//! in PORTING_STATUS.md.

use std::collections::VecDeque;

use crate::card::CardId;
use crate::duel::Duel;
use crate::field::{TIMING_DRAW, TIMING_TOHAND};
use crate::ocgapi_constants::*;
use crate::types::OcgDuelStatus;

/// `#define TRUE 1` (common.h).
pub const TRUE: u32 = 1;
/// `#define FALSE 0` (common.h).
pub const FALSE: u32 = 0;

/// `P::restart` (processor_unit.h): step marker meaning "restart the
/// unit's switch from step 0".
pub const RESTART: u16 = !0u16;

/// One queued processor node — the `std::variant` over the
/// `Processors::P::*` structs of processor_unit.h.
#[derive(Debug, Clone)]
pub enum ProcessorUnit {
    /// `Processors::Startup` — first unit pushed by `OCG_StartDuel`.
    Startup { step: u16 },
    /// `Processors::Turn` — the whole turn: draw → standby → M1 →
    /// (battle) → M2 → end, then re-queues itself for the next player.
    Turn {
        step: u16,
        turn_player: u8,
        has_performed_second_battle_phase: bool,
    },
    /// `Processors::Draw` (operations.cpp) — deck draws + MSG_DRAW.
    Draw {
        step: u16,
        reason: u32,
        reason_player: u8,
        playerid: u8,
        count: u8,
        drawn_set: Vec<CardId>,
    },
    /// `Processors::SelectIdleCmd` (playerop.cpp) — the idle prompt.
    SelectIdleCmd { step: u16, playerid: u8 },
    /// `Processors::BattleCommand` (processor.cpp) — computes the
    /// attackable list + to_m2/to_ep, then prompts SelectBattleCmd.
    BattleCommand { step: u16 },
    /// `Processors::SelectBattleCmd` (playerop.cpp) — the battle prompt.
    SelectBattleCmd { step: u16, playerid: u8 },
    /// `Processors::PhaseEvent` — raises EVENT_PHASE events.
    PhaseEvent { step: u16, phase: u16 },
    /// `Processors::RefreshLoc` — zone disable refresh.
    RefreshLoc { step: u16, dis_count: u8, previously_disabled_locations: u32 },
    /// `Processors::RefreshRelay` — tag relay validation.
    RefreshRelay { step: u16 },
    /// `Processors::Adjust` — instant adjustments loop.
    Adjust { step: u16 },
}

impl ProcessorUnit {
    /// `Process<NA>::needs_answer`.
    pub fn needs_answer(&self) -> bool {
        matches!(
            self,
            ProcessorUnit::SelectIdleCmd { .. } | ProcessorUnit::SelectBattleCmd { .. }
        )
    }

    pub fn name(&self) -> &'static str {
        match self {
            ProcessorUnit::Startup { .. } => "Startup",
            ProcessorUnit::Turn { .. } => "Turn",
            ProcessorUnit::Draw { .. } => "Draw",
            ProcessorUnit::BattleCommand { .. } => "BattleCommand",
            ProcessorUnit::SelectIdleCmd { .. } => "SelectIdleCmd",
            ProcessorUnit::SelectBattleCmd { .. } => "SelectBattleCmd",
            ProcessorUnit::PhaseEvent { .. } => "PhaseEvent",
            ProcessorUnit::RefreshLoc { .. } => "RefreshLoc",
            ProcessorUnit::RefreshRelay { .. } => "RefreshRelay",
            ProcessorUnit::Adjust { .. } => "Adjust",
        }
    }

    pub fn step(&self) -> u16 {
        match self {
            ProcessorUnit::Startup { step }
            | ProcessorUnit::Turn { step, .. }
            | ProcessorUnit::Draw { step, .. }
            | ProcessorUnit::BattleCommand { step }
            | ProcessorUnit::SelectIdleCmd { step, .. }
            | ProcessorUnit::SelectBattleCmd { step, .. }
            | ProcessorUnit::PhaseEvent { step, .. }
            | ProcessorUnit::RefreshLoc { step, .. }
            | ProcessorUnit::RefreshRelay { step }
            | ProcessorUnit::Adjust { step } => *step,
        }
    }

    pub fn step_mut(&mut self) -> &mut u16 {
        match self {
            ProcessorUnit::Startup { step }
            | ProcessorUnit::Turn { step, .. }
            | ProcessorUnit::Draw { step, .. }
            | ProcessorUnit::BattleCommand { step }
            | ProcessorUnit::SelectIdleCmd { step, .. }
            | ProcessorUnit::SelectBattleCmd { step, .. }
            | ProcessorUnit::PhaseEvent { step, .. }
            | ProcessorUnit::RefreshLoc { step, .. }
            | ProcessorUnit::RefreshRelay { step }
            | ProcessorUnit::Adjust { step } => step,
        }
    }
}

/// `field::process()` (processor_visit.cpp / processor.cpp) — one engine
/// tick: splice the sub-units, run the front unit, pop on TRUE.
pub fn process(duel: &mut Duel) -> OcgDuelStatus {
    // splice subunits to the FRONT, preserving order (std::list::splice
    // keeps relative order of the moved nodes)
    if !duel.game_field.core_units_sub().is_empty() {
        let sub = std::mem::take(duel.game_field.core_units_sub_mut());
        let mut spliced: VecDeque<ProcessorUnit> = sub;
        spliced.extend(duel.game_field.core_units_take());
        *duel.game_field.core_units_mut() = spliced;
    }
    let Some(front) = duel.game_field.core_units_front().cloned() else {
        return OcgDuelStatus::End;
    };
    let needs_answer = front.needs_answer();
    let done = dispatch(duel, front);
    if done {
        duel.game_field.core_units_pop();
        OcgDuelStatus::Continue
    } else {
        if let Some(front_unit) = duel.game_field.core_units_front_mut() {
            let step = front_unit.step_mut();
            if *step == RESTART {
                *step = 0;
            } else {
                *step += 1;
            }
        }
        if needs_answer {
            OcgDuelStatus::Awaiting
        } else {
            OcgDuelStatus::Continue
        }
    }
}

/// The per-unit dispatch (`std::visit` in field::process()).
fn dispatch(duel: &mut Duel, unit: ProcessorUnit) -> bool {
    match unit {
        ProcessorUnit::Startup { step } => process_startup(duel, step),
        ProcessorUnit::Turn { step, turn_player, has_performed_second_battle_phase } => {
            process_turn(duel, step, turn_player, has_performed_second_battle_phase)
        }
        ProcessorUnit::Draw { step, reason, reason_player, playerid, count, drawn_set } => {
            process_draw(duel, step, reason, reason_player, playerid, count, drawn_set)
        }
        ProcessorUnit::SelectIdleCmd { step, playerid } => process_select_idle_cmd(duel, step, playerid),
        ProcessorUnit::BattleCommand { step } => process_battle_command(duel, step),
        ProcessorUnit::SelectBattleCmd { step, playerid } => {
            process_select_battle_cmd(duel, step, playerid)
        }
        ProcessorUnit::PhaseEvent { step, phase } => process_phase_event(duel, step, phase),
        ProcessorUnit::RefreshLoc { step, dis_count, previously_disabled_locations } => {
            process_refresh_loc(duel, step, dis_count, previously_disabled_locations)
        }
        ProcessorUnit::RefreshRelay { step } => process_refresh_relay(duel, step),
        ProcessorUnit::Adjust { step } => {
            let _ = step;
            true // scriptless: no adjustment effects exist
        }
    }
}

// ============================================================
// RefreshLoc (processor.cpp)
// ============================================================

/// `bool field::process(Processors::RefreshLoc&)` — the zone disable
/// refresh. The scriptless base covers the DUEL_3_COLUMNS_FIELD
/// `used_location` fixup + the disabled-location reset; the effect
/// walks (EFFECT_DISABLE_FIELD / USE_EXTRA_MZONE / ...) are empty
/// until the interpreter port.
fn process_refresh_loc(duel: &mut Duel, step: u16, mut dis_count: u8, mut prev_disabled: u32) -> bool {
    match step {
        0 => {
            if duel.game_field.is_flag(DUEL_3_COLUMNS_FIELD as u64) {
                duel.game_field.player[0].used_location |= 0x1111;
                duel.game_field.player[1].used_location |= 0x1111;
            }
            prev_disabled = (duel.game_field.player[0].disabled_location & 0xffff)
                | (duel.game_field.player[1].disabled_location << 16);
            duel.game_field.player[0].disabled_location = 0;
            duel.game_field.player[1].disabled_location = 0;
            duel.game_field.core.disfield_effects.clear();
            duel.game_field.core.extra_mzone_effects.clear();
            duel.game_field.core.extra_szone_effects.clear();
            let _ = (dis_count, prev_disabled);
            false
        }
        1 => {
            dis_count += 1;
            let _ = dis_count;
            true
        }
        _ => true,
    }
}

// ============================================================
// RefreshRelay (processor.cpp)
// ============================================================

/// `bool field::process(Processors::RefreshRelay&)` — steps 0/1 check
/// each player's tag relay state (scriptless: non-recharge players).
fn process_refresh_relay(duel: &mut Duel, step: u16) -> bool {
    match step {
        0 | 1 => {
            let p = step as u8;
            if p < 2 && duel.game_field.player[p as usize].recharge {
                // `next_player(step)` — tag relay hand-off (tag port)
            }
            false
        }
        _ => true,
    }
}

// ============================================================
// Startup (processor.cpp)
// ============================================================

/// `bool field::process(Processors::Startup&)`.
fn process_startup(duel: &mut Duel, step: u16) -> bool {
    match step {
        0 => {
            duel.game_field.core.shuffle_hand_check = [false, false];
            duel.game_field.core.shuffle_deck_check = [false, false];
            // raise_event(EVENT_STARTUP) + process_instant_event():
            // no effects -> the events drain empty
            false
        }
        1 => {
            for p in 0..2u8 {
                duel.game_field.core.shuffle_hand_check[p as usize] = false;
                duel.game_field.core.shuffle_deck_check[p as usize] = false;
                let start_count = duel.game_field.player[p as usize].start_count;
                if start_count > 0 {
                    // `draw(nullptr, REASON_RULE, PLAYER_NONE, p, start_count)`
                    emplace(
                        duel,
                        ProcessorUnit::Draw {
                            step: 0,
                            reason: REASON_RULE,
                            reason_player: PLAYER_NONE as u8,
                            playerid: p,
                            count: start_count as u8,
                            drawn_set: Vec::new(),
                        },
                    );
                }
                // tag teammates' opening hands (relay duels)
                let list_size = duel.game_field.player[p as usize].extra_lists_main.len();
                for l in 0..list_size {
                    let start_c = duel.game_field.player[p as usize].start_count;
                    for i in 0..start_c {
                        let main = &mut duel.game_field.player[p as usize].extra_lists_main[l];
                        if main.is_empty() {
                            break;
                        }
                        let pcard = main.pop().expect("checked non-empty");
                        let hand = &mut duel.game_field.player[p as usize].extra_lists_hand[l];
                        hand.push(pcard);
                        let card = &mut duel.cards[pcard.0 as usize];
                        card.current.controler = p;
                        card.current.location = LOCATION_HAND as u8;
                        card.current.sequence = (hand.len() - 1) as u32;
                        card.current.position = POS_FACEDOWN;
                        let _ = i;
                    }
                }
            }
            // `emplace_process<Processors::Turn>(0)` — the leading `0` is
            // the turn_player constructor arg (step defaults to Step{0});
            // the core always starts team 0 (seat rotation is a client
            // concern).
            emplace(
                duel,
                ProcessorUnit::Turn {
                    step: 0,
                    turn_player: 0,
                    has_performed_second_battle_phase: false,
                },
            );
            true
        }
        _ => true,
    }
}

// ============================================================
// Draw (operations.cpp)
// ============================================================

/// `bool field::process(Processors::Draw&)` — the message-emitting half
/// of the C++ unit (the shuffle-check tail included; effect paths empty).
fn process_draw(duel: &mut Duel, step: u16, reason: u32, reason_player: u8, playerid: u8, count: u8, drawn_set: Vec<CardId>) -> bool {
    match step {
        0 => {
            if reason & REASON_RULE == 0 {
                // is_player_can_draw without effects: always true
            }
            if count == 0 {
                duel.game_field.core.returns.set::<i32>(0, 0);
                return true;
            }
            let mut drawn: u8 = 0;
            let mut cv: Vec<CardId> = Vec::new();
            for _ in 0..count {
                if duel.game_field.player[playerid as usize].list_main.is_empty() {
                    duel.game_field.core.overdraw[playerid as usize] = true;
                    break;
                }
                drawn += 1;
                let pcard = duel
                    .game_field
                    .player[playerid as usize]
                    .list_main
                    .pop()
                    .expect("checked non-empty");
                {
                    let card = &mut duel.cards[pcard.0 as usize];
                    card.previous.controler = card.current.controler;
                    card.previous.location = card.current.location;
                    card.previous.sequence = card.current.sequence;
                    card.previous.position = card.current.position;
                    card.previous.pzone = card.current.pzone;
                    card.current.controler = PLAYER_NONE as u8;
                    card.current.reason_effect = crate::effect::EffectId::NONE;
                    card.current.reason_player = reason_player;
                    card.current.reason = reason | REASON_DRAW;
                    card.current.location = 0;
                }
                // add_card(playerid, pcard, LOCATION_HAND, 0)
                duel.field_add_card(playerid, pcard, LOCATION_HAND as u8, 0, false);
                // scriptless: no public effects — draws are face-down
                duel.cards[pcard.0 as usize].current.position = POS_FACEDOWN;
                cv.push(pcard);
            }
            duel.game_field.core.hint_timing[playerid as usize] |= TIMING_DRAW | TIMING_TOHAND;
            // adjust_instant(): scriptless no-op
            // draw message: MSG_DRAW player, count, per-card code
            let mut msg = crate::msg::DuelMessage::new(MSG_DRAW as u8);
            msg.write_u8(playerid);
            msg.write_u32(drawn as u32);
            for &c in &cv {
                msg.write_u32(duel.cards[c.0 as usize].data.code);
            }
            duel.messages.push_back(msg);
            let _ = drawn_set;
            true
        }
        _ => true,
    }
}

// ============================================================
// Turn (processor.cpp)
// ============================================================

/// `bool field::process(Processors::Turn&)` — ported step-for-step for
/// the scriptless paths (steps 0-20; effect-only branches collapse).
#[allow(clippy::too_many_lines)]
fn process_turn(duel: &mut Duel, step: u16, turn_player: u8, has_second_bp: bool) -> bool {
    let _ = has_second_bp;
    match step {
        0 => {
            // Pre Draw: clear per-turn card statuses (board cards)
            duel.game_field.core.used_event.clear();
            duel.game_field.core.reseted_effects.clear();
            duel.game_field.core.effect_count_code.clear();
            for p in 0..2u8 {
                let mzone: Vec<CardId> = duel.game_field.player[p as usize]
                    .list_mzone
                    .iter()
                    .filter_map(|c| *c)
                    .collect();
                for c in mzone {
                    let card = &mut duel.cards[c.0 as usize];
                    card.set_status(STATUS_SUMMON_TURN, false);
                    card.set_status(STATUS_FLIP_SUMMON_TURN, false);
                    card.set_status(STATUS_SPSUMMON_TURN, false);
                    card.set_status(STATUS_SET_TURN, false);
                    card.set_status(STATUS_FORM_CHANGED, false);
                    card.indestructable_effects.clear();
                    card.attack_announce_count = 0;
                    card.announce_count = 0;
                    card.attacked_count = 0;
                    card.announced_cards = AttackerMapDefault;
                    card.attacked_cards = AttackerMapDefault;
                    card.battled_cards = AttackerMapDefault;
                    card.attack_all_target = TRUE as u8;
                }
                let szone: Vec<CardId> = duel.game_field.player[p as usize]
                    .list_szone
                    .iter()
                    .filter_map(|c| *c)
                    .collect();
                for c in szone {
                    let card = &mut duel.cards[c.0 as usize];
                    card.set_status(STATUS_SET_TURN, false);
                    card.indestructable_effects.clear();
                }
                let core = &mut duel.game_field.core;
                core.summon_state_count[p as usize] = 0;
                core.normalsummon_state_count[p as usize] = 0;
                core.flipsummon_state_count[p as usize] = 0;
                core.spsummon_state_count[p as usize] = 0;
                core.spsummon_state_count_rst[p as usize] = 0;
                core.attack_state_count[p as usize] = 0;
                core.battle_phase_count[p as usize] = 0;
                core.battled_count[p as usize] = 0;
                core.summon_count[p as usize] = 0;
                core.extra_summon[p as usize] = 0;
                core.spsummon_once_map[p as usize].clear();
                core.spsummon_once_map_rst[p as usize].clear();
            }
            // `emplace_process<Processors::RefreshRelay>()` — the relay
            // check unit (tag recharges; RefreshLoc is pushed from the
            // adjust chain — see PORTING_STATUS.md)
            emplace(duel, ProcessorUnit::RefreshRelay { step: 0 });
            false
        }
        1 => {
            duel.game_field.core.force_turn_end = false;
            duel.game_field.core.spsummon_rst = false;
            for e in duel.game_field.core.reseted_effects.clone() {
                duel.delete_effect(e);
            }
            duel.game_field.core.reseted_effects.clear();
            let clear = |counter: &mut std::collections::BTreeMap<u32, crate::field::ActionValue>| {
                for v in counter.values_mut() {
                    v.player_amount = [0, 0];
                }
            };
            clear(&mut duel.game_field.core.summon_counter);
            clear(&mut duel.game_field.core.normalsummon_counter);
            clear(&mut duel.game_field.core.spsummon_counter);
            clear(&mut duel.game_field.core.flipsummon_counter);
            clear(&mut duel.game_field.core.attack_counter);
            clear(&mut duel.game_field.core.chain_counter);
            duel.game_field.infos.turn_id += 1;
            duel.game_field.infos.turn_id_by_player[turn_player as usize] += 1;
            duel.game_field.infos.turn_player = turn_player;
            duel.game_field.core.current_player = turn_player;
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_TURN as u8);
                msg.write_u8(turn_player);
                duel.messages.push_back(msg);
            }
            duel.game_field.infos.phase = PHASE_DRAW as u16;
            duel.game_field.core.phase_action = false;
            duel.game_field.core.hand_adjusted = false;
            false
        }
        2 => {
            duel.game_field.core.new_fchain_clear();
            // draw-phase entry (no skip flags without effects)
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_PHASE as u8);
                msg.write_u16(duel.game_field.infos.phase);
                duel.messages.push_back(msg);
            }
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_HINT as u8);
                msg.write_u8(HINT_EVENT as u8);
                msg.write_u8(turn_player);
                msg.write_u64(27);
                duel.messages.push_back(msg);
            }
            false
        }
        3 => {
            // Draw, new ruling
            let draw_ok = duel.game_field.is_flag(DUEL_1ST_TURN_DRAW as u64)
                || duel.game_field.infos.turn_id > 1;
            if draw_ok {
                let mut count = duel.game_field.get_draw_count(turn_player);
                if duel.game_field.is_flag(DUEL_DRAW_UNTIL_5 as u64) {
                    let hand = duel.game_field.player[turn_player as usize].list_hand.len() as i32;
                    count = (5 - hand).max(count);
                }
                if count > 0 {
                    emplace(
                        duel,
                        ProcessorUnit::Draw {
                            step: 0,
                            reason: REASON_RULE,
                            reason_player: turn_player,
                            playerid: turn_player,
                            count: count as u8,
                            drawn_set: Vec::new(),
                        },
                    );
                }
            }
            emplace(duel, ProcessorUnit::PhaseEvent { step: 0, phase: PHASE_DRAW as u16 });
            false
        }
        4 => false, // EVENT_PHASE_PRESTART removed
        5 => {
            // Standby Phase
            duel.game_field.infos.phase = PHASE_STANDBY as u16;
            duel.game_field.core.phase_action = false;
            duel.game_field.core.new_fchain_clear();
            if duel.game_field.is_flag(DUEL_NO_STANDBY_PHASE as u64) {
                // step = 6 equivalent: skip
                false
            } else {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_PHASE as u8);
                msg.write_u16(duel.game_field.infos.phase);
                duel.messages.push_back(msg);
                false
            }
        }
        6 => {
            emplace(duel, ProcessorUnit::PhaseEvent { step: 0, phase: PHASE_STANDBY as u16 });
            false
        }
        7 => {
            // Main1
            duel.game_field.infos.phase = PHASE_MAIN1 as u16;
            duel.game_field.core.phase_action = false;
            false
        }
        8 => false,
        9 => {
            duel.game_field.core.new_fchain_clear();
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_PHASE as u8);
                msg.write_u16(duel.game_field.infos.phase);
                duel.messages.push_back(msg);
            }
            // pre-compute the idle lists (scriptless: only normal
            // summonables from hand — effect checks pending; empty)
            duel.game_field.core.summonable_cards.clear();
            duel.game_field.core.spsummonable_cards.clear();
            duel.game_field.core.repositionable_cards.clear();
            duel.game_field.core.msetable_cards.clear();
            duel.game_field.core.ssetable_cards.clear();
            duel.game_field.core.select_chains.clear();
            emplace(duel, ProcessorUnit::SelectIdleCmd { step: 0, playerid: turn_player });
            false
        }
        10 => {
            // returns[0] == 7 -> End Phase (skip to 15+1); battle entered below
            let cmd = duel.game_field.core.returns.at::<i32>(0);
            if cmd == 7 {
                set_turn_step(duel, 15);
                return false;
            }
            duel.game_field.infos.phase = PHASE_BATTLE_START as u16;
            duel.game_field.core.new_fchain_clear();
            duel.game_field.core.phase_action = false;
            duel.game_field.core.battle_phase_count[turn_player as usize] += 1;
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_PHASE as u8);
                msg.write_u16(duel.game_field.infos.phase);
                duel.messages.push_back(msg);
            }
            false
        }
        11 => {
            emplace(duel, ProcessorUnit::PhaseEvent { step: 0, phase: PHASE_BATTLE_START as u16 });
            false
        }
        12 => {
            duel.game_field.infos.phase = PHASE_BATTLE_STEP as u16;
            duel.game_field.core.new_fchain_clear();
            duel.game_field.core.phase_action = false;
            duel.game_field.core.chain_attack = false;
            // `emplace_process<Processors::BattleCommand>()`
            emplace(duel, ProcessorUnit::BattleCommand { step: 0 });
            false
        }
        13 => {
            let cmd0 = duel.game_field.core.returns.at::<i32>(0);
            let cmd1 = duel.game_field.core.returns.at::<i32>(1);
            if !has_second_bp && cmd1 != 0 {
                // 2nd battle phase: restart the main-2 decision loop at 9
                set_turn_step(duel, 9);
                reset_attack_counts(duel);
                set_second_bp(duel);
                return false;
            }
            if duel.game_field.is_flag(DUEL_NO_MAIN_PHASE_2 as u64) {
                set_turn_step(duel, 15);
                return false;
            }
            duel.game_field.core.skip_m2 = cmd0 == 3;
            // Main2
            duel.game_field.infos.phase = PHASE_MAIN2 as u16;
            duel.game_field.core.phase_action = false;
            false
        }
        14 => false,
        15 => {
            duel.game_field.core.new_fchain_clear();
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_PHASE as u8);
                msg.write_u16(duel.game_field.infos.phase);
                duel.messages.push_back(msg);
            }
            duel.game_field.infos.can_shuffle = true;
            emplace(duel, ProcessorUnit::SelectIdleCmd { step: 0, playerid: turn_player });
            false
        }
        16 => {
            // End Phase
            duel.game_field.infos.phase = PHASE_END as u16;
            duel.game_field.core.phase_action = false;
            {
                let mut msg = crate::msg::DuelMessage::new(MSG_NEW_PHASE as u8);
                msg.write_u16(duel.game_field.infos.phase);
                duel.messages.push_back(msg);
            }
            false
        }
        17 => false,
        18 => {
            duel.game_field.core.new_fchain_clear();
            emplace(duel, ProcessorUnit::PhaseEvent { step: 0, phase: PHASE_END as u16 });
            false
        }
        19 => {
            // EVENT_TURN_END + end-of-turn hand limit (no effect cards:
            // the classic rule still applies)
            adjust_hand_limit(duel);
            false
        }
        20 => {
            duel.game_field.core.new_fchain_clear();
            // restart the unit for the other player (arg.step = restart;
            // arg.turn_player = 1 - turn_player)
            {
                let units = duel.game_field.core_units_mut();
                if let Some(front) = units.front_mut() {
                    if let ProcessorUnit::Turn { step, turn_player: tp, .. } = front {
                        *step = RESTART;
                        *tp = 1 - turn_player;
                    }
                }
            }
            false
        }
        _ => true,
    }
}

const AttackerMapDefault: crate::card::AttackerMap = crate::card::AttackerMap(std::collections::BTreeMap::new());

fn set_turn_step(duel: &mut Duel, step: u16) {
    let units = duel.game_field.core_units_mut();
    if let Some(front) = units.front_mut() {
        if let ProcessorUnit::Turn { step: s, .. } = front {
            *s = step;
        }
    }
}

fn set_second_bp(duel: &mut Duel) {
    let units = duel.game_field.core_units_mut();
    if let Some(front) = units.front_mut() {
        if let ProcessorUnit::Turn { has_performed_second_battle_phase, .. } = front {
            *has_performed_second_battle_phase = true;
        }
    }
}

fn reset_attack_counts(duel: &mut Duel) {
    for p in 0..2u8 {
        let mzone: Vec<CardId> = duel.game_field.player[p as usize]
            .list_mzone
            .iter()
            .filter_map(|c| *c)
            .collect();
        for c in mzone {
            let card = &mut duel.cards[c.0 as usize];
            card.attack_announce_count = 0;
            card.announce_count = 0;
            card.attacked_count = 0;
            card.announced_cards = AttackerMapDefault;
            card.attacked_cards = AttackerMapDefault;
            card.battled_cards = AttackerMapDefault;
        }
    }
}

/// End-of-turn hand limit (the classic rule): > 6 cards -> send the
/// difference to the grave with MSG_SHUFFLE_HAND-less `MSG_MOVE`-style
/// notification through the operation port (`DiscardHand`, tracked).
fn adjust_hand_limit(duel: &mut Duel) {
    if duel.game_field.is_flag(DUEL_NO_HAND_LIMIT as u64) {
        return;
    }
    for p in 0..2u8 {
        let hand_len = duel.game_field.player[p as usize].list_hand.len();
        if hand_len > 6 {
            let excess = hand_len - 6;
            for _ in 0..excess {
                let cid = match duel.game_field.player[p as usize].list_hand.last() {
                    Some(&c) => c,
                    None => break,
                };
                // remove from hand
                duel.field_remove_card(cid);
                // send to grave
                let reason = REASON_RULE + REASON_DISCARD;
                {
                    let card = &mut duel.cards[cid.0 as usize];
                    card.current.reason = reason;
                }
                duel.field_add_card(p, cid, LOCATION_GRAVE as u8, 0, false);
            }
        }
    }
}

// ============================================================
// PhaseEvent (processor.cpp)
// ============================================================

fn process_phase_event(_duel: &mut Duel, step: u16, phase: u16) -> bool {
    match step {
        0 => {
            // raise EVENT_PHASE + phase events; no effects -> drain
            let _ = phase;
            false
        }
        1 => {
            // reset_phase(phase): resets effect counters (none in
            // scriptless mode); advance
            false
        }
        _ => true,
    }
}

// ============================================================
// SelectIdleCmd (playerop.cpp)
// ============================================================

fn process_select_idle_cmd(duel: &mut Duel, step: u16, playerid: u8) -> bool {
    if step == 0 {
        // core.to_bp / to_ep computation (effect branches empty)
        duel.game_field.core.to_bp = true;
        duel.game_field.core.to_ep = true;
        if (!duel.game_field.is_flag(DUEL_ATTACK_FIRST_TURN as u64)
            && duel.game_field.infos.turn_id == 1)
            || duel.game_field.infos.phase == PHASE_MAIN2 as u16
        {
            duel.game_field.core.to_bp = false;
        }

        let mut msg = crate::msg::DuelMessage::new(MSG_SELECT_IDLECMD as u8);
        msg.write_u8(playerid);
        // idle summon / spsummon / pos change / mset / sset lists
        // (scriptless: empty — summon procedures are the next port step)
        for list in [
            &duel.game_field.core.summonable_cards,
            &duel.game_field.core.spsummonable_cards,
            &duel.game_field.core.repositionable_cards,
            &duel.game_field.core.msetable_cards,
            &duel.game_field.core.ssetable_cards,
        ] {
            msg.write_u32(list.len() as u32);
            for &pcard in list {
                let card = &duel.cards[pcard.0 as usize];
                msg.write_u32(card.data.code);
                msg.write_u8(card.current.controler);
                msg.write_u8(card.current.location);
                msg.write_u32(card.current.sequence);
            }
        }
        // idle activate
        msg.write_u32(duel.game_field.core.select_chains.len() as u32);
        // To BP
        msg.write_u8(u8::from(
            duel.game_field.infos.phase == PHASE_MAIN1 as u16 && duel.game_field.core.to_bp,
        ));
        // To EP
        msg.write_u8(u8::from(duel.game_field.core.to_ep));
        // shuffle hand
        msg.write_u8(u8::from(
            duel.game_field.infos.can_shuffle
                && duel.game_field.player[playerid as usize].list_hand.len() > 1,
        ));
        duel.messages.push_back(msg);
        false
    } else {
        // response validation (playerop.cpp SelectIdleCmd else-branch)
        let r = duel.game_field.core.returns.at::<i32>(0);
        let t = (r & 0xffff) as u32;
        let s = ((r >> 16) & 0xffff) as u32;
        let summonable = duel.game_field.core.summonable_cards.len() as u32;
        let spsummonable = duel.game_field.core.spsummonable_cards.len() as u32;
        let repositionable = duel.game_field.core.repositionable_cards.len() as u32;
        let msetable = duel.game_field.core.msetable_cards.len() as u32;
        let ssetable = duel.game_field.core.ssetable_cards.len() as u32;
        let chains = duel.game_field.core.select_chains.len() as u32;
        let invalid = t > 8
            || (t == 0 && s >= summonable)
            || (t == 1 && s >= spsummonable)
            || (t == 2 && s >= repositionable)
            || (t == 3 && s >= msetable)
            || (t == 4 && s >= ssetable)
            || (t == 5 && s >= chains)
            || (t == 6 && (duel.game_field.infos.phase != PHASE_MAIN1 as u16 || !duel.game_field.core.to_bp))
            || (t == 7 && !duel.game_field.core.to_ep)
            || (t == 8
                && !(duel.game_field.infos.can_shuffle
                    && duel.game_field.player[playerid as usize].list_hand.len() > 1));
        if invalid {
            duel.messages.push_back(crate::msg::DuelMessage::new(MSG_RETRY as u8));
            return false;
        }
        true
    }
}

// ============================================================
// BattleCommand (processor.cpp)
// ============================================================

/// `bool field::process(Processors::BattleCommand&)` — step 0 computes
/// the attackable list + to_m2/to_ep (the effect-only branches of the
/// C++ resolve empty) and prompts SelectBattleCmd; the attack response
/// handling (step 1+, `get_attack_target` walks) needs the battle port.
fn process_battle_command(duel: &mut Duel, step: u16) -> bool {
    match step {
        0 => {
            let turn_player = duel.game_field.infos.turn_player;
            duel.game_field.core.attackable_cards.clear();
            duel.game_field.core.select_effects.clear();
            let mzone: Vec<CardId> = duel.game_field.player[turn_player as usize]
                .list_mzone
                .iter()
                .filter_map(|c| *c)
                .collect();
            for c in mzone {
                // scriptless base of `is_capable_attack`: face-up attack
                // position and not summoned this turn (STATUS_SUMMON_TURN)
                let card = &duel.cards[c.0 as usize];
                if card.is_position(POS_FACEUP_ATTACK) != 0
                    && card.get_status(STATUS_SUMMON_TURN) == 0
                {
                    duel.game_field.core.attackable_cards.push(c);
                }
            }
            // `core.to_m2 = !is_flag(DUEL_NO_MAIN_PHASE_2); core.to_ep = true;`
            duel.game_field.core.to_m2 = !duel.game_field.is_flag(DUEL_NO_MAIN_PHASE_2 as u64);
            duel.game_field.core.to_ep = true;
            duel.game_field.core.attack_cancelable = true;
            duel.game_field.core.attack_cost_paid = FALSE as u8;
            emplace(
                duel,
                ProcessorUnit::SelectBattleCmd {
                    step: 0,
                    playerid: turn_player,
                },
            );
            false
        }
        _ => true,
    }
}

// ============================================================
// SelectBattleCmd (playerop.cpp)
// ============================================================

fn process_select_battle_cmd(duel: &mut Duel, step: u16, playerid: u8) -> bool {
    if step == 0 {
        // attackable list + to_m2/to_ep were computed by BattleCommand
        let mut msg = crate::msg::DuelMessage::new(MSG_SELECT_BATTLECMD as u8);
        msg.write_u8(playerid);
        // activate list (effects — empty)
        msg.write_u32(0);
        // attackable list
        msg.write_u32(duel.game_field.core.attackable_cards.len() as u32);
        for &pcard in &duel.game_field.core.attackable_cards.clone() {
            let card = &duel.cards[pcard.0 as usize];
            msg.write_u32(card.data.code);
            msg.write_u8(card.current.controler);
            msg.write_u8(card.current.location);
            msg.write_u8(card.current.sequence as u8);
            msg.write_u8(card.direct_attackable);
        }
        // M2, EP
        msg.write_u8(u8::from(duel.game_field.core.to_m2));
        msg.write_u8(u8::from(duel.game_field.core.to_ep));
        duel.messages.push_back(msg);
        false
    } else {
        let r = duel.game_field.core.returns.at::<i32>(0);
        let t = (r & 0xffff) as u32;
        let s = ((r >> 16) & 0xffff) as u32;
        let attackable = duel.game_field.core.attackable_cards.len() as u32;
        let invalid = t > 3
            || (t == 0 && s >= 0) // activate effects (none)
            || (t == 1 && s >= attackable)
            || (t == 2 && !duel.game_field.core.to_m2)
            || (t == 3 && !duel.game_field.core.to_ep);
        if invalid {
            duel.messages.push_back(crate::msg::DuelMessage::new(MSG_RETRY as u8));
            return false;
        }
        // t == 1 (attack) needs the battle port; answered attacks are
        // rejected with RETRY until then (the engine stays responsive)
        if t == 1 {
            duel.messages.push_back(crate::msg::DuelMessage::new(MSG_RETRY as u8));
            return false;
        }
        true
    }
}

/// `field::emplace_process<T>(step, args...)` — sub-unit push.
fn emplace(duel: &mut Duel, unit: ProcessorUnit) {
    duel.game_field.core_units_sub_mut().push_back(unit);
}
