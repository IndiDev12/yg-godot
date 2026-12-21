# hand_animator.gd - hand resort / marker-slot machinery + stat-row screen order.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DHandAnimator
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D

func _init(v: DuelView3D) -> void:
								view = v

## ROUND 54: the PRESENTED hand cards - the hand's cards whose
## presentation event (a DRAW / a MOVE into the hand) already PLAYED.
## A card whose event is still queued behind the paced timeline is in
## the state hand but is NOT presented: it must never get a marker, a
## slot, a glide - NOTHING. Pending cards can still carry a LEFTOVER
## view from their previous zone (a deck-stack view, a grave view, a
## field view), so every hand loop has to skip them by the CARD, never
## by "has no view" - the leftover view is exactly what used to glide
## the not-yet-drawn card out of the deck pile into its hand slot
## ("the card is drawn before the draw phase, then it disappears and is
## drawn again" - recenter_hand moved the pending card's DECK view, and
## animate_deal_from then snapped it back to the deck for the deal).
## The row also solves its markers for the PRESENTED count ONLY, so no
## pre-opened empty hole ever sits where a pending card would land
## ("black meshes or empty space in their places before these actually
## drawn/added").
## ROUND 65: the PRESENTED hand cards - the cards whose presentation
## events (a DRAW / a MOVE into the hand) have PLAYED - read from the
## PRESENTATION PROJECTION (see sequence/presented_hand.gd). The old
## derivation (the state hand minus the batch-time pending/departing
## guess-sets) could disagree between two passes of one batch - a
## mis-tracked card turned every later solve into ANOTHER visible
## "resort" wave (2, 3, even 4 loops). The projection is maintained
## by the sequence controller at each event's own STATE-APPLICATION
## stage, so every solve, settle and layout pass reads the SAME list
## and a repeat pass is a visual no-op.
## A projection member the state hand already DROPPED (its leaving
## event still queued - a still-sitting leaver) is NOT a solve member:
## its own event's parallel close owns the row's ONE wave.
func presented_hand_cards(p: int) -> Array:
								var out: Array = []
								if p < 0 or p > 1 or view.state == null:
										return out
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								for card in _presented_row(p):
										if card == null:
												continue
										if not hand.has(card):
												continue  # a still-sitting leaver - not a solve member
										out.append(card)
								return out

## ROUND 65: the index of `card` among the PRESENTED hand cards (-1
## when the card itself is not presented) - the marker mapping's
## coordinate system over the projection order (the same list the row
## solves by), so the mapping and the solve can never disagree.
func presented_hand_index(p: int, card) -> int:
								if p < 0 or p > 1 or view.state == null or card == null:
										return -1
								return presented_hand_cards(p).find(card)

## ROUND 65: the RIDING projection - every projection member
## INCLUDING the still-sitting leavers (their leaving events still
## queued; the state hand already dropped them but their views rest
## at their slots). The held-row ride (a pane resize / camera drift
## while a departure group is still queued) moves exactly these.
func presented_riding_cards(p: int) -> Array:
								if p < 0 or p > 1:
										return []
								return _presented_row(p).duplicate()

## The raw per-side projection (the scene's DuelPresentedHand), with
## a graceful fallback to the derived filter for a bare view that no
## scene wired up (headless checks).
func _presented_row(p: int) -> Array:
								if p < 0 or p > 1 or view.state == null:
										return []
								if view.hand_presented != null:
										return view.hand_presented.cards(p)
								# fallback: the pre-projection derivation (pending / departing filters)
								var out: Array = []
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								for card in view.state.hand_visual_order(p):
										if card == null:
												continue
										if view._pending_hand_cards.has(card):
												continue
										if view._departing_hand_cards.has(card):
												continue
										out.append(card)
								return out

## ROUND 60: THE PARALLEL REALTIME HAND LAYOUT SYSTEM - the owner's
## order: "SHOULD BE DRAWING AND ARRANGEMENT AND UPDATING LAYOUT OF
## HAND CARDS IN PARALLEL IN REALTIME AT SAME TIME FOR ANY EVENT THAT
## CHANGE LAYOUT OF HAND CARDS, BUT SHOULD TOO CONSIDER THAT NOT
## CONFLICT NOR RACING AGAIN". The system is STATE-DRIVEN, ORDERED and
## CONSTRAINED - one tween-animated GROUP per hand-layout-changing
## event, never a later second wave, never an eager wave ahead of an
## unplayed event:
##   - per-CARD hand states in relation to the action:
##       PENDING  - in the state hand, presentation event still
##                  queued: NO view, NO marker, NOTHING touches it
##                  (no pre-opened hole ever betrays where a not-yet-
##                  drawn card will sit, and no pass moves its
##                  leftover previous-zone view);
##       FLYING   - registered in a ledger, mid-flight to its FINAL
##                  solved slot (arrivals) or out of the row
##                  (departures); no pass re-aims it - it is already
##                  where the solve wants it;
##       SETTLED  - resting exactly on its solved slot;
##       REVEALED - face-up through the live reveal set (flips keep
##                  their own animation; the row owns the rotation).
##   - THE ARRIVAL RULE (add -> reveal, ordered): when an arrival
##     event plays, the row re-solves its markers for the NEW
##     presented count and every OTHER presented card GLIDES to its
##     shifted slot in the SAME INSTANT the arrival's own deal / arc
##     flight runs - the DRAWING and the ARRANGEMENT are ONE parallel
##     realtime GROUP (parallel_arrival_solve + the flight). The
##     arrival flies STRAIGHT to its FINAL solved slot, so when it
##     lands and its reveal (the flight's rotation slerp / the
##     confirm flip) completes, NOTHING re-solves after it - the
##     "resort after the reveal" is satisfied vacuously and the ONE
##     wave the owner sees IS the parallel solve;
##   - THE DEPARTURE RULE (symmetric): when a leaver's own flight
##     STARTS, the row re-solves for the reduced presented count and
##     the remaining cards GLIDE the gap closed in the SAME INSTANT -
##     one parallel group with the outbound flight
##     (parallel_departure_close). A whole QUEUED departure group (a
##     tribute batch, a multi-card cost) holds the row's shape until
##     the LAST leaver's flight starts, then closes ONCE for the
##     group - never an eager close into a still-sitting leaver's
##     slot, never one wave per leaver (the round-56/59 "resorting
##     looped 2, 3, even 4 times" class);
##   - THE MIXED CASE (an arrival while hand DEPARTURES are still
##     QUEUED behind it): the arrival solves NOTHING (the row's shape
##     stays held - an eager solve would compress the row INTO the
##     still-sitting leavers' slots before their own flights play);
##     the arrivals land at the row's append edge and the LAST
##     leaver's parallel close pulls the whole row - arrivals
##     included - into the solved shape in ONE wave;
##   - THE SETTLE GATE (_settle_hand_row -> recenter_hand): every
##     group's completion passes through it; it is IDEMPOTENT - it
##     only ever moves a card resting OFF its solved slot (a resize
##     race stray), so on the normal path it is a visual no-op and
##     repeated calls cannot loop the resort;
##   - a HAND-level state rides with it: STEADY (empty ledgers) /
##     DEALING (flights in the air) / SETTLING (the idempotent pass).
var _arrival_ledger := {0: [], 1: []}
## ROUND 59: the DEPARTURE ledger - the symmetric group for cards
## LEAVING the hand (a summon / a set / an effect moving a hand card to
## the field, a send back to the deck): each leaver's own flight
## registers, and the ONE settle (the row's compression wave that closes
## its slot) runs when the group's LAST flight lands - never an eager
## solve at a leaver's take-off, never a second wave from a follow-up
## event (the round-56/58 "resorting looped 2, 3, even 4 times").
var _departure_ledger := {0: [], 1: []}

