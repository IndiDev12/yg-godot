//! Port of `field.h` + the zone-management parts of `field.cpp`
//! (`add_card` / `remove_card` / `get_field_card` / `is_location_useable`
//! / `shuffle` / pzone index math).
//!
//! `player.list_mzone` / `list_szone` are `Vec<Option<CardId>>` (7 / 8
//! slots — the extra monster slots and the pzone/field slots live in the
//! same arrays, exactly like the C++ `resize(7)` / `resize(8)`).

use std::collections::{BTreeMap, BTreeSet, VecDeque};

use crate::card::{Card, CardId, EffectEntry, LocInfo};
use crate::common::{LOCATION_EMZONE, LOCATION_FZONE, LOCATION_MMZONE, LOCATION_PZONE, LOCATION_STZONE};
use crate::effect::EffectId;
use crate::ocgapi_constants::*;
use crate::types::OcgPlayer;

/// Port of `struct tevent` (field.h) — one raised event.
#[derive(Debug, Clone, Default)]
pub struct Tevent {
    pub trigger_card: CardId,
    /// `owned_lua<group> event_cards` — script group handle; `GroupId::NONE`
    /// when the event carries no card group.
    pub event_cards: crate::group::GroupId,
    pub reason_effect: EffectId,
    pub event_code: u32,
    pub event_value: u32,
    pub reason: u32,
    pub event_player: u8,
    pub reason_player: u8,
    pub global_id: u32,
}

impl Tevent {
    /// `tevent::operator<` (field.cpp) — orders by (event_code, event_cards,
    /// trigger_card, reason_player, event_player, reason, event_value).
    pub fn less_than(&self, other: &Self) -> bool {
        (self.event_code, self.event_cards.0, self.trigger_card.0) <
            (other.event_code, other.event_cards.0, other.trigger_card.0)
            || (self.event_code == other.event_code
                && self.event_cards == other.event_cards
                && self.trigger_card == other.trigger_card
                && (self.reason_player, self.event_player, self.reason, self.event_value)
                    < (other.reason_player, other.event_player, other.reason, other.event_value))
    }
}

/// Port of `struct optarget` (field.h).
#[derive(Debug, Clone, Default)]
pub struct OpTarget {
    pub op_cards: crate::group::GroupId,
    pub op_count: u8,
    pub op_player: u8,
    pub op_param: i32,
}

/// Port of `struct chain` (field.h) — one chain block.
#[derive(Debug, Clone, Default)]
pub struct Chain {
    pub triggering_state: crate::card::CardState,
    pub evt: Tevent,
    pub chain_count: u8,
    pub triggering_player: u8,
    pub triggering_controler: u8,
    pub triggering_position: u8,
    pub target_player: u8,
    pub disable_player: u8,
    pub triggering_summon_location: u8,
    pub triggering_summon_proc_complete: bool,
    pub was_just_sent: bool,
    pub chain_id: u16,
    pub triggering_location: u16,
    pub triggering_sequence: u32,
    pub triggering_status: u32,
    pub triggering_summon_type: u32,
    pub replace_op: i32,
    pub target_param: i32,
    pub flag: u32,
    pub event_id: u32,
    pub triggering_effect: EffectId,
    pub target_cards: crate::group::GroupId,
    pub disable_reason: EffectId,
    pub opinfos: BTreeMap<u64, OpTarget>,
    pub possible_opinfos: BTreeMap<u64, OpTarget>,
}

impl Chain {
    /// `chain::chain_operation_sort` (field.cpp) — orders by the effect id.
    pub fn chain_operation_sort(a: &Self, b: &Self) -> bool {
        a.triggering_effect.0 < b.triggering_effect.0
    }

    /// Port of `chain::set_triggering_state(card*)` (field.cpp).
    pub fn set_triggering_state(&mut self, pcard: &Card) {
        self.triggering_state = pcard.current.clone();
    }
}

/// Port of `struct player_info` (field.h).
#[derive(Debug, Clone, Default)]
pub struct PlayerInfo {
    pub lp: i32,
    pub start_lp: i32,
    pub start_count: i32,
    pub draw_count: i32,
    pub used_location: u32,
    pub disabled_location: u32,
    pub extra_p_count: u32,
    pub exchanges: u32,
    pub tag_index: u32,
    pub recharge: bool,
    /// 7 slots: 5 main monster + 2 extra monster (seq 0..4, 5..6).
    pub list_mzone: Vec<Option<CardId>>,
    /// 8 slots: 5 spell/trap + field (5) + pendulum (6/7).
    pub list_szone: Vec<Option<CardId>>,
    pub list_main: Vec<CardId>,
    pub list_grave: Vec<CardId>,
    pub list_hand: Vec<CardId>,
    pub list_remove: Vec<CardId>,
    pub list_extra: Vec<CardId>,
    /// Tag-duel teammate lists (`extra_lists_*`).
    pub extra_lists_main: Vec<Vec<CardId>>,
    pub extra_lists_hand: Vec<Vec<CardId>>,
    pub extra_lists_extra: Vec<Vec<CardId>>,
    pub extra_extra_p_count: Vec<u32>,
}

impl PlayerInfo {
    /// `player_info(const OCG_Player&)` (field.h): lp copies, zone arrays
    /// pre-resized, pile capacities reserved (capacities are a C++ perf
    /// detail; Rust Vec grows on demand with the same contents).
    pub fn new(team: &OcgPlayer) -> Self {
        Self {
            lp: team.starting_lp as i32,
            start_lp: team.starting_lp as i32,
            start_count: team.starting_draw_count as i32,
            draw_count: team.draw_count_per_turn as i32,
            list_mzone: vec![None; 7],
            list_szone: vec![None; 8],
            ..Default::default()
        }
    }
}

/// Port of `struct field_effect` (field.h) — the field-wide effect
/// registries, keyed by event code (multimap semantics via Vec entries).
#[derive(Debug, Clone, Default)]
pub struct FieldEffect {
    pub aura_effect: Vec<EffectEntry>,
    pub ignition_effect: Vec<EffectEntry>,
    pub activate_effect: Vec<EffectEntry>,
    pub trigger_o_effect: Vec<EffectEntry>,
    pub trigger_f_effect: Vec<EffectEntry>,
    pub quick_o_effect: Vec<EffectEntry>,
    pub quick_f_effect: Vec<EffectEntry>,
    pub continuous_effect: Vec<EffectEntry>,
    /// `oath_effects oath` — reason effect -> oath effect.
    pub oath: BTreeMap<EffectId, EffectId>,
    pub pheff: BTreeSet<EffectId>,
    pub cheff: BTreeSet<EffectId>,
    pub rechargeable: BTreeSet<EffectId>,
    pub spsummon_count_eff: BTreeSet<EffectId>,
    pub disable_check_set: BTreeSet<CardId>,
    /// `grant_effect_container grant_effect` — granter -> (card -> effect).
    pub grant_effect: BTreeMap<EffectId, BTreeMap<CardId, EffectId>>,
    /// sorted view of grant_effect keys by initial_id (kept for parity).
    pub grant_sorted: BTreeMap<u32, EffectId>,
}

