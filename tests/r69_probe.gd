# r69_probe.gd - ROUND 69 diagnostic: live reproductions of the three
# reported flows, observed frame by frame:
#
#   A. THE DECK-RETURN FLOW: "return cards from hand to deck, shuffle,
#      then draw" - [MOVE(hand->deck) x2, SHUFFLE_DECK, DRAW x2].
#      Checks: does each returned card's view land INSIDE the pile
#      (its own seq's stack slot)? Does the deck badge absorb them?
#      Where do the drawn cards fly FROM? Wave count on the hand.
#
#   B. THE MILLENNIUM FLOW: [MOVE(hand->SZONE as face-up continuous
#      spell), SHUFFLE_HAND(random permutation)] - the hand-to-spell
#      placement effect's exact event pair. Checks: wave count, the
#      final visual order == the permutation, the leaver in the SZONE.
#
#   C. THE ADD-THEN-SHUFFLE FLOW: [MOVE(deck->hand) x2, SHUFFLE_HAND] -
#      non-draw adds make the engine auto-shuffle the hand at the next
#      adjust. Checks: waves + order application.
#
#   godot --headless --path . res://tests/r69_probe.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var scene: Control
var view: DuelView3D
var log: Array[String] = []


func _ready() -> void:
        print("[r69] probe ready")
        seed(20261217)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "R69Probe",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 42165,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                print("[r69] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        _report("opening drained; hand0=%d deck0=%d" % [
                (scene.driver.state.zones[0][C.LOCATION_HAND] as Array).size(),
                (scene.driver.state.zones[0][C.LOCATION_DECK] as Array).size()])
        await _probe_deck_return()
        await _probe_millennium()
        await _probe_add_then_shuffle()
        for line in log:
                print("[r69] ", line)
        print("RESULT: PROBE DONE")
        get_tree().quit(0)


func _report(line: String) -> void:
        log.append(line)


