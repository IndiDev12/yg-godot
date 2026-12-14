# helpers.gd - the HELPERS module of the duel driver
# (DuelDriver). Split from DuelDriver.gd without behavior change
# (the root exceeded its line budget after the module split): the
# pending-prompt accessor, the select-id classifier, the engine
# log drain with its scriptless-card diagnostics, the script-pack
# detection and the duel teardown. All duel state stays on the
# driver root - this module reaches it through `view`.
class_name DriverHelpers
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The driver root this module works on (all duel state stays there).
var view: DuelDriver


func _init(v: DuelDriver) -> void:
				view = v


# ============================================================
# HELPERS
# ============================================================

## The select currently waiting for the local player ({} when none).
func get_pending_prompt() -> Dictionary:
				return view._pending_prompt.duplicate()


func _is_select(id: int) -> bool:
				return id in [
								C.MSG_SELECT_BATTLECMD, C.MSG_SELECT_IDLECMD, C.MSG_SELECT_EFFECTYN,
								C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION, C.MSG_SELECT_CARD,
								C.MSG_SELECT_CHAIN, C.MSG_SELECT_PLACE, C.MSG_SELECT_POSITION,
								C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_COUNTER, C.MSG_SELECT_SUM,
								C.MSG_SELECT_DISFIELD, C.MSG_SELECT_UNSELECT_CARD,
								C.MSG_SORT_CHAIN, C.MSG_SORT_CARD,
								C.MSG_ANNOUNCE_RACE, C.MSG_ANNOUNCE_ATTRIB, C.MSG_ANNOUNCE_CARD,
								C.MSG_ANNOUNCE_NUMBER,
				]


func _drain_logs() -> void:
				if view.duel == null:
								return
				var logs: PackedStringArray = view.duel.drain_logs()
				if logs == null or logs.size() == 0:
								return
				if view.debug != null:
								view.debug.record_logs(logs)
				for line in logs:
								var tab := line.find("\t")
								var type := line.substr(0, tab).to_int() if tab > 0 else 0
								var text := line.substr(tab + 1) if tab >= 0 else line
								if type == 0:  # OCG_LOG_TYPE_ERROR
												if _is_missing_script_log(text):
																# the core reports a scriptless card as
																# "CallCardFunction"(cXXX.initial_effect):
																# attempt to call an error function - the
																# duel itself is unaffected (the card plays
																# without its scripted effects), so say so
																# ONCE per card with an actionable reason
																# (round 28: WHICH kind of miss it is - no
																# script exists for this card at all vs the
																# installed pack missing it).
																# ROUND 30: card code 0 is the engine's
																# internal TEMP CARD - suppress entirely
																# (it is not actionable noise).
																var code_s := _missing_script_code(text)
																var code := code_s.to_int() if code_s.is_valid_int() else 0
																if code == 0:
																				continue
																if not view._warned_scripts.has(code):
																				view._warned_scripts[code] = true
																				push_warning("[ocgcore] " + _script_miss_explanation(code))
																				view.status_text.emit(_script_miss_explanation(code))
												else:
																push_error("[ocgcore] " + text)
				view.logs_logged.emit(logs)


## Human, actionable explanation for ONE scriptless card (named, and
## classified: Rush / prerelease / custom cards have NO official
## scripts anywhere; official cards mean the pack is missing them).
## ROUND 32: also says which passcode the engine actually looked up -
## alternate-art cards (cdb alias within ±10, the core's own rule in
## interpreter.cpp register_card) run their ALIAS's script, so a miss
## reports the alias; prerelease cards say their pre-release/ script
## layout so the passcode differences (card art / cdb / script
## passcodes can all differ) become diagnosable in the logs.
func _script_miss_explanation(code: int) -> String:
				var data := CardDatabase.get_card(code)
				var name := str(data.get("name", ""))
				if name.is_empty():
								name = "card %d" % code
				var ot := int(data.get("ot", 0))
				var alias := int(data.get("alias", 0))
				var looked_up := "c%d.lua" % code
				if alias != 0 and alias != code and absi(alias - code) < 10:
								looked_up = "c%d.lua (its alternate-art base c%d.lua)" % [alias, code]
				if code >= 160000000:
								return ("no script for %s (%d - the engine looks for %s) - a Rush Duel "
																+ "card: no OCG script exists for it, it plays without its effects") \
																% [name, code, looked_up]
				if (ot & 0x100) != 0:
								return ("no script for %s (%d - the engine looks for %s in the pack's "
																+ "pre-release/ folder) - a prerelease card: its script is not in "
																+ "the EDOPro pack yet (or your pack snapshot predates it), it "
																+ "plays without its effects") % [name, code, looked_up]
				if not view._script_pack_found:
								return ("no script for %s (%d - the engine looks for %s) - no script pack is "
																+ "installed: drop an EDOPro script pack (c*.lua) into "
																+ "user://script to enable card effects") % [name, code, looked_up]
				if data.is_empty():
								return ("no script for card %d (unknown to the card database) - it plays "
																+ "without effects; update the cdb files") % code
				return ("no script for %s (%d - the engine looks for %s) - the EDOPro script pack "
																+ "ships no script for this card (unscripted card - the pack itself "
																+ "has no c*.lua for it, or your pack snapshot is older than the "
																+ "card); it plays without its effects") % [name, code, looked_up]


## True when the configured script roots hold at least one c*.lua
## (flat or one level deep, the same layouts the engine scans) - lets
## the scriptless-card message say "the PACK is missing this card"
## instead of "no pack installed".
func _detect_script_pack() -> void:
				view._script_pack_found = false
				for root in view._script_roots():
								var dir := DirAccess.open(root)
								if dir == null:
												continue
								if _dir_has_card_scripts(dir):
												view._script_pack_found = true
												return
								# one level of sub-folders (pack layout: official/, goat/, ...)
								var subs := dir.get_directories()
								for sub in subs:
												var sub_dir := DirAccess.open(root.path_join(sub))
												if sub_dir != null and _dir_has_card_scripts(sub_dir):
																view._script_pack_found = true
																return


func _dir_has_card_scripts(dir: DirAccess) -> bool:
				dir.list_dir_begin()
				var fname := dir.get_next()
				while fname != "":
								if fname.begins_with("c") and fname.ends_with(".lua") \
																and fname.substr(1).is_valid_int():
												dir.list_dir_end()
												return true
								fname = dir.get_next()
				dir.list_dir_end()
				return false


## True when a core error line is the "card script missing" pattern.
func _is_missing_script_log(text: String) -> bool:
				return text.contains("attempt to call an error function") \
												and text.contains("initial_effect")


## The card code out of a "CallCardFunction"(c83257450.initial_effect)
## line ("c83257450"), "" when the pattern does not match.
func _missing_script_code(text: String) -> String:
				var start := text.find("(c")
				if start < 0:
								return ""
				var end_ := text.find(".", start)
				if end_ < 0:
								return ""
				return text.substr(start + 1, end_ - start - 1)


## Tears the duel down (kept around for the rematch button later).
func shutdown() -> void:
				if view.duel != null:
								view.duel.destroy()
								view.duel = null
				view.running = false
