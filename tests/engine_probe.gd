extends Node
const C := preload("res://gdscripts/duel/DuelConstants.gd")
func _ready() -> void:
	print("[eng] extension: ", ClassDB.class_exists("OcgDuel"))
	var duel = ClassDB.instantiate("OcgDuel")
	var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE
	print("[eng] recreating (0 hand, 0 draw)...")
	var st: int = duel.recreate(0, flags, 8000, 0, 0, 8000, 0, 0, false)
	print("[eng] recreate status=", st)
	# feed one card db entry: Blue-Eyes
	duel.feed_cards_batch(PackedInt32Array([89631139]), PackedInt32Array([0]),
		PackedInt32Array([0x21]), PackedInt32Array([8]), PackedInt32Array([0x1f]),
		PackedInt64Array([0x10000]), PackedInt32Array([3000]), PackedInt32Array([2500]),
		PackedStringArray(["0x0"]))
	print("[eng] fed db, placing cards...")
	for i in 12:
		duel.new_card(0, 0, 89631139, 0, C.LOCATION_DECK, i, C.POS_FACEDOWN_ATTACK)
	for i in 15:
		duel.new_card(1, 0, 89631139, 1, C.LOCATION_DECK, i, C.POS_FACEDOWN_ATTACK)
	print("[eng] placed, starting duel...")
	duel.start_duel()
	print("[eng] start_duel returned, calling process...")
	var status: int = duel.process()
	print("[eng] process returned status=", status)
	var buf: PackedByteArray = duel.get_message()
	print("[eng] message bytes=", buf.size())
	get_tree().quit()
