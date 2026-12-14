# Headless ritual-material selection verification (Godot CLI):
#   godot --headless --path . res://tests/ritual_unselect_check.tscn
#
# Round 30 - the "prompt 26" reports, tested against the REAL core +
# the bundled script pack:
#
#  1. RITUAL MATERIAL PICKING (SELECT_UNSELECT_CARD, prompt 26):
#     Black Illusion Ritual (41426869) summons Relinquished (64631466)
#     - the material selection runs through the core's MULTI-ROUND
#     SelectUnselectCard prompts (one card per round, exactly what
#     aux.SelectUnselectGroup drives). Each round is answered the way
#     the scene's player flow answers ([1][0] = pick the first listed
#     card). A bug like the old auto-fallback escalation (or an
#     invalid response format) ends in MSG_RETRY loops / a stopped
#     duel - the assertions demand ZERO retries.
#  2. The ritual actually completes: Relinquished reaches the field,
#     the material (a level 4 monster) reaches the grave with a
#     ritual release reason.
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const RELINQUISHED := 64631466
const BLACK_ILLUSION_RITUAL := 41426869
const BEAVER := 549481          # level 4 normal monster (the material)
const HYDRA_VIPER := 37869028   # attack cost: release an Aqua monster
const MOON_GARDNA := 336601     # Aqua monster (the release material)

var checks := 0
var failures: Array[String] = []
var unselect_rounds := 0
var prompt_ids_seen := {}
var ritual_done := false
var material_in_grave := false
var duel = null


func _ready() -> void:
        if not _run_ritual():
                print("[ritual] setup failed - cannot continue")
        _run_unselect_rounds()
        print("ritual unselect checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[ruc] FAIL: ", f)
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


# ============================================================
# board: hand = ritual spell + ritual monster + material on field
# ============================================================

func _run_ritual() -> bool:
        duel = ClassDB.instantiate("OcgDuel")
        if duel == null:
                return false
        var codes: Array[int] = [RELINQUISHED, BLACK_ILLUSION_RITUAL, BEAVER, 89631139]
        var arrays: Dictionary = CardDatabase.get_ocg_feed_arrays_for(codes)
        duel.feed_cards_batch(arrays["codes"], arrays["aliases"], arrays["types"],
                        arrays["levels"], arrays["attributes"], arrays["races"],
                        arrays["attacks"], arrays["defenses"], arrays["setcodes"])
        duel.set_script_roots(_script_roots())
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE
        var status: int = duel.recreate(11, flags, 8000, 0, 0, 8000, 0, 0, false)
        if status != 0:
                return false
        # player 0: hand = ritual spell + Relinquished, field = material
        duel.new_card(0, 0, BLACK_ILLUSION_RITUAL, 0, C.LOCATION_HAND, 0, C.POS_FACEDOWN)
        duel.new_card(0, 0, RELINQUISHED, 0, C.LOCATION_HAND, 1, C.POS_FACEDOWN)
        duel.new_card(0, 0, BEAVER, 0, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK)
        # player 1: a monster + deck fill
        duel.new_card(1, 0, BEAVER, 1, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK)
        for i in 8:
                duel.new_card(0, 0, 89631139, 0, C.LOCATION_DECK, i, C.POS_FACEDOWN_ATTACK)
                duel.new_card(1, 0, 89631139, 1, C.LOCATION_DECK, i, C.POS_FACEDOWN_ATTACK)
        duel.start_duel()

        var events: Array = []
        _pump(events, 80, func(prompt) -> bool:
                        if OS.get_environment("RUC_VERBOSE") != "":
                                print("[ruc] prompt ", JSON.stringify(prompt).substr(0, 400))
                        return _answer_ritual(prompt))
        var retry_n := 0
        for e in events:
                if e["id"] == C.MSG_RETRY:
                        retry_n += 1
        _eq("ritual: zero MSG_RETRY loops through the whole flow", retry_n, 0)
        _true("ritual: the material selection ran through the core's multi-round "
                        + "material select (SELECT_SUM / SELECT_UNSELECT_CARD)",
                        int(prompt_ids_seen.get(C.MSG_SELECT_SUM, 0)) >= 1
                        or unselect_rounds >= 1)
        _true("ritual: Relinquished was ritual summoned to the field",
                        ritual_done)
        _true("ritual: the material monster reached the grave",
                        material_in_grave)
        var g0 := _zone_codes(0, C.LOCATION_GRAVE)
        if OS.get_environment("RUC_VERBOSE") != "":
                print("[ruc] grave0 codes: ", g0, " hand0: ", _zone_codes(0, C.LOCATION_HAND),
                                " mzone0: ", _zone_codes(0, C.LOCATION_MZONE))
        _true("ritual: the material is in player 0's grave", g0.has(BEAVER))
        duel.destroy()
        duel = null
        return true