## ROUND 61: registers ONE arrival flight into row p's group. Call at
## the moment the flight starts (animate_draw's deals / animate_move's
## hand arrival). The arrival is a PHASE PIPELINE from here, each phase
## riding the card's own flight-completion promise (defer_flight_done)
## so the ORDER is mechanical, never timer-raced:
##   PHASE 1  ADD      - the covered takeoff + the row's parallel
##                      arrangement solve run as ONE tween-animated group
##                      (the drawing and the arrangement in parallel,
##                      in realtime). ROUND 64: the arrival's TURN rides
##                      the SAME flight - the rotation slerp folds into
##                      the deal / arc and completes strictly BEFORE the
##                      card reaches the hand container's entering edge
##                      (see _arrival_flip_span), so the reveal IS part
##                      of the travel tween itself;
##   PHASE 2  LAND     - the flight completes: arrival_landed decides
##                      whether any turn is still owed (a folded arrival
##                      owes NOTHING - it landed already in its final
##                      orientation);
##   PHASE 3  REVEAL   - only for the UNFOLDED leftovers: a card whose
##                      turn a live engine reveal (a CONFIRM) owns, or
##                      a legacy covered flight's hidden settle - the
##                      in-place flip (animate_flip_180) plays here;
##   PHASE 4  SETTLE   - the ONE resort (through the _settle_hand_row
##                      gate) runs only when the LAST member is
##                      CONFIRMED done - "after confirm that is
##                      revealed resorting the hand". The settle is the
##                      idempotent pass: the row was already arranged at
##                      the flight start, so it applies the solved
##                      layout and normally moves NOTHING (repeated
##                      calls can never loop the resort).
func register_hand_arrival(p: int, cview: DuelCardView) -> void:
								if p < 0 or p > 1 or cview == null or not is_instance_valid(cview):
																return
								var group: Array = _arrival_ledger[p]
								if not group.has(cview):
																group.append(cview)
								var fp := p
								# ROUND 68: capture the INSTANCE ID, never the node. A freed
								# capture is substituted with NULL at call time (Godot 4.6:
								# "Lambda capture ... was freed. Passed 'null' instead."),
								# which used to run arrival_landed(fp, null) -> the early
								# null return WEDGED the ledger (the freed member was never
								# erased). instance_from_id() returns null for a freed node
								# with no engine error, and the id-based drain still matches
								# the DEAD member inside the ledger by its recorded id.
								var vid := cview.get_instance_id()
								cview.defer_flight_done(func() -> void:
																var cv2 = instance_from_id(vid)
																if cv2 == null:
																								_drain_dead_arrival(fp, vid)
																else:
																								arrival_landed(fp, cv2)
								)

## ROUND 61/64: PHASE 2 - the arrival's own flight really completed.
## ROUND 64: a FOLDED arrival (the ordinary draw / hand-add now) had
## its ENTIRE turnover inside the flight's own rotation slerp - the
## reveal flipped the card over (or the covered settle stood it up)
## strictly before the hand container's edge, and the remaining road
## glided in the already-final orientation - so the landing owes NO
## second turn: the member goes straight down. Only the UNFOLDED
## leftovers (a card a live engine reveal owns, or a legacy covered
## flight's hidden arrival) take an in-place turn here: the reveal flip
## for a face the viewer may see (a flight of its own so the paced
## timeline awaits it), the smooth covered settle for a hidden card
## onto the row's COVERED rest (it must never be snapped upright by
## the per-frame resting loop's one-frame blink). The member STAYS in
## the ledger through its turn - the group is not done until every
## member's reveal / settle is confirmed.
func arrival_landed(p: int, cview: DuelCardView) -> void:
								if p < 0 or p > 1 or cview == null:
																return
								# ROUND 66: the view was FREED mid-flight (the orphan sweep / a tag
								# swap) - the director's lost-resolution already fired this promise,
								# so the ledger must still DRAIN: drop the dead member, settle when
								# it was the last (the old early-return wedged the group forever -
								# the barrier burned its whole bound on every such event).
								if not is_instance_valid(cview):
																var g0: Array = _arrival_ledger[p]
																g0.erase(cview)
																if g0.is_empty():
																								_settle_hand_row(p)
																return
								var group: Array = _arrival_ledger[p]
								# the ledger lost the card (a departure re-aimed it at another
								# zone before it landed) - its new flight owns it, no phase of
								# ours touches it
								if not group.has(cview):
																return
								# ROUND 64: the FOLDED arrival - the whole turnover already
								# rode the card's OWN deal / arc flight (its rotation slerp
								# completed strictly before the hand container's edge - see
								# board_sync's deals / _arrival_flip_span): the card lands
								# ALREADY in its final orientation, there is NO in-place
								# flip / settle left to play. The flag is consumed so a
								# later, ordinary covered flight can never inherit it.
								if cview.flight_turn_folded:
																cview.flight_turn_folded = false
																arrival_flight_done(p, cview)
																return
								var card = view.state_card_of(cview)
								var in_hand := false
								if card != null and view.state != null \
																and cview.loc == C.LOCATION_HAND \
																and (view.state.zones[p][C.LOCATION_HAND] as Array).has(card):
																in_hand = true
								# the face must be visible to THIS viewer and not already
								# owned by a live engine reveal (MSG_CONFIRM_CARDS' flip is
								# that flow's business)
								var reveal := in_hand and view._face_visible(card, C.LOCATION_HAND) \
																and not view._revealed_cards.has(card)
								if not reveal:
																# ROUND 63: a HIDDEN arrival (the far side's hand, or any
																# card the viewer may not see) landed at the flat
																# FACE-DOWN deal pose - it takes its own smooth in-place
																# turn onto the row's COVERED rest now. The per-frame
																# resting loop would otherwise snap the pose upright in
																# ONE frame (the "rotated ... in a blink" glitch); the
																# turn never shows the art (the render face stays
																# hidden end to end - the viewer watches the cover
																# slide into the hand and stand up covered, exactly
																# like the opponent's draw reads at a real table).
																# A card in the live reveal set (an engine CONFIRM
																# owns its flip) is NOT touched here - that flow
																# turns it, and the member settles with the confirm.
																if in_hand and not view._face_visible(card, C.LOCATION_HAND):
																								var fs := p
																								cview.animate_flip_180(view._hand_rest_rotation(p), 0.30)
																								cview.defer_flight_done(func() -> void:
																																arrival_flight_done(fs, cview)
																								)
																								return
																arrival_flight_done(p, cview)
																return
								# PHASE 3 - the REVEAL: the art is in place (the flight gated it)
								# before the flip starts, the face turns ON with the flip (the
								# front quad is back-face culled at the face-down deal pose -
								# it faces the table - so the switch itself is invisible: the
								# half-turn IS the reveal, a full turnover onto the row's
								# face-up rest), and the member's ledger slot rides the flip's
								# own completion promise: the group settles only when the
								# reveal is CONFIRMED.
								cview.note_face(true)
								if cview.face_texture == null:
																var t := view._blocking_face_texture(cview.code)
																if t != null:
																								cview.set_face_texture(t)
								cview.animate_flip_180(view._hand_rest_rotation(p))
								var fp := p
								cview.defer_flight_done(func() -> void:
																arrival_flight_done(fp, cview)
								)

## ROUND 59/61: PHASE 4 - one arrival's reveal really completed (or it
## had no reveal): it leaves the ledger; when the LAST member is down
## the ONE settle runs (through the _settle_hand_row gate - nothing
## else may be in flight or still queued behind the paced timeline).
func arrival_flight_done(p: int, cview: DuelCardView) -> void:
								if p < 0 or p > 1:
																return
								var group: Array = _arrival_ledger[p]
								group.erase(cview)
								if not group.is_empty():
																return   # more reveals in the air - the group is not done
								_settle_hand_row(p)

## ROUND 64: the FOLDED turn's share of one hand-arrival flight - the
## fraction of the road by which the drawn / added card's turnover must
## be COMPLETE: strictly BEFORE the card's horizontal path crosses the
## hand container's entering edge - the row's CURRENT SOLVED EXTENT on
## the side its deck sits (the near row grows along world +X with its
## deck at +COL_EDGE, the far row along world -X with its deck at
## -COL_EDGE; the row was just re-solved for the arrival's own count,
## so the container already holds its slot). The card flips over out
## on the open board and ENTERS the hand strip already in its final
## orientation - "the flipping of a drawn card finished in the tween
## before it reaches the right side edge of the hand cards container"
## - never a flip that only STARTS at the landing.
## The math is exact: the deal's bezier bends only the HEIGHT, so the
## card's horizontal progress is LINEAR in the tween's parameter
## (x(t) = x0 + (x1 - x0) * t) and the edge crossing sits at an exact
## ratio of the road. The turn is scheduled to finish a MARGIN earlier
## still, clamped to a readable band: never a near-instant snap (the
## floor), never a flip that drags past the edge or past the arrival
## (the ceiling). Degenerate crossings (a spawn already inside the
## row, an append-slot target beyond the edge, a vertical drop) fall
## back to the same sane band.
func _arrival_flip_span(p: int, spawn_x: float, target_x: float) -> float:
								if p < 0 or p > 1:
																return 0.5
								var row: HBox3D = null
								if p < view._hand_rows.size():
																row = view._hand_rows[p]
								# the entering edge of the row's CURRENT solved extent; the
								# live width budget, then the mat-wide bound, are the fallbacks
								var bound: float = view.HAND_ROW_MAX_W * 0.5
								if row != null:
																if row.max_width > 0.0:
																								bound = row.max_width * 0.5
																var laid: float = row.layout_width() * 0.5
																if laid > 0.0:
																								bound = laid
								var row_x: float = row.position.x if row != null else 0.0
								# the entering edge on the DECK's side of the row's extent
								var edge_x: float = row_x + (bound if p == 0 else -bound)
								var run: float = target_x - spawn_x
								if absf(run) < 0.001:
																return 0.5   # a vertical drop: the turn just finishes mid-flight
								var crossing: float = (edge_x - spawn_x) / run
								# finish 10% of the road BEFORE the crossing, inside the readable band
								return clampf(crossing - 0.10, 0.22, 0.72)

