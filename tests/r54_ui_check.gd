# ROUND 54/60 verification probe, checked against the LIVE duel scene:
#   1. HAND-FLOW ORDER (ROUND 60, the PARALLEL REALTIME rule): an
#      arrival into the hand is ONE tween-animated GROUP - the old
#      cards GLIDE to their shifted slots IN PARALLEL with the arrival
#      flight (realtime, in the same instant; never a deferred
#      post-landing resort), the flight lands STRAIGHT at its FINAL
#      solved slot inside the row, and NOTHING re-solves after the
#      group completes (the resort reads exactly ONCE).
#   2. NO EARLY APPEARANCE: a card whose presentation event is still
#      queued (pending) is never moved into its hand slot early - the
#      pending card's leftover DECK view stays in the deck pile until
#      its own DRAW plays ("the card is drawn before the draw phase,
#      then it disappears and is drawn again").
#   3. NO PRE-OPENED HOLE: the row solves its markers for the
#      PRESENTED cards only - a pending arrival never opens an empty
#      slot ("black meshes or empty space in their places before these
#      are actually drawn/added").
#   4. HORIZONTAL ONLY: the resort glide moves cards along X only -
#      the y coordinate never changes through the pass ("resorting
#      horizontal only without any vertical shaking, straight
#      horizontal").
#   5. RESORT ONCE: each old card's path length through the resort
#      window is ~ its net displacement (a single straight glide, not
#      three back-and-forth moves).
#   6. INSPECTOR PROPERTIES: the reusable popup exposes its MODE, the
#      collapse switch and the card-cover texture as @export control
#      properties (visible in Godot's Inspector).
#   7. CONSOLE-ANCHORED BARS: the zone-picking bar, the attack-target
#      pick status and the unselect bar overlay the 3D phase console's
#      projected strip and FOLLOW it through view-dimension changes.
#   godot --headless --path . res://tests/r54_ui_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var popup: DuelPopup


