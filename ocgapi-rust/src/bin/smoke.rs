//! Smoke run: build a 40-card scriptless MR5 duel, print the first
//! message stream (hex ids), answer the idle prompt, show the next turn.
//!
//! Run: `cargo run --release --bin smoke`

use ::ocgapi::ocgapi_constants::*;
use ::ocgapi::processor::ProcessorUnit;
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

fn main() {
    let options = OcgDuelOptions {
        seed: [11, 22, 33, 44],
        flags: DUEL_MODE_MR5 as u64,
        ..Default::default()
    };
    let mut duel = Duel::new(
        options,
        Box::new(card_db),
        Box::new(|_| None),
        Box::new(|_m, _t| {}),
    );
    for p in 0..2u8 {
        for i in 0..40u32 {
            let code = 100_000 + p as u32 * 1000 + i;
            let cid = duel.new_card(code);
            duel.field_add_card(p, cid, LOCATION_DECK as u8, 0, false);
        }
    }
    println!("ocgapi-rust smoke — MR5, 40 + 40 cards, seed 11/22/33/44");
    println!(
        "deck counts: {} / {}",
        duel.query_count(0, LOCATION_DECK),
        duel.query_count(1, LOCATION_DECK)
    );

    // OCG_StartDuel
    duel.game_field
        .core_units_sub_mut()
        .push_back(ProcessorUnit::Startup { step: 0 });

    let mut turn = 0u8;
    let mut answered = 0usize;
    for step in 0..64 {
        let status = duel.process();
        let buff = duel.buff.clone();
        let mut p = 0usize;
        let mut ids: Vec<u8> = Vec::new();
        while p + 4 <= buff.len() {
            let size = u32::from_le_bytes(buff[p..p + 4].try_into().unwrap()) as usize;
            p += 4;
            ids.push(buff[p]);
            p += size;
        }
        println!("process[{:02}] status={:?} packets={:?}", step, status, ids);
        if status == OcgDuelStatus::Awaiting {
            // prompt answers: idle -> to-battle (6) from turn 2 (turn 1
            // cannot battle without DUEL_ATTACK_FIRST_TURN - MR5 rule),
            // battle -> to-main2 (2), everything else -> to-end (7)
            let cmd: i32 = if ids.contains(&(MSG_SELECT_IDLECMD as u8)) {
                if turn >= 2 && answered <= 1 { 6 } else { 7 }
            } else if ids.contains(&(MSG_SELECT_BATTLECMD as u8)) {
                2
            } else {
                7
            };
            duel.set_response(&cmd.to_le_bytes());
            answered += 1;
        }
        for id in &ids {
            if *id == MSG_NEW_TURN as u8 {
                turn = turn.wrapping_add(1);
                println!("        -> turn {}", turn);
            }
        }
        if turn >= 3 {
            println!("three full turns completed — engine loop verified");
            break;
        }
    }
    println!(
        "final counts p0: deck={} hand={} | p1: deck={} hand={}",
        duel.query_count(0, LOCATION_DECK),
        duel.query_count(0, LOCATION_HAND),
        duel.query_count(1, LOCATION_DECK),
        duel.query_count(1, LOCATION_HAND)
    );
}