## ROUND 59: registers ONE departure flight out of row p's group (a
## hand card lifting toward its destination - a summon, a set, a send).
## The row keeps its shape while the leaver flies; the ONE settle (the
## compression wave that closes the leaver's slot) runs when the
## group's LAST flight lands. Register AFTER the flight starts.
func register_hand_departure(p: int, cview: DuelCardView) -> void:
								if p < 0 or p > 1 or cview == null or not is_instance_valid(cview):
																return
								var group: Array = _departure_ledger[p]
								if not group.has(cview):
																group.append(cview)
								var fp := p
								cview.defer_flight_done(func() -> void:
																departure_flight_done(fp, cview)
								)

## ROUND 59: one departure's flight really completed - it leaves the
## group; the LAST one down runs the ONE settle.
func departure_flight_done(p: int, cview: DuelCardView) -> void:
								if p < 0 or p > 1:
																return
								var group: Array = _departure_ledger[p]
								group.erase(cview)
								if not group.is_empty():
																return
								_settle_hand_row(p)

## The row's ledger query: is this view an in-flight arrival (a ledger
## member)? Used by the settle and the held-shape ride to leave a live
## group's member to its own flight.
func is_arrival_in_flight(p: int, cview: DuelCardView) -> bool:
								if p < 0 or p > 1 or cview == null:
																return false
								return (_arrival_ledger[p] as Array).has(cview)

## ROUND 59: does side p still have an ACTIVE flight group (an arrival
## or a departure batch mid-air)? Every generic layout pass (a pane
## resize, a camera drift, the drain sync) holds the row's shape while
## this is true - the group's own settle owns the one re-solve.
func side_group_active(p: int) -> bool:
								if p < 0 or p > 1:
																return false
								return not (_arrival_ledger[p] as Array).is_empty() \
																or not (_departure_ledger[p] as Array).is_empty()

## ROUND 68: the freed-member DRAIN (the promise-side twin of the
## sweep): the arrival's view died mid-flight and the completion
## promise fired with a dead capture - drop the matching member (by
## its recorded instance id) and settle the group when it was the
## last, so a card freed in flight can never wedge the ledger even
## when no barrier poll ever sweeps it.
func _drain_dead_arrival(p: int, vid: int) -> void:
								if p < 0 or p > 1:
																return
								var g: Array = _arrival_ledger[p]
								var dropped := false
								for i in range(g.size() - 1, -1, -1):
																var cv0 = g[i]
																if cv0 == null or not is_instance_valid(cv0) \
																												or cv0.get_instance_id() == vid:
																								g.remove_at(i)
																								dropped = true
								if dropped and g.is_empty():
																_settle_hand_row(p)

## ROUND 66: the PERIODIC LEDGER SWEEP - the sequence barrier polls this
## every frame it waits: a member whose view died (freed mid-flight; its
## flight promise already fired through the director's lost-resolution)
## leaves the ledger NOW, and a group that EMPTIED through the sweep runs
## the one settle - the ledgers can never wedge again.
func sweep_dead_ledgers() -> void:
								if not is_instance_valid(view) or view.state == null:
																return
								for p in 2:
																var arr: Array = _arrival_ledger[p]
																var dep: Array = _departure_ledger[p]
																var had_arr := not arr.is_empty()
																var had_dep := not dep.is_empty()
																for i in range(arr.size() - 1, -1, -1):
																								var cv0: DuelCardView = arr[i]
																								if cv0 == null or not is_instance_valid(cv0):
																																arr.remove_at(i)
																for i in range(dep.size() - 1, -1, -1):
																								var cv1: DuelCardView = dep[i]
																								if cv1 == null or not is_instance_valid(cv1):
																																dep.remove_at(i)
																if (had_arr and arr.is_empty()) or (had_dep and dep.is_empty()):
																								_settle_hand_row(p)

## ROUND 56: the row's ACTIVE arrival group size (in-flight members).
func arrival_group_size(p: int) -> int:
								if p < 0 or p > 1:
																return 0
								return (_arrival_ledger[p] as Array).size()

## The ledger drops a card that left the hand again before landing (its
## flight was re-aimed at another zone by the state flow). It leaves
## BOTH groups - the caller re-registers it as a departure when its new
## flight starts.
func forget_arrival(p: int, cview: DuelCardView) -> void:
								if p < 0 or p > 1:
																return
								(_arrival_ledger[p] as Array).erase(cview)
								(_departure_ledger[p] as Array).erase(cview)
								# ROUND 64: the re-aimed card's flight is a DEPARTURE now -
								# its folded-turn contract died with the arrival, and the
								# flag must never survive into the card's next hand arrival
								# (that arrival's own board path sets it fresh).
								if cview != null and is_instance_valid(cview):
																cview.flight_turn_folded = false

## REBUILD (A8 - ONE ROW SOLVER, A PURE CALCULATION): computes every
## presented member's target transform for a row of total width n -
## the row re-solves its markers ONCE and each member's target slot
## (position + the row rotation) is returned per presented index.
## The solver starts NO tweens and touches no views: the ANIMATION
## CONTROLLERS (parallel_arrival_solve / parallel_departure_close /
## glide_hand_reorder / the settle) decide how to reach the targets,
## and repeated solves are visual no-ops (the idempotent marker
## rebuild). It reads the PRESENTED members only (L3 / A2).
func solve_row(p: int, members: Array, n: int) -> Array:
								if p < 0 or p > 1 or not is_instance_valid(view) or view.state == null:
												return []
								if n <= 0 or members.is_empty():
												return []
								var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
								if row == null:
												return []
								_refresh_hand_markers(p, n)
								var row_rot := view._hand_row_rotation(p, row)
								var out: Array = []
								for pi in members.size():
												var target := Vector3(row.position.x + _hand_marker_x(p, pi, n, row),
																row.position.y, row.position.z) + _hand_stack_step(p) * pi
												out.append({"card": members[pi], "target": target, "row_rot": row_rot})
								return out

## REBUILD (Q5, DECIDED): the LOCAL side's MSG_SHUFFLE_HAND choreography
## - the LIGHT REORDER GLIDE. The local hand is already face-up to the
## viewer, so the full gather -> hold -> deal privacy resort reads as a
## SPURIOUS client shuffle (D4's visible half); the members glide
## straight to their new slots instead - FOLLOWING the engine's exact
## permutation (the fold adopted it at stage 3; the glide never
## invents an order). Leavers mid-flight keep their course (SH4's
## outgoing rule); resting cards glide with a light stagger.
func glide_hand_reorder(p: int, delay := 0.0) -> void:
								if p < 0 or p > 1 or not is_instance_valid(view) or view.state == null:
												return
								var presented: Array = presented_hand_cards(p)
								var n := presented.size()
								if n == 0:
												return
								var targets := solve_row(p, presented, n)
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								for i in targets.size():
												var entry: Dictionary = targets[i]
												var card = entry["card"]
												var cview: DuelCardView = view._views.get(card, null)
												if cview == null or not is_instance_valid(cview):
																continue
												# SH4 (outgoing): a card already flying OUT of the row keeps its
												# course - the glide never steals a leaver back
												if cview.is_animating() and cview.loc != C.LOCATION_HAND:
																continue
												cview.con = p
												cview.loc = C.LOCATION_HAND
												cview.seq = hand.find(card)
												cview.pos_flag = card.pos
												var face_up := view._face_visible(card, C.LOCATION_HAND) \
																or view._revealed_cards.has(card)
												cview.face_visible = face_up
												if face_up and cview.face_texture == null:
																var t := view._ready_face_texture(int(card.code))
																if t != null:
																				cview.set_face_texture(t)
												cview.note_face(face_up)
												cview.scale = Vector3.ONE
												var slot: Vector3 = entry["target"]
												var rot: Vector3 = entry["row_rot"]
												if cview.is_animating():
																var tt := cview.tween_target()
																if tt != Vector3.ZERO and tt.distance_to(slot) > 0.01:
																				cview.retarget_flight(slot, rot)
												elif cview.position.distance_to(slot) > 0.005:
																cview.animate_shuffle_to(slot, rot, 0.30, delay + float(i) * 0.02)
												cview.set_base_y(slot.y)
												view._update_view_flags(card, cview)

