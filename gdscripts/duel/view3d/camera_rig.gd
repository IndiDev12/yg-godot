# camera_rig.gd - camera fit / perspective swing + the user camera rig.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DCameraRig
extends RefCounted

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


## ROUND 44: the reference Tag-Force view looks down at roughly 50-65
## degrees (VLM analysis of the reference screenshot vs the current
## flatter 40-degree slope) - the pitch steps to 46 so the two field
## rows read more symmetric / less foreshortened like the reference.
const CAM_PITCH_DEG := 46.0


const CAM_LOOK_Z := 0.55


## ROUND 36 - the reference view size the framing is solved for (the
## CUSTOM minimum of view width, NOT the pane's actual minimum width).
const VIEW_REF_W := 1152.0


const VIEW_REF_H := 648.0


## ROUND 36 - the view sits this much higher than the content; nothing
## in the world moves (the hand rows included), so the current player's
## hand cards' bottoms read as clipped by the frame. ROUND 38: 0.8 ->
## 0.3 - the user's "move the 3D scene down 0.5 m" (still WITHOUT
## moving any content - the camera rise IS the scene's height in frame).
const CAM_RISE_Y := 0.3


# ============================================================
# CAMERA FIT + PERSPECTIVE (self mode view switching)
# ============================================================
## The camera state for the current perspective: position + look target.
## fov 45, ~40 degrees down (the reference screenshot's sloped table
## view), look target biased toward the near player. Perspective 0 sits
## on +Z (team 0 near), perspective 1 on -Z.
## ROUND 45: the duel settings' 3D-VIEW controls (Duel Settings > 3D
## View): yaw orbits the camera around the look target, pitch tilts it,
## distance scales the solved fit. All three re-solve through the
## normal camera fit, so the hand rows / guards / framing follow.
## ROUND 46: the FULL user camera rig - rotation on ALL THREE axes
## (yaw / pitch / ROLL), a ZOOM multiplier (scales the solved distance,
## 2.0 = view twice as big) and a camera-relative MOVE offset on all
## three axes (screen-right / screen-up / dolly toward the field).
## The roll + move apply AFTER the solve in _apply_camera_pose (pure
## user offsets - the fit still guards the default framing).
func view_yaw_offset() -> float:
				return deg_to_rad(clampf(float(AppSettings.get_setting("duel_view_yaw", 0.0)), -180.0, 180.0))


func view_pitch_offset() -> float:
				return deg_to_rad(clampf(float(AppSettings.get_setting("duel_view_pitch", 0.0)), -50.0, 55.0))


## ROUND 46: the roll around the camera's own view axis (screen tilt).
func view_roll_offset() -> float:
				return deg_to_rad(clampf(float(AppSettings.get_setting("duel_view_roll", 0.0)), -45.0, 45.0))


## ROUND 46: the zoom multiplier - 1.0 = the default framing, 2.0 puts
## the camera at half the solved distance (the view reads twice as
## big), 0.5 doubles it. Migrates the old duel_view_dist setting
## (0.6..1.7 distance scale) as 1/dist on first read.
func view_zoom_scale() -> float:
				var raw := float(AppSettings.get_setting("duel_view_zoom", 0.0))
				if raw <= 0.001:
								# not set yet: carry the round-45 distance setting over
								raw = 1.0 / clampf(float(AppSettings.get_setting("duel_view_dist", 1.0)), 0.45, 2.2)
				return clampf(raw, 0.4, 2.5)


## ROUND 46: the camera-relative move offset (x = screen right, y =
## screen up, z = dolly TOWARD what the camera looks at).
func view_move_offset() -> Vector3:
				return Vector3(
								clampf(float(AppSettings.get_setting("duel_view_move_x", 0.0)), -4.0, 4.0),
								clampf(float(AppSettings.get_setting("duel_view_move_y", 0.0)), -2.5, 2.5),
								clampf(float(AppSettings.get_setting("duel_view_move_z", 0.0)), -4.0, 4.0))


## Re-applies the camera + hand layout after a settings change (the
## panel calls it live through the scene).
func refresh_camera() -> void:
				_fit_camera()
				view._layout_hands(true)
				view._update_projected_badges()


