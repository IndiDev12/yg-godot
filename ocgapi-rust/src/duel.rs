//! Port of `duel.h` + `duel.cpp` — the engine root object: card/effect/
//! group arenas, the data cache, the callbacks, the message outbox and
//! the query layer (`OCG_DuelQuery*` / `query_count` bodies).
//!
//! ## Memory-model translation
//!
//! | C++ (raw pointer web)                  | Rust (arena + ids)              |
//! |----------------------------------------|---------------------------------|
//! | `std::unordered_set<card*> cards`      | `Vec<Card>` + `CardId`          |
//! | `card*` fields (reason, equip, ...)   | `CardId` handles                |
//! | `std::unordered_set<effect*>`         | `Vec<Effect>` + `EffectId`      |
//! | `owned_lua<group>`                     | `Vec<Group>` + `GroupId`        |
//! | `interpreter* lua`                     | `Box<dyn ScriptEngine>` (noop)  |
//!
//! `duel::~duel()` frees everything in the C++; here `Drop` is trivial —
//! the arenas own their contents and no manual cleanup can be forgotten.

use std::collections::{BTreeMap, BTreeSet, VecDeque};

use crate::card::{Card, CardData, CardId};
use crate::effect::{Effect, EffectId};
use crate::effect_constants::EFFECT_PUBLIC;
use crate::field::{card_info_location, Field};
use crate::group::{Group, GroupId};
use crate::msg::DuelMessage;
use crate::ocgapi_constants::*;
use crate::rng::Xoshiro256StarStar;
use crate::types::{CardDataReadout, OcgDuelStatus, OcgDuelOptions, OcgLogType};

/// The script-engine seam. The C++ core embeds a Lua 5.4 interpreter
/// (`interpreter` + `scriptlib`); the Rust port keeps that boundary as a
/// trait so the engine can run in a fully scriptless mode while the
/// Lua-backed engine (`interpreter::Interpreter`, behind the `scripts`
/// feature) is attached only when needed.
///
/// Methods take `&self` + `&mut Duel` (not `&mut self`): the C++ interpreter
/// reaches back into the duel through a stored `duel*`, and script callbacks
/// re-enter the duel object while the interpreter is mid-call. The Rust
/// port routes every engine entry through [`Duel::with_engine`], which
/// temporarily detaches the engine from the duel (so the two never alias)
/// and hands the interpreter interior mutability instead.
pub trait ScriptEngine {
    /// `interpreter::register_card` — keep the card visible to scripts
    /// (the Lua engine also loads `c<code>.lua` and runs `initial_effect`).
    fn register_card(&self, _duel: &mut Duel, _pcard: CardId) {}
    /// `interpreter::register_effect`.
    fn register_effect(&self, _duel: &mut Duel, _peffect: EffectId) {}
    /// `interpreter::unregister_effect`.
    fn unregister_effect(&self, _duel: &mut Duel, _peffect: EffectId) {}
    /// `interpreter::register_group`.
    fn register_group(&self, _duel: &mut Duel, _pgroup: GroupId) {}
    /// `interpreter::collect` — gc trigger.
    fn collect(&self, _duel: &mut Duel, _full: bool) {}
    /// `interpreter::load_script` — false when the script cannot run.
    fn load_script(&self, _duel: &mut Duel, _name: &str, _buffer: &[u8]) -> bool {
        false
    }
}

/// The scriptless default engine: duels run (draws, phases, prompts) but
/// no card scripts exist — `load_script` reports success without effects
/// so a client can preload its scriptlib without failing creation.
#[derive(Debug, Clone, Default)]
pub struct ScriptlessEngine;

impl ScriptEngine for ScriptlessEngine {
    fn load_script(&self, _duel: &mut Duel, _name: &str, _buffer: &[u8]) -> bool {
        // accept the chunk (the C++ would compile it); effect callbacks
        // never fire because none are registered.
        true
    }
}

/// Data-reader callback: fills the static card data for `code`.
pub type CardReaderFn = Box<dyn FnMut(u32) -> CardDataReadout>;
/// Log callback.
pub type LogHandlerFn = Box<dyn FnMut(&str, OcgLogType)>;
/// Script-reader callback: returns the script chunk bytes for a name.
pub type ScriptReaderFn = Box<dyn FnMut(&str) -> Option<Vec<u8>>>;

