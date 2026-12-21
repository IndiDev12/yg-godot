# r69_check.gd - ROUND 69 verification - THE OWNER'S FOUR FOLLOW-UPS:
#
#   1. THE DECK RETURN -> SHUFFLE -> DRAW CYCLE (the owner: "should be
#      actually removed from hand cards list, then moved/added to deck
#      list, then apply random shuffling then drawing (remove from deck
#      list then adding to hand list)"): a card returned to the deck is
#      THE SAME OBJECT that comes back when the engine draws it - its
#      own view flies out of the pile into the hand; MSG_SHUFFLE_DECK
#      randomizes the MIRROR list; the badge absorbs and releases
#      per-card.
#   2. THE FUSED-SHUFFLE RESORT (the millennium hand-to-spell class:
#      passcodes 38775407 / 74169516 / 01164211 / 63947968 / 37552929 -
#      "resorting ... looped about 3, without applying the actual
#      resorting ... should be once only"): a hand-leaving (or
#      hand-arriving) event with a MSG_SHUFFLE_HAND queued behind it
#      plays as ONE resort - the row collects IN PARALLEL with the
#      event's own flights (realtime), the deal applies the engine's
#      permutation. The whole flow reads as <= 2 waves and every card
#      rests on its solved slot.
#   3. THE GROUP STAGGER RANGE (the owner: "make max is 2.0s instead of
#      0.3s"): the knob clamps to [0, 2.0] and applies live.
#   4. THE SPEED SCALE (the owner: "make the general animations
#      dependent on selection list of items instant, fast, normal,
#      slow"): every flight's duration scales with the factor; at
#      INSTANT the flight lands at once and its promises fire exactly
#      once (nothing visibly tweens); the director's managed delays
#      scale with it.
#   5. THE BURST ARRIVAL SOLVE RUNS AT THE FIRST MEMBER (the owner:
#      "hand cards not rearanged realtime ... should be with all
#      cases"): two staggered deck->hand moves rearrange the row within
#      the FIRST member's own frame - the resting cards glide to their
#      FINAL slots immediately, never after the last member.
#
#   godot --headless --path . res://tests/r69_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r69] probe ready")
        seed(20261217)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "R69Check",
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
        await _check_stagger_range()
        await _check_speed_scale()
        await _check_deck_return_cycle()
        await _check_fused_resort_millennium()
        await _check_fused_resort_add_then_shuffle()
        await _check_burst_arrival_first_member_solve()
        print("r69 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r69] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        print("[r69] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


# ---------- 3. the stagger range ----------
func _check_stagger_range() -> void:
        AppSettings.set_setting("duel_move_stagger", 0.08)
        _eq("stagger: the default is 0.08 s", absf(view._move_stagger() - 0.08) < 0.001, true)
        AppSettings.set_setting("duel_move_stagger", 2.0)
        _eq("stagger: 2.0 s applies (the owner's new max)",
                                        absf(view._move_stagger() - 2.0) < 0.001, true)
        AppSettings.set_setting("duel_move_stagger", 3.5)
        _eq("stagger: above the range clamps to 2.0 s", view._move_stagger() <= 2.001, true)
        AppSettings.set_setting("duel_move_stagger", 0.0)
        _eq("stagger: 0 stays the plain serial group", view._move_stagger() <= 0.005, true)
        AppSettings.set_setting("duel_move_stagger", 0.08)


# ---------- 4. the speed scale ----------
func _check_speed_scale() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if hand0.is_empty():
                _eq("scale: enough hand cards", true, false)
                return
        var card = hand0[0]
        var cv: DuelCardView = view._views.get(card, null)
        if cv == null:
                _eq("scale: the hand card has a view", true, false)
                return
        # SLOW: a retarget flight's measured duration scales at 1.6
        scene._refresh_anim_speed_scale()
        AppSettings.set_setting("duel_anim_speed", 3)  # Slow
        scene._refresh_anim_speed_scale()
        _eq("scale: the view factor follows the Slow setting",
                                        absf(view.anim_speed_scale - 1.6) < 0.001, true)
        var t0 := Time.get_ticks_msec()
        cv.animate_to(cv.position + Vector3(0.2, 0, 0), cv.rotation, 0.30)
        var waited := 0.0
        while waited < 4.0 and cv.is_animating():
                await get_tree().process_frame
                waited += get_process_delta_time()
        var slow_span := Time.get_ticks_msec() - t0
        _eq("scale: a 0.30 s flight at Slow takes >= 0.45 s",
                                        slow_span >= 450, true)
        # FAST: the same flight runs at 0.55
        AppSettings.set_setting("duel_anim_speed", 1)  # Fast
        scene._refresh_anim_speed_scale()
        t0 = Time.get_ticks_msec()
        cv.animate_to(cv.position - Vector3(0.2, 0, 0), cv.rotation, 0.30)
        waited = 0.0
        while waited < 4.0 and cv.is_animating():
                await get_tree().process_frame
                waited += get_process_delta_time()
        var fast_span := Time.get_ticks_msec() - t0
        _eq("scale: the Fast flight is shorter than the Slow one",
                                        fast_span < slow_span, true)
        # INSTANT: the flight lands at once, the promise fires immediately
        var fired := {"done": false}
        AppSettings.set_setting("duel_anim_speed", 0)  # Instant
        scene._refresh_anim_speed_scale()
        _eq("scale: Instant drives the view factor to 0",
                                        view.anim_speed_scale <= 0.005, true)
        cv.animate_to(cv.position + Vector3(0.5, 0, 0), cv.rotation, 0.30)
        cv.defer_flight_done(func() -> void: fired["done"] = true)
        _eq("scale: an Instant request lands at once (no tween)",
                                        cv.is_animating(), false)
        _eq("scale: the Instant landing fires the completion promise",
                                        bool(fired["done"]), true)
        # restore
        AppSettings.set_setting("duel_anim_speed", 2)  # Normal
        scene._refresh_anim_speed_scale()
        _eq("scale: Normal restores the 1.0 factor",
                                        absf(view.anim_speed_scale - 1.0) < 0.001, true)
        await get_tree().create_timer(0.05).timeout


# ---------- 1. the deck return -> shuffle -> draw cycle ----------
func _check_deck_return_cycle() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if hand0.size() < 3:
                _eq("cycle: enough hand cards", true, false)
                return
        var a = hand0[0]
        var deck_n0: int = deck0.size()
        # the return (hand -> deck bottom, exactly as the engine reports it)
        var ev_ret := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(a.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(a.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                        "reason": C.REASON_EFFECT}
        state.apply_event(ev_ret)
        scene.seq.enqueue_batch([ev_ret])
        await _wait_timeline_drained()
        var av: DuelCardView = view._views.get(a, null)
        _eq("cycle: the returned card rests IN the deck list (its own view)",
                                        av != null and av.loc == C.LOCATION_DECK and not av.is_animating(), true)
        var badge_l: Label3D = view._pile_badges.get("0/%d" % C.LOCATION_DECK, null)
        _eq("cycle: the deck badge absorbed it",
                                        badge_l == null or int(badge_l.text) >= deck_n0, true)
        # THE SHUFFLE: the mirror list randomizes (known order must break)
        var order_before: Array = []
        for c in (state.zones[0][C.LOCATION_DECK] as Array):
                order_before.append(int(c.seq))
        var ev_sh := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
        state.apply_event(ev_sh)
        scene.seq.enqueue_batch([ev_sh])
        await _wait_timeline_drained()
        var seq0_valid := true
        var deck_now: Array = state.zones[0][C.LOCATION_DECK]
        for i in deck_now.size():
                if int(deck_now[i].seq) != i:
                        seq0_valid = false
        _eq("cycle: the shuffle re-stamps the mirror list (seq follows array)",
                                        seq0_valid, true)
        # THE DRAW-BACK: the engine drew THE RETURNED CARD - the mirror must
        # pop THE SAME OBJECT (not a restamped innocent)
        var ev_draw := {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": [{"code": int(a.code), "pos": int(a.pos)}]}
        state.apply_event(ev_draw)
        scene.seq.enqueue_batch([ev_draw])
        _eq("cycle: the drawn card IS the returned object (draw by code)",
                                        state.zones[0][C.LOCATION_HAND].has(a), true)
        _eq("cycle: the deck dropped it again (remove from deck list)",
                                        not (state.zones[0][C.LOCATION_DECK] as Array).has(a), true)
        await _wait_timeline_drained()
        av = view._views.get(a, null)
        _eq("cycle: the returned card's OWN view came back to the hand",
                                        av != null and av.loc == C.LOCATION_HAND and not av.is_animating(), true)
        if av != null:
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, a),
                                view.presented_hand_cards(0).size())
                _eq("cycle: the returning view rests on its solved hand slot",
                                                av.position.distance_to(slot) < 0.06, true)


# ---------- 2. the fused resort: the millennium placement flow ----------
func _check_fused_resort_millennium() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if hand0.size() < 4:
                _eq("fused: enough hand cards", true, false)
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
        _eq("fused: the queued-shuffle flag is up for the move",
                                        view.shuffle_pending(0), true)
        var wc := WaveCounter.new()
        var waited := 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                wc.sample(view, 0)
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        # ROUND 71 (the owner's new spec): the leaver's close rides its flight as
        # the PARALLEL DISPLACEMENT (not a resort); the shuffle still plays
        # its ONE gather+deal.
        _eq("fused: the displacement + the ONE resort (<= 3 waves)",
                        wc.waves <= 3, true)
        _eq("fused: the leaver rests in the SZONE",
                                        view._views.get(leaver) != null
                                        and view._views.get(leaver).loc == C.LOCATION_SZONE, true)
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _eq("fused: the deal APPLIED the engine's permutation", order, codes_rev)
        _eq("fused: the flag released after the drain", view.shuffle_pending(0), false)


# ---------- 2b. the fused resort: the add-then-shuffle flow ----------
func _check_fused_resort_add_then_shuffle() -> void:
        var state = scene.driver.state
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if deck0.size() < 3 or (state.zones[0][C.LOCATION_HAND] as Array).size() < 1:
                _eq("fusedadd: enough cards", true, false)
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
        # ROUND 70 (the owner's redefined flow): the adds fly to the APPEND
        # edge (their own arrival flights), and the auto-shuffle then runs
        # the ONE gather+deal resort after them - at most THREE wave counts
        # (the adds, the gather, the deal); the r69 "<= 2" measured the
        # retired flight-start solve + pre-gather merge
        _eq("fusedadd: the adds' flights + the ONE post-add resort"
                                        + " (<= 3 waves - was the 3-loop class)", wc.waves <= 3, true)
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _eq("fusedadd: the deal APPLIED the engine's permutation", order, codes)
        var row_off := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        row_off += 1
        _eq("fusedadd: every card rests on its solved slot after the drain",
                                        row_off, 0)


# ---------- 5. the burst arrival solve at the FIRST member ----------
func _check_burst_arrival_first_member_solve() -> void:
        var state = scene.driver.state
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if deck0.size() < 4:
                _eq("firstsolve: enough deck cards", true, false)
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
        scene.seq.enqueue_batch([ev1, ev2])
        # the resting row cards must START their rearrangement glide within the
        # FIRST member's own event frame (realtime), not after the last member
        var moved_by_first_frame := false
        var first_member_seen := false
        var waited := 0.0
        var resting_moving := 0
        while waited < 25.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
                if not first_member_seen and bool(ev1.get("_burst_delay", -1.0) >= 0.0):
                        # the burst stamped its members: the first member's playback ran
                        first_member_seen = true
                        # sample the RESTING cards the frame after: at least one of them
                        # must already be re-aimed (a live tween toward a shifted slot)
                        await get_tree().process_frame
                        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                                if card == c1 or card == c2:
                                        continue
                                var cv: DuelCardView = view._views.get(card, null)
                                if cv == null:
                                        continue
                                if cv.is_animating():
                                        resting_moving += 1
                        moved_by_first_frame = resting_moving > 0
        await _wait_timeline_drained()
        _eq("firstsolve: the burst collected the two arrivals", first_member_seen, true)
        # ROUND 71 (the owner's NEW spec - the r70 hold RETIRED): the resting row
        # DISPLACES at the adds' own flight start - "when adding or drawing
        # new card(s) ... should be hand cards dynamic displacement just in
        # time parallel to the card(s) movement" - so at least one resting
        # card must already be re-aimed by the frame after the first deal.
        _eq("firstsolve: the resting row DISPLACED with the adds' flights"
                        + " (%d moving at the first frame)", moved_by_first_frame, true)
        var off := 0
        for card in (state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        off += 1
        _eq("firstsolve: every card rests on its solved slot after the burst",
                                        off, 0)


# ---------- shared waits (the r65/r67 idioms) ----------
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


## How many distinct ANIMATION WAVES swept side p's hand cards: the
## count of 0 -> N animating-card transitions, sampled every frame.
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
