//! Port of `scriptlib.cpp` / `scriptlib.h` — the Lua-facing spine — plus
//! the central function bodies of `libduel.cpp`, `libcard.cpp`,
//! `libeffect.cpp`, `libgroup.cpp` and `libdebug.cpp`.
//!
//! ## Layout
//!
//! * [`push_duel_lib`] / [`push_card_lib`] / [`push_effect_lib`] /
//!   [`push_group_lib`] / [`push_debug_lib`] create the global `Duel` /
//!   `Card` / `Effect` / `Group` / `Debug` tables (the
//!   `scriptlib::push_*_lib` functions of the C++).
//! * The argument unpacking mirrors `scriptlib.h`: `lua_get<T>` /
//!   `check_param` / `check_param_count` with the same error texts
//!   (`Parameter %d should be "%s" but is "%s".`).
//! * Functions that need effect-walking or operation units that are not
//!   ported yet return the documented empty-base result with a
//!   `TODO(ops)` / `TODO(effects)` marker — the same policy as the
//!   scriptless engine parts.
//!
//! ## Deviations (documented)
//!
//! * `Duel.GetSZoneCount` does not exist in this core version (only
//!   `GetMZoneCount` / `GetLocationCount` / `GetLocationCountFromEx`), so
//!   it is not registered.
//! * Coroutines (`yieldk` / `push_return_cards`) need the select-prompt
//!   processor units; the select-shaped functions validate their arguments
//!   and return the documented empty base.

use std::collections::BTreeSet;
use std::rc::Rc;

use mlua::{Function, Lua, MultiValue, Table, UserDataRef, Value, Variadic};

use crate::card::{CardId, EffectEntry};
use crate::common::{
    LocationReason, LOCATION_EMZONE, LOCATION_FZONE, LOCATION_MMZONE, LOCATION_PZONE,
    LOCATION_STZONE,
};
use crate::duel::Duel;
use crate::effect::EffectId;
use crate::effect_constants::{
    RESET_OPPO_TURN, RESET_PHASE, RESET_SELF_TURN, EFFECT_TYPE_FIELD,
};
use crate::group::GroupId;
use crate::interpreter::{
    check_matching, duel_of, engine_ctx, push_card_value, push_effect_value, push_group_value,
    truthy, value_to_integer, EngineCtx, LuaCard, LuaEffect, LuaGroup,
};
use crate::ocgapi_constants::*;
use crate::types::OcgLogType;

// ============================================================
// scriptlib.h argument-unpacking helpers
// ============================================================

/// `scriptlib::lua_error` — raise a Lua error from a callback.
pub fn lua_error<T>(msg: impl Into<String>) -> mlua::Result<T> {
    Err(mlua::Error::RuntimeError(msg.into()))
}

/// Port of `const char* get_lua_type_name(lua_State*, int32_t)`.
pub fn get_lua_type_name(v: &Value) -> &'static str {
    match v {
        Value::Function(_) => "Function",
        Value::String(_) => "String",
        Value::Integer(_) | Value::Number(_) => "Int",
        Value::Boolean(_) => "boolean",
        Value::Table(_) => "table",
        Value::Nil => "nil",
        Value::UserData(ud) => {
            if ud.is::<LuaCard>() {
                "Card"
            } else if ud.is::<LuaGroup>() {
                "Group"
            } else if ud.is::<LuaEffect>() {
                "Effect"
            } else {
                "unknown"
            }
        }
        _ => "unknown",
    }
}

/// Port of `check_param_count(lua_State*, int32_t)`.
pub fn check_param_count(args: &Variadic<Value>, count: usize) -> mlua::Result<()> {
    if args.len() < count {
        return lua_error(format!("{count} Parameters are needed."));
    }
    Ok(())
}

/// The `Parameter %d should be "%s" but is "%s".` error text.
fn param_error(idx: usize, expected: &str, v: &Value) -> mlua::Error {
    mlua::Error::RuntimeError(format!(
        "Parameter {idx} should be \"{expected}\" but is \"{}\".",
        get_lua_type_name(v)
    ))
}

fn arg<'a>(args: &'a Variadic<Value>, idx: usize) -> Option<&'a Value> {
    args.get(idx.wrapping_sub(1))
}

/// `lua_get<T>(L, idx)` for integers: NUMBER check + round.
fn get_int(args: &Variadic<Value>, idx: usize) -> mlua::Result<i64> {
    match arg(args, idx) {
        Some(Value::Integer(i)) => Ok(*i),
        Some(Value::Number(n)) => Ok(n.round() as i64),
        Some(v) => Err(param_error(idx, "Int", v)),
        None => Err(param_error(idx, "Int", &Value::Nil)),
    }
}

/// `lua_get<T>(L, idx, def)` — nil/none resolve to the default.
fn get_int_def(args: &Variadic<Value>, idx: usize, def: i64) -> mlua::Result<i64> {
    match arg(args, idx) {
        None | Some(Value::Nil) => Ok(def),
        _ => get_int(args, idx),
    }
}

fn get_bool_def(args: &Variadic<Value>, idx: usize, def: bool) -> mlua::Result<bool> {
    match arg(args, idx) {
        None => Ok(def),
        Some(Value::Nil) => Ok(def),
        Some(v) => Ok(truthy(v)),
    }
}

/// `lua_get<card*>(L, idx)` — non-forced: nil/none/other values resolve to
/// `None` (the `check_param<..., true>` retfalse path).
fn get_card(args: &Variadic<Value>, idx: usize) -> Option<CardId> {
    match arg(args, idx) {
        Some(Value::UserData(ud)) => ud.borrow::<LuaCard>().ok().map(|r| r.0),
        _ => None,
    }
}

/// `lua_get<card*, true>(L, idx)` — forced: errors when not a card.
fn get_card_forced(args: &Variadic<Value>, idx: usize) -> mlua::Result<CardId> {
    match arg(args, idx) {
        Some(Value::UserData(ud)) => match ud.borrow::<LuaCard>() {
            Ok(r) => Ok(r.0),
            Err(_) => Err(param_error(idx, "Card", arg(args, idx).unwrap())),
        },
        Some(v) => Err(param_error(idx, "Card", v)),
        None => Err(param_error(idx, "Card", &Value::Nil)),
    }
}

/// `lua_get<group*>(L, idx)` — non-forced.
fn get_group(args: &Variadic<Value>, idx: usize) -> Option<GroupId> {
    match arg(args, idx) {
        Some(Value::UserData(ud)) => ud.borrow::<LuaGroup>().ok().map(|r| r.0),
        _ => None,
    }
}

/// `lua_get<effect*>(L, idx)` — non-forced.
#[allow(dead_code)]
fn get_effect(args: &Variadic<Value>, idx: usize) -> Option<EffectId> {
    match arg(args, idx) {
        Some(Value::UserData(ud)) => ud.borrow::<LuaEffect>().ok().map(|r| r.0),
        _ => None,
    }
}

/// `lua_get<effect*, true>(L, idx)` — forced.
fn get_effect_forced(args: &Variadic<Value>, idx: usize) -> mlua::Result<EffectId> {
    match arg(args, idx) {
        Some(Value::UserData(ud)) => match ud.borrow::<LuaEffect>() {
            Ok(r) => Ok(r.0),
            Err(_) => Err(param_error(idx, "Effect", arg(args, idx).unwrap())),
        },
        Some(v) => Err(param_error(idx, "Effect", v)),
        None => Err(param_error(idx, "Effect", &Value::Nil)),
    }
}

/// `lua_get<function>(L, idx)` — non-forced: nil/none -> `None`, a
/// function -> `Some`, anything else errors.
fn get_function(args: &Variadic<Value>, idx: usize) -> mlua::Result<Option<Function>> {
    match arg(args, idx) {
        None | Some(Value::Nil) => Ok(None),
        Some(Value::Function(f)) => Ok(Some(f.clone())),
        Some(v) => Err(param_error(idx, "Function", v)),
    }
}

/// `lua_get_card_or_group<nil_allowed>(L, idx)` (scriptlib.h).
fn card_or_group(
    args: &Variadic<Value>,
    idx: usize,
    nil_allowed: bool,
) -> mlua::Result<(Option<CardId>, Option<GroupId>)> {
    match arg(args, idx) {
        None | Some(Value::Nil) => {
            if nil_allowed {
                Ok((None, None))
            } else {
                Err(mlua::Error::RuntimeError(format!(
                    "Parameter {idx} should be \"Card\" or \"Group\" but is \"nil\"."
                )))
            }
        }
        Some(Value::UserData(ud)) => {
            if let Ok(r) = ud.borrow::<LuaCard>() {
                return Ok((Some(r.0), None));
            }
            if let Ok(r) = ud.borrow::<LuaGroup>() {
                return Ok((None, Some(r.0)));
            }
            Err(mlua::Error::RuntimeError(format!(
                "Parameter {idx} should be \"Card\" or \"Group\" but is \"{}\".",
                get_lua_type_name(arg(args, idx).unwrap())
            )))
        }
        Some(v) => Err(mlua::Error::RuntimeError(format!(
            "Parameter {idx} should be \"Card\" or \"Group\" but is \"{}\".",
            get_lua_type_name(v)
        ))),
    }
}

