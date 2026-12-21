# tests/animation_rebuild_check.gd
# REBUILD VERIFICATION (docs/animation-rebuild-spec.md rev 2, V4) - the
# TEMPORAL-CORRECTNESS logic suite, run headless by the iron-rule gate
# (all_scripts_check.gd runs it after the compile pass; no engine, no
# scene tree - the pure instruction / fold / scheduling logic):
#
#   L1  instruction emission - exact objects, monotonic ids, statuses
#   V4  identity round-trip - the SAME Card object leaves and returns
#   R1  exactly-once consumption / terminal completion
#   R5  batch partition invariance - the instruction stream is a
#       function of the EVENT stream only, never of the batch grouping
#   L3  the PresentedDuelState fold - membership, order, derived track
#   R4  the drain detector - missing / stray reporting
#   A7  instant equivalence - COMPLETED and SNAPPED produce the same
#       terminal projection
#   A1  the message -> primitive mapping table + the Q5 glide decision
class_name AnimationRebuildCheck
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")


static func run() -> Array[String]:
        var fails: Array[String] = []
        _t_instruction_emission(fails)
        _t_identity_roundtrip(fails)
        _t_exactly_once(fails)
        _t_batch_partition_invariance(fails)
        _t_presented_fold(fails)
        _t_drain_detector(fails)
        _t_instant_equivalence(fails)
        _t_primitive_map(fails)
        return fails


# ============================================================
# fixtures
# ============================================================

## A fresh state: 5 seeded deck cards (codes 1000-1004), a 3-card hand
## (codes 2000-2002).
static func _mk_state() -> DuelState:
        var st := DuelState.new(0, 0)
        for i in 5:
                st.seed_deck_card(0, 1000 + i, false)
        for i in 3:
                st.seed_zone_card(0, 2000 + i, C.LOCATION_HAND, i, C.POS_FACEUP_ATTACK)
        return st


static func _ev_move_hand_to_deck(seq_to: int, code: int) -> Dictionary:
        return {
                "id": C.MSG_MOVE, "name": "move", "code": code, "reason": C.REASON_EFFECT,
                "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": C.POS_FACEUP_ATTACK},
                "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": seq_to, "pos": C.POS_FACEDOWN_ATTACK},
        }


static func _ev_shuffle_deck() -> Dictionary:
        return {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}


