# popup/modes.gd
# The MODE MANAGEMENT module of the duel popup (split out of
# duel_popup.gd, ZERO behavior change): the mode switch (content
# reset, slot routing, chrome + placement family), the question-chrome
# reset, the content clearing, the scroll / strip / list slot routing,
# the sub-panel visibility refresh, the note box, the related-card
# title chip and the debug message-type tag. All state lives on the
# DuelPopup view - the module only carries behavior; cross-module and
# root calls route through the view's delegators.
class_name PopupModes
extends RefCounted

var view: DuelPopup


func _init(v: DuelPopup) -> void:
				view = v


# ============================================================
# MODE MANAGEMENT
# ============================================================

## Switches the popup's mode: resets the content, routes the
## scroll-vs-buttons content slot, the footer / pass / chevron chrome
## and the placement family. `top` = the question prompts (the old
## prompt bar's CENTER_TOP slot); otherwise the card-list placement
## (near the anchor / centered, never over the acting hand band).
func _set_mode(new_mode: DuelPopup.Mode, top: bool) -> void:
				view._bar_mode = false
				view._bar_base_title = ""
				_clear_content()
				_reset_question_chrome()
				# ROUND 53: the scroll's size overrides (the OPTION vbox min) die with
				# the mode too - every mode starts from the NEUTRAL chrome.
				# (ROUND 52 regression fix: this reset used to also assign
				# `custom_maximum_size`, a property ScrollContainer DOES NOT
				# HAVE - the runtime error "Invalid assignment of property or
				# key 'custom_maximum_size' ... on a base object of type
				# 'ScrollContainer'" aborted every mode switch. The
				# minimum-size reset alone is the whole neutral chrome.)
				if view._scroll != null:
								view._scroll.custom_minimum_size = Vector2(0, 0)
								view._scroll.size_flags_horizontal = Control.SIZE_FILL
				if view._list != null:
								view._list.alignment = BoxContainer.ALIGNMENT_BEGIN
								view._list.custom_minimum_size = Vector2(0, 0)
								view._list.size_flags_horizontal = Control.SIZE_FILL
				# ROUND 48: the bar-kind flags (unselect bar) die with the mode
				view._reset_bar_kinds()
				view.mode = new_mode
				view.mode_name = str(view.Mode.keys()[new_mode]).replace("MODE_", "")
				view._top_anchored = top
				view._select_mode = new_mode == view.Mode.MODE_SELECT
				view._activate_mode = new_mode == view.Mode.MODE_ACTIVATE
				view._unselect_mode = new_mode == view.Mode.MODE_UNSELECT
				view._chain_pick = -1
				view._activated_index = -1
				view._selected.clear()
				view._holders.clear()
				view._activate_entries = []
				view._content_visible = true
				view._uncollapse()
				# the content slot: the scroll carries the card strip / list;
				# the buttons row carries the question prompts
				_use_scroll(not top)
				# question modes are click-through (the cards under the bar stay
				# clickable); card-list modes own their rect
				view.mouse_filter = Control.MOUSE_FILTER_IGNORE if top \
												else Control.MOUSE_FILTER_STOP
				view._chevron.visible = view.allow_collapse

				# ROUND 47: refresh the sub-panel chrome RIGHT AT the mode switch -
				# the bar chrome must die even when the open_* function itself
				# never calls _refresh_sub_panels (show_yes_no / show_buttons)
				_refresh_sub_panels()


func _reset_question_chrome() -> void:
				view._confirm_btn.text = "Confirm"
				view._confirm_btn.disabled = true
				view._confirm_btn.visible = true
				view._cancel_btn.visible = false
				view._footer_visible = false
				view._pass_visible = false
				view._note_visible = false
				view._note.text = ""


## Clears EVERYTHING both content slots can hold (the strip, the list,
## the buttons row, the question-mode art rows) - the round-44
## "stuck thumbnail" leak.
func _clear_content() -> void:
				# ROUND 47: the title chip dies with the content (never leaks into
				# the next prompt - the round-44 stuck-thumbnail lesson)
				if view._title_chip != null and is_instance_valid(view._title_chip):
								view._title_chip.queue_free()
								view._title_chip = null
				if view._row != null:
								for child in view._row.get_children():
												child.queue_free()
				if view._list != null:
								for child in view._list.get_children():
												child.queue_free()
				if view._actions != null:
								for child in view._actions.get_children():
												child.queue_free()
				for art_row in view._art_rows:
								if is_instance_valid(art_row):
												(art_row as Node).queue_free()
				view._art_rows.clear()


