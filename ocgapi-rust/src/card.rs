//! Port of `card.h` + the query/state parts of `card.cpp`.
//!
//! `card` in C++ is a pointer web (equipping targets, overlay targets,
//! reason cards, effect containers). In Rust every card lives in the
//! [`crate::duel::Duel`] arena and all links are [`CardId`]s — the
//! use-after-free / dangling-pointer bug classes the arena removes by
//! construction.

use std::collections::{BTreeMap, BTreeSet};

use crate::common::{LOCATION_EMZONE, LOCATION_FZONE, LOCATION_MMZONE, LOCATION_PZONE, LOCATION_STZONE};
use crate::ocgapi_constants::*;
use crate::types::CardDataReadout;

/// Arena handle of a card (index into `Duel::cards`). `u32::MAX` == none.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Default)]
pub struct CardId(pub u32);

impl CardId {
    
    pub const NONE: CardId = CardId(u32::MAX);
    #[inline]
    pub const fn is_some(self) -> bool {
        self.0 != u32::MAX
    }
    #[inline]
    pub const fn is_none(self) -> bool {
        self.0 == u32::MAX
    }
}

/// Port of `struct loc_info` (card.h).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct LocInfo {
    pub controler: u8,
    pub location: u8,
    pub sequence: u32,
    pub position: u32,
}

impl LocInfo {
    pub const NONE: LocInfo = LocInfo {
        controler: 0,
        location: 0,
        sequence: 0,
        position: 0,
    };
}

/// Port of `struct card_data` (duel.h) — the static card database entry
/// (as read through the data-reader callback).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct CardData {
    pub code: u32,
    pub alias: u32,
    pub setcodes: BTreeSet<u16>,
    pub r#type: u32,
    pub level: u32,
    pub attribute: u32,
    pub race: u64,
    pub attack: i32,
    pub defense: i32,
    pub lscale: u32,
    pub rscale: u32,
    pub link_marker: u32,
}

impl CardData {
    /// Port of `card_data::card_data(const OCG_CardData&)` — copies the
    /// scalars and consumes the 0-terminated `setcodes` array.
    pub fn from_readout(data: &CardDataReadout) -> Self {
        let mut out = Self {
            code: data.code,
            alias: data.alias,
            r#type: data.r#type,
            level: data.level,
            attribute: data.attribute,
            race: data.race,
            attack: data.attack,
            defense: data.defense,
            lscale: data.lscale,
            rscale: data.rscale,
            link_marker: data.link_marker,
            setcodes: BTreeSet::new(),
        };
        out.setcodes.extend(data.setcodes.iter().copied().take_while(|&sc| sc != 0));
        out
    }
}

/// Port of `struct card_state` (card.h) — the live per-location state of
/// a card (current / previous / temp snapshots).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct CardState {
    pub code: u32,
    pub code2: u32,
    pub setcodes: BTreeSet<u16>,
    pub r#type: u32,
    pub level: u32,
    pub rank: u32,
    pub link: u32,
    pub link_marker: u32,
    pub lscale: u32,
    pub rscale: u32,
    pub attribute: u32,
    pub race: u64,
    pub attack: i32,
    pub defense: i32,
    pub base_attack: i32,
    pub base_defense: i32,
    pub controler: u8,
    pub location: u8,
    pub sequence: u32,
    pub position: u32,
    pub reason: u32,
    pub pzone: bool,
    pub reason_card: CardId,
    pub reason_player: u8,
    pub reason_effect: crate::effect::EffectId,
}

impl CardState {
    /// Port of `card_state::is_location(uint16_t loc)` (card.h) —
    /// location checks including the symbolic zones (EMZONE seq>=5,
    /// MMZONE seq<5, STZONE, FZONE, PZONE).
    pub fn is_location(&self, loc: u16) -> bool {
        let loc = loc as u32;
        if self.location & loc as u8 != 0 {
            return true;
        }
        if (loc & LOCATION_EMZONE != 0) && self.location == LOCATION_MZONE as u8 && self.sequence >= 5
        {
            return true;
        }
        if (loc & LOCATION_MMZONE != 0) && self.location == LOCATION_MZONE as u8 && self.sequence < 5
        {
            return true;
        }
        if (loc & LOCATION_STZONE != 0) && self.location == LOCATION_SZONE as u8 && self.sequence < 5
        {
            return true;
        }
        if (loc & LOCATION_FZONE != 0) && self.location == LOCATION_SZONE as u8 && self.sequence == 5
        {
            return true;
        }
        if (loc & LOCATION_PZONE != 0) && self.location == LOCATION_SZONE as u8 && self.pzone {
            return true;
        }
        false
    }

