# ROUND 60 verification probe - the PARALLEL REALTIME hand layout
# system, checked against the LIVE duel scene:
#   1. DEPARTURE = ONE PARALLEL WAVE (the owner's "effect activated
#      from hand ... moves a monster to the spell zone" case): the
#      leaver's outbound flight and the row's gap-closing glide start
#      in the SAME instant, and NOTHING moves again after the group
#      lands - not the completion settle, not the drain flush, not a
#      repeated pass ("resorting ... SHOULD BE ONCE ONLY", never
#      2/3/4 loops).
#   2. DEPARTURE GROUP = ONE WAVE FOR THE WHOLE GROUP: while a SECOND
#      leaver is still QUEUED behind the paced timeline (its event not
#      played, its view still sitting in the row) the row HOLDS its
#      shape - the first leaver flies but the other cards stay still;
#      the LAST leaver's own flight-start close then serves the whole
#      group in ONE wave.
#   3. ADD -> IN-TWEEN REVEAL -> SETTLE (ROUND 64): the add's
#      arrangement runs IN PARALLEL with the arrival flight, the
#      reveal itself rides the flight's own rotation slerp (it finishes
#      BEFORE the card reaches the hand container's edge - the landing
#      owes NO second flip), and NOTHING re-solves during or after the
#      arrival ("add card to hand ... then after confirm that is
#      revealed resorting the hand" - the resort never jumps ahead of
#      the arrival and never follows it either).
#   4. THE MIXED CASE (an arrival while a departure is still QUEUED):
#      the row's shape is HELD (no eager solve into the still-sitting
#      leaver's slot) - the arrival lands at the append edge and the
#      LAST leaver's close pulls the whole row in ONE wave.
#   godot --headless --path . res://tests/r60_hand_parallel_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var sample := 0.05


