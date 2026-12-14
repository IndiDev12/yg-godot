# Standalone response-popup smoke check (no engine needed):
#   godot --headless --path . res://tests/popup_standalone_check.tscn
# Instantiates the popup directly, drives both modes (chains + select),
# the toggle / confirm / cancel flow, and the ROUND 45 centered
# placement (the smart positioning is retired).
extends Node

var checks := 0
var failures: Array[String] = []
var popup: DuelPopup
var pane: Control


func _ready() -> void:
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        pane = Control.new()
        pane.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        add_child(pane)
        # ROUND 53: the popup's canonical chrome lives in its TSCN - the
        # check instantiates the scene so it tests the REAL chrome
        var popup_scene: PackedScene = load("res://scenes/reusable_components/DuelPopup.tscn")
        popup = popup_scene.instantiate() as DuelPopup
        pane.add_child(popup)
        await get_tree().process_frame
        await _chains_mode()
        await _select_mode()
        await _position_math()
        print("popup standalone checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[psc] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _chains_mode() -> void:
        var picked: Array = []
        popup.option_picked.connect(func(i: int) -> void: picked.append(i))
        popup.open_chains([
                        {"code": 33396948, "con": 0, "loc": 0, "seq": 0},
                        {"code": 7902349, "con": 0, "loc": 0, "seq": 1},
        ], false, {0: "Your", 1: "Their"}, "Test chains")
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("chains: opens", popup.is_open(), true)
        # ROUND 49: the chains entries are the horizontal STRIP (_row)
        _eq("chains: entries", popup._row.get_children().size(), 2)
        var pass_btn: Button = null
        for b in popup.find_children("*", "Button", true, false):
                if (b as Button).text == "Pass":
                        pass_btn = b
        _eq("chains: pass button", pass_btn != null, true)
        if pass_btn != null:
                pass_btn.pressed.emit()
        _eq("chains: pass answers -1", picked, [-1])
        _eq("chains: closes on pass", popup.is_open(), false)


func _select_mode() -> void:
        var toggled: Array = []
        var confirmed: Array = []
        popup.selection_toggled.connect(func(i: int, s: bool) -> void: toggled.append([i, s]))
        popup.selection_confirmed.connect(func() -> void: confirmed.append(1))
        var cards: Array = [
                        {"code": 33396948, "con": 0, "loc": 3, "seq": 0},
                        {"code": 7902349, "con": 0, "loc": 0, "seq": 4},
                        {"code": 44519536, "con": 0, "loc": 3, "seq": 1},
        ]
        popup.open_select(cards, 2, 2, true, {0: "Your", 1: "Their"},
                        "Pick two", Vector2(640, 300),
                        Rect2(230, 547, 820, 173), "test")
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("select: opens", popup.is_open(), true)
        _eq("select: entries", popup._row.get_children().size(), 3)
        _eq("select: no selection yet", popup.selected_indices(), [])
        # click the first and second entry buttons (full-rect flat buttons)
        var entry_btns: Array = []
        for entry in popup._row.get_children():
                for b in (entry as Control).find_children("*", "Button", true, false):
                        entry_btns.append(b)
        _eq("select: entry buttons", entry_btns.size(), 3)
        if entry_btns.size() == 3:
                (entry_btns[0] as Button).pressed.emit()
                (entry_btns[1] as Button).pressed.emit()
        _eq("select: toggle events", toggled, [[0, true], [1, true]])
        _eq("select: exact fill auto-confirms", confirmed, [1])
        _eq("select: closes after auto-confirm", popup.is_open(), false)


func _position_math() -> void:
        # ROUND 45: every popup centers EXACTLY in the view (the smart
        # positioning - anchors, hand-band avoidance - is retired)
        popup.visible = true
        # pin the size so the centered expectations are deterministic
        popup.custom_minimum_size = Vector2(400, 200)
        popup.size = Vector2(400, 200)
        popup._apply_placement()
        await get_tree().process_frame
        await get_tree().process_frame
        var pane_size := pane.size
        var got_size := popup.size
        var pos := popup.position
        _eq("position: centered x", absf(pos.x - (pane_size.x - got_size.x) * 0.5) < 1.0, true)
        _eq("position: centered y", absf(pos.y - (pane_size.y - got_size.y) * 0.5) < 1.0, true)
        _eq("position: fully inside pane",
                        pos.x >= 0.0 and pos.y >= 0.0
                        and pos.x + got_size.x <= pane_size.x
                        and pos.y + got_size.y <= pane_size.y, true)


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s - got %s want %s" % [what, str(got), str(want)])
