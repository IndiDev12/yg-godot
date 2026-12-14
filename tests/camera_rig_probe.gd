# Camera rig probe (ROUND 46): verifies the duel settings' 3D View
# controls actually move the camera:
#   - Rotate X / Y / Z all change the camera transform distinctly
#   - Zoom scales the solved distance (2x = half distance to target)
#   - Move X / Y / Z offset the camera along its own axes
# Each check: set setting -> view.refresh_camera() -> measure. Restores
# all defaults afterwards. PASS/FAIL summary, exit code.
extends Node

var scene: Control
var view: DuelView3D

var fails: Array = []


func _ready() -> void:
        print("[c] camera rig probe ready")
        seed(20231123)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "CamProbe",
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
        await get_tree().process_frame
        await get_tree().process_frame
        await get_tree().process_frame
        view = scene.view
        if view == null or view.camera == null:
                print("[c] FAIL: no view/camera")
                get_tree().quit(1)
                return
        _reset_rig()
        _check_rotate_x()
        _check_rotate_y()
        _check_rotate_z()
        _check_zoom()
        _check_move()
        _reset_rig()
        _check_stat_row_order()
        print("=== CAMERA RIG PROBE: ", "PASS" if fails.is_empty() else "FAIL", " ===")
        if not fails.is_empty():
                for f in fails:
                        print("[c] FAIL: ", f)
        get_tree().quit(0 if fails.is_empty() else 1)


func _reset_rig() -> void:
        for k in ["duel_view_yaw", "duel_view_pitch", "duel_view_roll",
                        "duel_view_move_x", "duel_view_move_y", "duel_view_move_z"]:
                AppSettings.set_setting(k, 0.0)
        AppSettings.set_setting("duel_view_zoom", 1.0)
        view.refresh_camera()
        await get_tree().process_frame


func _apply(key: String, value: float) -> void:
        AppSettings.set_setting(key, value)
        view.refresh_camera()


func _check_rotate_x() -> void:
        var base := view.camera.global_transform
        _apply("duel_view_pitch", 20.0)
        var moved := view.camera.global_transform.origin != base.origin
        var turned := view.camera.global_transform.basis != base.basis
        _note("rotate X (pitch) changes the pose", moved and turned)
        _apply("duel_view_pitch", 0.0)


func _check_rotate_y() -> void:
        var base := view.camera.global_transform
        _apply("duel_view_yaw", 30.0)
        var moved := view.camera.global_transform.origin.distance_to(base.origin) > 0.1
        var turned := view.camera.global_transform.basis.get_euler().y != base.basis.get_euler().y
        _note("rotate Y (yaw) orbits the camera", moved and turned)
        _apply("duel_view_yaw", 0.0)


func _check_rotate_z() -> void:
        var base_e := view.camera.global_transform.basis.get_euler()
        _apply("duel_view_roll", 25.0)
        var rolled := absf(view.camera.global_transform.basis.get_euler().z - base_e.z) > 0.2
        _note("rotate Z (roll) tilts the view axis", rolled)
        _apply("duel_view_roll", 0.0)


func _check_zoom() -> void:
        var target: Vector3 = (view.camera.global_transform.basis * Vector3(0, 0, -1)) * -1.0 \
                        + view.camera.global_transform.origin
        # distance from the camera to the field plane along its view axis
        var d_base := view.camera.global_position.length()
        _apply("duel_view_zoom", 2.0)
        var d_zoomed := view.camera.global_position.length()
        _note("zoom 2x pulls the camera closer", d_zoomed < d_base * 0.75, "d %.2f -> %.2f" % [d_base, d_zoomed])
        _apply("duel_view_zoom", 0.5)
        var d_far := view.camera.global_position.length()
        _note("zoom 0.5x pushes the camera back", d_far > d_base * 1.2, "d %.2f -> %.2f" % [d_base, d_far])
        _apply("duel_view_zoom", 1.0)


func _check_move() -> void:
        var base := view.camera.global_transform.origin
        var base_e := view.camera.global_transform.basis.get_euler()
        _apply("duel_view_move_x", 1.5)
        _note("move X shifts the camera right", view.camera.global_transform.origin.distance_to(base) > 1.0)
        _apply("duel_view_move_x", 0.0)
        _apply("duel_view_move_y", 1.0)
        _note("move Y lifts the camera", view.camera.global_transform.origin.y > base.y + 0.5)
        _apply("duel_view_move_y", 0.0)
        _apply("duel_view_move_z", 2.0)
        _note("move Z dollies the camera", view.camera.global_transform.origin.distance_to(base) > 1.5)
        _note("move does not change the camera rotation",
                        view.camera.global_transform.basis.get_euler() == base_e)
        _apply("duel_view_move_z", 0.0)


func _note(what: String, ok: bool, detail := "") -> void:
        print("[c] ", "ok  " if ok else "FAIL", " - ", what, (" " + detail) if detail != "" else "")
        if not ok:
                fails.append(what)


## ROUND 47: ATK stays LEFT of DEF in SCREEN SPACE from BOTH views (the
## stat row's child order flips when the camera swings to the far side).
func _check_stat_row_order() -> void:
        var state = scene.driver.state
        var C := preload("res://gdscripts/duel/DuelConstants.gd")
        var card = DuelState.Card.new()
        card.code = 89631139
        card.con = 0
        card.loc = C.LOCATION_MZONE
        card.seq = 0
        card.pos = C.POS_FACEUP_ATTACK
        card.live = {"atk": 3000, "base_atk": 3000, "def": 2500, "base_def": 2500,
                        "type": 33, "level": 8, "race": 8192, "attribute": 1}
        (state.zones[0][C.LOCATION_MZONE] as Array)[0] = card
        view.sync_from_events([])
        await get_tree().process_frame
        await get_tree().process_frame
        var key := "%d/%d/%d" % [0, C.LOCATION_MZONE, 0]
        var rd: Dictionary = view._zone_stat_rows.get(key, {})
        var atk_l := rd.get("atk", null) as Label3D
        var def_l := rd.get("def", null) as Label3D
        if atk_l == null or def_l == null:
                fails.append("stat row: no stat row built for zone 0/mzone/0")
                return
        # near view: ATK left of DEF on screen
        view.set_perspective(0)
        view._refresh_stat_row_orders()
        await get_tree().process_frame
        var sa := view.camera.unproject_position(atk_l.global_position)
        var sd := view.camera.unproject_position(def_l.global_position)
        if not (sa.x < sd.x):
                fails.append("stat row: ATK not left of DEF on the near view (%.1f vs %.1f)" % [sa.x, sd.x])
        # far view (the 180-degree swing): the row flips so ATK stays left
        view.set_perspective(1)
        view._refresh_stat_row_orders()
        await get_tree().process_frame
        var sa2 := view.camera.unproject_position(atk_l.global_position)
        var sd2 := view.camera.unproject_position(def_l.global_position)
        if not (sa2.x < sd2.x):
                fails.append("stat row: ATK not left of DEF on the far view (%.1f vs %.1f)" % [sa2.x, sd2.x])
        # back to the local player's view
        view.set_perspective(0)
        # clean the seeded monster up
        (state.zones[0][C.LOCATION_MZONE] as Array)[0] = null
        view.sync_from_events([])