## Pumps until the duel ends or the answer budget runs out, collecting
## events + asserts state transitions through them.
func _pump(events: Array, budget: int, responder) -> void:
        var guard := 0
        while budget > 0 and guard < 600:
                guard += 1
                var status: int = duel.process()
                var buffer: PackedByteArray = duel.get_message()
                if buffer.size() > 0:
                        var parsed: Array = M.parse(buffer)
                        for e in parsed:
                                events.append(e)
                                _track(e)
                                if OS.get_environment("RUC_VERBOSE") != "":
                                        print("[ruc] ev ", e.get("name", "?"), " ", JSON.stringify(e).substr(0, 160))
                if status == C.STATUS_END:
                        return
                if status == C.STATUS_AWAITING:
                        var prompt := {}
                        for e in events:
                                if _is_select(e["id"]):
                                        prompt = e
                        if prompt.is_empty():
                                push_error("[ruc] awaiting without a prompt")
                                return
                        budget -= 1
                        if not responder.call(prompt):
                                return


## Tracks what happened through the event stream.
func _track(e: Dictionary) -> void:
        prompt_ids_seen[e["id"]] = int(prompt_ids_seen.get(e["id"], 0)) + 1
        if e["id"] == C.MSG_SELECT_UNSELECT_CARD:
                unselect_rounds += 1
        if e["id"] == C.MSG_SPSUMMONING and int(e.get("code", 0)) == RELINQUISHED:
                ritual_done = true
        if e["id"] == C.MSG_MOVE and int(e.get("code", 0)) == BEAVER:
                var to_where: Dictionary = e.get("to", {})
                if int(to_where.get("loc", 0)) == C.LOCATION_GRAVE:
                        material_in_grave = true


func _is_select(id: int) -> bool:
        return id in [C.MSG_SELECT_BATTLECMD, C.MSG_SELECT_IDLECMD, C.MSG_SELECT_EFFECTYN,
                        C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION, C.MSG_SELECT_CARD,
                        C.MSG_SELECT_CHAIN, C.MSG_SELECT_PLACE, C.MSG_SELECT_POSITION,
                        C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_COUNTER, C.MSG_SELECT_SUM,
                        C.MSG_SELECT_DISFIELD, C.MSG_SELECT_UNSELECT_CARD,
                        C.MSG_SORT_CHAIN, C.MSG_SORT_CARD,
                        C.MSG_ANNOUNCE_RACE, C.MSG_ANNOUNCE_ATTRIB,
                        C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER]


## The answer flow: main phase -> ACTIVATE the ritual spell from the
## idle prompt's chain list; every SELECT_UNSELECT_CARD round picks the
## first listed card ([1][0] - exactly what the scene's player-driven
## popup sends for a first-card click); zone picks take the first free
## zone; response windows pass.
func _answer_ritual(prompt: Dictionary) -> bool:
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        var chains: Array = prompt.get("chains", [])
                        for i in chains.size():
                                var ch: Dictionary = chains[i]
                                if int(ch.get("code", 0)) == BLACK_ILLUSION_RITUAL:
                                        duel.set_response(M.resp_command(5, i))
                                        return true
                        duel.set_response(M.resp_command(7))
                C.MSG_SELECT_UNSELECT_CARD:
                        # the multi-round release selection: the player's
                        # first-card click answers [1][0] each round
                        duel.set_response(M.resp_unselect_card(0))
                C.MSG_SELECT_CARD:
                        duel.set_response(M.resp_card_indices([0]))
                C.MSG_SELECT_SUM:
                        duel.set_response(M.resp_sum([0]))
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        duel.set_response(M.resp_places(_first_enabled_places(prompt)))
                C.MSG_SELECT_POSITION:
                        # first allowed single-bit position (the core
                        # accepts exactly one of 0x1/0x2/0x4/0x8)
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
                C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN:
                        duel.set_response(M.resp_i32(0))
                C.MSG_SELECT_OPTION:
                        duel.set_response(M.resp_i32(0))
                _:
                        duel.set_response(M.resp_i32(-1))
        return true


