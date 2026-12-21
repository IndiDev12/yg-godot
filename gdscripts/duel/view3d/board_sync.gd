# board_sync.gd - card-view syncing from engine events, view spawning, art preloading.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DBoardSync
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
								view = v


# ============================================================
# BOARD SYNC
# ============================================================
## Re-renders the board after a message batch. Cards referenced by the
## batch's MOVE / DRAW events animate (arc), everything else snaps.
func sync_from_events(events: Array) -> void:
								var animating := {}
								for e in events:
																match e["id"]:
																								C.MSG_MOVE:
																																# ROUND 67: the apply-time IDENTITY tag drives the key (the slot
																																# lookup stays the fallback for untagged / synthetic events)
																																var key = e.get("_moved_card", null)
																																if key == null:
																																		key = _card_key_from_loc(e["to"])
																																if key != null:
																																		animating[key] = "arc"
																																var key_from := _card_key_from_loc(e["from"])
																																if key_from != null and key_from != key:
																																		animating[key_from] = "arc"
																								C.MSG_DRAW:
																																var p := int(e["player"])
																																var hand_n := view.state.hand(p).size()
																																for i in (e["cards"] as Array).size():
																																								# bounds guard: the timeline runs behind the
																																								# state - the drawn card may have left the hand
																																								# again already (crash fix, round 38)
																																								if hand_n - 1 - i < 0:
																																																continue
																																								var card := _state_card_at(p, C.LOCATION_HAND, hand_n - 1 - i)
																																								if card != null:
																																																animating[card] = "arc"
																								C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING, C.MSG_SET:
																																var card2 := _state_card_at(int(e.get("con", -1)), int(e.get("loc", 0)), int(e.get("seq", 0)))
																																if card2 != null:
																																								animating[card2] = "arc"
								_sync_board(animating)


func _card_key_from_loc(loc: Dictionary) -> DuelState.Card:
								return _state_card_at(int(loc["con"]), int(loc["loc"]) & ~C.LOCATION_OVERLAY, int(loc["seq"]))


func _state_card_at(con: int, loc: int, seq: int) -> DuelState.Card:
								var card := view.state.get_card(con, loc, seq)
								return card


