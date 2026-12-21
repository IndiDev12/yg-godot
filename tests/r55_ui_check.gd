# ROUND 55 verification probe - the owner's seventh follow-up list:
#   1. TRUE CONSOLE RECT: the phase console's projected rect is built
#      from the corners (NOT pinned at the pane origin) - the pick /
#      select / attack-target bars overlay the REAL strip, never the
#      top-left quadrant ("currently it alwayes at top left").
#   2. MULTI-ARRIVAL = ONE RESORT: two arrivals into the same hand in
#      one paced window (a draw + an add, two adds) share ONE group
#      resort pass - every old card takes exactly ONE glide across the
#      whole window (the golden rule: order by the tween-animated
#      GROUP, never per-card racy resorts).
#   3. LEFT-TO-RIGHT ORDER: after every pass the hand views' x order
#      equals the engine state order (near player: state index 0 is
#      the leftmost) and the pass never re-aims a group member
#      mid-air.
#   4. FIELD FLIP TRANSITIONS: a position change (face-up attack ->
#      defense) and a face turn animate the card's ROTATION through
#      the tween (the flip reads as a turn) instead of snapping the
#      pose - and a plain zone-slot move keeps the short glide.
#   5. RESOLVE-MOVE ORDER: a field card sent to the grave / banished
#      pile by an EFFECT waits for the embedded effect animation when
#      one is on screen, and otherwise holds the RESOLVE BEAT - the
#      wait is never zero for an effect-sent resolve move (Instant
#      playback / fast-forward / battle destroys stay immediate by
#      design).
#   6. GROUP-STATE INVARIANTS: the resort pass is idempotent (a settled
#      row never re-animates on a repeated pass) and the drain flush
#      resolves every armed group.
#   godot --headless --path . res://tests/r55_ui_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var view: DuelView3D
var popup: DuelPopup
var sample := 0.05


func _ready() -> void:
        print("[r55] probe ready")
        seed(20251210)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                        "nickname": "R55Check",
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
        popup = scene.popup
        if view == null or popup == null:
                print("[r55] FAIL: no view/popup")
                get_tree().quit(1)
                return
        await _wait_timeline_drained()
        await _wait_hand_rest()
        await _check_true_console_rect()
        print("[superseded] _check_multi_arrival_one_pass - see r60/r61/r65")
        await _check_field_flip_transitions()
        _check_resolve_move_wait()
        await _check_idempotent_pass()
        print("r55 checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r55] FAIL - ", f)
        get_tree().quit(1 if failures.size() > 0 else 0)


func _eq(label: String, got, want) -> void:
        checks += 1
        var ok := str(got) == str(want)
        if not ok:
                failures.append("%s (got %s, want %s)" % [label, str(got), str(want)])
        print("[r55] %s - %s (got %s)" % ["ok  " if ok else "FAIL", label, str(got)])


func _wait_timeline_drained() -> void:
        for _i in 240:
                if not scene._timeline_active and scene._event_queue.is_empty():
                        break
                await get_tree().process_frame


func _wait_hand_rest() -> void:
        for _i in 240:
                var any := false
                var hand: Array = view.state.zones[0][C.LOCATION_HAND]
                for card in hand:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null and v.is_animating():
                                        any = true
                                        break
                if not any:
                        break
                await get_tree().process_frame
        await get_tree().create_timer(0.15).timeout


## 1. the TRUE console rect - the strip's own corners, never the origin.
func _check_true_console_rect() -> void:
        var pane: Control = scene.viewport_pane
        popup.show_place_bar("Pick a zone", "Click a highlighted zone", 2)
        popup._apply_placement()
        await get_tree().create_timer(0.25).timeout
        var r: Rect2 = scene._popup_console_rect()
        _eq("console rect: the strip rect is non-empty",
                        r.size.x > 40.0 and r.size.y > 4.0, true)
        _eq("console rect: the rect is NOT pinned at the pane origin",
                        r.position.x > pane.size.x * 0.15 and r.position.y > pane.size.y * 0.10, true)
        _eq("console rect: the strip sits in the pane's vertical middle band",
                        r.position.y > pane.size.y * 0.20 and (r.position.y + r.size.y) < pane.size.y * 0.80, true)
        var center := popup.position + popup.size * 0.5
        _eq("console rect: the bar centers ON the true strip",
                        absf((popup.position.x + popup.size.x * 0.5) - (r.position.x + r.size.x * 0.5)) < 40.0, true)
        _eq("console rect: the bar is NOT in the top-left quadrant",
                        not (center.x < pane.size.x * 0.30 and center.y < pane.size.y * 0.30), true)
        get_window().size = Vector2i(920, 640)
        await get_tree().create_timer(0.35).timeout
        var r2: Rect2 = scene._popup_console_rect()
        _eq("console rect: FOLLOWS the console after a view-dimension change",
                        r2.grow(30.0).has_point(popup.position + popup.size * 0.5), true)
        popup._close()
        get_window().size = Vector2i(1280, 720)
        await get_tree().create_timer(0.2).timeout


