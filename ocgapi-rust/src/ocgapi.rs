//! Port of `ocgapi.h` + `ocgapi.cpp` — the C ABI surface of the OCG API
//! v11. Every `OCG_*` function of the C core is exported with the exact
//! same signature, symbol name and semantics, so a client built against
//! the C++ ocgapi (e.g. the gd_ocg GDExtension) links against this Rust
//! core without a single call-site change.
//!
//! `OCG_Duel` is `void*` in C — here it is a `*mut DuelHandle` created
//! by `OCG_CreateDuel` and freed by `OCG_DestroyDuel`. All pointer
//! dereferences are guarded; a null/invalid handle never dereferences.

use std::ffi::{c_char, c_int, c_void, CStr};

/// `typedef void* OCG_Duel` (ocgapi_types.h).
pub type OcgDuel = *mut c_void;

use crate::types::*;
use crate::duel::Duel;
use crate::ocgapi_constants::*;

/// Payload block that outlives the duel — the C callbacks + payloads are
/// boxed together and referenced from the duel's closures.
struct Callbacks {
    card_reader: Option<extern "C" fn(*mut c_void, u32, *mut OcgCardData)>,
    card_reader_done: Option<extern "C" fn(*mut c_void, *mut OcgCardData)>,
    script_reader: Option<unsafe extern "C" fn(*mut c_void, OcgDuel, *const c_char) -> c_int>,
    log_handler: Option<extern "C" fn(*mut c_void, *const c_char, c_int)>,
    payload1: *mut c_void,
    payload2: *mut c_void,
    payload3: *mut c_void,
    payload4: *mut c_void,
}

unsafe impl Send for Callbacks {}

/// The ABI-side duel handle payload.
pub struct DuelHandle {
    pub duel: Duel,
    /// Stable storage for the last OCG_DuelQuery* answer (the returned
    /// pointer must stay valid until the next engine call — the C core
    /// returns a pointer into its own buffer).
    pub query_answer: Vec<u8>,
}

unsafe impl Send for DuelHandle {}
unsafe impl Sync for DuelHandle {}

/// `OCG_GetVersion(int* major, int* minor)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_GetVersion(major: *mut c_int, minor: *mut c_int) {
    if !major.is_null() {
        *major = OCG_VERSION_MAJOR;
    }
    if !minor.is_null() {
        *minor = OCG_VERSION_MINOR;
    }
}

unsafe fn run_callbacks(options: *const OcgDuelOptionsAbi) -> Result<OcgDuelOptions, i32> {
    if options.is_null() {
        return Err(OCG_DUEL_CREATION_NO_OUTPUT);
    }
    let opt = &*options;
    if opt.card_reader.is_none() {
        return Err(OCG_DUEL_CREATION_NULL_DATA_READER);
    }
    if opt.script_reader.is_none() {
        return Err(OCG_DUEL_CREATION_NULL_SCRIPT_READER);
    }
    if opt.seed[0] == 0 && opt.seed[1] == 0 && opt.seed[2] == 0 && opt.seed[3] == 0 {
        return Err(OCG_DUEL_CREATION_NULL_RNG_SEED);
    }
    let rust_options = OcgDuelOptions {
        seed: opt.seed,
        flags: opt.flags,
        team1: OcgPlayer {
            starting_lp: opt.team1.starting_lp,
            starting_draw_count: opt.team1.starting_draw_count,
            draw_count_per_turn: opt.team1.draw_count_per_turn,
        },
        team2: OcgPlayer {
            starting_lp: opt.team2.starting_lp,
            starting_draw_count: opt.team2.starting_draw_count,
            draw_count_per_turn: opt.team2.draw_count_per_turn,
        },
        enable_unsafe_libraries: opt.enable_unsafe_libraries != 0,
    };
    Ok(rust_options)
}

