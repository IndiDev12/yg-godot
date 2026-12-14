# ydk_parser.gd
# Autoload: pure YDK file handling - parsing, saving, renaming, deleting.
# No UI dependencies.
#
# YDK format:
#   #created by <author>
#   #main
#   <card id>...
#   #extra
#   <card id>...
#   !side
#   <card id>...
extends Node

signal decks_changed

const DECK_EXTENSION := "ydk"
const AUTHOR := "Deck Editor"


# ============================================================
# DECK DIRECTORY
# ============================================================

## Writable deck folder. Inside the editor this is res://deck.
## In exported builds res:// is read-only, so bundled decks are copied
## once to user://deck and that folder is used from then on.
func get_deck_dir() -> String:
	if OS.has_feature("editor"):
		return "res://deck"

	var user_dir := "user://deck"
	var marker := user_dir + "/.migrated"
	if not FileAccess.file_exists(marker):
		DirAccess.make_dir_recursive_absolute(user_dir)
		_copy_bundled_decks(user_dir)
		var f := FileAccess.open(marker, FileAccess.WRITE)
		if f != null:
			f.close()
	return user_dir


func _copy_bundled_decks(dst_dir: String) -> void:
	var src := DirAccess.open("res://deck")
	if src == null:
		return
	src.list_dir_begin()
	var fname := src.get_next()
	while fname != "":
		if not src.current_is_dir() and fname.to_lower().ends_with(".%s" % DECK_EXTENSION):
			var dst := dst_dir.path_join(fname)
			if not FileAccess.file_exists(dst):
				src.copy(src.get_current_dir().path_join(fname), dst)
		fname = src.get_next()
	src.list_dir_end()


# ============================================================
# PARSING
# ============================================================

## Returns { "main": Array[int], "extra": Array[int], "side": Array[int] }
## on failure returns empty arrays (no crash).
func parse_file(path: String) -> Dictionary:
	var out := {"main": [] as Array[int], "extra": [] as Array[int], "side": [] as Array[int]}
	if not FileAccess.file_exists(path):
		push_warning("[YdkParser] file not found: %s" % path)
		return out

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("[YdkParser] cannot open: %s (err %d)" % [path, FileAccess.get_open_error()])
		return out

	var section := ""   # "main" | "extra" | "side" | ""
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty():
			continue

		# Section headers
		if line.begins_with("#main"):
			section = "main"
			continue
		elif line.begins_with("#extra"):
			section = "extra"
			continue
		elif line.begins_with("!side"):
			section = "side"
			continue
		elif line.begins_with("#"):
			# generic comment (e.g. #created by ...)
			continue

		# Otherwise it should be a card passcode
		if not line.is_valid_int():
			continue   # skip malformed lines silently
		var id := int(line)
		if section in out:
			(out[section] as Array[int]).append(id)

	f.close()
	return out


# ============================================================
# SAVING
# ============================================================

## Writes a .ydk file. Returns true on success.
func save_file(path: String, main: Array[int], extra: Array[int], side: Array[int]) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("[YdkParser] cannot write: %s (err %d)" % [path, FileAccess.get_open_error()])
		return false

	f.store_line("#created by %s" % AUTHOR)
	f.store_line("#main")
	for id in main:
		f.store_line(str(id))
	f.store_line("#extra")
	for id in extra:
		f.store_line(str(id))
	f.store_line("!side")
	for id in side:
		f.store_line(str(id))
	f.close()
	decks_changed.emit()
	return true


# ============================================================
# FILE MANAGEMENT
# ============================================================

## Lists every *.ydk in the deck folder (sorted by display name).
## Returns { "paths": Array[String], "names": Array[String] }
func list_decks(dir_path: String = "") -> Dictionary:
	var paths: Array[String] = []
	var names: Array[String] = []
	var folder := dir_path if not dir_path.is_empty() else get_deck_dir()

	var dir := DirAccess.open(folder)
	if dir == null:
		push_warning("[YdkParser] deck folder missing: %s" % folder)
		return {"paths": paths, "names": names}

	var entries: Array[Dictionary] = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.to_lower().ends_with(".%s" % DECK_EXTENSION):
			entries.append({
				"path": folder.trim_suffix("/").path_join(fname),
				"name": fname.get_basename(),
			})
		fname = dir.get_next()
	dir.list_dir_end()

	entries.sort_custom(func(a, b): return a["name"].to_lower() < b["name"].to_lower())
	for e in entries:
		paths.append(e["path"])
		names.append(e["name"])
	return {"paths": paths, "names": names}


## Sanitizes a deck display name for the file system.
func sanitize_name(deck_name: String) -> String:
	var cleaned := deck_name.strip_edges()
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		cleaned = cleaned.replace(bad, "")
	cleaned = cleaned.strip_edges()
	if cleaned.is_empty():
		cleaned = "deck"
	return cleaned


## Builds a non-existing "<dir>/<name>.ydk" path, appending " (2)", " (3)"...
func unique_deck_path(dir_path: String, deck_name: String) -> String:
	var base := sanitize_name(deck_name)
	var path := dir_path.path_join("%s.%s" % [base, DECK_EXTENSION])
	var counter := 2
	while FileAccess.file_exists(path):
		path = dir_path.path_join("%s (%d).%s" % [base, counter, DECK_EXTENSION])
		counter += 1
	return path


## Renames the deck file at old_path to new_name.
## Returns the new path, or "" on failure.
func rename_deck(old_path: String, new_name: String) -> String:
	var dir := old_path.get_base_dir()
	var new_path := dir.path_join("%s.%s" % [sanitize_name(new_name), DECK_EXTENSION])
	if new_path == old_path:
		return old_path
	if FileAccess.file_exists(new_path):
		push_warning("[YdkParser] target already exists: %s" % new_path)
		return ""
	var err := DirAccess.rename_absolute(old_path, new_path)
	if err != OK:
		push_warning("[YdkParser] rename failed (%d): %s -> %s" % [err, old_path, new_path])
		return ""
	decks_changed.emit()
	return new_path


## Deletes a deck file. Returns true on success.
func delete_deck(path: String) -> bool:
	var err := DirAccess.remove_absolute(path)
	if err != OK:
		push_warning("[YdkParser] delete failed (%d): %s" % [err, path])
		return false
	decks_changed.emit()
	return true