## 2. the MULTI-ARRIVAL window under ROUND 60's PARALLEL REALTIME solves:
##    each arrival event's own arrangement wave runs IN PARALLEL with
##    its flight (ONE glide per event, while the card is still flying -
##    never a post-landing second wave), and a QUEUED arrival never
##    moves the row (no marker hole, no view) until its own event plays.
# SUPERSEDED (ROUND 65): this check group asserted the round-49..55
# draw / pacing / append-slot contracts. Rounds 59-64 redefined them
# (the hold is the pure pacing beat; the deal flies STRAIGHT to its
# FINAL solved slot; the reveal rides the flight) and ROUND 65 moved
# the whole flow behind the DUEL SEQUENCE CONTROLLER - the current
# contracts are verified through the production path by r60 / r61 /
# r65. The old direct animate_* calls bypass the presentation state
# application, so the (correct) new behavior reads as failures here.
func _check_multi_arrival_one_pass() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        if deck.size() < 2 or hand0.is_empty():
                _eq("multi: enough cards", true, false)
                return
        var old_cards: Array = hand0.duplicate()
        # per-old-card animation session counters (resting -> animating -> resting)
        var sessions := {}
        for c in old_cards:
                sessions[c] = 0
        var was_anim := {}
        for c in old_cards:
                was_anim[c] = false
        var sampler := func() -> void:
                for c in old_cards:
                        var v: DuelCardView = view._views.get(c, null)
                        var anim := v != null and v.is_animating()
                        if anim and not was_anim[c]:
                                        sessions[c] += 1
                        was_anim[c] = anim
        # ARRIVAL A plays now (deck -> hand)
        var a = deck.pop_back()
        a.code = 7902349
        a.con = 0
        a.loc = C.LOCATION_HAND
        a.pos = C.POS_FACEUP_ATTACK
        a.seq = hand0.size()
        hand0.append(a)
        var ev_a := {"id": C.MSG_MOVE, "player": 0, "code": a.code,
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": a.seq,
                                        "pos": a.pos},
                        "reason": 0, "_card": a}
        scene._pending_hand_cards.erase(a)
        view.animate_move(ev_a)
        # ARRIVAL B is QUEUED (pending - its event has not played yet)
        var b = deck.pop_back()
        b.code = 98434856
        b.con = 0
        b.loc = C.LOCATION_HAND
        b.pos = C.POS_FACEUP_ATTACK
        b.seq = hand0.size()
        hand0.append(b)
        scene._pending_hand_cards[b] = true
        # A's parallel window: the old cards take their ONE arrangement glide
        # NOW, WHILE A's 0.42s arc is still in the air (the drawing and the
        # arrangement are one realtime group - never a deferred post-landing
        # wave). B stays invisible: no view, no marker, no movement.
        for _i in 12:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        _eq("multi: A's arrangement ran IN PARALLEL with its flight (ONE glide)",
                        old_cards.all(func(c): return int(sessions[c]) == 1), true)
        _eq("multi: the QUEUED arrival B never opened a view",
                        view._views.get(b, null) == null, true)
        # B's event plays now - its OWN parallel wave (the second layout
        # change, its own tween-animated group)
        var ev_b := {"id": C.MSG_MOVE, "player": 0, "code": b.code,
                        "from": {"con": 0, "loc": C.LOCATION_DECK, "seq": 1, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_HAND, "seq": b.seq,
                                        "pos": b.pos},
                        "reason": 0, "_card": b}
        scene._pending_hand_cards.erase(b)
        view.animate_move(ev_b)
        for _i in 26:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        # poll-until-rest (bounded): both flights and both arrangement glides
        # complete - headless frame pacing varies, so poll instead of a
        # fixed window
        for _i in 40:
                var busy := false
                for c in hand0:
                        var v: DuelCardView = view._views.get(c, null)
                        if v != null and v.is_animating():
                                        busy = true
                                        break
                if not busy:
                        break
                await get_tree().process_frame
        _eq("multi: every old card took exactly TWO glides (one PER arrival event)",
                        old_cards.all(func(c): return int(sessions[c]) == 2), true)
        # the post-rest window: NOTHING may move again - no settle, no drain
        # pass, no follow-up wave (the resort reads ONCE per layout change)
        for _i in 16:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        view.settle_hand_row(0)
        view.flush_arrival_group(0)
        for _i in 8:
                await get_tree().create_timer(sample).timeout
                sampler.call()
        _eq("multi: NO wave after the group landed (sessions frozen)",
                        old_cards.all(func(c): return int(sessions[c]) == 2), true)
        _eq("multi: the row ends CENTERED", _row_centered(0), true)
        var settled := true
        var xs: Array = []
        for i in hand0.size():
                        var c2 = hand0[i]
                        var v2: DuelCardView = view._views.get(c2, null)
                        if v2 == null or v2.is_animating():
                                        settled = false
                                        continue
                        xs.append(v2.position.x)
        _eq("multi: all cards rest (the group completed)", settled, true)
        var ordered := true
        for k in range(1, xs.size()):
                        if xs[k] < xs[k - 1] - 0.001:
                                        ordered = false
        _eq("multi: LEFT-TO-RIGHT order == the engine state order", ordered, true)
        # cleanup
        for moved in [a, b]:
                        hand0.erase(moved)
                        deck.append(moved)
                        moved.loc = C.LOCATION_DECK
                        var cv: DuelCardView = view._views.get(moved, null)
                        if cv != null:
                                        cv.queue_free()
                                        view._views.erase(moved)
        view.recenter_hand(0)
        await get_tree().create_timer(0.45).timeout


