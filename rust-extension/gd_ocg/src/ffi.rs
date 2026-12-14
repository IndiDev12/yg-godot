//! FFI declarations for the OCG API (ygopro-core v11) plus the exception
//! guarded GD_* shim entries. See rust-extension/gd_shim.cpp.

#![allow(non_camel_case_types, non_snake_case, dead_code)]

use std::os::raw::{c_char, c_int, c_void};

pub type OCG_Duel = *mut c_void;

pub const OCG_DUEL_CREATION_SUCCESS: c_int = 0;
pub const OCG_DUEL_CREATION_NO_OUTPUT: c_int = 1;
pub const OCG_DUEL_CREATION_NOT_CREATED: c_int = 2;
pub const OCG_DUEL_CREATION_NULL_DATA_READER: c_int = 3;
pub const OCG_DUEL_CREATION_NULL_SCRIPT_READER: c_int = 4;
pub const OCG_DUEL_CREATION_INCOMPATIBLE_LUA_API: c_int = 5;
pub const OCG_DUEL_CREATION_NULL_RNG_SEED: c_int = 6;

pub const GD_EXC: c_int = -64;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct OCG_CardData {
    pub code: u32,
    pub alias: u32,
    pub setcodes: *mut u16,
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

impl OCG_CardData {
    pub fn zeroed() -> Self {
        OCG_CardData {
            code: 0,
            alias: 0,
            setcodes: std::ptr::null_mut(),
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

#[repr(C)]
#[derive(Clone, Copy)]
pub struct OCG_Player {
    pub startingLP: u32,
    pub startingDrawCount: u32,
    pub drawCountPerTurn: u32,
}

pub type OCG_DataReader =
    Option<unsafe extern "C" fn(payload: *mut c_void, code: u32, data: *mut OCG_CardData)>;
pub type OCG_DataReaderDone = Option<unsafe extern "C" fn(payload: *mut c_void, data: *mut OCG_CardData)>;
pub type OCG_ScriptReader =
    Option<unsafe extern "C" fn(payload: *mut c_void, duel: OCG_Duel, name: *const c_char) -> c_int>;
pub type OCG_LogHandler =
    Option<unsafe extern "C" fn(payload: *mut c_void, string: *const c_char, log_type: c_int)>;

#[repr(C)]
pub struct OCG_DuelOptions {
    pub seed: [u64; 4],
    pub flags: u64,
    pub team1: OCG_Player,
    pub team2: OCG_Player,
    pub cardReader: OCG_DataReader,
    pub payload1: *mut c_void,
    pub scriptReader: OCG_ScriptReader,
    pub payload2: *mut c_void,
    pub logHandler: OCG_LogHandler,
    pub payload3: *mut c_void,
    pub cardReaderDone: OCG_DataReaderDone,
    pub payload4: *mut c_void,
    pub enableUnsafeLibraries: u8,
}

#[repr(C)]
pub struct OCG_NewCardInfo {
    pub team: u8,
    pub duelist: u8,
    pub code: u32,
    pub con: u8,
    pub loc: u32,
    pub seq: u32,
    pub pos: u32,
}

#[repr(C)]
pub struct OCG_QueryInfo {
    pub flags: u32,
    pub con: u8,
    pub loc: u32,
    pub seq: u32,
    pub overlay_seq: u32,
}

// --- exception guarded shim (gd_shim.cpp) ---
extern "C" {
    pub fn GD_OCG_CreateDuel(out_duel: *mut OCG_Duel, options: *const OCG_DuelOptions) -> c_int;
    pub fn GD_OCG_DestroyDuel(duel: OCG_Duel);
    pub fn GD_OCG_DuelNewCard(duel: OCG_Duel, info: *const OCG_NewCardInfo);
    pub fn GD_OCG_StartDuel(duel: OCG_Duel);
    pub fn GD_OCG_DuelProcess(duel: OCG_Duel) -> c_int;
    pub fn GD_OCG_DuelGetMessage(duel: OCG_Duel, length: *mut u32) -> *mut c_void;
    pub fn GD_OCG_DuelSetResponse(duel: OCG_Duel, buffer: *const c_void, length: u32);
    pub fn GD_OCG_LoadScript(
        duel: OCG_Duel,
        buffer: *const c_char,
        length: u32,
        name: *const c_char,
    ) -> c_int;
    pub fn GD_OCG_DuelQueryCount(duel: OCG_Duel, team: u8, loc: u32) -> u32;
    pub fn GD_OCG_DuelQuery(duel: OCG_Duel, length: *mut u32, info: *const OCG_QueryInfo) -> *mut c_void;
    pub fn GD_OCG_DuelQueryLocation(
        duel: OCG_Duel,
        length: *mut u32,
        info: *const OCG_QueryInfo,
    ) -> *mut c_void;
    pub fn GD_OCG_DuelQueryField(duel: OCG_Duel, length: *mut u32) -> *mut c_void;
}
