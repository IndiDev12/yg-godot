# Activation probe for the reported "not able to activate" cards:
#   godot --headless --path . res://tests/activation_probe.tscn
#
#   1. Millennium Ankh (37613663 - "script found but not working"): its
#      script needs "The Phantom Exodia Incarnate" (83257450) in the
#      EXTRA deck + 5 SET_FORBIDDEN_ONE original-monster cards to
#      reveal. With the FULL setup the spell must appear in the idle
#      chain list, ACTIVATE, summon the Phantom - end-to-end against
#      the real core + script pack (script loads through the engine's
#      own register_card path - modern scripts (local s,id=GetID())
#      only work in the card context, never through a bare load_script).
#   2. The reported-scriptless cards (44694191, 30752324, 98476659,
#      25224340): in the CURRENT ProjectIgnis master pack these scripts
#      all EXIST - each is registered through the duel path and must
#      load with ZERO core errors (an older pack snapshot ships without
#      them: the client's scriptless reporting covers that case).
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const MILLENNIUM_ANKH := 37613663
const PHANTOM_EXODIA := 83257450      # "The Phantom Exodia Incarnate"
# the Forbidden One pieces under THIS cdb's passcodes (the 2026 cdb
# renumbered Exodia's head and two arms - the cdb is the truth here)
const EXODIA_HEAD := 33396948
const EXODIA_RARM := 70903634
const EXODIA_LARM := 7902349
const EXODIA_RLEG := 8124921
const EXODIA_LLEG := 44519536
const BLUE_EYES := 89631139

const REPORTED_SCRIPTLESS := [44694191, 30752324, 98476659, 25224340]