## One paced event: DRAW. ROUND 60 - THE PARALLEL REALTIME GROUP: the
## row re-solves its markers for the NEW presented count THE INSTANT the
## batch's deals start, every OTHER presented card GLIDES to its
## shifted slot in the SAME INSTANT (the arrangement and the drawing
## are ONE tween-animated group, in realtime), and each deal flies
## STRAIGHT to its FINAL solved slot - nothing lands out at the row's
## edge and NOTHING re-solves after the landings (the post-landing
## "resort" wave is gone; the group's completion settle is an
## idempotent no-op). The reveal (the flight's rotation slerp onto the
## face-up row pose) plays on the ALREADY-arranged row, so the add ->
## reveal -> confirm order reads clean and no resort ever jumps ahead
## of it.
## The MIXED CASE holds the row's shape: queued hand DEPARTURES still
## sit un-flown behind this event (their own events are still queued),
## so the parallel solve would compress the row INTO their slots - the
## batch then lands at the row's append edge and the LAST leaver's own
## parallel close pulls the whole row, arrivals included, into the
## solved shape in ONE wave.
## Kept from ROUND 38/44/46/54: identity-based cards (the event carries
## the EXACT Card objects), the blocking texture gate before the
## flight, and the bounds guard for a paced timeline that runs behind
## the state (cards that already left the hand again are skipped).
func animate_draw(e: Dictionary) -> void:
								var p := int(e["player"])
								var tagged: Array = e.get("_cards", [])
								var drawn: int = tagged.size()
								if drawn == 0:
																return
								# REBUILD (T1): the prewarm is NON-BLOCKING for BOTH sides - the
								# enqueue-time request already warmed these; readiness is a
								# PER-CARD dependency (the themed cover binds instantly, the
								# art swaps in the moment it decodes - on_small_thumbnail_loaded).
								# Only the ESSENTIAL REVEAL moments (a confirm's face flip) keep
								# the blocking fetch: the artwork IS the information there.
								for entry in (e["cards"] as Array):
																CardThumbnailLoader.request_preload(int(entry.get("code", 0)))
								var cover_rot := DuelCardView.face_down_rotation(PI if p == 1 else 0.0)
								var deck_left: int = (view.state.zones[p][C.LOCATION_DECK] as Array).size()
								var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
								if row == null:
																return
								# PHASE 1 - gather this batch's arrivals: REUSED deck views (or fresh
								# spawns at the deck top), their face applied BEFORE anything flies
								# (never a textureless mesh), and each one's FINAL presented index
								# (its DRAW event is playing right now - it left the pending set at
								# the head of _play_event, so it IS part of the presented solve).
								# ROUND 61/63: the art is PRELOADED (the turnover needs it the
								# moment the card turns) and the takeoff is the deck's own FLAT
								# FACE-DOWN pose - the card LEAVES the pile covered, art against
								# the table, at nobody. ROUND 64: the reveal is no longer a
								# separate post-landing beat - the whole turnover FOLDS into the
								# deal flight's own rotation slerp and finishes BEFORE the hand
								# container's entering edge (see the fold in PHASE 3 below). The
								# flat takeoff pose is safe for the front quad: at the deck's
								# flat pose the front faces the table, so nothing can read as a
								# black / vanished mesh mid-flight.
								var arrivals: Array = []
								var deals: Array = []
								var hand: Array = view.state.zones[p][C.LOCATION_HAND]
								var k := 0
								for i in drawn:
																var card = tagged[i]
																if card == null:
																								continue
																var pi := view.presented_hand_index(p, card)
																if pi < 0:
																								continue  # the state is ahead: the card already left again
																var cview: DuelCardView = view._views.get(card)
																var spawn := view._stack_position(p, C.LOCATION_DECK, 0, false)
																spawn.y = 0.03 + mini(deck_left + i, 40) * 0.0055
																if cview == null:
																								cview = _spawn_view_at_pos(card, spawn, cover_rot)
																if cview == null:
																								continue
																cview.con = p
																cview.loc = C.LOCATION_HAND
																cview.seq = hand.find(card)
																cview.pos_flag = card.pos
																# the face STATE is the hand's visibility rule; the RENDER
																# state (_front_up) stays whatever the card carried - the
																# folded turn's slerp + the note_face at the takeoff own
																# the visuals
																cview.face_visible = _face_visible(card, C.LOCATION_HAND)
																if cview.face_visible and cview.face_texture == null:
																								# REBUILD (T1): bind what is READY now; the themed cover
																								# renders until the art decodes (the loader's arrival
																								# swaps it in) - never an unbound material, never a stall
																								var t2 := _ready_face_texture(int(card.code))
																								if t2 != null:
																																cview.set_face_texture(t2)
																								CardThumbnailLoader.request_preload(int(card.code))
																arrivals.append(cview)
																deals.append({"view": cview, "card": card, "pi": pi, "spawn": spawn, "k": k})
																k += 1
								if deals.is_empty():
																return
								# PHASE 2 - THE ARRIVAL LANDING (ROUND 71, the owner's new spec:
								# "when adding or drawing new card(s) ... should be hand cards dynamic
								# displacement just in time parallel to the card(s) movement from/to
								# hand"): the drawn cards still land at the LAST index (the r70 spec
								# kept - the arrivals append at the row's END), but the row's OTHER
								# cards do NOT hold their shape anymore: the row re-solves its markers
								# for the NEW presented count and every RESTING card GLIDES to its
								# shifted slot in the SAME INSTANT the deals start (the drawing and
								# the arrangement are ONE parallel realtime group), so the post-
								# confirm settle is the idempotent NO-OP it was designed as - no
								# client-initiated resort wave after a plain draw (the owner: only
								# the ocgapi's own MSG_SHUFFLE_HAND resorts the hand, after
								# reveals). THE HELD CASES keep the r70 append-edge landing:
								# queued hand DEPARTURES (the close would compress the row into
								# still-sitting leavers) and a QUEUED MSG_SHUFFLE_HAND (the
								# shuffle's ONE gather+deal IS the resort after the confirm -
								# "after confirmed the hand resorting ... then animation after that").
								var n_total: int = view.presented_hand_cards(p).size()
								# ROUND 71: the held-shape cases keep the append-edge landing;
								# otherwise THE PARALLEL DISPLACEMENT runs at the deals' own
								# flight start - the row re-solves for the final count NOW and the
								# resting cards glide to their shifted slots while the deals fly.
								var held_shape: bool = view.hand_anim._side_has_queued_departures(p) \
												or view.shuffle_pending(p) \
												or view.confirm_pending(p)
								if not held_shape:
										var deal_views: Array = []
										for d0 in deals:
												deal_views.append(d0["view"])
										view.hand_anim.parallel_arrival_solve(p, deal_views, 0)
								# ROUND 64: THE FLIP RIDES THE TWEEN. The deal's takeoff is the
								# deck's own FLAT FACE-DOWN pose (the card leaves the pile
								# covered, exactly as before), but the turnover is no longer a
								# separate in-place flip AFTER the landing: the flight's own
								# rotation slerp IS the reveal now. Its target is the row's
								# resting orientation (the face-up rest for the drawing side's
								# visible cards / the covered rest for the far side's hidden
								# ones) and its span is _arrival_flip_span - the turn
								# completes strictly BEFORE the card's horizontal path crosses
								# the hand container's entering edge, so the card flips over
								# out on the open board and glides the REST of the road in its
								# final orientation: "the flipping of a drawn card finished
								# in the tween before it reaches the right side edge of the
								# hand cards container". The slerp path (flat deck pose ->
								# the row rest) is the SAME quaternion arc the old in-place
								# reveal flip took - the art sweeps from straight DOWN at the
								# table over edge-on toward the CURRENT player only, never
								# across the table at the other player (rounds 62/63's
								# "faceup the drawn card to the other player" rule, kept).
								# The one EXCEPTION: a card a live engine reveal owns (a
								# MSG_CONFIRM_CARDS in flight) keeps the ordinary covered
								# deal - rotation constant end to end, span 1.0 - and the
								# confirm's own flow turns it; the landing phase
								# (arrival_landed) checks flight_turn_folded and plays NO
								# second flip for the folded deals.
								for d in deals:
																var dview: DuelCardView = d["view"]
																var dcard = d["card"]
																# ROUND 71: the arrival flies STRAIGHT to its OWN solved slot at
																# the row's END (its presented index - the LAST index, the r70
																# landing spec kept); the resting row displaced in PARALLEL (the
																# solve above). The held cases keep the append-edge landing.
																var target: Vector3
																if held_shape:
																		var resting: int = maxi(n_total - deals.size(), 0)
																		target = view.append_batch_slot(p, int(d["k"]), deals.size(), resting)
																else:
																		target = view._hand_slot_at(p, int(d["pi"]), n_total)
																# the FOLD: the turn rides this very flight, finishing
																# before the container's edge (span < 1) - unless a live
																# engine reveal owns the card's flip
																var fold: bool = dcard != null and not view._revealed_cards.has(dcard)
																var target_rot: Vector3 = view._hand_rest_rotation(p) if fold \
																								else cover_rot
																if fold and dview.face_visible:
																								# the render face turns ON with the takeoff: the front
																								# quad is back-face culled at the flat deck pose (the
																								# art points at the TABLE), so the switch itself is
																								# invisible and the flight's slerp IS the reveal - the
																								# art becomes visible to the CURRENT player exactly as
																								# the card turns past edge-on, mid-flight, before the
																								# hand's edge
																								dview.note_face(true)
																var flip_span: float = view.hand_anim._arrival_flip_span(p,
																								(d["spawn"] as Vector3).x, target.x) if fold else 1.0
																dview.animate_deal_from(d["spawn"], cover_rot, target, target_rot,
																								0.4, float(d["k"]) * 0.12, flip_span)
																dview.flight_turn_folded = fold
																# the deal joins the row's ARRIVAL GROUP - the group's
																# completion settle (land -> [no flip owed: the turn rode
																# the flight] -> settle) is the ordered add-reveal-resort
																dview.set_base_y(target.y)
																view.register_hand_arrival(p, dview)
								view._mark_pile(p, C.LOCATION_DECK)
								view._update_pile_badges()