## Attaches exactly ONE content slot to the box (the other is
## detached - a container's children list stays deterministic, the
## round-43 "chains list rendered empty" bug).
func _use_scroll(on: bool) -> void:
				if view._box == null or view._scroll == null or view._actions == null:
								return
				var attach: Node = view._scroll if on else view._actions
				var detach: Node = view._actions if on else view._scroll
				if attach.get_parent() != view._box:
								if attach.get_parent() != null:
												attach.get_parent().remove_child(attach)
								view._box.add_child(attach)
								# keep the canonical order: content right after the
								# collapse bar
								view._box.move_child(attach, 2)
				if detach.get_parent() == view._box:
								view._box.remove_child(detach)
				attach.visible = true
				detach.visible = false


## Strips (row) vs lists inside the scroll: the scroll holds EXACTLY
## ONE content container at a time.
func _use_strip(strip_on: bool) -> void:
				if view._scroll == null or view._row == null or view._list == null:
								return
				var attach: Node = view._row if strip_on else view._list
				var detach: Node = view._list if strip_on else view._row
				if attach.get_parent() != view._scroll:
								if attach.get_parent() != null:
												attach.get_parent().remove_child(attach)
								view._scroll.add_child(attach)
				if detach.get_parent() == view._scroll:
								view._scroll.remove_child(detach)
				attach.visible = true
				detach.visible = false
				if strip_on:
								view._scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
								view._scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
				else:
								view._scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
								view._scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO


## Refreshes the visibility of every sub-panel from the live state
## (called after a mode switch AND after expanding a collapsed popup -
## the old expand branch never restored the content, which was the
## "uncollapsed popup hides all card thumbnails and confirmation
## button" bug).
func _refresh_sub_panels() -> void:
				if view._collapsed:
								return
				# ROUND 47: the PLACE BAR chrome - one row, no header / scroll /
				# footer / chevron (the bar is its own whole popup)
				if view._bar_mode:
								view._box.get_child(0).visible = false   # header
								view._scroll.visible = false
								view._actions.visible = false
								view._note_box.visible = false
								view._footer.visible = false
								view._pass_button.visible = false
								view._chevron.visible = false
								view._bar_row.visible = true
								return
				view._box.get_child(0).visible = true    # header
				view._bar_row.visible = false
				# ROUND 52: the content slot's visibility follows the ATTACHMENT
				# (whichever of the scroll / the buttons row _use_scroll last
				# attached to the box), never the top-anchored flag alone - the
				# OPTION vbox is a QUESTION prompt rendered through the SCROLL
				# (the old `not _top_anchored` kept it hidden after the mode
				# switch). A detached slot is simply not shown.
				view._scroll.visible = view._scroll.get_parent() == view._box \
												and view._content_visible
				view._actions.visible = view._actions.get_parent() == view._box
				view._note_box.visible = view._note_visible and not view._note.text.is_empty()
				view._footer.visible = view._footer_visible
				view._pass_button.visible = view._pass_visible
				view._chevron.visible = view.allow_collapse
				# ROUND 47: every question-mode art row (the yes/no effect card)
				# is visible again on expand - the collapse hid ALL thumbnails
				for art_row in view._art_rows:
								if art_row != null and is_instance_valid(art_row):
												(art_row as Control).visible = true
				if view._title_chip != null and is_instance_valid(view._title_chip):
								view._title_chip.visible = true


func _set_note(note: String) -> void:
				if note.is_empty():
								view._note_visible = false
				else:
								view._note.text = note
								view._note_visible = true
				if not view._collapsed:
								view._note_box.visible = view._note_visible


## ROUND 47: the small RELATED-CARD chip beside the title - a compact
## 40x58 thumbnail INSIDE the header, LEFT of the title. OPTION and
## SELECT prompts set it to the acting card (the card the question /
## selection effect came from); every other popup passes null and gets
## no chip. Mouse-transparent (hover keeps reaching the title / buttons).
func set_title_art(tex: Texture2D) -> void:
				if view._title_chip != null and is_instance_valid(view._title_chip):
								view._title_chip.queue_free()
								view._title_chip = null
				if tex == null or view._title == null or view._title.get_parent() == null:
								return
				view._title_chip = TextureRect.new()
				view._title_chip.texture = tex
				view._title_chip.custom_minimum_size = Vector2(40, 58)
				view._title_chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				view._title_chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				view._title_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				view._title_chip.tooltip_text = "The card this prompt is about"
				var header: Control = view._title.get_parent()
				header.add_child(view._title_chip)
				header.move_child(view._title_chip, 0)
				view._title_chip.visible = not view._collapsed


## ROUND 45: names the OCG API message this popup answers (shown by the
## duel scene's bottom-corner debug circle on hover).
func set_message_type(text: String) -> void:
				view.message_type = text
