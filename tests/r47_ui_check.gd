# ROUND 47 standalone UI checks (no engine needed):
#   godot --headless --path . res://tests/r47_ui_check.tscn
# Covers the round-47 popup + preview changes:
#   1. the title EXPANDS the popup horizontally (autowrap off until the
#      pane would clip it)
#   2. the small related-card CHIP beside the title (set_title_art)
#   3. collapse hides EVERY thumbnail (art rows + chip); expand restores
#   4. the PLACE BAR design (bar chrome + running count + confirm)
#   5. the preview's UNKNOWN-card mode (cover, grayed panels, hidden
#      badges, empty text) and its reset on the next real card
extends Node

const COVER := preload("res://assets/themes/default/textures/card_covers/cover.jpg")

var checks := 0
var failures: Array[String] = []
var popup: DuelPopup
var preview: Control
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
        var pv: PackedScene = load("res://scenes/reusable_components/card_preview.tscn")
        preview = pv.instantiate()
        add_child(preview)
        await get_tree().process_frame
        await _title_horizontal()
        await _title_chip()
        await _collapse_art_rows()
        await _place_bar()
        await _preview_unknown()
        print("r47 ui checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[r47] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _title_horizontal() -> void:
        # a LONG title must widen the popup, not wrap into extra height:
        # autowrap stays OFF and the one-line minimum drives the width
        popup.open_select([
                        {"code": 33396948, "con": 0, "loc": 0, "seq": 0},
                        {"code": 7902349, "con": 0, "loc": 0, "seq": 1},
        ], 1, 1, true, {0: "Your", 1: "Their"}, "Select cards", Vector2.ZERO, Rect2())
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("title: short title opens", popup.is_open(), true)
        _eq("title: autowrap off", popup._title.autowrap_mode, TextServer.AUTOWRAP_OFF)
        var short_w := popup.size.x
        var short_h := popup.size.y
        var long_title := "Select a card to tribute for the summon of the Blue-Eyes White Dragon"
        popup.open_select([
                        {"code": 33396948, "con": 0, "loc": 0, "seq": 0},
        ], 1, 1, true, {0: "Your", 1: "Their"}, long_title, Vector2.ZERO, Rect2())
        await get_tree().process_frame
        await get_tree().process_frame
        # one line tall (the same content rows) but WIDER than the short one
        _eq("title: long title widens the popup", popup.size.x > short_w + 40.0, true)
        _eq("title: long title stays one line (no height growth)",
                        popup.size.y <= short_h + 2.0, true)
        _eq("title: autowrap still off", popup._title.autowrap_mode, TextServer.AUTOWRAP_OFF)


func _title_chip() -> void:
        popup.set_title_art(COVER)
        await get_tree().process_frame
        _eq("chip: rendered", popup._title_chip != null and is_instance_valid(popup._title_chip), true)
        if popup._title_chip != null:
                _eq("chip: in the header (left of the title)",
                                popup._title_chip.get_parent() == popup._title.get_parent(), true)
                _eq("chip: first child", popup._title_chip.get_parent().get_child(0) == popup._title_chip, true)
                _eq("chip: mouse-transparent", popup._title_chip.mouse_filter, Control.MOUSE_FILTER_IGNORE)
        # a mode switch clears it
        popup.show_yes_no("Clear the chip?")
        await get_tree().process_frame
        _eq("chip: cleared on mode switch",
                        popup._title_chip == null or not is_instance_valid(popup._title_chip), true)


func _collapse_art_rows() -> void:
        # ROUND 48: the yes/no prompts carry the art as the small TITLE
        # CHIP (the big 132x192 art row is retired - tight popups), so
        # the collapse art checks run on the CHIP the yes/no art lands on
        popup.show_yes_no("Use the effect?", "", COVER)
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("collapse: yes/no art row retired (chip instead)", popup._art_rows.size(), 0)
        _eq("collapse: chip exists (the yes/no art)", popup._title_chip != null, true)
        var chip: Control = popup._title_chip
        popup._toggle_collapse()
        await get_tree().process_frame
        _eq("collapse: chip hidden", chip == null or not chip.visible, true)
        popup._toggle_collapse()
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("expand: chip visible again", popup._title_chip != null and popup._title_chip.visible, true)
        popup._close()


func _place_bar() -> void:
        var confirmed: Array = []
        popup.confirm_pressed.connect(func() -> void: confirmed.append(1))
        popup.show_place_bar("Select zone to activate", "Click a highlighted zone", 2)
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("bar: opens", popup.is_open(), true)
        _eq("bar: bar row visible", popup._bar_row.visible, true)
        _eq("bar: header hidden", popup._box.get_child(0).visible, false)
        _eq("bar: confirm disabled below total", popup._bar_confirm.disabled, true)
        _eq("bar: title text", popup._bar_title.text, "Select zone to activate")
        popup.update_place_count(1, 2)
        _eq("bar: count in the title", popup._bar_title.text, "Select zone to activate  (1/2)")
        _eq("bar: still disabled at 1/2", popup._bar_confirm.disabled, true)
        popup.update_place_count(2, 2)
        _eq("bar: enabled at total", popup._bar_confirm.disabled, false)
        popup._bar_confirm.pressed.emit()
        _eq("bar: confirm answers", confirmed, [1])
        # a different mode resets the bar chrome
        popup.show_yes_no("Reset?")
        await get_tree().process_frame
        _eq("bar: other modes hide the bar", popup._bar_row.visible, false)
        _eq("bar: other modes show the header", popup._box.get_child(0).visible, true)
        popup._close()


func _preview_unknown() -> void:
        # an unknown card: cover texture, grayed translucent panels, every
        # badge hidden, EMPTY text
        preview.show_unknown()
        await get_tree().process_frame
        var pv := preview as Node
        _eq("unknown: name empty", (pv.get("card_name_label") as RichTextLabel).text, "")
        _eq("unknown: level badge hidden", (pv.get("level_rank_preview") as Control).visible, false)
        _eq("unknown: monster badge hidden", (pv.get("monster_type_preview") as Control).visible, false)
        _eq("unknown: spell/trap badge hidden", (pv.get("spell_trap_type_preview") as Control).visible, false)
        _eq("unknown: atk/def row hidden", (pv.get("monster_atk_def") as Control).visible, false)
        var tex_rect: Control = pv.get("card_preview_texture")
        _eq("unknown: cover texture", tex_rect.texture == COVER, true)
        var header: Control = pv.get("header_panel")
        _eq("unknown: header grayed", header.modulate.a < 0.9, true)
        # a real card resets the grayed panels
        var data: Dictionary = {
                        "id": 89631139, "name": "Blue-Eyes White Dragon", "desc": "...",
                        "type": 33, "attribute": 1, "race": 8192, "level": 8, "atk": 3000, "def": 2500,
        }
        preview.call("update_preview", data)
        await get_tree().process_frame
        _eq("unknown: reset on a real card", header.modulate.a >= 0.99, true)
        _eq("unknown: name restored", (pv.get("card_name_label") as RichTextLabel).text.find("Blue-Eyes White Dragon") >= 0, true)


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s - got %s want %s" % [what, str(got), str(want)])
