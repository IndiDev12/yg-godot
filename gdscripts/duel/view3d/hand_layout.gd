# hand_layout.gd - the HBox3D hand-row layout (centered, bounded, compressing).
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DHandLayout
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


# ============================================================
# HAND LAYOUT (the HBox3D container rows - centered, bounded,
# compressing)
# ============================================================
## ROUND 36: both hand rows are REAL HBox3D containers (created in
## _build_world, one per side). The row's squeeze budget is measured at
## the row's LIVE plane distance in true world units, and the cards
## never scale - true size like every other card on the table. The
## user's rules:
##   - the row's horizontal dimension never exceeds the side columns'
##     INNER edges (HAND_ROW_MAX_W: the right side of the extra deck
##     zone to the left side of the main deck zone);
##   - the edge-to-edge separation is tiny - 0.1 max (HAND_PREFERRED_GAP,
##     never expanded: the old code accidentally fed card_w + gap into
##     the gap slot, a 0.68-unit separation that read as "expanded
##     separation"); when the row would run past its bound the gap
##     compresses (below zero = overlap) - in REAL TIME while the
##     splitter slides;
##   - the row is CENTERED on the container (the HBox solves the
##     centered layout from the slot markers' box widths).
## The NEAR row (the side the perspective is on) RIDES the camera when
## the pane is narrower than the reference width (see
## _update_hand_row_shift): it keeps its distance from the view, and
## its bound shrinks with the pane (world_width at the row's plane).
func _layout_hands(instant := true) -> void:
				for p in 2:
								var row: HBox3D = null
								if p < view._hand_rows.size():
												row = view._hand_rows[p]
								if row == null:
												continue
								# ROUND 57: the row's SQUEEZE BUDGET re-solves from the LIVE view on
								# EVERY pass. The old code only set the budget inside
								# _refresh_hand_markers (a marker REBUILD), which only fires when
								# the card COUNT changes - a pane resize or a camera refit kept the
								# max_width from the last draw's aspect and the row NEVER compressed
								# ("hand cards layout compression with lower width of the view in
								# ui doesnt work"). The setters relayout() idempotently, so an
								# unchanged budget is a no-op.
								view._refresh_hand_row_budget(p)
								# ROUND 59/60: the GROUP-HOLD - the side still has QUEUED
								# (unplayed) hand departures behind the paced timeline OR an
								# ACTIVE flight group in the air (an arrival / departure
								# batch mid-flight): the state is already ahead, so this
								# generic pass (a pane resize, a camera drift, a perspective
								# swing, a mid-playback sync) must NOT re-solve the row's
								# SHAPE now - an eager solve would compress the row INTO the
								# still-sitting leavers' slots BEFORE their own flights play,
								# or re-aim the arrivals mid-deal ("results of action
								# applied before animation tween ... racing events").
								# The row keeps its CURRENT shape and every card in it -
								# presented AND still-sitting leaver - rides the row's own
								# movement RIGIDLY (INSTANTLY on resize / drift - the
								# width-follow is never tweened): each one maps to the
								# marker it already sits on (closest marker, never an index
								# shuffle), while an in-flight ARRIVAL keeps its own deal
								# flight (ROUND 60: the row's shape was already solved at
								# the group's flight start - parallel_arrival_solve /
								# parallel_departure_close - so the group's completion
								# settle is an idempotent no-op and the row already rests
								# at the current width the moment it lands).
								# ROUND 67: a QUEUED shuffle for the side also holds - the
								# resort's own gather+deal owns the row's next shape; an
								# eager generic pass here read as another resort wave
								if view.hand_anim._side_has_queued_departures(p) \
												or view.hand_anim.side_group_active(p) \
												or view.shuffle_pending(p):
												view._hand_fit_depth[p] = _plane_depth(p)
												_hold_ride_row(p, row, instant)
												continue
								# ROUND 45/46/56/57: the LAID list - the cards this pass actually
								# places, in the ARRIVAL-RANK order (the state's hand_visual_order:
								# a fresh arrival takes the MOST-RIGHT slot whatever mid-hand index
								# the engine reported; old cards keep their left-to-right order). A
								# card whose presentation event is still queued (pending /
								# timeline-ahead) gets NO view at its final slot, and the whole
								# DEPARTING group (their leaving events still queued behind the
								# paced timeline) is out UP FRONT - the row re-solves ONCE for the
								# group, never one "resort" wave per departing card.
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								# ROUND 65: the LAID list - the PRESENTED PROJECTION's solve members
								# (the cards whose presentation events PLAYED; a pending arrival and a
								# still-sitting leaver are both out - the old state-hand filter could
								# drift between two passes of one batch, and every later solve then
								# read as ANOTHER visible "resort" wave). The projection is maintained
								# by the sequence controller at each event's own play moment.
								var laid: Array = view.hand_anim.presented_hand_cards(p)
								var n := laid.size()
								# ROUND 48: the row only re-solves when its structure CHANGED - a
								# count mismatch or an explicit relayout trigger (instant:
								# perspective swing / refit / pane resize / drift). When the marker
								# count already matches, the CURRENT solve stands: a drain-time
								# layout after a regular draw keeps every card exactly where it
								# rests ("drawing new cards by ocgapi regulary should not make
								# resorting").
								var marker_n := row.get_child_count()
								# ROUND 56: the mismatch is measured against the LAID count (the cards
								# this pass actually places), NOT the raw hand size
								var solved_n := n
								if marker_n != n:
												view._refresh_hand_markers(p, n)
								else:
												# the row keeps its CURRENT solve - the marker mapping below
												# reads the EXISTING markers (never out of range)
												solved_n = marker_n
								view._hand_fit_depth[p] = _plane_depth(p)
								if n == 0:
												if marker_n != 0:
																view._refresh_hand_markers(p, 0)
												continue
								# ROUND 37: the left-to-right stacking step (toward the camera) -
								# compressed rows stack with each card on top of its left neighbor
								var step := view._hand_stack_step(p)
								# ROUND 45/49: the resting rotation IS the row's shared rotation; the
								# per-card rotation comes from _hand_card_rotation below (a live-reveal
								# card rests facing the camera)
								var row_rot := view._hand_row_rotation(p, row)
								var marker_i := 0
								for card in laid:
												# ROUND 46 fix: explicit type + get() (the old ternary could not be
												# type-inferred - a hard PARSE ERROR that kept the duel scene from
												# compiling).
												var cview: DuelCardView = view._views.get(card, null)
												if cview == null:
																cview = view._ensure_view(card)
																# ROUND 53: a pending hand card is refused a view by _ensure_view -
																# it stays off-board until its own presentation event plays
																if cview == null:
																				continue
												# ROUND 67: a member whose view is already flying OUT (its loc
												# points at a pile / field destination - a departure or transition
												# flight a sync path just started) keeps its course - the laid pass
												# never stamps it back into the row (the stamp + retarget here was
												# the last steal-back path; see hand_animator's solve guards)
												if cview.is_animating() and cview.loc != C.LOCATION_HAND:
													continue
												cview.con = p
												cview.loc = C.LOCATION_HAND
												cview.seq = hand.find(card)
												cview.pos_flag = card.pos
												# ROUND 44/46: a card mid-deal / mid-flight owns its own tween toward
												# its slot. The flight is NEVER snapped anymore (the old instant
												# re-layout KILLED the deal tween mid-air); it is only RE-TARGETED
												# when the slot itself moved out from under it (camera refit /
												# perspective swing / pane resize re-solved the row).
												var animating := cview.is_animating()
												if not animating:
																# ROUND 49: a card in the live reveal set keeps its face-up state
																# and its faces-to-camera resting rotation
																var face_up := view._face_visible(card, C.LOCATION_HAND) \
																				or view._revealed_cards.has(card)
																cview.face_visible = face_up
																cview.note_face(face_up)
																# ROUND 51: a face-up hand card whose art is still missing gets the
																# BLOCKING gate here - the art (or the themed cover) is in place
																# BEFORE the face renders.
																if face_up and cview.face_texture == null:
																				view._ensure_face(cview)
																				cview.rotation = view._hand_card_rotation(p, card, row)
												# ROUND 34: TRUE card size in the hand too - the same mesh scale as
												# deck / field cards
												cview.scale = Vector3.ONE
												# ROUND 56: (unreachable safety) a laid card with NO solved slot (its
												# index runs past the row's CURRENT solve) keeps its CURRENT
												# position; the drain settle re-solves the row.
												if marker_i >= solved_n:
																marker_i += 1
																continue
												# ROUND 38: player-relative marker (the far row is reversed) - world
												# target = the row container's plane + the solved centered x + the
												# stacking step
												var marker_x := view._hand_marker_x(p, marker_i, solved_n, row)
												var target := Vector3(
																				row.position.x + marker_x, row.position.y, row.position.z) \
																				+ step * marker_i
												if animating:
																# ROUND 46: the flight's destination vs the freshly solved slot -
																# only a REAL slot move re-aims the flight (a smooth retarget,
																# never the old snap that cut deals mid-air).
																# ROUND 57: the re-aim's ROTATION target is the ROW rotation - the
																# old cview.rotation target froze a mid-flight pose slerp at its
																# CURRENT turn, and the card landed in the row pose a blink late.
																var flight_target := cview.tween_target()
																if flight_target != Vector3.ZERO \
																				and flight_target.distance_to(target) > 0.05:
																				cview.retarget_flight(target, row_rot)
																cview.set_base_y(target.y)
																marker_i += 1
																continue
												if instant or cview.position.distance_to(target) > 0.005:
																cview.animate_to(target, row_rot, 0.0 if instant else 0.22, instant)
												cview.set_base_y(target.y)
												view._update_view_flags(card, cview)
												marker_i += 1