## One paced event: MOVE. The card's view spawns at the SOURCE slot
## when it had none (deck mills) and arcs to the destination. ROUND 60:
## a move INTO the hand runs the PARALLEL REALTIME GROUP - the row
## re-solves at the INSTANT the arrival's arc starts and every OTHER
## presented card glides to its shifted slot in the SAME INSTANT, while
## the arrival flies STRAIGHT to its FINAL solved slot (never an
## append-edge landing, never a post-landing resort wave; the reveal
## that follows plays on the already-arranged row). A move OUT of the
## hand runs the symmetric PARALLEL CLOSE - the leaver's own outbound
## flight and the row's gap-closing glide start in the SAME INSTANT;
## a whole QUEUED departure group (multiple hand-leaving moves in one
## batch) holds the row's shape until the LAST leaver's flight starts,
## then closes ONCE for the group. ROUND 55 (the transition rule): the
## flight's ROTATION target is the DESTINATION zone's own pose - the
## card's quaternion SLERPS through the flight, so zone changes / SET
## placements / face turns read as the card physically TURNING mid-flight
## (a transition animation), not a pose snap at spawn.
func animate_move(e: Dictionary) -> void:
								var to: Dictionary = e["to"]
								# ROUND 67: the apply-time IDENTITY TAG drives the playback - the
								# old slot lookup re-read the ADVANCED state at play time (whole
								# batches apply at parse time), so a same-batch resequence (a second
								# deck-bottom return, a fixed-slot insert) made the frozen `to`
								# slot name the WRONG card: the wrong view flew out of the row and
								# the real leaver sat in hand until the drain teleported it (the
								# "returned card stays in hand" / "first card flies, the rest
								# vanish at once" class). The tag pins this event to ITS card.
								var card: DuelState.Card = e.get("_moved_card", null)
								if card == null:
												# REBUILD (L2): play-time identity reconstruction is FORBIDDEN.
												# The apply-time tag / instruction owns the identity (a slot
												# guess against the ADVANCED state could animate the WRONG
												# object - D1's own failure class). The event's instructions
												# mark UNPLAYABLE and the DRAIN RECONCILE snaps this card from
												# the authoritative lists (R7: a visible teleport at drain,
												# never a mid-flow wrong-object animation).
												for inst in PresentationLog.instructions_of(e):
																view.state.presentation_log.mark_unplayable(
																								int(inst.get("instruction_id", -1)), "move-without-tag")
												_sync_board({})
												return
								# overlay (xyz material): park on the host card
								if (int(to["loc"]) & C.LOCATION_OVERLAY) != 0:
																_place_overlay_material(card)
																return
								var cview: DuelCardView = view._views.get(card)
								if cview == null:
																cview = _spawn_view_at(card, e["from"])
								if cview == null:
																return
								# R73 - D1/L2: the flight consumes THIS EVENT's own
								# destination - never the card's CURRENT state. In the
								# composite return flow the whole batch (moves + shuffle
								# + draws) applies at parse time, so a leaver the draw
								# brings BACK already reads card.loc = HAND when its
								# deck-return MOVE plays; the old state-derived stamping
								# flew it to a hand slot as an "arrival" and the mesh
								# NEVER entered the deck ("these cards stay in hand
								# instead of going to deck and return... SO SHOULD BE
								# THE RELATED 3D MESH TOO"). The event's `to` is the
								# engine-reported fact for THIS operation (the L1
								# instruction's to_loc / to_seq).
								var to_ev: Dictionary = e["to"]
								var to_loc_ev := int(to_ev["loc"]) & ~C.LOCATION_OVERLAY
								var to_seq_ev := int(to_ev["seq"])
								var to_con_ev := int(to_ev["con"])
								var to_pos_ev := int(to_ev.get("pos", card.pos))
								cview.con = to_con_ev
								cview.loc = to_loc_ev
								cview.seq = to_seq_ev
								cview.pos_flag = to_pos_ev
								cview.face_visible = _face_visible(card, to_loc_ev)
								# ROUND 64: the hand arrival's FOLD decision (the same in-tween
								# turnover rule as the draw) - computed here, consumed by the
								# hand branch below
								var fold_arrival := to_loc_ev == C.LOCATION_HAND \
																and not view._revealed_cards.has(card)
								if to_loc_ev == C.LOCATION_HAND:
																# ROUND 64: the arrival's turnover rides the arc itself
																# (see the hand branch below) - the render face turns on
																# at the takeoff only when the fold owns the reveal; a
																# card a live engine reveal owns keeps its carried face
																# (that flow's own flip is the reveal).
																if fold_arrival and cview.face_visible:
																								cview.note_face(true)
								else:
																# ROUND 55 (the transition rule): do NOT snap the destination
																# pose onto the mesh - the flight's slerp turns the card INTO
																# the destination pose (a SET spell flying from the hand
																# turns cover-up mid-air; the old apply_pose() here rotated
																# the card instantly at spawn).
																# ROUND 61 (the BLACKOUT rule): the render FACE carries
																# through the flight too. Turning a face ON at take-off is
																# safe (a face-up start shows its art while it turns);
																# turning one OFF is DEFERRED to the flight's own
																# completion - the old note_face(false) at take-off hid the
																# front quad while the card still stood at its face-up hand
																# pose, both quads culled, and the returning card "blackout
																# and disappear"ed until the slerp finally turned it past
																# edge-on.
																if cview.face_visible:
																								cview.note_face(true)
																cview.scale = Vector3.ONE
								# REBUILD (T1): the art (or the themed cover when missing) binds
								# NON-BLOCKING before the card flies - the cover is a VALID
								# material, the art swaps in on arrival; no texture pop
								if cview.face_visible:
												_ensure_face_noblock(cview)
								var target: Vector3
								var target_rot: Vector3 = cview.rotation
								if card.loc == C.LOCATION_HAND:
																# ---- the hand ARRIVAL (ROUND 60/64): THE PARALLEL REALTIME
																# GROUP - the row re-solves its markers for the NEW
																# presented count at the INSTANT this arc starts, every
																# OTHER presented card glides to its shifted slot in the
																# SAME INSTANT (the drawing and the arrangement are ONE
																# tween-animated group, in realtime), and this arrival
																# flies STRAIGHT to its FINAL solved slot.
																# ROUND 64: THE FLIP RIDES THE TWEEN (the same rule as
																# the draw): the arc's own rotation slerp is the turnover
																# now - its target is the row's rest (the face-up rest
																# for a visible face / the covered rest for a hidden one)
																# and its span is _arrival_flip_span, so the turn
																# completes strictly BEFORE the card reaches the hand
																# container's entering edge ("the flipping of a drawn
																# card finished in the tween before it reaches the right
																# side edge of the hand cards container") - the card
																# glides the rest of the way in its final orientation,
																# never a post-landing flip. The privacy rule is kept by
																# the slerp path itself: a hidden takeoff (a deck / far
																# hand source) keeps the render face off - the viewer
																# watches the cover turn onto the row rest; a public
																# takeoff (a grave / banished / field card) already
																# shows its art and the slerp only carries it toward the
																# CURRENT player, never across the table.
																# A card a live engine reveal owns (a CONFIRM in flight)
																# keeps the ordinary covered arc - rotation constant end
																# to end - and the confirm's own flow turns it.
																# The MIXED CASE holds the row: queued hand DEPARTURES
																# still sit un-flown behind this event - the solve would
																# compress the row INTO their still-sitting slots, so the
																# arrival lands at the append edge instead and the LAST
																# leaver's own parallel close pulls it in ONE wave.
																cview.scale = Vector3.ONE
																target_rot = view._hand_rest_rotation(card.con) if fold_arrival \
																								else DuelCardView.face_down_rotation(PI if card.con == 1 else 0.0)
																# ROUND 71: THE PARALLEL DISPLACEMENT (the owner's new spec):
																# the row re-solves for the NEW presented count at the INSTANT this
																# arrival's arc starts - every RESTING card glides to its shifted
																# slot in the SAME INSTANT (just-in-time displacement, parallel to
																# the card's movement) and the arrival flies STRAIGHT to its own
																# solved slot at the row's END (the LAST index, the r70 spec); the
																# post-confirm settle stays the idempotent no-op - NO client-side
																# resort wave after a plain add. The HELD cases (queued hand
																# departures; a QUEUED MSG_SHUFFLE_HAND - its ONE gather+deal IS
																# the resort after the confirm) keep the append-edge landing.
																var n_in: int = view.presented_hand_cards(card.con).size()
																var held_shape_in: bool = view.hand_anim._side_has_queued_departures(card.con) \
																				or view.shuffle_pending(card.con) \
																				or view.confirm_pending(card.con)
																if held_shape_in:
																		target = view.append_batch_slot(card.con, 0, 1, maxi(n_in - 1, 0))
																else:
																		view.hand_anim.parallel_arrival_solve(card.con, [cview], \
																						int(e.get("_burst_extra_arrivals", 0)))
																		var pi_in: int = view.presented_hand_index(card.con, card)
																		target = view._hand_slot_at(card.con, \
																						pi_in if pi_in >= 0 else maxi(n_in - 1, 0), n_in)
								else:
																target = view._stack_position(to_con_ev, to_loc_ev, to_seq_ev, false)
																# ROUND 55 (the transition rule): the flight ends at the
																# DESTINATION pose - the slerp turns the card through the
																# flight (a field card flying from the hand ends SET /
																# face-up exactly as its zone pose dictates)
																target_rot = DuelCardView.pose_rotation_for(to_loc_ev,
																								to_pos_ev, cview.face_visible, to_con_ev)
								# the FROM location drives the departure bookkeeping
								var from_loc := int(e["from"]["loc"]) & ~C.LOCATION_OVERLAY
								var left_hand := from_loc == C.LOCATION_HAND and int(e["from"]["con"]) < 2
								# ROUND 64: the FOLDED arc - the turnover's span (see the hand branch
								# above): the takeoff is the card's CURRENT x (the arc starts wherever
								# the card sits - a pile, a zone, another row), the landing is the
								# solved slot; the turn completes before the container's edge.
								var flip_span := 1.0
								if fold_arrival:
																flip_span = view.hand_anim._arrival_flip_span(card.con,
																								cview.position.x, target.x)
								# ROUND 67 (the MOVE BURST): a burst member's flight starts
								# k*STAGGER later - the group reads as a cascade; the delay rides
								# INSIDE the one tracked tween (delay + flight), so the barrier /
								# watchdog / skip pass all see the whole span.
								cview.animate_arc_to(target, target_rot, 0.42, flip_span,
												float(e.get("_burst_delay", 0.0)))
								cview.flight_turn_folded = fold_arrival
								cview.set_base_y(target.y)
								_update_view_flags(card, cview)
								# ROUND 61 (the BLACKOUT rule): a face turning OFF lands with its own
								# flight - the card visibly TURNS over through the slerp (the art leads
								# the way into the pile, the cover takes over past edge-on) and the
								# front quad hides only once the card rests at its face-down destination
								# pose. Never a take-off face-off mid-pose.
								if to_loc_ev != C.LOCATION_HAND and not cview.face_visible:
																var bview := cview
																cview.defer_flight_done(func() -> void:
																		# ROUND 67: never face-off a flight re-aimed BACK into the row
																		# (a stolen-back departure landed hand-posed with its front
																		# quad hidden - the black-card-in-hand report); the deferral
																		# fires only on a pile-bound landing.
																								if is_instance_valid(bview) and bview.loc != C.LOCATION_HAND:
																																bview.note_face(false)
								)
								if to_loc_ev == C.LOCATION_HAND:
																# ROUND 61: the arrival JOINS the row's arrival group - the
																# ordered phase pipeline (land -> reveal flip -> the ONE
																# settle) runs on the card's own flight completions
																view.register_hand_arrival(card.con, cview)
								elif left_hand:
																# ROUND 60: the PARALLEL CLOSE - the leaver's own outbound
																# arc and the row's gap-closing glide start in the SAME
																# INSTANT (one tween-animated group). A card that leaves
																# the hand again before landing also drops out of the
																# arrival group and joins the DEPARTURE group (registered
																# AFTER its flight started). A QUEUED departure group
																# still behind this one holds the row's shape - the LAST
																# leaver's own close serves the whole group ONCE (never
																# one wave per leaver, never an eager close into a
																# still-sitting leaver, never a second wave from a
																# follow-up event)
																var dep_side := int(e["from"]["con"])
																view.forget_arrival(dep_side, cview)
																view.register_hand_departure(dep_side, cview)
																# ROUND 67 (the MOVE BURST): a burst member's close is SCHEDULED
																# by the sequence controller a hair after the side's LAST leaver
																# lifts - an immediate close here would compress the row INTO
																# still-sitting DELAYED leavers (their flights exist but have
																# not started yet).
																if not bool(e.get("_burst_skip_close", false)):
																		view.hand_anim.parallel_departure_close(dep_side)
								# ROUND 61 (the per-card PILE LIST): the destination pile's list gains
								# the card when ITS OWN tween finishes - "when its own tween ...
								# is finished as returned to deck, it is removed from hand cards
								# list and added to deck list", regardless of the other cards in
								# the same event's animation. The ledger holds the pile badge at its
								# pre-flight count until then; the source pile's top changed the
								# moment the card lifted off (the state already dropped it), so the
								# source mark stays at flight start.
								view._mark_pile(int(e["from"]["con"]), int(e["from"]["loc"]))
								if not register_pile_flight(to_con_ev, to_loc_ev, cview):
																# a non-pile destination (a summon / a set onto the field):
																# the mark runs directly - no pile badge, nothing held
																view._mark_pile(to_con_ev, to_loc_ev)
								view._update_pile_badges()


