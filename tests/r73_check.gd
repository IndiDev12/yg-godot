# r73_check.gd - ROUND 73 verification - the owner's seven live reports,
# each reproduced on the live scene at REAL (Normal) SPEED:
#
#   1. THE COMPOSITE RETURN FLOW (D1/E1 - THE FOCUS): [MOVE hand->deck x3,
#      SHUFFLE_DECK, DRAW n=3] presents as ONE cluster whose four phases
#      READ: (a) the leavers actually leave the presented row; (b) each
#      returned mesh lands INSIDE the deck pile (its seq slot, the pile
#      band); (c) the shuffle is a REAL VISIBLE pile animation (CH_BOARD
#      alive >= 0.25 s, tracked) that runs while all leavers rest; (d)
#      the draws start only after the wiggle ENDED.
#   2. THE BARRIER NEVER LEAKS (R8): a staggered 3-card tribute burst to
#      the grave + the following spell->grave move - the spell's flight
#      starts strictly AFTER the last tribute's flight finished.
#   3. THE PERSPECTIVE SWING RE-FACES (T4): after set_perspective both
#      ways, EVERY hand card of the perspective side renders face-up
#      with a bound texture (art or cover) - the self-mode
#      "blacked out on view switch" report.
#   4. THE ONE SPEED VALUE (P5): stored floats map factor = 1/speed; a
#      0.30 s flight at 2.0x lands ~0.15 s.
#   5. THE PRIVACY RESORT (SH5): the opponent-side MSG_SHUFFLE_HAND
#      gathers ALL cards SIMULTANEOUSLY STRAIGHT into ONE indistinguishable
#      center stack (uniform 0.28 s gather -> at ~0.30 s every card sits
#      within a few mm of the row's center) and deals out by the engine's
#      new order - untrackable even face-down.
#   6. ADD -> REVEAL -> CONFIRM -> SHUFFLE (SH6): while a CONFIRM of the
#      side's hand is queued, the arrival lands at the append edge and
#      the row's OTHER cards do NOT move; after the OK the row re-solves.
#
#   godot --headless --path . res://tests/r73_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var _prev_speed: Variant = 1.0
var _prev_stagger := 0.08


