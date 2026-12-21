# scene/action_panel.gd
# Action-panel module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. The CARD ACTION PANEL (hover_on
# style) + PILE MENUS: card actions from the live prompt, pile context
# menus / activation popups and the pile viewer.
class_name SceneActionPanel
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

# ============================================================
# CARD ACTION PANEL (hover_on style) + PILE MENUS
# ============================================================

## Available commands for a card, derived from the LIVE prompt
## straight out of the driver (never a stale copy - the engine is the
## single source of what is allowed right now). Includes the FULL idle
## command set: summon, special summon (extra deck), set monster, set
## spell/trap, reposition, activate - plus attack in battle phase.
## ROUND 38: the "View" action is RETIRED (its faceup_icon left the
## action box per the user's request - hovering previews the card), and
## "Change position" carries the flip-summon icon.
func _build_card_actions(card: DuelCardView) -> Array:
				var actions: Array = []
				var prompt := view.driver.get_pending_prompt() if view.driver != null else {}
				if prompt.is_empty() and not view._idle_prompt.is_empty():
								prompt = view._idle_prompt
				elif prompt.is_empty() and not view._battle_prompt.is_empty():
								prompt = view._battle_prompt
				var pid := int(prompt.get("id", -1))
				if pid == C.MSG_SELECT_IDLECMD:
								actions.append_array(_actions_from_list("summon", "Normal Summon",
																"summon", "Normal Summon", prompt.get("summonable", []), card))
								actions.append_array(_actions_from_list("spsummon", "Special Summon",
																"spsummon", "Special Summon", prompt.get("spsummonable", []), card))
								actions.append_array(_actions_from_list("mset", "Set monster",
																"defset", "Set monster (face-down Defense)", prompt.get("msetable", []), card))
								actions.append_array(_actions_from_list("sset", "Set card",
																"set", "Set spell / trap", prompt.get("ssetable", []), card))
								actions.append_array(_actions_from_list("repos", "Change position",
																"repos", "Change position", prompt.get("repositionable", []), card))
								actions.append_array(_actions_from_list("activate", "Activate",
																"activate", "Activate effect", prompt.get("chains", []), card))
				elif pid == C.MSG_SELECT_BATTLECMD:
								actions.append_array(_actions_from_list("attack", "Attack",
																"attack", "Attack", prompt.get("attackable", []), card))
								actions.append_array(_actions_from_list("activate_battle", "Activate",
																"activate", "Activate effect", prompt.get("chains", []), card))
				# ROUND 38: no "View" action anymore (faceup_icon.png left the
				# box; hovering previews the card through the preview panel)
				return actions


func _actions_from_list(action_id: String, label: String, icon: String,
								tooltip: String, refs: Array, card: DuelCardView) -> Array:
				var out: Array = []
				for i in refs.size():
								var ref: Dictionary = refs[i]
								if _ref_matches_card(ref, card):
												out.append({
																				"id": "%s:%d" % [action_id, i],
																				"label": label,
																				"icon": icon,
																				"icon_hover": "%s_hover" % icon,
																				"icon_pressed": "%s_pressed" % icon,
																				"tooltip": tooltip,
												})
												break  # one icon per action kind (first entry)
				return out


## Match an engine card reference (idlecmd list entry, select list
## entry) to a clicked card view. The slot (con, loc, seq) is the
## primary key; ROUND 28 also accepts a same-controller same-location
## CODE match as a fallback so a drifted mirror slot never attaches
## one card's actions to another card (the reported "trap shows the
## summon action of the monster next to it"). The engine's code is
## authoritative and identical cards share actions either way.
func _ref_matches_card(ref: Dictionary, card: DuelCardView) -> bool:
				if int(ref.get("con", -1)) == card.con and int(ref.get("loc", -1)) == card.loc \
												and int(ref.get("seq", -1)) == card.seq:
								return true
				var ref_code := int(ref.get("code", 0))
				var card_code: int = card.code
				return ref_code != 0 and card_code != 0 and ref_code == card_code \
												and int(ref.get("con", -1)) == card.con and int(ref.get("loc", -1)) == card.loc


