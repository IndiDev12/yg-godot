# sequence/duel_sequence_controller.gd
# REBUILD (docs/animation-rebuild-spec.md, rev 2) - THE DEPENDENCY
# SCHEDULER. The r65-r71 sequence controller is rebuilt on the
# presentation instruction system:
#
#   - STAGE 3 is now a PURE FOLD of the event's PRESENTATION
#     INSTRUCTIONS through the PresentedDuelState (L2/L3) - the
#     per-message match block, the untagged-draw tail-index math and
#     the lookup_departing slot guess are GONE. Playback consumes
#     instructions ONLY.
#
#   - CLUSTERS are dependency boundaries, not event runs (L4): the
#     RETURN CHAIN (MOVE hand->deck -> SHUFFLE_DECK -> DRAW) presents
#     as ONE cluster with internal dependency ordering (A3: the
#     shuffle starts when every in-flight INSERT into the deck
#     landed; the draw starts when the shuffle completed) and ONE
#     reading beat after the cluster's barrier (P1) - the composite
#     flow reads as one motion (D1) with no serial dead air between
#     its members (D3).
#
#   - THE MOVE BURST (r67, kept): a consecutive run of MSG_MOVEs
#     plays as one cascade.
#
#   - THE SHUFFLE-RUN COALESCE (r70, generalized - SH2): same-side
#     MSG_SHUFFLE_HAND runs coalesce across MESSAGE-BATCH SEAMS. The
#     run stays open until an order-DEPENDENT event breaks it; a
#     batch boundary never does (R5).
#
#   - PACING (P1/P2): three kinds of time - animation duration,
#     dependency wait, reading beat. The backlog catch-up is
#     WORKLOAD-AWARE (pending clusters, estimated remaining duration,
#     age of the oldest unpresented event) and compresses ONLY the
#     disposable beats - never dependency waits, never the movements.
#
#   - COMPLETION (A4/R1): every lifecycle completes its events'
#     instructions with the uniform result vocabulary; a skip pass
#     completes them as SNAPPED; the drain marks never-folded
#     instructions UNPLAYABLE (counted) and reports the R4
#     corrections.
#
# THE CENTRAL RULE (the owner's, kept - P3): within a
# dependency-ordered chain the next operation starts only after the
# current operation's animations completed - the COMPLETION BARRIER.
class_name DuelSequenceController
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The owning duel scene (the queue and the pacing flags stay on the
## scene - the controller drives them, so every existing call site
## keeps its surface).
var scene: DuelScene

## True while ONE lifecycle is between ANIMATING and COMPLETED: the
## queue never pops the next event while it is up.
var _processing := false

## A SKIP request for the CURRENT group (the fast-forward capability):
## the barrier snaps every in-flight member to its recorded final
## state, resolves the ledgers and releases at once.
var _skip_requested := false

## Set when the barrier's poll actually SNAPPED a group (the skip
## pass ran): the lifecycle's instructions then complete as SNAPPED
## (A4) instead of COMPLETED.
var _skip_used := false

## The events of the CURRENT lifecycle (their instructions complete
## together at the lifecycle's end - R1).
var _lifecycle_events: Array = []

## P1: the beat override set by a CLUSTER lifecycle (>= 0.0 = use it).
var _last_cluster_beat := -1.0

## SH2: per-side shuffle-run markers. A marker OPENS when a side's
## MSG_SHUFFLE_HAND enqueues and survives MESSAGE-BATCH SEAMS until
## an order-DEPENDENT event for that side enqueues (R5: batching is
## transport, never presentation semantics). A shuffle that arrives
## while its side's run is open JOINS the run - it folds stage-3
## only (the run's earlier resort already played the choreography).
var _shuffle_run_open := [false, false]

## P2 tunables (spec section 14 - PROVISIONAL, owner-tunable):
## the backlog catch-up engages on any of these workload conditions.
const BACKLOG_TRIGGER_CLUSTERS := 3
const BACKLOG_TRIGGER_REMAINING_S := 2.5
const BACKLOG_TRIGGER_OLDEST_S := 1.5
const BACKLOG_BEAT_FLOOR := 0.02
## P1: the return-chain cluster's single reading beat (spec section
## 14 - the draw-cluster beat).
const CHAIN_CLUSTER_BEAT := 0.08
## The return-chain member stagger (a light cascade when several
## cards return together).
const CHAIN_MEMBER_STAGGER := 0.08
## R73 - E1: the chain's deck shuffle is a REAL, VISIBLE pile
## animation. The owner's order is binding: remove from the hand list
## -> move/add to the deck list (the mesh lands INSIDE the pile) ->
## APPLY THE RANDOM SHUFFLING as an animation the viewer can SEE -> then
## the draws. The old 0.08s stub read as nothing (the cards appeared to
## bounce off the deck back to the hand); the FULL wiggle plays now,
## TRACKED in CH_BOARD (duel_card_view.play_wiggle), speed-scaled, and
## the draw's A3 dependency waits its END (SH3 holds: the state's
## permutation committed at apply time regardless).
const CHAIN_WIGGLE_S := 0.42
## R73 - E1: the settle beat between the wiggle's end and the first
## deal, so the two phases read separately.
const CHAIN_WIGGLE_BEAT := 0.10
## R73 - P6: while the backlog catch-up is engaged, an ECHO wait (the
## embedded effect animation still on screen) clamps to this cap - the
## echo is a PRESENTATION overlay, not a dependency; a deep queue must
## not starve behind several 1.4s echoes in a row (the r71 probe's
## measured 12s dead span).
const ECHO_BACKLOG_CAP_S := 0.45
## R73 - R8: the barrier's STALL bound - the budget only expires when
## NO task of the group completed for this long (renewed on every
## completion); expiry SNAPS the group (never a silent leak).
const BARRIER_STALL_S := 6.0
## The chain collector's member cap (a watchdog-friendly bound).
const CHAIN_MAX_MEMBERS := 16

func _init(v: DuelScene) -> void:
        scene = v

# ============================================================
# QUEUE (stage 1 - QUEUED)
# ============================================================

## The ONLY entry for new presentation events (the driver's parsed
## batches land here; the state is already applied by the driver and
## every list-flow event carries its emitted presentation
## instructions - L1).
func enqueue_batch(events: Array) -> void:
        if events.is_empty():
                return
        var now_ms := Time.get_ticks_msec()
        for e in events:
                e["_enq_time"] = now_ms
                _note_shuffle_run_seams(e)
        scene._event_queue.append_array(events.duplicate())
        # the state is AHEAD of the played-back view from this moment until
        # the drain - hand cards whose events have not played stay out of
        # the projection (see the PresentedDuelState fold)
        if scene.view != null and is_instance_valid(scene.view):
                scene.view.set_timeline_ahead(true)
        # T1 - PREWARM EARLY: every card NAMED by the batch (BOTH sides)
        # requests its texture now; readiness is a per-card dependency of
        # that card's own visual task (the blocking gate stays ONLY for
        # the essential reveal moments).
        _prewarm_batch_textures(events)
        # the derived pending / departing track must reflect the QUEUED
        # cards the instant the state applied them (the guards read it
        # between events). The derivation compares the two models, so it
        # is always safe to run.
        _refresh_hand_track()
        # the QUEUED-SHUFFLE flags recompute from the live queue (a batch
        # carrying a MSG_SHUFFLE_HAND holds every hand-row pass until the
        # shuffle's own event plays)
        _refresh_shuffle_pending()

## SH2/R5: batch-seam-independent shuffle-run bookkeeping. An
## order-DEPENDENT event for side p (a draw into p's hand, a move
## from/to p's hand, a confirm touching p's hand, a swap involving
## p's hand, p's tag swap) BREAKS p's open run - the run's members
## may only coalesce across events nobody's order depends on.
func _note_shuffle_run_seams(e: Dictionary) -> void:
        var msg := int(e.get("id", -1))
        for p in 2:
                if not _shuffle_run_open[p]:
                        continue
                var breaks_run := false
                match msg:
                        C.MSG_DRAW:
                                breaks_run = int(e.get("player", -1)) == p
                        C.MSG_SHUFFLE_HAND:
                                breaks_run = false
                        C.MSG_MOVE:
                                var from_loc := int(e.get("from", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
                                var to_loc := int(e.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
                                var from_con := int(e.get("from", {}).get("con", -1))
                                var to_con := int(e.get("to", {}).get("con", -1))
                                breaks_run = (from_loc == C.LOCATION_HAND and from_con == p) \
                                                or (to_loc == C.LOCATION_HAND and to_con == p)
                        C.MSG_CONFIRM_CARDS:
                                for ref in (e.get("cards", []) as Array):
                                        if int(ref.get("con", -1)) == p \
                                                        and (int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
                                                breaks_run = true
                                                break
                        C.MSG_SWAP, C.MSG_TAG_SWAP:
                                breaks_run = int(e.get("player", e.get("con", -1))) == p \
                                                or msg == C.MSG_TAG_SWAP and int(e.get("player", -1)) == p
                        _:
                                breaks_run = true
                if breaks_run:
                        _shuffle_run_open[p] = false
        if msg == C.MSG_SHUFFLE_HAND:
                var sp := int(e.get("player", -1))
                if sp >= 0 and sp <= 1:
                        # joins an OPEN run (the run's resort already played)
                        e["_joins_shuffle_run"] = _shuffle_run_open[sp]
                        _shuffle_run_open[sp] = true

## T1: enqueue-time texture prewarm - every card the batch NAMES
## (both sides) requests its art NOW, so the card's own flight
## starts with the art bound (or the themed cover the loader falls
## back to). Non-blocking by design.
func _prewarm_batch_textures(events: Array) -> void:
        for e in events:
                match int(e.get("id", -1)):
                        C.MSG_DRAW:
                                for entry in (e.get("cards", []) as Array):
                                        CardThumbnailLoader.request_preload(int(entry.get("code", 0)))
                        C.MSG_MOVE:
                                CardThumbnailLoader.request_preload(int(e.get("code", 0)))
                        C.MSG_SHUFFLE_HAND, C.MSG_SHUFFLE_EXTRA:
                                for code in (e.get("codes", []) as Array):
                                        CardThumbnailLoader.request_preload(int(code))
                        C.MSG_CONFIRM_CARDS:
                                for ref in (e.get("cards", []) as Array):
                                        CardThumbnailLoader.request_preload(int(ref.get("code", 0)))
                        C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING:
                                CardThumbnailLoader.request_preload(int(e.get("code", 0)))
                        _:
                                pass

## May the pump pop the next event right now? (queue non-empty, no
## lifecycle running, no skip mid-application)
func can_advance() -> bool:
        return not _processing and not scene._event_queue.is_empty()

## True while no lifecycle is running and nothing is queued.
func is_idle() -> bool:
        return not _processing and scene._event_queue.is_empty()

## True while a lifecycle is mid-run (the compat flag mirror of
## scene._event_playing).
func is_busy() -> bool:
        return _processing

## THE PUMP'S POP: start the queue-head event's full lifecycle. One
## LIFECYCLE (a single event, a move burst, or a dependency cluster)
## STARTS per pulse, exactly like the old paced timeline.
func play_next() -> void:
        if _processing or scene._event_queue.is_empty():
                return
        var e: Dictionary = scene._event_queue.pop_front()
        _processing = true
        scene._event_playing = true
        _last_cluster_beat = -1.0
        # the queued-shuffle flags recompute from the REMAINING queue the
        # moment the event leaves it - the playing event's own passes
        # never hold against itself
        _refresh_shuffle_pending()
        # R73 - SH6: a CONFIRM's hold covers its OWN PLAY WINDOW too. The
        # pop refresh above just dropped the flag (the event left the
        # queue), but the row's regroup belongs AFTER the reveal's OK -
        # without this the pop's flag drop let the arrival's settle
        # re-solve the row right at the reveal's start (the regroup the
        # owner sees BEFORE the confirm instead of after it).
        if int(e.get("id", -1)) == C.MSG_CONFIRM_CARDS:
                for ref in (e.get("cards", []) as Array):
                        var cp := int(ref.get("con", -1))
                        if cp >= 0 and cp <= 1 \
                                        and (int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
                                if scene.view != null and is_instance_valid(scene.view):
                                        scene.view.set_confirm_pending(cp, true)
        await _execute(e)
        # the lifecycle ended - the confirm's play window closes with it
        # (the regroup then lands through the drain settle, after the OK)
        _refresh_shuffle_pending()
        _processing = false
        scene._event_playing = false
        # P1/P2 - the reading beat rides AFTER completion, per CLUSTER: a
        # cluster lifecycle set its own single beat; a stage-3-only event
        # (a coalesced shuffle-run member) plays NOTHING; everything else
        # pays its event beat. The backlog valve then compresses ONLY the
        # DISPOSABLE beat - never the resolve-move's real-time dependency
        # wait (that is a dependency, not padding).
        var hold := 0.04
        var anim_wait := 0.0
        if _last_cluster_beat >= 0.0:
                hold = _last_cluster_beat * scene._anim_speed_factor()
        elif bool(e.get("_stage3_only", false)):
                hold = 0.04
        else:
                var parts := scene.event_players._event_delay_parts(e)
                hold = parts.x
                anim_wait = parts.y
        # P2 - THE WORKLOAD-AWARE BACKLOG CATCH-UP (replaces the r71
        # event-count valve): the state runs WHOLE TURNS ahead of the
        # paced playback; when the workload metrics show a deep queue,
        # the disposable beats compress to the floor so the playback
        # visibly catches up - cards keep MOVING; nothing sits frozen.
        # The barrier still serializes each cluster's own group (P3),
        # and dependency waits are NEVER compressed.
        if _backlog_engaged() and hold > BACKLOG_BEAT_FLOOR:
                hold = maxf(BACKLOG_BEAT_FLOOR, minf(hold, anim_wait + BACKLOG_BEAT_FLOOR))
        # R73 - P6: the backlog catch-up compresses the DISPOSABLE parts of
        # the pacing - the beats AND the resolve-wait PADDING. The REAL
        # effect-animation wait lives inside stage 4's move gate and is
        # clamped by _resolve_move_wait's own backlog cap; without this the
        # post-event padding re-paid a beat the gate already burned while a
        # slow echo starved the queue for seconds more.
        if _backlog_engaged() and anim_wait > 0.0:
                anim_wait = minf(anim_wait, ECHO_BACKLOG_CAP_S * scene._anim_speed_factor())
        scene._event_hold = maxf(scene._event_hold, hold + anim_wait)

# ============================================================
# P2 - THE WORKLOAD METRICS (spec section 14's tunables)
# ============================================================

## True when the backlog catch-up should engage: WORKLOAD, not event
## count (P2) - a queue of two complex clusters can engage; a queue
## of five banners may not. The metrics: pending CLUSTER count
## (dependency runs count once), ESTIMATED remaining presentation
## duration (the queued events' beat+flight budget) and the AGE of
## the oldest unpresented event.
func _backlog_engaged() -> bool:
        var queue: Array = scene._event_queue
        if queue.is_empty():
                return false
        if scene._replay_mode and scene._replay_speed > 1.0:
                return true
        if not scene._replay_mode and scene._anim_speed_factor() <= 0.01:
                return true
        # metric 1: pending clusters (a family run counts ONCE)
        var clusters := 0
        var prev_family := -1
        for e in queue:
                var family := _family_of(e)
                if family != prev_family:
                        clusters += 1
                        prev_family = family
        if clusters >= BACKLOG_TRIGGER_CLUSTERS:
                return true
        # metric 2: estimated remaining presentation duration (the
        # queued events' pacing budget - an upper bound of the serial
        # playback time; the animations overlap, the beats do not)
        var estimated := 0.0
        for e in queue:
                var parts := scene.event_players._event_delay_parts(e)
                estimated += parts.x + parts.y
        if estimated >= BACKLOG_TRIGGER_REMAINING_S:
                return true
        # metric 3: the age of the oldest unpresented event
        var head_ms := int(queue[0].get("_enq_time", 0))
        if head_ms > 0:
                var age := float(Time.get_ticks_msec() - head_ms) * 0.001
                if age >= BACKLOG_TRIGGER_OLDEST_S:
                        return true
        return false

## The family an event belongs to for cluster counting (consecutive
## same-family events are ONE cluster - L4's dependency runs).
func _family_of(e: Dictionary) -> int:
        var msg := int(e.get("id", -1))
        match msg:
                C.MSG_MOVE, C.MSG_DRAW, C.MSG_SHUFFLE_DECK:
                        # the deck-return chain family (dependency-linked)
                        return 1
                C.MSG_SHUFFLE_HAND:
                        return 2
                C.MSG_NEW_TURN, C.MSG_NEW_PHASE:
                        return 3
                _:
                        return 100 + msg

# ============================================================
# THE MOVE BURST (r67, kept - a cluster of same-family moves)
# ============================================================

## A consecutive run of MSG_MOVEs (a bunch of cards to hand / deck /
## grave / banished / extra) plays as ONE CASCADE: stage-3 + stage-4
## INTERLEAVED per member, each member's flight starting k*stagger
## later, ONE resolve beat for the run, ONE completion barrier over
## the whole span, ONE finalize.
func _collect_move_burst(head: Dictionary) -> Array:
        if int(head.get("id", -1)) != C.MSG_MOVE:
                return []
        if scene.view == null or not is_instance_valid(scene.view):
                return []
        if scene._event_queue.is_empty() \
                        or int(scene._event_queue[0].get("id", -1)) != C.MSG_MOVE:
                return []
        # Instant playback / fast-forward: back-to-back by design
        if not scene._replay_mode and scene._anim_speed_factor() <= 0.01:
                return []
        if scene._replay_mode and scene._replay_speed > 1.0:
                return []
        var stagger := scene.view._move_stagger()
        if stagger <= 0.005:
                return []
        var max_n: int = maxi(2, 1 + int(6.0 / stagger))
        var run: Array = [head]
        var wait0 := scene.event_players._resolve_move_wait(head)
        while run.size() < max_n and not scene._event_queue.is_empty():
                var nxt: Dictionary = scene._event_queue[0]
                if int(nxt.get("id", -1)) != C.MSG_MOVE:
                        break
                if absf(scene.event_players._resolve_move_wait(nxt) - wait0) > 0.001:
                        break
                run.append(scene._event_queue.pop_front())
        if run.size() < 2:
                return []
        return run

## The burst's lifecycle (see _collect_move_burst above).
func _execute_move_burst(run: Array) -> void:
        _lifecycle_events = run.duplicate()
        var stagger := scene.view._move_stagger()
        var arr_idx: Array = []
        for i in run.size():
                var ev0: Dictionary = run[i]
                var to_loc0 := int(ev0.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
                if to_loc0 == C.LOCATION_HAND:
                        arr_idx.append(i)
        for k in arr_idx.size():
                var ev_a: Dictionary = run[arr_idx[k]]
                ev_a["_burst_extra_arrivals"] = arr_idx.size() - k - 1
                ev_a["_burst_arrival_last"] = k == arr_idx.size() - 1
        var close_delay := [-1.0, -1.0]
        for i in run.size():
                var ev1: Dictionary = run[i]
                ev1["_burst_delay"] = float(i) * stagger
                var from_loc1 := int(ev1.get("from", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
                var to_loc1 := int(ev1.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
                var from_con1 := int(ev1.get("from", {}).get("con", -1))
                if from_loc1 == C.LOCATION_HAND and from_con1 >= 0 and from_con1 <= 1 \
                                and to_loc1 != C.LOCATION_HAND:
                        ev1["_burst_skip_close"] = true
                        close_delay[from_con1] = float(i) * stagger
        var wait0 := scene.event_players._resolve_move_wait(run[0])
        if wait0 > 0.0:
                await scene.event_players._await_move_gate(wait0)
        for ev in run:
                _apply_presentation_state(ev)
                await scene.event_players._play_move_event(ev, true)
        if scene.view != null and is_instance_valid(scene.view) \
                        and scene.view.anim != null and is_instance_valid(scene.view.anim):
                for side in 2:
                        if close_delay[side] >= 0.0:
                                var s := side
                                var vv := scene.view
                                var closer := func() -> void:
                                        if is_instance_valid(vv):
                                                vv.hand_anim.parallel_departure_close(s)
                                scene.view.anim.delay(close_delay[s] + 0.05,
                                                DuelTweenDirector.CH_TIMERS, closer)
        await _await_group_complete(float(run.size() - 1) * stagger)
        _finalize_event()
        _complete_lifecycle_instructions()

# ============================================================
# THE RETURN CHAIN (L4 - the D1 composite flow, ONE cluster)
# ============================================================

## Collects the composite RETURN CHAIN cluster: a deck-return MOVE
## (or run of them) followed by its SHUFFLE_DECK and the DRAW(s) it
## feeds - the engine's classic [MOVE hand->deck, SHUFFLE_DECK,
## DRAW] family. Presented as ONE dependency-ordered cluster (L4):
## the moves cascade, the shuffle starts when every in-flight deck
## INSERT landed (A3), the draw starts when the shuffle completed
## (A3), ONE barrier, ONE beat (P1). The chain may not be split by
## pacing - the state's shuffle already committed before the draw
## resolves (SH3), so the presentation reads as one motion.
func _collect_return_chain(head: Dictionary) -> Array:
        if int(head.get("id", -1)) != C.MSG_MOVE:
                return []
        var to_loc := int(head.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
        if to_loc != C.LOCATION_DECK:
                return []
        var p := int(head.get("to", {}).get("con", -1))
        if p < 0 or p > 1:
                return []
        if scene.view == null or not is_instance_valid(scene.view):
                return []
        # Instant playback / fast-forward: back-to-back by design
        if not scene._replay_mode and scene._anim_speed_factor() <= 0.01:
                return []
        if scene._replay_mode and scene._replay_speed > 1.0:
                return []
        var run: Array = [head]
        var has_shuffle := false
        var has_draw := false
        while run.size() < CHAIN_MAX_MEMBERS and not scene._event_queue.is_empty():
                var nxt: Dictionary = scene._event_queue[0]
                var msg := int(nxt.get("id", -1))
                var ok := false
                match msg:
                        C.MSG_MOVE:
                                ok = (int(nxt.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY) == C.LOCATION_DECK \
                                                and int(nxt.get("to", {}).get("con", -1)) == p
                        C.MSG_SHUFFLE_DECK:
                                ok = not has_shuffle and int(nxt.get("player", -1)) == p
                        C.MSG_DRAW:
                                ok = int(nxt.get("player", -1)) == p
                        _:
                                ok = false
                if not ok:
                        break
                if msg == C.MSG_SHUFFLE_DECK:
                        has_shuffle = true
                elif msg == C.MSG_DRAW:
                        has_draw = true
                run.append(scene._event_queue.pop_front())
        # a chain is a CLUSTER only when it actually connects (a lone
        # deck-return move with nothing behind it stays on the plain path)
        if not (has_shuffle or has_draw):
                var give_back: Array = run.slice(1)
                give_back.reverse()
                for ev in give_back:
                        scene._event_queue.push_front(ev)
                return []
        return run

## The return-chain cluster's lifecycle: fold + play each member at
## its OWN moment (stage 3 per member - the projection rules stay),
## the A3 dependency edges between the phases, ONE barrier, ONE
## finalize, ONE beat.
func _execute_return_chain(run: Array) -> void:
        _lifecycle_events = run.duplicate()
        var p := int(run[0].get("to", {}).get("con", 0))
        # ---- phase 1: the deck-return moves (a light cascade) ----
        var move_members: Array = []
        var close_delay := -1.0
        var last_hand_leaver := -1
        for i in run.size():
                if int(run[i].get("id", -1)) == C.MSG_MOVE:
                        move_members.append(run[i])
                        var from_loc := int(run[i].get("from", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
                        if from_loc == C.LOCATION_HAND:
                                last_hand_leaver = move_members.size() - 1
        for k in move_members.size():
                var mv: Dictionary = move_members[k]
                mv["_burst_delay"] = float(k) * CHAIN_MEMBER_STAGGER
                # ALL hand-leavers skip the immediate close - the ONE
                # scheduled close (a hair after the side's LAST leaver
                # lifts, r67's burst pattern) serves the whole chain, so
                # the close never compresses the row into a still-sitting
                # delayed leaver AND never runs twice
                if last_hand_leaver >= 0:
                        mv["_burst_skip_close"] = true
        for mv2 in move_members:
                _apply_presentation_state(mv2)
                await scene.event_players._play_move_event(mv2, true)
        if last_hand_leaver >= 0 and scene.view != null and is_instance_valid(scene.view) \
                        and scene.view.anim != null and is_instance_valid(scene.view.anim):
                close_delay = float(last_hand_leaver) * CHAIN_MEMBER_STAGGER
                var vv := scene.view
                var side := int(run[0].get("from", {}).get("con", p))
                var closer := func() -> void:
                        if is_instance_valid(vv):
                                vv.hand_anim.parallel_departure_close(side)
                scene.view.anim.delay(close_delay + 0.05, DuelTweenDirector.CH_TIMERS, closer)
        # ---- A3: the shuffle starts when every in-flight INSERT into
        # that deck has landed (or at once if none) ----
        var shuffle_ev: Dictionary = {}
        for ev in run:
                if int(ev.get("id", -1)) == C.MSG_SHUFFLE_DECK:
                        shuffle_ev = ev
                        break
        if not shuffle_ev.is_empty():
                await _await_pile_quiet(p, C.LOCATION_DECK)
                # ---- R73 - E1: the shuffle phase. The cards landed INSIDE the
                # pile (the A3 pile-quiet edge above); now the FULL VISIBLE
                # wiggle plays - the shuffling is an animation the viewer can SEE,
                # not a 0.08s flick. The state's permutation committed at apply
                # time (SH3); the visual never determines the order ----
                _apply_presentation_state(shuffle_ev)
                scene.event_players._play_shuffle_deck_event(shuffle_ev, false)
                # A3: the wiggle is a TRACKED CH_BOARD animation now; the managed
                # beat carries its span (plus the settle beat) so the barrier and
                # the draw's dependency both see it END before the deals lift
                # off the pile
                var wiggle_s := (CHAIN_WIGGLE_S + CHAIN_WIGGLE_BEAT) \
                        * scene._anim_speed_factor()
                await _await_managed_beat(wiggle_s)
        # ---- A3: the draw starts when the shuffle completed ----
        for ev2 in run:
                if int(ev2.get("id", -1)) == C.MSG_DRAW:
                        _apply_presentation_state(ev2)
                        scene.event_players._play_draw_event(ev2)
        # ---- ONE barrier over the whole cluster (P3) ----
        await _await_group_complete(float(move_members.size() - 1) * CHAIN_MEMBER_STAGGER)
        _finalize_event()
        _complete_lifecycle_instructions()
        # ---- ONE beat after the cluster (P1) ----
        _last_cluster_beat = CHAIN_CLUSTER_BEAT

## A3's dependency wait: polls until no in-flight INSERT into the
## pile remains (the pile-flight ledger + the director's flight
## channel), bounded by the barrier's hard budget. A wedged flight is
## snapped by the view's own watchdog; the wait never hangs.
func _await_pile_quiet(p: int, loc: int) -> void:
        if scene.view == null or not is_instance_valid(scene.view):
                return
        if not scene._replay_mode and scene._anim_speed_factor() <= 0.01:
                return
        if scene._replay_mode and scene._replay_speed > 1.0:
                return
        var scale := maxf(scene.view.anim_speed_scale, 1.0) if scene.view != null \
                        and is_instance_valid(scene.view) else 1.0
        var budget := 5.0 * scale
        var waited := 0.0
        while waited < budget:
                if not is_instance_valid(scene) or scene.view == null \
                                or not is_instance_valid(scene.view):
                        return
                if _skip_requested:
                        return
                var inflight := 0
                if scene.view.board_sync != null:
                        inflight = scene.view.board_sync.pile_inflight_to(p, loc)
                if inflight <= 0 and not (scene.view.anim != null \
                                and is_instance_valid(scene.view.anim) \
                                and scene.view.anim.any_alive([DuelTweenDirector.CH_FLIGHTS])):
                        return
                await scene.get_tree().process_frame
                waited += scene.get_process_delta_time()

## A tracked managed beat (A3's sanctioned intentional delay): rides
## the director's TIMERS channel so the barrier and the skip pass
## both see it.
func _await_managed_beat(seconds: float) -> void:
        if seconds <= 0.0:
                return
        if scene.view == null or not is_instance_valid(scene.view) \
                        or scene.view.anim == null or not is_instance_valid(scene.view.anim):
                await _await_raw_beat(seconds)
                return
        # GDScript lambdas capture locals BY VALUE - a bare bool flag
        # mutated inside the callback would never reach this loop (the
        # r72 probe caught exactly that as a 5 s dead span). The signal
        # rides a shared CONTAINER the closure writes into.
        var flag := {"done": false}
        var cb := func() -> void:
                flag["done"] = true
        scene.view.anim.delay(seconds, DuelTweenDirector.CH_TIMERS, cb)
        var budget := 5.0 + seconds
        var waited := 0.0
        while not bool(flag["done"]) and waited < budget:
                if not is_instance_valid(scene):
                        return
                if _skip_requested:
                        return
                await scene.get_tree().process_frame
                waited += scene.get_process_delta_time()

func _await_raw_beat(seconds: float) -> void:
        var waited := 0.0
        while waited < seconds:
                if not is_instance_valid(scene) or _skip_requested:
                        return
                await scene.get_tree().process_frame
                waited += scene.get_process_delta_time()

# ============================================================
# THE EVENT LIFECYCLE (stages 2-7)
# ============================================================

func _execute(e: Dictionary) -> void:
        if scene.view == null or scene.driver == null:
                return
        _skip_used = false
        _lifecycle_events = [e]
        # L4 - a dependency-linked RETURN CHAIN presents as ONE cluster
        var chain := _collect_return_chain(e)
        if not chain.is_empty():
                await _execute_return_chain(chain)
                return
        # r67 - a consecutive run of MSG_MOVEs plays as ONE cascade
        var burst := _collect_move_burst(e)
        if not burst.is_empty():
                await _execute_move_burst(burst)
                return
        # SH2 - THE SHUFFLE-RUN COALESCE (r70, generalized across
        # batch seams): while ANOTHER same-side MSG_SHUFFLE_HAND is
        # still queued behind this one, or this shuffle JOINS an open
        # cross-batch run (the run's resort already played), THIS
        # event runs STAGE 3 ONLY (the projection adopts the engine's
        # order silently); the LAST shuffle of the run - when the
        # queue holds no more for that side and no open run preempts
        # it - plays THE one choreography that applies the final
        # permutation. The intermediate permutations are privacy NOISE.
        if int(e.get("id", -1)) == C.MSG_SHUFFLE_HAND and scene.view != null \
                        and is_instance_valid(scene.view) \
                        and (scene.view.shuffle_pending(int(e.get("player", 0))) \
                                or bool(e.get("_joins_shuffle_run", false))):
                e["_stage3_only"] = true
                _apply_presentation_state(e)
                await _await_group_complete()
                _finalize_event()
                _complete_lifecycle_instructions()
                return
        # STAGES 2 + 3 - PREPARING + STATE APPLICATION: the PURE FOLD of
        # the event's presentation instructions into the PresentedDuelState
        # (L2/L3) - the projection adopts exactly what THIS event
        # presents (the arrivals join, the leavers drop, the shuffle
        # re-orders - at the event's own play moment, never at batch
        # time), and the derived pending / departing track refreshes.
        _apply_presentation_state(e)
        # STAGE 4 - ANIMATING: the event's own coroutine (view
        # animations, banners, reveals, internal gates - the
        # resolve-move wait, the confirm reveal - all included).
        await scene.event_players._play_event(e)
        # STAGE 5 - WAITING: the completion barrier over the event's
        # whole animation group.
        await _await_group_complete()
        # STAGE 6 - FINALIZING: the final-transform correction
        # (idempotent - the group's own settle already ran).
        _finalize_event()
        # A4/R1 - the event's instructions complete with the uniform
        # vocabulary (COMPLETED, or SNAPPED when the skip pass ran).
        _complete_lifecycle_instructions()

## STAGE 3 - the per-event PRESENTATION state application: the PURE
## FOLD of the event's instructions (L3). The old per-message match
## block with its play-time identity lookups (the untagged-draw tail
## math, the _moved_card slot fallback, lookup_departing) is GONE -
## playback consumes the exact instruction records emitted at apply
## time (L2). An instruction that cannot fold is marked UNPLAYABLE
## and the drain reconcile snaps that zone from the authoritative
## lists (R7).
func _apply_presentation_state(e: Dictionary) -> void:
        var st := scene.driver.state
        if st == null:
                return
        scene.presented.consume_event(st.presentation_log, e)
        _refresh_hand_track()

## The DERIVED pending / departing track (the compatibility surface
## the view's guards consume) - delegated to the projection's exact
## comparison (in the state hand but not presented = pending;
## presented but already dropped by state = departing).
func _refresh_hand_track() -> void:
        var st := scene.driver.state
        if st == null:
                return
        scene.presented.refresh_derived_track(st)
        scene._pending_hand_cards = scene.presented.pending_hand()
        scene._departing_hand_cards = scene.presented.departing_hand()
        if scene.view != null and is_instance_valid(scene.view):
                scene.view.set_pending_hand_cards(scene._pending_hand_cards)
                scene.view.set_departing_hand_cards(scene._departing_hand_cards)
                scene.view._update_pile_badges()

## STAGE 5 - THE COMPLETION BARRIER. An event is only DONE when every
## animation task of its group reported completion. A killed tween
## never hangs the barrier: its completion promise rides the
## replacing tween; a wedged flight is snapped by the view's 4 s
## watchdog; the barrier itself is hard-bounded at 5 s (+ the run's
## stagger span). Instant playback and fast-forward replays skip
## the wait by design.
func _await_group_complete(extra_bound := 0.0) -> void:
        if scene.view == null or not is_instance_valid(scene.view):
                return
        if not scene._replay_mode and scene._anim_speed_factor() <= 0.01:
                return
        if scene._replay_mode and scene._replay_speed > 1.0:
                return
        var scale := 1.0
        if scene.view != null and is_instance_valid(scene.view):
                scale = maxf(scene.view.anim_speed_scale, 1.0)
        # R73 - R8: the barrier RENEWS on PROGRESS. The old hard budget
        # (5 s + extra) could silently EXPIRE while cards of the group were
        # still mid-tween - the next event started on top of them (the
        # owner: "should be only after all cards in the event's tween
        # applied and finished tween"). Now the budget only runs out when
        # NOTHING of the group completed for the whole STALL window; expiry
        # SNAPS the group (every in-flight member lands on its recorded
        # final state, every ledger drains) so the lifecycle still ends
        # exact - never a leak, never a hang (the A4/R3 guarantees).
        var stall_bound := (BARRIER_STALL_S + extra_bound) * scale
        var stalled := 0.0
        var last_sig := -1
        while stalled < stall_bound:
                if not is_instance_valid(scene) or scene.view == null \
                                or not is_instance_valid(scene.view):
                        return
                if _skip_requested:
                        _skip_requested = false
                        _skip_used = true
                        _snap_group()
                        return
                if scene.view.hand_anim != null and is_instance_valid(scene.view.hand_anim):
                        scene.view.hand_anim.sweep_dead_ledgers()
                if not _group_alive():
                        return
                await scene.get_tree().process_frame
                stalled += scene.get_process_delta_time()
                var sig := _group_signature()
                if sig != last_sig:
                        # a task completed (or a follow-up started) - progress: renew
                        last_sig = sig
                        stalled = 0.0
        # R73 - R8: the stall bound burned with tasks still alive - SNAP the
        # group (exactly-once; the ledgers drain through their normal
        # callbacks) and report the lifecycle's instructions as SNAPPED.
        _skip_used = true
        _snap_group()

## The lifecycle's animation-group liveness - the task sources the
## barrier joins (the director's channels + card flights + the hand
## ledger groups).
func _group_alive() -> bool:
        var vv := scene.view
        if vv == null or not is_instance_valid(vv):
                return false
        if vv.anim != null and is_instance_valid(vv.anim) \
                        and vv.anim.any_alive(DuelTweenDirector.BARRIER_CHANNELS):
                return true
        if vv.any_card_flight_alive():
                return true
        if vv.hand_anim != null and is_instance_valid(vv.hand_anim):
                if vv.hand_anim.side_group_active(0) or vv.hand_anim.side_group_active(1):
                        return true
        return false

## R73 - R8: the group's LIVENESS SIGNATURE - the alive-task counts of
## every barrier surface. A change means PROGRESS (a completion or a
## legitimate follow-up start); the barrier renews its stall budget on
## every change. A static signature for the whole stall window means a
## WEDGED group - snapped, never leaked.
func _group_signature() -> int:
        var vv := scene.view
        if vv == null or not is_instance_valid(vv):
                return -1
        var sig := 0
        if vv.anim != null and is_instance_valid(vv.anim):
                for ch in DuelTweenDirector.BARRIER_CHANNELS:
                        sig = sig * 31 + vv.anim.channel_count(ch)
        for k in vv._views:
                var v: DuelCardView = vv._views[k]
                if v != null and is_instance_valid(v) and v.is_animating():
                        sig += 1
        if vv.hand_anim != null and is_instance_valid(vv.hand_anim):
                for side in 2:
                        if vv.hand_anim.side_group_active(side):
                                sig += 10
        return sig

## The SKIP pass: snap every in-flight member of the current group to
## its recorded final state (the flights' own completion promises
## resolve - the ledgers drain through their normal callbacks, so the
## gated settle still runs exactly once).
func _snap_group() -> void:
        var vv := scene.view
        if vv == null or not is_instance_valid(vv):
                return
        if vv.anim != null and is_instance_valid(vv.anim):
                vv.anim.snap_channels(DuelTweenDirector.BARRIER_CHANNELS)
        vv.snap_all_flights()

## Request the CURRENT event's group to fast-forward to its final
## state (the Skip capability; consumed by the barrier's next poll).
func skip_current_event() -> void:
        if _processing:
                _skip_requested = true

## STAGE 6 - FINALIZING: the final-transform correction. The group's
## own completion settle already ran (through the ledger callbacks);
## this gated, IDEMPOTENT pass only ever nudges a card resting OFF
## its solved slot back onto it, so the row is exact before the next
## event's state application - and repeated calls are visual no-ops.
func _finalize_event() -> void:
        var vv := scene.view
        if vv == null or not is_instance_valid(vv) or scene.driver == null \
                        or scene.driver.state == null:
                return
        vv.hand_anim._settle_hand_row(0)
        vv.hand_anim._settle_hand_row(1)
        vv._update_pile_badges()

## A4/R1: complete every instruction of the CURRENT lifecycle's
## events with the uniform result vocabulary. COMPLETED = the natural
## barrier pass; SNAPPED = the skip pass ran; exactly one terminal
## status per instruction (the log refuses double completion).
func _complete_lifecycle_instructions() -> void:
        var st := scene.driver.state
        if st == null:
                return
        var result: StringName = PresentationLog.RESULT_SNAPPED if _skip_used \
                        else PresentationLog.RESULT_COMPLETED
        var status: StringName = PresentationLog.ST_SNAPPED if _skip_used \
                        else PresentationLog.ST_COMPLETED
        for e in _lifecycle_events:
                for inst in PresentationLog.instructions_of(e):
                        st.presentation_log.complete_instruction(
                                int(inst.get("instruction_id", -1)), result, status)
        _lifecycle_events = []

# ============================================================
# DRAIN (the sequence completed - the catch-up reconcile)
# ============================================================

## The queue drained: every event played, so the presentation IS the
## state now - the R4 reconcile DETECTS what never presented (the
## report is counted; every correction snaps through the idempotent
## catch-up, never a visible regroup), the projection adopts the
## authoritative membership, never-folded instructions are marked
## UNPLAYABLE (counted), and the derived track empties.
func reconcile_at_drain() -> void:
        var st := scene.driver.state
        if st != null:
                # R4 - the DETECTOR runs BEFORE the rebuild: what was
                # missing / stray is what this reconcile had to snap.
                var report := scene.presented.compare_with_state(st)
                var corrections := (report.get("missing", []) as Array).size() \
                                + (report.get("strays", []) as Array).size()
                st.presentation_log.correction_count += corrections
                scene.presented.rebuild_from_state(st)
                # R1's audit - every never-consumed instruction is a
                # defect marker: UNPLAYABLE and counted
                for inst in st.presentation_log.unconsumed_instructions():
                        st.presentation_log.mark_unplayable(
                                int(inst.get("instruction_id", -1)), "never-presented")
        _refresh_shuffle_pending()
        if not scene._pending_hand_cards.is_empty() or not scene._departing_hand_cards.is_empty():
                scene._pending_hand_cards = {}
                scene._departing_hand_cards = {}
                if scene.view != null and is_instance_valid(scene.view):
                        scene.view.set_pending_hand_cards({})
                        scene.view.set_departing_hand_cards({})

## A fresh duel's reset: the projections start EMPTY (the opening
## hands arrive at their own MSG_DRAW events) and the derived
## pending track covers the whole seeded hands.
func prepare_for_timeline() -> void:
        scene.presented.reset()
        _refresh_hand_track()
        if scene.view != null and is_instance_valid(scene.view):
                scene.view.set_timeline_ahead(true)

## ROUND 67 (kept): recompute the QUEUED-SHUFFLE side flags from the
## live queue - called at every batch enqueue and every pop. While a
## MSG_SHUFFLE_HAND for side p sits UN-PLAYED in the queue, every
## hand-row pass for that side HOLDS the row's current shape: the
## shuffle's own choreography owns the next shape.
func _refresh_shuffle_pending() -> void:
        var flags := [false, false]
        var confirms := [false, false]
        for ev in scene._event_queue:
                var msg := int(ev.get("id", -1))
                if msg == C.MSG_SHUFFLE_HAND:
                        var p := int(ev.get("player", -1))
                        if p >= 0 and p <= 1:
                                flags[p] = true
                elif msg == C.MSG_CONFIRM_CARDS:
                        # R73 - SH6: a queued CONFIRM (a reveal of hand cards) holds the
                        # row's displacement until it plays - add-then-reveal-then-shuffle
                        for ref in (ev.get("cards", []) as Array):
                                if int(ref.get("con", -1)) in [0, 1] \
                                        and (int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
                                        confirms[int(ref.get("con", -1))] = true
        if scene.view != null and is_instance_valid(scene.view):
                scene.view.set_shuffle_pending(0, flags[0])
                scene.view.set_shuffle_pending(1, flags[1])
                scene.view.set_confirm_pending(0, confirms[0])
                scene.view.set_confirm_pending(1, confirms[1])
