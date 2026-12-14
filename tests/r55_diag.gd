# ROUND 55 diagnostic: frame-by-frame trace of the near hand through the
# opening deal, the first turn draw and a hand EXIT (normal summon),
# plus the popup console rect. Numeric - headless safe.
#   godot --headless --path . res://tests/r55_diag.tscn
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var scene: Control
var view: DuelView3D
var driver
var frame := 0
var last_key := ""
var phase := "boot"
var idle_seen := false


func _ready() -> void:
        seed(20251215)
        get_window().size = Vector2i(1280, 720)
        for _i in 3:
                await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "Diag55", "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path("res://deck/Gem-knight.ydk"),
                "mode": "single", "format": "GOAT", "lp": 8000, "hand": 5, "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 5:
                await get_tree().process_frame
        view = scene.view
        driver = scene.driver
        print("[r55] diag ready")


func _process(_d: float) -> void:
        frame += 1
        if driver == null or view == null or view.state == null:
                return
        # auto-answer every prompt except leaving the idle one to us for a beat
        if not driver.get_pending_prompt().is_empty() and phase != "done":
                var p: Dictionary = driver.get_pending_prompt()
                _answer(p)
        _trace_hand()
        _trace_popup()
        if phase == "boot" and not scene._idle_prompt.is_empty():
                # first idle prompt reached: opening + first draw traced; summon now
                phase = "summoning"
                var pm: Dictionary = scene._idle_prompt
                if not (pm.get("summonable", []) as Array).is_empty():
                        driver._set_engine(DuelMessages.resp_command(0))
                        print("[r55] t=%d answered IDLECMD summon(0)" % frame)
                        phase = "summon_answered"
                else:
                        print("[r55] t=%d first idle: no summonable" % frame)
                        _finish()
        elif phase == "summon_answered" and not scene._idle_prompt.is_empty():
                print("[r55] t=%d back at idle after summon" % frame)
                _finish()


func _answer(p: Dictionary) -> void:
        if bool(p.get("_diag_answered", false)):
                return
        p["_diag_answered"] = true
        match int(p.get("id", -1)):
                C.MSG_SELECT_BATTLECMD:
                        driver._set_engine(DuelMessages.resp_command(3))
                C.MSG_SELECT_IDLECMD:
                        return  # handled by the phase logic
                C.MSG_SELECT_CHAIN:
                        driver._set_engine(DuelMessages.resp_i32(-1))
                C.MSG_SELECT_CARD, C.MSG_SELECT_TRIBUTE:
                        var cards: Array = p.get("cards", [])
                        var n := clampi(int(p.get("min", 1)), 0, cards.size())
                        var idx: Array = []
                        for i in n:
                                idx.append(i)
                        driver._set_engine(DuelMessages.resp_card_indices(idx))
                C.MSG_SELECT_SUM:
                        driver._set_engine(DuelMessages.resp_sum(DuelMessages.solve_sum(p)))
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        var picks: Array = []
                        var flag := int(p.get("flag", 0))
                        var count := int(p.get("count", 1))
                        for seq in 7:
                                if picks.size() >= count:
                                        break
                                if (flag & (1 << seq)) == 0:
                                        picks.append(seq)
                        driver._set_engine(DuelMessages.resp_places(picks))
                C.MSG_SELECT_POSITION:
                        driver._set_engine(DuelMessages.resp_i32(C.POS_FACEUP_ATTACK))
                C.MSG_SELECT_OPTION, C.MSG_SELECT_EFFECTYN, C.MSG_SELECT_YESNO:
                        driver._set_engine(DuelMessages.resp_i32(1))
                _:
                        driver._set_engine(DuelMessages.resp_i32(0))


## one line per "interesting" frame: state-index order vs live x positions
func _trace_hand() -> void:
        if view.state == null:
                return
        var hand: Array = view.state.zones[0][C.LOCATION_HAND]
        if hand.is_empty():
                return
        var row: HBox3D = view._hand_rows[0]
        var parts := ""
        var xs: Array = []
        var anim_any := false
        for i in hand.size():
                var card = hand[i]
                if card == null:
                        continue
                var pending: bool = view._pending_hand_cards.has(card)
                var cv: DuelCardView = view._views.get(card, null)
                if cv == null or not is_instance_valid(cv):
                        parts += "[%d:--]" % i
                        continue
                if pending:
                        parts += "[%d:P%s]" % [i, _fmt(cv.position)]
                else:
                        parts += "[%d:%s%s]" % [i, _fmt(cv.position), "A" if cv.is_animating() else ""]
                        xs.append(cv.position.x)
                        if cv.is_animating():
                                anim_any = true
        var key := "%s|%d|%s" % [phase, row.get_child_count(), parts]
        if key != last_key:
                last_key = key
                print("[r55] t=%d m=%d %s %s" % [frame, row.get_child_count(),
                                "ANIM" if anim_any else "rest", parts])
        # order violation check: presented cards' x must be strictly increasing
        if xs.size() >= 2:
                for k in range(1, xs.size()):
                        if xs[k] < xs[k - 1] - 0.001:
                                print("[r55] t=%d ORDER VIOLATION: %s" % [frame, str(xs)])


func _trace_popup() -> void:
        var popup = scene.popup
        if popup == null or not popup.visible:
                return
        if popup.mode == popup.Mode.MODE_PICK_STATUS:
                var r: Rect2 = scene._popup_console_rect()
                print("[r55] t=%d BAR pos=%s size=%s console_rect=%s pane=%s" % [
                                frame, popup.position, popup.size, r, scene.viewport_pane.size])


func _fmt(v: Vector3) -> String:
        return "(%.2f,%.2f)" % [v.x, v.y]


func _finish() -> void:
        if phase == "done":
                return
        phase = "done"
        print("[r55] diag complete at frame %d" % frame)
        await get_tree().create_timer(0.2).timeout
        get_tree().quit()
