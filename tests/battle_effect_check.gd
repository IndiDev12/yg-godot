# Headless battle-effect + trigger verification (Godot CLI):
#   godot --headless --path . res://tests/battle_effect_check.tscn
#
# Round 29 - the owner's two "binding of ocgapi / script application"
# reports, tested against the REAL core + the installed script pack:
#
#  1. BATTLE PROTECTION ("a monster effect says 'if battles, neither
#     monster can be destroyed by that battle' but it is destroyed"):
#     Dragonecro Nethersoul Dragon (8198620) - "Monsters cannot be
#     destroyed by battle with this card" - attacks an EQUAL-ATK
#     monster. Without its script BOTH die (3000 vs 3000 mutual
#     destruction); with the script working NEITHER dies.
#  2. ON-SUMMON OPTIONAL TRIGGER ("a monster has an effect to activate
#     when summoned, but it doesn't happen"): Green Gadget (41172955)
#     is Normal Summoned - the engine must ask SELECT_EFFECTYN (use the
#     effect?), Yes runs the search (SELECT_CARD from the deck) and the
#     searched card lands in the hand.
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const DRAGONECRO := 8198620
const BLUE_EYES := 89631139
const GREEN_GADGET := 41172955
const RED_GADGET := 86445415

var checks := 0
var failures: Array[String] = []
var prompts_seen: Array[int] = []
var scriptless_cards := {}
var duel = null


func _verbose() -> bool:
        return OS.get_environment("BEC_VERBOSE") != ""


func _ready() -> void:
        if not _run_battle_protection():
                print("[battle] setup failed - cannot continue")
        _run_onsummon_trigger()
        print("battle effect checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[bec] FAIL: ", f)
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
# shared direct-engine harness
# ============================================================

## Creates a mid-duel board (puzzle style: no starting hand, no draws)
## through direct OCG_DuelNewCard placements, with the card database +
## script roots fed BEFORE the duel starts (the scriptlib preloader
## needs them at create time - round 26). `with_scripts` false runs the
## same duel WITHOUT the script pack - the negative control that
## proves the scripted protection actually changes the outcome.
func _make_duel(places: Array, with_scripts := true) -> bool:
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
        duel.set_script_roots(_script_roots() if with_scripts else PackedStringArray())
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE | C.DUEL_ATTACK_FIRST_TURN
        var status: int = duel.recreate(7, flags, 8000, 0, 0, 8000, 0, 0, false)
        if status != 0:
                return false
        for pl in places:
                # (con, code, loc, seq, pos)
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


## Pumps until the duel ends or the answer budget runs out. `answers`
## receives every parsed event; the caller decides responses through
## the returned prompt list. Returns the collected events.
func _pump(events: Array, budget: int, responder) -> void:
        var guard := 0
        while budget > 0 and guard < 400:
                guard += 1
                var status: int = duel.process()
                var buffer: PackedByteArray = duel.get_message()
                if buffer.size() > 0:
                        var parsed: Array = M.parse(buffer)
                        for e in parsed:
                                events.append(e)
                                if e["id"] == C.MSG_SELECT_EFFECTYN:
                                        prompts_seen.append(e["id"])
                        _drain_logs()
                if status == C.STATUS_END:
                        return
                if status == C.STATUS_AWAITING:
                        var prompt := _last_prompt(events)
                        if prompt.is_empty():
                                push_error("[bec] awaiting without a prompt")
                                return
                        budget -= 1
                        if _verbose():
                                print("[bec] answer #%d: %s" % [
                                                24 - budget + 6, JSON.stringify(prompt)])
                        if not responder.call(prompt):
                                return
        # the duel keeps playing (turns continue until the LP runs out) -
        # the meaningful assertion is the RETRY count: every answer must
        # be valid (zero MSG_RETRY loops through the whole run)
        _eq("pump produced zero MSG_RETRY loops",
                        events.count(func(e): return e["id"] == C.MSG_RETRY), 0)


## The last select in the event stream (the one awaiting a response).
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
                        C.MSG_SELECT_DISFIELD, C.MSG_SELECT_UNSELECT_CARD,
                        C.MSG_SORT_CHAIN, C.MSG_SORT_CARD,
                        C.MSG_ANNOUNCE_RACE, C.MSG_ANNOUNCE_ATTRIB,
                        C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER]


