# popup/questions.gd
# The QUESTION MODES module of the duel popup (split out of
# duel_popup.gd, ZERO behavior change - the old prompt-bar flows):
# the text / yes-no / option-buttons prompts, the PLACE bar, the
# multi-pick status line, the informational notice, and the
# question-mode widgets (the art rows, thumbnail / text buttons and
# plain actions). All state lives on the DuelPopup view - the module
# only carries behavior; cross-module and root calls route through
# the view's delegators.
class_name PopupQuestions
extends RefCounted

var view: DuelPopup


func _init(v: DuelPopup) -> void:
				view = v


# ============================================================
# QUESTION MODES (the old prompt-bar flows)
# ============================================================

func show_text(text: String, note := "") -> void:
				view._set_mode(view.Mode.MODE_TEXT, true)
				view._title.text = text
				view._set_note(note)
				view.visible = true
				view._appear()
				view._apply_placement()


## ROUND 48: the yes/no prompts are TIGHT - the effect card renders as
## the small 40x58 title chip instead of the big 132x192 ART ROW (the
## owner: "popup expanded in height, should be tightened where its
## contents only determine the popup height" - the art row alone was
## 192px of a 327px popup). Same for the OPTION art (show_buttons).
func show_yes_no(text: String, note := "", art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_YESNO, true)
				view._title.text = text
				view.set_title_art(art)
				_add_action("Yes", func() -> void:
								view.yes_no_picked.emit(true)
								view.made_choice.emit()
				)
				_add_action("No", func() -> void:
								view.yes_no_picked.emit(false)
								view.made_choice.emit()
				)
				view._set_note(note)
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## Entries may carry a "texture" (+ optional "rotated" flag already
## baked into it by the caller) - such entries render as THUMBNAIL
## buttons (the monster position prompt shows the SAME card as
## face-up attack / defense-rotated / set-cover thumbnails); plain
## entries render as text buttons.
func show_buttons(text: String, buttons: Array, note := "",
								art: Texture2D = null) -> void:
				# ROUND 51/52: OPTION prompts with TEXT buttons render as a VBOX of
				# buttons in a VERTICAL SCROLL, CENTERED in the view ("option
				# buttons in vbox in vertical scroll, center vertically by
				# default") - the old HBox row ran wide and read as one long
				# line of options. THUMBNAIL buttons (the position prompt's
				# face-up / defense / set images) keep the horizontal row: the
				# image IS the option there.
				var has_tex := false
				for b in buttons:
								if b.get("texture", null) != null:
												has_tex = true
												break
				if not has_tex:
								view._set_mode(view.Mode.MODE_OPTION, false)
								view._use_scroll(true)
								view._use_strip(false)
								view._list.alignment = BoxContainer.ALIGNMENT_CENTER
								view._list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
								view._title.text = text
								view.set_title_art(art)
								for b in buttons:
												_add_option_button(b)
								# ROUND 52: the popup hugs the button column up to a cap -
								# past it the list scrolls vertically (the buttons stay
								# centered in the viewport when they fit). A sane MIN
								# WIDTH keeps short option labels from collapsing the
								# popup into a sliver.
								var need_h := view._list.get_combined_minimum_size().y
								view._scroll.custom_minimum_size = Vector2(
																300.0, clampf(need_h + 6.0, 92.0, 248.0))
								view._set_note(note)
								view._refresh_sub_panels()
								view.visible = true
								view._appear()
								view._apply_placement()
								return
				view._set_mode(view.Mode.MODE_OPTION, true)
				view._title.text = text
				view.set_title_art(art)
				for b in buttons:
								var tex: Texture2D = b.get("texture", null)
								if tex != null:
												_add_thumbnail_button(b, tex)
								else:
												_add_text_button(b)
				view._set_note(note)
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## ROUND 47: MSG_SELECT_PLACE / DISFIELD - the centered BAR design: the
## title and the embedded message box on ONE side, the CONFIRM button
## right of them (a compact one-line bar, never a tall panel).
## ROUND 57: the bar carries the small related effect-card thumbnail
## when the prompt came from a card of effect (title_art), and the
## title / message are TRIMMABLE with the full text on hover.
## ROUND 58: the width caps are RETIRED - the bar is EXPANDED-WIDTH
## (popup/layout.gd) and the labels EXPAND-FILL it with stretch
## ratios + minimum floors from the tscn, so they always render (the
## round-57 caps on clip-text labels left them at ~zero width:
## "picking field popup title and sub title invisible").
func show_place_bar(text: String, note := "", total := 1,
								title_art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_PICK_STATUS, true)
				view._bar_mode = true
				view._bar_base_title = text
				view._place_picked = 0
				view._place_total = maxi(1, total)
				if title_art != null and view._bar_art != null:
						view._bar_art.texture = title_art
						view._bar_art.visible = true
				else:
						view._bar_art.visible = false
				view._bar_confirm.text = "Confirm"
				view._bar_title.text = text
				view._bar_title.tooltip_text = text
				view._bar_msg.text = note
				view._bar_msg.tooltip_text = note
				view._bar_confirm.disabled = view._place_picked < view._place_total
				view._bar_cancel.visible = false
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


## ROUND 57: the place BAR's running count (a zone was clicked on the
## board) - the confirm button wakes exactly at the asked total.
func update_place_count(picked: int, total: int) -> void:
				if not view._bar_mode:
								return
				view._place_picked = picked
				view._place_total = maxi(1, total)
				view._bar_title.text = "%s  (%d/%d)" % [view._bar_base_title, view._place_picked, view._place_total]
				view._bar_confirm.disabled = view._place_picked < view._place_total
				# ROUND 54: the count text changes the bar's width - re-place so an
				# open bar stays centered over the phase console's strip
				view._apply_placement()


