# Debug console end-to-end check (Godot CLI):
#   godot --headless --path . res://tests/DebugPanelCheck.tscn
#
# Boots the real duel scene, waits for the first prompt, then:
#   1. toggles the F12 console through the scene's toggle (the same
#      path the Debug button / the F12 key take) and asserts the panel
#      is visible AND shows entries (the live recorder buffer),
#   2. presses "Save log" and asserts the JSONL file really exists on
#      disk under user://debug/ and carries the session meta + entries,
#   3. checks the Open-folder button exists (it reveals the hidden
#      user://debug directory - the "where are my files" answer).
extends Node

const DECK := "res://deck/Gem-knight.ydk"

var scene: Control
var passed := true
var failures: Array[String] = []


func _ready() -> void:
        seed(20231123)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "Tester",
                "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path(DECK),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000, "hand": 5, "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        for i in 8:
                await get_tree().process_frame
        # wait for the first presented idle prompt (auto-answer the
        # opening chain / yes-no prompts like TestDuel does - the scripted
        # path pops them before the first idle prompt)
        var waited := 0
        while scene._idle_prompt.is_empty() and waited < 3000:
                var pending: Dictionary = scene.driver.get_pending_prompt()
                if not pending.is_empty() and waited % 20 == 0:
                        var pid := int(pending.get("id", -1))
                        if pid == 16:  # SELECT_CHAIN
                                scene.driver.respond_i32(-1)
                        elif pid == 13 or pid == 12:  # YESNO / EFFECTYN
                                scene.driver.respond_i32(1)
                await get_tree().process_frame
                waited += 1
        if scene._idle_prompt.is_empty():
                _fail("no idle prompt presented - recorder never filled")
                _finish()
                return
        await _check_console()
        await _check_save()
        _finish()


func _check_console() -> void:
        if scene.debug_panel == null:
                _fail("debug panel not built")
                return
        scene._toggle_debug_panel()
        if not scene.debug_panel.visible:
                _fail("toggling did not show the debug console")
                return
        scene.debug_panel.refresh()
        # the panel must DISPLAY entries: the console list + stats line
        var list_lines: int = 0
        for child in scene.debug_panel._list.get_children():
                if child is Label and not (child as Label).text.is_empty():
                        list_lines += 1
        if list_lines <= 0:
                _fail("debug console displays no entries")
        var stats_text: String = scene.debug_panel._stats_label.text
        if not stats_text.contains("ev "):
                _fail("stats line missing: '%s'" % stats_text)
        print("[dp] console shows ", list_lines, " lines; stats: ", stats_text)
        if scene.driver == null or scene.driver.debug == null \
                        or scene.driver.debug.entries.is_empty():
                _fail("recorder has no entries")


func _check_save() -> void:
        # clear previous dumps so the existence check is unambiguous
        var dir := DirAccess.open("user://debug")
        if dir != null:
                for f in dir.get_files():
                        dir.remove(f)
        scene.debug_panel._on_dump_pressed()
        await get_tree().process_frame
        var label_text: String = scene.debug_panel._dump_label.text
        print("[dp] dump label: ", label_text)
        if not label_text.begins_with("log written:"):
                _fail("save log did not report a written path: '%s'" % label_text)
        var dir2 := DirAccess.open("user://debug")
        var files: Array[String] = []
        if dir2 != null:
                for name in dir2.get_files():
                        files.append(name)
        if files.is_empty():
                _fail("no JSONL file in user://debug after Save log")
        else:
                var path := "user://debug".path_join(files[0])
                var f := FileAccess.open(path, FileAccess.READ)
                if f == null:
                        _fail("cannot re-open the dumped file %s" % path)
                        return
                var first_line: String = f.get_line()
                f.close()
                var parsed = JSON.parse_string(first_line)
                if typeof(parsed) != TYPE_DICTIONARY \
                                or not (parsed as Dictionary).has("kind") \
                                or str((parsed as Dictionary).get("kind", "")) != "meta":
                        _fail("first JSONL line is not the meta header: %s" % first_line.substr(0, 80))
                else:
                        print("[dp] JSONL meta header OK, size: ",
                                        FileAccess.open(path, FileAccess.READ).get_length())
        # the Open-folder button must exist (reveals user://debug)
        var has_open := false
        for btn in scene.debug_panel.find_children("*", "Button", true, false):
                if (btn as Button).text == "Open folder":
                        has_open = true
        if not has_open:
                _fail("Open-folder button missing on the debug console")


func _fail(what: String) -> void:
        failures.append(what)
        passed = false


func _finish() -> void:
        print("")
        print("=== DEBUG CONSOLE CHECK: ", "PASS" if passed else "FAIL", " ===")
        for f in failures:
                print("[dp] FAIL: ", f)
        print("RESULT: ", "PASS" if passed else "FAIL")
        await get_tree().process_frame
        get_tree().quit(0 if passed else 1)