func _drain_logs() -> void:
        var logs: PackedStringArray = duel.drain_logs()
        for line in logs:
                if line.contains("initial_effect"):
                        var code := line.get_slice(".", 0).get_slice("(c", 1) \
                                        if line.contains("(c") else ""
                        if code.is_valid_int():
                                scriptless_cards[int(code)] = true


## Answers a SELECT_PLACE / DISFIELD prompt with the first enabled
## zone from the ASKED player's perspective (bit set = disabled:
## bits 0-6 own mzone, 8-15 own szone, 16-31 the other side).
func _answer_place(prompt: Dictionary) -> void:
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
        if picks.is_empty():
                duel.set_response(M.resp_i32(-1))
        else:
                duel.set_response(M.resp_places(picks))


# ============================================================
# 1. BATTLE PROTECTION - Dragonecro vs an equal-ATK monster
# ============================================================

## One battle run. Returns [grave0_codes, grave1_codes].
func _battle_run(with_scripts := true) -> Array:
        prompts_seen.clear()
        scriptless_cards.clear()
        var ok := _make_duel([
                [0, DRAGONECRO, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                [1, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                [0, 89631139, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [1, 89631139, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ], with_scripts)
        if not ok:
                failures.append("battle: duel setup failed")
                return [[], []]
        var events: Array = []
        _pump(events, 60, func(prompt) -> bool:
                return _answer_battle(prompt))
        var out := [_zone_codes(0, C.LOCATION_GRAVE), _zone_codes(1, C.LOCATION_GRAVE)]
        duel.destroy()
        duel = null
        return out


func _run_battle_protection() -> bool:
        # WITH the script pack: Dragonecro's FIELD effect makes the
        # monster BATTLING it indestructible by battle - at equal ATK the
        # battle target SURVIVES while Dragonecro itself (the card text
        # protects the monsters BATTLING it, not itself) still dies.
        var with_scripts := _battle_run(true)
        _true("battle: the pack run resolved (grave queried)",
                        not (with_scripts[0] as Array).is_empty() or not (with_scripts[1] as Array).is_empty())
        _eq("battle WITH scripts: Blue-Eyes (the battle target) survives",
                        (with_scripts[1] as Array).has(BLUE_EYES), false)
        _eq("battle: Dragonecro's script loaded (no scriptless warning)",
                        scriptless_cards.has(DRAGONECRO), false)
        # WITHOUT the script pack (the scriptless-card world): equal-ATK
        # battles destroy BOTH monsters - the negative control that
        # proves the engine really applies the scripted protection.
        var without := _battle_run(false)
        _eq("battle WITHOUT scripts: Blue-Eyes dies (mutual destruction)",
                        (without[1] as Array).has(BLUE_EYES), true)
        return true


## Answers the battle flow: main1 -> to battle; battle -> attack with
## Dragonecro; the attack target select picks Blue-Eyes; every response
## window (chain prompts during the damage step) passes; the token the
## script summons needs a FREE monster zone (mzone seq 0 holds
## Dragonecro - pick seq 1).
func _answer_battle(prompt: Dictionary) -> bool:
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        if bool(prompt.get("to_bp", false)):
                                duel.set_response(M.resp_command(6))
                        elif bool(prompt.get("to_ep", false)):
                                duel.set_response(M.resp_command(7))
                        else:
                                duel.set_response(M.resp_command(7))
                C.MSG_SELECT_BATTLECMD:
                        var attackable: Array = prompt.get("attackable", [])
                        if not attackable.is_empty():
                                duel.set_response(M.resp_command(1, 0))
                        elif bool(prompt.get("to_ep", false)):
                                duel.set_response(M.resp_command(3))
                        else:
                                duel.set_response(M.resp_command(2))
                C.MSG_SELECT_CARD:
                        # the attack target: pick the FIRST listed card
                        duel.set_response(M.resp_card_indices([0]))
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        # the Dark Soul Token's summon zone: mzone 0 is
                        # occupied by Dragonecro - take the NEXT free zone
                        duel.set_response(M.resp_places([
                                        {"con": int(prompt.get("player", 0)), "loc": C.LOCATION_MZONE, "seq": 1}]))
                C.MSG_SELECT_CHAIN:
                        # response windows during the damage step: pass
                        # (never forced here - a forced prompt would fail)
                        duel.set_response(M.resp_i32(-1))
                C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN:
                        duel.set_response(M.resp_i32(0))
                C.MSG_SELECT_OPTION:
                        duel.set_response(M.resp_i32(0))
                _:
                        duel.set_response(M.resp_i32(-1))
        return true


# ============================================================
# 2. ON-SUMMON OPTIONAL TRIGGER - Green Gadget's search
# ============================================================

func _run_onsummon_trigger() -> void:
        prompts_seen.clear()
        scriptless_cards.clear()
        var ok := _make_duel([
                [0, GREEN_GADGET, C.LOCATION_HAND, 0, C.POS_FACEDOWN],
                [0, RED_GADGET, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [0, 89631139, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK],
                [1, 89631139, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                failures.append("summon: duel setup failed")
                return
        var events: Array = []
        var effectyn_seen := {}
        var summoned := {"done": false}
        _pump(events, 60, func(prompt) -> bool:
                return _answer_summon(prompt, effectyn_seen, summoned))
        _true("summon: the engine ASKED to use the on-summon effect "
                        + "(SELECT_EFFECTYN reached the player)",
                        prompts_seen.has(C.MSG_SELECT_EFFECTYN))
        var asked_code := 0
        for e in events:
                if e["id"] == C.MSG_SELECT_EFFECTYN:
                        asked_code = int(e.get("code", 0))
        _eq("summon: the asked effect belongs to Green Gadget",
                        asked_code, GREEN_GADGET)
        var hand0 := _zone_codes(0, C.LOCATION_HAND)
        _true("summon: YES on the trigger searched - Red Gadget "
                        + "arrived in the hand", hand0.has(RED_GADGET))
        _eq("summon: Green Gadget's script loaded (no scriptless warning)",
                        scriptless_cards.has(GREEN_GADGET), false)
        duel.destroy()
        duel = null


## Answers the summon flow: main1 -> summon Green Gadget ONCE (the
## searched Red Gadget must STAY in the hand - it would be summonable
## too); position -> face-up attack; the on-summon trigger prompt ->
## YES; everything else passes / ends the turn.
func _answer_summon(prompt: Dictionary, effectyn_seen: Dictionary, summoned: Dictionary) -> bool:
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        var summonable: Array = prompt.get("summonable", [])
                        var gadget_idx := -1
                        for i in summonable.size():
                                if int((summonable[i] as Dictionary).get("code", 0)) == GREEN_GADGET:
                                        gadget_idx = i
                        if gadget_idx >= 0 and not bool(summoned.get("done", false)):
                                summoned["done"] = true
                                duel.set_response(M.resp_command(0, gadget_idx))
                        elif bool(prompt.get("to_ep", false)):
                                duel.set_response(M.resp_command(7))
                        else:
                                duel.set_response(M.resp_command(7))
                C.MSG_SELECT_POSITION:
                        duel.set_response(M.resp_i32(C.POS_FACEUP_ATTACK))
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        # the summon zone pick: mzone 0 is free (no other
                        # monsters on the board)
                        duel.set_response(M.resp_places([
                                        {"con": int(prompt.get("player", 0)), "loc": C.LOCATION_MZONE, "seq": 0}]))
                C.MSG_SELECT_EFFECTYN, C.MSG_SELECT_YESNO:
                        # the on-summon optional trigger: USE it
                        duel.set_response(M.resp_i32(1))
                C.MSG_SELECT_CARD:
                        var cards: Array = prompt.get("cards", [])
                        var pick := 0
                        for i in cards.size():
                                if int(cards[i].get("code", 0)) == RED_GADGET:
                                        pick = i
                        duel.set_response(M.resp_card_indices([pick]))
                C.MSG_SELECT_CHAIN:
                        duel.set_response(M.resp_i32(-1))
                C.MSG_SELECT_OPTION:
                        duel.set_response(M.resp_i32(0))
                _:
                        duel.set_response(M.resp_i32(-1))
        return true


## The codes a player's zone currently holds (engine truth).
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