static func _ev_draw(code: int) -> Dictionary:
        return {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": [{"code": code, "pos": C.POS_FACEUP_ATTACK}]}


static func _ev_phase() -> Dictionary:
        return {"id": C.MSG_NEW_PHASE, "name": "new_phase", "phase": C.PHASE_MAIN1}


# ============================================================
# L1 + V4: emission + the identity round-trip
# ============================================================

static func _t_instruction_emission(fails: Array[String]) -> void:
        var st := _mk_state()
        var mv := _ev_move_hand_to_deck(5, 2000)
        var sh := _ev_shuffle_deck()
        var dr := _ev_draw(2000)
        st.apply_event(mv)
        st.apply_event(sh)
        st.apply_event(dr)
        var log := st.presentation_log
        var all := log.all_instructions()
        # the MOVE emits REMOVE + INSERT; the SHUFFLE emits SHUFFLE; the DRAW
        # emits REMOVE + INSERT - 5 instructions total, ids 1..5 monotonic
        if all.size() != 5:
                fails.append("L1: expected 5 instructions, got %d" % all.size())
                return
        for i in all.size():
                if int(all[i]["instruction_id"]) != i + 1:
                        fails.append("L1: instruction ids not monotonic at %d" % i)
        if log.instructions_of(mv).size() != 2 \
                        or log.instructions_of(sh).size() != 1 \
                        or log.instructions_of(dr).size() != 2:
                fails.append("L1: per-event instruction counts wrong (move/shuffle/draw)")
                return
        var ops := []
        for inst in all:
                ops.append(inst["op"])
        if ops != [PresentationLog.OP_REMOVE, PresentationLog.OP_INSERT,
                        PresentationLog.OP_SHUFFLE, PresentationLog.OP_REMOVE,
                        PresentationLog.OP_INSERT]:
                fails.append("L1: op sequence wrong: %s" % str(ops))
        # statuses all PENDING before playback; stream indexes monotonic 0,0,1,2,2
        for inst in all:
                if inst["status"] != PresentationLog.ST_PENDING:
                        fails.append("L1: fresh instruction not PENDING")
                        break
        var idxs := [int(mv["_stream_index"]), int(sh["_stream_index"]), int(dr["_stream_index"])]
        if idxs != [0, 1, 2]:
                fails.append("R5: stream indexes not monotonic: %s" % str(idxs))
        # the MOVE's instructions carry the EXACT hand object
        var hand_obj = mv["_moved_card"]
        if hand_obj == null or log.instructions_of(mv)[0]["cards"][0] != hand_obj:
                fails.append("L1: the move's REMOVE instruction lost the exact object")


static func _t_identity_roundtrip(fails: Array[String]) -> void:
        var st := _mk_state()
        var mv := _ev_move_hand_to_deck(5, 2000)
        var sh := _ev_shuffle_deck()
        var dr := _ev_draw(2000)
        st.apply_event(mv)
        st.apply_event(sh)
        st.apply_event(dr)
        # V4's IDENTITY ROUND-TRIP: the SAME Card object that left the hand
        # is the one the draw brings back (S2's literal semantics end to end)
        var leaver = mv["_moved_card"]
        var tagged: Array = dr.get("_cards", [])
        if leaver == null or tagged.is_empty() or tagged[0] != leaver:
                fails.append("V4: identity round-trip broken (the drawn object is not the leaver)")
        # the hand list holds it and the deck list does not
        if not (st.zones[0][C.LOCATION_HAND] as Array).has(leaver):
                fails.append("V4: the returned card is not in the hand list")
        if (st.zones[0][C.LOCATION_DECK] as Array).has(leaver):
                fails.append("V4: the returned card is still in the deck list")
        # the instruction log agrees: the DRAW's INSERT names the same object
        var draw_ins := st.presentation_log.instructions_of(dr)
        var insert_inst: Dictionary = draw_ins[1]
        if insert_inst["op"] != PresentationLog.OP_INSERT or insert_inst["cards"][0] != leaver:
                fails.append("V4: the draw's INSERT instruction lost the identity")


# ============================================================
# R1: exactly-once consumption
# ============================================================

static func _t_exactly_once(fails: Array[String]) -> void:
        var st := _mk_state()
        var dr := _ev_draw(1000)  # draw a card the deck holds
        st.apply_event(dr)
        var log := st.presentation_log
        var presented := PresentedDuelState.new(DuelPresentedHand.new())
        var folded := presented.consume_event(log, dr)
        if folded != 2:
                fails.append("R1: the draw should fold 2 instructions, folded %d" % folded)
        # a SECOND consumption of the same event is refused wholesale
        var again := presented.consume_event(log, dr)
        if again != 0:
                fails.append("R1: double consumption allowed (%d instructions re-folded)" % again)
        if log.consumed_count != 2:
                fails.append("R1: consumed_count wrong after replay: %d" % log.consumed_count)
        # terminal completion is exactly-once
        var ids := []
        for inst in log.instructions_of(dr):
                ids.append(int(inst["instruction_id"]))
        if not log.complete_instruction(ids[0], PresentationLog.RESULT_COMPLETED):
                fails.append("R1: first terminal completion refused")
        if log.complete_instruction(ids[0], PresentationLog.RESULT_COMPLETED):
                fails.append("R1: DOUBLE terminal completion allowed")
        if log.terminal_count != 1:
                fails.append("R1: terminal_count wrong: %d" % log.terminal_count)


# ============================================================
# R5: batch partition invariance
# ============================================================

static func _t_batch_partition_invariance(fails: Array[String]) -> void:
        # the SAME logical event stream, two "batchings": one with phase
        # banners interleaved, one without - the LIST-FLOW instruction
        # stream must be equivalent (ops, sides, locs, object identity)
        var st_a := _mk_state()
        for e in [_ev_phase(), _ev_move_hand_to_deck(5, 2000), _ev_phase(),
                        _ev_shuffle_deck(), _ev_phase(), _ev_draw(2000), _ev_phase()]:
                st_a.apply_event(e)
        var st_b := _mk_state()
        for e in [_ev_move_hand_to_deck(5, 2000), _ev_shuffle_deck(), _ev_draw(2000)]:
                st_b.apply_event(e)
        var sig := func(log) -> Array:
                var out: Array = []
                for inst in log.all_instructions():
                        if int(inst["source_event_id"]) == C.MSG_NEW_PHASE:
                                continue
                        var card = null
                        # SH3: a pile shuffle's internal order is the client's RANDOM
                        # stand-in (the true permutation is unknowable) - it is never
                        # semantically load-bearing, so the invariance signature
                        # compares the shuffle's CARD COUNT, never its order
                        if inst["op"] == PresentationLog.OP_SHUFFLE \
                                        or inst["op"] == PresentationLog.OP_REORDER:
                                card = (inst["cards"] as Array).size()
                        elif not (inst["cards"] as Array).is_empty():
                                card = int(inst["cards"][0].code)
                        out.append([inst["op"], int(inst["side"]),
                                        int(inst["from_loc"]), int(inst["to_loc"]), card])
                return out
        var a: Array = sig.call(st_a.presentation_log)
        var b: Array = sig.call(st_b.presentation_log)
        if a != b:
                fails.append("R5: instruction stream differs across batch partitionings:\nA=%s\nB=%s" % [str(a), str(b)])
        # final hand membership identical
        var ha := st_a.zones[0][C.LOCATION_HAND] as Array
        var hb := st_b.zones[0][C.LOCATION_HAND] as Array
        if ha.size() != hb.size():
                fails.append("R5: final hand sizes differ across partitionings")
                return
        for i in ha.size():
                if ha[i].code != hb[i].code:
                        fails.append("R5: final hand order differs across partitionings")
                        break


# ============================================================
# L3: the fold
# ============================================================

static func _t_presented_fold(fails: Array[String]) -> void:
        var st := _mk_state()
        var presented := PresentedDuelState.new(DuelPresentedHand.new())
        var log := st.presentation_log
        var hand: Array = st.zones[0][C.LOCATION_HAND]
        var card_a = hand[0]
        var card_b = hand[1]
        var card_c = hand[2]
        # present the seeded hand one arrival at a time (their own events)
        for card in [card_a, card_b, card_c]:
                var ev := {"id": 0, "name": "fixture"}
                log.emit(ev, log.OP_INSERT, [card], 0, C.LOCATION_DECK, 0,
                                C.LOCATION_HAND, 0)
                presented.consume_event(log, ev)
        if (presented.hand_cards(0) as Array).size() != 3:
                fails.append("L3: the fold did not adopt the three arrivals")
        # a hand shuffle adopts the engine's NEW order (SH2's silent fold)
        var new_order := [card_c, card_a, card_b]
        var ev_sh := {"id": 0, "name": "fixture"}
        log.emit(ev_sh, log.OP_SHUFFLE, new_order.duplicate(), 0,
                        C.LOCATION_HAND, 0, C.LOCATION_HAND, 0)
        presented.consume_event(log, ev_sh)
        var row: Array = presented.hand_cards(0)
        if row.size() != 3 or row[0] != card_c or row[1] != card_a or row[2] != card_b:
                fails.append("L3: the shuffle fold did not adopt the engine order")
        # a departure drops its member only
        var ev_out := {"id": 0, "name": "fixture"}
        log.emit(ev_out, log.OP_REMOVE, [card_a], 0, C.LOCATION_HAND, 1,
                        C.LOCATION_GRAVE, 0)
        (st.zones[0][C.LOCATION_HAND] as Array).erase(card_a)
        presented.consume_event(log, ev_out)
        row = presented.hand_cards(0)
        if row.size() != 2 or row.has(card_a):
                fails.append("L3: the departure fold did not drop the member")
        # the derived track compares the two models exactly
        presented.refresh_derived_track(st)
        if not presented.pending_hand().is_empty():
                fails.append("L3: pending set should be empty (state hand fully presented)")
        if not presented.departing_hand().is_empty():
                fails.append("L3: departing set should be empty (the leaver folded)")
        # drain rebuild adopts the authoritative membership
        presented.rebuild_from_state(st)
        if (presented.hand_cards(0) as Array).size() != (st.zones[0][C.LOCATION_HAND] as Array).size():
                fails.append("L3: the drain rebuild lost members")


# ============================================================
# R4: the drain detector
# ============================================================

static func _t_drain_detector(fails: Array[String]) -> void:
        var st := _mk_state()
        var presented := PresentedDuelState.new(DuelPresentedHand.new())
        presented.rebuild_from_state(st)
        var report := presented.compare_with_state(st)
        if not bool(report["clean"]):
                fails.append("R4: the detector reports a clean board as dirty")
        # a card the STATE holds but the projection never presented
        var ghost := st.Card.new()
        ghost.code = 9999
        (st.zones[0][C.LOCATION_HAND] as Array).append(ghost)
        report = presented.compare_with_state(st)
        if report["missing"].is_empty():
                fails.append("R4: the detector missed a never-presented hand card")
        # a stray the projection holds but the state dropped
        (st.zones[0][C.LOCATION_HAND] as Array).erase(ghost)
        (presented.hand_cards(0) as Array).append(ghost)
        report = presented.compare_with_state(st)
        if report["strays"].is_empty():
                fails.append("R4: the detector missed a stray projection member")
        # the rebuild clears it and the correction COUNTS
        presented.rebuild_from_state(st)
        report = presented.compare_with_state(st)
        if not bool(report["clean"]):
                fails.append("R4: the rebuild did not clear the mismatch")


# ============================================================
# A7: instant equivalence
# ============================================================

static func _t_instant_equivalence(fails: Array[String]) -> void:
        # the SAME instruction stream folded and completed as COMPLETED vs
        # SNAPPED - the TERMINAL PROJECTION (membership + order) is identical;
        # only the recorded result differs (the instant path runs the sequence,
        # minus the durations)
        var results := [PresentationLog.RESULT_COMPLETED, PresentationLog.RESULT_SNAPPED]
        var rows: Array = []
        for result in results:
                var st := _mk_state()
                var presented := PresentedDuelState.new(DuelPresentedHand.new())
                var mv := _ev_move_hand_to_deck(5, 2000)
                var sh := _ev_shuffle_deck()
                var dr := _ev_draw(2000)
                st.apply_event(mv)
                st.apply_event(sh)
                st.apply_event(dr)
                for e in [mv, sh, dr]:
                        presented.consume_event(st.presentation_log, e)
                        for inst in st.presentation_log.instructions_of(e):
                                st.presentation_log.complete_instruction(
                                                int(inst["instruction_id"]), result)
                var codes: Array = []
                for card in presented.hand_cards(0):
                        codes.append(int(card.code))
                rows.append(codes)
        if rows[0] != rows[1]:
                fails.append("A7: COMPLETED and SNAPPED produce different terminal projections")


# ============================================================
# A1 + Q5: the mapping table + the glide decision
# ============================================================

static func _t_primitive_map(fails: Array[String]) -> void:
        var draw_prims := DuelAnimPrimitives.primitives_for(C.MSG_DRAW)
        if draw_prims != [DuelAnimPrimitives.PR_INSERT_FLIGHT]:
                fails.append("A1: the draw's primitive map is wrong")
        var move_prims := DuelAnimPrimitives.primitives_for(C.MSG_MOVE)
        if move_prims != [DuelAnimPrimitives.PR_REMOVE_FLIGHT,
                        DuelAnimPrimitives.PR_INSERT_FLIGHT]:
                fails.append("A1: the move's primitive map is wrong")
        if DuelAnimPrimitives.primitives_for(C.MSG_NEW_TURN) != []:
                fails.append("A1: a banner maps to list motion (forbidden)")
        # R6: banners are NONBLOCKING; the four list primitives BLOCK
        if DuelAnimPrimitives.is_blocking(C.MSG_NEW_TURN):
                fails.append("R6: a banner blocks the sequence")
        if not DuelAnimPrimitives.is_blocking(C.MSG_DRAW):
                fails.append("R6: a draw does not block the sequence")
        # Q5: the local side glides, the opponent gathers+deals; self mode
        # (reveal_all) glides BOTH sides
        if not DuelAnimPrimitives.hand_shuffle_uses_glide(0, 0, false):
                fails.append("Q5: the local side should use the light glide")
        if DuelAnimPrimitives.hand_shuffle_uses_glide(1, 0, false):
                fails.append("Q5: the opponent side should keep the privacy resort")
        if not DuelAnimPrimitives.hand_shuffle_uses_glide(1, 0, true):
                fails.append("Q5: self mode (reveal_all) should glide both sides")
