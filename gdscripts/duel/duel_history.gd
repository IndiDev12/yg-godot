# duel_history.gd
# ROUND 32 - the duel HISTORY record: every action and event of the duel
# written as one human-readable line, cards named by NAME AND PASSCODE
# ("Trade-In (38120068)"), with the cause woven in where the engine
# tells us ("Sengenjin Wakes from a Millennium (38775407) - Discarded
# as a cost - Trade-In (38120068)").
#
# ROUND 34 adds the STRUCTURED records - one per event, with the kind,
# the side, the card codes, the cause (causer) code and the turn /
# phase it happened in - which the duel console's HISTORY tab renders
# as the EDOPro-style vertical record: card THUMBNAILS with the event
# icon between them (battle), cause badges + the causer's thumbnail,
# draws, summons and every player action, grouped in per-phase
# containers.
#
# The recorder rides the same driver hook as the debug recorder (the
# parsed event batches + the board mirror state), keeps a per-duel line
# list, and the duel-finish panel offers SAVE (with a name) or DISCARD -
# the saved file lands in user://history/<name>.txt.
class_name DuelHistoryRecorder
extends RefCounted

var lines: Array[String] = []
## ROUND 34: structured per-event records for the in-duel history UI:
## each {kind, side, cards, cause_code, text, turn, phase, extra}.
## kinds: info / turn / phase / draw / summon / spsummon / flipsummon
## / activate / attack / move / damage / recover / cost / shuffle /
## counter / win / end.
var records: Array = []
var config := {}
var finished := false
var result := {}

## short side labels per player ("You" / the opponent's nickname) -
## duel_scene names the sides for the record.
var side_names := ["Player A", "Player B"]


func begin(cfg: Dictionary) -> void:
        config = cfg
        finished = false
        result = {}
        lines = []
        records = []
        _add("Duel started - mode %s, format %s, LP %d, starting hand %d" % [
                        str(cfg.get("mode", "single")), str(cfg.get("format", "MR5")),
                        int(cfg.get("lp", 8000)), int(cfg.get("hand", 5))])
        _rec("info", -1, [], 0, lines.back(), 0, "")
        var deck_path := str(cfg.get("deck_path", ""))
        if not deck_path.is_empty():
                _add("Deck: %s" % deck_path.get_file())
                _rec("info", 0, [], 0, lines.back(), 0, "")
        var oppo := str(cfg.get("opponent_deck_path", ""))
        if not oppo.is_empty():
                _add("Opponent deck: %s" % oppo.get_file())
                _rec("info", 1, [], 0, lines.back(), 0, "")


## One parsed engine event -> one history line (cards by name + code),
## and one STRUCTURED record for the rich UI (ROUND 34).
func record_events(events: Array, state, names: Array = []) -> void:
        var turn := int(state.turn_count)
        var phase := _phase_name(int(state.phase))
        for e in events:
                # a NEW_PHASE / NEW_TURN event moves the grouping BEFORE
                # its own record lands - the phase row opens its own
                # phase's container
                var eid := int(e.get("id", -1))
                if eid == DuelConstants.MSG_NEW_PHASE:
                        phase = _phase_name(int(e.get("phase", 1)))
                elif eid == DuelConstants.MSG_NEW_TURN:
                        turn = int(state.turn_count)
                _record_one(e, state, turn, phase)
        for n in names:
                lines.append(n)


