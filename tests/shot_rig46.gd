extends Node
# ROUND 46 screenshot harness: boots the real Duel scene (single mode),
# waits for the first prompt, then screenshots the 3D view under the
# new camera rig settings (default / orbit / zoom / roll+move) so the
# field text sizes and framing can be checked by eye.
var scene: Control
var driver
var view
var out_dir := "/tmp/shots46"


func _ready() -> void:
        DirAccess.make_dir_recursive_absolute(out_dir)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "Tester", "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path("res://deck/Gem-knight.ydk"),
                "mode": "single", "format": "MR5", "lp": 8000, "hand": 5, "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        call_deferred("_hook")


func _hook() -> void:
        driver = scene.driver
        view = scene.view
        _wait_prompt_then_shoot()


func _wait_prompt_then_shoot() -> void:
        for i in 2400:
                if driver != null and not driver.get_pending_prompt().is_empty():
                        print("[shot] prompt arrived at frame ", i)
                        break
                if i % 300 == 0:
                        print("[shot] waiting... frame ", i, " running=", driver != null and driver.running)
                await get_tree().process_frame
        # let the opening timeline play out
        for i in 120:
                await get_tree().process_frame
        _reset()
        await _shot("01_default")
        _apply("duel_view_yaw", 30.0)
        await _shot("02_yaw30")
        _apply("duel_view_zoom", 1.8)
        await _shot("03_zoom18_yaw30")
        _reset()
        _apply("duel_view_zoom", 1.8)
        await _shot("04_zoom18")
        _reset()
        _apply("duel_view_roll", 18.0)
        await _shot("05_roll18")
        _reset()
        _apply("duel_view_move_x", 1.2)
        _apply("duel_view_move_y", 0.5)
        await _shot("06_move")
        _reset()
        await _shot("07_restored")
        print("[shot] done")
        get_tree().quit(0)


func _apply(key: String, value: float) -> void:
        AppSettings.set_setting(key, value)
        view.refresh_camera()
        await get_tree().process_frame
        await get_tree().process_frame


func _reset() -> void:
        for k in ["duel_view_yaw", "duel_view_pitch", "duel_view_roll",
                        "duel_view_move_x", "duel_view_move_y", "duel_view_move_z"]:
                AppSettings.set_setting(k, 0.0)
        AppSettings.set_setting("duel_view_zoom", 1.0)
        view.refresh_camera()
        await get_tree().process_frame


func _shot(name: String) -> void:
        await get_tree().process_frame
        await RenderingServer.frame_post_draw
        var img := get_viewport().get_texture().get_image()
        img.save_png("%s/%s.png" % [out_dir, name])
        print("[shot] saved ", name, " ", img.get_size())
        await get_tree().process_frame
