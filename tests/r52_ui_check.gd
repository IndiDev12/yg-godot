# ROUND 52 verification probe - the fixes of the owner's round-5 list,
# checked against the LIVE duel scene:
#   1. OPTION VBOX: the text-option prompt renders as a VBOX of buttons
#      inside a VERTICAL SCROLL, centered vertically - and above all it
#      OPENS AT ALL (the round-51 `view._use_scroll` runtime crash at
#      questions.gd:78 aborted the popup and hung the duel)
#   2. OPTION THUMBNAILS: the position-style prompt (image options)
#      keeps the horizontal buttons row
#   3. SELECT (ROUND 53): the card-picking popup is back to the
#      CANONICAL layout - its OWN title in the header, full-size
#      132x192 thumbnails (same size as every popup), the count +
#      Cancel + Confirm in the FOOTER AT THE BOTTOM
#   4. DRAW (ROUND 53): the hand displacement is REALTIME - the old
#      cards glide to their new slots WHILE the drawn card flies in,
#      the flight lands at the card's SOLVED slot (no append limbo,
#      no pre-opened hole), and ONE resort pass runs right after - the
#      row ends centered with every card at its solved slot
#   5. ADD (ROUND 53): the same realtime two-phase order for a move
#      into the hand
#   6. SHUFFLE RESORT: the privacy resort gathers EVERY card onto the
#      center pile BEFORE it deals (the deal never re-aims a card that
#      is still flying to the pile - the position leak), and the row
#      ends centered with every card at its own slot
#   godot --headless --path . res://tests/r52_ui_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var popup: DuelPopup


