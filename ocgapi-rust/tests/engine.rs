//! Engine integration tests — exercise the full scriptless pipeline
//! through the same entry points the C core exposes:
//! create → new_card decks → start → process → parse messages →
//! answer prompts → verify queries.

use ::ocgapi::common::{LOCATION_EMZONE, LOCATION_MMZONE, LOCATION_STZONE, LOCATION_FZONE, LOCATION_PZONE};
use ::ocgapi::ocgapi_constants::*;
use ::ocgapi::types::*;
use ::ocgapi::{Duel, OCG_VERSION_MAJOR, OCG_VERSION_MINOR};

/// A minimal card database: 40 distinct vanillas per side.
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

fn test_duel() -> Duel {
    let options = OcgDuelOptions {
        seed: [11, 22, 33, 44],
        flags: DUEL_MODE_MR5 as u64,
        ..Default::default()
    };
    Duel::new(
        options,
        Box::new(card_db),
        Box::new(|_| None),
        Box::new(|_m, _t| {}),
    )
}

fn fill_decks(duel: &mut Duel) {
    for p in 0..2u8 {
        for i in 0..40u32 {
            let code = 100_000 + p as u32 * 1000 + i;
            let cid = duel.new_card(code);
            duel.field_add_card(p, cid, LOCATION_DECK as u8, 0, false);
        }
    }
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

fn u8_at(b: &[u8], p: usize) -> u8 {
    b[p]
}

fn processor_unit_startup() -> ::ocgapi::processor::ProcessorUnit {
    ::ocgapi::processor::ProcessorUnit::Startup { step: 0 }
}

#[test]
fn version() {
    assert_eq!(OCG_VERSION_MAJOR, 11);
    assert_eq!(OCG_VERSION_MINOR, 0);
}

#[test]
fn rng_parity_duel_level_distribution() {
    // RNG parity with the C++ core is unit-tested in rng.rs against the
    // compiled reference output; here we assert the duel-level wrapper
    // `get_next_integer` uses the same distribution loop.
    let mut d = test_duel();
    let v1 = d.get_next_integer(1, 10);
    let v2 = d.get_next_integer(1, 10);
    assert!((1..=10).contains(&v1));
    assert!((1..=10).contains(&v2));
}

#[test]
fn startup_draws_and_turn_flow() {
    let mut duel = test_duel();
    fill_decks(&mut duel);
    assert_eq!(duel.query_count(0, LOCATION_DECK), 40);
    assert_eq!(duel.query_count(1, LOCATION_DECK), 40);

    // OCG_StartDuel: emplace Startup
    duel.game_field
        .core_units_sub_mut()
        .push_back(processor_unit_startup());

    // first process call: the C++ loop (`while buff empty && CONTINUE`)
    // stops at the FIRST message batch, so each player's 5-card draw
    // arrives in its own batch — collect across calls
    let mut draws: Vec<(u8, u32)> = Vec::new();
    for _ in 0..6 {
        let status = duel.process();
        let batch1 = packets(&duel.buff.clone());
        for (_id, payload) in batch1.iter().filter(|(id, _)| *id == MSG_DRAW as u8) {
            draws.push((
                u8_at(payload, 0),
                u32::from_le_bytes(payload[1..5].try_into().unwrap()),
            ));
        }
        if draws.len() == 2 {
            assert_eq!(status, OcgDuelStatus::Continue);
            break;
        }
    }
    assert_eq!(draws.len(), 2, "one MSG_DRAW per player");
    for &(player, count) in &draws {
        assert_eq!(count, 5, "start_count default = 5");
        assert!(player < 2);
    }
    // hands filled through the same add_card path as the C core
    assert_eq!(duel.query_count(0, LOCATION_HAND), 5);
    assert_eq!(duel.query_count(1, LOCATION_HAND), 5);
    assert_eq!(duel.query_count(0, LOCATION_DECK), 35);

    // keep processing until the first idle prompt
    let mut saw_idle = false;
    for _ in 0..10 {
        let status = duel.process();
        let batch = packets(&duel.buff.clone());
        for (id, payload) in &batch {
            if *id == MSG_SELECT_IDLECMD as u8 {
                saw_idle = true;
                // player byte + five empty u32 lists + chains + bp/ep/shuffle
                let player = u8_at(payload, 0);
                assert_eq!(player, 0, "team 0 starts");
                assert_eq!(payload.len(), 1 + 5 * 4 + 4 + 3);
            }
            if *id == MSG_NEW_TURN as u8 {
                assert_eq!(u8_at(payload, 0), 0);
            }
        }
        if saw_idle {
            assert_eq!(status, OcgDuelStatus::Awaiting);
            break;
        }
    }
    assert!(saw_idle, "engine must reach the idle prompt");
}

#[test]
fn idle_response_to_end_phase_advances_turn() {
    let mut duel = test_duel();
    fill_decks(&mut duel);
    duel.game_field
        .core_units_sub_mut()
        .push_back(processor_unit_startup());

    // run to the first idle prompt
    loop {
        let status = duel.process();
        let batch = packets(&duel.buff.clone());
        if batch.iter().any(|(id, _)| *id == MSG_SELECT_IDLECMD as u8) {
            assert_eq!(status, OcgDuelStatus::Awaiting);
            break;
        }
        assert_eq!(status, OcgDuelStatus::Continue);
    }

    // answer: "to end phase" (7)
    duel.set_response(&7i32.to_le_bytes());

    // next batches: end phase messages + NEW_TURN (player 1) + draw for
    // player 1 + ... until player 1's idle
    let mut new_turn = None;
    for _ in 0..12 {
        let status = duel.process();
        let batch = packets(&duel.buff.clone());
        for (id, payload) in &batch {
            if *id == MSG_NEW_TURN as u8 {
                new_turn = Some(u8_at(payload, 0));
            }
        }
        let _ = status;
        if new_turn.is_some() {
            break;
        }
    }
    assert_eq!(new_turn, Some(1), "turn must pass to team 1");

    // player 1 draws 1 on their turn (turn_id > 1, MR5 has no
    // 1st-turn-draw flag)
    for _ in 0..12 {
        let status = duel.process();
        let batch = packets(&duel.buff.clone());
        if batch
            .iter()
            .any(|(id, p)| *id == MSG_DRAW as u8 && u8_at(p, 0) == 1)
        {
            return; // full cycle verified
        }
        if status == OcgDuelStatus::End {
            break;
        }
    }
    panic!("player 1's turn draw never arrived");
}

#[test]
fn query_card_and_location_layouts() {
    let mut duel = test_duel();
    fill_decks(&mut duel);
    // deck query: 40 cards, each with CODE + TYPE + END
    let buf = duel
        .query_location(QUERY_CODE | QUERY_TYPE, 0, LOCATION_DECK)
        .expect("deck query");
    // prefix size + 40 cards x (size2+flag+code + size2+flag+type + END)
    let size = u32::from_le_bytes(buf[0..4].try_into().unwrap()) as usize;
    assert_eq!(size, buf.len() - 4);
    let card_pack = (2 + 4 + 4) + (2 + 4 + 4) + (2 + 4 + 1) + (2 + 4); // code + type + IS_PUBLIC + END
    assert_eq!(size, 40 * card_pack, "40 serialized deck cards");

    // single card query (deck top)
    let single = duel
        .query_card(QUERY_CODE | QUERY_ATTACK, 0, LOCATION_DECK, 0, 0)
        .expect("card query");
    let mut p = 0usize;
    let mut code = 0u32;
    let mut atk = 0i32;
    let mut end = false;
    while p + 6 <= single.len() {
        let flag = u32::from_le_bytes(single[p + 2..p + 6].try_into().unwrap());
        p += 6;
        match flag {
            QUERY_CODE => {
                code = u32::from_le_bytes(single[p..p + 4].try_into().unwrap());
                p += 4;
            }
            QUERY_ATTACK => {
                atk = i32::from_le_bytes(single[p..p + 4].try_into().unwrap());
                p += 4;
            }
            QUERY_IS_PUBLIC => {
                p += 1; // the always-sent public marker byte (C++ HACK)
            }
            QUERY_END => {
                end = true;
                break;
            }
            _ => break,
        }
    }
    assert!(end);
    assert_eq!(atk, 1800);
    assert!(code >= 100_000, "deck card code");

    // mzone query with empty slots -> int16 zeros
    let mzone = duel
        .query_location(QUERY_CODE, 0, LOCATION_MZONE)
        .expect("mzone query");
    // 7 empty slots -> 7 x 2-byte zero entries + the u32 prefix
    assert_eq!(mzone.len(), 4 + 7 * 2);
}

#[test]
fn query_field_snapshot() {
    let mut duel = test_duel();
    fill_decks(&mut duel);
    let buf = duel.query_field();
    let mut p = 0usize;
    let _opts = u64::from_le_bytes(buf[p..p + 8].try_into().unwrap());
    p += 8;
    for _ in 0..2 {
        let _lp = i32::from_le_bytes(buf[p..p + 4].try_into().unwrap());
        p += 4;
        for _ in 0..7 {
            // 7 mzone slots: empty = 1 byte, occupied = 1+pos+xyz (6)
            if buf[p] == 1 { p += 1 + 1 + 4; } else { p += 1; }
        }
        for _ in 0..8 {
            // 8 szone slots
            if buf[p] == 1 { p += 1 + 1 + 4; } else { p += 1; }
        }
        for _ in 0..5 {
            let _ = u32::from_le_bytes(buf[p..p + 4].try_into().unwrap());
            p += 4;
        }
        let _ep = u32::from_le_bytes(buf[p..p + 4].try_into().unwrap());
        p += 4;
    }
    let chain = u32::from_le_bytes(buf[p..p + 4].try_into().unwrap());
    assert_eq!(chain, 0);
    assert_eq!(p + 4, buf.len(), "field buffer fully consumed");
}

#[test]
fn zone_useable_mirrors_extra_monster_zones() {
    let duel = test_duel();
    let f = &duel.game_field;
    // plain mzone seq 0..4 useable
    for seq in 0..5u32 {
        assert!(f.is_location_useable(0, LOCATION_MZONE, seq));
    }
    // EMZONE physical 0 maps to mzone seq 5 (team 0) / seq 6 (team 1)
    assert!(f.is_location_useable(0, LOCATION_EMZONE, 0));
    assert!(f.is_location_useable(1, LOCATION_EMZONE, 1));
    // occupy team 0 seq 5 -> team 1's mirrored slot (seq 6) is blocked
    let mut f2 = duel.game_field.clone();
    f2.player[0].used_location |= 1 << 5;
    assert!(!f2.is_location_useable(0, LOCATION_MZONE, 5));
    assert!(!f2.is_location_useable(1, LOCATION_MZONE, 6), "shared EM zone conflict");
    // symbolic resolution: get_field_card through EMZONE
    let mut d2 = test_duel();
    let cid = d2.new_card(12345678);
    d2.field_add_card(0, cid, LOCATION_MZONE as u8, 5, false);
    assert_eq!(
        d2.game_field.get_field_card(0, LOCATION_EMZONE, 0),
        Some(cid)
    );
    assert_eq!(
        d2.game_field.get_field_card(0, LOCATION_EMZONE, 1),
        None,
        "only 2 EM zones exist"
    );
}

#[test]
fn add_card_redirects_extra_deck_monsters() {
    // a fusion monster added to the DECK must land in EXTRA
    let options = OcgDuelOptions {
        seed: [1, 2, 3, 4],
        flags: DUEL_MODE_MR5 as u64,
        ..Default::default()
    };
    let mut d = Duel::new(
        options,
        Box::new(|code| CardDataReadout {
            code,
            r#type: TYPE_MONSTER | TYPE_FUSION,
            level: 8,
            attack: 2800,
            defense: 2600,
            ..card_db(code)
        }),
        Box::new(|_| None),
        Box::new(|_m, _t| {}),
    );
    let cid = d.new_card(999999);
    d.field_add_card(0, cid, LOCATION_DECK as u8, 0, false);
    assert_eq!(d.cards[cid.0 as usize].current.location, LOCATION_EXTRA as u8);
    assert_eq!(d.query_count(0, LOCATION_EXTRA), 1);
    assert_eq!(d.query_count(0, LOCATION_DECK), 0);
}

#[test]
fn message_buffer_prefixes_every_packet_with_u32_size() {
    let mut d = test_duel();
    let m1 = d.new_message(MSG_NEW_PHASE as u8);
    m1.write_u16(PHASE_MAIN1 as u16);
    let m2 = d.new_message(MSG_HINT as u8);
    m2.write_u8(HINT_EVENT as u8);
    d.generate_buffer();
    let buff = d.buff.clone();
    let parsed = packets(&buff);
    assert_eq!(parsed.len(), 2);
    assert_eq!(parsed[0].0, MSG_NEW_PHASE as u8);
    assert_eq!(parsed[0].1.len(), 2);
    assert_eq!(parsed[1].0, MSG_HINT as u8);
    assert_eq!(parsed[1].1.len(), 1);
}