/// `scriptlib::check_action_permission(lua_State*)`.
fn check_action_permission(ctx: &EngineCtx) -> mlua::Result<()> {
    if ctx.no_action.get() != 0 {
        return lua_error("Action is not allowed here.");
    }
    Ok(())
}

/// `lua_get<self>` for method/lib calls — the first argument.
fn self_card(args: &Variadic<Value>) -> mlua::Result<CardId> {
    get_card_forced(args, 1)
}
fn self_group(args: &Variadic<Value>) -> mlua::Result<GroupId> {
    match arg(args, 1) {
        Some(Value::UserData(ud)) => match ud.borrow::<LuaGroup>() {
            Ok(r) => Ok(r.0),
            Err(_) => Err(param_error(1, "Group", arg(args, 1).unwrap())),
        },
        Some(v) => Err(param_error(1, "Group", v)),
        None => Err(param_error(1, "Group", &Value::Nil)),
    }
}
fn self_effect(args: &Variadic<Value>) -> mlua::Result<EffectId> {
    get_effect_forced(args, 1)
}

// ============================================================
// interpreter.cpp metatable-chain resolution
// ============================================================

/// The card userdata `__index`: resolve `c<code>.<key>` first, then
/// `Card.<key>` — the `metatable(card) == c<code>` +
/// `rawset(c<code>, "__index", c<code>)` + `setmetatable(c<code>, Card)`
// chain of `interpreter::load_card_script` / `register_card`.
pub fn card_index(lua: &Lua, this: &LuaCard, key: String) -> mlua::Result<Value> {
    let ctx = engine_ctx(lua)?;
    // the class table this card's metatable points at (the alias script
    // for aliased cards) — falls back to the card's own code
    let code = ctx
        .refs
        .borrow()
        .card_class
        .get(&this.0)
        .copied()
        .unwrap_or_else(|| duel_of(&ctx).cards[this.0 .0 as usize].data.code);
    drop(ctx);
    let class = format!("c{code}");
    let globals = lua.globals();
    if let Ok(Value::Table(t)) = globals.get::<Value>(class.as_str()) {
        if let Ok(v) = t.raw_get::<Value>(key.as_str()) {
            if !v.is_nil() {
                return Ok(v);
            }
        }
    }
    lib_index(lua, "Card", key)
}

/// The Effect/Group userdata `__index`: resolve `<Lib>.<key>` — the
/// `lua_getglobal(lua_state, tablename)` metatable of
/// `interpreter::register_obj`.
pub fn lib_index(lua: &Lua, lib: &str, key: String) -> mlua::Result<Value> {
    let globals = lua.globals();
    if let Ok(Value::Table(t)) = globals.get::<Value>(lib) {
        return t.raw_get(key);
    }
    Ok(Value::Nil)
}

/// The `__tostring` of a card — `Debug.CardToStringWrapper` behavior.
pub fn card_tostring(lua: &Lua, this: &LuaCard) -> mlua::Result<String> {
    let ctx = engine_ctx(lua)?;
    let code = duel_of(&ctx).cards[this.0 .0 as usize].data.code;
    drop(ctx);
    Ok(format!("Card: c{code}"))
}

// ============================================================
// registration helper
// ============================================================

/// Register `name` in `table` with a callback receiving
/// `(lua, ctx, args)`. All functions share the `EngineCtx` clone.
fn register(
    lua: &Lua,
    table: &Table,
    ctx: &Rc<EngineCtx>,
    name: &'static str,
    body: impl Fn(&Lua, &EngineCtx, Variadic<Value>) -> mlua::Result<MultiValue> + 'static,
) -> mlua::Result<()> {
    let ctx = Rc::clone(ctx);
    let fun = lua.create_function(move |lua: &Lua, args: Variadic<Value>| {
        body(lua, ctx.as_ref(), args)
    })?;
    table.raw_set(name, fun)
}

macro_rules! reg {
    ($lua:expr, $table:expr, $ctx:expr, $name:expr, $body:expr) => {
        register($lua, &$table, $ctx, $name, $body)?
    };
}

fn multi(values: Vec<Value>) -> mlua::Result<MultiValue> {
    Ok(MultiValue::from_vec(values))
}

fn empty() -> mlua::Result<MultiValue> {
    Ok(MultiValue::new())
}

// ============================================================
// push_*_lib (scriptlib.cpp)
// ============================================================

