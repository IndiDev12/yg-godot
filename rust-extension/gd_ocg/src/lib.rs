//! gd_ocg - Godot GDExtension binding for ygopro-core (the EDOPro OCG API).
//!
//! Exposes the ocgapi to GDScript through the `OcgDuel` class:
//!  - card database feeding (from the merged cdb cache the editor builds)
//!  - lua card script loading (`script/` folders + in-memory registration)
//!  - duel creation / deck loading / message processing / responses / queries
//!
//! The C++ core is statically linked (see rust-extension/build-ocgcore.sh);
//! only the compiled library ships in `bin/`.

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int, c_void};
use std::path::PathBuf;
use std::sync::{Arc, LazyLock, Mutex, RwLock};

use godot::builtin::{GString, PackedByteArray, PackedInt32Array, PackedInt64Array, PackedStringArray, Vector2i};
use godot::classes::RefCounted;
use godot::obj::Base;
use godot::prelude::{godot_api, godot_print, ExtensionLibrary, GodotClass, gdextension};

mod ffi;
use ffi::*;

// ---------------------------------------------------------------------------
// core constants used on the Rust side (mirrors of ocgapi_constants.h)
// ---------------------------------------------------------------------------

const TYPE_LINK: u32 = 0x4000_0000;
const PRELOAD_ORDER: [&str; 2] = ["constant.lua", "utility.lua"];

/// Lua 5.2-style `bit` table emulation on Lua 5.4 native operators.
/// Loaded before every scriptlib file: classic card scripts and the classic
/// utility/procedure libraries call `bit.band` & friends heavily.
const BIT_COMPAT_CHUNK: &str = r#"-- gd_ocg bit compatibility (Lua 5.4 native ops)
-- classic card scripts / utility call bit.band & friends
bit = bit or {}
local floor = math.floor
function bit.tobit(n) return floor(n) end
function bit.tohex(n, w) w = w or 8 return string.format("%0" .. w .. "X", floor(n) & 0xFFFFFFFF) end
function bit.bnot(x) return ~floor(x) end
local function mk(fn) return function(a, b) return fn(floor(a), floor(b)) end end
bit.band = mk(function(a, b) return a & b end)
bit.bor = mk(function(a, b) return a | b end)
bit.bxor = mk(function(a, b) return a ~ b end)
function bit.lshift(x, n) return floor(x) << floor(n) end
function bit.rshift(x, n) return floor(x) >> floor(n) end
function bit.arshift(x, n) return floor(x) >> floor(n) end
function bit.bswap(x)
        local n = floor(x)
        local r = 0
        for i = 0, 3 do
                local b = (n >> (i * 8)) & 0xFF
                r = (r << 8) | b
        end
        return r
end
"#;

// ---------------------------------------------------------------------------
// global state: card database, script sources
// ---------------------------------------------------------------------------

#[derive(Clone)]
struct CardEntry {
    alias: u32,
    setcodes: Vec<u16>,
    card_type: u32,
    raw_level: u32, // cdb packing: bits 0-7 level, 16-23 rscale, 24-31 lscale
    attribute: u32,
    race: u64,
    attack: i32,
    defense: i32,
}

static CARD_DB: LazyLock<RwLock<HashMap<u32, CardEntry>>> =
    LazyLock::new(|| RwLock::new(HashMap::new()));

static SCRIPT_ROOTS: LazyLock<RwLock<Vec<PathBuf>>> = LazyLock::new(|| RwLock::new(Vec::new()));

/// Card-script search paths: the roots themselves PLUS each root's
/// immediate sub-folders (EDOPro script packs ship c*.lua inside
/// `script/official/`, `script/goat/`, `script/non-official/`, ...).
/// Populated by refresh_script_paths() whenever roots change.
static SCRIPT_PATHS: LazyLock<RwLock<Vec<PathBuf>>> = LazyLock::new(|| RwLock::new(Vec::new()));

