# r71_check.gd - ROUND 71 verification - the owner's re-defined hand-flow
# spec ("when adding or drawing new card(s), or moving card(s) out of it,
# should be hand cards dynamic displacement just in time parallel to the
# card(s) movement from/to hand" + the time-gap and deck-return reports):
#
#   1. THE PARALLEL DISPLACEMENT (draw): a drawn card lands at the LAST
#      index's solved slot while the RESTING row glides to the new-count
#      slots in the SAME INSTANT (sampled the frame after the deal starts)
#      - and after the arrival group's confirm NOTHING moves again (the
#      post-confirm settle is the idempotent no-op: NO client-side resort
#      wave after a plain draw - "should be only shuffling hand cards
#      after revealing card(s)").
#   2. THE CLOSE RIDES THE LEAVER: a hand departure with a MSG_SHUFFLE_HAND
#      queued right behind it closes the row DURING the leaver's own flight
#      (sampled at the leaver's landing: the resting cards are already on
#      the reduced-count solved slots - the r70 hold left the hole sitting
#      until the shuffle's gather, the owner's "a time gap in place of
#      loops").
#   3. THE SHUFFLE HOLD IS A PACING BEAT: _event_delay(MSG_SHUFFLE_HAND)
#      is the short inter-event beat (the completion barrier already
#      covers the gather + deal tweens - the round-51 full-span formula
#      double-paid ~0.6-1.2s of dead air per resort).
#   4. THE BACKLOG VALVE: a deep queue (40 phase events, 0.65s hold each
#      unvalved = ~26s of dead air) drains in a fraction of that - the
#      inter-event padding compresses so the playback catches up with the
#      state ("cards stay in hand instead of going to deck and return").
#   5. THE DECK-RETURN CYCLE at real (Normal) speed, end to end: the
#      returned views leave the hand row, land INSIDE the pile at their
#      re-stamped seq slots after MSG_SHUFFLE_DECK, the badge absorbs
#      them, and the drawn-back cards fly out of the pile into the row's
#      last-index slots - none of the moved views stays in the hand band.
#
#   godot --headless --path . res://tests/r71_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r71] check ready")
        seed(20261271)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "R71Check",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 42671,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                print("[r71] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _check_parallel_displacement_draw()
        await _check_close_rides_leaver()
        await _check_shuffle_hold_beat()
        await _check_backlog_valve()
        await _check_deck_return_cycle()
        print("r71 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r71] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        print("[r71] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


# ---------- 1. THE PARALLEL DISPLACEMENT (a plain draw) ----------
func _check_parallel_displacement_draw() -> void:
        var state = scene.driver.state
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if hand.size() < 3 or deck.is_empty():
                _eq("displace: enough cards", true, false)
                return
        var resting: Array = hand.duplicate()
        var code_drawn := int((deck[deck.size() - 1] as DuelState.Card).code)
        var ev_draw := {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": [{"code": code_drawn, "pos": C.POS_FACEDOWN_ATTACK}]}
        state.apply_event(ev_draw)
        var drawn_cards: Array = ev_draw["_cards"]
        _eq("displace: the draw tagged its card objects", drawn_cards.size(), 1)
        var drawn_card = drawn_cards[0]
        var pre_slots: Array = []
        for card in resting:
                var cv0: DuelCardView = view._views.get(card, null)
                pre_slots.append(cv0.position if cv0 != null else Vector3.ZERO)
        scene.seq.enqueue_batch([ev_draw])
        # sample the frame after the pop: the resting row must ALREADY be
        # re-aiming (the displacement started WITH the deal, not after it)
        var moved_by_first_frame := false
        var waited := 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                if scene.seq.is_busy():
                        await get_tree().process_frame
                        var moving := 0
                        for card in resting:
                                var cv: DuelCardView = view._views.get(card, null)
                                if cv != null and cv.is_animating():
                                        moving += 1
                        moved_by_first_frame = moved_by_first_frame or moving > 0
                        break
                await get_tree().process_frame
                waited += get_process_delta_time()
        _eq("displace: the resting row glided WITH the deal (just-in-time,"
                        + " parallel)", moved_by_first_frame, true)
        await _wait_timeline_drained()
        # the drawn card rests at the LAST index's solved slot
        var n: int = view.presented_hand_cards(0).size()
        var pi: int = view.presented_hand_index(0, drawn_card)
        var cvd: DuelCardView = view._views.get(drawn_card, null)
        var slot_d: Vector3 = view._hand_slot_at(0, pi, n)
        _eq("displace: the drawn card landed at the LAST index (pi=%d of %d)" % [pi, n],
                        cvd != null and pi == n - 1
                        and cvd.position.distance_to(slot_d) <= 0.06, true)
        # every resting card rests on its shifted slot
        var off := 0
        for card in resting:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card), n)
                if cv.position.distance_to(slot) > 0.06:
                        off += 1
        _eq("displace: the resting row rests on the new solved slots", off, 0)
        # THE POST-CONFIRM NO-OP: nothing may move again after the settle
        var post_sessions := 0
        for _f in 30:
                var anim := false
                for card in (state.zones[0][C.LOCATION_HAND] as Array):
                        var cvx: DuelCardView = view._views.get(card, null)
                        if cvx != null and cvx.is_animating():
                                anim = true
                                break
                if anim:
                        post_sessions += 1
                await get_tree().process_frame
        _eq("displace: NO movement after the confirm (the settle is the no-op,"
                        + " no client-side resort wave)", post_sessions, 0)


# ---------- 2. THE CLOSE RIDES THE LEAVER'S FLIGHT ----------
func _check_close_rides_leaver() -> void:
        var state = scene.driver.state
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        if hand.size() < 3:
                _eq("close: enough hand cards", true, false)
                return
        var leaver = hand[0]
        var resting: Array = hand.slice(1)
        var ev_move := {"id": C.MSG_MOVE, "name": "move", "player": 0,
                        "code": int(leaver.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(leaver.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": C.POS_FACEUP},
                        "reason": C.REASON_EFFECT, "_depart_card": leaver}
        state.apply_event(ev_move)
        var codes_rev: Array = []
        for i in range(resting.size() - 1, -1, -1):
                codes_rev.append(int(resting[i].code))
        var ev_shuf := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": codes_rev}
        state.apply_event(ev_shuf)
        scene.seq.enqueue_batch([ev_move, ev_shuf])
        # sample at the LEAVER'S LANDING: its own flight just completed, the
        # shuffle's gather has not started yet - the resting row must ALREADY
        # sit on the reduced-count solved slots (the close rode the flight)
        var lv: DuelCardView = view._views.get(leaver, null)
        var landed := false
        for _f in 400:
                if lv != null and not lv.is_animating() and lv.loc == C.LOCATION_SZONE:
                        landed = true
                        break
                await get_tree().process_frame
        _eq("close: the leaver's flight completed", landed, true)
        var off_at_landing := 99
        if landed:
                off_at_landing = 0
                for card in resting:
                        var cv: DuelCardView = view._views.get(card, null)
                        if cv == null:
                                continue
                        var slot := view._hand_slot_at(0,
                                        view.presented_hand_index(0, card),
                                        view.presented_hand_cards(0).size())
                        if cv.position.distance_to(slot) > 0.09:
                                off_at_landing += 1
        _eq("close: the row already closed WITH the leaver's flight (no hole"
                        + " left sitting for the queued shuffle)", off_at_landing, 0)
        await _wait_timeline_drained()
        var order: Array = []
        for card in state.hand_visual_order(0):
                order.append(int(card.code))
        _eq("close: the queued shuffle's ONE resort still applied the order",
                        order, codes_rev)


# ---------- 3. THE SHUFFLE HOLD IS A PACING BEAT ----------
func _check_shuffle_hold_beat() -> void:
        var ev_hand := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand", "player": 0,
                        "codes": []}
        var d_hand: float = scene.event_players._event_delay(ev_hand)
        _eq("beat: MSG_SHUFFLE_HAND's hold is a pacing beat (<= 0.15s,"
                        + " was the 0.6-1.2s full resort span)",
                        d_hand >= 0.05 and d_hand <= 0.15, true)
        var ev_deck := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
        var d_deck: float = scene.event_players._event_delay(ev_deck)
        _eq("beat: MSG_SHUFFLE_DECK's hold is a beat (<= 0.25s, was 0.35)",
                        d_deck >= 0.05 and d_deck <= 0.25, true)


# ---------- 4. THE BACKLOG VALVE ----------
func _check_backlog_valve() -> void:
        var events: Array = []
        for i in 40:
                events.append({"id": C.MSG_NEW_PHASE, "name": "new_phase",
                                "phase": (i % 6) + 1})
        scene.seq.enqueue_batch(events)
        # sample the pacing holds the pump actually burns while the queue is
        # deep: the valve must compress NEW_PHASE's 0.65s hold to a fraction
        var t0 := Time.get_ticks_msec()
        var max_hold_deep := 0.0
        while not scene._event_queue.is_empty() or scene.seq.is_busy():
                # sample only while the queue is TRULY deep (>= 20): the valve's
                # factor rises toward 1.0 as the queue approaches the 6-event
                # knee, and those near-knee holds are by design
                if scene._event_queue.size() >= 20:
                        max_hold_deep = maxf(max_hold_deep, float(scene._event_hold))
                await get_tree().process_frame
                if (Time.get_ticks_msec() - t0) * 0.001 > 40.0:
                        break
        var span := (Time.get_ticks_msec() - t0) * 0.001
        # the hold itself must be compressed while the queue is deep (at
        # depth 20+ the factor is <= 0.3, so the raw 0.65s NEW_PHASE padding
        # must burn at <= ~0.2s)
        _eq("valve: the inter-event padding compressed while deep (%.2fs max, raw 0.65s)"
                        % max_hold_deep, max_hold_deep <= 0.22, true)
        # and the whole 40-deep queue drains in a fraction of the unvalved
        # ~26s of dead air (the remainder is the banners' own show span)
        _eq("valve: a 40-deep queue drains fast (%.2fs; unvalved ~26s)" % span,
                        span < 16.0, true)


# ---------- 5. THE DECK-RETURN CYCLE (real speed, end to end) ----------
func _check_deck_return_cycle() -> void:
        var state = scene.driver.state
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        if hand.size() < 4:
                _eq("deck-cycle: enough hand cards", true, false)
                return
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        # three leavers leave from the front (the engine's from-seq 0 pattern)
        var hand_n: int = hand.size()
        var leavers: Array = [hand[0], hand[1], hand[2]]
        var stayers: Array = hand.slice(3)
        var ev_moves: Array = []
        for card in leavers:
                var ev := {"id": C.MSG_MOVE, "name": "move", "player": 0,
                                "code": int(card.code),
                                "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0,
                                                "pos": int(card.pos)},
                                "to": {"con": 0, "loc": C.LOCATION_DECK,
                                                "seq": deck.size() + ev_moves.size(),
                                                "pos": C.POS_FACEDOWN_ATTACK},
                                "reason": C.REASON_EFFECT, "_depart_card": card}
                state.apply_event(ev)
                ev_moves.append(ev)
        _eq("deck-cycle: the three leavers left the mirror hand",
                        (state.zones[0][C.LOCATION_HAND] as Array).size(), hand_n - 3)
        var ev_shufdeck := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
        state.apply_event(ev_shufdeck)
        var drawn_codes: Array = []
        for card in leavers:
                drawn_codes.append(int(card.code))
        var cards_param: Array = []
        for code in drawn_codes:
                cards_param.append({"code": code, "pos": C.POS_FACEDOWN_ATTACK})
        var ev_draw := {"id": C.MSG_DRAW, "name": "draw", "player": 0, "cards": cards_param}
        state.apply_event(ev_draw)
        scene.seq.enqueue_batch(ev_moves + [ev_shufdeck, ev_draw])
        await _wait_timeline_drained()
        # (a) every view still IN THE DECK rests INSIDE the pile at its
        # re-stamped seq slot (a leaver drawn back by identity is covered by
        # the redrawn-row checks below)
        var worst_pile := 0.0
        var stuck_in_band: Array = []
        for card in leavers:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                if card.loc != C.LOCATION_HAND and absf(cv.position.z) > 2.8:
                        stuck_in_band.append(int(card.code))
                        continue
                if card.loc != C.LOCATION_DECK:
                        continue
                var slot := view._stack_position(0, C.LOCATION_DECK, int(card.seq), false)
                worst_pile = maxf(worst_pile, cv.position.distance_to(slot))
        _eq("deck-cycle: no returned view stayed in the hand band",
                        stuck_in_band.is_empty(), true)
        _eq("deck-cycle: the pile-absorbed views rest INSIDE the pile (%.3f off)"
                        % worst_pile, worst_pile <= 0.03, true)
        # (b) the badge absorbed everything (state == badge)
        var badge: Label3D = view._pile_badges.get("0/%d" % C.LOCATION_DECK, null)
        var deck_n: int = (state.zones[0][C.LOCATION_DECK] as Array).size()
        _eq("deck-cycle: the deck badge matches the state (%s vs %d)"
                        % [badge.text if badge != null else "?", deck_n],
                        badge != null and int(badge.text) == deck_n, true)
        # (c) the drawn-back cards rest at the row's END slots (last indices)
        var n: int = view.presented_hand_cards(0).size()
        var drawn_cards: Array = ev_draw["_cards"]
        var last_ok := true
        var off_row := 0
        for i in drawn_cards.size():
                var card = drawn_cards[i]
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        last_ok = false
                        continue
                var pi: int = view.presented_hand_index(0, card)
                var slot := view._hand_slot_at(0, pi, n)
                if cv.position.distance_to(slot) > 0.06:
                        off_row += 1
                if pi != n - drawn_cards.size() + i:
                        last_ok = false
        _eq("deck-cycle: the drawn-back cards landed at the last-index slots",
                        last_ok, true)
        _eq("deck-cycle: the redrawn row rests on its solved slots", off_row, 0)
        # (d) the stayers keep resting (no stray wave hit them)
        var stay_off := 0
        for card in stayers:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card), n)
                if cv.position.distance_to(slot) > 0.06:
                        stay_off += 1
        _eq("deck-cycle: the never-moved cards rest on their solved slots",
                        stay_off, 0)
        # (e) the hand's face state is consistent (no blackout)
        var blackout: Array = []
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        blackout.append(int(card.code))
                        continue
                if cv.face_visible != cv._front_up:
                        blackout.append(int(card.code))
        _eq("deck-cycle: every hand card's face state is consistent (no blackout)",
                        blackout.is_empty(), true)


# ---------- shared ----------
func _wait_timeline_drained() -> void:
        var stable := 0.0
        var waited := 0.0
        while waited < 60.0 and stable < 1.2:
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
