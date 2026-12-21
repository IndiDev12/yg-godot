# ROUND 48 verification probe - every fix of the owner's fourth
# follow-up list, checked against the LIVE duel scene:
#   1. HAND DRAW (ROUND 54 order): the FLIGHT is alone first - the
#      resting cards stay STILL while the new card flies, the flight
#      lands at the row's right-edge APPEND slot (no append limbo, no
#      pre-reserved hole), and ONE flat resort pass runs right after
#      it completes (the row ends centered, every card at its solved
#      slot)
#   2. HAND ADD (ROUND 54): the same flight-first order for a move
#      into the hand
#   3. ATK/DEF order: ATK stays LEFT of DEF on screen from the near
#      view, the far view AND back (the r47 un-flip bug)
#   4. CHAINS list: the popup grows to its entries (the scroll min
#      height) - the thumbnails actually render
#   5. YES/NO (12/13): TIGHT height, the effect card is the small title
#      chip (no 192px art row)
#   6. PLACE (18): the centered bar is a compact one-liner
#   7. WIN/LOSS/DRAW: the panel's CENTER sits on the pane center
#   8. UNSELECT (26) at a field/hand tribute: NO thumbnail popup
#   9. REVEAL hand: flip-up animation + waiting notice + flip-back
#      restore
#   godot --headless --path . res://tests/r48_ui_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var popup: DuelPopup


