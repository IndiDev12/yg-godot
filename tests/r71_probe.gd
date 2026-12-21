# r71_probe.gd - ROUND 71 diagnostic: the REAL-ENGINE reproduction at
# REAL (Normal) SPEED, deep-instrumented - the r70 probe ran at INSTANT
# (everything snaps, the paced paths never run), which is why the owner's
# live breakage never showed in it. This probe boots the same REAL duel
# (real ProjectIgnis script pack + real cards.cdb + the millennium
# passcodes + the real Reload) but leaves duel_anim_speed at NORMAL and
# records, per flow:
#
#   - the wall-clock timeline of every engine message + prompt,
#   - every tracked card's animation SESSIONS (animating transitions)
#     with timestamps - the visible "wave" count per card,
#   - the DEAD-TIME GAP: continuous spans where the flow is still owed
#     events (queue non-empty / event playing) but NOTHING animates
#     (the owner: "a time gap in place of loops"),
#   - the ROW HOLE: spans where a resting card sits OFF its solved slot
#     while nothing animates (the held departure close),
#   - the deck-return cycle's per-card residency: did the returning
#     views ever leave the hand band? did they land INSIDE the pile? did
#     the drawn cards fly out of the pile? (the owner: "stay in hand
#     instead of going to deck and return"),
#   - BLACKOUT: a hand card's front quad hidden / face texture missing
#     while it rests face-up in the row.
#
#   godot --headless --path . res://tests/r71_probe.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

const MILLENNIUM := [38775407, 74169516, 1164211, 63947968, 37552929]
const RELOAD := 22589918

const HAND_BAND_Z := 2.8   # the near hand row sits at z ~ 3.24


var scene: Control
var driver: DuelDriver
var view: DuelView3D

var stage := "boot"
var _answered_prompt: Dictionary = {}
var _answered_at := 0
var _defer_until := 0.0        # hold a prompt until this tick (ms) - mimic the player watching
var retries := 0
var _probe_speed_prev: Variant = 2

var flow_t0 := 0.0             # seconds (ticks) at the flow's start
var sampling := false
var rest_left := -1.0
var settle := 0.0
var flow_mark := 0
var flow_name := ""

# per-flow tracking
var track_cards: Array = []    # the Card objects this flow watches
var sessions := {}             # card -> animating session count
var was_anim := {}             # card -> bool
var first_anim_at := {}        # card -> flow-time of the first session
var min_absz := {}             # card -> lowest |view z| seen (left the row band?)
var gap_acc := 0.0
var gap_max := 0.0
var gap_spans: Array[String] = []
var _gap_open := -1.0
var hole_acc := 0.0
var hole_max := 0.0
var _hole_open := -1.0
var drawn_cards: Array = []
var hand_before_reload: Array = []
var leaver = null
var _beat_acc := 0.0
var _last_q := -1
var _last_head := -2
var _last_rowxs := ""
var dummy_snap: Dictionary = {}   # the far side's flow snapshot at my turn-2 start