func _record_one(e: Dictionary, state, turn: int, phase: String) -> void:
        var id: int = int(e.get("id", -1))
        var who: int = int(e.get("player", -1))
        match id:
                DuelConstants.MSG_NEW_TURN:
                        _add("--- Turn %d - %s's turn ---" % [
                                        int(e["player"]) + 1, _side(int(e["player"]))])
                        _rec("turn", int(e["player"]), [], 0, lines.back(), turn, phase)
                DuelConstants.MSG_NEW_PHASE:
                        _add("[turn %d] %s - %s" % [state.turn_count,
                                        _side(state.turn_player), _phase_name(int(e["phase"]))])
                        _rec("phase", state.turn_player, [], 0,
                                        _phase_name(int(e["phase"])), turn, phase)
                DuelConstants.MSG_DRAW:
                        var drew: Array = e.get("cards", [])
                        var codes: Array = []
                        if drew.is_empty():
                                _add("%s draws (hidden count)" % _side(who))
                        else:
                                var names: Array[String] = []
                                for c in drew:
                                        var cd: Dictionary = c
                                        var code := int(cd.get("code", 0))
                                        codes.append(code)
                                        names.append(_card_name(code))
                                _add("%s draws %d card(s): %s" % [_side(who), drew.size(), ", ".join(names)])
                        _rec("draw", who, codes, 0, lines.back(), turn, phase)
                DuelConstants.MSG_SUMMONING:
                        _add("%s Normal Summons %s" % [_side(int(e["con"])),
                                        _card_name(int(e.get("code", 0)))])
                        _rec("summon", int(e["con"]), [int(e.get("code", 0))], 0,
                                        lines.back(), turn, phase)
                DuelConstants.MSG_SPSUMMONING:
                        _add("%s Special Summons %s" % [_side(int(e["con"])),
                                        _card_name(int(e.get("code", 0)))])
                        _rec("spsummon", int(e["con"]), [int(e.get("code", 0))], 0,
                                        lines.back(), turn, phase)
                DuelConstants.MSG_FLIPSUMMONING:
                        _add("%s Flip Summons %s" % [_side(int(e["con"])),
                                        _card_name(int(e.get("code", 0)))])
                        _rec("flipsummon", int(e["con"]), [int(e.get("code", 0))], 0,
                                        lines.back(), turn, phase)
                DuelConstants.MSG_CHAINING:
                        # (the handler Dictionary is typed first - the
                        # analyzer rejects a chained .get() on an untyped
                        # Variant with the one-argument Object.get)
                        var handler: Dictionary = e.get("handler", {})
                        _add("%s activates %s (chain link %d)" % [
                                        _side(int(handler.get("con", who))),
                                        _card_name(int(e.get("code", 0))),
                                        int(e.get("chain_count", 0))])
                        _rec("activate", int(handler.get("con", who)),
                                        [int(e.get("code", 0))], 0, lines.back(), turn, phase,
                                        {"chain_link": int(e.get("chain_count", 0))})
                DuelConstants.MSG_ATTACK:
                        var attacker: Dictionary = e.get("attacker", {})
                        var target: Dictionary = e.get("target", {})
                        var a_code := int(attacker.get("code", 0))
                        var t_code := int(target.get("code", 0))
                        _add("%s attacks with %s" % [_side(int(attacker.get("con", who))),
                                        _card_name(a_code)])
                        _rec("attack", int(attacker.get("con", who)), [a_code], 0,
                                        lines.back(), turn, phase, {"target_code": t_code})
                DuelConstants.MSG_MOVE:
                        var code := int(e.get("code", 0))
                        var to: Dictionary = e.get("to", {})
                        var card = state.get_card(int(to.get("con", -1)),
                                        int(to.get("loc", 0)) & ~DuelConstants.LOCATION_OVERLAY,
                                        int(to.get("seq", -1)))
                        var cause_c := 0
                        if card != null:
                                cause_c = int(card.cause_code)
                        _add(_move_line(e, state))
                        _rec("move", int(to.get("con", -1)), [code], cause_c,
                                        lines.back(), turn, phase,
                                        {"reason": int(e.get("reason", 0)),
                                         "to_loc": int(to.get("loc", 0)) & ~DuelConstants.LOCATION_OVERLAY,
                                         "from_loc": int((e.get("from", {}) as Dictionary).get("loc", 0))})
                DuelConstants.MSG_DAMAGE:
                        _add("%s takes %d damage (LP %d)" % [_side(who),
                                        int(e.get("amount", 0)), int(state.lp[who] if who in [0, 1] else 0)])
                        _rec("damage", who, [], 0, lines.back(), turn, phase,
                                        {"amount": int(e.get("amount", 0))})
                DuelConstants.MSG_RECOVER:
                        _add("%s gains %d LP (LP %d)" % [_side(who),
                                        int(e.get("amount", 0)), int(state.lp[who] if who in [0, 1] else 0)])
                        _rec("recover", who, [], 0, lines.back(), turn, phase,
                                        {"amount": int(e.get("amount", 0))})
                DuelConstants.MSG_PAY_LPCOST:
                        _add("%s pays %d LP as a cost (LP %d)" % [_side(who),
                                        int(e.get("amount", 0)), int(state.lp[who] if who in [0, 1] else 0)])
                        _rec("cost", who, [], 0, lines.back(), turn, phase,
                                        {"amount": int(e.get("amount", 0))})
                DuelConstants.MSG_SHUFFLE_DECK:
                        _add("%s shuffles their deck" % _side(int(e["player"])))
                        _rec("shuffle", int(e["player"]), [], 0, lines.back(), turn, phase)
                DuelConstants.MSG_SHUFFLE_HAND:
                        _add("%s shuffles their hand" % _side(int(e["player"])))
                        _rec("shuffle", int(e["player"]), [], 0, lines.back(), turn, phase)
                DuelConstants.MSG_ADD_COUNTER:
                        _add("%s gains %d counter(s) (type 0x%x) on %s" % [
                                        _card_name(int(e.get("code", 0))), int(e.get("count", 1)),
                                        int(e.get("counter_type", 0)), _loc(int(e.get("loc", 0)))])
                        _rec("counter", -1, [int(e.get("code", 0))], 0, lines.back(), turn, phase,
                                        {"count": int(e.get("count", 1))})
                DuelConstants.MSG_REMOVE_COUNTER:
                        _add("%s loses %d counter(s) (type 0x%x)" % [
                                        _card_name(int(e.get("code", 0))), int(e.get("count", 1)),
                                        int(e.get("counter_type", 0))])
                        _rec("counter", -1, [int(e.get("code", 0))], 0, lines.back(), turn, phase,
                                        {"count": -int(e.get("count", 1))})
                DuelConstants.MSG_WIN:
                        var reason_text: String = DuelConstants.WIN_REASONS.get(
                                        int(e.get("reason", 0)), "the duel ended")
                        var cause := ""
                        if int(e.get("reason", 0)) == 3 and state.win_cause_code != 0:
                                # won by an effect: name the effect's card
                                cause = " - %s" % _card_name(state.win_cause_code)
                        _add("%s wins by %s%s" % [_side(int(e.get("player", 0))),
                                        reason_text, cause])
                        _rec("win", int(e.get("player", 0)),
                                        [state.win_cause_code] if int(e.get("reason", 0)) == 3
                                        and state.win_cause_code != 0 else [],
                                        0, lines.back(), turn, phase)
                        finished = true