static MEMORY_SCRIPTS: LazyLock<RwLock<HashMap<String, Arc<Vec<u8>>>>> =
    LazyLock::new(|| RwLock::new(HashMap::new()));

/// (Re)builds SCRIPT_PATHS: every root first (flat layout), then every
/// one-level sub-folder of every root (pack layout). Card scripts are
/// looked up in this order, so a flat `script/c123.lua` wins over a
/// `script/official/c123.lua`.
fn refresh_script_paths(roots: &[PathBuf]) {
    let mut paths: Vec<PathBuf> = Vec::new();
    for root in roots {
        if root.is_dir() && !paths.contains(root) {
            paths.push(root.clone());
        }
    }
    for root in roots {
        let Ok(rd) = std::fs::read_dir(root) else {
            continue;
        };
        for entry in rd.flatten() {
            let path = entry.path();
            if path.is_dir() && !paths.contains(&path) {
                paths.push(path);
            }
        }
    }
    *SCRIPT_PATHS.write().unwrap() = paths;
}

struct LogSink {
    entries: Mutex<Vec<(String, i32)>>,
}

impl LogSink {
    fn push(&self, msg: String, log_type: i32) {
        // bound the log to avoid runaway memory on script error loops
        let mut guard = self.entries.lock().unwrap();
        if guard.len() < 512 {
            guard.push((msg, log_type));
        }
    }
}

// ---------------------------------------------------------------------------
// core callbacks (C ABI)
// ---------------------------------------------------------------------------

unsafe extern "C" fn cb_card_reader(_payload: *mut c_void, code: u32, data: *mut OCG_CardData) {
    let out = &mut *data;
    let entry = CARD_DB.read().unwrap().get(&code).cloned();
    match entry {
        Some(e) => {
            out.code = code;
            out.alias = e.alias;
            out.r#type = e.card_type;
            out.level = e.raw_level & 0xFF;
            out.lscale = (e.raw_level >> 24) & 0xFF;
            out.rscale = (e.raw_level >> 16) & 0xFF;
            out.attribute = e.attribute;
            out.race = e.race;
            out.attack = e.attack;
            out.defense = e.defense;
            out.link_marker = if e.card_type & TYPE_LINK != 0 {
                e.defense as u32
            } else {
                0
            };
            if e.setcodes.is_empty() {
                out.setcodes = std::ptr::null_mut();
            } else {
                // layout: [len: u16][setcodes...][0]
                let mut buf: Vec<u16> = Vec::with_capacity(e.setcodes.len() + 2);
                buf.push(e.setcodes.len() as u16);
                buf.extend_from_slice(&e.setcodes);
                buf.push(0);
                let mut boxed = buf.into_boxed_slice();
                let base = boxed.as_mut_ptr();
                std::mem::forget(boxed);
                out.setcodes = base.add(1);
            }
        }
        None => {
            *out = OCG_CardData::zeroed();
            out.code = code;
        }
    }
}

unsafe extern "C" fn cb_card_reader_done(_payload: *mut c_void, data: *mut OCG_CardData) {
    let ptr = (*data).setcodes;
    if !ptr.is_null() {
        // recover the prefixed allocation: [len][...][0]
        let base = ptr.sub(1);
        let len = (*base as usize) + 2;
        drop(Vec::from_raw_parts(base, len, len));
        (*data).setcodes = std::ptr::null_mut();
    }
}

fn is_card_script_name(name: &str) -> bool {
    // The name arrives WITH its ".lua" extension ("c46986414.lua") - strip
    // it before matching "c" + digits. Without the strip the "." always
    // fails the match and preload_scriptlib then force-loads EVERY card
    // script as scriptlib at duel creation: each runs OUTSIDE the core's
    // card-script context (self_table/self_code unset -> "attempt to
    // index a nil value" per card, a multi-second start stall / freeze
    // with a flattened pack, and cards left without working effects).
    // Card scripts must load ON DEMAND through cb_script_reader instead.
    let stem = name.strip_suffix(".lua").unwrap_or(name);
    let mut chars = stem.chars();
    if chars.next() != Some('c') {
        return false;
    }
    let mut has_digit = false;
    for c in chars {
        if c.is_ascii_digit() {
            has_digit = true;
        } else {
            return false;
        }
    }
    has_digit
}

