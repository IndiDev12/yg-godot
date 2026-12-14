//! Port of `interpreter.h` + `interpreter.cpp` + `lua_obj.h` — the Lua 5.4
//! binding of the C++ core, on top of `mlua` (vendored Lua 5.4, the same
//! interpreter the C++ core embeds).
//!
//! ## Memory-model translation
//!
//! | C++                                    | Rust                                   |
//! |----------------------------------------|-----------------------------------------|
//! | `lua_State* lua_state/current_state`   | [`mlua::Lua`] (+ [`mlua::Thread`] coroutines) |
//! | `duel* pduel` (extraspace pointer)     | [`EngineCtx::duel`] raw pointer, set per engine frame |
//! | `lua_obj**` userdata (object pointer)  | `LuaCard/LuaGroup/LuaEffect` userdata carrying the arena id |
//! | `ref_handle` on the object             | registry keys in [`ObjectRefs`] (lazy, one userdata per object) |
//! | `luaL_ref` function handles (`int32_t`)| [`ObjectRefs::functions`] map handle -> registry key |
//! | `interpreter::params` (`std::list`)    | [`Interpreter::params`] (`VecDeque`, interior-mutable) |
//!
//! ## Re-entrancy model (the `duel*` back-pointer)
//!
//! The C++ interpreter reaches the duel through `lua_get<duel*>(L)` (a
//! pointer parked in the Lua extraspace) and script callbacks re-enter
//! `duel` methods while the interpreter is mid-call. The Rust port passes
//! `&mut Duel` explicitly through [`crate::duel::ScriptEngine`] and parks
//! the pointer in [`EngineCtx`] for the duration of each engine frame
//! ([`Interpreter::with_duel`]); script callbacks re-derive `&mut Duel`
//! from that pointer in short, non-overlapping scopes (the same discipline
//! the C++ exercises with its raw pointer, made explicit).
//!
//! ## Deviations (documented)
//!
//! * `interpreter::register_card` stamps `pcard->cardid` in the C++;
//!   here the stamping stays in [`crate::duel::Duel::new_card`] (the
//!   scriptless port already owned it), so `register_card` does not
//!   re-stamp.
//! * Object userdata is created lazily on first push (one userdata per
//!   arena object, keyed in [`ObjectRefs`]) instead of eagerly in
//!   `register_*`: the C++ eagerly takes a registry reference, which is
//!   observable only through `get_lua_ref`/`from_lua_ref` (not ported).
//! * Groups are referenced strongly (the C++ weak-`__mode` table lets Lua
//!   collect unreferenced groups); the arena keeps them alive regardless.
//! * `print_stacktrace` cannot use `luaL_traceback` (mlua does not expose
//!   it); error messages are logged without the traceback body.
//! * `unregister_effect` drops the registry key instead of swapping the
//!   userdata payload to the `deleted` sentinel: later pushes yield nil
//!   (C++: an "access deleted object" error on stale userdata).

use std::cell::{Cell, RefCell};
use std::collections::{btree_map, BTreeMap, HashMap, VecDeque};
use std::rc::Rc;

use mlua::{
    Function, Lua, LuaOptions, MetaMethod, MultiValue, RegistryKey, StdLib, Table, Thread,
    ThreadStatus, UserData, UserDataMethods, Value, Variadic,
};

use crate::card::CardId;
use crate::duel::{Duel, ScriptEngine};
use crate::effect::EffectId;
use crate::group::GroupId;
use crate::ocgapi_constants::{STATUS_INITIALIZING, TYPE_NORMAL, TYPE_PENDULUM};
use crate::types::{OcgDuelOptions, OcgLogType};

// ============================================================
// lua_obj.h
// ============================================================

/// Port of `enum class LuaParam : uint8_t` (lua_obj.h).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LuaParam {
    Int = 1,
    Str,
    Card,
    Group,
    Effect,
    Function,
    Boolean,
    Index,
    Deleted,
}

/// Port of `union interpreter::lua_param` — one pushed parameter. The C++
/// union `{void* ptr; lua_Integer integer}` becomes a small tagged struct
/// (object params carry the arena id).
#[derive(Debug, Clone)]
pub struct LuaParamEntry {
    pub ty: LuaParam,
    pub integer: i64,
    pub text: Option<Rc<str>>,
    pub card: CardId,
    pub group: GroupId,
    pub effect: EffectId,
}

