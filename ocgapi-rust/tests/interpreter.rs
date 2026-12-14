//! Interpreter + scriptlib integration tests (`scripts` feature).
//!
//! These exercise the full script lifecycle the C++ core runs: the
//! interpreter boots with the `Duel`/`Card`/`Effect`/`Group`/`Debug`
//! tables, card scripts load by the `c<code>.lua` name pattern,
//! `initial_effect` registers effects through the Lua API, and the
//! scriptlib functions dispatch back into the engine (verified through
//! the `MSG_HINT` messages the scripts emit).
#![cfg(feature = "scripts")]

use std::collections::HashMap;

use ::ocgapi::card::CardId;
use ::ocgapi::ocgapi_constants::*;
use ::ocgapi::types::*;
use ::ocgapi::Duel;

fn card_db(code: u32) -> CardDataReadout {
    CardDataReadout {
        code,
        alias: 0,
        setcodes: vec![0x1014, 0],
        r#type: TYPE_MONSTER | TYPE_NORMAL,
        level: 4,
        attribute: ATTRIBUTE_EARTH,
        race: RACE_WARRIOR as u64,
        attack: 1800,
        defense: 1500,
        lscale: 0,
        rscale: 0,
        link_marker: 0,
    }
}

fn options() -> OcgDuelOptions {
    OcgDuelOptions {
        seed: [11, 22, 33, 44],
        flags: DUEL_MODE_MR5 as u64,
        ..Default::default()
    }
}

fn scripted_duel(scripts: HashMap<String, String>) -> Duel {
    Duel::new_with_scripts(
        options(),
        Box::new(card_db),
        Box::new(move |name: &str| scripts.get(name).map(|s| s.as_bytes().to_vec())),
        Box::new(|_m, _t| {}),
    )
    .expect("interpreter creation must succeed")
}

/// Parse a raw message buffer into (id, payload) packets.
fn packets(buff: &[u8]) -> Vec<(u8, Vec<u8>)> {
    let mut out = Vec::new();
    let mut p = 0usize;
    while p + 4 <= buff.len() {
        let size = u32::from_le_bytes(buff[p..p + 4].try_into().unwrap()) as usize;
        p += 4;
        if p + size > buff.len() {
            break;
        }
        out.push((buff[p], buff[p + 1..p + size].to_vec()));
        p += size;
    }
    out
}

/// Every MSG_HINT (HINT_NUMBER) description emitted so far, in order.
fn hint_numbers(duel: &mut Duel) -> Vec<u64> {
    duel.generate_buffer();
    packets(&duel.buff.clone())
        .into_iter()
        .filter(|(id, _)| *id == MSG_HINT as u8)
        .filter_map(|(_, payload)| {
            if payload[0] == HINT_NUMBER as u8 {
                Some(u64::from_le_bytes(payload[2..10].try_into().unwrap()))
            } else {
                None
            }
        })
        .collect()
}

/// Seed one face-up attack monster into a player's mzone.
fn seed_monster(duel: &mut Duel, playerid: u8, seq: u8) -> CardId {
    let cid = duel.new_card(100_000 + u32::from(playerid) * 1000 + u32::from(seq));
    duel.field_add_card(playerid, cid, LOCATION_MZONE as u8, seq, false);
    duel.cards[cid.0 as usize].current.position = POS_FACEUP_ATTACK;
    duel.cards[cid.0 as usize].set_status(STATUS_PROC_COMPLETE, true);
    cid
}

#[test]
fn interpreter_creation_and_lib_tables() {
    let mut duel = scripted_duel(HashMap::new());
    // the base + string/table/math libs are open, the dangerous ones nil'd
    let ok = duel.load_script(
        "probe.lua",
        br#"
assert(type(Duel) == "table", "Duel lib missing")
assert(type(Card) == "table", "Card lib missing")
assert(type(Effect) == "table", "Effect lib missing")
assert(type(Group) == "table", "Group lib missing")
assert(type(Debug) == "table", "Debug lib missing")
assert(collectgarbage == nil, "collectgarbage must be nil")
assert(dofile == nil, "dofile must be nil")
assert(loadfile == nil, "loadfile must be nil")
Duel.EnableGlobalFlag(1)
Duel.Hint(9, 0, 4242)
"#,
    );
    assert!(ok, "the probe chunk must load and run");
    assert_eq!(hint_numbers(&mut duel), vec![4242]);
}

