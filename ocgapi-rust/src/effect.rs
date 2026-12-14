//! Port of `effect.h` — one engine effect instance (script-created
//! containers arrive with the interpreter port; the data model and the
//! non-script methods are carried over here).

use crate::card::CardId;
use crate::effect_constants::*;
use crate::ocgapi_constants::{EFFECT_CLIENT_MODE_NORMAL, PLAYER_NONE};

/// Arena handle of an effect (index into `Duel::effects`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Default)]
pub struct EffectId(pub u32);

impl EffectId {
    
    pub const NONE: EffectId = EffectId(u32::MAX);
    #[inline]
    pub const fn is_some(self) -> bool {
        self.0 != u32::MAX
    }
    #[inline]
    pub const fn is_none(self) -> bool {
        self.0 == u32::MAX
    }
}

/// Port of `class effect : lua_obj_helper<LuaParam::EFFECT>` (effect.h).
#[derive(Debug, Clone, Default)]
pub struct Effect {
    pub count_limit: u8,
    pub count_limit_max: u8,
    pub count_flag: u8,
    pub count_hopt_index: u8,
    pub effect_owner: u8,
    pub r#type: u16,
    pub copy_id: u16,
    pub range: u16,
    pub s_range: u16,
    pub o_range: u16,
    pub reset_count: u16,
    pub active_location: u16,
    pub active_sequence: u16,
    pub status: u16,
    pub code: u32,
    pub flag: [u32; 2],
    pub id: u32,
    pub initial_id: u32,
    pub reset_flag: u32,
    pub count_code: u32,
    pub hint_timing: [u32; 2],
    pub card_type: u32,
    pub active_type: u32,
    pub label_object: i32,
    /// Interpreter function handles (`condition`, `cost`, `target`,
    /// `value`, `operation`) — script engine references; `0` == unset,
    /// same convention as the C++ pointers.
    pub condition: i32,
    pub cost: i32,
    pub target: i32,
    pub value: i32,
    pub operation: i32,
    pub category: u64,
    pub owner: CardId,
    pub handler: CardId,
    pub active_handler: CardId,
    pub description: u64,
    /// `std::vector<lua_Integer> label`.
    pub label: Vec<i64>,
    /// `lua_obj` handles for the interpreter port.
    pub ref_handle: i32,
    pub weak_ref_handle: i32,
    pub ref_count: i32,
}

impl Effect {
    pub fn new() -> Self {
        Self {
            effect_owner: PLAYER_NONE as u8,
            owner: CardId::NONE,
            handler: CardId::NONE,
            active_handler: CardId::NONE,
            ..Default::default()
        }
    }

    /// Port of `effect::is_flag(effect_flag)` — flag bucket 0.
    #[inline]
    pub fn is_flag(&self, flag_to_check: u32) -> bool {
        self.flag[0] & flag_to_check != 0
    }

    /// Port of `effect::is_flag(effect_flag2)` — flag bucket 1.
    #[inline]
    pub fn is_flag2(&self, flag_to_check: u32) -> bool {
        self.flag[1] & flag_to_check != 0
    }

    /// Port of `effect::has_count_limit()`.
    #[inline]
    pub fn has_count_limit(&self) -> bool {
        self.is_flag(EFFECT_FLAG_COUNT_LIMIT)
    }

    /// Port of `effect::has_function_value()`.
    #[inline]
    pub fn has_function_value(&self) -> bool {
        self.is_flag(EFFECT_FLAG_FUNC_VALUE)
    }

    /// Port of `effect::check_count_limit(uint8_t)` (effect.cpp) — the
    /// scriptless base: no owner cards tracked yet, per-player once
    /// limits treat everything as still available.
    pub fn check_count_limit(&self, _playerid: u8) -> bool {
        if !self.has_count_limit() {
            return true;
        }
        if self.count_limit == 0 && self.count_code == 0 {
            return true;
        }
        self.count_limit != 0
    }

    /// Port of `effect::dec_count()` / `inc_count()` (effect.cpp).
    pub fn dec_count(&mut self, playerid: u8) {
        let _ = playerid;
        if self.count_limit != 0 {
            self.count_limit -= 1;
        }
    }

    pub fn inc_count(&mut self, playerid: u8) {
        let _ = playerid;
        if self.count_limit_max != 0 && self.count_limit < self.count_limit_max {
            self.count_limit += 1;
        }
    }

    /// Port of `effect::recharge()` (effect.cpp).
    pub fn recharge(&mut self) {
        if self.count_limit_max > 0 {
            self.count_limit = self.count_limit_max;
        }
    }

