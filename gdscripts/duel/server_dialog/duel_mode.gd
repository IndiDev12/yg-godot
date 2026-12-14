# server_dialog/duel_mode.gd
# DECK LIST + DUEL MODE, split from server_settings_dialog.gd in R50.
# The R50 module map planned a separate deck_list.gd, but that section
# alone landed at ~69 lines - under the ~80-line tiny-module threshold -
# so it is merged into this neighbor: both halves manage the deck
# dropdowns and _update_start_availability ties them together through
# the puzzle mode. All widgets / state stay on the root
# ServerSettingsDialog - this module reaches them only through `view`
# (the root keeps one-line delegators under the original method names).

class_name ServerDialogDuelMode
extends RefCounted

# the owning dialog, referenced ONLY through its global class_name
# (never preloaded - a module must not create a preload cycle with the
# root script)
var view: ServerSettingsDialog


func _init(v: ServerSettingsDialog) -> void:
		view = v


# ============================================================
# DECK LIST
# ============================================================

## Rebuilds the deck dropdown from the deck folder. Keeps the current
## pick (by name), then the saved pick, then falls back to the first
## deck. An empty folder shows "No decks found" and disables Start.
func _refresh_deck_list() -> void:
		if view._deck_option == null:
				return
		var keep := _selected_deck_name()
		view._deck_option.clear()
		view._deck_paths.clear()
		var listing := YdkParser.list_decks()
		for i in listing.names.size():
				view._deck_option.add_item(listing.names[i])
				view._deck_paths.append(listing.paths[i])
		if view._deck_option.item_count == 0:
				view._deck_option.add_item(view.NO_DECKS_TEXT)
				view._deck_option.set_item_disabled(0, true)
				view._deck_option.select(0)
		else:
				var want := keep if keep != "" else str(AppSettings.get_setting(view.KEY_DECK_NAME, ""))
				var idx := 0
				for i in view._deck_option.item_count:
						if view._deck_option.get_item_text(i) == want:
								idx = i
								break
				view._deck_option.select(idx)
		_update_start_availability()


func _selected_deck_name() -> String:
		if view._deck_option == null or view._deck_option.selected < 0 \
						or view._deck_option.selected >= view._deck_paths.size():
				return ""
		return view._deck_option.get_item_text(view._deck_option.selected)


## Without a deck there is nothing to duel with: Start Duel is disabled
## and its tooltip explains why. The PUZZLE mode is the exception - it
## brings its own pre-set field, no deck file needed.
func _update_start_availability() -> void:
		if view._start_button == null:
				return
		var has_deck := _selected_deck_name() != ""
		var is_puzzle := view._mode_option != null and view._mode_option.selected >= 0 \
						and str(view._mode_option.get_item_metadata(view._mode_option.selected)) == view.C.MODE_PUZZLE
		view._start_button.disabled = not has_deck and not is_puzzle
		view._start_button.tooltip_text = "Begin the duel with these settings" \
						if has_deck or is_puzzle else view.NO_DECKS_TOOLTIP


# ============================================================
# DUEL MODE
# ============================================================

## Mode-specific note under the rules, plus the second-deck row (tag:
## the partner's deck, self: the OPPONENT side's deck). Called from
## refresh_state (with the persisted pick) and from the OptionButton
## signal (index of the new pick).
func _on_mode_selected(index: int) -> void:
		if view._mode_option == null or index < 0 or index >= view._mode_option.item_count:
				return
		var mode := str(view._mode_option.get_item_metadata(index))
		view._partner_deck_row.visible = mode == view.C.MODE_TAG or mode == view.C.MODE_SELF
		match mode:
				view.C.MODE_TAG:
						view._partner_deck_caption.text = "Partner deck"
						view._partner_deck_option.tooltip_text = "The tag partner's deck - " \
										+ "both tag teams' second duelists play it"
						view._mode_note.text = "Tag duel: your team of two " \
										+ "(you + a partner) against another team - " \
										+ "each team shares one field and life points, " \
										+ "and the duelists swap decks every time " \
										+ "their team's turn comes. You play BOTH " \
										+ "sides of your own team."
						_sync_second_deck(view.KEY_PARTNER_DECK)
				view.C.MODE_SELF:
						view._partner_deck_caption.text = "Opponent deck"
						view._partner_deck_option.tooltip_text = "The deck your other " \
										+ "self plays - pick a different deck so each " \
										+ "side duels with its own strategy"
						view._mode_note.text = "Self duel: you play BOTH sides " \
										+ "yourself - every decision is yours and the " \
										+ "view switches to whoever's turn it is. Pick " \
										+ "the opponent deck so each side plays its " \
										+ "own strategy (defaults to the same deck)."
						_sync_second_deck(view.KEY_OPPONENT_DECK)
				view.C.MODE_PUZZLE:
						view._mode_note.text = "Puzzle: a PRE-SET duel field " \
										+ "(EDOPro puzzle style) - your side " \
										+ "starts mid-duel with monsters on " \
										+ "the field, a stacked hand, a FULL " \
										+ "extra deck and a 30-card " \
										+ "graveyard. No deck file needed."
				_:
						view._mode_note.text = "Single duel: the classic 1 vs 1 " \
										+ "against the practice partner."
		_update_start_availability()


## Rebuilds the second-deck dropdown (same deck folder, used by BOTH the
## tag partner and the self-mode opponent side). The pick itself is
## re-synced per mode by _sync_second_deck after this.
func _refresh_partner_deck_list() -> void:
		if view._partner_deck_option == null:
				return
		view._partner_deck_option.clear()
		view._partner_deck_paths.clear()
		var listing := YdkParser.list_decks()
		for i in listing.names.size():
				view._partner_deck_option.add_item(listing.names[i])
				view._partner_deck_paths.append(listing.paths[i])
		if view._partner_deck_option.item_count == 0:
				view._partner_deck_option.add_item(view.NO_DECKS_TEXT)
				view._partner_deck_option.set_item_disabled(0, true)
				view._partner_deck_option.select(0)


## Re-picks the second-deck dropdown for one mode's saved key (tag:
## partner deck, self: opponent deck): the session pick, else the saved
## pick, else the same deck as the main pick, else the first deck.
func _sync_second_deck(key: String) -> void:
		if view._partner_deck_option == null or view._partner_deck_option.item_count == 0:
				return
		var want := str(view._second_deck_picks.get(key, ""))
		if want == "" or want == view.NO_DECKS_TEXT:
				want = str(AppSettings.get_setting(key, ""))
		if want == "":
				# default: the same deck as the main pick
				want = _selected_deck_name()
		var idx := 0
		for i in view._partner_deck_option.item_count:
				if view._partner_deck_option.get_item_text(i) == want:
						idx = i
						break
		view._partner_deck_option.select(idx)


## Remembers an interactive second-deck pick for the current mode's key.
func _on_second_deck_selected(_index: int) -> void:
		if view._mode_option == null or view._mode_option.selected < 0:
				return
		var mode := str(view._mode_option.get_item_metadata(view._mode_option.selected))
		var key := view.KEY_PARTNER_DECK if mode == view.C.MODE_TAG else view.KEY_OPPONENT_DECK
		view._second_deck_picks[key] = _selected_deck_name_of(view._partner_deck_option, view._partner_deck_paths)


## Current text of one deck dropdown ("" while unset/disabled).
func _selected_deck_name_of(option: OptionButton, paths: Array) -> String:
		if option.selected < 0 or option.selected >= paths.size():
				return ""
		return option.get_item_text(option.selected)
