# r66_anim_check.gd - ROUND 66 verification - THE ANIMATION DIRECTOR:
# the rebuilt tween system's ONE registry, checked in isolation and
# against the LIVE duel scene:
#
#   1. REGISTRY / EXACTLY-ONCE: a tracked tween is alive in its channel
#      until its finished signal; the payload fires exactly once and
#      the final-state snap does NOT run on a natural finish.
#   2. THE PER-OBJECT CLAIM: re-tracking the same (owner, key) snaps the
#      previous entry exactly once (final + payload) and the new entry
#      owns the slot.
#   3. MANAGED DELAYS: the callback fires exactly once - at the natural
#      end, at a kill_key snap, and at a snap_channels pass (the skip);
#      a lost tween never swallows it.
#   4. THE WATCHDOG: a wedged (speed-0) entry is snapped within the
#      bound; the channel goes quiet.
#   5. FLIGHT-HANDLE SEMANTICS (bare card, the untracked fallback path):
#      the completion promise fires exactly once; a REPLACEMENT flight
#      transfers the unresolved promises; an INSTANT relayout resolves
#      everything at once; a DELAYED take-over never fires the new
#      deferral at the OLD flight's end (the early-fire leak is dead);
#      finish_flight_now lands the card on its recorded target.
#   6. LIVE SCENE: the view owns a director; after the opening drains
#      the barrier channels are QUIET; a real hand card's flight
#      registers in the flights channel; a card view FREED mid-flight
#      drains the hand ledger by itself (the anti-wedge guarantee).
#
#   godot --headless --path . res://tests/r66_anim_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r66] probe ready")
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        var dir := DuelTweenDirector.new()
        add_child(dir)
        await _check_registry_unit(dir)
        await _check_claim_unit(dir)
        await _check_delay_unit(dir)
        await _check_watchdog_unit(dir)
        await _check_flight_handle_unit()
        await _check_live_scene()


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        print("[r66] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


# ---------- 1. the registry: alive until finished, payload once ------
func _check_registry_unit(dir: DuelTweenDirector) -> void:
        var node := Node.new()
        add_child(node)
        var hits := {"payload": 0, "final": 0}
        var tw := node.create_tween()
        tw.tween_interval(0.05)
        var fin := func() -> void: hits["final"] = int(hits["final"]) + 1
        var pay := func() -> void: hits["payload"] = int(hits["payload"]) + 1
        dir.track(tw, DuelTweenDirector.CH_FX, node, fin, &"", pay)
        _eq("registry: the channel holds the live tween",
                        dir.is_alive(DuelTweenDirector.CH_FX), true)
        for _i in 12:
                await get_tree().process_frame
        _eq("registry: a natural finish empties the channel",
                        dir.is_alive(DuelTweenDirector.CH_FX), false)
        _eq("registry: the payload fired exactly once",
                        int(hits["payload"]), 1)
        _eq("registry: a natural finish never runs the SNAP callable",
                        int(hits["final"]), 0)
        node.queue_free()


# ---------- 2. the per-object claim ----------------------------------
func _check_claim_unit(dir: DuelTweenDirector) -> void:
        var node := Node.new()
        add_child(node)
        var first := {"snapped": 0}
        var tw1 := node.create_tween()
        tw1.tween_interval(10.0)
        var fin1 := func() -> void: first["snapped"] = int(first["snapped"]) + 1
        dir.track(tw1, DuelTweenDirector.CH_ECHO, node, fin1, &"main")
        _eq("claim: the first entry is alive", dir.is_alive(DuelTweenDirector.CH_ECHO), true)
        var tw2 := node.create_tween()
        tw2.tween_interval(10.0)
        dir.track(tw2, DuelTweenDirector.CH_ECHO, node, Callable(), &"main")
        _eq("claim: re-tracking snapped the FIRST entry exactly once",
                        int(first["snapped"]), 1)
        _eq("claim: the first tween died with its entry", tw1.is_valid(), false)
        _eq("claim: the SECOND entry owns the slot", tw2.is_valid(), true)
        dir.kill_key(node, &"main")
        _eq("claim: kill_key resolves the current claim", tw2.is_valid(), false)
        _eq("claim: the claim slot is empty after the kill",
                        dir.is_alive(DuelTweenDirector.CH_ECHO), false)
        node.queue_free()


# ---------- 3. the managed delays ------------------------------------
func _check_delay_unit(dir: DuelTweenDirector) -> void:
        var hits := {"a": 0, "b": 0, "c": 0}
        var cb_a := func() -> void: hits["a"] = int(hits["a"]) + 1
        var cb_b := func() -> void: hits["b"] = int(hits["b"]) + 1
        var cb_c := func() -> void: hits["c"] = int(hits["c"]) + 1
        # natural
        dir.delay(0.05, DuelTweenDirector.CH_TIMERS, cb_a)
        _eq("delay: a pending delay is alive in the channel",
                        dir.is_alive(DuelTweenDirector.CH_TIMERS), true)
        for _i in 12:
                await get_tree().process_frame
        _eq("delay: the natural delay fired exactly once", int(hits["a"]), 1)
        _eq("delay: the channel emptied", dir.is_alive(DuelTweenDirector.CH_TIMERS), false)
        # killed through the claim
        var owner_a := Node.new()
        var owner_b := Node.new()
        add_child(owner_a)
        add_child(owner_b)
        dir.delay(10.0, DuelTweenDirector.CH_TIMERS, cb_b, &"auto", owner_a)
        dir.delay(10.0, DuelTweenDirector.CH_TIMERS, cb_b, &"auto", owner_a)
        dir.kill_key(owner_a, &"auto")
        _eq("delay: the claim-killed delays resolved exactly once",
                        int(hits["b"]), 1)
        # the snap_channels pass (skip)
        dir.delay(10.0, DuelTweenDirector.CH_TIMERS, cb_c)
        _eq("delay: the channel holds the pending skip target",
                        dir.is_alive(DuelTweenDirector.CH_TIMERS), true)
        dir.snap_channels([DuelTweenDirector.CH_TIMERS])
        _eq("delay: the skip pass ran the pending work exactly once",
                        int(hits["c"]), 1)
        _eq("delay: the channel is quiet after the skip",
                        dir.is_alive(DuelTweenDirector.CH_TIMERS), false)
        owner_a.queue_free()
        owner_b.queue_free()


# ---------- 4. the watchdog ------------------------------------------
func _check_watchdog_unit(dir: DuelTweenDirector) -> void:
        var node := Node.new()
        add_child(node)
        var snapped := {"n": 0}
        var tw := node.create_tween()
        tw.tween_interval(30.0)
        tw.set_speed_scale(0.0)   # never advances - a wedged entry
        var fin := func() -> void: snapped["n"] = int(snapped["n"]) + 1
        dir.track(tw, DuelTweenDirector.CH_FLIGHTS, node, fin)
        var waited := 0.0
        while dir.is_alive(DuelTweenDirector.CH_FLIGHTS) and waited < 8.0:
                await get_tree().process_frame
                waited += get_process_delta_time()
        _eq("watchdog: the wedged entry was snapped within the bound",
                        dir.is_alive(DuelTweenDirector.CH_FLIGHTS), false)
        _eq("watchdog: the snap callable ran exactly once", int(snapped["n"]), 1)
        node.queue_free()


# ---------- 5. the flight-handle semantics (bare card path) ----------
func _check_flight_handle_unit() -> void:
        var cover := DuelView3D.make_outline_texture()
        var card := DuelCardView.new(900001, cover)
        add_child(card)
        # the completion promise fires exactly once at the flight's end
        var fired := {"n": 0}
        card.animate_to(Vector3(3.0, 1.0, -1.0), Vector3.ZERO, 0.12)
        _eq("handle: the flight reports animating", card.is_animating(), true)
        card.defer_flight_done(func() -> void:
                        fired["n"] = int(fired["n"]) + 1
        )
        for _i in 20:
                if not card.is_animating():
                        break
                await get_tree().process_frame
        _eq("handle: the promise fired exactly once at the end",
                        int(fired["n"]), 1)
        _eq("handle: the flight finished at the target",
                        card.position.distance_to(Vector3(3.0, 1.0, -1.0)) < 0.02, true)
        # a REPLACEMENT flight transfers the unresolved promises
        card.animate_to(Vector3(0.0, 1.0, -1.0), Vector3.ZERO, 30.0)
        card.defer_flight_done(func() -> void:
                        fired["n"] = int(fired["n"]) + 10
        )
        _eq("handle: the transfer keeps the card animating", card.is_animating(), true)
        card.animate_to(Vector3(1.0, 1.0, -1.0), Vector3.ZERO, 0.1)   # the replacement
        for _i in 20:
                if not card.is_animating():
                        break
                await get_tree().process_frame
        _eq("handle: the transferred promise fired ONCE at the NEW flight's end",
                        int(fired["n"]), 11)
        # an INSTANT relayout resolves everything at once
        card.animate_to(Vector3(0.0, 1.0, -1.0), Vector3.ZERO, 30.0)
        card.defer_flight_done(func() -> void:
                        fired["n"] = int(fired["n"]) + 100
        )
        card.animate_to(Vector3(2.0, 1.0, -1.0), Vector3.ZERO, 0.1, true)
        _eq("handle: the instant relayout resolves at once",
                        int(fired["n"]), 111)
        _eq("handle: the instant relayout landed the card",
                        card.position.distance_to(Vector3(2.0, 1.0, -1.0)) < 0.02, true)
        # the DELAYED take-over: the new deferral NEVER fires at the OLD
        # flight's end (the early-fire leak is dead)
        card.animate_to(Vector3(0.0, 1.0, -1.0), Vector3.ZERO, 0.12)
        var old_done := {"n": 0}
        card.defer_flight_done(func() -> void:
                        old_done["n"] = int(old_done["n"]) + 1
        )
        card.animate_shuffle_to(Vector3(1.0, 1.0, -1.0), Vector3.ZERO, 0.1, 0.25)
        var new_done := {"n": 0}
        card.defer_flight_done(func() -> void:
                        new_done["n"] = int(new_done["n"]) + 1
        )
        # ROUND 68: a TIME-bounded wait - the frame-count loops could not
        # hold headless frame rates (40 frames is ~0.04 s at headless
        # speed, far below the take-over's 0.35 s span)
        var wait_a := 0.0
        while wait_a < 3.0 and card.is_animating():
                await get_tree().process_frame
                wait_a += get_process_delta_time()
        _eq("handle: the OLD flight's promise fired at its own end",
                        int(old_done["n"]), 1)
        _eq("handle: the NEW deferral fired at the NEW flight's end - never early",
                        int(new_done["n"]), 1)
        # finish_flight_now lands the card on its recorded target
        card.animate_to(Vector3(-3.0, 1.0, -1.0), Vector3.ZERO, 30.0)
        card.finish_flight_now()
        _eq("handle: the watchdog snap lands on the recorded target",
                        card.position.distance_to(Vector3(-3.0, 1.0, -1.0)) < 0.02, true)
        _eq("handle: the snapped card rests", card.is_animating(), false)
        card.queue_free()


# ---------- 6. the live scene -----------------------------------------
func _check_live_scene() -> void:
        DuelSession.set_config({
                "nickname": "R66Check",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 42166,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                _eq("live: the view exists", true, false)
        else:
                _eq("live: the view owns an animation director",
                                view.anim is DuelTweenDirector, true)
                # the opening drains
                var waited := 0.0
                var stable := 0.0
                while waited < 40.0 and stable < 1.2:
                        if scene._event_queue.is_empty() and not scene._timeline_active:
                                stable += get_process_delta_time()
                        else:
                                stable = 0.0
                        await get_tree().process_frame
                        waited += get_process_delta_time()
                for _i in 10:
                        await get_tree().process_frame
                _eq("live: the barrier channels are QUIET after the drain",
                                view.anim.board_quiet(), true)
                _eq("live: the controller is idle",
                                scene.seq.is_busy(), false)
                # a real hand card's flight registers in the flights channel
                var hand0: Array = view.state.zones[0][C.LOCATION_HAND]
                if not hand0.is_empty():
                        var cv: DuelCardView = view._views.get(hand0[0], null)
                        if cv != null:
                                cv.animate_to(cv.position + Vector3(0.4, 0.0, 0.0),
                                                cv.rotation, 0.2)
                                _eq("live: a hand flight registers in the channel",
                                                view.anim.is_alive(DuelTweenDirector.CH_FLIGHTS), true)
                                for _i in 30:
                                        if not cv.is_animating():
                                                break
                                        await get_tree().process_frame
                                _eq("live: the channel quiets when the flight lands",
                                                view.anim.is_alive(DuelTweenDirector.CH_FLIGHTS), false)
                        else:
                                _eq("live: the hand card has a view", true, false)
                else:
                        _eq("live: the opening hand is dealt", true, false)
                # a card view FREED mid-flight drains the ledger by ITSELF
                # (the director fires the dead flight's promises)
                var cover := DuelView3D.make_outline_texture()
                var stray := DuelCardView.new(900002, cover)
                view.cards_root.add_child(stray)
                stray.animate_to(Vector3(0.0, 1.0, -2.0), Vector3.ZERO, 30.0)
                view.hand_anim.register_hand_arrival(0, stray)
                _eq("live: the freed-card probe holds the ledger",
                                view.hand_anim.side_group_active(0), true)
                stray.queue_free()
                var drained := 0.0
                while view.hand_anim.side_group_active(0) and drained < 3.0:
                        await get_tree().process_frame
                        drained += get_process_delta_time()
                _eq("live: a card freed mid-flight drains the ledger (NO wedge)",
                                view.hand_anim.side_group_active(0), false)
                # ROUND 68: the drain's settle may start idempotent glides (the
                # earlier hand-flight probe left a real card 0.4 units OFF its
                # solved slot on purpose - the settle glides it back). Wait the
                # board quiet, time-bounded - the assertion is NO WEDGE, never
                # "quiet within one frame"
                var quiet_t := 0.0
                while quiet_t < 4.0 and not view.anim.board_quiet():
                        await get_tree().process_frame
                        quiet_t += get_process_delta_time()
                _eq("live: the whole board is quiet after the probe",
                                view.anim.board_quiet(), true)
        print("r66 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r66] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)
