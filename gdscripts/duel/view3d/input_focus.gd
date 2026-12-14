# input_focus.gd - hover / click routing + keyboard focus.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DInputFocus
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


# ============================================================
# INPUT ROUTING
# ============================================================
func _on_card_hovered(card: DuelCardView, on: bool) -> void:
				# Godot re-casts the pick ray every physics frame; when the ray
				# grazes the collider's edge (the hand cards lean back, so a
				# cursor on the card's face projects right at the box's top
				# face) alternate frames miss and fire a bogus mouse_exited -
				# the hover flickered on/off and the preview never stayed up.
				# An exit for the card that is STILL under the pointer (manual
				# ray says so) is ignored; a real exit (cursor moved off) passes.
				if not on and card != null and card == view._hovered_view \
												and _card_under_mouse(card):
								return
				if view._hovered_view != null and view._hovered_view != card:
								view._hovered_view.set_hover(false)
				view._hovered_view = card if on else null
				if card != null:
								card.set_hover(on)
				view.card_hovered.emit(card, on)


## True when the pointer ray (camera through the mouse position) hits
## exactly this card's picking collider.
func _card_under_mouse(card: DuelCardView) -> bool:
				if view.camera == null or card == null or not is_instance_valid(card):
								return false
				var area: Area3D = card._area
				if area == null or not area.input_ray_pickable:
								return false
				var vp := view.get_viewport()
				if vp == null:
								return false
				var mpos := view._last_mouse if view._last_mouse != Vector2.INF else vp.get_mouse_position()
				if not vp.get_visible_rect().has_point(mpos):
								return false
				var space := view.get_world_3d().direct_space_state
				if space == null:
								return false
				var from := view.camera.project_ray_origin(mpos)
				var dir := view.camera.project_ray_normal(mpos)
				var rq := PhysicsRayQueryParameters3D.create(from, from + dir * 80.0)
				rq.collide_with_areas = true
				rq.collide_with_bodies = false
				var hit := space.intersect_ray(rq)
				if hit.is_empty():
								return false
				return hit.get("collider") == area


func _on_card_clicked(card: DuelCardView) -> void:
				if view._selectable_keys.has(_state_card_of(card)):
								view.selection_picked.emit(card)
								return
				view.card_clicked.emit(card)


func _state_card_of(cview: DuelCardView):
				for card in view._views:
								if view._views[card] == cview:
												return card
				return null


## True when the zone at this position is selectable (zone picking).
func zone_pickable(con: int, loc: int, seq: int) -> bool:
				var tile: Dictionary = view._zone_tiles.get("%d/%d/%d" % [con, loc, seq], {})
				return bool(tile.get("selectable", false))


## True while a card selection (SELECT_CARD) is active.
func is_card_picking() -> bool:
				return not view._selectable_keys.is_empty()


## Every frame: ROUND 38 -
##   - STRAIGHT HAND ROWS: every card of a hand row shares ONE rotation
##     (the yaw from the row's CENTER + a shared pitch) instead of the
##     per-card billboards - the current player's hand reads as a FLAT
##     ORTHOGONAL strip (no arc / fan), and the opponent's hand stands
##     VERTICAL with the card backs square to the viewer (the per-card
##     yaw could never face the current player perfectly anyway, and it
##     fanned the row);
##   - the hand rows RE-SOLVE their squeeze whenever the hand plane's
##     camera depth drifts (splitter drags, perspective swings);
##   - the PROJECTED badges (pile counters + zone stat texts) re-project
##     onto their zones' view-ray positions;
##   - the reveal overlay stays anchored in the CENTER of the view.
func process_frame(delta: float) -> void:
				if view.camera == null or view.state == null:
								return
				# activatable-pile glows (round 29): one shared slow pulse
				if not view._pile_active.is_empty():
								view._pile_t += delta
								view._animate_pile_glows()
				# ROUND 51: the stuck-flight watchdog - a flight wedged for over
				# 4 s (interrupted mid-move and never replaced) is snapped into
				# its recorded final state, so a hand never rests frozen mid-
				# board ("frozen or cutted before finishing ... fixed only by
				# new event or by adjust the preview ui"). Every animation
				# ENDS in its correct final state, whatever interrupted it.
				for vkey in view._views:
								var wv := view._views[vkey] as DuelCardView
								if wv != null and is_instance_valid(wv) and wv.flight_stuck():
												wv.finish_flight_now()
				for p in 2:
								# ROUND 34: the squeeze budget is measured at the hand
								# plane's live camera depth - a perspective swing (or any
								# camera refit) changes it, so a drift re-solves the row
								# (true-size cards: no projected-size scaling anymore)
								var depth := view._plane_depth(p)
								if absf(depth - float(view._hand_fit_depth[p])) > 0.12:
												view._hand_fit_depth[p] = depth
												# ROUND 59: INSTANT again - the row's width-follow /
												# compression re-solve is NEVER tweened (the owner:
												# "should not be related by tween nor animation ever
												# .. original repo of this repo didnt goet that
												# problem"). Resting cards snap to the re-solved
												# slots in realtime; the hand-layout hold keeps an
												# active group's row shape untouched here and an
												# in-flight card keeps its own flight.
												view._layout_hands(true)
				# ROUND 38/44: the ONE shared rotation per hand row (STRAIGHT
				# rows - the user's report killed the per-card full billboard:
				# facing EVERY card at the camera from its own position fanned
				# the row into an ARC). Both rows now share ONE rotation:
				#   - the row the perspective is ON (the player's own, face-up
				#     cards): the yaw from the row's CENTER plus the fixed
				#     HAND_RECLINE - a flat orthogonal Tag-Force strip that is
				#     itself billboarded toward the current view (the row as a
				#     unit faces the viewer, so both players' hand rows billboard
				#     to the CURRENT player's respective view);
				#   - the FAR row (the opponent's, cover to the viewer): the yaw
				#     from its center + PI so every back faces the viewer SQUARELY,
				#     standing tall - also one shared rotation (billboard row).
				# Cards mid-animation (draw deals / flights) are LEFT ALONE: the
				# per-frame assignment would fight their tween's rotation slerp
				# (the "hand cards rotated then back normal in a blink" glitch).
				for p in 2:
								if p >= view._hand_rows.size() or view._hand_rows[p] == null:
												continue
								var row := view._hand_rows[p] as HBox3D
								var row_rot := view._hand_row_rotation(p, row)
								for card in view.state.zones[p][C.LOCATION_HAND]:
												if card == null:
																continue
												# ROUND 54: a pending hand card (its DRAW / MOVE event
												# still queued) is skipped BY THE CARD - it can carry a
												# LEFTOVER view from its previous zone (a deck-stack
												# view), and this loop would snap its rotation to the
												# hand billboard before its own event presents it
												if view._pending_hand_cards.has(card):
																continue
												var cview: DuelCardView = view._views.get(card, null)
												if cview != null and cview.loc == C.LOCATION_HAND \
																				and not cview.is_animating():
																# ROUND 49: per-card rotation - a card in the
																# live reveal set rests FACING the camera
																cview.rotation = view._hand_card_rotation(p, card, row)
				# ROUND 38: the projected badges ride the view rays through their
				# zones' projected centers (centered over the zone, not over a
				# fixed 3D offset)
				# ROUND 47: the stat rows re-solve their ATK-left-of-DEF screen order
				# whenever the camera transform moved (perspective / rig changes)
				view._refresh_stat_row_orders()
				view._update_projected_badges()
				# keep the reveal overlay in front of the camera (it follows
				# every camera fit change)
				if view.reveal_anchor != null and view.camera != null:
								var forward := -view.camera.global_transform.basis.z
								view.reveal_anchor.global_position = view.camera.global_position + forward * 3.4
								view.reveal_anchor.look_at(view.camera.global_position, Vector3.UP)