/// Loads a script buffer into the given duel through the guarded shim.
unsafe fn load_script_into(duel: OCG_Duel, name: &str, bytes: &[u8]) -> bool {
    let Ok(cname) = CString::new(name) else {
        return false;
    };
    GD_OCG_LoadScript(
        duel,
        bytes.as_ptr() as *const c_char,
        bytes.len() as u32,
        cname.as_ptr(),
    ) != 0
}

unsafe extern "C" fn cb_script_reader(
    _payload: *mut c_void,
    duel: OCG_Duel,
    name: *const c_char,
) -> c_int {
    let Ok(raw_name) = CStr::from_ptr(name).to_str() else {
        return 0;
    };
    // sanitize to a bare file name - the core only ever asks for names
    // like "c46986414.lua", but never trust path separators from data
    let clean = raw_name
        .rsplit('/')
        .next()
        .unwrap_or(raw_name)
        .rsplit('\\')
        .next()
        .unwrap_or(raw_name);

    if let Some(bytes) = MEMORY_SCRIPTS.read().unwrap().get(clean).cloned() {
        return load_script_into(duel, clean, &bytes) as c_int;
    }
    // flat files first, then the pack's sub-folders (official/, goat/,
    // non-official/, pre-errata/... - each c*.lua is found by name)
    let search = SCRIPT_PATHS.read().unwrap().clone();
    for dir in &search {
        let path = dir.join(clean);
        if let Ok(bytes) = std::fs::read(&path) {
            return load_script_into(duel, clean, &bytes) as c_int;
        }
    }
    0
}

unsafe extern "C" fn cb_log_handler(payload: *mut c_void, string: *const c_char, log_type: c_int) {
    if payload.is_null() {
        return;
    }
    let sink = &*(payload as *const LogSink);
    let msg = if string.is_null() {
        String::new()
    } else {
        CStr::from_ptr(string).to_string_lossy().into_owned()
    };
    sink.push(msg, log_type);
}

// ---------------------------------------------------------------------------
// setcode string parsing ("0x3008 0x121", "122", "" ...)
// ---------------------------------------------------------------------------

/// Parses the cdb `setcode` value into the card's 16-bit series list.
///
/// ROUND 32 root cause: the classic cdb stores setcode as ONE INTEGER
/// packing up to FOUR 16-bit series (e.g. 4194526 = 0x4000DE = the
/// Exodia (0xDE) AND Forbidden One (0x40) archetypes together). The
/// old parser read each token as a plain `u16`, so any multi-series
/// value (> 0xFFFF) failed the parse and was SILENTLY DROPPED - the
/// card lost every archetype in the engine, every `IsSetCard` check
/// failed and its effects could never activate ("a lot of cards not
/// able to activate effects"). Values over 0xFFFF now split into their
/// four 16-bit series chunks; plain single-series numbers, "0x"-style
/// tokens and delimiter lists keep working.
fn parse_setcodes(raw: &str) -> Vec<u16> {
    let mut out: Vec<u16> = Vec::new();
    for token in raw.split(|c: char| c == ' ' || c == ',' || c == ';') {
        let token = token.trim();
        if token.is_empty() {
            continue;
        }
        let value = if let Some(hex) = token.strip_prefix("0x").or_else(|| token.strip_prefix("0X")) {
            u64::from_str_radix(hex, 16).ok()
        } else {
            token.parse::<u64>().ok()
        };
        if let Some(v) = value {
            if v > 0xFFFF {
                // one packed multi-series value: four 16-bit chunks
                for shift in [0u32, 16, 32, 48] {
                    let series = ((v >> shift) & 0xFFFF) as u16;
                    if series != 0 && !out.contains(&series) {
                        out.push(series);
                    }
                }
            } else {
                let series = v as u16;
                if series != 0 && !out.contains(&series) {
                    out.push(series);
                }
            }
        }
    }
    out
}

