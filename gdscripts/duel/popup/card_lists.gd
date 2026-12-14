# popup/card_lists.gd
# The CARD-LIST MODES module of the duel popup (split out of
# duel_popup.gd, ZERO behavior change - the old response-popup flows):
# the CHAINS thumbnail strip, the SELECT card strip, the pile
# ACTIVATION pick, the UNSELECT release pick and its compact bar, the
# open / close state queries, and the late-thumbnail art swap. All
# state lives on the DuelPopup view - the module only carries
# behavior; cross-module and root calls route through the view's
# delegators.
class_name PopupCardLists
extends RefCounted

var view: DuelPopup


func _init(v: DuelPopup) -> void:
				view = v


# ============================================================
# CARD-LIST MODES (the old response-popup flows)
# ============================================================

## MSG_SELECT_CHAIN: the VERTICAL effect list - one row per
## activatable card (thumbnail left, name + location right). Click a
## row to SELECT it (gold frame + PICKED mark), then Confirm (or click
## the picked row again / press Enter) activates it; Pass stays in the
## header unless the activation is forced (the core rejects -1 then).
func open_chains(chains: Array, forced: bool, side_names: Dictionary,
								title := "", anchor := Vector2.ZERO, hand_band := Rect2(),
								title_art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_CHAINS, false)
				# ROUND 49: the chains list is a HORIZONTAL THUMBNAIL STRIP now -
				# ONLY the card thumbnails (the round-48 vertical rows carried a
				# name title + subtitle beside each thumbnail; the owner: "should
				# be only card's thumbnail, shouldnot be name title nor subtitle
				# beside it, so should be only at least one centered card
				# thumbnail, in hbox that in horizontal scroll in case numbe of
				# thumbnails exceed the width of the popup"). The strip centers
				# its thumbnails and scrolls horizontally past the popup width -
				# the exact SELECT-strip behavior.
				view._use_strip(true)
				view._chain_pick = -1
				# ROUND 45: an EMPTY chains list hides the whole picking section
				# (the scroll strip AND the confirm footer) - there is nothing to
				# pick, so the popup reads as a plain "may respond" window with
				# its Pass button (the user's "if doesnt actually have effect or
				# card to activate, should be section of picking card(s) be
				# hiddin where currently makes player confused"). Pass stays
				# available even when forced - with no pickable effect it is the
				# only sane answer.
				view._content_visible = not chains.is_empty()
				view._footer_visible = view._content_visible
				view._cancel_btn.visible = false
				view._pass_visible = not forced or not view._content_visible
				view.set_title_art(title_art)
				view._title.text = title if title != "" else "A card can be activated in response"
				if chains.is_empty():
								view._set_note("No cards or effects to activate" if not forced \
																else "No activatable effect - pass")
				else:
								view._set_note("This activation is forced - pick a card" if forced else "")
				view._count_lbl.text = "Forced - pick an effect, then Confirm" if forced \
												else "Pick an effect, then Confirm"
				for i in chains.size():
								# ROUND 49: the plain STRIP entry - art + state badges +
								# location strip + gold pick frame, nothing else. The
								# click routes to _pick_chain through _make_entry's
								# chains branch (a pick SELECTS, a second pick activates).
								var entry := view._make_entry(i, chains[i], side_names)
								view._row.add_child(entry)
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## MSG_SELECT_CARD / TRIBUTE / SUM: the horizontal card strip - every
## selectable card as a thumbnail (pile cards included), click to
## toggle the pick (min / max / cancelable respected), Confirm sends.
## ROUND 53: the CANONICAL layout again (the round-51/52 one-row strip
## BAR is retired): the popup carries its OWN TITLE in the header, the
## full-size 132x192 thumbnails in the scroll strip - the SAME size
## every other popup's thumbnails use - and the running count + Cancel
## + Confirm in the FOOTER AT THE BOTTOM, never beside the thumbnails
## (the owner: "its card thumbnails same size in other popups, and
## confirmation button should be bottom of this popup not beside the
## card thumbnails selection box, and lost its own title").
func open_select(cards: Array, min_n: int, max_n: int, cancelable: bool,
				side_names: Dictionary, title := "",
				anchor := Vector2.ZERO, hand_band := Rect2(), note := "",
				title_art: Texture2D = null) -> void:
		view._set_mode(view.Mode.MODE_SELECT, false)
		view._use_strip(true)
		view._sel_min = maxi(1, min_n)
		view._sel_max = maxi(view._sel_min, max_n)
		view.set_title_art(title_art)
		view._title.text = title if title != "" else "Select cards"
		# the count + Cancel + Confirm sit in the FOOTER, at the
		# BOTTOM of the popup (the canonical pick chrome)
		view._footer_visible = true
		view._cancel_btn.visible = cancelable
		view._set_note(note)
		for i in cards.size():
				var holder := view._make_entry(i, cards[i], side_names)
				view._row.add_child(holder)
		view._refresh_select_chrome()
		view._refresh_sub_panels()
		view.visible = true
		view._appear()
		view._apply_placement()


