extends Node
# Diagnostic: hand order engine vs mirror vs views at the first idle prompt,
# plus per-card hover behavior with a stationary mouse.
const C := preload("res://gdscripts/duel/DuelConstants.gd")
var scene: Control
var driver
var view
var sub_vp: SubViewport
var frame := 0
var stage := "boot"

func _ready() -> void:
	seed(20231123)
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame
	DuelSession.set_config({
		"nickname": "Tester", "deck_name": "Gem-Knight",
		"deck_path": ProjectSettings.globalize_path("res://deck/Gem-knight.ydk"),
		"mode": "single", "format": "GOAT", "lp": 8000, "hand": 5, "draw": 1,
	})
	var packed: PackedScene = load("res://scenes/Duel.tscn")
	scene = packed.instantiate()
	get_tree().root.add_child.call_deferred(scene)
	call_deferred("_hook")

func _hook() -> void:
	driver = scene.driver
	view = scene.view
	sub_vp = scene.sub_viewport

func _process(_d: float) -> void:
	frame += 1
	if driver == null:
		return
	# auto-answer everything except the local idle prompt
	if not driver.get_pending_prompt().is_empty():
		var p: Dictionary = driver.get_pending_prompt()
		var pid := int(p.get("id", -1))
		if pid != C.MSG_SELECT_IDLECMD and not bool(p.get("_diag_answered", false)):
			p["_diag_answered"] = true
			_answer(p)
	if stage == "boot" and not scene._idle_prompt.is_empty():
		stage = "dump"
		_dump()
	elif stage == "dump":
		stage = "hover"
		_hover_test()

func _answer(p: Dictionary) -> void:
	match int(p.get("id", -1)):
		C.MSG_SELECT_BATTLECMD:
			driver.respond_command(3)
		C.MSG_SELECT_CHAIN:
			if bool(p.get("forced", false)) and not (p.get("chains", []) as Array).is_empty():
				driver.respond_i32(0)
			else:
				driver.respond_i32(-1)
		C.MSG_SELECT_CARD:
			var cards: Array = p.get("cards", [])
			var n := clampi(int(p.get("min", 1)), 0, cards.size())
			var idx: Array = []
			for i in n:
				idx.append(i)
			driver.respond_card_indices(idx)
		C.MSG_SELECT_POSITION:
			driver.respond_i32(C.POS_FACEUP_ATTACK)
		_:
			driver.respond_i32(-1)

func _dump() -> void:
	print("[diag] === first idle prompt (frame %d) ===" % frame)
	var hand: Array = driver.state.zones[0][C.LOCATION_HAND]
	print("[diag] mirror hand: ", hand.map(func(c): return c.code))
	for c in hand:
		var v = view.view_of_card(c)
		if v != null:
			print("[diag] view seq=%d code=%d con=%d loc=%d pos=%s pickable=%s clickable=%s hoverable=%s scale=%.2f" % [v.seq, v.code, v.con, v.loc, str(v.position), str(v._area.input_ray_pickable), str(v.clickable), str(v.hoverable), v.scale.x])
	var block: PackedByteArray = driver.duel.query_location(0, C.LOCATION_HAND, C.QUERY_CODE)
	var decoded: Array = DuelState.decode_location(block)
	print("[diag] engine hand: ", decoded.map(func(e): return e.get("code") if e != null else null))
	var pm: Dictionary = driver.get_pending_prompt()
	for key in ["summonable", "spsummonable", "msetable", "ssetable", "repositionable", "chains"]:
		var lst: Array = pm.get(key, [])
		if not lst.is_empty():
			print("[diag] %s: %s" % [key, str(lst)])

func _hover_test() -> void:
	_run_hover_test()

func _run_hover_test() -> void:
	await get_tree().process_frame
	var hand: Array = driver.state.zones[0][C.LOCATION_HAND]
	var card0 = view.view_of_card(hand[0])
	var sp: Vector2 = view._screen_pos(card0)
	var crect: Rect2 = scene.viewport_container.get_global_rect()
	var scale := Vector2(crect.size.x / maxf(1.0, sub_vp.size.x), crect.size.y / maxf(1.0, sub_vp.size.y))
	var pos: Vector2 = crect.position + Vector2(sp.x * scale.x, sp.y * scale.y)
	var events := []
	card0.hovered.connect(func(c, on): events.append("sig on=%s pf=%d" % [str(on), Engine.get_physics_frames()]))
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	get_window().push_input(mm, false)
	for i in 14:
		await get_tree().physics_frame
		var h = view.get_hovered()
		var mpos: Vector2 = view.get_viewport().get_mouse_position()
		print("[diag] pf=%d hovered=%s mouse=%s expected=%s" % [Engine.get_physics_frames(), str(h != null), str(mpos), str(sp)])
	print("[diag] hover events: ", events)
	# manual ray diagnostics
	var cam: Camera3D = view.camera
	var ray_from: Vector3 = cam.project_ray_origin(sp)
	var ray_dir: Vector3 = cam.project_ray_normal(sp)
	var rq := PhysicsRayQueryParameters3D.create(ray_from, ray_from + ray_dir * 40.0)
	rq.collide_with_areas = true
	var rhit: Dictionary = view.get_world_3d().direct_space_state.intersect_ray(rq)
	print("[diag] manual ray hit: ", rhit)
	print("[diag] card0 global: ", card0.global_position, " area global: ", card0._area.global_position, " area pickable: ", card0._area.input_ray_pickable, " visible: ", card0.visible, " in tree: ", card0.is_inside_tree())
	print("[diag] cam pos: ", cam.global_position, " vp size: ", view.get_viewport().get_visible_rect().size, " container rect: ", crect)
	get_tree().quit()