/// Port of `void scriptlib::push_duel_lib(lua_State*)`.
pub fn push_duel_lib(lua: &Lua, ctx: &Rc<EngineCtx>) -> mlua::Result<()> {
    let table = lua.create_table()?;
    reg!(lua, table, ctx, "EnableGlobalFlag", |_l, _c, _a| {
        // check_param_count(L, 1); noop
        check_param_count(&_a, 1)?;
        empty()
    });
    reg!(lua, table, ctx, "GetLP", |_l, _c, a| {
        check_param_count(&a, 1)?;
        let p = get_int(&a, 1)? as u8;
        if p != 0 && p != 1 {
            return empty();
        }
        let lp = duel_of(_c).game_field.player[p as usize].lp;
        multi(vec![Value::Integer(lp as i64)])
    });
    reg!(lua, table, ctx, "GetFieldGroup", |_l, c, a| {
        check_param_count(&a, 3)?;
        let playerid = get_int(&a, 1)? as u8;
        let location1 = get_int(&a, 2)? as u16;
        let location2 = get_int(&a, 3)? as u16;
        let mut set = BTreeSet::new();
        {
            let duel = duel_of(c);
            duel.game_field.filter_field_card(
                playerid,
                location1 as u32,
                location2 as u32,
                &duel.cards,
                Some(&mut set),
            );
        }
        let gid = duel_of(c).new_group_from_cards(set);
        multi(vec![push_group_value(_l, c, gid)?])
    });
    reg!(lua, table, ctx, "GetFieldGroupCount", |_l, c, a| {
        check_param_count(&a, 3)?;
        let playerid = get_int(&a, 1)? as u8;
        let location1 = get_int(&a, 2)? as u16;
        let location2 = get_int(&a, 3)? as u16;
        let count = {
            let duel = duel_of(c);
            duel.game_field.filter_field_card(
                playerid,
                location1 as u32,
                location2 as u32,
                &duel.cards,
                None,
            )
        };
        multi(vec![Value::Integer(count as i64)])
    });
    reg!(lua, table, ctx, "GetFieldCard", |_l, c, a| {
        check_param_count(&a, 3)?;
        let playerid = get_int(&a, 1)? as u8;
        let location = get_int(&a, 2)? as u16;
        let sequence = get_int(&a, 3)? as u32;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let found = duel_of(c)
            .game_field
            .get_field_card(playerid, location as u32, sequence);
        match found {
            Some(pcard) => {
                let skip = duel_of(c).cards[pcard.0 as usize]
                    .get_status(STATUS_SUMMONING | STATUS_SPSUMMON_STEP)
                    != 0;
                if skip {
                    empty()
                } else {
                    multi(vec![push_card_value(_l, c, pcard)?])
                }
            }
            None => empty(),
        }
    });
    reg!(lua, table, ctx, "CheckLocation", |_l, c, a| {
        check_param_count(&a, 3)?;
        let playerid = get_int(&a, 1)? as u8;
        let location = get_int(&a, 2)? as u16;
        let sequence = get_int(&a, 3)? as u32;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let useable = duel_of(c)
            .game_field
            .is_location_useable(playerid, location as u32, sequence);
        multi(vec![Value::Boolean(useable)])
    });
    reg!(lua, table, ctx, "GetLocationCount", |_l, c, a| {
        check_param_count(&a, 2)?;
        let playerid = get_int(&a, 1)? as u8;
        let location = get_int(&a, 2)? as u8;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let duel = duel_of(c);
        let uplayer = get_int_def(&a, 3, duel.game_field.core.reason_player as i64)? as u8;
        let reason = get_int_def(&a, 4, LocationReason::ToField.as_u32() as i64)? as u32;
        let zone = get_int_def(&a, 5, 0xff)? as u32;
        let mut list = 0u32;
        let count = duel.game_field.get_useable_count(
            None,
            playerid,
            location as u32,
            uplayer,
            reason,
            zone,
            Some(&mut list),
        );
        multi(vec![
            Value::Integer(count as i64),
            Value::Integer(list as i64),
        ])
    });
    reg!(lua, table, ctx, "GetMZoneCount", |_l, c, a| {
        check_param_count(&a, 1)?;
        let playerid = get_int(&a, 1)? as u8;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let (mcard, mgroup) = card_or_group(&a, 2, true)?;
        // build the swapped used_location/list_mzone views that exclude
        // mcard/mgroup exactly like the C++
        let default_loc = 0x1111u32
            * u32::from(duel_of(c).game_field.is_flag(DUEL_3_COLUMNS_FIELD as u64));
        let mut used_local = [default_loc, default_loc];
        let mut list_mzone: [Vec<Option<CardId>>; 2] = [Vec::new(), Vec::new()];
        let mut swapped = false;
        if mcard.is_some() || mgroup.is_some() {
            let duel = duel_of(c);
            for p in 0..2usize {
                let mut digit = 1u32;
                let pl = &duel.game_field.player[p];
                let mut list = Vec::with_capacity(pl.list_mzone.len());
                for cid in pl.list_mzone.iter() {
                    let counted = match cid {
                        Some(cc) => {
                            Some(*cc) != mcard
                                && !mgroup
                                    .map(|g| duel.groups[g.0 as usize].has_card(*cc))
                                    .unwrap_or(false)
                        }
                        None => false,
                    };
                    if counted {
                        used_local[p] |= digit;
                        list.push(*cid);
                    } else {
                        list.push(None);
                    }
                    digit <<= 1;
                }
                used_local[p] |= pl.used_location & 0xff00;
                list_mzone[p] = list;
            }
        }
        if mcard.is_some() || mgroup.is_some() {
            let duel = duel_of(c);
            for p in 0..2usize {
                std::mem::swap(&mut used_local[p], &mut duel.game_field.player[p].used_location);
                std::mem::swap(&mut list_mzone[p], &mut duel.game_field.player[p].list_mzone);
            }
            swapped = true;
        }
        let (count, list) = {
            let duel = duel_of(c);
            let uplayer = get_int_def(&a, 3, duel.game_field.core.reason_player as i64)? as u8;
            let reason = get_int_def(&a, 4, LocationReason::ToField.as_u32() as i64)? as u32;
            let zone = get_int_def(&a, 5, 0xff)? as u32;
            let mut list = 0u32;
            let count = duel.game_field.get_useable_count(
                None,
                playerid,
                LOCATION_MZONE,
                uplayer,
                reason,
                zone,
                Some(&mut list),
            );
            (count, list)
        };
        if swapped {
            let duel = duel_of(c);
            for p in 0..2usize {
                duel.game_field.player[p].used_location = used_local[p];
                std::mem::swap(&mut list_mzone[p], &mut duel.game_field.player[p].list_mzone);
            }
        }
        multi(vec![
            Value::Integer(count as i64),
            Value::Integer(list as i64),
        ])
    });
    reg!(lua, table, ctx, "GetMatchingGroup", |_l, c, a| {
        check_param_count(&a, 5)?;
        let findex = get_function(&a, 1)?;
        let pexception = get_card(&a, 5);
        let pexgroup = get_group(&a, 5);
        let extraargs: Vec<Value> = a.iter().skip(5).cloned().collect();
        let self_ = get_int(&a, 2)? as u8;
        let location1 = get_int(&a, 3)? as u16;
        let location2 = get_int(&a, 4)? as u16;
        let gid = duel_of(c).new_group();
        filter_matching_card(
            _l, c, findex, self_, location1 as u32, location2 as u32, Some(gid), pexception,
            pexgroup, &extraargs, None, 0, false,
        );
        multi(vec![push_group_value(_l, c, gid)?])
    });
    reg!(lua, table, ctx, "GetMatchingGroupCount", |_l, c, a| {
        check_param_count(&a, 5)?;
        let findex = get_function(&a, 1)?;
        let pexception = get_card(&a, 5);
        let pexgroup = get_group(&a, 5);
        let extraargs: Vec<Value> = a.iter().skip(5).cloned().collect();
        let self_ = get_int(&a, 2)? as u8;
        let location1 = get_int(&a, 3)? as u16;
        let location2 = get_int(&a, 4)? as u16;
        let gid = duel_of(c).new_group();
        filter_matching_card(
            _l, c, findex, self_, location1 as u32, location2 as u32, Some(gid), pexception,
            pexgroup, &extraargs, None, 0, false,
        );
        let count = duel_of(c).groups[gid.0 as usize].container.len();
        multi(vec![Value::Integer(count as i64)])
    });
    reg!(lua, table, ctx, "GetFirstMatchingCard", |_l, c, a| {
        check_param_count(&a, 5)?;
        let findex = get_function(&a, 1)?;
        let pexception = get_card(&a, 5);
        let pexgroup = get_group(&a, 5);
        let extraargs: Vec<Value> = a.iter().skip(5).cloned().collect();
        let self_ = get_int(&a, 2)? as u8;
        let location1 = get_int(&a, 3)? as u16;
        let location2 = get_int(&a, 4)? as u16;
        let mut pret = None;
        filter_matching_card(
            _l, c, findex, self_, location1 as u32, location2 as u32, None, pexception, pexgroup,
            &extraargs, Some(&mut pret), 0, false,
        );
        match pret {
            Some(pcard) => multi(vec![push_card_value(_l, c, pcard)?]),
            None => multi(vec![Value::Nil]),
        }
    });
    reg!(lua, table, ctx, "GetCurrentChain", |_l, c, a| {
        let real = get_bool_def(&a, 1, false)?;
        let core = &duel_of(c).game_field.core;
        let count = if real {
            core.real_chain_count
        } else {
            core.current_chain.len() as i32
        };
        multi(vec![Value::Integer(count as i64)])
    });
    reg!(lua, table, ctx, "GetChainInfo", |_l, c, a| {
        check_param_count(&a, 1)?;
        let chaincount = get_int(&a, 1)? as u8;
        if chaincount == 0 || chaincount as usize > duel_of(c).game_field.core.current_chain.len() {
            if duel_of(c).game_field.core.current_chain.is_empty() {
                return empty();
            }
        }
        // the chain tables only fill once chain solving is ported;
        // TODO(ops): full CHAININFO switch over `core.current_chain`
        empty()
    });
    reg!(lua, table, ctx, "GetOperatedGroup", |_l, c, _a| {
        let set = duel_of(c).game_field.core.operated_set.clone();
        let gid = duel_of(c).new_group_from_cards(set);
        multi(vec![push_group_value(_l, c, gid)?])
    });
    reg!(lua, table, ctx, "SetTargetCard", |_l, c, a| {
        check_action_permission(c)?;
        check_param_count(&a, 1)?;
        let _ = card_or_group(&a, 1, false)?;
        // field::get_chain(0) -> no chain is being solved yet
        // TODO(ops): chain target registration
        if duel_of(c).game_field.core.current_chain.is_empty() {
            return empty();
        }
        empty()
    });
    reg!(lua, table, ctx, "Hint", |_l, c, a| {
        check_param_count(&a, 3)?;
        let mut playerid = get_int(&a, 2)? as u8;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let htype = get_int(&a, 1)? as u8;
        let desc = get_int(&a, 3)? as u64;
        if htype as u32 == HINT_OPSELECTED {
            playerid = 1 - playerid;
        }
        let message = duel_of(c).new_message(MSG_HINT as u8);
        message.write_u8(htype);
        message.write_u8(playerid);
        message.write_u64(desc);
        empty()
    });
    reg!(lua, table, ctx, "RegisterFlagEffect", |_l, c, a| {
        check_param_count(&a, 5)?;
        let playerid = get_int(&a, 1)? as u8;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let code = (get_int(&a, 2)? as u32 & 0xfffffff) | 0x10000000;
        let mut reset = get_int(&a, 3)? as u32;
        let flag = get_int(&a, 4)? as u32;
        let mut count = get_int(&a, 5)? as u16;
        let lab = get_int_def(&a, 6, 0)? as u32;
        if count == 0 {
            count = 1;
        }
        if reset & RESET_PHASE != 0 && reset & (RESET_SELF_TURN | RESET_OPPO_TURN) == 0 {
            reset |= RESET_SELF_TURN | RESET_OPPO_TURN;
        }
        let peffect = duel_of(c).new_effect();
        {
            let duel = duel_of(c);
            let temp = duel.game_field.temp_card;
            let e = &mut duel.effects[peffect.0 as usize];
            e.effect_owner = playerid;
            e.owner = temp;
            e.handler = CardId::NONE;
            e.r#type = EFFECT_TYPE_FIELD as u16;
            e.code = code;
            e.reset_flag = reset;
            e.flag[0] = flag
                | crate::effect_constants::EFFECT_FLAG_CANNOT_DISABLE
                | crate::effect_constants::EFFECT_FLAG_PLAYER_TARGET
                | crate::effect_constants::EFFECT_FLAG_FIELD_ONLY;
            e.s_range = 1;
            e.o_range = 0;
            e.reset_count = count;
            e.label.push(lab as i64);
        }
        field_add_effect_player(duel_of(c), peffect, playerid);
        multi(vec![push_effect_value(_l, c, peffect)?])
    });
    reg!(lua, table, ctx, "GetFlagEffect", |_l, c, a| {
        check_param_count(&a, 2)?;
        let playerid = get_int(&a, 1)? as u8;
        if playerid != 0 && playerid != 1 {
            return empty();
        }
        let code = (get_int(&a, 2)? as u32 & 0xfffffff) | 0x10000000;
        let count = filter_player_effect_count(duel_of(c), playerid, code);
        multi(vec![Value::Integer(count as i64)])
    });
    reg!(lua, table, ctx, "IsPlayerAffectedByEffect", |_l, c, a| {
        check_param_count(&a, 2)?;
        let playerid = get_int(&a, 1)? as u8;
        if playerid != 0 && playerid != 1 {
            return multi(vec![Value::Nil]);
        }
        let code = get_int(&a, 2)? as u32;
        let found = is_player_affected_by_effect(duel_of(c), playerid, code);
        match found {
            Some(e) => multi(vec![push_effect_value(_l, c, e)?]),
            None => multi(vec![Value::Nil]),
        }
    });
    reg!(lua, table, ctx, "SelectMatchingCard", |_l, c, a| {
        check_action_permission(c)?;
        check_param_count(&a, 8)?;
        let _findex = get_function(&a, 2)?;
        let _playerid = get_int(&a, 1)? as u8;
        // TODO(ops): the SelectCard processor unit + push_return_cards
        // yield; validate the argument shape and return the empty base.
        let gid = duel_of(c).new_group();
        multi(vec![push_group_value(_l, c, gid)?])
    });
    let globals = lua.globals();
    globals.raw_set("Duel", table)?;
    Ok(())
}

