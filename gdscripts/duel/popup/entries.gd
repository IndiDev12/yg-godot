# popup/entries.gd
# The ENTRIES module of the duel popup (split out of duel_popup.gd,
# ZERO behavior change): the STRIP entry widget (the CHAINS /
# SELECT / ACTIVATE / UNSELECT thumbnail - art, location badge,
# state badges, gold pick frame, click button) and the legacy CHAINS
# list row, plus the selection frame factory and the card-name
# lookup. All state lives on the DuelPopup view - the module only
# carries behavior; cross-module and root calls route through the
# view's delegators.
class_name PopupEntries
extends RefCounted

var view: DuelPopup

const C := preload("res://gdscripts/duel/DuelConstants.gd")
# the card-state overlay badge generator (negated / forbidden textures)
const STATE_BADGES := preload("res://gdscripts/duel/duel_state_badges.gd")


func _init(v: DuelPopup) -> void:
				view = v


# ============================================================
# ENTRIES
# ============================================================

## One selectable card for the STRIP: the art with a LOCATION BADGE
## overlaying the bottom of the thumbnail plus the card-state badges
## (negated / forbidden) centered on the art. In SELECT mode the
## thumbnail toggles the pick with a gold frame; in ACTIVATE /
## UNSELECT mode the click IS the answer.
## ROUND 53: every strip entry renders at the SAME full size
## (ART_W x ART_H, 132x192) in every popup - the compact 96x140
## strip-bar variant is retired with the bar (the owner: card
## thumbnails "same size in other popups").
func _make_entry(index: int, ref: Dictionary, side_names: Dictionary) -> Control:
				var code := int(ref.get("code", 0))
				var con := int(ref.get("con", 0))
				var loc := int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY
				var badge_text := "%s %s" % [str(side_names.get(con, "Their")),
												C.location_name(loc)]

				var art_w := view.ART_W
				var art_h := view.ART_H
				var badge_h := 22.0
				var badge_fs := 11
				var sbadge := 48.0

				var holder := Control.new()
				holder.custom_minimum_size = Vector2(art_w, art_h)

				var art := TextureRect.new()
				art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				art.stretch_mode = TextureRect.STRETCH_SCALE
				# ROUND 47: the INSTANT cached-or-cover fetch - a 40-card strip no
				# longer decodes 40 images on the open frame (the "heavy to
				# recognize thumbnails" report); late art swaps in through
				# _on_small_thumb. Mouse-transparent (the click button overlays it).
				art.mouse_filter = Control.MOUSE_FILTER_IGNORE
				art.texture = CardThumbnailLoader.get_texture_small_cached(code)
				# ROUND 54: the Inspector's CARD COVER texture replaces the loader's
				# cover fallback wherever a thumbnail slot shows its placeholder
				# (hidden / missing art) - "use card cover texture to visualize
				# where could be a card thumbnail(s) and how it looks"
				if art.texture == CardThumbnailLoader.DEFAULT_TEXTURE and view.cover_texture != null:
								art.texture = view.cover_texture
				art.set_meta("code", code)
				holder.add_child(art)

				# card-state badges: ONE badge centered over the art at
				# thumbnail scale; extra badges stack in a column below the first
				var status := int(ref.get("status", 0))
				var state_badges := STATE_BADGES.badges_for_status(status)
				var by := 0.0
				for sb in state_badges:
								var icon := TextureRect.new()
								icon.texture = sb["texture"]
								icon.custom_minimum_size = Vector2(sbadge, sbadge)
								icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
								icon.stretch_mode = TextureRect.STRETCH_SCALE
								icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
								icon.position = Vector2((art_w - sbadge) * 0.5, (art_h - sbadge) * 0.5 + by)
								icon.tooltip_text = str(sb.get("tooltip", ""))
								icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
								holder.add_child(icon)
								by += sbadge + 6.0

				# the overlay badge at the BOTTOM of the thumbnail (ROUND 47:
				# mouse-transparent - badges never eat hover / click events)
				var strip := ColorRect.new()
				strip.color = Color(0.03, 0.035, 0.05, 0.82)
				strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
				strip.offset_top = -badge_h
				strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				holder.add_child(strip)
				var badge := Label.new()
				badge.text = badge_text
				badge.add_theme_font_size_override("font_size", badge_fs)
				badge.modulate = Color(1.0, 0.9, 0.6)
				badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				badge.clip_text = true
				badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
				badge.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
				badge.offset_top = -badge_h
				holder.add_child(badge)

				# the gold pick frame + a small check mark, hidden until picked
				var frame := _make_selection_frame()
				holder.add_child(frame)
				holder.set_meta("sel_frame", frame)
				var mark := Label.new()
				mark.text = "PICKED"
				mark.add_theme_font_size_override("font_size", 11)
				mark.modulate = Color(1.0, 0.82, 0.35)
				mark.visible = false
				mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
				mark.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
				mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				holder.add_child(mark)
				holder.set_meta("sel_mark", mark)

				var btn := Button.new()
				btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				btn.flat = true
				var tip_lbl := "Pick %s (%s)" % [_card_name(code), badge_text]
				if view.mode == view.Mode.MODE_CHAINS:
								tip_lbl = "Respond with %s (%s)" % [_card_name(code), badge_text]
				elif view._activate_mode:
								tip_lbl = "Activate %s (%s)" % [_card_name(code), badge_text]
				elif view._unselect_mode:
								if bool(ref.get("picked", false)):
												tip_lbl = "Take %s back (%s)" % [_card_name(code), badge_text]
								else:
												tip_lbl = "Tribute / release %s (%s)" % [_card_name(code), badge_text]
				btn.tooltip_text = tip_lbl
				btn.pressed.connect(func() -> void:
								if view.mode == view.Mode.MODE_CHAINS:
												view._pick_chain(index)
								else:
												view._toggle(index)
				)
				btn.mouse_entered.connect(func() -> void:
								if code != 0:
												view.card_inspected.emit(code)
				)
				holder.add_child(btn)
				# ROUND 45: the gold selection frame renders ON TOP of the click
				# button (it is mouse-transparent) - the button used to draw over
				# the frame's border and the picked state was invisible
				holder.move_child(frame, holder.get_child_count() - 1)
				if view._select_mode or view._activate_mode or view._unselect_mode or view.mode == view.Mode.MODE_CHAINS:
								view._holders[index] = holder
				# UNSELECT mode: already-picked entries render picked from the
				# start (gold frame + PICKED mark) - one click takes them back
				if view._unselect_mode and bool(ref.get("picked", false)):
								frame.visible = true
								mark.visible = true
								mark.text = "PICKED - click to remove"
				return holder