## Index of the {con, loc, seq} card reference inside a parsed select
## list, -1 when the clicked card is not part of that list. Falls back
## to a same-controller same-location CODE match (mirror drift guard -
## answering with the engine's list index for the RIGHT card).
func _find_card_ref_index(refs: Array, con: int, loc: int, seq: int, code: int = 0) -> int:
				for i in refs.size():
								var ref: Dictionary = refs[i]
								if int(ref.get("con", -1)) == con and int(ref.get("loc", -1)) == loc \
																and int(ref.get("seq", -1)) == seq:
												return i
				if code != 0:
								for i in refs.size():
												var ref2: Dictionary = refs[i]
												if int(ref2.get("code", 0)) == code and int(ref2.get("con", -1)) == con \
																				and int(ref2.get("loc", -1)) == loc:
																return i
				return -1


## Pile context: NOT a card list - "View ..." (plus "Activate" when
## the live idle / battle prompt lists activatable cards sitting in THIS
## pile - round 29: the glowing piles open straight into the activation
## popup). Then the popup shows the horizontal card scroll.
func _open_pile_menu(con: int, loc: int, pos: Vector2) -> void:
				if view.driver == null:
								return
				var pile_name: String = {
												C.LOCATION_DECK: "Deck", C.LOCATION_GRAVE: "Graveyard",
												C.LOCATION_REMOVED: "Banished", C.LOCATION_EXTRA: "Extra deck",
				}.get(loc, "Pile")
				var count: int = (view.driver.state.zones[con][loc] as Array).size()
				var side := view.opponent_nickname if con == 1 else view.local_nickname
				var entries: Array = []
				var activatables := _pile_activatables(con, loc)
				if not activatables.is_empty():
								entries.append({"id": "activate_pile", "label": "Activate (%d)" % activatables.size(),
																"tooltip": "Activate one of the activatable cards in this pile"})
				# ROUND 65: the pile's SPSUMMONABLE cards (the extra deck's fusion /
				# synchro / xyz / link monsters the engine says are summonable
				# RIGHT NOW) get their own entry - the engine already reported
				# them, the pile menu is the only place their cards can be
				# reached from
				var summonables := _pile_spsummonables(con, loc)
				if not summonables.is_empty():
					entries.append({"id": "summon_pile", "label": "Special Summon (%d)" % summonables.size(),
									"tooltip": "Special Summon one of the summonable monsters in this pile"})
				entries.append({"id": "view_pile", "label": "View %s (%d)" % [pile_name, count]})
				view.context_menu.open({"con": con, "loc": loc}, entries, pos,
												"%s - %s" % [pile_name, side])


## The activatable chain entries of the LIVE idle / battle prompt that
## sit in one pile: [{code, con, loc, seq, chain_index, status}].
func _pile_activatables(con: int, loc: int) -> Array:
				if view.driver == null or view.driver.state == null:
								return []
				var prompt := {}
				if not view._idle_prompt.is_empty():
								prompt = view._idle_prompt
				elif not view._battle_prompt.is_empty():
								prompt = view._battle_prompt
				if prompt.is_empty():
								return []
				var chains: Array = prompt.get("chains", [])
				var out: Array = []
				for i in chains.size():
								var ref: Dictionary = chains[i]
								if int(ref.get("con", -1)) == con \
																and (int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY) == loc:
												var entry: Dictionary = ref.duplicate()
												entry["chain_index"] = i
												out.append(entry)
				return out


