# puzzle.gd - the PUZZLE SETUP module of the duel driver
# (DuelDriver). Split from DuelDriver.gd without behavior change:
# the EDOPro-style pre-set puzzle field, the deck feed + client
# mirror machinery, the engine card-database feed and the lua
# script roots. All duel state stays on the driver root - this
# module reaches it through `view`.
class_name DriverPuzzleSetup
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The driver root this module works on (all duel state stays there).
var view: DuelDriver


func _init(v: DuelDriver) -> void:
				view = v


# ============================================================
# PUZZLE SETUP (EDOPro puzzle style pre-set field)
# ============================================================

## One puzzle placement: card code, con (player), loc, seq, pos.
## The card pool uses iconic cards that exist in every cards.cdb, so
## names and thumbnails always render.
const PUZZLE_OWN_MONSTERS := [
				[89631139, 0, 2, C.POS_FACEUP_ATTACK],        # Blue-Eyes White Dragon
				[46986414, 0, 1, C.POS_FACEUP_ATTACK],        # Dark Magician
				[70781052, 0, 3, C.POS_FACEUP_DEFENSE],      # Summoned Skull (defense)
]
const PUZZLE_OWN_SPELLS := [
				[54652250, 0, 4, C.POS_FACEDOWN],            # Mystical Space Typhoon
				[303660, 0, 2, C.POS_FACEDOWN],                       # Amplifier
]
const PUZZLE_OPP_MONSTERS := [
				[74677422, 1, 2, C.POS_FACEUP_ATTACK],        # Red-Eyes Black Dragon
				[4035199, 1, 1, C.POS_FACEDOWN_DEFENSE],     # Shapesnatch (set)
]
const PUZZLE_OPP_SPELLS := [
				[111280, 1, 1, C.POS_FACEDOWN],                       # Dark Magic Expanded
]
## Hand: 6 stackable cards.
const PUZZLE_OWN_HAND := [40640057, 756652, 15025844, 54652250, 24094653, 57728570]
## Extra deck fill (15): fusions + synchros + xyz + links (iconic set).
const PUZZLE_OWN_EXTRA := [
				324483, 464362, 1516510, 43227, 1412158,
				1546123, 1561110, 1861629, 84013237, 50588353,
				1637760, 85289965, 16940215, 9047460, 1516510,
]
## The big grave (30 distinct cards) - THE pile the popup scrolling and
## horizontal expansion get tested with.
const PUZZLE_OWN_GRAVE := [
				89631139, 46986414, 70781052, 74677422, 756652, 15025844,
				40640057, 54652250, 303660, 111280, 32864, 487395, 549481,
				732302, 756652, 1184620, 1761063, 1784619, 3797883, 4035199,
				2964201, 2971090, 4179849, 4392470, 324483, 464362, 2511,
				10000, 35699, 41546,
]
const PUZZLE_OPP_GRAVE := [
				89631139, 46986414, 70781052, 74677422, 40640057, 54652250,
				56907389, 15025844, 32864, 487395,
]
const PUZZLE_OPP_HAND := [74677422, 54652250, 40640057]
const PUZZLE_OPP_EXTRA := [324483, 464362, 1516510, 43227, 1412158]

