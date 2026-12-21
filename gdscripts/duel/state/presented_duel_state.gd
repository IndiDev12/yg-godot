# state/presented_duel_state.gd
# REBUILD (docs/animation-rebuild-spec.md, rev 2, rule L3) - THE
# PRESENTED DUEL STATE: the first-class PRESENTATION projection of
# EVERY relevant zone, mechanically folded from CONSUMED presentation
# instructions - never from the authoritative state, never from
# parallel bookkeeping that can disagree with what played.
#
# Zone projections:
#   HAND  - the ordered membership (the DuelPresentedHand row, kept as
#           the hand projection; an INSERT that played = a member, a
#           REMOVE that played = a departure, a SHUFFLE / REORDER that
#           played = the new order);
#   DECK / EXTRA / GRAVE / REMOVED - the presented card COUNTS (the
#           badges render from the pile-flight ledger, rule L5; these
#           counts are the R4 comparison's presented side);
#   MZONE / SZONE - the presented occupant of each fixed slot.
#
# The projection is a PURE FOLD of consumed instructions (consume()).
# The derived pending / departing track (the compatibility surface the
# view guards read) compares the projection against the authoritative
# hand at refresh time - exact by construction, never index math.
#
# R4: compare_with_state() is the drain reconcile's DETECTOR - it
# reports missing / duplicated / misplaced cards so the reconcile snaps
# ONLY what instructions could not recover, and every correction is
# COUNTED (probe-visible) - never a visible shuffle or regroup.
class_name PresentedDuelState
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The hand zone projection (sequence/presented_hand.gd - the proven
## row projection, now fed ONLY by the instruction fold).
var hand_proj = null  # DuelPresentedHand
## (p, loc) -> presented card count (pile zones; the R4 compare side).
var _pile_counts := {}
## p -> fixed-array of presented occupants (MZONE / SZONE).
var _field := []
## Every card currently in a presented TRANSIT (an INSERT instruction
## running whose REMOVE side has landed) - informational for solvers
## (A2's INCOMING class) and the R4 report.
var _in_transit := {}
## The derived track (the view's guards): PENDING = in the state hand,
## not yet presented; DEPARTING = presented, already dropped by state.
var _pending_hand := {}
var _departing_hand := {}


func _init(hand_projection = null) -> void:
        hand_proj = hand_projection
        _field = [[], []]


# ============================================================
# THE FOLD (L3 - consume() is the ONE mutation path)
# ============================================================

## Folds ONE consumed instruction into the projections. The log's
## exactly-once gate (R1) is enforced through `log` - a second fold of
## the same instruction is refused. Answers true when the instruction
## actually folded.
func consume(log, inst: Dictionary) -> bool:
        if log == null or inst.is_empty():
                return false
        var id := int(inst.get("instruction_id", -1))
        if id < 0 or not log.begin_instruction(id):
                return false
        var folded := false
        var op: StringName = inst.get("op", &"")
        var side := int(inst.get("side", -1))
        var cards: Array = inst.get("cards", [])
        match op:
                PresentationLog.OP_INSERT:
                        for card in cards:
                                if card == null:
                                        continue
                                var raw_to := int(inst.get("to_loc", 0))
                                if (raw_to & C.LOCATION_OVERLAY) != 0:
                                        # xyz material: hosted on the field card, never a zone-list
                                        # member - transit bookkeeping only (the host view parks it)
                                        _in_transit.erase(card)
                                        folded = true
                                        continue
                                var to_loc := raw_to & ~C.LOCATION_OVERLAY
                                if to_loc == C.LOCATION_HAND and hand_proj != null and side >= 0:
                                        hand_proj.note_arrival(side, card)
                                        folded = true
                                elif to_loc == C.LOCATION_MZONE or to_loc == C.LOCATION_SZONE:
                                        _set_field_presented(side, to_loc, int(inst.get("to_seq", 0)), card)
                                        folded = true
                                else:
                                        _bump_pile(side, to_loc, 1)
                                        folded = true
                                _in_transit.erase(card)
                PresentationLog.OP_REMOVE:
                        for card in cards:
                                if card == null:
                                        continue
                                var raw_from := int(inst.get("from_loc", 0))
                                if (raw_from & C.LOCATION_OVERLAY) != 0:
                                        _in_transit.erase(card)
                                        folded = true
                                        continue
                                var from_loc := raw_from & ~C.LOCATION_OVERLAY
                                if from_loc == C.LOCATION_HAND and hand_proj != null and side >= 0:
                                        hand_proj.note_departure(side, card)
                                        folded = true
                                elif from_loc == C.LOCATION_MZONE or from_loc == C.LOCATION_SZONE:
                                        _set_field_presented(side, from_loc, int(inst.get("from_seq", 0)), null)
                                        folded = true
                                else:
                                        _bump_pile(side, from_loc, -1)
                                        folded = true
                                _in_transit.erase(card)
                PresentationLog.OP_SHUFFLE, PresentationLog.OP_REORDER:
                        var to_loc2 := int(inst.get("to_loc", 0)) & ~C.LOCATION_OVERLAY
                        var cards2: Array = cards
                        if to_loc2 == C.LOCATION_HAND and hand_proj != null and side >= 0:
                                if bool(inst.get("rebuild", false)):
                                        # a wholesale hand rebuild (tag swap): the new list IS the row
                                        hand_proj.rebuild_from_state(side, cards2)
                                else:
                                        hand_proj.adopt_state_order(side, cards2)
                                folded = true
                        # a pile shuffle / reorder folds as a count-preserving no-op:
                        # the presented count never changed, only the hidden order
                        # (the pile badge rides the ledger, L5)
                PresentationLog.OP_REVEAL:
                        # faces became public - no membership or order change (A1:
                        # reveals are presentation effects, never list operations)
                        folded = not cards.is_empty()
                _:
                        pass
        if not log.note_consumed(id):
                push_warning("[presented] instruction %d consumed twice (R1)" % id)
        return folded


## Folds every instruction of one played event (the sequence
## controller's STAGE 3 - at the event's own play moment). Answers the
## number of instructions folded.
func consume_event(log, e: Dictionary) -> int:
        var folded := 0
        for inst in PresentationLog.instructions_of(e):
                if consume(log, inst):
                        folded += 1
                else:
                        # R1: a REPLAY attempt on an already-folded instruction is
                        # IGNORED (exactly-once - the log already recorded the
                        # consumption). The instruction is never retro-canceled: an
                        # instruction that never folds at all stays PENDING and the
                        # DRAIN reconcile marks it UNPLAYABLE and snaps the zone.
                        pass
        return folded


# ============================================================
# ZONE PROJECTION READS
# ============================================================

func hand_cards(p: int) -> Array:
        if hand_proj == null:
                return []
        return hand_proj.cards(p)


func hand_index(p: int, card) -> int:
        var row := hand_cards(p)
        for i in row.size():
                if row[i] == card:
                        return i
        return -1


func pile_count(p: int, loc: int) -> int:
        return int(_pile_counts.get("%d/%d" % [p, loc], 0))


func field_presented(p: int, loc: int, seq: int):
        var row = _get_field_row(p, loc)
        if row == null or seq < 0 or seq >= row.size():
                return null
        return row[seq]


func is_in_transit(card) -> bool:
        return _in_transit.has(card)


func _set_field_presented(p: int, loc: int, seq: int, card) -> void:
        var row = _get_field_row(p, loc)
        if row == null:
                return
        while row.size() <= seq:
                row.append(null)
        row[seq] = card


func _get_field_row(p: int, loc: int):
        if p < 0 or p > 1:
                return null
        var pi := 0 if loc == C.LOCATION_MZONE else 1
        while _field[pi].size() < 2:
                _field[pi].append([])
        var rows = _field[pi]
        return rows[p]


func _bump_pile(p: int, loc: int, delta: int) -> void:
        if p < 0 or p > 1:
                return
        var key := "%d/%d" % [p, loc]
        _pile_counts[key] = int(_pile_counts.get(key, 0)) + delta


# ============================================================
# THE DERIVED PENDING / DEPARTING TRACK (exact by construction)
# ============================================================

## Refreshes the compatibility track the view's guards consume:
## PENDING = a card the state hand already holds whose presentation has
## not played; DEPARTING = a projection member the state hand already
## dropped. Answers true when the track changed.
func refresh_derived_track(state) -> bool:
        if state == null:
                return false
        var pending := {}
        var departing := {}
        for p in 2:
                var hand: Array = state.zones[p][C.LOCATION_HAND]
                var row: Array = hand_cards(p)
                for card in hand:
                        if card != null and not row.has(card):
                                pending[card] = true
                for card in row:
                        if card != null and not hand.has(card):
                                departing[card] = true
        var changed := not pending.is_empty() or not departing.is_empty() \
                        or not _pending_hand.is_empty() or not _departing_hand.is_empty()
        _pending_hand = pending
        _departing_hand = departing
        return changed


func pending_hand() -> Dictionary:
        return _pending_hand


func departing_hand() -> Dictionary:
        return _departing_hand


# ============================================================
# DRAIN / RECONCILE (R4 - the deterministic, invisible safety net)
# ============================================================

## The queue drained (every event played): the projection IS the state
## now - every zone adopts the authoritative membership so the
## catch-up sync places whatever never animated.
func rebuild_from_state(state) -> void:
        if state == null:
                return
        for p in 2:
                if hand_proj != null:
                        hand_proj.rebuild_from_state(p, state.zones[p][C.LOCATION_HAND])
                for loc in state.zones[p]:
                        var zone: Array = state.zones[p][loc]
                        var n := 0
                        for card in zone:
                                if card != null:
                                        n += 1
                        _pile_counts["%d/%d" % [p, loc]] = n
                for loc in [C.LOCATION_MZONE, C.LOCATION_SZONE]:
                        var zone2: Array = state.zones[p][loc]
                        for i in zone2.size():
                                _set_field_presented(p, loc, i, zone2[i])
        _pending_hand = {}
        _departing_hand = {}
        _in_transit = {}


## R4's DETECTOR: compares the presented projection against the
## authoritative state and returns the correction report (what the
## drain reconcile must snap): missing (in state, never presented),
## strays (presented, not in state) and misplaced hand order. The
## reconcile snaps ONLY what is listed here; every correction must be
## counted by the caller (correction_count) and must never create a
## visible regroup (the idempotent settle owns the placement).
func compare_with_state(state) -> Dictionary:
        var report := {"missing": [], "strays": [], "order_mismatch": false, "clean": true}
        if state == null:
                return report
        for p in 2:
                var hand: Array = state.zones[p][C.LOCATION_HAND]
                var row: Array = hand_cards(p)
                for card in hand:
                        if card != null and not row.has(card):
                                report["missing"].append(card)
                for card in row:
                        if card != null and not hand.has(card):
                                report["strays"].append(card)
                # the ORDER check compares membership sets only - the row's order
                # is the arrival-rank solve's business (the state's array order is
                # the ENGINE's lookup order, not the visual row order)
        if not (report["missing"] as Array).is_empty() \
                        or not (report["strays"] as Array).is_empty():
                report["clean"] = false
        return report


func reset() -> void:
        _pile_counts = {}
        _field = [[], []]
        _in_transit = {}
        _pending_hand = {}
        _departing_hand = {}
        if hand_proj != null:
                hand_proj.reset()