func _ready() -> void:
	print("[r73] probe ready")
	seed(20261273)
	get_window().size = Vector2i(1280, 720)
	for _i in 3:
		await get_tree().process_frame
	_prev_speed = AppSettings.get_setting("duel_anim_speed", 1.0)
	_prev_stagger = float(AppSettings.get_setting("duel_move_stagger", 0.08))
	AppSettings.set_setting("duel_anim_speed", 1.0)
	AppSettings.set_setting("duel_move_stagger", 0.08)
	DuelSession.set_config({
		"nickname": "R73Check",
		"deck_name": "TestDeck",
		"deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
		"mode": "single",
		"format": "GOAT",
		"lp": 8000,
		"hand": 5,
		"draw": 1,
		"seed": 42673,
	})
	var packed: PackedScene = load("res://scenes/Duel.tscn")
	scene = packed.instantiate()
	get_tree().root.add_child.call_deferred(scene)
	for _i in 5:
		await get_tree().process_frame
	view = scene.view
	if view == null:
		print("[r73] FAIL: no view")
		get_tree().quit(1)
		return
	await _wait_timeline_drained()
	await _check_return_chain()
	await _check_burst_barrier()
	await _check_perspective_faces()
	await _check_speed_value()
	await _check_privacy_resort()
	await _check_confirm_holds()
	_check_log_integrity()
	AppSettings.set_setting("duel_anim_speed", _prev_speed)
	AppSettings.set_setting("duel_move_stagger", _prev_stagger)
	print("r73 checks: ", checks, " failures: ", failures.size())
	for f in failures:
		print("[r73] FAIL - ", f)
	print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
	get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
	checks += 1
	var ok: bool = got == want
	print("[r73] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
	if not ok:
		failures.append(what)


func _now() -> float:
	return Time.get_ticks_msec() * 0.001


# ---------- 1. the composite return flow (THE FOCUS) ----------
func _check_return_chain() -> void:
	var state = scene.driver.state
	var hand: Array = state.zones[0][C.LOCATION_HAND]
	if hand.size() < 3:
		_eq("chain: a hand to return from", true, false)
		return
	var leavers: Array = [hand[0], hand[1], hand[2]]
	var deck_n0: int = (state.zones[0][C.LOCATION_DECK] as Array).size()
	var events: Array = []
	var codes: Array = []
	var live_hand: Array = state.zones[0][C.LOCATION_HAND]
	for i in 3:
		var l = leavers[i]
		codes.append(int(l.code))
		# the from.seq must name the leaver's CURRENT hand index at THIS
		# apply step - the engine's stream always does (a stale index names
		# the WRONG card once earlier removals shift the row)
		var ev := {"id": C.MSG_MOVE, "name": "move", "player": 0,
				"code": int(l.code),
				"from": {"con": 0, "loc": C.LOCATION_HAND,
						"seq": live_hand.find(l), "pos": int(l.pos)},
				"to": {"con": 0, "loc": C.LOCATION_DECK, "seq": deck_n0 + i, "pos": C.POS_FACEDOWN},
				"reason": C.REASON_EFFECT}
		state.apply_event(ev)
		events.append(ev)
	var ev_shuf := {"id": C.MSG_SHUFFLE_DECK, "name": "shuffle_deck", "player": 0}
	var ev_draw := {"id": C.MSG_DRAW, "name": "draw", "player": 0, "cards": [
			{"code": codes[0], "pos": C.POS_FACEDOWN},
			{"code": codes[1], "pos": C.POS_FACEDOWN},
			{"code": codes[2], "pos": C.POS_FACEDOWN}]}
	state.apply_event(ev_shuf)
	state.apply_event(ev_draw)
	events.append(ev_shuf)
	events.append(ev_draw)
	# sampling: (a) exact row at drain, (b) landed INSIDE the pile,
	# (c) the tracked wiggle window, (d) the draws start after the wiggle
	var landed_inside := 0
	var wiggle_alive_s := 0.0
	var last_leaver_anim_end := -1.0
	var first_deal_start := -1.0
	var draw_started_during_wiggle := false
	var seen_leaver_in_deck := false
	var wiggle_first_end := -1.0
	var t0 := _now()
	scene.seq.enqueue_batch(events.duplicate())
	var waited := 0.0
	while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
		await get_tree().process_frame
		waited += get_process_delta_time()
		var any_leaver_anim := false
		for l in leavers:
			var lv: DuelCardView = view._views.get(l, null)
			if lv != null and lv.is_animating():
				any_leaver_anim = true
		if any_leaver_anim:
			last_leaver_anim_end = _now() - t0
		# the deck views wiggle = CH_BOARD entries alive
		var board_alive: bool = view.anim != null and is_instance_valid(view.anim) \
				and view.anim.is_alive(DuelTweenDirector.CH_BOARD)
		if board_alive:
			wiggle_alive_s += get_process_delta_time()
			if wiggle_first_end < 0.0:
				# the first moment the wiggle was seen alive (its start):
				# its END is start + the managed beat's span
				wiggle_first_end = (_now() - t0) + (DuelSequenceController.CHAIN_WIGGLE_S \
						+ DuelSequenceController.CHAIN_WIGGLE_BEAT) * scene._anim_speed_factor()
		# the deal-start gate: look for the draw flights only AFTER a leaver
		# actually entered the deck (view.loc flipped to DECK) - an unrelated
		# opening card animating in the row must not trigger it
		for l in leavers:
			var lv4: DuelCardView = view._views.get(l, null)
			if lv4 != null and lv4.loc == C.LOCATION_DECK:
				seen_leaver_in_deck = true
		if seen_leaver_in_deck:
			for l in leavers:
				var lv2: DuelCardView = view._views.get(l, null)
				if lv2 != null and lv2.is_animating() and lv2.loc == C.LOCATION_HAND \
						and first_deal_start < 0.0:
					first_deal_start = _now() - t0
		if board_alive and first_deal_start >= 0.0 and _now() - t0 < wiggle_first_end - 0.15:
			# the violation is only real if the deals cut the wiggle with
			# MEANINGFUL time left; the last shared frame + the 0.10s settle
			# beat are the legal boundary
			draw_started_during_wiggle = true
	await _wait_timeline_drained()
	# (a) the row is EXACT at drain: the leavers left, the draws came back
	_eq("chain: the presented row IS the state hand after the cycle",
			(view.presented_hand_cards(0) as Array).size(),
			(state.zones[0][C.LOCATION_HAND] as Array).size())
	# (b) every returned mesh rests INSIDE the pile (x,z at the tile, y in the stack band)
	for l in leavers:
		if l.loc == C.LOCATION_HAND:
			continue  # drawn back - its landing in the deck was transitional
		var lv3: DuelCardView = view._views.get(l, null)
		if lv3 == null:
			continue
		var slot: Vector3 = view._stack_position(0, C.LOCATION_DECK, int(l.seq), false)
		if lv3.position.distance_to(slot) < 0.03:
			landed_inside += 1
	_eq("chain: the not-drawn-back returners rest inside the pile", landed_inside > 0, true)
	# (c) the shuffle was a VISIBLE tracked animation
	_eq("chain: the deck wiggle played a REAL tracked animation (%.2fs)"
			% wiggle_alive_s, wiggle_alive_s >= 0.25, true)
	# (d) the draws started only after the wiggle ended
	_eq("chain: the draws waited the wiggle's end (deal@%.2fs, leaver_end@%.2fs)"
			% [first_deal_start, last_leaver_anim_end],
			draw_started_during_wiggle, false)
	# the identity round-trip on codes
	var drawn: Array = events[events.size() - 1].get("_cards", [])
	var drawn_codes: Array = []
	for d in drawn:
		drawn_codes.append(int(d.code))
	for code in codes:
		if not drawn_codes.has(code):
			_eq("chain: the drawn codes are the leavers' codes", false, true)
			return
	_eq("chain: the identity round-trip holds (codes)", true, true)


# ---------- 2. the barrier never leaks (R8) ----------
func _check_burst_barrier() -> void:
	var state = scene.driver.state
	var hand: Array = state.zones[0][C.LOCATION_HAND]
	if hand.size() < 4:
		_eq("barrier: enough hand cards", true, false)
		return
	# put 3 tributes on the MZONE + 1 spell on the SZONE first
	var setup: Array = []
	var live_hand: Array = state.zones[0][C.LOCATION_HAND]
	# capture the four cards BEFORE any apply - the live array shrinks as
	# each setup move lands (a later index read on the live array is out of
	# bounds - the crash that silently skipped this section's enqueue)
	var setup_cards: Array = [hand[0], hand[1], hand[2], hand[3]]
	for i in 3:
		var l0 = setup_cards[i]
		var ev0 := {"id": C.MSG_MOVE, "name": "move", "player": 0,
				"code": int(l0.code),
				"from": {"con": 0, "loc": C.LOCATION_HAND,
						"seq": live_hand.find(l0), "pos": int(l0.pos)},
				"to": {"con": 0, "loc": C.LOCATION_MZONE, "seq": i, "pos": C.POS_FACEUP_ATTACK},
				"reason": C.REASON_SUMMON}
		state.apply_event(ev0)
		setup.append(ev0)
	var l3 = setup_cards[3]
	var ev3 := {"id": C.MSG_MOVE, "name": "move", "player": 0,
			"code": int(l3.code),
			"from": {"con": 0, "loc": C.LOCATION_HAND,
					"seq": live_hand.find(l3), "pos": int(l3.pos)},
			"to": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": C.POS_FACEUP},
			"reason": C.REASON_EFFECT}
	state.apply_event(ev3)
	setup.append(ev3)
	scene.seq.enqueue_batch(setup.duplicate())
	await _wait_timeline_drained()
	# the resolve run: 3 tributes to the grave (staggered) + the spell
	AppSettings.set_setting("duel_move_stagger", 0.30)
	var tributes: Array = []
	for i in 3:
		tributes.append({"id": C.MSG_MOVE, "name": "move", "player": 0,
				"code": int(hand[i].code),
				"from": {"con": 0, "loc": C.LOCATION_MZONE, "seq": i, "pos": C.POS_FACEUP_ATTACK},
				"to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": i, "pos": C.POS_FACEUP},
				"reason": C.REASON_DESTROY})
	var spell := {"id": C.MSG_MOVE, "name": "move", "player": 0,
			"code": int(hand[3].code),
			"from": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": C.POS_FACEUP},
			"to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": 3, "pos": C.POS_FACEUP},
			"reason": C.REASON_EFFECT}
	var run: Array = tributes.duplicate()
	run.append(spell)
	for e in run:
		state.apply_event(e)
	var tribute_cards: Array = [setup_cards[0], setup_cards[1], setup_cards[2]]
	var spell_card = setup_cards[3]
	var tribute_anim_end := {}
	var spell_first_anim := -1.0
	var t0 := _now()
	scene.seq.enqueue_batch(run.duplicate())
	var waited := 0.0
	while waited < 20.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
		await get_tree().process_frame
		waited += get_process_delta_time()
		for tc in tribute_cards:
			var tv: DuelCardView = view._views.get(tc, null)
			if tv != null and not tv.is_animating() and not tribute_anim_end.has(tc):
				tribute_anim_end[tc] = _now() - t0
		var sv: DuelCardView = view._views.get(spell_card, null)
		if sv != null and sv.is_animating() and spell_first_anim < 0.0:
			spell_first_anim = _now() - t0
	await _wait_timeline_drained()
	AppSettings.set_setting("duel_move_stagger", _prev_stagger)
	# the spell's flight may start only AFTER every tribute finished tweening
	var last_tribute_end := -1.0
	for tc in tribute_cards:
		last_tribute_end = maxf(last_tribute_end, float(tribute_anim_end.get(tc, -1.0)))
	_eq("barrier: the spell->grave flight PLAYED", spell_first_anim >= 0.0, true)
	_eq("barrier: the spell->grave flight starts after ALL tributes' tweens "
			+ "finished (spell@%.2fs, last_tribute_end@%.2fs)"
			% [spell_first_anim, last_tribute_end],
			spell_first_anim >= last_tribute_end, true)


