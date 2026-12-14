# scene/player_popup.gd
# Player-state / result module of the Duel scene (DuelScene) - split
# from duel_scene.gd, zero behavior change. The avatar-click state popup,
# the duel-finish result panel and the record save / discard flow.
class_name ScenePlayerPopup
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

# ============================================================
# PLAYER STATE POPUP (round 29 - avatar click)
# ============================================================

## ROUND 29: the plate / avatar click opens the player's NON-DEFAULT
## states with reasons: first-turn attack ban (duel rule), draw count
## this turn (with the causing card), summons used, attacks declared,
## the engine's own player hints (PHINT_DESC - "cannot attack" style
## ongoing restrictions) and the negated / forbidden field cards.
func _open_player_state_popup(p: int) -> void:
				if view.driver == null or view.driver.state == null:
								return
				if view._player_state_popup != null and is_instance_valid(view._player_state_popup):
								view._player_state_popup.queue_free()
								view._player_state_popup = null
				var s := view.driver.state
				var lines: Array[String] = []

				# turn / phase framing
				var turn_line := "%s's turn" % view._side_name(s.turn_player) if s.turn_player == p \
												else "Waiting - it is %s's turn" % view._side_name(s.turn_player)
				lines.append(turn_line + " - " + C.PHASE_NAMES.get(s.phase, "...")
												+ " (turn %d)" % (int(s.turn_count / 2.0) + 1))

				# first turn: no attacks unless the duel allows attack-first
				if s.turn_count == 1 and s.turn_player == p \
												and (s.flags & C.DUEL_ATTACK_FIRST_TURN) == 0:
								lines.append("Cannot attack - it is the FIRST TURN of the duel (duel rule)")

				# draw count this turn (default = 1)
				if s.turn_draws[p] != 1:
								var reason := " (normally 1 per turn)"
								if int(s.turn_draw_code) != 0:
												reason = " - by %s" % view.hud_mod._card_name(int(s.turn_draw_code))
								lines.append("Normal draw count this turn: %d%s" % [s.turn_draws[p], reason])

				# summons
				if s.turn_summons[p] > 0:
								lines.append("Normal Summon already used this turn (duel rule)")
				if s.turn_spsummons[p] > 0:
								lines.append("Special summons this turn: %d" % s.turn_spsummons[p])

				# attacks
				if s.turn_attacks[p] > 0:
								lines.append("Attacks declared this turn: %d" % s.turn_attacks[p])

				# engine player hints (ongoing restrictions from card effects)
				for value in s.player_hints[p]:
								var hint_text := CardDatabase.decode_description(int(value))
								if not hint_text.is_empty():
												lines.append("\u2022 " + hint_text)

				# negated / forbidden cards among the player's field cards
				for loc_f in [C.LOCATION_MZONE, C.LOCATION_SZONE]:
								for card in s.zones[p][loc_f]:
												if card == null:
																continue
												var status := int(card.live.get("status", 0))
												if (status & C.STATUS_DISABLED) != 0:
																lines.append("%s - its effects are negated" % view.hud_mod._card_name(card.code))
												elif (status & C.STATUS_FORBIDDEN) != 0:
																lines.append("%s - cannot be used" % view.hud_mod._card_name(card.code))

				if lines.size() == 1:
								lines.append("No non-default states - everything is normal")

				# build the popup panel near the plate (p=1 = top-left, p=0 top-right)
				var popup := PanelContainer.new()
				var style := StyleBoxFlat.new()
				style.bg_color = Color(0.04, 0.045, 0.06, 0.94)
				style.set_corner_radius_all(8)
				style.set_border_width_all(1)
				style.border_color = Color(1.0, 0.82, 0.35, 0.6)
				popup.add_theme_stylebox_override("panel", style)
				popup.z_index = 60
				var margin := MarginContainer.new()
				margin.add_theme_constant_override("margin_left", 14)
				margin.add_theme_constant_override("margin_top", 12)
				margin.add_theme_constant_override("margin_right", 14)
				margin.add_theme_constant_override("margin_bottom", 12)
				popup.add_child(margin)
				var box := VBoxContainer.new()
				box.add_theme_constant_override("separation", 4)
				margin.add_child(box)
				var title := Label.new()
				title.text = "%s - states" % view._plate_name(p)
				title.add_theme_font_size_override("font_size", 15)
				title.modulate = Color(1.0, 0.9, 0.6)
				box.add_child(title)
				for line in lines:
								var lbl := Label.new()
								lbl.text = line
								lbl.add_theme_font_size_override("font_size", 12)
								lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
								lbl.custom_minimum_size = Vector2(280, 0)
								box.add_child(lbl)
				var close_btn := Button.new()
				close_btn.text = "Close"
				close_btn.pressed.connect(func() -> void:
								popup.queue_free()
								view._player_state_popup = null
				)
				box.add_child(close_btn)
				popup.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT if p == 0 else Control.PRESET_TOP_LEFT)
				popup.offset_left = -330.0 if p == 0 else 10.0
				popup.offset_right = -10.0 if p == 0 else 330.0
				popup.offset_top = 44.0
				popup.grow_horizontal = Control.GROW_DIRECTION_BEGIN if p == 0 else Control.GROW_DIRECTION_END
				view.viewport_pane.add_child(popup)
				view._player_state_popup = popup


