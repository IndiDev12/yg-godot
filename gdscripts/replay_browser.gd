# replay_browser.gd
#
# ROUND 38 - the Home menu's REPLAYS browser (EDOPRO-style): lists every
# saved duel record in user://replays (name, date, mode, result, deck
# sizes) with a Play button per row and a Delete button. Picking one
# hands the record to the duel scene through DuelSession (replay_path)
# and switches to the duel scene, which rebuilds the duel from the
# record (see DuelDriver.setup_replay) and plays it through the normal
# event timeline - every draw, flight, banner and LP change animates.
class_name ReplayBrowserPopup
extends PanelContainer

signal replay_picked(path: String)

var _list: VBoxContainer
var _empty_label: Label
var _rows: Array = []


func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		grow_horizontal = Control.GROW_DIRECTION_BOTH
		grow_vertical = Control.GROW_DIRECTION_BOTH
		custom_minimum_size = Vector2(640, 420)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.04, 0.045, 0.06, 0.95)
		style.set_corner_radius_all(8)
		style.set_border_width_all(1)
		style.border_color = Color(1.0, 0.82, 0.35, 0.55)
		add_theme_stylebox_override("panel", style)

		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 16)
		margin.add_theme_constant_override("margin_top", 12)
		margin.add_theme_constant_override("margin_right", 16)
		margin.add_theme_constant_override("margin_bottom", 12)
		add_child(margin)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		margin.add_child(box)

		var title := Label.new()
		title.text = "Replays"
		title.add_theme_font_size_override("font_size", 18)
		title.modulate = Color(1.0, 0.9, 0.6)
		box.add_child(title)

		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.custom_minimum_size = Vector2(600, 320)
		box.add_child(scroll)
		_list = VBoxContainer.new()
		_list.add_theme_constant_override("separation", 4)
		_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(_list)

		_empty_label = Label.new()
		_empty_label.text = "No replays yet - finish a duel (they auto-save)."
		_empty_label.modulate = Color(1, 1, 1, 0.55)
		box.add_child(_empty_label)

		var close_row := HBoxContainer.new()
		close_row.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_child(close_row)
		var close_btn := Button.new()
		close_btn.text = "Close"
		close_btn.pressed.connect(func() -> void:
				visible = false
		)
		close_row.add_child(close_btn)
		visible = false


func open() -> void:
		_rebuild()
		visible = true


## Reads every replay record in user://replays (newest first) and lists
## it: file name, date, mode, result verdict, response count.
func _rebuild() -> void:
		for row in _rows:
				if is_instance_valid(row):
						row.queue_free()
		_rows.clear()
		var dir := "user://replays"
		var files: Array[String] = []
		var d := DirAccess.open(dir)
		if d != null:
				d.list_dir_begin()
				var name := d.get_next()
				while name != "":
						if name.ends_with(".json"):
								files.append(name)
						name = d.get_next()
				d.list_dir_end()
		files.sort_custom(func(a, b): return a > b)  # newest first
		_empty_label.visible = files.is_empty()
		for fname in files:
				var rec := _load_record(dir.path_join(fname))
				if rec.is_empty():
						continue
				_rows.append(_make_row(fname, rec))


func _load_record(path: String) -> Dictionary:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
				return {}
		var text := f.get_as_text()
		f.close()
		var rec: Variant = JSON.parse_string(text)
		if rec is Dictionary:
				return rec
		return {}


## One replay row: the info line + Play + Delete.
func _make_row(fname: String, rec: Dictionary) -> HBoxContainer:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_list.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var line := Label.new()
		line.text = "%s   -   %s" % [fname.get_basename().trim_prefix("replay-"), _verdict(rec)]
		line.add_theme_font_size_override("font_size", 13)
		info.add_child(line)
		var sub := Label.new()
		var mode_name: String = {
						"single": "Single", "tag": "Tag", "self": "Self", "puzzle": "Puzzle",
		}.get(str(rec.get("mode", "single")), "Duel")
		sub.text = "%s duel - %s - %d responses" % [mode_name, str(rec.get("date", "")),
						(rec.get("responses", []) as Array).size()]
		sub.add_theme_font_size_override("font_size", 11)
		sub.modulate = Color(1, 1, 1, 0.55)
		info.add_child(sub)

		var play := Button.new()
		play.text = "Play"
		play.pressed.connect(func() -> void:
				replay_picked.emit("user://replays".path_join(fname))
				visible = false
		)
		row.add_child(play)
		var del := Button.new()
		del.text = "Delete"
		del.pressed.connect(func() -> void:
				var d := DirAccess.open("user://replays")
				if d != null:
						d.remove(fname)
				_rebuild()
		)
		row.add_child(del)
		return row


## The record's verdict line ("Won", "Side A won", "Draw", ...).
func _verdict(rec: Dictionary) -> String:
		var result: Dictionary = rec.get("result", {})
		var winner := int(result.get("winner", -1))
		var mode := str(rec.get("mode", "single"))
		if winner == 2 or winner < 0:
				return "Draw"
		if mode == "self":  # self mode - both sides are the user
				return "Side %s won" % ("A" if winner == 0 else "B")
		return "Won" if winner == 0 else "Lost"