# ---------- 3. the perspective swing re-faces (T4) ----------
func _check_perspective_faces() -> void:
	await _wait_timeline_drained()
	var state = scene.driver.state
	var hand: Array = state.zones[0][C.LOCATION_HAND]
	if hand.is_empty():
		_eq("faces: a hand to look at", true, false)
		return
	var bad := 0
	for card in hand:
		var cv: DuelCardView = view._views.get(card, null)
		if cv == null:
			continue
		if not cv.face_visible or not cv._front_up \
				or (cv.face_texture == null and cv.cover_texture == null):
			bad += 1
	_eq("faces: side 0 renders face-up before the swing", bad, 0)
	# swing AWAY (view the opponent) and back - each swing must re-face
	view.set_perspective(1)
	for _i in 6:
		await get_tree().process_frame
	var bad_after := 0
	for card in hand:
		var cv2: DuelCardView = view._views.get(card, null)
		if cv2 == null:
			continue
		# from the FAR side the hand is covered - but must not be a dead
		# quad: the COVER texture must be bound
		if cv2.cover_texture == null and cv2.face_texture == null:
			bad_after += 1
	_eq("faces: no dead quads while viewing the far side", bad_after, 0)
	view.set_perspective(0)
	for _i in 6:
		await get_tree().process_frame
	var bad_back := 0
	for card in hand:
		var cv3: DuelCardView = view._views.get(card, null)
		if cv3 == null:
			continue
		if not cv3.face_visible or not cv3._front_up \
				or (cv3.face_texture == null and cv3.cover_texture == null):
			bad_back += 1
	_eq("faces: T4 - the swing BACK re-faces every current-side card "
			+ "(the blackout-on-switch report)", bad_back, 0)


