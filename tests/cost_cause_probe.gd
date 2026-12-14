# Cost-cause probe (DIAGNOSTIC + assertions) - the exact owner report:
#   godot --headless --path . res://tests/cost_cause_probe.tscn
#
# "a monster(38775407) card that discard as cost by spell card
#  (38120068) effect, it descipt it is sended by effect, but instead
#  the spell card it mentions first coninous spell activated or other
#  monster summoned(74169516) after"
#
# Reproduction against the REAL core + script pack:
#   1. activate a continuous spell (The A. Forces) - the "first
#      continuous spell activated" that used to get blamed
#   2. activate Trade-In, discard Sengenjin (level 8) as its COST,
#      draw 2
#   3. tribute-summon the Golem (using the on-field Blue-Eyes) - the
#      "other monster summoned after" that used to get blamed
#   4. assert the grave causes on a REAL DuelState mirror fed with
#      the live event stream:
#        - Sengenjin: cause = Trade-In (was: the continuous spell or
#          the Golem), reason REASON_COST|REASON_DISCARD ->
#          "Discarded as a cost - Trade-In"
#        - Blue-Eyes tribute: cause = the Golem (the tribute path)
#   5. print the RAW event order (CHAINING before the cost MOVE -
#      processor.cpp AddChain: step 2 writes MSG_CHAINING, step 6 pays
#      the cost) as the engine-order ground truth.
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const TRADE_IN := 38120068
const SENGENJIN := 38775407
const GOLEM := 74169516
const BLUE_EYES := 89631139
const A_FORCES := 403847           # continuous spell (harmless)

var log: Array[String] = []
var duel = null
var step := 0                       # 0: activate A. Forces, 1: activate
                                    # Trade-In, 2: summon the Golem,
                                    # then always pass
var checks := 0
var failures: Array[String] = []