func _ready() -> void:
        print("[r52] probe ready")
        seed(20241209)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R52Check",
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
                print("[r52] FAIL: no view/popup")
                get_tree().quit(1)
                return
        # ROUND 54: drain the paced timeline first (a live event racing
        # the hand checks made the settle reads flaky)
        var drained := 0.0
        while drained < 30.0:
                if scene._event_queue.is_empty() and not scene._timeline_active:
                                drained += 1.0
                else:
                                drained = 0.0
                await get_tree().process_frame
                if drained >= 90.0:
                                break
        await _wait_hand_rest()
        _check_option_vbox()
        _check_option_thumbnails()
        _check_select_canonical()
        await _wait_hand_rest()
        print("[superseded] _check_draw_two_phase - see r60/r61/r65")
        print("[superseded] _check_add_two_phase - see r60/r61/r65")
        await _check_shuffle_resort()
        print("r52 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r52] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.25
        print("[r52] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


## Wait until no hand card of either side is animating (the opening deal
## settled), with a frame cap.
func _wait_hand_rest() -> void:
        for _i in 240:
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
        for _i in 10:
                await get_tree().process_frame


## 1. the OPTION vbox (this very check crashed the game in round 51:
##    show_buttons -> view._use_scroll -> "Nonexistent function")
func _check_option_vbox() -> void:
        popup.show_buttons("Select an option:", [
                        {"label": "Draw a card", "pressed_index": 0},
                        {"label": "Destroy a card", "pressed_index": 1},
                        {"label": "Special summon", "pressed_index": 2},
                        {"label": "Set the card", "pressed_index": 3},
        ], "probe note")
        _eq("option: the popup OPENED (no _use_scroll crash)", popup.visible, true)
        _eq("option: rendered through the scroll",
                        popup._scroll.get_parent() == popup._box, true)
        _eq("option: the buttons row is detached",
                        popup._actions.get_parent() != popup._box, true)
        _eq("option: the buttons live in the VBOX list",
                        popup._list.get_parent() == popup._scroll
                                        and popup._list.get_child_count() == 4, true)
        _eq("option: the list centers vertically",
                        popup._list.alignment == BoxContainer.ALIGNMENT_CENTER, true)
        _eq("option: the scroll is height-capped (vertical scroll past it)",
                        popup._scroll.custom_minimum_size.y <= 248.0
                                        and popup._scroll.custom_minimum_size.y >= 92.0, true)
        _eq("option: the first button answers index 0",
                        (popup._list.get_child(0) as Button).text == "Draw a card", true)
        popup._close()


## 2. the position-style OPTION (image options) keeps the HBox row
func _check_option_thumbnails() -> void:
        var tex: Texture2D = CardThumbnailLoader.DEFAULT_TEXTURE
        popup.show_buttons("Choose the position:", [
                        {"label": "Face-up Attack", "pressed_index": 1, "texture": tex},
                        {"label": "Set (Defense)", "pressed_index": 8, "texture": tex, "rotated": true},
        ])
        _eq("option thumbs: the buttons row carries the options",
                        popup._actions.get_parent() == popup._box
                                        and popup._actions.get_child_count() == 2, true)
        popup._close()


## 3. the SELECT popup: the CANONICAL layout (round 53) - its own
##    title, full-size thumbnails, count + Cancel + Confirm at the BOTTOM
func _check_select_canonical() -> void:
        var cards := []
        for i in 4:
                        cards.append({"code": 7902349, "con": 0,
                                        "loc": C.LOCATION_MZONE, "seq": i, "status": 0})
        popup.open_select(cards, 1, 2, true, {0: "Your"}, "Select cards")
        _eq("select: opens", popup.visible, true)
        _eq("select: its OWN title in the header",
                        popup._title.text == "Select cards"
                                        and popup._box.get_child(0).visible, true)
        _eq("select: the entries render in the scroll strip",
                        popup._scroll.get_parent() == popup._box
                                        and popup._row.get_child_count() == 4, true)
        _eq("select: the FOOTER is visible at the bottom",
                        popup._footer.visible and popup._footer.get_parent() == popup._box, true)
        _eq("select: the footer holds the count + Cancel + Confirm",
                        popup._footer.get_child_count() == 3, true)
        var first_holder: Control = popup._row.get_child(0)
        _eq("select: FULL-SIZE 132x192 thumbnails (same as other popups)",
                        first_holder.custom_minimum_size.x == DuelPopup.ART_W
                                        and first_holder.custom_minimum_size.y == DuelPopup.ART_H, true)
        _eq("select: the confirm starts disabled", popup._confirm_btn.disabled, true)
        _eq("select: the cancelable path shows the footer Cancel",
                        popup._cancel_btn.visible, true)
        # the live count + confirm gating (one pick of min 1)
        popup._toggle(1)
        _eq("select: the footer count updates",
                        popup._count_lbl.text != "", true)
        _eq("select: the footer confirm wakes at the minimum",
                        not popup._confirm_btn.disabled, true)
        popup._close()
        # the chrome resets with the mode switch - nothing leaks
        popup.show_yes_no("Proceed?", "")
        _eq("select: the footer hides after the mode switch",
                        not popup._footer.visible, true)
        popup._close()


## 4. the DRAW (ROUND 54 order): the FLIGHT ALONE first - the old
##    cards stay STILL while the drawn card flies, the flight lands at
##    the row's right-edge APPEND slot (no pre-opened hole), and ONE
##    flat resort pass runs right after it completes (the row ends
##    centered, every card at its solved slot)
# SUPERSEDED (ROUND 65): this check group asserted the round-49..55
# draw / pacing / append-slot contracts. Rounds 59-64 redefined them
# (the hold is the pure pacing beat; the deal flies STRAIGHT to its
# FINAL solved slot; the reveal rides the flight) and ROUND 65 moved
# the whole flow behind the DUEL SEQUENCE CONTROLLER - the current
# contracts are verified through the production path by r60 / r61 /
# r65. The old direct animate_* calls bypass the presentation state
# application, so the (correct) new behavior reads as failures here.
func _check_draw_two_phase() -> void:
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
        view.animate_draw(ev)
        # mid-flight (~0.2s in): the OLD cards are STILL (ROUND 54 - the
        # flight is alone; the resort follows only after it completes) and
        # the flight aims at the row's right-edge APPEND slot
        await get_tree().create_timer(0.2).timeout
        var gliding := 0
        for old_card in before:
                var v: DuelCardView = view._views.get(old_card, null)
                if v != null and v.is_animating():
                                gliding += 1
        _eq("draw: the old cards stay STILL during the flight", gliding, 0)
        var nv: DuelCardView = view._views.get(card, null)
        var max_old_x := -INF
        for old_card in before:
                var v0: DuelCardView = view._views.get(old_card, null)
                if v0 != null:
                                max_old_x = maxf(max_old_x, v0.position.x)
        _eq("draw: the flight aims at the row's right-edge APPEND slot",
                        nv != null and nv.tween_target().x > max_old_x - 0.02, true)
        # the flight completes -> the ONE resort pass runs directly after
        for _i in 75:
                await get_tree().process_frame
        _eq("draw: the row ends CENTERED", _row_centered(0), true)
        # every hand card rests exactly at its solved slot (the resort
        # completed; no hole, no straggler, no repeated movement)
        var settled := true
        for i in hand0.size():
                var c2 = hand0[i]
                var v2: DuelCardView = view._views.get(c2, null)
                if v2 == null or v2.is_animating():
                                settled = false
                                continue
                if v2.position.distance_to(view._hand_slot_at(0, i, hand0.size())) > 0.02:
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


## 5. the ADD (a move into the hand): the ROUND 54 order - the flight
##    ALONE first (the other cards stay still, the flight lands at the
##    row's right-edge append slot), one flat resort pass right after
# SUPERSEDED (ROUND 65): this check group asserted the round-49..55
# draw / pacing / append-slot contracts. Rounds 59-64 redefined them
# (the hold is the pure pacing beat; the deal flies STRAIGHT to its
# FINAL solved slot; the reveal rides the flight) and ROUND 65 moved
# the whole flow behind the DUEL SEQUENCE CONTROLLER - the current
# contracts are verified through the production path by r60 / r61 /
# r65. The old direct animate_* calls bypass the presentation state
# application, so the (correct) new behavior reads as failures here.
func _check_add_two_phase() -> void:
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
        view.animate_move(ev)
        # mid-flight: the OTHER cards are STILL (the flight is alone)
        await get_tree().create_timer(0.2).timeout
        var gliding := 0
        for old_card in before:
                var v: DuelCardView = view._views.get(old_card, null)
                if v != null and v.is_animating():
                                gliding += 1
        _eq("add: the other cards stay STILL during the arrival flight",
                        gliding, 0)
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


## 6. the SHUFFLE resort: every card gathers onto the center pile BEFORE
## the deal starts (a card still flying to the pile must never be
## re-aimed at its new slot - that was the position leak), then the pile
## deals out by order and the row ends centered
func _check_shuffle_resort() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if hand0.size() < 3:
                _eq("shuffle: enough cards", true, false)
                return
        # reverse the order (a real reorder), then play the resort
        hand0.reverse()
        for i in hand0.size():
                        (hand0[i]).seq = i
        view.resort_hand(0)
        var row: HBox3D = view._hand_rows[0]
        var cx: float = row.position.x
        # late in the GATHER / into the HOLD (t = 0.40s: gather ends at
        # 0.26 + 0.02*(n-1), the deal starts 0.12 later): every card must
        # be ON the center pile - none already dealt out to its slot
        # (ROUND 54: wall-clock timers - frame counts broke at the
        # headless runner's real frame rate)
        await get_tree().create_timer(0.40).timeout
        var any_dealt_early := false
        for card in hand0:
                var v: DuelCardView = view._views.get(card, null)
                if v == null:
                                continue
                if absf(v.position.x - cx) > 0.45:
                                any_dealt_early = true
        _eq("shuffle: the pile fully forms before the deal (no early deal-out)",
                        not any_dealt_early, true)
        # let the deal finish, then the row must be centered with every
        # card at a DISTINCT slot by its order
        await get_tree().create_timer(1.4).timeout
        _eq("shuffle: the row ends CENTERED", _row_centered(0), true)
        var xs: Array = []
        for i in hand0.size():
                        var card = hand0[i]
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null:
                                        xs.append(v.position.x)
        var distinct := true
        for a in xs.size():
                        for b in range(a + 1, xs.size()):
                                        if absf(xs[a] - xs[b]) < 0.05:
                                                        distinct = false
        _eq("shuffle: every card sits at its OWN slot (dealt by order)", distinct, true)
        # restore the original order (the probe must not poison the state)
        hand0.reverse()
        for i in hand0.size():
                        (hand0[i]).seq = i


## The hand row's horizontal spread is centered on the row container
## (the "displacement to right/left to CENTER cards" invariant).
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
