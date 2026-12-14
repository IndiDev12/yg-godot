# phase_console.gd - the HBox3D phase-button console between the fields.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DPhaseConsole
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


# ---- PHASE CONSOLE (a custom HBox3D between the two fields) ----
## ROUND 36: the pill row is the custom 3D HBox container (HBox3D)
## sitting IN the strip between the two players' fields, and every
## button is a textured BILLBOARD SPRITE (Sprite3D - the engine itself
## rotates it to face the camera, the glossy pill texture renders
## unshaded at full detail) with an Area3D collider so it is picked by
## interactions exactly like a regular UI button.
const PHASE_BTN_W := 0.66


## ROUND 44: the pills render a little bit THICKER (the user's
## "currently phases buttons are vertically thin, make them a little
## but thicker") - the theme's pill texture is a wide 620x135 strip
## (world height 0.144 at the 0.66 width), so the sprite stretches
## 1.5x vertically to ~0.22 tall and the collider follows.
const PHASE_BTN_H := 0.30


const PHASE_BTN_GAP := 0.15


const PHASE_PILL_STRETCH := 1.5


## The console's height in the center strip: ROUND 38 - the pills sit
## ALMOST ON the mat (0.04, down from 0.09 - the user's "the phase
## buttons container still floats slightly, move it down more"), their
## billboard tilt laying the pill flat into the strip like an inlay.
const PHASE_STRIP_Y := 0.04


const PHASE_TINT_BASE := Color(0.42, 0.62, 0.95, 1.0)


const PHASE_TINT_LIT := Color(0.60, 0.79, 1.0, 1.0)


## ROUND 41: the red family - the console reads RED while the OPPONENT
## (player B) holds the turn, blue while the local player does
const PHASE_TINT_BASE_RED := Color(0.90, 0.42, 0.42, 1.0)


const PHASE_TINT_LIT_RED := Color(1.0, 0.55, 0.46, 1.0)


## ROUND 30/36: the current phase's button reads AT A GLANCE - a vivid
## blue tint + a slow breathing pulse (Sprite3D has no emission; the
## tint rides the modulate so the glossy texture stays visible).
const PHASE_TINT_ACTIVE := Color(0.30, 0.62, 1.0, 1.0)


const PHASE_TINT_ACTIVE_RED := Color(0.98, 0.33, 0.28, 1.0)


# ============================================================
# PHASE CONSOLE (the custom HBox3D container between the fields)
# ============================================================
## ROUND 36: the phase console is the custom 3D HBox CONTAINER (HBox3D)
## sitting IN the strip between the two players' fields - not a floating
## bar above the mat. Every button is a textured BILLBOARD SPRITE
## (Sprite3D: the engine itself rotates the quad to face the camera, so
## the glossy pill texture renders unshaded and undistorted from either
## side) with an Area3D collider, hover / press / click states - picked
## by interactions exactly like a regular UI button.
## Pill order left-to-right: SP DP M1 BP M2 EP (the reference bar).
func _build_phase_console() -> void:
				view.phase_console = HBox3D.new()
				view.phase_console.name = "PhaseConsole"
				view.phase_console.position = Vector3(0.0, PHASE_STRIP_Y, 0.0)
				view.phase_console.separation = PHASE_BTN_GAP
				view.buttons_root.add_child(view.phase_console)
				var defs := [
								["SP", C.PHASE_STANDBY, -1],
								["DP", C.PHASE_DRAW, -1],
								["M1", C.PHASE_MAIN1, -1],
								["BP", C.PHASE_BATTLE, 6],
								["M2", C.PHASE_MAIN2, 2],
								["EP", C.PHASE_END, 7],
				]
				for i in defs.size():
								var btn := _make_phase_button(str(defs[i][0]), int(defs[i][2]))
								btn.set_meta("box_width", PHASE_BTN_W)
								view.phase_console.add_child(btn)
								view.phase_button_nodes[int(defs[i][1])] = btn
				view.phase_console.relayout()
				_order_phase_console()


