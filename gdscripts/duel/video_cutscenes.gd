# video_cutscenes.gd
# Summon / attack VIDEO cutscene mechanism (TAG FORCE inspired).
#
# Folders (both scanned, res:// wins on duplicate passcodes):
#   res://videos/   - drop files next to the project
#   user://videos/  - drop files outside the project (exported builds)
#
# File naming: "<card passcode>-summon.ogv" for summon videos,
# "<card passcode>-attack.ogv" for attack videos. Godot's
# VideoStreamPlayer plays Ogg Theora (.ogv) natively.
#
# A REGISTRY FILE (user://videos/registry.json) is written on every
# duel start listing every discovered video, so the set is inspectable
# and editable by hand - the mechanism itself only relies on the
# folders (the registry is documentation + a quick lookup cache).
#
# Playback is non-blocking and click-skippable; no videos ship with
# the project - add them locally and they are picked up automatically.
class_name DuelVideoCutscenes
extends Control

signal playback_started(kind: StringName, code: int)
signal playback_finished(kind: StringName, code: int)

const SCAN_ROOTS := ["res://videos", "user://videos"]
const REGISTRY_PATH := "user://videos/registry.json"
const KINDS := ["summon", "attack"]

## passcode -> { kind: globalized path }
var _registry := {}
var _player: VideoStreamPlayer = null
var _dim: ColorRect = null
var _kind := &""
var _code := 0


func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		_build()


func _build() -> void:
		_dim = ColorRect.new()
		_dim.color = Color(0, 0, 0, 0.82)
		_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_dim.mouse_filter = Control.MOUSE_FILTER_STOP
		_dim.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed:
						stop()
		)
		add_child(_dim)

		_player = VideoStreamPlayer.new()
		_player.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_player.offset_left = -320.0
		_player.offset_top = -240.0
		_player.offset_right = 320.0
		_player.offset_bottom = 240.0
		_player.expand = true
		_player.autoplay = false
		_player.finished.connect(stop)
		add_child(_player)

		var hint := Label.new()
		hint.text = "Click to skip"
		hint.add_theme_font_size_override("font_size", 13)
		hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		hint.offset_bottom = -12.0
		hint.offset_top = -30.0
		hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.modulate = Color(1, 1, 1, 0.6)
		_dim.add_child(hint)


# ============================================================
# SCANNING + REGISTRY
# ============================================================

## Rescans the video folders and rewrites the registry json.
func scan() -> void:
		_registry.clear()
		for root in SCAN_ROOTS:
				var dir := DirAccess.open(root)
				if dir == null:
						continue
				dir.list_dir_begin()
				var fname := dir.get_next()
				while fname != "":
						if not dir.current_is_dir():
								var hit := _parse_file_name(fname)
								if not hit.is_empty():
										var code := int(hit["code"])
										if not _registry.has(code):
												_registry[code] = {}
										if not (hit["kind"] in _registry[code]):
												_registry[code][hit["kind"]] = ProjectSettings.globalize_path(root.path_join(fname))
						fname = dir.get_next()
				dir.list_dir_end()
		_write_registry()


## "<passcode>-summon.ogv" -> {code, kind}
func _parse_file_name(fname: String) -> Dictionary:
		if not fname.to_lower().ends_with(".ogv"):
				return {}
		for kind in KINDS:
				var prefix := "-%s." % kind
				var idx := fname.find(prefix)
				if idx > 0:
						var code_part := fname.substr(0, idx)
						if code_part.is_valid_int():
								return {"code": code_part.to_int(), "kind": kind}
		return {}


func _write_registry() -> void:
		var dir := DirAccess.open("user://")
		if dir != null and not dir.dir_exists("videos"):
				dir.make_dir("videos")
		var entries := []
		for code in _registry:
				var entry := {"passcode": code}
				for kind in _registry[code]:
						entry[kind] = _registry[code][kind]
				entries.append(entry)
		entries.sort_custom(func(a, b): return int(a["passcode"]) < int(b["passcode"]))
		var file := FileAccess.open(REGISTRY_PATH, FileAccess.WRITE)
		if file != null:
				file.store_string(JSON.stringify({"videos": entries}, "\t"))
				file.close()


func has_video(code: int, kind: StringName) -> bool:
		return _registry.has(code) and _registry[code].has(String(kind))


# ============================================================
# PLAYBACK (non-blocking, click-skippable)
# ============================================================

func play(code: int, kind: StringName) -> bool:
		if _player == null or not has_video(code, kind):
				return false
		var path: String = str(_registry[code][String(kind)])
		var stream := load(path)
		if stream == null or not stream is VideoStream:
				push_warning("[Videos] cannot load cutscene: %s" % path)
				return false
		_kind = kind
		_code = code
		_player.stream = stream
		visible = true
		_player.play()
		playback_started.emit(kind, code)
		return true


func stop() -> void:
		if _player == null or not visible:
				return
		_player.stop()
		_player.stream = null
		visible = false
		playback_finished.emit(_kind, _code)
		_kind = &""
		_code = 0


func is_playing() -> bool:
		return visible
