# r68_check.gd - ROUND 68 verification - THE COMPILE REPAIRS + THE FOUR
# ROOT-CAUSE FIXES the never-running r66/r67 suites exposed once the tree
# parsed again:
#
#   1. THE SUPERSEDE CLAIM (director): re-registering the same (owner,
#      key) delay SWALLOWS the superseded payload (the same work re-
#      scheduled); an explicit kill_key still fires it once. The double
#      deal-out / double echo class is dead by construction.
#   2. THE DELAYED TAKE-OVER (flight handle): an immediate flight's
#      first-step retire used to kill a delayed flight created in the
#      same frame - the new deferral fired EARLY at the old tween's end
#      and is_animating() read false while the take-over sat unstarted.
#      Now: old fires at its own end, new at the NEW flight's end, and
#      the card rests at the take-over's target.
#   3. THE FREED-CAPTURE DRAIN (hand ledger): a card view freed
#      mid-flight drains its arrival ledger BY ITSELF - the promise
#      captures the INSTANCE ID (Godot substitutes NULL for a freed
#      capture at call time), so the dead member is matched and dropped
#      without any barrier poll. No wedge, ever.
#   4. THE DRIFTED-REMOVAL RESOLVER (state apply): the hostile double
#      deck-bottom return (both events frozen at from-seq of the pre-
#      batch hand) moves the ENGINE-NAMED card, not the slot's innocent:
#      the second return's blind slot grabbed the THIRD card and let
#      the real one rot in the hand ("returned card stays in hand").
#   5. THE KEYED DEAL-OUT (live): two resorts of one side scheduled in
#      quick succession hold ONE pending deal-out (the supersede), and
#      the row settles with the cards on their solved slots.
#
#   godot --headless --path . res://tests/r68_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
	print("[r68] probe ready")
	seed(20261216)
	get_window().size = Vector2i(1280, 720)
	for _i in 3:
		await get_tree().process_frame
	var dir := DuelTweenDirector.new()
	add_child(dir)
	await _check_supersede_claim(dir)
	await _check_delayed_takeover()
	await _check_freed_capture_drain(dir)
	_check_drifted_removal_resolver()
	DuelSession.set_config({
		"nickname": "R68Check",
		"deck_name": "TestDeck",
		"deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
		"mode": "single",
		"format": "GOAT",
		"lp": 8000,
		"hand": 5,
		"draw": 1,
		"seed": 42168,
	})
	var packed: PackedScene = load("res://scenes/Duel.tscn")
	scene = packed.instantiate()
	get_tree().root.add_child.call_deferred(scene)
	for _i in 5:
		await get_tree().process_frame
	view = scene.view
	if view == null:
		print("[r68] FAIL: no view")
		get_tree().quit(1)
		return
	await _wait_timeline_drained()
	await _check_keyed_deal_out()
	print("r68 checks: ", checks, " failures: ", failures.size())
	for f in failures:
		print("[r68] FAIL - ", f)
	print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
	get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
	checks += 1
	var ok: bool = got == want
	print("[r68] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
	if not ok:
		failures.append(what)


# ---------- 1. the supersede claim (director) --------------------------
func _check_supersede_claim(dir: DuelTweenDirector) -> void:
	var hits := {"n": 0}
	var cb := func() -> void: hits["n"] = int(hits["n"]) + 1
	var owner_a := Node.new()
	add_child(owner_a)
	# the SAME keyed delay registered TWICE: the second supersedes - the
	# first's payload is swallowed (pre-r68 both fired: a double deal-out)
	dir.delay(10.0, DuelTweenDirector.CH_TIMERS, cb, &"resort", owner_a)
	dir.delay(10.0, DuelTweenDirector.CH_TIMERS, cb, &"resort", owner_a)
	_eq("supersede: a re-claimed delay swallows the OLD payload (got "
			+ str(int(hits["n"])) + " fires, never 1)", int(hits["n"]), 0)
	dir.kill_key(owner_a, &"resort")
	_eq("supersede: the explicit kill fires the LIVE claim exactly once",
			int(hits["n"]), 1)
	# an UNKEYED delay is never superseded (independent work)
	dir.delay(10.0, DuelTweenDirector.CH_TIMERS, cb)
	_eq("supersede: an unkeyed delay stays independent",
			dir.channel_count(DuelTweenDirector.CH_TIMERS), 1)
	dir.snap_channels([DuelTweenDirector.CH_TIMERS])
	_eq("supersede: the skip pass still runs pending work",
			int(hits["n"]), 2)
	owner_a.queue_free()


# ---------- 2. the delayed take-over (flight handle) --------------------
func _check_delayed_takeover() -> void:
	var cover := DuelView3D.make_outline_texture()
	var card := DuelCardView.new(900010, cover)
	add_child(card)
	for _i in 3:
		await get_tree().process_frame
	var old_done := {"n": 0}
	var new_done := {"n": 0}
	card.animate_to(Vector3(0.0, 1.0, -1.0), Vector3.ZERO, 0.12)
	card.defer_flight_done(func() -> void: old_done["n"] = int(old_done["n"]) + 1)
	card.animate_shuffle_to(Vector3(1.0, 1.0, -1.0), Vector3.ZERO, 0.1, 0.25)
	_eq("takeover: is_animating stays TRUE through the delay window",
			card.is_animating(), true)
	card.defer_flight_done(func() -> void: new_done["n"] = int(new_done["n"]) + 1)
	var t := 0.0
	while t < 3.0 and (card.is_animating() or int(new_done["n"]) == 0):
		await get_tree().process_frame
		t += get_process_delta_time()
	_eq("takeover: the OLD promise fired at its OWN end (never swallowed)",
			int(old_done["n"]), 1)
	_eq("takeover: the NEW deferral fired at the NEW flight's end",
			int(new_done["n"]), 1)
	_eq("takeover: the card rests at the TAKE-OVER's target",
			card.position.distance_to(Vector3(1.0, 1.0, -1.0)) < 0.02, true)
	card.queue_free()


# ---------- 3. the freed-capture drain (hand ledger) --------------------
func _check_freed_capture_drain(dir: DuelTweenDirector) -> void:
	# a bare ledger: two hand-animator sides on a REAL view would need the
	# scene, so the unit checks the DIRECTOR side (a freed tween's payload
	# fires through the lost-resolution) - the live-side drain is covered
	# by r66's live section. Here: the payload of a freed-owner entry
	# fires exactly once (the null-capture class the ledger lambdas hit).
	var node := Node.new()
	add_child(node)
	var hits := {"n": 0}
	var cb := func() -> void: hits["n"] = int(hits["n"]) + 1
	var tw := node.create_tween()
	tw.tween_interval(30.0)
	dir.track(tw, DuelTweenDirector.CH_FLIGHTS, node, Callable(), &"", cb)
	_eq("drain: the entry is live while the node lives",
			dir.is_alive(DuelTweenDirector.CH_FLIGHTS), true)
	node.queue_free()
	for _i in 5:
		await get_tree().process_frame
	var t := 0.0
	while t < 2.0 and dir.is_alive(DuelTweenDirector.CH_FLIGHTS):
		await get_tree().process_frame
		t += get_process_delta_time()
	_eq("drain: the freed node's entry resolved through the lost path",
			dir.is_alive(DuelTweenDirector.CH_FLIGHTS), false)
	_eq("drain: the freed node's payload fired EXACTLY once",
			int(hits["n"]), 1)


# ---------- 4. the drifted-removal resolver (pure state) ---------------
func _check_drifted_removal_resolver() -> void:
	var st := DuelState.new(0, 0)
	st.seed_zone_card(0, 111111, C.LOCATION_HAND, 0, C.POS_FACEDOWN_ATTACK)
	st.seed_zone_card(0, 222222, C.LOCATION_HAND, 1, C.POS_FACEDOWN_ATTACK)
	st.seed_zone_card(0, 333333, C.LOCATION_HAND, 2, C.POS_FACEDOWN_ATTACK)
	var hand: Array = st.zones[0][C.LOCATION_HAND]
	var a = hand[0]
	var b = hand[1]
	var c = hand[2]
	# the HOSTILE pair: both to.seq = 0 (deck bottom), ev2's from.seq
	# frozen at the PRE-bATCH index 1 - after ev1 shifts the hand, the
	# blind slot grabs the innocent c and lets b rot in the hand
	var ev1 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": 111111,
			"from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": C.POS_FACEDOWN},
			"to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
			"reason": C.REASON_EFFECT}
	var ev2 := {"id": C.MSG_MOVE, "name": "move", "player": 0, "code": 222222,
			"from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 1, "pos": C.POS_FACEDOWN},
			"to": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": C.POS_FACEDOWN},
			"reason": C.REASON_EFFECT}
	st.apply_event(ev1)
	st.apply_event(ev2)
	var deck: Array = st.zones[0][C.LOCATION_DECK]
	_eq("resolver: ev1 tagged ITS card", ev1.get("_moved_card", null) == a, true)
	_eq("resolver: ev2 tagged the ENGINE-NAMED card (not the innocent)",
			ev2.get("_moved_card", null) == b, true)
	_eq("resolver: the deck bottom holds b", deck.size() > 0 and deck[0] == b, true)
	_eq("resolver: a re-sequenced above b", deck.size() > 1 and deck[1] == a, true)
	_eq("resolver: the innocent NEVER left the hand",
			(st.zones[0][C.LOCATION_HAND] as Array).has(c), true)
	_eq("resolver: the hand holds ONLY the innocent",
			(st.zones[0][C.LOCATION_HAND] as Array).size(), 1)