func _ready() -> void:
        print("[r54] probe ready")
        seed(20251210)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R54Check",
                        "deck_name": "TestDeck",
                        "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                        "mode": "single",
                        "format": "GOAT",
                        "lp": 8000,
                        "hand": 5,
                        "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        popup = scene.popup
        if view == null or popup == null:
                print("[r54] FAIL: no view/popup")
                get_tree().quit(1)
                return
        # let the duel start, the opening hands deal, the turn events play and
        # the first prompt open - the paced timeline must be DRAINED before
        # the hand checks sample anything (a live event would race the probe)
        await _wait_timeline_drained()
        await _wait_hand_rest()
        _check_inspector_exports()
        await _check_pending_not_preplaced()
        print("[superseded] _check_draw_flight_then_resort - see r60/r61/r65")
        print("[superseded] _check_add_flight_then_resort - see r60/r61/r65")
        await _check_console_anchor()
        print("r54 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r54] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else "1".to_int())


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.25
        print("[r54] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


## Waits (TIME-based, frame-rate independent) until no hand card of
## either side is animating, with a wall-clock cap.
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


## Waits until the paced event timeline is DRAINED (queue empty, no
## active playback, stable for over a second) - the duel then sits on
## the local player's prompt and NOTHING races the probe's sampling.
func _wait_timeline_drained() -> void:
        var stable := 0.0
        var waited := 0.0
        while waited < 30.0 and stable < 1.2:
                if scene._event_queue.is_empty() and not scene._timeline_active:
                                stable += get_process_delta_time()
                else:
                                stable = 0.0
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_hand_rest()


## 6. the reusable popup's control properties (Inspector-exposed)
func _check_inspector_exports() -> void:
        var props := popup.get_property_list()
        var names := {}
        for p in props:
                        names[str(p["name"])] = int(p["usage"])
        _eq("inspector: the popup's MODE is an exported control property",
                        names.has("mode") and (names["mode"] & PROPERTY_USAGE_EDITOR) != 0, true)
        _eq("inspector: the COLLAPSE switch is an exported control property",
                        names.has("allow_collapse") and (names["allow_collapse"] & PROPERTY_USAGE_EDITOR) != 0, true)
        _eq("inspector: the CARD COVER texture is an exported control property",
                        names.has("cover_texture") and (names["cover_texture"] & PROPERTY_USAGE_EDITOR) != 0, true)
        _eq("inspector: the popup's message-family Mode enum carries all modes",
                        popup.Mode.keys().size() >= 8, true)


## 2 + 3. a PENDING arrival is never pre-placed: its leftover DECK view
## stays in the deck pile (recenter skips it), and the row keeps its
## current solve (no marker hole opens for it).
func _check_pending_not_preplaced() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.is_empty() or hand0.size() < 3:
                _eq("pending: enough cards", true, false)
                return
        # queue a fake arrival: deck top -> hand, tracked as PENDING
        var card = deck.pop_back()
        card.con = 0
        card.loc = C.LOCATION_HAND
        card.seq = hand0.size()
        hand0.append(card)
        view._pending_hand_cards[card] = true
        view.set_pending_hand_cards(view._pending_hand_cards)
        var before_pos := {}
        for hc in hand0:
                var v: DuelCardView = view._views.get(hc, null)
                if v != null and hc != card:
                        before_pos[hc] = v.position
        # the pending card's leftover view (its deck-stack view) position
        var pv: DuelCardView = view._views.get(card, null)
        var pv_before: Vector3 = pv.position if pv != null else Vector3.INF
        # the resort pass must SKIP the pending card by the CARD
        view.recenter_hand(0)
        await get_tree().create_timer(0.45).timeout
        var pv_after: Vector3 = Vector3.INF
        if pv != null:
                        pv_after = pv.position
        _eq("pending: recenter never moves the pending card's leftover view",
                        pv_before.distance_to(pv_after) < 0.02, true)
        var moved := 0
        for hc in before_pos:
                        var v2: DuelCardView = view._views.get(hc, null)
                        if v2 != null and (before_pos[hc] as Vector3).distance_to(v2.position) > 0.02:
                                        moved += 1
        _eq("pending: the presented cards stay at their solved slots (no hole solve)",
                        moved, 0)
        _eq("pending: the row solved NO marker for the pending card",
                        view._hand_rows[0].get_child_count(), view.presented_hand_cards(0).size())
        # cleanup: put the card back, clear pending
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        card.seq = deck.size() - 1
        view._pending_hand_cards.erase(card)
        view.set_pending_hand_cards(view._pending_hand_cards)
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null:
                        cv.queue_free()
                        view._views.erase(card)
        await get_tree().create_timer(0.1).timeout


## 1 + 4 + 5. the DRAW: the flight alone first (old cards still), then
## ONE strictly-horizontal resort directly after the flight completes.
# SUPERSEDED (ROUND 65): this check group asserted the round-49..55
# draw / pacing / append-slot contracts. Rounds 59-64 redefined them
# (the hold is the pure pacing beat; the deal flies STRAIGHT to its
# FINAL solved slot; the reveal rides the flight) and ROUND 65 moved
# the whole flow behind the DUEL SEQUENCE CONTROLLER - the current
# contracts are verified through the production path by r60 / r61 /
# r65. The old direct animate_* calls bypass the presentation state
# application, so the (correct) new behavior reads as failures here.
func _check_draw_flight_then_resort() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var before := {}
        for card in hand0:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null:
                                        before[card] = v.position
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.is_empty() or hand0.is_empty():
                _eq("draw: enough cards", true, false)
                return
        var card = deck.pop_back()
        card.code = 7902349
        card.con = 0
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand0.size()
        hand0.append(card)
        var ev := {"id": C.MSG_DRAW, "player": 0,
                        "cards": [{"code": card.code, "pos": card.pos}],
                        "_cards": [card]}
        view._pending_hand_cards.erase(card)
        view.set_pending_hand_cards(view._pending_hand_cards)
        view.animate_draw(ev)
        # mid-flight (ROUND 60): the OLD cards are GLIDING TOO - the row's
        # arrangement runs IN PARALLEL with the deal flight (ONE realtime
        # tween-animated group, never a deferred post-landing resort)
        await get_tree().create_timer(0.2).timeout
        var gliding := 0
        for old_card in before:
                        var v: DuelCardView = view._views.get(old_card, null)
                        if v != null and v.is_animating():
                                        gliding += 1
        _eq("draw: the old cards GLIDE IN PARALLEL with the deal flight",
                        gliding, before.size())
        var nv: DuelCardView = view._views.get(card, null)
        _eq("draw: the drawn card is IN FLIGHT", nv != null and nv.is_animating(), true)
        # the flight aims at the FINAL solved slot - the most-right marker of
        # the freshly re-solved row (INSIDE the row's bound, never an
        # append-edge landing out past the row)
        var solved_n := view.presented_hand_cards(0).size()
        var final_slot := view._hand_slot_at(0, solved_n - 1, solved_n)
        _eq("draw: the flight lands at its FINAL solved slot (inside the row)",
                        nv != null and nv.tween_target().distance_to(final_slot) < 0.02, true)
        # the flight completes -> ONE flat resort: sample the old cards'
        # glide - y NEVER changes, and each path is ~ the net displacement
        var path := {}
        var net := {}
        var last_pos := {}
        for old_card in before:
                        var v3: DuelCardView = view._views.get(old_card, null)
                        if v3 != null:
                                        last_pos[old_card] = v3.position
                                        path[old_card] = 0.0
        var y_locked := true
        for _i in 60:
                await get_tree().process_frame
                for old_card in before:
                                var v4: DuelCardView = view._views.get(old_card, null)
                                if v4 == null:
                                                continue
                                var lp: Vector3 = last_pos[old_card]
                                path[old_card] = (path[old_card] as float) + absf(v4.position.x - lp.x)
                                if absf(v4.position.y - lp.y) > 0.0015:
                                                y_locked = false
                                last_pos[old_card] = v4.position
        await get_tree().create_timer(0.6).timeout
        _eq("draw: the resort glide is STRICTLY HORIZONTAL (no y change)", y_locked, true)
        var one_pass := true
        for old_card in before:
                        var v5: DuelCardView = view._views.get(old_card, null)
                        if v5 == null:
                                        continue
                        net[old_card] = absf(v5.position.x - (before[old_card] as Vector3).x)
                        if (path[old_card] as float) > (net[old_card] as float) * 1.35 + 0.02:
                                        one_pass = false
        _eq("draw: every old card took ONE straight glide (resort ONCE)", one_pass, true)
        _eq("draw: the row ends CENTERED", _row_centered(0), true)
        var settled := true
        for i in hand0.size():
                        var c2 = hand0[i]
                        var v6: DuelCardView = view._views.get(c2, null)
                        if v6 == null or v6.is_animating():
                                        settled = false
                                        continue
                        if v6.position.distance_to(view._hand_slot_at(0, i, hand0.size())) > 0.02:
                                        settled = false
        _eq("draw: every card rests at its solved slot (ONE resort, done)", settled, true)
        # cleanup
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null:
                        cv.queue_free()
                        view._views.erase(card)
        view.recenter_hand(0)
        await get_tree().create_timer(0.4).timeout


## 1 (the ADD path, ROUND 60): a MOVE into the hand runs the same
## PARALLEL REALTIME group - the other cards GLIDE in the same instant
## the arrival's arc flies, the arc lands at its FINAL solved slot, and
## NOTHING re-solves after the landing (the resort reads ONCE).
# SUPERSEDED (ROUND 65): this check group asserted the round-49..55
# draw / pacing / append-slot contracts. Rounds 59-64 redefined them
# (the hold is the pure pacing beat; the deal flies STRAIGHT to its
# FINAL solved slot; the reveal rides the flight) and ROUND 65 moved
# the whole flow behind the DUEL SEQUENCE CONTROLLER - the current
# contracts are verified through the production path by r60 / r61 /
# r65. The old direct animate_* calls bypass the presentation state
# application, so the (correct) new behavior reads as failures here.
func _check_add_flight_then_resort() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var before := {}
        for card in hand0:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null:
                                        before[card] = v.position
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.is_empty() or hand0.is_empty():
                _eq("add: enough cards", true, false)
                return
        var card = deck.pop_back()
        card.code = 7902349
        card.con = 0
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand0.size()
        hand0.append(card)
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": card.code,
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": card.seq,
                                        "pos": card.pos},
                        "reason": 0, "_card": card}
        view._pending_hand_cards.erase(card)
        view.set_pending_hand_cards(view._pending_hand_cards)
        view.animate_move(ev)
        await get_tree().create_timer(0.2).timeout
        var gliding := 0
        for old_card in before:
                        var v: DuelCardView = view._views.get(old_card, null)
                        if v != null and v.is_animating():
                                        gliding += 1
        _eq("add: the other cards GLIDE IN PARALLEL with the arrival flight",
                        gliding, before.size())
        var av: DuelCardView = view._views.get(card, null)
        var solved_n2 := view.presented_hand_cards(0).size()
        var final_slot2 := view._hand_slot_at(0, solved_n2 - 1, solved_n2)
        _eq("add: the flight lands at its FINAL solved slot (inside the row)",
                        av != null and av.tween_target().distance_to(final_slot2) < 0.02, true)
        await get_tree().create_timer(0.9).timeout
        _eq("add: the row ends CENTERED", _row_centered(0), true)
        var settled := true
        for i in hand0.size():
                        var c2 = hand0[i]
                        var v2: DuelCardView = view._views.get(c2, null)
                        if v2 == null or v2.is_animating():
                                        settled = false
                                        continue
                        if v2.position.distance_to(view._hand_slot_at(0, i, hand0.size())) > 0.02:
                                        settled = false
        _eq("add: every card rests at its solved slot (ONE resort, done)", settled, true)
        # cleanup
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null:
                        cv.queue_free()
                        view._views.erase(card)
        view.recenter_hand(0)
        await get_tree().create_timer(0.4).timeout


