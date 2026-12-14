//! Port of `group.h` — a live set of cards shared between the engine
//! and scripts. The C++ object carries a lua ref handle; here it is an
//! arena slot plus the ref handle the future interpreter will own.

use std::collections::BTreeSet;

use crate::card::CardId;

/// Arena handle of a group (index into `Duel::groups`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Default)]
pub struct GroupId(pub u32);

impl GroupId {
    
    pub const NONE: GroupId = GroupId(u32::MAX);
}

/// Port of `class group : lua_obj_helper<LuaParam::GROUP>`.
#[derive(Debug, Clone, Default)]
pub struct Group {
    /// `card_set container` — ordered by CardId (the C++ set is ordered
    /// by `card_sort` which compares `cardid`).
    pub container: BTreeSet<CardId>,
    /// `lua_obj` ref handles (interpreter port).
    pub ref_handle: i32,
    pub weak_ref_handle: i32,
    pub ref_count: i32,
    /// `bool is_readonly`.
    pub is_readonly: bool,
    /// `bool is_iterator_dirty`.
    pub is_iterator_dirty: bool,
    /// `card_set::iterator it` — the Group.GetFirst/GetNext cursor,
    /// encoded as the last card handed out (`None` == at end / not begun).
    pub it: Option<CardId>,
}

impl Group {
    pub fn new() -> Self {
        Self {
            is_iterator_dirty: true,
            ..Default::default()
        }
    }

    pub fn from_card(pcard: CardId) -> Self {
        Self {
            container: BTreeSet::from([pcard]),
            is_iterator_dirty: true,
            ..Default::default()
        }
    }

    pub fn from_cards(cset: BTreeSet<CardId>) -> Self {
        Self {
            container: cset,
            is_iterator_dirty: true,
            ..Default::default()
        }
    }

    /// `group::has_card`.
    pub fn has_card(&self, c: CardId) -> bool {
        self.container.contains(&c)
    }
}