func _on_duel_finished(result: Dictionary) -> void:
				view.select_flows._clear_prompt_ui()
				# present once the played-back events drained
				view._pending_result = result
				if not view._timeline_active and view._event_queue.is_empty() and view._event_hold <= 0.0:
								var r := view._pending_result
								view._pending_result = {}
								_show_result(r)


func _show_result(result: Dictionary) -> void:
				var verdict := "It's a draw"
				match view.duel_mode:
								C.MODE_TAG:
												if result["winner"] == view.driver.local_player:
																verdict = "Your team won!"
												elif result["winner"] == 1 - view.driver.local_player:
																verdict = "Your team lost"
								C.MODE_SELF:
												if int(result["winner"]) in [0, 1]:
																verdict = "%s wins" % view._side_name(int(result["winner"]))
								_:
												if result["winner"] == view.driver.local_player:
																verdict = "You won!"
												elif result["winner"] == 1 - view.driver.local_player:
																verdict = "You lost"
				# ROUND 41: the win / lose stingers
				if verdict != "It's a draw":
								AudioManager.play_duel("win" if result["winner"] == view.driver.local_player else "lose")
				var reason_text: String = C.WIN_REASONS.get(int(result["reason"]), "")
				# ROUND 34: an explicit DRAW state - the engine's draw verdict
				# (winner 2 / level duel) keeps the "It's a draw" verdict and
				# gets its own reason text instead of an empty one
				if int(result["winner"]) == 2 and reason_text.is_empty():
								reason_text = "the duel ended in a draw"
				# ROUND 32: an effect win NAMES the winning card (Exodia-style)
				var win_cause := int(result.get("win_cause", 0))
				if int(result["reason"]) == 3 and win_cause != 0:
								reason_text += " - %s" % view.hud_mod._card_name(win_cause)
				var lp_line := ""
				if view.driver != null and view.driver.state != null:
								lp_line = "Final LP - %s: %d, %s: %d" % [
																view.local_nickname, int(view.driver.state.lp[0]),
																view.opponent_nickname, int(view.driver.state.lp[1])]
				view.result_label.text = "%s\n%s\n%s" % [verdict, reason_text, lp_line]
				# ROUND 38: replay playback hides the record save row (the replay
				# IS the record - nothing to save)
				if view.result_save_row != null:
								view.result_save_row.visible = not view._replay_mode
								view.record_status.visible = not view._replay_mode
				if view._replay_mode:
								view.result_label.text = "%s\n%s\n%s\nREPLAY FINISHED" % [verdict, reason_text, lp_line]
				# ROUND 47: the record prompt - a GIVEN name saves the record (history
				# + replay); an empty name AUTO-DISCARDS it (nothing is saved by date)
				view._record_discarded = false
				view.result_save_edit.text = ""
				view.result_save_edit.placeholder_text = "Record name (leave empty to discard)"
				view.record_status.text = "Name the duel record to save it - an empty name discards it."
				view.result_banner.visible = true
				# ROUND 48: re-center the panel AT SHOW TIME - its content
				# (the verdict lines) grew AFTER the build-time preset was
				# applied, so the old anchors left the panel's TOP-LEFT at the
				# view center ("currently its top left corner at center, but
				# should its center at the scene center"). The panel now
				# re-solves its size and centers its CONTENT rect, with
				# deferred passes for the minimum sizes to settle.
				_center_result_banner()


## ROUND 48: sizes the result banner to its (grown) content and puts its
## CENTER exactly on the pane's center (two deferred passes - the
## label's minimum size settles a frame after the text lands).
func _center_result_banner() -> void:
				if view.result_banner == null or not is_instance_valid(view.result_banner):
								return
				var pane := view.viewport_pane
				if pane == null:
								return
				for i in 3:
						if i > 0:
								await view.get_tree().process_frame
						if not is_instance_valid(view.result_banner) or not view.result_banner.visible:
								return
						view.result_banner.custom_minimum_size = Vector2(0, 0)
						view.result_banner.reset_size()
						view.result_banner.size = view.result_banner.get_combined_minimum_size()
						view.result_banner.position = (pane.size - view.result_banner.size) * 0.5


## ROUND 47 - the record save handler: a GIVEN name saves BOTH the human
## history record and the replay under that name; an empty name discards
## everything (the duel no longer auto-saves a dated record / replay).
func _on_save_record_pressed() -> void:
				if view.driver == null or view.driver.history == null:
								view.record_status.text = "No record available for this duel."
								return
				var rec_name := view.result_save_edit.text.strip_edges()
				if rec_name.is_empty():
								view.record_status.text = "Record discarded - enter a name first to save it."
								_discard_record_now()
								return
				var path: String = view.driver.history.save_as(rec_name)
				var replay_name := ""
				if view.driver != null:
								replay_name = view.driver.save_replay_as(rec_name)
				if path.is_empty() and replay_name.is_empty():
								view.record_status.text = "Saving the record failed."
				else:
								var note := "Record saved: %s" % rec_name
								if not replay_name.is_empty():
												note += "  (history + replay)"
								view.record_status.text = note


## ROUND 47: auto-discard - drop the unsaved replay record (no dated
## files pile up when the panel closes without a name).
func _discard_record_now() -> void:
				view._record_discarded = true
				if view.driver != null:
								view.driver.discard_replay()
