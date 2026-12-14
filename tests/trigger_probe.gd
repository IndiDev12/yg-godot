# Trigger / activation probe (DIAGNOSTIC - prints what actually happens):
#   godot --headless --path . res://tests/trigger_probe.tscn
#
# Probes the four reported classes against the REAL core + script pack:
#   P1. draw trigger   ("When you draw this card: reveal + Special Summon")
#   P2. normal-summon trigger (Green Gadget search - known-good control)
#   P3. special-summon trigger (Performapal Changeraffe style)
#   P4. hand spell activation from the IDLECMD chains list (Pot of Greed)
#   P5. battle-phase quick-effect chain availability
#   P6. grave cause: MOVE reason bits for battle destroys
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const SHAYNA := 74212164        # When you draw this card: reveal; SS itself
const GREEN_GADGET := 41172955 # When Normal Summoned: search a Gadget
const RED_GADGET := 86445415
const CHANGERAFFE := 69228245   # Normal/Special summon: negate a monster
const POT_OF_GREED := 55144554  # Draw 2
const BLUE_EYES := 89631139
const MST := 19613556          # quick-play

var log: Array[String] = []
var duel = null
# probe-local flags
var saw_effectyn := false
var saw_chain := false
var asked := 0
var activated := false
var drew := 0
var offered := false
var summon_now := false


func _ready() -> void:
        _probe_draw_trigger()
        _probe_summon_trigger(true)
        _probe_summon_trigger(false)
        _probe_hand_spell_activation()
        _probe_battle_quick_effect()
        _probe_grave_causes()
        for line in log:
                print(line)
        get_tree().quit(0)


func _p(text: String) -> void:
        log.append(text)


# ============================================================
# shared harness (same shape as battle_effect_check.gd)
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
        # (0, 0) starting hand / draw - EXACTLY like battle_effect_check;
        # probe_seeds picks which cards land on top via placement order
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


## Pumps, collecting events; the probe's _answer() handles responses.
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
        var retries := events.count(func(e): return e["id"] == C.MSG_RETRY)
        if retries > 0:
                _p("  !! %d MSG_RETRY loops" % retries)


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


func _names(events: Array) -> String:
        var out := ""
        for e in events:
                out += "%s " % e["name"]
        return out


## Generic responder - logs the interesting prompts and answers them.
func _answer(prompt: Dictionary) -> bool:
        match int(prompt["id"]):
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        _answer_place(prompt)
                C.MSG_SELECT_EFFECTYN:
                        saw_effectyn = true
                        asked += 1
                        _p("  EFFECTYN: code %d desc %d" % [
                                        int(prompt.get("code", 0)), int(prompt.get("desc", 0))])
                        duel.set_response(M.resp_i32(1))
                C.MSG_SELECT_CHAIN:
                        var chains: Array = prompt.get("chains", [])
                        for ch in chains:
                                _p("  CHAIN entry code %d loc %d desc %d" % [
                                                int(ch.get("code", 0)), int(ch.get("loc", 0)),
                                                int(ch.get("desc", 0))])
                                if int(ch.get("code", 0)) in [SHAYNA, CHANGERAFFE, GREEN_GADGET]:
                                        saw_chain = true
                        if chains.is_empty() and not bool(prompt.get("forced", false)):
                                duel.set_response(M.resp_i32(-1))
                        else:
                                duel.set_response(M.resp_i32(0))
                C.MSG_SELECT_IDLECMD:
                        var chains: Array = prompt.get("chains", [])
                        for ch in chains:
                                _p("  IDLECMD chain entry code %d loc %d desc %d" % [
                                                int(ch.get("code", 0)), int(ch.get("loc", 0)),
                                                int(ch.get("desc", 0))])
                                if int(ch.get("code", 0)) in [SHAYNA, CHANGERAFFE, GREEN_GADGET, POT_OF_GREED]:
                                        saw_chain = true
                                if int(ch.get("code", 0)) == POT_OF_GREED:
                                        activated = true
                        _p("  IDLECMD: summonable=%d spsummonable=%d chains=%d" % [
                                        (prompt.get("summonable", []) as Array).size(),
                                        (prompt.get("spsummonable", []) as Array).size(),
                                        chains.size()])
                        if summon_now:
                                var summonable: Array = prompt.get("summonable", [])
                                var card_idx := -1
                                for i in summonable.size():
                                        if int((summonable[i] as Dictionary).get("code", 0)) == GREEN_GADGET \
                                                        or int((summonable[i] as Dictionary).get("code", 0)) == CHANGERAFFE:
                                                card_idx = i
                                if card_idx >= 0:
                                        _p("  summoning the probe card at idx %d" % card_idx)
                                        duel.set_response(M.resp_command(0, card_idx))
                                else:
                                        duel.set_response(M.resp_command(7))
                        else:
                                duel.set_response(M.resp_command(7))
                C.MSG_SELECT_BATTLECMD:
                        var chains: Array = prompt.get("chains", [])
                        for ch in chains:
                                _p("  BATTLECMD chain entry code %d desc %d" % [
                                                int(ch.get("code", 0)), int(ch.get("desc", 0))])
                                if int(ch.get("code", 0)) == MST:
                                        offered = true
                        var atk: Array = prompt.get("attackable", [])
                        if not atk.is_empty():
                                duel.set_response(M.resp_command(0, 0))
                        elif bool(prompt.get("to_m2", false)):
                                duel.set_response(M.resp_command(2))
                        elif bool(prompt.get("to_ep", false)):
                                duel.set_response(M.resp_command(3))
                        else:
                                duel.set_response(M.resp_command(3))
                C.MSG_SELECT_CARD:
                        var cards: Array = prompt.get("cards", [])
                        _p("  SELECT_CARD: %d choices" % cards.size())
                        var idxs: Array[int] = []
                        for i in mini(int(prompt.get("min", 1)), cards.size()):
                                idxs.append(i)
                        duel.set_response(M.resp_card_indices(idxs))
                _:
                        duel.set_response(M.resp_i32(-1))
        return true