## One paced event: POS_CHANGE / SET / SUMMONING family - refresh one
## card's pose + slot (short tween) without touching the rest.
## ROUND 56: returns the transition's duration in seconds (0.0 when
## nothing animates) - the event layer sequences the NEXT animation
## (the embedded summon view) behind it, so a flip-summon's FLIP
## transition FINISHES first and the state reads resolved before the
## summon animation starts ("should be flipping state transition
## animation finished first and state resolved before playing the
## animation of monster summon"). A card that LEFT THE HAND through
## this path (a normal summon / a set whose MOVE event came earlier)
## ALSO triggers the parallel realtime hand solve - the row's gap
## closes NOW, in parallel with the transition, for ANY event that
## changes the hand's layout.
func refresh_card(con: int, loc: int, seq: int) -> float:
								var card := _state_card_at(con, loc, seq)
								if card == null:
																return 0.0
								var cview: DuelCardView = view._views.get(card)
								if cview == null:
																_sync_board({})
																return 0.0
								# ROUND 58: a PENDING hand card (its presentation event still
								# queued behind the paced timeline) is NEVER placed by this
								# path - the old fallback slid its leftover previous-zone view
								# (a deck-stack / grave view) onto a hand slot, POPPING the
								# not-yet-presented card in revealed at its final slot before
								# its own arrival animation ever played ("results of action
								# applied before animation tween"). Its own event owns it.
								if view._pending_hand_cards.has(card):
																return 0.0
								# ROUND 59: an IN-FLIGHT arrival (its deal / its hand-arc still
								# running, a member of the row's active arrival group) is its
								# own flight's business - the old path re-aimed it at a row
								# marker (appending phantom markers mid-flight) and fought the
								# deal tween. Its group's completion runs the settle.
								if card.loc == C.LOCATION_HAND \
																and view.hand_anim.is_arrival_in_flight(card.con, cview) \
																and cview.is_animating():
																return 0.0
								# ROUND 56: was this view a HAND card a heartbeat ago? The
								# refresh re-points it at its new zone below; the hand row it
								# just left must re-solve NOW (in parallel), never at the drain.
								var was_hand := cview.loc == C.LOCATION_HAND
								cview.con = card.con
								cview.loc = card.loc
								cview.seq = card.seq
								cview.pos_flag = card.pos
								cview.face_visible = _face_visible(card, card.loc)
								if card.loc == C.LOCATION_HAND:
																# ROUND 47: a resting HAND card never re-poses through apply_pose():
																# its generic hand rotation differs from the row billboard the
																# per-frame loop holds, so the card visibly ROTATED then snapped
																# back within a blink (a hand-reveal POS_CHANGE triggered exactly
																# this path). The face alone flips; the row owns the rotation.
																cview.note_face(cview.face_visible)
								elif cview.face_visible:
																# ROUND 55 (the transition rule): a FIELD card never SNAPS its
																# new pose here either - the tween below TURNs the card into the
																# destination pose (the quaternion slerp): a SET, a flip summon,
																# a defense turn read as the card physically flipping, never a
																# blink-snap. ROUND 61 (the BLACKOUT rule): a face turning ON
																# flips at take-off (safe - the art shows while it turns); a
																# face turning OFF is DEFERRED to the transition's completion
																# (below) - hiding the front mid-pose is what blacked cards out.
																cview.note_face(true)
								# ROUND 44: the art is loaded (or the cover when missing) BEFORE
								# the refresh tween - never a texture pop mid-air
								if cview.face_visible:
																_ensure_face(cview)
								if card.loc == C.LOCATION_HAND:
																# ROUND 49: a HAND card's slot is the ROW's, and a card
																# mid-deal / mid-resort keeps its flight - the old generic
																# path killed the running tween and dragged the card to the
																# board center ("seems stuck in 3d at deck mesh ... final
																# result fixed only by new event"). Re-aim the flight at
																# the row slot; a resting card takes the short slide.
																# ROUND 54: the slot solve goes through the PRESENTED index /
																# count (a pending arrival interleaved in the state array would
																# skew the raw-seq marker mapping and open a hole at its slot)
																var hand_n: int = view.presented_hand_cards(card.con).size()
																var presented_i := view.presented_hand_index(card.con, card)
																var htarget := view._hand_slot_at(card.con,
																								clampi(presented_i if presented_i >= 0 else card.seq, 0, maxi(hand_n - 1, 0)),
																								maxi(hand_n, 1))
																var row: HBox3D = view._hand_rows[card.con] if card.con < view._hand_rows.size() else null
																var hrot := view._hand_card_rotation(card.con, card, row)
																var hdur := 0.0
																if cview.is_animating():
																								cview.retarget_flight(htarget, hrot)
																								hdur = view._span(0.18)
																elif cview.position.distance_to(htarget) > 0.005:
																								cview.animate_to(htarget, hrot, 0.22)
																								hdur = view._span(0.22)
																cview.set_base_y(htarget.y)
																_update_view_flags(card, cview)
																return hdur
								# ROUND 55: the FIELD transition - the flight/glide carries BOTH
								# the position AND the rotation (quaternion slerp through one
								# tween): the destination pose comes from the compute-only helper
								# (pose_rotation_for), a pose turn beyond ~11 degrees reads as a
								# FLIP (a slower, longer tween so the half-turn is visible), a
								# plain slot slide keeps the short 0.22 glide. A mid-flight card
								# re-aims (the smooth retarget), never a snap-then-glide.
								# ROUND 61 (the BLACKOUT rule): a face turning OFF (a SET, a
								# face-down turn) lands with the transition - the card visibly
								# turns over through the slerp and the front quad hides only at
								# its face-down rest, never at take-off.
								var target := view._stack_position(card.con, card.loc, card.seq, false)
								var new_rot := DuelCardView.pose_rotation_for(card.loc, card.pos,
																cview.face_visible, card.con)
								var turning := absf(Quaternion.from_euler(cview.rotation).dot(
																Quaternion.from_euler(new_rot))) < 0.995
								var dur := 0.0
								if cview.is_animating():
																cview.retarget_flight(target, new_rot)
																dur = view._span(0.18)
								elif cview.position.distance_to(target) > 0.001 or turning:
																dur = view._span(0.38 if turning else 0.22)
																cview.animate_to(target, new_rot, 0.38 if turning else 0.22)
								cview.set_base_y(target.y)
								# ROUND 61 (the BLACKOUT rule): the face lands with the transition
								# - the front quad hides at the face-down rest, never mid-pose
								# (a no-tween refresh resolves the deferral at once)
								if not cview.face_visible:
																var rview := cview
																cview.defer_flight_done(func() -> void:
																		# ROUND 67: pile-bound landings only (see animate_move)
																								if is_instance_valid(rview) and rview.loc != C.LOCATION_HAND:
																																rview.note_face(false)
								)
								_update_view_flags(card, cview)
								if was_hand and card.loc != C.LOCATION_HAND:
																# ROUND 60: this card just LEFT the hand through the refresh
																# path (a summon / a set) - the PARALLEL CLOSE runs NOW, in
																# the SAME INSTANT the leaver's own transition flight
																# started (one tween-animated group: the leaver flies out
																# while the row glides the gap closed). A QUEUED departure
																# group still behind this one holds the row's shape (the
																# close serves the whole group ONCE at the LAST leaver's
																# flight). A no-flight exit closes directly (nothing is
																# moving); a flight exit also registers the leaver so its
																# completion settle stays the gated, idempotent no-op.
																var exit_side := int(card.con)
																if cview.is_animating():
																								view.register_hand_departure(exit_side, cview)
																view.hand_anim.parallel_departure_close(exit_side)
								return dur