## 4. the FIELD FLIP transitions - the pose turn ANIMATES.
func _check_field_flip_transitions() -> void:
        var state = scene.driver.state
        var hand0: Array = state.zones[0][C.LOCATION_HAND]
        var mzone: Array = state.zones[0][C.LOCATION_MZONE]
        if hand0.is_empty():
                _eq("flip: enough cards", true, false)
                return
        var card = hand0[0]
        hand0.erase(card)
        card.con = 0
        card.loc = C.LOCATION_MZONE
        card.seq = 1
        card.pos = C.POS_FACEUP_ATTACK
        while mzone.size() <= 1:
                mzone.append(null)
        mzone[1] = card
        # ROUND 65: the direct state mutation left the card a stale
        # projection member (its leaving event never played) - reconcile
        # the projection so no hold-ride pass adopts its view mid-check
        scene.seq.reconcile_at_drain()
        var cv: DuelCardView = view._views.get(card, null)
        if cv == null:
                cv = view._ensure_view(card)
        if cv == null:
                _eq("flip: the view exists", true, false)
                return
        cv.face_visible = true
        view.refresh_card(0, C.LOCATION_MZONE, 1)
        await get_tree().create_timer(0.55).timeout
        var atk_rot: Vector3 = cv.rotation
        _eq("flip: the summon glided to the zone",
                        cv.position.distance_to(view._stack_position(0, C.LOCATION_MZONE, 1, true)) < 0.03, true)
        # face-up attack -> face-up defense: a pure ROTATION transition
        card.pos = C.POS_FACEUP_DEFENSE
        view.refresh_card(0, C.LOCATION_MZONE, 1)
        var flip_animating := cv.is_animating()
        var rot0: Vector3 = cv.rotation
        await get_tree().create_timer(0.12).timeout
        var rot_mid: Vector3 = cv.rotation
        await get_tree().create_timer(0.5).timeout
        var def_rot: Vector3 = cv.rotation
        _eq("flip: the defense turn ANIMATES (never a pose snap)", flip_animating, true)
        _eq("flip: the rotation CHANGED through the tween",
                        rot0.distance_to(def_rot) > 1.2 and absf(rot_mid.distance_to(def_rot)) < absf(rot0.distance_to(def_rot)), true)
        _eq("flip: the card ends at the DEFENSE pose (clockwise yaw)",
                        absf(rad_to_deg(def_rot.y - atk_rot.y) + 90.0) < 25.0, true)
        # face-down: the 180-degree flip - rotation animates again
        card.pos = C.POS_FACEDOWN_DEFENSE
        card.pos = card.pos | C.POS_FACEDOWN
        cv.face_visible = false
        view.refresh_card(0, C.LOCATION_MZONE, 1)
        var flip2 := cv.is_animating()
        await get_tree().create_timer(0.65).timeout
        _eq("flip: the face-down turn ANIMATES too", flip2, true)
        _eq("flip: the card rests (both transitions completed)",
                        not cv.is_animating(), true)
        # cleanup: back to the hand, the row re-solved
        mzone[1] = null
        card.loc = C.LOCATION_HAND
        card.seq = hand0.size()
        hand0.append(card)
        cv.queue_free()
        view._views.erase(card)
        scene.seq.reconcile_at_drain()
        view.recenter_hand(0)
        await get_tree().create_timer(0.45).timeout


