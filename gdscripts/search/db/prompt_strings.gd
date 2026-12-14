class_name DbPromptStrings
extends RefCounted

## PROMPT STRINGS module of the CardDatabase autoload, split out of
## gdscripts/search/CardDatabase.gd (round 50). Owns the classic
## strings.conf system-string table and decodes the duel engine's
## effect-description numbers / prompt placeholders. Bodies moved
## VERBATIM - zero behavior change.

## `view` is the CardDatabase autoload instance (its script is an
## autoload and cannot carry a class_name - Godot 4 raises
## "Class ... hides an autoload singleton" - so the back-reference
## is loosely typed as Node).

var view: Node


func _init(v) -> void:
		view = v


## System strings (classic ygopro `strings.conf`, `!system <index> <text>`),
## used to decode the engine's effect-description numbers (option
## prompts, yes/no questions, select hints). Loaded from user://strings.conf
## (override) then res://strings.conf.
var _sys_strings: Dictionary[int, String] = {}

const USER_STRINGS_CONF := "user://strings.conf"
const RES_STRINGS_CONF := "res://strings.conf"


# ============================================================
# PROMPT STRINGS (effect descriptions / system strings)
# ============================================================

## One system string by its classic index ("", when unknown).
func get_sys_string(index: int) -> String:
		return str(_sys_strings.get(index, ""))

## The card's str-table entry for a 0-based string index (str1..str16).
func get_card_string(code: int, string_index: int) -> String:
		if string_index < 0 or string_index > 15:
				return ""
		var row: Dictionary = view.get_card(code)
		if row.is_empty():
				return ""
		return str(row.get("str%d" % (string_index + 1), ""))

## Decodes one engine effect-description number into human text, the
## EDOPro client's exact formula: `code = desc >> 20` and
## `stringid = desc & 0xfffff`; code 0 = a SYSTEM string; otherwise the
## str table of that card. `context_code` (optional) substitutes the
## card name into [%ls] placeholders. Returns "" when nothing decodes.
func decode_description(desc: int, context_code := 0) -> String:
		var text := ""
		var code := desc >> 20
		var stringid := desc & 0xfffff
		if code == 0:
				text = get_sys_string(stringid)
		else:
				text = get_card_string(code, stringid)
		if text.is_empty():
				return ""
		return substitute_description(text, context_code)


## Fills the [%ls] / %s placeholders of a decoded prompt string: the
## context card's name (when given), a value ("?" filler) otherwise.
func substitute_description(text: String, context_code := 0) -> String:
		if not text.contains("["):
				return text
		var name := ""
		if context_code != 0:
				name = str(view.get_card(context_code).get("name", ""))
		if name.is_empty():
				name = "a card"
		return text.replace("[%ls]", name).replace("[%s]", name)


## Loads the system-string table (classic `strings.conf`: lines of
## `!system <index> <text>`; comments and other sections ignored).
func _load_sys_strings() -> void:
		_sys_strings.clear()
		for candidate in [USER_STRINGS_CONF, RES_STRINGS_CONF]:
				if not FileAccess.file_exists(candidate):
						continue
				var f := FileAccess.open(candidate, FileAccess.READ)
				if f == null:
						continue
				while not f.eof_reached():
						var line := f.get_line().strip_edges()
						if not line.begins_with("!system"):
								continue
						var rest := line.substr(7).strip_edges()
						var split := rest.find(" ")
						if split <= 0:
								continue
						var index := rest.substr(0, split).to_int()
						var value := rest.substr(split + 1).strip_edges()
						if index > 0 and not value.is_empty():
								_sys_strings[index] = value
				f.close()
				print("cdb: loaded %d system strings from %s" % [_sys_strings.size(), candidate])
				return
		push_warning("cdb: no strings.conf found (prompt texts fall back to generic labels)")