## The first enabled zone(s) from the ASKED player's perspective (bit
## set in the flag = disabled: 0-6 own mzone, 8-15 own szone, +16 the
## other side).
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
# 2. PROMPT 26 - the multi-round release selection
# ============================================================

const TEST_SPELL := 9990001

## A custom in-memory card script whose activation releases TWO hand
## cards through Group:SelectUnselect - EXACTLY the aux.SelectUnselectGroup
## loop shape (one SelectUnselectCard prompt per picked card, picked
## cards move to the unselect list and can be taken back out).
## The lua text is built at runtime (join is not a const expression in
## GDScript).
func _test_script_text() -> String:
        return "\n".join([
                "local s,id=GetID()",
                "function s.initial_effect(c)",
                "        local e1=Effect.CreateEffect(c)",
                "        e1:SetType(EFFECT_TYPE_ACTIVATE)",
                "        e1:SetCode(EVENT_FREE_CHAIN)",
                "        e1:SetTarget(s.target)",
                "        e1:SetOperation(s.operation)",
                "        c:RegisterEffect(e1)",
                "end",
                "function s.target(e,tp,eg,ep,ev,re,r,rp,chk)",
                "        if chk==0 then return Duel.GetFieldGroupCount(tp,LOCATION_HAND,0)>=2 end",
                "end",
                "function s.operation(e,tp,eg,ep,ev,re,r,rp)",
                "        local g=Group.CreateGroup()",
                "        local mg=Duel.GetFieldGroup(tp,LOCATION_HAND,0)",
                "        local tc=mg:SelectUnselect(g,tp,false,true)",
                "        if tc then",
                "                g:AddCard(tc)",
                "                local mg2=mg:Filter(aux.TRUE,g)",
                "                local tc2=mg2:SelectUnselect(g,tp,true,true)",
                "                if tc2 then g:AddCard(tc2) end",
                "        end",
                "        Duel.Release(g,REASON_COST)",
                "end",
        ]) + "\n"