## ROUND 43: the FULL-BILLBOARD Euler that points a card's FRONT (+Z)
## straight at the view: the card's plane ends perpendicular to the ray
## from the camera through its position, so the projection draws it
## undistorted (the "perfect billboard" the user asked to solve through
## the view projection, not fixed 3D coordinates).
func _billboard_euler(cam_pos: Vector3, card_pos: Vector3) -> Vector3:
				var fwd := cam_pos - card_pos
				if fwd.length_squared() < 0.0001:
								return Vector3.ZERO
				fwd = fwd.normalized()
				# Basis.looking_at makes -Z point along the given direction - the
				# card's front is +Z, so feed it the REVERSED direction
				if absf(fwd.dot(Vector3.UP)) > 0.995:
								return Vector3(-fwd.y * PI * 0.5, 0.0, 0.0)
				return Basis.looking_at(-fwd, Vector3.UP).get_euler()


# ============================================================
# FOCUS (keyboard navigation)
# ============================================================
## All focusable card views in reading order.
func _focusable_views() -> Array:
				var out: Array = []
				for p in 2:
								for card in view.state.zones[p][C.LOCATION_HAND]:
												if card != null and not view._pending_hand_cards.has(card) \
																and view._views.has(card) and view._face_visible(card, C.LOCATION_HAND):
																out.append(view._views[card])
								for loc in [C.LOCATION_MZONE, C.LOCATION_SZONE]:
												for card in view.state.zones[p][loc]:
																if card != null and view._views.has(card):
																				out.append(view._views[card])
				return out


func focus_next() -> void:
				var views := _focusable_views()
				if views.is_empty():
								return
				var idx := 0
				if view._focused_view != null and is_instance_valid(view._focused_view):
								idx = (views.find(view._focused_view) + 1) % views.size()
				set_focus(views[idx])


func focus_previous() -> void:
				var views := _focusable_views()
				if views.is_empty():
								return
				var idx := views.size() - 1
				if view._focused_view != null and is_instance_valid(view._focused_view):
								idx = (views.find(view._focused_view) - 1 + views.size()) % views.size()
				set_focus(views[idx])


## Moves the focus in a screen direction (arrow keys): picks the
## closest candidate with a clear directional alignment.
func focus_direction(dir_screen: Vector2) -> void:
				var views := _focusable_views()
				if views.is_empty():
								return
				var origin := Vector2.ZERO
				if view._focused_view != null and is_instance_valid(view._focused_view) and view.camera != null:
								origin = view._screen_pos(view._focused_view)
				var best: DuelCardView = null
				var best_score := -INF
				for v in views:
								var sp := view._screen_pos(v)
								var delta := sp - origin
								if delta.length() < 8.0:
												continue
								var dir := delta.normalized()
								var align := dir.dot(dir_screen.normalized())
								if align > 0.45:
												var score := align * 800.0 - delta.length()
												if score > best_score:
																best_score = score
																best = v
				if best != null:
								set_focus(best)


func set_focus(cview: DuelCardView) -> void:
				if view._focused_view != null and is_instance_valid(view._focused_view):
								view._focused_view.set_focus(false)
				view._focused_view = cview
				if cview != null:
								cview.set_focus(true)
								view.card_hovered.emit(cview, true)


func get_focused() -> DuelCardView:
				return view._focused_view


## Simulates a click on the focused card (Enter key).
func trigger_focused() -> void:
				if view._focused_view != null and is_instance_valid(view._focused_view):
								_on_card_clicked(view._focused_view)
