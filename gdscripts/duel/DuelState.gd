# DuelState.gd
# Client-side mirror of the duel board, kept in sync from the parsed
# ocgapi message stream + card queries. The 3D view and the HUD render
# FROM this state; the driver routes every parsed event through here.
#
# Card identity across moves: (controller, location, sequence) always
# identifies exactly one board slot, so MSG_MOVE is a remove+insert on
# that slot. Zones follow the core's semantics:
#   DECK / HAND / GRAVE / REMOVED / EXTRA are compact lists (seq = index)
#   MZONE has 7 slots (5 main + 2 extra-monster) and SZONE 8 slots
#   (5 main + 2 pendulum + 1 field), as fixed arrays with null holes.
class_name DuelState
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")
# state module preloads (bodies split out of this file - the module
# instances live in the STATE MODULES member block below)
const EventApply := preload("res://gdscripts/duel/state/event_apply.gd")
const Queries := preload("res://gdscripts/duel/state/queries.gd")
const PresentationLogSrc := preload("res://gdscripts/duel/state/presentation_log.gd")

## One physical card on the board.
class Card:
																extends RefCounted
																var code: int = 0
																var owner: int = 0
																var con: int = 0
																var loc: int = C.LOCATION_DECK
																var seq: int = 0
																var pos: int = C.POS_FACEDOWN_DEFENSE
																## ROUND 57: the card's VISUAL rank inside the hand - the arrival
																## order key of the hand row's left-to-right solve. The ENGINE's
																## hand `seq` (the array index this mirror keeps faithful for every
																## message lookup) can name a MID-HAND slot for a card that moves
																## INTO the hand, and slotting the row by array order made the new
																## card take an OLD card's place ("it switched places with an old
																## card and that old card moves to most right"). The row now solves
																## by hand_rank instead: every arrival (a draw, a move into the hand
																## from anywhere) takes a FRESH, HIGHEST rank, so the newest card
																## ALWAYS lands at the row's MOST RIGHT slot while old cards keep
																## theirs. -1 = never ranked (lazily assigned in array order).
																var hand_rank: int = -1
																## why the card arrived in its pile (MSG_MOVE reason bitmask;
																## graveyard / banished viewer shows it decoded - see
																## DuelConstants.reason_text)
																var move_reason: int = 0
																## ROUND 31: the card's identity is KNOWN to the viewing side even
																## while it sits in a cover pile (DECK / EXTRA / hidden hand): set
																## when the card was public before the move (a face-up card
																## returned to the deck / extra, a card sent there by a revealed
																## action) or it enters the owner's extra deck (the owner knows
																## their own extra deck content). The pile viewer renders its FACE
																## then - see DuelPileViewer.open_pile.
																var known_face: bool = false
																## the card whose action caused the pile move (sent by the effect
																## OF this card, destroyed in battle AGAINST this card, tributed
																## for the summon of this card, used as material FOR it ...). 0
																## when the game rules sent the card (hand limit ...) or the
																## cause is not trackable from the event stream.
																var cause_code: int = 0
																## live values from queries (keys are QUERY_* names, see decode helpers)
																var live: Dictionary = {}
																## ongoing per-card CLIENT HINT descriptions (CHINT_DESC_ADD
																## values, decoded on display) - the preview shows them appended
																## under the card text
																var hints: Array = []
																## overlay (xyz material) cards when this card is used as material host
																var overlay: Array[Card] = []

																func loc_key() -> String:
																																return "%d/%d/%d" % [con, loc, seq]

																## Face is visible to the given player when they own the card, it is
																## face-up, the core marked it public (queries set live.is_public),
																## or the duel reveals everything (self mode: both sides are the
																## same user, so hiding either hand would only hide it from them).
																func visible_to(player: int, reveal_all := false) -> bool:
																																if reveal_all:
																																																return true
																																if con == player:
																																																return true
																																if (pos & C.POS_FACEUP) != 0:
																																																return true
																																return bool(live.get("is_public", false))

																func copy_ref() -> Dictionary:
																																return {"code": code, "con": con, "loc": loc, "seq": seq, "pos": pos}