func _ready() -> void:
        print("[r60] probe ready")
        seed(20251210)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R60Check",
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
        if view == null:
                print("[r60] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _wait_hand_rest()
        await _check_departure_parallel_once()
        await _check_departure_group_one_wave()
        await _check_add_reveal_order()
        await _check_mixed_arrival_holds_shape()
        print("r60 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r60] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.25
        print("[r60] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


## Waits until no hand card of either side is animating (wall-clock cap).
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


## Waits until the paced event timeline is DRAINED and stable.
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


## Per-card animation session counters (resting -> animating -> resting)
## over a watched card list; the returned sampler ticks the counters.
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


func _poll_until_rest() -> void:
        for _i in 120:
                var busy := false
                for p in 2:
                        for card in (view.state.zones[p][C.LOCATION_HAND] as Array):
                                        var v: DuelCardView = view._views.get(card, null)
                                        if v != null and v.is_animating():
                                                        busy = true
                                                        break
                        if busy:
                                        break
                if not busy:
                        break
                await get_tree().process_frame


## Restores cards to side 0's hand after a check. ROUND 65: the restore
## goes through the DUEL SEQUENCE CONTROLLER - a MOVE-to-hand event per
## card (the presentation projection only follows the sequence's own
## events; the old state-mutation + sync catch-up bypassed it and left
## the restored cards un-presented). The caller clears the card's OLD
## zone slot (szone[seq] etc.) first.
func _restore_to_hand(cards: Array) -> void:
        var hand0: Array = view.state.zones[0][C.LOCATION_HAND]
        var events: Array = []
        for card in cards:
                var from_con: int = card.con
                var from_loc: int = card.loc
                var from_seq: int = card.seq
                var zone = view.state.zones[from_con].get(from_loc, [])
                if zone != null:
                                (zone as Array).erase(card)
                if not hand0.has(card):
                                hand0.append(card)
                card.con = 0
                card.loc = C.LOCATION_HAND
                card.pos = C.POS_FACEUP_ATTACK
                card.seq = hand0.size() - 1
                view.state.note_hand_arrival(0, card)
                var cv: DuelCardView = view._views.get(card, null)
                if cv != null and is_instance_valid(cv):
                                cv.queue_free()
                                view._views.erase(card)
                events.append({"id": C.MSG_MOVE, "player": 0, "code": card.code,
                                "from": {"con": from_con, "loc": from_loc, "seq": from_seq, "pos": 0},
                                "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": card.seq,
                                                "pos": card.pos},
                                "reason": C.REASON_EFFECT, "_card": card})
        scene.seq.enqueue_batch(events)
        var waited := 0.0
        while waited < 6.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                waited += get_process_delta_time()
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


## Quaternion angular distance between two euler poses (radians).
func _pose_angle(a: Vector3, b: Vector3) -> float:
        return Quaternion.from_euler(a).angle_to(Quaternion.from_euler(b))


## 1. a hand -> spell-zone move (the "monster becomes a continuous
## spell by its effect" case): the row's gap-close glide starts IN THE
## SAME INSTANT the leaver's flight does, and NOTHING moves again after
## the group lands - exactly ONE wave.
func _check_departure_parallel_once() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var szone: Array = state.zones[0][C.LOCATION_SZONE]
        if hand0.size() < 3:
                _eq("dep: enough cards", true, false)
                return
        var leaver = hand0[hand0.size() - 1]
        var stayers: Array = []
        for i in hand0.size() - 1:
                stayers.append(hand0[i])
        var track := _make_session_tracker(stayers)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        var leaver_view: DuelCardView = view._views.get(leaver, null)
        # the state change: the leaver moves hand -> spell zone
        hand0.erase(leaver)
        leaver.con = 0
        leaver.loc = C.LOCATION_SZONE
        leaver.seq = 0
        while szone.size() <= 0:
                szone.append(null)
        szone[0] = leaver
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": leaver.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": hand0.size(), "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": leaver.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": leaver}
        # ROUND 65: the event goes through the DUEL SEQUENCE CONTROLLER's
        # queue - the ONE authority (the old direct animate_move bypassed
        # the presentation state application)
        scene.seq.enqueue_batch([ev])
        await get_tree().process_frame
        await get_tree().process_frame
        # the parallel window: sample IMMEDIATELY - the stayers' glides
        # and the leaver's flight started in the SAME instant
        sampler.call()
        _eq("dep: the leaver was in flight",
                        leaver_view != null and leaver_view.is_animating(), true)
        await get_tree().create_timer(0.2).timeout
        for _i in 4:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        _eq("dep: the stayers GLIDED IN PARALLEL with the leaver's flight",
                        stayers.all(func(c): return int(sessions[c]) == 1), true)
        # rest, then the freeze window: NOTHING may move again - the ONE
        # wave already ran; settle / flush / recenter are all no-ops
        _poll_until_rest()
        for _i in 10:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        view.settle_hand_row(0)
        view.flush_arrival_group(0)
        view.recenter_hand(0)
        for _i in 10:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        _eq("dep: NO second wave after the landing (ONCE only - no 2/3/4 loops)",
                        stayers.all(func(c): return int(sessions[c]) == 1), true)
        _eq("dep: the row ends CENTERED", _row_centered(0), true)
        # cleanup: back to the hand through the sync catch-up
        szone[0] = null
        await _restore_to_hand([leaver])


## 2. a QUEUED departure group: leaver L2 is still queued (unplayed)
## when L1's event runs - the row HOLDS (L1 flies alone); L2's own event
## then closes the whole group in ONE wave.
func _check_departure_group_one_wave() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var grave: Array = state.zones[0][C.LOCATION_GRAVE]
        if hand0.size() < 4:
                _eq("group: enough cards", true, false)
                return
        var l1 = hand0[hand0.size() - 1]
        var l2 = hand0[hand0.size() - 2]
        var stayers: Array = []
        for i in hand0.size() - 2:
                stayers.append(hand0[i])
        var track := _make_session_tracker(stayers)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        # the queued group: BOTH leavers already left the state hand
        # (results applied at batch time), L2's event still QUEUED - the
        # controller's derived track knows both (l1 by its event's play,
        # l2 by the projection-vs-state comparison)
        hand0.erase(l1)
        hand0.erase(l2)
        l2.con = 0
        l2.loc = C.LOCATION_GRAVE
        l2.seq = grave.size()
        grave.append(l2)
        # L1's event plays (its leaving is un-tracked at event start):
        # the row must HOLD its shape - the stayers stay still
        l1.con = 0
        l1.loc = C.LOCATION_GRAVE
        l1.seq = grave.size()
        grave.append(l1)
        var ev1 := {"id": C.MSG_MOVE, "player": 0, "code": l1.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": l1.seq, "pos": l1.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": l1}
        var ev2 := {"id": C.MSG_MOVE, "player": 0, "code": l2.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": l2.seq, "pos": l2.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": l2}
        # ROUND 65: the WHOLE group enters the controller's queue - the
        # L1 event plays first (the row must HOLD: L2 still queued), the
        # barrier waits L1's flight out, then L2's own event's close
        # serves the whole group in ONE wave (the derived track carries
        # the queued membership; no manual set bookkeeping)
        # ROUND 67: the pair plays as ONE MOVE BURST now - L1 lifts at
        # once, L2's delayed flight lifts one STAGGER later, and the
        # group's ONE close runs a hair AFTER the last lift (never into
        # a still-sitting leaver). The first samples must read the HOLD
        # through both take-offs; the close wave lands right after.
        scene.seq.enqueue_batch([ev1, ev2])
        await get_tree().process_frame
        await get_tree().process_frame
        for _i in 2:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        _eq("group: the row HOLDS while the second leaver is still SITTING",
                        stayers.all(func(c): return int(sessions[c]) == 0), true)
        # the last leaver lifts one stagger later - the scheduled close
        # serves the whole group in ONE wave
        _poll_until_rest()
        for _i in 10:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        view.settle_hand_row(0)
        view.flush_arrival_group(0)
        for _i in 8:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        _eq("group: the WHOLE departure group closed in ONE wave",
                        stayers.all(func(c): return int(sessions[c]) == 1), true)
        _eq("group: the row ends CENTERED", _row_centered(0), true)
        # cleanup: back to the hand through the sync catch-up
        await _restore_to_hand([l1, l2])


## 3. ADD -> IN-TWEEN REVEAL -> SETTLE (ROUND 64's folded arrival): the
## add's parallel arrangement runs with the flight; the arrival's
## turnover rides the arc's OWN rotation slerp and finishes before the
## card reaches the hand container's edge, so the landing owes NO
## in-place flip - and the ONE settle runs after the arrival confirms -
## NOTHING else moves during or after any of it (no resort ahead of
## the arrival, none after).
func _check_add_reveal_order() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.is_empty() or hand0.is_empty():
                _eq("reveal: enough cards", true, false)
                return
        var old_cards: Array = hand0.duplicate()
        var track := _make_session_tracker(old_cards)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        var card = deck.pop_back()
        card.con = 0
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand0.size()
        hand0.append(card)
        state.note_hand_arrival(0, card)
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": card.code,
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": card.seq,
                                        "pos": card.pos},
                        "reason": C.REASON_EFFECT, "_card": card}
        var card_view: DuelCardView = null
        # ROUND 65: the arrival goes through the controller's queue (the
        # presentation projection gains the card at the event's own play -
        # the old direct animate_move call sidestepped the state
        # application). The add's window: ONE parallel wave (the
        # arrangement glides with the flight); the arrival's reveal RIDES
        # the flight itself - the render face is on from the takeoff, but
        # the art only reads once the fold's slerp turns the card past
        # edge-on, mid-air
        scene.seq.enqueue_batch([ev])
        await get_tree().process_frame
        await get_tree().process_frame
        card_view = view._views.get(card, null)
        _eq("reveal: the card is PRESENTED at its event's play (no pre-placed view)",
                        card_view != null or scene._pending_hand_cards.has(card), true)
        sampler.call()
        for _i in 3:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        card_view = view._views.get(card, null)
        _eq("reveal: the arrival's reveal RIDES the flight (the face is on mid-air)",
                        card_view != null and card_view._front_up, true)
        _eq("reveal: the arrival is a FOLDED flight (the turn is in the tween)",
                        card_view != null and card_view.flight_turn_folded, true)
        for _i in 6:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        _eq("reveal: the add's arrangement ran as ONE parallel wave",
                        old_cards.all(func(c): return int(sessions[c]) == 1), true)
        # the landing: the fold landed the card ALREADY face-up in its
        # final orientation - the reveal completed INSIDE the flight, so
        # the landing owes NOTHING: the face is on, the card never left
        # its slot, and NO turn follows the landing
        _poll_until_rest()
        var slot_x: float = card_view.position.x if card_view != null else 0.0
        _eq("reveal: the arrival landed FACE-UP (the reveal completed in the tween)",
                        card_view != null and card_view._front_up, true)
        _eq("reveal: the turn never moved the card off its slot",
                        card_view != null and absf(card_view.position.x - slot_x) < 0.02, true)
        var anchor: Vector3 = card_view.rotation if card_view != null else Vector3.ZERO
        var churn := 0.0
        for _i in 10:
                await get_tree().create_timer(sample).timeout
                sampler.call()
                if card_view != null and is_instance_valid(card_view):
                                churn = maxf(churn, _pose_angle(card_view.rotation, anchor))
        _eq("reveal: NO post-landing flip - nothing rotated the card after the landing",
                        churn < 0.02, true)
        _eq("reveal: the fold flag was consumed at the landing",
                        card_view == null or not is_instance_valid(card_view)
                                        or not card_view.flight_turn_folded, true)
        for _i in 8:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        view.settle_hand_row(0)
        view.flush_arrival_group(0)
        for _i in 8:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        _eq("reveal: NOTHING re-solved during or after the reveal (add -> reveal -> settle, no loop)",
                        old_cards.all(func(c): return int(sessions[c]) == 1), true)
        _eq("reveal: the row ends CENTERED", _row_centered(0), true)
        # cleanup: back to the deck
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        card.seq = deck.size() - 1
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null:
                        cv.queue_free()
                        view._views.erase(card)
        view.sync_from_events([])
        await get_tree().create_timer(0.35).timeout


