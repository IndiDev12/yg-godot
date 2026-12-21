# scene/select_flows.gd
# Select-flow module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. The PROMPTS second half: pile
# highlights, position prompt, auto fallbacks, the pick / unselect /
# place flows and the popup answer handlers.
class_name SceneSelectFlows
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

## ROUND 29 - piles holding activatable cards glow: whenever an idle /
## battle prompt is live, the engine's chain list says WHERE the
## activatable cards sit - deck / extra / grave / banished piles pulse
## gold so the player knows where to look.
## ROUND 29 - piles holding activatable cards glow: whenever an idle /
## battle prompt is live, the engine's chain list says WHERE the
## activatable cards sit - deck / extra / grave / banished piles glow
## so the player knows where to look. ROUND 65: the glow is a 3D BOX
## wrapping the whole pile stack (far more visible than the old flat
## tile pulse), and piles holding SPSUMMONABLE monsters (the extra
## deck's fusion / synchro / xyz / link monsters the engine says are
## summonable right now) glow too - the pile menu's Special Summon
## entry is the only reach into them.
func _update_pile_highlights() -> void:
				if view.view == null or view.driver == null or view.driver.state == null:
								return
				var prompt := {}
				if not view._idle_prompt.is_empty():
								prompt = view._idle_prompt
				elif not view._battle_prompt.is_empty():
								prompt = view._battle_prompt
				var chains: Array = prompt.get("chains", [])
				var spsummons: Array = prompt.get("spsummonable", [])
				for p in 2:
								for loc in [C.LOCATION_DECK, C.LOCATION_EXTRA, C.LOCATION_GRAVE, C.LOCATION_REMOVED]:
												var on := false
												for ref in chains:
																if int(ref.get("con", -1)) == p and (int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY) == loc:
																				on = true
																				break
												if not on:
																for ref in spsummons:
																				if int(ref.get("con", -1)) == p and (int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY) == loc:
																								on = true
																								break
												view.view.set_pile_highlight(p, loc, on)


func _clear_pile_highlights() -> void:
				if view.view == null:
								return
				for p in 2:
								for loc in [C.LOCATION_DECK, C.LOCATION_EXTRA, C.LOCATION_GRAVE, C.LOCATION_REMOVED]:
												view.view.set_pile_highlight(p, loc, false)


## ROUND 38: the monster POSITION prompt shows the SAME CARD as
## thumbnails - face-up attack (art upright), face-up defense (art
## rotated 90 right), set (cover) and set-attack (cover) - one thumbnail
## per offered position, the image IS the option (the caption names it).
func _show_position_prompt(prompt: Dictionary) -> void:
				var code := int(prompt["code"])
				var positions := int(prompt["positions"])
				var buttons: Array = []
				if positions & C.POS_FACEUP_ATTACK:
								buttons.append(_position_button("Face-up Attack", C.POS_FACEUP_ATTACK,
																_position_texture(code, true, false), false))
				if positions & C.POS_FACEUP_DEFENSE:
								buttons.append(_position_button("Face-up Defense", C.POS_FACEUP_DEFENSE,
																_position_texture(code, true, true), true))
				if positions & C.POS_FACEDOWN_DEFENSE:
								buttons.append(_position_button("Set (Defense)", C.POS_FACEDOWN_DEFENSE,
																_position_texture(code, false, true), true))
				if positions & C.POS_FACEDOWN_ATTACK:
								buttons.append(_position_button("Set (Attack)", C.POS_FACEDOWN_ATTACK,
																_position_texture(code, false, false), false))
				view.popup.show_buttons("Choose the position of %s:" % view.hud_mod._card_name(code), buttons)


## One position entry: the thumbnail texture (rotated 90 right for the
## defense poses - the card reads sideways like a real defense position).
func _position_button(label: String, pos: int, tex: Texture2D, rotated: bool) -> Dictionary:
				return {"label": label, "pressed_index": pos, "texture": tex, "rotated": rotated}