## ROUND 60: THE PARALLEL REALTIME ARRIVAL SOLVE - the ONE wave of an
## arrival event, fired at the INSTANT its own flights start (the draw
## deals / the hand move arcs - the caller fires those right after this
## solve). The row re-solves its markers for the NEW presented count
## (the arrivals included: leaving the pending set at the head of the
## event is what made them presented) and every OTHER presented card
## GLIDES flat into the re-centered / compressed solve - the
## arrangement and the drawing run as ONE tween-animated GROUP, in
## parallel, in realtime ("SHOULD BE DRAWING AND ARRANGEMENT AND
## UPDATING LAYOUT OF HAND CARDS IN PARALLEL IN REALTIME AT SAME
## TIME"). The arrivals then fly STRAIGHT to their FINAL solved
## slots, so NOTHING re-solves after the landings - the post-landing
## "resort" wave is gone by construction and the reveal (the flight's
## own rotation slerp / the confirm flip) always plays on a row that is
## ALREADY arranged ("add card to hand, then reveal it" - the resort
## never jumps ahead of the reveal anymore).
## CONFLICT RULES (the constrained part):
##   - `exclude` = this event's own arrival views - their own flights
##     own them, this solve never re-aims them;
##   - a card of an ACTIVE ledger group still mid-flight is left to its
##     own flight (it is already aiming at a solved slot);
##   - STILL-QUEUED hand departures hold the whole solve (their events
##     are behind this one; an eager solve would compress the row INTO
##     their still-sitting slots - the round-58 racing class). The
##     caller detects the hold (side_holds_shape) and lands the
##     arrivals at the append edge instead - the LAST leaver's own
##     parallel close pulls the whole row in ONE wave later.
func parallel_arrival_solve(p: int, exclude: Array, extra := 0) -> void:
								if p < 0 or p > 1 or not is_instance_valid(view) or view.state == null:
												return
								# the held row: queued departures still sit un-flown - the
								# shape is not ours to re-solve (see the mixed-case rule)
								if _side_has_queued_departures(p):
												return
								# ROUND 70 (kept): a QUEUED MSG_SHUFFLE_HAND for this side owns the
								# row's next shape. The arrival lands at the row's APPEND EDGE and
								# the row HOLDS its current shape; the queued shuffle's own playback
								# runs THE one gather+deal resort after the arrival is revealed.
								if view.shuffle_pending(p):
												return
								# R73 - SH6: a queued CONFIRM (a reveal of this side's hand
								# cards) holds the settle too - the row regroups only after
								# the reveal played (add -> reveal -> confirm -> shuffle)
								if view.confirm_pending(p):
												return
								var presented: Array = presented_hand_cards(p)
								# ROUND 69 (kept): the FINAL width - this event's presented members PLUS
								# the still-queued arrival members of the same burst (the caller
								# stamps them): the row re-solves its markers ONCE, at the FIRST
								# member's flight start, for the count the whole group ends at.
								var n := presented.size() + maxi(int(extra), 0)
								if n == 0:
												return
								# REBUILD (A8): the PURE SOLVER computes every target (markers + slot
								# transforms); THIS controller only decides how each member reaches
								# its target - and repeated solves are visual no-ops.
								var targets := solve_row(p, presented, n)
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								for entry in targets:
												var card = entry["card"]
												var cview: DuelCardView = view._views.get(card, null)
												if cview == null or not is_instance_valid(cview):
																# a presented card without a view is a never-animated one -
																# its own presentation event owns it; the drain catch-up
																# places it
																continue
												if exclude.has(cview):
																# this event's own arrival - its deal / arc flight (fired
																# right after this solve) owns it
																continue
												# ROUND 67 (kept): a view already flying OUT of the row (its loc
												# points at a pile / field destination) is never re-adopted: the
												# stamps would steal it back and the re-aim would bend its course
												# to a hand marker.
												if cview.is_animating() and cview.loc != C.LOCATION_HAND:
																continue
												if is_arrival_in_flight(p, cview) and cview.is_animating():
																# an ACTIVE group's member is its own flight's business -
																# it already aims at a solved slot
																continue
												cview.con = p
												cview.loc = C.LOCATION_HAND
												cview.seq = hand.find(card)
												cview.pos_flag = card.pos
												var face_up := view._face_visible(card, C.LOCATION_HAND) \
																or view._revealed_cards.has(card)
												cview.face_visible = face_up
												if face_up and cview.face_texture == null:
																var t := view._ready_face_texture(int(card.code))
																if t != null:
																				cview.set_face_texture(t)
												cview.note_face(face_up)
												cview.scale = Vector3.ONE
												var target: Vector3 = entry["target"]
												var row_rot: Vector3 = entry["row_rot"]
												if cview.is_animating():
																var tt := cview.tween_target()
																if tt != Vector3.ZERO and tt.distance_to(target) > 0.01:
																				# a strictly FLAT course correction (arc 0) - the re-aim
																				# never hops vertically
																				cview.retarget_flight(target, row_rot)
												elif cview.position.distance_to(target) > 0.005:
																# the parallel arrangement glide: flat, unstaggered, strictly
																# horizontal - the hand makes room for the incoming card in
																# realtime, together with its flight
																cview.animate_to(target, row_rot, 0.26)
												cview.set_base_y(target.y)
												view._update_view_flags(card, cview)

## ROUND 60: THE PARALLEL REALTIME DEPARTURE CLOSE - the ONE wave of a
## departure event, fired at the INSTANT the leaver's own outbound
## flight starts (the caller registers the leaver first). The row
## re-solves its markers for the REDUCED presented count (the leaver
## is gone from the state hand) and every remaining presented card
## GLIDES the gap closed - the arrangement runs IN PARALLEL with the
## leaver's flight, never an eager close at its take-off announcement
## and never a deferred close after it lands ("FOR ANY EVENT THAT
## CHANGE LAYOUT OF HAND CARDS").
## CONFLICT RULES:
##   - STILL-QUEUED hand departures hold the close (their events are
##     behind this one - their views still sit in the row and an eager
##     close would slide the row INTO them). The LAST leaver of the
##     queued group calls this close: ONE wave for the whole group
##     ("resorting ... SHOULD BE ONCE ONLY" - never one wave per
##     leaver, the round-56/59 loop class);
##   - a card of an ACTIVE ledger group still mid-flight is left to its
##     own flight;
##   - PENDING arrivals are not part of the solve (no pre-opened
##     holes) - their own events solve the row when they play.
func parallel_departure_close(p: int) -> void:
								if p < 0 or p > 1 or not is_instance_valid(view) or view.state == null:
												return
								# the held row: more leavers still queued behind this one - the
								# LAST one's flight-start close serves the whole group
								if _side_has_queued_departures(p):
												return
								var presented: Array = presented_hand_cards(p)
								var n := presented.size()
								if n == 0:
												# the row EMPTIED - clear the phantom slots too
												var row0: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
												if row0 != null and row0.get_child_count() > 0:
																_refresh_hand_markers(p, 0)
												return
								# ROUND 71 (kept): THE CLOSE ALWAYS RIDES THE LEAVER'S FLIGHT - even
								# while a MSG_SHUFFLE_HAND is queued for this side (the one
								# gather+deal follows right after, on the already-closed row).
								# REBUILD (A8): the PURE SOLVER computes every target; this
								# controller decides how each member reaches it.
								var targets := solve_row(p, presented, n)
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								for entry in targets:
												var card = entry["card"]
												var cview: DuelCardView = view._views.get(card, null)
												if cview == null or not is_instance_valid(cview):
																continue
												# ROUND 67 (kept): a view already flying OUT of the row is never
												# re-adopted - the re-aim would bend its course to a hand marker.
												if cview.is_animating() and cview.loc != C.LOCATION_HAND:
																continue
												if is_arrival_in_flight(p, cview) and cview.is_animating():
																continue
												cview.con = p
												cview.loc = C.LOCATION_HAND
												cview.seq = hand.find(card)
												cview.pos_flag = card.pos
												var face_up := view._face_visible(card, C.LOCATION_HAND) \
																or view._revealed_cards.has(card)
												cview.face_visible = face_up
												if face_up and cview.face_texture == null:
																var t := view._ready_face_texture(int(card.code))
																if t != null:
																				cview.set_face_texture(t)
												cview.note_face(face_up)
												cview.scale = Vector3.ONE
												var target: Vector3 = entry["target"]
												var row_rot: Vector3 = entry["row_rot"]
												if cview.is_animating():
																var tt := cview.tween_target()
																if tt != Vector3.ZERO and tt.distance_to(target) > 0.01:
																				cview.retarget_flight(target, row_rot)
												elif cview.position.distance_to(target) > 0.005:
																cview.animate_to(target, row_rot, 0.26)
												cview.set_base_y(target.y)
												view._update_view_flags(card, cview)