## ROUND 35: the base fit is WIDTH-DRIVEN (the mat's side columns fill
## the pane edge to edge; the guard set only keeps the COLUMN CORNERS
## and the two hand rows' TOP edges inside - the near hand may hang past
## the bottom edge like the reference screenshot's cropped hand strip).
## ROUND 36: the framing is solved at the REFERENCE aspect (VIEW_REF_W
## x VIEW_REF_H) and the returned pose does NOT depend on the live pane
## size except one rule - a pane NARROWER than VIEW_REF_W dollies the
## camera back proportionally (the field and the far player recede, no
## zoom), while the near hand row rides along (_update_hand_row_shift)
## so it keeps its distance from the view and its width shrinks with
## the pane. A pane WIDER than the reference keeps the same camera -
## the window just shows more of the 3D world.
func _camera_state() -> Dictionary:
				var z_sign := 1.0 if view.perspective == 0 else -1.0
				var look := Vector3(0, 0, CAM_LOOK_Z * z_sign)
				# ROUND 45/46: the duel settings' 3D-view controls - a pitch
				# offset (tilt), a yaw offset that orbits the camera around
				# the look target, and the ZOOM multiplier scaling the solved
				# distance (see view_pitch_offset / view_yaw_offset /
				# view_zoom_scale). The total pitch stays inside
				# [-75, 85] degrees so look_at never degenerates.
				var pitch := deg_to_rad(CAM_PITCH_DEG) + view_pitch_offset()
				pitch = clampf(pitch, deg_to_rad(-75.0), deg_to_rad(85.0))
				var dir := Vector3(0, sin(pitch), cos(pitch) * z_sign).normalized()
				dir = (Basis(Vector3.UP, view_yaw_offset()) * dir).normalized()
				var vfov_half := deg_to_rad(view.CAM_FOV) * 0.5
				# solve ONCE at the reference aspect (the WINDOW framing)
				var ref_aspect := VIEW_REF_W / VIEW_REF_H
				var hfov_half := atan(tan(vfov_half) * ref_aspect)
				# start from the width fit (columns at ~98.5% of the reference
				# pane), then grow only until the guards fit
				var x_out := view.COL_EDGE + view.ZONE_PW * 0.5 + 0.04
				var dist := x_out / (tan(hfov_half) * 0.985) if hfov_half > 0.001 else 12.0
				dist = _fit_distance(look, dir, dist, ref_aspect, vfov_half)
				var base_dist := dist
				# a NARROWER pane recedes the camera (the field stays fully
				# framed, just farther); a wider pane keeps this exact framing
				if view._pane_w > 0.0 and view._pane_w < VIEW_REF_W:
								dist = base_dist * VIEW_REF_W / view._pane_w
				# ROUND 46: zoom > 1 pulls the camera closer (the view reads
				# bigger); the near hand row keeps riding the camera through
				# the shift pass below, so the player's hand stays readable
				dist *= 1.0 / view_zoom_scale()
				return {"position": look + dir * dist, "look": look, "dist": dist,
												"base_dist": base_dist, "dir": dir}


## Grows the camera distance until every guard point fits - the column
## corners in x (edge-to-edge framing), and the two hand rows' TOP
## edges in y. The near hand's BOTTOM edge is deliberately UNGUARDED so
## it can crop past the bottom of the pane like the reference; the far
## hand may clip a hair at the very top (the reference crops there
## too), the near hand's tops must stay fully visible.
func _fit_distance(look: Vector3, dir: Vector3, start_dist: float,
								aspect: float, vfov_half: float) -> float:
				var z_sign := 1.0 if view.perspective == 0 else -1.0
				# true-size hand row half-width (6 cards + gaps / 2)
				var hand_half := 2.05
				var deck_back := view.ROW_DECK + view.ZONE_PD * 0.5 + 0.05
				var col_x := view.COL_EDGE + 0.36
				# [point, y-limit]: x must stay within 0.985 everywhere; the
				# per-point y limits are the clipping policies above
				var guards := [
								[Vector3(col_x, 0.1, deck_back * z_sign), 0.99],
								[Vector3(-col_x, 0.1, deck_back * z_sign), 0.99],
								[Vector3(col_x, 0.1, -deck_back * z_sign), 0.99],
								[Vector3(-col_x, 0.1, -deck_back * z_sign), 0.99],
								[Vector3(hand_half, view.HAND_Y + 0.45, view.HAND_Z * z_sign), 0.99],
								[Vector3(-hand_half, view.HAND_Y + 0.45, view.HAND_Z * z_sign), 0.99],
								[Vector3(hand_half, view.HAND_Y + 0.45, -view.HAND_Z * z_sign), 1.03],
								[Vector3(-hand_half, view.HAND_Y + 0.45, -view.HAND_Z * z_sign), 1.03],
				]
				var dist := start_dist
				for _i in 240:
								var cam_pos := look + dir * dist
								var xf := Transform3D(Basis.looking_at(-dir, Vector3.UP), cam_pos)
								var inv := xf.affine_inverse()
								var fits := true
								for g in guards:
												var local: Vector3 = inv * (g[0] as Vector3)
												var depth: float = -local.z
												if depth <= 0.05:
																fits = false
																break
												var ndc_x: float = local.x / (depth * tan(vfov_half) * aspect)
												var ndc_y: float = local.y / (depth * tan(vfov_half))
												if absf(ndc_x) > 0.985 or absf(ndc_y) > float(g[1]):
																fits = false
																break
								if fits:
												break
								dist += 0.1
				return dist


