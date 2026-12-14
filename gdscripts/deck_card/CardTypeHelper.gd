# CardTypeHelper.gd
# Bit-flag based card type checks (robust for every type combination,
# unlike the old hard-coded value lists).
class_name CardTypeHelper
extends RefCounted


static func is_monster(card_type: int) -> bool:
	return not is_spell(card_type) and not is_trap(card_type)


static func is_spell(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_SPELL) != 0


static func is_trap(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_TRAP) != 0


static func is_link(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_LINK) != 0


static func is_xyz(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_XYZ) != 0


static func is_synchro(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_SYNCHRO) != 0


static func is_fusion(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_FUSION) != 0


static func is_ritual(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_RITUAL) != 0


static func is_pendulum(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_PENDULUM) != 0


static func is_effect(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_EFFECT) != 0


static func is_normal(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_NORMAL) != 0


static func is_token(card_type: int) -> bool:
	return (card_type & SearchMaps.TYPE_TOKEN) != 0


## True when the card belongs in the Extra Deck
## (Fusion / Synchro / Xyz / Link monsters).
static func is_extra_deck_monster(card_type: int) -> bool:
	return is_monster(card_type) and (
		is_fusion(card_type)
		or is_synchro(card_type)
		or is_xyz(card_type)
		or is_link(card_type)
	)


static func uses_level_rank(card_type: int) -> bool:
	return is_monster(card_type) and not is_link(card_type)


static func uses_link_arrows(card_type: int) -> bool:
	return is_link(card_type)


static func uses_pendulum_scale(card_type: int) -> bool:
	return is_pendulum(card_type)


static func uses_attribute(card_type: int) -> bool:
	return true


static func uses_race(card_type: int) -> bool:
	return is_monster(card_type)


static func uses_atk(card_type: int) -> bool:
	return is_monster(card_type)


static func uses_def(card_type: int) -> bool:
	return (
		is_monster(card_type)
		and not is_link(card_type)
	)


static func uses_link_rating(card_type: int) -> bool:
	return is_link(card_type)


static func uses_level_icon(card_type: int) -> bool:
	return (
		is_monster(card_type)
		and not is_link(card_type)
		and not is_xyz(card_type)
	)


static func uses_rank_icon(card_type: int) -> bool:
	return is_xyz(card_type)
