# scene/prompts.gd
# Prompt-presentation module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. Receives the engine prompts,
# presents them (phase console, chain popup, live-prompt debug circle)
# and owns the PROMPT TEXT helpers (desc question, select hint, note).
class_name ScenePrompts
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

# ============================================================
# PROMPTS (presented once the timeline drained)
# ============================================================

func _on_prompt_ready(prompt: Dictionary) -> void:
				view._idle_prompt = {}
				view._battle_prompt = {}
				view._pick_prompt = {}
				view._place_prompt = {}
				view._unselect_prompt = {}
				view._unselect_entries = []
				view._unselect_pick_glow = []
				view._pick_indices = []
				view._place_picks = []
				view.select_flows._clear_pile_highlights()
				if view.view != null:
								view.view.clear_selection()
				# a stale select popup never survives into the next prompt (a
				# driver-level answer - auto-play, retries - skips _clear_prompt_ui)
				if view.popup != null and is_instance_valid(view.popup) and view.popup.is_open():
								view.popup._close()
				# track auto-answers per prompt instance: a NEW prompt resets the
				# counter; a retried prompt escalates (see _auto_fallback_prompt)
				if not bool(prompt.get("retry", false)):
								view._auto_answered_count = {}
								view._auto_answered_id = -1
				if prompt.get("retry", false):
								view.hud_mod._on_status_text("That was not a valid choice - try again")
				# hold the UI until the played-back events drained
				view._pending_prompt = prompt
				if not view._timeline_active and view._event_queue.is_empty() and view._event_hold <= 0.0:
								var p := view._pending_prompt
								view._pending_prompt = {}
								_present_prompt(p)


				# ROUND 44: the SELF-MODE view swing moved into _present_prompt
				# (below) - it now runs only once the event timeline DRAINED, and
				# NEVER for prompts that auto-answer without UI (the empty-chain
				# auto-pass included: swinging to a responder with nothing to do
				# and straight back read as a blink - "annoying behavior where
				# view switch in a blinks, so if no available effects/action can
				# other player to do, should not make switching the view").