impl LuaParamEntry {
    pub fn int(v: i64) -> Self {
        Self::base(LuaParam::Int).integer(v)
    }
    pub fn boolean(v: bool) -> Self {
        Self::base(LuaParam::Boolean).integer(i64::from(v))
    }
    pub fn string(v: &str) -> Self {
        Self {
            text: Some(Rc::from(v)),
            ..Self::base(LuaParam::Str)
        }
    }
    pub fn card(v: CardId) -> Self {
        Self {
            card: v,
            ..Self::base(LuaParam::Card)
        }
    }
    pub fn group(v: GroupId) -> Self {
        Self {
            group: v,
            ..Self::base(LuaParam::Group)
        }
    }
    pub fn effect(v: EffectId) -> Self {
        Self {
            effect: v,
            ..Self::base(LuaParam::Effect)
        }
    }
    pub fn function(handle: i32) -> Self {
        Self::base(LuaParam::Function).integer(handle as i64)
    }
    fn base(ty: LuaParam) -> Self {
        Self {
            ty,
            integer: 0,
            text: None,
            card: CardId::NONE,
            group: GroupId::NONE,
            effect: EffectId::NONE,
        }
    }
    fn integer(mut self, v: i64) -> Self {
        self.integer = v;
        self
    }
}

// ============================================================
// Engine context — the interpreter state script callbacks can reach
// ============================================================

/// Registry of Lua objects and function handles (the `ref_handle` /
/// `luaL_ref` bookkeeping of the C++, keyed by arena ids / handle ints).
#[derive(Default)]
pub struct ObjectRefs {
    pub cards: HashMap<CardId, RegistryKey>,
    pub effects: HashMap<EffectId, RegistryKey>,
    pub groups: HashMap<GroupId, RegistryKey>,
    /// `int32_t` function handles -> registry keys (the `effect::condition`
    /// and friends storage of the C++). `0` == null.
    pub functions: HashMap<i32, RegistryKey>,
    pub next_handle: i32,
    /// The `c<code>` class table each card's userdata metatable points at
    /// (the alias script when the alias is within the shared-art window —
    /// `interpreter::register_card`).
    pub card_class: HashMap<CardId, u32>,
}

impl ObjectRefs {
    /// Port of `interpreter::get_function_handle(lua_State*, int32_t)`.
    pub fn get_function_handle(&mut self, lua: &Lua, f: &Function) -> i32 {
        let Ok(key) = lua.create_registry_value(f.clone()) else {
            return 0;
        };
        if self.next_handle == 0 {
            self.next_handle = 1;
        }
        let h = self.next_handle;
        self.next_handle += 1;
        self.functions.insert(h, key);
        h
    }

    /// Port of `interpreter::release_function_handle`.
    pub fn release_function_handle(&mut self, handle: i32) {
        self.functions.remove(&handle);
    }

    /// Port of `interpreter::pushobject(lua_State*, int32_t lua_ptr)`.
    pub fn function_of(&self, lua: &Lua, handle: i32) -> Option<Function> {
        let key = self.functions.get(&handle)?;
        lua.registry_value(key).ok()
    }
}

/// The shared interpreter context handed to every scriptlib callback (the
/// `lua_get<duel*>(L)` + `pduel->lua->no_action` reachable state).
pub struct EngineCtx {
    /// The `duel*` back-pointer, valid only inside an engine frame
    /// (set by [`Interpreter::with_duel`]).
    pub(crate) duel: Cell<*mut Duel>,
    /// `interpreter::no_action`.
    pub no_action: Cell<i32>,
    /// `interpreter::call_depth`.
    pub call_depth: Cell<i32>,
    /// Object + function-handle registries.
    pub refs: RefCell<ObjectRefs>,
}

impl Default for EngineCtx {
    fn default() -> Self {
        Self {
            duel: Cell::new(std::ptr::null_mut()),
            no_action: Cell::new(0),
            call_depth: Cell::new(0),
            refs: RefCell::new(ObjectRefs::default()),
        }
    }
}

// The ctx is only ever used from the single thread that owns the duel;
// the pointer is dereferenced inside engine frames only (see with_duel).
unsafe impl Send for EngineCtx {}

/// Fetch the engine context parked in the Lua state (the extraspace
/// `duel*` + interpreter state of the C++).
pub fn engine_ctx(lua: &Lua) -> mlua::Result<Rc<EngineCtx>> {
    match lua.app_data_ref::<Rc<EngineCtx>>() {
        Some(g) => Ok(Rc::clone(&*g)),
        None => Err(mlua::Error::RuntimeError(
            "script engine context missing".into(),
        )),
    }
}

/// Re-derive the `&mut Duel` for a callback body. Only sound inside an
/// engine frame; every caller keeps the borrow short and never holds it
/// across a nested Lua call (see the module docs).
#[inline]
pub fn duel_of(ctx: &EngineCtx) -> &'static mut Duel {
    let p = ctx.duel.get();
    debug_assert!(!p.is_null(), "script engine used outside an engine frame");
    unsafe { &mut *p }
}

// ============================================================
// lua_obj userdata (lua_obj.h + the metatable chain of interpreter.cpp)
// ============================================================

/// `class card : lua_obj_helper<LuaParam::CARD>` — the userdata payload is
/// the arena id; the metatable chain (`c<code>` table -> `Card` lib) is
/// resolved by the `__index` meta method exactly like the C++.
#[derive(Debug, Clone, Copy)]
pub struct LuaCard(pub CardId);