## Applies a solved camera pose: aims the camera at the look target,
## THEN lifts the whole view CAM_RISE_Y up the world axis. The rise is
## a pure translation applied AFTER aiming - no content moves (the
## hand rows included), so everything sits LOWER in the frame: the
## current player's hand cards' bottoms read as clipped by the frame.
func _apply_camera_pose(cam: Dictionary) -> void:
				if view.camera == null:
								return
				view.camera.position = cam["position"] as Vector3
				view.camera.look_at(cam["look"] as Vector3, Vector3.UP)
				view.camera.position += Vector3(0.0, CAM_RISE_Y, 0.0)
				# ROUND 46: the user's MOVE offset rides the camera's OWN
				# axes (screen right / screen up / dolly toward the field) -
				# applied after the solve, before the roll, so the offsets
				# read the same whatever the base framing
				var mv := view_move_offset()
				if mv != Vector3.ZERO:
								view.camera.translate_object_local(Vector3(mv.x, mv.y, -mv.z))
				# ROUND 46: the ROLL spins the camera around its own view
				# axis (the whole scene tilts on screen; the hand rows'
				# camera-plane billboards follow it - the hands stay
				# perfectly parallel to the tilted screen)
				var roll := view_roll_offset()
				if roll != 0.0:
								view.camera.rotate_object_local(Vector3(0.0, 0.0, 1.0), roll)


## ROUND 36: the NEAR hand row rides the camera's dolly: when a
## narrower pane pushes the camera back, the row on the perspective
## side moves along the SAME view axis by the same delta (it keeps its
## exact distance from the view while the field and the far player
## recede). The far row is content - it stays put and recedes with the
## field. A pane at least as wide as the reference keeps both at base.
func _update_hand_row_shift(cam: Dictionary) -> void:
				if view._hand_rows.size() < 2:
								return
				var delta := maxf(0.0, float(cam["dist"]) - float(cam["base_dist"]))
				var shift: Vector3 = (cam["dir"] as Vector3) * delta
				for p in 2:
								var base := Vector3(0.0, view.HAND_Y, view.HAND_Z * (1.0 if p == 0 else -1.0))
								# only the row on the VIEW side follows the camera
								view._hand_rows[p].position = base + (shift if p == view.perspective else Vector3.ZERO)


## Applies the window-driven camera fit for the current pane size (see
## _camera_state: the framing is solved at the reference aspect; only
## a pane NARROWER than the reference recedes the camera - a wider pane
## keeps the exact same camera and simply shows more world).
func _fit_camera() -> void:
				var vp := view.get_viewport()
				if vp == null or view.camera == null:
								return
				var vis := vp.get_visible_rect().size
				if vis.x <= 1.0 or vis.y <= 1.0:
								return
				view._pane_w = vis.x
				view._pane_h = vis.y
				view._last_aspect = vis.x / vis.y
				var cam := _camera_state()
				_apply_camera_pose(cam)
				_update_hand_row_shift(cam)
				# ROUND 43: the clip pass parks the near row so the card BOTTOMS
				# crop past the frame's bottom edge (the user's reference view)
				_clip_near_hand_row()
				# ROUND 46: the 3D field texts re-solve their size
				# against the new camera pose
				view._refresh_field_text_scales()


