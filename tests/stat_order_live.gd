# Round 48 probe: the LIVE stat-row order behavior (no manual calls) -
# boots the duel scene, seeds live monsters on BOTH sides, swings the
# perspective the way the live self-mode does, waits for the natural
# _process frames, then measures the SCREEN order of ATK vs DEF for
# every stat row (ATK must stay LEFT of DEF in screen space from both
# views).
#   godot --headless --path . res://tests/StatOrderLive.tscn
extends Node

var scene: Control
var view: DuelView3D
var fails: Array = []


func _ready() -> void:
        print("[s] stat-order live probe ready")
        seed(20231124)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "StatOrder",
                "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path("res://deck/Gem-knight.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for _i in 4:
                await get_tree().process_frame
        view = scene.view
        if view == null or view.camera == null:
                print("[s] FAIL: no view/camera")
                get_tree().quit(1)
                return
        # let the opening timeline drain a bit so the board settles
        for _i in 40:
                await get_tree().process_frame
        var C := preload("res://gdscripts/duel/DuelConstants.gd")
        var state = scene.driver.state
        # live monsters on BOTH sides
        for con in 2:
                var card = DuelState.Card.new()
                card.code = 89631139
                card.con = con
                card.loc = C.LOCATION_MZONE
                card.seq = 1
                card.pos = C.POS_FACEUP_ATTACK
                card.live = {"atk": 3000, "base_atk": 3000, "def": 2500,
                                "base_def": 2500, "type": 33, "level": 8,
                                "race": 8192, "attribute": 1}
                (state.zones[con][C.LOCATION_MZONE] as Array)[1] = card
        view.sync_from_events([])
        for _i in 3:
                await get_tree().process_frame

        # ---- near view (perspective 0), natural frames only ----
        view.set_perspective(0)
        for _i in 6:
                await get_tree().process_frame
        _check_rows(0, "near view")

        # ---- far view (the 180-degree swing), natural frames only ----
        view.set_perspective(1)
        for _i in 6:
                await get_tree().process_frame
        _check_rows(1, "far view")

        # ---- back to near, natural frames only ----
        view.set_perspective(0)
        for _i in 6:
                await get_tree().process_frame
        _check_rows(0, "back to near view")

        print("=== STAT ORDER LIVE PROBE: ", "PASS" if fails.is_empty() else "FAIL", " ===")
        for f in fails:
                print("[s] FAIL: ", f)
        get_tree().quit(0 if fails.is_empty() else 1)


func _check_rows(expected_perspective: int, label: String) -> void:
        var C := preload("res://gdscripts/duel/DuelConstants.gd")
        for con in 2:
                var key := "%d/%d/%d" % [con, C.LOCATION_MZONE, 1]
                var rd: Dictionary = view._zone_stat_rows.get(key, {})
                var atk_l := rd.get("atk", null) as Label3D
                var def_l := rd.get("def", null) as Label3D
                if atk_l == null or def_l == null:
                        fails.append("%s: no stat row for con %d" % [label, con])
                        continue
                var sa := view.camera.unproject_position(atk_l.global_position)
                var sd := view.camera.unproject_position(def_l.global_position)
                var ok := sa.x < sd.x
                var order: String = str(row_meta_order(con, 1))
                print("[s] ", "ok  " if ok else "FAIL",
                                " - %s con=%d perspective=%d ATK.x=%.1f DEF.x=%.1f child_order=%s" % [
                                                label, con, expected_perspective, sa.x, sd.x, order])
                if not ok:
                        fails.append("%s: con %d ATK right of DEF (%.1f vs %.1f)" % [
                                        label, con, sa.x, sd.x])


func row_meta_order(con: int, seq: int) -> Array:
        var key := "%d/%d/%d" % [con, 0, seq]
        var rd: Dictionary = view._zone_stat_rows.get(key, {})
        var row := rd.get("row", null) as Node
        if row == null:
                return []
        var names: Array = []
        for child in row.get_children():
                if child is Label3D:
                        names.append(child.text if child.text != "" else str(child))
        return names