# ============================================================
# BOARD
# ============================================================

var local_player := 0
var flags: int = 0
var lp := [8000, 8000]
var turn_player := 0
var turn_count := 0
var phase: int = C.PHASE_DRAW
var winner := -1
var win_reason := -1
var duel_over := false
## ROUND 32: the card whose effect won the duel (an effect win) - the
## finish panel names it ("won by an effect - Exodia the Forbidden One")
var win_cause_code := 0

## Practice duel mode (C.MODE_SINGLE / C.MODE_TAG / C.MODE_SELF).
var mode := C.MODE_SINGLE
## Self mode: both sides are played by the user - every hand shows.
var reveal_all := false
## Tag mode: which of each team's two duelists is ACTIVE right now
## (flips on every MSG_TAG_SWAP; 0 = first duelist, 1 = the partner).
var active_duelist := [0, 0]

var layout := {
																"monster_zones": 5, "spell_zones": 5, "extra_monster_zones": 2,
																"pendulum_zones": 2,
}

# player -> location -> Array (lists) or fixed arrays (zones)
var zones := [{}, {}]
# the chain currently being built / resolved (for the chain overlay)
var chain: Array[Dictionary] = []

# ---------------- PLAYER STATE (avatar popup, round 29) ----------------
# Per-player CLIENT HINTS straight from the engine (MSG_PLAYER_HINT
# PHINT_DESC_ADD / REMOVE - effects with EFFECT_FLAG_CLIENT_HINT +
# PLAYER_TARGET announce ongoing restrictions like "your opponent
# cannot attack"): decodes through the card string tables.
var player_hints := [[], []]

# Per-TURN facts (reset on MSG_NEW_TURN) for the avatar state popup:
# cards drawn, normal summons, special summons, attacks declared.
var turn_draws := [0, 0]
var turn_summons := [0, 0]
var turn_spsummons := [0, 0]
var turn_attacks := [0, 0]
## The card whose effect caused the LAST draw this turn (a draw of 2+
## names it in the avatar popup; 0 = no cause tracked).
var turn_draw_code := 0

# ---------------- CAUSE TRACKING (debug / pile reasons) ----------------
# Context that EXPLAINS pile moves, maintained from the ordered event
# stream: the latest battle's attacker, the latest chain's triggering
# card, and the material/tribute moves still waiting for the summon
# that consumes them (MSG_MOVE(tribute) arrives BEFORE the matching
# MSG_SUMMONING / MSG_SPSUMMONING, so the cause is backfilled).
var _cause_battle_code := 0
var _cause_chain_code := 0
var _cause_pending: Array = []  # [{card: Card}]

## The most recent in-place identity repair applied by _apply_move
## ({} when none) - the engine's MOVE code disagreed with the mirror's
## from-slot object, so the object's code was overwritten with the
## engine's truth. The driver surfaces this to the debug recorder.
var last_identity_repair: Dictionary = {}

# ---------------- STATE MODULES (split out of this file) ----------------
# EVENT APPLICATION lives in gdscripts/duel/state/event_apply.gd and
# QUERY DECODING in gdscripts/duel/state/queries.gd; each module holds a
# `view` back to this DuelState and reaches root members / methods / the
# Card inner class through it. The root keeps one-line delegators for
# the moved entry points (see the delegator sections below) so every
# external caller - driver, debug tools, test harnesses - is untouched.
var event_apply := EventApply.new(self)
var queries := Queries.new(self)
## REBUILD (L1): the PRESENTATION INSTRUCTION LOG - every list-flow
## event emits its exact visual instructions here at APPLY time, built
## by the same code that mutates the state (event_apply), consumed by
## the rebuilt playback (L2/L3, R1 exactly-once).
var presentation_log := PresentationLogSrc.new()