## ROUND 60: does side p's row still HOLD its shape (queued, unplayed
## hand departures still sit in it)? Every arrival solve and generic
## layout pass checks this FIRST - while a departure group is still
## queued behind the paced timeline the row's SHAPE is not re-solvable
## (the still-sitting leavers keep their slots until their own flights
## play; an eager solve would compress the row INTO them).
func side_holds_shape(p: int) -> bool:
								return _side_has_queued_departures(p)

## ROUND 60: THE SETTLE GATE - the idempotent safety net's only entry
## point. A group's completion (an arrival / departure flight group
## fully landed) passes through here to the IDEMPOTENT recenter, and it
## only runs when NOTHING is still in flight and no hand event is
## still queued behind the paced timeline - the state is ALREADY ahead
## of the playback, so an eager pass would apply a result before its
## own animation played (the "racing events" class). Under the
## parallel system the visible wave already ran WITH the event's own
## flights (parallel_arrival_solve / parallel_departure_close), so the
## gated settle normally moves NOTHING (see recenter_hand); a held-row
## case (the mixed arrival-with-queued-departures flow) resolves here
## too once the last leaver's own parallel close already did the wave.
func _settle_hand_row(p: int) -> void:
								if p < 0 or p > 1 or not is_instance_valid(view) or view.state == null:
																return
								# queued (unplayed) hand departures - their events still own the
								# row's shape (ROUND 58's hold, kept)
								if _side_has_queued_departures(p):
																return
								# ROUND 67: a queued shuffle owns the row's next shape - the
								# settle would compress the row NOW and the shuffle's gather
								# would read as a SECOND wave. The drain (queue empty)
								# releases every hold.
								if view.shuffle_pending(p):
																return
								# R73 - SH6: a QUEUED or PLAYING CONFIRM (a reveal of this side's
								# hand cards) holds the settle too - the row regroups only AFTER
								# the reveal's OK (add -> reveal -> confirm -> the regroup)
								if view.confirm_pending(p):
												return
								# an active flight group - its own completion settles
								if not (_arrival_ledger[p] as Array).is_empty():
																return
								if not (_departure_ledger[p] as Array).is_empty():
																return
								recenter_hand(p)

## ROUND 59: the drain clears every row's ledger and runs the settle -
## a card whose event never animated lands through the sync, and a
## wedged member (its flight was killed mid-move) can never hold the
## group forever.
func flush_arrival_group(p: int) -> void:
								if p < 0 or p > 1:
																return
								(_arrival_ledger[p] as Array).clear()
								(_departure_ledger[p] as Array).clear()
								recenter_hand(p)

## ROUND 58/59: does side p still hold QUEUED (unplayed) hand DEPARTURES?
## The whole hand-shape machinery keys on this: while a departure
## group is still queued behind the paced timeline, NOTHING re-solves
## the row (see _settle_hand_row / _layout_hands) - the
## row keeps its CURRENT shape until the group's OWN flights run,
## because the state ALREADY dropped the leavers (results applied at
## batch time) and an eager solve would compress the row BEFORE the
## departure animations play (the owner: "seems we have problems
## where results of action applied before animation tween and even it
## cancels related animations..like racing events or so" - the
## round-57 whole-group drop left the row closing into the still-sitting
## leavers' slots, one eager wave ahead of the group's flights).
func _side_has_queued_departures(p: int) -> bool:
								if p < 0 or p > 1:
																return false
								for leaver in view._departing_hand_cards:
																if leaver == null:
																								continue
																# the state already re-pointed the leaver at its DESTINATION
																# (con) - the side whose hand it left is its OWNER too, so a
																# cross-controller move (a card given to the opponent) still
																# holds the right row
																if int(leaver.con) == p or int(leaver.owner) == p:
																								return true
								return false

## ROUND 60: THE HELD-ROW APPEND SLOT - the flight target of the k-th
## card (0-based, in arrival order) of a batch of `batch_n` arrivals
## landing in row p while `resting_n` cards rest in it, for the MIXED
## CASE ONLY: queued hand DEPARTURES still sit un-flown in the row
## (their events are behind this arrival's), so the row's shape is
## HELD and the arrivals may not land on solved markers (the solve
## would compress the row INTO the still-sitting leavers' slots).
## Each member lands one slot beyond the last, at the row's CURRENT
## player-right edge, and the LAST leaver's own parallel close later
## pulls the whole row - arrivals included - into the solved shape in
## ONE wave. The far row grows along world -X (its player-right), the
## near row along world +X; an empty row centers the batch on the
## row's own origin (the opening deal reads as one clean row forming).
func append_batch_slot(p: int, k: int, batch_n: int, resting_n: int) -> Vector3:
								var row: HBox3D = null
								if p < view._hand_rows.size():
																row = view._hand_rows[p]
								if row == null:
																return Vector3(0.0, view.HAND_Y, view.HAND_Z * (1.0 if p == 0 else -1.0))
								# the APPEND spacing: the row's CURRENT solved marker spacing,
								# floored at a small positive gap so an arrival never overlaps
								# the row's edge card (a compressed row appends a bit wider;
								# the settle pulls everyone into the compressed solve)
								var spacing := DuelCardView.CARD_W + view.HAND_PREFERRED_GAP
								var marker_n := 0
								for c in row.get_children():
																if c is Node3D and is_instance_valid(c):
																								marker_n += 1
								if marker_n >= 2:
																var m_a := (row.get_child(0 if p == 0 else marker_n - 1) as Node3D).position.x
																var m_b := (row.get_child(1 if p == 0 else marker_n - 2) as Node3D).position.x
																spacing = maxf(absf(m_b - m_a), DuelCardView.CARD_W * 1.05)
								var x := row.position.x
								if marker_n == 0:
																# an empty row: the batch centers itself on the row's origin
																if p == 0:
																								x = row.position.x + (float(k) + 0.5 - batch_n * 0.5) * spacing
																else:
																								x = row.position.x + (batch_n * 0.5 - 0.5 - float(k)) * spacing
								else:
																if p == 0:
																								# grows along world +X, past the rightmost marker
																								var last := (row.get_child(marker_n - 1) as Node3D).position.x
																								x = last + float(k + 1) * spacing
																else:
																								# the far row: grows along world -X, past its leftmost
																								# marker - the FIRST drawn (k = 0) lands CLOSEST to
																								# the row (that player's leftmost batch slot), the
																								# LAST drawn at the far extreme (their most-right)
																								var first := (row.get_child(0) as Node3D).position.x
																								x = first - float(k + 1) * spacing
								var step := _hand_stack_step(p) * float(resting_n + k)
								return Vector3(x, row.position.y, row.position.z) + step

## ROUND 37: the left-to-right stacking step (world units toward the
## camera per card index). When the row compresses past zero gap the
## cards OVERLAP; each card sits this much closer to the camera than
## the card to its left, so the depth test draws every card ON TOP of
## its left neighbor - "cards on top of each other by order from left
## to right", exactly like a 2D hand row (and the pick ray hits the
## top card first). 6mm per card reads as an invisible slant.
const HAND_STACK_STEP := 0.006

## Fallback camera distance for the hand-plane width estimate (only
## used before the camera transform exists - the real close fit puts
## the hand plane only ~2 world units from the camera, so the fallback
## must match that scale or the first frame would spread the row wide).
const HAND_REF_DIST := 2.6