    /// Port of `card_state::set0xff()` (card.cpp) — invalidate-all marker
    /// used when a card leaves visibility.
    pub fn set_0xff(&mut self) {
        self.code = 0xffffffff;
        self.code2 = 0xffffffff;
        self.setcodes.clear();
        self.r#type = 0xffffffff;
        self.level = 0xffffffff;
        self.rank = 0xffffffff;
        self.link = 0xffffffff;
        self.link_marker = 0xffffffff;
        self.lscale = 0xffffffff;
        self.rscale = 0xffffffff;
        self.attribute = 0xffffffff;
        self.race = 0xffffffffffffffff;
        self.attack = -1;
        self.defense = -1;
        self.base_attack = -1;
        self.base_defense = -1;
        self.controler = 0xff;
        self.location = 0xff;
        self.sequence = 0xffffffff;
        self.position = 0xffffffff;
        self.reason = 0xffffffff;
        self.pzone = false;
        self.reason_card = CardId::NONE;
        self.reason_player = 0xff;
        self.reason_effect = crate::effect::EffectId::NONE;
    }
}

/// Port of `card::sendto_param_t` (card.h).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SendToParam {
    pub playerid: u8,
    pub position: u8,
    pub location: u8,
    pub sequence: u8,
}

impl SendToParam {
    pub fn set(&mut self, p: u8, pos: u8, loc: u8, seq: u8) {
        self.playerid = p;
        self.position = pos;
        self.location = loc;
        self.sequence = seq;
    }
    pub fn clear(&mut self) {
        *self = Self::default();
    }
}

/// Port of `card::summon_info` (card.h).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SummonInfo {
    pub r#type: u32,
    pub player: u8,
    pub location: u8,
    pub sequence: u8,
    pub pzone: bool,
}

/// Port of `class attacker_map` accessors (card.cpp) — announced /
/// attacked / battled card bookkeeping. Value: (card, flag).
#[derive(Debug, Clone, Default)]
pub struct AttackerMap(pub BTreeMap<u32, (CardId, u32)>);

impl AttackerMap {
    /// `attacker_map::addcard`.
    pub fn add_card(&mut self, pcard: CardId) {
        let count = self.0.len() as u32;
        self.0.insert(count + 1, (pcard, 0));
    }

    /// `attacker_map::findcard`.
    pub fn find_card(&self, pcard: CardId) -> u32 {
        for v in self.0.values() {
            if v.0 == pcard {
                return v.1;
            }
        }
        0
    }
}

/// Effect container entry: `(code, EffectId)` pairs, ordered by code then
/// insertion — port of `using effect_container = std::multimap<uint32_t, effect*>`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EffectEntry {
    pub code: u32,
    pub effect: crate::effect::EffectId,
    pub seq: u32,
}