## ROUND 65: the SPSUMMONABLE entries of the LIVE idle prompt that sit
## in one pile: [{code, con, loc, seq, summon_index, kind}] -
## summon_index is the index into the idle prompt's spsummonable list
## (the command-1 answer). The engine is the single source of what is
## summonable; this only collects by pile.
func _pile_spsummonables(con: int, loc: int) -> Array:
				if view.driver == null or view.driver.state == null:
								return []
				var prompt := {}
				if not view._idle_prompt.is_empty():
								prompt = view._idle_prompt
				elif not view._battle_prompt.is_empty():
								prompt = view._battle_prompt
				if prompt.is_empty():
								return []
				var refs: Array = prompt.get("spsummonable", [])
				var out: Array = []
				for i in refs.size():
								var ref: Dictionary = refs[i]
								var ref_loc := int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY
								if int(ref.get("con", -1)) == con and ref_loc == loc:
												var entry: Dictionary = ref.duplicate()
												entry["summon_index"] = i
												entry["kind"] = "spsummon"
												out.append(entry)
				return out


## ROUND 65: opens the SPECIAL SUMMON pick for one pile (the extra
## deck's monsters) - the same one-pick strip the pile activation
## uses; the entries' kind routes the answer to the SPSUMMONABLE
## list.
func _open_pile_summon(con: int, loc: int) -> void:
				if view.popup == null or not is_instance_valid(view.popup):
								return
				var summonables := _pile_spsummonables(con, loc)
				if summonables.is_empty():
								return
				view.prompts._inject_card_states(summonables)
				var pile_name: String = {
								C.LOCATION_DECK: "deck", C.LOCATION_GRAVE: "graveyard",
								C.LOCATION_REMOVED: "banished zone", C.LOCATION_EXTRA: "extra deck",
				}.get(loc, "pile")
				var whose := view._side_name(con)
				if not view._idle_prompt.is_empty():
								view.popup.set_message_type(view.prompts._popup_type_name(int(view._idle_prompt.get("id", 0))))
				elif not view._battle_prompt.is_empty():
								view.popup.set_message_type(view.prompts._popup_type_name(int(view._battle_prompt.get("id", 0))))
				view.popup.open_activation_pick(summonables,
								"Special Summon from %s's %s" % [whose, pile_name],
								"Pick ONE monster - it summons immediately")


## ROUND 65: the pile summon pick's Confirm: answer the live IDLE prompt
## with the picked spsummonable entry (command 1 - the same code the
## action panel's spsummon icon uses).
func _on_pile_summon_confirmed(summon_index: int) -> void:
				if summon_index < 0:
								return
				if view._idle_prompt.is_empty():
								return
				var refs: Array = view._idle_prompt.get("spsummonable", [])
				if summon_index < refs.size():
								view._action_card_code = int((refs[summon_index] as Dictionary).get("code", 0))
				view.driver.respond_command(1, summon_index)
				view.select_flows._clear_prompt_ui()


## The pile activation popup's Confirm: answer the live idle / battle
## prompt with the picked chain entry (idle: command 5; battle:
## command 0 - the same codes the action panel uses).
func _on_pile_activation_confirmed(chain_index: int) -> void:
				if chain_index < 0:
								return
				# ROUND 48: the pile activation's card becomes the acting card
				# (the follow-up prompts carry its chip - the same rule the
				# action-box picks follow)
				if not view._idle_prompt.is_empty():
								var chains_a: Array = view._idle_prompt.get("chains", [])
								if chain_index < chains_a.size():
												view._action_card_code = int((chains_a[chain_index] as Dictionary).get("code", 0))
								view.driver.respond_command(5, chain_index)
				elif not view._battle_prompt.is_empty():
								var chains_b: Array = view._battle_prompt.get("chains", [])
								if chain_index < chains_b.size():
												view._action_card_code = int((chains_b[chain_index] as Dictionary).get("code", 0))
								view.driver.respond_command(0, chain_index)
				else:
								return
				view.select_flows._clear_prompt_ui()