## The position thumbnail: the card's art (face-up) or the cover
## (face-down), rotated 90 clockwise for defense positions. ROUND 44:
## the BLOCKING small fetch - the art (or the cover when the file is
## missing) is on the prompt before it shows.
func _position_texture(code: int, face_up: bool, rotated: bool) -> Texture2D:
				var src: Texture2D = CardThumbnailLoader.get_texture_small_blocking(code) if face_up \
												else CardThumbnailLoader.DEFAULT_TEXTURE
				if not rotated or src == null:
								return src
				var img := src.get_image()
				if img == null:
								return src
				img.rotate_90(CLOCKWISE)
				return ImageTexture.create_from_image(img)


## True for prompt ids the scene AUTO-ANSWERS without any UI (see
## _auto_fallback_prompt) - used to skip the self-mode view swing for
## them (nothing to show on the other side). ROUND 29 removed
## SELECT_TRIBUTE / SELECT_SUM from this list (the player picks them
## now); ROUND 30 removed SELECT_UNSELECT_CARD (a player pick flow now,
## see _present_unselect_prompt).
func _is_auto_answered_kind(pid: int) -> bool:
				return pid in [
												C.MSG_SELECT_COUNTER,
												C.MSG_SORT_CHAIN, C.MSG_SORT_CARD,
												C.MSG_ANNOUNCE_RACE, C.MSG_ANNOUNCE_ATTRIB,
												C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER,
				]


## Self-mode view guard: after an auto-answered prompt, land the view
## back on the turn player's side.
func _restore_turn_perspective() -> void:
				if view.duel_mode == C.MODE_SELF and view.view != null and view.driver != null \
												and view.driver.state != null \
												and view.view.perspective != view.driver.state.turn_player:
								view.view.set_perspective(view.driver.state.turn_player)


func _auto_fallback_prompt(prompt: Dictionary) -> void:
				var pid := int(prompt["id"])
				if view._auto_answered_id != pid:
								view._auto_answered_id = pid
								view._auto_answered_count = {}
				var tries := int(view._auto_answered_count.get(pid, 0))
				if bool(prompt.get("retry", false)) and tries > 0:
								# the previous auto answer was rejected: try to CANCEL the
								# select; if that is not allowed either, stop the duel with
								# a visible message instead of freezing the game
								if tries == 1:
												view._auto_answered_count[pid] = tries + 1
												view.driver.respond_i32(-1)
												view.hud_mod._on_status_text("An automatic choice was invalid - the select was cancelled")
												return
								push_error("[duel] auto-fallback answer rejected twice - stopping the duel")
								view.hud_mod._on_status_text("The duel hit an invalid automatic choice and was stopped")
								view.driver.shutdown()
								view._show_fatal("The duel was stopped: an automatic choice for a select prompt "
																+ "was rejected by the engine twice (prompt %d)." % pid)
								return
				view._auto_answered_count[pid] = tries + 1
				match pid:
								C.MSG_SELECT_COUNTER:
												var counts: Array[int] = []
												var total := int(prompt["count"])
												var cards: Array = prompt["cards"]
												for i in cards.size():
																var take := mini(total, int(cards[i].get("count", 0)))
																counts.append(take)
																total -= take
												view.driver.respond_counters(counts)
												view.hud_mod._on_status_text("Counters were distributed automatically")
								C.MSG_SORT_CHAIN, C.MSG_SORT_CARD:
												view.driver.respond_i32(-1)
								C.MSG_SELECT_UNSELECT_CARD:
												# ROUND 30: normally handled by the player-driven
												# _present_unselect_prompt flow. This fallback only
												# fires outside UI context (e.g. a retried prompt
												# landing while no board UI could open): answer the
												# first selectable card, and on a REAL retry fall
												# through to the stop guard above - never escalate
												# into a cancel-storm.
												if bool(prompt.get("finishable", false)):
																view.driver.respond_i32(-1)
												else:
																view.driver.respond_bytes(DuelMessages.resp_unselect_card(0))
												view.hud_mod._on_status_text("An unselect prompt was auto-answered")
								C.MSG_ANNOUNCE_RACE:
												var available := int(prompt["available"])
												var bit := 0
												while bit < 64 and (available & (1 << bit)) == 0:
																bit += 1
												view.driver.respond_bytes(DuelMessages.resp_i64(1 << bit if bit < 64 else 1))
												view.hud_mod._on_status_text("A race was announced automatically")
								C.MSG_ANNOUNCE_ATTRIB:
												var available_a := int(prompt["available"])
												var bit_a := 0
												while bit_a < 32 and (available_a & (1 << bit_a)) == 0:
																bit_a += 1
												view.driver.respond_bytes(DuelMessages.resp_i32(1 << bit_a if bit_a < 32 else 1))
												view.hud_mod._on_status_text("An attribute was announced automatically")
								C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER:
												# the core reads the answer as ONE int32 card code /
												# number
												var options: Array = prompt["options"]
												view.driver.respond_i32(int(options[0]) if not options.is_empty() else 0)
												view.hud_mod._on_status_text("A declaration was made automatically")
								_:
												view.driver.respond_i32(-1)