func _sync_board(animating: Dictionary) -> void:
								# remove views of cards that left every zone without a MOVE
								# (REMOVE_CARDS / edge cases) so no orphan meshes linger
								var alive := {}
								for p in 2:
																for loc in view.state.zones[p]:
																								for card in view.state.zones[p][loc]:
																																if card != null:
																																								alive[card] = true
																																								# xyz materials live on their host, not in a zone array
																																								for material in card.overlay:
																																																if material != null:
																																																								alive[material] = true
								var orphans: Array = []
								for card in view._views:
																if not alive.has(card):
																								orphans.append(card)
								for card in orphans:
																var cview := view._views[card] as DuelCardView
																if is_instance_valid(cview):
																								cview.queue_free()
																view._views.erase(card)
								# refresh every zone
								for p in 2:
																_sync_zone(p, C.LOCATION_DECK, animating)
																_sync_zone(p, C.LOCATION_EXTRA, animating)
																_sync_zone(p, C.LOCATION_GRAVE, animating)
																_sync_zone(p, C.LOCATION_REMOVED, animating)
																_sync_zone(p, C.LOCATION_MZONE, animating)
																_sync_zone(p, C.LOCATION_SZONE, animating)
																_sync_overlays(p)
								view._layout_hands(false)
								view._update_pile_badges()
								_prefetch_visible_faces()