## ROUND 51: the PRIVACY-PRESERVING resort (MSG_SHUFFLE_HAND and
## every real hand reorder): a real shuffle never shows the
## permutation. The old direct glide-to-new-slot resort let players
## track every face-down card through the permutation ("the animation
## make players able to see where a card in hand even facedown hand
## cards due unsuitable sorting animation").
##   PHASE A (gather): every card glides to the row's CENTER - the
##   cards stack on one spot (each a hair closer to the camera than
##   its left neighbor) so the gathered pile is INDISTINGUISHABLE;
##   PHASE B (hold): a short beat while the pile sits stacked - the
##   engine's new order is applied underneath (the row re-solves its
##   markers; nothing visibly moves);
##   PHASE A (gather): ALL cards glide HORIZONTALLY STRAIGHT to the
##   row's center SIMULTANEOUSLY - one delay, one span, a single
##   indistinguishable stack (R73 SH5).
##   PHASE C (deal): each card flies out of the identical center
##   stack to its slot BY ITS NEW ORDER, lightly staggered - from an
##   indistinguishable pile no viewer can track a face-down card
##   (the old per-card z-steps + staggered gather leaked the
##   permutation).
func resort_hand(p: int, delay := 0.0) -> void:
								if p < 0 or p > 1 or view.state == null:
																return
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								# ROUND 54: the privacy resort covers the PRESENTED cards only - a
								# pending arrival never joins the gather (its leftover view would be
								# dragged onto the pile) and never opens a marker hole at its slot
								var presented: Array = presented_hand_cards(p)
								var n := presented.size()
								if n == 0:
																return
								_refresh_hand_markers(p, n)
								var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
								if row == null:
																return
								var row_rot := view._hand_row_rotation(p, row)
								var step_v := _hand_stack_step(p)
								# R73 - SH5: PHASE A: the GATHER - every presented card moves
								# HORIZONTAL STRAIGHT to the row's EXACT center
								# SIMULTANEOUSLY (one delay, one span, no stagger - the old
								# staggered arrival let a viewer track a face-down card's
								# slot into the pile). The stack is ONE indistinguishable
								# column: same X, same Z, only a MICROSCOPIC per-card Y
								# offset (1.2 mm) against z-fighting - untrackable at any
								# camera angle. A card mid-flight CONVERGES (its course is
								# re-aimed at the center); a card already in the pile
								# column is not re-flighted (the idempotence rule).
								# A card whose presentation event has not played yet
								# (pending / timeline-ahead) has NO view and never gets one
								# here - its own event owns it.
								var pi := 0
								for card in presented:
																var cview: DuelCardView = view._views.get(card, null)
																# a view flying OUT of the row keeps its course - the
																# gather never steals a leaver back onto the pile
																if cview != null and cview.is_animating() and cview.loc != C.LOCATION_HAND:
																								pi += 1
																								continue
																if cview == null:
																								if view._timeline_ahead:
																																continue
																								cview = view._ensure_view(card)
																if cview == null:
																								pi += 1
																								continue
																cview.con = p
																cview.loc = C.LOCATION_HAND
																cview.seq = hand.find(card)
																cview.pos_flag = card.pos
																var face_up := view._face_visible(card, C.LOCATION_HAND) \
																												or view._revealed_cards.has(card)
																cview.face_visible = face_up
																if face_up and cview.face_texture == null:
																												var t := view._ready_face_texture(int(card.code))
																												if t != null:
																																cview.set_face_texture(t)
																cview.note_face(face_up)
																cview.scale = Vector3.ONE
																# SH5: the SAME center for every card - the microscopic
																# Y step is the pile's thickness, invisible at any angle
																var center := Vector3(row.position.x, row.position.y \
																												+ pi * 0.0012, row.position.z)
																var in_pile := absf(cview.position.x - row.position.x) < 0.02 \
																												and absf(cview.position.z - row.position.z) < 0.02 \
																												and absf(cview.position.y - row.position.y) < 0.05
																if not in_pile:
																												if cview.is_animating():
																																cview.retarget_flight(center, row_rot)
																												else:
																																# STRAIGHT horizontal glide, uniform span, zero stagger
																																cview.animate_to(center, row_rot, 0.28)
																cview.set_base_y(center.y)
																view._update_view_flags(card, cview)
																pi += 1
								# PHASE B + C: the beat while the pile sits stacked, then the
								# deal-out by order (the reorder itself happens HERE - under the
								# stack, invisibly: the row re-solves and every card takes its
								# new slot from the pile).
								# ROUND 52: the deal starts only after EVERY gather flight has
								# COMPLETED - the gather carries a per-card stagger (i * 0.02),
								# so its true end is 0.26 + (n - 1) * 0.02 after `delay`. The
								# old timer fired at delay + 0.36 flat: with more than a
								# handful of cards the last gatherers were STILL IN FLIGHT when
								# the deal re-aimed them - a viewer could track a face-down
								# card from its old slot straight to its new one ("the animation
								# make players able to see where a card in hand even facedown
								# hand cards"). The pile now fully forms BEFORE it deals.
								var fp := p
								var gather_end := delay + 0.30
								# ROUND 66: the deal-out beat is a MANAGED DELAY (channel timers):
								# the sequence barrier SEES it - the next event can never cut the
								# resort mid-deal (the old uncancellable SceneTreeTimer was
								# invisible to the barrier), and the skip pass deals instantly
								# then snaps the deal glides.
								var deal_out := func() -> void:
																if not is_instance_valid(view) or view.state == null:
																								return
																var row2: HBox3D = view._hand_rows[fp] if fp < view._hand_rows.size() else null
																if row2 == null:
																								return
																# ROUND 55: the deal-out is PRESENTED-ONLY like the
																# gather - the old pass solved markers for the RAW hand
																# size and dealt by the RAW state index, so a pending
																# (queued-but-unplayed) arrival interleaved in the state
																# hand opened an empty HOLE at its marker AND shifted
																# every later presented card onto the WRONG marker (the
																# left-to-right order break + "empty space in their
																# places before these actually drawn/added" class).
																var presented2: Array = presented_hand_cards(fp)
																var n2 := presented2.size()
																if n2 == 0:
																								return
																view._refresh_hand_markers(fp, n2)
																var rot2 := view._hand_row_rotation(fp, row2)
																for j in n2:
																								var card2 = presented2[j]
																								if not view._views.has(card2):
																																continue
																								var cv: DuelCardView = view._views[card2]
																								if not is_instance_valid(cv):
																																continue
																								cv.seq = (view.state.zones[fp][C.LOCATION_HAND] as Array).find(card2)
																								var slot := Vector3(row2.position.x + _hand_marker_x(fp, j, n2, row2),
																																row2.position.y, row2.position.z) \
																																+ _hand_stack_step(fp) * j
																								cv.animate_shuffle_to(slot, rot2, 0.30, j * 0.045)
																								cv.set_base_y(slot.y)
																								view._update_view_flags(card2, cv)
								# ROUND 66: the managed-delay wiring (see the note above the
								# deal_out lambda); the SceneTreeTimer stays as the bare-view
								# fallback only.
								var dir: DuelTweenDirector = view.anim
								if dir != null and is_instance_valid(dir):
																# ROUND 68: the deal-out is CLAIMED per side - a second resort
																# of the same side while the deal still pends SUPERSEDES it
																# (the re-registration swallows the old payload - the same
																# row's deal must never fire twice: a stale deal re-aiming
																# cards mid-gather was one more face of the resort looping)
																dir.delay(gather_end + 0.12, DuelTweenDirector.CH_TIMERS,
																								deal_out, StringName("deal_out_%d" % p))
								else:
																var ftimer := view.get_tree().create_timer(gather_end + 0.12)
																ftimer.timeout.connect(deal_out)

