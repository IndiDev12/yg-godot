# Headless check for the ROUND 31/32 fixes:
#   1. The pile viewer opens a player-B EXTRA DECK (the exact reported
#      crash: card.get(key, default) on a DuelState.Card OBJECT hit
#      Godot's single-argument Object.get and errored every open) and
#      builds entries without a single script error.
#   2. known_face transitions: a public card returned to the deck stays
#      KNOWN, a shuffled card goes back to unknown; extra-deck seeds
#      carry NO per-card flag (round 32: the owner knowledge is the
#      viewer's perspective gate, not a card property).
#   3. Grave causes: the chain's trigger explains effect moves, the
#      attacker explains battle destroys, activation COSTS are
#      attributed to the activating card (deferred to its CHAINING),
#      tributes to the summoned monster - and a move AFTER the chain
#      ended carries NO stale cause.
#   godot --headless --path . res://tests/pile_cause_check.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const M := preload("res://gdscripts/duel/DuelMessages.gd")

const BLUE_EYES := 89631139
const MST := 19613556
const GREEN_GADGET := 41172955
const RED_GADGET := 86445415
const DARK_HOLE := 5318639

var checks := 0
var failures: Array[String] = []


func _ready() -> void:
        _check_pile_viewer_opens()
        _check_known_face()
        _check_causes()
        print("pile + cause checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[pcc] FAIL: ", f)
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
# 1. the pile viewer opens player B's extra deck without errors
# ============================================================

func _check_pile_viewer_opens() -> void:
        var viewer = load("res://gdscripts/duel/duel_pile_viewer.gd").new()
        add_child(viewer)
        var state = _make_state()
        var cards: Array = state.zones[1][C.LOCATION_EXTRA]
        viewer.open_pile(1, C.LOCATION_EXTRA, cards, "B", false, false)
        await get_tree().process_frame
        _eq("pile viewer built every extra-deck entry",
                        viewer._row.get_child_count(), cards.size())
        # covers: no entry may hold a face texture (all unknown)
        var art_children = viewer.find_children("*", "TextureRect", true, false)
        var covers_ok := true
        for t in art_children:
                if t.has_meta("code") and t.texture != null \
                                and t.texture != CardThumbnailLoader.DEFAULT_TEXTURE:
                        covers_ok = false
        _true("viewer: face textures only where known", covers_ok)
        viewer.queue_free()


# ============================================================
# 2. known_face transitions
# ============================================================

func _check_known_face() -> void:
        var state = _make_state()
        # ROUND 32: the extra-deck owner knowledge is the VIEWER's
        # perspective rule, NOT a per-card flag - seeds carry no flag
        # (the pile viewer's show_faces gate, keyed on view.perspective,
        # decides; the old seed marking showed A's extra to BOTH sides)
        _true("extra-deck seeds carry no per-card known_face",
                        not (state.zones[0][C.LOCATION_EXTRA][0]).known_face)
        _true("opponent extra deck seeds unknown too",
                        not (state.zones[1][C.LOCATION_EXTRA][0]).known_face)
        # a face-up monster returns to the deck -> KNOWN to its owner
        var mon = state.zones[0][C.LOCATION_MZONE][0]
        state.apply_event(_move(mon, C.LOCATION_DECK))
        _true("public monster -> deck top is known", mon.known_face)
        # after a shuffle the position knowledge is gone
        state.apply_event({"id": C.MSG_SHUFFLE_DECK, "name": "SHUFFLE_DECK", "player": 0})
        _true("shuffle clears deck known faces", not mon.known_face)
        # the opponent's face-down set returns to their hand -> unknown
        var opp_mon = state.zones[1][C.LOCATION_MZONE][1]
        state.apply_event(_move(opp_mon, C.LOCATION_DECK))
        _true("opponent facedown -> deck stays unknown", not opp_mon.known_face)
        # a grave card (public pile) returned to the deck -> known
        var grave_card = state.zones[0][C.LOCATION_GRAVE][0]
        state.apply_event(_move(grave_card, C.LOCATION_DECK))
        _true("grave -> deck is known (grave is public)", grave_card.known_face)


# ============================================================
# 3. grave causes
# ============================================================