/// Port of `int32_t field::filter_field_card` count form +
/// `filter_player_effect` count — the Duel.GetFlagEffect body.
fn filter_player_effect_count(duel: &mut Duel, playerid: u8, code: u32) -> usize {
    is_player_affected_by_effect_all(duel, playerid, code).len()
}

/// Port of `effect* field::is_player_affected_by_effect(uint8_t, uint32_t)`
/// (field.cpp) — walks `effects.aura_effect` for the code, checks
/// `is_target_player` + `is_available` (base).
fn is_player_affected_by_effect(duel: &mut Duel, playerid: u8, code: u32) -> Option<EffectId> {
    is_player_affected_by_effect_all(duel, playerid, code).first().copied()
}

fn is_player_affected_by_effect_all(duel: &mut Duel, playerid: u8, code: u32) -> Vec<EffectId> {
    let mut out = Vec::new();
    for entry in duel.game_field.effects.aura_effect.iter() {
        if entry.code != code {
            continue;
        }
        let e = &duel.effects[entry.effect.0 as usize];
        let handler = e.get_handler();
        let handler_player = if handler.is_some() {
            e.get_handler_player_ex(&duel.cards[handler.0 as usize])
        } else {
            e.effect_owner
        };
        if e.is_target_player(playerid, handler_player) && e.is_available_base() {
            out.push(entry.effect);
        }
    }
    out
}

