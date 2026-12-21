# r70_check.gd - ROUND 70 verification - the owner's three follow-ups,
# each encoded from the REAL-ENGINE stream the live probe captured (the
# millennium hand-to-spell placements play FOUR MSG_SHUFFLE_HAND events -
# two before the card leaves the hand, two after - and the deck-return
# cycle is [MOVE hand->deck xN, SHUFFLE_DECK, DRAW n]):
#
#   1. THE SHUFFLE-RUN COALESCE (the owner: "looped 3 time resorting
#      animations for ... Hand-to-Spell Effect cards ... I WANT THIS ONE
#      TO BE FIXED"): the real four-shuffle stream plays as ONE resort -
#      the first three shuffles adopt state only (stage-3), the LAST one
#      runs THE gather+deal that applies the final permutation; the
#      leaver's own flight is the only other movement. A RESTING card's
#      animation sessions across the whole flow: at most the ONE resort
#      (gather + deal), never one session per shuffle (was ~3 loops).
#   2. THE APPEND-EDGE ARRIVAL + POST-CONFIRM RESORT (the owner:
#      "should be when card(s) added to hand or drawn to be at last
#      index(s), for added card(s) after bieng at last index(s) and
#      revealed by engine, then after confirmed the hand resorting ...
#      then animation after that to reflect it"): a drawn card lands at
#      the row's APPEND edge (the LAST index) while the RESTING row
#      holds its shape; after the reveal confirms, the ONE settle
#      re-arranges everyone (the flat recenter) - and with a
#      MSG_SHUFFLE_HAND queued behind the add, the SETTLE is held and
#      the shuffle's own gather+deal IS the one resort.
#   3. THE DECK-RETURN RESEAT (the owner: "these card(s) move to deck
#      projected positon by tween but not go inside and stay out until
#      return to hand"): the returned cards fly to the pile, and the
#      MSG_SHUFFLE_DECK's playback RESEATS every deck view onto its
#      re-stamped seq slot - by the moment the draw fires, every
#      returned view rests INSIDE the pile (no hovering stack-top).
#
#   godot --headless --path . res://tests/r70_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r70] probe ready")
        seed(20261270)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "R70Check",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 42670,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                print("[r70] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _check_shuffle_run_coalesce()
        await _check_append_edge_arrival()
        await _check_add_then_shuffle_holds_settle()
        await _check_deck_return_reseat()
        print("r70 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r70] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        print("[r70] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


func _make_session_tracker(cards: Array) -> Dictionary:
        var sessions := {}
        var was_anim := {}
        for c in cards:
                sessions[c] = 0
                was_anim[c] = false
        var sampler := func() -> void:
                for c in cards:
                        var v: DuelCardView = view._views.get(c, null)
                        var anim := v != null and v.is_animating()
                        if anim and not was_anim[c]:
                                sessions[c] = int(sessions[c]) + 1
                        was_anim[c] = anim
        return {"sessions": sessions, "sampler": sampler}


# ---------- 1. the shuffle-run coalesce (the REAL four-shuffle stream) ----------
## The real engine's millennium placement stream, verbatim in shape:
## two shuffles BEFORE the card leaves the hand, the MOVE, two MORE after.
## The client must show ONE resort (the LAST shuffle's gather+deal) plus
## the leaver's own flight - never one resort per shuffle event.
func _check_shuffle_run_coalesce() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var szone: Array = state.zones[0][C.LOCATION_SZONE]
        if hand0.size() < 5:
                _eq("coalesce: enough hand cards", true, false)
                return
        var leaver = hand0[0]
        var rest: Array = hand0.slice(1)
        # four DISTINCT permutations, the way ocgapi sends them (the LAST
        # one is the row's real order)
        var perm1: Array = rest.duplicate()
        perm1.reverse()
        var perm2: Array = rest.duplicate()
        perm2.push_front(perm2.pop_back())
        var perm3: Array = rest.duplicate()
        perm3.push_back(perm3.pop_front())
        var perm4: Array = rest.duplicate()
        perm4.shuffle()
        # the state applies in the REAL stream order: S1 and S2 arrive while
        # the leaver still sits in hand (their code lists include it), the
        # MOVE drops it, then S3 and S4 cover the remaining five
        var ev_move := {"id": C.MSG_MOVE, "name": "move", "player": 0,
                        "code": int(leaver.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(leaver.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": C.POS_FACEUP},
                        "reason": C.REASON_EFFECT, "_depart_card": leaver}
        var ev_s1 := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": _codes_of(perm1 + [leaver])}
        state.apply_event(ev_s1)
        var ev_s2 := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": _codes_of(perm2 + [leaver])}
        state.apply_event(ev_s2)
        state.apply_event(ev_move)
        var ev_s3 := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": _codes_of(perm3)}
        state.apply_event(ev_s3)
        var ev_s4 := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": _codes_of(perm4)}
        state.apply_event(ev_s4)
        # the REAL stream order: S1, S2, MOVE, S3, S4
        scene.seq.enqueue_batch([ev_s1, ev_s2])
        scene.seq.enqueue_batch([ev_move])
        scene.seq.enqueue_batch([ev_s3, ev_s4])
        # track the RESTING cards' animation sessions across the whole flow
        var track := _make_session_tracker(perm4)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        var waited := 0.0
        while waited < 30.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                sampler.call()
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        sampler.call()
        # every resting card's sessions: at most the ONE resort (gather +
        # deal as two sessions worst-case) - NOT one resort per shuffle
        var max_sessions := 0
        for c in perm4:
                max_sessions = maxi(max_sessions, int(sessions[c]))
        # ROUND 71 (the owner's new spec): the leaver's close rides its flight as
        # the PARALLEL DISPLACEMENT (one extra session, NOT a resort); the
        # shuffle-run itself still coalesces to ONE gather+deal.
        _eq("coalesce: at most the displacement + the ONE resort across the"
                        + " whole four-shuffle flow (max %d sessions; one per"
                        + " shuffle was the ~3-loop class)", max_sessions <= 3, true)
        # the leaver really left
        var lv: DuelCardView = view._views.get(leaver, null)
        _eq("coalesce: the leaver sits in the SZONE (loc=%d)"
                        % [int(lv.loc) if lv != null else -1],
                        lv != null and lv.loc == C.LOCATION_SZONE, true)
        # the row adopted the LAST permutation - the deal APPLIED it
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _eq("coalesce: the row order == the LAST shuffle's permutation", order, _codes_of(perm4))
        # everyone on its solved slot
        var off := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        off += 1
        _eq("coalesce: every card rests on its solved slot after the drain", off, 0)


# ---------- 2. the append-edge arrival + the post-confirm settle ----------
## A plain draw: the card lands at the row's LAST index; the resting row
## holds its shape during the flight; the ONE settle (after the reveal
## confirms) re-arranges everyone.
func _check_append_edge_arrival() -> void:
        var state = scene.driver.state
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if deck0.is_empty() or hand0.is_empty():
                _eq("append: enough cards", true, false)
                return
        var right_rest_x := -INF
        for card in hand0:
                var cv: DuelCardView = view._views.get(card, null)
                if cv != null:
                        right_rest_x = maxf(right_rest_x, cv.position.x)
        var drawn = deck0.pop_back()
        drawn.con = 0
        drawn.loc = C.LOCATION_HAND
        drawn.pos = C.POS_FACEUP_ATTACK
        drawn.seq = hand0.size()
        hand0.append(drawn)
        var ev := {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": [{"code": int(drawn.code), "pos": int(drawn.pos)}]}
        state.apply_event(ev)
        scene.hand_presented.note_arrival(0, drawn)
        var track := _make_session_tracker(hand0.slice(0, hand0.size() - 1))
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        scene.seq.enqueue_batch([ev])
        # sample through the WHOLE flow (flight + reveal + the settle)
        var waited := 0.0
        var flight_window := true
        var drawn_landed_append := false
        var resting_moved_in_flight := 0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()
                        or view.hand_anim.side_group_active(0)):
                sampler.call()
                await get_tree().process_frame
                waited += get_process_delta_time()
                var dv: DuelCardView = view._views.get(drawn, null)
                if flight_window and dv != null and not dv.is_animating():
                        # the flight just landed: the resting row must have
                        # held (0 sessions) and the card must sit at/after
                        # the row's rightmost resting card (the append edge)
                        flight_window = false
                        for c in sessions.keys():
                                if int(sessions[c]) > 0:
                                        resting_moved_in_flight += 1
                        drawn_landed_append = dv.position.x >= right_rest_x - 0.02
        sampler.call()
        await _wait_timeline_drained()
        _eq("append: the drawn card LANDED at the row's append edge"
                        + " (x >= the rightmost resting card)", drawn_landed_append, true)
        _eq("append: the resting row HELD its shape while the card flew"
                        + " (%d moved)", resting_moved_in_flight, 0)
        # the post-confirm settle: the resting cards DID re-arrange exactly
        # once after the reveal (the one flat resort)
        var settle_sessions := 0
        for c in sessions.keys():
                settle_sessions = maxi(settle_sessions, int(sessions[c]))
        _eq("append: after the confirm the ONE settle re-arranged the row"
                        + " (max %d sessions)", settle_sessions, 1)
        # the final row: everyone solved, the drawn card at its presented slot
        var off := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        off += 1
        _eq("append: every card rests on its solved slot after the settle", off, 0)


# ---------- 3. add-then-shuffle: the settle is HELD, the shuffle resorts ----------
## With a MSG_SHUFFLE_HAND queued behind the adds, the post-confirm settle
## must NOT run (the shuffle owns the next shape): the resting cards' first
## movement IS the shuffle's gather, and the deal applies the permutation.
func _check_add_then_shuffle_holds_settle() -> void:
        var state = scene.driver.state
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if deck0.size() < 2 or hand0.is_empty():
                _eq("addhold: enough cards", true, false)
                return
        var resting: Array = hand0.duplicate()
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
        var ev_shuf := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": codes}
        state.apply_event(ev_shuf)
        scene.seq.enqueue_batch([ev1, ev2])
        scene.seq.enqueue_batch([ev_shuf])
        var track := _make_session_tracker(resting)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        var waited := 0.0
        var adds_landed := false
        var moved_before_shuffle := 0
        while waited < 25.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                sampler.call()
                await get_tree().process_frame
                waited += get_process_delta_time()
                if not adds_landed and scene._event_queue.is_empty():
                        # the adds' events played; the shuffle is queued -
                        # the resting row must STILL be un-moved
                        adds_landed = true
                        for c in sessions.keys():
                                if int(sessions[c]) > 0:
                                        moved_before_shuffle += 1
        await _wait_timeline_drained()
        sampler.call()
        _eq("addhold: the resting row HELD through the adds (the settle is"
                        + " held while the shuffle queues)", moved_before_shuffle, 0)
        var max_sessions := 0
        for c in sessions.keys():
                max_sessions = maxi(max_sessions, int(sessions[c]))
        _eq("addhold: the shuffle's own gather+deal is the row's ONLY"
                        + " resort (max %d sessions)", max_sessions <= 2, true)
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _eq("addhold: the deal APPLIED the engine's permutation", order, codes)


# ---------- 4. the deck-return reseat at the shuffle ----------
## [MOVE hand->deck x2, SHUFFLE_DECK, DRAW]: the returned cards fly to the
## pile, and the shuffle's playback RESEATS every deck view onto its
## re-stamped seq slot - the drawn-back cards fly from INSIDE the pile and
## nothing hovers outside it after the drain.
func _check_deck_return_reseat() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if hand0.size() < 3:
                _eq("reseat: enough hand cards", true, false)
                return
        var a = hand0[0]
        var b = hand0[1]
        var deck_n0: int = deck0.size()
        var ev1 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(a.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(a.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                        "reason": C.REASON_EFFECT, "_depart_card": a}
        var ev2 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(b.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(b.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                        "reason": C.REASON_EFFECT, "_depart_card": b}
        var ev_sh := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
        state.apply_event(ev1)
        state.apply_event(ev2)
        state.apply_event(ev_sh)
        scene.seq.enqueue_batch([ev1, ev2])
        scene.seq.enqueue_batch([ev_sh])
        # wait through the returns + the shuffle (the reseat runs in the
        # shuffle's own playback)
        var waited := 0.0
        while waited < 25.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        # the reseat: every deck view (the returned ones included) rests
        # INSIDE the pile at its post-shuffle seq slot
        var hovering := 0
        for card in (state.zones[0][C.LOCATION_DECK] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._stack_position(0, C.LOCATION_DECK, int(card.seq), false)
                if cv.position.distance_to(slot) > 0.06:
                        hovering += 1
        _eq("reseat: no deck view hovers outside the pile after the shuffle"
                        + " (%d off-slot)", hovering, 0)
        _eq("reseat: the deck badge absorbed the returns",
                        int(deck0.size()), deck_n0 + 2)
        # the draw: two cards back into the hand, flying FROM the pile
        var hand_after_n: int = (state.zones[0][C.LOCATION_HAND] as Array).size()
        if (state.zones[0][C.LOCATION_DECK] as Array).size() < 2:
                _eq("reseat: enough deck to draw", true, false)
                return
        var draw_ev := {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": []}
        for _i in 2:
                var top = (state.zones[0][C.LOCATION_DECK] as Array).back()
                draw_ev["cards"].append({"code": int(top.code), "pos": int(top.pos)})
        state.apply_event(draw_ev)
        scene.seq.enqueue_batch([draw_ev])
        waited = 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        _eq("reseat: the drawn cards joined the hand",
                        int((state.zones[0][C.LOCATION_HAND] as Array).size()),
                        hand_after_n + 2)
        var drawn_views_flying := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv != null and cv.loc == C.LOCATION_HAND:
                        drawn_views_flying += 1
        _eq("reseat: every hand card's view carries the hand loc"
                        + " (%d/%d)", drawn_views_flying,
                        int((state.zones[0][C.LOCATION_HAND] as Array).size()))


# ---------- shared ----------
func _codes_of(cards: Array) -> Array:
        var out: Array = []
        for c in cards:
                out.append(int(c.code))
        return out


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
                if not any_anim:
                        break
                await get_tree().process_frame
                waited += get_process_delta_time()
        await get_tree().create_timer(0.15).timeout