## ROUND 41/43: the console reads LEFT-TO-RIGHT for the CURRENT VIEWER.
## The world +X axis runs screen-right for player A's camera but
## screen-LEFT for player B's mirrored camera, so the children order
## flips with the perspective so SP DP M1 BP M2 EP always reads
## left-to-right on screen. ROUND 43 BUGFIX: the old loop moved each
## child to ITS OWN current index - a no-op - so after flipping to
## player B and back, player A kept B's right-to-left order. The
## children are now re-ordered from the CANONICAL phase sequence every
## time (SP DP M1 BP M2 EP), reversed for perspective 1.
func _order_phase_console() -> void:
				if view.phase_console == null:
								return
				var canonical: Array = [C.PHASE_STANDBY, C.PHASE_DRAW, C.PHASE_MAIN1,
												C.PHASE_BATTLE, C.PHASE_MAIN2, C.PHASE_END]
				var idx := 0
				for phase_const in canonical:
								var btn := view.phase_button_nodes.get(phase_const) as Node3D
								if btn != null and btn.get_parent() == view.phase_console:
												view.phase_console.move_child(btn, idx)
												idx += 1
				if view.perspective == 1:
								# player B's camera: world +X runs screen-LEFT - flip the
								# solved row so SP still reads on the viewer's LEFT
								var kids := view.phase_console.get_children()
								kids.reverse()
								for i in kids.size():
												view.phase_console.move_child(kids[i], i)
				view.phase_console.relayout()


## One phase button: a textured BILLBOARD Sprite3D (the pill) + a
## billboard Label3D on top of it + an Area3D collider, all children of
## one Node3D root that the HBox3D container positions. The sprite's
## engine-level billboarding makes the pill read as a flat UI button
## facing the viewer from any camera position; the label carries its own
## billboard + no_depth_test so the text always sits readable ON the pill.
func _make_phase_button(text: String, command: int) -> Node3D:
				var btn := Node3D.new()
				btn.name = "PhaseButton_%s" % text

				var sprite := Sprite3D.new()
				sprite.name = "Sprite"
				sprite.texture = _phase_texture("phase_button")
				if sprite.texture == null:
								sprite.texture = view.make_pill_texture(1.0)
				# the world width is fixed (PHASE_BTN_W); the texture's own pixel
				# width sets the pixel_size (theme pills are 620-wide, the
				# generated fallback 256)
				sprite.pixel_size = PHASE_BTN_W / maxf(1.0, float((sprite.texture as Texture2D).get_width()))
				# ROUND 44: the vertical stretch that thickens the slim pill
				# texture (see PHASE_PILL_STRETCH); the label / collider sit
				# unstretched beside it
				sprite.scale = Vector3(1.0, PHASE_PILL_STRETCH, 1.0)
				sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				# Sprite3D renders unshaded by default - the glossy texture
				# shows at full detail (no lighting washing it out)
				btn.add_child(sprite)

				var label := Label3D.new()
				label.name = "Label"
				label.text = text
				label.font_size = 96
				label.pixel_size = 0.0016
				label.modulate = Color(0.97, 0.98, 1.0)
				label.outline_size = 12
				label.outline_modulate = Color(0.06, 0.1, 0.18, 0.9)
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				# always readable on top of its own pill
				label.no_depth_test = true
				label.render_priority = 6
				btn.add_child(label)

				var area := Area3D.new()
				var shape := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3(PHASE_BTN_W + 0.06, PHASE_BTN_H + 0.06, 0.09)
				shape.shape = box
				area.add_child(shape)
				area.name = "Area"
				area.input_ray_pickable = false
				btn.add_child(area)
				# the whole button reacts as one: entering / exiting any part
				# of it highlights the pill (the area is a sibling of the sprite
				# so it never blocks the label)
				area.mouse_entered.connect(func() -> void: _on_phase_hover(btn, true))
				area.mouse_exited.connect(func() -> void: _on_phase_hover(btn, false))
				area.input_event.connect(func(_cam, event, _pos, _n, _s):
								if event is InputEventMouseButton and event.pressed \
																and event.button_index == MOUSE_BUTTON_LEFT:
												var state_d: Dictionary = btn.get_meta("state", {})
												if bool(state_d.get("enabled", false)):
																_on_phase_pressed_visual(btn)
																view.command_button_pressed.emit(int(state_d.get("command", -1)))
				)
				btn.set_meta("state", {"command": command, "enabled": false,
												"phase": -1, "flow": false})
				return btn