## One MOVE line: what moved where, why, and WHO caused it - straight
## from the mirror card's move_reason + cause_code (the exact data the
## grave viewer's badges render).
func _move_line(e: Dictionary, state) -> String:
        var code := int(e.get("code", 0))
        var from: Dictionary = e.get("from", {})
        var to: Dictionary = e.get("to", {})
        var card = state.get_card(int(to.get("con", -1)),
                        int(to.get("loc", 0)) & ~DuelConstants.LOCATION_OVERLAY,
                        int(to.get("seq", -1)))
        var reason := int(e.get("reason", 0))
        var base := "%s: %s -> %s" % [_card_name(code), _loc(int(from.get("loc", 0))),
                        _loc(int(to.get("loc", 0)))]
        if card != null and int(to.get("loc", 0)) in [DuelConstants.LOCATION_GRAVE,
                        DuelConstants.LOCATION_REMOVED]:
                var cause_name := ""
                if card.cause_code != 0:
                        cause_name = _card_name(card.cause_code)
                var text := DuelConstants.reason_text_full(card.move_reason, cause_name,
                                int(to.get("loc", 0)) == DuelConstants.LOCATION_REMOVED)
                if not text.is_empty():
                        return "%s (%s)" % [base, text]
        return base


## ROUND 34: appends one structured record (see `records`). `state` is
## the live mirror (turn / phase for the grouping); `extra` carries
## kind-specific bits (chain link, attack target, amounts).
func _rec(kind: String, side: int, cards: Array, cause: int, text: String,
                turn := 0, phase := "", extra := {}) -> void:
        records.append({
                "kind": kind,
                "side": side,
                "cards": cards.duplicate(),
                "cause_code": cause,
                "text": text,
                "turn": turn,
                "phase": phase,
                "extra": extra,
        })


func _side(p: int) -> String:
        if p < 0 or p > 1:
                return "Player %d" % p
        return side_names[p]


func _card_name(code: int) -> String:
        if code == 0:
                return "(unknown)"
        var data: Dictionary = CardDatabase.get_card(code)
        var name := str(data.get("name", ""))
        if name.is_empty():
                return "card %d" % code
        return "%s (%d)" % [name, code]


func _loc(loc: int) -> String:
        return DuelConstants.location_name(loc)


func _phase_name(phase: int) -> String:
        # ROUND 34 fix: the engine's phase is a BITMASK (0x01 draw ..
        # 0x200 end) and C.PHASE_NAMES is keyed by exactly those bits -
        # the old clamp-index decode mislabeled Main 1 / Battle / Main 2
        # as the wrong phases ("[turn N] ... Main Phase 1" lines and the
        # History tab's phase groups now carry the right names)
        return str(DuelConstants.PHASE_NAMES.get(phase, "phase %d" % phase))


func finish(res: Dictionary) -> void:
        finished = true
        result = res
        var reason_text: String = DuelConstants.WIN_REASONS.get(int(res.get("reason", 0)), "")
        _add("Duel finished - %s by %s" % [
                        ("player %d" % int(res.get("winner", -1))), reason_text])
        _rec("end", int(res.get("winner", -1)), [], 0, lines.back(), 0, "")


func _add(line: String) -> void:
        lines.append(line)


## The whole record as one readable text (header + lines).
func build_text() -> String:
        var out := "=== Duel record - %s ===\n" % Time.get_datetime_string_from_system()
        var stamp := Time.get_datetime_dict_from_system()
        out += "Recorded %04d-%02d-%02d %02d:%02d:%02d\n" % [stamp.year, stamp.month,
                        stamp.day, stamp.hour, stamp.minute, stamp.second]
        for l in lines:
                out += l + "\n"
        return out


## Saves the record into user://history/<name>.txt - the duel-finish
## panel asks (like EDOPro's replay prompt): save + rename or discard.
## Returns the written file path, "" on failure.
func save_as(name: String) -> String:
        var clean := name.strip_edges()
        if clean.is_empty():
                clean = "duel_%s" % Time.get_datetime_string_from_system().replace(":", "-").replace(" ", "_")
        for ch in ["\\", "/", ":", "*", "?", '"', "<", ">", "|"]:
                clean = clean.replace(ch, "_")
        var dir := DirAccess.open("user://")
        if dir == null:
                return ""
        dir.make_dir_recursive("history")
        var path := "user://history/%s.txt" % clean
        var f := FileAccess.open(path, FileAccess.WRITE)
        if f == null:
                return ""
        f.store_string(build_text())
        f.close()
        return path