## Solves a SELECT_SUM prompt the way the core validates it: every card
## (must-select + picked optional) contributes param&0xFFFF or
## param>>16, the running sum must stay positive and the LAST card
## must land exactly on acc (see select_sum_check1 in ygopro-core).
## Returns the picked OPTIONAL indices, [] when no combination works.
func _solve_select_sum(prompt: Dictionary) -> Array[int]:
				# the FULL combination solver (must-selects + every optional
				# subset with its o1/o2 words, exact-sum or K-greater) lives in
				# DuelMessages.solve_sum - a "first k cards" guess fails the
				# core's sum check and escalates into a cancel/stop
				var solved: Array = DuelMessages.solve_sum(prompt)
				var out: Array[int] = []
				for i in solved:
								out.append(int(i))
				return out


## Memoized select_sum_check1 equivalent: can the param list from
## from_i on consume exactly `remaining`?
func _select_sum_feasible(params: Array[int], from_i: int, remaining: int, cache: Dictionary) -> bool:
				var key := (from_i << 20) | (remaining & 0xFFFFF)
				if cache.has(key):
								return bool(cache[key])
				var ok := false
				if remaining != 0 and from_i < params.size():
								var p := int(params[from_i])
								var o1 := p & 0xFFFF
								var o2 := p >> 16
								if from_i == params.size() - 1:
												ok = remaining == o1 or remaining == o2
								else:
												if remaining > o1 and _select_sum_feasible(params, from_i + 1, remaining - o1, cache):
																ok = true
												elif o2 > 0 and remaining > o2 and _select_sum_feasible(params, from_i + 1, remaining - o2, cache):
																ok = true
				cache[key] = ok
				return ok


# ---- popup answers ----

## The popup picked an option / an activatable effect (index) or Pass
## (-1) - the question prompts and the chains list answer identically
## (one int32 response), so ONE handler serves both (ROUND 44 merge of
## _on_prompt_option + _on_response_popup_pick - they were identical).
func _on_popup_option(index: int) -> void:
				AudioManager.play_duel("select")
				view.driver.respond_i32(index)
				_clear_prompt_ui()


func _on_prompt_yes_no(yes: bool) -> void:
				AudioManager.play_duel("select")
				view.driver.respond_i32(1 if yes else 0)
				_clear_prompt_ui()


func _on_prompt_cancel() -> void:
				# -1 is the core's real "cancel the select" answer (accepted
				# whenever the select is cancelable or min == 0)
				AudioManager.play_duel("cancel")
				view.driver.respond_i32(-1)
				_clear_prompt_ui()