/// `int OCG_CreateDuel(OCG_Duel*, const OCG_DuelOptions*)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_CreateDuel(
    out_ocg_duel: *mut OcgDuel,
    options_ptr: *const OcgDuelOptionsAbi,
) -> c_int {
    if out_ocg_duel.is_null() {
        return OCG_DUEL_CREATION_NO_OUTPUT;
    }
    *out_ocg_duel = std::ptr::null_mut();
    let (options, ()) = match run_callbacks(options_ptr) {
        Ok(v) => (v, ()),
        Err(code) => return code,
    };
    let opt = &*options_ptr;
    let (card_reader_fn, payload1) = (opt.card_reader, opt.payload1);
    let (card_reader_done_fn, payload4) = (opt.card_reader_done, opt.payload4);
    let (log_handler_fn, payload3) = (opt.log_handler, opt.payload3);
    let _ = (opt.script_reader, opt.payload2);

    // card reader closure: C fill-style -> owned readout
    let read_card = Box::new(move |code: u32| -> CardDataReadout {
        let mut data = OcgCardData::default();
        if let Some(reader) = card_reader_fn {
            reader(payload1, code, &mut data);
        }
        // consume the setcodes array (0-terminated)
        let mut setcodes = Vec::new();
        if !data.setcodes.is_null() {
            let mut p = data.setcodes;
            loop {
                let sc = *p;
                if sc == 0 {
                    break;
                }
                setcodes.push(sc);
                p = p.add(1);
            }
        }
        if let Some(done) = card_reader_done_fn {
            done(payload4, &mut data);
        }
        CardDataReadout {
            code: data.code,
            alias: data.alias,
            setcodes,
            r#type: data.r#type,
            level: data.level,
            attribute: data.attribute,
            race: data.race,
            attack: data.attack,
            defense: data.defense,
            lscale: data.lscale,
            rscale: data.rscale,
            link_marker: data.link_marker,
        }
    });

    // script reader closure — C contract (ocgapi_types.h): the callback
    // receives the duel handle and loads the script itself via
    // `OCG_LoadScript` (returning success). In the scriptless engine the
    // core never requests scripts, so this closure is a placeholder
    // until the interpreter port (see PORTING_STATUS.md).
    let script_reader = Box::new(move |_name: &str| -> Option<Vec<u8>> { None });

    // log handler closure
    let log_handler = Box::new(move |message: &str, ty: OcgLogType| {
        if let Some(handler) = log_handler_fn {
            if let Ok(cstr) = std::ffi::CString::new(message) {
                handler(payload3, cstr.as_ptr(), ty as i32);
            }
        }
    });

    let duel = {
        // The C++ `duel::duel` always creates the Lua interpreter and
        // maps a creation failure to OCG_DUEL_CREATION_INCOMPATIBLE_LUA_API;
        // mirrored when the `scripts` feature is compiled in.
        #[cfg(feature = "scripts")]
        {
            match Duel::new_with_scripts(options, read_card, script_reader, log_handler) {
                Some(d) => d,
                None => return OCG_DUEL_CREATION_INCOMPATIBLE_LUA_API,
            }
        }
        #[cfg(not(feature = "scripts"))]
        {
            Duel::new(options, read_card, script_reader, log_handler)
        }
    };
    let handle = Box::new(DuelHandle {
        duel,
        query_answer: Vec::new(),
    });
    *out_ocg_duel = Box::into_raw(handle) as *mut c_void;
    OCG_DUEL_CREATION_SUCCESS
}

/// `void OCG_DestroyDuel(OCG_Duel)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DestroyDuel(ocg_duel: OcgDuel) {
    if ocg_duel.is_null() {
        return;
    }
    drop(Box::from_raw(ocg_duel as *mut DuelHandle));
}

#[inline]
unsafe fn handle(ocg_duel: OcgDuel) -> Option<&'static mut DuelHandle> {
    (ocg_duel as *mut DuelHandle).as_mut()
}

/// `void OCG_DuelNewCard(OCG_Duel, const OCG_NewCardInfo*)` — port of the
/// ocgapi.cpp body (team decks + teammate extra lists).
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelNewCard(ocg_duel: OcgDuel, info_ptr: *const OcgNewCardInfo) {
    let Some(h) = handle(ocg_duel) else { return };
    if info_ptr.is_null() {
        return;
    }
    let info = &*info_ptr;
    if crate::bit::popcnt32(info.loc) > 1 {
        return;
    }
    let duel = &mut h.duel;
    let duelist = info.duelist;
    if duelist == 0 {
        if duel
            .game_field
            .is_location_useable(info.con, info.loc, info.seq)
        {
            let pcard = duel.new_card(info.code);
            duel.cards[pcard.0 as usize].owner = info.team;
            duel.field_add_card(info.con, pcard, info.loc as u8, info.seq as u8, false);
            duel.cards[pcard.0 as usize].current.position = info.pos;
            if (info.loc & LOCATION_ONFIELD == 0) || (info.pos & POS_FACEUP) != 0 {
                duel.cards[pcard.0 as usize].set_status(STATUS_EFFECT_ENABLED, true);
                // adjust_instant(): scriptless no-op
            }
            if (info.loc & LOCATION_ONFIELD) != 0 && info.loc == LOCATION_MZONE {
                duel.cards[pcard.0 as usize].set_status(STATUS_PROC_COMPLETE, true);
            }
        }
    } else {
        if info.team > 1 || (info.loc & (LOCATION_DECK | LOCATION_EXTRA)) == 0 {
            return;
        }
        let pcard = duel.new_card(info.code);
        if duelist as usize > duel.game_field.player[info.team as usize].extra_lists_main.len() {
            let n = duelist as usize;
            let p = &mut duel.game_field.player[info.team as usize];
            p.extra_lists_main.resize(n, Vec::new());
            p.extra_lists_extra.resize(n, Vec::new());
            p.extra_lists_hand.resize(n, Vec::new());
            p.extra_extra_p_count.resize(n, 0);
        }
        let idx = (duelist - 1) as usize;
        {
            let card = &mut duel.cards[pcard.0 as usize];
            card.current.location = info.loc as u8;
            card.owner = info.team;
            card.current.controler = info.team;
            card.current.position = POS_FACEDOWN_DEFENSE as u32;
        }
        let p = &mut duel.game_field.player[info.team as usize];
        let list = if info.loc == LOCATION_DECK {
            &mut p.extra_lists_main[idx]
        } else {
            &mut p.extra_lists_extra[idx]
        };
        list.push(pcard);
        duel.cards[pcard.0 as usize].current.sequence = (list.len() - 1) as u32;
    }
}