/// Port of `class duel` (duel.h).
pub struct Duel {
    /// `std::vector<uint8_t> buff` — the flattened message buffer.
    pub buff: Vec<u8>,
    /// `std::vector<uint8_t> query_buffer`.
    pub query_buffer: Vec<u8>,
    /// `field* game_field`.
    pub game_field: Field,
    /// `interpreter* lua` — the script engine seam.
    pub lua: Box<dyn ScriptEngine>,
    /// `std::unordered_set<card*> cards` — arena; CardId == index.
    pub cards: Vec<Card>,
    /// `std::unordered_set<group*> groups`.
    pub groups: Vec<Group>,
    /// `std::unordered_set<effect*> effects`.
    pub effects: Vec<Effect>,
    /// `std::unordered_set<card*> assumes`.
    pub assumes: Vec<CardId>,
    /// `std::unordered_map<uint32_t, card_data> data_cache`.
    pub data_cache: BTreeMap<u32, CardData>,
    /// `std::deque<duel_message> messages` (private in C++).
    pub(crate) messages: VecDeque<DuelMessage>,
    /// `RNG::Xoshiro256StarStar random`.
    pub random: Xoshiro256StarStar,
    /// `OCG_DataReader read_card_callback` (+ payload).
    pub read_card_callback: CardReaderFn,
    /// `OCG_ScriptReader read_script_callback`.
    pub read_script_callback: ScriptReaderFn,
    /// `OCG_LogHandler handle_message_callback`.
    pub handle_message_callback: LogHandlerFn,
    /// `bool valid_lua_lib` equivalent: engine created successfully.
    pub options: OcgDuelOptions,
    /// `game_field->temp_card` card slot (id of the temp card).
    pub temp_card: CardId,
}

impl std::fmt::Debug for Duel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Duel")
            .field("cards", &self.cards.len())
            .field("groups", &self.groups.len())
            .field("effects", &self.effects.len())
            .field("flags", &self.options.flags)
            .finish()
    }
}

impl Duel {
    /// Port of `duel::duel(const OCG_DuelOptions&, bool&)` (duel.cpp).
    /// The seed must be non-zero somewhere (C++ checks it in
    /// `OCG_CreateDuel`; kept here as a defensive assert).
    ///
    /// This is the scriptless form: the engine slot holds the
    /// [`ScriptlessEngine`] placeholder. Use [`Duel::new_with_scripts`]
    /// (`scripts` feature) to attach the Lua interpreter exactly like the
    /// C++ constructor does.
    pub fn new(
        options: OcgDuelOptions,
        read_card: CardReaderFn,
        read_script: ScriptReaderFn,
        log_handler: LogHandlerFn,
    ) -> Self {
        Self::build(options, read_card, read_script, log_handler, Box::new(ScriptlessEngine))
    }

    /// Common constructor body — the C++ `duel::duel` creates the
    /// interpreter FIRST (so `game_field->temp_card = new_card(0)` already
    /// registers through it), then the field.
    fn build(
        options: OcgDuelOptions,
        read_card: CardReaderFn,
        read_script: ScriptReaderFn,
        log_handler: LogHandlerFn,
        engine: Box<dyn ScriptEngine>,
    ) -> Self {
        let random = Xoshiro256StarStar::new(options.seed);
        let opts = options.clone();
        let mut duel = Self {
            buff: Vec::new(),
            query_buffer: Vec::new(),
            game_field: Field::new(&opts),
            lua: engine,
            cards: Vec::new(),
            groups: Vec::new(),
            effects: Vec::new(),
            assumes: Vec::new(),
            data_cache: BTreeMap::new(),
            messages: VecDeque::new(),
            random,
            read_card_callback: read_card,
            read_script_callback: read_script,
            handle_message_callback: log_handler,
            options: opts,
            temp_card: CardId::NONE,
        };
        // `game_field->temp_card = pduel->new_card(0)`
        duel.temp_card = duel.new_card(0);
        duel.game_field.temp_card = duel.temp_card;
        duel
    }