func _on_prompt_confirm() -> void:
				AudioManager.play_duel("confirm")
				# ROUND 48: the unselect BAR's Finish ends the release selection
				if not view._unselect_prompt.is_empty():
								_on_unselect_finish()
								return
				if not view._pick_prompt.is_empty():
								if int(view._pick_prompt["id"]) == C.MSG_SELECT_SUM:
												view.driver.respond_sum(view._pick_indices)
								else:
												view.driver.respond_card_indices(view._pick_indices)
				elif not view._place_prompt.is_empty():
								view.driver.respond_places(view._place_picks)
				_clear_prompt_ui()


func _clear_prompt_ui() -> void:
				view._idle_prompt = {}
				view._battle_prompt = {}
				# ROUND 46: the answer went back - no live popup for the circle
				view.prompts._clear_live_prompt()
				view._pick_prompt = {}
				view._place_prompt = {}
				view._unselect_prompt = {}
				view._unselect_entries = []
				view._unselect_pick_glow = []
				view._pick_indices = []
				view._place_picks = []
				view._last_select_hint = ""
				# ROUND 41/42: answered - the thinking bubbles go out
				view.hud_mod._set_thinking(-1, false)
				if view.popup != null and is_instance_valid(view.popup):
								view.popup.hide_panel()
				_clear_pile_highlights()
				# ROUND 38: the hover action box never survives a prompt change
				# (the actions belong to the OLD prompt)
				view.view_bridge._close_action_box()
				if view.popup != null and is_instance_valid(view.popup) and view.popup.is_open():
								view.popup._close()
				if view.view != null:
								view.view.clear_selection()
				view.hud_mod._update_phase_bar()
				# self mode: the temporary responder role ends - swing back to
				# the turn player's side
				if view.duel_mode == C.MODE_SELF and view.view != null and view.driver != null \
												and view.driver.state != null \
												and view.view.perspective != view.driver.state.turn_player:
								view.view.set_perspective(view.driver.state.turn_player)


func _update_pick_panel() -> void:
				if view._pick_prompt.is_empty():
								return
				# ROUND 44: when the thumbnail STRIP popup carries the pick (its
				# own footer holds the count + Confirm), the status bar never
				# opens behind it - the popup IS the pick UI (the old
				# prompt-bar + response-popup stack was the "other popup behind
				# it" report). Only the board-only picks (glow flow) show the
				# pick-status form.
				if view.popup != null and is_instance_valid(view.popup) and view.popup.is_open() \
												and view.popup.mode in [DuelPopup.Mode.MODE_SELECT,
																				DuelPopup.Mode.MODE_UNSELECT,
																				DuelPopup.Mode.MODE_ACTIVATE,
																				DuelPopup.Mode.MODE_CHAINS]:
								return
				# ROUND 59: the exact-count board pick (a REGULAR TRIBUTE
				# summon of 2, a hand-limit discard, a single-field-card pick
				# ...) shows its thin pick-status bar TOO - ALL popups stay
				# visible (the owner: "popup of hand limit not shown..let all
				# popups visible, even regular tribute summons"): the glowing
				# board cards remain the pick UI and the pick still
				# AUTO-CONFIRMS at the exact count (see _toggle_pick_index),
				# the bar carries the live count + Cancel / Confirm.
				var pick_min := int(view._pick_prompt["min"])
				var pick_max := int(view._pick_prompt["max"])
				var note := "Click highlighted cards; click again to unselect"
				if pick_min == 0 and pick_max == 1:
								note = "Click a target - Confirm without picking = direct attack"
				var header := view.prompts._select_hint_text()
				var pid := int(view._pick_prompt["id"])
				if pid == C.MSG_SELECT_TRIBUTE:
								if header.is_empty():
												header = "Select tribute(s)"
								note = "Pick the monsters to tribute - Confirm summons"
				elif pid == C.MSG_SELECT_SUM:
								if header.is_empty():
												header = "Select material(s)"
								# live sum validation: the Confirm button stays enabled
								# only while the core would accept the current pick set
								var sum_state: Dictionary = DuelMessages.validate_sum(view._pick_prompt, view._pick_indices)
								note = str(sum_state.get("note", "")) \
																+ (" - Confirm summons/special summons" if bool(sum_state.get("valid", false)) else "")
								if header.is_empty():
												header = "Select material(s)"
				if header.is_empty():
								header = "Select cards"
				# ROUND 59: the thin bar carries the related effect card's
				# thumbnail ONLY for an EFFECT question (a select asked
				# MID-RESOLUTION); a regular tribute / hand-limit /
				# attack-target pick shows none
				view.popup.show_pick_status(
												header,
												view._pick_indices.size(),
												int(view._pick_prompt["min"]),
												bool(view._pick_prompt["cancelable"]),
												note,
												_action_card_art(view._pick_prompt)
				)


