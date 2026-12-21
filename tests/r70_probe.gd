# r70_probe.gd - ROUND 70 diagnostic: the REAL-ENGINE reproduction the
# owner asked for ("u may use godot runtime and get these scripts from
# github repo of edopro's card lua scripts to test").
#
# Boots a LIVE duel whose deck is the real Millennium hand-to-spell
# monsters (38775407 / 74169516 / 01164211 / 63947968 / 37552929) plus
# the real Reload (22589918 - "shuffle your hand into the deck, then
# draw the same number"), with the REAL ProjectIgnis card scripts from
# res://script (root scriptlib + official/c*.lua) and the real card
# database (cdb/cards.cdb). Then:
#
#   FLOW 1 (millennium placement): at the first idle prompt, ACTIVATE
#          the hand ignition effect ("place this card face-up in your
#          Spell & Trap Zone as a Continuous Spell") through the real
#          engine. Records the REAL message stream (every event id in
#          order), the wave count on the hand row, and whether the
#          resort APPLIES the engine's permutation.
#
#   FLOW 2 (reload deck-return): at the next idle prompt, ACTIVATE
#          Reload (hand -> deck xN -> shuffle -> draw N). Records: the
#          real message order, where each returned card's view ends
#          (INSIDE the pile?), whether any card STAYS in hand, whether
#          the drawn cards are the SAME objects, and the hand waves.
#
#   FLOW 3 (plain draw): after the dummy's turn, the probe player's
#          turn-2 draw - records where the drawn card lands (append
#          edge vs solved slot) and the wave count.
#
# Skips gracefully (prints PACK ABSENT) when the script pack / real
# card database is not installed.
#
#   godot --headless --path . res://tests/r70_probe.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

const MILLENNIUM := [38775407, 74169516, 1164211, 63947968, 37552929]
const RELOAD := 22589918

var scene: Control
var driver: DuelDriver
var view: DuelView3D

var msg_log: Array[String] = []      # every engine event, in order
var msg_mark := 0                    # slice point per flow
var wc := WaveCounter.new()
var sampling := false
var settle := 0.0                    # seconds the row rested continuously
var rest_left := -1.0                # bounded rest window after the flow marker

var stage := "boot"          # boot -> millennium -> millennium_wait -> reload -> reload_wait -> turn2 -> turn2_wait -> done
var _answered_prompt: Dictionary = {}   # the prompt last answered (identity compare)
var _answered_at := 0.0                # when (same-content re-asks get re-answered after a beat)
var retries := 0
var hand_before_reload: Array = []
var reload_returns: Array = []       # [card, engine_to_seq] pairs observed in the stream
var flow_messages: Array[String] = []