/// Port of `void field::add_effect(effect*, uint8_t owner_player)`
/// (field.cpp) — the container-selection bookkeeping (aura / action
/// containers, global-flag side effects, the reset/count bookkeeping
/// sets). The disable-check list, oath and hint-message tails are
/// TODO(effects)/TODO(ops).
fn field_add_effect_player(duel: &mut Duel, peffect: EffectId, owner_player: u8) {
    let owner_type = {
        let owner = duel.effects[peffect.0 as usize].owner;
        if owner.is_some() {
            duel.cards[owner.0 as usize].data.r#type
        } else {
            0
        }
    };
    let field_id = duel.game_field.infos.field_id;
    {
        let e = &mut duel.effects[peffect.0 as usize];
        if e.handler.is_none() {
            e.flag[0] |= crate::effect_constants::EFFECT_FLAG_FIELD_ONLY;
            e.handler = e.owner;
            e.effect_owner = owner_player;
            e.id = field_id;
            e.initial_id = field_id;
            duel.game_field.infos.field_id = field_id.wrapping_add(1);
        }
        e.card_type = owner_type;
    }
    let (ty, code) = {
        let e = &duel.effects[peffect.0 as usize];
        (e.r#type as u32, e.code)
    };
    let seq = duel.game_field.effects.aura_effect.len() as u32;
    if ty & crate::effect_constants::EFFECT_TYPE_ACTIONS == 0 {
        duel.game_field
            .effects
            .aura_effect
            .push(EffectEntry { code, effect: peffect, seq });
        if code == crate::effect_constants::EFFECT_SELF_TOGRAVE {
            duel.game_field.core.global_flag |= crate::field::GLOBALFLAG_SELF_TOGRAVE;
        } else if code == crate::effect_constants::EFFECT_SPSUMMON_COUNT_LIMIT {
            duel.game_field.effects.spsummon_count_eff.insert(peffect);
        } else if code == crate::effect_constants::EFFECT_REMOVE_BRAINWASHING {
            duel.game_field.core.global_flag |= crate::field::GLOBALFLAG_BRAINWASHING_CHECK;
        } else if code == crate::effect_constants::EFFECT_REVERSE_DECK {
            duel.game_field.core.global_flag |= crate::field::GLOBALFLAG_DECK_REVERSE_CHECK;
        }
        // TODO(effects): EFFECT_TYPE_GRANT -> effects.grant_effect
    } else {
        let cont = if ty & crate::effect_constants::EFFECT_TYPE_IGNITION != 0 {
            &mut duel.game_field.effects.ignition_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_TRIGGER_O != 0
            && ty & crate::effect_constants::EFFECT_TYPE_FIELD != 0
        {
            &mut duel.game_field.effects.trigger_o_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_TRIGGER_F != 0
            && ty & crate::effect_constants::EFFECT_TYPE_FIELD != 0
        {
            &mut duel.game_field.effects.trigger_f_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_QUICK_O != 0 {
            &mut duel.game_field.effects.quick_o_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_QUICK_F != 0 {
            &mut duel.game_field.effects.quick_f_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_ACTIVATE != 0 {
            &mut duel.game_field.effects.activate_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_CONTINUOUS != 0 {
            &mut duel.game_field.effects.continuous_effect
        } else {
            return;
        };
        cont.push(EffectEntry { code, effect: peffect, seq });
    }
    if code == crate::effect_constants::EVENT_DETACH_MATERIAL {
        duel.game_field.core.global_flag |= crate::field::GLOBALFLAG_DETACH_EVENT;
    }
    let (reset_flag, is_count_limit) = {
        let e = &duel.effects[peffect.0 as usize];
        (e.reset_flag, e.has_count_limit())
    };
    if duel.effects[peffect.0 as usize]
        .is_flag(crate::effect_constants::EFFECT_FLAG_FIELD_ONLY)
    {
        // TODO(effects): update_disable_check_list / oath
        if reset_flag & crate::effect_constants::RESET_PHASE != 0 {
            duel.game_field.effects.pheff.insert(peffect);
        }
        if reset_flag & crate::effect_constants::RESET_CHAIN != 0 {
            duel.game_field.effects.cheff.insert(peffect);
        }
        if is_count_limit {
            duel.game_field.effects.rechargeable.insert(peffect);
        }
        // TODO(ops): PLAYER_TARGET + CLIENT_HINT hint messages
    }
}

// ============================================================
// field::filter_matching_card (field.cpp) — the Match-callback walker
// ============================================================

#[derive(Clone, Copy, PartialEq)]
enum Seg {
    Mzone,
    Szone,
    Pzone,
    Plain,
}

/// Port of `int32_t field::filter_matching_card(...)` (field.cpp). The
/// C++ `findex` stack index becomes the `Function` value; `extraargs` are
/// the raw vararg values. Returns the found/early-exit flag; fills
/// `pgroup` / `pret` on the way.
#[allow(clippy::too_many_arguments)]
pub fn filter_matching_card(
    lua: &Lua,
    ctx: &EngineCtx,
    findex: Option<Function>,
    mut self_: u8,
    location1: u32,
    location2: u32,
    pgroup: Option<GroupId>,
    pexception: Option<CardId>,
    pexgroup: Option<GroupId>,
    extraargs: &[Value],
    mut pret: Option<&mut Option<CardId>>,
    fcount: i32,
    is_target: bool,
) -> bool {
    if self_ != 0 && self_ != 1 {
        return false;
    }
    let mut count = 0i32;
    // gather the candidates in the exact C++ iteration order with their
    // per-segment status filters
    let mut candidates: Vec<(CardId, Seg)> = Vec::new();
    {
        let duel = duel_of(ctx);
        let field = &duel.game_field;
        let push_seg = |list: &[Option<CardId>], seg: Seg, candidates: &mut Vec<(CardId, Seg)>| {
            for cid in list.iter().flatten() {
                candidates.push((*cid, seg));
            }
        };
        let mut location = location1;
        for _p in 0..2u32 {
            let pl = &field.player[self_ as usize];
            if location & LOCATION_MZONE != 0 {
                push_seg(&pl.list_mzone, Seg::Mzone, &mut candidates);
            } else {
                if location & LOCATION_MMZONE != 0 {
                    let start = usize::from(field.is_flag(DUEL_3_COLUMNS_FIELD as u64));
                    push_seg(&pl.list_mzone[start..5], Seg::Mzone, &mut candidates);
                }
                if location & LOCATION_EMZONE != 0 {
                    let start = 5 + usize::from(field.is_flag(DUEL_3_COLUMNS_FIELD as u64));
                    push_seg(&pl.list_mzone[start..7], Seg::Mzone, &mut candidates);
                }
            }
            if location & LOCATION_SZONE != 0 {
                push_seg(&pl.list_szone, Seg::Szone, &mut candidates);
            } else {
                if location & LOCATION_STZONE != 0 {
                    let start = usize::from(field.is_flag(DUEL_3_COLUMNS_FIELD as u64));
                    push_seg(&pl.list_szone[start..5], Seg::Szone, &mut candidates);
                }
                if location & LOCATION_FZONE != 0 {
                    if let Some(cid) = pl.list_szone[5] {
                        candidates.push((cid, Seg::Szone));
                    }
                }
                if location & LOCATION_PZONE != 0 {
                    for i in 0..2u8 {
                        let idx = field.get_pzone_index(i, self_) as usize;
                        if let Some(cid) = pl.list_szone.get(idx).copied().flatten() {
                            candidates.push((cid, Seg::Pzone));
                        }
                    }
                }
            }
            if location & LOCATION_DECK != 0 {
                for cid in pl.list_main.iter() {
                    candidates.push((*cid, Seg::Plain));
                }
            }
            if location & LOCATION_EXTRA != 0 {
                for cid in pl.list_extra.iter() {
                    candidates.push((*cid, Seg::Plain));
                }
            }
            if location & LOCATION_HAND != 0 {
                for cid in pl.list_hand.iter() {
                    candidates.push((*cid, Seg::Plain));
                }
            }
            if location & LOCATION_GRAVE != 0 {
                for cid in pl.list_grave.iter() {
                    candidates.push((*cid, Seg::Plain));
                }
            }
            if location & LOCATION_REMOVED != 0 {
                for cid in pl.list_remove.iter() {
                    candidates.push((*cid, Seg::Plain));
                }
            }
            location = location2;
            self_ = 1 - self_;
        }
    }
    for (cid, seg) in candidates {
        // per-segment status filters (mzonechk/szonechk/pzonechk)
        let pass = {
            let duel = duel_of(ctx);
            let card = &duel.cards[cid.0 as usize];
            match seg {
                Seg::Mzone => {
                    card.get_status(STATUS_SUMMONING | STATUS_SUMMON_DISABLED | STATUS_SPSUMMON_STEP)
                        == 0
                }
                Seg::Szone => !card.is_status(STATUS_ACTIVATE_DISABLED),
                Seg::Pzone => card.current.pzone && !card.is_status(STATUS_ACTIVATE_DISABLED),
                Seg::Plain => true,
            }
        };
        if !pass {
            continue;
        }
        if Some(cid) == pexception {
            continue;
        }
        if let Some(g) = pexgroup {
            if duel_of(ctx).groups[g.0 as usize].has_card(cid) {
                continue;
            }
        }
        if let Some(f) = &findex {
            if !check_matching(lua, ctx, cid, f, extraargs) {
                continue;
            }
        }
        if is_target {
            // TODO(effects): pcard->is_capable_be_effect_target
        }
        if pret.is_some() {
            if let Some(p) = pret.as_deref_mut() {
                *p = Some(cid);
            }
            return true;
        }
        count += 1;
        if fcount != 0 && count >= fcount {
            return true;
        }
        if let Some(g) = pgroup {
            duel_of(ctx).groups[g.0 as usize].container.insert(cid);
        }
    }
    false
}

// ============================================================
// libcard.cpp
// ============================================================

/// Port of `void scriptlib::push_card_lib(lua_State*)` + the central
/// `Card.*` function bodies (libcard.cpp). Every function takes the card
/// userdata as its first argument (method and library call forms both
/// route here through the `__index` chain).
pub fn push_card_lib(lua: &Lua, ctx: &Rc<EngineCtx>) -> mlua::Result<()> {
    let table = lua.create_table()?;
    reg!(lua, table, ctx, "GetFieldID", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].fieldid;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetCardID", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].cardid;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetTurnID", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].turnid;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetLocation", |_l, c, a| {
        let id = self_card(&a)?;
        let (loc, skip) = {
            let card = &duel_of(c).cards[id.0 as usize];
            (
                card.current.location,
                card.get_status(
                    STATUS_SUMMONING | STATUS_SUMMON_DISABLED | STATUS_ACTIVATE_DISABLED | STATUS_SPSUMMON_STEP,
                ) != 0,
            )
        };
        let v = if skip { 0 } else { loc };
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetPreviousLocation", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].previous.location;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetSequence", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].current.sequence;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetPosition", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].current.position;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetLevel", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_level();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetRank", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_rank();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetLink", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_link();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetAttack", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_attack();
        multi(vec![Value::Integer(v.max(0) as i64)])
    });
    reg!(lua, table, ctx, "GetBaseAttack", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_base_attack();
        multi(vec![Value::Integer(v.max(0) as i64)])
    });
    reg!(lua, table, ctx, "GetDefense", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_defense();
        multi(vec![Value::Integer(v.max(0) as i64)])
    });
    reg!(lua, table, ctx, "GetBaseDefense", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_base_defense();
        multi(vec![Value::Integer(v.max(0) as i64)])
    });
    reg!(lua, table, ctx, "GetAttribute", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_attribute();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetRace", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_race();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetType", |_l, c, a| {
        // the 4-arg (scard/sumtype/playerid) form needs the effect-driven
        // get_type; the base path is self->get_type() — TODO(effects)
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].get_type();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetOriginalType", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].data.r#type;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "IsCode", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let (code1, code2) = {
            let card = &duel_of(c).cards[id.0 as usize];
            (card.get_code(), get_another_code_base(card))
        };
        let mut found = false;
        for v in a.iter().skip(1) {
            if v.is_nil() {
                continue;
            }
            let tcode = int_of(v);
            if code1 as i64 == tcode || (code2 != 0 && code2 as i64 == tcode) {
                found = true;
                break;
            }
        }
        multi(vec![Value::Boolean(found)])
    });
    reg!(lua, table, ctx, "IsSetCard", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let setcodes: Vec<u16> = duel_of(c).cards[id.0 as usize].data.setcodes.iter().copied().collect();
        let mut found = false;
        for v in a.iter().skip(1) {
            let tcode = match int_of_opt(v) {
                Some(t) => t as u16,
                None => continue,
            };
            if setcodes
                .iter()
                .any(|&sc| crate::card::Card::match_setcode(sc, tcode))
            {
                found = true;
                break;
            }
        }
        multi(vec![Value::Boolean(found)])
    });
    reg!(lua, table, ctx, "IsFaceup", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].is_position(POS_FACEUP);
        multi(vec![Value::Boolean(v != 0)])
    });
    reg!(lua, table, ctx, "IsFacedown", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].is_position(POS_FACEDOWN);
        multi(vec![Value::Boolean(v != 0)])
    });
    reg!(lua, table, ctx, "IsAttackPos", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].is_position(POS_ATTACK);
        multi(vec![Value::Boolean(v != 0)])
    });
    reg!(lua, table, ctx, "IsDefensePos", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].is_position(POS_DEFENSE);
        multi(vec![Value::Boolean(v != 0)])
    });
    reg!(lua, table, ctx, "IsPosition", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let pos = get_int(&a, 2)? as u8;
        let v = duel_of(c).cards[id.0 as usize].is_position(pos as u32);
        multi(vec![Value::Boolean(v != 0)])
    });
    reg!(lua, table, ctx, "IsControler", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let con = get_int(&a, 2)? as u8;
        let v = duel_of(c).cards[id.0 as usize].current.controler == con;
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "IsPreviousControler", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let con = get_int(&a, 2)? as u8;
        let v = duel_of(c).cards[id.0 as usize].previous.controler == con;
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "IsOnField", |_l, c, a| {
        let id = self_card(&a)?;
        let v = {
            let card = &duel_of(c).cards[id.0 as usize];
            (card.current.location as u32 & LOCATION_ONFIELD) != 0
                && card.get_status(
                    STATUS_SUMMONING | STATUS_SUMMON_DISABLED | STATUS_ACTIVATE_DISABLED | STATUS_SPSUMMON_STEP,
                ) == 0
        };
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "IsLocation", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let loc = get_int(&a, 2)? as u16;
        let v = {
            let card = &duel_of(c).cards[id.0 as usize];
            if card.current.location == LOCATION_MZONE as u8 {
                card.current.is_location(loc)
                    && card.get_status(STATUS_SUMMONING | STATUS_SUMMON_DISABLED | STATUS_SPSUMMON_STEP)
                        == 0
            } else if card.current.location == LOCATION_SZONE as u8 {
                card.current.is_location(loc) && !card.is_status(STATUS_ACTIVATE_DISABLED)
            } else {
                (card.current.location as u32 & loc as u32) != 0
            }
        };
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "IsRelateToChain", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let _chain_count = get_int(&a, 2)? as u8;
        // chains are not solved yet — base: no relation
        // TODO(ops): is_has_relation(current_chain[chain_count-1])
        let v = duel_of(c).cards[id.0 as usize].is_related_to_chains();
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "IsStatus", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let tstatus = get_int(&a, 2)? as u32;
        let v = duel_of(c).cards[id.0 as usize].get_status(tstatus) != 0;
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "SetStatus", |_l, c, a| {
        check_param_count(&a, 3)?;
        let id = self_card(&a)?;
        let tstatus = get_int(&a, 2)? as u32;
        let enable = get_bool_def(&a, 3, false)?;
        duel_of(c).cards[id.0 as usize].set_status(tstatus, enable);
        empty()
    });
    reg!(lua, table, ctx, "GetOwner", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].owner;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetControler", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].current.controler;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetReason", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].current.reason;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetReasonPlayer", |_l, c, a| {
        let id = self_card(&a)?;
        let v = duel_of(c).cards[id.0 as usize].current.reason_player;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetReasonCard", |_l, c, a| {
        let id = self_card(&a)?;
        let rcard = duel_of(c).cards[id.0 as usize].current.reason_card;
        if rcard.is_some() {
            multi(vec![push_card_value(_l, c, rcard)?])
        } else {
            multi(vec![Value::Nil])
        }
    });
    reg!(lua, table, ctx, "GetReasonEffect", |_l, c, a| {
        let id = self_card(&a)?;
        let reffect = duel_of(c).cards[id.0 as usize].current.reason_effect;
        if reffect.is_some() {
            multi(vec![push_effect_value(_l, c, reffect)?])
        } else {
            multi(vec![Value::Nil])
        }
    });
    reg!(lua, table, ctx, "RegisterEffect", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_card(&a)?;
        let peffect = get_effect_forced(&a, 2)?;
        let _forced = get_bool_def(&a, 3, false)?;
        let temp = duel_of(c).game_field.temp_card;
        if duel_of(c).effects[peffect.0 as usize].owner == temp {
            return empty();
        }
        // TODO(effects): the !forced + reason_effect availability gate
        let has_handler = duel_of(c).effects[peffect.0 as usize].handler.is_some();
        let ret = if !has_handler {
            card_add_effect(duel_of(c), id, peffect)
        } else {
            -1
        };
        multi(vec![Value::Integer(ret as i64)])
    });
    let globals = lua.globals();
    globals.raw_set("Card", table)?;
    Ok(())
}