/// Port of `class card` (card.h) — one card's complete live state.
#[derive(Debug, Clone, Default)]
pub struct Card {
    pub data: CardData,
    pub previous: CardState,
    pub temp: CardState,
    pub current: CardState,
    pub owner: u8,
    pub summon: SummonInfo,
    pub status: u32,
    pub cover: u32,
    pub sendto_param: SendToParam,
    pub release_param: u32,
    pub sum_param: u32,
    pub position_param: u32,
    pub spsummon_param: u32,
    pub to_field_param: u32,
    pub attack_announce_count: u8,
    pub direct_attackable: u8,
    pub announce_count: u8,
    pub attacked_count: u8,
    pub attack_all_target: u8,
    pub attack_controler: u8,
    pub cardid: u32,
    pub fieldid: u32,
    pub fieldid_r: u32,
    pub turnid: u16,
    pub turn_counter: u16,
    pub unique_pos: [u8; 2],
    pub unique_fieldid: u32,
    pub unique_code: u32,
    pub unique_location: u32,
    pub unique_function: i32,
    pub unique_effect: crate::effect::EffectId,
    pub spsummon_code: u32,
    pub spsummon_counter: [u16; 2],
    pub spsummon_counter_rst: [u16; 2],
    /// `std::map<uint32_t, uint64_t> assume` — script assumptions.
    pub assume: BTreeMap<u32, u64>,
    pub equiping_target: CardId,
    pub pre_equip_target: CardId,
    pub overlay_target: CardId,
    pub pre_overlay_target: CardId,
    /// `relation_map` — card -> flag.
    pub relations: BTreeMap<CardId, u32>,
    /// `counter_map` — countertype -> [self, oppo].
    pub counters: BTreeMap<u16, [u16; 2]>,
    /// `effect_count indestructable_effects` — effect code -> count.
    pub indestructable_effects: BTreeMap<u32, i32>,
    pub announced_cards: AttackerMap,
    pub attacked_cards: AttackerMap,
    pub battled_cards: AttackerMap,
    pub equiping_cards: BTreeSet<CardId>,
    pub material_cards: BTreeSet<CardId>,
    pub effect_target_owner: BTreeSet<CardId>,
    pub effect_target_cards: BTreeSet<CardId>,
    pub xyz_materials: Vec<CardId>,
    /// `effect_container`s: single / field / equip / target / xmaterial.
    pub single_effect: Vec<EffectEntry>,
    pub field_effect: Vec<EffectEntry>,
    pub equip_effect: Vec<EffectEntry>,
    pub target_effect: Vec<EffectEntry>,
    pub xmaterial_effect: Vec<EffectEntry>,
    /// `effect_relation relate_effect` — (effect, relation flag) set.
    pub relate_effect: BTreeSet<(crate::effect::EffectId, u16)>,
    /// `effect_set_v immune_effect` (script-driven, kept for parity).
    pub immune_effect: Vec<crate::effect::EffectId>,
}

impl Card {
    /// Port of `card::card(duel*)` (card.cpp).
    pub fn new() -> Self {
        let mut c = Self::default();
        c.owner = PLAYER_NONE as u8;
        c.unique_effect = crate::effect::EffectId::NONE;
        c.equiping_target = CardId::NONE;
        c.pre_equip_target = CardId::NONE;
        c.overlay_target = CardId::NONE;
        c.pre_overlay_target = CardId::NONE;
        c
    }

    /// Port of `card::match_setcode` (card.h).
    pub fn match_setcode(set_code: u16, to_match: u16) -> bool {
        (set_code & 0xfff) == (to_match & 0xfff) && (set_code & to_match) == set_code
    }

