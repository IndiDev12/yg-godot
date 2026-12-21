# reveal.gd - hand-row rotations + the selective hand reveal.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
#
# ROUND 51 - the reveal is a REAL 3D half-turn now:
#   - the confirmed card(s) rotate 180 degrees AROUND THEIR OWN CENTER
#     (quaternion slerp - always the clean half-turn about the card's
#     vertical axis, never an euler long-way-around), so the flip reads
#     like a physically turned card, not an orientation tween;
#   - the face points at the AUDIENCE of the reveal - the OTHER side of
#     the revealing player: the opponent's reveal turns its faces TOWARD
#     the viewer, the own-side reveal turns its faces AWAY (showing the
#     card to the other player) - the flip ANIMATION is seen by both
#     players whichever side reveals, exactly like turning a real card
#     in your hand around for the opponent to read;
#   - the reveal resolves cards by IDENTITY (the apply-time tagged
#     objects), never by a (con, loc, seq) that a later event in the
#     same batch may have re-pointed at different cards - the "preview
#     shows the info of other card in hand instead of the actual
#     revealed one(s)" bug;
#   - a card still mid-flight (an add whose phase-1 flight runs) flips
#     the moment its flight completes (defer_flight_done) - the reveal
#     never kills a running flight.
class_name View3DReveal
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


## ROUND 45: the ONE shared rotation of a hand row - the CAMERA-PLANE
## ALIGNMENT (the standard "perfect billboard" technique, solved
## through the view projection rather than fixed 3D coordinates):
## every card of the row shares the CAMERA's exact orientation, so
## the cards render perfectly PARALLEL to the screen plane and the
## projection draws them undistorted (no perspective skew at the row's
## edges - the old per-card look-at fanned the row, and the shared
## yaw-from-center + fixed recline still skewed the edge cards).
## The FAR row (the opponent's, card backs to the viewer) uses the
## same camera basis flipped 180 degrees around the camera's up axis,
## so the BACKS face the viewer squarely. All cards of a row share
## ONE rotation (a straight screen-parallel strip, no fan), each card
## keeps its micro depth step toward the camera (HAND_STACK_STEP) so
## a compressed row still stacks left-to-right without z-fighting.
func _hand_row_rotation(p: int, row: HBox3D) -> Vector3:
				if view.camera == null:
								return DuelCardView.hand_rotation(p == view.perspective)
				var b := view.camera.global_transform.basis
				if p != view.perspective:
								# the far row: the same screen-parallel plane, backs to the
								# camera (the flip rides the camera's own up axis - it has no
								# roll, so this is a clean 180-degree turn in screen space)
								b = b * Basis(Vector3.UP, PI)
				return b.get_euler()


## ROUND 49/50: ONE hand card's resting rotation - the row's shared
## billboard, except a card in the LIVE reveal set: it rests at its
## recorded reveal rotation (faces to the reveal's audience).
func _hand_card_rotation(p: int, card, row: HBox3D) -> Vector3:
				if card != null and view._revealed_rots.has(card):
								return view._revealed_rots[card]
				return _hand_row_rotation(p, row)


## ROUND 51: the reveal rotation for side p - the FACES point at the
## reveal's audience, the OTHER side of the revealing player. When the
## audience is the near viewer (the opponent reveals) the faces turn
## toward the camera; when the audience is the far side (the own side
## reveals - showing its hand to the opponent) the faces turn AWAY,
## the card backs to the viewer. Either way the 180-degree turn is the
## animation BOTH players see.
func _hand_reveal_rotation(p: int) -> Vector3:
				if view.camera == null:
								return DuelCardView.hand_rotation(p != view.perspective)
				var b := view.camera.global_transform.basis
				# the audience side of the reveal
				var audience := 1 - p
				if audience != view.perspective:
								# the audience sits across the table: the same screen-parallel
								# plane flipped 180 degrees (faces to the far side)
								b = b * Basis(Vector3.UP, PI)
				return b.get_euler()