// ---------------------------------------------------------------------------
// OcgDuel - the Godot-facing class
// ---------------------------------------------------------------------------

#[derive(GodotClass)]
#[class(base = RefCounted, init)]
pub struct OcgDuel {
    duel: OCG_Duel,
    sink: *mut LogSink,
    creation_status: i32,
    preloaded: HashSet<String>,
    options_flags: u64,

    #[base]
    base: Base<RefCounted>,
}

#[godot_api]
impl OcgDuel {
    // -------------------------------------------------------------------
    // statics: version, card db feed, script sources
    // -------------------------------------------------------------------

    /// Version of the linked ocgapi (major, minor).
    #[func]
    fn get_core_version(&self) -> Vector2i {
        let mut major: c_int = 0;
        let mut minor: c_int = 0;
        unsafe {
            // OCG_GetVersion is a trivial accessor, safe to call directly
            extern "C" {
                fn OCG_GetVersion(major: *mut c_int, minor: *mut c_int);
            }
            OCG_GetVersion(&mut major, &mut minor);
        }
        Vector2i::new(major, minor)
    }

    /// Feeds the shared card database used by every duel. All arrays are
    /// parallel; `raw_levels` keeps the cdb packing (level + pendulum
    /// scales); `setcode_strings` carries the raw cdb `setcode` column.
    /// Returns the number of cards stored.
    #[func]
    fn feed_cards_batch(&self, 
        codes: PackedInt32Array,
        aliases: PackedInt32Array,
        card_types: PackedInt32Array,
        raw_levels: PackedInt32Array,
        attributes: PackedInt32Array,
        races: PackedInt64Array,
        attacks: PackedInt32Array,
        defenses: PackedInt32Array,
        setcode_strings: PackedStringArray,
    ) -> i32 {
        let n = codes.len();
        if aliases.len() != n
            || card_types.len() != n
            || raw_levels.len() != n
            || attributes.len() != n
            || races.len() != n
            || attacks.len() != n
            || defenses.len() != n
            || setcode_strings.len() != n
        {
            godot::prelude::godot_error!("gd_ocg: feed_cards_batch arrays are not parallel");
            return 0;
        }
        let mut db = CARD_DB.write().unwrap();
        db.reserve(n);
        for i in 0..n {
            let code = codes.as_slice()[i] as u32;
            let def = defenses.as_slice()[i];
            let link_marker = if (card_types.as_slice()[i] as u32) & TYPE_LINK != 0 {
                def
            } else {
                0
            };
            let _ = link_marker; // computed from def on read; kept for clarity
            db.insert(
                code,
                CardEntry {
                    alias: aliases.as_slice()[i] as u32,
                    setcodes: parse_setcodes(&setcode_strings.as_slice()[i].to_string()),
                    card_type: card_types.as_slice()[i] as u32,
                    raw_level: raw_levels.as_slice()[i] as u32,
                    attribute: attributes.as_slice()[i] as u32,
                    race: races.as_slice()[i] as u64,
                    attack: attacks.as_slice()[i],
                    defense: def,
                },
            );
        }
        db.len() as i32
    }

    /// Absolute script folder paths searched for card lua scripts
    /// (e.g. globalized "res://script" / "user://script"). Card scripts
    /// `c<passcode>.lua` are loaded on demand; `constant.lua`,
    /// `utility.lua` and every other non-card `.lua` in the roots are
    /// preloaded into each new duel.
    ///
    /// If a duel is ALREADY created when the roots arrive, the scriptlib
    /// is (re)preloaded into it right away: `utility.lua` defines the
    /// `GetID` global every card script calls on its first line, so the
    /// caller-side ordering (recreate-before-roots vs roots-before-
    /// recreate) can never leave card scripts running without it
    /// ("attempt to call a nil value (global 'GetID')").
    #[func]
    fn set_script_roots(&mut self, paths: PackedStringArray) {
        {
            let mut roots = SCRIPT_ROOTS.write().unwrap();
            roots.clear();
            for p in paths.as_slice() {
                let path = PathBuf::from(p.to_string());
                if path.is_dir() && !roots.contains(&path) {
                    roots.push(path);
                }
            }
        }
        let roots = SCRIPT_ROOTS.read().unwrap().clone();
        refresh_script_paths(&roots);
        if self.is_valid() {
            self.preload_scriptlib();
        }
    }