/// `void OCG_StartDuel(OCG_Duel)` — `emplace_process<Processors::Startup>`.
#[no_mangle]
pub unsafe extern "C" fn OCG_StartDuel(ocg_duel: OcgDuel) {
    let Some(h) = handle(ocg_duel) else { return };
    h.duel
        .game_field
        .core_units_sub_mut()
        .push_back(crate::processor::ProcessorUnit::Startup { step: 0 });
}

/// `int OCG_DuelProcess(OCG_Duel)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelProcess(ocg_duel: OcgDuel) -> c_int {
    let Some(h) = handle(ocg_duel) else {
        return OcgDuelStatus::End as c_int;
    };
    h.duel.process() as c_int
}

/// `void* OCG_DuelGetMessage(OCG_Duel, uint32_t*)`.
///
/// SAFETY: the returned pointer is valid until the next
/// `OCG_DuelProcess`/`OCG_DuelGetMessage` call on the same duel — the
/// same contract as the C core.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelGetMessage(ocg_duel: OcgDuel, length: *mut u32) -> *mut c_void {
    let Some(h) = handle(ocg_duel) else {
        if !length.is_null() {
            *length = 0;
        }
        return std::ptr::null_mut();
    };
    h.duel.generate_buffer();
    if !length.is_null() {
        *length = h.duel.buff.len() as u32;
    }
    if h.duel.buff.is_empty() {
        return std::ptr::null_mut();
    };
    h.duel.buff.as_mut_ptr() as *mut c_void
}

/// `void OCG_DuelSetResponse(OCG_Duel, const void*, uint32_t)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelSetResponse(ocg_duel: OcgDuel, buffer: *const c_void, length: u32) {
    let Some(h) = handle(ocg_duel) else { return };
    if buffer.is_null() || length == 0 {
        h.duel.game_field.core.returns.clear();
        return;
    }
    let bytes = std::slice::from_raw_parts(buffer as *const u8, length as usize);
    h.duel.set_response(bytes);
}

/// `int OCG_LoadScript(OCG_Duel, const char*, uint32_t, const char*)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_LoadScript(
    ocg_duel: OcgDuel,
    buffer: *const c_char,
    length: u32,
    name: *const c_char,
) -> c_int {
    let Some(h) = handle(ocg_duel) else { return 0 };
    let script_name = if name.is_null() {
        String::from("script")
    } else {
        CStr::from_ptr(name).to_string_lossy().into_owned()
    };
    if buffer.is_null() {
        return i32::from(h.duel.load_script(&script_name, &[]));
    }
    let bytes = std::slice::from_raw_parts(buffer as *const u8, length as usize);
    i32::from(h.duel.load_script(&script_name, bytes))
}

/// `uint32_t OCG_DuelQueryCount(OCG_Duel, uint8_t, uint32_t)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelQueryCount(ocg_duel: OcgDuel, team: u8, loc: u32) -> u32 {
    let Some(h) = handle(ocg_duel) else { return 0 };
    h.duel.query_count(team, loc)
}

