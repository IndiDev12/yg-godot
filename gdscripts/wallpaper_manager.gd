# WallpaperManager.gd
# Autoload: background wallpaper system for the deck editor.
#
# A wallpaper is a folder inside `res://assets/wallpapers/` or
# `user://wallpapers/`. The registry picks up ANY of these:
#
#   1. wallpaper.tscn          -> an ACTUAL Godot scene (any UI nodes)
#      instanced directly behind the editor. This is the preferred,
#      fully featured form - the shipped "Crimson Glow" wallpaper is a
#      real Panel with a blurred light red border glow built this way.
#   2. wallpaper.cfg           -> a GUIDE describing what to build:
#      [wallpaper]
#      name="Display Name"      (optional, defaults to the folder name)
#      type="scene|image|video|shader|panel"
#      scene="wallpaper.tscn"   (relative path, scene wallpapers)
#      image="file.png"         (image wallpapers)
#      video="file.ogv"         (looping video wallpapers)
#      shader="file.gdshader"   (animated shader wallpapers)
#      color / color2 / border_color / border_width / border_blur
#                               (panel wallpapers: flat, gradient or
#                                blurred-border styleboxes)
#
# The wallpaper layer is inserted as the FIRST child of the current scene
# root so it renders underneath every editor panel. Panels and bars are
# themed semi-transparent, so the wallpaper shines through subtly.
extends Node

signal wallpaper_changed(wallpaper_name: String)

const WALLPAPERS_ROOT := "res://assets/wallpapers"
const WALLPAPERS_USER_ROOT := "user://wallpapers"
const NONE_WALLPAPER := "None"

const FALLBACK_COLOR := Color(0.055, 0.055, 0.07, 1.0)

# folder name -> info dictionary
var _wallpapers: Dictionary = {}

var _layer: Control
var _root: Control
var current_wallpaper: String = NONE_WALLPAPER


func _ready() -> void:
		scan_wallpapers()
		var saved := str(AppSettings.get_setting("wallpaper", ""))
		if saved == "" or not _wallpapers.has(saved):
				if _wallpapers.is_empty():
						saved = NONE_WALLPAPER
				else:
						saved = _wallpapers.keys()[0]
		current_wallpaper = saved
		# autoloads become ready before the main scene exists - wait one frame
		# so current_scene is available before attaching the layer
		await get_tree().process_frame
		_attach_layer()


# ============================================================
# DISCOVERY
# ============================================================

func scan_wallpapers() -> void:
		_wallpapers.clear()
		_scan_root(WALLPAPERS_ROOT)
		_scan_root(WALLPAPERS_USER_ROOT)


func _scan_root(root: String) -> void:
		var dir := DirAccess.open(root)
		if dir == null:
				return
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
				if dir.current_is_dir() and not fname.begins_with("."):
						var folder := root.path_join(fname)
						var cfg_path := folder.path_join("wallpaper.cfg")
						# a real wallpaper.tscn scene OR a cfg guide makes a
						# wallpaper - so any content type is supported
						if FileAccess.file_exists(folder.path_join("wallpaper.tscn")) \
										or FileAccess.file_exists(cfg_path):
								_wallpapers[fname] = _read_cfg(cfg_path)
				fname = dir.get_next()
		dir.list_dir_end()


func _read_cfg(cfg_path: String) -> Dictionary:
		var folder := cfg_path.get_base_dir()
		var info := {
				"folder": folder,
				"type": "scene",
				"name": folder.get_file(),
				"scene": "wallpaper.tscn",
		}
		# folders without a cfg still work: wallpaper.tscn is the content
		if not FileAccess.file_exists(cfg_path):
				return info
		var cfg := ConfigFile.new()
		if cfg.load(cfg_path) == OK:
				for key in ["name", "type", "image", "video", "shader", "scene", "color", "color2",
								"border_color", "border_width", "border_blur", "description"]:
						if cfg.has_section_key("wallpaper", key):
								info[key] = str(cfg.get_value("wallpaper", key))
		return info


# ============================================================
# PUBLIC API
# ============================================================