func _ready() -> void:
        _probe_cost_cause()
        for line in log:
                print(line)
        print("cost-cause checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[ccp] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _p(text: String) -> void:
        log.append(text)


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s: got %s, want %s" % [what, str(got), str(want)])


# ============================================================
# harness (same shape as trigger_probe.gd)
# ============================================================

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
        var status: int = duel.recreate(7, flags, 8000, 0, 0, 8000, 0, 0, false)
        if status != 0:
                return false
        for pl in places:
                duel.new_card(int(pl[0]), 0, int(pl[1]), int(pl[0]),
                                int(pl[2]), int(pl[3]), int(pl[4]))
        duel.start_duel()
        return true


func _script_roots() -> PackedStringArray:
        var roots := PackedStringArray()
        for path in ["res://script", "user://script"]:
                if DirAccess.dir_exists_absolute(path):
                        roots.append(ProjectSettings.globalize_path(path))
        return roots


func _pump(events: Array, budget: int) -> void:
        var guard := 0
        while budget > 0 and guard < 400:
                guard += 1
                var status: int = duel.process()
                var buffer: PackedByteArray = duel.get_message()
                if buffer.size() > 0:
                        events.append_array(M.parse(buffer))
                if status == C.STATUS_END:
                        return
                if status == C.STATUS_AWAITING:
                        var prompt := _last_prompt(events)
                        if prompt.is_empty():
                                _p("  !! awaiting WITHOUT a prompt")
                                return
                        budget -= 1
                        if not _answer(prompt):
                                return


func _last_prompt(events: Array) -> Dictionary:
        var found := {}
        for e in events:
                if _is_select(e["id"]):
                        found = e
        return found


func _is_select(id: int) -> bool:
        return id in [C.MSG_SELECT_BATTLECMD, C.MSG_SELECT_IDLECMD, C.MSG_SELECT_EFFECTYN,
                        C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION, C.MSG_SELECT_CARD,
                        C.MSG_SELECT_CHAIN, C.MSG_SELECT_PLACE, C.MSG_SELECT_POSITION,
                        C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_COUNTER, C.MSG_SELECT_SUM,
                        C.MSG_SELECT_UNSELECT_CARD, C.MSG_SORT_CHAIN, C.MSG_SORT_CARD]


## The scripted scenario driver: one action per step.
func _answer(prompt: Dictionary) -> bool:
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        var chains: Array = prompt.get("chains", [])
                        match step:
                                0:
                                        # activate the continuous spell from hand
                                        var dbg: Array[int] = []
                                        for ch in chains:
                                                dbg.append(int((ch as Dictionary).get("code", 0)))
                                        _p("  first IDLECMD chains: %s (player %d)" % [str(dbg), int(prompt.get("player", -1))])
                                        var idx := _chain_index(chains, A_FORCES)
                                        if idx < 0:
                                                _p("  !! A. Forces not activatable")
                                                step = 99
                                                duel.set_response(M.resp_command(7))
                                                return true
                                        step = 1
                                        duel.set_response(M.resp_command(5, idx))
                                1:
                                        # activate Trade-In from hand
                                        var idx := _chain_index(chains, TRADE_IN)
                                        if idx < 0:
                                                _p("  !! Trade-In not activatable")
                                                step = 99
                                                duel.set_response(M.resp_command(7))
                                                return true
                                        step = 2
                                        duel.set_response(M.resp_command(5, idx))
                                2:
                                        # tribute-summon the Golem
                                        var summonable: Array = prompt.get("summonable", [])
                                        var idx := -1
                                        for i in summonable.size():
                                                if int((summonable[i] as Dictionary).get("code", 0)) == GOLEM:
                                                        idx = i
                                        if idx < 0:
                                                _p("  !! Golem not summonable")
                                                step = 99
                                                duel.set_response(M.resp_command(7))
                                                return true
                                        step = 3
                                        duel.set_response(M.resp_command(0, idx))
                                _:
                                        duel.set_response(M.resp_command(7))
                C.MSG_SELECT_CARD:
                        # Trade-In's discard: pick Sengenjin (the level 8)
                        var cards: Array = prompt.get("cards", [])
                        var idxs: Array[int] = []
                        var picked := false
                        for i in cards.size():
                                if int((cards[i] as Dictionary).get("code", 0)) == SENGENJIN and not picked:
                                        idxs.append(i)
                                        picked = true
                        if not picked and not cards.is_empty():
                                idxs.append(0)
                        duel.set_response(M.resp_card_indices(idxs))
                C.MSG_SELECT_TRIBUTE:
                        # the Golem's tribute: give the Blue-Eyes
                        var cards: Array = prompt.get("cards", [])
                        var idxs: Array[int] = []
                        var picked := false
                        for i in cards.size():
                                if int((cards[i] as Dictionary).get("code", 0)) == BLUE_EYES and not picked:
                                        idxs.append(i)
                                        picked = true
                        if not picked and not cards.is_empty():
                                for i in mini(int(prompt.get("min", 1)), cards.size()):
                                        idxs.append(i)
                        duel.set_response(M.resp_card_indices(idxs))
                C.MSG_SELECT_EFFECTYN:
                        # optional triggers: decline (keep Sengenjin in the
                        # grave so its cause badge is assertable)
                        duel.set_response(M.resp_i32(0))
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
                C.MSG_SELECT_YESNO:
                        duel.set_response(M.resp_i32(0))
                _:
                        duel.set_response(M.resp_i32(0))
        return true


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


func _chain_index(chains: Array, code: int) -> int:
        for i in chains.size():
                if int((chains[i] as Dictionary).get("code", 0)) == code:
                        return i
        return -1


# ============================================================
# the probe
# ============================================================

func _probe_cost_cause() -> void:
        _p("=== cost cause: Trade-In discards Sengenjin, Golem summoned after")
        var events: Array = []
        var ok := _make_duel([
                        [0, SENGENJIN, C.LOCATION_HAND, 0, C.POS_FACEDOWN],
                        [0, TRADE_IN, C.LOCATION_HAND, 1, C.POS_FACEDOWN],
                        [0, GOLEM, C.LOCATION_HAND, 2, C.POS_FACEDOWN],
                        [0, A_FORCES, C.LOCATION_HAND, 3, C.POS_FACEDOWN],
                        [0, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                        [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                        [0, BLUE_EYES, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK],
                        [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        _pump(events, 20)
        duel.destroy()
        duel = null

        # ---- the RAW order printout (engine ground truth) ----
        _p("  raw order:")
        for e in events:
                if e["id"] in [C.MSG_CHAINING, C.MSG_MOVE, C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_CHAIN_END]:
                        if e["id"] == C.MSG_MOVE:
                                _p("    MOVE %d %s->%s reason 0x%x" % [int(e.get("code", 0)),
                                                _loc(int((e.get("from", {}) as Dictionary).get("loc", 0))),
                                                _loc(int((e.get("to", {}) as Dictionary).get("loc", 0))),
                                                int(e.get("reason", 0))])
                        elif e["id"] == C.MSG_CHAINING:
                                _p("    CHAINING %d" % int(e.get("code", 0))
                                                + "  <- the consumer's chain link")
                        elif e["id"] == C.MSG_SUMMONING or e["id"] == C.MSG_SPSUMMONING:
                                _p("    SUMMONING %d" % int(e.get("code", 0)))
                        else:
                                _p("    CHAIN_END")

        # ---- feed a REAL DuelState mirror with the whole stream ----
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE | C.DUEL_ATTACK_FIRST_TURN
        var state = load("res://gdscripts/duel/DuelState.gd").new(flags, 0)
        state.seed_zone_card(0, SENGENJIN, C.LOCATION_HAND, 0, C.POS_FACEDOWN)
        state.seed_zone_card(0, TRADE_IN, C.LOCATION_HAND, 1, C.POS_FACEDOWN)
        state.seed_zone_card(0, GOLEM, C.LOCATION_HAND, 2, C.POS_FACEDOWN)
        state.seed_zone_card(0, A_FORCES, C.LOCATION_HAND, 3, C.POS_FACEDOWN)
        state.seed_zone_card(0, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK)
        state.seed_deck_card(0, BLUE_EYES, false)
        state.seed_deck_card(0, BLUE_EYES, false)
        state.seed_deck_card(1, BLUE_EYES, false)
        for e in events:
                state.apply_event(e)

        # ---- assertions on the grave entries ----
        var sengenjin = state.find_first(C.LOCATION_GRAVE, SENGENJIN)
        var traded_in := sengenjin != null
        _eq("Sengenjin landed in the grave (cost discarded)", traded_in, true)
        if sengenjin != null:
                _eq("Sengenjin's cause card is Trade-In", sengenjin.cause_code, TRADE_IN)
                _eq("Sengenjin's reason bits", sengenjin.move_reason,
                                C.REASON_COST | C.REASON_DISCARD)
                var text := C.reason_text_full(sengenjin.move_reason, "Trade-In")
                _eq("Sengenjin's badge text", text, "Discarded as a cost - Trade-In")
        var tribute = state.find_first(C.LOCATION_GRAVE, BLUE_EYES)
        _eq("the tribute Blue-Eyes landed in the grave", tribute != null, true)
        if tribute != null:
                _eq("the tribute's cause card is the Golem", tribute.cause_code, GOLEM)
        var golem = state.find_first(C.LOCATION_MZONE, GOLEM)
        _eq("the Golem was summoned", golem != null, true)


func _loc(loc: int) -> String:
        return {C.LOCATION_HAND: "hand", C.LOCATION_MZONE: "mzone",
                        C.LOCATION_SZONE: "szone", C.LOCATION_GRAVE: "grave",
                        C.LOCATION_DECK: "deck", C.LOCATION_EXTRA: "extra",
                        C.LOCATION_REMOVED: "banished"}.get(loc, str(loc))