/// Port of `struct field_info` (field.h).
#[derive(Debug, Clone, Copy, Default)]
pub struct FieldInfo {
    pub event_id: u32,
    pub field_id: u32,
    pub copy_id: u16,
    pub turn_id: i16,
    pub turn_id_by_player: [i16; 2],
    pub card_id: u32,
    pub phase: u16,
    pub turn_player: u8,
    pub priorities: [u8; 2],
    pub can_shuffle: bool,
}

/// Port of `struct lpcost` (field.h).
#[derive(Debug, Clone, Copy, Default)]
pub struct LpCost {
    pub count: i32,
    pub amount: i32,
    pub lpstack: [i32; 8],
}

/// Port of `return_card_generic<card*>` (field.h).
#[derive(Debug, Clone, Default)]
pub struct ReturnCard {
    pub canceled: bool,
    pub list: Vec<CardId>,
}

impl ReturnCard {
    pub fn clear(&mut self) {
        self.canceled = false;
        self.list.clear();
    }
}

/// Port of `return_card_generic<std::pair<uint32_t, uint32_t>>`.
#[derive(Debug, Clone, Default)]
pub struct ReturnCardCode {
    pub canceled: bool,
    pub list: Vec<(u32, u32)>,
}

impl ReturnCardCode {
    pub fn clear(&mut self) {
        self.canceled = false;
        self.list.clear();
    }
}

/// Port of `struct action_value_t` (field.h, in processor).
#[derive(Debug, Clone, Copy, Default)]
pub struct ActionValue {
    pub check_function: i32,
    pub player_amount: [u16; 2],
}

/// Port of `struct chain_limit_t` (field.h).
#[derive(Debug, Clone, Copy, Default)]
pub struct ChainLimit {
    pub function: i32,
    pub player: i32,
}

/// The live engine state — port of the `processor core` member of
/// `class field` (field.h). The processor unit queue lives in
/// [`crate::processor`]; everything else (prompt lists, event lists,
/// turn counters, flags) is here.
#[derive(Debug, Clone, Default)]
pub struct Processor {
    pub just_sent_cards: BTreeSet<CardId>,
    pub select_cards: Vec<CardId>,
    pub select_cards_codes: Vec<(u32, u32)>,
    pub unselect_cards: Vec<CardId>,
    pub summonable_cards: Vec<CardId>,
    pub spsummonable_cards: Vec<CardId>,
    pub repositionable_cards: Vec<CardId>,
    pub msetable_cards: Vec<CardId>,
    pub ssetable_cards: Vec<CardId>,
    pub attackable_cards: Vec<CardId>,
    pub select_effects: Vec<EffectId>,
    pub select_options: Vec<u64>,
    pub must_select_cards: Vec<CardId>,
    pub point_event: VecDeque<Tevent>,
    pub instant_event: VecDeque<Tevent>,
    pub queue_event: VecDeque<Tevent>,
    pub delayed_activate_event: VecDeque<Tevent>,
    pub full_event: VecDeque<Tevent>,
    pub used_event: VecDeque<Tevent>,
    pub single_event: VecDeque<Tevent>,
    pub solving_event: VecDeque<Tevent>,
    pub sub_solving_event: VecDeque<Tevent>,
    pub select_chains: Vec<Chain>,
    pub current_chain: Vec<Chain>,
    pub real_chain_count: i32,
    /// delayed effect collections (script-driven; kept for parity).
    pub delayed_quick_tmp: BTreeSet<(EffectId, Tevent)>,
    pub delayed_quick: BTreeSet<(EffectId, Tevent)>,
    pub quick_f_chain: BTreeMap<EffectId, Chain>,
    pub leave_confirmed: BTreeSet<CardId>,
    pub special_summoning: BTreeSet<CardId>,
    pub ss_tograve_set: BTreeSet<CardId>,
    pub equiping_cards: BTreeSet<CardId>,
    pub control_adjust_set: [BTreeSet<CardId>; 2],
    pub unique_destroy_set: BTreeSet<CardId>,
    pub self_destroy_set: BTreeSet<CardId>,
    pub self_tograve_set: BTreeSet<CardId>,
    pub trap_monster_adjust_set: [BTreeSet<CardId>; 2],
    pub release_cards: BTreeSet<CardId>,
    pub release_cards_ex: BTreeSet<CardId>,
    pub release_cards_ex_oneof: BTreeSet<CardId>,
    pub battle_destroy_rep: BTreeSet<CardId>,
    pub fusion_materials: BTreeSet<CardId>,
    pub operated_set: BTreeSet<CardId>,
    pub discarded_set: BTreeSet<CardId>,
    pub destroy_canceled: BTreeSet<CardId>,
    pub delayed_enable_set: BTreeSet<CardId>,
    pub set_group_pre_set: BTreeSet<CardId>,
    pub set_group_set: BTreeSet<CardId>,
    pub disfield_effects: Vec<EffectId>,
    pub extra_mzone_effects: Vec<EffectId>,
    pub extra_szone_effects: Vec<EffectId>,
    pub reseted_effects: BTreeSet<EffectId>,
    pub readjust_map: BTreeMap<CardId, u32>,
    pub unique_cards: [BTreeSet<CardId>; 2],
    pub effect_count_code: BTreeMap<u64, u32>,
    pub effect_count_code_duel: BTreeMap<u64, u32>,
    pub effect_count_code_chain: BTreeMap<u64, u32>,
    pub spsummon_once_map: [BTreeMap<u32, u32>; 2],
    pub spsummon_once_map_rst: [BTreeMap<u32, u32>; 2],
    pub global_flag: u32,
    pub pre_field: [u32; 2],
    pub opp_mzone: BTreeSet<u32>,
    pub chain_limit: Vec<ChainLimit>,
    pub chain_limit_p: Vec<ChainLimit>,
    pub chain_solving: bool,
    pub conti_solving: bool,
    pub win_player: u8,
    pub win_reason: u8,
    pub re_adjust: bool,
    pub reason_effect: EffectId,
    pub reason_player: u8,
    pub summoning_card: CardId,
    pub summoning_proc_group_type: u32,
    pub summon_depth: u8,
    pub summon_cancelable: u8,
    pub attacker: CardId,
    pub attack_target: CardId,
    pub set_forced_attack: bool,
    pub forced_attacker: CardId,
    pub forced_attack_target: CardId,
    pub must_use_mats: crate::group::GroupId,
    pub only_use_mats: crate::group::GroupId,
    pub forced_summon_minc: i32,
    pub forced_summon_maxc: i32,
    pub attack_cancelable: bool,
    pub attack_cost_paid: u8,
    pub attack_rollback: bool,
    pub effect_damage_step: u8,
    pub battle_damage: [i32; 2],
    pub summon_count: [i32; 2],
    pub extra_summon: [u8; 2],
    pub spe_effect: [i32; 2],
    /// `uint64_t duel_options` — the OCG_DuelOptions.flags copy.
    pub duel_options: u64,
    pub copy_reset: u32,
    pub copy_reset_count: u8,
    pub last_control_changed_id: u32,
    pub set_group_used_zones: u32,
    pub set_group_seq: [u8; 7],
    pub dice_results: Vec<u8>,
    pub coin_results: Vec<bool>,
    pub to_bp: bool,
    pub to_m2: bool,
    pub to_ep: bool,
    pub skip_m2: bool,
    pub chain_attack: bool,
    pub chain_attacker_id: u32,
    pub chain_attack_target: CardId,
    pub attack_player: u8,
    pub selfdes_disabled: bool,
    pub overdraw: [bool; 2],
    pub check_level: i32,
    pub shuffle_check_disabled: bool,
    pub shuffle_hand_check: [bool; 2],
    pub shuffle_deck_check: [bool; 2],
    pub deck_reversed: bool,
    pub remove_brainwashing: bool,
    pub flip_delayed: bool,
    pub damage_calculated: bool,
    pub hand_adjusted: bool,
    pub summon_state_count: [u8; 2],
    pub normalsummon_state_count: [u8; 2],
    pub flipsummon_state_count: [u8; 2],
    pub spsummon_state_count: [u8; 2],
    pub spsummon_state_count_rst: [u8; 2],
    pub spsummon_state_count_tmp: [u8; 2],
    pub spsummon_rst: bool,
    pub attack_state_count: [u8; 2],
    pub battle_phase_count: [u8; 2],
    pub battled_count: [u8; 2],
    pub phase_action: bool,
    pub hint_timing: [u32; 2],
    pub current_player: u8,
    pub conti_player: u8,
    pub force_turn_end: bool,
    pub summon_counter: BTreeMap<u32, ActionValue>,
    pub normalsummon_counter: BTreeMap<u32, ActionValue>,
    pub spsummon_counter: BTreeMap<u32, ActionValue>,
    pub flipsummon_counter: BTreeMap<u32, ActionValue>,
    pub attack_counter: BTreeMap<u32, ActionValue>,
    pub chain_counter: BTreeMap<u32, ActionValue>,
    /// `processor_list units` — the main processor queue
    /// (`std::list<processor_unit>` in field.h's `struct processor`).
    pub units: VecDeque<crate::processor::ProcessorUnit>,
    /// `processor_list subunits` — spliced to the front of `units`.
    pub subunits: VecDeque<crate::processor::ProcessorUnit>,
    /// `std::optional<processor_unit> reserved` (kept for parity).
    pub reserved: Option<Box<crate::processor::ProcessorUnit>>,
    /// `ProgressiveBuffer returns` — the client response buffer.
    pub returns: crate::progressive_buffer::ProgressiveBuffer,
}

