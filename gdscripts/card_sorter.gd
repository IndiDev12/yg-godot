# CardSorter.gd
# Static card sorting used by BOTH sort controls (search results + deck).
# The two controls keep independent state - they only share the key list
# and the comparison logic.
#
# Sort keys: None, Name, Type, Attribute, Race, Level/Rank/Link,
# Pendulum Scale, ATK, DEF - each ascending or descending.
class_name CardSorter
extends RefCounted

enum Key {
	NONE = 0,
	NAME,
	TYPE,
	ATTRIBUTE,
	RACE,
	LEVEL_RANK_LINK,
	PENDULUM_SCALE,
	ATK,
	DEF,
}

## OptionButton labels - index matches Key enum value.
const KEY_LABELS := [
	"None",
	"Name",
	"Type",
	"Attribute",
	"Race",
	"Level/Rank/Link",
	"Pendulum Scale",
	"ATK",
	"DEF",
]

# order matches the CardTypesBadges / CardTypesBarChart child names
const TYPE_ORDER := [
	"Effect", "EffectPendulum",
	"Normal", "NormalPendulum",
	"Ritual", "RitualPendulum",
	"Fusion", "FusionPendulum",
	"Synchro", "SynchroPendulum",
	"Xyz", "XyzPendulum",
	"Link",
	"Spell", "Trap",
]


# ============================================================
# CLASSIFY (shared with the card type counters)
# ============================================================

## Classifies a card type bit field into the badge/chart type name.
static func classify(ctype: int) -> String:
	if ctype & SearchMaps.TYPE_SPELL:
		return "Spell"
	if ctype & SearchMaps.TYPE_TRAP:
		return "Trap"
	var pendulum := (ctype & SearchMaps.TYPE_PENDULUM) != 0
	if pendulum:
		if ctype & SearchMaps.TYPE_XYZ: return "XyzPendulum"
		if ctype & SearchMaps.TYPE_SYNCHRO: return "SynchroPendulum"
		if ctype & SearchMaps.TYPE_FUSION: return "FusionPendulum"
		if ctype & SearchMaps.TYPE_RITUAL: return "RitualPendulum"
		if ctype & SearchMaps.TYPE_NORMAL: return "NormalPendulum"
		return "EffectPendulum"
	if ctype & SearchMaps.TYPE_LINK: return "Link"
	if ctype & SearchMaps.TYPE_XYZ: return "Xyz"
	if ctype & SearchMaps.TYPE_SYNCHRO: return "Synchro"
	if ctype & SearchMaps.TYPE_FUSION: return "Fusion"
	if ctype & SearchMaps.TYPE_RITUAL: return "Ritual"
	if ctype & SearchMaps.TYPE_NORMAL: return "Normal"
	if ctype & SearchMaps.TYPE_EFFECT: return "Effect"
	return "Normal"


# ============================================================
# SORT VALUES
# ============================================================

## Numeric sort value of a card for the given key. Higher = later when
## sorting ascending.
static func sort_value(data: Dictionary, key: int) -> float:
	match key:
		Key.NAME:
			return 0.0   # names are compared as strings, not numbers
		Key.TYPE:
			var idx := TYPE_ORDER.find(classify(int(data.get("type", 0))))
			return float(idx if idx >= 0 else TYPE_ORDER.size())
		Key.ATTRIBUTE:
			return _attribute_order(data)
		Key.RACE:
			return _race_order(data)
		Key.LEVEL_RANK_LINK:
			# level / rank / link rating all live in the low byte of `level`
			return float(int(data.get("level", 0)) & 0xFF)
		Key.PENDULUM_SCALE:
			if int(data.get("type", 0)) & SearchMaps.TYPE_PENDULUM:
				# left scale lives in the top byte
				return float((int(data.get("level", 0)) >> 24) & 0xFF)
			return -1.0
		Key.ATK:
			return float(int(data.get("atk", data.get("attack", 0))))
		Key.DEF:
			return float(int(data.get("def", data.get("defense", 0))))
	return 0.0


static func _attribute_order(data: Dictionary) -> float:
	var ctype := int(data.get("type", 0))
	if ctype & SearchMaps.TYPE_SPELL:
		return 8.0
	if ctype & SearchMaps.TYPE_TRAP:
		return 9.0
	var attr := int(data.get("attribute", 0))
	var order := [1, 2, 4, 8, 16, 32, 64]
	var idx := order.find(attr)
	return float(idx if idx >= 0 else order.size())


static func _race_order(data: Dictionary) -> float:
	var race := int(data.get("race", 0))
	var order: Array = SearchMaps.RACE_MAP.values()
	var idx := order.find(race)
	return float(idx if idx >= 0 else order.size())


# ============================================================
# COMPARISON
# ============================================================

## Sorts an array of card data dictionaries in place.
static func sort_card_datas(cards: Array, key: int, descending: bool) -> void:
	if key == Key.NONE or cards.size() < 2:
		return
	if key == Key.NAME:
		cards.sort_custom(func(a, b):
			var result: int = str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", "")))
			if descending:
				result = -result
			return result < 0
		)
	else:
		cards.sort_custom(func(a, b):
			var va := sort_value(a, key)
			var vb := sort_value(b, key)
			if descending:
				return va > vb
			return va < vb
		)


## Sorts an array of card IDs in place using their card data.
static func sort_card_ids(ids: Array, key: int, descending: bool) -> void:
	if key == Key.NONE or ids.size() < 2:
		return
	if key == Key.NAME:
		ids.sort_custom(func(a, b):
			var da := CardDatabase.get_card_data(int(a))
			var db_ := CardDatabase.get_card_data(int(b))
			var result: int = str(da.get("name", "")).naturalnocasecmp_to(str(db_.get("name", "")))
			if descending:
				result = -result
			return result < 0
		)
	else:
		ids.sort_custom(func(a, b):
			var va := sort_value(CardDatabase.get_card_data(int(a)), key)
			var vb := sort_value(CardDatabase.get_card_data(int(b)), key)
			if descending:
				return va > vb
			return va < vb
		)