## Multi-pick status ("Select 2 cards") - the attack-target pick and the
## field-card selection bars. ROUND 57: the SAME THIN BAR layout as the
## zone-picking bar (the owner: "still popups of selection for attack and
## card selection on field need to be same layout where should be only
## one level of container of hbox"): ONE flat HBox - the small related
## effect-card thumbnail when the selection came from a card of effect,
## then the TRIMMABLE title, then the TRIMMABLE sub-title (hovering
## either shows the full text as a tooltip), then the Cancel and Confirm
## buttons. The bar overlays the projected phase-console strip and
## follows it on view-dimension changes (the MODE_PICK_STATUS family).
func show_pick_status(text: String, count: int, min_count: int,
								cancelable: bool, note := "", title_art: Texture2D = null) -> void:
				view._set_mode(view.Mode.MODE_PICK_STATUS, true)
				view._bar_mode = true
				var title := "%s  (%d/%d)" % [text, count, min_count]
				if title_art != null and view._bar_art != null:
						view._bar_art.texture = title_art
						view._bar_art.visible = true
				else:
						view._bar_art.visible = false
				view._bar_title.text = title
				view._bar_title.tooltip_text = text
				view._bar_msg.text = note
				view._bar_msg.tooltip_text = note
				view._bar_confirm.text = "Confirm"
				view._bar_confirm.disabled = count < min_count
				view._bar_cancel.visible = cancelable
				view._bar_cancel.disabled = false
				view._refresh_sub_panels()
				# no _appear() here: this bar RE-OPENS on every pick click
				# (the count updates) - a fade per click would flicker
				view.visible = true
				view._apply_placement()


## ROUND 48: a purely informational notice - ONE button, NO engine
## answer. The hand-reveal flow uses it ("cards are revealed - take a
## look", OK flips them back); anything that must not feed a response
## back into the core goes through here.
func show_notice(text: String, note := "", button := "OK") -> void:
				view._set_mode(view.Mode.MODE_TEXT, true)
				view._title.text = text
				_add_action(button, func() -> void:
								view.notice_confirmed.emit()
								view._close()
				)
				view._set_note(note)
				view._refresh_sub_panels()
				view.visible = true
				view._appear()
				view._apply_placement()


func hide_panel() -> void:
				view._close()


## The art row above the question (the yes/no effect prompt's card) -
## TRACKED and freed with every reset (the old prompt bar leaked it:
## the round-44 "stuck thumbnail in any popup after" bug).
func _add_art_row(art: Texture2D) -> void:
				var holder := VBoxContainer.new()
				holder.alignment = BoxContainer.ALIGNMENT_CENTER
				holder.add_theme_constant_override("separation", 2)
				var rect := TextureRect.new()
				rect.texture = art
				rect.custom_minimum_size = Vector2(view.ART_W, view.ART_H)
				rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				holder.add_child(rect)
				var row := HBoxContainer.new()
				row.alignment = BoxContainer.ALIGNMENT_CENTER
				row.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row.add_child(holder)
				view._box.add_child(row)
				# canonical order: the art row sits right after the collapse
				# bar (before the content slot)
				view._box.move_child(row, 2)
				view._art_rows.append(row)


func _add_thumbnail_button(b: Dictionary, tex: Texture2D) -> void:
				var holder := VBoxContainer.new()
				holder.add_theme_constant_override("separation", 2)
				holder.alignment = BoxContainer.ALIGNMENT_CENTER
				var btn := TextureButton.new()
				var rotated := bool(b.get("rotated", false))
				var w := view.ART_W if not rotated else view.ART_H
				var h := view.ART_H if not rotated else view.ART_W
				btn.custom_minimum_size = Vector2(w, h)
				btn.texture_normal = tex
				btn.ignore_texture_size = true
				btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
				btn.tooltip_text = str(b.get("label", ""))
				var idx := int(b.get("pressed_index", -1))
				btn.pressed.connect(func() -> void:
								view.option_picked.emit(idx)
								view.made_choice.emit()
				)
				holder.add_child(btn)
				var cap := Label.new()
				cap.text = str(b.get("label", ""))
				cap.add_theme_font_size_override("font_size", 11)
				cap.modulate = Color(1, 1, 1, 0.7)
				cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				holder.add_child(cap)
				view._actions.add_child(holder)


## ROUND 51: one TEXT option button of the vertical list - full
## width (they all align), appended to the scroll's VBox.
func _add_option_button(b: Dictionary) -> void:
				var btn := Button.new()
				btn.text = str(b["label"])
				btn.disabled = bool(b.get("disabled", false))
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var idx := int(b.get("pressed_index", -1))
				btn.pressed.connect(func() -> void:
								view.option_picked.emit(idx)
								view.made_choice.emit()
				)
				view._list.add_child(btn)


func _add_text_button(b: Dictionary) -> void:
				var btn := Button.new()
				btn.text = str(b["label"])
				btn.disabled = bool(b.get("disabled", false))
				var idx := int(b.get("pressed_index", -1))
				btn.pressed.connect(func() -> void:
								view.option_picked.emit(idx)
								view.made_choice.emit()
				)
				view._actions.add_child(btn)


func _add_action(label: String, handler: Callable, enabled := true) -> void:
				var btn := Button.new()
				btn.text = label
				btn.disabled = not enabled
				btn.pressed.connect(handler)
				view._actions.add_child(btn)
