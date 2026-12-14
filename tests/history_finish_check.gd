# ROUND 32 headless check: the HISTORY record + the finish states:
#   godot --headless --path . res://tests/history_finish_check.tscn
#
#   1. History: a REAL engine flow (Trade-In discards Sengenjin as its
#      cost, then the Golem is summoned) is recorded - every line names
#      cards by NAME AND PASSCODE, the cost discard carries the true
#      cause text, and save_as() writes a readable file into
#      user://history/.
#   2. Finish states: MSG_WIN with reason 3 (effect win) captures the
#      winning card (win_cause_code), deck-out / LP0 decode through the
#      WIN_REASONS table.
#   3. Surrender: the driver stops the duel and reports
#      winner=opponent / reason=4 (surrendered) through the same
#      duel_finished path the finish panel listens to.
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const TRADE_IN := 38120068
const SENGENJIN := 38775407
const GOLEM := 74169516
const BLUE_EYES := 89631139
const A_FORCES := 403847

var checks := 0
var failures: Array[String] = []


func _ready() -> void:
        _check_history()
        _check_finish_states()
        _check_surrender()
        print("history/finish checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[hfc] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s: got %s, want %s" % [what, str(got), str(want)])


func _true(what: String, got) -> void:
        checks += 1
        if not got:
                failures.append(what)


func _contains(what: String, lines: Array, needle: String) -> void:
        checks += 1
        for l in lines:
                if str(l).contains(needle):
                        return
        failures.append("%s: no line contains '%s'" % [what, needle])


# ============================================================
# 1. the history record of a real engine flow
# ============================================================