## Opens the activation popup for one pile (context menu entry).
func _open_pile_activation(con: int, loc: int) -> void:
				if view.popup == null or not is_instance_valid(view.popup):
								return
				var activatables := _pile_activatables(con, loc)
				if activatables.is_empty():
								return
				view.prompts._inject_card_states(activatables)
				var pile_name: String = {
												C.LOCATION_DECK: "deck", C.LOCATION_GRAVE: "graveyard",
												C.LOCATION_REMOVED: "banished zone", C.LOCATION_EXTRA: "extra deck",
				}.get(loc, "pile")
				var whose := view._side_name(con)
				# ROUND 45: the pile activation popup answers the live idle /
				# battle prompt - tag it with THAT message type
				if not view._idle_prompt.is_empty():
								view.popup.set_message_type(view.prompts._popup_type_name(int(view._idle_prompt.get("id", 0))))
				elif not view._battle_prompt.is_empty():
								view.popup.set_message_type(view.prompts._popup_type_name(int(view._battle_prompt.get("id", 0))))
				view.popup.open_activation_pick(activatables,
												"Activate from %s's %s" % [whose, pile_name],
												"Pick ONE card - it activates immediately")


func _on_context_action(action_id: String, card) -> void:
				if action_id == "view.view":
								if card is DuelCardView:
												view.view_bridge._show_in_preview((card as DuelCardView).code)
								return
				if action_id == "view_pile":
								_open_pile_viewer(int(card["con"]), int(card["loc"]))
								return
				if action_id == "activate_pile":
								_open_pile_activation(int(card["con"]), int(card["loc"]))
								return
				if action_id == "summon_pile":
								_open_pile_summon(int(card["con"]), int(card["loc"]))
								return
				var parts := action_id.split(":")
				if parts.size() != 2:
								return
				# ROUND 44: the acting card rides along - the "selection ... to
				# ..." popups that follow this action carry its thumbnail beside
				# their title (the player never loses the card they are acting on)
				# ROUND 59: the THUMBNAIL context is PROMPT-GATED (see
				# select_flows._action_card_art) - a related card only ever
				# shows for an EFFECT question, never for a regular tribute /
				# material / hand-limit / zone pick.
				if card is DuelCardView:
								view._action_card_code = (card as DuelCardView).code
				var kind := parts[0]
				var index := int(parts[1])
				match kind:
								"summon": view.driver.respond_command(0, index)
								"spsummon": view.driver.respond_command(1, index)
								"mset": view.driver.respond_command(3, index)
								"sset": view.driver.respond_command(4, index)
								"repos": view.driver.respond_command(2, index)
								"activate": view.driver.respond_command(5, index)
								"attack": view.driver.respond_command(1, index)
								"activate_battle": view.driver.respond_command(0, index)
				view.select_flows._clear_prompt_ui()


func _open_pile_viewer(con: int, loc: int) -> void:
				if view.driver == null:
								return
				var cards: Array = view.driver.state.zones[con][loc]
				# grave + banished are public; the deck is hidden even from its
				# owner (known_face still reveals the cards whose identity the
				# engine showed us); the extra deck is known to whoever's
				# perspective is ACTIVE right now (round 32: keyed on
				# view.perspective, not local_player - in self mode the view
				# swings between sides and each side knows ITS OWN extra deck,
				# not the far side's: A's extra must not show faces to B, and
				# B's own extra must show faces to B)
				var show_faces := loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED \
												or (loc == C.LOCATION_EXTRA and con == view.view.perspective)
				var reasons := loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED
				var owner_name := view.opponent_nickname if con == 1 else view.local_nickname
				view.pile_viewer.open_pile(con, loc, cards, owner_name, show_faces, reasons)


func _on_pile_inspect(code: int) -> void:
				if code != 0:
								view.view_bridge._show_in_preview(code)


## Card-art diagnostics from the view: most faces fell back to the
## cover = the images folder is missing / not configured. Say it once,
## with the fix (the deck editor's Settings dialog owns the folder).
func _on_art_status(missing: int, _loaded: int) -> void:
				var text := "Card art not found for %d cards (cover shown instead) - set your images folder in the editor's Settings (Images button)" % missing
				view.hud_mod._on_status_text(text)