## ROUND 60: THE IDEMPOTENT SETTLE (the safety net behind the gate) -
## run only through _settle_hand_row (a group's completion) and the
## drain flush. Under the parallel system the row is ALREADY solved at
## each event's flight start (parallel_arrival_solve /
## parallel_departure_close), so this pass normally moves NOTHING: it
## only ever nudges a card resting OFF its solved slot - a stray left
## behind by a resize that raced an active group, or a never-animated
## card the drain catch-up lands. That is what makes the resort read
## exactly ONCE: repeated calls are visual no-ops, so no completion,
## drain or follow-up event can ever loop the wave:
##   - the row re-solves for its PRESENTED count (ROUND 54: pending
##     arrivals are NOT part of the solve - a queued card used to open a
##     pre-reserved EMPTY HOLE at its future slot: "black meshes or
##     empty space in their places before these actually drawn/added")
##     and an off-slot card GLIDES to its slot (no arc, no stagger, so
##     nothing bounces or "shakes vertically" - the retarget path is
##     arc 0 too);
##   - a PENDING card is skipped BY THE CARD, never by "has no view"
##     (ROUND 54: a pending card can carry a LEFTOVER view from its
##     previous zone - a deck-stack view gliding out of the deck pile
##     into its hand slot was exactly "the card is drawn before the draw
##     phase, then it disappears and is drawn again": its own event
##     later SNAPPED the moved view back to the deck for the deal);
##   - a card of THIS row's active arrival ledger that is still IN
##     FLIGHT belongs to its tween-animated GROUP - its own deal flight
##     already aims it. The settle never re-aims a group's member
##     mid-air;
##   - a flight whose destination is ALREADY the right slot is left
##     alone: the old unconditional retarget re-aimed the JUST-COMPLETED
##     deal flight (its finish callback runs while the tween still
##     reports valid), killing it for a fresh arc hop - the "last drawn
##     card make vertical shaking at the end of the animation";
##   - a card that already rests at its slot gets NO new tween, so the
##     pass only moves what is OFF its solved slot ("resorting hand
##     cards animation should be for once, but it is repeating for 3
##     times or so").
func recenter_hand(p: int, delay := 0.0) -> void:
								if p < 0 or p > 1 or view.state == null:
																return
								# ROUND 59: the queued-departure / active-group gates moved into
								# _settle_hand_row (the ONE wave's gate). This pass stays the
								# pure, IDEMPOTENT resort: it only ever moves a card resting
								# OFF its solved slot, so a repeated call is a visual no-op
								# ("resorting hand cards animation should be ONCE only").
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								if hand.is_empty():
																# ROUND 59: an EMPTIED hand clears its markers too - the last
																# departure's settle leaves no phantom slots behind
																var row_e: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
																if row_e != null and row_e.get_child_count() > 0:
																								_refresh_hand_markers(p, 0)
																return
								var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
								if row == null:
																return
								# ROUND 54: the solve covers the PRESENTED cards only - a pending
								# arrival never joins the solve, never gets a slot, never moves
								var presented: Array = presented_hand_cards(p)
								var n := presented.size()
								if n == 0:
																return
								_refresh_hand_markers(p, n)
								var row_rot := view._hand_row_rotation(p, row)
								# ROUND 57: the settle walks the PRESENTED list - the same
								# arrival-rank-ordered, pending/departing-filtered list every
								# other solve uses - so the marker index (pi) and the solved
								# slots can never disagree about a card's place.
								var pi := 0
								for card in presented:
																var cview: DuelCardView = view._views.get(card, null)
																if cview == null:
																								# ROUND 52/53: a presented card without a view is a
																								# never-animated one - NEVER spawned here (its own
																								# presentation event owns it); the drain-time catch-up places it.
																								pi += 1
																								continue
																# ROUND 67: a view flying OUT of the row keeps its course -
																# the idempotent settle never steals a departure back onto
																# a hand marker (see parallel_arrival_solve)
																if cview.is_animating() and cview.loc != C.LOCATION_HAND:
																								pi += 1
																								continue
																# ROUND 56 (the group rule): an in-flight arrival of THIS row's
																# active group is the GROUP's business - its deal flight already
																# aims it at its FINAL solved slot; the settle never re-aims a
																# group member mid-air
																if is_arrival_in_flight(p, cview) and cview.is_animating():
																								pi += 1
																								continue
																cview.con = p
																cview.loc = C.LOCATION_HAND
																cview.seq = hand.find(card)
																cview.pos_flag = card.pos
																var face_up := view._face_visible(card, C.LOCATION_HAND) \
																								or view._revealed_cards.has(card)
																cview.face_visible = face_up
																if face_up and cview.face_texture == null:
																								var t := view._ready_face_texture(int(card.code))
																								if t != null:
																																cview.set_face_texture(t)
																cview.note_face(face_up)
																cview.scale = Vector3.ONE
																var target := Vector3(row.position.x + _hand_marker_x(p, pi, n, row),
																																row.position.y, row.position.z) \
																																+ _hand_stack_step(p) * pi
																if cview.is_animating():
																								var tt := cview.tween_target()
																								if tt != Vector3.ZERO and tt.distance_to(target) > 0.01:
																																# ROUND 54: the re-aim is strictly FLAT (arc 0) - the old
																																# 0.05 hop read as a vertical shake
																																cview.retarget_flight(target, row_rot)
																								elif cview.position.distance_to(target) > 0.005:
																																# a flight FINISHED-but-still-valid (its finish callback
																																# runs while the tween reports valid) that rests off its
																																# solved slot takes the flat glide from where it is
																																cview.animate_to(target, row_rot, 0.26)
																								cview.set_base_y(target.y)
																								view._update_view_flags(card, cview)
																								pi += 1
																								continue
																if cview.position.distance_to(target) > 0.005:
																								cview.animate_to(target, row_rot, 0.26)
																cview.set_base_y(target.y)
																view._update_view_flags(card, cview)
																pi += 1
## ROUND 47/48/49: ATK stays LEFT of DEF in SCREEN SPACE whatever the view
## (perspective swings, the duel-settings camera rig's yaw / roll). Each
## stat row's ATK and DEF labels are unprojected; when their screen order
## is wrong the row's children re-order and re-layout. The swap is
## STATELESS - the wrong screen order is the trigger, the atk index picks
## the direction. ROUND 49: the pass runs EVERY frame on EVERY row (the
## round-48 camera gate + invisible-row skip kept LATE-VISIBLE rows at the
## wrong order - a monster summoned while viewing the other player's side
## rendered ATK right of DEF). The old meta-tracked branches only fired for
## "reversed + sa<=sd" (un-flip) and "not reversed + sa>sd" (flip), so
## the row that was already REVERSED and THEN read wrong on screen
## (the swing back to the near view) matched NEITHER branch and stayed
## wrong forever ("STILL when other player's perspective view, atk and
## def field texts wrong order"). The invariant is simply: sa.x <= sd.x
## after the pass - whenever the measured order is wrong, swap; a
## correct order is a no-op (stable, no oscillation).
func _refresh_stat_row_orders() -> void:
								if view.camera == null or view._zone_stat_rows.is_empty():
																return
								var vp := view.get_viewport()
								if vp == null:
																return
								var vis := vp.get_visible_rect().size
								if vis.x <= 1.0 or vis.y <= 1.0:
																return
								# ROUND 49: the pass runs EVERY frame and covers EVERY row -
								# the round-48 camera-transform gate + the invisible-row skip
								# left a row that turned visible under a STATIONARY camera (a
								# monster summoned while viewing the other player's side) at
								# its wrong order forever ("STILL when other player's
								# perspective view, atk and def field texts wrong order").
								# The check is two unprojects per row and the swap only fires
								# on a WRONG order (stateless, idempotent, no oscillation).
								for key in view._zone_stat_rows:
																var rd: Dictionary = view._zone_stat_rows[key]
																var row := rd.get("row", null) as HBox3D
																var atk_l := rd.get("atk", null) as Label3D
																var def_l := rd.get("def", null) as Label3D
																if row == null or atk_l == null or def_l == null:
																								continue
																var sa := view.camera.unproject_position(atk_l.global_position)
																var sd := view.camera.unproject_position(def_l.global_position)
																if sa.x > sd.x:
																								# ATK fell right of DEF on screen: the row takes the
																								# OTHER of its two orders ([atk,/,def] <-> [def,/,atk])
																								# - whichever produces ATK on the screen left for the
																								# CURRENT view. Stateless: the wrong screen order is
																								# the trigger, the atk index picks the direction.
																								if atk_l.get_index() == 0:
																																# [atk, /, def] reads wrong -> [def, /, atk]
																																row.move_child(def_l, 0)
																																row.move_child(atk_l, row.get_child_count() - 1)
																								else:
																																# [def, /, atk] reads wrong -> [atk, /, def]
																																row.move_child(atk_l, 0)
																																row.move_child(def_l, row.get_child_count() - 1)
																								row.relayout()

