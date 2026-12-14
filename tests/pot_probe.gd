# Focused diagnostic: why is a NORMAL spell (Pot of Greed) in hand not
# listed as activatable in MSG_SELECT_IDLECMD? Dumps the raw prompt,
# the drained core logs (script load errors) and queries the card.
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const POT_OF_GREED := 55144554
const BLUE_EYES := 89631139


func _ready() -> void:
        var duel = ClassDB.instantiate("OcgDuel")
        var arrays: Dictionary = CardDatabase.get_ocg_feed_arrays_for(
                        [POT_OF_GREED, BLUE_EYES] as Array[int])
        duel.feed_cards_batch(arrays["codes"], arrays["aliases"], arrays["types"],
                        arrays["levels"], arrays["attributes"], arrays["races"],
                        arrays["attacks"], arrays["defenses"], arrays["setcodes"])
        duel.set_script_roots(_roots())
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE | C.DUEL_ATTACK_FIRST_TURN
        print("[pot] recreate status: ", duel.recreate(7, flags, 8000, 1, 1, 8000, 1, 1, false))
        # hand: Pot of Greed; deck: Blue-Eyes x2 (draw per turn = 1)
        duel.new_card(0, 0, POT_OF_GREED, 0, C.LOCATION_HAND, 0, C.POS_FACEUP_ATTACK)
        duel.new_card(0, 0, BLUE_EYES, 0, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK)
        duel.new_card(0, 0, BLUE_EYES, 0, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK)
        duel.new_card(1, 0, BLUE_EYES, 1, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK)
        duel.start_duel()
        # preload check: does the engine have the card script registered?
        print("[pot] registered script test: ", duel.register_script("c55144554.lua",
                        FileAccess.get_file_as_bytes("res://script/official/c55144554.lua")
                        if FileAccess.file_exists("res://script/official/c55144554.lua")
                        else PackedByteArray()))
        var guard := 0
        while guard < 60:
                guard += 1
                var status: int = duel.process()
                var buf: PackedByteArray = duel.get_message()
                if buf.size() > 0:
                        for e in M.parse(buf):
                                _note_last_prompt(e)
                                if e["id"] == C.MSG_SELECT_IDLECMD:
                                        print("[pot] IDLECMD chains: ", (e.get("chains", []) as Array).size(),
                                                        " summonable: ", (e.get("summonable", []) as Array).size(),
                                                        " ssetable: ", (e.get("ssetable", []) as Array).size())
                                        for ch in (e.get("chains", []) as Array):
                                                print("[pot]   chain: code=%d loc=%d seq=%d desc=%d mode=%d" % [
                                                                int(ch.get("code", 0)), int(ch.get("loc", 0)),
                                                                int(ch.get("seq", 0)), int(ch.get("desc", 0)),
                                                                int(ch.get("mode", 0))])
                                elif e["id"] == C.MSG_DRAW:
                                        print("[pot] draw: ", JSON.stringify(e.get("cards", [])))
                                elif e["id"] == C.MSG_RETRY:
                                        print("[pot] RETRY!")
                for line in duel.drain_logs():
                        print("[pot][core log] ", line)
                if status == C.STATUS_END:
                        print("[pot] duel ended")
                        break
                if status == C.STATUS_AWAITING:
                        # pass every prompt with the "to end phase" style: use -1
                        # for simple selects, 7 for idle
                        if _last_prompt_cache.get("id", 0) == C.MSG_SELECT_IDLECMD:
                                duel.set_response(M.resp_command(7))
                        elif _last_prompt_cache.get("id", 0) == C.MSG_SELECT_BATTLECMD:
                                duel.set_response(M.resp_command(3))
                        else:
                                duel.set_response(M.resp_i32(-1))
                        _last_prompt_cache = {"id": 0}
        get_tree().quit()


func _roots() -> PackedStringArray:
        var roots := PackedStringArray()
        for path in ["res://script", "user://script"]:
                if DirAccess.dir_exists_absolute(path):
                        roots.append(ProjectSettings.globalize_path(path))
        return roots


func _note_last_prompt(e: Dictionary) -> void:
        if e["id"] in [C.MSG_SELECT_IDLECMD, C.MSG_SELECT_BATTLECMD, C.MSG_SELECT_EFFECTYN,
                        C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION, C.MSG_SELECT_CARD,
                        C.MSG_SELECT_CHAIN, C.MSG_SELECT_PLACE, C.MSG_SELECT_POSITION,
                        C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_COUNTER, C.MSG_SELECT_SUM,
                        C.MSG_SELECT_DISFIELD, C.MSG_SELECT_UNSELECT_CARD]:
                _last_prompt_cache = e


var _last_prompt_cache := {"id": 0}