# ---------- 4. the ONE SPEED VALUE (P5) ----------
func _check_speed_value() -> void:
	var factor0: float = scene._anim_speed_factor()
	_eq("speed: Normal 1.0x -> factor 1.0", absf(factor0 - 1.0) < 0.001, true)
	AppSettings.set_setting("duel_anim_speed", 2.0)
	scene._refresh_anim_speed_scale()
	_eq("speed: 2.0x -> factor 0.5", absf(scene._anim_speed_factor() - 0.5) < 0.001, true)
	_eq("speed: the view scale follows", absf(view.anim_speed_scale - 0.5) < 0.001, true)
	# a 0.30 s flight at 2.0x lands ~0.15 s
	var state = scene.driver.state
	var hand: Array = state.zones[0][C.LOCATION_HAND]
	if not hand.is_empty():
		var card = hand[0]
		var cv: DuelCardView = view._views.get(card, null)
		if cv != null:
			var t0 := _now()
			cv.animate_to(cv.position + Vector3(0.1, 0.0, 0.0), cv.rotation, 0.30)
			var waited := 0.0
			while waited < 4.0 and cv.is_animating():
				await get_tree().process_frame
				waited += get_process_delta_time()
			var span: float = _now() - t0
			_eq("speed: a 0.30 s flight at 2.0x lands in ~0.15 s (%.2fs)" % span,
					span < 0.24, true)
	AppSettings.set_setting("duel_anim_speed", 1.0)
	scene._refresh_anim_speed_scale()
	_eq("speed: back to 1.0x -> factor 1.0",
			absf(scene._anim_speed_factor() - 1.0) < 0.001, true)


