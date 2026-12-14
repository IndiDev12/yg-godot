# ThemeManager.gd
# Autoload: discovers UI themes, applies them and provides theme-relative
# texture lookups with automatic fallback to the "default" theme.
#
# A theme is simply a sub-folder of `assets/themes/` (or `user://themes/`)
# that contains at least one .tres Theme resource. Every texture the editor
# uses lives under `<theme>/textures/...`; a theme only needs to ship the
# textures it wants to override - everything else falls back to "default".
#
# Optional `theme.cfg` inside the theme folder:
#
#   [theme]
#   name=Display Name        (shown in Settings)
#   dark=true                (text/brightness hint - auto-detected when absent)
#   panel_alpha=0.5          (self_modulate alpha for deck / search panels)
#   desc_alpha=0.45          (CardDescription of the card preview)
#
# FIXED RULES (not themeable): the CardPreview panel is always fully
# transparent (alpha 0) and the preview properties badges are always fully
# opaque (alpha 1) - see AGENT/RULES.md.
#
extends Node

signal theme_changed(theme_name: String)

const THEMES_ROOT := "res://assets/themes"
const THEMES_USER_ROOT := "user://themes"
const DEFAULT_THEME := "default"

const TEXTURES_SUBDIR := "textures"

var current_theme: String = DEFAULT_THEME

# name -> { "resource": Theme or null, "root": String, "cfg": Dictionary }
var _themes: Dictionary = {}
# "theme_name/relative_path" -> Texture2D (or null after failed lookup)
var _texture_cache: Dictionary = {}


func _ready() -> void:
        scan_themes()
        var saved := str(AppSettings.get_setting("theme", DEFAULT_THEME))
        if _themes.has(saved):
                current_theme = saved
        # autoloads become ready before the main scene exists - wait one frame
        # so current_scene is available before applying the theme resource
        await get_tree().process_frame
        _apply_theme_resource()


# ============================================================
# DISCOVERY (registry: drop a folder in, it gets picked up)
# ============================================================

## Scans res://assets/themes and user://themes for theme folders.
## Call any time (e.g. when the settings dialog opens) to catch themes
## the user added while the editor is running.
func scan_themes() -> void:
        _themes.clear()
        _scan_root(THEMES_ROOT)
        _scan_root(THEMES_USER_ROOT)


## Re-scans the theme folders. Keeps the current theme selected; falls back
## to the default theme when the current one disappeared.
func rescan() -> void:
        scan_themes()
        if not _themes.has(current_theme):
                current_theme = DEFAULT_THEME if _themes.has(DEFAULT_THEME) else ""
        _texture_cache.clear()


func _scan_root(root: String) -> void:
        var dir := DirAccess.open(root)
        if dir == null:
                return
        dir.list_dir_begin()
        var fname := dir.get_next()
        while fname != "":
                if dir.current_is_dir() and not fname.begins_with("."):
                        var theme_root := root.path_join(fname)
                        if _find_theme_resource(theme_root) != "":
                                _themes[fname] = {
                                        "resource": _load_theme_resource(theme_root),
                                        "root": theme_root,
                                        "cfg": _read_theme_cfg(theme_root),
                                }
                fname = dir.get_next()
        dir.list_dir_end()


func _find_theme_resource(theme_root: String) -> String:
        var dir := DirAccess.open(theme_root)
        if dir == null:
                return ""
        var found := ""
        dir.list_dir_begin()
        var fname := dir.get_next()
        while fname != "":
                if not dir.current_is_dir() and fname.to_lower().ends_with(".tres"):
                        found = theme_root.path_join(fname)
                        break
                fname = dir.get_next()
        dir.list_dir_end()
        return found


func _load_theme_resource(theme_root: String) -> Theme:
        var path := _find_theme_resource(theme_root)
        if path.is_empty():
                return null
        var res := load(path)
        if res is Theme:
                return res
        return null


## Reads the optional theme.cfg ([theme] section) into a plain dictionary.
func _read_theme_cfg(theme_root: String) -> Dictionary:
        var cfg := {}
        var path := theme_root.path_join("theme.cfg")
        if not FileAccess.file_exists(path):
                return cfg
        var file := ConfigFile.new()
        if file.load(path) != OK:
                return cfg
        for key in ["name", "dark", "panel_alpha", "desc_alpha"]:
                if file.has_section_key("theme", key):
                        cfg[key] = str(file.get_value("theme", key))
        return cfg


# ============================================================
# PUBLIC API
# ============================================================

func get_theme_names() -> Array[String]:
        var names: Array[String] = []
        for key in _themes.keys():
                names.append(key)
        names.sort()
        return names


func get_theme_display_name(theme_name: String) -> String:
        var info: Dictionary = _themes.get(theme_name, {})
        var cfg: Dictionary = info.get("cfg", {})
        if cfg.has("name"):
                return str(cfg["name"])
        return theme_name


func has_theme(theme_name: String) -> bool:
        return _themes.has(theme_name)


