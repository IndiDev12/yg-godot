//! Port of `common.h` — symbolic locations, players, activity types and
//! location-change reasons (the engine-internal companions of
//! [`crate::ocgapi_constants`]).

/// Port of `bit::popcnt` (`bit.h`) — population count.
pub mod bit_ {
    #[inline]
    pub const fn popcnt(mut val: u64) -> u8 {
        let mut ans = 0u8;
        while val != 0 {
            val &= val.wrapping_sub(1);
            ans += 1;
        }
        ans
    }
}

// Symbolic locations (common.h)
pub const LOCATION_FZONE: u32 = 0x100;
pub const LOCATION_PZONE: u32 = 0x200;
pub const LOCATION_STZONE: u32 = 0x400;
pub const LOCATION_MMZONE: u32 = 0x800;
pub const LOCATION_EMZONE: u32 = 0x1000;

/// Locations redirect (common.h)
pub const LOCATION_DECKBOT: u32 = 0x10001; // Return to deck bottom
pub const LOCATION_DECKSHF: u32 = 0x20001; // Return to deck and shuffle

//
pub const PLAYER_EITHER: u8 = 4;

//
pub const COIN_HEADS: u8 = 1;
pub const COIN_TAILS: u8 = 0;

/// Flip effect flags (common.h)
pub const NO_FLIP_EFFECT: u32 = 0x10000;

/// Players (common.h)
pub const PLAYER_SELFDES: u8 = 5;

/// Port of `enum ActivityType : uint8_t` (common.h).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum ActivityType {
    Summon = 1,
    NormalSummon = 2,
    SpSummon = 3,
    FlipSummon = 4,
    Attack = 5,
    BattlePhase = 6,
    Chain = 7,
}

impl ActivityType {
    #[inline]
    pub const fn as_u8(self) -> u8 {
        self as u8
    }

    /// Inverse of the integer tag (used by `field::processor::get_counter_map`).
    pub const fn from_u8(v: u8) -> Option<Self> {
        match v {
            1 => Some(Self::Summon),
            2 => Some(Self::NormalSummon),
            3 => Some(Self::SpSummon),
            4 => Some(Self::FlipSummon),
            5 => Some(Self::Attack),
            6 => Some(Self::BattlePhase),
            7 => Some(Self::Chain),
            _ => None,
        }
    }
}

/// Port of `enum class LOCATION_REASON` (common.h).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default)]
#[repr(u32)]
pub enum LocationReason {
    #[default]
    None = 0x0,
    ToField = 0x1,
    Control = 0x2,
    Count = 0x4,
    Return = 0x8,
    ReturnToField = 0x9,
    Summon = 0x10,
    SpSummon = 0x11,
    Set = 0x12,
}

impl LocationReason {
    #[inline]
    pub const fn as_u32(self) -> u32 {
        self as u32
    }

    #[inline]
    pub const fn from_u32(v: u32) -> Self {
        match v {
            0x1 => Self::ToField,
            0x2 => Self::Control,
            0x4 => Self::Count,
            0x8 => Self::Return,
            0x9 => Self::ReturnToField,
            0x10 => Self::Summon,
            0x11 => Self::SpSummon,
            0x12 => Self::Set,
            _ => Self::None,
        }
    }
}
