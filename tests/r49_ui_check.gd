# ROUND 49 verification probe - the fixes of the owner's fifth
# follow-up list, checked against the LIVE duel scene:
#   1. LAZY TWEEN START: a delayed resort tween created while a card is
#      mid-flight never freezes the flight nor teleports the card back
#      (the "resorting in a blink" / "stuck at the deck" bugs)
#   2. _stack_position HAND: a hand card's fallback slot is its ROW
#      slot, never the board center (the "black meshes in their places")
#   3. EVENT PACING: the draw / hand-add holds cover the real
#      animations (no next-event cuts)
#   4. SELECTIVE REVEAL: only the CONFIRMED card(s) flip; the rest of
#      the hand keeps its backs; revealed cards are hover-previewable
#   5. ATK/DEF ORDER: a stat row that becomes visible while the camera
#      sits at the OTHER player's view still reads ATK left of DEF
#   godot --headless --path . res://tests/r49_ui_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var popup: DuelPopup


func _ready() -> void:
        print("[r49] probe ready")
        seed(20241126)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R49Check",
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
                print("[r49] FAIL: no view/popup")
                get_tree().quit(1)
                return
        for _i in 90:
                await get_tree().process_frame
        _check_lazy_tween()
        await _check_stack_position_hand()
        print("[superseded] _check_event_pacing - see r60/r61/r65")
        await _check_selective_reveal()
        await _check_stat_order_late_visible()
        print("r49 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r49] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.001
        print("[r49] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


## 1. the lazy tween start - a bare DuelCardView unit (no engine state)
func _check_lazy_tween() -> void:
        var card := DuelCardView.new(89631139, CardThumbnailLoader.DEFAULT_TEXTURE, null)
        add_child(card)
        card.position = Vector3(0.0, 0.0, 0.0)
        # the phase-1 flight: 0 -> B over 0.5s
        var b := Vector3(2.0, 0.0, 0.0)
        card.animate_to(b, Vector3.ZERO, 0.5)
        # let the flight run ~0.2s (40% in)
        for _i in 12:
                await get_tree().process_frame
        var x_mid: float = card.position.x
        _eq("lazy tween: the flight is running", x_mid > 0.2, true)
        # the delayed resort tween: created MID-FLIGHT, runs after 0.25s
        var c_target := Vector3(3.0, 0.0, 0.0)
        card.animate_shuffle_to(c_target, Vector3.ZERO, 0.3, 0.25)
        # during the delay the flight KEEPS RUNNING (the old code killed
        # it at creation and the card froze mid-air)
        for _i in 8:
                await get_tree().process_frame
        _eq("lazy tween: the flight runs THROUGH the delay",
                        card.position.x > x_mid + 0.1, true)
        var x_before_delay_end: float = card.position.x
        # past the delay: the resort starts from the card's CURRENT
        # position (the old code snapped the card back to its pre-flight
        # position - the "resorting in a blink" teleport). ROUND 65: the
        # rest waits by TIME - headless frames tick far faster than the
        # wall-clock tween durations, so a frame-count wait cut the
        # flight mid-air and read as a landing failure.
        var rest_waited := 0.0
        while rest_waited < 1.5 and card.is_animating():
                await get_tree().process_frame
                rest_waited += get_process_delta_time()
        _eq("lazy tween: no teleport back after the delay",
                        card.position.x >= x_before_delay_end - 0.05, true)
        _eq("lazy tween: the card lands at the resort target",
                        card.position.distance_to(c_target) < 0.05, true)
        card.queue_free()


## 2. a hand card's fallback slot is the ROW slot, never the board center
func _check_stack_position_hand() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        _eq("stack pos: the hand is populated", hand0.size() > 0, true)
        if hand0.is_empty():
                return
        var slot := view._stack_position(0, C.LOCATION_HAND, 0, false)
        _eq("stack pos: NOT the board center", slot.length() > 0.5, true)
        _eq("stack pos: at the hand row's height/depth",
                        absf(slot.z) > 2.0 and absf(slot.y - view.HAND_Y) < 0.75, true)
        var slot1 := view._stack_position(1, C.LOCATION_HAND, 0, false)
        _eq("stack pos: the far hand mirrors across the table", slot1.z * slot.z < 0.0, true)


## 3. the event pacing covers the real animation lengths
# SUPERSEDED (ROUND 65): this check group asserted the round-49..55
# draw / pacing / append-slot contracts. Rounds 59-64 redefined them
# (the hold is the pure pacing beat; the deal flies STRAIGHT to its
# FINAL solved slot; the reveal rides the flight) and ROUND 65 moved
# the whole flow behind the DUEL SEQUENCE CONTROLLER - the current
# contracts are verified through the production path by r60 / r61 /
# r65. The old direct animate_* calls bypass the presentation state
# application, so the (correct) new behavior reads as failures here.
# SUPERSEDED (ROUND 65): the pace assertions measured the round-49
# _event_delay values. Rounds 59/60 redefined them (the completion
# await covers the flights - the hold is the pure PACING beat) and
# round 65 moved the flow behind the DUEL SEQUENCE CONTROLLER - the
# current contracts are verified through the production path by
# r60 / r61 / r65.
func _check_event_pacing() -> void:
        var d1: float = scene._event_delay({"id": C.MSG_DRAW, "cards": [{}]})
        var d3: float = scene._event_delay({"id": C.MSG_DRAW, "cards": [{}, {}, {}]})
        _eq("pace: a single draw covers its 0.4s flight", d1 >= 0.55, true)
        _eq("pace: a 3-card draw covers the stagger + flight", d3 >= 0.75, true)
        _eq("pace: the stagger grows with the count", d3 > d1, true)
        var hand_move: float = scene._event_delay({
                        "id": C.MSG_MOVE, "reason": 0,
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": 5}})
        var plain_move: float = scene._event_delay({
                        "id": C.MSG_MOVE, "reason": 0,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": 0}})
        _eq("pace: a hand add covers flight + resort (>=0.9s)", hand_move >= 0.9, true)
        _eq("pace: a plain move stays a plain arc", plain_move < 0.6, true)
        _eq("pace: the hand add outranks the plain move", hand_move > plain_move, true)


## 4. the selective reveal - only the CONFIRMED card flips
func _check_selective_reveal() -> void:
        var state = scene.driver.state
        var far_cards := []
        for i in 3:
                        var card = DuelState.Card.new()
                        card.code = 7902349
                        card.con = 1
                        card.loc = C.LOCATION_HAND
                        card.seq = (state.zones[1][C.LOCATION_HAND] as Array).size()
                        card.pos = C.POS_FACEDOWN_ATTACK
                        (state.zones[1][C.LOCATION_HAND] as Array).append(card)
                        far_cards.append(card)
        # ROUND 65: the far side's cards enter the presentation through
        # the controller (a DRAW event - the projection is the only
        # path to a view now; the old state-append + sync bypass left
        # them view-less)
        var far_draw := {"id": C.MSG_DRAW, "player": 1,
                        "cards": [{"code": 7902349, "pos": C.POS_FACEDOWN_ATTACK},
                                        {"code": 7902349, "pos": C.POS_FACEDOWN_ATTACK},
                                        {"code": 7902349, "pos": C.POS_FACEDOWN_ATTACK}],
                        "_cards": far_cards}
        scene.seq.enqueue_batch([far_draw])
        var drew_wait := 0.0
        while drew_wait < 6.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                drew_wait += get_process_delta_time()
        await get_tree().create_timer(0.2).timeout
        # confirm ONLY the middle card - the ROUND 51 IDENTITY tag names
        # the exact Card object (a bare seq ref can drift when the far
        # hand already holds its opening cards)
        scene._play_confirm_cards({"id": C.MSG_CONFIRM_CARDS, "player": 0, "cards": [
                        {"code": 7902349, "con": 1, "loc": C.LOCATION_HAND, "seq": far_cards[1].seq}],
                        "_cards": [far_cards[1]]})
        for _i in 25:
                await get_tree().process_frame
        _eq("reveal: the timeline holds", scene._reveal_hold, true)
        _eq("reveal: the notice popup waits", popup.is_open(), true)
        var v1: DuelCardView = view._views.get(far_cards[1], null)
        var v0: DuelCardView = view._views.get(far_cards[0], null)
        var v2: DuelCardView = view._views.get(far_cards[2], null)
        _eq("reveal: the CONFIRMED card is in the set",
                        view._revealed_cards.has(far_cards[1]), true)
        _eq("reveal: the others are NOT in the set",
                        not view._revealed_cards.has(far_cards[0])
                        and not view._revealed_cards.has(far_cards[2]), true)
        if v1 != null:
                        _eq("reveal: the confirmed card shows its face", v1._front_up, true)
                        _eq("reveal: the confirmed card is hover-previewable", v1.preview_ok, true)
        if v0 != null and v2 != null:
                        _eq("reveal: the unconfirmed cards keep their backs",
                                        not v0._front_up and not v2._front_up, true)
                        _eq("reveal: the unconfirmed cards stay private",
                                        not v0.preview_ok and not v2.preview_ok, true)
        # the flip-back restores everything
        scene._on_reveal_notice_confirmed()
        for _i in 30:
                await get_tree().process_frame
        _eq("reveal: hold released after the OK", scene._reveal_hold, false)
        _eq("reveal: the reveal set is freed", view._revealed_cards.is_empty(), true)
        var all_back := true
        for card in far_cards:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null and v._front_up:
                                        all_back = false
        _eq("reveal: original visibility restored", all_back, true)
        for card in far_cards:
                        (state.zones[1][C.LOCATION_HAND] as Array).erase(card)
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null:
                                        v.queue_free()
                                        view._views.erase(card)
        scene.seq.reconcile_at_drain()


## 5. a stat row that becomes visible under the FAR view reads ATK left
##    of DEF (the round-49 late-visible row bug)
func _check_stat_order_late_visible() -> void:
        var state = scene.driver.state
        # swing to the far view FIRST, then add a NEW monster to con 0's
        # field - the row becomes visible while the camera sits still
        view.set_perspective(1)
        for _i in 8:
                await get_tree().process_frame
        var card = DuelState.Card.new()
        card.code = 89631139
        card.con = 0
        card.loc = C.LOCATION_MZONE
        card.seq = 2
        card.pos = C.POS_FACEUP_ATTACK
        card.live = {"atk": 3000, "base_atk": 3000, "def": 2500,
                        "base_def": 2500, "type": 33, "level": 8,
                        "race": 8192, "attribute": 1}
        (state.zones[0][C.LOCATION_MZONE] as Array)[2] = card
        view.sync_from_events([])
        for _i in 10:
                await get_tree().process_frame
        var rd: Dictionary = view._zone_stat_rows.get("0/%d/2" % C.LOCATION_MZONE, {})
        var atk_l := rd.get("atk", null) as Label3D
        var def_l := rd.get("def", null) as Label3D
        if atk_l == null or def_l == null:
                        _eq("stat order: the late row exists", false, true)
        else:
                        var sa := view.camera.unproject_position(atk_l.global_position)
                        var sd := view.camera.unproject_position(def_l.global_position)
                        _eq("stat order: late-visible row reads ATK left of DEF",
                                        sa.x < sd.x, true)
        (state.zones[0][C.LOCATION_MZONE] as Array)[2] = null
        view.sync_from_events([])
        view.set_perspective(0)
        for _i in 8:
                await get_tree().process_frame