# ---------- 5. the keyed deal-out (live scene) -------------------------
func _check_keyed_deal_out() -> void:
	var state = scene.driver.state
	var hand0: Array = state.zones[0][C.LOCATION_HAND]
	if hand0.size() < 3:
		_eq("dealout: enough hand cards", true, false)
		return
	# TWO resorts of the same side scheduled in the SAME frame: the
	# second's deal-out registration SUPERSEDES the first's pending one
	view.resort_hand(0, 0.0)
	view.resort_hand(0, 0.05)
	_eq("dealout: ONE pending deal-out after a double schedule",
			view.anim.channel_count(DuelTweenDirector.CH_TIMERS), 1)
	var wc := WaveCounter.new()
	var waited := 0.0
	while waited < 8.0 and (view.anim.channel_count(DuelTweenDirector.CH_TIMERS) > 0
			or not view.anim.board_quiet()):
		wc.sample(view, 0)
		await get_tree().process_frame
		waited += get_process_delta_time()
	_eq("dealout: the row settled (one gather + ONE deal)",
			view.anim.board_quiet(), true)
	_eq("dealout: the whole flow reads as at most 2 waves",
			wc.waves <= 2, true)
	var strays := 0
	var presented: Array = view.presented_hand_cards(0)
	for i in presented.size():
		var cv: DuelCardView = view._views.get(presented[i], null)
		if cv == null or not is_instance_valid(cv):
			continue
		var slot := view._hand_slot_at(0, i, presented.size())
		if cv.position.distance_to(slot) > 0.06:
			strays += 1
	_eq("dealout: every hand card rests on its solved slot", strays, 0)


# ---------- the shared waits --------------------------------------------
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


## How many distinct ANIMATION WAVES swept side p's hand cards (the
## count of 0 -> N animating transitions, sampled every frame).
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