# ---------- A. the deck-return flow ----------
func _probe_deck_return() -> void:
        _report("--- A. DECK-RETURN FLOW (return 2, shuffle, draw 2) ---")
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if hand0.size() < 3:
                _report("A: not enough hand cards (%d)" % hand0.size())
                return
        var a = hand0[0]
        var b = hand0[1]
        var deck_n0: int = deck0.size()
        # TWO deck-bottom returns (the engine reports to.seq=0 for each, the
        # mirror inserts each at the front, re-sequencing the previous)
        var ev1 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(a.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(a.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                        "reason": C.REASON_EFFECT}
        var ev2 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(b.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(b.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                        "reason": C.REASON_EFFECT}
        var ev_sh := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
        state.apply_event(ev1)
        state.apply_event(ev2)
        state.apply_event(ev_sh)
        scene.seq.enqueue_batch([ev1, ev2])
        scene.seq.enqueue_batch([ev_sh])
        _report("A: enqueued 2 returns + shuffle; queue=%d" % scene._event_queue.size())
        # sample during the playback: where does the FIRST returned card sit
        # at the moment its flight completes?
        var av: DuelCardView = view._views.get(a, null)
        var bv: DuelCardView = view._views.get(b, null)
        if av != null:
                var waited := 0.0
                var landed_at := Vector3.ZERO
                var observed_badge := ""
                var b_trace := ""
                var b_last := Vector3.ZERO
                var b_last_anim := ""
                while waited < 12.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                        await get_tree().process_frame
                        waited += get_process_delta_time()
                        if bv != null:
                                if bv.position.distance_to(b_last) > 0.02:
                                        b_trace += "t=%.2f pos=%s loc=%d anim=%s | " % [waited,
                                                        bv.position, int(bv.loc), bv.is_animating()]
                                        b_last = bv.position
                                b_last_anim = str(bv.is_animating())
                        if not av.is_animating() and landed_at == Vector3.ZERO and av.loc == C.LOCATION_DECK:
                                landed_at = av.position
                                observed_badge = str(view._pile_badges.get("0/%d" % C.LOCATION_DECK, null).text
                                                ) if view._pile_badges.get("0/%d" % C.LOCATION_DECK, null) != null else "?"
                                _report("A: a's flight landed at %s (badge=%s) - deck seq %d slot %s" % [
                                        landed_at, observed_badge, int(a.seq),
                                        view._stack_position(0, C.LOCATION_DECK, int(a.seq), false)])
                if bv != null:
                        _report("A: B-VIEW TRACE: %s (last anim=%s)" % [b_trace, b_last_anim])
        await _wait_timeline_drained()
        # the two draws (the engine draws 2)
        var hand_after: Array = state.zones[0][C.LOCATION_HAND]
        if hand_after.size() < 2:
                _report("A: hand too small to draw")
                return
        var draw_ev := {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": [{"code": int(hand_after[hand_after.size() - 1].code), "pos": int(hand_after[hand_after.size() - 1].pos)}]}
        # NOTE: state already advanced; fabricate the draw through apply + enqueue
        var drew: Array = []
        var top = (state.zones[0][C.LOCATION_DECK] as Array).back()
        state.apply_event(draw_ev)
        drew.append(state.zones[0][C.LOCATION_HAND].back())
        scene.seq.enqueue_batch([draw_ev])
        await _wait_timeline_drained()
        # where are the returned cards NOW?
        for card in [a, b]:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        _report("A: returned card %d has NO view" % int(card.code))
                        continue
                var slot := view._stack_position(0, C.LOCATION_DECK, int(card.seq), false)
                var badge_l: Label3D = view._pile_badges.get("0/%d" % C.LOCATION_DECK, null)
                _report("A: returned %d -> loc=%d seq=%d pos=%s (want %s, off %s) badge=%s anim=%s" % [
                        int(card.code), int(cv.loc), int(card.seq), cv.position, slot,
                        cv.position.distance_to(slot), badge_l.text if badge_l != null else "?",
                        cv.is_animating()])
        # the drawn card's view path
        for card in drew:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        _report("A: drawn card has NO view")
                        continue
                _report("A: drawn %d -> loc=%d pos=%s hand slot=%s off %s" % [int(card.code),
                        int(cv.loc), cv.position,
                        view._hand_slot_at(0, view.presented_hand_index(0, card),
                                        view.presented_hand_cards(0).size()),
                        cv.position.distance_to(view._hand_slot_at(0,
                                        view.presented_hand_index(0, card),
                                        view.presented_hand_cards(0).size()))])
        _report("A: deck badge after = %s (state deck %d)" % [
                str(view._pile_badges.get("0/%d" % C.LOCATION_DECK, null).text
                        ) if view._pile_badges.get("0/%d" % C.LOCATION_DECK, null) != null else "?",
                (state.zones[0][C.LOCATION_DECK] as Array).size()])


# ---------- B. the millennium placement flow ----------
func _probe_millennium() -> void:
        _report("--- B. MILLENNIUM FLOW (place hand card as SZONE continuous spell + SHUFFLE_HAND) ---")
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if hand0.size() < 4:
                _report("B: not enough hand cards (%d)" % hand0.size())
                return
        var leaver = hand0[0]
        var rest: Array = hand0.slice(1)
        var ev_move := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(leaver.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(leaver.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": C.POS_FACEUP},
                        "reason": C.REASON_EFFECT}
        state.apply_event(ev_move)
        var codes_rev: Array = []
        for i in range(rest.size() - 1, -1, -1):
                codes_rev.append(int(rest[i].code))
        var ev_shuf := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand",
                        "player": 0, "codes": codes_rev}
        state.apply_event(ev_shuf)
        scene.seq.enqueue_batch([ev_move, ev_shuf])
        var wc := WaveCounter.new()
        var waited := 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                wc.sample(view, 0)
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        _report("B: waves on the hand = %d (<= 2 wanted)" % wc.waves)
        var lv: DuelCardView = view._views.get(leaver, null)
        _report("B: leaver loc=%d anim=%s (SZONE wanted)" % [int(lv.loc if lv != null else -1),
                        lv.is_animating() if lv != null else "?"])
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _report("B: state visual order == permutation: %s (want %s)" % [order, codes_rev])
        var row_off := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        row_off += 1
        _report("B: cards off their solved slots after drain = %d (0 wanted)" % row_off)


# ---------- C. the add-then-shuffle flow ----------
func _probe_add_then_shuffle() -> void:
        _report("--- C. ADD-THEN-SHUFFLE FLOW (2x deck->hand add, then the engine's auto SHUFFLE_HAND) ---")
        var state = scene.driver.state
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if deck0.size() < 3:
                _report("C: deck too small")
                return
        var c1 = deck0[deck0.size() - 1]
        var c2 = deck0[deck0.size() - 2]
        var ev1 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(c1.code),
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": int(c1.seq), "pos": int(c1.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": 999, "pos": C.POS_FACEDOWN_ATTACK},
                        "reason": C.REASON_EFFECT}
        var ev2 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(c2.code),
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": int(c2.seq), "pos": int(c2.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": 999, "pos": C.POS_FACEDOWN_ATTACK},
                        "reason": C.REASON_EFFECT}
        state.apply_event(ev1)
        state.apply_event(ev2)
        var hand_now: Array = state.zones[0][C.LOCATION_HAND]
        var codes: Array = []
        for i in range(hand_now.size() - 1, -1, -1):
                codes.append(int(hand_now[i].code))
        var ev_shuf := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand",
                        "player": 0, "codes": codes}
        state.apply_event(ev_shuf)
        scene.seq.enqueue_batch([ev1, ev2])
        scene.seq.enqueue_batch([ev_shuf])
        var wc := WaveCounter.new()
        var waited := 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                wc.sample(view, 0)
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        _report("C: waves on the hand = %d" % wc.waves)
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _report("C: state visual order == permutation: %s (want %s)" % [order, codes])
        var row_off := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        row_off += 1
        _report("C: cards off their solved slots after drain = %d (0 wanted)" % row_off)


# ---------- shared ----------
func _wait_timeline_drained() -> void:
        var stable := 0.0
        var waited := 0.0
        while waited < 40.0 and stable < 1.2:
                if scene._event_queue.is_empty() and not scene._timeline_active:
                        stable += get_process_delta_time()
                else:
                        stable = 0.0
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_hand_rest()


func _wait_hand_rest() -> void:
        var waited := 0.0
        while waited < 6.0:
                var any_anim := false
                for p in 2:
                        for card in (view.state.zones[p][C.LOCATION_HAND] as Array):
                                var v: DuelCardView = view._views.get(card, null)
                                if v != null and v.is_animating():
                                        any_anim = true
                                        break
                        if any_anim:
                                break
                if not any_anim:
                        break
                await get_tree().process_frame
                waited += get_process_delta_time()
        await get_tree().create_timer(0.15).timeout


class WaveCounter:
        var waves := 0
        var was_animating := false

        func sample(v: DuelView3D, p: int) -> void:
                var anim := false
                for card in (v.state.zones[p][C.LOCATION_HAND] as Array):
                        var cv: DuelCardView = v._views.get(card, null)
                        if cv != null and cv.is_animating():
                                anim = true
                                break
                if anim and not was_animating:
                        waves += 1
                was_animating = anim