func get_wallpaper_names() -> Array[String]:
		var names: Array[String] = [NONE_WALLPAPER]
		for key in _wallpapers.keys():
				names.append(key)
		return names


func get_wallpaper_display_name(folder_name: String) -> String:
		if _wallpapers.has(folder_name):
				return str(_wallpapers[folder_name].get("name", folder_name))
		return folder_name


func set_wallpaper(folder_name: String) -> void:
		if folder_name != NONE_WALLPAPER and not _wallpapers.has(folder_name):
				push_warning("[WallpaperManager] unknown wallpaper: %s" % folder_name)
				return
		current_wallpaper = folder_name
		AppSettings.set_setting("wallpaper", folder_name)
		_rebuild_layer()
		wallpaper_changed.emit(folder_name)


## Registry: re-scans the wallpaper folders. Call any time (e.g. when the
## settings dialog opens) so wallpapers the user dropped in while the editor
## runs become selectable. Falls back to "None" when the current wallpaper
## disappeared.
func rescan() -> void:
		scan_wallpapers()
		if current_wallpaper != NONE_WALLPAPER and not _wallpapers.has(current_wallpaper):
				set_wallpaper(NONE_WALLPAPER)


## Dim (0.0 - 0.85): dark overlay drawn over the wallpaper so UI text stays
## readable on busy backgrounds.
func set_dim(dim: float) -> void:
		AppSettings.set_setting("wallpaper_dim", dim)
		_apply_dim()


func get_dim() -> float:
		return clampf(float(AppSettings.get_setting("wallpaper_dim", 0.35)), 0.0, 0.85)


# ============================================================
# LAYER BUILDING
# ============================================================

func _attach_layer() -> void:
		var scene := get_tree().current_scene
		if scene == null or not scene is Control:
				return
		_root = scene
		_layer = Control.new()
		_layer.name = "WallpaperLayer"
		_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_root.add_child(_layer)
		_root.move_child(_layer, 0)
		_build_content()
		_apply_dim()


func _rebuild_layer() -> void:
		if _layer == null:
				_attach_layer()
				return
		for child in _layer.get_children():
				child.queue_free()
		_build_content()
		_apply_dim()


func _build_content() -> void:
		if _layer == null:
				return
		var info: Dictionary = _wallpapers.get(current_wallpaper, {})
		var node: Control = null
		if info.is_empty():
				# "None" (or unknown) -> plain dark backdrop
				node = _make_panel_wallpaper({"color": FALLBACK_COLOR.to_html(true)})
		else:
				match str(info.get("type", "scene")):
						"image":
								node = _make_image_wallpaper(info)
						"video":
								node = _make_video_wallpaper(info)
						"shader":
								node = _make_shader_wallpaper(info)
						"scene":
								node = _make_scene_wallpaper(info)
						"panel":
								node = _make_panel_wallpaper(info)
						_:
								# unknown type: try the scene, then a flat panel
								node = _make_scene_wallpaper(info)
								if node == null:
										node = _make_panel_wallpaper(info)

		if node == null:
				# broken wallpaper -> dark panel fallback
				push_warning("[WallpaperManager] wallpaper '%s' failed to load, using flat panel" % current_wallpaper)
				node = _make_panel_wallpaper({"color": FALLBACK_COLOR.to_html(true)})
		if node != null:
				_layer.add_child(node)


func _full_rect(node: Control) -> Control:
		node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return node


func _resolve(info: Dictionary, key: String) -> String:
		var rel := str(info.get(key, ""))
		if rel.is_empty():
				return ""
		return str(info["folder"]).path_join(rel)


## Fixed image stretched over the screen.
func _make_image_wallpaper(info: Dictionary) -> Control:
		var path := _resolve(info, "image")
		if path.is_empty() or not ResourceLoader.exists(path):
				return null
		var tex := ResourceLoader.load(path) as Texture2D
		if tex == null:
				return null
		var rect := TextureRect.new()
		rect.texture = tex
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		return _full_rect(rect)