func _on_phase_hover(btn: Node3D, on: bool) -> void:
				var state_d: Dictionary = btn.get_meta("state", {})
				state_d["hover"] = on
				btn.set_meta("state", state_d)
				_apply_phase_visual(btn)


## The pressed feedback: the inset (flipped-gloss) texture for a beat,
## then back to whatever the hover state calls for.
func _on_phase_pressed_visual(btn: Node3D) -> void:
				var state_d: Dictionary = btn.get_meta("state", {})
				state_d["pressed"] = true
				btn.set_meta("state", state_d)
				_apply_phase_visual(btn)
				var tw := view.create_tween()
				tw.tween_interval(0.12)
				var after := func() -> void:
								if not is_instance_valid(btn):
												return
								var sd: Dictionary = btn.get_meta("state", {})
								sd["pressed"] = false
								btn.set_meta("state", sd)
								_apply_phase_visual(btn)
				tw.tween_callback(after)


## ONE place that maps a button's state dict onto its visuals: the
## texture (the THEME's duel_vfx pill set - hover / pressed / disabled -
## with the generated pill as the no-texture fallback), the tint
## (ROUND 41: RED while the opponent holds the turn, blue while the
## local player does; active-phase vivid / enabled lit / base) and the
## label styling. The tint rides the Sprite3D's modulate - a light
## multiply that keeps the glossy texture readable.
func _apply_phase_visual(btn: Node3D) -> void:
				var state_d: Dictionary = btn.get_meta("state", {})
				var command := int(state_d.get("command", -1))
				var enabled := bool(state_d.get("enabled", false))
				var hover := bool(state_d.get("hover", false))
				var pressed := bool(state_d.get("pressed", false))
				var is_current := bool(state_d.get("current", false))
				var alpha := 1.0 if is_current else (0.85 if enabled or command < 0 else 0.38)
				# ROUND 41: the turn colors the console - player B's turn reads RED
				var red := view.state != null and int(view.state.turn_player) == 1
				var sprite := btn.get_node_or_null("Sprite") as Sprite3D
				if sprite != null:
								var tex := _phase_texture_for(hover, pressed, enabled or command < 0, command)
								if tex != null:
												sprite.texture = tex
								else:
												sprite.texture = view.make_pill_texture(1.0, pressed)
								# the world width stays PHASE_BTN_W whatever the texture's
								# pixel size (theme pills are 620/480 wide, the fallback
								# 256) - the height follows the texture's own aspect
								var tex_w := maxf(1.0, float((sprite.texture as Texture2D).get_width()))
								sprite.pixel_size = PHASE_BTN_W / tex_w
								var tint: Color
								if red:
												tint = PHASE_TINT_ACTIVE_RED if is_current \
																				else (PHASE_TINT_LIT_RED if enabled or command < 0 else PHASE_TINT_BASE_RED)
								else:
												tint = PHASE_TINT_ACTIVE if is_current \
																				else (PHASE_TINT_LIT if enabled or command < 0 else PHASE_TINT_BASE)
								sprite.modulate = Color(tint.r, tint.g, tint.b, alpha)
				var label := btn.get_node_or_null("Label") as Label3D
				if label != null:
								if is_current:
												label.modulate = Color(1.0, 1.0, 1.0, 1.0)
												label.outline_size = 20
												label.outline_modulate = Color(0.42, 0.08, 0.05, 0.95) if red \
																				else Color(0.05, 0.22, 0.7, 0.95)
								else:
												label.modulate = Color(0.9, 0.93, 1.0, alpha)
												label.outline_size = 12


## ROUND 41: picks the duel_vfx pill texture for a button state (falls
## back to null -> the generated pill when the theme ships none).
func _phase_texture_for(hover: bool, pressed: bool, enabled: bool, command: int) -> Texture2D:
				var tex_name := "phase_button"
				if pressed:
								tex_name = "phase_button_pressed"
				elif hover and enabled:
								tex_name = "phase_button_hover"
				elif not enabled and command >= 0:
								tex_name = "phase_button_disabled"
				return _phase_texture(tex_name)


