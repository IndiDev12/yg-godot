# scene/hud.gd
# HUD module of the Duel scene (DuelScene) - split from duel_scene.gd,
# zero behavior change. Builds the overlaid HUD (plates, LP bars, phase
# line, menu / surrender / debug buttons, result banner skeleton) and
# owns the HUD STATE refreshers (turn/phase text, phase button states,
# thinking bubbles, LP snap, status line).
class_name SceneHUD
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

# ============================================================
# HUD (overlaid on the 3D view - shares the pane's space)
# ============================================================

func _build_hud() -> void:
				view.hud = Control.new()
				view.hud.name = "Hud"
				view.hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				view.hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
				view.viewport_pane.add_child(view.hud)

				# top bar: opponent plate | turn/phase | player plate
				var top := HBoxContainer.new()
				top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
				top.offset_left = 8.0
				top.offset_right = -8.0
				top.offset_top = 6.0
				top.mouse_filter = Control.MOUSE_FILTER_IGNORE
				top.add_theme_constant_override("separation", 12)
				view.hud.add_child(top)

				top.add_child(_make_plate(1))
				var center := VBoxContainer.new()
				center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				center.alignment = BoxContainer.ALIGNMENT_CENTER
				center.mouse_filter = Control.MOUSE_FILTER_IGNORE
				top.add_child(center)
				view.turn_label = Label.new()
				view.turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				view.turn_label.add_theme_font_size_override("font_size", 16)
				view.turn_label.text = "Turn 1"
				center.add_child(view.turn_label)
				view.phase_label = Label.new()
				view.phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				view.phase_label.add_theme_font_size_override("font_size", 13)
				view.phase_label.modulate = Color(1, 1, 1, 0.7)
				view.phase_label.text = "Draw"
				center.add_child(view.phase_label)
				# ROUND 34: the turn clock ("You 3:45 - Opp 4:12", the active side
				# bright, low clocks red) - visible only when a time limit is set
				view.timer_label = Label.new()
				view.timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				view.timer_label.add_theme_font_size_override("font_size", 12)
				view.timer_label.modulate = Color(1, 1, 1, 0.55)
				view.timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				view.timer_label.text = ""
				center.add_child(view.timer_label)
				top.add_child(_make_plate(0))

				view.status_label = Label.new()
				view.status_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
				view.status_label.offset_top = 44.0
				view.status_label.offset_left = 8.0
				view.status_label.offset_right = -8.0
				view.status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				view.status_label.add_theme_font_size_override("font_size", 14)
				view.status_label.modulate = Color(1, 1, 1, 0.75)
				view.status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				view.status_label.text = ""
				view.hud.add_child(view.status_label)

				# menu button (top-right)
				view.menu_button = Button.new()
				view.menu_button.text = "Menu"
				view.menu_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
				view.menu_button.offset_left = -92.0
				view.menu_button.offset_right = -8.0
				view.menu_button.offset_top = 6.0
				view.menu_button.offset_bottom = 34.0
				view.menu_button.pressed.connect(view.navigation._on_menu_pressed)
				view.hud.add_child(view.menu_button)

				# ROUND 32/34: SURRENDER button (top-right, left of Debug) - ends
				# the duel with the surrender finish state (the finish panel then
				# offers the record save/discard, like EDOPro). In SELF mode the
				# side whose TURN it is surrenders (playing both sides, whoever
				# is acting gives up); in practice mode it is the local player.
				var surrender_button := Button.new()
				surrender_button.text = "Surrender"
				surrender_button.tooltip_text = "Give up this duel - self mode: the side whose turn it is surrenders"
				surrender_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
				surrender_button.offset_left = -252.0
				surrender_button.offset_right = -168.0
				surrender_button.offset_top = 6.0
				surrender_button.offset_bottom = 34.0
				surrender_button.pressed.connect(view.navigation._on_surrender_pressed)
				view.hud.add_child(surrender_button)

				# ROUND 41 (settings split): the DUEL SETTINGS button (top-right,
				# left of Surrender) - the duel-only options panel
				var duel_settings_button := Button.new()
				duel_settings_button.text = "Duel Settings"
				duel_settings_button.tooltip_text = "Duel-only settings: music, sounds, animation speed, zone texts, phase console"
				duel_settings_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
				duel_settings_button.offset_left = -360.0
				duel_settings_button.offset_right = -260.0
				duel_settings_button.offset_top = 6.0
				duel_settings_button.offset_bottom = 34.0
				duel_settings_button.pressed.connect(func() -> void:
								if view.settings_panel != null:
												view.settings_panel.open()
				)
				view.hud.add_child(duel_settings_button)

				# debug console button (top-right, left of Menu)
				var debug_button := Button.new()
				debug_button.text = "Debug"
				debug_button.tooltip_text = "Duel debug console [F12]: recorded events, prompts, responses, engine logs, mirror verification + JSONL dump"
				debug_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
				debug_button.offset_left = -160.0
				debug_button.offset_right = -100.0
				debug_button.offset_top = 6.0
				debug_button.offset_bottom = 34.0
				debug_button.pressed.connect(func() -> void: view.navigation._toggle_debug_panel())
				view.hud.add_child(debug_button)

				# result banner (hidden). ROUND 38: TRUE centering - the
				# PRESET_CENTER + PRESET_MODE_MINSIZE pair sizes the panel to its
				# content and centers the CONTENT rect (the old plain CENTER
				# preset left the panel's top-left AT the view center, so the
				# win / lose / draw panel read off-center - the user's report)
				view.result_banner = PanelContainer.new()
				view.result_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER,
												Control.PRESET_MODE_MINSIZE)
				view.result_banner.pivot_offset = Vector2.ZERO
				# above every root-level overlay (debug console / settings)
				view.result_banner.z_index = 70
				view.result_banner.visible = false
				var margin := MarginContainer.new()
				margin.add_theme_constant_override("margin_left", 24)
				margin.add_theme_constant_override("margin_top", 16)
				margin.add_theme_constant_override("margin_right", 24)
				margin.add_theme_constant_override("margin_bottom", 16)
				view.result_banner.add_child(margin)
				var vbox := VBoxContainer.new()
				vbox.add_theme_constant_override("separation", 10)
				margin.add_child(vbox)
				view.result_label = Label.new()
				view.result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				view.result_label.add_theme_font_size_override("font_size", 22)
				vbox.add_child(view.result_label)
				# ROUND 32: the record save row (EDOPro-style: when the duel
				# finishes, ask the user to SAVE the record (rename it) or
				# DISCARD it). ROUND 38: kept as a member - replay playback hides
				# it (the replay IS the record)
				var save_row := HBoxContainer.new()
				save_row.add_theme_constant_override("separation", 8)
				vbox.add_child(save_row)
				view.result_save_row = save_row
				view.result_save_edit = LineEdit.new()
				view.result_save_edit.custom_minimum_size = Vector2(280, 0)
				view.result_save_edit.placeholder_text = "Record name"
				save_row.add_child(view.result_save_edit)
				var save_btn := Button.new()
				save_btn.text = "Save record"
				save_btn.pressed.connect(view.player_popup._on_save_record_pressed)
				save_row.add_child(save_btn)
				# ROUND 47: the DISCARD button is GONE - the record is AUTO-DISCARDED
				# unless it is saved under a GIVEN name (empty name = discard)
				view.record_status = Label.new()
				view.record_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				view.record_status.add_theme_font_size_override("font_size", 12)
				vbox.add_child(view.record_status)
				var row := HBoxContainer.new()
				row.alignment = BoxContainer.ALIGNMENT_CENTER
				row.add_theme_constant_override("separation", 10)
				vbox.add_child(row)
				var back_btn := Button.new()
				back_btn.text = "Back to Menu"
				back_btn.pressed.connect(view.navigation._goto_menu)
				row.add_child(back_btn)
				var close_btn := Button.new()
				close_btn.text = "Close"
				close_btn.pressed.connect(func() -> void:
								view.result_banner.visible = false
								# unsaved on close = auto-discarded (no date-named leftovers)
								view.player_popup._discard_record_now())
				row.add_child(close_btn)
				# ROUND 47: the finish / record panel hangs on the VIEWPORT PANE -
				# PRESET_CENTER then centers it on the actual duel VIEW (the scene
				# root includes the settings strip, which pulled the banner off the
				# visible center)
				view.viewport_pane.add_child(view.result_banner)