## Builds the pre-set field through OCG_DuelNewCard placements + mirrors
## every placement into the state so the board renders before the first
## prompt. Puzzle duels start mid-duel: no initial draws, no turn draws.
func _setup_puzzle(cfg: Dictionary) -> String:
				var format_id := str(cfg.get("format", "MR5"))
				var flags: int = C.FORMAT_FLAGS.get(format_id, C.DUEL_MODE_MR5)
				flags |= C.DUEL_PSEUDO_SHUFFLE
				var lp := int(cfg.get("lp", 8000))
				# FEED the card database + the script roots BEFORE recreate: the
				# extension preloads the scriptlib (constant.lua / utility.lua,
				# which DEFINES GetID) while OCG_CreateDuel runs - feeding after
				# it left every card script failing at `GetID()` with "attempt to
				# call a nil value" and the cards played without effects.
				_feed_card_database([_puzzle_card_pool()])
				view.duel.set_script_roots(_script_roots())
				# rebuild the duel with 0 starting draws / 0 per-turn draws - a
				# puzzle starts mid-duel
				var status: int = view.duel.recreate(0, flags, lp, 0, 0, lp, 0, 0, false)
				if status != 0:
								return "OCG_CreateDuel failed with status %d" % status
				# ROUND 38: puzzle duels record no replay (the board is pre-set
				# placements, not fed decks - not reconstructible this way)
				view._replay = {}

				view.state = DuelState.new(flags, view.local_player)
				view.state.mode = view.mode
				view.state.reveal_all = false

				# local player's board (placement tuples are code, con, seq, pos)
				for m in PUZZLE_OWN_MONSTERS:
								_puzzle_place(0, int(m[0]), C.LOCATION_MZONE, int(m[2]), int(m[3]))
				for s in PUZZLE_OWN_SPELLS:
								_puzzle_place(0, int(s[0]), C.LOCATION_SZONE, int(s[2]), int(s[3]))
				for code in PUZZLE_OWN_HAND:
								_puzzle_place(0, code, C.LOCATION_HAND, 0, C.POS_FACEDOWN)
				for code in PUZZLE_OWN_EXTRA:
								_puzzle_place(0, code, C.LOCATION_EXTRA, 0, C.POS_FACEDOWN_DEFENSE)
				for code in PUZZLE_OWN_GRAVE:
								_puzzle_place(0, code, C.LOCATION_GRAVE, 0, C.POS_FACEUP)
				for i in 12:
								_puzzle_place(0, 89631139, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK)
				# opponent's board (code, con, seq, pos)
				for m in PUZZLE_OPP_MONSTERS:
								_puzzle_place(1, int(m[0]), C.LOCATION_MZONE, int(m[2]), int(m[3]))
				for s in PUZZLE_OPP_SPELLS:
								_puzzle_place(1, int(s[0]), C.LOCATION_SZONE, int(s[2]), int(s[3]))
				for code in PUZZLE_OPP_HAND:
								_puzzle_place(1, code, C.LOCATION_HAND, 0, C.POS_FACEDOWN)
				for code in PUZZLE_OPP_EXTRA:
								_puzzle_place(1, code, C.LOCATION_EXTRA, 0, C.POS_FACEDOWN_DEFENSE)
				for code in PUZZLE_OPP_GRAVE:
								_puzzle_place(1, code, C.LOCATION_GRAVE, 0, C.POS_FACEUP)
				for i in 15:
								_puzzle_place(1, 74677422, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK)
				view.running = true
				if view.history != null:
								view.history.side_names = view._history_side_names()
								view.history.begin(cfg)
				if view.debug != null:
								view.debug.begin(cfg)
				return ""


## One OCG_DuelNewCard placement + its state mirror. The mirror follows
## the core's add_card rule: a NON extra-deck monster placed into the
## extra pile is redirected by the engine into the DECK (field.cpp
## add_card) - the mirror now redirects the same way, so puzzle boards
## stay == the engine (the debug recorder's mirror verification flagged
## exactly this mismatch).
func _puzzle_place(team: int, code: int, loc: int, seq: int, pos: int) -> void:
				var real_loc := loc
				if loc == C.LOCATION_EXTRA and not _is_extra_deck_monster(code):
								real_loc = C.LOCATION_DECK
				view.duel.new_card(team, 0, code, team, real_loc, seq, pos)
				view.state.seed_zone_card(team, code, real_loc, seq, pos)


## The core's "extra deck monster" rule (field.cpp is_extra_deck_monster):
## a monster with the fusion / synchro / xyz / link marker.
func _is_extra_deck_monster(code: int) -> bool:
				# the engine's full rule (add_card allows fusion SPELLS in the
				# extra pile explicitly) - shared with the deck feed resolver
				return _engine_lists_in_extra(code)


## The puzzle's card pool in the deck-shaped dictionary the db feeder
## expects ({"main": [...], "extra": [...]}).
func _puzzle_card_pool() -> Dictionary:
				var codes := {}
				var pool := {"main": [], "extra": []}
				for group in [PUZZLE_OWN_MONSTERS, PUZZLE_OPP_MONSTERS]:
								for m in group:
												codes[int(m[0])] = true
				for group in [PUZZLE_OWN_SPELLS, PUZZLE_OPP_SPELLS]:
								for s in group:
												codes[int(s[0])] = true
				for arr in [PUZZLE_OWN_HAND, PUZZLE_OWN_EXTRA, PUZZLE_OWN_GRAVE,
												PUZZLE_OPP_HAND, PUZZLE_OPP_EXTRA, PUZZLE_OPP_GRAVE]:
								for code in arr:
												codes[int(code)] = true
				for code in codes:
								pool["main"].append(code)
				return pool