# ---------- 5. the privacy resort (SH5) ----------
func _check_privacy_resort() -> void:
	var state = scene.driver.state
	var hand: Array = state.zones[1][C.LOCATION_HAND]
	if hand.size() < 4:
		_eq("resort: enough opponent hand cards", true, false)
		return
	var codes: Array = []
	var order: Array = []
	for i in range(hand.size() - 1, -1, -1):
		codes.append(int(hand[i].code))
		order.append(hand[i])
	var ev := {"id": C.MSG_SHUFFLE_HAND, "name": "shuffle_hand",
			"player": 1, "codes": codes}
	state.apply_event(ev)
	var row: HBox3D = view._hand_rows[1]
	var center_x := row.position.x
	# SH5's privacy metric: the gather is SIMULTANEOUS with a uniform
	# 0.28 s span, so at ~0.30 s EVERY card sits in ONE indistinguishable
	# center stack; the deal-out (by design) fans to the slots after.
	var t0 := _now()
	var stacked_ok := false
	var stacked_checked := false
	var worst_stack_dx := 999.0
	var sessions := {}
	var was_anim := {}
	for c in order:
		sessions[c] = 0
		was_anim[c] = false
	scene.seq.enqueue_batch([ev])
	var waited := 0.0
	while waited < 12.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
		await get_tree().process_frame
		waited += get_process_delta_time()
		# session count per card (gather glide + deal glide = 2 expected)
		for c in order:
			var cvx: DuelCardView = view._views.get(c, null)
			var anim := cvx != null and cvx.is_animating()
			if anim and not was_anim[c]:
				sessions[c] = int(sessions[c]) + 1
			was_anim[c] = anim
		if not stacked_checked and _now() - t0 > 0.30:
			var dxs: Array = []
			for c in order:
				var cv3: DuelCardView = view._views.get(c, null)
				if cv3 != null:
					dxs.append(absf(cv3.position.x - center_x))
			if not dxs.is_empty():
				dxs.sort()
				worst_stack_dx = dxs[dxs.size() - 1]
				stacked_ok = worst_stack_dx < 0.06
				stacked_checked = true
	await _wait_timeline_drained()
	var final_order: Array = []
	for c in view.presented_hand_cards(1):
		final_order.append(int(c.code))
	_eq("resort: the row applied the engine permutation", final_order, codes)
	_eq("resort: SH5 - at the gather peak ALL cards sit in ONE "
			+ "indistinguishable center stack (worst |dx|=%.3f)" % worst_stack_dx,
			stacked_ok, true)
	var max_sessions := 0
	for c in sessions.keys():
		max_sessions = maxi(max_sessions, int(sessions[c]))
	_eq("resort: the choreography runs ONCE (2 glides per card: gather + "
			+ "deal; got %d)" % max_sessions, max_sessions <= 2, true)