## ROUND 43: the NEAR hand row's bottom-clip pass. The row rides the
## camera (shift) at its field-flush plane; this then solves the row's
## WORLD HEIGHT so the current player's hand cards' BOTTOM edges sit
## ~6% of the view height PAST the frame's bottom edge (the "bottom
## part of hand cards clipped by the view frame" the reference view
## shows). It also clears the pile counters of the deck / extra zones
## from overlapping the row on screen (the counters stay inside their
## own zones again). One Newton iteration on the projected bottom edge.
## ROUND 44 BUGFIXES:
##   - the old `Basis(euler)` constructor call resolved to Godot 4.6's
##     AXIS-ANGLE overload (the stack traces' "The axis Vector3 ...
##     must be normalized" - set_axis_angle rejected the un-normalized
##     euler vector and left an IDENTITY basis, so the bottom edge was
##     measured straight DOWN in world space); the pass now builds the
##     billboard basis directly with Basis.looking_at - no euler
##     round-trip at all.
##   - the old world-y clamp [0.10, HAND_Y+0.35] was written for the
##     BASE row height, but on narrow panes the row RIDES the camera and
##     sits far HIGHER in world y - the clamp dragged it violently DOWN
##     ("hand cards going behind cam or going down when compressing the
##     3d view"). The drop itself is now bounded (the row never sinks
##     more than its own card height below its riding position, so it
##     stays FIXED relative to the view camera whatever the pane).
func _clip_near_hand_row() -> void:
				if view.camera == null or view._hand_rows.size() < 2:
								return
				var vp := view.get_viewport()
				if vp == null:
								return
				var vis := vp.get_visible_rect().size
				if vis.x <= 1.0 or vis.y <= 1.0:
								return
				var row := view._hand_rows[view.perspective] as HBox3D
				if row == null:
								return
				var depth := -view.camera.to_local(row.position).z
				if depth <= 0.05:
								return
				# the row-center card's DOWN axis in world space, from the row's
				# ACTUAL resting rotation (_hand_row_rotation - the shared
				# straight-strip pose the cards hold): built with Basis.from_euler,
				# never through the `Basis(euler)` constructor (Godot 4.6 binds
				# that call to the AXIS-ANGLE overload and rejects the un-normalized
				# euler vector - the "The axis ... must be normalized" errors)
				var row_rot := view._hand_row_rotation(view.perspective, row)
				var basis := Basis.from_euler(row_rot)
				var bottom := row.position + basis * Vector3(0.0, -DuelCardView.CARD_H * 0.5, 0.0)
				var sp := view.camera.unproject_position(bottom)
				var target_y := vis.y * 1.06
				if sp.y >= target_y:
								return  # already cropped far enough
				# world units per screen pixel at the row's depth (vertical)
				var px_per_unit := vis.y / (2.0 * depth * tan(deg_to_rad(view.CAM_FOV) * 0.5))
				var dy := (target_y - sp.y) / maxf(px_per_unit, 0.0001)
				# bound the drop to the card's own height - the row keeps its
				# camera-relative position (stable under pane compression) and
				# only ever sinks past its riding pose by the crop amount
				dy = clampf(dy, 0.0, DuelCardView.CARD_H * 1.2)
				row.position.y -= dy


## SELF MODE: swings the view around so the given team's field ends up
## at the near side. ROUND 38: the swing is INSTANT - the old orbit
## tween animated the WHOLE camera (the scene, the far hand's visibility
## and the view read as jitter per the user's no-extra-tweens rule; the
## only animations left in the 3D world are draws and card moves).
## ROUND 44: the hand rows re-layout INSTANTLY too (snap, no tween) -
## the mirrored re-slotting on a view switch played as a weird cross
## flight animation ("self duel mode's switch views, hand cards makes
## wierd animation..remove it").
func set_perspective(p: int, _animate := true) -> void:
				p = clampi(p, 0, 1)
				if p == view.perspective:
								return
				view.perspective = p
				# ROUND 41: the phase console re-orders for the new viewer
				view._order_phase_console()
				if view.camera == null:
								view._layout_hands(true)
								return
				var cam := _camera_state()
				# the row that rides the camera swaps sides with the perspective;
				# pose FIRST, then the shift + the clip, then the row layout
				_apply_camera_pose(cam)
				_update_hand_row_shift(cam)
				_clip_near_hand_row()
				view._layout_hands(true)
				# R73 - T4: the swing re-faces BOTH rows' hand cards - the held /
				# riding rows (queued departures / an active group / a queued shuffle
				# or confirm) never got a face refresh before, so the previously-far
				# side stayed COVERED toward the new viewer (the self-mode
				# "current player's cards black out on view switch" report).
				view._refresh_hand_faces(0)
				view._refresh_hand_faces(1)
				# ROUND 46: the texts re-solve for the swung camera
				view._refresh_field_text_scales()
				view._update_projected_badges()