## The pile activation pick (from a pile's context menu): ONE PICK IS
## THE ANSWER - clicking a thumbnail confirms the activation
## immediately. `entries` carry the index into the live prompt's
## chains list under `chain_index` - that is what the answer emits.
func open_activation_pick(entries: Array, title := "", note := "",
								title_art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_ACTIVATE, false)
				view._use_strip(true)
				view._activate_entries = entries
				view.set_title_art(title_art)
				view._title.text = title if title != "" else "Activate a card"
				view._footer_visible = true
				view._cancel_btn.visible = true
				view._set_note(note)
				for i in entries.size():
								var holder := view._make_entry(i, entries[i], {})
								view._row.add_child(holder)
				view._refresh_activate_chrome()
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## MSG_SELECT_UNSELECT_CARD (the multi-round release selection: ritual
## tributes etc.): one thumbnail per selectable OR already-picked
## card; clicking ANY thumbnail answers that round immediately. The
## Finish button appears when the core would accept ending it.
func open_unselect_pick(entries: Array, min_n: int, max_n: int,
								can_finish: bool, title := "", note := "",
								title_art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_UNSELECT, false)
				view._use_strip(true)
				view.set_title_art(title_art)
				view._title.text = title if title != "" else "Select cards to tribute / release"
				view._footer_visible = true
				view._confirm_btn.text = "Finish"
				view._confirm_btn.visible = can_finish
				view._confirm_btn.disabled = false
				view._cancel_btn.visible = false
				var picked_n := 0
				for e in entries:
								if bool((e as Dictionary).get("picked", false)):
												picked_n += 1
				view._count_lbl.text = "%d picked - %s" % [picked_n,
												("need %d, up to %d" % [min_n, max_n]) if min_n > 0 else ("up to %d" % max_n)]
				view._set_note(note)
				for i in entries.size():
								var holder := view._make_entry(i, entries[i], {})
								view._row.add_child(holder)
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## ROUND 57: the unselect bar carries the related effect-card thumbnail
## too, with the TRIMMABLE title / message (hover shows the full text).
## ROUND 58: the width-cap fitter is RETIRED (the tscn's expand flags
## + minimum floors and the expanded-width placement own the sizing).
func show_unselect_bar(text: String, picked: int, min_n: int, max_n: int,
								note := "", title_art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_PICK_STATUS, true)
				view._bar_mode = true
				view._unselect_bar_mode = true
				view._unselect_bar_base = text
				view._unselect_min = min_n
				view._unselect_max = max_n
				if title_art != null and view._bar_art != null:
						view._bar_art.texture = title_art
						view._bar_art.visible = true
				else:
						view._bar_art.visible = false
				view._bar_confirm.text = "Finish"
				view._bar_title.text = "%s  (%d picked - need %d, up to %d)" % [text, picked, min_n, max_n]
				view._bar_title.tooltip_text = text
				view._bar_msg.text = note
				view._bar_msg.tooltip_text = note
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## ROUND 48: the unselect BAR's live count (a board pick / un-pick
## landed).
func update_unselect_bar(picked: int) -> void:
				if not view._unselect_bar_mode:
								return
				view._bar_title.text = "%s  (%d picked - need %d, up to %d)" % [
												view._unselect_bar_base, picked, view._unselect_min, view._unselect_max]
				view._bar_confirm.disabled = picked < view._unselect_min
				# ROUND 54: the count text changes the bar's width - re-place so an
				# open bar stays centered over the phase console's strip
				view._apply_placement()


## ROUND 48: the bar is a different popup each open - reset the mode
## flag with the content (set in _set_mode via _clear_content would be
## too early; the open_* functions own their flags).
func _reset_bar_kinds() -> void:
				view._unselect_bar_mode = false


func is_open() -> bool:
				return view.visible


func activated_index() -> int:
				return view._activated_index


func _close() -> void:
				view.visible = false
				view._chain_pick = -1
				view.message_type = ""
				view.card_inspected.emit(0)


## ROUND 47: a thumbnail's art landed from the loader's worker thread -
## swap it onto every entry that still shows a cover for that code (the
## strip and the chains list entries; the pile viewer owns its own).
## Covers (missing art) never swap.
func _on_small_thumb(code: int, tex: Texture2D) -> void:
				if tex == null or tex == CardThumbnailLoader.DEFAULT_TEXTURE:
								return
				if not view.is_visible_in_tree():
								return
				for child in view._row.get_children():
								_apply_late_thumb(child, code, tex)
				for child in view._list.get_children():
								_apply_late_thumb(child, code, tex)


func _apply_late_thumb(root: Control, code: int, tex: Texture2D) -> void:
				for rect in root.find_children("*", "TextureRect", true, false):
								if rect.has_meta("code") and int(rect.get_meta("code")) == code:
												rect.texture = tex