## Feeds the decks and mirrors them. The lists follow the ENGINE's
## own add_card redirect rules EXACTLY (field.cpp): an extra-deck
## monster (fusion / synchro / xyz / link) lands in the EXTRA pile
## whichever section lists it, and anything else listed in the extra
## section (main-deck monsters, spells / traps, a pendulum fed
## face-down) is redirected INTO THE MAIN DECK. The client feeds and
## mirrors the SAME resolved list, so the engine's zone == the mirror
## (the R17 verification stays zero-desync even for mis-built decks).
func _load_decks(decks: Dictionary, no_shuffle: bool) -> String:
				var parsed: Dictionary = decks["primary"]
				if view.mode == C.MODE_TAG:
								# TAG (2 vs 2): every TEAM fields two duelists - the first
								# plays the selected deck, the tag partner the partner deck
								# (falls back to the selected deck). Team 0 is the local
								# team (you control both of its duelists), team 1 the AI
								# team; the core swaps each team's decks with MSG_TAG_SWAP.
								var partner: Dictionary = decks["partner"]
								for team in 2:
												# duelist 0 (the ACTIVE one) mirrors into the client's
												# board; the partner deck is fed but stays a
												# placeholder in the mirror until MSG_TAG_SWAP (S20)
												_feed_and_mirror_deck(team, 0, parsed, no_shuffle, true)
												_feed_and_mirror_deck(team, 1, partner, no_shuffle, false)
								return ""
				# SINGLE: both sides play the selected deck. SELF: the user picks
				# a SECOND deck for the opponent side (falls back to the selected
				# deck) - two different decks make the self duel a real match.
				var oppo: Dictionary = decks["opponent"]
				_feed_and_mirror_deck(0, 0, parsed, no_shuffle, true)
				_feed_and_mirror_deck(1, 0, oppo, no_shuffle, true)
				return ""


## One duelist's full ydk: resolves the true per-zone lists (engine
## redirect rules), feeds the engine and seeds the client mirror with
## the SAME lists. `mirror_seed` false = feed only (tag partners stay
## placeholder in the mirror until MSG_TAG_SWAP).
func _feed_and_mirror_deck(team: int, duelist: int, deck: Dictionary,
								no_shuffle: bool, mirror_seed: bool) -> void:
				var main_list: Array = _shuffled(deck["main"], no_shuffle)
				var extra_list: Array = _shuffled(deck["extra"], false)
				var to_deck: Array = []
				var to_extra: Array = []
				# the engine resolves PER CARD: extra-deck monsters go to the
				# extra pile wherever they were listed; everything else listed
				# in the extra section lands in the MAIN deck
				for code in main_list:
								if _engine_lists_in_extra(int(code)):
												to_extra.append(code)
								else:
												to_deck.append(code)
				for code in extra_list:
								if _engine_lists_in_extra(int(code)):
												to_extra.append(code)
								else:
												to_deck.append(code)
				_feed_deck(team, duelist, to_deck, false)
				_feed_deck(team, duelist, to_extra, true)
				# ROUND 38: the replay record keeps the EXACT lists this duel fed
				# the engine (post client shuffle, pre first-two feed swap - the
				# replay re-feeds them through the same _feed_deck path)
				if not view._replay.is_empty():
								view._replay["decks"]["%d/%d" % [team, duelist]] = {
																"deck": to_deck.duplicate(), "extra": to_extra.duplicate(),
								}
				if not mirror_seed:
								return
				_seed_state_deck(team, to_deck, false)
				_seed_state_deck(team, to_extra, true)


## The engine's "extra deck monster" rule (field.cpp add_card +
## get_extra_deck_types): fusion / synchro / xyz / link monsters (the
## explicit TYPE_FUSION allowance covers fusion SPELL cards too).
## Cards missing from the cdb (type 0) are NEVER extra-deck material.
func _engine_lists_in_extra(code: int) -> bool:
				var data: Dictionary = CardDatabase.get_card(code)
				var card_type := int(data.get("type", 0))
				if (card_type & (C.TYPE_FUSION | C.TYPE_SYNCHRO | C.TYPE_XYZ | C.TYPE_LINK)) != 0:
								return true
				return false