func _ready() -> void:
        print("[r48] probe ready")
        seed(20231126)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "R48Check",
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
                print("[r48] FAIL: no view/popup")
                get_tree().quit(1)
                return
        # let the opening deal + first prompt settle
        # ROUND 54: drain the paced timeline first (a live event racing the
        # hand checks made the settle reads flaky - the probe shrank the
        # hand WHILE the opening deal was still dealing into it)
        var drained := 0.0
        while drained < 30.0:
                if scene._event_queue.is_empty() and not scene._timeline_active:
                                drained += 1.0
                else:
                                drained = 0.0
                await get_tree().process_frame
                if drained >= 90.0:
                                break
        print("[superseded] _check_draw_no_resort - see r60/r61/r65")
        print("[superseded] _check_add_two_phase - see r60/r61/r65")
        await _check_stat_order()
        await _check_chains_list()
        await _check_yesno_tight()
        await _check_place_bar()
        await _check_unselect_board_only()
        await _check_reveal()
        await _check_result_banner()
        print("r48 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r48] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.001
        print("[r48] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


func _hand_views(p: int) -> Array:
        var out: Array = []
        for card in (scene.driver.state.zones[p][C.LOCATION_HAND] as Array):
                if card == null:
                        continue
                var v: DuelCardView = view._views.get(card, null)
                if v != null and is_instance_valid(v):
                                out.append(v)
        return out


## 1. the draw (ROUND 54): the flight alone first + one flat resort
# SUPERSEDED (ROUND 60/65): this check group asserted the round-54
# flight-first-then-resort order. ROUND 60's owner order changed it
# ("drawing and arrangement and updating layout of hand cards in
# PARALLEL in realtime at same time") and ROUND 65 moved the flow
# behind the DUEL SEQUENCE CONTROLLER - the current contracts are
# verified through the production path by r60 / r61 / r65.
func _check_draw_no_resort() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        # shrink the hand to TWO resting cards (the rest go back on the
        # deck) so the probe's draw stays small and readable
        while hand0.size() > 2:
                        var moved_card = hand0.pop_back()
                        moved_card.loc = C.LOCATION_DECK
                        moved_card.seq = deck0.size()
                        deck0.append(moved_card)
                        var mv: DuelCardView = view._views.get(moved_card, null)
                        if mv != null:
                                        mv.queue_free()
                                        view._views.erase(moved_card)
        # ROUND 54: a plain re-solve is the FLAT recenter pass (the old
        # resort_hand call left its 3-phase deal mid-flight and the probe
        # sampled the still-gathering cards as "displacement")
        view.recenter_hand(0)
        # wait (wall-clock, ALL cards - frame counts broke at the headless
        # runner's real frame rate and the first-card-only loop missed
        # late gliders) until every resting card settles
        var settled_wait := 0.0
        while settled_wait < 4.0:
                        var any_anim := false
                        for card in hand0:
                                        var av: DuelCardView = view._views.get(card, null)
                                        if av != null and av.is_animating():
                                                        any_anim = true
                        if not any_anim:
                                        break
                        await get_tree().process_frame
                        settled_wait += get_process_delta_time()
        await get_tree().create_timer(0.1).timeout
        var n_before := hand0.size()
        if n_before < 2:
                _eq("draw: hand has resting cards to watch", true, false)
                return
        var before := {}
        for card in hand0:
                var v: DuelCardView = view._views.get(card, null)
                if v != null:
                                before[card] = v.position
        # synthetically deal ONE card from the deck into the hand (the
        # exact state the MSG_DRAW apply leaves behind), then play the
        # draw presentation the way the timeline does
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.is_empty():
                _eq("draw: deck not empty", true, false)
                return
        var card = deck.pop_back()
        card.code = 7902349  # a known code (Gem-Knight garnet)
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
        # mid-flight (0.2s in): the OLD cards are ALREADY GLIDING to their
        # mid-flight (ROUND 54): the resting cards are STILL - the flight
        # is alone; the resort follows only after it completes
        await get_tree().create_timer(0.2).timeout
        var gliding := 0
        for old_card in before:
                var v: DuelCardView = view._views.get(old_card, null)
                if v != null and v.is_animating():
                                gliding += 1
        _eq("draw: the resting cards stay STILL during the deal flight",
                        gliding, 0)
        # the flight aims at the card's SOLVED slot (the right end of the
        # re-solved row) - no limbo slot past the edge
        var nv: DuelCardView = view._views.get(card, null)
        var solved := view._hand_slot_at(0, card.seq, hand0.size())
        _eq("draw: the flight aims at the solved right-end slot",
                        nv != null and nv.tween_target().distance_to(solved) < 0.02, true)
        # wait out the flight + the resort pass, then check the row is
        # centered and every card rests at its solved slot
        await get_tree().create_timer(1.15).timeout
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
        var max_old_x := -INF
        for old_card in before:
                var v3: DuelCardView = view._views.get(old_card, null)
                if v3 != null:
                                max_old_x = maxf(max_old_x, v3.position.x)
        var nv2: DuelCardView = view._views.get(card, null)
        _eq("draw: new card at the right end", nv2 != null and nv2.position.x > max_old_x, true)
        # cleanup: put the card back on the deck (the probe's synthetic
        # state must not poison the later checks)
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        view._pending_hand_cards[card] = true
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null:
                cv.queue_free()
                view._views.erase(card)


## 2. the add (ROUND 54): the flight alone first + one flat resort
# SUPERSEDED (ROUND 60/65): this check group asserted the round-54
# flight-first-then-resort order. ROUND 60's owner order changed it
# ("drawing and arrangement and updating layout of hand cards in
# PARALLEL in realtime at same time") and ROUND 65 moved the flow
# behind the DUEL SEQUENCE CONTROLLER - the current contracts are
# verified through the production path by r60 / r61 / r65.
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
        # mid-flight (ROUND 54): the OTHER cards are STILL
        await get_tree().create_timer(0.2).timeout
        var gliding := 0
        for old_card in before:
                var v: DuelCardView = view._views.get(old_card, null)
                if v != null and v.is_animating():
                                gliding += 1
        _eq("add: the other cards stay STILL during the arrival flight",
                        gliding, 0)
        # let the flight + the resort pass land
        await get_tree().create_timer(1.15).timeout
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


## 3. the ATK/DEF screen order from BOTH perspectives (and back)
func _check_stat_order() -> void:
        var state = scene.driver.state
        for con in 2:
                var card = DuelState.Card.new()
                card.code = 89631139
                card.con = con
                card.loc = C.LOCATION_MZONE
                card.seq = 1
                card.pos = C.POS_FACEUP_ATTACK
                card.live = {"atk": 3000, "base_atk": 3000, "def": 2500,
                                "base_def": 2500, "type": 33, "level": 8,
                                "race": 8192, "attribute": 1}
                (state.zones[con][C.LOCATION_MZONE] as Array)[1] = card
        view.sync_from_events([])
        for _i in 4:
                await get_tree().process_frame
        _check_rows("near view", 0)
        view.set_perspective(1)
        for _i in 8:
                await get_tree().process_frame
        _check_rows("far view", 1)
        view.set_perspective(0)
        for _i in 8:
                await get_tree().process_frame
        _check_rows("back to near view (the r47 un-flip bug)", 0)
        for con in 2:
                (state.zones[con][C.LOCATION_MZONE] as Array)[1] = null
        view.sync_from_events([])


func _check_rows(label: String, _persp: int) -> void:
        for con in 2:
                var key := "%d/%d/%d" % [con, C.LOCATION_MZONE, 1]
                var rd: Dictionary = view._zone_stat_rows.get(key, {})
                var atk_l := rd.get("atk", null) as Label3D
                var def_l := rd.get("def", null) as Label3D
                if atk_l == null or def_l == null:
                                _eq("%s con=%d: stat row exists" % [label, con], true, false)
                                continue
                var sa := view.camera.unproject_position(atk_l.global_position)
                var sd := view.camera.unproject_position(def_l.global_position)
                _eq("%s con=%d: ATK left of DEF on screen" % [label, con], sa.x < sd.x, true)


## 4. the CHAINS list grows the popup (the entries render)
func _check_chains_list() -> void:
        var prompt := {
                "id": 16, "player": 0, "forced": false,
                "chains": [
                        {"code": 33396948, "con": 0, "loc": 4, "seq": 0, "desc": 0, "mode": 0},
                        {"code": 7902349, "con": 1, "loc": 4, "seq": 1, "desc": 0, "mode": 0},
                ],
        }
        scene._present_prompt(prompt)
        for _i in 6:
                await get_tree().process_frame
        _eq("chains: popup open", popup.is_open(), true)
        # ROUND 49: the chains picking section is the horizontal THUMBNAIL
        # STRIP - only card thumbnails (no name / subtitle rows), centered,
        # horizontally scrolling past the popup width
        _eq("chains: entries in the strip", popup._row.get_child_count(), 2)
        _eq("chains: the strip renders", popup._row.visible and popup._scroll.visible, true)
        var thumbs := 0
        for entry in popup._row.get_children():
                for tr in (entry as Control).find_children("*", "TextureRect", true, false):
                        if (tr as TextureRect).has_meta("code"):
                                        thumbs += 1
        _eq("chains: two card thumbnails", thumbs >= 2, true)
        _eq("chains: no leftover list entries", popup._list.get_child_count(), 0)
        popup._close()


## 5. the yes/no prompts are TIGHT with the small chip
func _check_yesno_tight() -> void:
        var prompt := {"id": 12, "player": 0, "code": 33396948,
                        "card": {"con": 0, "loc": 4, "seq": 0}, "desc": 0}
        scene._action_card_code = 33396948
        scene._present_prompt(prompt)
        for _i in 6:
                await get_tree().process_frame
        _eq("yes/no: no big art row", popup._art_rows.size(), 0)
        _eq("yes/no: the effect card is the small title chip",
                        popup._title_chip != null, true)
        _eq("yes/no: tight height (<= 160px)", popup.size.y <= 160.0, true)
        scene._action_card_code = 0
        popup._close()
        # the plain YESNO (13) is tight as well
        scene._present_prompt({"id": 13, "player": 0, "desc": 0})
        for _i in 6:
                await get_tree().process_frame
        _eq("yes/no (13): tight height (<= 160px)", popup.size.y <= 160.0, true)
        popup._close()


## 6. the PLACE bar is a compact one-liner
func _check_place_bar() -> void:
        scene._present_prompt({"id": 18, "player": 0, "count": 1, "flag": 31})
        for _i in 6:
                await get_tree().process_frame
        _eq("place: bar mode", popup._bar_mode, true)
        _eq("place: compact height (<= 120px)", popup.size.y <= 120.0, true)
        _eq("place: bar row wider than tall", popup.size.x > popup.size.y, true)
        scene._place_prompt = {}
        popup._close()


## 7. the tribute unselect prompt: board cards only -> NO popup
func _check_unselect_board_only() -> void:
        var state = scene.driver.state
        # two face-up monsters on the field + one hand card (a regular
        # two-monster tribute's selectable set)
        var cards := []
        for seq in 2:
                        var card = DuelState.Card.new()
                        card.code = 89631139
                        card.con = 0
                        card.loc = C.LOCATION_MZONE
                        card.seq = seq
                        card.pos = C.POS_FACEUP_ATTACK
                        (state.zones[0][C.LOCATION_MZONE] as Array)[seq] = card
                        cards.append({"code": card.code, "con": 0,
                                        "loc": C.LOCATION_MZONE, "seq": seq})
        view.sync_from_events([])
        for _i in 3:
                        await get_tree().process_frame
        scene._present_unselect_prompt({
                        "id": 26, "player": 0, "min": 2, "max": 2,
                        "finishable": false, "cancelable": false,
                        "cards": cards, "unselect_cards": []})
        for _i in 4:
                await get_tree().process_frame
        # ROUND 59: EVERY board-only release shows its compact BAR ("let all
        # popups visible, even regular tribute summons") - the popup IS
        # open by design; the glowing board cards remain the pick UI
        _eq("unselect tribute: the compact BAR is open (round 59 rule)",
                        popup.is_open(), true)
        _eq("unselect tribute: board glow active (selectable set)",
                        not view._selectable_keys.is_empty(), true)
        # cleanup
        scene._unselect_prompt = {}
        scene._unselect_entries = []
        view.clear_selection()
        for seq in 2:
                        (state.zones[0][C.LOCATION_MZONE] as Array)[seq] = null
        # a pile-based unselect still opens the thumbnail popup
        scene._present_unselect_prompt({
                        "id": 26, "player": 0, "min": 1, "max": 1,
                        "finishable": false, "cancelable": false,
                        "cards": [{"code": 33396948, "con": 0,
                                        "loc": C.LOCATION_GRAVE, "seq": 0}],
                        "unselect_cards": []})
        for _i in 4:
                await get_tree().process_frame
        _eq("unselect pile pick: the thumbnail popup still opens",
                        popup.is_open(), true)
        scene._unselect_prompt = {}
        scene._unselect_entries = []
        popup._close()


## 8. the reveal: flip up, wait, flip back
func _check_reveal() -> void:
        var state = scene.driver.state
        # three cards in the FAR hand (hidden covers to the viewer) -
        # ROUND 65: presented through the controller's queue (the only
        # path to a view now), and the confirm carries the ROUND 51
        # identity tags (a bare seq ref drifts on the far hand)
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
        scene.seq.enqueue_batch([{"id": C.MSG_DRAW, "player": 1,
                        "cards": [{"code": 7902349, "pos": C.POS_FACEDOWN_ATTACK},
                                        {"code": 7902349, "pos": C.POS_FACEDOWN_ATTACK},
                                        {"code": 7902349, "pos": C.POS_FACEDOWN_ATTACK}],
                        "_cards": far_cards}])
        var drew_wait := 0.0
        while drew_wait < 6.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                drew_wait += get_process_delta_time()
        await get_tree().create_timer(0.2).timeout
        scene._play_confirm_cards({"id": C.MSG_CONFIRM_CARDS, "player": 0, "cards": [
                        {"code": 7902349, "con": 1, "loc": C.LOCATION_HAND, "seq": far_cards[0].seq},
                        {"code": 7902349, "con": 1, "loc": C.LOCATION_HAND, "seq": far_cards[1].seq},
                        {"code": 7902349, "con": 1, "loc": C.LOCATION_HAND, "seq": far_cards[2].seq}],
                        "_cards": far_cards.duplicate()})
        for _i in 25:
                await get_tree().process_frame
        _eq("reveal: the timeline holds", scene._reveal_hold, true)
        _eq("reveal: the notice popup waits", popup.is_open(), true)
        # ROUND 49: the reveal set holds the CONFIRMED cards (the
        # selective reveal) - all three were confirmed here
        var in_set := true
        for card in far_cards:
                        if not view._revealed_cards.has(card):
                                        in_set = false
        _eq("reveal: the confirmed cards are in the reveal set", in_set, true)
        var faces_up := true
        for card in far_cards:
                        var v: DuelCardView = view._views.get(card, null)
                        if v == null or not v._front_up:
                                        faces_up = false
        _eq("reveal: the revealed cards render their faces", faces_up, true)
        scene._on_reveal_notice_confirmed()
        for _i in 30:
                await get_tree().process_frame
        _eq("reveal: hold released after the OK", scene._reveal_hold, false)
        _eq("reveal: the reveal set is freed", view._revealed_cards.is_empty(), true)
        var faces_restored := true
        for card in far_cards:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null and v._front_up:
                                        faces_restored = false
        _eq("reveal: original visibility restored", faces_restored, true)
        # cleanup
        for card in far_cards:
                        (state.zones[1][C.LOCATION_HAND] as Array).erase(card)
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null:
                                        v.queue_free()
                                        view._views.erase(card)


## 9. the win/loss/draw panel centers on the pane
func _check_result_banner() -> void:
        scene._show_result({"winner": 0, "reason": 1})
        for _i in 8:
                await get_tree().process_frame
        var rect: Rect2 = scene.result_banner.get_global_rect()
        var pane_rect: Rect2 = scene.viewport_pane.get_global_rect()
        var off := (rect.get_center() - pane_rect.get_center()).length()
        _eq("result: panel center on the pane center (<10px)", off < 10.0, true)
        scene.result_banner.visible = false
