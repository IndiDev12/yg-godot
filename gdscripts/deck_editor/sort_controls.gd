# sort_controls.gd - SORT CONTROLS section split out of DeckEditor.gd (R50).
# Wires the independent search / deck sort option buttons and Asc/Desc
# toggles. The button references (_search_sort_* / _deck_sort_*) stay on
# the DeckEditor root (shared state).
class_name EditorSortControls
extends RefCounted

var view: DeckEditor


func _init(v: DeckEditor) -> void:
        view = v


func _wire_sort_controls() -> void:
        view._search_sort_key = view.get_node_or_null(view.SEARCH_STATUS_PATH + "/Sort/Button") as OptionButton
        view._search_sort_dir = _prepare_dir_button(view.get_node_or_null(view.SEARCH_STATUS_PATH + "/Sort/VerticalCheckButtonContainer/CheckButton"))
        _setup_sort_key_button(view._search_sort_key)
        if view._search_sort_key != null:
                view._search_sort_key.item_selected.connect(func(_index: int): _on_search_sort_changed())
        if view._search_sort_dir != null:
                view._search_sort_dir.toggled.connect(func(_pressed: bool): _on_search_sort_changed())

        view._deck_sort_key = view.get_node_or_null(view.DECK_STATUS_PATH + "/Sort/Button") as OptionButton
        view._deck_sort_dir = _prepare_dir_button(view.get_node_or_null(view.DECK_STATUS_PATH + "/Sort/VerticalCheckButtonContainer/CheckButton"))
        _setup_sort_key_button(view._deck_sort_key)
        if view._deck_sort_key != null:
                view._deck_sort_key.item_selected.connect(func(_index: int): _on_deck_sort_changed())
        if view._deck_sort_dir != null:
                view._deck_sort_dir.toggled.connect(func(_pressed: bool): _on_deck_sort_changed())


func _setup_sort_key_button(button: OptionButton) -> void:
        if button == null:
                return
        button.clear()
        for label in CardSorter.KEY_LABELS:
                button.add_item(label)
        button.selected = CardSorter.Key.NONE
        button.tooltip_text = "Sort by"
        # let the button fit its longest item instead of the scene's fixed width
        button.custom_minimum_size = Vector2(0, 0)
        button.expand_icon = false
        # drop the scene's hardcoded black chip so the themed (light/dark)
        # button style applies in both themes
        if button.has_theme_stylebox_override("normal"):
                button.remove_theme_stylebox_override("normal")


## Un-rotates the scene's vertical CheckButton and turns it into a plain
## Asc/Desc toggle directly inside the Sort box.
func _prepare_dir_button(button: BaseButton) -> BaseButton:
        var check := button as CheckButton
        if check == null:
                return button
        check.rotation = 0.0
        check.text = "Asc"
        check.tooltip_text = "Toggle ascending / descending"
        check.set_pressed_no_signal(false)
        # keep it keyboard reachable (status bar arrow navigation)
        check.focus_mode = Control.FOCUS_ALL

        var old_parent := check.get_parent()
        if old_parent != null:
                var sort_box := old_parent.get_parent() as Control
                if sort_box != null and sort_box != old_parent:
                        # move the toggle straight into the Sort box and drop the
                        # rotated-button container
                        check.reparent(sort_box)
                        old_parent.queue_free()
        return check


func _on_search_sort_changed() -> void:
        if view.search_grid == null or not view.search_grid.has_method("set_sort"):
                return
        var key := CardSorter.Key.NONE
        var descending := false
        if view._search_sort_key != null:
                key = view._search_sort_key.selected
        if view._search_sort_dir != null:
                descending = view._search_sort_dir.button_pressed
        view.search_grid.call("set_sort", key, descending)


func _on_deck_sort_changed() -> void:
        if view.panels == null or not view.panels.has_method("sort_deck"):
                return
        var key := CardSorter.Key.NONE
        var descending := false
        if view._deck_sort_key != null:
                key = view._deck_sort_key.selected
        if view._deck_sort_dir != null:
                descending = view._deck_sort_dir.button_pressed
        view.panels.sort_deck(key, descending)