func _present_prompt(prompt: Dictionary) -> void:
				# ROUND 41/42: the thinking BUBBLE rides the plate of the side the
				# engine awaits (auto-answered kinds and replays show none)
				if view._replay_mode or view.select_flows._is_auto_answered_kind(int(prompt.get("id", -1))):
								view.hud_mod._set_thinking(-1, false)
				else:
								view.hud_mod._set_thinking(int(prompt.get("player", 0)), true)
				# ROUND 44: the SELF-MODE view swing lives HERE (the timeline has
				# drained - no mid-animation flips). It only swings when the
				# prompt actually OPENS UI for a side that is not on view: the
				# empty-chain auto-pass below never swings (the old eager swing
				# in _on_prompt_ready ran while events still played and swung for
				# every auto-passed chain window - the blink report).
				if view.duel_mode == C.MODE_SELF and view.view != null and view.driver != null \
												and view.driver.state != null:
								var opens_ui := true
								if int(prompt.get("id", -1)) == C.MSG_SELECT_CHAIN \
																and (prompt.get("chains", []) as Array).is_empty() \
																and not bool(prompt.get("forced", false)):
												#_will_open_ui = false
												opens_ui = false
								elif view.select_flows._is_auto_answered_kind(int(prompt.get("id", -1))):
												#_will_open_ui = false
												opens_ui = false
								if opens_ui:
												var responder := int(prompt.get("player", 0))
												var turn_player := view.driver.state.turn_player
												if responder != turn_player and view.view.perspective != responder:
																view.view.set_perspective(responder)
																view.hud_mod._on_status_text("%s may respond - showing their side" % view._side_name(responder))
												elif responder == turn_player and view.view.perspective != turn_player:
																view.view.set_perspective(turn_player)
				# ROUND 45: tag the popup with its OCG API message type - the
				# bottom-corner debug circle shows it on hover (issue reports
				# can name the popup type exactly)
				if view.popup != null and is_instance_valid(view.popup):
								view.popup.set_message_type(_popup_type_name(int(prompt["id"])))
				# ROUND 46: track the LIVE prompt for the debug circle's hover card
				# (covers the idle / battle prompts that render through the phase
				# console too - the popup panel may never open for them)
				_note_live_prompt(prompt)
				match int(prompt["id"]):
								C.MSG_SELECT_IDLECMD:
												view._idle_prompt = prompt
												view.popup.hide_panel()
												view.hud_mod._update_phase_bar()
												view.select_flows._update_pile_highlights()
												var lead := _prompt_side_label(prompt)
												view.hud_mod._on_status_text(lead + " - click a card for actions. "
																				+ "The phase buttons sit between the fields (B / M / E keys).")
								C.MSG_SELECT_BATTLECMD:
												view._battle_prompt = prompt
												view.popup.hide_panel()
												view.hud_mod._update_phase_bar()
												view.select_flows._update_pile_highlights()
												var lead_b := _prompt_side_label(prompt)
												view.hud_mod._on_status_text(lead_b + " - click your monster to attack. "
																				+ "E ends the turn.")
								C.MSG_SELECT_YESNO:
												# ROUND 59: a YESNO with a code asks about a CARD's
												# effect / cost - the effect-question family; the
												# small title chip carries that card (a YESNO
												# without a code - a rules / cost question - shows
												# no chip)
												view.popup.show_yes_no(_desc_question(prompt), "Yes = 1 / No = 0",
																view.select_flows._action_card_art(prompt))
								C.MSG_SELECT_EFFECTYN:
												var code := int(prompt.get("code", 0))
												var effectyn_q := _desc_question(prompt)
												if effectyn_q.is_empty():
																effectyn_q = "Use the effect of %s?" % view.hud_mod._card_name(code)
												# ROUND 38/44: the effect prompt shows the EFFECT CARD's
												# art. ROUND 48: as the small TITLE CHIP (tight popup -
												# the old 132x192 art row made a 327px tall yes/no);
												# the chip source carries the prompt's own code with the
												# acting-card / live-chain fallbacks.
												view.popup.show_yes_no(effectyn_q, "Yes = 1 / No = 0",
																				view.select_flows._action_card_art(prompt))
								C.MSG_SELECT_OPTION:
												var opts: Array = prompt["options"]
												var buttons := []
												for i in opts.size():
																var label := CardDatabase.decode_description(int(opts[i]),
																								int(prompt.get("code", 0)))
																if label.is_empty():
																				label = "Option %d" % (i + 1)
																buttons.append({"label": label, "pressed_index": i})
												var opt_header := _select_hint_text()
												if opt_header.is_empty():
																opt_header = "Select an option:"
												view.popup.show_buttons(opt_header, buttons,
																				_hint_note(prompt))
												# ROUND 47: the small RELATED CARD chip beside the title - the
												# card the engine asks about (the acting card the question
												# came from)
												# ROUND 48: the chip renders with the popup (its 40x58
												# height rides the header) and the related-card source
												# falls back to the live chain when no acting card was
												# tracked (the chip ALWAYS answers "which card is this
												# about" for OPTION / SELECT prompts)
												view.popup.set_title_art(view.select_flows._action_card_art(prompt))
								C.MSG_SELECT_CHAIN:
												var chains: Array = prompt.get("chains", [])
												# ROUND 30: an empty chain list is the engine's "no
												# responses available" pass window - auto-pass it
												# instead of opening a popup with nothing but a Pass
												# button (the battle-resolve "a lot of 'A/B player
												# may respond'" flood: each attack step asks BOTH
												# players; with nothing to respond with the answer
												# is always Pass).
												if chains.is_empty() and not bool(prompt.get("forced", false)):
																view.hud_mod._on_status_text("%s has no responses - passing" % view._side_name(int(prompt.get("player", 0))))
																view.driver.respond_i32(-1)
																return
												_show_chain_prompt(prompt)
								C.MSG_SELECT_UNSELECT_CARD:
												# ROUND 30: the multi-round release selection (ritual
												# tributes, kaiju-style releases ...) is picked BY THE
												# PLAYER, one card per round: click a card to pick it
												# (already-picked cards toggle back off), Finish ends
												# the selection. The old auto-answer picked the first
												# monsters left to right and the false-retry flag could
												# stop the duel on its second round (prompt 26).
												view.select_flows._present_unselect_prompt(prompt)
								C.MSG_SELECT_CARD, C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_SUM:
												# ROUND 29: tribute summons and synchro/xyz
												# materials are picked BY THE PLAYER (the old
												# auto-answer chose the first monsters left to
												# right) - the same glow / popup / Confirm flow a
												# SELECT_CARD pick uses
												view._pick_prompt = prompt
												if view.view != null:
																view.view.set_selectable_cards(prompt["cards"])
												view.select_flows._open_select_popup(prompt)
												view.select_flows._update_pick_panel()
								C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
												view._place_prompt = prompt
												if view.view != null:
																# the disabled-flag bitmask is built from the ASKED
																# player's perspective - self mode must pass that player
																view.view.set_zone_selection(int(prompt["flag"]), int(prompt["count"]), int(prompt["player"]))
												var count := int(prompt["count"])
												var place_header := _select_hint_text()
												if place_header.is_empty():
																place_header = "Pick %s zone(s)" % (str(count) if count > 1 else "a")
												# ROUND 47: the zone prompt renders as the centered BAR:
												# [title + message box] on the left, the CONFIRM button
												# right of them - a compact one-line bar, not a panel
												# ROUND 57: the zone bar carries the related effect
												# card's thumbnail when the place selection came from
												# a card of effect
												view.popup.show_place_bar(place_header,
																				"Click a highlighted zone - Esc tries to cancel",
																				count,
																				view.select_flows._action_card_art(prompt))
								C.MSG_SELECT_POSITION:
												view.select_flows._show_position_prompt(prompt)
								_:
												view.select_flows._auto_fallback_prompt(prompt)
												# auto-answered prompts never opened UI - return the
												# view to the turn player immediately (self mode)
												view.select_flows._restore_turn_perspective()