impl UserData for LuaCard {
    fn add_methods<M: UserDataMethods<Self>>(methods: &mut M) {
        methods.add_meta_method(MetaMethod::Index, |lua, this, key: String| {
            crate::scriptlib::card_index(lua, this, key)
        });
        methods.add_meta_method(MetaMethod::ToString, |lua, this, ()| {
            crate::scriptlib::card_tostring(lua, this)
        });
    }
}

/// `class group : lua_obj_helper<LuaParam::GROUP>`.
#[derive(Debug, Clone, Copy)]
pub struct LuaGroup(pub GroupId);

impl UserData for LuaGroup {
    fn add_methods<M: UserDataMethods<Self>>(methods: &mut M) {
        methods.add_meta_method(MetaMethod::Index, |lua, _this, key: String| {
            crate::scriptlib::lib_index(lua, "Group", key)
        });
    }
}

/// `class effect : lua_obj_helper<LuaParam::EFFECT>`.
#[derive(Debug, Clone, Copy)]
pub struct LuaEffect(pub EffectId);

impl UserData for LuaEffect {
    fn add_methods<M: UserDataMethods<Self>>(methods: &mut M) {
        methods.add_meta_method(MetaMethod::Index, |lua, _this, key: String| {
            crate::scriptlib::lib_index(lua, "Effect", key)
        });
    }
}

// ============================================================
// pushobject (interpreter.cpp) — the ctx-level object pushers shared by
// the interpreter and the scriptlib callbacks
// ============================================================

/// Port of `interpreter::pushobject(lua_State*, lua_obj*)` for cards:
/// lazily creates the (single) userdata and returns it as a `Value`.
pub fn push_card_value(lua: &Lua, ctx: &EngineCtx, pcard: CardId) -> mlua::Result<Value> {
    let existing = ctx.refs.borrow().cards.get(&pcard).map(|k| lua.registry_value::<Value>(k));
    if let Some(v) = existing {
        return v;
    }
    let ud = lua.create_userdata(LuaCard(pcard))?;
    let key = lua.create_registry_value(ud)?;
    let mut refs = ctx.refs.borrow_mut();
    refs.cards.insert(pcard, key);
    lua.registry_value(refs.cards.get(&pcard).unwrap())
}

/// `pushobject` for effects.
pub fn push_effect_value(lua: &Lua, ctx: &EngineCtx, peffect: EffectId) -> mlua::Result<Value> {
    let existing = ctx
        .refs
        .borrow()
        .effects
        .get(&peffect)
        .map(|k| lua.registry_value::<Value>(k));
    if let Some(v) = existing {
        return v;
    }
    let ud = lua.create_userdata(LuaEffect(peffect))?;
    let key = lua.create_registry_value(ud)?;
    let mut refs = ctx.refs.borrow_mut();
    refs.effects.insert(peffect, key);
    lua.registry_value(refs.effects.get(&peffect).unwrap())
}

/// `pushobject` for groups.
pub fn push_group_value(lua: &Lua, ctx: &EngineCtx, pgroup: GroupId) -> mlua::Result<Value> {
    let existing = ctx
        .refs
        .borrow()
        .groups
        .get(&pgroup)
        .map(|k| lua.registry_value::<Value>(k));
    if let Some(v) = existing {
        return v;
    }
    let ud = lua.create_userdata(LuaGroup(pgroup))?;
    let key = lua.create_registry_value(ud)?;
    let mut refs = ctx.refs.borrow_mut();
    refs.groups.insert(pgroup, key);
    lua.registry_value(refs.groups.get(&pgroup).unwrap())
}

/// `pushobject` for a function handle (`pushobject(lua_State*, int32_t)`).
pub fn push_function_value(lua: &Lua, ctx: &EngineCtx, handle: i32) -> Value {
    if handle == 0 {
        return Value::Nil;
    }
    match ctx.refs.borrow().function_of(lua, handle) {
        Some(f) => Value::Function(f),
        None => Value::Nil,
    }
}

// ============================================================
// interpreter
// ============================================================

pub const COROUTINE_FINISH: i32 = 1;
pub const COROUTINE_YIELD: i32 = 2;
pub const COROUTINE_ERROR: i32 = 3;

/// Port of `class interpreter` (interpreter.h).
pub struct Interpreter {
    /// `lua_State* lua_state`.
    pub lua: Lua,
    /// The context shared with every scriptlib callback.
    pub ctx: Rc<EngineCtx>,
    /// `param_list params` — the pushed-parameter queue.
    params: RefCell<VecDeque<LuaParamEntry>>,
    /// `coroutine_map coroutines` — function handle -> (thread, registry ref).
    coroutines: RefCell<BTreeMap<i32, (Thread, RegistryKey)>>,
    /// `int weak_lua_references` — the weak-value table registry key
    /// (kept for parity; groups use strong references in this port).
    pub weak_lua_references: RegistryKey,
    /// `int loaded_scripts_table` — registry key (kept for parity; scripts
    /// are tracked through the `c<code>` globals themselves).
    pub loaded_scripts_table: RegistryKey,
}