impl Processor {
    /// `core.new_fchain.clear()` & friends (Turn processor's repeated
    /// chain-list resets — the lists themselves are part of the chain
    /// port; the event lists that exist are cleared).
    pub fn new_fchain_clear(&mut self) {
        self.quick_f_chain.clear();
        self.delayed_quick_tmp.clear();
    }

    /// Port of `processor::get_counter_map(ActivityType)` (field.h).
    pub fn get_counter_map(&mut self, counter_type: crate::common::ActivityType) -> &mut BTreeMap<u32, ActionValue> {
        use crate::common::ActivityType::*;
        match counter_type {
            Summon => &mut self.summon_counter,
            NormalSummon => &mut self.normalsummon_counter,
            SpSummon => &mut self.spsummon_counter,
            FlipSummon => &mut self.flipsummon_counter,
            Attack => &mut self.attack_counter,
            Chain => &mut self.chain_counter,
            BattlePhase => unreachable!("get_counter_map: ACTIVITY_BATTLE_PHASE has no map"),
        }
    }
}

/// Port of `class field` (field.h) — the game board + engine state.
#[derive(Debug, Clone, Default)]
pub struct Field {
    pub player: [PlayerInfo; 2],
    pub temp_card: CardId,
    pub infos: FieldInfo,
    pub effects: FieldEffect,
    pub core: Processor,
    pub returns: crate::progressive_buffer::ProgressiveBuffer,
    pub return_cards: ReturnCard,
    pub return_card_codes: ReturnCardCode,
    pub nil_event: Tevent,
}

/// Result of [`Field::add_card`] — the zone insert happened; the duel
/// wrapper applies these to the card's state (the C++ method wrote
/// them straight onto the card through its pointer).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AddCardOutcome {
    pub pcard: CardId,
    pub controler: u8,
    pub location: u8,
    pub sequence: u32,
    /// sendto_param.position override when the location was
    /// redirected (extra-deck monster / pendulum rules).
    pub sendto_position: u8,
    pub pzone: bool,
}


impl Field {
    /// Port of `field::field(duel*, const OCG_DuelOptions&)` (field.cpp).
    pub fn new(options: &crate::types::OcgDuelOptions) -> Self {
        let mut f = Self {
            player: [PlayerInfo::new(&options.team1), PlayerInfo::new(&options.team2)],
            ..Default::default()
        };
        f.core.duel_options = options.flags;
        f.infos.event_id = 1;
        f.infos.field_id = 1;
        f.infos.card_id = 1;
        f.infos.turn_id = 0;
        f.infos.turn_id_by_player = [0, 0];
        f.infos.turn_player = 0;
        f.infos.phase = 0;
        f.infos.can_shuffle = true;
        f.core.win_player = 5;
        f.core.reason_player = PLAYER_NONE as u8;
        f.core.conti_player = PLAYER_NONE as u8;
        f.core.current_chain = Vec::new();
        f.core.attacker = CardId::NONE;
        f.core.attack_target = CardId::NONE;
        f.core.chain_attack_target = CardId::NONE;
        f.core.reason_effect = EffectId::NONE;
        f.core.summoning_card = CardId::NONE;
        f.core.forced_attacker = CardId::NONE;
        f.core.forced_attack_target = CardId::NONE;
        f.core.must_use_mats = crate::group::GroupId::NONE;
        f.core.only_use_mats = crate::group::GroupId::NONE;
        f.nil_event.event_code = 0;
        f.nil_event.event_cards = crate::group::GroupId::NONE;
        f.nil_event.event_player = PLAYER_NONE as u8;
        f.nil_event.event_value = 0;
        f.nil_event.reason = 0;
        f.nil_event.reason_effect = EffectId::NONE;
        f.nil_event.reason_player = PLAYER_NONE as u8;
        f
    }