## SHUFFLE + MIRROR: the core does NOT shuffle a fed deck (verified at
## the C level), so the CLIENT shuffles the ydk order and feeds/mirrors
## the SAME order. The core's deck-list semantics: back = top = next
## draw; feeding seq 0..N produces the list [S1, S0, S2, ...], so the
## first two cards are swapped ON THE FEED to make the engine's list
## equal the mirror exactly (verified: draws pop the mirror's back in
## order, so the deck top - the next draws - is known to the client).
func _shuffled(codes: Array, no_shuffle: bool) -> Array:
				var out: Array = codes.duplicate()
				if no_shuffle or out.size() < 2:
								return out
				for i in range(out.size() - 1, 0, -1):
								var j := randi() % (i + 1)
								var tmp: int = out[i]
								out[i] = out[j]
								out[j] = tmp
				return out


## Pushes one (already shuffled) deck list into the engine as the given
## team's duelist (duelist 1 only lands for tag duels). `to_extra` feeds
## the extra deck (no first-two swap there - the piles render from the
## mirror, the exact extra order is cosmetic).
func _feed_deck(team: int, duelist: int, codes: Array, to_extra: bool) -> void:
				if codes.is_empty():
								return
				if not to_extra and codes.size() >= 2:
								# first-two swap so the engine's internal list == the mirror
								var swapped: Array = codes.duplicate()
								swapped[0] = codes[1]
								swapped[1] = codes[0]
								codes = swapped
				var seq := 0
				for code in codes:
								view.duel.new_card(team, duelist, int(code), team,
																C.LOCATION_EXTRA if to_extra else C.LOCATION_DECK, seq,
																C.POS_FACEDOWN_DEFENSE if to_extra else C.POS_FACEDOWN_ATTACK)
								seq += 1


## Mirrors the team's ACTIVE deck (duelist 0's) into the state so the
## board renders before the first prompt - the SAME order the engine
## holds (post client-shuffle), so the deck top (the next draws) is
## known to the client (thumbnail prefetch).
func _seed_state_deck(team: int, codes: Array, to_extra: bool) -> void:
				for code in codes:
								view.state.seed_deck_card(team, int(code), to_extra)



## Feeds the engine's card database with EVERY deck's cards (single
## feeds one, self two, tag two) - plus alias targets + every token.
## Cards UNKNOWN to the loaded cdb are collected and reported (they
## still feed with type 0: they render / act as spell cards, get no
## scripts, and extra-section entries redirect into the main deck - the
## user should know WHY their cards behave that way).
func _feed_card_database(decks: Array) -> void:
				var codes: Array[int] = []
				var seen := {}
				for deck in decks:
								for key in ["main", "extra"]:
												for code in deck[key]:
																if not seen.has(int(code)):
																				seen[int(code)] = true
																				codes.append(int(code))
				var arrays := CardDatabase.get_ocg_feed_arrays_for(codes)
				view.duel.feed_cards_batch(
								arrays["codes"], arrays["aliases"], arrays["types"], arrays["levels"],
								arrays["attributes"], arrays["races"], arrays["attacks"],
								arrays["defenses"], arrays["setcodes"]
				)
				var unknown: Array[int] = []
				for code in codes:
								if not CardDatabase.has_card(code):
												unknown.append(code)
				if not unknown.is_empty():
								var names: Array[String] = []
								for code in unknown:
												names.append("%d" % code)
								var note := "%d card(s) unknown to the card database (%s) - " \
																% [unknown.size(), ", ".join(names)] \
																+ "they play without effects and render as spell cards. " \
																+ "ROUND 32: this is usually a PASSCODE mismatch (an art / " \
																+ "texture file code or an old passcode instead of the card's " \
																+ "cdb passcode) or a card newer than the cdb - update the cdb " \
																+ "files (drop a newer cards.cdb into user://cdb) and check the " \
																+ "deck's codes against the card database."
								push_warning("[duel] " + note)
								view.status_text.emit(note)
								if view.debug != null:
												view.debug.record("note", "UNKNOWN CARDS (type 0 in the engine)", {
																				"codes": unknown,
																				"hint": "passcode mismatch or cdb out of date - see status line",
												})


func _script_roots() -> PackedStringArray:
				var roots := PackedStringArray()
				for path in ["res://script", "user://script"]:
								if DirAccess.dir_exists_absolute(path):
												roots.append(ProjectSettings.globalize_path(path))
				return roots
