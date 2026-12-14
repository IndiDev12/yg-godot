# DeckRules.gd
# Static deck-building rules shared by the deck panels, the search grid and
# the sort controls. Everything here is stateless - callers pass the current
# zone lists in.
#
# Rules implemented (Master Rule):
#   - Extra Deck monsters (Fusion / Synchro / Xyz / Link) go to the Extra Deck
#   - Tokens cannot be added to a deck
#   - Main Deck max 60 cards, Extra Deck max 15, Side Deck max 15
#   - Max 3 copies of a card across ALL zones (main + extra + side)
#   - Copy limits are shared between alternate artworks (cdb `alias` field)
#   - The active ban list may lower the copy limit (0 / 1 / 2)
class_name DeckRules
extends RefCounted

const MAIN_MAX := 60
const EXTRA_MAX := 15
const SIDE_MAX := 15
const DEFAULT_COPIES := 3

const ZONE_MAIN := "main"
const ZONE_EXTRA := "extra"
const ZONE_SIDE := "side"


## The zone a card belongs to when added by a plain (left) click:
## extra deck monsters go to the extra deck, everything else to main.
static func zone_for_card(card_id: int) -> String:
	var data: Dictionary = CardDatabase.get_card_data(card_id)
	if data.is_empty():
		return ""
	var ctype := int(data.get("type", 0))
	if CardTypeHelper.is_extra_deck_monster(ctype):
		return ZONE_EXTRA
	return ZONE_MAIN


## Total copies of a card (and its alternate artworks) across all zones.
static func count_copies(card_id: int, main: Array, extra: Array, side: Array) -> int:
	var ids_to_count := [card_id]
	var data: Dictionary = CardDatabase.get_card_data(card_id)
	var alias := int(data.get("alias", 0))
	if alias > 0 and alias != card_id:
		ids_to_count.append(alias)
	# also count cards whose alias points at this card
	for other_id in main + extra + side:
		var other: Dictionary = CardDatabase.get_card_data(int(other_id))
		var other_alias := int(other.get("alias", 0))
		if other_alias == card_id and not ids_to_count.has(int(other_id)):
			ids_to_count.append(int(other_id))

	var total := 0
	for id in ids_to_count:
		total += main.count(id)
		total += extra.count(id)
		total += side.count(id)
	return total


## Max copies allowed by the active ban list (0..3).
static func max_copies(card_id: int) -> int:
	return BanListManager.get_max_copies(card_id)


## True when the card can still be added to the deck (left click).
## Checks: known card, not a token, target zone capacity, copy limit
## (ban list + alternate artworks).
static func can_add(card_id: int, main: Array, extra: Array, side: Array) -> bool:
	var data: Dictionary = CardDatabase.get_card_data(card_id)
	if data.is_empty():
		return false
	var ctype := int(data.get("type", 0))
	if ctype & SearchMaps.TYPE_TOKEN:
		return false

	var zone := zone_for_card(card_id)
	if zone == ZONE_EXTRA:
		if extra.size() >= EXTRA_MAX:
			return false
	else:
		if main.size() >= MAIN_MAX:
			return false

	if count_copies(card_id, main, extra, side) >= max_copies(card_id):
		return false
	return true


## True when the card can still be added to the SIDE deck (right click).
static func can_add_to_side(card_id: int, main: Array, extra: Array, side: Array) -> bool:
	var data: Dictionary = CardDatabase.get_card_data(card_id)
	if data.is_empty():
		return false
	var ctype := int(data.get("type", 0))
	if ctype & SearchMaps.TYPE_TOKEN:
		return false
	if side.size() >= SIDE_MAX:
		return false
	if count_copies(card_id, main, extra, side) >= max_copies(card_id):
		return false
	return true