/// `card::get_another_code` base path — the double-name cards.
fn get_another_code_base(card: &crate::card::Card) -> u32 {
    // TODO(effects): EFFECT_ADD_CODE / EFFECT_CHANGE_CODE walking
    match card.data.code {
        crate::card::CARD_MARINE_DOLPHIN => crate::card::CARD_TWINKLE_MOSS,
        crate::card::CARD_TWINKLE_MOSS => crate::card::CARD_MARINE_DOLPHIN,
        _ => 0,
    }
}

fn int_of(v: &Value) -> i64 {
    match v {
        Value::Integer(i) => *i,
        Value::Number(n) => n.round() as i64,
        _ => 0,
    }
}

fn int_of_opt(v: &Value) -> Option<i64> {
    match v {
        Value::Integer(i) => Some(*i),
        Value::Number(n) => Some(n.round() as i64),
        _ => None,
    }
}

/// Port of `int32_t card::add_effect(effect*)` (card.cpp) — the
/// container-selection bookkeeping. The replace-old-effect blocks for the
/// SET_ATTACK/SET_DEFENSE family and the field-registration tail are
/// TODO(effects).
fn card_add_effect(duel: &mut Duel, pcard: CardId, peffect: EffectId) -> i32 {
    let (ty, code, flag0) = {
        let e = &duel.effects[peffect.0 as usize];
        (e.r#type as u32, e.code, e.flag[0])
    };
    let seq;
    {
        let card = &mut duel.cards[pcard.0 as usize];
        let container = if ty & crate::effect_constants::EFFECT_TYPE_SINGLE != 0 {
            &mut card.single_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_EQUIP != 0 {
            &mut card.equip_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_TARGET != 0 {
            &mut card.target_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_XMATERIAL != 0 {
            &mut card.xmaterial_effect
        } else if ty & crate::effect_constants::EFFECT_TYPE_FIELD != 0 {
            &mut card.field_effect
        } else {
            return 0;
        };
        seq = container.len() as u32;
        container.push(EffectEntry { code, effect: peffect, seq });
    }
    if code == crate::effect_constants::EFFECT_SELF_TOGRAVE {
        duel.game_field.core.global_flag |= crate::field::GLOBALFLAG_SELF_TOGRAVE;
    } else if code == crate::effect_constants::EVENT_DETACH_MATERIAL {
        duel.game_field.core.global_flag |= crate::field::GLOBALFLAG_DETACH_EVENT;
    }
    let field_id = duel.game_field.infos.field_id;
    duel.game_field.infos.field_id = field_id.wrapping_add(1);
    let initializing = duel.cards[pcard.0 as usize].is_status(STATUS_INITIALIZING);
    {
        let e = &mut duel.effects[peffect.0 as usize];
        e.id = field_id;
        e.initial_id = field_id;
        e.card_type = duel.cards[pcard.0 as usize].data.r#type;
        if initializing {
            e.flag[0] |= crate::effect_constants::EFFECT_FLAG_INITIAL;
        }
        e.handler = pcard;
    }
    let _ = flag0;
    // FIELD effects register on the field when in range
    if ty & crate::effect_constants::EFFECT_TYPE_FIELD != 0 {
        let in_range = {
            let e = &duel.effects[peffect.0 as usize];
            let card = &duel.cards[pcard.0 as usize];
            let handler_has_overlay = e
                .get_handler()
                .is_some()
                .then(|| {
                    duel.cards[e.get_handler().0 as usize]
                        .overlay_target
                        .is_some()
                })
                .unwrap_or(false);
            e.in_range(card, handler_has_overlay)
        };
        if in_range {
            field_add_effect_player(duel, peffect, duel.cards[pcard.0 as usize].current.controler);
        }
    }
    seq as i32
}

// ============================================================
// libeffect.cpp
// ============================================================

/// Port of `void scriptlib::push_effect_lib(lua_State*)` + the central
/// `Effect.*` function bodies (libeffect.cpp).
pub fn push_effect_lib(lua: &Lua, ctx: &Rc<EngineCtx>) -> mlua::Result<()> {
    let table = lua.create_table()?;
    reg!(lua, table, ctx, "CreateEffect", |_l, c, a| {
        let pcard = get_card_forced(&a, 1)?;
        let reason_player = duel_of(c).game_field.core.reason_player;
        let peffect = duel_of(c).new_effect();
        let e = &mut duel_of(c).effects[peffect.0 as usize];
        e.effect_owner = reason_player;
        e.owner = pcard;
        multi(vec![push_effect_value(_l, c, peffect)?])
    });
    reg!(lua, table, ctx, "GlobalEffect", |_l, c, _a| {
        let peffect = duel_of(c).new_effect();
        let temp = duel_of(c).game_field.temp_card;
        let e = &mut duel_of(c).effects[peffect.0 as usize];
        e.effect_owner = 0;
        e.owner = temp;
        multi(vec![push_effect_value(_l, c, peffect)?])
    });
    reg!(lua, table, ctx, "GetFieldID", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = duel_of(c).effects[id.0 as usize].id;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "SetDescription", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let v = get_int(&a, 2)? as u64;
        duel_of(c).effects[id.0 as usize].description = v;
        empty()
    });
    reg!(lua, table, ctx, "SetCode", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let v = get_int(&a, 2)? as u32;
        duel_of(c).effects[id.0 as usize].code = v;
        empty()
    });
    reg!(lua, table, ctx, "SetRange", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let mut range = get_int(&a, 2)? as u16;
        if range as u32 & (LOCATION_MMZONE | LOCATION_EMZONE) == (LOCATION_MMZONE | LOCATION_EMZONE) {
            range |= LOCATION_MZONE as u16;
        }
        if range as u32 & LOCATION_MZONE != 0 {
            range &= !((LOCATION_MMZONE | LOCATION_EMZONE) as u16);
        }
        if range as u32 & (LOCATION_FZONE | LOCATION_STZONE | LOCATION_PZONE)
            == (LOCATION_FZONE | LOCATION_STZONE | LOCATION_PZONE)
        {
            range |= LOCATION_SZONE as u16;
        }
        if range as u32 & LOCATION_SZONE != 0 {
            range &= !((LOCATION_FZONE | LOCATION_STZONE | LOCATION_PZONE) as u16);
        }
        duel_of(c).effects[id.0 as usize].range = range;
        empty()
    });
    reg!(lua, table, ctx, "SetTargetRange", |_l, c, a| {
        check_param_count(&a, 3)?;
        let id = self_effect(&a)?;
        let s = get_int(&a, 2)? as u16;
        let o = get_int(&a, 3)? as u16;
        let e = &mut duel_of(c).effects[id.0 as usize];
        e.s_range = s;
        e.o_range = o;
        e.flag[0] &= !crate::effect_constants::EFFECT_FLAG_ABSOLUTE_TARGET;
        empty()
    });
    reg!(lua, table, ctx, "SetAbsoluteRange", |_l, c, a| {
        check_param_count(&a, 4)?;
        let id = self_effect(&a)?;
        let playerid = get_int(&a, 2)? as u8;
        let s = get_int(&a, 3)? as u16;
        let o = get_int(&a, 4)? as u16;
        let e = &mut duel_of(c).effects[id.0 as usize];
        if playerid == 0 {
            e.s_range = s;
            e.o_range = o;
        } else {
            e.s_range = o;
            e.o_range = s;
        }
        e.flag[0] |= crate::effect_constants::EFFECT_FLAG_ABSOLUTE_TARGET;
        empty()
    });
    reg!(lua, table, ctx, "SetCountLimit", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let count = get_int(&a, 2)? as u8;
        if count == 0 {
            return lua_error("The count must not be 0");
        }
        let mut hopt_index = 0u8;
        let code;
        match arg(&a, 3) {
            Some(Value::Table(t)) => {
                code = t.raw_get::<i64>(1)? as u32;
                if code != 0 {
                    if let Ok(v) = t.raw_get::<Value>(2) {
                        if !v.is_nil() {
                            hopt_index = value_to_integer(&v) as u8;
                        }
                    }
                }
            }
            _ => code = get_int_def(&a, 3, 0)? as u32,
        }
        let mut flag = get_int_def(&a, 4, 0)? as u8;
        if flag as u32 & crate::effect_constants::EFFECT_COUNT_CODE_CHAIN != 0 && code == 0 {
            flag |= crate::effect_constants::EFFECT_COUNT_CODE_SINGLE as u8;
        }
        if flag as u32
            & (crate::effect_constants::EFFECT_COUNT_CODE_DUEL
                | crate::effect_constants::EFFECT_COUNT_CODE_CHAIN)
            == (crate::effect_constants::EFFECT_COUNT_CODE_DUEL
                | crate::effect_constants::EFFECT_COUNT_CODE_CHAIN)
        {
            return lua_error("Cannot use EFFECT_COUNT_CODE_DUEL together with EFFECT_COUNT_CODE_CHAIN");
        }
        if flag as u32 & crate::effect_constants::EFFECT_COUNT_CODE_DUEL != 0 && code == 0 {
            return lua_error("EFFECT_COUNT_CODE_DUEL must have an associated code");
        }
        let e = &mut duel_of(c).effects[id.0 as usize];
        e.flag[0] |= crate::effect_constants::EFFECT_FLAG_COUNT_LIMIT;
        e.count_limit = count;
        e.count_limit_max = count;
        e.count_code = code;
        e.count_flag = flag;
        e.count_hopt_index = hopt_index;
        empty()
    });
    reg!(lua, table, ctx, "SetReset", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let mut v = get_int(&a, 2)? as u32;
        let mut count = get_int_def(&a, 3, 0)? as u16;
        if count == 0 {
            count = 1;
        }
        if v & RESET_PHASE != 0 && v & (RESET_SELF_TURN | RESET_OPPO_TURN) == 0 {
            v |= RESET_SELF_TURN | RESET_OPPO_TURN;
        }
        let e = &mut duel_of(c).effects[id.0 as usize];
        e.reset_flag = v;
        e.reset_count = count;
        empty()
    });
    reg!(lua, table, ctx, "SetType", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let mut v = get_int(&a, 2)? as u16;
        if v & 0x0ff0 != 0 {
            v |= crate::effect_constants::EFFECT_TYPE_ACTIONS as u16;
        } else {
            v &= !(crate::effect_constants::EFFECT_TYPE_ACTIONS as u16);
        }
        if v as u32
            & (crate::effect_constants::EFFECT_TYPE_ACTIVATE
                | crate::effect_constants::EFFECT_TYPE_IGNITION
                | crate::effect_constants::EFFECT_TYPE_QUICK_O
                | crate::effect_constants::EFFECT_TYPE_QUICK_F)
            != 0
        {
            v |= crate::effect_constants::EFFECT_TYPE_FIELD as u16;
        }
        let e = &mut duel_of(c).effects[id.0 as usize];
        if v as u32 & crate::effect_constants::EFFECT_TYPE_ACTIVATE != 0 {
            e.range =
                (LOCATION_SZONE | LOCATION_FZONE | LOCATION_HAND) as u16;
        }
        if v as u32 & crate::effect_constants::EFFECT_TYPE_FLIP != 0 {
            e.code = crate::effect_constants::EVENT_FLIP;
            if v as u32 & crate::effect_constants::EFFECT_TYPE_TRIGGER_O == 0 {
                v |= crate::effect_constants::EFFECT_TYPE_TRIGGER_F as u16;
            }
        }
        e.r#type = v;
        empty()
    });
    reg!(lua, table, ctx, "SetProperty", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let v1 = get_int(&a, 2)? as u32;
        let v2 = get_int_def(&a, 3, 0)? as u32;
        let e = &mut duel_of(c).effects[id.0 as usize];
        e.flag[0] = (e.flag[0] & 0x4fu32) | (v1 & !0x4fu32);
        e.flag[1] = v2;
        empty()
    });
    reg!(lua, table, ctx, "SetCategory", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let v = get_int(&a, 2)? as u64;
        duel_of(c).effects[id.0 as usize].category = v;
        empty()
    });
    reg!(lua, table, ctx, "SetLabel", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let mut label = Vec::new();
        for v in a.iter().skip(1) {
            label.push(int_of(v));
        }
        duel_of(c).effects[id.0 as usize].label = label;
        empty()
    });
    reg!(lua, table, ctx, "SetCondition", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let f = match arg(&a, 2) {
            Some(Value::Function(f)) => f.clone(),
            Some(v) => return Err(param_error(2, "Function", v)),
            None => return Err(param_error(2, "Function", &Value::Nil)),
        };
        let mut refs = c.refs.borrow_mut();
        let old = duel_of(c).effects[id.0 as usize].condition;
        if old != 0 {
            refs.release_function_handle(old);
        }
        let new = refs.get_function_handle(_l, &f);
        duel_of(c).effects[id.0 as usize].condition = new;
        empty()
    });
    reg!(lua, table, ctx, "SetTarget", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let f = match arg(&a, 2) {
            Some(Value::Function(f)) => f.clone(),
            Some(v) => return Err(param_error(2, "Function", v)),
            None => return Err(param_error(2, "Function", &Value::Nil)),
        };
        let mut refs = c.refs.borrow_mut();
        let old = duel_of(c).effects[id.0 as usize].target;
        if old != 0 {
            refs.release_function_handle(old);
        }
        let new = refs.get_function_handle(_l, &f);
        duel_of(c).effects[id.0 as usize].target = new;
        empty()
    });
    reg!(lua, table, ctx, "SetCost", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let f = match arg(&a, 2) {
            Some(Value::Function(f)) => f.clone(),
            Some(v) => return Err(param_error(2, "Function", v)),
            None => return Err(param_error(2, "Function", &Value::Nil)),
        };
        let mut refs = c.refs.borrow_mut();
        let old = duel_of(c).effects[id.0 as usize].cost;
        if old != 0 {
            refs.release_function_handle(old);
        }
        let new = refs.get_function_handle(_l, &f);
        duel_of(c).effects[id.0 as usize].cost = new;
        empty()
    });
    reg!(lua, table, ctx, "SetOperation", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let mut refs = c.refs.borrow_mut();
        let old = duel_of(c).effects[id.0 as usize].operation;
        if old != 0 {
            refs.release_function_handle(old);
        }
        duel_of(c).effects[id.0 as usize].operation = 0;
        let findex = match arg(&a, 2) {
            Some(Value::Function(f)) => Some(f.clone()),
            Some(v) if v.is_nil() => None,
            Some(v) => return Err(param_error(2, "Function", v)),
            None => None,
        };
        if let Some(f) = findex {
            let new = refs.get_function_handle(_l, &f);
            duel_of(c).effects[id.0 as usize].operation = new;
        }
        empty()
    });
    reg!(lua, table, ctx, "SetValue", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let mut refs = c.refs.borrow_mut();
        let (old_value, was_func) = {
            let e = &duel_of(c).effects[id.0 as usize];
            (e.value, e.is_flag(crate::effect_constants::EFFECT_FLAG_FUNC_VALUE))
        };
        if old_value != 0 && was_func {
            refs.release_function_handle(old_value);
        }
        let e = &mut duel_of(c).effects[id.0 as usize];
        match arg(&a, 2) {
            Some(Value::Function(f)) => {
                e.value = refs.get_function_handle(_l, f);
                e.flag[0] |= crate::effect_constants::EFFECT_FLAG_FUNC_VALUE;
            }
            Some(Value::Boolean(b)) => {
                e.flag[0] &= !crate::effect_constants::EFFECT_FLAG_FUNC_VALUE;
                e.value = i32::from(*b);
            }
            Some(v) => {
                e.flag[0] &= !crate::effect_constants::EFFECT_FLAG_FUNC_VALUE;
                let value = int_of(v);
                if value > i32::MAX as i64 || value < i32::MIN as i64 {
                    // the C++ wraps out-of-range values into a closure
                    // returning the value; approximated by clamping here
                    // TODO(ops): out-of-range value closure
                    e.value = value.clamp(i32::MIN as i64, i32::MAX as i64) as i32;
                    e.flag[0] |= crate::effect_constants::EFFECT_FLAG_FUNC_VALUE;
                } else {
                    e.value = value as i32;
                }
            }
            None => {
                e.flag[0] &= !crate::effect_constants::EFFECT_FLAG_FUNC_VALUE;
                e.value = 0;
            }
        }
        empty()
    });
    reg!(lua, table, ctx, "GetCode", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = duel_of(c).effects[id.0 as usize].code;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetType", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = duel_of(c).effects[id.0 as usize].r#type;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetRange", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = duel_of(c).effects[id.0 as usize].range;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetProperty", |_l, c, a| {
        let id = self_effect(&a)?;
        let e = &duel_of(c).effects[id.0 as usize];
        multi(vec![
            Value::Integer(e.flag[0] as i64),
            Value::Integer(e.flag[1] as i64),
        ])
    });
    reg!(lua, table, ctx, "GetLabel", |_l, c, a| {
        let id = self_effect(&a)?;
        let label = duel_of(c).effects[id.0 as usize].label.clone();
        if label.is_empty() {
            return multi(vec![Value::Integer(0)]);
        }
        multi(label.into_iter().map(Value::Integer).collect())
    });
    reg!(lua, table, ctx, "GetCategory", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = duel_of(c).effects[id.0 as usize].category;
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetOwner", |_l, c, a| {
        let id = self_effect(&a)?;
        let owner = duel_of(c).effects[id.0 as usize].get_owner();
        if owner.is_some() {
            multi(vec![push_card_value(_l, c, owner)?])
        } else {
            multi(vec![Value::Nil])
        }
    });
    reg!(lua, table, ctx, "GetHandler", |_l, c, a| {
        let id = self_effect(&a)?;
        let handler = duel_of(c).effects[id.0 as usize].get_handler();
        if handler.is_some() {
            multi(vec![push_card_value(_l, c, handler)?])
        } else {
            multi(vec![Value::Nil])
        }
    });
    reg!(lua, table, ctx, "GetOwnerPlayer", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = {
            let e = &duel_of(c).effects[id.0 as usize];
            match e.owner.is_some() {
                true => e.get_owner_player_ex(&duel_of(c).cards[e.owner.0 as usize]),
                false => e.effect_owner,
            }
        };
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetHandlerPlayer", |_l, c, a| {
        let id = self_effect(&a)?;
        let v = {
            let e = &duel_of(c).effects[id.0 as usize];
            match e.get_handler().is_some() {
                true => e.get_handler_player_ex(&duel_of(c).cards[e.get_handler().0 as usize]),
                false => e.effect_owner,
            }
        };
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetCondition", |_l, c, a| {
        let id = self_effect(&a)?;
        let h = duel_of(c).effects[id.0 as usize].condition;
        multi(vec![crate::interpreter::push_function_value(_l, c, h)])
    });
    reg!(lua, table, ctx, "GetTarget", |_l, c, a| {
        let id = self_effect(&a)?;
        let h = duel_of(c).effects[id.0 as usize].target;
        multi(vec![crate::interpreter::push_function_value(_l, c, h)])
    });
    reg!(lua, table, ctx, "GetCost", |_l, c, a| {
        let id = self_effect(&a)?;
        let h = duel_of(c).effects[id.0 as usize].cost;
        multi(vec![crate::interpreter::push_function_value(_l, c, h)])
    });
    reg!(lua, table, ctx, "GetOperation", |_l, c, a| {
        let id = self_effect(&a)?;
        let h = duel_of(c).effects[id.0 as usize].operation;
        multi(vec![crate::interpreter::push_function_value(_l, c, h)])
    });
    reg!(lua, table, ctx, "GetValue", |_l, c, a| {
        let id = self_effect(&a)?;
        let (is_func, value) = {
            let e = &duel_of(c).effects[id.0 as usize];
            (
                e.is_flag(crate::effect_constants::EFFECT_FLAG_FUNC_VALUE),
                e.value,
            )
        };
        if is_func {
            multi(vec![crate::interpreter::push_function_value(_l, c, value)])
        } else {
            multi(vec![Value::Integer(value as i64)])
        }
    });
    reg!(lua, table, ctx, "IsHasType", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let t = get_int(&a, 2)? as u16;
        let v = duel_of(c).effects[id.0 as usize].r#type & t != 0;
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "IsHasProperty", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_effect(&a)?;
        let tflag1 = get_int(&a, 2)? as u32;
        let tflag2 = get_int_def(&a, 3, 0)? as u32;
        let e = &duel_of(c).effects[id.0 as usize];
        let v = e.flag[0] & tflag1 == tflag1 && e.flag[1] & tflag2 == tflag2;
        multi(vec![Value::Boolean(v)])
    });
    let globals = lua.globals();
    globals.raw_set("Effect", table)?;
    Ok(())
}