impl Interpreter {
    /// Port of `interpreter::interpreter(duel*, const OCG_DuelOptions&,
    /// bool&)` — creates the state, opens the base/string/table/math libs
    /// (+io when unsafe libraries are enabled), nils the dangerous
    /// functions, creates the weak-reference and loaded-scripts tables and
    /// registers all card scripting libs.
    ///
    /// The C++ `check_lua_stack_unwinding` guard is a Lua-built-as-C++
    /// check; mlua always builds Lua with C++-compatible error handling, so
    /// the `valid_lua_lib` flag maps to `Ok`/`Err` here.
    pub fn new(options: &OcgDuelOptions) -> mlua::Result<Self> {
        let mut libs = StdLib::TABLE | StdLib::STRING | StdLib::MATH;
        if options.enable_unsafe_libraries {
            libs |= StdLib::IO;
        }
        let lua = Lua::new_with(libs, LuaOptions::default())?;
        let ctx = Rc::new(EngineCtx::default());
        lua.set_app_data(Rc::clone(&ctx));

        // Remove "dangerous" functions
        let globals = lua.globals();
        globals.raw_set("collectgarbage", Value::Nil)?;
        if !options.enable_unsafe_libraries {
            globals.raw_set("dofile", Value::Nil)?;
            globals.raw_set("loadfile", Value::Nil)?;
        }

        // weak-value table used in place of the registry for
        // non-core-owned groups
        let weak = lua.create_table()?;
        let weak_meta = lua.create_table()?;
        weak_meta.raw_set("__mode", "v")?;
        weak.set_metatable(Some(weak_meta));
        let weak_lua_references = lua.create_registry_value(weak)?;

        let loaded_scripts_table = lua.create_registry_value(lua.create_table()?)?;

        // Open all card scripting libs
        crate::scriptlib::push_card_lib(&lua, &ctx)?;
        crate::scriptlib::push_effect_lib(&lua, &ctx)?;
        crate::scriptlib::push_group_lib(&lua, &ctx)?;
        crate::scriptlib::push_duel_lib(&lua, &ctx)?;
        crate::scriptlib::push_debug_lib(&lua, &ctx)?;

        Ok(Self {
            lua,
            ctx,
            params: RefCell::new(VecDeque::new()),
            coroutines: RefCell::new(BTreeMap::new()),
            weak_lua_references,
            loaded_scripts_table,
        })
    }

    /// Park the `duel*` for the duration of `f` and hand `f` a fresh
    /// `&mut Duel` derived from the raw pointer (the borrowed `duel` param
    /// of the public entry points is only used to seed the pointer).
    fn with_duel<R>(&self, duel: *mut Duel, f: impl FnOnce(&Self) -> R) -> R {
        let prev = self.ctx.duel.replace(duel);
        let r = f(self);
        self.ctx.duel.set(prev);
        r
    }

    /// Fresh short-lived `&mut Duel` for internal use inside a frame.
    #[inline]
    fn d(&self) -> &mut Duel {
        duel_of(&self.ctx)
    }

    // ============================================================
    // OBJECT REGISTRATION (interpreter.cpp)
    // ============================================================