func _sync_zone(p: int, loc: int, animating: Dictionary) -> void:
								var zone = view.state.zones[p][loc]
								var is_fixed := loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE
								for i in zone.size():
																var card = zone[i]
																if card == null:
																								continue
																var cview := _ensure_view(card)
																cview.con = p
																cview.loc = loc
																cview.seq = i
																cview.pos_flag = card.pos
																var target := view._stack_position(p, loc, i, is_fixed)
																var anim_kind: Variant = animating.get(card, null)
																# ROUND 67: the catch-up pass's per-call stagger counters
																var arc_stagger_i := 0
																var glide_stagger_i := 0
																# ROUND 44: a card mid-flight (a paced draw deal / move
																# flight NOT re-driven by this batch's events) owns its own
																# tween toward this very slot - the sync path neither
																# re-poses it (apply_pose would snap the mid-flight
																# rotation for a frame) nor re-tweens it (that killed the
																# deal mid-flight - the draw glitch: "it appears in hand
																# then disappear then drawing animation of it").
																var in_flight := anim_kind == null and cview.is_animating()
																var dest_rot := DuelCardView.pose_rotation_for(loc, card.pos,
																						cview.face_visible, p)
																if not in_flight:
																		cview.face_visible = _face_visible(card, loc)
																		# ROUND 45: the art loads (or the cover falls back) BEFORE
																		# the refresh tween - a face-up card never pops its
																		# texture after entering the scene (the same rule the
																		# paced paths follow)
																		if cview.face_visible:
																				_ensure_face(cview)
																		cview.refresh_face()
																		dest_rot = DuelCardView.pose_rotation_for(loc, card.pos,
																						cview.face_visible, p)
																if anim_kind == "arc":
																		# ROUND 67 (the NO-SNAP rule): the catch-up arc CARRIES the
																		# rotation (the ROUND 55 transition rule) - the old
																		# unconditional apply_pose() snapped the destination pose
																		# first and hid the front quad mid-air, and the viewer
																		# watched the near-black body slab cross the board (the
																		# "textures blackout during the move" report). The face-off
																		# lands with the flight; the catch-up arcs also stagger.
																		cview.animate_arc_to(target, dest_rot, 0.4, 1.0,
																						mini(arc_stagger_i, 12) * view._move_stagger())
																		arc_stagger_i += 1
																		if not cview.face_visible:
																				_defer_face_off(cview)
																elif in_flight:
																		pass
																elif cview.position.distance_to(target) > 0.001:
																		# ROUND 67: an OFF-SLOT card GLIDES with its rotation carried
																		# (a pose change reads as the visible turn, never a blink-snap)
																		# and the catch-up glides stagger - the batch family
																		# (SHUFFLE_EXTRA / SWAP_GRAVE_DECK / TAG_SWAP) reads as a small
																		# cascade
																		var turning := absf(Quaternion.from_euler(cview.rotation).dot(
																						Quaternion.from_euler(dest_rot))) < 0.995
																		cview.animate_to(target, dest_rot, 0.38 if turning else 0.18,
																						false, mini(glide_stagger_i, 12) * view._move_stagger())
																		glide_stagger_i += 1
																		if not cview.face_visible:
																				_defer_face_off(cview)
																else:
																		# ROUND 67: a card ALREADY at rest takes the pose correction
																		# directly (a flip / placement that never animated lands
																		# here); nothing is moving, nothing can blackout mid-air
																		cview.apply_pose()
																cview.set_base_y(target.y)
																_update_view_flags(card, cview)
								# piles: only the top card reacts; buried cards are passive
								view._mark_pile(p, loc)


## Places xyz material views on their host card (smaller, stacked).
func _sync_overlays(p: int) -> void:
								var zone: Array = view.state.zones[p][C.LOCATION_MZONE]
								for card in zone:
																if card == null or card.overlay.is_empty():
																								continue
																var host_view: DuelCardView = view._views.get(card)
																var base: Vector3 = host_view.position if host_view != null \
																																else view._stack_position(p, C.LOCATION_MZONE, card.seq, false)
																for j in card.overlay.size():
																								var material = card.overlay[j]
																								if material == null:
																																continue
																								var cview := _ensure_view(material)
																								cview.con = material.con
																								cview.loc = material.loc
																								cview.seq = material.seq
																								cview.pos_flag = material.pos
																								cview.face_visible = true
																								# ROUND 46: the overlay material's art loads BEFORE the pose -
																								# the small stacked card shows its art (or the cover fallback),
																								# never a gray quad
																								if cview.face_texture == null:
																																_ensure_face(cview)
																								cview.apply_pose()
																								cview.position = base + Vector3(0, 0.085 + j * 0.016, 0)
																								cview.scale = Vector3(0.62, 0.62, 0.62)
																								cview.set_base_y(cview.position.y)
																								cview.hoverable = false
																								cview.clickable = false
																								cview.preview_ok = true


func _place_overlay_material(card) -> void:
								_ensure_view(card)
								_sync_overlays(card.con)
								# ROUND 60: an overlay material that LEFT the hand (an xyz summon
								# from the hand) closes its slot through the PARALLEL CLOSE right
								# now (nothing is in flight - the overlay parks on its host
								# immediately; the close's glides ARE the one wave)
								if int(card.owner) >= 0 and int(card.owner) <= 1:
																view.hand_anim.parallel_departure_close(int(card.owner))