## The PHASE BUTTONS are the 3D BILLBOARD CONSOLE between the two
## players' fields now (duel_view_3d.gd: one floating pill row - SP /
## DP / M1 / BP / M2 / EP - real 3D buttons with Area3D picking, facing
## the camera). The current phase is lit, BP / M2 / EP click through
## the engine's idle / battle prompts exactly when allowed.
##
## Phase transitions from the console / the B / M / E keys. The command must
## match the LIVE prompt (idle vs battle select); "to end phase" is
## command 7 from idle but 3 from battle.
func _on_phase_button(command: int) -> void:
				if view.driver == null:
								return
				match command:
								6:
												if view._idle_prompt.is_empty():
																return
												view.driver.respond_command(6)
								2:
												if view._battle_prompt.is_empty():
																return
												view.driver.respond_command(2)
								7:
												if not view._battle_prompt.is_empty():
																view.driver.respond_command(3)
												elif not view._idle_prompt.is_empty():
																view.driver.respond_command(7)
												else:
																return
								_:
												return
				view.select_flows._clear_prompt_ui()


## One player plate: avatar circle + name + life point bar (a progress
## bar expanded in width, exactly the spec's suggestion) + LP number.
## ROUND 29: the whole plate is CLICKABLE - it opens the player state
## popup (non-default states + reasons: cannot attack / first turn /
## draw counts ...).
func _make_plate(p: int) -> VBoxContainer:
				var plate := VBoxContainer.new()
				plate.custom_minimum_size = Vector2(190, 0)
				plate.add_theme_constant_override("separation", 2)

				var header := HBoxContainer.new()
				header.add_theme_constant_override("separation", 8)
				header.mouse_filter = Control.MOUSE_FILTER_IGNORE
				plate.add_child(header)

				# avatar: circle with the initial
				var avatar := PanelContainer.new()
				avatar.custom_minimum_size = Vector2(30, 30)
				var style := StyleBoxFlat.new()
				style.bg_color = Color(0.75, 0.6, 0.18) if p == 0 else Color(0.45, 0.2, 0.5)
				style.set_corner_radius_all(15)
				avatar.add_theme_stylebox_override("panel", style)
				var initial := Label.new()
				initial.text = "Y" if p == 0 else "O"
				initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				initial.add_theme_font_size_override("font_size", 15)
				avatar.add_child(initial)
				header.add_child(avatar)

				view.name_labels[p] = Label.new()
				(view.name_labels[p] as Label).text = "Player" if p == 0 else "Opponent"
				(view.name_labels[p] as Label).add_theme_font_size_override("font_size", 14)
				(view.name_labels[p] as Label).size_flags_horizontal = Control.SIZE_EXPAND_FILL
				header.add_child(view.name_labels[p])

				var bar := ProgressBar.new()
				bar.min_value = 0
				bar.max_value = 8000
				bar.value = 8000
				bar.show_percentage = false
				bar.custom_minimum_size = Vector2(0, 14)
				bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				plate.add_child(bar)
				view.lp_bars[p] = bar

				# ROUND 38: the DYNAMIC RICH TEXT line UNDER the life bar - the
				# live LP value plus the last change (colored delta + why), the
				# ONLY animation-bearing HUD element left (the bar itself snaps)
				var lp := RichTextLabel.new()
				lp.bbcode_enabled = true
				lp.fit_content = true
				lp.scroll_active = false
				lp.custom_minimum_size = Vector2(0, 16)
				lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lp.append_text("8000 LP")
				plate.add_child(lp)
				view.lp_labels[p] = lp
				view.lp_rich.append(lp)

				# ROUND 41/42: the THINKING BUBBLE under the LP line - hidden
				# until the engine pauses awaiting THIS side's response (its
				# three dots animate in _process while it shows)
				var bubble := PanelContainer.new()
				var bstyle := StyleBoxFlat.new()
				bstyle.bg_color = Color(0.05, 0.055, 0.075, 0.92)
				bstyle.set_corner_radius_all(9)
				bstyle.set_border_width_all(1)
				bstyle.border_color = Color(1.0, 0.82, 0.35, 0.45)
				bubble.add_theme_stylebox_override("panel", bstyle)
				bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
				bubble.visible = false
				var brow := HBoxContainer.new()
				brow.add_theme_constant_override("separation", 3)
				brow.mouse_filter = Control.MOUSE_FILTER_IGNORE
				bubble.add_child(brow)
				var btxt := Label.new()
				btxt.text = "I'm thinking"
				btxt.add_theme_font_size_override("font_size", 11)
				btxt.modulate = Color(1, 1, 1, 0.75)
				brow.add_child(btxt)
				var dots: Array[Label] = []
				for di in 3:
								var dot := Label.new()
								dot.text = "\u2022"
								dot.add_theme_font_size_override("font_size", 14)
								dot.modulate = Color(1, 0.85, 0.4, 0.0)
								brow.add_child(dot)
								dots.append(dot)
				plate.add_child(bubble)
				view._thinking_bubbles[p] = bubble
				view._thinking_dots[p] = dots

				# ROUND 29: a transparent click layer over the whole plate opens
				# the player state popup ("let user able to click on player avatar,
				# so that shows popup of current player's non-default states")
				var click := Button.new()
				click.flat = true
				click.text = ""
				click.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				click.mouse_filter = Control.MOUSE_FILTER_STOP
				click.tooltip_text = "Player states - click for details"
				click.pressed.connect(func() -> void:
								view.player_popup._open_player_state_popup(p)
				)
				plate.add_child(click)
				return plate