    /// The script-enabled constructor — mirrors the C++ `duel::duel`
    /// creating `new interpreter(this, options, valid_lua_lib)`. Returns
    /// `None` when the interpreter cannot be created (the
    /// `OCG_DUEL_CREATION_INCOMPATIBLE_LUA_API` path).
    #[cfg(feature = "scripts")]
    pub fn new_with_scripts(
        options: OcgDuelOptions,
        read_card: CardReaderFn,
        read_script: ScriptReaderFn,
        log_handler: LogHandlerFn,
    ) -> Option<Self> {
        let engine = crate::interpreter::Interpreter::new(&options).ok()?;
        Some(Self::build(
            options,
            read_card,
            read_script,
            log_handler,
            Box::new(engine),
        ))
    }

    // ============================================================
    // OBJECT MANAGEMENT (duel.cpp)
    // ============================================================

    /// Port of `card* duel::new_card(uint32_t)`.
    pub fn new_card(&mut self, code: u32) -> CardId {
        let mut pcard = Card::new();
        if code != 0 {
            pcard.data = self.read_card_data(code);
        }
        pcard.data.code = code;
        let id = CardId(self.cards.len() as u32);
        pcard.cardid = self.game_field.infos.card_id;
        self.game_field.infos.card_id = self.game_field.infos.card_id.wrapping_add(1);
        self.cards.push(pcard);
        self.with_engine(|lua, duel| lua.register_card(duel, id));
        id
    }

    /// Port of `effect* duel::new_effect()`.
    pub fn new_effect(&mut self) -> EffectId {
        let mut peffect = Effect::new();
        peffect.id = self.game_field.infos.card_id;
        peffect.initial_id = peffect.id;
        self.game_field.infos.card_id = self.game_field.infos.card_id.wrapping_add(1);
        let id = EffectId(self.effects.len() as u32);
        self.effects.push(peffect);
        self.with_engine(|lua, duel| lua.register_effect(duel, id));
        id
    }

    /// Port of `group* duel::new_group()` (duel.cpp) + the two overloads
    /// (`new_group(card*)`, `new_group(const card_set&)`).
    pub fn new_group(&mut self) -> GroupId {
        let pgroup = Group::new();
        self.push_group(pgroup)
    }

    pub fn new_group_from_card(&mut self, pcard: CardId) -> GroupId {
        self.push_group(Group::from_card(pcard))
    }

    pub fn new_group_from_cards(&mut self, container: BTreeSet<CardId>) -> GroupId {
        self.push_group(Group::from_cards(container))
    }

    fn push_group(&mut self, pgroup: Group) -> GroupId {
        let id = GroupId(self.groups.len() as u32);
        self.groups.push(pgroup);
        self.with_engine(|lua, duel| lua.register_group(duel, id));
        id
    }

    /// Run an engine call without aliasing the duel: the engine box is
    /// detached for the duration of `f` (the C++ interpreter reaches the
    /// duel through a stored pointer; here the duel is passed explicitly
    /// while the engine sits outside the `Duel` struct). Nested engine
    /// calls made from inside Lua callbacks hit the temporary scriptless
    /// placeholder, which is exactly the registry-neutral behavior the
    /// lazy userdata model needs (see `interpreter.rs`).
    pub fn with_engine<R>(&mut self, f: impl FnOnce(&dyn ScriptEngine, &mut Duel) -> R) -> R {
        let engine = std::mem::replace(&mut self.lua, Box::new(ScriptlessEngine));
        let r = f(&*engine, self);
        self.lua = engine;
        r
    }

    /// Port of `void duel::delete_card(card*)` — cards stay in the arena
    /// (they are unreferenced); kept for API parity.
    pub fn delete_card(&mut self, pcard: CardId) {
        let _ = pcard;
    }

    /// Port of `void duel::delete_group(group*)`.
    pub fn delete_group(&mut self, pgroup: GroupId) {
        let _ = pgroup;
    }

    /// Port of `void duel::delete_effect(effect*)`.
    pub fn delete_effect(&mut self, peffect: EffectId) {
        self.with_engine(|lua, duel| lua.unregister_effect(duel, peffect));
    }

    /// Port of `void duel::restore_assumes()`.
    pub fn restore_assumes(&mut self) {
        for &pcard in &self.assumes {
            self.cards[pcard.0 as usize].assume.clear();
        }
        self.assumes.clear();
    }

