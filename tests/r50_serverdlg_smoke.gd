# tests/r50_serverdlg_smoke.gd
# R50 smoke check for the server_settings_dialog.gd split: the dialog
# scene must load together with its new module files
# (gdscripts/duel/server_dialog/{config,duel_mode,sections}.gd), build
# its whole UI and answer the public API + the one-line delegators.
# The 3 standard probes never open this dialog, hence this probe.
#   godot --headless --path . res://tests/r50_serverdlg_smoke.tscn
# Known acceptable noise: "No .cdb card database found" (the deck list
# may be empty in that case - the dialog itself must still work).
extends Node

var failures: Array[String] = []


func _ready() -> void:
        var dlg: ServerSettingsDialog = null
        var scene := load("res://scenes/duel/ServerSettingsDialog.tscn")
        if scene == null or not (scene is PackedScene):
                _fail("ServerSettingsDialog.tscn failed to load")
        else:
                var inst: Node = (scene as PackedScene).instantiate()
                if not (inst is ServerSettingsDialog):
                        _fail("scene root is not a ServerSettingsDialog")
                else:
                        dlg = inst
                        add_child(dlg)
                        await get_tree().process_frame
                        await get_tree().process_frame
                        _check(dlg)
        for f in failures:
                print("[r50] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)


func _fail(reason: String) -> void:
        failures.append(reason)


func _check(dlg: ServerSettingsDialog) -> void:
        # _ready ran through the sections module: the widgets must exist
        if dlg._mode_option == null or dlg._mode_option.item_count == 0:
                _fail("duel mode dropdown missing/empty (sections module)")
        if dlg._format_option == null or dlg._format_option.item_count == 0:
                _fail("format dropdown missing/empty (sections module)")
        if dlg._start_button == null or dlg._nickname_edit == null:
                _fail("start button / nickname field missing (sections module)")
        # public API round-trip (open() runs refresh_state() through the
        # deck-list + duel-mode modules)
        dlg.open()
        if not dlg.visible:
                _fail("open() did not show the dialog")
        dlg.close()
        if dlg.visible:
                _fail("close() did not hide the dialog")
        # delegators resolve onto the modules and return sane values
        var cfg := dlg._build_config()
        if not (cfg is Dictionary) or not cfg.has("nickname") \
                        or not cfg.has("mode") or not cfg.has("format"):
                _fail("_build_config() delegator returned a bad config Dictionary")
        var deck_name: Variant = dlg._selected_deck_name()
        if not (deck_name is String):
                _fail("_selected_deck_name() delegator did not return a String")
        # a few harmless flows through the merged deck-list/duel-mode module
        dlg._on_mode_selected(0)
        dlg._update_start_availability()
        dlg._refresh_deck_list()
        dlg._refresh_partner_deck_list()
        dlg._on_second_deck_selected(0)