// ============================================================
// libgroup.cpp (subset)
// ============================================================

/// Port of `void scriptlib::push_group_lib(lua_State*)` + the central
/// `Group.*` function bodies (libgroup.cpp subset).
pub fn push_group_lib(lua: &Lua, ctx: &Rc<EngineCtx>) -> mlua::Result<()> {
    let table = lua.create_table()?;
    reg!(lua, table, ctx, "GetCount", |_l, c, a| {
        let id = self_group(&a)?;
        let v = duel_of(c).groups[id.0 as usize].container.len();
        multi(vec![Value::Integer(v as i64)])
    });
    reg!(lua, table, ctx, "GetFirst", |_l, c, a| {
        let id = self_group(&a)?;
        let first = {
            let g = &mut duel_of(c).groups[id.0 as usize];
            g.is_iterator_dirty = false;
            g.it = g.container.first().copied();
            g.it
        };
        match first {
            Some(cid) => multi(vec![push_card_value(_l, c, cid)?]),
            None => multi(vec![Value::Nil]),
        }
    });
    reg!(lua, table, ctx, "GetNext", |_l, c, a| {
        let id = self_group(&a)?;
        let next = {
            let g = &mut duel_of(c).groups[id.0 as usize];
            if g.is_iterator_dirty {
                return lua_error("Called Group.GetNext without first calling Group.GetFirst");
            }
            match g.it {
                None => None,
                Some(cur) => {
                    g.it = g
                        .container
                        .range((std::ops::Bound::Excluded(cur), std::ops::Bound::Unbounded))
                        .next()
                        .copied();
                    g.it
                }
            }
        };
        match next {
            Some(cid) => multi(vec![push_card_value(_l, c, cid)?]),
            None => multi(vec![Value::Nil]),
        }
    });
    reg!(lua, table, ctx, "IsContains", |_l, c, a| {
        check_param_count(&a, 2)?;
        let id = self_group(&a)?;
        let cid = get_card_forced(&a, 2)?;
        let v = duel_of(c).groups[id.0 as usize].has_card(cid);
        multi(vec![Value::Boolean(v)])
    });
    reg!(lua, table, ctx, "Clear", |_l, c, a| {
        let id = self_group(&a)?;
        let g = &mut duel_of(c).groups[id.0 as usize];
        g.container.clear();
        g.is_iterator_dirty = true;
        empty()
    });
    reg!(lua, table, ctx, "KeepAlive", |_l, _c, a| {
        // the arena keeps every group alive; nothing to do
        let _ = self_group(&a)?;
        empty()
    });
    let globals = lua.globals();
    globals.raw_set("Group", table)?;
    Ok(())
}