    /// Port of `field::is_flag(uint64_t)` (field.cpp).
    #[inline]
    pub fn is_flag(&self, flag: u64) -> bool {
        self.core.duel_options & flag == flag
    }

    // ---- processor unit queue accessors (processor.cpp driving) ----

    #[inline]
    pub fn core_units(&self) -> &VecDeque<crate::processor::ProcessorUnit> {
        &self.core.units
    }
    #[inline]
    pub fn core_units_mut(&mut self) -> &mut VecDeque<crate::processor::ProcessorUnit> {
        &mut self.core.units
    }
    #[inline]
    pub fn core_units_sub(&self) -> &VecDeque<crate::processor::ProcessorUnit> {
        &self.core.subunits
    }
    #[inline]
    pub fn core_units_sub_mut(&mut self) -> &mut VecDeque<crate::processor::ProcessorUnit> {
        &mut self.core.subunits
    }
    #[inline]
    pub fn core_units_front(&self) -> Option<&crate::processor::ProcessorUnit> {
        self.core.units.front()
    }
    #[inline]
    pub fn core_units_front_mut(&mut self) -> Option<&mut crate::processor::ProcessorUnit> {
        self.core.units.front_mut()
    }
    #[inline]
    pub fn core_units_pop(&mut self) -> Option<crate::processor::ProcessorUnit> {
        self.core.units.pop_front()
    }
    #[inline]
    pub fn core_units_take(&mut self) -> VecDeque<crate::processor::ProcessorUnit> {
        std::mem::take(&mut self.core.units)
    }
    /// `emplace_process<T>(step, args...)` — pushes onto subunits.
    pub fn emplace_unit(&mut self, unit: crate::processor::ProcessorUnit) {
        self.core.subunits.push_back(unit);
    }

    /// Port of `field::has_separate_pzone(uint8_t)` (field.cpp).
    pub fn has_separate_pzone(&self, _p: u8) -> bool {
        self.is_flag(DUEL_SEPARATE_PZONE as u64)
    }

    /// Port of `field::get_pzone_index(uint8_t seq, uint8_t p)` (field.cpp).
    pub fn get_pzone_index(&self, seq: u8, p: u8) -> u8 {
        if seq > 1 {
            return 0;
        }
        if self.has_separate_pzone(p) {
            return seq + 6; // 6 and 7
        }
        if self.is_flag(DUEL_3_COLUMNS_FIELD as u64) {
            return seq * 2 + 1; // 1 and 3
        }
        seq * 4 // 0 and 4
    }

    /// Port of `field::get_pzone_zones_flag()` (field.cpp).
    pub fn get_pzone_zones_flag(&self) -> u32 {
        let mut flag: u32 = 0;
        if !self.has_separate_pzone(0) {
            flag |= 0xC000;
        }
        if !self.has_separate_pzone(1) {
            flag |= 0xC000 << 16;
        }
        flag
    }

    /// Port of `field::is_field_location_valid(uint32_t, uint32_t)` (field.cpp).
    pub fn is_field_location_valid(&self, mut location: u32, mut sequence: u32) -> bool {
        if location == LOCATION_EMZONE {
            sequence += 5;
            location = LOCATION_MZONE;
        }
        if location == LOCATION_MMZONE {
            location = LOCATION_MZONE;
            sequence += u32::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
        }
        if location == LOCATION_STZONE {
            location = LOCATION_SZONE;
            sequence += u32::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
        }
        if location & LOCATION_ONFIELD == 0 {
            return true;
        }
        match location {
            LOCATION_MZONE => sequence < 7,
            LOCATION_SZONE => sequence < 8,
            LOCATION_FZONE => sequence < 2,
            LOCATION_PZONE => sequence < 3,
            _ => true,
        }
    }

    /// Port of `field::is_location_useable(uint32_t, uint32_t, uint32_t)`
    /// (field.cpp) — including the shared extra-monster-zone mirroring
    /// (team 0 seq 5/6 conflicts with team 1 seq 6/5).
    pub fn is_location_useable(&self, playerid: u8, mut location: u32, mut sequence: u32) -> bool {
        let flag = self.player[playerid as usize].disabled_location
            | self.player[playerid as usize].used_location;
        if location == LOCATION_EMZONE {
            sequence += 5;
            location = LOCATION_MZONE;
        }
        if location == LOCATION_MMZONE {
            location = LOCATION_MZONE;
            sequence += u32::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
        }
        if location == LOCATION_STZONE {
            location = LOCATION_SZONE;
            sequence += u32::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
        }
        if location == LOCATION_MZONE {
            if flag & (0x1u32 << sequence) != 0 {
                return false;
            }
            if sequence >= 5 {
                let oppo = self.player[1 - playerid as usize].disabled_location
                    | self.player[1 - playerid as usize].used_location;
                if oppo & (0x1u32 << (11 - sequence)) != 0 {
                    return false;
                }
            }
        } else if location == LOCATION_SZONE {
            if flag & (0x100u32 << sequence) != 0 {
                return false;
            }
        } else if location == LOCATION_FZONE {
            if flag & (0x100u32 << (5 + sequence)) != 0 {
                return false;
            }
        } else if location == LOCATION_PZONE {
            if !self.is_flag(DUEL_PZONE as u64) {
                return false;
            }
            if flag & (0x100u32 << self.get_pzone_index(sequence as u8, playerid)) != 0 {
                return false;
            }
        }
        true
    }

