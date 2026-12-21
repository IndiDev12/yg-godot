# anim/primitives.gd
# REBUILD (docs/animation-rebuild-spec.md, rev 2, rule A1) - THE LIST
# MOTION PRIMITIVES and the ONE message->primitive mapping table.
#
# Exactly FOUR primitives may touch list membership or order:
#   REMOVE-FLIGHT     - a card leaves a list/zone (hand out; to deck /
#                       grave / field / banish / overlay)
#   INSERT-FLIGHT     - a card enters a list/zone (draw, add to hand,
#                       return to deck top/bottom, summon from hand)
#   IN-ROW REORDER    - a member changes slot within the hand
#   PILE SHUFFLE      - a privacy-respecting pile animation (deck
#                       wiggle; hand gather-hold-deal / local glide)
#
# Everything else visual is a PRESENTATION EFFECT - flip, reveal,
# activation, summon, attack, destruction, camera, VFX: an
# independently tracked effect (the director registers it like any
# animation) that NEVER mutates list membership or order and only
# gates the sequence when its R6 classification says BLOCKING.
#
# This file is the ONE mapping table: every engine message maps to
# 0..n primitives + 0..n effects through HERE - no event player may
# invent its own motion family (A9).
class_name DuelAnimPrimitives
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

# ---- the four list-motion primitives (A1) ----
const PR_REMOVE_FLIGHT := &"remove_flight"
const PR_INSERT_FLIGHT := &"insert_flight"
const PR_ROW_REORDER := &"row_reorder"
const PR_PILE_SHUFFLE := &"pile_shuffle"

# ---- presentation effects (A1's second category - never list ops) ----
const FX_FLIP := &"fx_flip"
const FX_REVEAL := &"fx_reveal"
const FX_ACTIVATION := &"fx_activation"
const FX_SUMMON := &"fx_summon"
const FX_ATTACK := &"fx_attack"
const FX_BATTLE := &"fx_battle"
const FX_DESTRUCTION := &"fx_destruction"
const FX_CAMERA := &"fx_camera"
const FX_VFX := &"fx_vfx"
const FX_BANNER := &"fx_banner"

# ---- R6: does the effect hold the sequence? ----
const BLOCKING := &"blocking"
const NONBLOCKING := &"nonblocking"
const CONFIGURABLE := &"configurable"

# ---- the message -> (primitives, effects, blocking) table ----
# primitives: which list motions the message produces; effects: the
# presentation effects that ride it; blocking: R6's classification of
# the event's OWN presentation (the barrier + beat policy consumer).
const TABLE := {
        C.MSG_DRAW: {"primitives": [PR_INSERT_FLIGHT], "effects": [FX_FLIP],
                        "blocking": BLOCKING},
        C.MSG_MOVE: {"primitives": [PR_REMOVE_FLIGHT, PR_INSERT_FLIGHT],
                        "effects": [FX_DESTRUCTION], "blocking": BLOCKING},
        C.MSG_SHUFFLE_DECK: {"primitives": [PR_PILE_SHUFFLE], "effects": [],
                        "blocking": BLOCKING},
        C.MSG_SHUFFLE_HAND: {"primitives": [PR_PILE_SHUFFLE, PR_ROW_REORDER],
                        "effects": [], "blocking": BLOCKING},
        C.MSG_SHUFFLE_EXTRA: {"primitives": [PR_PILE_SHUFFLE], "effects": [],
                        "blocking": BLOCKING},
        C.MSG_CONFIRM_CARDS: {"primitives": [], "effects": [FX_REVEAL],
                        "blocking": BLOCKING},
        C.MSG_POS_CHANGE: {"primitives": [], "effects": [FX_FLIP],
                        "blocking": BLOCKING},
        C.MSG_SET: {"primitives": [], "effects": [FX_FLIP], "blocking": BLOCKING},
        C.MSG_SUMMONING: {"primitives": [], "effects": [FX_SUMMON],
                        "blocking": BLOCKING},
        C.MSG_SPSUMMONING: {"primitives": [], "effects": [FX_SUMMON],
                        "blocking": BLOCKING},
        C.MSG_FLIPSUMMONING: {"primitives": [], "effects": [FX_SUMMON, FX_FLIP],
                        "blocking": BLOCKING},
        C.MSG_CHAINING: {"primitives": [], "effects": [FX_ACTIVATION],
                        "blocking": BLOCKING},
        C.MSG_ATTACK: {"primitives": [], "effects": [FX_ATTACK],
                        "blocking": BLOCKING},
        C.MSG_BATTLE: {"primitives": [], "effects": [FX_BATTLE, FX_VFX],
                        "blocking": BLOCKING},
        C.MSG_NEW_TURN: {"primitives": [], "effects": [FX_BANNER, FX_CAMERA],
                        "blocking": NONBLOCKING},
        C.MSG_NEW_PHASE: {"primitives": [], "effects": [FX_BANNER],
                        "blocking": NONBLOCKING},
}


## The primitive set one message produces ([] when the message is not
## a list-flow event).
static func primitives_for(msg_id: int) -> Array:
        var entry: Dictionary = TABLE.get(msg_id, {})
        return entry.get("primitives", [])


## R6: is the message's own presentation BLOCKING (holds the sequence
## through the barrier + a reading beat)?
static func is_blocking(msg_id: int) -> bool:
        var entry: Dictionary = TABLE.get(msg_id, {})
        var b: StringName = entry.get("blocking", BLOCKING)
        return b != NONBLOCKING


## Q5 (DECIDED, spec section 12): a MSG_SHUFFLE_HAND for the LOCAL
## side (its hand is already face-up to the viewer) plays the LIGHT
## REORDER GLIDE - the engine's exact permutation, glided, never a
## full gather+deal (a full resort of a face-up hand reads as the
## spurious client shuffle of D4). The OPPONENT side keeps the full
## privacy choreography (SH4). `local_player` is the duel's
## perspective side; in self mode (reveal_all) BOTH sides read as
## local (every hand is face-up).
static func hand_shuffle_uses_glide(player: int, local_player: int,
                reveal_all: bool) -> bool:
        if reveal_all:
                return true
        return player == local_player