## Looping video stretched over the screen (.ogv / Ogg Theora).
func _make_video_wallpaper(info: Dictionary) -> Control:
		var path := _resolve(info, "video")
		if path.is_empty() or not ResourceLoader.exists(path):
				return null
		var stream := ResourceLoader.load(path)
		if stream == null or not stream is VideoStream:
				return null
		var player := VideoStreamPlayer.new()
		player.stream = stream
		player.autoplay = true
		player.loop = true
		return _full_rect(player)


## Animated shader background (canvas_item shader using TIME).
func _make_shader_wallpaper(info: Dictionary) -> Control:
		var path := _resolve(info, "shader")
		if path.is_empty() or not ResourceLoader.exists(path):
				return null
		var shader := ResourceLoader.load(path) as Shader
		if shader == null:
				return null
		var rect := ColorRect.new()
		rect.material = ShaderMaterial.new()
		(rect.material as ShaderMaterial).shader = shader
		return _full_rect(rect)


## Custom "underneath layer" scene instanced behind the editor. This is the
## preferred wallpaper form: an actual Panel / UI scene (any nodes) that is
## instanced full-rect behind everything.
func _make_scene_wallpaper(info: Dictionary) -> Control:
		var path := _resolve(info, "scene")
		if path.is_empty() or not ResourceLoader.exists(path):
				return null
		var packed := ResourceLoader.load(path) as PackedScene
		if packed == null:
				return null
		var inst := packed.instantiate()
		if inst is Control:
				return _full_rect(inst)
		# non-Control roots still work - wrap them
		var wrapper := Control.new()
		wrapper.add_child(inst)
		return _full_rect(wrapper)


## Fixed flat panel: solid color, two-color vertical gradient, or a panel
## with a soft blurred border ring (dark red with glowing light red borders
## etc. - configured through border_color / border_width / border_blur).
func _make_panel_wallpaper(info: Dictionary) -> Control:
		var color1 := Color.from_string(str(info.get("color", FALLBACK_COLOR.to_html(true))), FALLBACK_COLOR)
		var border_color_val := str(info.get("border_color", ""))

		if not border_color_val.is_empty():
				# panel with a blurred border glow
				var border_color := Color.from_string(border_color_val, Color(1.0, 0.6, 0.6, 0.5))
				var border_width := clampf(float(str(info.get("border_width", "48")).to_float()), 4.0, 240.0)
				var border_blur := clampf(float(str(info.get("border_blur", "32")).to_float()), 0.0, 120.0)

				var sb := StyleBoxFlat.new()
				sb.bg_color = color1
				sb.set_border_width_all(int(border_width))
				sb.border_color = border_color
				sb.border_blend = true
				sb.set_corner_radius_all(28)
				if border_blur > 0.0:
						# shadows are rendered blurred - the glow around the border
						var glow := border_color
						glow.a *= 0.55
						sb.shadow_color = glow
						sb.shadow_size = int(border_blur)

				var panel := Panel.new()
				panel.add_theme_stylebox_override("panel", sb)
				return _full_rect(panel)

		var color2_val := str(info.get("color2", ""))
		if color2_val.is_empty():
				var solid_rect := ColorRect.new()
				solid_rect.color = color1
				return _full_rect(solid_rect)
		var color2 := Color.from_string(color2_val, color1)
		var tex := GradientTexture2D.new()
		var gradient := Gradient.new()
		gradient.colors = PackedColorArray([color1, color2])
		tex.gradient = gradient
		tex.fill_to = Vector2(0, 1)
		var rect := TextureRect.new()
		rect.texture = tex
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		return _full_rect(rect)


## Dark overlay between the wallpaper and the editor UI.
func _apply_dim() -> void:
		if _layer == null:
				return
		var dim := get_dim()
		var overlay := _layer.get_node_or_null("DimOverlay") as ColorRect
		if dim <= 0.001:
				if overlay != null:
						overlay.queue_free()
				return
		if overlay == null:
				overlay = ColorRect.new()
				overlay.name = "DimOverlay"
				overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_layer.add_child(overlay)
				overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		overlay.color = Color(0, 0, 0, dim)