    /// Port of `field::get_field_card(uint32_t, uint32_t, uint32_t)`
    /// (field.cpp) — includes every symbolic location resolution.
    pub fn get_field_card(&self, playerid: u8, location: u32, sequence: u32) -> Option<CardId> {
        let p = self.player.get(playerid as usize)?;
        match location {
            LOCATION_MZONE => p.list_mzone.get(sequence as usize).copied().flatten(),
            LOCATION_MMZONE => {
                if self.is_flag(DUEL_3_COLUMNS_FIELD as u64) {
                    if sequence < 3 {
                        p.list_mzone.get((sequence + 1) as usize).copied().flatten()
                    } else {
                        None
                    }
                } else if sequence < 5 {
                    p.list_mzone.get(sequence as usize).copied().flatten()
                } else {
                    None
                }
            }
            LOCATION_EMZONE => {
                if sequence < 2 {
                    p.list_mzone.get((sequence + 5) as usize).copied().flatten()
                } else {
                    None
                }
            }
            LOCATION_SZONE => p.list_szone.get(sequence as usize).copied().flatten(),
            LOCATION_STZONE => {
                if self.is_flag(DUEL_3_COLUMNS_FIELD as u64) {
                    if sequence < 3 {
                        p.list_szone.get((sequence + 1) as usize).copied().flatten()
                    } else {
                        None
                    }
                } else if sequence < 5 {
                    p.list_szone.get(sequence as usize).copied().flatten()
                } else {
                    None
                }
            }
            LOCATION_FZONE => {
                if sequence == 0 {
                    p.list_szone.get(5).copied().flatten()
                } else {
                    None
                }
            }
            LOCATION_PZONE => {
                if sequence < 2 {
                    p.list_szone
                        .get(self.get_pzone_index(sequence as u8, playerid) as usize)
                        .copied()
                        .flatten()
                        .filter(|&c| {
                            // resolved by caller through the arena for the
                            // pzone flag check; the core checks it there
                            let _ = c;
                            true
                        })
                } else {
                    None
                }
            }
            LOCATION_DECK => p.list_main.get(sequence as usize).copied(),
            LOCATION_HAND => p.list_hand.get(sequence as usize).copied(),
            LOCATION_GRAVE => p.list_grave.get(sequence as usize).copied(),
            LOCATION_REMOVED => p.list_remove.get(sequence as usize).copied(),
            LOCATION_EXTRA => p.list_extra.get(sequence as usize).copied(),
            _ => None,
        }
    }

    /// Port of `field::reset_sequence(uint8_t, uint8_t)` (field.cpp) —
    /// after a pile removal every card's sequence must be re-stamped to
    /// its new index; returns the (card, sequence) stamps for the caller
    /// to apply through the arena.
    pub fn reset_sequence(&mut self, playerid: u8, location: u8) -> Vec<(CardId, u32)> {
        let p = &self.player[playerid as usize];
        let list: &[CardId] = match location {
            l if l == LOCATION_DECK as u8 => &p.list_main,
            l if l == LOCATION_HAND as u8 => &p.list_hand,
            l if l == LOCATION_GRAVE as u8 => &p.list_grave,
            l if l == LOCATION_REMOVED as u8 => &p.list_remove,
            l if l == LOCATION_EXTRA as u8 => &p.list_extra,
            _ => return Vec::new(),
        };
        list.iter().enumerate().map(|(i, &c)| (c, i as u32)).collect()
    }