    /// Port of `void interpreter::register_card(card*)` — loads the card
    /// script (`c<code>.lua`, or the alias script when the alias is within
    /// the shared-art window), makes the userdata and runs
    /// `initial_effect` when the card has a code.
    fn register_card_impl(&self, pcard: CardId) {
        let (code, alias, ty) = {
            let c = &self.d().cards[pcard.0 as usize];
            (c.data.code, c.data.alias, c.data.r#type)
        };
        // the metatable class: the alias script when the alias is within
        // the shared-art window, else the card's own script
        let class_code = if alias != 0 && alias < code + 10 && code < alias + 10 {
            alias
        } else {
            code
        };
        self.load_card_script(class_code);
        self.ctx
            .refs
            .borrow_mut()
            .card_class
            .insert(pcard, class_code);
        // ensure the userdata exists and stays a single instance
        let _ = push_card_value(&self.lua, &self.ctx, pcard);
        if code != 0 {
            let forced = (ty & TYPE_NORMAL) == 0 || (ty & TYPE_PENDULUM) != 0;
            self.d().cards[pcard.0 as usize].set_status(STATUS_INITIALIZING, true);
            self.add_param(LuaParamEntry::card(pcard), false);
            self.call_card_function(pcard, "initial_effect", 1, 0, forced);
            self.d().cards[pcard.0 as usize].set_status(STATUS_INITIALIZING, false);
        }
    }

    /// Port of `bool interpreter::load_card_script(uint32_t)` — create the
    /// `c<code>` class table with the `Card` metatable chain and run
    /// `c<code>.lua` through the script reader.
    pub fn load_card_script(&self, code: u32) -> bool {
        let class_name = format!("c{code}");
        let globals = self.lua.globals();
        // cXXXXX already loaded?
        if !globals
            .get::<Value>(class_name.as_str())
            .map(|v| v.is_nil())
            .unwrap_or(true)
        {
            return true;
        }
        // self_code=code
        let _ = globals.raw_set("self_code", code);
        // create the c<code> table with __tostring = Debug.CardToStringWrapper
        let Ok(table) = self.lua.create_table() else {
            return false;
        };
        if let Ok(Value::Table(debug)) = globals.get::<Value>("Debug") {
            if let Ok(f) = debug.raw_get::<Value>("CardToStringWrapper") {
                let _ = table.raw_set("__tostring", f);
            }
        }
        let _ = globals.raw_set(class_name.as_str(), table.clone());
        // setmetatable(cXXXXX, Card) + rawset(cXXXXX, "__index", cXXXXX)
        if let Ok(Value::Table(card_lib)) = globals.get::<Value>("Card") {
            let _ = table.set_metatable(Some(card_lib));
        }
        let _ = table.raw_set("__index", table.clone());
        // self_table=cXXXX
        let _ = globals.raw_set("self_table", table);
        // run the script through the reader
        let script_name = format!("c{code}.lua");
        let buffer = (self.d().read_script_callback)(&script_name);
        let res = match buffer {
            Some(buf) => self.load_script_impl(&script_name, &buf),
            None => false,
        };
        let globals = self.lua.globals();
        let _ = globals.raw_set("self_table", Value::Nil);
        let _ = globals.raw_set("self_code", Value::Nil);
        res
    }

    /// Port of `bool interpreter::load_script(const char*, int, const
    /// char*)` — compile + run the chunk, reporting errors through the
    /// log handler.
    fn load_script_impl(&self, script_name: &str, buffer: &[u8]) -> bool {
        self.ctx.no_action.set(self.ctx.no_action.get() + 1);
        let ok = (|| -> mlua::Result<()> {
            self.lua.load(buffer).set_name(script_name).exec()?;
            Ok(())
        })();
        let ok = match ok {
            Ok(()) => true,
            Err(e) => {
                self.d().log(&e.to_string(), OcgLogType::Error);
                false
            }
        };
        self.ctx.no_action.set(self.ctx.no_action.get() - 1);
        ok
    }

    // ============================================================
    // PARAMETER QUEUE + CALLS (interpreter.cpp)
    // ============================================================

    /// Port of `add_param<...>(param, front)`.
    pub fn add_param(&self, entry: LuaParamEntry, front: bool) {
        let mut params = self.params.borrow_mut();
        if front {
            params.push_front(entry);
        } else {
            params.push_back(entry);
        }
    }

    /// Port of `void interpreter::push_param(lua_State*, bool)` — turns the
    /// queued params into argument values (the `INDEX` form is
    /// TODO(ops): it is only used by the operation units, which pass
    /// current-stack indices; it resolves to nil here).
    fn params_to_values(&self, lua: &Lua, _is_coroutine: bool) -> mlua::Result<Vec<Value>> {
        let params: Vec<LuaParamEntry> = self.params.borrow().iter().cloned().collect();
        self.params.borrow_mut().clear();
        let mut out = Vec::with_capacity(params.len());
        for p in params {
            out.push(match p.ty {
                LuaParam::Int => Value::Integer(p.integer),
                LuaParam::Str => Value::String(lua.create_string(p.text.as_deref().unwrap_or(""))?),
                LuaParam::Boolean => Value::Boolean(p.integer != 0),
                LuaParam::Card => push_card_value(lua, &self.ctx, p.card)?,
                LuaParam::Group => push_group_value(lua, &self.ctx, p.group)?,
                LuaParam::Effect => push_effect_value(lua, &self.ctx, p.effect)?,
                LuaParam::Function => push_function_value(lua, &self.ctx, p.integer as i32),
                LuaParam::Index | LuaParam::Deleted => Value::Nil, // TODO(ops)
            });
        }
        Ok(out)
    }

    /// The `call_lua` wrapper: counters + the `call_depth == 0 ->
    /// restore_assumes()` hook. Errors are reported by the callers.
    fn call_lua_values(&self, f: &Function, args: Vec<Value>) -> mlua::Result<Variadic<Value>> {
        self.ctx.no_action.set(self.ctx.no_action.get() + 1);
        self.ctx.call_depth.set(self.ctx.call_depth.get() + 1);
        let res = f.call::<Variadic<Value>>(MultiValue::from_vec(args));
        self.ctx.no_action.set(self.ctx.no_action.get() - 1);
        self.ctx.call_depth.set(self.ctx.call_depth.get() - 1);
        if self.ctx.call_depth.get() == 0 {
            self.d().restore_assumes();
        }
        res
    }

    /// Port of `bool interpreter::call_function(int32_t f, uint32_t
    /// param_count, int32_t ret_count)` — returns the ret values
    /// (adjusted to `ret_count`, `-1` == MULTRET) or `None` on error.
    pub fn call_function(&self, function: i32, param_count: u32, ret_count: i32) -> Option<Vec<Value>> {
        if function == 0 {
            self.ret_fail("\"CallFunction\": attempt to call a null function.");
            return None;
        }
        let pushed = self.params.borrow().len() as u32;
        if param_count != pushed {
            self.ret_fail(&format!(
                "\"CallFunction\": incorrect parameter count ({param_count} expected, {pushed} pushed)"
            ));
            return None;
        }
        let Some(f) = self.ctx.refs.borrow().function_of(&self.lua, function) else {
            self.ret_fail("\"CallFunction\": attempt to call an error function");
            return None;
        };
        let args = match self.params_to_values(&self.lua, false) {
            Ok(a) => a,
            Err(e) => {
                self.ret_fail(&e.to_string());
                return None;
            }
        };
        match self.call_lua_values(&f, args) {
            Ok(values) => Some(adjust_results(values, ret_count)),
            Err(e) => {
                self.d().log(&e.to_string(), OcgLogType::Error);
                self.params.borrow_mut().clear();
                None
            }
        }
    }

    /// Port of `bool interpreter::call_card_function(card*, const char*,
    /// uint32_t, int32_t, bool forced)`.
    pub fn call_card_function(
        &self,
        pcard: CardId,
        function_name: &str,
        param_count: u32,
        ret_count: i32,
        forced: bool,
    ) -> bool {
        let pushed = self.params.borrow().len() as u32;
        let code = self.d().cards[pcard.0 as usize].data.code;
        if param_count != pushed {
            return self.ret_fail(&format!(
                "\"CallCardFunction\"(c{code}.{function_name}): incorrect parameter count"
            ));
        }
        let field = crate::scriptlib::card_index(&self.lua, &LuaCard(pcard), function_name.to_string());
        let Ok(Value::Function(f)) = field else {
            return self.ret_fail_opt(
                &format!(
                    "\"CallCardFunction\"(c{code}.{function_name}): attempt to call an error function"
                ),
                forced,
            );
        };
        let args = match self.params_to_values(&self.lua, false) {
            Ok(a) => a,
            Err(e) => return self.ret_fail(&e.to_string()),
        };
        match self.call_lua_values(&f, args) {
            Ok(values) => {
                let _ = adjust_results(values, ret_count);
                true
            }
            Err(e) => {
                self.d().log(&e.to_string(), OcgLogType::Error);
                self.params.borrow_mut().clear();
                false
            }
        }
    }

    /// Port of `bool interpreter::call_code_function(uint32_t, const
    /// char*, uint32_t, int32_t)`.
    pub fn call_code_function(
        &self,
        code: u32,
        function_name: &str,
        param_count: u32,
        ret_count: i32,
    ) -> bool {
        let pushed = self.params.borrow().len() as u32;
        if param_count != pushed {
            return self.ret_fail("\"CallCodeFunction\": incorrect parameter count");
        }
        self.load_card_script(code);
        let class = format!("c{code}");
        let field = match self.lua.globals().get::<Table>(class.as_str()) {
            Ok(t) => t.raw_get::<Value>(function_name),
            Err(e) => Err(e),
        };
        let Ok(Value::Function(f)) = field else {
            return self.ret_fail("\"CallCodeFunction\": attempt to call an error function");
        };
        let args = match self.params_to_values(&self.lua, false) {
            Ok(a) => a,
            Err(e) => return self.ret_fail(&e.to_string()),
        };
        match self.call_lua_values(&f, args) {
            Ok(values) => {
                let _ = adjust_results(values, ret_count);
                true
            }
            Err(e) => {
                self.d().log(&e.to_string(), OcgLogType::Error);
                self.params.borrow_mut().clear();
                false
            }
        }
    }

    /// Port of `bool interpreter::check_condition(int32_t, uint32_t)`.
    pub fn check_condition(&self, function: i32, param_count: u32) -> bool {
        if function == 0 {
            self.params.borrow_mut().clear();
            return true;
        }
        match self.call_function(function, param_count, 1) {
            None => false,
            Some(values) => values.last().map(truthy).unwrap_or(false),
        }
    }

    /// Port of `lua_Integer interpreter::get_function_value(int32_t,
    /// uint32_t)`.
    pub fn get_function_value(&self, function: i32, param_count: u32) -> i64 {
        if function == 0 {
            self.params.borrow_mut().clear();
            return 0;
        }
        match self.call_function(function, param_count, 1) {
            None => 0,
            Some(values) => values.last().map(value_to_integer).unwrap_or(0),
        }
    }

    /// Port of `int32_t interpreter::call_coroutine(int32_t, uint32_t,
    /// lua_Integer*, uint16_t)`.
    pub fn call_coroutine(
        &self,
        function: i32,
        param_count: u32,
        yield_value: Option<&mut i64>,
        step: u16,
    ) -> i32 {
        let mut yield_out = 0i64;
        let yv: &mut i64 = yield_value.unwrap_or(&mut yield_out);
        *yv = 0;
        if function == 0 {
            return self.ret_fail_co("\"CallCoroutine\": attempt to call a null function");
        }
        let pushed = self.params.borrow().len() as u32;
        if param_count != pushed {
            return self.ret_fail_co("\"CallCoroutine\": incorrect parameter count");
        }
        // find or create the thread (an existing thread + step 0 is the
        // recursive-trigger error of the C++)
        let existing = self.coroutines.borrow().get(&function).map(|(t, _)| t.clone());
        let thread = match existing {
            Some(t) => {
                if step == 0 {
                    if let Some((_, key)) = self.coroutines.borrow_mut().remove(&function) {
                        let _ = self.lua.remove_registry_value(key);
                    }
                    return self.ret_fail_co("recursive event trigger detected.");
                }
                t
            }
            None => {
                let Some(f) = self.ctx.refs.borrow().function_of(&self.lua, function) else {
                    return self.ret_fail_co("\"CallCoroutine\": attempt to call an error function");
                };
                let Ok(thread) = self.lua.create_thread(f) else {
                    return self.ret_fail_co("\"CallCoroutine\": cannot create thread");
                };
                let Ok(threadref) = self.lua.create_registry_value(thread.clone()) else {
                    return self.ret_fail_co("\"CallCoroutine\": cannot reference thread");
                };
                self.coroutines
                    .borrow_mut()
                    .insert(function, (thread.clone(), threadref));
                thread
            }
        };
        self.ctx.call_depth.set(self.ctx.call_depth.get() + 1);
        let args = match self.params_to_values(&self.lua, true) {
            Ok(a) => a,
            Err(e) => {
                self.ctx.call_depth.set(self.ctx.call_depth.get() - 1);
                return self.ret_fail_co(&e.to_string());
            }
        };
        let result = thread.resume::<Variadic<Value>>(MultiValue::from_vec(args));
        self.ctx.call_depth.set(self.ctx.call_depth.get() - 1);
        if self.ctx.call_depth.get() == 0 {
            self.d().restore_assumes();
        }
        match result {
            Ok(_values) if thread.status() == ThreadStatus::Resumable => {
                // yielded — keep the thread; the caller re-enters with the
                // next step
                COROUTINE_YIELD
            }
            Ok(values) => {
                // finished
                let values: Vec<Value> = values.into_iter().collect();
                if let Some(last) = values.last() {
                    *yv = value_to_integer(last);
                }
                if let Some((_, key)) = self.coroutines.borrow_mut().remove(&function) {
                    let _ = self.lua.remove_registry_value(key);
                }
                COROUTINE_FINISH
            }
            Err(e) => {
                self.d().log(&e.to_string(), OcgLogType::Error);
                if let Some((_, key)) = self.coroutines.borrow_mut().remove(&function) {
                    let _ = self.lua.remove_registry_value(key);
                }
                COROUTINE_ERROR
            }
        }
    }

    /// Port of `interpreter::ret_fail(const char*)` — logs + clears params.
    fn ret_fail(&self, message: &str) -> bool {
        self.d().log(message, OcgLogType::Error);
        self.params.borrow_mut().clear();
        false
    }

    /// Port of `interpreter::ret_fail(const char*, bool)` — logs only when
    /// `error` is set, always clears params.
    fn ret_fail_opt(&self, message: &str, error: bool) -> bool {
        if error {
            self.d().log(message, OcgLogType::Error);
        }
        self.params.borrow_mut().clear();
        false
    }

    /// `ret_fail` for the coroutine path (returns the error code).
    fn ret_fail_co(&self, message: &str) -> i32 {
        self.d().log(message, OcgLogType::Error);
        self.params.borrow_mut().clear();
        COROUTINE_ERROR
    }
}

/// `lua_pcall` result adjustment: pad with nils / trim to `ret_count`
/// (`-1` == LUA_MULTRET keeps everything).
fn adjust_results(values: Variadic<Value>, ret_count: i32) -> Vec<Value> {
    let mut v: Vec<Value> = values.into_iter().collect();
    if ret_count < 0 {
        return v;
    }
    let want = ret_count as usize;
    while v.len() < want {
        v.push(Value::Nil);
    }
    v.truncate(want);
    v
}

/// `lua_toboolean` semantics: everything except `false`/`nil` is true.
pub fn truthy(v: &Value) -> bool {
    !matches!(v, Value::Nil | Value::Boolean(false))
}

/// `lua_get<lua_Integer, 0>` semantics: booleans fold to 0/1, numbers
/// convert, everything else is 0.
pub fn value_to_integer(v: &Value) -> i64 {
    match v {
        Value::Boolean(b) => i64::from(*b),
        Value::Integer(i) => *i,
        Value::Number(n) => n.round() as i64,
        _ => 0,
    }
}

// ============================================================
// ScriptEngine trait wiring
// ============================================================

impl ScriptEngine for Interpreter {
    fn register_card(&self, duel: &mut Duel, pcard: CardId) {
        let p = duel as *mut Duel;
        let _ = duel;
        self.with_duel(p, |s| s.register_card_impl(pcard));
    }