## ROUND 67: the face-off deferral shared by the sync paths - the
## front quad hides at the flight's FACE-DOWN rest (the ROUND 61
## blackout rule), never mid-pose, and never for a flight re-aimed
## back into the hand row (loc stays HAND - the row owns its faces).
func _defer_face_off(cview: DuelCardView) -> void:
		var bview := cview
		cview.defer_flight_done(func() -> void:
				if is_instance_valid(bview) and bview.loc != C.LOCATION_HAND:
						bview.note_face(false)
		)

## Whether a card's FACE should be rendered on its front quad: your
## hand is face-up to you; grave + banished are public zones; deck and
## extra stacks always show the cover (face-down stacks by nature);
## FIELD cards follow ONLY their face-up / face-down position flag -
## set cards render FACE-DOWN EVEN FOR THEIR OWNER (the owner knows
## what they set; hover / focus previews it through the preview gate,
## preview_ok - not the rendered face).
func _face_visible(card, loc: int) -> bool:
								if loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED:
																return true
								if loc == C.LOCATION_DECK or loc == C.LOCATION_EXTRA:
																return false
								if view.state.reveal_all:
																return true
								if loc == C.LOCATION_HAND:
																# the viewed side's hand is face-up; the far side stays covered
																# (self mode swings the perspective every turn / every response)
																return card.con == view.perspective
								return (card.pos & C.POS_FACEUP) != 0


## Per-card interactivity: preview only for cards the local player may
## see (hidden hands / buried piles stay private) AND the viewer's OWN
## SET CARDS on the field (the owner knows what they set - hover /
## focus previews it even though the card renders face-down).
## ALSO restores hover/click per location: a card view REUSED from a
## buried pile slot (deck burial sets clickable=false for everything
## but the top) keeps that flag when it moves - the opening-hand bug
## where every drawn card but the first was dead to the mouse. Hand
## cards are interactive exactly when their face is visible to the
## viewer (self mode: the side the view is currently showing); field
## cards always react; pile interactivity stays owned by _mark_pile.
func _update_view_flags(card, cview: DuelCardView) -> void:
								if card.loc == C.LOCATION_HAND or card.loc == C.LOCATION_MZONE \
																								or card.loc == C.LOCATION_SZONE:
																if card.loc == C.LOCATION_HAND:
																								# ROUND 49: a card in the LIVE reveal set is
																								# hoverable / previewable (the viewer may look
																								# at it while the reveal notice waits)
																								var may_use := _face_visible(card, card.loc) \
																																or view._revealed_cards.has(card)
																								cview.preview_ok = may_use
																								cview.hoverable = may_use
																								cview.clickable = may_use
																else:
																								# own field cards (INCLUDING own sets) preview on hover;
																								# the opponent's only when face-up
																								cview.preview_ok = card.con == view.perspective \
																																								or (card.pos & C.POS_FACEUP) != 0
																								cview.hoverable = true
																								cview.clickable = true
								else:
																cview.preview_ok = false
								# ROUND 34: hand cards carry the SHRUNK collider (the standing
								# card's full-height box formed a wall that could eat rays aimed
								# at the spell/trap row behind it) - everything else gets the
								# full-card box back
								cview.set_hand_collider(cview.loc == C.LOCATION_HAND)
								# live card-state overlay (negated / forbidden): the status word
								# arrives with every QUERY_FULL refresh
								cview.set_state_overlay(int(card.live.get("status", 0)))


# ============================================================
# ROUND 61: THE PER-CARD PILE-FLIGHT LEDGER
# ============================================================
## Registers one card's IN-FLIGHT arrival at a PILE (deck / extra /
## grave / banished): the state list already contains the card (the
## mirror applied the move at parse time), but the VIEW list - the pile
## badge count and the pile's rendered stack - only GAINS the card when
## the card's OWN tween completes its flight ("when its own tween ...
## is finished as returned to deck, it is removed from hand cards list
## and added to deck list ... regardless other cards in same animation
## of event"). The pile badges read the state count minus this ledger's
## in-flight arrivals (see pile_badges._update_pile_badges); the
## completion callback (defer_flight_done - the card's own tween) flips
## the membership: it releases the hold, re-poses the pile's stack (the
## cards whose stack slots shifted take short glides - the realistic
## per-card re-stack) and refreshes the badges.
## Returns true when the destination is a pile (the caller then leaves
## the destination mark + badge refresh to the completion), false for
## the field zones.
func register_pile_flight(con: int, loc: int, cview: DuelCardView) -> bool:
								if loc != C.LOCATION_DECK and loc != C.LOCATION_EXTRA \
																and loc != C.LOCATION_GRAVE and loc != C.LOCATION_REMOVED:
																return false
								if con < 0 or con > 1 or cview == null or not is_instance_valid(cview):
																return false
								view._pile_flights[cview] = {"con": con, "loc": loc}
								var fv := cview
								var fcon := con
								var floc := loc
								fv.defer_flight_done(func() -> void:
																_pile_flight_arrived(fv, fcon, floc)
								)
								return true


## One pile-bound card's own flight completed: the pile's list GAINS it
## now - the badge hold releases, the pile re-stacks and the badges
## refresh. A re-registered card (its flight re-aimed at another pile)
## only counts at its LATEST destination - the ledger is keyed by the
## view, and a stale callback (its entry was superseded) is a no-op.
func _pile_flight_arrived(cview: DuelCardView, con: int, loc: int) -> void:
								if cview == null or not is_instance_valid(cview):
																return
								var entry: Dictionary = view._pile_flights.get(cview, {})
								if entry.is_empty():
																return
								if int(entry.get("con", -1)) != con or int(entry.get("loc", -1)) != loc:
																return  # superseded by a newer registration - that one flips
								view._pile_flights.erase(cview)
								view._mark_pile(con, loc)
								_sync_zone(con, loc, {})
								view._update_pile_badges()


## How many cards are still IN FLIGHT toward (con, loc)'s pile - the
## pile badges' hold count (displayed = state size - this). Dead keys
## (a view freed mid-flight) are swept here so a hold can never wedge.
func pile_inflight_to(con: int, loc: int) -> int:
								var dead: Array = []
								var n := 0
								for key in view._pile_flights:
																var cview := key as DuelCardView
																if cview == null or not is_instance_valid(cview):
																								dead.append(key)
																								continue
																var entry: Dictionary = view._pile_flights[key]
																if int(entry.get("con", -1)) == con and int(entry.get("loc", -1)) == loc:
																								n += 1
								for key in dead:
																view._pile_flights.erase(key)
								return n