func _check_causes() -> void:
        var state = _make_state()
        state.local_player = 0
        # 3a: battle destroy - the attacker is the cause
        state.apply_event({"id": C.MSG_BATTLE, "name": "BATTLE",
                        "attacker": {"con": 1, "loc": C.LOCATION_MZONE, "seq": 0, "pos": 0}})
        var victim = state.zones[0][C.LOCATION_MZONE][0]
        state.apply_event(_to_grave(victim, C.REASON_DESTROY | C.REASON_BATTLE))
        _eq("battle destroy names the attacker (Blue-Eyes)", victim.cause_code, BLUE_EYES)
        # 3b: effect destroy DURING a chain - the chain trigger is the cause
        state.apply_event({"id": C.MSG_CHAINING, "name": "CHAINING", "code": DARK_HOLE,
                        "handler": {"con": 0, "loc": C.LOCATION_SZONE, "seq": 0, "pos": 0},
                        "trigger": {"con": 0, "loc": C.LOCATION_GRAVE, "seq": 0},
                        "desc": 0, "chain_count": 1})
        var victim2 = state.zones[0][C.LOCATION_MZONE][1] \
                        if state.zones[0][C.LOCATION_MZONE].size() > 1 else null
        if victim2 != null:
                state.apply_event(_to_grave(victim2, C.REASON_DESTROY | C.REASON_EFFECT))
                _eq("effect destroy during chain names Dark Hole", victim2.cause_code, DARK_HOLE)
        # 3c: the chain ends - a later effect move carries NO stale cause
        state.apply_event({"id": C.MSG_CHAIN_END, "name": "CHAIN_END"})
        var grave_card = state.zones[0][C.LOCATION_GRAVE][0]
        state.apply_event(_to_grave(grave_card, C.REASON_EFFECT))
        _eq("post-chain effect move has no stale cause", grave_card.cause_code, 0)
        # 3d: a PRE-ACTIVATION cost (paid BEFORE the chain forms -
        # EFFECT_ACTIVATE_COST style) is attributed to the activating
        # card when its CHAINING lands (the pending-defer path)
        var cost_card = state.zones[0][C.LOCATION_HAND][0]
        var tribute = state.zones[0][C.LOCATION_HAND][1]
        state.apply_event(_to_grave(cost_card, C.REASON_COST | C.REASON_DISCARD))
        state.apply_event({"id": C.MSG_CHAINING, "name": "CHAINING", "code": MST,
                        "handler": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "trigger": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                        "desc": 0, "chain_count": 1})
        _eq("pre-activation cost names the activated card (MST)", cost_card.cause_code, MST)
        # 3d2: ROUND 32 - the ENGINE's own order for activation costs
        # (processor.cpp AddChain writes MSG_CHAINING in step 2 and pays
        # ExecuteCost in step 6): the discard MOVE lands while the
        # consumer's chain is ALREADY LIVE - it must name THAT chain's
        # card on the spot (the Trade-In bug: it deferred to the NEXT
        # chain / a later summon and blamed the wrong card)
        state.seed_zone_card(0, BLUE_EYES, C.LOCATION_HAND, 2, C.POS_FACEUP_ATTACK)
        var live_cost = state.zones[0][C.LOCATION_HAND][0]
        state.apply_event({"id": C.MSG_CHAINING, "name": "CHAINING", "code": DARK_HOLE,
                        "handler": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0, "pos": 0},
                        "trigger": {"con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                        "desc": 0, "chain_count": 2})
        state.apply_event(_to_grave(live_cost, C.REASON_COST | C.REASON_DISCARD))
        _eq("live-chain cost names the chain's card (Dark Hole)",
                        live_cost.cause_code, DARK_HOLE)
        # 3e: a tribute waits for the summon that consumes it
        state.apply_event(_to_grave(tribute, C.REASON_RELEASE | C.REASON_SUMMON))
        _eq("tribute cause pending before the summon", tribute.cause_code, 0)
        state.apply_event({"id": C.MSG_SUMMONING, "name": "SUMMONING", "code": GREEN_GADGET,
                        "con": 0, "loc": C.LOCATION_MZONE, "seq": 2, "pos": 1})
        _eq("tribute names the summoned monster", tribute.cause_code, GREEN_GADGET)


# ============================================================
# helpers
# ============================================================

func _make_state():
        var state = load("res://gdscripts/duel/DuelState.gd").new()
        state.local_player = 0
        state.seed_zone_card(0, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK)
        state.seed_zone_card(0, GREEN_GADGET, C.LOCATION_MZONE, 1, C.POS_FACEUP_ATTACK)
        state.seed_zone_card(0, MST, C.LOCATION_SZONE, 0, C.POS_FACEDOWN_ATTACK)
        state.seed_zone_card(0, DARK_HOLE, C.LOCATION_GRAVE, 0, C.POS_FACEUP_ATTACK)
        state.seed_zone_card(0, BLUE_EYES, C.LOCATION_HAND, 0, C.POS_FACEUP_ATTACK)
        state.seed_zone_card(0, GREEN_GADGET, C.LOCATION_HAND, 1, C.POS_FACEUP_ATTACK)
        state.seed_deck_card(0, BLUE_EYES, false)
        state.seed_deck_card(0, RED_GADGET, false)
        state.seed_deck_card(0, GREEN_GADGET, true)
        state.seed_deck_card(1, BLUE_EYES, true)
        state.seed_zone_card(1, BLUE_EYES, C.LOCATION_MZONE, 0, C.POS_FACEUP_ATTACK)
        state.seed_zone_card(1, RED_GADGET, C.LOCATION_MZONE, 1, C.POS_FACEDOWN_DEFENSE)
        return state


func _move(card, to_loc: int) -> Dictionary:
        var from := {"con": card.con, "loc": card.loc, "seq": card.seq, "pos": card.pos}
        return {"id": C.MSG_MOVE, "name": "MOVE", "code": card.code, "from": from,
                        "to": {"con": card.con, "loc": to_loc, "seq": 0, "pos": 1},
                        "reason": 0}


func _to_grave(card, reason: int) -> Dictionary:
        var from := {"con": card.con, "loc": card.loc, "seq": card.seq, "pos": card.pos}
        return {"id": C.MSG_MOVE, "name": "MOVE", "code": card.code, "from": from,
                        "to": {"con": card.con, "loc": C.LOCATION_GRAVE, "seq": 0, "pos": 1},
                        "reason": reason}