    fn register_effect(&self, duel: &mut Duel, peffect: EffectId) {
        // lazy: the userdata is created on first push
        let p = duel as *mut Duel;
        let _ = duel;
        self.with_duel(p, |s| {
            let _ = push_effect_value(&s.lua, &s.ctx, peffect);
        });
    }

    fn unregister_effect(&self, duel: &mut Duel, peffect: EffectId) {
        let p = duel as *mut Duel;
        let _ = duel;
        self.with_duel(p, |s| {
            // release the function handles owned by the effect
            // (interpreter.cpp: unregister_effect)
            let (condition, cost, target, operation, value, is_func_value, label_object) = {
                let e = &s.d().effects[peffect.0 as usize];
                (
                    e.condition,
                    e.cost,
                    e.target,
                    e.operation,
                    e.value,
                    e.is_flag(crate::effect_constants::EFFECT_FLAG_FUNC_VALUE),
                    e.label_object,
                )
            };
            let mut refs = s.ctx.refs.borrow_mut();
            for handle in [condition, cost, target, operation] {
                if handle != 0 {
                    refs.release_function_handle(handle);
                }
            }
            if value != 0 && is_func_value {
                refs.release_function_handle(value);
            }
            if label_object != 0 {
                refs.release_function_handle(label_object);
            }
            // drop the userdata reference: later pushes resolve to nil
            if let Some(key) = refs.effects.remove(&peffect) {
                drop(refs);
                let _ = s.lua.remove_registry_value(key);
            }
        });
    }

