# scene/view_bridge.gd
# View-bridge module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. The VIEW -> SCENE wiring: hover,
# clicks, picks, zone clicks, the hover action box and the preview.
class_name SceneViewBridge
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

# ============================================================
# VIEW -> SCENE (hover, clicks, picks)
# ============================================================

func _on_card_hovered(card: DuelCardView, on: bool) -> void:
				if card == null or not is_instance_valid(card):
								return
				if on:
								# ROUND 47: a card whose face is UNKNOWN to the viewer (the far
								# hand, an opponent's set card, a deck top, a code the card
								# database lacks) reflects in the preview as the CARD COVER
								# with a grayed translucent info column, hidden badges and
								# empty text - never a fabricated level-0 / ATK-0 panel.
								if card.preview_ok:
												_show_in_preview_card(card)
								else:
												view.preview.show_unknown()
								# ROUND 44: the contextual action box follows the HOVER for
								# the HAND and FIELD cards (monster / spell zones) - it
								# appears TOP-CENTERED over the card and leaves with the
								# hover (a grace keeps it open while the pointer travels
								# INTO it to click an action). It is NEVER click-toggled
								# anymore (the user's "in any options box in general,
								# should not visibility toggled by click"), it carries NO
								# card thumbnail and its height is FIXED (the icon row
								# only). Pile tops keep their click context menu.
								if not view._replay_mode and card.loc in [C.LOCATION_HAND,
																C.LOCATION_MZONE, C.LOCATION_SZONE]:
												_open_action_box(card)
								return
				# hover OFF: the box closes after the grace unless the
				# pointer is INSIDE the box (moving up into it to click)
				if view._hover_action_card == card:
								_schedule_action_box_close()


## ROUND 38/44: opens (or refreshes) the hover action box at the card's
## TOP-CENTER. Only the engine's currently-allowed actions are offered
## (the same list for hand and field cards - the idle / battle prompt's
## own lists); no framed card image anywhere.
func _open_action_box(card: DuelCardView) -> void:
				var actions := view.action_panel_mod._build_card_actions(card)
				if actions.is_empty():
								_close_action_box()
								return
				view._hover_close_gen += 1  # cancels any pending grace close
				var pos := view.view.card_top_pane(card, view.viewport_pane.size)
				view.action_panel.open(card, actions, pos)
				view._hover_action_card = card


## The grace close: 0.25 s later the box closes UNLESS a newer hover
## re-opened it (the generation counter) or the pointer sits INSIDE the
## box (traveling up from the card to click an action).
func _schedule_action_box_close() -> void:
				view._hover_close_gen += 1
				var gen := view._hover_close_gen
				view.get_tree().create_timer(0.25).timeout.connect(func() -> void:
								if gen != view._hover_close_gen:
												return  # canceled: the card was hovered again
								if view.action_panel != null and view.action_panel.is_open() \
																and _pointer_in(view.action_panel):
												# the pointer rests IN the box: keep it open,
												# re-arm so leaving the box closes it
												_schedule_action_box_close()
												return
								_close_action_box()
				)


## True when the window pointer currently sits inside the control.
func _pointer_in(control: Control) -> bool:
				var rect := control.get_global_rect()
				return rect.has_point(control.get_global_mouse_position())


func _close_action_box() -> void:
				view._hover_action_card = null
				if view.action_panel != null and view.action_panel.is_open():
								view.action_panel.close()


## Preview with LIVE duel values (round 29): hovering / focusing a duel
## card merges the database row with the engine's live query values so
## ATK / DEF / level / race / attribute / type changes show on the
## preview with their color rules (green / red / dark).
func _show_in_preview_card(v: DuelCardView) -> void:
				var data := CardDatabase.get_card(v.code)
				if data.is_empty():
								# ROUND 47: unknown to the database - the unknown presentation
								# (cover, grayed panels, hidden badges, empty text)
								view.preview.show_unknown()
								return
				var live := {}
				# ROUND 51: the LIVE values resolve through the view's OWN state
				# card (identity), never a (con, loc, seq) lookup - a hand
				# reorder in the meantime used to read another card's live
				# row: the preview showed the info of other card in the hand
				# instead of the actual revealed / hovered one.
				if view.driver != null and view.driver.state != null and view.view != null:
								var card = view.view.state_card_of(v)
								if card != null and not card.live.is_empty():
												live = card.live.duplicate()
												live["hints"] = card.hints.duplicate()
												# ROUND 32: where the card physically SITS - the
												# preview needs it to know a trap is currently
												# summoned AS a monster (trap monsters keep the
												# trap type bit while standing in a monster zone:
												# Silhouhatte Trick / Embodiment of Apophis) and to
												# render the counter badges from the live counters
												live["loc"] = v.loc
												live["pos"] = card.pos
				view.preview.update_preview(data, live)