// ============================================================
// libdebug.cpp (subset)
// ============================================================

/// Port of `void scriptlib::push_debug_lib(lua_State*)` + the
/// `Debug.Message` / `Debug.CardToStringWrapper` bodies (libdebug.cpp).
pub fn push_debug_lib(lua: &Lua, ctx: &Rc<EngineCtx>) -> mlua::Result<()> {
    let table = lua.create_table()?;
    reg!(lua, table, ctx, "Message", |_l, c, a| {
        let msg = match arg(&a, 1) {
            Some(Value::String(s)) => s.to_str()?.to_string(),
            Some(Value::Integer(i)) => i.to_string(),
            Some(v) => format!("{v:?}"),
            None => String::new(),
        };
        duel_of(c).log(&msg, OcgLogType::FromScript);
        empty()
    });
    reg!(lua, table, ctx, "PrintStacktrace", |_l, _c, _a| {
        // TODO(ops): luaL_traceback is not exposed by mlua
        empty()
    });
    reg!(lua, table, ctx, "CardToStringWrapper", |_l, _c, a| {
        // if Debug.CardToString exists (client utility script), delegate;
        // otherwise fall back to the typename form
        let globals = _l.globals();
        if let Ok(Value::Table(debug)) = globals.get::<Value>("Debug") {
            if let Ok(Value::Function(f)) = debug.raw_get::<Value>("CardToString") {
                if let Some(first) = arg(&a, 1) {
                    let v: Value = f.call(first.clone())?;
                    return multi(vec![v]);
                }
            }
        }
        let kind = arg(&a, 1).map(get_lua_type_name).unwrap_or("nil");
        multi(vec![Value::String(_l.create_string(format!("{kind}: 0x0"))?)])
    });
    let globals = lua.globals();
    globals.raw_set("Debug", table)?;
    Ok(())
}

// the UserDataRef type appears in the borrow helper signatures
#[allow(unused_imports)]
use UserDataRef as _;