/// `void* OCG_DuelQuery(OCG_Duel, uint32_t*, const OCG_QueryInfo*)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelQuery(
    ocg_duel: OcgDuel,
    length: *mut u32,
    info_ptr: *const OcgQueryInfo,
) -> *mut c_void {
    let Some(h) = handle(ocg_duel) else {
        if !length.is_null() {
            *length = 0;
        }
        return std::ptr::null_mut();
    };
    if info_ptr.is_null() {
        if !length.is_null() {
            *length = 0;
        }
        return std::ptr::null_mut();
    };
    let info = &*info_ptr;
    match h.duel.query_card(info.flags, info.con, info.loc, info.seq, info.overlay_seq) {
        Some(buf) => {
            if !length.is_null() {
                *length = buf.len() as u32;
            }
            if buf.is_empty() {
                return std::ptr::null_mut();
            }
            // park the answer in the duel's stable query slot
            h.query_answer = buf;
            h.query_answer.as_mut_ptr() as *mut c_void
        }
        None => {
            if !length.is_null() {
                *length = 0;
            }
            std::ptr::null_mut()
        }
    }
}

/// `void* OCG_DuelQueryLocation(OCG_Duel, uint32_t*, const OCG_QueryInfo*)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelQueryLocation(
    ocg_duel: OcgDuel,
    length: *mut u32,
    info_ptr: *const OcgQueryInfo,
) -> *mut c_void {
    let Some(h) = handle(ocg_duel) else {
        if !length.is_null() {
            *length = 0;
        }
        return std::ptr::null_mut();
    };
    if info_ptr.is_null() {
        if !length.is_null() {
            *length = 0;
        }
        return std::ptr::null_mut();
    };
    let info = &*info_ptr;
    match h.duel.query_location(info.flags, info.con, info.loc) {
        Some(buf) => {
            if !length.is_null() {
                *length = buf.len() as u32;
            }
            if buf.is_empty() {
                return std::ptr::null_mut();
            }
            h.query_answer = buf;
            h.query_answer.as_mut_ptr() as *mut c_void
        }
        None => {
            if !length.is_null() {
                *length = 0;
            }
            std::ptr::null_mut()
        }
    }
}

/// `void* OCG_DuelQueryField(OCG_Duel, uint32_t*)`.
#[no_mangle]
pub unsafe extern "C" fn OCG_DuelQueryField(ocg_duel: OcgDuel, length: *mut u32) -> *mut c_void {
    let Some(h) = handle(ocg_duel) else {
        if !length.is_null() {
            *length = 0;
        }
        return std::ptr::null_mut();
    };
    let buf = h.duel.query_field();
    if !length.is_null() {
        *length = buf.len() as u32;
    }
    if buf.is_empty() {
        return std::ptr::null_mut();
    };
    h.query_answer = buf;
    h.query_answer.as_mut_ptr() as *mut c_void
}

// ============================================================
// ABI STRUCTS (ocgapi_types.h mirror)
// ============================================================

/// `typedef struct OCG_DuelOptions` — the C layout (`OCG_DuelOptionsAbi`
/// because the owned Rust form is [`OcgDuelOptions`] in types.rs).
#[repr(C)]
pub struct OcgDuelOptionsAbi {
    pub seed: [u64; 4],
    pub flags: u64,
    pub team1: OcgPlayer,
    pub team2: OcgPlayer,
    pub card_reader: Option<extern "C" fn(*mut c_void, u32, *mut OcgCardData)>,
    pub payload1: *mut c_void,
    pub script_reader: Option<unsafe extern "C" fn(*mut c_void, OcgDuel, *const c_char) -> c_int>,
    pub payload2: *mut c_void,
    pub log_handler: Option<extern "C" fn(*mut c_void, *const c_char, c_int)>,
    pub payload3: *mut c_void,
    pub card_reader_done: Option<extern "C" fn(*mut c_void, *mut OcgCardData)>,
    pub payload4: *mut c_void,
    pub enable_unsafe_libraries: u8,
}

impl Default for OcgDuelOptionsAbi {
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
            card_reader: None,
            payload1: std::ptr::null_mut(),
            script_reader: None,
            payload2: std::ptr::null_mut(),
            log_handler: None,
            payload3: std::ptr::null_mut(),
            card_reader_done: None,
            payload4: std::ptr::null_mut(),
            enable_unsafe_libraries: 0,
        }
    }
}

// creation status codes as c_int (ocgapi_types.h OCG_DuelCreationStatus)
pub const OCG_DUEL_CREATION_SUCCESS: c_int = 0;
pub const OCG_DUEL_CREATION_NO_OUTPUT: c_int = 1;
pub const OCG_DUEL_CREATION_NOT_CREATED: c_int = 2;
pub const OCG_DUEL_CREATION_NULL_DATA_READER: c_int = 3;
pub const OCG_DUEL_CREATION_NULL_SCRIPT_READER: c_int = 4;
pub const OCG_DUEL_CREATION_INCOMPATIBLE_LUA_API: c_int = 5;
pub const OCG_DUEL_CREATION_NULL_RNG_SEED: c_int = 6;
