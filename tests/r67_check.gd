# ROUND 67 verification - the identity-tagged move playback, the
# queued-shuffle hold, the shuffle-order fidelity, the move-burst cascade
# and the no-snap sync, checked against the LIVE duel scene:
#
#   1. SHUFFLE-ORDER FIDELITY (pure state): the engine's random
#      permutation arrives in MSG_SHUFFLE_HAND and the mirror adopts it
#      VERBATIM - never a re-sort by code / seq, in either direction.
#   2. THE MOVE IDENTITY TAG (the "returned card stays in hand" class):
#      two deck-bottom returns applied in ONE batch both freeze
#      to.seq = 0; the second apply re-sequences the first card to
#      seq 1, so the old play-time slot lookup named the WRONG card.
#      The apply-time _moved_card tag pins each event to ITS card, and
#      the playback (a MOVE BURST) flies BOTH cards out in a cascade.
#   3. THE QUEUED-SHUFFLE HOLD (the resort "looping 3 times" class): a
#      hand-leaving self-placement followed by a MSG_SHUFFLE_HAND - the
#      intermediate departure-close wave is held (the shuffle's own
#      gather + deal own the row's next shape), so the whole flow reads
#      as ONE resort (2 waves, never 3).
#   4. THE NO-SNAP SYNC (the "textures blackout" class): a state-only
#      deck return (the still-sitting leaver) carried out by the
#      catch-up sync - a FLIGHT with the rotation carried and the face
#      deferred to the rest, never the old apply_pose snap that hid the
#      front quad mid-air.
#   5. THE STAGGER KNOB: the group-move stagger setting drives the
#      burst spacing; 0 disables the burst (plain serial play).
#
#   godot --headless --path . res://tests/r67_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
        print("[r67] probe ready")
        seed(20261215)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        _check_shuffle_order_fidelity()
        DuelSession.set_config({
                "nickname": "R67Check",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 42167,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                print("[r67] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _check_deck_return_identity_burst()
        await _check_queued_shuffle_single_wave()
        await _check_sync_no_snap()
        _check_stagger_knob()
        print("r67 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r67] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        print("[r67] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


# ---------- 1. the shuffle-order fidelity (pure state) ----------
func _check_shuffle_order_fidelity() -> void:
        var st := DuelState.new(0, 0)
        st.seed_zone_card(0, 111111, C.LOCATION_HAND, 0, C.POS_FACEDOWN_ATTACK)
        st.seed_zone_card(0, 222222, C.LOCATION_HAND, 1, C.POS_FACEDOWN_ATTACK)
        st.seed_zone_card(0, 333333, C.LOCATION_HAND, 2, C.POS_FACEDOWN_ATTACK)
        var name_of := func(id: int) -> String:
                return str(C.MSG_NAMES.get(id, "MSG_%d" % id))
        # the engine's RANDOM permutation: 333 at the front, then 111, 222 -
        # a code-sorted or seq-sorted reorder would give 111/222/333
        var shuffled := {"id": C.MSG_SHUFFLE_HAND, "name": name_of.call(C.MSG_SHUFFLE_HAND),
                "player": 0, "codes": [333333, 111111, 222222]}
        st.apply_event(shuffled)
        var got0: Array = []
        for c in (st.zones[0][C.LOCATION_HAND] as Array):
                got0.append(int(c.code))
        _eq("fidelity: the mirror adopts the engine's permutation VERBATIM",
                                        got0, [333333, 111111, 222222])
        var order0: Array = []
        for c in st.hand_visual_order(0):
                order0.append(int(c.code))
        _eq("fidelity: the visual order follows the new array order",
                                        order0, [333333, 111111, 222222])
        # a SECOND shuffle with a different permutation - the mirror follows
        # again (never sticky, never derived)
        var shuffled2 := {"id": C.MSG_SHUFFLE_HAND, "name": name_of.call(C.MSG_SHUFFLE_HAND),
                "player": 0, "codes": [111111, 222222, 333333]}
        st.apply_event(shuffled2)
        var got1: Array = []
        for c in (st.zones[0][C.LOCATION_HAND] as Array):
                got1.append(int(c.code))
        _eq("fidelity: a second permutation overwrites in ITS order",
                                        got1, [111111, 222222, 333333])


# ---------- 2. the move identity tag + the burst ----------
func _check_deck_return_identity_burst() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck0: Array = state.zones[0][C.LOCATION_DECK]
        if hand0.size() < 3:
                _eq("identity: enough hand cards", true, false)
                return
        var a = hand0[0]
        var b = hand0[1]
        # TWO deck-bottom returns, BOTH frozen at to.seq = 0 (exactly what
        # the engine reports for "return 2 cards from your hand to the deck")
        var ev1 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(a.code),
                "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": int(a.pos)},
                "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                "reason": C.REASON_EFFECT}
        var ev2 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(b.code),
                "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 1, "pos": int(b.pos)},
                "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                "reason": C.REASON_EFFECT}
        # the WHOLE batch applies to the state up front (the real semantics)
        state.apply_event(ev1)
        state.apply_event(ev2)
        _eq("identity: ev1 carries ITS card (the apply-time tag)",
                                        ev1.get("_moved_card", null) == a, true)
        _eq("identity: ev2 carries ITS card (the frozen slot would drift)",
                                        ev2.get("_moved_card", null) == b, true)
        _eq("identity: the deck bottom holds b (the second return)",
                                        deck0[0] == b, true)
        _eq("identity: a re-sequenced above b (never both at seq 0)",
                                        deck0[1] == a, true)
        scene.seq.enqueue_batch([ev1, ev2])
        await _wait_timeline_drained()
        # the burst stamps: member 0 immediate, member 1 one stagger later
        _eq("identity: the pair played as ONE MOVE BURST",
                                        float(ev1.get("_burst_delay", -1.0)) == 0.0
                                        and float(ev2.get("_burst_delay", -1.0)) > 0.0, true)
        var av: DuelCardView = view._views.get(a, null)
        var bv: DuelCardView = view._views.get(b, null)
        _eq("identity: a's view rests in the DECK (never stayed in hand)",
                                        av != null and av.loc == C.LOCATION_DECK and not av.is_animating(), true)
        _eq("identity: b's view rests in the DECK (never stayed in hand)",
                                        bv != null and bv.loc == C.LOCATION_DECK and not bv.is_animating(), true)
        if av != null and bv != null:
                var deck_pos_a := view._stack_position(0, C.LOCATION_DECK, int(a.seq), false)
                var deck_pos_b := view._stack_position(0, C.LOCATION_DECK, int(b.seq), false)
                _eq("identity: a landed on its re-sequenced stack slot",
                                                av.position.distance_to(deck_pos_a) < 0.02, true)
                _eq("identity: b landed on the bottom slot",
                                                bv.position.distance_to(deck_pos_b) < 0.02, true)
        # the hand row closed over both departures
        var state_hand: Array = state.zones[0][C.LOCATION_HAND]
        var stayed := 0
        for card in state_hand:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot := view._hand_slot_at(0, view.presented_hand_index(0, card),
                                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        stayed += 1
        _eq("identity: every remaining hand card rests on its solved slot",
                                        stayed, 0)


# ---------- 3. the queued-shuffle hold ----------
func _check_queued_shuffle_single_wave() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if hand0.size() < 3:
                _eq("hold: enough hand cards", true, false)
                return
        var leaver = hand0[0]
        var rest: Array = hand0.slice(1)
        # the self-placement flow: the card leaves the hand for the SZONE,
        # then the engine shuffles the hand (a real MSG_SHUFFLE_HAND with the
        # true random permutation rides behind the move)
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
        _eq("hold: the queued-shuffle flag is UP for side 0",
                                        view.shuffle_pending(0), true)
        var wc := WaveCounter.new()
        var waited := 0.0
        while waited < 15.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
                wc.sample(view, 0)
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_timeline_drained()
        _eq("hold: the flag released after the drain",
                                        view.shuffle_pending(0), false)
        # ROUND 71 (the owner's new spec): the leaver's close now rides its own
        # flight as the PARALLEL DISPLACEMENT (an extra wave, NOT a resort:
        # "hand cards dynamic displacement just in time parallel to the
        # card(s) movement") - the shuffle itself still plays ONE gather+deal.
        _eq("hold: the flow reads as the parallel displacement + ONE resort"
                        + " (never one per shuffle)", wc.waves <= 3, true)
        var lv: DuelCardView = view._views.get(leaver, null)
        _eq("hold: the leaver rests in the SZONE",
                                        lv != null and lv.loc == C.LOCATION_SZONE and not lv.is_animating(), true)
        # the visual order follows the engine's permutation
        var order: Array = []
        for c in state.hand_visual_order(0):
                order.append(int(c.code))
        _eq("hold: the hand's visual order IS the shuffled permutation",
                                        order, codes_rev)


# ---------- 4. the no-snap sync ----------
func _check_sync_no_snap() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        if hand0.is_empty():
                _eq("nosnap: enough hand cards", true, false)
                return
        var r = hand0[hand0.size() - 1]
        var cv: DuelCardView = view._views.get(r, null)
        if cv == null:
                _eq("nosnap: the still-sitting leaver has a view", true, false)
                return
        # a STATE-ONLY deck return (its presentation event never enqueued -
        # the still-sitting leaver): the catch-up sync must CARRY it out
        var ev := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": int(r.code),
                "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": int(r.seq), "pos": int(r.pos)},
                "to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
                "reason": C.REASON_EFFECT}
        state.apply_event(ev)
        var rot0 := cv.rotation
        view.sync_from_events([])
        _eq("nosnap: the catch-up started a FLIGHT (never an instant snap)",
                                        cv.is_animating(), true)
        _eq("nosnap: the take-off rotation is untouched (the apply_pose snap is gone)",
                                        cv.rotation, rot0)
        _eq("nosnap: the front quad still shows at take-off (the art leads)",
                                        cv._front.visible, true)
        var waited := 0.0
        while waited < 5.0 and cv.is_animating():
                await get_tree().process_frame
                waited += get_process_delta_time()
        _eq("nosnap: the flight completed", cv.is_animating(), false)
        _eq("nosnap: the face-off landed at the face-down rest",
                                        cv._front.visible, false)
        _eq("nosnap: the card rests in the deck",
                                        cv.loc == C.LOCATION_DECK, true)
        # cleanup: the projection drops the never-presented leaver
        scene.hand_presented.rebuild_from_state(0, state.zones[0][C.LOCATION_HAND])
        scene.seq._refresh_hand_track()
        view.hand_anim.flush_arrival_group(0)


# ---------- 5. the stagger knob ----------
func _check_stagger_knob() -> void:
        _eq("knob: the default stagger is 0.08 s",
                                        absf(view._move_stagger() - 0.08) < 0.001, true)
        AppSettings.set_setting("duel_move_stagger", 0.0)
        _eq("knob: 0 disables the burst stagger",
                                        view._move_stagger() <= 0.005, true)
        AppSettings.set_setting("duel_move_stagger", 0.20)
        _eq("knob: the slider value applies live",
                                        absf(view._move_stagger() - 0.20) < 0.001, true)
        AppSettings.set_setting("duel_move_stagger", 0.08)


# ---------- the shared waits (r65's idioms) ----------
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
        while waited < 40.0 and stable < 1.2:
                if scene._event_queue.is_empty() and not scene._timeline_active:
                        stable += get_process_delta_time()
                else:
                        stable = 0.0
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_hand_rest()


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