# ============================================================
# P1 - draw trigger
# ============================================================

func _probe_draw_trigger() -> void:
        _p("=== P1: draw trigger (Shayna 74212164 - 'When you draw this card')")
        saw_effectyn = false
        saw_chain = false
        var events: Array = []
        # deck list index 0 = BOTTOM, back = TOP: Shayna LAST = drawn first
        var ok := _make_duel([
                [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [0, SHAYNA, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK],
                [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        _pump(events, 8)
        var mzone_codes := _query_codes(0, C.LOCATION_MZONE)
        var hand_codes := _query_codes(0, C.LOCATION_HAND)
        _p("  events: %s" % _names(events))
        _p("  EFFECTYN seen: %s   chain entry seen: %s" % [saw_effectyn, saw_chain])
        _p("  hand after: %s" % str(hand_codes))
        _p("  mzone after: %s" % str(mzone_codes))
        _p("  VERDICT: %s" % ("FIRED" if saw_effectyn or saw_chain else "NOT FIRED"))
        duel.destroy()
        duel = null


# ============================================================
# P2 / P3 - summon triggers (normal / special)
# ============================================================

func _probe_summon_trigger(normal: bool) -> void:
        var label := "normal" if normal else "special"
        _p("=== P2/P3: %s-summon trigger (%s)" % [label,
                        "Green Gadget" if normal else "Changeraffe via spsummon"])
        saw_effectyn = false
        saw_chain = false
        asked = 0
        var events: Array = []
        var card := GREEN_GADGET if normal else CHANGERAFFE
        # EXACT mirror of the round-29 working test placements (battle_
        # effect_check _run_onsummon_trigger): both decks non-empty, hand
        # card FACEDOWN, nothing on the board
        var ok := _make_duel([
                [0, card, C.LOCATION_HAND, 0, C.POS_FACEDOWN],
                [0, RED_GADGET, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [0, BLUE_EYES, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK],
                [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        # answer the first IDLECMD with the normal summon (command 0) -
        # for Changeraffe (normal summon works too: e2 uses
        # EVENT_SUMMON_SUCCESS) both probes exercise the trigger path
        summon_now = true
        _pump(events, 12)
        summon_now = false
        var hand := _query_codes(0, C.LOCATION_HAND)
        var mzone := _query_codes(0, C.LOCATION_MZONE)
        _p("  events: %s" % _names(events))
        _p("  hand after: %s" % str(hand))
        _p("  mzone after: %s" % str(mzone))
        _p("  VERDICT: effect prompt seen: %s" % ("YES" if asked > 0 else "NO"))
        duel.destroy()
        duel = null


# ============================================================
# P4 - hand spell activation from the IDLECMD chains
# ============================================================

func _probe_hand_spell_activation() -> void:
        _p("=== P4: hand spell activation (Pot of Greed 55144554)")
        saw_chain = false
        activated = false
        drew = 0
        var events: Array = []
        var ok := _make_duel([
                [0, POT_OF_GREED, C.LOCATION_HAND, 0, C.POS_FACEUP_ATTACK],
                [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [0, BLUE_EYES, C.LOCATION_DECK, 1, C.POS_FACEDOWN_ATTACK],
                [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        var activated_now := false
        _pump(events, 10)
        activated_now = activated
        var hand := _query_codes(0, C.LOCATION_HAND)
        var grave := _query_codes(0, C.LOCATION_GRAVE)
        _p("  events: %s" % _names(events))
        _p("  hand after: %s  grave after: %s" % [str(hand), str(grave)])
        _p("  VERDICT: %s" % ("ACTIVATABLE" if activated_now else "NOT ACTIVATABLE"))
        duel.destroy()
        duel = null


# ============================================================
# P5 - battle phase quick effect availability
# ============================================================

func _probe_battle_quick_effect() -> void:
        _p("=== P5: battle quick effect (set MST vs attacker)")
        offered = false
        var events: Array = []
        var ok := _make_duel([
                [0, MST, C.LOCATION_SZONE, 0, C.POS_FACEDOWN_ATTACK],
                [1, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                [0, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [1, BLUE_EYES, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        # the IDLE responder always passes to EP; player 1's battle prompt
        # attacks (command 0) - the SELECT_CHAIN windows in between report
        # whether MST's quick effect was offered to player 0
        _pump(events, 30)
        _p("  events: %s" % _names(events))
        _p("  VERDICT: quick-effect window offered: %s" % ("YES" if offered else "NO"))
        duel.destroy()
        duel = null


# ============================================================
# P6 - grave cause correctness
# ============================================================

func _probe_grave_causes() -> void:
        _p("=== P6: grave cause bits (battle destroy)")
        var events: Array = []
        var ok := _make_duel([
                [0, 89631139, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                [1, 74677422, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK],
                [0, 89631139, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
                [1, 89631139, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK],
        ])
        if not ok:
                _p("  setup FAILED")
                return
        # player 0's idle passes (command 7 - to end phase skips BP);
        # instead make the engine battle: command 6 = to BP on first idle
        summon_now = false
        var went_bp := false
        var guard := 0
        while guard < 200:
                guard += 1
                var status: int = duel.process()
                var buffer: PackedByteArray = duel.get_message()
                if buffer.size() > 0:
                        events.append_array(M.parse(buffer))
                if status == C.STATUS_END:
                        break
                if status == C.STATUS_AWAITING:
                        var prompt := _last_prompt(events)
                        if prompt.is_empty():
                                break
                        if int(prompt.get("id", -1)) == C.MSG_SELECT_IDLECMD and not went_bp:
                                went_bp = true
                                duel.set_response(M.resp_command(6))
                        elif int(prompt.get("id", -1)) == C.MSG_SELECT_BATTLECMD:
                                if int(prompt.get("player", 0)) == 0 \
                                                and not (prompt.get("attackable", []) as Array).is_empty():
                                        duel.set_response(M.resp_command(0, 0))
                                else:
                                        duel.set_response(M.resp_command(3))
                        else:
                                duel.set_response(M.resp_i32(-1))
        for e in events:
                if e["id"] == C.MSG_MOVE:
                        var to: Dictionary = e["to"]
                        if int(to["loc"]) == C.LOCATION_GRAVE:
                                _p("  -> grave: code %d reason 0x%x" % [
                                                int(e["code"]), int(e.get("reason", 0))])
        _p("  events: %s" % _names(events))
        duel.destroy()
        duel = null


# ============================================================
# helpers
# ============================================================

func _query_codes(con: int, loc: int) -> Array:
        var out: Array = []
        var buf: PackedByteArray = duel.query_location(con, loc, C.QUERY_CODE)
        var r := M.Reader.new(buf)
        var total := r.u32()
        for i in total:
                var len_ := r.u32()
                var start := r.pos
                var code := r.u32()
                out.append(code)
                r.pos = start + len_ - 4
        return out


## Answers a SELECT_PLACE / DISFIELD prompt with the first enabled
## zone from the ASKED player's perspective (same as the harness).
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