    /// Registers a lua script in memory (e.g. downloaded or generated).
    /// Takes precedence over files with the same name.
    #[func]
    fn register_script(&self, name: GString, bytes: PackedByteArray) -> bool {
        let key = name.to_string();
        if key.is_empty() || key.contains('/') || key.contains('\\') {
            return false;
        }
        MEMORY_SCRIPTS
            .write()
            .unwrap()
            .insert(key, Arc::new(bytes.to_vec()));
        true
    }

    #[func]
    fn clear_registered_scripts(&self) {
        MEMORY_SCRIPTS.write().unwrap().clear();
    }

    // -------------------------------------------------------------------
    // construction
    // -------------------------------------------------------------------

    /// Creates the duel on this instance (freeing any previous one).
    /// `seed` 0 randomizes. `flags` is the DUEL_* bitmask (use the
    /// DUEL_MODE_* presets from DuelConstants.gd). Per-team: starting
    /// LP, starting hand, cards drawn each turn. Returns the
    /// OCG_DUEL_CREATION_* status (0 = success).
    #[func]
    fn recreate(
        &mut self,
        seed: i64,
        flags: i64,
        team1_lp: i32,
        team1_hand: i32,
        team1_draw: i32,
        team2_lp: i32,
        team2_hand: i32,
        team2_draw: i32,
        unsafe_libs: bool,
    ) -> i32 {
        self.destroy();
        self.creation_status = -1;
        let sink = Box::into_raw(Box::new(LogSink {
            entries: Mutex::new(Vec::new()),
        }));

        let seeds: [u64; 4] = if seed != 0 {
            let s = seed as u64;
            [s, s.rotate_left(17), !s, s ^ 0x9E37_79B9_7F4A_7C15]
        } else {
            use std::time::{SystemTime, UNIX_EPOCH};
            let t = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_nanos() as u64)
                .unwrap_or(0x1234_5678);
            [t, t.rotate_left(29), t ^ 0xDEAD_BEEF, !t]
        };

        let options = OCG_DuelOptions {
            seed: seeds,
            flags: flags as u64,
            team1: OCG_Player {
                startingLP: team1_lp.max(0) as u32,
                startingDrawCount: team1_hand.max(0) as u32,
                drawCountPerTurn: team1_draw.max(0) as u32,
            },
            team2: OCG_Player {
                startingLP: team2_lp.max(0) as u32,
                startingDrawCount: team2_hand.max(0) as u32,
                drawCountPerTurn: team2_draw.max(0) as u32,
            },
            cardReader: Some(cb_card_reader),
            payload1: std::ptr::null_mut(),
            scriptReader: Some(cb_script_reader),
            payload2: std::ptr::null_mut(),
            logHandler: Some(cb_log_handler),
            payload3: sink as *mut c_void,
            cardReaderDone: Some(cb_card_reader_done),
            payload4: std::ptr::null_mut(),
            enableUnsafeLibraries: unsafe_libs as u8,
        };

