# r50_editor_smoke.gd - R50 DeckEditor split smoke test.
# The 3 standard probes never open the deck editor, so this checks that the
# split-up editor still works: the scene must instantiate, the root script
# must resolve to the DeckEditor global class and the module delegators
# (status bars / counters / settings / deck files) must be callable without
# errors. With no .cdb card database the card lists are empty - the
# "No .cdb card database found" push_error is expected environmental noise;
# what matters is that the SCENE LOADS and the class API resolves.
extends Node


func _ready() -> void:
        var failures: Array[String] = []

        var editor_scene := load("res://scenes/DeckEditor.tscn")
        if editor_scene == null:
                _finish(["scenes/DeckEditor.tscn failed to load"])
                return

        var editor: Node = editor_scene.instantiate()
        add_child(editor)

        # let _ready + deferred calls (e.g. search box popup mode) settle
        await get_tree().process_frame
        await get_tree().process_frame

        if not is_instance_valid(editor):
                _finish(["editor instance freed itself during startup"])
                return

        if editor.get_script() == null:
                failures.append("root has no script attached")
        elif editor.get_script().resource_path != "res://gdscripts/DeckEditor.gd":
                failures.append("root script path changed: " + str(editor.get_script().resource_path))

        if not (editor is DeckEditor):
                failures.append("root is not a DeckEditor instance (class_name missing?)")

        # typed empty arrays: the delegators take Array[int] parameters and
        # calls from this test go through dynamic dispatch
        var no_cards: Array[int] = []

        # harmless calls through the split modules:
        # 1. counters + status bars: repaint the deck counts (empty deck)
        editor._on_deck_changed(no_cards, no_cards, no_cards)
        # 2. status bars: search result counter with an empty result list
        editor._on_search_finished(no_cards)
        # 3. settings module: theme change re-runs panelling + counter theme
        #    (cross-module: settings -> status bars / counters via the root)
        editor._on_theme_changed("default")
        # 4. deck files module: track a loaded deck name without touching disk
        editor._on_deck_loaded({"name": "smoke", "path": "res://deck/smoke.ydk"})
        if editor.current_deck_name != "smoke":
                failures.append("deck files delegator did not update current_deck_name")

        if failures.is_empty():
                _finish([])
        else:
                _finish(failures)


func _finish(failures: Array[String]) -> void:
        if failures.is_empty():
                print("RESULT: PASS")
        else:
                print("RESULT: FAIL")
                for f in failures:
                        print("REASON: ", f)
        get_tree().quit()