## ROUND 45: the OCG API name of a prompt id (the debug circle's
## popup-type label, e.g. "MSG_SELECT_CHAIN (16)").
func _popup_type_name(id: int) -> String:
				return "MSG_%s (%d)" % [C.MSG_NAMES.get(id, str(id)), id]


## ROUND 45/46: the debug circle's hover card - the CURRENT popup's
## type by the OCG API DEFINITION (message name + id), the UI mode that
## renders it, and whose answer the engine is waiting for. Tracks EVERY
## live prompt, including the idle / battle prompts that render through
## the phase console instead of the popup panel (the old hover read
## "No popup open" while the duel sat on MSG_SELECT_IDLECMD). While the
## pointer stays on the circle the card refreshes live.
func _update_popup_debug_tooltip() -> void:
				if view._popup_debug_label == null or not is_instance_valid(view._popup_debug_label):
								return
				var lines: Array[String] = []
				var mtype := ""
				if view.popup != null and is_instance_valid(view.popup):
								mtype = view.popup.message_type
				if view._live_prompt_id >= 0:
								if mtype.is_empty():
												mtype = _popup_type_name(view._live_prompt_id)
								lines.append("Current view.popup:  %s" % mtype)
								var mode_line := "(no view.popup panel - use the board / phase console)"
								if view.popup != null and is_instance_valid(view.popup) and view.popup.is_open():
												mode_line = view.popup.mode_name
								if view._live_prompt_id == C.MSG_SELECT_IDLECMD:
												mode_line += "  (idle: click cards / phase buttons)"
								elif view._live_prompt_id == C.MSG_SELECT_BATTLECMD:
												mode_line += "  (battle: attack / phase buttons)"
								lines.append("UI mode:  %s" % mode_line)
								var who := "player %d" % view._live_prompt_player
								if view.driver != null and view.driver.state != null and view._live_prompt_player in [0, 1]:
												who = view._side_name(view._live_prompt_player)
								lines.append("Waiting on:  %s's answer" % who)
				else:
								lines.append("No view.popup open")
								lines.append("Hover here while a view.popup is open to see its type")
								lines.append("(OCG API message name + id + UI mode)")
				if view._popup_debug_panel != null and is_instance_valid(view._popup_debug_panel):
								view._popup_debug_panel.visible = view._popup_debug_hovered
				view._popup_debug_label.text = "\n".join(lines)
				# keep the native tooltip as a fallback for touch / gamepad users
				if view._popup_debug_circle != null and is_instance_valid(view._popup_debug_circle):
								view._popup_debug_circle.tooltip_text = view._popup_debug_label.text


