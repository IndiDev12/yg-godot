//! Port of `ocgapi_types.h` — the OCG API v11 value types, plus the
//! callback model. The `#[repr(C)]` structs are wire/layout-identical to
//! the C header so the existing C/C++ clients (the gd_ocg GDExtension)
//! can call this core through the exact same ABI.

pub use crate::ocgapi_constants;

pub const OCG_VERSION_MAJOR: i32 = 11;
pub const OCG_VERSION_MINOR: i32 = 0;

/// `typedef enum OCG_LogTypes` (ocgapi_types.h).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(i32)]
pub enum OcgLogType {
    Error = 0,
    FromScript = 1,
    ForDebug = 2,
    Undefined = 3,
}

impl OcgLogType {
    #[inline]
    pub const fn from_i32(v: i32) -> Self {
        match v {
            0 => Self::Error,
            1 => Self::FromScript,
            2 => Self::ForDebug,
            _ => Self::Undefined,
        }
    }
}

/// `typedef enum OCG_DuelCreationStatus` (ocgapi_types.h).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(i32)]
pub enum OcgDuelCreationStatus {
    Success = 0,
    NoOutput = 1,
    NotCreated = 2,
    NullDataReader = 3,
    NullScriptReader = 4,
    IncompatibleLuaApi = 5,
    NullRngSeed = 6,
}

impl OcgDuelCreationStatus {
    #[inline]
    pub const fn from_i32(v: i32) -> Option<Self> {
        match v {
            0 => Some(Self::Success),
            1 => Some(Self::NoOutput),
            2 => Some(Self::NotCreated),
            3 => Some(Self::NullDataReader),
            4 => Some(Self::NullScriptReader),
            5 => Some(Self::IncompatibleLuaApi),
            6 => Some(Self::NullRngSeed),
            _ => None,
        }
    }
}

/// `typedef enum OCG_DuelStatus` (ocgapi_types.h).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(i32)]
pub enum OcgDuelStatus {
    End = 0,
    Awaiting = 1,
    Continue = 2,
}

impl OcgDuelStatus {
    #[inline]
    pub const fn from_i32(v: i32) -> Self {
        match v {
            0 => Self::End,
            1 => Self::Awaiting,
            _ => Self::Continue,
        }
    }
}

/// `typedef struct OCG_CardData` (ocgapi_types.h).
///
/// `setcodes` is a `uint16_t*` in C: a NUL-terminated (0-terminated)
/// array of set-codes. The Rust-side owned form is
/// [`crate::card::CardData`] (BTreeSet); the ABI layer converts.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct OcgCardData {
    pub code: u32,
    pub alias: u32,
    pub setcodes: *const u16,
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

impl Default for OcgCardData {
    fn default() -> Self {
        Self {
            code: 0,
            alias: 0,
            setcodes: std::ptr::null(),
            r#type: 0,
            level: 0,
            attribute: 0,
            race: 0,
            attack: 0,
            defense: 0,
            lscale: 0,
            rscale: 0,
            link_marker: 0,
        }
    }
}

/// `typedef struct OCG_Player` (ocgapi_types.h).
#[repr(C)]
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct OcgPlayer {
    pub starting_lp: u32,
    pub starting_draw_count: u32,
    pub draw_count_per_turn: u32,
}

/// `typedef struct OCG_NewCardInfo` (ocgapi_types.h).
#[repr(C)]
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct OcgNewCardInfo {
    pub team: u8,
    pub duelist: u8,
    pub code: u32,
    pub con: u8,
    pub loc: u32,
    pub seq: u32,
    pub pos: u32,
}

/// `typedef struct OCG_QueryInfo` (ocgapi_types.h).
#[repr(C)]
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct OcgQueryInfo {
    pub flags: u32,
    pub con: u8,
    pub loc: u32,
    pub seq: u32,
    pub overlay_seq: u32,
}

/// Owned, memory-safe card reader answer (the Rust-side representation
/// the data-reader callback produces).
#[derive(Debug, Clone, Default)]
pub struct CardDataReadout {
    pub code: u32,
    pub alias: u32,
    pub setcodes: Vec<u16>,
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

/// `typedef struct OCG_DuelOptions` (ocgapi_types.h) — owned Rust form.
///
/// The C function pointers + payloads become boxed closures
/// (see [`crate::ocgapi`]); this struct is what the engine holds.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct DuelSeed(pub [u64; 4]);

#[derive(Clone)]
pub struct OcgDuelOptions {
    pub seed: [u64; 4],
    pub flags: u64,
    pub team1: OcgPlayer,
    pub team2: OcgPlayer,
    pub enable_unsafe_libraries: bool,
}

impl std::fmt::Debug for OcgDuelOptions {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("OcgDuelOptions")
            .field("seed", &self.seed)
            .field("flags", &self.flags)
            .field("team1", &self.team1)
            .field("team2", &self.team2)
            .field("enable_unsafe_libraries", &self.enable_unsafe_libraries)
            .finish()
    }
}

impl Default for OcgDuelOptions {
    /// Mirrors `duel::clear()`'s `default_options`:
    /// `{ {}, 0, {8000,5,1}, {8000,5,1} }`.
    fn default() -> Self {
        Self {
            seed: [0; 4],
            flags: 0,
            team1: OcgPlayer {
                starting_lp: 8000,
                starting_draw_count: 5,
                draw_count_per_turn: 1,
            },
            team2: OcgPlayer {
                starting_lp: 8000,
                starting_draw_count: 5,
                draw_count_per_turn: 1,
            },
            enable_unsafe_libraries: false,
        }
    }
}