## ROUND 49/50: the SELECTIVE reveal - only the cards the engine
## CONFIRMED (the MSG_CONFIRM_CARDS list: the related / selected
## card(s)) rotate their FRONTS to the reveal's audience; the rest of
## the hand keeps its backs ("should only reveal related or selected
## card(s), not all hand cards"). Each revealed card gets the forced
## texture gate (the art or the cover is in place BEFORE the flip),
## stays hoverable / previewable while the reveal notice waits, and a
## card still mid-flight keeps its flight - its flip fires the moment
## the flight completes. Returns the flip duration (0 when nothing
## flipped).
## ROUND 51: `tagged` is the apply-time identity list (e["_cards"]) -
## parallel to `refs`; a null entry falls back to the (con, loc, seq)
## lookup. The reveal can never name the wrong card again.
func reveal_hand_cards(p: int, refs: Array, tagged: Array = []) -> float:
				if p < 0 or p > 1:
								return 0.0
				var dur := 0.45
				var hand: Array = view.state.zones[p][C.LOCATION_HAND]
				var rot := _hand_reveal_rotation(p)
				var flipped := 0
				for i in refs.size():
								var ref: Dictionary = refs[i]
								if ref == null:
												continue
								var card = null
								if i < tagged.size() and tagged[i] != null:
												card = tagged[i]
								else:
												card = view.state.get_card(int(ref.get("con", p)),
																C.LOCATION_HAND, int(ref.get("seq", -1)))
								if card == null or not hand.has(card):
												continue
								var cview: DuelCardView = view._views.get(card, null)
								if cview == null:
												cview = view._ensure_view(card)
												# ROUND 53: a pending hand card is refused a view -
												# its presentation event owns it
												if cview == null:
																continue
								view._revealed_cards[card] = true
								view._revealed_rots[card] = rot
								# the forced texture gate: the art (or the cover) is in
								# place BEFORE the card flips
								var t := view._blocking_face_texture(int(card.code))
								if t != null:
												cview.set_face_texture(t)
								cview.note_face(true)
								if cview.is_animating():
												# ROUND 51: the flip waits for the running flight to
												# complete (the reveal never cuts a flight); the
												# flight's landing rotation becomes the reveal's
												cview.retarget_flight(cview.tween_target(), rot)
												var fview := cview
												fview.defer_flight_done(func() -> void:
																if not is_instance_valid(fview):
																				return
																if view.state != null \
																				and (view.state.zones[p][C.LOCATION_HAND] as Array).has(card):
																				fview.animate_flip_180(rot, dur)
												)
								else:
												cview.animate_flip_180(rot, dur)
												cview.set_base_y(cview.position.y)
								view._update_view_flags(card, cview)
								flipped += 1
				if flipped == 0:
								return 0.0
				return dur + 0.05


## ROUND 49/50: the reveal's INVERT - only the cards of the LIVE reveal
## set rotate back to the resting row plane (the same half-turn in
## reverse); the faces flip back to their ORIGINAL visibility mid-
## rotation (past the edge-on moment, so the swap is invisible) and
## the hover / preview rights return to normal. A card still mid-
## flight keeps the flight (its landing rotation becomes the row's).
## Returns the flip duration.
func unreveal_hand_cards(p: int) -> float:
				if p < 0 or p > 1:
								return 0.0
				var dur := 0.45
				var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
				var row_rot := _hand_row_rotation(p, row)
				var hand: Array = view.state.zones[p][C.LOCATION_HAND]
				var live: Array = []
				for card in view._revealed_cards.keys():
								live.append(card)
				for card in live:
								if card == null or not is_instance_valid(card) or not hand.has(card):
												view._revealed_cards.erase(card)
												view._revealed_rots.erase(card)
												continue
								var cview: DuelCardView = view._views.get(card, null)
								if cview == null:
												view._revealed_cards.erase(card)
												view._revealed_rots.erase(card)
												continue
								if cview.is_animating():
												cview.retarget_flight(cview.tween_target(), row_rot)
								else:
												cview.animate_flip_180(row_rot, dur)
												cview.set_base_y(cview.position.y)
				# ROUND 66: the face restore is a MANAGED DELAY (channel timers):
				# the sequence barrier SEES it - a later event can never land on a
				# mid-flip reveal - and the skip pass restores the faces instantly
				# (the old uncancellable SceneTreeTimer was invisible to it).
				var restore_faces := func() -> void:
								if not is_instance_valid(view) or view.state == null:
												return
								var done: Array = []
								for card in view._revealed_cards.keys():
												done.append(card)
								for card in done:
												view._revealed_cards.erase(card)
												view._revealed_rots.erase(card)
												var cview: DuelCardView = view._views.get(card, null)
												if cview != null and is_instance_valid(cview):
																cview.note_face(view._face_visible(card, C.LOCATION_HAND))
																view._update_view_flags(card, cview)
				var dir: DuelTweenDirector = view.anim
				if dir != null and is_instance_valid(dir):
								dir.delay(dur * 0.45, DuelTweenDirector.CH_TIMERS, restore_faces)
				else:
								var timer := view.get_tree().create_timer(dur * 0.45)
								timer.timeout.connect(restore_faces)
				return dur