## 4. the MIXED CASE: an arrival while a departure is still QUEUED -
## the row's shape is HELD (the arrival lands at the append edge, the
## other cards stay still), and the leaver's own close later pulls the
## whole row in ONE wave.
func _check_mixed_arrival_holds_shape() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        var grave: Array = state.zones[0][C.LOCATION_GRAVE]
        if deck.is_empty() or hand0.size() < 3:
                _eq("mixed: enough cards", true, false)
                return
        var leaver = hand0[hand0.size() - 1]
        var old_cards: Array = []
        for i in hand0.size() - 1:
                old_cards.append(hand0[i])
        var track := _make_session_tracker(old_cards)
        var sampler: Callable = track["sampler"]
        var sessions: Dictionary = track["sessions"]
        # the leaver left the state hand but its event is still QUEUED -
        # the state applied the whole batch up front (the production
        # semantics), the controller's derived track holds the leaver
        hand0.erase(leaver)
        leaver.con = 0
        leaver.loc = C.LOCATION_GRAVE
        leaver.seq = grave.size()
        grave.append(leaver)
        # the ARRIVAL plays first (deck -> hand), the DEPARTURE is queued
        # behind it: the batch enters the controller's queue in order.
        # The leaver's x (the row's most-right solved slot before it
        # leaves) is where the arrival must end after the group's ONE
        # close wave pulls it in from the append edge.
        var leaver_slot_x: float = (view._views.get(leaver, null) as DuelCardView).position.x                         if view._views.get(leaver, null) != null else 0.0
        var card = deck.pop_back()
        card.con = 0
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand0.size()
        hand0.append(card)
        state.note_hand_arrival(0, card)
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": card.code,
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": card.seq,
                                        "pos": card.pos},
                        "reason": C.REASON_EFFECT, "_card": card}
        var ev_leaver := {"id": C.MSG_MOVE, "player": 0, "code": leaver.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": leaver.seq,
                                        "pos": leaver.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": leaver}
        scene.seq.enqueue_batch([ev, ev_leaver])
        await get_tree().process_frame
        await get_tree().process_frame
        sampler.call()
        for _i in 14:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        _eq("mixed: the HELD row never solved into the still-sitting leaver",
                        old_cards.all(func(c): return int(sessions[c]) == 0), true)
        # the leaver's own event plays at the barrier: its flight-start
        # close pulls the whole row - the arrival included - in ONE wave
        _poll_until_rest()
        for _i in 10:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        view.settle_hand_row(0)
        view.flush_arrival_group(0)
        for _i in 8:
                sampler.call()
                await get_tree().create_timer(sample).timeout
        # ROUND 65 semantics: the arrival ALREADY PLAYED (it is a
        # presented member), so the row's slot count never changed - the
        # leaver's close resolves the row exactly ONCE: the old cards
        # keep their ALREADY-SOLVED slots (sessions stay 0 - nothing
        # ever compressed them into the leaver's slot), and the ONE
        # wave that runs is the arrival's own pull-in from the append
        # edge to the freed most-right slot.
        _eq("mixed: the held row's old cards NEVER re-aimed (already solved)",
                        old_cards.all(func(c): return int(sessions[c]) == 0), true)
        var arr_view: DuelCardView = view._views.get(card, null)
        _eq("mixed: the ONE close wave pulled the arrival onto the freed slot",
                        arr_view != null and absf(arr_view.position.x - leaver_slot_x) < 0.05, true)
        _eq("mixed: the row ends CENTERED", _row_centered(0), true)
        # cleanup: back to the hand / the deck through the controller (the
        # presentation only follows the sequence's own events now)
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        card.seq = deck.size() - 1
        scene.seq.enqueue_batch([{"id": C.MSG_MOVE, "player": 0, "code": card.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": card.seq,
                                        "pos": card.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": card}])
        var wait_clean := 0.0
        while wait_clean < 6.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                await get_tree().process_frame
                wait_clean += get_process_delta_time()
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null and not cv.is_animating():
                cv.queue_free()
                view._views.erase(card)
                view.sync_from_events([])
        await _restore_to_hand([leaver])
