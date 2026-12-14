# AppSettings.gd
# Autoload: persistent application settings + card image (pics) folder resolution.
extends Node

signal pics_folder_changed(path: String)

const CONFIG_PATH := "user://settings.cfg"

## Candidate folders checked automatically (in order) when no explicit
## setting is stored. The first one that exists wins.
const AUTO_DETECT_CANDIDATES := [
	"user://pics",
	"res://pics",
]

var _config := {}


func _ready() -> void:
	_load()


# ============================================================
# GENERIC SETTINGS ACCESS
# ============================================================

func get_setting(key: String, default: Variant = null) -> Variant:
	if _config.has(key):
		return _config[key]
	return default


func set_setting(key: String, value: Variant) -> void:
	_config[key] = value
	save()


func erase_setting(key: String) -> void:
	_config.erase(key)
	save()


func save() -> void:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("[AppSettings] cannot write config: %s" % CONFIG_PATH)
		return
	for key in _config.keys():
		f.store_line("%s=%s" % [str(key), str(_config[key])])
	f.close()


func _load() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var eq := line.find("=")
		if eq <= 0:
			continue
		var key := line.substr(0, eq).strip_edges()
		var value := line.substr(eq + 1).strip_edges()
		if key.is_empty():
			continue
		_config[key] = value
	f.close()


# ============================================================
# CARD IMAGES (PICS) FOLDER
# ============================================================

## Returns the folder containing card images ("<id>.jpg"), or "" when none
## is configured / detected. Exported builds also check the folder next to
## the executable.
func get_pics_folder() -> String:
	var stored := str(get_setting("pics_path", ""))
	if not stored.is_empty():
		if _dir_exists(stored):
			return stored
		# stored folder no longer exists -> fall through to auto-detect
	# 1. auto detect candidates
	for candidate in AUTO_DETECT_CANDIDATES:
		if _dir_exists(candidate):
			return ProjectSettings.globalize_path(candidate) \
				if not candidate.begins_with("res://") else candidate
	# 2. folder next to the executable (exported builds)
	var exe_dir := OS.get_executable_path().get_base_dir()
	for sub in ["pics", "Images", "images"]:
		var candidate := exe_dir.path_join(sub)
		if _dir_exists(candidate):
			return candidate
	return ""


## True when a usable pics folder is available.
func has_pics_folder() -> bool:
	return not get_pics_folder().is_empty()


## Stores an explicit pics folder. Pass "" to clear and re-enable
## auto-detection.
func set_pics_folder(path: String) -> void:
	set_setting("pics_path", path.strip_edges())
	pics_folder_changed.emit(get_pics_folder())


func _dir_exists(path: String) -> bool:
	if path.is_empty():
		return false
	return DirAccess.dir_exists_absolute(path)