    /// Port of `field::add_card(uint8_t, card*, uint8_t, uint8_t, bool)`
    /// (field.cpp). `cards` is the duel arena (the method consults card
    /// data for the extra-deck / pendulum / fusion redirections).
    /// Returns `None` when the add was rejected; the caller
    /// (`Duel::field_add_card`) applies the outcome onto the card.
    pub fn add_card(
        &mut self,
        playerid: u8,
        pcard: CardId,
        mut location: u8,
        sequence: u8,
        pzone: bool,
        cards: &[Card],
    ) -> Option<AddCardOutcome> {
        let card = &cards[pcard.0 as usize];
        if card.current.location != 0 {
            return None;
        }
        if !self.is_location_useable(playerid, location as u32, sequence as u32) {
            return None;
        }
        let mut sendto_position = card.sendto_param.position;
        let mut extra_p = false;
        // explicitly allow fusion spell cards to start in the extra
        let is_extra_monster = card.is_extra_deck_monster();
        if is_extra_monster || (card.data.r#type & TYPE_FUSION) != 0 {
            if location & (LOCATION_HAND | LOCATION_DECK) as u8 != 0 {
                location = LOCATION_EXTRA as u8;
                sendto_position = POS_FACEDOWN_DEFENSE as u8;
            }
        } else if location == LOCATION_EXTRA as u8 {
            if (card.data.r#type & TYPE_PENDULUM) == 0 || (sendto_position & POS_FACEUP as u8) == 0 {
                location = LOCATION_DECK as u8;
                sendto_position = POS_FACEDOWN_DEFENSE as u8;
            }
        }

        let mut seq: u32 = sequence as u32;
        let p = &mut self.player[playerid as usize];
        match location {
            l if l == LOCATION_MZONE as u8 => {
                p.list_mzone[sequence as usize] = Some(pcard);
                seq = sequence as u32;
            }
            l if l == LOCATION_SZONE as u8 => {
                p.list_szone[sequence as usize] = Some(pcard);
                seq = sequence as u32;
            }
            l if l == LOCATION_DECK as u8 => {
                if sequence == 0 {
                    // deck top
                    p.list_main.push(pcard);
                    seq = (p.list_main.len() - 1) as u32;
                } else if sequence == 1 {
                    // deck bottom
                    p.list_main.insert(0, pcard);
                    seq = 0;
                } else {
                    // deck top & shuffle
                    p.list_main.push(pcard);
                    seq = (p.list_main.len() - 1) as u32;
                    if !self.core.shuffle_check_disabled {
                        self.core.shuffle_deck_check[playerid as usize] = true;
                    }
                }
                sendto_position = POS_FACEDOWN as u8;
            }
            l if l == LOCATION_HAND as u8 => {
                p.list_hand.push(pcard);
                seq = (p.list_hand.len() - 1) as u32;
                // the public-effect check is script-driven; base = facedown
                let pos = if false {
                    POS_FACEUP as u8
                } else {
                    POS_FACEDOWN as u8
                };
                sendto_position = pos;
                if (card.current.reason & REASON_DRAW) == 0 && !self.core.shuffle_check_disabled {
                    self.core.shuffle_hand_check[playerid as usize] = true;
                }
            }
            l if l == LOCATION_GRAVE as u8 => {
                p.list_grave.push(pcard);
                seq = (p.list_grave.len() - 1) as u32;
            }
            l if l == LOCATION_REMOVED as u8 => {
                p.list_remove.push(pcard);
                seq = (p.list_remove.len() - 1) as u32;
            }
            l if l == LOCATION_EXTRA as u8 => {
                let is_pendulum_faceup =
                    (card.data.r#type & TYPE_PENDULUM) != 0 && (sendto_position & POS_FACEUP as u8) != 0;
                if is_pendulum_faceup {
                    // pendulum face-up cards sit BEFORE the existing pendulum block
                    let insert_at = p.list_extra.len() - p.extra_p_count as usize;
                    p.list_extra.insert(insert_at, pcard);
                } else if p.extra_p_count == 0 {
                    p.list_extra.push(pcard);
                } else {
                    let insert_at = p.list_extra.len() - p.extra_p_count as usize;
                    p.list_extra.insert(insert_at, pcard);
                }
                if is_pendulum_faceup {
                    p.extra_p_count += 1;
                    extra_p = true;
                }
                seq = p
                    .list_extra
                    .iter()
                    .position(|&c| c == pcard)
                    .map(|i| i as u32)
                    .unwrap_or(0);
            }
            _ => return None, // unknown location: nothing matched (C++ switch default)
        }

        // zone occupancy bookkeeping
        if location == LOCATION_MZONE as u8 {
            self.player[playerid as usize].used_location |= 1 << sequence;
        }
        if location == LOCATION_SZONE as u8 {
            self.player[playerid as usize].used_location |= 256 << sequence;
        }
        let _ = extra_p;
        Some(AddCardOutcome {
            pcard,
            controler: playerid,
            location,
            sequence: seq,
            sendto_position,
            pzone,
        })
    }

    /// Port of `field::remove_card(card*)` (field.cpp) — returns the
    /// card's location so the caller can stamp its state (the arena
    /// mutation happens in `Duel::field_remove_card`).
    pub fn remove_card(&mut self, pcard: CardId, cards: &[Card]) -> Option<(u8, u8, u32, u32)> {
        let card = &cards[pcard.0 as usize];
        if card.current.controler == PLAYER_NONE as u8 || card.current.location == 0 {
            return None;
        }
        let playerid = card.current.controler;
        let location = card.current.location;
        let sequence = card.current.sequence;
        let p = &mut self.player[playerid as usize];
        match location {
            l if l == LOCATION_MZONE as u8 => {
                p.list_mzone[sequence as usize] = None;
                self.player[playerid as usize].used_location &= !(1 << sequence);
            }
            l if l == LOCATION_SZONE as u8 => {
                p.list_szone[sequence as usize] = None;
                self.player[playerid as usize].used_location &= !(256 << sequence);
            }
            l if l == LOCATION_DECK as u8 => {
                p.list_main.remove(sequence as usize);
                if !self.core.shuffle_check_disabled {
                    self.core.shuffle_deck_check[playerid as usize] = true;
                }
            }
            l if l == LOCATION_HAND as u8 => {
                let idx = p.list_hand.iter().position(|&c| c == pcard)?;
                p.list_hand.remove(idx);
                if !self.core.shuffle_check_disabled {
                    self.core.shuffle_hand_check[playerid as usize] = false;
                }
            }
            l if l == LOCATION_GRAVE as u8 => {
                p.list_grave.remove(sequence as usize);
            }
            l if l == LOCATION_REMOVED as u8 => {
                p.list_remove.remove(sequence as usize);
            }
            l if l == LOCATION_EXTRA as u8 => {
                p.list_extra.remove(sequence as usize);
                if (card.data.r#type & TYPE_PENDULUM) != 0
                    && (card.current.position & POS_FACEUP) != 0
                {
                    p.extra_p_count = p.extra_p_count.saturating_sub(1);
                }
            }
            _ => {}
        }
        if !self.core.current_chain.is_empty() {
            self.core.just_sent_cards.insert(pcard);
        }
        Some((playerid, location, sequence, card.current.position))
    }

    /// Port of `field::shuffle(uint8_t, uint8_t)` (field.cpp) — Fisher-
    /// Yates via the engine RNG, plus the MSG_SHUFFLE message emission
    /// (through the `emit` callback so this module stays duel-agnostic).
    pub fn shuffle(&mut self, playerid: u8, location: u8, rng: &mut crate::rng::Xoshiro256StarStar, cards: &mut [Card]) {
        match location as u32 {
            LOCATION_DECK => {
                let list = &mut self.player[playerid as usize].list_main;
                let snapshot = list.clone();
                rng.shuffle(list);
                // stamp new sequences
                let stamp: Vec<(CardId, u32)> = list
                    .iter()
                    .enumerate()
                    .map(|(i, &c)| (c, i as u32))
                    .collect();
                for (cid, seq) in stamp {
                    cards[cid.0 as usize].current.sequence = seq;
                }
                // MSG_SHUFFLE_DECK emission is done by the duel wrapper
                let _ = snapshot;
            }
            LOCATION_HAND => {
                let list = &mut self.player[playerid as usize].list_hand;
                rng.shuffle(list);
                let stamp: Vec<(CardId, u32)> = list
                    .iter()
                    .enumerate()
                    .map(|(i, &c)| (c, i as u32))
                    .collect();
                for (cid, seq) in stamp {
                    cards[cid.0 as usize].current.sequence = seq;
                }
            }
            LOCATION_EXTRA => {
                let list = &mut self.player[playerid as usize].list_extra;
                let pcount = self.player[playerid as usize].extra_p_count as usize;
                let split_at = list.len() - pcount;
                let (non_p, pend) = list.split_at_mut(split_at);
                rng.shuffle(non_p);
                rng.shuffle(pend);
                let stamp: Vec<(CardId, u32)> = list
                    .iter()
                    .enumerate()
                    .map(|(i, &c)| (c, i as u32))
                    .collect();
                for (cid, seq) in stamp {
                    cards[cid.0 as usize].current.sequence = seq;
                }
            }
            _ => {}
        }
    }

    /// Port of `field::reverse_deck(uint8_t)` (field.cpp).
    pub fn reverse_deck(&mut self, playerid: u8, cards: &mut [Card]) {
        let p = &mut self.player[playerid as usize];
        p.list_main.reverse();
        let stamp: Vec<(CardId, u32)> = p
            .list_main
            .iter()
            .enumerate()
            .map(|(i, &c)| (c, i as u32))
            .collect();
        for (cid, seq) in stamp {
            cards[cid.0 as usize].current.sequence = seq;
        }
    }

    /// Port of `field::swap_deck_and_grave(uint8_t)` (field.cpp) — the
    /// zone move is done through the duel wrapper; here only the raw
    /// list swap + stamps (kept for the operations port).
    pub fn swap_deck_and_grave_lists(&mut self, playerid: u8) {
        let p = &mut self.player[playerid as usize];
        std::mem::swap(&mut p.list_main, &mut p.list_grave);
    }

    /// Port of `field::get_draw_count(uint8_t)` (field.cpp) — base draw
    /// count with the once-per-turn flags (effect-driven parts pending
    /// the interpreter; the base path is the player's draw_count).
    pub fn get_draw_count(&self, playerid: u8) -> i32 {
        let _ = playerid;
        self.player[playerid as usize].draw_count
    }

    /// `field_used_count` lookup table (field.h): popcnt of each mask.
    pub fn field_used_count(mask: u32) -> i32 {
        crate::bit::popcnt32(mask) as i32
    }

    /// Port of `field::get_player_count(uint8_t)` (field.cpp).
    pub fn get_player_count(&self, playerid: u8) -> usize {
        self.player[playerid as usize]
            .extra_lists_main
            .len()
            .saturating_sub(0)
            + 1
    }

    // ============================================================
    // USEABLE-COUNT FAMILY (field.cpp) — base paths
    // ============================================================
    //
    // The C++ functions consult `EFFECT_MAX_MZONE` / `EFFECT_MAX_SZONE` /
    // `EFFECT_MUST_USE_MZONE` through `filter_player_effect`; with no
    // interpreter-registered effects the effect sets are empty, so these
    // ports are the exact base path (the effect-driven `min`/`res &=`
    // loops land with the interpreter port — TODO(effects)).

    /// Port of `uint32_t field::get_forced_zones(card*, uint8_t, uint8_t,
    /// uint32_t, LOCATION_REASON)` (field.cpp) — base: no MUST_USE_MZONE
    /// effects, so the result is the full mask.
    pub fn get_forced_zones(&self, _pcard: Option<CardId>, _playerid: u8, location: u32, uplayer: u8) -> u32 {
        if location != LOCATION_MZONE {
            return 0xff;
        }
        // res = 0xff7fff7f, then & 0xff (self side) or >>16 &0xff (other side)
        let _ = uplayer;
        0x7f
    }

    /// Port of `int32_t field::get_tofield_count(card*, uint8_t, uint8_t,
    /// uint32_t, LOCATION_REASON, uint32_t, uint32_t*)` (field.cpp).
    pub fn get_tofield_count(
        &self,
        pcard: Option<CardId>,
        playerid: u8,
        location: u32,
        uplayer: u8,
        _reason: u32,
        zone: u32,
        list: Option<&mut u32>,
    ) -> i32 {
        if location != LOCATION_MZONE && location != LOCATION_SZONE {
            return 0;
        }
        let mut flag = self.player[playerid as usize].disabled_location
            | self.player[playerid as usize].used_location;
        if location == LOCATION_MZONE {
            flag |= !self.get_forced_zones(pcard, playerid, location, uplayer);
            flag = (flag | !zone) & 0x1f;
        } else {
            flag = ((flag >> 8) | !zone) & 0x1f;
        }
        let count = 5 - Self::field_used_count(flag);
        if location == LOCATION_MZONE {
            flag |= (1 << 5) | (1 << 6);
        }
        if let Some(list) = list {
            *list = flag;
        }
        count
    }

    /// Port of `int32_t field::get_mzone_limit(uint8_t, uint8_t,
    /// LOCATION_REASON)` (field.cpp) — base: max 5 (7 with EMZONE), minus
    /// the used count incl. occupied EM slots.
    pub fn get_mzone_limit(&self, playerid: u8, _uplayer: u8) -> i32 {
        let used_flag = self.player[playerid as usize].used_location & 0x1f;
        let mut max = 5;
        let mut used_count = Self::field_used_count(used_flag);
        if self.is_flag(DUEL_EMZONE as u64) {
            max = 7;
            if self.player[playerid as usize].list_mzone[5].is_some() {
                used_count += 1;
            }
            if self.player[playerid as usize].list_mzone[6].is_some() {
                used_count += 1;
            }
        }
        // TODO(effects): EFFECT_MAX_MZONE player-effect clamp
        max - used_count
    }

    /// Port of `int32_t field::get_szone_limit(uint8_t, uint8_t,
    /// LOCATION_REASON)` (field.cpp) — base: 5 minus the szone used count.
    pub fn get_szone_limit(&self, playerid: u8, _uplayer: u8) -> i32 {
        let used_flag = (self.player[playerid as usize].used_location >> 8) & 0x1f;
        // TODO(effects): EFFECT_MAX_SZONE player-effect clamp
        5 - Self::field_used_count(used_flag)
    }

    /// Port of `int32_t field::get_useable_count_other(card*, uint8_t,
    /// uint8_t, uint8_t, LOCATION_REASON, uint32_t, uint32_t*)` (field.cpp).
    pub fn get_useable_count_other(
        &self,
        pcard: Option<CardId>,
        playerid: u8,
        location: u32,
        uplayer: u8,
        reason: u32,
        zone: u32,
        list: Option<&mut u32>,
    ) -> i32 {
        let mut count = self.get_tofield_count(pcard, playerid, location, uplayer, reason, zone, None);
        let limit = if location == LOCATION_MZONE {
            self.get_mzone_limit(playerid, uplayer)
        } else {
            self.get_szone_limit(playerid, uplayer)
        };
        if count > limit {
            count = limit;
        }
        // the `list` out-param is filled by get_tofield_count's flag
        // computation even when the count got clamped
        if list.is_some() {
            let mut l = 0u32;
            self.get_tofield_count(pcard, playerid, location, uplayer, reason, zone, Some(&mut l));
            if let Some(list) = list {
                *list = l;
            }
        }
        count
    }

    /// Port of `int32_t field::get_useable_count(card*, uint8_t, uint8_t,
    /// uint8_t, LOCATION_REASON, uint32_t, uint32_t*)` (field.cpp).
    /// The extra-deck (`fromex`) rule-4 path is TODO(ops): it needs the
    /// link-state checks (`check_extra_link`) and
    /// `get_rule_zone_fromex` from the link port.
    pub fn get_useable_count(
        &self,
        pcard: Option<CardId>,
        playerid: u8,
        location: u32,
        uplayer: u8,
        reason: u32,
        zone: u32,
        list: Option<&mut u32>,
    ) -> i32 {
        // TODO(ops): the MZONE + pcard-in-EXTRA branch dispatches to
        // get_useable_count_fromex (rule 4)
        self.get_useable_count_other(pcard, playerid, location, uplayer, reason, zone, list)
    }

    // ============================================================
    // FIELD FILTERS (field.cpp)
    // ============================================================

    /// Port of `int32_t field::filter_field_card(uint8_t self, uint32_t
    /// location1, uint32_t location2, group* pgroup)` (field.cpp) — the
    /// Duel.GetFieldGroup body. `pgroup == None` is the count-only form.
    pub fn filter_field_card(
        &self,
        mut self_: u8,
        location1: u32,
        location2: u32,
        cards: &[Card],
        mut pgroup: Option<&mut BTreeSet<CardId>>,
    ) -> usize {
        if self_ != 0 && self_ != 1 {
            return 0;
        }
        let mut location = location1;
        let mut count = 0usize;
        let insert = |pgroup: &mut Option<&mut BTreeSet<CardId>>, cid: CardId| {
            if let Some(g) = pgroup.as_deref_mut() {
                g.insert(cid);
            }
        };
        for _p in 0..2u32 {
            let pl = &self.player[self_ as usize];
            if location & LOCATION_MZONE != 0 {
                for cid in pl.list_mzone.iter().flatten() {
                    let st = cards[cid.0 as usize].get_status(STATUS_SUMMONING | STATUS_SPSUMMON_STEP);
                    if st == 0 {
                        insert(&mut pgroup, *cid);
                        count += 1;
                    }
                }
            } else {
                if location & LOCATION_MMZONE != 0 {
                    let start = usize::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
                    let end = 5usize;
                    for cid in pl.list_mzone[start..end].iter().flatten() {
                        insert(&mut pgroup, *cid);
                        count += 1;
                    }
                }
                if location & LOCATION_EMZONE != 0 {
                    let start = 5 + usize::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
                    for cid in pl.list_mzone[start..7].iter().flatten() {
                        insert(&mut pgroup, *cid);
                        count += 1;
                    }
                }
            }
            if location & LOCATION_SZONE != 0 {
                for cid in pl.list_szone.iter().flatten() {
                    insert(&mut pgroup, *cid);
                    count += 1;
                }
            } else {
                if location & LOCATION_STZONE != 0 {
                    let start = usize::from(self.is_flag(DUEL_3_COLUMNS_FIELD as u64));
                    let end = 5usize;
                    for cid in pl.list_szone[start..end].iter().flatten() {
                        insert(&mut pgroup, *cid);
                        count += 1;
                    }
                }
                if location & LOCATION_FZONE != 0 {
                    if let Some(cid) = pl.list_szone[5] {
                        insert(&mut pgroup, cid);
                        count += 1;
                    }
                }
                if location & LOCATION_PZONE != 0 {
                    for i in 0..2u8 {
                        let idx = self.get_pzone_index(i, self_) as usize;
                        if let Some(cid) = pl.list_szone[idx] {
                            if cards[cid.0 as usize].current.pzone {
                                insert(&mut pgroup, cid);
                                count += 1;
                            }
                        }
                    }
                }
            }
            if location & LOCATION_HAND != 0 {
                for cid in pl.list_hand.iter().rev() {
                    insert(&mut pgroup, *cid);
                }
                count += pl.list_hand.len();
            }
            if location & LOCATION_DECK != 0 {
                for cid in pl.list_main.iter().rev() {
                    insert(&mut pgroup, *cid);
                }
                count += pl.list_main.len();
            }
            if location & LOCATION_EXTRA != 0 {
                for cid in pl.list_extra.iter().rev() {
                    insert(&mut pgroup, *cid);
                }
                count += pl.list_extra.len();
            }
            if location & LOCATION_GRAVE != 0 {
                for cid in pl.list_grave.iter().rev() {
                    insert(&mut pgroup, *cid);
                }
                count += pl.list_grave.len();
            }
            if location & LOCATION_REMOVED != 0 {
                for cid in pl.list_remove.iter().rev() {
                    insert(&mut pgroup, *cid);
                }
                count += pl.list_remove.len();
            }
            location = location2;
            self_ = 1 - self_;
        }
        count
    }
}

/// Chain info flags (field.h) — `#define CHAIN_DISABLE_*`.
pub const CHAIN_DISABLE_ACTIVATE: u32 = 0x01;
pub const CHAIN_DISABLE_EFFECT: u32 = 0x02;
pub const CHAIN_HAND_EFFECT: u32 = 0x04;
pub const CHAIN_CONTINUOUS_CARD: u32 = 0x08;
pub const CHAIN_ACTIVATING: u32 = 0x10;
pub const CHAIN_HAND_TRIGGER: u32 = 0x20;

/// Timing flags (field.h) — `#define TIMING_*`.
pub const TIMING_DRAW_PHASE: u32 = 0x1;
pub const TIMING_STANDBY_PHASE: u32 = 0x2;
pub const TIMING_MAIN_END: u32 = 0x4;
pub const TIMING_BATTLE_START: u32 = 0x8;
pub const TIMING_BATTLE_END: u32 = 0x10;
pub const TIMING_END_PHASE: u32 = 0x20;
pub const TIMING_SUMMON: u32 = 0x40;
pub const TIMING_SPSUMMON: u32 = 0x80;
pub const TIMING_FLIPSUMMON: u32 = 0x100;
pub const TIMING_MSET: u32 = 0x200;
pub const TIMING_SSET: u32 = 0x400;
pub const TIMING_POS_CHANGE: u32 = 0x800;
pub const TIMING_ATTACK: u32 = 0x1000;
pub const TIMING_DAMAGE_STEP: u32 = 0x2000;
pub const TIMING_DAMAGE_CAL: u32 = 0x4000;
pub const TIMING_CHAIN_END: u32 = 0x8000;
pub const TIMING_DRAW: u32 = 0x10000;
pub const TIMING_DAMAGE: u32 = 0x20000;
pub const TIMING_RECOVER: u32 = 0x40000;
pub const TIMING_DESTROY: u32 = 0x80000;
pub const TIMING_REMOVE: u32 = 0x100000;
pub const TIMING_TOHAND: u32 = 0x200000;
pub const TIMING_TODECK: u32 = 0x400000;
pub const TIMING_TOGRAVE: u32 = 0x800000;
pub const TIMING_BATTLE_PHASE: u32 = 0x1000000;
pub const TIMING_EQUIP: u32 = 0x2000000;
pub const TIMING_BATTLE_STEP_END: u32 = 0x4000000;
pub const TIMING_BATTLED: u32 = 0x8000000;

/// Global flags (field.h) — `#define GLOBALFLAG_*`.
pub const GLOBALFLAG_DECK_REVERSE_CHECK: u32 = 0x1;
pub const GLOBALFLAG_BRAINWASHING_CHECK: u32 = 0x2;
pub const GLOBALFLAG_DETACH_EVENT: u32 = 0x10;
pub const GLOBALFLAG_SELF_TOGRAVE: u32 = 0x100;
pub const GLOBALFLAG_SPSUMMON_ONCE: u32 = 0x200;


/// Port of `field::get_info_location` card wrapper for the duel: resolves
/// an overlaid card's host location like `card::get_info_location()`.
pub fn card_info_location(_field: &Field, cards: &[Card], pcard: CardId) -> LocInfo {
    let card = &cards[pcard.0 as usize];
    if card.overlay_target.is_some() {
        let host = card.overlay_target;
        let hc = &cards[host.0 as usize];
        LocInfo {
            controler: hc.current.controler,
            location: (hc.current.location | LOCATION_OVERLAY as u8) & 0xff,
            sequence: hc.current.sequence,
            position: card.current.sequence,
        }
    } else {
        card.get_info_location()
    }
}