## ROUND 28 - the SELECT_CARD thumbnail popup: opens whenever the pick
## set contains cards that CANNOT be clicked on the 3D board - deck /
## grave / extra deck / banished cards, or the far side's hand. Those
## are exactly the selects the 3D glow flow alone cannot answer ("when
## asking for a selection from deck or grave ... cannot select deck
## cards directly"). Pure field / own-hand picks keep the glow flow
## (the popup would only duplicate it). The popup sits NEAR the
## selectable cards' own board spot (a pile's tile / the hand strip)
## and never covers the acting player's hand.
func _open_select_popup(prompt: Dictionary) -> void:
				if view.popup == null or not is_instance_valid(view.popup) or view.view == null:
								return
				var cards: Array = prompt["cards"]
				if cards.is_empty():
								return
				# ROUND 44: the ATTACK-TARGET select (the engine's "Select an
				# attack target" hint) never opens the popup - the targets are
				# the opponent's glowing, clickable field cards; clicking them
				# on the 3D board IS the pick ("why popup shown to select attack
				# a card?..remove it").
				if view.prompts._select_hint_text().to_lower().contains("attack target"):
								return
				view.prompts._inject_card_states(cards)
				var pane_size := view.viewport_pane.size
				var needs_popup := false
				var anchor_sum := Vector2.ZERO
				for ref in cards:
								var con := int(ref.get("con", 0))
								var loc := int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY
								if loc in [C.LOCATION_DECK, C.LOCATION_GRAVE,
																C.LOCATION_REMOVED, C.LOCATION_EXTRA]:
												needs_popup = true
								elif loc == C.LOCATION_HAND and con != view.view.perspective:
												needs_popup = true
								if loc == C.LOCATION_HAND:
												# hands have no zone tile - anchor on the hand band
												# (bottom strip for the near side, top for the far)
												if con == view.view.perspective:
																anchor_sum += Vector2(pane_size.x * 0.5, pane_size.y * 0.88)
												else:
																anchor_sum += Vector2(pane_size.x * 0.5, pane_size.y * 0.12)
								else:
												anchor_sum += view.view.pile_pane_point(con, loc, pane_size)
				if not needs_popup:
								return
				var anchor := anchor_sum / float(cards.size())
				var title := view.prompts._select_hint_text()
				if title.is_empty():
								title = "Select cards"
				var responder := int(prompt.get("player", 0))
				var who := view._side_name(responder)
				if view.duel_mode == C.MODE_SELF:
								title = "%s: %s" % [who, title]
				view.popup.open_select(
												cards,
												int(prompt.get("min", 1)),
												int(prompt.get("max", 1)),
												bool(prompt.get("cancelable", false)),
												view.prompts._chain_side_names(),
												title,
												anchor,
												_acting_hand_band(),
                                                "Click thumbnails to pick - Confirm sends; the 3D board picks the same cards"
				)
				# ROUND 47: the small RELATED CARD chip beside the title (the acting
				# card whose selection effect this prompt is)
				view.popup.set_title_art(_action_card_art(prompt))



