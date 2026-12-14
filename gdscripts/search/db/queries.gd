class_name DbQuery
extends RefCounted

## SQL QUERY module of the CardDatabase autoload, split out of
## gdscripts/search/CardDatabase.gd (round 50). Stateless query
## building/execution over the root's SQLite connection and the
## all_datas / all_texts views; the card caches stay on the
## autoload. Bodies moved VERBATIM - zero behavior change.

## `view` is the CardDatabase autoload instance (its script is an
## autoload and cannot carry a class_name - Godot 4 raises
## "Class ... hides an autoload singleton" - so the back-reference
## is loosely typed as Node).

var view: Node


func _init(v) -> void:
		view = v


func card_exists(card_id: int) -> bool:

		var row: Dictionary = view.query_single(
				"SELECT id FROM all_datas WHERE id=%d LIMIT 1" % card_id
		)

		return !row.is_empty()


func get_all_card_ids() -> Array[int]:

		var rows: Array = view.query(
		"SELECT id FROM all_datas ORDER BY id"
		)

		var ids: Array[int] = []

		for row in rows:
				ids.append(row.id)

		return ids


## Parallel arrays of every cached card, ready for the gd_ocg
## OcgDuel.feed_cards_batch call (duel engine card database). The level
## column keeps its raw cdb packing (level + pendulum scales) - the
## extension unpacks it the same way the preview does.
## Duel-time engine feed for EXACTLY the given card codes (the ydk
## decks): each code + its alias target (effects resolve aliases through
## the engine data) + every TOKEN card (scripts create tokens by code).
## The duel never feeds the whole cdb into the engine - only what the
## decks can actually use (resource management rule).
func get_ocg_feed_arrays_for(codes: Array[int]) -> Dictionary:
		var wanted := {}
		for code in codes:
				if code != 0:
						wanted[code] = true
		if not wanted.is_empty():
				for row in view.query(
						"SELECT id, alias FROM all_datas WHERE id IN (%s)"
						% ",".join(_int_strings(wanted.keys()))
				):
						var alias := int(row.get("alias", 0))
						if alias != 0 and alias != int(row.get("id", 0)):
								wanted[alias] = true
		# every token card (scripts create tokens that need their data)
		for row in view.query(
				"SELECT id FROM all_datas WHERE type & 0x4000"
		):
				wanted[int(row.get("id", 0))] = true
		var rows: Array = view.query(
				"SELECT id, alias, type, level, attribute, race, atk, def, setcode FROM all_datas WHERE id IN (%s)"
				% ",".join(_int_strings(wanted.keys()))
		) if not wanted.is_empty() else []
		var out := get_ocg_feed_arrays_from_rows(rows)
		print("cdb: feeding %d cards to the duel engine (ydk + aliases + tokens)" % rows.size())
		return out


func _int_strings(values: Array) -> Array[String]:
		var out: Array[String] = []
		for v in values:
				out.append(str(int(v)))
		return out


func get_ocg_feed_arrays_from_rows(rows: Array) -> Dictionary:
		var codes := PackedInt32Array()
		var aliases := PackedInt32Array()
		var types := PackedInt32Array()
		var levels := PackedInt32Array()
		var attributes := PackedInt32Array()
		var races := PackedInt64Array()
		var attacks := PackedInt32Array()
		var defenses := PackedInt32Array()
		var setcodes := PackedStringArray()
		for row in rows:
				codes.append(int(row.get("id", 0)))
				aliases.append(int(row.get("alias", 0)))
				types.append(int(row.get("type", 0)))
				levels.append(int(row.get("level", 0)))
				attributes.append(int(row.get("attribute", 0)))
				races.append(int(row.get("race", 0)))
				attacks.append(int(row.get("atk", 0)))
				defenses.append(int(row.get("def", 0)))
				setcodes.append(str(row.get("setcode", "")))
		return {
				"codes": codes, "aliases": aliases, "types": types,
				"levels": levels, "attributes": attributes, "races": races,
				"attacks": attacks, "defenses": defenses, "setcodes": setcodes,
		}
