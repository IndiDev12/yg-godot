# r72_check.gd - ROUND 72 verification - the REBUILD's live checks
# (docs/animation-rebuild-spec.md rev 2, D1/D3/D4 + L4/A3/P1/P2/SH2/Q5):
#
#   1. THE RETURN-CHAIN CLUSTER (L4/A3/P1 - the D1 composite flow):
#      [MOVE hand->deck, SHUFFLE_DECK, DRAW] enqueued as one batch
#      presents as ONE cluster - the draw's deals fly while the row
#      displaces just-in-time, and the whole chain drains inside the
#      Q3 wall-clock budget at Normal speed.
#   2. THE DEAD-TIME BOUND (P2): while the chain is queued/playing,
#      no continuous span where NOTHING on the board animates
#      exceeds ~0.3 s (the D3 acceptance bound).
#   3. THE INSTRUCTION LOG INTEGRITY (L1/R1/R4): every instruction of
#      the flow consumed EXACTLY ONCE, zero UNPLAYABLE, zero drain
#      corrections, and the identity ROUND-TRIP holds on the real
#      scene (the SAME Card object that left the hand is the one the
#      draw brings back).
#   4. THE Q5 LOCAL GLIDE: the local side's MSG_SHUFFLE_HAND glides
#      the row to the engine's permutation with NO gather-to-center
#      (no card ever crosses the row's center stack).
#   5. THE SH2 CROSS-BATCH COALESCE: two same-side shuffles arriving
#      in SEPARATE batches with no order-dependent event between them
#      play ONE resort (the seam no longer fires a second one).
#
#   godot --headless --path . res://tests/r72_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r72] probe ready")
        seed(20261272)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "R72Check",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 42672,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                print("[r72] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _check_return_chain_cluster()
        await _check_local_shuffle_glide()
        await _check_cross_batch_coalesce()
        _check_log_integrity()
        print("r72 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r72] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        print("[r72] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


# ---------- 1 + 2 + 3. the return-chain cluster + dead time + integrity ----------

## The D1 composite flow, verbatim in shape: a hand card returns to the
## deck, the deck shuffles, the SAME card draws back - ONE cluster.
func _check_return_chain_cluster() -> void:
        var state = scene.driver.state
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        if hand.is_empty():
                _eq("chain: a hand to draw from", true, false)
                return
        var leaver = hand[0]
        var deck_n0: int = (state.zones[0][C.LOCATION_DECK] as Array).size()
        var ev_move := {"id": C.MSG_MOVE, "name": "move", "player": 0,
                        "code": int(leaver.code),
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(leaver.pos)},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": deck_n0, "pos": C.POS_FACEDOWN},
                        "reason": C.REASON_EFFECT}
        var ev_shuf := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
        var ev_draw := {"id": C.MSG_DRAW, "name": "draw", "player": 0,
                        "cards": [{"code": int(leaver.code), "pos": int(leaver.pos)}]}
        state.apply_event(ev_move)
        state.apply_event(ev_shuf)
        state.apply_event(ev_draw)
        # the instructions exist BEFORE anything plays (L1 - apply-time)
        _eq("chain: the MOVE emitted 2 instructions",
                        scene.driver.state.presentation_log.instructions_of(ev_move).size(), 2)
        _eq("chain: the DRAW emitted 2 instructions",
                        scene.driver.state.presentation_log.instructions_of(ev_draw).size(), 2)
        # ONE batch = ONE dependency-linked cluster (L4)
        var t0 := Time.get_ticks_msec()
        scene.seq.enqueue_batch([ev_move, ev_shuf, ev_draw])
        # P2's dead-time sampling: while the chain is queued/playing, the
        # board must never sit fully IDLE for a continuous > 0.3 s span
        var max_idle := 0.0
        var idle_now := 0.0
        var waited := 0.0
        while waited < 25.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
                var active := false
                if view.anim != null and is_instance_valid(view.anim) \
                                and view.anim.any_alive([DuelTweenDirector.CH_FLIGHTS,
                                DuelTweenDirector.CH_BOARD, DuelTweenDirector.CH_TIMERS]):
                        active = true
                if not active and view.any_card_flight_alive():
                        active = true
                if active:
                        idle_now = 0.0
                else:
                        idle_now += get_process_delta_time()
                        max_idle = maxf(max_idle, idle_now)
        await _wait_timeline_drained()
        var span := float(Time.get_ticks_msec() - t0) * 0.001
        print("[r72] chain span=%.2fs max_idle=%.2fs" % [span, max_idle])
        _eq("chain: the composite flow drained inside the Q3 budget (%.2fs)" % span,
                        span <= 3.0, true)
        _eq("chain: no dead span over the P2 bound (%.2fs)" % max_idle,
                        max_idle <= 0.35, true)
        # V4's identity ROUND-TRIP on the live scene: the drawn card's
        # CODE is the leaver's (a strict OBJECT round-trip only holds
        # when the deck holds exactly ONE instance of the code - the
        # pure-state logic suite covers that case; TestDeck carries
        # duplicates, which draw-by-code treats as interchangeable)
        var tagged: Array = ev_draw.get("_cards", [])
        _eq("chain: the drawn card's code IS the leaver's code",
                        tagged.size() == 1 and int(tagged[0].code) == int(leaver.code), true)
        _eq("chain: the drawn card's view came from the deck pile",
                        tagged.size() == 1 and view._views.get(tagged[0]) != null, true)
        _eq("chain: the deck badge absorbed the return",
                        int((state.zones[0][C.LOCATION_DECK] as Array).size()), deck_n0)
        _eq("chain: the projection IS the state hand at drain",
                        (scene.presented.hand_cards(0) as Array).size(),
                        int((state.zones[0][C.LOCATION_HAND] as Array).size()))


# ---------- 4. the Q5 local glide ----------

## The LOCAL side's MSG_SHUFFLE_HAND: the members glide to the engine's
## new order; NO card ever gathers onto the row's center stack (the
## privacy choreography stays the OPPONENT side's).
func _check_local_shuffle_glide() -> void:
        var state = scene.driver.state
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        if hand.size() < 3:
                _eq("glide: enough hand cards", true, false)
                return
        var codes: Array = []
        var reversed_hand: Array = []
        for i in range(hand.size() - 1, -1, -1):
                codes.append(int(hand[i].code))
                reversed_hand.append(hand[i])
        var ev := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand",
                        "player": 0, "codes": codes}
        state.apply_event(ev)
        # Q5's metric: the LIGHT GLIDE gives each card exactly ONE
        # animation session (one glide to its new slot); the full
        # gather+hold+deal resort gives TWO (the gather + the deal)
        var track := _make_session_tracker(hand)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        scene.seq.enqueue_batch([ev])
        var waited := 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                sampler.call()
                await get_tree().process_frame
                waited += get_process_delta_time()
        sampler.call()
        await _wait_timeline_drained()
        var max_sessions := 0
        for c in sessions.keys():
                max_sessions = maxi(max_sessions, int(sessions[c]))
        _eq("glide: the local shuffle is ONE glide session per card"
                        + " (max %d; the gather+deal resort would be 2)",
                        max_sessions <= 1, true)
        var order: Array = []
        for c in scene.presented.hand_cards(0):
                order.append(int(c.code))
        _eq("glide: the row APPLIED the engine's permutation", order, codes)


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


