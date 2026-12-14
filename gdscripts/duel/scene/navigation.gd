# scene/navigation.gd
# Input / navigation module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. The outside-click popup closing,
# keyboard routing (_unhandled_input), surrender / debug toggles and
# the menu / home-scene transitions.
class_name SceneNavigation
extends RefCounted

const HOME_SCENE := "res://scenes/Home.tscn"

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

## Outside-click popup closing: ANY press that does not land on an open
## popup closes it (context menu, action panel, pile viewer). Runs in
## _input - BEFORE the GUI / 3D physics picking - so the same click that
## closes a popup still reaches the card under the cursor (opening the
## next menu), exactly like the classic duel field.
func _input(event: InputEvent) -> void:
				if not (event is InputEventMouseButton and event.pressed):
								return
				var pos: Vector2 = (event as InputEventMouseButton).position
				if view.context_menu != null and view.context_menu.is_open() \
												and not _click_in_control(view.context_menu, pos):
								view.context_menu._close()
				if view.action_panel != null and view.action_panel.is_open() \
												and not _click_in_control(view.action_panel, pos):
								view.action_panel.close()
				if view.pile_viewer != null and is_instance_valid(view.pile_viewer) and view.pile_viewer.is_open() \
												and not _click_in_control(view.pile_viewer, pos):
								view.pile_viewer.close_viewer()
				if view._player_state_popup != null and is_instance_valid(view._player_state_popup) \
												and not _click_in_control(view._player_state_popup, pos):
								view._player_state_popup.queue_free()
								view._player_state_popup = null


## True when the window-space press position lands inside the control.
func _click_in_control(control: Control, window_pos: Vector2) -> bool:
				var rect := control.get_global_rect()
				return window_pos.x >= rect.position.x and window_pos.y >= rect.position.y \
												and window_pos.x <= rect.end.x and window_pos.y <= rect.end.y


# ============================================================
# INPUT (keyboard focus + transitions, menus)
# ============================================================

## ROUND 32 - surrender: end the duel now with the surrender finish
## state (the finish panel then offers the record save/discard).
## ROUND 38: replays cannot surrender - the record owns the duel.
func _on_surrender_pressed() -> void:
				if view._replay_mode:
								return
				if view.driver == null or not view.driver.running:
								return
				view.driver.surrender()


## Shows / hides the duel debug console (also the top-right Debug
## button).
func _toggle_debug_panel() -> void:
				if view.debug_panel == null:
								return
				view.debug_panel.toggle()


## Keyboard routing through _unhandled_input (NOT _unhandled_key_input:
## that one only fires along the GUI FOCUS chain - with no control
## focused, NONE of the duel keys reached the scene: F12 never opened
## the debug console, Tab / arrows / Enter / B / M / E / Esc were all
## dead until some 2D button happened to be clicked first).
func _unhandled_input(event: InputEvent) -> void:
				if event is InputEventKey and event.pressed and not event.echo \
												and event.keycode == KEY_F12:
								_toggle_debug_panel()
								view.get_viewport().set_input_as_handled()
								return
				if view.view == null or not is_instance_valid(view.view):
								return
				if event is InputEventKey and event.pressed and not event.echo:
								match event.keycode:
												KEY_TAB:
																if event.shift_pressed:
																				view.view.focus_previous()
																else:
																				view.view.focus_next()
																view.accept_event()
												KEY_ENTER, KEY_KP_ENTER:
																view.view.trigger_focused()
																view.accept_event()
												KEY_LEFT:
																view.view.focus_direction(Vector2(-1, 0))
																view.accept_event()
												KEY_RIGHT:
																view.view.focus_direction(Vector2(1, 0))
																view.accept_event()
												KEY_UP:
																view.view.focus_direction(Vector2(0, -1))
																view.accept_event()
												KEY_DOWN:
																view.view.focus_direction(Vector2(0, 1))
																view.accept_event()
												KEY_ESCAPE:
																if view.action_panel != null and view.action_panel.is_open():
																				view.action_panel.close()
																elif view.pile_viewer != null and view.pile_viewer.is_open():
																				view.pile_viewer.close_viewer()
																elif view.context_menu.is_open():
																				view.context_menu._close()
																elif view.videos != null and view.videos.is_playing():
																				view.videos.stop()
																elif not view._pick_prompt.is_empty():
																				# cancelable card picks answer -1; forced ones say so
																				if bool(view._pick_prompt.get("cancelable", false)):
																								view.driver.respond_i32(-1)
																								view.select_flows._clear_prompt_ui()
																				else:
																								view.hud_mod._on_status_text("This selection cannot be cancelled")
																elif not view._unselect_prompt.is_empty():
																				# release selection: -1 finishes when the core
																				# allows it (finishable / cancelable)
																				if bool(view._unselect_prompt.get("finishable", false)) \
																												or bool(view._unselect_prompt.get("cancelable", false)):
																								view.driver.respond_i32(-1)
																								view.select_flows._clear_prompt_ui()
																				else:
																								view.hud_mod._on_status_text("Pick a card first - this selection cannot be cancelled")
																elif not view._place_prompt.is_empty():
																				# zone picks: the core accepts -1 only when the
																				# select is cancelable - otherwise it re-asks once
																				view.driver.respond_i32(-1)
																				view.hud_mod._on_status_text("Trying to cancel the zone selection...")
																view.accept_event()
												KEY_B:
																# phase shortcuts: B = to battle, M = to main 2,
																# E = end turn (same rules as the phase bar)
																if not view._idle_prompt.is_empty() and bool(view._idle_prompt.get("to_bp", false)):
																				view.hud_mod._on_phase_button(6)
																				view.accept_event()
												KEY_M:
																if not view._battle_prompt.is_empty() and bool(view._battle_prompt.get("to_m2", false)):
																				view.hud_mod._on_phase_button(2)
																				view.accept_event()
												KEY_E:
																if not view._idle_prompt.is_empty() and bool(view._idle_prompt.get("to_ep", false)):
																				view.hud_mod._on_phase_button(7)
																				view.accept_event()
																elif not view._battle_prompt.is_empty() and bool(view._battle_prompt.get("to_ep", false)):
																				view.hud_mod._on_phase_button(7)
																				view.accept_event()


# ============================================================
# NAVIGATION
# ============================================================

func _on_menu_pressed() -> void:
				if view.driver != null:
								view.driver.shutdown()
				_goto_menu()


func _goto_menu() -> void:
				# ROUND 41: back to the menu's own music context
				AudioManager.play_context("main_menu")
				# keep the wallpaper layer alive across the scene switch (same
				# pattern as the Home menu)
				var layer := view.get_node_or_null("WallpaperLayer") as Control
				if layer != null and is_instance_valid(layer):
								layer.reparent(view.get_tree().root)
								view.get_tree().root.move_child(layer, 0)
				view.get_tree().change_scene_to_file(HOME_SCENE)