func _ready() -> void:
        print("[r70] probe ready")
        seed(7071)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        var has_pack := DirAccess.dir_exists_absolute("res://script")
        var has_db := FileAccess.file_exists("res://cdb/cards.cdb")
        var has_deck := FileAccess.file_exists("res://deck/R70Probe.ydk")
        print("[r70] pack=%s db=%s deck=%s" % [has_pack, has_db, has_deck])
        if not (has_pack and has_db and has_deck):
                print("[r70] PACK ABSENT - skipping (install the ProjectIgnis "
                                + "script pack + cards.cdb, see GET-SCRIPTS.md)")
                print("RESULT: PROBE SKIPPED")
                get_tree().quit(0)
                return
        # INSTANT playback for the state/identity diagnostic: everything
        # snaps back-to-back (wave counting is the synthetic harness's job).
        # The setting is RESTORED in _finish() - it must never leak into the
        # other suites (r60-r69 all read their pacing from it).
        _probe_speed_prev = AppSettings.get_setting("duel_anim_speed", 2)
        AppSettings.set_setting("duel_anim_speed", 0)
        DuelSession.set_config({
                "nickname": "R70Probe",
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
                print("[r70] FAIL: no driver/view")
                AppSettings.set_setting("duel_anim_speed", _probe_speed_prev)
                get_tree().quit(1)
                return
        driver.message_event.connect(_on_message)
        # wait for the opening to drain and the first idle prompt
        await _wait_drained(30.0)
        stage = "millennium"
        print("[r70] opening hand0=%s deck0=%d" % [_hand_codes(0),
                        (driver.state.zones[0][C.LOCATION_DECK] as Array).size()])
        print("[r70] opening hand1=%s" % [_hand_codes(1)])


var _beat := 0.0
var _probe_speed_prev: Variant = 2


func _process(_dt: float) -> void:
        if driver == null or not driver.running:
                return
        _beat += _dt
        if _beat > 2.0:
                _beat = 0.0
                var pp: Dictionary = driver.get_pending_prompt()
                print("[r70] beat: stage=%s prompt=%s queue=%d tl=%s fps=%.0f" % [stage,
                                pp.get("id", "none"), scene._event_queue.size(),
                                scene._timeline_active, Engine.get_frames_per_second()])
        # wave sampling + flow completion detection
        if sampling:
                wc.sample(view, 0)
                _snap_log(_dt)
                if rest_left >= 0.0:
                        rest_left -= _dt
                        if _flow_resting():
                                settle += _dt
                        else:
                                settle = 0.0
                        if settle > 0.25 or rest_left <= 0.0:
                                sampling = false
                                settle = 0.0
                                rest_left = -1.0
                                _on_flow_settled()
        # prompt answering
        if stage == "boot":
                return
        var prompt: Dictionary = driver.get_pending_prompt()
        if prompt.is_empty():
                return
        if prompt == _answered_prompt:
                # a same-content re-ask (the engine asks the SAME free chain
                # question again in a later window): re-answer after a beat
                if Time.get_ticks_msec() - _answered_at < 1000:
                        return
        # a rest window is running: HOLD idle prompts until the flow settled
        # (answering the idle command would end the turn prematurely)
        if (stage == "millennium_wait" or stage == "reload_wait" or stage == "turn2_wait") \
                        and int(prompt.get("id", -1)) == C.MSG_SELECT_IDLECMD:
                return
        _answered_prompt = prompt
        _answered_at = Time.get_ticks_msec()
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
                        # decode the disabled-flag bitmask (see
                        # selection.set_zone_selection): MZONE bit = seq,
                        # SZONE bit = 8+seq, +16 for the other player's row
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
                                print("[r70] FLOW1: activating millennium %d from hand (activatable[%d])"
                                                % [int(entry.get("code", 0)), i])
                                _start_flow()
                                driver.respond_command(5, i)
                                stage = "millennium_wait"
                                return
                print("[r70] FLOW1: NO millennium hand activatable! hand=%s chains=%s"
                                % [_hand_codes(0), activatable])
                driver.respond_command(7, 0)
                return
        if stage == "reload":
                for i in activatable.size():
                        var entry: Dictionary = activatable[i]
                        if int(entry.get("code", 0)) == RELOAD \
                                        and int(entry.get("loc", -1)) & ~C.LOCATION_OVERLAY == C.LOCATION_HAND:
                                hand_before_reload = (driver.state.zones[0][C.LOCATION_HAND] as Array).duplicate()
                                print("[r70] FLOW2: activating Reload (activatable[%d]); hand=%s"
                                                % [i, _hand_codes(0)])
                                _start_flow()
                                driver.respond_command(5, i)
                                stage = "reload_wait"
                                return
                print("[r70] FLOW2: NO Reload activatable (hand=%s) chains=%s" % [_hand_codes(0), activatable])
                driver.respond_command(7, 0)
                stage = "turn2"
                return
        if stage == "turn2":
                # my turn-2 idle arrived: the draw already played. report + finish
                driver.respond_command(7, 0)
                stage = "done"
                _finish()
                return
        if bool(prompt.get("to_ep", false)):
                driver.respond_command(7, 0)
        elif bool(prompt.get("to_bp", false)):
                driver.respond_command(6, 0)
        else:
                driver.respond_command(7, 0)


func _start_flow() -> void:
        wc.reset()
        sampling = true
        settle = 0.0
        rest_left = -1.0    # armed only by the flow's end marker
        msg_mark = msg_log.size()
        reload_returns = []


## the flow's END MARKER arrived (CHAIN_END for the two activations, the
## turn-2 DRAW for the plain draw): sample the row until it rests (or a
## bounded window passes), then report.
func _begin_rest() -> void:
        rest_left = 2.0


func _flow_resting() -> bool:
        for card in (driver.state.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv != null and cv.is_animating():
                        return false
        return true


func _on_flow_settled() -> void:
        flow_messages = msg_log.slice(msg_mark)
        if stage == "millennium_wait":
                _report_millennium()
                stage = "reload"
        elif stage == "reload_wait":
                _report_reload()
                # end my turn; wait for the dummy's turn, then MY turn-2 draw
                stage = "turn2"
        elif stage == "turn2_wait":
                _report_turn2()
                _finish()


func _report_millennium() -> void:
        print("[r70] FLOW1 REPORT (millennium placement) =========")
        print("[r70] messages: ", " | ".join(flow_messages))
        print("[r70] hand waves counted: %d" % wc.waves)
        var st = driver.state
        print("[r70] state hand0 after: %s" % [_hand_codes(0)])
        # every card resting on its solved slot?
        var off := 0
        for card in (st.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                var pi := view.presented_hand_index(0, card)
                var slot: Vector3 = view._hand_slot_at(0, pi,
                                view.presented_hand_cards(0).size())
                if cv.position.distance_to(slot) > 0.06:
                        off += 1
                        print("[r70]   off-slot: code=%d at %s want %s (pi=%d)"
                                        % [int(card.code), cv.position, slot, pi])
        print("[r70] cards off solved slots: %d" % off)
        # the presented order vs the state order (did the resort APPLY?)
        var pres: Array = []
        for card in view.presented_hand_cards(0):
                pres.append(int(card.code))
        print("[r70] presented order: %s" % [pres])
        # SZONE check: any millennium card placed?
        var szone: Array = []
        for card in (st.zones[0][C.LOCATION_SZONE] as Array):
                if card != null:
                        szone.append(int(card.code))
        print("[r70] SZONE0: %s" % [szone])


func _report_reload() -> void:
        print("[r70] FLOW2 REPORT (reload deck-return) =========")
        print("[r70] messages: ", " | ".join(flow_messages))
        print("[r70] hand waves counted: %d" % wc.waves)
        var st = driver.state
        print("[r70] state hand0 after: %s deck0=%d" % [_hand_codes(0),
                        (st.zones[0][C.LOCATION_DECK] as Array).size()])
        # every pre-reload hand card: where is it now?
        for card in hand_before_reload:
                var loc_name: String = {C.LOCATION_DECK: "DECK", C.LOCATION_HAND: "HAND",
                                C.LOCATION_GRAVE: "GRAVE", C.LOCATION_SZONE: "SZONE"}.get(
                                card.loc, str(card.loc))
                var cv: DuelCardView = view._views.get(card, null)
                var vinfo := "NO VIEW"
                if cv != null:
                        var deck_slot: Vector3 = view._stack_position(0, C.LOCATION_DECK,
                                        int(card.seq), false) if card.loc == C.LOCATION_DECK else Vector3.ZERO
                        vinfo = "loc=%d at %s (deck-slot %s, off %s) anim=%s" % [int(cv.loc),
                                        cv.position, deck_slot,
                                        cv.position.distance_to(deck_slot), cv.is_animating()]
                print("[r70]   pre-reload card %d: state loc=%s seq=%d | %s"
                                % [int(card.code), loc_name, int(card.seq), vinfo])
        # drawn-back cards: same objects as returned?
        var hand_now: Array = st.zones[0][C.LOCATION_HAND]
        for i in hand_now.size():
                var card = hand_now[i]
                var same_obj := hand_before_reload.has(card)
                var cv: DuelCardView = view._views.get(card, null)
                var pos_str := "NO VIEW"
                if cv != null:
                        pos_str = "%s anim=%s" % [cv.position, cv.is_animating()]
                print("[r70]   hand[%d]=%d same_obj_as_before=%s %s"
                                % [i, int(card.code), same_obj, pos_str])
        # deck badge
        var badge: Label3D = view._pile_badges.get("0/%d" % C.LOCATION_DECK, null)
        print("[r70]   deck badge=%s (state %d)" % [badge.text if badge != null else "?",
                        (st.zones[0][C.LOCATION_DECK] as Array).size()])
        # the engine's true deck order vs the mirror (query it directly)
        var block: PackedByteArray = driver.duel.query_location(0, C.LOCATION_DECK, C.QUERY_CODE)
        var decoded: Array = DuelState.decode_location(block)
        var eng_codes: Array = []
        for entry in decoded:
                eng_codes.append(int((entry as Dictionary).get("code", 0)) if entry != null else -1)
        var mirror_codes: Array = []
        for card in (st.zones[0][C.LOCATION_DECK] as Array):
                mirror_codes.append(int(card.code))
        print("[r70]   engine deck codes: %s" % [eng_codes])
        print("[r70]   mirror deck codes: %s" % [mirror_codes])


func _report_turn2() -> void:
        print("[r70] FLOW3 REPORT (turn-2 plain draw) =========")
        print("[r70] messages: ", " | ".join(flow_messages))
        print("[r70] hand waves counted: %d" % wc.waves)
        var st = driver.state
        var hand: Array = st.zones[0][C.LOCATION_HAND]
        if not hand.is_empty():
                var card = hand[hand.size() - 1]
                var cv: DuelCardView = view._views.get(card, null)
                if cv != null:
                        var pi := view.presented_hand_index(0, card)
                        var slot: Vector3 = view._hand_slot_at(0, pi,
                                        view.presented_hand_cards(0).size())
                        print("[r70] drawn card %d landed at %s; solved slot %s (off %s) pi=%d n=%d"
                                        % [int(card.code), cv.position, slot,
                                        cv.position.distance_to(slot), pi,
                                        view.presented_hand_cards(0).size()])
                else:
                        print("[r70] drawn card %d has NO view" % int(card.code))
        print("[r70] hand0 now: %s" % [_hand_codes(0)])


func _finish() -> void:
        AppSettings.set_setting("duel_anim_speed", _probe_speed_prev)
        if driver.debug != null:
                var path := driver.debug.dump_jsonl()
                print("[r70] debug jsonl: %s" % path)
        print("[r70] retries=%d" % retries)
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
                        line += " p=%d codes=%s" % [int(e.get("player", 0)),
                                        str(e.get("codes", []))]
                C.MSG_SHUFFLE_DECK:
                        line += " p=%d" % int(e.get("player", 0))
                C.MSG_DRAW:
                        var cards: Array = e.get("cards", [])
                        var codes: Array = []
                        for c in cards:
                                codes.append(int(c.get("code", 0)))
                        line += " p=%d n=%d codes=%s" % [int(e.get("player", 0)),
                                        cards.size(), str(codes)]
                        if stage == "turn2_wait" and int(e.get("player", 0)) == 0:
                                _begin_rest()
                C.MSG_CONFIRM_CARDS:
                        line += " p=%d n=%d" % [int(e.get("player", 0)),
                                        (e.get("cards", []) as Array).size()]
                C.MSG_CHAINING:
                        line += " code=%d" % int(e.get("code", 0))
                C.MSG_NEW_TURN:
                        line += " p=%d" % int(e.get("player", 0))
                        if stage == "turn2" and int(e.get("player", 0)) == 0:
                                # MY turn 2: the draw is about to play - sample it
                                _start_flow()
                                stage = "turn2_wait"
                C.MSG_CHAIN_END:
                        if stage == "millennium_wait" or stage == "reload_wait":
                                _begin_rest()
                C.MSG_RETRY:
                        retries += 1
                        line += " #%d" % retries
                _:
                        pass
        print("[r70] msg: ", line)
        msg_log.append(line)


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


var _snap_acc := 0.0
var _snap_last := ""


## 4Hz evolution logger during a sampled flow: presented / state / row
## positions / animating cards - the whole hand pipeline per snapshot.
func _snap_log(dt: float) -> void:
        _snap_acc += dt
        if _snap_acc < 0.25:
                return
        _snap_acc = 0.0
        var st = driver.state
        var pres: Array = []
        for card in view.presented_hand_cards(0):
                pres.append(int(card.code))
        var state_codes: Array = []
        var state_seq: Array = []
        for card in (st.zones[0][C.LOCATION_HAND] as Array):
                state_codes.append(int(card.code))
                state_seq.append(int(card.seq))
        var row: Array = []
        var anims: Array = []
        var row_pairs: Array = []
        for card in (st.zones[0][C.LOCATION_HAND] as Array):
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null:
                        continue
                row_pairs.append([cv.position.x, int(card.code)])
                if cv.is_animating():
                        anims.append(int(card.code))
        row_pairs.sort_custom(func(a, b): return a[0] < b[0])
        for pair in row_pairs:
                row.append(pair[1])
        var snap := "pres=%s state=%s seq=%s row=%s anim=%s q=%d tlA=%s lead=%s" % [
                pres, state_codes, state_seq, row, anims,
                scene._event_queue.size(), view._timeline_ahead,
                scene.view.anim != null]
        if snap != _snap_last:
                _snap_last = snap
                print("[r70] snap: ", snap)


func _loc_str(loc: Dictionary) -> String:
        var names := {C.LOCATION_DECK: "DECK", C.LOCATION_HAND: "HAND",
                        C.LOCATION_MZONE: "MZONE", C.LOCATION_SZONE: "SZONE",
                        C.LOCATION_GRAVE: "GRAVE", C.LOCATION_REMOVED: "BANISH",
                        C.LOCATION_EXTRA: "EXTRA"}
        var l := int(loc.get("loc", 0)) & ~C.LOCATION_OVERLAY
        return "%s:%d:%d" % [names.get(l, str(l)), int(loc.get("con", 0)),
                        int(loc.get("seq", 0))]


class WaveCounter:
        var waves := 0
        var was_animating := false

        func reset() -> void:
                waves = 0
                was_animating = false

        func sample(v: DuelView3D, p: int) -> void:
                var anim := false
                for card in (v.state.zones[p][C.LOCATION_HAND] as Array):
                        var cv: DuelCardView = v._views.get(card, null)
                        if cv != null and cv.is_animating():
                                anim = true
                                break
                if anim and not was_animating:
                        waves += 1
                was_animating = anim
