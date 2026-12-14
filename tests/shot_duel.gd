extends Node
# Screenshot harness: boots the real Duel scene (puzzle mode by default),
# waits for the first prompt, saves screenshots at key moments.
var scene: Control
var driver
var view
var stage := "boot"
var frame := 0
var out_dir := "/tmp/shots"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(960, 540)
	await get_tree().process_frame
	await get_tree().process_frame
	var mode := OS.get_environment("SHOT_MODE")
	if mode == "":
		mode = "puzzle"
	DuelSession.set_config({
		"nickname": "Tester", "deck_name": "Gem-Knight",
		"deck_path": ProjectSettings.globalize_path("res://deck/Gem-knight.ydk"),
		"mode": mode, "format": "MR5", "lp": 8000, "hand": 5, "draw": 1,
	})
	var packed: PackedScene = load("res://scenes/Duel.tscn")
	scene = packed.instantiate()
	get_tree().root.add_child.call_deferred(scene)
	call_deferred("_hook")

func _hook() -> void:
	driver = scene.driver
	view = scene.view

func _dump_proj() -> void:
	var vp: SubViewport = scene.sub_viewport
	var cam: Camera3D = view.camera
	print("[proj] vp=", vp.get_visible_rect().size, " win=", get_window().size, " cam=", cam.global_position, " scale=", view._hand_scale(0))
	var hand: Array = driver.state.zones[0][2]
	for i in hand.size():
		var v = view.view_of_card(hand[i])
		if v == null:
			continue
		var top_s: Vector2 = cam.unproject_position(v.to_global(Vector3(0, 0.455, 0)))
		var bot_s: Vector2 = cam.unproject_position(v.to_global(Vector3(0, -0.455, 0)))
		print("[proj] card %d top=(%.0f,%.0f) bottom=(%.0f,%.0f)" % [i, top_s.x, top_s.y, bot_s.x, bot_s.y])

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	print("[shot] saved ", name, " ", img.get_size())

func _process(_d: float) -> void:
	frame += 1
	if driver == null:
		return
	if not driver.get_pending_prompt().is_empty():
		var p: Dictionary = driver.get_pending_prompt()
		var pid := int(p.get("id", -1))
		if pid == 11 and not bool(p.get("_shot_done", false)) and stage == "boot":
			p["_shot_done"] = true
			stage = "prompt"
			_run_shots()

func _run_shots() -> void:
	await get_tree().process_frame
	_dump_proj()
	await _shot("01_first_prompt")
	# 2. open the pile viewer on the big grave
	scene._open_pile_viewer(0, 0x10)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot("02_pile_viewer_grave")
	scene.pile_viewer.close_viewer()
	# 3. open the response popup with some fake chains
	var chains := [
		{"code": 89631139, "con": 0, "loc": 0x10, "seq": 0},
		{"code": 46986414, "con": 0, "loc": 0x10, "seq": 1},
		{"code": 70781052, "con": 1, "loc": 0x10, "seq": 0},
		{"code": 74677422, "con": 1, "loc": 0x10, "seq": 1},
	]
	scene.popup.open_chains(chains, false, {0: "Your", 1: "Opponent's"})
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot("03_response_popup")
	scene.popup._close()
	# 4. zone selection (mzone pick)
	view.set_zone_selection(0, 1, 0)
	await get_tree().process_frame
	await _shot("04_zone_selection")
	view.clear_selection()
	get_tree().quit()