func _init(duel_flags: int = 0, local: int = 0) -> void:
																flags = duel_flags
																local_player = local
																layout = C.layout_for_flags(flags)
																for p in 2:
																																zones[p] = {
																																																C.LOCATION_DECK: [] as Array[Card],
																																																C.LOCATION_HAND: [] as Array[Card],
																																																C.LOCATION_GRAVE: [] as Array[Card],
																																																C.LOCATION_REMOVED: [] as Array[Card],
																																																C.LOCATION_EXTRA: [] as Array[Card],
																																																C.LOCATION_MZONE: _nulls(7),
																																																C.LOCATION_SZONE: _nulls(8),
																																}


static func _nulls(n: int) -> Array:
																var a := []
																a.resize(n)
																a.fill(null)
																return a


# ============================================================
# ACCESS
# ============================================================

func deck_count(p: int) -> int:
																return (zones[p][C.LOCATION_DECK] as Array).size()


func hand(p: int) -> Array:
																return zones[p][C.LOCATION_HAND]


func mzone(p: int) -> Array:
																return zones[p][C.LOCATION_MZONE]


func szone(p: int) -> Array:
																return zones[p][C.LOCATION_SZONE]


func grave(p: int) -> Array:
																return zones[p][C.LOCATION_GRAVE]


func removed(p: int) -> Array:
																return zones[p][C.LOCATION_REMOVED]


func extra(p: int) -> Array:
																return zones[p][C.LOCATION_EXTRA]


# ROUND 65 (the safety net): a PROMPT can reference a slot the mirror does
# not hold - the engine select lists may name overlay-attached or synthetic
# locations (SelectCardCodes writes loc_info{playerid, 0, 0, 0}), and a
# garbage slot must never crash the prompt flow. The lookup is BOUNDS-SAFE:
# an out-of-range controller / sequence answers null (the caller skips the
# ref) - the "Out of bounds get index" class.
func get_card(con: int, loc: int, seq: int) -> Card:
																if con < 0 or con >= zones.size():
																																return null
																var zone = zones[con].get(loc)
																if zone == null:
																																return null
																if seq >= 0 and seq < zone.size():
																																return zone[seq]
																return null


func find_first(loc: int, code: int, from_con: int = -1) -> Card:
																for p in 2:
																																if from_con != -1 and p != from_con:
																																																continue
																																for card in zones[p][loc]:
																																																if card != null and card.code == code:
																																																																return card
																return null


# ============================================================
# ROUND 57: THE HAND'S VISUAL ORDER (the arrival-rank machinery)
# ============================================================
## The engine's hand `seq` stays the mirror's faithful array index
## (every message lookup keys on it), but it can name a MID-HAND slot
## for a card that moves INTO the hand - slotting the ROW by array
## order then put the new card INSIDE the row and pushed an old card
## out to the edge ("it switched places with an old card and that old
## card moves to most right/last index"). The VIEW solves the row by
## hand_rank instead: every arrival takes a fresh HIGHEST rank, so the
## newest card ALWAYS lands at the row's MOST RIGHT slot and old cards
## keep their relative order.
var _hand_rank_next := [0, 0]


## A card just ENTERED player p's hand (a draw, a move in from
## anywhere): the fresh, HIGHEST rank - the most-right arrival slot.
func note_hand_arrival(p: int, card) -> void:
																if p < 0 or p > 1 or card == null:
																								return
																card.hand_rank = int(_hand_rank_next[p])
																_hand_rank_next[p] = int(_hand_rank_next[p]) + 1


## The hand's cards ordered LEFT-TO-RIGHT by arrival rank - the VIEW's
## row order. Never-ranked cards (-1) are lazily ranked IN ARRAY ORDER
## first (a rebuilt hand - tag swap - keeps the array order; a duel
## start's opening draws rank themselves at their own events anyway).
func hand_visual_order(p: int) -> Array:
																var zone: Array = zones[p][C.LOCATION_HAND]
																for c in zone:
																								if c != null and int(c.hand_rank) < 0:
																																note_hand_arrival(p, c)
																var keyed: Array = []
																for i in zone.size():
																								var c = zone[i]
																								if c == null:
																																continue
																								keyed.append({"r": int(c.hand_rank), "i": i, "c": c})
																keyed.sort_custom(func(a, b) -> bool:
																								if int(a["r"]) != int(b["r"]):
																																return int(a["r"]) < int(b["r"])
																								return int(a["i"]) < int(b["i"])
																)
																var out: Array = []
																for k in keyed:
																								out.append(k["c"])
																return out