func set_theme(theme_name: String) -> void:
        if not _themes.has(theme_name):
                push_warning("[ThemeManager] unknown theme: %s" % theme_name)
                return
        if theme_name == current_theme:
                return
        current_theme = theme_name
        AppSettings.set_setting("theme", theme_name)
        _texture_cache.clear()
        _apply_theme_resource()
        theme_changed.emit(theme_name)


## Applies the current theme's Theme resource to the current scene. The
## theme propagates from here into EVERYTHING - including dialog and popup
## WINDOWS (tested on 4.6: embedded window frames and their content inherit
## the scene root's theme). NOTE: never assign Window.theme directly - an
## explicit theme on a Window BREAKS that inheritance and the window falls
## back to Godot's default gray palette.
func _apply_theme_resource() -> void:
        var scene := get_tree().current_scene
        if scene == null:
                return
        var info: Dictionary = _themes.get(current_theme, {})
        var theme: Theme = info.get("resource", null)
        # only Controls carry a theme property (Node-rooted test scenes
        # would error on the assignment)
        if theme != null and scene is Control:
                scene.theme = theme


# ============================================================
# THEME PALETTE (contrast helpers)
# ============================================================

## True when the current theme is a dark theme (light text on dark panels).
## Reads the explicit `dark` key from theme.cfg when present, otherwise
## auto-detects from the Panel background brightness.
func is_dark() -> bool:
        var info: Dictionary = _themes.get(current_theme, {})
        var cfg: Dictionary = info.get("cfg", {})
        if cfg.has("dark"):
                return str(cfg["dark"]).to_lower() == "true"
        var theme: Theme = info.get("resource", null)
        if theme != null:
                var sb := theme.get_stylebox("panel", "Panel")
                if sb is StyleBoxFlat:
                        return (sb as StyleBoxFlat).bg_color.get_luminance() < 0.5
        return true


## Numeric value from theme.cfg (alphas etc.), with a default.
func get_theme_cfg_value(key: String, default_value: float) -> float:
        var info: Dictionary = _themes.get(current_theme, {})
        var cfg: Dictionary = info.get("cfg", {})
        if cfg.has(key):
                var raw := str(cfg[key]).to_lower().strip_edges()
                if raw == "true":
                        return 1.0
                if raw == "false":
                        return 0.0
                var parsed := raw.to_float()
                if not is_nan(parsed):
                        return parsed
        return default_value


## Effective text color of the current theme (Label font color).
func get_text_color() -> Color:
        var info: Dictionary = _themes.get(current_theme, {})
        var theme: Theme = info.get("resource", null)
        if theme != null and theme.has_color("font_color", "Label"):
                return theme.get_color("font_color", "Label")
        return Color(0.91, 0.9, 0.89) if is_dark() else Color(0.16, 0.15, 0.13)


## Effective panel background color of the current theme.
func get_panel_bg_color() -> Color:
        var info: Dictionary = _themes.get(current_theme, {})
        var theme: Theme = info.get("resource", null)
        if theme != null:
                var sb := theme.get_stylebox("panel", "Panel")
                if sb is StyleBoxFlat:
                        return (sb as StyleBoxFlat).bg_color
        return Color(0.07, 0.07, 0.08, 0.85) if is_dark() else Color(0.965, 0.955, 0.93, 0.88)


# ============================================================
# TEXTURES
# ============================================================

## Root folder of a theme (returns default theme root on unknown names).
func get_theme_root(theme_name: String = "") -> String:
        var theme_key := theme_name if theme_name != "" else current_theme
        if _themes.has(theme_key):
                return _themes[theme_key]["root"]
        # fallback: default theme folder path (may exist even if not scanned yet)
        var fallback := THEMES_ROOT.path_join(DEFAULT_THEME)
        if _themes.has(DEFAULT_THEME):
                fallback = _themes[DEFAULT_THEME]["root"]
        return fallback


## Loads a texture relative to the theme root, e.g.
## get_texture("textures/attributes/earth.png").
## Falls back to the default theme when the file does not exist.
func get_texture(relative_path: String) -> Texture2D:
        var cache_key := "%s/%s" % [current_theme, relative_path]
        if _texture_cache.has(cache_key):
                return _texture_cache[cache_key]

        var tex: Texture2D = _try_load(current_theme, relative_path)
        if tex == null and current_theme != DEFAULT_THEME:
                tex = _try_load(DEFAULT_THEME, relative_path)
        _texture_cache[cache_key] = tex
        return tex


## Convenience: loads an icon from textures/icons/<name>.png
func get_icon(icon_name: String) -> Texture2D:
        var tex := get_texture("textures/icons/%s.png" % icon_name)
        if tex != null:
                return tex
        return get_texture("textures/icons/%s" % icon_name)


func _try_load(theme_name: String, relative_path: String) -> Texture2D:
        var full_path := get_theme_root(theme_name).path_join(relative_path)
        if not ResourceLoader.exists(full_path):
                return null
        var res := ResourceLoader.load(full_path)
        if res is Texture2D:
                return res
        return null