func _present_unselect_prompt(prompt: Dictionary) -> void:
				view._unselect_prompt = prompt
				var cards: Array = prompt.get("cards", [])
				var picked: Array = prompt.get("unselect_cards", [])
				view._unselect_entries = cards.duplicate(true)
				for i in picked.size():
								var e: Dictionary = (picked[i] as Dictionary).duplicate()
								e["picked"] = true
								view._unselect_entries.append(e)
				view.prompts._inject_card_states(view._unselect_entries)
				# the still-selectable cards glow on the board (picking a glowing
				# card answers the round); picked cards sit at their place and
				# answer from the popup (or the board glow below)
				view._unselect_pick_glow = view._unselect_entries
				if view.view != null:
								view.view.set_selectable_cards(view._unselect_pick_glow)
				var min_n := int(prompt.get("min", 0))
				var max_n := int(prompt.get("max", 0))
				var can_finish: bool = bool(prompt.get("finishable", false)) \
												or bool(prompt.get("cancelable", false))
				var header := view.prompts._select_hint_text()
				if header.is_empty():
								header = "Select cards to tribute / release"
				var note := "Click a card to pick it - picked cards click back off"
				if can_finish:
								note += ". Finish when ready"
				# ROUND 59: EVERY board-only release shows its compact BAR -
				# the EXACT-COUNT case (a regular two-monster tribute) too:
				# ALL popups stay visible (the owner: "let all popups visible,
				# even regular tribute summons"); the glowing board cards
				# remain the pick UI (a click answers the round, the engine
				# stops re-asking once the exact count is picked), the bar
				# carries the live count + Finish. Pile entries (grave /
				# banished / deck picks that cannot be clicked directly) keep
				# the thumbnail popup.
				var board_only := true
				for ref in view._unselect_entries:
								var ref_loc := int((ref as Dictionary).get("loc", 0)) & ~C.LOCATION_OVERLAY
								if not (ref_loc in [C.LOCATION_MZONE, C.LOCATION_SZONE, C.LOCATION_HAND]):
												board_only = false
												break
				if board_only and view.popup != null and is_instance_valid(view.popup):
								var picked_n := 0
								for entry in view._unselect_entries:
												if bool((entry as Dictionary).get("picked", false)):
																picked_n += 1
								var bar_title := header
								if view.duel_mode == C.MODE_SELF:
												bar_title = "%s: %s" % [view._side_name(int(prompt.get("player", 0))), header]
								view.popup.show_unselect_bar(
												bar_title,
												picked_n, min_n, max_n,
                                                "Click glowing cards to pick; picked ones click back off"
																+ (". Finish when ready" if can_finish else ""),
												_action_card_art(prompt))
								return
				# ROUND 44: the ONE popup carries the whole flow - its strip (the
				# thumbnails) IS the pick UI; no pick-status bar stacks behind it
				if view.popup != null and is_instance_valid(view.popup):
								var responder := int(prompt.get("player", 0))
								var title := header
								if view.duel_mode == C.MODE_SELF:
												title = "%s: %s" % [view._side_name(responder), header]
								view.popup.open_unselect_pick(
																view._unselect_entries, min_n, max_n, can_finish,
																title,
																note)


## One unselect round answered from either the 3D board glow or the
## popup: [1][global index] - the engine toggles that card and re-asks.
func _on_unselect_entry(global_index: int) -> void:
				if view._unselect_prompt.is_empty():
								return
				_clear_prompt_ui()
				view.driver.respond_bytes(DuelMessages.resp_unselect_card(global_index))


## Finish / cancel the unselect selection: -1 (the core accepts it
## when finishable or cancelable).
func _on_unselect_finish() -> void:
				if view._unselect_prompt.is_empty():
								return
				_clear_prompt_ui()
				view.driver.respond_i32(-1)