#[test]
fn broken_script_reports_failure() {
    let mut duel = scripted_duel(HashMap::new());
    let ok = duel.load_script("bad.lua", b"this is not lua");
    assert!(!ok, "a syntax error must fail the load");
}

#[test]
fn inline_card_script_registers_effect_via_initial_effect() {
    const CODE: u32 = 111222333u32;
    let mut scripts = HashMap::new();
    scripts.insert(
        format!("c{CODE}.lua"),
        r#"
function c111222333.initial_effect(c)
    Duel.EnableGlobalFlag(1)
    local e = Effect.CreateEffect(c)
    e:SetType(0x1)              -- EFFECT_TYPE_SINGLE
    e:SetCode(0x64)             -- EFFECT_UPDATE_ATTACK
    e:SetValue(500)
    c:RegisterEffect(e)
    Duel.Hint(9, 0, 777)
end
"#
        .to_string(),
    );
    let mut duel = scripted_duel(scripts);
    let cid = duel.new_card(CODE);
    // the effect landed in the card's single-effect container
    let card = &duel.cards[cid.0 as usize];
    assert_eq!(card.single_effect.len(), 1);
    let entry = card.single_effect[0];
    assert_eq!(entry.code, ::ocgapi::effect_constants::EFFECT_UPDATE_ATTACK);
    let effect = &duel.effects[entry.effect.0 as usize];
    assert_eq!(effect.value, 500);
    assert_eq!(effect.r#type, ::ocgapi::effect_constants::EFFECT_TYPE_SINGLE as u16);
    assert_eq!(effect.handler, cid);
    assert_eq!(effect.owner, cid);
    // registered during STATUS_INITIALIZING -> INITIAL flag
    assert!(effect.is_flag(::ocgapi::effect_constants::EFFECT_FLAG_INITIAL));
    // the initial_effect call happened exactly once
    assert_eq!(hint_numbers(&mut duel), vec![777]);
}

#[test]
fn card_script_by_alias_window() {
    // the alias is within code+10 -> the alias script is used
    let mut scripts = HashMap::new();
    scripts.insert(
        "c500000009.lua".to_string(),
        r#"
function c500000009.initial_effect(c)
    Duel.Hint(9, 0, 99)
end
"#
        .to_string(),
    );
    let mut duel = Duel::new_with_scripts(
        options(),
        Box::new(|code| CardDataReadout {
            alias: 500_000_009,
            ..card_db(code)
        }),
        Box::new(move |name: &str| scripts.get(name).map(|s| s.as_bytes().to_vec())),
        Box::new(|_m, _t| {}),
    )
    .unwrap();
    let _cid = duel.new_card(500_000_015);
    assert_eq!(hint_numbers(&mut duel), vec![99]);
}

#[test]
fn scriptlib_location_count_round_trip() {
    let mut duel = scripted_duel(HashMap::new());
    seed_monster(&mut duel, 0, 0);
    seed_monster(&mut duel, 0, 1);
    let ok = duel.load_script(
        "counts.lua",
        br#"
local count = Duel.GetLocationCount(0, 0x4)      -- LOCATION_MZONE
Duel.Hint(9, 0, count)
Duel.Hint(9, 1, Duel.GetMZoneCount(0))
Duel.Hint(9, 0, Duel.GetLocationCount(0, 0x8))   -- LOCATION_SZONE (empty)
Duel.Hint(9, 1, Duel.GetLP(1))
"#,
    );
    assert!(ok);
    // 5 mzone slots - 2 occupied = 3; szone untouched = 5; LP default 8000
    assert_eq!(hint_numbers(&mut duel), vec![3, 3, 5, 8000]);
}

#[test]
fn scriptlib_get_mzone_count_excludes_card() {
    let mut duel = scripted_duel(HashMap::new());
    let excluded = seed_monster(&mut duel, 0, 0);
    seed_monster(&mut duel, 0, 1);
    let code = duel.cards[excluded.0 as usize].data.code;
    let ok = duel.load_script(
        "mzone.lua",
        &format!(
            r#"
local c = Duel.GetFieldCard(0, 0x4, 0)
assert(c ~= nil, "GetFieldCard must find the seeded monster")
assert(c:IsCode({code}), "IsCode must match the card code")
assert(c:IsControler(0) and c:IsOnField() and c:IsFaceup() and c:IsAttackPos())
assert(c:GetLocation() == 0x4 and c:GetSequence() == 0)
assert(c:GetLevel() == 4 and c:GetAttack() == 1800 and c:GetDefense() == 1500)
assert(c:GetRace() == {race} and c:GetAttribute() == {attr})
-- excluding the first card frees its zone: 5 - 1 occupied = 4
Duel.Hint(9, 0, Duel.GetMZoneCount(0, c))
-- excluding through a group built by GetFieldGroup
local g = Duel.GetFieldGroup(0, 0x4, 0x4)
Duel.Hint(9, 1, Duel.GetMZoneCount(0, g))
"#,
            race = RACE_WARRIOR as u64,
            attr = ATTRIBUTE_EARTH,
        )
        .into_bytes(),
    );
    assert!(ok);
    // excluding the first card frees its zone: 5 - 1 occupied = 4;
    // excluding the group containing BOTH monsters frees both: 5 - 0 = 5
    assert_eq!(hint_numbers(&mut duel), vec![4, 5]);
}

#[test]
fn scriptlib_match_callback_round_trip() {
    let mut duel = scripted_duel(HashMap::new());
    seed_monster(&mut duel, 0, 0); // 1800
    seed_monster(&mut duel, 0, 1); // 1800
    let low = duel.new_card(100_999);
    duel.field_add_card(1, low, LOCATION_MZONE as u8, 0, false);
    duel.cards[low.0 as usize].current.position = POS_FACEUP_ATTACK;
    // lower the attack of the third monster through its data (1400)
    duel.cards[low.0 as usize].data.attack = 1400;
    let ok = duel.load_script(
        "match.lua",
        br#"
-- Match callback: filters run back in Lua per card
local g = Duel.GetMatchingGroup(function(c)
    return c:IsAttackPos() and c:GetAttack() >= 1500
end, 0, 0x4, 0x4, nil)
Duel.Hint(9, 0, g:GetCount())
Duel.Hint(9, 1, Duel.GetMatchingGroupCount(function(c)
    return c:GetAttack() < 1500
end, 0, 0x4, 0x4, nil))
local first = Duel.GetFirstMatchingCard(function(c) return c:GetAttack() == 1800 end, 0, 0x4, 0x4, nil)
Duel.Hint(9, 0, first and first:GetAttack() or 0)
-- exception argument skips one card
local g2 = Duel.GetMatchingGroup(function(c) return true end, 0, 0x4, 0x4, Duel.GetFieldCard(0, 0x4, 0))
Duel.Hint(9, 1, g2:GetCount())
-- group iteration through the userdata cursor
local n, c2 = 0, g:GetFirst()
while c2 do
    n = n + 1
    c2 = g:GetNext()
end
Duel.Hint(9, 0, n)
Duel.Hint(9, 1, g:IsContains(Duel.GetFieldCard(0, 0x4, 0)) and 1 or 0)
"#,
    );
    assert!(ok);
    // 2 monsters >= 1500 across both fields; 1 below; first match 1800;
    // exception leaves 2 of 3; iteration 2; contains 1
    assert_eq!(hint_numbers(&mut duel), vec![2, 1, 1800, 2, 2, 1]);
}

#[test]
fn scriptlib_register_flag_effect_round_trip() {
    let mut duel = scripted_duel(HashMap::new());
    let ok = duel.load_script(
        "flag.lua",
        br#"
local e = Duel.RegisterFlagEffect(0, 54321, 0x40000000, 0, 1)
Duel.Hint(9, 0, Duel.GetFlagEffect(0, 54321))
local found = Duel.IsPlayerAffectedByEffect(0, 0x10000000 + 54321)
Duel.Hint(9, 1, found and 1 or 0)
-- player 1 is not targeted (s_range = 1, self only)
Duel.Hint(9, 0, Duel.GetFlagEffect(1, 54321))
"#,
    );
    assert!(ok);
    assert_eq!(hint_numbers(&mut duel), vec![1, 1, 0]);
    // the effect lives in the field's aura container
    let aura = &duel.game_field.effects.aura_effect;
    assert_eq!(aura.len(), 1);
    assert_eq!(aura[0].code, 0x10000000 | 54321);
}

#[test]
fn scriptlib_hint_message_bytes() {
    let mut duel = scripted_duel(HashMap::new());
    let ok = duel.load_script(
        "hint.lua",
        br#"
Duel.Hint(0x9, 1, 0xDEADBEEF)
-- HINT_OPSELECTED flips the player
Duel.Hint(0x4, 0, 123)
"#,
    );
    assert!(ok);
    duel.generate_buffer();
    let hints: Vec<(u8, u8, u64)> = packets(&duel.buff.clone())
        .into_iter()
        .filter(|(id, _)| *id == MSG_HINT as u8)
        .map(|(_, payload)| {
            (
                payload[0],
                payload[1],
                u64::from_le_bytes(payload[2..10].try_into().unwrap()),
            )
        })
        .collect();
    assert_eq!(hints[0], (0x9, 1, 0xDEADBEEF));
    assert_eq!(hints[1], (0x4, 1, 123), "OPSELECTED flips player 0 -> 1");
}

#[test]
fn effect_function_handles_round_trip() {
    let mut duel = scripted_duel(HashMap::new());
    let ok = duel.load_script(
        "eff.lua",
        br#"
local e = Effect.GlobalEffect()
e:SetType(0x2)              -- EFFECT_TYPE_FIELD
e:SetCode(12345)
e:SetCondition(function() return true end)
Duel.Hint(9, 0, e:GetCode())
Duel.Hint(9, 1, e:GetCondition() ~= nil and 1 or 0)
Duel.Hint(9, 0, e:IsHasType(0x2) and 1 or 0)
Duel.Hint(9, 1, e:GetOwnerPlayer())
local e2 = Effect.GlobalEffect()
e2:SetValue(300)
Duel.Hint(9, 0, e2:GetValue())
e2:SetLabel(7, 8)
Duel.Hint(9, 1, e2:GetLabel())
"#,
    );
    assert!(ok);
    // GetLabel returns multiple values; Hint takes the first (7)
    assert_eq!(hint_numbers(&mut duel), vec![12345, 1, 1, 0, 300, 7]);
    // the condition handle was stored
    let has_condition = duel.effects.iter().any(|e| e.condition != 0);
    assert!(has_condition);
}

#[test]
fn script_error_in_card_script_is_logged_not_fatal() {
    let logs: std::rc::Rc<std::cell::RefCell<Vec<String>>> = Default::default();
    let mut scripts = HashMap::new();
    scripts.insert(
        "c777.lua".to_string(),
        r#"
function c777.initial_effect(c)
    error("boom")
end
"#
        .to_string(),
    );
    let logs_sink = logs.clone();
    let mut duel = Duel::new_with_scripts(
        options(),
        Box::new(card_db),
        Box::new(move |name: &str| scripts.get(name).map(|s| s.as_bytes().to_vec())),
        Box::new(move |m: &str, _t| logs_sink.borrow_mut().push(m.to_string())),
    )
    .unwrap();
    let cid = duel.new_card(777);
    // the card exists despite the failing script
    assert_eq!(duel.cards[cid.0 as usize].data.code, 777);
    assert!(
        logs.borrow().iter().any(|l| l.contains("boom")),
        "the error must reach the log handler, got {:?}",
        logs.borrow()
    );
}