func _show_in_preview(code: int) -> void:
				var data := CardDatabase.get_card(code)
				if data.is_empty():
								view.preview.show_unknown()
								return
				view.preview.update_preview(data)


func _on_card_clicked(card: DuelCardView) -> void:
				# card picking mode takes precedence
				if not view._pick_prompt.is_empty():
								_on_selection_picked(card)
								return
				# the multi-round release selection: a click IS the answer
				if not view._unselect_prompt.is_empty():
								var gi := view.action_panel_mod._find_card_ref_index(view._unselect_entries, card.con, card.loc,
																card.seq, card.code)
								if gi >= 0:
												view.select_flows._on_unselect_entry(gi)
								return
				# pile top card: same menu as the pile tile
				if card.loc in [C.LOCATION_DECK, C.LOCATION_GRAVE, C.LOCATION_REMOVED, C.LOCATION_EXTRA]:
								var pos := view.view.world_to_pane(card, view.viewport_pane.size)
								view.action_panel_mod._open_pile_menu(card.con, card.loc, pos)
								return
				# ROUND 44: the contextual box is HOVER-driven for EVERY card
				# (hand + field) - a click no longer toggles it ("in any options
				# box in general, should not visibility toggled by click"); the
				# pick / selection flows above are the only remaining click
				# actions on cards.
				return


func _on_selection_picked(card: DuelCardView) -> void:
				# ROUND 49: the multi-round release selection (SELECT_UNSELECT_CARD)
				# - the view emits selection_picked for every GLOWING card, so the
				# suppressed-popup tribute flow (the board cards alone) landed here
				# and the click did NOTHING (the popup thumbnail path had its own
				# handler). Route the glowing-card click to the unselect round.
				if view._pick_prompt.is_empty() and not view._unselect_prompt.is_empty():
								var ugi := view.action_panel_mod._find_card_ref_index(view._unselect_entries, card.con,
																card.loc, card.seq, card.code)
								if ugi >= 0:
												view.select_flows._on_unselect_entry(ugi)
								return
				if view._pick_prompt.is_empty() or view.view == null:
								return
				var cards: Array = view._pick_prompt["cards"]
				var idx := view.action_panel_mod._find_card_ref_index(cards, card.con, card.loc, card.seq, card.code)
				if idx == -1:
								return
				view.select_flows._toggle_pick_index(idx)


func _on_zone_clicked(zone: Dictionary) -> void:
				if view._place_prompt.is_empty() or view.view == null:
								# not picking a zone: piles get a context menu
								if zone["loc"] in [C.LOCATION_DECK, C.LOCATION_GRAVE, C.LOCATION_REMOVED, C.LOCATION_EXTRA]:
												var pos := view.view.pile_pane_point(int(zone["con"]), int(zone["loc"]), view.viewport_pane.size)
												view.action_panel_mod._open_pile_menu(int(zone["con"]), int(zone["loc"]), pos)
								return
				if not view.view.zone_pickable(int(zone["con"]), int(zone["loc"]), int(zone["seq"])):
								return
				var count := int(view._place_prompt["count"])
				view._place_picks.append({"con": int(zone["con"]), "loc": int(zone["loc"]), "seq": int(zone["seq"])})
				if view._place_picks.size() >= count:
								view.driver.respond_places(view._place_picks)
								view.select_flows._clear_prompt_ui()
				else:
								view.popup.update_place_count(view._place_picks.size(), count)


## A (downscaled) 3D card art finished loading - land it on the meshes.
func _on_small_thumbnail_loaded(code: int, texture: Texture2D) -> void:
				if view.view != null:
								view.view.on_small_thumbnail_loaded(code, texture)