func _ensure_view(card) -> DuelCardView:
								# ROUND 53: a HAND card whose presentation event has not PLAYED
								# yet (the paced timeline still runs behind the already-applied
								# state) NEVER gets a view from the generic paths - whatever
								# asked, the card stays off-board until its own DRAW / MOVE
								# event presents it. This is the structural kill of the
								# pre-placed "black meshes / empty space in their places
								# before these actually drawn/added" pop-in class.
								if card.loc == C.LOCATION_HAND \
																and (view._timeline_ahead or view._pending_hand_cards.has(card)):
																return null
								if view._views.has(card):
																return view._views[card]
								var cview := _spawn_view_at_pos(card, view._stack_position(card.con, card.loc, card.seq, false),
																								Vector3.ZERO)
								_update_view_flags(card, cview)
								return cview


## Creates a view for `card` positioned at the FROM slot (used by
## paced MOVE events - cards fly from where they came from).
func _spawn_view_at(card, from_loc: Dictionary) -> DuelCardView:
								var spawn := view._stack_position(int(from_loc["con"]),
																								int(from_loc["loc"]) & ~C.LOCATION_OVERLAY, int(from_loc["seq"]), false)
								return _spawn_view_at_pos(card, spawn, Vector3.ZERO)


func _spawn_view_at_pos(card, spawn: Vector3, spawn_rot: Vector3) -> DuelCardView:
								# ROUND 46: the face art is loaded (BLOCKING; the themed cover is
								# the fallback) BEFORE the mesh enters the scene - the card is
								# BUILT with its art already applied, so no transition can ever
								# play over a gray / late-popping texture (the user's "mesh added
								# to scene before loading textures"). Hidden faces (deck / extra
								# piles / the far hand) stay cover-only - the lazy pipeline kept.
								var want_face := _face_visible(card, card.loc)
								var face_tex: Texture2D = null
								if want_face:
																face_tex = _blocking_face_texture(int(card.code))
								var cview := DuelCardView.new(card.code, CardThumbnailLoader.DEFAULT_TEXTURE, face_tex)
								view.cards_root.add_child(cview)
								cview.clicked.connect(view._on_card_clicked)
								cview.hovered.connect(view._on_card_hovered)
								view._views[card] = cview
								cview.position = spawn
								if spawn_rot != Vector3.ZERO:
																cview.rotation = spawn_rot
								cview.face_visible = want_face
								cview.refresh_face()
								cview.apply_pose()
								return cview


## ROUND 46: the BLOCKING art fetch for a card that is ABOUT to enter
## the scene / start a transition - called before the mesh is built so
## the material carries the art from the first frame. Returns null
## when the art is missing / fails to decode (the caller then keeps
## face_texture null and the themed cover renders as the face-up
## fallback - see DuelCardView.refresh_face).
func _blocking_face_texture(code: int) -> Texture2D:
								if code == 0:
																return null
								var tex := CardThumbnailLoader.get_texture_small_blocking(code)
								if tex == CardThumbnailLoader.DEFAULT_TEXTURE:
																view._art_missing += 1
																# missing art: mark as requested so the sync path does not
																# hammer the disk for the same missing file all duel long
																if not view._face_requested.has(code):
																								view._face_requested[code] = true
																return null
								view._art_loaded += 1
								return tex


## REBUILD (T1): the NON-BLOCKING ready-check - returns the art when
## it is decoded, null otherwise (the themed cover stays bound; the
## loader's arrival signal swaps the art in the moment it lands). No
## presentation sequence is ever held hostage by a texture download.
func _ready_face_texture(code: int) -> Texture2D:
								if code == 0:
												return null
								var tex := CardThumbnailLoader.get_texture_small(code)
								if tex == CardThumbnailLoader.DEFAULT_TEXTURE:
												return null
								view._art_loaded += 1
								return tex

## REBUILD (T1): the NON-BLOCKING face ensure - binds the art when it
## is already decoded, keeps the themed cover otherwise (the
## swap-on-arrival path completes it). The flight paths use this;
## the blocking variant stays the ESSENTIAL-REVEAL path's (T1).
func _ensure_face_noblock(cview: DuelCardView) -> void:
								if cview.code == 0:
												return
								if cview.face_texture != null:
												return
								var tex := _ready_face_texture(cview.code)
								if tex != null:
												cview.set_face_texture(tex)
												view._art_loaded += 1
								else:
												CardThumbnailLoader.request_preload(cview.code)

## Requests the (downscaled) card art for a view whose face may be seen.
## ROUND 44: this uses the BLOCKING fetch - the art (or the cover when
## the file is missing / fails to decode) is applied BEFORE the card
## mesh enters the scene or starts its transition, so a summoned /
## moved / drawn card never pops its texture in mid-animation (the
## user's "mesh added to scene before loading textures of cards,
## should first load the texture first ... before apply card
## transitions and entering the scene").
func _ensure_face(cview: DuelCardView) -> void:
								if cview.code == 0:
																return
								if cview.face_texture != null:
																return
								if view._face_requested.has(cview.code):
																return
								view._face_requested[cview.code] = true
								var tex := CardThumbnailLoader.get_texture_small_blocking(cview.code)
								if tex != CardThumbnailLoader.DEFAULT_TEXTURE:
																cview.set_face_texture(tex)
																view._face_requested.erase(cview.code)
																view._art_loaded += 1
								else:
																view._art_missing += 1


## Prefetch (downscaled) art for everything that can be seen or is
## about to be revealed: the viewed side's hand, both extra decks and
## the next few cards on top of each deck (the client's shuffle mirror
## knows the true order, so the next draws are warm before they land).
func _prefetch_visible_faces() -> void:
								for p in 2:
																for card in view.state.zones[p][C.LOCATION_HAND]:
																								if card == null:
																																continue
																								if _face_visible(card, C.LOCATION_HAND):
																																var hv: DuelCardView = view._views.get(card, null)
																																if hv != null:
																																								_ensure_face(hv)
																# field cards the viewer can see rendered face-up (set cards
																# stay cover-rendered - the hover PREVIEW panel reads the
																# card database, not the 3D texture, so no art is needed)
																for loc in [C.LOCATION_MZONE, C.LOCATION_SZONE]:
																								for card in view.state.zones[p][loc]:
																																if card == null:
																																								continue
																																if _face_visible(card, loc):
																																								var fv: DuelCardView = view._views.get(card, null)
																																								if fv != null:
																																																_ensure_face(fv)
																for card in view.state.zones[p][C.LOCATION_EXTRA]:
																								if card == null:
																																continue
																								var ev: DuelCardView = view._views.get(card, null)
																								if ev != null:
																																_ensure_face(ev)
																var deck: Array = view.state.zones[p][C.LOCATION_DECK]
																for i in mini(3, deck.size()):
																								var top: DuelState.Card = deck[deck.size() - 1 - i] as DuelState.Card
																								if top != null:
																																CardThumbnailLoader.get_texture_small(top.code)