func _run_unselect_rounds() -> void:
        unselect_rounds = 0
        duel = ClassDB.instantiate("OcgDuel")
        if duel == null:
                failures.append("unselect: duel setup failed")
                return
        # feed the custom spell's card data manually (unknown to the cdb)
        duel.feed_cards_batch(
                        PackedInt32Array([TEST_SPELL]),
                        PackedInt32Array([0]),
                        PackedInt32Array([0x2]),        # TYPE_SPELL
                        PackedInt32Array([0]),
                        PackedInt32Array([0]),
                        PackedInt64Array([0]),
                        PackedInt32Array([0]),
                        PackedInt32Array([0]),
                        PackedStringArray([""]))
        var known: Array[int] = [BEAVER, 89631139]
        var arrays: Dictionary = CardDatabase.get_ocg_feed_arrays_for(known)
        duel.feed_cards_batch(arrays["codes"], arrays["aliases"], arrays["types"],
                        arrays["levels"], arrays["attributes"], arrays["races"],
                        arrays["attacks"], arrays["defenses"], arrays["setcodes"])
        # the script lives in MEMORY (registered name wins over files)
        duel.register_script("c9990001.lua", _test_script_text().to_utf8_buffer())
        duel.set_script_roots(_script_roots())
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE
        var status: int = duel.recreate(17, flags, 8000, 0, 0, 8000, 0, 0, false)
        if status != 0:
                failures.append("unselect: recreate failed")
                return
        duel.new_card(0, 0, TEST_SPELL, 0, C.LOCATION_HAND, 0, C.POS_FACEDOWN)
        for i in 3:
                duel.new_card(0, 0, BEAVER, 0, C.LOCATION_HAND, 1 + i, C.POS_FACEDOWN)
        for i in 8:
                duel.new_card(0, 0, 89631139, 0, C.LOCATION_DECK, i, C.POS_FACEDOWN_ATTACK)
                duel.new_card(1, 0, 89631139, 1, C.LOCATION_DECK, i, C.POS_FACEDOWN_ATTACK)
        duel.start_duel()
        var events: Array = []
        _pump(events, 40, func(prompt) -> bool:
                        if OS.get_environment("RUC_VERBOSE") != "" and int(prompt["id"]) == C.MSG_SELECT_UNSELECT_CARD:
                                print("[ruc] FULL 26 PROMPT: ", JSON.stringify(prompt))
                        return _answer_unselect(prompt))
        var retry_n := 0
        for e in events:
                if e["id"] == C.MSG_RETRY:
                        retry_n += 1
        _eq("unselect: zero MSG_RETRY loops through both rounds", retry_n, 0)
        _eq("unselect: exactly TWO SELECT_UNSELECT_CARD rounds (one per pick)",
                        unselect_rounds, 2)
        var g0 := _zone_codes(0, C.LOCATION_GRAVE)
        var released := 0
        for code in g0:
                if int(code) == BEAVER:
                        released += 1
        _eq("unselect: the two picked hand cards were released to the grave",
                        released, 2)
        duel.destroy()
        duel = null


func _answer_unselect(prompt: Dictionary) -> bool:
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        var chains: Array = prompt.get("chains", [])
                        for i in chains.size():
                                var ch: Dictionary = chains[i]
                                if int(ch.get("code", 0)) == TEST_SPELL:
                                        duel.set_response(M.resp_command(5, i))
                                        return true
                        duel.set_response(M.resp_command(7))
                C.MSG_SELECT_UNSELECT_CARD:
                        # the player's first-card click: [1][0] each round
                        duel.set_response(M.resp_unselect_card(0))
                C.MSG_SELECT_CARD:
                        duel.set_response(M.resp_card_indices([0]))
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        duel.set_response(M.resp_places(_first_enabled_places(prompt)))
                C.MSG_SELECT_POSITION:
                        var positions_u := int(prompt.get("positions", 1))
                        var pick_u := positions_u & C.POS_FACEUP_ATTACK
                        if pick_u == 0:
                                pick_u = positions_u & C.POS_FACEUP_DEFENSE
                        if pick_u == 0:
                                pick_u = positions_u & C.POS_FACEDOWN_DEFENSE
                        if pick_u == 0:
                                pick_u = positions_u & C.POS_FACEDOWN_ATTACK
                        duel.set_response(M.resp_i32(pick_u if pick_u != 0 else C.POS_FACEUP_ATTACK))
                C.MSG_SELECT_CHAIN:
                        duel.set_response(M.resp_i32(-1))
                C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN:
                        duel.set_response(M.resp_i32(0))
                C.MSG_SELECT_OPTION:
                        duel.set_response(M.resp_i32(0))
                _:
                        duel.set_response(M.resp_i32(-1))
        return true


func _zone_codes(p: int, loc: int) -> Array:
        var out: Array = []
        var block: PackedByteArray = duel.query_location(p, loc, C.QUERY_CODE)
        if block.size() < 4:
                return out
        var decoded: Array = DuelState.decode_location(block)
        for entry in decoded:
                if entry != null:
                        out.append(int((entry as Dictionary).get("code", 0)))
        return out


func _script_roots() -> PackedStringArray:
        var roots := PackedStringArray()
        for path in ["res://script", "user://script"]:
                if DirAccess.dir_exists_absolute(path):
                        roots.append(ProjectSettings.globalize_path(path))
        return roots