        let mut duel: OCG_Duel = std::ptr::null_mut();
        let status = unsafe { GD_OCG_CreateDuel(&mut duel, &options) };
        if status != 0 {
            godot_print!("gd_ocg: OCG_CreateDuel status {status}");
            unsafe { drop(Box::from_raw(sink)) };
            self.sink = std::ptr::null_mut();
            self.duel = std::ptr::null_mut();
            self.creation_status = status;
            return status;
        }
        self.duel = duel;
        self.sink = sink;
        self.creation_status = status;
        self.options_flags = flags as u64;
        self.preloaded.clear();
        self.preload_scriptlib();
        status
    }

    // -------------------------------------------------------------------
    // instance: deck / duel flow
    // -------------------------------------------------------------------

    /// OCG_DUEL_CREATION_* status of `create` (0 = success).
    #[func]
    fn get_creation_status(&self) -> i32 {
        self.creation_status
    }

    #[func]
    fn is_valid(&self) -> bool {
        self.creation_status == 0 && !self.duel.is_null()
    }

    /// Duel option flags this duel was created with.
    #[func]
    fn get_options_flags(&self) -> i64 {
        self.options_flags as i64
    }

    /// Adds a card to the duel (before start_duel).
    /// `duelist` 0 = regular single-duelist card.
    #[func]
    fn new_card(
        &mut self,
        team: i32,
        duelist: i32,
        code: i64,
        con: i32,
        loc: i32,
        seq: i32,
        pos: i32,
    ) -> bool {
        if !self.is_valid() {
            return false;
        }
        let info = OCG_NewCardInfo {
            team: team.clamp(0, 1) as u8,
            duelist: duelist.max(0) as u8,
            code: code as u32,
            con: con.clamp(0, 1) as u8,
            loc: loc as u32,
            seq: seq as u32,
            pos: pos as u32,
        };
        unsafe { GD_OCG_DuelNewCard(self.duel, &info) };
        true
    }

    #[func]
    fn start_duel(&mut self) {
        if self.is_valid() {
            unsafe { GD_OCG_StartDuel(self.duel) };
        }
    }

    /// Runs the engine until it produces messages, needs a response or
    /// ends. Returns OCG_DUEL_STATUS_* (0 end, 1 awaiting response,
    /// 2 continue - call again). Read messages with get_message().
    #[func]
    fn process(&mut self) -> i32 {
        if !self.is_valid() {
            return 0;
        }
        unsafe { GD_OCG_DuelProcess(self.duel) }
    }

    /// Message buffer produced by the last process() call. Messages are
    /// length prefixed: u32 size, then that many bytes (first byte = id).
    #[func]
    fn get_message(&mut self) -> PackedByteArray {
        if !self.is_valid() {
            return PackedByteArray::new();
        }
        let mut len: u32 = 0;
        let ptr = unsafe { GD_OCG_DuelGetMessage(self.duel, &mut len) };
        if ptr.is_null() || len == 0 {
            return PackedByteArray::new();
        }
        let slice = unsafe { std::slice::from_raw_parts(ptr as *const u8, len as usize) };
        PackedByteArray::from(slice)
    }

    #[func]
    fn set_response(&mut self, bytes: PackedByteArray) {
        if !self.is_valid() || bytes.is_empty() {
            return;
        }
        unsafe {
            let slice = bytes.as_slice();
            GD_OCG_DuelSetResponse(self.duel, slice.as_ptr() as *const c_void, slice.len() as u32)
        };
    }

    /// Convenience: responds with a single little-endian u32 value
    /// (the usual "picked index/option/answer" response).
    #[func]
    fn set_response_i32(&mut self, value: i32) {
        self.set_response(PackedByteArray::from(value.to_le_bytes()));
    }

    #[func]
    fn set_response_i64(&mut self, value: i64) {
        self.set_response(PackedByteArray::from(value.to_le_bytes()));
    }

    // -------------------------------------------------------------------
    // instance: queries
    // -------------------------------------------------------------------

    #[func]
    fn query_count(&mut self, team: i32, loc: i32) -> i32 {
        if !self.is_valid() {
            return 0;
        }
        unsafe { GD_OCG_DuelQueryCount(self.duel, team.clamp(0, 1) as u8, loc as u32) as i32 }
    }

    /// Single-card query (QUERY_FLAG values from DuelConstants.gd).
    #[func]
    fn query_card(
        &mut self,
        con: i32,
        loc: i32,
        seq: i32,
        overlay_seq: i32,
        flags: i64,
    ) -> PackedByteArray {
        if !self.is_valid() {
            return PackedByteArray::new();
        }
        let info = OCG_QueryInfo {
            flags: flags as u32,
            con: con.clamp(0, 1) as u8,
            loc: loc as u32,
            seq: seq.max(0) as u32,
            overlay_seq: overlay_seq.max(0) as u32,
        };
        let mut len: u32 = 0;
        let ptr = unsafe { GD_OCG_DuelQuery(self.duel, &mut len, &info) };
        copy_buffer(ptr, len)
    }

    /// Whole-location query (u32 total size, then per-card blocks).
    #[func]
    fn query_location(&mut self, con: i32, loc: i32, flags: i64) -> PackedByteArray {
        if !self.is_valid() {
            return PackedByteArray::new();
        }
        let info = OCG_QueryInfo {
            flags: flags as u32,
            con: con.clamp(0, 1) as u8,
            loc: loc as u32,
            seq: 0,
            overlay_seq: 0,
        };
        let mut len: u32 = 0;
        let ptr = unsafe { GD_OCG_DuelQueryLocation(self.duel, &mut len, &info) };
        copy_buffer(ptr, len)
    }

    /// Full field query (options, LPs, zones, counts, chains).
    #[func]
    fn query_field(&mut self) -> PackedByteArray {
        if !self.is_valid() {
            return PackedByteArray::new();
        }
        let mut len: u32 = 0;
        let ptr = unsafe { GD_OCG_DuelQueryField(self.duel, &mut len) };
        copy_buffer(ptr, len)
    }

    // -------------------------------------------------------------------
    // instance: scripts + logs
    // -------------------------------------------------------------------

    /// Manually loads a lua buffer into THIS duel (executed immediately).
    #[func]
    fn load_script(&mut self, name: GString, bytes: PackedByteArray) -> bool {
        if !self.is_valid() || name.to_string().is_empty() {
            return false;
        }
        unsafe { load_script_into(self.duel, &name.to_string(), bytes.as_slice()) }
    }

    /// Drains buffered core log lines. Format: "<type>\\t<message>".
    #[func]
    fn drain_logs(&mut self) -> PackedStringArray {
        let mut out = PackedStringArray::new();
        if self.sink.is_null() {
            return out;
        }
        let sink = unsafe { &*self.sink };
        let entries: Vec<(String, i32)> = {
            let mut guard = sink.entries.lock().unwrap();
            std::mem::take(&mut *guard)
        };
        for (msg, log_type) in entries {
            out.push(&format!("{log_type}\t{msg}"));
        }
        out
    }

    /// Frees the duel immediately (safe to call twice; also runs on free).
    #[func]
    fn destroy(&mut self) {
        if !self.duel.is_null() {
            unsafe { GD_OCG_DestroyDuel(self.duel) };
            self.duel = std::ptr::null_mut();
        }
        if !self.sink.is_null() {
            unsafe { drop(Box::from_raw(self.sink)) };
            self.sink = std::ptr::null_mut();
        }
        self.creation_status = -1;
    }

    // -------------------------------------------------------------------
    // internal
    // -------------------------------------------------------------------

    fn preload_scriptlib(&mut self) {
        if !self.is_valid() {
            return;
        }
        // 0) bit-table compatibility chunk (classic scripts need bit.*)
        unsafe { load_script_into(self.duel, "_gd_bit_compat.lua", BIT_COMPAT_CHUNK.as_bytes()) };
        // Per-root preload, in ROOT order: every non-card .lua file of
        // every script root loads (constant.lua + utility.lua first so a
        // root's own library dependencies exist, then the rest
        // alphabetically). Loading is keyed per (root, file) - NOT per
        // file name: with an EDOPro script pack dropped next to the
        // built-in res://script subset, name-dedupe skipped the PACK's
        // constant.lua / utility.lua, so every pack proc_*.lua and
        // cards_specific_functions.lua half-crashed at load (`Cost` /
        // `EFFECT_FLAG_CANNOT_NEGATE` / `aux.FunctionWithNamedArgs`
        // nil) and cards ended up with partially registered effects.
        // Re-loading the pack's scriptlib REPLACES the globals with the
        // modern definitions, exactly like EDOPro loads its own pack.
        //
        // Round 30: the pack's SUBFOLDERS' scriptlib loads too (root
        // files first, then each immediate subfolder's non-card .lua in
        // folder order) - the ProjectIgnis pack ships
        // unofficial/proc_unofficial.lua + rankup_functions.lua there,
        // and unofficial card scripts require them.
        let roots = SCRIPT_ROOTS.read().unwrap().clone();
        for root in roots {
            // 1) the root's fixed preload order
            for name in PRELOAD_ORDER {
                self.preload_one(&root, name);
            }
            // 2) every other non-card lua of THIS root, alphabetical
            let mut names: Vec<String> = Vec::new();
            if let Ok(rd) = std::fs::read_dir(&root) {
                for entry in rd.flatten() {
                    let path = entry.path();
                    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
                        continue;
                    };
                    if !ext.eq_ignore_ascii_case("lua") {
                        continue;
                    }
                    let Some(file) = path.file_name().and_then(|f| f.to_str()) else {
                        continue;
                    };
                    if is_card_script_name(file) {
                        continue;
                    }
                    if !names.iter().any(|n| n == file) {
                        names.push(file.to_string());
                    }
                }
            }
            names.sort();
            for name in names {
                self.preload_one(&root, &name);
            }
            // 3) the immediate subfolders' non-card lua (unofficial/
            //    proc_unofficial.lua, ...), folder order alphabetical
            let mut subs: Vec<PathBuf> = Vec::new();
            if let Ok(rd) = std::fs::read_dir(&root) {
                for entry in rd.flatten() {
                    let path = entry.path();
                    if path.is_dir() {
                        subs.push(path);
                    }
                }
            }
            subs.sort();
            for sub in subs {
                let mut sub_names: Vec<String> = Vec::new();
                if let Ok(rd) = std::fs::read_dir(&sub) {
                    for entry in rd.flatten() {
                        let path = entry.path();
                        let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
                            continue;
                        };
                        if !ext.eq_ignore_ascii_case("lua") {
                            continue;
                        }
                        let Some(file) = path.file_name().and_then(|f| f.to_str()) else {
                            continue;
                        };
                        if is_card_script_name(file) {
                            continue;
                        }
                        if !sub_names.iter().any(|n| n == file) {
                            sub_names.push(file.to_string());
                        }
                    }
                }
                sub_names.sort();
                for name in sub_names {
                    self.preload_one(&sub, &name);
                }
            }
        }
    }

    fn preload_one(&mut self, root: &PathBuf, name: &str) {
        let key = format!("{}/{}", root.display(), name);
        if !self.is_valid() || self.preloaded.contains(&key) {
            return;
        }
        let bytes = if let Some(b) = MEMORY_SCRIPTS.read().unwrap().get(name).cloned() {
            Some(b)
        } else {
            std::fs::read(root.join(name)).ok().map(Arc::new)
        };
        if let Some(bytes) = bytes {
            unsafe { load_script_into(self.duel, name, &bytes) };
            self.preloaded.insert(key);
        }
    }
}

impl Drop for OcgDuel {
    fn drop(&mut self) {
        self.destroy();
    }
}

fn copy_buffer(ptr: *mut c_void, len: u32) -> PackedByteArray {
    if ptr.is_null() || len == 0 {
        return PackedByteArray::new();
    }
    let slice = unsafe { std::slice::from_raw_parts(ptr as *const u8, len as usize) };
    PackedByteArray::from(slice)
}

// ---------------------------------------------------------------------------
// extension entry point
// ---------------------------------------------------------------------------

struct GdOcgExtension;

#[gdextension]
unsafe impl ExtensionLibrary for GdOcgExtension {}