    fn register_group(&self, duel: &mut Duel, pgroup: GroupId) {
        // lazy: the userdata is created on first push
        let p = duel as *mut Duel;
        let _ = duel;
        self.with_duel(p, |s| {
            let _ = push_group_value(&s.lua, &s.ctx, pgroup);
        });
    }

    fn collect(&self, duel: &mut Duel, full: bool) {
        let p = duel as *mut Duel;
        let _ = duel;
        self.with_duel(p, |s| {
            if full {
                let _ = s.lua.gc_collect();
            } else {
                s.lua.gc_inc(0, 0, 0);
            }
        });
    }

    fn load_script(&self, duel: &mut Duel, name: &str, buffer: &[u8]) -> bool {
        let p = duel as *mut Duel;
        let _ = duel;
        self.with_duel(p, |s| s.load_script_impl(name, buffer))
    }
}

/// Port of `interpreter::check_matching(card*, int32_t, int32_t)` — the
/// Match-callback round-trip used by `Duel.GetMatchingGroup` & friends.
/// The C++ `findex` stack index becomes the `Function` value here, and the
/// `extraargs` are the raw vararg values.
pub fn check_matching(
    lua: &Lua,
    ctx: &EngineCtx,
    pcard: CardId,
    f: &Function,
    extraargs: &[Value],
) -> bool {
    let Ok(this) = push_card_value(lua, ctx, pcard) else {
        return false;
    };
    let mut args: Vec<Value> = Vec::with_capacity(1 + extraargs.len());
    args.push(this);
    args.extend(extraargs.iter().cloned());
    ctx.no_action.set(ctx.no_action.get() + 1);
    ctx.call_depth.set(ctx.call_depth.get() + 1);
    let res = f.call::<Value>(MultiValue::from_vec(args));
    ctx.no_action.set(ctx.no_action.get() - 1);
    ctx.call_depth.set(ctx.call_depth.get() - 1);
    if ctx.call_depth.get() == 0 {
        duel_of(ctx).restore_assumes();
    }
    match res {
        Ok(v) => truthy(&v),
        Err(e) => {
            duel_of(ctx).log(&e.to_string(), OcgLogType::Error);
            false
        }
    }
}

/// Port of `interpreter::clone_lua_ref(int32_t)` — used by effect copying.
pub fn clone_lua_ref(lua: &Lua, ctx: &EngineCtx, lua_ref: i32) -> i32 {
    let Some(f) = ctx.refs.borrow().function_of(lua, lua_ref) else {
        return 0;
    };
    ctx.refs.borrow_mut().get_function_handle(lua, &f)
}

// silence "unused import" for the btree_map entry helper kept for clarity
#[allow(unused_imports)]
use btree_map as _;