## 7. the console-anchored bars: the place bar / the pick status /
## the unselect bar overlay the 3D phase console and follow a resize.
func _check_console_anchor() -> void:
        var pane: Control = scene.viewport_pane
        # the zone-picking bar
        popup.show_place_bar("Pick a zone", "Click a highlighted zone", 2)
        popup._apply_placement()
        await get_tree().create_timer(0.25).timeout
        var r: Rect2 = scene._popup_console_rect()
        _eq("place bar: the console rect projects into the pane",
                        r.size.x > 40.0 and r.size.y > 4.0, true)
        var centered := popup.position + popup.size * 0.5
        _eq("place bar: overlays the console strip (center on it)",
                        r.grow(30.0).has_point(centered), true)
        # a view-dimension change: the bar follows the re-projected strip
        get_window().size = Vector2i(920, 640)
        await get_tree().create_timer(0.35).timeout
        var r2: Rect2 = scene._popup_console_rect()
        var centered2 := popup.position + popup.size * 0.5
        _eq("place bar: FOLLOWS the console after a view-dimension change",
                        r2.grow(30.0).has_point(centered2), true)
        popup._close()
        # the attack-target pick status bar - the same layout family
        popup.show_pick_status("Select monsters to attack", 0, 1, true,
                        "Click a target - Confirm without picking = direct attack")
        popup._apply_placement()
        await get_tree().create_timer(0.25).timeout
        var r3: Rect2 = scene._popup_console_rect()
        var centered3 := popup.position + popup.size * 0.5
        _eq("pick status: the attack-target bar overlays the console too",
                        r3.grow(30.0).has_point(centered3), true)
        popup._close()
        get_window().size = Vector2i(1280, 720)
        await get_tree().create_timer(0.2).timeout


## The hand row's horizontal spread is centered on the row container.
func _row_centered(p: int) -> bool:
        var hand: Array = view.state.zones[p][C.LOCATION_HAND]
        var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
        if row == null or hand.is_empty():
                return false
        var min_x := INF
        var max_x := -INF
        for card in hand:
                var v: DuelCardView = view._views.get(card, null)
                if v == null:
                        continue
                min_x = minf(min_x, v.position.x)
                max_x = maxf(max_x, v.position.x)
        if min_x > max_x:
                return false
        return absf((min_x + max_x) * 0.5 - row.position.x) < 0.45
