//! # ocgapi-rust
//!
//! A faithful Rust port of the **ygopro-core** duel engine (the EDOPro
//! "ocgapi", OCG API v11) — <https://github.com/edo9300/ygopro-core>.
//!
//! ## Porting philosophy
//!
//! * **1:1 module mirror**: every C++ source file maps to one Rust module
//!   (`ocgapi.cpp` -> [`ocgapi`], `duel.cpp` -> [`duel`], `field.cpp` ->
//!   [`field`], `card.cpp` -> [`card`], ...). Wire formats, message ids,
//!   query buffers and byte layouts are preserved exactly so a client
//!   written against the C core works against this one unchanged.
//! * **Memory safety**: no raw pointers. Cards / effects / groups live in
//!   arena `Vec`s inside [`duel::Duel`] and reference each other through
//!   the newtyped indexes [`card::CardId`], [`effect::EffectId`],
//!   [`group::GroupId`]; all cross-links are ids, all access goes through
//!   bounds-checked lookups — use-after-free and dangling-pointer classes
//!   of bugs are impossible by construction.
//! * **Constants fidelity**: [`ocgapi_constants`] and [`effect_constants`]
//!   are auto-generated from the C headers by `tools/convert_consts.py`
//!   (795 constants, resolved and range-typed), so they can never drift.
//!
//! ## Current port status
//!
//! Fully ported: RNG (Xoshiro256\*\*), bit utils, progressive buffer,
//! the complete OCG C ABI (`OCG_*`), the duel struct (message queue,
//! data cache, callbacks, response storage), card/state/effect/group
//! data models, the field (zone lists, add/remove/get/useable checks,
//! shuffles), the full query layer and the scriptless engine pipeline
//! (startup, initial draws, turn/phase machine, idle/battle prompts).
//!
//! Behind the `scripts` feature: the Lua 5.4 interpreter
//! (`interpreter.cpp` + `lua_obj.h` -> [`interpreter`]) and the
//! scriptlib spine (`scriptlib.cpp` + the central `libduel`/`libcard`/
//! `libeffect`/`libgroup`/`libdebug` bodies -> [`scriptlib`]) — card
//! scripts load by the `c<code>.lua` pattern, `initial_effect` registers
//! effects, and the `Duel.*`/`Card.*`/`Effect.*`/`Group.*` functions
//! dispatch into the engine. The default build stays scriptless-green.
//!
//! Remaining: the rest of scriptlib, the operation units and the chain
//! solver — see `PORTING_STATUS.md` for the file-by-file tracker.

#![allow(non_snake_case)]
#![allow(non_upper_case_globals)]
#![allow(clippy::too_many_arguments)]
#![allow(clippy::manual_range_contains)]

pub mod bit;
pub mod card;
pub mod common;
pub mod duel;
pub mod effect;
pub mod effect_constants;
pub mod field;
pub mod group;
#[cfg(feature = "scripts")]
pub mod interpreter;
pub mod msg;
pub mod ocgapi;
pub mod ocgapi_constants;
pub mod processor;
pub mod progressive_buffer;
pub mod rng;
#[cfg(feature = "scripts")]
pub mod scriptlib;
pub mod types;

pub use card::{Card, CardData, CardId, CardState, LocInfo};
pub use duel::Duel;
pub use effect::{Effect, EffectId};
pub use field::Field;
pub use group::{Group, GroupId};
pub use ocgapi_constants::*;
pub use types::*;