var log: Array[String] = []
var duel = null
var ankh_seen := false
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
        _probe_ankh()
        _probe_script_loads()
        for line in log:
                print(line)
        print("activation checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[ap] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _p(text: String) -> void:
        log.append(text)


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s: got %s, want %s" % [what, str(got), str(want)])


func _script_roots() -> PackedStringArray:
        var roots := PackedStringArray()
        for path in ["res://script", "user://script"]:
                if DirAccess.dir_exists_absolute(path):
                        roots.append(ProjectSettings.globalize_path(path))
        return roots


func _make_duel(places: Array) -> bool:
        duel = ClassDB.instantiate("OcgDuel")
        if duel == null:
                return false
        var codes: Array[int] = []
        for pl in places:
                codes.append(int(pl[1]))
        var arrays: Dictionary = CardDatabase.get_ocg_feed_arrays_for(codes)
        duel.feed_cards_batch(arrays["codes"], arrays["aliases"], arrays["types"],
                        arrays["levels"], arrays["attributes"], arrays["races"],
                        arrays["attacks"], arrays["defenses"], arrays["setcodes"])
        duel.set_script_roots(_script_roots())
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE | C.DUEL_ATTACK_FIRST_TURN
        if duel.recreate(7, flags, 8000, 0, 0, 8000, 0, 0, false) != 0:
                return false
        for pl in places:
                duel.new_card(int(pl[0]), 0, int(pl[1]), int(pl[0]),
                                int(pl[2]), int(pl[3]), int(pl[4]))
        duel.start_duel()
        return true


# ============================================================
# 1. Millennium Ankh end-to-end
# ============================================================

func _probe_ankh() -> void:
        _p("=== Millennium Ankh (37613663) with the full setup")
        var ankh_errors := 0
        var phantom_summoned := false
        var activated := false
        var ok := _make_duel([
                        [0, MILLENNIUM_ANKH, C.LOCATION_HAND, 0, C.POS_FACEDOWN],
                        [0, EXODIA_HEAD, C.LOCATION_HAND, 1, C.POS_FACEDOWN],
                        [0, EXODIA_RARM, C.LOCATION_HAND, 2, C.POS_FACEDOWN],
                        [0, EXODIA_LARM, C.LOCATION_HAND, 3, C.POS_FACEDOWN],
                        [0, EXODIA_RLEG, C.LOCATION_HAND, 4, C.POS_FACEDOWN],
                        [0, EXODIA_LLEG, C.LOCATION_HAND, 5, C.POS_FACEDOWN],
                        [0, PHANTOM_EXODIA, C.LOCATION_EXTRA, 0, C.POS_FACEUP_ATTACK],
                        [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                        [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        var guard := 0
        while guard < 80:
                guard += 1
                var status: int = duel.process()
                var buffer: PackedByteArray = duel.get_message()
                var events: Array = M.parse(buffer) if buffer.size() > 0 else []
                for e in events:
                        if e["id"] == C.MSG_SPSUMMONING and int(e.get("code", 0)) == PHANTOM_EXODIA:
                                phantom_summoned = true
                for line in duel.drain_logs():
                        if line.begins_with("0\t"):
                                ankh_errors += 1
                                _p("  core log: " + line)
                if status == C.STATUS_END:
                        break
                if status == C.STATUS_AWAITING:
                        var prompt := _last_prompt(events)
                        if prompt.is_empty():
                                break
                        match int(prompt["id"]):
                                C.MSG_SELECT_IDLECMD:
                                        var chains: Array = prompt.get("chains", [])
                                        if not activated:
                                                var dbg: Array[int] = []
                                                for ch in chains:
                                                        dbg.append(int((ch as Dictionary).get("code", 0)))
                                                _p("  first IDLECMD chains: %s" % str(dbg))
                                        var idx := -1
                                        for i in chains.size():
                                                if int((chains[i] as Dictionary).get("code", 0)) == MILLENNIUM_ANKH:
                                                        idx = i
                                                        ankh_seen = true
                                        if idx >= 0 and not activated:
                                                activated = true
                                                duel.set_response(M.resp_command(5, idx))
                                        else:
                                                duel.set_response(M.resp_command(7))
                                C.MSG_SELECT_CARD:
                                        # the Phantom to summon (first pick)
                                        duel.set_response(M.resp_card_indices([0]))
                                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                                        duel.set_response(M.resp_places(_first_enabled_places(prompt)))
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
                                C.MSG_SELECT_CHAIN:
                                        duel.set_response(M.resp_i32(-1))
                                _:
                                        duel.set_response(M.resp_i32(0))
        _eq("Millennium Ankh script loads with zero core errors", ankh_errors, 0)
        _eq("Millennium Ankh offered in the idle chain list", ankh_seen, true)
        _eq("Millennium Ankh activated and summoned the Phantom Exodia",
                        phantom_summoned, true)
        _p("  ankh offered: %s  phantom summoned: %s  core errors: %d"
                        % [str(ankh_seen), str(phantom_summoned), ankh_errors])
        duel.destroy()
        duel = null


func _last_prompt(events: Array) -> Dictionary:
        var found := {}
        for e in events:
                if e["id"] in [C.MSG_SELECT_BATTLECMD, C.MSG_SELECT_IDLECMD, C.MSG_SELECT_EFFECTYN,
                                C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION, C.MSG_SELECT_CARD,
                                C.MSG_SELECT_CHAIN, C.MSG_SELECT_PLACE, C.MSG_SELECT_POSITION,
                                C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_COUNTER, C.MSG_SELECT_SUM,
                                C.MSG_SELECT_UNSELECT_CARD, C.MSG_SORT_CHAIN, C.MSG_SORT_CARD]:
                        found = e
        return found


## The first enabled zone(s) from the ASKED player's perspective (same
## helper as ritual_unselect_check).
func _first_enabled_places(prompt: Dictionary) -> Array:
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
# 2. the reported-scriptless cards through the DUEL path
# ============================================================

func _probe_script_loads() -> void:
        _p("=== reported-scriptless cards vs the CURRENT master pack (duel path)")
        for code in REPORTED_SCRIPTLESS:
                var errors := 0
                var err_lines: Array[String] = []
                var ok := _make_duel([
                                [0, code, C.LOCATION_HAND, 0, C.POS_FACEDOWN],
                                [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                                [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                ])
                if not ok:
                        _p("  setup FAILED for %d" % code)
                        failures.append("setup failed for %d" % code)
                        checks += 1
                        continue
                for i in 4:
                        duel.process()
                        for line in duel.drain_logs():
                                if line.begins_with("0\t"):
                                        errors += 1
                                        err_lines.append(line)
                _eq("c%d registers clean through the duel path (current pack)" % code,
                                errors, 0)
                _p("  c%d: core errors %d %s" % [code, errors,
                                "" if err_lines.is_empty() else "-> " + err_lines[0]])
                duel.destroy()
                duel = null