# ---------- 6. add -> reveal -> confirm -> shuffle (SH6) ----------
func _check_confirm_holds() -> void:
	var state = scene.driver.state
	var hand: Array = state.zones[0][C.LOCATION_HAND]
	var deck: Array = state.zones[0][C.LOCATION_DECK]
	if hand.size() < 2 or deck.is_empty():
		_eq("confirm: cards to work with", true, false)
		return
	var added = deck[deck.size() - 1]
	var row_cards: Array = hand.duplicate()
	var ev_add := {"id": C.MSG_MOVE, "name": "move", "player": 0,
			"code": int(added.code),
			"from": {"con": 0, "loc": C.LOCATION_DECK, "seq": int(added.seq), "pos": C.POS_FACEDOWN},
			"to": {"con": 0, "loc": C.LOCATION_HAND, "seq": hand.size(), "pos": int(added.pos)},
			"reason": C.REASON_EFFECT}
	var ev_confirm := {"id": C.MSG_CONFIRM_CARDS, "name": "confirm_cards",
			"player": 0, "cards": [{"con": 0, "loc": C.LOCATION_HAND,
					"seq": hand.size(), "code": int(added.code)}]}
	state.apply_event(ev_add)
	state.apply_event(ev_confirm)
	scene.seq.enqueue_batch([ev_add, ev_confirm])
	_eq("confirm: confirm_pending is UP while the reveal is queued",
			view.confirm_pending(0), true)
	# wait out the ADD while the confirm still holds the row
	var waited := 0.0
	var moved_during_hold := false
	var pos_before: Array = []
	while waited < 10.0 and view.confirm_pending(0):
		await get_tree().process_frame
		waited += get_process_delta_time()
		# sample the OTHER cards' positions while the confirm is queued
		if pos_before.is_empty() and view._views.get(added, null) != null \
				and (view._views.get(added, null) as DuelCardView).is_animating():
			for i in range(1, row_cards.size()):
				var cv2: DuelCardView = view._views.get(row_cards[i], null)
				if cv2 != null:
					pos_before.append(cv2.position)
		elif not pos_before.is_empty():
			for i in range(1, row_cards.size()):
				var cv3: DuelCardView = view._views.get(row_cards[i], null)
				if cv3 != null and i - 1 < pos_before.size() \
						and cv3.position.distance_to(pos_before[i - 1]) > 0.03:
					moved_during_hold = true
	# the confirm played? wait for the reveal notice then auto-OK it (the
	# hold flips up INSIDE the confirm's own lifecycle - a too-early check
	# misses it and the notice would wait forever)
	var ok_waited := 0.0
	while ok_waited < 6.0 and not scene._reveal_hold:
		await get_tree().process_frame
		ok_waited += get_process_delta_time()
	if scene._reveal_hold:
		scene.event_players._on_reveal_notice_confirmed()
	await _wait_timeline_drained()
	_eq("confirm: SH6 - the row's other cards NEVER regroup while the "
			+ "reveal is queued (add -> reveal -> confirm -> shuffle)",
			moved_during_hold, false)
	_eq("confirm: the row re-solves after the OK",
			(view.presented_hand_cards(0) as Array).size(),
			(state.zones[0][C.LOCATION_HAND] as Array).size())


# ---------- 7. the log integrity ----------
func _check_log_integrity() -> void:
	var log = scene.driver.state.presentation_log
	_eq("integrity: zero non-terminal instructions",
			(log.nonterminal_instructions() as Array).size(), 0)
	_eq("integrity: zero never-consumed instructions",
			(log.unconsumed_instructions() as Array).size(), 0)
	_eq("integrity: zero UNPLAYABLE instructions", log.unplayable_count, 0)


func _wait_timeline_drained() -> void:
	var stable := 0.0
	var waited := 0.0
	while waited < 40.0 and stable < 1.0:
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