## ROUND 59: the small related-card thumbnail - EFFECT EVENTS ONLY, and
## gated purely by the PROMPT CONTEXT (the owner: "let be the small
## thumbnail of card beside title of popup only if it is effect event,
## not regular picking zone to activation/set or summon, regular discard
## hand due rules limits..etc"). The two - and ONLY two - sources:
##   1. the prompt's OWN code on the EFFECT-QUESTION kinds (YESNO /
##      EFFECTYN / OPTION): the engine asks about THAT card's effect -
##      inherently an effect event;
##   2. a prompt asked MID-RESOLUTION (the live chain non-empty): the
##      last chain link's card is the RESOLVING EFFECT the question
##      relates to (a select an effect makes, a zone pick an effect
##      places ...).
## NOTHING ELSE: a regular summon / set / activation ZONE pick (the
## chain is not built yet), a tribute or material pick, a hand-limit
## discard, an attack-target pick or a position pick has no effect
## context - NO thumbnail. No per-action tracker exists anymore, so no
## stale "last activated card" can ever leak into a regular prompt.
func _action_card_art(prompt: Dictionary = {}) -> Texture2D:
				var code := 0
				var pid := int(prompt.get("id", -1))
				if pid in [C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN, C.MSG_SELECT_OPTION]:
								code = int(prompt.get("code", 0))
				elif view.driver != null and view.driver.state != null \
								and not (view.driver.state.chain as Array).is_empty():
								var link: Dictionary = (view.driver.state.chain as Array)[
												(view.driver.state.chain as Array).size() - 1]
								code = int(link.get("code", 0))
				if code == 0:
								return null
				return CardThumbnailLoader.get_texture_small_blocking(code)


## The acting player's hand band in pane space (the BOTTOM strip after
## the view swing): popups must never cover it ("popup of selection ...
## covering its hand cards, so not able to select hand cards").
func _acting_hand_band() -> Rect2:
				var pane := view.viewport_pane.size
				# the near hand occupies the bottom ~quarter of the pane
				return Rect2(pane.x * 0.18, pane.y * 0.76, pane.x * 0.64, pane.y * 0.24)


## Popup entry toggled - mirror it into the pick set + the 3D picked glow.
func _on_popup_selection_toggled(index: int, selected: bool) -> void:
				if view._pick_prompt.is_empty():
								return
				var max_n := int(view._pick_prompt["max"])
				if selected:
								if index not in view._pick_indices and view._pick_indices.size() < max_n:
												view._pick_indices.append(index)
				else:
								view._pick_indices.erase(index)
				_mirror_picked_on_board()
				_update_pick_panel()


## One pick toggle from EITHER the 3D board or the popup - a single
## shared path (min / max / auto-confirm rules live here).
func _toggle_pick_index(index: int) -> void:
				if view._pick_prompt.is_empty():
								return
				var max_n := int(view._pick_prompt["max"])
				var was := index in view._pick_indices
				if was:
								view._pick_indices.erase(index)
				else:
								if view._pick_indices.size() >= max_n:
												return
								view._pick_indices.append(index)
				if view.popup != null and is_instance_valid(view.popup) \
												and view.popup.is_open():
								view.popup.set_entry_selected(index, not was)
				_mirror_picked_on_board()
				_update_pick_panel()
				if view._pick_indices.size() == max_n and max_n == int(view._pick_prompt["min"]):
								_on_prompt_confirm()


func _mirror_picked_on_board() -> void:
				if view.view == null or view._pick_prompt.is_empty():
								return
				var cards: Array = view._pick_prompt["cards"]
				var refs: Array = []
				for idx in view._pick_indices:
								if idx >= 0 and idx < cards.size():
												refs.append(cards[idx])
				view.view.set_picked_cards(refs)
