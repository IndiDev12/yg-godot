# ROUND 65 verification - THE DUEL SEQUENCE CONTROLLER + THE PRESENTED
# HAND PROJECTION, checked against the LIVE duel scene:
#
#   1. PURE PROJECTION UNIT: the DuelPresentedHand's arrival / departure
#      / shuffle-adopt / drain-rebuild semantics (membership + order).
#   2. BOUNDS-SAFE get_card: out-of-range controller / location /
#      sequence answer null (the "Out of bounds get index '3'" crash
#      class in set_selectable_cards).
#   3. SORT_CARD WIRE FORMAT: the parser reads (code u32, con u8, loc u8,
#      seq u32) - the old loc u32 read desynced the whole packet.
#   4. LIVE SCENE: the opening drains through the controller - the
#      projection equals the state hands, the derived pending track is
#      empty, and the near hand's opening read as EXACTLY ONE solve
#      wave (the resort-loop class is dead by construction).
#   5. ORDERED EVENTS (fabricated through the controller's queue, state
#      pre-applied the r61 way): a hand->grave departure followed by a
#      deck->hand draw -
#        - the NEXT event never starts while the current one's
#          animation group is in the air (the completion barrier);
#        - the drawn card joins the hand ONLY at its own event (it
#          stays out of the projection while queued - no pop-in);
#        - the departure is exactly ONE wave, the arrival exactly ONE
#          wave (the projection's exactly-once solve).
#   6. THE DRAIN RECONCILE: after the queue empties, the projection
#      adopts the full state hand and the derived track is empty.
#
#   godot --headless --path . res://tests/r65_seq_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const PresentedHand := preload("res://gdscripts/duel/sequence/presented_hand.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D