## Deck shuffle feedback: the pile wiggles.
## Deck shuffle feedback: the pile wiggles. ROUND 70: the wiggle is also
## the moment the returned cards GO INSIDE the pile - the state's shuffle
## re-stamped every deck card's seq, so every deck view RESEATS onto its
## re-stamped stack slot (a short flat glide INSIDE the pile; the pile's
## covers hide it). The r69 blind-flight target landed returned cards at
## their PRE-shuffle to-seq slot (the top of the stack, visibly hovering
## "out" of the pile until the draw pulled them back) - the owner's
## "move to deck projected position by tween but not go inside and stay
## out until return to hand": the cards now settle INTO the pile the
## moment the shuffle applies.
func play_shuffle_wiggle(p: int, shortened := false) -> void:
								var zone: Array = view.state.zones[p][C.LOCATION_DECK]
								for card in zone:
																if card == null:
																		continue
																var cview: DuelCardView = view._views.get(card)
																if cview == null or not is_instance_valid(cview):
																		continue
																# ROUND 71: a view that still needs RESEATING takes the ONE tracked
																# reseat glide alone - the decorative wiggle is an UNTRACKED tween on
																# rotation:y, and running BOTH on the same node made them fight (the
																# move slerps toward its captured rotation while the wiggle twists
																# around it - a visible jitter on every returned card). The wiggle
																# plays only for views already resting on their re-stamped slot.
																# ROUND 70 (kept): re-seat onto the RE-STAMPED seq's slot - no view
																# hovers outside the pile.
																var slot: Vector3 = view._stack_position(p, C.LOCATION_DECK,
																				int(card.seq), false)
																if cview.is_animating():
																								# a still-flying return (a late stagger member): re-aim its
																								# course at the re-stamped slot
																								cview.retarget_flight(slot, cview.rotation)
																elif cview.position.distance_to(slot) > 0.005:
																								cview.animate_to(slot, cview.rotation, 0.24)
																# Q4 (shortened chain variant): a quick flick before the
																# immediate draw - the shuffle stays readable while the chain
																# reads as one motion
																else:
																								cview.play_wiggle(0.18, 0.2 if shortened else 0.4)
																cview.set_base_y(slot.y)

func _refresh_hand_row_budget(p: int) -> void:
								if p < 0 or p > 1 or p >= view._hand_rows.size() or view._hand_rows[p] == null:
																return
								var row: HBox3D = view._hand_rows[p]
								var aspect := view._last_aspect if view._last_aspect > 0.0 else 1.78
								var hfov_half := atan(tan(deg_to_rad(view.CAM_FOV) * 0.5) * aspect)
								var plane_dist := HAND_REF_DIST
								if view.camera != null:
																var depth := -view.camera.to_local(row.position).z
																if depth > 0.05:
																								plane_dist = depth
								var world_width := 2.0 * plane_dist * tan(hfov_half)
								row.separation = view.HAND_PREFERRED_GAP
								row.max_width = minf(view.HAND_ROW_MAX_W, world_width)

## Configures the row container's live budget (the visible world width
## at the row's plane, capped by the side columns' inner edges) and
## rebuilds its slot markers for n cards; the container's own relayout()
## solves the centered, bounded row.
func _refresh_hand_markers(p: int, n: int) -> void:
								if p >= view._hand_rows.size() or view._hand_rows[p] == null:
																return
								var row: HBox3D = view._hand_rows[p]
								_refresh_hand_row_budget(p)
								for c in row.get_children():
																if c is Node3D:
																								row.remove_child(c)
																								c.queue_free()
								# ROUND 48: a full re-solve rebuilds every marker - no appended
								# markers remain past the solved layout
								view._appended_markers[p] = 0
								for _i in n:
																var marker := Node3D.new()
																marker.set_meta("box_width", DuelCardView.CARD_W)
																row.add_child(marker)
								row.relayout()

## A hand slot for index i of n - a PURE READ of the row's current
## marker solve (ROUND 48: the old version re-solved the row on every
## call, which re-centered everything - the draw path now decides
## explicitly when the row re-solves). The markers must already match
## the hand count (the draw / move / layout paths maintain them); a
## missing marker clamps to the solved edge (ROUND 61: the old
## append-past-the-edge fallback APPENDED a phantom marker and then the
## next _refresh_hand_markers killed it - the row's targets shifted
## between passes and every later solve read as ANOTHER visible
## "resort" wave, the loop class. A target read may never MUTATE the
## row).
func _hand_slot_at(p: int, i: int, n: int) -> Vector3:
								var row: HBox3D = null
								if p < view._hand_rows.size():
																row = view._hand_rows[p]
								if row == null:
																return Vector3(0.0, view.HAND_Y, view.HAND_Z * (1.0 if p == 0 else -1.0))
								var marker_n := row.get_child_count()
								if marker_n <= 0:
																return Vector3(row.position.x, row.position.y, row.position.z)
								var step := _hand_stack_step(p) * i
								var marker_x := _hand_marker_x(p, i, n, row)
								return Vector3(row.position.x + marker_x, row.position.y, row.position.z) + step

## ROUND 48/61: RETIRED - _append_hand_marker (the marker appended
## past the row's player-relative right edge) was _hand_slot_at's
## "safety fallback" and the root of the resort-loop class: a target
## read APPENDED a phantom marker past the solved edge, the next
## _refresh_hand_markers killed it, and the row's slot targets shifted
## between two solving passes - every later pass then glided the cards
## to the re-shifted slots and read as ANOTHER visible "resort" wave
## (2, 3, even 4 loops). Target reads are now PURE (see _hand_slot_at /
## _hand_marker_x) and only the solving passes maintain the markers.
## Never reintroduce a mutating target read.

## ROUND 61/62/63: the COVERED rest rotation of row p - the backs-to-the-
## viewer twin of the perspective side's face-up rest, verbatim the far
## row's own row rest. ROUND 63: no flight LANDS here anymore - the
## draw / move deals hold the deck's own FLAT face-down pose end to end
## (the card is hidden on its way into the hand), and the arrival's own
## landing phase (arrival_landed: the reveal flip for a visible face /
## the covered settle onto the row rotation) owns every turn. Kept as
## the shared covered-pose helper (the tests' covered-twin reference).
## The twin is the SAME world orientation for BOTH rows: the camera
## billboard (the perspective side's face-up rest) turned PI around the
## camera's up axis. ROUND 62 fix: the old `if p == view.perspective`
## guard applied the PI flip to the perspective side ONLY - the far
## side got the RAW camera basis, the FACE-UP billboard, so the OTHER
## player's drawn card turned its front toward the viewer mid-flight
## and landed FACING the viewer ("faceup the drawn card to the other
## player"), and only the per-frame resting loop's snap turned it into
## the drawing player's covered orientation afterwards. The flip is
## applied to both sides.
func _hand_covered_rotation(p: int) -> Vector3:
								if view.camera == null:
																return DuelCardView.hand_rotation(false)
								var b := view.camera.global_transform.basis
								b = b * Basis(Vector3.UP, PI)
								return b.get_euler()

## ROUND 38: the row-local x of hand index i - PLAYER-RELATIVE. Both
## HBox3D rows lay children left-to-right along world +X; the FAR
## player (p == 1) sits across the table, so their left-to-right runs
## along world -X: their hand indices map to the row's markers in
## REVERSED order (the newest card - the end of the hand array - sits on
## that player's RIGHT, not the near viewer's right).
## ROUND 61: an index past the CURRENT solve clamps to the solved edge
## marker (the pure-read rule: a target read never mutates the row - see
## _hand_slot_at; the old append fallback is what looped the resort).
func _hand_marker_x(p: int, i: int, n: int, row: HBox3D) -> float:
								if row == null or n <= 0:
																return 0.0
								var mi := i if p == 0 else n - 1 - i
								var count := row.get_child_count()
								if count <= 0:
																return 0.0
								mi = clampi(mi, 0, count - 1)
								var marker := row.get_child(mi) as Node3D
								if marker == null:
																return 0.0
								return marker.position.x

## ROUND 37: the per-index stacking step toward the camera (see
## HAND_STACK_STEP) - card i sits `i` steps closer to the view, so a
## compressed row stacks left-to-right with each card on top of its
## left neighbor.
func _hand_stack_step(p: int) -> Vector3:
								if view.camera == null or p >= view._hand_rows.size() or view._hand_rows[p] == null:
																return Vector3.ZERO
								var d := view.camera.global_position - view._hand_rows[p].position
								if d.length_squared() < 0.0001:
																return Vector3.ZERO
								return d.normalized() * HAND_STACK_STEP