    // ============================================================
    // MESSAGE BUFFER (duel.cpp)
    // ============================================================

    /// Port of `void duel::generate_buffer()` — flattens the message
    /// outbox into `buff` (each packet prefixed with its u32 size).
    pub fn generate_buffer(&mut self) {
        while let Some(message) = self.messages.pop_front() {
            let size = message.data.len() as u32;
            if size == 0 {
                continue;
            }
            self.write_buffer(&size.to_le_bytes());
            self.write_buffer(&message.data);
        }
    }

    /// Port of `void duel::write_buffer(const void*, size_t)`.
    pub fn write_buffer(&mut self, data: &[u8]) {
        if data.is_empty() {
            return;
        }
        self.buff.extend_from_slice(data);
    }

    /// Port of `void duel::clear_buffer()`.
    pub fn clear_buffer(&mut self) {
        self.buff.clear();
    }

    /// Port of `void duel::set_response(const void*, size_t)` —
    /// the client answer lands in `game_field->returns`.
    pub fn set_response(&mut self, resp: &[u8]) {
        self.game_field.core.returns.assign(resp);
    }

    /// Port of `duel_message* duel::new_message(uint8_t)`.
    pub fn new_message(&mut self, message: u8) -> &mut DuelMessage {
        self.messages.push_back(DuelMessage::new(message));
        self.messages.back_mut().expect("message just pushed")
    }

    /// Port of `int32_t duel::get_next_integer(int32_t, int32_t)` —
    /// uniform integer distribution over the engine RNG (the exact
    /// rejection loop, cross-verified against the C++ in rng tests).
    pub fn get_next_integer(&mut self, l: i32, h: i32) -> i32 {
        debug_assert!(l <= h);
        let range = (h as i64 - l as i64 + 1) as u64;
        let lim = u64::MAX % range;
        let mut n;
        loop {
            n = self.random.next();
            if n > lim {
                break;
            }
        }
        ((n % range) + l as u64) as i32
    }

    // ============================================================
    // CARD DATA (duel.cpp)
    // ============================================================

    /// Port of `const card_data& duel::read_card(uint32_t)`.
    pub fn read_card_data(&mut self, code: u32) -> CardData {
        if let Some(hit) = self.data_cache.get(&code) {
            return hit.clone();
        }
        let readout = (self.read_card_callback)(code);
        let data = CardData::from_readout(&readout);
        self.data_cache.insert(code, data.clone());
        data
    }

    /// Port of `void duel::handle_message(const char*, OCG_LogTypes)`.
    pub fn log(&mut self, message: &str, ty: OcgLogType) {
        (self.handle_message_callback)(message, ty);
    }

    /// Port of `int duel::read_script(const char*)` — fetches the chunk
    /// through the script reader and hands it to the engine.
    pub fn read_script(&mut self, name: &str) -> i32 {
        match (self.read_script_callback)(name) {
            Some(buffer) => i32::from(self.load_script(name, &buffer)),
            None => 0,
        }
    }

    /// `interpreter::load_script` entry — used by `OCG_LoadScript` and
    /// [`Duel::read_script`].
    pub fn load_script(&mut self, name: &str, buffer: &[u8]) -> bool {
        self.with_engine(|lua, duel| lua.load_script(duel, name, buffer))
    }

    // ============================================================
    // CARD / LOCATION RESOLUTION (card.cpp + field.cpp helpers)
    // ============================================================

    /// `card::get_info_location()` with overlay-host resolution.
    pub fn card_info_location(&self, pcard: CardId) -> crate::card::LocInfo {
        card_info_location(&self.game_field, &self.cards, pcard)
    }

    /// `field::add_card` wrapper: applies the zone outcome onto the card
    /// (`current.*`, `sendto_param.position`, `fieldid`, `turnid`).
    pub fn field_add_card(
        &mut self,
        playerid: u8,
        pcard: CardId,
        location: u8,
        sequence: u8,
        pzone: bool,
    ) -> bool {
        let outcome = self
            .game_field
            .add_card(playerid, pcard, location, sequence, pzone, &self.cards);
        match outcome {
            None => false,
            Some(o) => {
                let field_id = self.game_field.infos.field_id;
                self.game_field.infos.field_id = field_id.wrapping_add(1);
                let turn_id = self.game_field.infos.turn_id;
                let card = &mut self.cards[pcard.0 as usize];
                card.current.controler = o.controler;
                card.current.location = o.location;
                card.current.sequence = o.sequence;
                card.current.pzone = o.pzone;
                card.sendto_param.position = o.sendto_position;
                card.fieldid = field_id;
                card.fieldid_r = field_id;
                card.turnid = turn_id as u16;
                true
            }
        }
    }