## Camera-space depth of one hand row's center - used to detect that
## the squeeze budget changed (camera refits, perspective swings). The
## live ROW position is the reference (the near row rides the camera).
func _plane_depth(p: int) -> float:
				if view.camera == null or p >= view._hand_rows.size():
								return 0.0
				return -view.camera.to_local(view._hand_rows[p].position).z


## ROUND 59: the GROUP-HOLD's rigid ride - the side's row still has
## QUEUED (unplayed) hand departures or an ACTIVE flight group (an
## arrival / departure batch mid-air), so this pass keeps the row's
## CURRENT SHAPE (no marker re-solve - the still-sitting leavers keep
## their slots until their own flights play; the in-flight arrivals
## keep their own deal flights) while every card that currently sits
## in the row FOLLOWS the row's own movement (a pane resize re-solved
## the budget, the camera refit, a perspective swing) - INSTANTLY on
## resize / drift (the width-follow is never tweened - the original
## repo's behavior). Each card - presented or still-sitting leaver -
## maps to the marker it is CLOSEST to (it is resting on its own old
## marker, so the mapping is stable and never an index shuffle); a
## mid-flight card is RE-AIMED at the same marker's live world
## position. Nothing compresses, nothing overlaps, nothing detaches
## from the row mid-group.
func _hold_ride_row(p: int, row: HBox3D, instant := false) -> void:
				# ROUND 65: the held list - the RIDING PROJECTION (the solve members
				# PLUS the still-sitting leavers, whose leaving events are still
				# queued; their views rest at their slots until each one's own
				# flight plays). One list from the projection - never two loops that
				# could disagree about membership.
				var held: Array = view.hand_anim.presented_riding_cards(p)
				var marker_n := row.get_child_count()
				if marker_n <= 0 or held.is_empty():
								return
				var step := view._hand_stack_step(p)
				var row_rot := view._hand_row_rotation(p, row)
				for card in held:
								var cv: DuelCardView = view._views.get(card, null)
								if cv == null or not is_instance_valid(cv):
												continue
								# an in-flight ARRIVAL is its own deal flight's business -
								# its group's settle re-solves the row (at the CURRENT
								# width) the moment it lands
								if view.hand_anim.is_arrival_in_flight(p, cv) and cv.is_animating():
												continue
								# ROUND 67: a view flying OUT of the row keeps its course
								# (the ride never steals a departure back onto a marker)
								if cv.is_animating() and cv.loc != C.LOCATION_HAND:
												continue
								# the marker this card already sits on (closest)
								var best_i := -1
								var best_d := INF
								for mi in marker_n:
												var mk := row.get_child(mi) as Node3D
												if mk == null:
																continue
												var mpos := Vector3(row.position.x + mk.position.x,
																row.position.y, row.position.z) + step * mi
												var d := cv.position.distance_to(mpos)
												if d < best_d:
																best_d = d
																best_i = mi
								if best_i < 0:
												continue
								var best_mk := row.get_child(best_i) as Node3D
								var target := Vector3(row.position.x + best_mk.position.x,
																row.position.y, row.position.z) + step * best_i
								if cv.is_animating():
												# a mid-flight card re-aims at the same marker's
												# live position (the flat retarget - never a snap)
												var tt := cv.tween_target()
												if tt != Vector3.ZERO and tt.distance_to(target) > 0.01:
																cv.retarget_flight(target, row_rot)
								elif cv.position.distance_to(target) > 0.005:
												cv.animate_to(target, row_rot, 0.22, instant)
								cv.set_base_y(target.y)
								view._update_view_flags(card, cv)