# ============================================================
# HUD STATE
# ============================================================

func _card_name(code: int) -> String:
				var data := CardDatabase.get_card(code)
				if data.is_empty():
								return "Card %d" % code
				return str(data.get("name", "Card %d" % code))


func _refresh_hud_static() -> void:
				if view.driver == null or view.driver.state == null:
								return
				var s := view.driver.state
				view.turn_label.text = "Turn %d - %s" % [int(s.turn_count / 2.0) + 1,
												view._side_name(s.turn_player)]
				view.phase_label.text = C.PHASE_NAMES.get(s.phase, "...")
				(view.name_labels[0] as Label).text = view._plate_name(0)
				(view.name_labels[1] as Label).text = view._plate_name(1)
				for p in 2:
								(view.lp_bars[p] as ProgressBar).max_value = maxf(1.0, float(view.driver.config.get("lp", 8000)))
								_animate_lp()
				# highlight whoever's turn it is (self mode: the active side the
				# camera just flipped to; tag: the whole active team)
				for p in 2:
								var label := view.name_labels[p] as Label
								label.modulate = Color(1.0, 0.88, 0.45, 1.0) if p == s.turn_player \
																else Color(1, 1, 1, 0.6)


## Phase console state: the current phase lit, the engine-allowed
## transitions enabled - all on the 3D BILLBOARD BUTTONS now.
func _update_phase_bar() -> void:
				if view.driver == null or view.driver.state == null or view.view == null:
								return
				var s := view.driver.state
				var my_idle := not view._idle_prompt.is_empty()
				var my_battle := not view._battle_prompt.is_empty()
				view.view.set_phase_button_states(
												_phase_group(s.phase),
												my_idle and bool(view._idle_prompt.get("to_bp", false)),
												my_battle and bool(view._battle_prompt.get("to_m2", false)),
												(my_idle and bool(view._idle_prompt.get("to_ep", false))) \
																				or (my_battle and bool(view._battle_prompt.get("to_ep", false))))