    /// `field::remove_card` wrapper: clears the card's location state
    /// (stamps `previous` exactly like the C++).
    pub fn field_remove_card(&mut self, pcard: CardId) {
        if let Some((playerid, location, _sequence, _position)) =
            self.game_field.remove_card(pcard, &self.cards)
        {
            let stamps = self.game_field.reset_sequence(playerid, location);
            let just_sent = !self.game_field.core.current_chain.is_empty();
            if just_sent {
                self.game_field.core.just_sent_cards.insert(pcard);
            }
            let card = &mut self.cards[pcard.0 as usize];
            card.previous.controler = playerid;
            card.previous.location = location;
            card.previous.sequence = card.current.sequence;
            card.previous.position = card.current.position;
            card.previous.pzone = card.current.pzone;
            card.current.controler = PLAYER_NONE as u8;
            card.current.location = 0;
            card.current.sequence = 0;
            // stamp the shifted pile sequences
            let (cards, field) = (&mut self.cards, &mut self.game_field);
                let _ = field;
                for (cid, seq) in stamps {
                    cards[cid.0 as usize].current.sequence = seq;
                }
        }
    }

    // ============================================================
    // QUERY LAYER (ocgapi.cpp bodies)
    // ============================================================

    /// Port of `card::get_infos(uint32_t)` (card.cpp) — APPENDS the
    /// requested query fields into `query_buffer` (the C++ `insert_value`
    /// calls append; the caller clears the buffer once per query).
    pub fn card_get_infos(&mut self, pcard: CardId, query_flag: u32) {
        // local buffer: the card getters below borrow self immutably,
        // so the section bytes are collected here and appended at the end
        let mut qbuf: Vec<u8> = Vec::new();
        let card = &self.cards[pcard.0 as usize];

        let mut insert = |size: u16, flag: u32, write: &dyn Fn(&mut Vec<u8>)| {
            qbuf.extend_from_slice(&size.to_le_bytes());
            qbuf.extend_from_slice(&flag.to_le_bytes());
            write(&mut qbuf);
        };
        let _simple_u32 = |v: u32| -> Vec<u8> { v.to_le_bytes().to_vec() };

        if query_flag & QUERY_CODE != 0 {
            let v = card.data.code;
            insert(4, QUERY_CODE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_POSITION != 0 {
            let v = self.card_info_location(pcard).position;
            insert(4, QUERY_POSITION, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_ALIAS != 0 {
            let v = card.get_code();
            insert(4, QUERY_ALIAS, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_TYPE != 0 {
            let v = card.get_type();
            insert(4, QUERY_TYPE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_LEVEL != 0 {
            let v = card.get_level();
            insert(4, QUERY_LEVEL, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_RANK != 0 {
            let v = card.get_rank();
            insert(4, QUERY_RANK, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_ATTRIBUTE != 0 {
            let v = card.get_attribute();
            insert(4, QUERY_ATTRIBUTE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_RACE != 0 {
            let v = card.get_race();
            insert(12, QUERY_RACE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_ATTACK != 0 {
            let v = card.get_attack();
            insert(4, QUERY_ATTACK, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_DEFENSE != 0 {
            let v = card.get_defense();
            insert(4, QUERY_DEFENSE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_BASE_ATTACK != 0 {
            let v = card.get_base_attack();
            insert(4, QUERY_BASE_ATTACK, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_BASE_DEFENSE != 0 {
            let v = card.get_base_defense();
            insert(4, QUERY_BASE_DEFENSE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_REASON != 0 {
            let v = card.current.reason;
            insert(4, QUERY_REASON, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_COVER != 0 {
            let v = card.cover;
            insert(4, QUERY_COVER, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_REASON_CARD != 0 {
            insert(
                (4 + 2 + 8) as u16,
                QUERY_REASON_CARD,
                &|b| {
                    if card.current.reason_card.is_some() {
                        let info = self.card_info_location(card.current.reason_card);
                        b.extend_from_slice(&[info.controler, info.location]);
                        b.extend_from_slice(&info.sequence.to_le_bytes());
                        b.extend_from_slice(&info.position.to_le_bytes());
                    } else {
                        b.extend_from_slice(&0i16.to_le_bytes());
                        b.extend_from_slice(&0u64.to_le_bytes());
                    }
                },
            );
        }
        if query_flag & QUERY_EQUIP_CARD != 0 {
            insert(
                (4 + 2 + 8) as u16,
                QUERY_EQUIP_CARD,
                &|b| {
                    if card.equiping_target.is_some() {
                        let info = self.card_info_location(card.equiping_target);
                        b.extend_from_slice(&[info.controler, info.location]);
                        b.extend_from_slice(&info.sequence.to_le_bytes());
                        b.extend_from_slice(&info.position.to_le_bytes());
                    } else {
                        b.extend_from_slice(&0i16.to_le_bytes());
                        b.extend_from_slice(&0u64.to_le_bytes());
                    }
                },
            );
        }
        if query_flag & QUERY_TARGET_CARD != 0 {
            let targets: Vec<crate::card::LocInfo> = card
                .effect_target_cards
                .iter()
                .map(|&t| self.card_info_location(t))
                .collect();
            let size = (4 + 4 + targets.len() * (2 + 8)) as u16;
            insert(size, QUERY_TARGET_CARD, &|b| {
                b.extend_from_slice(&(targets.len() as u32).to_le_bytes());
                for info in &targets {
                    b.extend_from_slice(&[info.controler, info.location]);
                    b.extend_from_slice(&info.sequence.to_le_bytes());
                    b.extend_from_slice(&info.position.to_le_bytes());
                }
            });
        }
        if query_flag & QUERY_OVERLAY_CARD != 0 {
            let codes: Vec<u32> = card
                .xyz_materials
                .iter()
                .map(|&x| self.cards[x.0 as usize].data.code)
                .collect();
            let size = (4 + 4 + codes.len() * 4) as u16;
            insert(size, QUERY_OVERLAY_CARD, &|b| {
                b.extend_from_slice(&(codes.len() as u32).to_le_bytes());
                for c in &codes {
                    b.extend_from_slice(&c.to_le_bytes());
                }
            });
        }
        if query_flag & QUERY_COUNTERS != 0 {
            let entries: Vec<(u16, [u16; 2])> = card.counters.iter().map(|(k, v)| (*k, *v)).collect();
            let size = (4 + 4 + entries.len() * 4) as u16;
            insert(size, QUERY_COUNTERS, &|b| {
                b.extend_from_slice(&(entries.len() as u32).to_le_bytes());
                for (ct, counts) in &entries {
                    let packed =
                        (*ct as u32) | (((counts[0] as u32) + (counts[1] as u32)) << 16);
                    b.extend_from_slice(&packed.to_le_bytes());
                }
            });
        }
        if query_flag & QUERY_OWNER != 0 {
            let v = card.owner;
            insert(5, QUERY_OWNER, &|b| {
                b.extend_from_slice(&v.to_le_bytes());
            });
        }
        if query_flag & QUERY_STATUS != 0 {
            let v = card.status;
            insert(4, QUERY_STATUS, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        // HACK: to remove once the servers are updated to send this flag
        // (kept 1:1 with the C++ core)
        {
            let is_public = card.is_position(POS_FACEUP) != 0
                || card.is_related_to_chains()
                || (card.current.is_location((LOCATION_HAND | LOCATION_ONFIELD) as u16)
                    && card.is_affected_by_effect(EFFECT_PUBLIC).is_some());
            insert(5, QUERY_IS_PUBLIC, &|b| {
                b.push(u8::from(is_public));
            });
        }
        if query_flag & QUERY_LSCALE != 0 {
            let v = card.get_lscale();
            insert(4, QUERY_LSCALE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_RSCALE != 0 {
            let v = card.get_rscale();
            insert(4, QUERY_RSCALE, &|b| b.extend_from_slice(&v.to_le_bytes()));
        }
        if query_flag & QUERY_LINK != 0 {
            let link = card.get_link();
            let marker = card.get_link_marker();
            insert(12, QUERY_LINK, &|b| {
                b.extend_from_slice(&link.to_le_bytes());
                b.extend_from_slice(&marker.to_le_bytes());
            });
        }
        if query_flag & QUERY_IS_HIDDEN != 0 {
            insert(5, QUERY_IS_HIDDEN, &|b| {
                b.push(0);
            });
        }
        qbuf.extend_from_slice(&4u16.to_le_bytes());
        qbuf.extend_from_slice(&QUERY_END.to_le_bytes());
        self.query_buffer.extend_from_slice(&qbuf);
    }

    /// Port of `uint32_t OCG_DuelQueryCount(uint8_t, uint32_t)` (ocgapi.cpp).
    pub fn query_count(&self, team: u8, loc: u32) -> u32 {
        if team > 1 {
            return 0;
        }
        if crate::bit::popcnt32(loc) != 1 {
            return 0;
        }
        let player = &self.game_field.player[team as usize];
        match loc {
            LOCATION_HAND => player.list_hand.len() as u32,
            LOCATION_GRAVE => player.list_grave.len() as u32,
            LOCATION_REMOVED => player.list_remove.len() as u32,
            LOCATION_EXTRA => player.list_extra.len() as u32,
            LOCATION_DECK => player.list_main.len() as u32,
            LOCATION_MZONE => player.list_mzone.iter().filter(|c| c.is_some()).count() as u32,
            LOCATION_SZONE => player.list_szone.iter().filter(|c| c.is_some()).count() as u32,
            _ => 0,
        }
    }

    /// Port of `void* OCG_DuelQuery(uint32_t*, const OCG_QueryInfo*)`
    /// (ocgapi.cpp) — single card query.
    pub fn query_card(&mut self, flags: u32, con: u8, loc: u32, seq: u32, overlay_seq: u32) -> Option<Vec<u8>> {
        if crate::bit::popcnt32(loc & !LOCATION_OVERLAY) != 1 {
            return None;
        }
        self.query_buffer.clear();
        let pcard = if loc & LOCATION_OVERLAY != 0 {
            let host = self
                .game_field
                .get_field_card(con, loc & !LOCATION_OVERLAY, seq)?;
            let host_card = &self.cards[host.0 as usize];
            if host_card.xyz_materials.len() > overlay_seq as usize {
                Some(host_card.xyz_materials[overlay_seq as usize])
            } else {
                None
            }
        } else {
            self.game_field.get_field_card(con, loc, seq)
        };
        let pcard = pcard?;
        self.card_get_infos(pcard, flags);
        Some(self.query_buffer.clone())
    }

    /// Port of `void* OCG_DuelQueryLocation(uint32_t*, const OCG_QueryInfo*)`
    /// (ocgapi.cpp) — whole pile query, prefixed with the buffer size.
    /// Null slots of the fixed zones serialize as `int16 0`.
    pub fn query_location(&mut self, flags: u32, con: u8, loc: u32) -> Option<Vec<u8>> {
        self.query_buffer.clear();
        if con <= 1 && crate::bit::popcnt32(loc & !LOCATION_OVERLAY) == 1 {
            if loc & LOCATION_OVERLAY != 0 {
                self.query_buffer.extend_from_slice(&0i16.to_le_bytes());
            } else {
                match loc {
                    // fixed zones: Option<CardId> slots, None -> int16 0
                    LOCATION_MZONE | LOCATION_SZONE => {
                        let slots: Vec<Option<CardId>> = if loc == LOCATION_MZONE {
                            self.game_field.player[con as usize].list_mzone.clone()
                        } else {
                            self.game_field.player[con as usize].list_szone.clone()
                        };
                        for slot in slots {
                            match slot {
                                Some(cid) => {
                                    self.card_get_infos(cid, flags);
                                }
                                None => self.query_buffer.extend_from_slice(&0i16.to_le_bytes()),
                            }
                        }
                    }
                    // plain piles: every element is a card
                    LOCATION_HAND | LOCATION_GRAVE | LOCATION_REMOVED | LOCATION_EXTRA
                    | LOCATION_DECK => {
                        let ids: Vec<CardId> = match loc {
                            LOCATION_HAND => self.game_field.player[con as usize].list_hand.clone(),
                            LOCATION_GRAVE => self.game_field.player[con as usize].list_grave.clone(),
                            LOCATION_REMOVED => self.game_field.player[con as usize].list_remove.clone(),
                            LOCATION_EXTRA => self.game_field.player[con as usize].list_extra.clone(),
                            _ => self.game_field.player[con as usize].list_main.clone(),
                        };
                        for cid in ids {
                            self.card_get_infos(cid, flags);
                        }
                    }
                    _ => return None,
                }
            }
        }
        Some(self.finish_location_buffer())
    }

    /// `buffer.insert(begin, uint32 size)` of OCG_DuelQueryLocation.
    fn finish_location_buffer(&mut self) -> Vec<u8> {
        let size = self.query_buffer.len() as u32;
        let mut out = Vec::with_capacity(4 + self.query_buffer.len());
        out.extend_from_slice(&size.to_le_bytes());
        out.extend_from_slice(&self.query_buffer);
        out
    }

    /// Port of `void* OCG_DuelQueryField(uint32_t*)` (ocgapi.cpp) —
    /// the whole-field snapshot.
    pub fn query_field(&mut self) -> Vec<u8> {
        let mut q: Vec<u8> = Vec::new();
        let duel_options = self.game_field.core.duel_options;
        q.extend_from_slice(&duel_options.to_le_bytes());
        for playerid in 0..2u8 {
            let player = &self.game_field.player[playerid as usize];
            q.extend_from_slice(&player.lp.to_le_bytes());
            for slot in &player.list_mzone {
                match slot {
                    Some(c) => {
                        q.push(1);
                        let pos = self.cards[c.0 as usize].current.position as u8;
                        q.push(pos);
                        let xyz = self.cards[c.0 as usize].xyz_materials.len() as u32;
                        q.extend_from_slice(&xyz.to_le_bytes());
                    }
                    None => q.push(0),
                }
            }
            for slot in &player.list_szone {
                match slot {
                    Some(c) => {
                        q.push(1);
                        let pos = self.cards[c.0 as usize].current.position as u8;
                        q.push(pos);
                        let xyz = self.cards[c.0 as usize].xyz_materials.len() as u32;
                        q.extend_from_slice(&xyz.to_le_bytes());
                    }
                    None => q.push(0),
                }
            }
            let lens = [
                player.list_main.len(),
                player.list_hand.len(),
                player.list_grave.len(),
                player.list_remove.len(),
                player.list_extra.len(),
            ];
            for l in lens {
                q.extend_from_slice(&(l as u32).to_le_bytes());
            }
            q.extend_from_slice(&player.extra_p_count.to_le_bytes());
        }
        let chain_len = self.game_field.core.current_chain.len();
        q.extend_from_slice(&(chain_len as u32).to_le_bytes());
        let chains = self.game_field.core.current_chain.clone();
        for ch in &chains {
            let eff = &self.effects[ch.triggering_effect.0 as usize];
            let handler = eff.get_handler();
            let code = self.cards[handler.0 as usize].data.code;
            q.extend_from_slice(&code.to_le_bytes());
            let info = self.card_info_location(handler);
            q.push(info.controler);
            q.push(info.location);
            q.extend_from_slice(&info.sequence.to_le_bytes());
            q.extend_from_slice(&info.position.to_le_bytes());
            q.push(ch.triggering_controler);
            q.push(ch.triggering_location as u8);
            q.extend_from_slice(&ch.triggering_sequence.to_le_bytes());
            q.extend_from_slice(&eff.description.to_le_bytes());
        }
        self.query_buffer = q;
        self.query_buffer.clone()
    }

    /// Port of `int OCG_DuelProcess(OCG_Duel)` (ocgapi.cpp) — drain the
    /// buffer, run the engine until a message batch is ready.
    pub fn process(&mut self) -> OcgDuelStatus {
        self.buff.clear();
        let mut flag;
        loop {
            flag = crate::processor::process(self);
            self.generate_buffer();
            if !(self.buff.is_empty() && flag == OcgDuelStatus::Continue) {
                break;
            }
        }
        flag
    }
}