## The hand array was REORDERED by the engine (MSG_SHUFFLE_HAND) or
## rebuilt (tag swap): the visual order follows the NEW array order -
## fresh ranks, left-to-right, while the counter stays monotonic above
## every rank ever issued so a later arrival is still the newest.
func reorder_hand_ranks(p: int) -> void:
																var zone: Array = zones[p][C.LOCATION_HAND]
																var base := int(_hand_rank_next[p])
																for i in zone.size():
																								var c = zone[i]
																								if c == null:
																																continue
																								c.hand_rank = base + i
																_hand_rank_next[p] = base + zone.size()


# ============================================================
# BOARD MUTATION (used by the driver when feeding decks)
# ============================================================

## Pushes a deck/extra card for a player before the duel starts
## (mirrors OCG_DuelNewCard).
func seed_deck_card(p: int, code: int, to_extra: bool) -> void:
																var card := Card.new()
																card.code = code
																card.owner = p
																card.con = p
																card.loc = C.LOCATION_EXTRA if to_extra else C.LOCATION_DECK
																card.seq = (zones[p][card.loc] as Array).size()
																# ROUND 32: NO per-card known_face on extra-deck seeds anymore -
																# "the owner knows their own extra deck" is a VIEWER rule keyed
																# on the current PERSPECTIVE (duel_scene._open_pile_viewer), not a
																# card property: marking seeds at seed time leaked the extra
																# deck's faces to the OTHER side's viewer (round 31's report:
																# A's extra deck visible to BOTH players while B's own extra
																# stayed covered for B itself).
																(zones[p][card.loc] as Array).append(card)



## Pre-start placement into ANY zone (puzzle mode): fixed zones fill the
## given slot, pile locations append. Mirrors OCG_DuelNewCard's
## (team, duelist=0, code, con, loc, seq, pos) placement.
func seed_zone_card(p: int, code: int, loc: int, seq: int, pos: int) -> void:
																var card := Card.new()
																card.code = code
																card.owner = p
																card.con = p
																card.loc = loc
																card.pos = pos
																if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
																																var zone: Array = zones[p][loc]
																																while zone.size() <= seq:
																																																zone.append(null)
																																card.seq = seq
																																zone[seq] = card
																else:
																																card.seq = (zones[p][loc] as Array).size()
																																(zones[p][loc] as Array).append(card)

# ============================================================
# EVENT APPLICATION (bodies: gdscripts/duel/state/event_apply.gd)
# one-line delegators - the driver, debug tools and the test harnesses
# keep calling these on the DuelState exactly as before the split
# ============================================================

## Applies one parsed event to the board (body: StateEventApply.apply_event).
func apply_event(e: Dictionary) -> Array:
																return event_apply.apply_event(e)


## Rebuilds a deck mirror from the engine's code list
## (body: StateEventApply.rebuild_deck_from_codes).
func rebuild_deck_from_codes(p: int, codes: Array) -> void:
																return event_apply.rebuild_deck_from_codes(p, codes)


## Zone self-heal from the engine's slot decode
## (body: StateEventApply.resync_zone_from_engine).
func resync_zone_from_engine(p: int, loc: int, infos: Array) -> void:
																return event_apply.resync_zone_from_engine(p, loc, infos)


# ============================================================
# QUERY DECODING (bodies: gdscripts/duel/state/queries.gd)
# buffers straight from OcgDuel - static decoders forwarded 1:1
# ============================================================

## Decodes one card query block (body: StateQueries.decode_card_block).
static func decode_card_block(buf: PackedByteArray, start: int = 0) -> Dictionary:
																return Queries.decode_card_block(buf, start)


## Decodes a location query (body: StateQueries.decode_location).
static func decode_location(buf: PackedByteArray) -> Array:
																return Queries.decode_location(buf)
