extends Node
const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")
const SHAYNA := 74212164
const BLUE_EYES := 89631139
func _ready() -> void:
	var duel = ClassDB.instantiate("OcgDuel")
	var codes: Array[int] = [SHAYNA as int, BLUE_EYES as int]
	var arrays: Dictionary = CardDatabase.get_ocg_feed_arrays_for(codes)
	duel.feed_cards_batch(arrays["codes"], arrays["aliases"], arrays["types"], arrays["levels"], arrays["attributes"], arrays["races"], arrays["attacks"], arrays["defenses"], arrays["setcodes"])
	var roots := PackedStringArray()
	roots.append(ProjectSettings.globalize_path("user://script"))
	duel.set_script_roots(roots)
	var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE | C.DUEL_ATTACK_FIRST_TURN
	duel.recreate(7, flags, 8000, 0, 1, 8000, 0, 1, false)
	duel.new_card(0, 0, BLUE_EYES, 0, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK)
	duel.new_card(0, 0, SHAYNA, 0, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK)
	duel.new_card(1, 0, BLUE_EYES, 1, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK)
	duel.start_duel()
	var guard := 0
	var names := ""
	while guard < 30:
		guard += 1
		var status: int = duel.process()
		var buffer: PackedByteArray = duel.get_message()
		var events: Array = M.parse(buffer) if buffer.size() > 0 else []
		for e in events:
			names += str(e["name"]) + " "
			if e["id"] == C.MSG_SELECT_IDLECMD or e["id"] == C.MSG_SELECT_EFFECTYN or e["id"] == C.MSG_SELECT_CHAIN:
				print("PROMPT ", e["name"], " player=", e.get("player", "?"))
				duel.set_response(M.resp_i32(0))
		for line in duel.drain_logs():
			print("   LOG: ", line)
		if status == C.STATUS_END:
			break
		if status == C.STATUS_AWAITING:
			pass
	print("EVENTS: ", names.substr(0, 300))
	duel.destroy()
	get_tree().quit(0)