## ROUND 46: the live-prompt tracker feed - called for EVERY prompt the
## engine asks (panel-rendered or console-rendered) and cleared when the
## answer goes back, so the debug circle's hover card is always truthful.
func _note_live_prompt(prompt: Dictionary) -> void:
				view._live_prompt_id = int(prompt.get("id", -1))
				view._live_prompt_player = int(prompt.get("player", -1))
				if view._popup_debug_hovered:
										_update_popup_debug_tooltip()


## ROUND 46: the prompt was answered / cleared - no popup is live.
func _clear_live_prompt() -> void:
				view._live_prompt_id = -1
				view._live_prompt_player = -1
				if view._popup_debug_hovered:
										_update_popup_debug_tooltip()


## Short side labels for the response popup's location badges (whose
# hand / field the activatable card is on).
func _chain_side_names() -> Dictionary:
				if view.duel_mode == C.MODE_SELF:
								return {0: "A's", 1: "B's"}
				return {0: "Your", 1: "Opponent's"}


## Lead-in for the status line: whose main/battle phase it is.
func _prompt_side_label(prompt: Dictionary) -> String:
				if view.duel_mode == C.MODE_SELF:
								return "%s's turn" % view._side_name(int(prompt.get("player", 0)))
				return "Your main phase" if int(prompt.get("id", 0)) == C.MSG_SELECT_IDLECMD \
												else "Battle phase"


func _show_chain_prompt(prompt: Dictionary) -> void:
				# the centered response popup: one thumbnail per activatable card
				# with a location badge at the bottom, plus Pass. The title names
				# the RESPONDING side (self mode: both sides are the user's - the
				# window belongs to the side the engine asked, which is not
				# always the turn player; trigger effects of that side are legal
				# here even when they are not quick effects)
				var chains: Array = prompt["chains"]
				var side_names := _chain_side_names()
				var responder := int(prompt.get("player", 0))
				var who := view._side_name(responder)
				var title := "%s may respond" % who if view.duel_mode == C.MODE_SELF \
												else "A card can be activated in response"
				if bool(prompt.get("forced", false)):
								title = "%s - the activation is forced" % who
				# live card-state badges (negated / forbidden) ride on the
				# entries - the engine's status word per card
				_inject_card_states(chains)
				view.popup.open_chains(chains, bool(prompt.get("forced", false)), side_names, title,
												Vector2.ZERO, view.select_flows._acting_hand_band())


## Adds the live card-state word (status) onto every entry ref of a
## select / chain list so the popup thumbnails can badge negated /
## forbidden cards (round 29).
func _inject_card_states(refs: Array) -> void:
				if view.driver == null or view.driver.state == null:
								return
				for ref in refs:
								var r: Dictionary = ref
								if r is Dictionary and not r.has("status"):
												var card := view.driver.state.get_card(int(r.get("con", -1)),
																				int(r.get("loc", 0)) & ~C.LOCATION_OVERLAY, int(r.get("seq", 0)))
												r["status"] = int(card.live.get("status", 0)) if card != null else 0


# ============================================================
# PROMPT TEXT (decoded descriptions / select hints)
# ============================================================

## Decoded question text for a YESNO / EFFECTYN / OPTION prompt (the
## prompt's own `desc` number, with the card's name substituted).
func _desc_question(prompt: Dictionary) -> String:
				var desc := int(prompt.get("desc", 0))
				if desc == 0:
								return ""
				return CardDatabase.decode_description(desc, int(prompt.get("code", 0)))

## The tracked HINT_SELECTMSG text (cleared when the prompt it
## explains was answered).
func _select_hint_text() -> String:
				return view._last_select_hint

## A note line for option buttons: what to do + whose decision it is.
func _hint_note(prompt: Dictionary) -> String:
				return "%s's decision - pick the option you want" \
												% view._side_name(int(prompt.get("player", 0)))