    /// Port of `effect::get_speed()` (effect.cpp) — trap: 2, monster
    /// quick/trigger: 2 (quick monsters are 2 in the core's convention
    /// through get_speed: spell 1 / trap+quick monster 2).
    pub fn get_speed(&self) -> i32 {
        if self.card_type & crate::ocgapi_constants::TYPE_MONSTER != 0 {
            // quick/trigger monster effects
            2
        } else if self.r#type & (EFFECT_TYPE_QUICK_O as u16 | EFFECT_TYPE_QUICK_F as u16) != 0 {
            2
        } else {
            1
        }
    }

    /// Port of `effect::get_owner()` (effect.cpp).
    pub fn get_owner(&self) -> CardId {
        self.owner
    }

    /// Port of `effect::get_handler()` (effect.cpp) — active_handler
    /// while active, else handler.
    pub fn get_handler(&self) -> CardId {
        if self.active_handler.is_some() {
            self.active_handler
        } else {
            self.handler
        }
    }

    /// Port of `uint8_t effect::get_handler_player()` (effect.cpp) — the
    /// FIELD_ONLY effects target their `effect_owner` directly.
    pub fn get_handler_player_ex(&self, handler_card: &crate::card::Card) -> u8 {
        if self.is_flag(crate::effect_constants::EFFECT_FLAG_FIELD_ONLY) {
            self.effect_owner
        } else {
            handler_card.current.controler
        }
    }

    /// Port of `uint8_t effect::get_owner_player()` (effect.cpp).
    pub fn get_owner_player_ex(&self, owner_card: &crate::card::Card) -> u8 {
        if self.effect_owner != PLAYER_NONE as u8 {
            self.effect_owner
        } else {
            owner_card.current.controler
        }
    }

    /// Port of `int32_t effect::is_target_player(uint8_t)` (effect.cpp) —
    /// `handler_player` is the `get_handler_player()` result resolved by
    /// the caller through the arena.
    pub fn is_target_player(&self, playerid: u8, handler_player: u8) -> bool {
        if !self.is_flag(crate::effect_constants::EFFECT_FLAG_PLAYER_TARGET) {
            return false;
        }
        let self_ = handler_player;
        if self.is_flag(crate::effect_constants::EFFECT_FLAG_ABSOLUTE_TARGET) {
            if self.s_range != 0 && playerid == 0 {
                return true;
            }
            if self.o_range != 0 && playerid == 1 {
                return true;
            }
        } else {
            if self.s_range != 0 && self_ == playerid {
                return true;
            }
            if self.o_range != 0 && self_ != playerid {
                return true;
            }
        }
        false
    }

    /// Base path of `int32_t effect::is_available()` (effect.cpp) — the
    /// availability checks consult the handler card state and the effect
    /// type. The full branch set lands with the effect-walking port
    /// (TODO(effects)); the base covers the field-only effects exactly
    /// (no ACTIONS, no SINGLE/XMATERIAL/EQUIP clauses -> available).
    pub fn is_available_base(&self) -> bool {
        if self.r#type as u32 & crate::effect_constants::EFFECT_TYPE_ACTIONS != 0 {
            return false;
        }
        // TODO(effects): SINGLE/XMATERIAL/EQUIP handler-state checks
        true
    }

    /// Port of `int32_t effect::in_range(card*)` (effect.cpp) — the
    /// symbolic EM/MM zone normalization included.
    pub fn in_range(&self, pcard: &crate::card::Card, handler_has_overlay_target: bool) -> bool {
        if self.r#type as u32 & crate::effect_constants::EFFECT_TYPE_XMATERIAL != 0 {
            return handler_has_overlay_target;
        }
        let mut real_range = self.range as u32;
        if real_range & (crate::common::LOCATION_MMZONE | crate::common::LOCATION_EMZONE) != 0 {
            real_range &= !(crate::common::LOCATION_MMZONE | crate::common::LOCATION_EMZONE);
            real_range |= crate::ocgapi_constants::LOCATION_MZONE;
        }
        pcard.current.is_location(real_range as u16)
    }

    /// Port of `effect::get_owner_player()`.
    pub fn get_owner_player(&self, owner_card: &crate::card::Card) -> u8 {
        owner_card.current.controler
    }

    /// Port of `effect::get_handler_player()` — handler's controller.
    pub fn get_handler_player(&self, handler_card: &crate::card::Card) -> u8 {
        handler_card.current.controler
    }

    /// Port of `effect::get_client_mode()` (effect.cpp).
    pub fn get_client_mode(&self) -> u8 {
        EFFECT_CLIENT_MODE_NORMAL as u8
    }
}

/// Port of `effect::reset` reset types (effect_constants.h).
pub const RESET_PHASE_SELF_TURN: u32 = RESET_SELF_TURN | RESET_PHASE;
pub const RESET_PHASE_OPP_TURN: u32 = RESET_OPPO_TURN | RESET_PHASE;