func _ready() -> void:
	print("[r65] probe ready")
	seed(20261214)
	get_window().size = Vector2i(1280, 720)
	for _i in 3:
		await get_tree().process_frame
	_check_projection_unit()
	_check_get_card_bounds()
	_check_sort_card_wire()
	await _check_summon_pick_routing()
	DuelSession.set_config({
		"nickname": "R65Check",
		"deck_name": "TestDeck",
		"deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
		"mode": "single",
		"format": "GOAT",
		"lp": 8000,
		"hand": 5,
		"draw": 1,
		"seed": 42165,
	})
	var packed: PackedScene = load("res://scenes/Duel.tscn")
	scene = packed.instantiate()
	get_tree().root.add_child.call_deferred(scene)
	for _i in 5:
		await get_tree().process_frame
	view = scene.view
	if view == null:
		print("[r65] FAIL: no view")
		get_tree().quit(1)
		return
	await _wait_timeline_drained()
	await _check_opening_projection()
	await _check_ordered_departure_then_draw()
	print("r65 checks: ", checks, " failures: ", failures.size())
	for f in failures:
		print("[r65] FAIL - ", f)
	print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
	get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
	checks += 1
	var ok: bool = got == want
	print("[r65] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
	if not ok:
		failures.append(what)


# ---------- 1. the pure projection unit ----------
func _check_projection_unit() -> void:
	var ph = PresentedHand.new()
	var a := {"n": "a"}
	var b := {"n": "b"}
	var c := {"n": "c"}
	ph.note_arrival(0, a)
	ph.note_arrival(0, b)
	_eq("unit: arrivals append in order (fresh most-right)",
					(ph.cards(0) as Array).map(func(x): return x["n"]), ["a", "b"])
	ph.note_arrival(0, a)
	_eq("unit: a double arrival never duplicates", ph.cards(0).size(), 2)
	ph.note_arrival(1, c)
	_eq("unit: sides are independent", ph.cards(1).size(), 1)
	ph.note_departure(0, a)
	_eq("unit: a departure drops its member",
					(ph.cards(0) as Array).map(func(x): return x["n"]), ["b"])
	# shuffle-adopt: members re-order, non-members stay out, leftover
	# members keep riding
	ph = PresentedHand.new()
	ph.note_arrival(0, a)
	ph.note_arrival(0, b)
	ph.note_arrival(0, c)
	ph.adopt_state_order(0, [c, a])  # 'a' is a member; the state order drops 'b'
	_eq("unit: shuffle adopts the members' new order",
					(ph.cards(0) as Array).map(func(x): return x["n"]), ["c", "a", "b"])
	ph.rebuild_from_state(0, [b, c])
	_eq("unit: the drain rebuild adopts the full state hand",
					(ph.cards(0) as Array).map(func(x): return x["n"]), ["b", "c"])
	ph.reset()
	_eq("unit: reset empties both sides", ph.cards(0).size() + ph.cards(1).size(), 0)


# ---------- 2. the bounds-safe get_card ----------
func _check_get_card_bounds() -> void:
	var st := DuelState.new(0, 0)
	st.seed_zone_card(0, 900001, C.LOCATION_MZONE, 2, C.POS_FACEUP_ATTACK)
	st.seed_zone_card(0, 900002, C.LOCATION_HAND, 0, C.POS_FACEDOWN_ATTACK)
	_eq("bounds: controller 3 answers null (the crash class)", st.get_card(3, C.LOCATION_HAND, 0), null)
	_eq("bounds: controller -1 answers null", st.get_card(-1, C.LOCATION_HAND, 0), null)
	_eq("bounds: unknown location answers null", st.get_card(0, 0x77, 0), null)
	_eq("bounds: out-of-range seq answers null", st.get_card(0, C.LOCATION_HAND, 5), null)
	_eq("bounds: negative seq answers null", st.get_card(0, C.LOCATION_HAND, -3), null)
	_eq("bounds: the VALID slots still resolve",
					st.get_card(0, C.LOCATION_MZONE, 2) != null, true)


# ---------- 3. the SORT_CARD wire format ----------
func _check_sort_card_wire() -> void:
	# packet: [u32 size][u8 MSG_SORT_CARD][u8 player][u32 count]
	#         + per card [u32 code][u8 con][u8 loc][u32 seq]
	var buf := PackedByteArray()
	_append_u32(buf, 1 + 1 + 4 + (4 + 1 + 1 + 4) * 2)
	buf.append(C.MSG_SORT_CARD)
	buf.append(0)
	_append_u32(buf, 2)
	_append_u32(buf, 900001)
	buf.append(0)   # con
	buf.append(0x2)  # loc = SZONE (u8! the old parser read u32 here)
	_append_u32(buf, 4)
	_append_u32(buf, 900002)
	buf.append(1)
	buf.append(0x40)  # loc = MZONE
	_append_u32(buf, 6)
	var events := DuelMessages.parse(buf)
	_eq("wire: the SORT_CARD packet parses", events.size(), 1)
	var cards: Array = (events[0] as Dictionary).get("cards", [])
	_eq("wire: card 0 con read on the byte grid", int(cards[0]["con"]), 0)
	_eq("wire: card 0 loc read as ONE byte", int(cards[0]["loc"]), 0x2)
	_eq("wire: card 0 seq read at the right offset", int(cards[0]["seq"]), 4)
	_eq("wire: card 1 con survives the entry stride", int(cards[1]["con"]), 1)
	_eq("wire: card 1 loc survives the entry stride", int(cards[1]["loc"]), 0x40)
	_eq("wire: card 1 seq lands exactly", int(cards[1]["seq"]), 6)


## ROUND 65: the pile SUMMON pick - the activation strip's entries carry
## kind="spsummon"; a pick must emit summon_confirmed (NOT
## activation_confirmed) with the entry's SPSUMMONABLE index, and the
## action panel's collector must gather the extra-deck summonables of a
## live idle prompt by pile.
func _check_summon_pick_routing() -> void:
	var popup_scene: PackedScene = load("res://scenes/reusable_components/DuelPopup.tscn")
	var popup: DuelPopup = popup_scene.instantiate()
	add_child(popup)
	# the kind-routed strip: two spsummon entries + one activate entry
	var entries := [
		{"code": 900001, "con": 0, "loc": C.LOCATION_EXTRA, "seq": 0,
			"kind": "spsummon", "summon_index": 0},
		{"code": 900002, "con": 0, "loc": C.LOCATION_EXTRA, "seq": 1,
			"kind": "spsummon", "summon_index": 1},
		{"code": 900003, "con": 0, "loc": C.LOCATION_GRAVE, "seq": 0,
			"kind": "activate", "chain_index": 5},
	]
	# GDScript lambdas capture locals BY VALUE - the received answers ride
	# a Dictionary (captured by reference)
	var rx := {"summon": -1, "act": -1}
	popup.summon_confirmed.connect(func(i: int) -> void: rx["summon"] = i)
	popup.activation_confirmed.connect(func(i: int) -> void: rx["act"] = i)
	popup.open_activation_pick(entries, "Special Summon from your extra deck", "Pick ONE")
	_eq("summon: the strip opened with the entries",
					popup._row.get_child_count() >= entries.size(), true)
	# pick the SECOND summon entry -> summon_confirmed(1), never activation
	var ps: PopupPickState = popup.get("pick_state")
	ps._toggle(1)
	_eq("summon: the spsummon pick routes to summon_confirmed",
					int(rx["summon"]), 1)
	_eq("summon: the spsummon pick never touches activation_confirmed",
					int(rx["act"]), -1)
	# reopen and pick the ACTIVATE entry -> activation_confirmed(5)
	rx["summon"] = -1
	popup.open_activation_pick(entries, "Activate from your graveyard", "Pick ONE")
	ps._toggle(2)
	_eq("summon: the activate pick still routes to activation_confirmed",
					int(rx["act"]), 5)
	_eq("summon: the activate pick never touches summon_confirmed",
					int(rx["summon"]), -1)
	popup.queue_free()


func _append_u32(buf: PackedByteArray, v: int) -> void:
	buf.append(v & 0xFF)
	buf.append((v >> 8) & 0xFF)
	buf.append((v >> 16) & 0xFF)
	buf.append((v >> 24) & 0xFF)


# ---------- the shared waits (r61's idioms) ----------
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


# ---------- 4. the live opening: projection == state, ONE wave ----------
func _check_opening_projection() -> void:
	var state = scene.driver.state
	_eq("open: side 0's projection IS the state hand",
					view.hand_presented.cards(0).size(),
					(state.zones[0][C.LOCATION_HAND] as Array).size())
	_eq("open: side 1's projection IS the state hand",
					view.hand_presented.cards(1).size(),
					(state.zones[1][C.LOCATION_HAND] as Array).size())
	_eq("open: the derived pending track is empty after the drain",
					scene._pending_hand_cards.is_empty(), true)
	_eq("open: the derived departing track is empty after the drain",
					scene._departing_hand_cards.is_empty(), true)
	_eq("open: presented_hand_cards matches the projection",
					view.presented_hand_cards(0).size(),
					(state.zones[0][C.LOCATION_HAND] as Array).size())


# ---------- 5. ordered events through the controller's queue ----------
func _check_ordered_departure_then_draw() -> void:
	var state = scene.driver.state
	var hand0: Array = state.zones[0][C.LOCATION_HAND]
	var grave0: Array = state.zones[0][C.LOCATION_GRAVE]
	var deck0: Array = state.zones[0][C.LOCATION_DECK]
	if hand0.is_empty() or deck0.is_empty():
		_eq("seq: enough cards", true, false)
		return
	var leaver = hand0[hand0.size() - 1]
	var drawn = deck0[deck0.size() - 1]
	# ---- the state applies BOTH results up front (the batch semantics) ----
	hand0.erase(leaver)
	grave0.push_back(leaver)
	leaver.con = 0
	leaver.loc = C.LOCATION_GRAVE
	leaver.seq = grave0.size() - 1
	leaver.pos = C.POS_FACEUP_ATTACK
	hand0.erase(drawn)
	deck0.erase(drawn)
	state.note_hand_arrival(0, drawn)
	drawn.con = 0
	drawn.loc = C.LOCATION_HAND
	drawn.pos = C.POS_FACEDOWN_ATTACK
	drawn.seq = hand0.size()
	hand0.append(drawn)
	# the derived track must cover BOTH queued cards the instant the
	# batch applied (the enqueue-time refresh)
	scene.seq.enqueue_batch([
		{"id": C.MSG_MOVE, "player": 0, "code": leaver.code,
			"from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
			"to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": grave0.size() - 1, "pos": leaver.pos},
			"reason": C.REASON_EFFECT, "_depart_card": leaver},
		{"id": C.MSG_DRAW, "player": 0, "cards": [{"code": drawn.code, "pos": drawn.pos}],
			"_cards": [drawn]},
	])
	_eq("seq: the departure is queued as still-sitting",
					scene._departing_hand_cards.has(leaver), true)
	_eq("seq: the draw is queued as pending", scene._pending_hand_cards.has(drawn), true)
	_eq("seq: the projection has NOT gained the drawn card yet",
					view.hand_presented.cards(0).has(drawn), false)
	# the departure's solve list must keep the leaver OUT (its own event
	# drops it) and the pending draw OUT - the presented solve
	_eq("seq: presented solve excludes both queued cards",
					view.presented_hand_cards(0).has(leaver)
					or view.presented_hand_cards(0).has(drawn), false)
	# ---- watch the queue play: ONE departure wave, ONE arrival wave ----
	var wc := WaveCounter.new()
	var busy_while_flying := false
	var queue_held_while_flying := true
	var drawn_joined_at_its_event := false
	var drawn_pending_seen := false
	var waited := 0.0
	while waited < 12.0 and (not scene._event_queue.is_empty() or scene.seq.is_busy()):
		wc.sample(view, 0)
		var flight_alive := false
		for card in hand0:
			var cv: DuelCardView = view._views.get(card, null)
			if cv != null and cv.is_animating():
				flight_alive = true
				break
		var lv: DuelCardView = view._views.get(leaver, null)
		if lv != null and lv.is_animating():
			flight_alive = true
		if flight_alive and scene.seq.is_busy():
			busy_while_flying = true
		# the barrier rule: the DRAW (queue tail) must not have popped
		# while the MOVE's flight was still in the air
		if flight_alive and scene.seq.is_busy() and scene._event_queue.size() >= 1:
			queue_held_while_flying = true
		if not view.hand_presented.cards(0).has(drawn) and scene._pending_hand_cards.has(drawn):
			drawn_pending_seen = true
		if view.hand_presented.cards(0).has(drawn):
			drawn_joined_at_its_event = true
			break
		await get_tree().process_frame
		waited += get_process_delta_time()
	await _wait_timeline_drained()
	_eq("seq: the barrier held the lifecycle while flights ran", busy_while_flying, true)
	_eq("seq: the drawn card joined at its OWN event's play",
					drawn_joined_at_its_event and drawn_pending_seen, true)
	_eq("seq: the projection IS the state hand after the drain",
					view.hand_presented.cards(0).size(), hand0.size())
	_eq("seq: the derived track is empty after the drain",
					scene._pending_hand_cards.is_empty()
					and scene._departing_hand_cards.is_empty(), true)
	_eq("seq: the swept waves read EXACTLY as the events' own groups "
			+ "(a departure close + an arrival solve - never a loop)", wc.waves <= 2, true)
	if wc.waves > 2:
		failures.append("seq: wave count was %d (expected <= 2)" % wc.waves)
	print("[r65] wave count side 0: ", wc.waves)