## One effect-selection row of the CHAINS list: the card THUMBNAIL at
## the left (uniform size, with the location strip and the state
## badges) and the card name + owner/location lines at the right, all
## center-aligned. The row click SELECTS the effect (gold frame +
## PICKED mark) and the footer's CONFIRM button (or a second click on
## the picked row) activates it.
func _make_list_entry(index: int, ref: Dictionary, side_names: Dictionary) -> Control:
				var code := int(ref.get("code", 0))
				var con := int(ref.get("con", 0))
				var loc := int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY
				var badge_text := "%s %s" % [str(side_names.get(con, "Their")),
												C.location_name(loc)]

				# the outer plain Control: its FULL-RECT anchors children (the
				# content HBox + the click button) are NOT container-managed, so
				# the button genuinely covers the whole row
				var outer := Control.new()
				outer.custom_minimum_size = Vector2(430.0, view.ART_H)
				var hbox := HBoxContainer.new()
				hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				hbox.add_theme_constant_override("separation", 12)
				hbox.alignment = BoxContainer.ALIGNMENT_CENTER
				outer.add_child(hbox)

				# the thumbnail (with the location strip, like the strip entries)
				var holder := Control.new()
				holder.custom_minimum_size = Vector2(view.ART_W, view.ART_H)
				var art := TextureRect.new()
				art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				art.stretch_mode = TextureRect.STRETCH_SCALE
				# ROUND 47: cached-or-cover + late async swap, mouse-transparent
				art.mouse_filter = Control.MOUSE_FILTER_IGNORE
				art.texture = CardThumbnailLoader.get_texture_small_cached(code)
				# ROUND 54: the Inspector's CARD COVER texture replaces the loader's
				# cover fallback wherever a thumbnail slot shows its placeholder
				# (hidden / missing art) - "use card cover texture to visualize
				# where could be a card thumbnail(s) and how it looks"
				if art.texture == CardThumbnailLoader.DEFAULT_TEXTURE and view.cover_texture != null:
								art.texture = view.cover_texture
				art.set_meta("code", code)
				holder.add_child(art)
				# ROUND 46: the card-state badges (negated / forbidden) render on
				# the CHAIN LIST entries too (round 29's spec - the strip entries
				# already had them, the redesigned list entries lost them)
				var lstatus := int(ref.get("status", 0))
				var lstate := STATE_BADGES.badges_for_status(lstatus)
				var lby := 0.0
				for lsb in lstate:
								var licon := TextureRect.new()
								licon.texture = lsb["texture"]
								licon.custom_minimum_size = Vector2(48, 48)
								licon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
								licon.stretch_mode = TextureRect.STRETCH_SCALE
								licon.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
								licon.position = Vector2((view.ART_W - 48.0) * 0.5, (view.ART_H - 48.0) * 0.5 + lby)
								licon.tooltip_text = str(lsb.get("tooltip", ""))
								licon.mouse_filter = Control.MOUSE_FILTER_IGNORE
								holder.add_child(licon)
								lby += 54.0
				var strip := ColorRect.new()
				strip.color = Color(0.03, 0.035, 0.05, 0.82)
				strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
				strip.offset_top = -22.0
				strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				holder.add_child(strip)
				var badge := Label.new()
				badge.text = badge_text
				badge.add_theme_font_size_override("font_size", 11)
				badge.modulate = Color(1.0, 0.9, 0.6)
				badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				badge.clip_text = true
				badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
				badge.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
				badge.offset_top = -22.0
				holder.add_child(badge)
				hbox.add_child(holder)

				# the name + owner/location block at the right
				var text_box := VBoxContainer.new()
				text_box.alignment = BoxContainer.ALIGNMENT_CENTER
				text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var name_lbl := Label.new()
				name_lbl.text = _card_name(code)
				name_lbl.add_theme_font_size_override("font_size", 14)
				name_lbl.clip_text = true
				name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				text_box.add_child(name_lbl)
				var loc_lbl := Label.new()
				loc_lbl.text = badge_text
				loc_lbl.add_theme_font_size_override("font_size", 11)
				loc_lbl.modulate = Color(1, 1, 1, 0.55)
				text_box.add_child(loc_lbl)
				hbox.add_child(text_box)

				# the gold pick frame + PICKED mark on the row
				var frame := _make_selection_frame()
				outer.add_child(frame)
				outer.set_meta("sel_frame", frame)
				var mark := Label.new()
				mark.text = "PICKED - Confirm to activate"
				mark.add_theme_font_size_override("font_size", 11)
				mark.modulate = Color(1.0, 0.82, 0.35)
				mark.visible = false
				mark.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
				mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				outer.add_child(mark)
				outer.set_meta("sel_mark", mark)

				# the whole row is the option: hover inspects, click SELECTS
				var btn := Button.new()
				btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				btn.flat = true
				btn.tooltip_text = "Activate %s (%s)" % [_card_name(code), badge_text]
				btn.pressed.connect(func() -> void:
								view._pick_chain(index)
				)
				btn.mouse_entered.connect(func() -> void:
								if code != 0:
												view.card_inspected.emit(code)
				)
				outer.add_child(btn)
				# ROUND 45: the gold pick frame draws ON TOP of the row button
				outer.move_child(frame, outer.get_child_count() - 1)
				return outer


func _make_selection_frame() -> Control:
				var panel := PanelContainer.new()
				var style := StyleBoxFlat.new()
				style.bg_color = Color(1.0, 0.82, 0.35, 0.0)
				style.set_border_width_all(3)
				style.set_corner_radius_all(8)
				style.border_color = Color(1.0, 0.82, 0.35, 0.95)
				panel.add_theme_stylebox_override("panel", style)
				panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
				panel.visible = false
				panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				return panel


func _card_name(code: int) -> String:
				var data := CardDatabase.get_card(code)
				if data.is_empty():
								return "Card %d" % code
				return str(data.get("name", "Card %d" % code))