func _check_history() -> void:
        var duel = ClassDB.instantiate("OcgDuel")
        if duel == null:
                failures.append("engine unavailable")
                return
        var codes: Array[int] = [SENGENJIN, TRADE_IN, GOLEM, A_FORCES, BLUE_EYES]
        var arrays: Dictionary = CardDatabase.get_ocg_feed_arrays_for(codes)
        duel.feed_cards_batch(arrays["codes"], arrays["aliases"], arrays["types"],
                        arrays["levels"], arrays["attributes"], arrays["races"],
                        arrays["attacks"], arrays["defenses"], arrays["setcodes"])
        var roots := PackedStringArray()
        for path in ["res://script", "user://script"]:
                if DirAccess.dir_exists_absolute(path):
                        roots.append(ProjectSettings.globalize_path(path))
        duel.set_script_roots(roots)
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE | C.DUEL_ATTACK_FIRST_TURN
        duel.recreate(7, flags, 8000, 0, 0, 8000, 0, 0, false)
        for pl in [[0, SENGENJIN, C.LOCATION_HAND, 0, C.POS_FACEDOWN],
                        [0, TRADE_IN, C.LOCATION_HAND, 1, C.POS_FACEDOWN],
                        [0, GOLEM, C.LOCATION_HAND, 2, C.POS_FACEDOWN],
                        [0, A_FORCES, C.LOCATION_HAND, 3, C.POS_FACEDOWN],
                        [0, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                        [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                        [0, BLUE_EYES, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK],
                        [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK]]:
                duel.new_card(int(pl[0]), 0, int(pl[1]), int(pl[0]), int(pl[2]), int(pl[3]), int(pl[4]))
        duel.start_duel()

        var events: Array = []
        _drive(duel, events)
        duel.destroy()

        # replay the stream into a real state mirror + the history
        var state = load("res://gdscripts/duel/DuelState.gd").new(flags, 0)
        state.seed_zone_card(0, SENGENJIN, C.LOCATION_HAND, 0, C.POS_FACEDOWN)
        state.seed_zone_card(0, TRADE_IN, C.LOCATION_HAND, 1, C.POS_FACEDOWN)
        state.seed_zone_card(0, GOLEM, C.LOCATION_HAND, 2, C.POS_FACEDOWN)
        state.seed_zone_card(0, A_FORCES, C.LOCATION_HAND, 3, C.POS_FACEDOWN)
        state.seed_zone_card(0, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK)
        state.seed_deck_card(0, BLUE_EYES, false)
        state.seed_deck_card(0, BLUE_EYES, false)
        state.seed_deck_card(1, BLUE_EYES, false)
        var history = load("res://gdscripts/duel/duel_history.gd").new()
        history.side_names = ["You", "Opponent"]
        history.begin({"mode": "single", "format": "MR5", "lp": 8000, "hand": 0,
                        "deck_path": "res://deck/test.ydk"})
        for e in events:
                state.apply_event(e)
        history.record_events(events, state)

        # every card named by NAME AND PASSCODE
        _contains("Trade-In named with passcode", history.lines, "Trade-In (38120068)")
        _contains("Sengenjin named with passcode", history.lines,
                        "Sengenjin Wakes from a Millennium (38775407)")
        _contains("Golem named with passcode", history.lines,
                        "Golem that Guards the Millennium Treasures (74169516)")
        # the cost discard carries its true cause
        _contains("the cost discard line carries the cause text", history.lines,
                        "Discarded as a cost - Trade-In (38120068)")
        # the summon is recorded
        _contains("a summon is recorded", history.lines, "Summon")
        # LP / phase lines exist
        _contains("a phase line is recorded", history.lines, "Phase")
        # save it
        var path: String = history.save_as("history_check_duel")
        _true("save_as returned a path", not path.is_empty())
        if not path.is_empty():
                _true("the record file exists", FileAccess.file_exists(path))
                var text := FileAccess.get_file_as_string(path)
                _true("the saved record contains the activation",
                                text.contains("Trade-In (38120068)"))
                _true("the saved record contains the header",
                                text.contains("=== Duel record"))


## Drives the scripted flow (same responder pattern as cost_cause_probe).
func _drive(duel, events: Array) -> void:
        var step := 0
        var guard := 0
        while guard < 200:
                guard += 1
                var status: int = duel.process()
                var buffer: PackedByteArray = duel.get_message()
                if buffer.size() > 0:
                        events.append_array(M.parse(buffer))
                if status == C.STATUS_END:
                        return
                if status == C.STATUS_AWAITING:
                        var prompt := {}
                        for e in events:
                                if _is_select(e["id"]):
                                        prompt = e
                        if prompt.is_empty():
                                return
                        match int(prompt["id"]):
                                C.MSG_SELECT_IDLECMD:
                                        var chains: Array = prompt.get("chains", [])
                                        var idx := -1
                                        var code := A_FORCES if step == 0 else TRADE_IN
                                        for i in chains.size():
                                                if int((chains[i] as Dictionary).get("code", 0)) == code:
                                                        idx = i
                                        if idx >= 0 and step < 2:
                                                step += 1
                                                duel.set_response(M.resp_command(5, idx))
                                        else:
                                                var summonable: Array = prompt.get("summonable", [])
                                                var sidx := -1
                                                for i in summonable.size():
                                                        if int((summonable[i] as Dictionary).get("code", 0)) == GOLEM:
                                                                sidx = i
                                                if sidx >= 0:
                                                        duel.set_response(M.resp_command(0, sidx))
                                                else:
                                                        duel.set_response(M.resp_command(7))
                                C.MSG_SELECT_CARD:
                                        var cards: Array = prompt.get("cards", [])
                                        var idxs: Array[int] = []
                                        for i in cards.size():
                                                if int((cards[i] as Dictionary).get("code", 0)) == SENGENJIN:
                                                        idxs.append(i)
                                                        break
                                        if idxs.is_empty() and not cards.is_empty():
                                                idxs.append(0)
                                        duel.set_response(M.resp_card_indices(idxs))
                                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                                        duel.set_response(M.resp_places(_first_places(prompt)))
                                C.MSG_SELECT_POSITION:
                                        var positions_r := int(prompt.get("positions", 1))
                                        var pick_r := positions_r & C.POS_FACEUP_ATTACK
                                        if pick_r == 0:
                                                pick_r = positions_r & C.POS_FACEUP_DEFENSE
                                        if pick_r == 0:
                                                pick_r = positions_r & C.POS_FACEDOWN_DEFENSE
                                        if pick_r == 0:
                                                pick_r = positions_r & C.POS_FACEDOWN_ATTACK
                                        duel.set_response(M.resp_i32(pick_r if pick_r != 0 else C.POS_FACEUP_ATTACK))
                                C.MSG_SELECT_TRIBUTE:
                                        var cards: Array = prompt.get("cards", [])
                                        var idxs: Array[int] = []
                                        for i in cards.size():
                                                if int((cards[i] as Dictionary).get("code", 0)) == BLUE_EYES:
                                                        idxs.append(i)
                                                        break
                                        if idxs.is_empty() and not cards.is_empty():
                                                idxs.append(0)
                                        duel.set_response(M.resp_card_indices(idxs))
                                C.MSG_SELECT_EFFECTYN:
                                        # optional triggers: decline
                                        duel.set_response(M.resp_i32(0))
                                C.MSG_SELECT_CHAIN:
                                        var chains: Array = prompt.get("chains", [])
                                        if chains.is_empty() and not bool(prompt.get("forced", false)):
                                                duel.set_response(M.resp_i32(-1))
                                        else:
                                                duel.set_response(M.resp_i32(0))
                                _:
                                        duel.set_response(M.resp_i32(0))


func _is_select(id: int) -> bool:
        return id in [C.MSG_SELECT_BATTLECMD, C.MSG_SELECT_IDLECMD, C.MSG_SELECT_EFFECTYN,
                        C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION, C.MSG_SELECT_CARD,
                        C.MSG_SELECT_CHAIN, C.MSG_SELECT_PLACE, C.MSG_SELECT_POSITION,
                        C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_COUNTER, C.MSG_SELECT_SUM,
                        C.MSG_SELECT_UNSELECT_CARD, C.MSG_SORT_CHAIN, C.MSG_SORT_CARD]


func _first_places(prompt: Dictionary) -> Array:
        var asked := int(prompt.get("player", 0))
        var flag := int(prompt.get("flag", 0))
        var count := int(prompt.get("count", 1))
        var picks: Array = []
        for region in 4:
                if picks.size() >= count:
                        break
                var loc := C.LOCATION_MZONE if region % 2 == 0 else C.LOCATION_SZONE
                var max_seq := 7 if region % 2 == 0 else 8
                var con := asked if region < 2 else 1 - asked
                for seq in max_seq:
                        if picks.size() >= count:
                                break
                        var bit := seq if loc == C.LOCATION_MZONE else 8 + seq
                        if con != asked:
                                bit += 16
                        if (flag & (1 << bit)) == 0:
                                picks.append({"con": con, "loc": loc, "seq": seq})
        return picks


# ============================================================
# 2. the finish states
# ============================================================

func _check_finish_states() -> void:
        var state = load("res://gdscripts/duel/DuelState.gd").new(C.DUEL_MODE_MR5, 0)
        # an effect win while a chain is live: the winning card is kept
        state.apply_event({"id": C.MSG_CHAINING, "name": "CHAINING", "code": 70913714,
                        "handler": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "trigger": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                        "desc": 0, "chain_count": 1})
        state.apply_event({"id": C.MSG_WIN, "name": "WIN", "player": 0, "reason": 3})
        _eq("effect win: winner", state.winner, 0)
        _eq("effect win: reason", state.win_reason, 3)
        _eq("effect win: the winning card is captured", state.win_cause_code, 70913714)
        # deck-out (reason 1) / LP zero (reason 2) decode through the table
        _eq("deck-out reason text", C.WIN_REASONS.get(1, ""), "opponent's deck ran out")
        _eq("LP-zero reason text", C.WIN_REASONS.get(2, ""), "LP dropped to 0")
        _eq("surrender reason text", C.WIN_REASONS.get(4, ""), "surrendered")


# ============================================================
# 3. surrender
# ============================================================

func _check_surrender() -> void:
        var driver = load("res://gdscripts/duel/DuelDriver.gd").new()
        driver.local_player = 0
        driver.duel = ClassDB.instantiate("OcgDuel")
        driver.state = load("res://gdscripts/duel/DuelState.gd").new(C.DUEL_MODE_MR5, 0)
        driver.running = true
        var finished_box := {"result": {}}
        driver.duel_finished.connect(func(r: Dictionary) -> void: finished_box["result"] = r)
        driver.surrender()
        var finished_result: Dictionary = finished_box["result"]
        _eq("surrender: the opponent wins", finished_result.get("winner", -1), 1)
        _eq("surrender: reason 4", finished_result.get("reason", -1), 4)
        _eq("surrender: the driver stopped", driver.running, false)
        driver.duel.destroy()
        driver.free()