    /// Port of `card::is_extra_deck_monster()` (card.cpp) — fusion /
    /// synchro / xyz / link / pendulum monsters live in the extra deck.
    pub fn is_extra_deck_monster(&self) -> bool {
        ((self.data.r#type & (TYPE_FUSION | TYPE_SYNCHRO | TYPE_XYZ | TYPE_LINK)) != 0
            && (self.data.r#type & TYPE_PENDULUM) == 0)
            || ((self.data.r#type & TYPE_PENDULUM) != 0
                && (self.data.r#type & TYPE_MONSTER) != 0)
    }

    /// Port of `card::get_info_location()` (card.cpp) — the plain
    /// (non-overlay) form. Overlaid cards must go through
    /// `Duel::card_info_location` which resolves the host card's state
    /// (the arena-side resolution of `overlay_target->current.*`).
    pub fn get_info_location(&self) -> LocInfo {
        LocInfo {
            controler: self.current.controler,
            location: self.current.location,
            sequence: self.current.sequence,
            position: self.current.position,
        }
    }

    /// Port of `card::is_position(int32_t pos)`.
    #[inline]
    pub fn is_position(&self, pos: u32) -> u32 {
        self.current.position & pos
    }

    /// Port of `card::set_status(uint32_t, int32_t)`.
    #[inline]
    pub fn set_status(&mut self, status_to_toggle: u32, enabled: bool) {
        if enabled {
            self.status |= status_to_toggle;
        } else {
            self.status &= !status_to_toggle;
        }
    }

    /// Port of `card::get_status` — match at least 1 status.
    #[inline]
    pub fn get_status(&self, status_to_check: u32) -> u32 {
        self.status & status_to_check
    }

    /// Port of `card::is_status` — match all statuses.
    #[inline]
    pub fn is_status(&self, status_to_check: u32) -> bool {
        self.status & status_to_check == status_to_check
    }

    /// Port of `card::get_assumed_property` (card.h).
    pub fn get_assumed_property(&self, assume_type: u32) -> Option<u64> {
        self.assume.get(&assume_type).copied()
    }

    /// Port of `card::is_affected_by_effect(int32_t)` in the scriptless
    /// base — no effects exist, so always false. The effect-walking form
    /// arrives with the interpreter port (see PORTING_STATUS.md).
    #[inline]
    pub fn is_affected_by_effect(&self, _code: u32) -> Option<crate::effect::EffectId> {
        None
    }

    // ===== query-time value getters (scriptless base path) =====
    //
    // The C++ getters consult continuous effects (EFFECT_CHANGE_CODE,
    // EFFECT_UPDATE_ATTACK, ...). With no interpreter attached yet the
    // effect sets are always empty, so the ports below implement the
    // exact base path of each getter (the early returns + base data +
    // clamps); the effect-driven branches land with the interpreter
    // port (tracked in PORTING_STATUS.md).

    /// Base path of `card::get_code` — alias resolution for alt-art
    /// shared cards.
    pub fn get_code(&self) -> u32 {
        if self.data.code == 0 {
            return 0;
        }
        if self.data.alias != 0 {
            return self.data.alias;
        }
        self.data.code
    }

    /// Base path of `card::get_type`.
    pub fn get_type(&self) -> u32 {
        if self.current.location
            & ((LOCATION_ONFIELD | LOCATION_HAND | LOCATION_GRAVE) as u8)
            == 0
        {
            return self.data.r#type;
        }
        if self.current.is_location(LOCATION_PZONE as u16) {
            return TYPE_PENDULUM + TYPE_SPELL;
        }
        self.data.r#type
    }

    /// Base path of `card::get_base_attack`.
    pub fn get_base_attack(&self) -> i32 {
        if self.data.r#type & TYPE_MONSTER == 0 && self.get_type() & TYPE_MONSTER == 0 {
            return 0;
        }
        if self.current.location != LOCATION_MZONE as u8
            || self.get_status(STATUS_SUMMONING | STATUS_SPSUMMON_STEP) != 0
        {
            return self.data.attack;
        }
        self.data.attack.max(0)
    }

    /// Base path of `card::get_attack`.
    pub fn get_attack(&self) -> i32 {
        if self.data.r#type & TYPE_MONSTER == 0 && self.get_type() & TYPE_MONSTER == 0 {
            return 0;
        }
        if self.current.location != LOCATION_MZONE as u8
            || self.get_status(STATUS_SUMMONING | STATUS_SPSUMMON_STEP) != 0
        {
            return self.data.attack;
        }
        self.data.attack.max(0)
    }

    /// Base path of `card::get_base_defense`.
    pub fn get_base_defense(&self) -> i32 {
        if self.data.r#type & TYPE_MONSTER == 0 && self.get_type() & TYPE_MONSTER == 0 {
            return 0;
        }
        if self.current.location != LOCATION_MZONE as u8
            || self.get_status(STATUS_SUMMONING | STATUS_SPSUMMON_STEP) != 0
        {
            return self.data.defense;
        }
        self.data.defense.max(0)
    }

    /// Base path of `card::get_defense`.
    pub fn get_defense(&self) -> i32 {
        self.get_base_defense()
    }

    /// Base path of `card::get_level`.
    pub fn get_level(&self) -> u32 {
        if (self.data.r#type & TYPE_XYZ != 0)
            || (self.data.r#type & TYPE_LINK != 0)
            || (self.status & STATUS_NO_LEVEL != 0)
            || (self.data.r#type & TYPE_MONSTER == 0 && self.get_type() & TYPE_MONSTER == 0)
        {
            return 0;
        }
        let mut level = self.data.level;
        if level < 1 && self.get_type() & TYPE_MONSTER != 0 {
            level = 1;
        }
        level
    }

    /// Base path of `card::get_rank`.
    pub fn get_rank(&self) -> u32 {
        if self.data.r#type & TYPE_XYZ == 0 || self.data.r#type & TYPE_LINK != 0 {
            return 0;
        }
        if self.current.location != LOCATION_MZONE as u8 {
            return self.data.level;
        }
        let mut rank = self.data.level;
        if rank < 1 && self.get_type() & TYPE_MONSTER != 0 {
            rank = 1;
        }
        rank
    }

    /// Base path of `card::get_link`.
    pub fn get_link(&self) -> u32 {
        if self.data.r#type & TYPE_LINK == 0 || self.status & STATUS_NO_LEVEL != 0 {
            return 0;
        }
        if self.current.location != LOCATION_MZONE as u8 {
            return self.data.level;
        }
        self.data.level.max(1)
    }

    /// Base path of `card::get_attribute`.
    pub fn get_attribute(&self) -> u32 {
        if self.data.r#type & TYPE_MONSTER == 0 && self.get_type() & TYPE_MONSTER == 0 {
            return 0;
        }
        self.data.attribute
    }

    /// Base path of `card::get_race`.
    pub fn get_race(&self) -> u64 {
        if self.data.r#type & TYPE_MONSTER == 0 && self.get_type() & TYPE_MONSTER == 0 {
            return 0;
        }
        self.data.race
    }

    /// Base path of `card::get_lscale` / `get_rscale`.
    pub fn get_lscale(&self) -> u32 {
        self.data.lscale
    }
    pub fn get_rscale(&self) -> u32 {
        self.data.rscale
    }

    /// Base path of `card::get_link_marker`.
    pub fn get_link_marker(&self) -> u32 {
        self.data.link_marker
    }

    /// Base path of `card::is_related_to_chains` — a card counts as
    /// chain-related when it sits in an ongoing chain target group.
    pub fn is_related_to_chains(&self) -> bool {
        false
    }
}

/// Summon types (card.h) — `#define SUMMON_TYPE_*`.
pub const SUMMON_TYPE_NORMAL: u32 = 0x10000000;
pub const SUMMON_TYPE_ADVANCE: u32 = 0x11000000;
pub const SUMMON_TYPE_GEMINI: u32 = 0x12000000;
pub const SUMMON_TYPE_FLIP: u32 = 0x20000000;
pub const SUMMON_TYPE_SPECIAL: u32 = 0x40000000;
pub const SUMMON_TYPE_FUSION: u32 = 0x43000000;
pub const SUMMON_TYPE_RITUAL: u32 = 0x45000000;
pub const SUMMON_TYPE_SYNCHRO: u32 = 0x46000000;
pub const SUMMON_TYPE_XYZ: u32 = 0x49000000;
pub const SUMMON_TYPE_PENDULUM: u32 = 0x4a000000;
pub const SUMMON_TYPE_LINK: u32 = 0x4c000000;

/// Counter flags (card.h).
pub const COUNTER_WITHOUT_PERMIT: u32 = 0x1000;
pub const COUNTER_NEED_ENABLE: u32 = 0x2000;

/// Assume types (card.h).
pub const ASSUME_CODE: u32 = 1;
pub const ASSUME_TYPE: u32 = 2;
pub const ASSUME_LEVEL: u32 = 3;
pub const ASSUME_RANK: u32 = 4;
pub const ASSUME_ATTRIBUTE: u32 = 5;
pub const ASSUME_RACE: u32 = 6;
pub const ASSUME_ATTACK: u32 = 7;
pub const ASSUME_DEFENSE: u32 = 8;
pub const ASSUME_LINK: u32 = 9;
pub const ASSUME_LINKMARKER: u32 = 10;

/// Double-name cards (card.h).
pub const CARD_MARINE_DOLPHIN: u32 = 78734254;
pub const CARD_TWINKLE_MOSS: u32 = 13857930;

/// `card::card_operation_sort` (card.cpp) — orders by cardid.
pub fn card_operation_sort(a: &Card, b: &Card) -> bool {
    a.cardid < b.cardid
}
