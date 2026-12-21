# ROUND 62/64 verification probe - the COVERED takeoff + the IN-TWEEN
# flip, checked against the LIVE duel scene.
#
# The owner's reports this probe guards:
#   round 62: "card drawing animation looks like faceup the drawn card
#   to the other player before rotated to current player.. that is
#   wrong!!!"  -> the covered twin is ONE orientation for BOTH sides
#   (the round-61 bug applied the PI flip to the perspective side only,
#   leaving the other side's covered rest as the RAW camera basis - the
#   face-up billboard).
#   round 64: "should be flipping of a drawn card finished in the tween
#   before it reachs the right side edge of the hand cards container"
#   -> the turnover no longer plays as a separate IN-PLACE flip AFTER
#   the card lands in the hand: it rides the deal's OWN rotation slerp
#   and completes strictly BEFORE the card's horizontal path crosses
#   the hand container's entering edge. The card flips over out on the
#   open board and glides the rest of the road in its final orientation.
#
# Checks:
#   1. THE COVERED TWIN IS ONE ORIENTATION: _hand_covered_rotation is
#      the camera billboard turned PI for BOTH sides - identical for
#      side 0 and side 1, equal to the FAR row's rest (whose basis
#      already carries the PI flip), and the exact opposite of the
#      perspective row's face-up rest.
#   2. THE OTHER PLAYER'S DRAW TURNS INSIDE THE TWEEN, HIDDEN: the
#      render face never turns on; through the flight the cover stays
#      square to the viewer; the turn onto the row's covered rest
#      finishes BEFORE the card crosses the container's entering edge
#      (sampled live at the crossing); the flight's completion pose IS
#      the covered rest; NOTHING rotates the card afterwards (no
#      post-landing settle - the flip is finished in the tween).
#   3. THE OWN DRAW REVEALS INSIDE THE TWEEN: the takeoff is covered
#      (the deck's flat pose, art at the table), the reveal is part of
#      the flight itself (the render face rides the fold, the art turns
#      toward the CURRENT viewer only - never across the table), the
#      turn finishes before the container's edge (sampled live at the
#      crossing), and the landing pose is the row's face-up rest with
#      NOTHING rotating after it - never a late in-place flip.
#   godot --headless --path . res://tests/r62_covered_draw_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var sample := 0.05


