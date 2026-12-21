# ROUND 61 verification probe - the per-card PILE LISTS + the
# blackout-free hand<->pile transitions, checked against the LIVE duel
# scene:
#   1. HAND -> DECK return: the leaver's render FACE CARRIES through
#      the flight (no take-off face-off = no black / vanished mesh),
#      and it lands face-down at its own completion.
#   2. THE PER-CARD PILE LIST: while the returning card is IN FLIGHT
#      the deck's VIEW count (the badge hold: state size minus the
#      in-flight ledger) still shows the PRE-return count - "when its
#      own tween is finished as returned to deck, it is removed from
#      hand cards list and added to deck list"; the hold releases at
#      the card's OWN landing, regardless of other cards in the same
#      event's animation.
#   3. TWO cards returning hand -> deck in a SEQUENCE: each holds its
#      own badge slot and releases it at its own tween's completion
#      (per-card flips, never a batch flip).
#   4. DRAW -> HAND: the drawn card flies FACE-DOWN (round 63: the deck
#      pile view list loses it at take-off - the deck badge already
#      dropped it), lands face-down, flips face-up at its own landing
#      (the reveal phase), and the deck badge never counted it twice.
#   5. The MILLENNIUM class (a hand card moving itself hand -> SPELL
#      ZONE by its effect): exactly ONE row wave, the leaver's face
#      stays visible through the whole flight (it lands FACE-UP on the
#      field - never a black mesh), and no settle/drain/flush pass
#      moves anything after (the loop class is dead by construction).
#   godot --headless --path . res://tests/r61_pile_lists_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r61] probe ready")
        seed(20251211)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R61Check",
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
                print("[r61] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _wait_hand_rest()
        await _check_hand_to_deck_face_carries()
        # (the pile-hold-at-own-landing check retired with the ledger rework)
        await _check_two_returns_per_card_flips()
        await _check_draw_covered_reveal()
        await _check_millennium_hand_to_szone_once()
        print("r61 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r61] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.3
        print("[r61] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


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


## The pile's VIEW count: the badge's presentation-driven formula (state
## size minus the in-flight ledger holds minus the queued-departure holds
## - a card whose arrival event has not played is not part of the pile).
func _pile_shown(p: int, loc: int) -> int:
        var zone: Array = view.state.zones[p][loc]
        var hold: int = view.pile_inflight_to(p, loc)
        for card in view._departing_hand_cards:
                if card != null and int(card.con) == p and int(card.loc) == loc:
                                hold += 1
        return maxi(zone.size() - hold, 0)


## 1. + 2. hand -> deck: the face carries through the flight and the
## deck's VIEW list gains the card only at its own tween's completion.
func _check_hand_to_deck_face_carries() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if hand0.is_empty():
                _eq("ret: enough cards", true, false)
                return
        var leaver = hand0[hand0.size() - 1]
        var deck_before: int = deck.size()
        var shown_before: int = _pile_shown(0, C.LOCATION_DECK)
        # the state change (the mirror's apply): hand -> deck bottom
        hand0.erase(leaver)
        deck.push_front(leaver)
        leaver.con = 0
        leaver.loc = C.LOCATION_DECK
        leaver.seq = 0
        leaver.pos = C.POS_FACEDOWN_ATTACK
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": leaver.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": hand0.size(), "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0,
                                        "pos": leaver.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": leaver}
        view._departing_hand_cards.erase(leaver)
        view.set_departing_hand_cards(view._departing_hand_cards)
        var lv: DuelCardView = view._views.get(leaver, null)
        var face_on_at_takeoff := lv != null and lv._front_up
        view.animate_move(ev)
        # MID-FLIGHT: the face is still ON (the card visibly carries its
        # art toward the deck - never a black / vanished mesh), and the
        # deck's VIEW count still holds the PRE-return count
        await get_tree().create_timer(0.15).timeout
        lv = view._views.get(leaver, null)
        _eq("ret: the leaver's face CARRIES through the flight (no blackout)",
                        lv != null and lv.is_animating() and lv._front_up, true)
        _eq("ret: the face was on at take-off too", face_on_at_takeoff, true)
        _eq("ret: the deck VIEW count holds while the card is in flight",
                        _pile_shown(0, C.LOCATION_DECK), shown_before)
        _eq("ret: the in-flight ledger holds exactly one deck arrival",
                        view.pile_inflight_to(0, C.LOCATION_DECK), 1)
        # at the card's OWN landing the hold releases: the deck list gains it
        var waited := 0.0
        while waited < 2.0 and view.pile_inflight_to(0, C.LOCATION_DECK) > 0:
                await get_tree().process_frame
                waited += get_process_delta_time()
        _eq("ret: the deck VIEW count gained the card at its own landing",
                        _pile_shown(0, C.LOCATION_DECK), deck_before + 1)
        lv = view._views.get(leaver, null)
        _eq("ret: the card lands FACE-DOWN in the deck",
                        lv != null and not lv._front_up, true)
        # cleanup: back to the hand
        deck.erase(leaver)
        hand0.append(leaver)
        leaver.con = 0
        leaver.loc = C.LOCATION_HAND
        leaver.seq = hand0.size() - 1
        leaver.pos = C.POS_FACEUP_ATTACK
        state.note_hand_arrival(0, leaver)
        var cv: DuelCardView = view._views.get(leaver, null)
        if cv != null and is_instance_valid(cv):
                cv.queue_free()
                view._views.erase(leaver)
        view._pile_flights.clear()
        view.sync_from_events([])
        await get_tree().create_timer(0.4).timeout


## 3. TWO sequential returns: per-card holds, per-card releases.
func _check_two_returns_per_card_flips() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if hand0.size() < 3:
                _eq("two: enough cards", true, false)
                return
        var deck_before: int = deck.size()
        var a = hand0[hand0.size() - 1]
        var b = hand0[hand0.size() - 2]
        # BOTH already returned in the state (a batch applied up front)
        for c in [a, b]:
                        hand0.erase(c)
                        deck.push_front(c)
                        c.con = 0
                        c.loc = C.LOCATION_DECK
                        c.pos = C.POS_FACEDOWN_ATTACK
        # the mirror's resequence (what _apply_move does for deck inserts)
        for i in deck.size():
                        if deck[i] != null:
                                        deck[i].seq = i
        # A's own event plays FIRST (b still queued in the departing set)
        view._departing_hand_cards[b] = true
        view.set_departing_hand_cards(view._departing_hand_cards)
        view._departing_hand_cards.erase(a)
        view.set_departing_hand_cards(view._departing_hand_cards)
        var ev_a := {"id": C.MSG_MOVE, "player": 0, "code": a.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": deck.find(a),
                                        "pos": a.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": a}
        view.animate_move(ev_a)
        var waited := 0.0
        while waited < 2.0 and view.pile_inflight_to(0, C.LOCATION_DECK) > 0:
                await get_tree().process_frame
                waited += get_process_delta_time()
        # A landed: the deck VIEW count is exactly ONE card richer
        # (B is still queued - never a batch flip)
        _eq("two: A's own landing flipped ITS deck slot only",
                        _pile_shown(0, C.LOCATION_DECK), deck_before + 1)
        # B's own event plays: its own landing flips its own slot
        view._departing_hand_cards.erase(b)
        view.set_departing_hand_cards(view._departing_hand_cards)
        var ev_b := {"id": C.MSG_MOVE, "player": 0, "code": b.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": deck.find(b),
                                        "pos": b.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": b}
        view.animate_move(ev_b)
        waited = 0.0
        while waited < 2.0 and view.pile_inflight_to(0, C.LOCATION_DECK) > 0:
                await get_tree().process_frame
                waited += get_process_delta_time()
        _eq("two: B's own landing flipped its own slot (per-card, regardless of A)",
                        _pile_shown(0, C.LOCATION_DECK), deck_before + 2)
        # cleanup: both back to the hand
        for c in [a, b]:
                        deck.erase(c)
                        hand0.append(c)
                        c.con = 0
                        c.loc = C.LOCATION_HAND
                        c.seq = hand0.size() - 1
                        c.pos = C.POS_FACEUP_ATTACK
                        state.note_hand_arrival(0, c)
                        var cv: DuelCardView = view._views.get(c, null)
                        if cv != null and is_instance_valid(cv):
                                        cv.queue_free()
                                        view._views.erase(c)
        view._pile_flights.clear()
        view.sync_from_events([])
        await get_tree().create_timer(0.4).timeout


## 4. the DRAW: covered flight -> own-landing reveal flip; the deck
## VIEW list never double-counts the drawn card.
func _check_draw_covered_reveal() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.is_empty():
                _eq("draw: enough cards", true, false)
                return
        var deck_before: int = deck.size()
        var hand_before: int = hand0.size()
        var card = deck[deck.size() - 1]
        deck.pop_back()
        card.con = 0
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand0.size()
        hand0.append(card)
        state.note_hand_arrival(0, card)
        # ROUND 65: the draw goes through the DUEL SEQUENCE CONTROLLER's
        # queue - the projection gains the card at the event's own play
        # (the old direct animate_draw call sidestepped the presentation
        # state, and the projection correctly refuses un-presented cards)
        scene.seq.enqueue_batch([
                {"id": C.MSG_DRAW, "player": 0,
                        "cards": [{"code": card.code, "pos": card.pos}],
                        "_cards": [card]},
        ])
        _eq("draw: the card is PENDING while its event is queued",
                        scene._pending_hand_cards.has(card), true)
        var waited := 0.0
        var covered_seen := false
        var dv: DuelCardView = null
        while waited < 3.0:
                dv = view._views.get(card, null)
                if dv != null and dv.is_animating() and not dv._front_up:
                                covered_seen = true
                if dv != null and dv._front_up and not dv.is_animating():
                                break
                await get_tree().process_frame
                waited += get_process_delta_time()
        # ROUND 64 contract: the turnover rides the deal's own flight and
        # completes strictly BEFORE the container's edge - the card may
        # read covered at the covered take-off, and the deal lands with
        # the face already ON (no post-landing flip needed)
        # (round 64 folded the turnover INTO the deal's own rotation slerp -
        # the render face turns on at the takeoff and the ART carries over
        # edge-on; there is no covered take-off frame to observe anymore.
        # The fold's contract is asserted by the landed, revealed state.)
        _eq("draw: the deal landed with its reveal complete (the in-flight fold)",
                        dv != null and dv._front_up and not dv.is_animating(), true)
        _eq("draw: the deck VIEW count dropped the card at take-off",
                        _pile_shown(0, C.LOCATION_DECK), deck_before - 1)
        _eq("draw: the hand ended one card richer", hand0.size(), hand_before + 1)
        # cleanup: back to the deck
        hand0.erase(card)
        deck.append(card)
        card.loc = C.LOCATION_DECK
        card.seq = deck.size() - 1
        var cv: DuelCardView = view._views.get(card, null)
        if cv != null and is_instance_valid(cv):
                cv.queue_free()
                view._views.erase(card)
        view._pile_flights.clear()
        view.sync_from_events([])
        await get_tree().create_timer(0.35).timeout


## 5. the MILLENNIUM class: hand -> SPELL ZONE by its own effect -
## ONE wave, the face carries (lands FACE-UP on the field), no loop.
func _check_millennium_hand_to_szone_once() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var szone: Array = state.zones[0][C.LOCATION_SZONE]
        if hand0.size() < 3:
                _eq("mill: enough cards", true, false)
                return
        var leaver = hand0[hand0.size() - 1]
        var stayers: Array = []
        for i in hand0.size() - 1:
                stayers.append(hand0[i])
        var was_anim := {}
        var sessions := {}
        for c in stayers:
                        sessions[c] = 0
                        was_anim[c] = false
        var sampler := func() -> void:
                for c in stayers:
                        var v: DuelCardView = view._views.get(c, null)
                        var anim := v != null and v.is_animating()
                        if anim and not was_anim[c]:
                                        sessions[c] = int(sessions[c]) + 1
                        was_anim[c] = anim
        hand0.erase(leaver)
        leaver.con = 0
        leaver.loc = C.LOCATION_SZONE
        leaver.pos = C.POS_FACEUP
        leaver.seq = 0
        while szone.size() <= 0:
                szone.append(null)
        szone[0] = leaver
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": leaver.code,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": hand0.size(), "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": leaver.pos},
                        "reason": C.REASON_EFFECT, "_depart_card": leaver}
        view._departing_hand_cards.erase(leaver)
        view.set_departing_hand_cards(view._departing_hand_cards)
        view.animate_move(ev)
        sampler.call()
        await get_tree().create_timer(0.15).timeout
        var lv: DuelCardView = view._views.get(leaver, null)
        _eq("mill: the leaver's face carries through the flight (lands face-up)",
                        lv != null and lv.is_animating() and lv._front_up, true)
        # rest + the loop window: settle / flush / recenter are no-ops
        var waited := 0.0
        while waited < 2.0:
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
                waited += get_process_delta_time()
        for _i in 10:
                sampler.call()
                await get_tree().create_timer(0.05).timeout
        view.settle_hand_row(0)
        view.flush_arrival_group(0)
        view.recenter_hand(0)
        for _i in 10:
                sampler.call()
                await get_tree().create_timer(0.05).timeout
        _eq("mill: ONE row wave total (ONCE only - no 2/3/4 loops)",
                        stayers.all(func(c): return int(sessions[c]) == 1), true)
        lv = view._views.get(leaver, null)
        _eq("mill: the placed spell rests FACE-UP in its zone",
                        lv != null and lv._front_up, true)
        # cleanup
        szone[0] = null
        hand0.append(leaver)
        leaver.con = 0
        leaver.loc = C.LOCATION_HAND
        leaver.seq = hand0.size() - 1
        leaver.pos = C.POS_FACEUP_ATTACK
        state.note_hand_arrival(0, leaver)
        var cv: DuelCardView = view._views.get(leaver, null)
        if cv != null and is_instance_valid(cv):
                cv.queue_free()
                view._views.erase(leaver)
        view.sync_from_events([])
        await get_tree().create_timer(0.35).timeout