## ROUND 45: the scene toggles this around every event batch - true
## while the paced playback queue still holds events (the state is
## already ahead of the view). When it flips back to false the hand
## rows re-layout instantly so any card whose event never animated
## still lands correctly (the safety net).
## ROUND 46: the scene pushes the set of hand cards whose presentation
## event (draw / move-into-hand) is still queued. _layout_hands skips
## them until their event plays (then animate_draw / animate_move own
## the card), so nothing ever pre-places a not-yet-drawn card.
func set_pending_hand_cards(pending: Dictionary) -> void:
				view._pending_hand_cards = pending


## ROUND 57: the scene feeds the DEPARTING hand cards (a queued MSG_MOVE
## OUT of the hand whose playback has not reached it yet). Their views
## stay at their slots until each one's own flight plays, but every
## hand-row solve skips the WHOLE group up front - a run of departures
## in one batch (a spell returning the hand to the deck, a multi-card
## cost) re-solves the row ONCE, never one "resort" wave per card.
func set_departing_hand_cards(departing: Dictionary) -> void:
				view._departing_hand_cards = departing


func set_timeline_ahead(ahead: bool) -> void:
				if view._timeline_ahead == ahead:
								return
				view._timeline_ahead = ahead
				if not ahead:
								# non-instant: mid-flight deals keep their tweens; the
								# cards that never animated land with a short slide
								_layout_hands(false)


func _layout_all(instant := true) -> void:
				view._sync_board({})
				view._fit_camera()
				_layout_hands(instant)