## ROUND 41: the theme's duel_vfx phase-pill textures (active theme
## first, default theme fallback), cached per name and re-resolved on
## theme change.
func _phase_texture(tex_name: String) -> Texture2D:
				if view._phase_tex_cache.has(tex_name):
								return view._phase_tex_cache[tex_name]
				var path := "res://assets/themes/%s/textures/duel_vfx/%s.png" \
												% [ThemeManager.current_theme, tex_name]
				if not ResourceLoader.exists(path):
								path = "res://assets/themes/default/textures/duel_vfx/%s.png" % tex_name
				var out: Texture2D = null
				if ResourceLoader.exists(path):
								out = load(path) as Texture2D
				view._phase_tex_cache[tex_name] = out
				return out


## Console state from the scene: the current phase group, and which of
## the three transition commands (to battle / to main 2 / end turn)
## the engine currently allows. The flow pills stay solid; action
## pills light up when enabled, dim otherwise - like the old 2D bar.
func set_phase_button_states(phase: int, allow_bp: bool, allow_m2: bool, allow_ep: bool) -> void:
				for phase_const in view.phase_button_nodes:
								var btn := view.phase_button_nodes[phase_const] as Node3D
								if btn == null:
												continue
								var state_d: Dictionary = btn.get_meta("state", {})
								var command := int(state_d.get("command", -1))
								var is_current := int(phase_const) == phase
								var enabled := false
								match command:
												6: enabled = allow_bp
												2: enabled = allow_m2
												7: enabled = allow_ep
								state_d["enabled"] = enabled
								state_d["flow"] = command < 0
								state_d["current"] = is_current
								btn.set_meta("state", state_d)
								var area := btn.get_node_or_null("Area") as Area3D
								if area != null:
												area.input_ray_pickable = view._phase_console_on and enabled
								_apply_phase_visual(btn)
								# ROUND 38: the ACTIVE pill stays STATIC (steady vivid tint
								# + full alpha) - the old breathing scale pulse was one of
								# the tweens the user asked gone ("no other tween/animations
								# anywhere except draw and card moves"); the tint alone
								# already reads at a glance
								btn.scale = Vector3.ONE


func set_phase_console_visible(on: bool) -> void:
				view._phase_console_on = on
				if view.phase_console != null:
								view.phase_console.visible = on
				for phase_const in view.phase_button_nodes:
								var btn := view.phase_button_nodes[phase_const] as Node3D
								if btn == null:
												continue
								var area := btn.get_node_or_null("Area") as Area3D
								if area != null:
												var sd: Dictionary = btn.get_meta("state", {})
												area.input_ray_pickable = on and bool(sd.get("enabled", false))


## ROUND 41: the duel settings' zone-texts toggle (level / ATK / DEF
## badges over the monster zones).
func set_zone_texts_visible(on: bool) -> void:
				view._zone_texts_on = on
				view._update_zone_stat_badges()


## ROUND 38: the pulse loop is RETIRED (see set_phase_button_states) -
## the function only exists to reset any leftover scale safely.
func _pulse_phase_button(btn: Node3D, _on: bool) -> void:
				if btn == null:
								return
				# has_meta first: Godot 4's get_meta warns even WITH a default
				# when the key is missing (get_meta_or_null does not exist at all)
				if btn.has_meta("pulse_tween"):
								var tw: Tween = btn.get_meta("pulse_tween")
								if tw != null:
												tw.kill()
								btn.remove_meta("pulse_tween")
				btn.scale = Vector3.ONE


## EM zone click resolution: during a zone selection the pick maps to
## the ASKED player's OWN mirrored slot when it is available; if only the
## opposite side's slot at this physical spot is selectable (an effect
## placing into the other player's EM zone), emit that one.
func _resolve_em_zone(phys: int) -> Dictionary:
				var own := {"con": 0, "loc": C.LOCATION_MZONE, "seq": 5 + phys}
				var other := {"con": 1, "loc": C.LOCATION_MZONE, "seq": 6 - phys}
				if view._zone_selection_count <= 0:
								return own
				var asked := view._zone_selection_asked if view._zone_selection_asked >= 0 else view.local_player
				if asked == 1:
								var swap := own
								own = other
								other = swap
				if (view._zone_selection_flag & (1 << int(own["seq"]))) == 0:
								return own
				if (view._zone_selection_flag & (1 << (16 + int(other["seq"])))) == 0:
								return other
				return own