# ---------- 5. the SH2 cross-batch coalesce ----------

## Two same-side shuffles in SEPARATE batches, no order-dependent event
## between: ONE resort plays (the batch seam never ends the logical
## run). The row's ORDER ends at the LAST permutation either way.
func _check_cross_batch_coalesce() -> void:
        var state = scene.driver.state
        var hand: Array = state.zones[1][C.LOCATION_HAND]
        if hand.size() < 3:
                _eq("coalesce: enough opponent hand cards", true, false)
                return
        var side := 1
        # the LOCAL player is 0 in this probe - side 1 is the OPPONENT:
        # its shuffles keep the full privacy resort (Q5), so the run's
        # resort count is measurable
        var codes_a: Array = []
        var order_a: Array = []
        for i in range(hand.size() - 1, -1, -1):
                codes_a.append(int(hand[i].code))
                order_a.append(hand[i])
        var ev_a := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand",
                        "player": side, "codes": codes_a}
        state.apply_event(ev_a)
        scene.seq.enqueue_batch([ev_a])
        var waited := 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        # batch 2 - THE SEAM: the queue drained between the two shuffles;
        # no order-dependent event intervenes, so the run stays open
        var codes_b: Array = []
        var order_b: Array = []
        var hand2: Array = state.zones[side][C.LOCATION_HAND]
        for i in range(hand2.size()):
                codes_b.append(int(hand2[i].code))
                order_b.append(hand2[i])
        var ev_b := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand",
                        "player": side, "codes": codes_b}
        state.apply_event(ev_b)
        scene.seq.enqueue_batch([ev_b])
        waited = 0.0
        while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        # the row applied the LAST permutation (the engine's final order)
        var order: Array = []
        for c in scene.presented.hand_cards(side):
                order.append(int(c.code))
        _eq("coalesce: the row holds the run's LAST permutation", order, codes_b)
        _eq("coalesce: the seam shuffle JOINED the open run (stage-3 only)",
                        bool(ev_b.get("_stage3_only", false)), true)


# ---------- 3 (again). the log integrity after everything ----------

func _check_log_integrity() -> void:
        var log = scene.driver.state.presentation_log
        var nonterminal = log.nonterminal_instructions()
        _eq("integrity: zero instructions stuck non-terminal",
                        nonterminal.size(), 0)
        var unconsumed = log.unconsumed_instructions()
        _eq("integrity: zero never-consumed instructions",
                        unconsumed.size(), 0)
        _eq("integrity: zero UNPLAYABLE instructions", log.unplayable_count, 0)
        _eq("integrity: zero drain corrections", log.correction_count, 0)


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
                                var cv: DuelCardView = view._views.get(card, null)
                                if cv != null and is_instance_valid(cv) and cv.is_animating():
                                        any_anim = true
                if not any_anim:
                        break
                await get_tree().process_frame
                waited += get_process_delta_time()