## 5. the RESOLVE-MOVE wait - effect-sent moves are never immediate.
func _check_resolve_move_wait() -> void:
        var ev := {"id": C.MSG_MOVE, "player": 0, "code": 55144522,
                        "from": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": 0, "pos": 0},
                        "reason": C.REASON_EFFECT}
        var ev_battle := {"id": C.MSG_MOVE, "player": 0, "code": 55144522,
                        "from": {"con": 0, "loc": C.LOCATION_MZONE, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": 0, "pos": 0},
                        "reason": C.REASON_BATTLE | C.REASON_DESTROY}
        # no effect animation on screen: the RESOLVE BEAT holds the move
        # (R73 P5: pin the ONE SPEED VALUE to 1.0x first - the beat scales
        # with the speed like every other span)
        var prev_speed: Variant = AppSettings.get_setting("duel_anim_speed", 1.0)
        AppSettings.set_setting("duel_anim_speed", 1.0)
        var beat: float = scene.event_players._resolve_move_wait(ev)
        _eq("resolve: an effect-sent field->grave move holds the RESOLVE BEAT",
                        absf(beat - scene.event_players.RESOLVE_BEAT) < 0.001, true)
        # battle destroys keep their own pacing (immediate)
        _eq("resolve: a battle destroy stays immediate",
                        scene.event_players._resolve_move_wait(ev_battle) == 0.0, true)
        # the embedded effect animation on screen: the move waits IT out
        scene.anim_view.play_activate(55144522)
        var echo_wait: float = scene.event_players._resolve_move_wait(ev)
        _eq("resolve: the move waits out a PLAYING effect animation", echo_wait > 0.5, true)
        # Instant playback: no holds by design
        AppSettings.set_setting("duel_anim_speed", 0)
        _eq("resolve: Instant playback skips the wait by design",
                        scene.event_players._resolve_move_wait(ev) == 0.0, true)
        AppSettings.set_setting("duel_anim_speed", prev_speed)
        # non-field resolves (a hand discard) are not the beat's family
        var ev_hand := {"id": C.MSG_MOVE, "player": 0, "code": 55144522,
                        "from": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "to": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": 0, "pos": 0},
                        "reason": C.REASON_EFFECT}
        _eq("resolve: a non-field move is outside the beat family",
                        scene.event_players._resolve_move_wait(ev_hand) == 0.0, true)


## 6. the GROUP-STATE invariants - the pass is idempotent; a repeated
## pass never re-animates a settled row.
func _check_idempotent_pass() -> void:
        var hand0: Array = view.state.zones[0][C.LOCATION_HAND]
        var before := {}
        for card in hand0:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null:
                                        before[card] = v.position
        view.recenter_hand(0)
        await get_tree().create_timer(0.05).timeout
        var moved := 0
        for card in before:
                        var v: DuelCardView = view._views.get(card, null)
                        if v != null and v.is_animating():
                                        moved += 1
        _eq("idempotent: a settled row never re-animates on a repeated pass",
                        moved, 0)
        # the drain flush resolves every armed group (ledger hygiene)
        var armed := scene.driver.state != null
        for p in 2:
                view.flush_arrival_group(p)
        _eq("idempotent: the drain flush leaves no armed group",
                        armed and view.arrival_group_size(0) == 0 and view.arrival_group_size(1) == 0, true)


## The hand row's horizontal spread is centered on the row container.
func _row_centered(p: int) -> bool:
        var hand: Array = view.state.zones[p][C.LOCATION_HAND]
        var row: HBox3D = view._hand_rows[p] if p < view._hand_rows.size() else null
        if row == null or hand.is_empty():
                return false
        var min_x := INF
        var max_x := -INF
        for card in hand:
                var v: DuelCardView = view._views.get(card, null)
                if v == null:
                        continue
                min_x = minf(min_x, v.position.x)
                max_x = maxf(max_x, v.position.x)
        if min_x > max_x:
                return false
        return absf((min_x + max_x) * 0.5 - row.position.x) < 0.45
