# deck_files.gd - DECK FILE OPERATIONS section split out of DeckEditor.gd
# (R50). Header button handlers for new / save / save-as / rename / menu,
# the themed name-prompt + overwrite-confirm modals and the .ydk
# save helper. The current deck name / path stay on the DeckEditor root
# (shared state).
class_name EditorDeckFiles
extends RefCounted

var view: DeckEditor


func _init(v: DeckEditor) -> void:
        view = v


func _on_deck_loaded(deck_data: Dictionary) -> void:
        view.current_deck_name = str(deck_data.get("name", ""))
        view.current_deck_path = str(deck_data.get("path", ""))


## Home menu button: hand the wallpaper layer over to the tree root
## (it survives scene switches that way) and open the Home scene.
func _on_menu_pressed() -> void:
        var layer := view.get_node_or_null("WallpaperLayer") as Control
        if layer != null and is_instance_valid(layer):
                layer.reparent(view.get_tree().root)
                view.get_tree().root.move_child(layer, 0)
        view.get_tree().change_scene_to_file("res://scenes/Home.tscn")


func _on_new_pressed() -> void:
        view.current_deck_name = ""
        view.current_deck_path = ""
        if view.panels != null and view.panels.has_method("clear_deck"):
                view.panels.clear_deck()
        # reset the deck selector back to the placeholder entry
        if view.header != null:
                var selector: OptionButton = view.header.get("select_decks")
                if selector != null:
                        selector.select(0)


func _on_save_pressed() -> void:
        if view.current_deck_path.is_empty():
                _on_saveas_pressed()
                return
        _save_to(view.current_deck_path, view.current_deck_name)


func _on_saveas_pressed() -> void:
        var default_name := view.current_deck_name if view.current_deck_name != "" else "new deck"
        _prompt_deck_name("Save deck as", default_name, func(deck_name: String):
                var path := YdkParser.get_deck_dir().path_join("%s.ydk" % deck_name)
                if FileAccess.file_exists(path):
                        _confirm_overwrite(deck_name, path)
                else:
                        _save_to(path, deck_name)
        )


func _confirm_overwrite(deck_name: String, path: String) -> void:
        # in-scene themed modal (Window frames do not follow the theme)
        var overlay := _build_modal_panel("Overwrite deck?")
        var vbox: VBoxContainer = overlay.get_meta("content")

        var text := Label.new()
        text.text = "'%s' already exists.\nOverwrite?" % deck_name
        text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        vbox.add_child(text)

        var buttons := HBoxContainer.new()
        buttons.alignment = BoxContainer.ALIGNMENT_CENTER
        var cancel := Button.new()
        cancel.text = "Cancel"
        cancel.pressed.connect(func():
                overlay.queue_free()
        )
        var ok := Button.new()
        ok.text = "Overwrite"
        ok.pressed.connect(func():
                _save_to(path, deck_name)
                overlay.queue_free()
        )
        buttons.add_child(cancel)
        buttons.add_child(ok)
        vbox.add_child(buttons)
        view.add_child(overlay)
        ok.grab_focus()


func _save_to(path: String, deck_name: String) -> void:
        if view.panels == null or not view.panels.has_method("get_deck"):
                return
        var deck: Dictionary = view.panels.get_deck()
        if YdkParser.save_file(path, deck["main"], deck["extra"], deck["side"]):
                view.current_deck_path = path
                view.current_deck_name = deck_name
                # decks_changed already refreshed the list; keep the saved deck selected
                if view.header != null and view.header.has_method("select_deck_by_name"):
                        view.header.call("select_deck_by_name", deck_name)


func _on_rename_pressed() -> void:
        if view.current_deck_path.is_empty():
                _on_saveas_pressed()
                return
        _prompt_deck_name("Rename deck", view.current_deck_name, func(deck_name: String):
                var new_path := YdkParser.rename_deck(view.current_deck_path, deck_name)
                if not new_path.is_empty():
                        view.current_deck_path = new_path
                        view.current_deck_name = deck_name
                        if view.header != null and view.header.has_method("select_deck_by_name"):
                                view.header.call("select_deck_by_name", deck_name)
        )


## Small themed "enter a name" modal. Calls on_ok with the sanitized name.
func _prompt_deck_name(title: String, current: String, on_ok: Callable) -> void:
        var overlay := _build_modal_panel(title)
        var vbox: VBoxContainer = overlay.get_meta("content")

        var label := Label.new()
        label.text = "Deck name:"
        vbox.add_child(label)
        var edit := LineEdit.new()
        edit.text = current
        edit.custom_minimum_size.x = 220
        vbox.add_child(edit)

        var buttons := HBoxContainer.new()
        buttons.alignment = BoxContainer.ALIGNMENT_CENTER
        var cancel := Button.new()
        cancel.text = "Cancel"
        cancel.pressed.connect(func():
                overlay.queue_free()
        )
        var ok := Button.new()
        ok.text = "OK"
        ok.pressed.connect(func():
                var deck_name := YdkParser.sanitize_name(edit.text)
                if not deck_name.is_empty():
                        on_ok.call(deck_name)
                overlay.queue_free()
        )
        buttons.add_child(cancel)
        buttons.add_child(ok)
        vbox.add_child(buttons)
        edit.text_submitted.connect(func(_t: String): ok.pressed.emit())
        view.add_child(overlay)
        edit.grab_focus()
        edit.select_all()


## Builds a themed in-scene modal: full-rect dim backdrop (click to close)
## with a centered panel whose content VBox is stored under the meta
## "content". Used by the deck name prompt and the overwrite confirm.
func _build_modal_panel(title: String) -> Control:
        var overlay := Control.new()
        overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        overlay.mouse_filter = Control.MOUSE_FILTER_STOP

        var dim := ColorRect.new()
        dim.color = Color(0, 0, 0, 0.45)
        dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        dim.mouse_filter = Control.MOUSE_FILTER_STOP
        overlay.add_child(dim)

        var center := CenterContainer.new()
        center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        center.mouse_filter = Control.MOUSE_FILTER_IGNORE
        overlay.add_child(center)

        var panel := PanelContainer.new()
        panel.custom_minimum_size = Vector2(340, 0)
        center.add_child(panel)

        var vbox := VBoxContainer.new()
        vbox.add_theme_constant_override("separation", 10)
        panel.add_child(vbox)

        var title_label := Label.new()
        title_label.text = title
        title_label.add_theme_font_size_override("font_size", 18)
        vbox.add_child(title_label)
        vbox.add_child(HSeparator.new())
        overlay.set_meta("content", vbox)
        return overlay