func _ready() -> void:
        print("[r62] probe ready")
        seed(20251213)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R64Check",
                        "deck_name": "TestDeck",
                        "deck_path": ProjectSettings.globalize_path("res://deck/TestDeck.ydk"),
                        "mode": "single",
                        "format": "GOAT",
                        "lp": 8000,
                        "hand": 5,
                        "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        if view == null:
                print("[r62] FAIL: no view")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _wait_hand_rest()
        _check_covered_twin_identity()
        await _check_other_player_flip_inside_tween()
        await _check_own_draw_flip_inside_tween()
        print("r62 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r62] FAIL - ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        var ok: bool = got == want
        if typeof(got) == typeof(1.0) and typeof(want) == typeof(1.0):
                ok = absf(got - want) < 0.25
        print("[r62] ", "ok  " if ok else "FAIL", " - ", what, " (got ", got, ")")
        if not ok:
                failures.append(what)


## Waits until no hand card of either side is animating (wall-clock cap).
func _wait_hand_rest() -> void:
        var waited := 0.0
        while waited < 6.0:
                var any_anim := false
                for p in 2:
                        for card in (view.state.zones[p][C.LOCATION_HAND] as Array):
                                        var v: DuelCardView = view._views.get(card, null)
                                        if v != null and v.is_animating():
                                                        any_anim = true
                                                        break
                        if any_anim:
                                break
                if not any_anim:
                        break
                await get_tree().process_frame
                waited += get_process_delta_time()
        await get_tree().create_timer(0.15).timeout


## Waits until the paced event timeline is DRAINED and stable.
func _wait_timeline_drained() -> void:
        var stable := 0.0
        var waited := 0.0
        while waited < 30.0 and stable < 1.2:
                if scene._event_queue.is_empty() and not scene._timeline_active:
                                stable += get_process_delta_time()
                else:
                                stable = 0.0
                await get_tree().process_frame
                waited += get_process_delta_time()
        await _wait_hand_rest()


## The card front's world normal (local +Z through the view transform).
func _front_normal(cv: DuelCardView) -> Vector3:
        if cv == null or not is_instance_valid(cv):
                return Vector3.ZERO
        return cv.global_transform.basis.z.normalized()


## The unit direction from a hand row / card toward the camera.
func _to_camera(from: Vector3) -> Vector3:
        if view.camera == null:
                return Vector3(0, 0, 1)
        var d := view.camera.global_position - from
        if d.length_squared() < 0.0001:
                return Vector3(0, 0, 1)
        return d.normalized()


## Quaternion angular distance between two euler poses (radians).
func _pose_angle(a: Vector3, b: Vector3) -> float:
        return Quaternion.from_euler(a).angle_to(Quaternion.from_euler(b))


## ROUND 64: the hand container's ENTERING edge x for side p - the row's
## CURRENT SOLVED extent on the side the deck sits (the near row grows
## along world +X with its deck at +COL_EDGE; the far row along world -X
## with its deck at -COL_EDGE). This mirrors hand_animator._arrival_flip_span's
## own edge (layout extent, then the live budget, then the mat bound).
func _entering_edge_x(p: int) -> float:
        var row: HBox3D = view._hand_rows[p]
        var bound: float = view.HAND_ROW_MAX_W * 0.5
        if row != null:
                if row.max_width > 0.0:
                        bound = row.max_width * 0.5
                var laid: float = row.layout_width() * 0.5
                if laid > 0.0:
                        bound = laid
        var row_x: float = row.position.x if row != null else 0.0
        return row_x + (bound if p == 0 else -bound)


## 1. THE COVERED TWIN: one backs-to-the-viewer orientation for BOTH
## sides, equal to the far row's rest and opposite the perspective
## row's face-up rest. With the round-61 bug, covered(1) was the raw
## camera basis - the same as covered(0)'s FACE-UP rest, i.e. the
## exact opposite of covered(0) - so the angle checks below fail on
## the old code.
func _check_covered_twin_identity() -> void:
        var row0: HBox3D = view._hand_rows[0]
        var row1: HBox3D = view._hand_rows[1]
        if row0 == null or row1 == null or view.camera == null:
                        _eq("twin: rows + camera present", true, false)
                        return
        var cov0 := view.hand_anim._hand_covered_rotation(0)
        var cov1 := view.hand_anim._hand_covered_rotation(1)
        var rest0 := view._hand_row_rotation(0, row0)
        var rest1 := view._hand_row_rotation(1, row1)
        _eq("twin: covered(0) == covered(1) - the SAME backs-to-viewer pose",
                        _pose_angle(cov0, cov1) < 0.02, true)
        _eq("twin: covered(1) == the FAR row's rest (its basis carries the PI flip)",
                        _pose_angle(cov1, rest1) < 0.02, true)
        _eq("twin: covered(0) == the FAR row's rest too (the covered twin)",
                        _pose_angle(cov0, rest1) < 0.02, true)
        _eq("twin: covered(0) is the perspective row's rest turned OVER (~PI away)",
                        _pose_angle(cov0, rest0) > 3.0, true)
        # the front the viewer would see: the covered twin's art side
        # points AWAY from the camera; the near row's rest points AT it
        var cov_front := Basis.from_euler(cov1).z.normalized()
        var rest_front := Basis.from_euler(rest0).z.normalized()
        var to_cam := _to_camera(row1.position)
        _eq("twin: the covered twin's FRONT faces AWAY from the viewer",
                        cov_front.dot(to_cam) < -0.5, true)
        _eq("twin: the perspective row's rest FRONT faces the viewer",
                        rest_front.dot(_to_camera(row0.position)) > 0.5, true)
        # with the round-61 bug covered(1) was exactly the raw camera
        # billboard (angle 0 to the perspective rest)
        _eq("twin: covered(1) is NOT the raw camera billboard (the old bug)",
                        _pose_angle(cov1, rest0) > 3.0, true)


## 2. THE OTHER PLAYER'S DRAW (ROUND 64): the turnover rides the deal's
## own tween. The render face stays hidden end to end (hidden
## information), the COVER quad stays square to the viewer through the
## whole turn, and the turn onto the row's covered rest completes
## BEFORE the card's path crosses the container's entering edge -
## sampled live at the crossing - so the flight's completion pose IS
## the covered rest and NOTHING rotates the card after the landing
## (the old pipeline landed flat, then settled in place - retired).
func _check_other_player_flip_inside_tween() -> void:
        var state = scene.driver.state
        var far := 1 - view.perspective
        var hand_f: Array = state.zones[far][C.LOCATION_HAND]
        var deck_f: Array = state.zones[far][C.LOCATION_DECK]
        if deck_f.is_empty():
                        _eq("far draw: enough cards", true, false)
                        return
        var card = deck_f.pop_back()
        card.con = far
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand_f.size()
        hand_f.append(card)
        state.note_hand_arrival(far, card)
        var ev := {"id": C.MSG_DRAW, "player": far,
                        "cards": [{"code": card.code, "pos": card.pos}],
                        "_cards": [card]}
        view._pending_hand_cards.erase(card)
        view.set_pending_hand_cards(view._pending_hand_cards)
        # ROUND 65: the projection owns the presented list now - present the
        # card the way the controller's stage 3 would, or the deal skips it
        scene.hand_presented.note_arrival(int(ev["player"]), card)
        # the fold's plumbing BEFORE the flight: this is a FOLDED arrival
        view.animate_draw(ev)
        var cv0: DuelCardView = view._views.get(card, null)
        _eq("far draw: the deal is a FOLDED arrival (the turn rides the tween)",
                        cv0 != null and is_instance_valid(cv0) and cv0.flight_turn_folded, true)
        var cov := view.hand_anim._hand_covered_rotation(far)
        # ROUND 70: the drawn card lands at the row's APPEND slot (the last
        # index) - the joining edge is the ARRIVAL SLOT's approach, not the
        # row's solved-extent edge (the row re-solves only at the post-confirm
        # settle; the r69 extent-edge sample can no longer see the crossing)
        var cv_t0: DuelCardView = view._views.get(card, null)
        var edge_x: float = cv_t0.tween_target().x if cv_t0 != null and is_instance_valid(cv_t0) \
                        else _entering_edge_x(far)
        # MID-FLIGHT sampling: the hidden render face (flight-long), the
        # cover square to the viewer through the turn, and the pose AT THE
        # EDGE CROSSING - the turn must already be COMPLETE when the card
        # first reaches the container's entering edge
        var face_hidden := true
        var min_cover_cam := 2.0
        var crossing_pose := -1.0
        var crossed := false
        var saw_turn := false
        var waited := 0.0
        var cv: DuelCardView = view._views.get(card, null)
        while waited < 3.5:
                        cv = view._views.get(card, null)
                        if cv != null and is_instance_valid(cv):
                                        if cv._front_up:
                                                        face_hidden = false
                                        var to_cam := _to_camera(cv.global_position)
                                        min_cover_cam = minf(min_cover_cam,
                                                        -_front_normal(cv).dot(to_cam))
                                        if _pose_angle(cv.rotation, cov) > 0.05:
                                                        saw_turn = true
                                        # the crossing sample: the card's x first reaches the
                                        # entering edge (moving toward the row) - at that
                                        # moment the turn must ALREADY be finished
                                        if not crossed and far == 1 and cv.position.x >= edge_x - 0.12:
                                                        crossed = true
                                                        crossing_pose = _pose_angle(cv.rotation, cov)
                                        if not crossed and far == 0 and cv.position.x <= edge_x + 0.12:
                                                        crossed = true
                                                        crossing_pose = _pose_angle(cv.rotation, cov)
                                        if not cv.is_animating():
                                                        break
                        await get_tree().create_timer(sample).timeout
                        waited += sample
        _eq("far draw: the render face stayed hidden through the whole turn",
                        face_hidden, true)
        _eq("far draw: the COVER faced the viewer through the whole turn"
                        + " (min cover.camera %.3f)" % min_cover_cam,
                        min_cover_cam > 0.5, true)
        _eq("far draw: the card TURNED during the flight (the tween carried it)",
                        saw_turn, true)
        _eq("far draw: the path CROSSED the container's entering edge",
                        crossed, true)
        _eq("far draw: the turn was FINISHED at the edge crossing"
                        + " (pose %.3f rad from the covered rest)" % crossing_pose,
                        crossed and crossing_pose >= 0.0 and crossing_pose < 0.06, true)
        _eq("far draw: the flight ENDED at the row's covered rest"
                        + " (never the flat landing + a post-landing settle)",
                        cv != null and _pose_angle(cv.rotation, cov) < 0.02, true)
        _eq("far draw: the covered rest IS the row's resting rotation",
                        _pose_angle(cov, view._hand_row_rotation(far, view._hand_rows[far])) < 0.02, true)
        # POST-FLIGHT stability: the fold owes NO second turn - nothing
        # may rotate the card now (the old pipeline's in-place settle is
        # exactly the rotation this churn check catches)
        var anchor := cv.rotation if cv != null else Vector3.ZERO
        var churn := 0.0
        for _i in 12:
                        await get_tree().create_timer(sample).timeout
                        cv = view._views.get(card, null)
                        if cv == null or not is_instance_valid(cv):
                                        break
                        churn = maxf(churn, _pose_angle(cv.rotation, anchor))
        _eq("far draw: NOTHING rotated the card after the flight (no post-landing flip)",
                        churn < 0.02, true)
        _eq("far draw: the fold flag was consumed at the landing",
                        cv == null or not is_instance_valid(cv) or not cv.flight_turn_folded, true)
        # cleanup: back to the deck
        hand_f.erase(card)
        deck_f.append(card)
        card.loc = C.LOCATION_DECK
        card.seq = deck_f.size() - 1
        var cv2: DuelCardView = view._views.get(card, null)
        if cv2 != null and is_instance_valid(cv2):
                        cv2.queue_free()
                        view._views.erase(card)
        view.sync_from_events([])
        await get_tree().create_timer(0.35).timeout


## 3. THE OWN DRAW (ROUND 64): the reveal is part of the ONE travel
## tween. The takeoff is the deck's flat face-down pose (the art at
## the table - at nobody, never across the table at the other player),
## the folded slerp turns the card over toward the CURRENT viewer and
## finishes BEFORE the card reaches the container's entering edge
## (sampled live at the crossing), the flight ends at the row's face-up
## rest with the render face on, and NOTHING rotates after - never the
## old post-landing in-place flip.
func _check_own_draw_flip_inside_tween() -> void:
        var state = scene.driver.state
        var near := view.perspective
        var hand_n: Array = state.zones[near][C.LOCATION_HAND]
        var deck_n: Array = state.zones[near][C.LOCATION_DECK]
        if deck_n.is_empty():
                        _eq("own draw: enough cards", true, false)
                        return
        var card = deck_n.pop_back()
        card.con = near
        card.loc = C.LOCATION_HAND
        card.pos = C.POS_FACEUP_ATTACK
        card.seq = hand_n.size()
        hand_n.append(card)
        state.note_hand_arrival(near, card)
        var ev := {"id": C.MSG_DRAW, "player": near,
                        "cards": [{"code": card.code, "pos": card.pos}],
                        "_cards": [card]}
        view._pending_hand_cards.erase(card)
        view.set_pending_hand_cards(view._pending_hand_cards)
        # ROUND 65: the projection owns the presented list now - present the
        # card the way the controller's stage 3 would, or the deal skips it
        scene.hand_presented.note_arrival(int(ev["player"]), card)
        view.animate_draw(ev)
        var cv0: DuelCardView = view._views.get(card, null)
        _eq("own draw: the deal is a FOLDED arrival (the reveal rides the tween)",
                        cv0 != null and is_instance_valid(cv0) and cv0.flight_turn_folded, true)
        # MID-FLIGHT sampling: an EARLY covered read (the flat takeoff),
        # the render face ON during the flight (the fold's own reveal),
        # the art never pointing ACROSS the table, and the pose AT THE
        # EDGE CROSSING - the reveal must already be COMPLETE there
        var rest := view._hand_rest_rotation(near)
        var edge_x := _entering_edge_x(near)
        var far_dir := Vector3(0.0, 0.0, -1.0) if near == 0 else Vector3(0.0, 0.0, 1.0)
        var saw_covered := false
        var face_on_in_flight := false
        var max_art_far := -2.0
        var crossing_pose := -1.0
        var crossed := false
        var waited := 0.0
        var cv: DuelCardView = null
        while waited < 3.5:
                        cv = view._views.get(card, null)
                        if cv != null and is_instance_valid(cv) and cv.is_animating():
                                        var to_cam := _to_camera(cv.global_position)
                                        if _front_normal(cv).dot(to_cam) < -0.3:
                                                        saw_covered = true
                                        if cv._front_up:
                                                        face_on_in_flight = true
                                        max_art_far = maxf(max_art_far,
                                                        _front_normal(cv).dot(far_dir))
                                        if not crossed and near == 0 and cv.position.x <= edge_x + 0.12:
                                                        crossed = true
                                                        crossing_pose = _pose_angle(cv.rotation, rest)
                                        if not crossed and near == 1 and cv.position.x >= edge_x - 0.12:
                                                        crossed = true
                                                        crossing_pose = _pose_angle(cv.rotation, rest)
                        else:
                                        break
                        await get_tree().create_timer(sample).timeout
                        waited += sample
        _eq("own draw: the takeoff read COVERED (the deck's flat pose, art at the table)",
                        saw_covered, true)
        _eq("own draw: the reveal was ON during the flight (the flip rides the tween)",
                        face_on_in_flight, true)
        _eq("own draw: the art NEVER pointed across the table (max %.3f)" % max_art_far,
                        max_art_far < 0.1, true)
        _eq("own draw: the path CROSSED the container's entering edge",
                        crossed, true)
        _eq("own draw: the reveal was FINISHED at the edge crossing"
                        + " (pose %.3f rad from the row rest)" % crossing_pose,
                        crossed and crossing_pose >= 0.0 and crossing_pose < 0.06, true)
        # AFTER the flight: face-up toward the viewer at the row's rest
        var rested := 0.0
        while waited < 6.0:
                        cv = view._views.get(card, null)
                        if cv != null and is_instance_valid(cv) and not cv.is_animating():
                                        rested += sample
                                        if rested >= 0.15:
                                                        break
                        await get_tree().create_timer(sample).timeout
                        waited += sample
        var to_cam2 := _to_camera(cv.global_position) if cv != null else Vector3.ZERO
        _eq("own draw: the card is face-up after the flight",
                        cv != null and cv._front_up, true)
        var face_dot := _front_normal(cv).dot(to_cam2) if cv != null else 0.0
        _eq("own draw: the face points at the viewer after the in-tween flip"
                        + " (dot %.3f)" % face_dot,
                        cv != null and face_dot > 0.86, true)
        _eq("own draw: the flight ENDED at the row's FACE-UP rest",
                        cv != null and _pose_angle(cv.rotation,
                                        view._hand_rest_rotation(near)) < 0.02, true)
        # POST-FLIGHT stability: the old pipeline's post-landing reveal
        # flip is exactly the rotation this churn check catches - the
        # round-64 fold must leave NOTHING to rotate
        var anchor := cv.rotation if cv != null else Vector3.ZERO
        var churn := 0.0
        for _i in 12:
                        await get_tree().create_timer(sample).timeout
                        cv = view._views.get(card, null)
                        if cv == null or not is_instance_valid(cv):
                                        break
                        churn = maxf(churn, _pose_angle(cv.rotation, anchor))
        _eq("own draw: NOTHING rotated the card after the flight (no post-landing flip)",
                        churn < 0.02, true)
        _eq("own draw: the fold flag was consumed at the landing",
                        cv == null or not is_instance_valid(cv) or not cv.flight_turn_folded, true)
        # cleanup: back to the deck
        hand_n.erase(card)
        deck_n.append(card)
        card.loc = C.LOCATION_DECK
        card.seq = deck_n.size() - 1
        var cv2: DuelCardView = view._views.get(card, null)
        if cv2 != null and is_instance_valid(cv2):
                        cv2.queue_free()
                        view._views.erase(card)
        view.sync_from_events([])
        await get_tree().create_timer(0.35).timeout