func _ready() -> void:
        print("[r71] probe ready")
        seed(707171)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        var has_pack := DirAccess.dir_exists_absolute("res://script")
        var has_db := FileAccess.file_exists("res://cdb/cards.cdb")
        var has_deck := FileAccess.file_exists("res://deck/R70Probe.ydk")
        print("[r71] pack=%s db=%s deck=%s" % [has_pack, has_db, has_deck])
        if not (has_pack and has_db and has_deck):
                print("[r71] PACK ABSENT - skipping")
                print("RESULT: PROBE SKIPPED")
                get_tree().quit(0)
                return
        _probe_speed_prev = AppSettings.get_setting("duel_anim_speed", 2)
        # NORMAL playback this time - the paced paths are the suspect
        print("[r71] previous duel_anim_speed=%s (leaving at NORMAL=1.0x)" % str(_probe_speed_prev))
        AppSettings.set_setting("duel_anim_speed", 2)
        DuelSession.set_config({
                "nickname": "R71Probe",
                "deck_name": "R70Probe",
                "deck_path": ProjectSettings.globalize_path("res://deck/R70Probe.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
                "seed": 707171,
                "flag_no_shuffle": true,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 8:
                await get_tree().process_frame
        driver = scene.driver
        view = scene.view
        if driver == null or view == null:
                print("[r71] FAIL: no driver/view")
                get_tree().quit(1)
                return
        print("[r71] speed audit: setting=%s factor=%s view_scale=%s dir_scale=%s" % [
                        AppSettings.get_setting("duel_anim_speed", 2), scene._anim_speed_factor(),
                        view.anim_speed_scale,
                        view.anim.speed_scale if view.anim != null and is_instance_valid(view.anim) else -1])
        driver.message_event.connect(_on_message)
        await _wait_drained(30.0)
        stage = "millennium"
        print("[r71] opening hand0=%s" % [_hand_codes(0)])


func _now() -> float:
        return Time.get_ticks_msec() * 0.001


func _ft() -> float:
        return _now() - flow_t0


func _process(_dt: float) -> void:
        if driver == null or not driver.running:
                return
        if sampling:
                _flow_tick(_dt)
        # prompt answering
        if stage == "boot":
                return
        var prompt: Dictionary = driver.get_pending_prompt()
        if prompt.is_empty():
                return
        if prompt == _answered_prompt:
                if _now() < _answered_at:
                        return
        if _now() < _defer_until:
                return
        # a rest window is running: HOLD idle prompts until the flow settled
        if (stage == "millennium_wait" or stage == "reload_wait" or stage == "turn2_wait") \
                        and int(prompt.get("id", -1)) == C.MSG_SELECT_IDLECMD:
                return
        _answered_prompt = prompt
        _answered_at = _now() + 0.8   # same-content re-asks wait a beat
        match int(prompt.get("id", -1)):
                C.MSG_SELECT_IDLECMD:
                        _on_idle(prompt)
                C.MSG_SELECT_CHAIN:
                        if bool(prompt.get("forced", false)):
                                driver.respond_i32(0)
                        else:
                                driver.respond_i32(-1)
                C.MSG_SELECT_YESNO:
                        driver.respond_i32(0)
                C.MSG_SELECT_EFFECTYN:
                        driver.respond_i32(1)
                C.MSG_SELECT_OPTION:
                        driver.respond_i32(0)
                C.MSG_SELECT_CARD, C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_UNSELECT_CARD:
                        var cards: Array = prompt.get("cards", [])
                        var n := clampi(int(prompt.get("min", 1)), 0, cards.size())
                        var idx: Array[int] = []
                        for j in n:
                                idx.append(j)
                        driver.respond_card_indices(idx)
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        var flag := int(prompt.get("flag", 0))
                        var count := int(prompt.get("count", 1))
                        var asked := int(prompt.get("player", 0))
                        var picks: Array = []
                        for region: int in 4:
                                var loc: int = C.LOCATION_MZONE if region % 2 == 0 else C.LOCATION_SZONE
                                var maxseq := 7 if region % 2 == 0 else 8
                                for seq in maxseq:
                                        var con: int = asked if region < 2 else 1 - asked
                                        var bit: int = seq if loc == C.LOCATION_MZONE else 8 + seq
                                        if con != asked:
                                                bit += 16
                                        if (flag & (1 << bit)) == 0:
                                                picks.append({"con": con, "loc": loc, "seq": seq})
                                                if picks.size() >= count:
                                                        break
                                if picks.size() >= count:
                                        break
                        if picks.is_empty():
                                driver.respond_i32(-1)
                        else:
                                driver.respond_places(picks)
                C.MSG_SELECT_POSITION:
                        var positions := int(prompt["positions"])
                        var pick: int
                        if positions & C.POS_FACEUP_ATTACK:
                                pick = C.POS_FACEUP_ATTACK
                        elif positions & C.POS_FACEDOWN_ATTACK:
                                pick = C.POS_FACEDOWN_ATTACK
                        else:
                                pick = positions & -positions
                        driver.respond_i32(pick)
                C.MSG_SELECT_BATTLECMD:
                        if bool(prompt.get("to_ep", false)):
                                driver.respond_command(3, 0)
                        elif bool(prompt.get("to_m2", false)):
                                driver.respond_command(2, 0)
                        else:
                                driver.respond_i32(-1)
                _:
                        driver.respond_i32(-1)


func _on_idle(prompt: Dictionary) -> void:
        var activatable: Array = prompt.get("chains", [])
        if stage == "millennium":
                for i in activatable.size():
                        var entry: Dictionary = activatable[i]
                        if int(entry.get("loc", -1)) & ~C.LOCATION_OVERLAY == C.LOCATION_HAND \
                                        and int(entry.get("code", 0)) in MILLENNIUM:
                                print("[r71] FLOW1: activating millennium %d from hand (chains[%d])"
                                                % [int(entry.get("code", 0)), i])
                                _start_flow("millennium", (driver.state.zones[0][C.LOCATION_HAND] as Array).duplicate())
                                leaver = driver.state.get_card(0, C.LOCATION_HAND, i)
                                driver.respond_command(5, i)
                                stage = "millennium_wait"
                                return
                print("[r71] FLOW1: NO millennium activatable! hand=%s" % [_hand_codes(0)])
                driver.respond_command(7, 0)
                return
        if stage == "reload":
                for i in activatable.size():
                        var entry: Dictionary = activatable[i]
                        if int(entry.get("code", 0)) == RELOAD \
                                        and int(entry.get("loc", -1)) & ~C.LOCATION_OVERLAY == C.LOCATION_HAND:
                                hand_before_reload = (driver.state.zones[0][C.LOCATION_HAND] as Array).duplicate()
                                print("[r71] FLOW2: activating Reload (chains[%d]); hand=%s"
                                                % [i, _hand_codes(0)])
                                _start_flow("reload", hand_before_reload.duplicate())
                                driver.respond_command(5, i)
                                stage = "reload_wait"
                                return
                print("[r71] FLOW2: NO Reload activatable (hand=%s)" % [_hand_codes(0)])
                driver.respond_command(7, 0)
                stage = "turn2"
                return
        if stage == "turn2":
                # keep ending phases/turn until MY turn-2 arrives (the NEW_TURN hook
                # starts the draw flow) - the dummy's whole turn plays in between
                if bool(prompt.get("to_ep", false)):
                        driver.respond_command(7, 0)
                elif bool(prompt.get("to_bp", false)):
                        driver.respond_command(6, 0)
                else:
                        driver.respond_command(7, 0)
                return
        if bool(prompt.get("to_ep", false)):
                driver.respond_command(7, 0)
        elif bool(prompt.get("to_bp", false)):
                driver.respond_command(6, 0)
        else:
                driver.respond_command(7, 0)


func _start_flow(fname: String, cards: Array) -> void:
        flow_name = fname
        sampling = true
        flow_t0 = _now()
        rest_left = -1.0
        settle = 0.0
        track_cards = cards
        sessions = {}
        was_anim = {}
        first_anim_at = {}
        min_absz = {}
        gap_acc = 0.0
        gap_max = 0.0
        gap_spans = []
        _gap_open = -1.0
        hole_acc = 0.0
        hole_max = 0.0
        _hole_open = -1.0
        drawn_cards = []
        _last_q = -1
        _last_head = -2
        _last_rowxs = ""
        for card in track_cards:
                sessions[card] = 0
                was_anim[card] = false
                first_anim_at[card] = -1.0
                min_absz[card] = 99.0


func _begin_rest() -> void:
        rest_left = 3.0


func _flow_settled() -> bool:
        for card in (driver.state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv != null and cv.is_animating():
                        return false
        return true


func _rowxs_str() -> String:
        var rowxs: Array = []
        for card in view.presented_hand_cards(0):
                var rv: DuelCardView = view._views.get(card, null)
                if rv != null:
                        rowxs.append(round(rv.position.x * 100.0) / 100.0)
        return str(rowxs)


func _flow_tick(dt: float) -> void:
        var any_anim := false
        var resting_off := 0
        for card in track_cards:
                if card == null:
                        continue
                var cv: DuelCardView = view._views.get(card, null)
                var anim := cv != null and cv.is_animating()
                if anim:
                        any_anim = true
                        if not was_anim[card]:
                                sessions[card] = int(sessions[card]) + 1
                                if first_anim_at[card] < 0.0:
                                        first_anim_at[card] = _ft()
                                if int(sessions[card]) > 1:
                                        print("[r71]   %.2fs session #%d starts for card %d" % [_ft(),
                                                        int(sessions[card]), int(card.code)])
                was_anim[card] = anim
                if cv != null and absf(cv.position.z) < float(min_absz[card]):
                        min_absz[card] = absf(cv.position.z)
                # the hole detector: a card that RESTS in the presented row but OFF
                # its solved slot (a held close) - only for cards still in the hand
                if anim or card.loc != C.LOCATION_HAND:
                        continue
                var pi := view.presented_hand_index(0, card)
                if pi < 0:
                        continue
                var slot: Vector3 = view._hand_slot_at(0, pi,
                                view.presented_hand_cards(0).size())
                if cv != null and cv.position.distance_to(slot) > 0.06:
                        resting_off += 1
        # THE DEAD-TIME GAP: the flow still owes presentation (queue busy)
        # but nothing is animating at all
        var busy: bool = (not scene._event_queue.is_empty()) or bool(scene._event_playing)
        # POP transition: the queue's head changed / shrank - the event that
        # was at the head just played; record what the row looks like now
        var head_now := -1
        if not scene._event_queue.is_empty():
                head_now = int((scene._event_queue[0] as Dictionary).get("id", -1))
        if scene._event_queue.size() != _last_q or head_now != _last_head:
                var rowxs_now := _rowxs_str()
                if rowxs_now != _last_rowxs or head_now != _last_head:
                        print("[r71]   %.3fs POP-> next=%d q=%d rowxs=%s" % [_ft(), head_now,
                                        scene._event_queue.size(), rowxs_now])
                _last_q = scene._event_queue.size()
                _last_head = head_now
                _last_rowxs = rowxs_now
        _beat_acc += dt
        if _beat_acc > 0.2:
                _beat_acc = 0.0
                var head := -1
                if not scene._event_queue.is_empty():
                        head = int((scene._event_queue[0] as Dictionary).get("id", -1))
                var echo: bool = scene.anim_view != null and is_instance_valid(scene.anim_view) and scene.anim_view.is_playing()
                var dep0: int = 0
                var dep1: int = 0
                for leaver in view._departing_hand_cards:
                        if leaver == null:
                                continue
                        if int(leaver.con) == 0 or int(leaver.owner) == 0:
                                dep0 += 1
                        else:
                                dep1 += 1
                print("[r71]   %.2fs beat q=%d head=%d playing=%s hold=%.2f echo=%s anyanim=%s pres0=%d rowxs=%s shPend0=%s dep0=%d dep1=%d" % [_ft(),
                                scene._event_queue.size(), head, bool(scene._event_playing),
                                float(scene._event_hold), echo, any_anim,
                                view.presented_hand_cards(0).size(), _rowxs_str(),
                                view.shuffle_pending(0), dep0, dep1])
        if busy and not any_anim:
                if _gap_open < 0.0:
                        _gap_open = _ft()
                gap_acc += dt
                gap_max = maxf(gap_max, _ft() - _gap_open)
        elif _gap_open >= 0.0:
                gap_spans.append("%.2f-%.2fs" % [_gap_open, _ft()])
                print("[r71]   %.2fs GAP closed (%.2fs long)" % [_ft(), _ft() - _gap_open])
                _gap_open = -1.0
        # the hole: resting cards off-slot while the row is otherwise still
        if resting_off > 0 and not any_anim:
                if _hole_open < 0.0:
                        _hole_open = _ft()
                hole_acc += dt
                hole_max = maxf(hole_max, _ft() - _hole_open)
        elif _hole_open >= 0.0:
                print("[r71]   %.2fs HOLE closed (%.2fs long, %d off)" % [_ft(),
                                _ft() - _hole_open, resting_off])
                _hole_open = -1.0
        # rest window: only counts down once the PRESENTATION queue drained
        # (the messages arrive long before the paced playback plays them)
        if rest_left >= 0.0:
                var q_done: bool = scene._event_queue.is_empty() and not bool(scene._event_playing)
                if q_done:
                        rest_left -= dt
                        if _flow_settled():
                                settle += dt
                        else:
                                settle = 0.0
                if settle > 0.25 or rest_left <= 0.0:
                        sampling = false
                        rest_left = -1.0
                        settle = 0.0
                        _on_flow_settled()


func _on_flow_settled() -> void:
        if stage == "millennium_wait":
                _report_millennium()
                stage = "reload"
        elif stage == "reload_wait":
                _report_reload()
                stage = "turn2"
        elif stage == "turn2_wait":
                _report_turn2()
                _finish()


func _report_header() -> void:
        print("[r71] ==== %s REPORT (t=%.2fs) =========" % [flow_name, _ft()])
        print("[r71] dead-time GAP: total %.2fs max %.2fs spans=%s" % [gap_acc, gap_max,
                        str(gap_spans) if not gap_spans.is_empty() else "none"])
        print("[r71] row HOLE (resting off solved slot, nothing animating): total %.2fs max %.2fs"
                        % [hole_acc, hole_max])


func _card_line(card) -> String:
        var cv: DuelCardView = view._views.get(card, null)
        var loc_name: String = {C.LOCATION_DECK: "DECK", C.LOCATION_HAND: "HAND",
                        C.LOCATION_GRAVE: "GRAVE", C.LOCATION_SZONE: "SZONE",
                        C.LOCATION_REMOVED: "BANISH", C.LOCATION_MZONE: "MZONE"}.get(card.loc, str(card.loc))
        if cv == null:
                return "state=%s NO VIEW" % loc_name
        return "state=%s view.loc=%d pos=(%.2f,%.2f,%.2f) anim=%s face_vis=%s front_up=%s tex=%s minz=%.2f sessions=%d" % [
                        loc_name, int(cv.loc), cv.position.x, cv.position.y, cv.position.z,
                        cv.is_animating(), cv.face_visible, cv._front_up,
                        "null" if cv.face_texture == null else "ok", float(min_absz.get(card, 99.0)),
                        int(sessions.get(card, 0))]


func _report_millennium() -> void:
        _report_header()
        for card in track_cards:
                print("[r71]  card %d: %s first_anim_at=%.2f" % [int(card.code), _card_line(card),
                                float(first_anim_at.get(card, -1.0))])
        var st = driver.state
        var pres: Array = []
        for card in view.presented_hand_cards(0):
                pres.append(int(card.code))
        print("[r71] presented order: %s  state hand0: %s" % [pres, _hand_codes(0)])
        var szone: Array = []
        for card in (st.zones[0][C.LOCATION_SZONE] as Array):
                if card != null:
                        szone.append(int(card.code))
        print("[r71] SZONE0: %s" % [szone])


func _report_reload() -> void:
        _report_header()
        print("[r71] -- pre-reload hand cards --")
        for card in hand_before_reload:
                print("[r71]  card %d: %s" % [int(card.code), _card_line(card)])
        print("[r71] -- hand now (drawn back) --")
        var st = driver.state
        var hand_now: Array = st.zones[0][C.LOCATION_HAND]
        for card in hand_now:
                var same := hand_before_reload.has(card)
                print("[r71]  card %d (same_obj=%s): %s" % [int(card.code), same, _card_line(card)])
        # stuck: state says NOT hand but the view never left the hand band
        var stuck: Array = []
        for card in hand_before_reload:
                if card.loc != C.LOCATION_HAND and float(min_absz[card]) > HAND_BAND_Z:
                        stuck.append(int(card.code))
        print("[r71] STAYS-IN-HAND (state left hand, view never left the band): %s"
                        % [stuck if not stuck.is_empty() else "none"])
        # blackout: resting in hand, face should be up, but front hidden / tex missing
        for card in hand_now:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        print("[r71] BLACKOUT? card %d: resting in hand with NO VIEW" % int(card.code))
                        continue
                if cv.face_visible and (not cv._front_up or cv.face_texture == null):
                        print("[r71] BLACKOUT card %d: face_visible=%s front_up=%s tex=%s"
                                        % [int(card.code), cv.face_visible, cv._front_up,
                                        "null" if cv.face_texture == null else "ok"])
        # the deck residency: every deck-state card WITH a view rests on its seq slot?
        var worst := 0.0
        var worst_code := 0
        for card in (st.zones[0][C.LOCATION_DECK] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var slot: Vector3 = view._stack_position(0, C.LOCATION_DECK, int(card.seq), false)
                var d := cv.position.distance_to(slot)
                if d > worst:
                        worst = d
                        worst_code = int(card.code)
        print("[r71] deck pile worst off-slot view: %d off %.3f (code %d)" % [0 if worst == 0.0 else 1, worst, worst_code])
        var badge: Label3D = view._pile_badges.get("0/%d" % C.LOCATION_DECK, null)
        print("[r71] deck badge=%s (state %d)" % [badge.text if badge != null else "?",
                        (st.zones[0][C.LOCATION_DECK] as Array).size()])
        var block: PackedByteArray = driver.duel.query_location(0, C.LOCATION_DECK, C.QUERY_CODE)
        var decoded: Array = DuelState.decode_location(block)
        var eng_codes: Array = []
        for entry in decoded:
                eng_codes.append(int((entry as Dictionary).get("code", 0)) if entry != null else -1)
        var mirror_codes: Array = []
        for card in (st.zones[0][C.LOCATION_DECK] as Array):
                mirror_codes.append(int(card.code))
        var mismatches := 0
        for i in mini(eng_codes.size(), mirror_codes.size()):
                if int(eng_codes[i]) != int(mirror_codes[i]) and int(mirror_codes[i]) != 0:
                        mismatches += 1
        print("[r71] engine-vs-mirror deck code mismatches: %d (engine %d, mirror %d)"
                        % [mismatches, eng_codes.size(), mirror_codes.size()])


func _report_dummy() -> void:
        print("[r71] ==== dummy_turn REPORT (post-playback, from snapshot) =========")
        print("[r71] dead-time GAP: total %.2fs max %.2fs spans=%s" % [dummy_snap.get("gap", 0.0),
                        dummy_snap.get("gapmax", 0.0), str(dummy_snap.get("spans", []))])
        print("[r71] row HOLE total %.2fs max %.2fs" % [dummy_snap.get("hole", 0.0),
                        dummy_snap.get("holemax", 0.0)])
        var d_cards: Array = dummy_snap.get("cards", [])
        var d_sessions: Dictionary = dummy_snap.get("sessions", {})
        var d_min: Dictionary = dummy_snap.get("min_absz", {})
        var stuck: Array = []
        for card in d_cards:
                print("[r71]  card %d: %s" % [int(card.code), _card_line(card)])
                if card.loc != C.LOCATION_HAND and float(d_min.get(card, 99.0)) > HAND_BAND_Z:
                        stuck.append(int(card.code))
        print("[r71] FAR STUCK (state left hand, view never left the far band): %s"
                        % [stuck if not stuck.is_empty() else "none"])
        var st = driver.state
        var far_hand: Array = st.zones[1][C.LOCATION_HAND]
        var off := 0
        for card in far_hand:
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        print("[r71] FAR NO-VIEW card %d resting in hand" % int(card.code))
                        continue
                if cv.face_visible and (not cv._front_up or cv.face_texture == null):
                        print("[r71] FAR BLACKOUT card %d: face_visible=%s front_up=%s tex=%s"
                                        % [int(card.code), cv.face_visible, cv._front_up,
                                        "null" if cv.face_texture == null else "ok"])
                var pi := view.presented_hand_index(1, card)
                if pi >= 0:
                        var slot: Vector3 = view._hand_slot_at(1, pi,
                                        view.presented_hand_cards(1).size())
                        if cv.position.distance_to(slot) > 0.06:
                                off += 1
        print("[r71] far row cards off solved slots: %d (n=%d)" % [off, far_hand.size()])


func _report_turn2() -> void:
        _report_dummy()
        _report_header()
        print("[r71] -- the plain turn-2 draw --")
        var st = driver.state
        var hand: Array = st.zones[0][C.LOCATION_HAND]
        if hand.is_empty():
                return
        var card = hand[hand.size() - 1]
        var cv: DuelCardView = view._views.get(card, null)
        if cv == null:
                print("[r71] drawn card %d has NO VIEW" % int(card.code))
                return
        var pi := view.presented_hand_index(0, card)
        var slot: Vector3 = view._hand_slot_at(0, pi, view.presented_hand_cards(0).size())
        print("[r71] drawn card %d landed at %s; solved slot %s (off %.3f) pi=%d n=%d" % [
                        int(card.code), cv.position, slot, cv.position.distance_to(slot), pi,
                        view.presented_hand_cards(0).size()])
        print("[r71] hand0 now: %s" % [_hand_codes(0)])


func _finish() -> void:
        AppSettings.set_setting("duel_anim_speed", _probe_speed_prev)
        if driver.debug != null:
                var path := driver.debug.dump_jsonl()
                print("[r71] debug jsonl: %s" % path)
        print("[r71] retries=%d" % retries)
        print("RESULT: PROBE DONE")
        get_tree().quit(0)


func _on_message(e: Dictionary) -> void:
        var id := int(e.get("id", -1))
        var name := str(e.get("name", "?"))
        var line := name
        match id:
                C.MSG_MOVE:
                        line += " code=%d %s->%s r=%d" % [int(e.get("code", 0)),
                                        _loc_str(e.get("from", {})), _loc_str(e.get("to", {})),
                                        int(e.get("reason", 0))]
                C.MSG_SHUFFLE_HAND:
                        line += " p=%d n=%d" % [int(e.get("player", 0)),
                                        (e.get("codes", []) as Array).size()]
                C.MSG_SHUFFLE_DECK:
                        line += " p=%d" % int(e.get("player", 0))
                C.MSG_DRAW:
                        var cards: Array = e.get("cards", [])
                        var codes: Array = []
                        for c in cards:
                                codes.append(int(c.get("code", 0)))
                        line += " p=%d n=%d codes=%s" % [int(e.get("player", 0)),
                                        cards.size(), str(codes)]
                        drawn_cards = (e.get("_cards", []) as Array).duplicate()
                C.MSG_CONFIRM_CARDS:
                        line += " p=%d n=%d" % [int(e.get("player", 0)),
                                        (e.get("cards", []) as Array).size()]
                C.MSG_CHAINING:
                        line += " code=%d" % int(e.get("code", 0))
                C.MSG_NEW_TURN:
                        line += " p=%d" % int(e.get("player", 0))
                        if stage == "turn2" and int(e.get("player", 0)) == 1:
                                # the dummy's turn: track the FAR side's whole hand through its
                                # placements / shuffles / returns
                                _start_flow("dummy_turn", (driver.state.zones[1][C.LOCATION_HAND] as Array).duplicate())
                        if stage == "turn2" and int(e.get("player", 0)) == 0:
                                # MY turn 2: snapshot the far side's tracking (the playback of its
                                # turn may still be draining - the report lands after the queue
                                # drains, from the live views), then sample the plain draw
                                dummy_snap = {"cards": track_cards.duplicate(),
                                                "sessions": sessions.duplicate(), "min_absz": min_absz.duplicate(),
                                                "first_anim": first_anim_at.duplicate(),
                                                "gap": gap_acc, "gapmax": gap_max, "spans": gap_spans.duplicate(),
                                                "hole": hole_acc, "holemax": hole_max}
                                _start_flow("turn2_draw", (driver.state.zones[0][C.LOCATION_HAND] as Array).duplicate())
                                stage = "turn2_wait"
                C.MSG_RETRY:
                        retries += 1
                        line += " #%d" % retries
                _:
                        pass
        if sampling:
                print("[r71] %.3fs msg: %s" % [_ft(), line])
        else:
                print("[r71] msg: ", line)
        # flow end markers
        if id == C.MSG_CHAIN_END and (stage == "millennium_wait" or stage == "reload_wait"):
                _begin_rest()
        if id == C.MSG_DRAW and stage == "turn2_wait" and int(e.get("player", 0)) == 0:
                _begin_rest()
        # the SELECT_PLACE prompt mid-flow: mimic the player watching the resort
        # before picking the zone (the real timing that splits the shuffle runs)
        if id == C.MSG_SELECT_PLACE and (stage == "millennium_wait" or stage == "reload_wait"):
                _defer_until = _now() + 1.6


func _wait_drained(budget: float) -> void:
        var waited := 0.0
        while waited < budget:
                if scene._event_queue.is_empty() and not scene._timeline_active \
                                and (driver.get_pending_prompt().is_empty() \
                                or int(driver.get_pending_prompt().get("id", -1)) == C.MSG_SELECT_IDLECMD):
                        return
                await get_tree().process_frame
                waited += get_process_delta_time()


func _hand_codes(p: int) -> Array:
        if driver == null or driver.state == null:
                return []
        var out: Array = []
        for card in (driver.state.zones[p][C.LOCATION_HAND] as Array):
                out.append(int(card.code))
        return out


func _loc_str(loc: Dictionary) -> String:
        var names := {C.LOCATION_DECK: "DECK", C.LOCATION_HAND: "HAND",
                        C.LOCATION_MZONE: "MZONE", C.LOCATION_SZONE: "SZONE",
                        C.LOCATION_GRAVE: "GRAVE", C.LOCATION_REMOVED: "BANISH",
                        C.LOCATION_EXTRA: "EXTRA"}
        var l := int(loc.get("loc", 0)) & ~C.LOCATION_OVERLAY
        return "%s:%d:%d" % [names.get(l, str(l)), int(loc.get("con", 0)),
                        int(loc.get("seq", 0))]
