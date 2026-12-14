# screen_map.gd - SubViewport-to-pane screen mapping.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DScreenMap
extends RefCounted

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


# ============================================================
# SCREEN MAPPING (action panel positioning)
# ============================================================
## Position of a card in the SubViewport's pixel space.
func _screen_pos(cview: DuelCardView) -> Vector2:
				if view.camera == null:
								return Vector2.ZERO
				return view.camera.unproject_position(cview.global_position)


## Screen position + scale to convert SubViewport pixels into the
## container's pixels (the SubViewportContainer stretches us).
func world_to_pane(cview: DuelCardView, pane_size: Vector2) -> Vector2:
				var vp := view.get_viewport()
				if vp == null:
								return pane_size * 0.5
				var vis := vp.get_visible_rect().size
				var sp := _screen_pos(cview)
				if vis.x <= 0 or vis.y <= 0:
								return pane_size * 0.5
				return Vector2(sp.x / vis.x * pane_size.x, sp.y / vis.y * pane_size.y)


## ROUND 38: the pane point of a card's TOP-CENTER (the hand's contextual
## action box anchors there - a box floating right above the hovered
## card, horizontally centered on it). Works for any card pose: the
## offset rides the card's own transform (its up edge), so a standing
## hand card, a lying field card and a tilted pile top all land right.
func card_top_pane(cview: DuelCardView, pane_size: Vector2) -> Vector2:
				if view.camera == null or cview == null or not is_instance_valid(cview):
								return pane_size * 0.5
				var vp := view.get_viewport()
				if vp == null:
								return pane_size * 0.5
				var vis := vp.get_visible_rect().size
				if vis.x <= 0 or vis.y <= 0:
								return pane_size * 0.5
				var top := cview.to_global(Vector3(0.0, DuelCardView.CARD_H * 0.5, 0.0))
				var sp := view.camera.unproject_position(top)
				return Vector2(sp.x / vis.x * pane_size.x, sp.y / vis.y * pane_size.y)


## Pane point for a pile slot (tile position projected).
func pile_pane_point(con: int, loc: int, pane_size: Vector2) -> Vector2:
				var vp := view.get_viewport()
				if vp == null or view.camera == null:
								return pane_size * 0.5
				var world := view._stack_position(con, loc, 0, false)
				var sp := view.camera.unproject_position(world)
				var vis := vp.get_visible_rect().size
				if vis.x <= 0 or vis.y <= 0:
								return pane_size * 0.5
				return Vector2(sp.x / vis.x * pane_size.x, sp.y / vis.y * pane_size.y)


## ROUND 54: the 3D PHASE CONSOLE's projected rect in the PANE's pixel
## space - the thin board-pick bars (zone picking / attack-target
## status / unselect) OVERLAY this strip and follow it through
## view-dimension changes. The four corners of the console's world
## footprint (the row's solved buttons span +/- a half button width,
## a fixed half-height band) unproject through the live camera and map
## into the pane's coordinates (the SubViewportContainer stretch).
## ROUND 55: the rect is built from the corners' MIN/MAX directly - the
## old `Rect2().expand(corner)` PINNED the rect's top-left at the pane
## ORIGIN (an empty Rect2 expands from (0,0), so the "console rect" ran
## (0,0)-(max_x,max_y)) and every anchored bar centered on that
## origin-including rect - the owner's "currently it always at top
## left". The true strip rect places the bar exactly over the console.
func phase_console_pane_rect(pane_size: Vector2) -> Rect2:
				var console: HBox3D = view.phase_console
				if console == null or view.camera == null or pane_size.x <= 1.0 or pane_size.y <= 1.0:
								return Rect2()
				var vp := view.get_viewport()
				if vp == null:
								return Rect2()
				var vis := vp.get_visible_rect().size
				if vis.x <= 1.0 or vis.y <= 1.0:
								return Rect2()
				var min_x := INF
				var max_x := -INF
				for child in console.get_children():
								if child is Node3D and is_instance_valid(child) and child.visible:
												var cx := (child as Node3D).global_position.x
												min_x = minf(min_x, cx)
												max_x = maxf(max_x, cx)
				if min_x > max_x:
								return Rect2()
				var half_w := 0.36   # PHASE_BTN_W/2 + a visual margin
				var half_h := 0.16
				var y := console.global_position.y
				var z := console.global_position.z
				var corners := [
								Vector3(min_x - half_w, y - half_h, z),
								Vector3(max_x + half_w, y - half_h, z),
								Vector3(min_x - half_w, y + half_h, z),
								Vector3(max_x + half_w, y + half_h, z),
				]
				var lo := Vector2(INF, INF)
				var hi := Vector2(-INF, -INF)
				for c in corners:
								var sp := view.camera.unproject_position(c)
								var pt := Vector2(sp.x / vis.x * pane_size.x,
																sp.y / vis.y * pane_size.y)
								lo = lo.min(pt)
								hi = hi.max(pt)
				return Rect2(lo, hi - lo)
