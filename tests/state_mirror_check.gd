# Headless DuelState mirror-integrity check (Godot CLI):
#   godot --headless --path . res://tests/state_mirror_check.tscn
#
# Round 28 regression suite for the two identity-corruption bugs the
# owner's debugger log exposed:
#   1. MOVE into the DECK misread the reported final index (a card
#      returned to the deck bottom was APPENDED to the top instead) -
#      the engine deck read [X, A, B ...] while the mirror read
#      [A, B ... , X] for the rest of the duel (145 desync records).
#   2. _apply_move trusted the MIRROR's from-slot object and discarded
#      the engine's authoritative card code - a drifted slot moved the
#      wrong card object (a trap rendered as the monster sharing its
#      slot; the grave showed the monster's thumbnail).
# Plus the zone self-heal (resync_zone_from_engine) and a hard
# assertion of the REASON_* bit table against the engine's values.
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []


func _ready() -> void:
        _reason_bit_table()
        _deck_insert_semantics()
        _identity_authority()
        _zone_self_heal()
        _sum_validation()
        print("state mirror checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[smc] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


## The REASON_* constants must stay 1:1 with the engine's
## ocgapi_constants.h (a shifted table garbled every grave cause text).
func _reason_bit_table() -> void:
        _eq("REASON_DESTROY", C.REASON_DESTROY, 0x1)
        _eq("REASON_RELEASE", C.REASON_RELEASE, 0x2)
        _eq("REASON_MATERIAL", C.REASON_MATERIAL, 0x8)
        _eq("REASON_SUMMON", C.REASON_SUMMON, 0x10)
        _eq("REASON_BATTLE", C.REASON_BATTLE, 0x20)
        _eq("REASON_EFFECT", C.REASON_EFFECT, 0x40)
        _eq("REASON_COST", C.REASON_COST, 0x80)
        _eq("REASON_RULE", C.REASON_RULE, 0x400)
        _eq("REASON_DISCARD", C.REASON_DISCARD, 0x4000)
        _eq("REASON_RETURN", C.REASON_RETURN, 0x20000)
        _eq("REASON_FUSION", C.REASON_FUSION, 0x40000)
        _eq("REASON_SYNCHRO", C.REASON_SYNCHRO, 0x80000)
        _eq("REASON_RITUAL", C.REASON_RITUAL, 0x100000)
        _eq("REASON_XYZ", C.REASON_XYZ, 0x200000)
        _eq("REASON_DRAW", C.REASON_DRAW, 0x2000000)
        _eq("REASON_REDIRECT", C.REASON_REDIRECT, 0x4000000)
        _eq("REASON_LINK", C.REASON_LINK, 0x10000000)


func _make_state() -> DuelState:
        return DuelState.new(C.DUEL_MODE_MR5, 0)


## ROUND 29: DuelMessages.validate_sum mirrors the core's SelectSum
## response check (playerop.cpp) - the manual material UI gates Confirm
## on it. Exact mode: word-walk must consume acc; K-greater mode:
## max-total >= acc and (total - smallest min) < acc.
func _sum_validation() -> void:
        var DM := load("res://gdscripts/duel/DuelMessages.gd")
        # synchro: 2+3 = 5 with a level-2 tuner must + level-3 optional
        var prompt := {
                "acc": 5, "min": 1, "max": 1,
                "must_select": [{"code": 1, "con": 0, "loc": 4, "seq": 0, "pos": 0, "sum_param": 2}],
                "cards": [
                        {"code": 2, "con": 0, "loc": 4, "seq": 1, "pos": 0, "sum_param": 3},
                        {"code": 3, "con": 0, "loc": 4, "seq": 2, "pos": 0, "sum_param": 8},
                ],
        }
        _eq("sum: level-3 pick valid (2+3=5)",
                        DM.validate_sum(prompt, [0]).get("valid", false), true)
        _eq("sum: level-8 pick invalid (2+8=10)",
                        DM.validate_sum(prompt, [1]).get("valid", false), false)
        _eq("sum: no pick invalid (min 1)",
                        DM.validate_sum(prompt, []).get("valid", false), false)
        # k-greater (max == 0): the core's response branch checks ONLY the
        # mx/mn formula (count bounds are NOT checked there - the
        # "UNUSED VARIABLE" comment in playerop.cpp confirms): valid when
        # the max-total reaches acc while (total - smallest-min) < acc.
        var prompt2 := {
                "acc": 4, "min": 2, "max": 0,
                "must_select": [],
                "cards": [
                        {"code": 4, "con": 0, "loc": 4, "seq": 0, "pos": 0, "sum_param": 4},
                        {"code": 5, "con": 0, "loc": 4, "seq": 1, "pos": 0, "sum_param": 4},
                        {"code": 6, "con": 0, "loc": 4, "seq": 2, "pos": 0, "sum_param": 5},
                ],
        }
        _eq("k-sum: one level-4 valid (4 >= 4, 4-4 < 4)",
                        DM.validate_sum(prompt2, [0]).get("valid", false), true)
        _eq("k-sum: one level-5 valid (count unchecked in k-greater)",
                        DM.validate_sum(prompt2, [2]).get("valid", false), true)
        _eq("k-sum: two level-4s INVALID (8-4 >= 4 - overshoot rejected)",
                        DM.validate_sum(prompt2, [0, 1]).get("valid", false), false)


## Seed a 3-card hand + a known deck for player 0.
func _seed(state: DuelState) -> void:
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        for i in 3:
                var card := DuelState.Card.new()
                card.code = 100 + i
                card.owner = 0
                card.con = 0
                card.loc = C.LOCATION_HAND
                card.seq = i
                hand.append(card)
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        for i in 4:
                var dc := DuelState.Card.new()
                dc.code = 200 + i
                dc.owner = 0
                dc.con = 0
                dc.loc = C.LOCATION_DECK
                dc.pos = C.POS_FACEDOWN_ATTACK
                dc.seq = i
                deck.append(dc)


func _move_ev(from_code: int, from: Dictionary, to: Dictionary, reason := 0) -> Dictionary:
        return {"id": C.MSG_MOVE, "name": "MOVE", "code": from_code, "from": from, "to": to,
                        "reason": reason}


func _loc(con: int, loc: int, seq: int, pos := 0) -> Dictionary:
        return {"con": con, "loc": loc, "seq": seq, "pos": pos}


## A card returned to the deck must land at the engine's REPORTED final
## index: seq 0 = BOTTOM (front), seq size-1 = TOP (append) - the deck
## list's back is the next draw.
func _deck_insert_semantics() -> void:
        var state := _make_state()
        _seed(state)
        # hand[0] (code 100) -> deck BOTTOM: engine reports final seq 0
        state.apply_event(_move_ev(100, _loc(0, C.LOCATION_HAND, 0),
                        _loc(0, C.LOCATION_DECK, 0, C.POS_FACEDOWN_ATTACK), C.REASON_EFFECT))
        var deck: Array = state.zones[0][C.LOCATION_DECK]
        _eq("deck size after bottom insert", deck.size(), 5)
        _eq("bottom insert goes to INDEX 0", (deck[0] as DuelState.Card).code, 100)
        _eq("bottom insert keeps old bottom at 1", (deck[1] as DuelState.Card).code, 200)
        _eq("bottom insert keeps the top last", (deck[4] as DuelState.Card).code, 203)
        # hand[0] (code 101 now) -> deck TOP: engine reports final seq 5
        state.apply_event(_move_ev(101, _loc(0, C.LOCATION_HAND, 0),
                        _loc(0, C.LOCATION_DECK, 5, C.POS_FACEDOWN_ATTACK), C.REASON_EFFECT))
        _eq("deck size after top insert", deck.size(), 6)
        _eq("top insert appends", (deck[5] as DuelState.Card).code, 101)
        # the mirror's predicted next draw (list back) must be the top card
        _eq("next draw pops the top", (deck.back() as DuelState.Card).code, 101)


## The engine's MOVE code is authoritative: a drifted from-slot object
## gets its code REPAIRED (the wrong card must never travel on with a
## stale code), and the repair is recorded for the debug recorder.
func _identity_authority() -> void:
        var state := _make_state()
        _seed(state)
        # simulate a drifted mirror: hand[0] holds code 999 (wrong)
        (state.zones[0][C.LOCATION_HAND][0] as DuelState.Card).code = 999
        state.apply_event(_move_ev(100, _loc(0, C.LOCATION_HAND, 0),
                        _loc(0, C.LOCATION_GRAVE, 0), C.REASON_DESTROY | C.REASON_BATTLE))
        var grave: Array = state.zones[0][C.LOCATION_GRAVE]
        _eq("engine code wins on move", (grave[0] as DuelState.Card).code, 100)
        _eq("repair recorded", state.last_identity_repair.get("had", 0), 999)
        _eq("repair notes the engine code", state.last_identity_repair.get("engine", 0), 100)
        # battle destroy carries the attacker cause when the context exists
        state._cause_battle_code = 700
        state.apply_event(_move_ev(101, _loc(0, C.LOCATION_HAND, 0),
                        _loc(0, C.LOCATION_GRAVE, 1), C.REASON_DESTROY | C.REASON_BATTLE))
        _eq("battle cause attached", (grave[1] as DuelState.Card).cause_code, 700)


## resync_zone_from_engine reorders a drifted list zone by the engine's
## code list while preserving the card objects.
func _zone_self_heal() -> void:
        var state := _make_state()
        _seed(state)
        # engine truth: [102, 100, 101] (the mirror is rotated); the
        # original OBJECTS (by code) must survive the reorder, not be
        # replaced by synthesized cards
        var before: Array = (state.zones[0][C.LOCATION_HAND] as Array).duplicate()
        state.resync_zone_from_engine(0, C.LOCATION_HAND, [
                        {"code": 102}, {"code": 100}, {"code": 101},
        ])
        # _reorder_from_codes replaces the zone array - re-read it
        var hand: Array = state.zones[0][C.LOCATION_HAND]
        _eq("heal reorders to engine order",
                        [(hand[0] as DuelState.Card).code, (hand[1] as DuelState.Card).code,
                        (hand[2] as DuelState.Card).code], [102, 100, 101])
        var preserved := true
        for card in hand:
                if not before.has(card):
                        preserved = false
        _eq("heal preserves card objects", preserved, true)
        _eq("heal re-sequences", (hand[1] as DuelState.Card).seq, 1)


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s - got %s want %s" % [what, str(got), str(want)])