## R73 - T4: re-face EVERY hand card of side p after a PERSPECTIVE
## SWING (self mode). The layout's laid pass refreshes faces only for
## non-animating cards and its HOLD/RIDE path never touches them - a
## held row (queued departures / an active group / a queued shuffle or
## confirm - exactly the state during a mid-flow select prompt) kept
## the previously-FAR side COVERED toward the new viewer: the
## "current player's card textures black out on view switch" report.
## Turning a face ON is always safe (T3); turning one OFF defers to the
## flight's completion (the blackout rule).
func refresh_hand_faces(p: int) -> void:
								if p < 0 or p > 1 or not is_instance_valid(view) or view.state == null:
												return
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
								for card in hand:
												if card == null:
																continue
												# a pending card's own presentation event owns it
												if view._pending_hand_cards.has(card):
																continue
												var cview: DuelCardView = view._views.get(card, null)
												if cview == null or not is_instance_valid(cview):
																continue
												# a view flying OUT of the hand keeps its course
												if cview.is_animating() and cview.loc != C.LOCATION_HAND:
																continue
												var want_up := view._face_visible(card, C.LOCATION_HAND) \
																				or view._revealed_cards.has(card)
												cview.face_visible = want_up
												if want_up:
																# ON is safe mid-anything; bind the art (or the themed cover)
																# FIRST so the quad never shows unbound
																if cview.face_texture == null:
																				view._ensure_face_noblock(cview)
																cview.note_face(true)
												else:
																if cview.is_animating():
																				# OFF defers to the flight's own completion (T3)
																				var fv := cview
																				var fcard = card
																				var fview = view
																				fv.defer_flight_done(func() -> void:
																								if not is_instance_valid(fv) or fv.loc != C.LOCATION_HAND:
																												return
																								if not is_instance_valid(fview) or fview.state == null:
																												return
																								fv.note_face(fview._face_visible(fcard, C.LOCATION_HAND))
																				)
																else:
																				cview.note_face(false)
												# land the resting rotation at once (the per-frame loop holds it
												# afterwards); a card in the live reveal set keeps its reveal pose
												if not cview.is_animating() and row != null:
																cview.rotation = view._hand_card_rotation(p, card, row)


func cam_to_row(p: int, row: HBox3D) -> Vector3:
				if row == null or view.camera == null:
								return Vector3(0.0, 0.0, 1.0)
				return view.camera.global_position - row.position


## ROUND 44: the rotation a hand card RESTS at (the _process loop's
## shared row rotation) - the paced draw / move flights target this so
## they land exactly where the resting pose holds (no end-of-tween
## rotation snap).
func _hand_rest_rotation(p: int) -> Vector3:
				if p < view._hand_rows.size() and view._hand_rows[p] != null:
								return _hand_row_rotation(p, view._hand_rows[p])
				return DuelCardView.hand_rotation(p == view.perspective)