## Maps the core's fine-grained phase consts onto the bar's 6 groups.
func _phase_group(phase: int) -> int:
				match phase:
								C.PHASE_DRAW: return C.PHASE_DRAW
								C.PHASE_STANDBY: return C.PHASE_STANDBY
								C.PHASE_MAIN1: return C.PHASE_MAIN1
								C.PHASE_BATTLE_START, C.PHASE_BATTLE_STEP, C.PHASE_DAMAGE, \
								C.PHASE_DAMAGE_CAL, C.PHASE_BATTLE:
												return C.PHASE_BATTLE
								C.PHASE_MAIN2: return C.PHASE_MAIN2
								C.PHASE_END: return C.PHASE_END
				return C.PHASE_MAIN1


## ROUND 41/42: shows / hides one side's thinking bubble (the engine
## awaits that side's response).
func _set_thinking(p: int, on: bool) -> void:
				for side in 2:
								var bub := view._thinking_bubbles.get(side) as PanelContainer
								if bub == null:
												continue
								if side == p and on:
												bub.visible = true
												continue
								bub.visible = false
								var dots: Array = view._thinking_dots.get(side, [])
								for dot in dots:
												(dot as Label).modulate = Color(1, 0.85, 0.4, 0.0)


## ROUND 38: the LP plate refresh - NO tween (the user's no-extra-tweens
## rule): the bar snaps to the live value. ROUND 41/42: the rich delta
## line is RETIRED - the plate keeps a plain LP number (the last change
## rides the per-event sounds + the banner instead).
func _animate_lp() -> void:
				if view.driver == null or view.driver.state == null:
								return
				for p in 2:
								var target: int = view.driver.state.lp[p]
								var bar := view.lp_bars[p] as ProgressBar
								bar.value = float(target)
								var label := view.lp_labels[p] as RichTextLabel
								if label == null:
												continue
								label.clear()
								label.append_text("%d LP" % target)
								view._lp_shown[p] = target


## ROUND 38: records one LP change for the rich line (the why text rides
## the message kind). Called from _play_event's LP family.
func _note_lp_change(p: int, delta: int, why: String) -> void:
				view._lp_delta[p] = delta
				view._lp_delta_why[p] = why


func _on_status_text(text: String) -> void:
				if view.status_label != null:
								view.status_label.text = text
