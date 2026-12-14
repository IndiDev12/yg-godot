# status_bars.gd - STATUS BARS section split out of DeckEditor.gd (R50).
# Wires the search / deck status bar count labels and paints them as
# theme-aware rounded "chip" counters. The label references and the
# _counter_labels registry stay on the DeckEditor root (shared state).
class_name EditorStatusBars
extends RefCounted

var view: DeckEditor


func _init(v: DeckEditor) -> void:
        view = v


func _wire_search_status() -> void:
        if view.search_box == null:
                return
        view.result_count_label = view.get_node_or_null(view.SEARCH_STATUS_PATH + "/Label2")
        if view.result_count_label != null:
                _apply_counter_style(view.result_count_label)
                view.result_count_label.tooltip_text = "Search results"
        if view.search_box.has_signal("search_finished"):
                view.search_box.search_finished.connect(_on_search_finished)


func _on_search_finished(card_ids: Array[int]) -> void:
        if view.result_count_label != null:
                view.result_count_label.text = str(card_ids.size())
                view.result_count_label.tooltip_text = "Search results: %d cards" % card_ids.size()


func _wire_deck_status() -> void:
        view.main_count_label = view.get_node_or_null(view.DECK_STATUS_PATH + "/HBoxContainer/Label2")
        view.extra_count_label = view.get_node_or_null(view.DECK_STATUS_PATH + "/HBoxContainer/Label3")
        view.side_count_label = view.get_node_or_null(view.DECK_STATUS_PATH + "/HBoxContainer/Label4")
        for label: Label in [view.main_count_label, view.extra_count_label, view.side_count_label]:
                if label != null:
                        _apply_counter_style(label)
        if view.main_count_label != null:
                view.main_count_label.tooltip_text = "Main deck (max 60)"
        if view.extra_count_label != null:
                view.extra_count_label.tooltip_text = "Extra deck (max 15)"
        if view.side_count_label != null:
                view.side_count_label.tooltip_text = "Side deck (max 15)"


## Rounded "chip" background so the bare numbers read as status counters.
## Chip + text colors follow the theme brightness so the counts never end
## up black-on-dark or white-on-light.
func _apply_counter_style(label: Label) -> void:
        if not view._counter_labels.has(label):
                view._counter_labels.append(label)
        var dark := ThemeManager.is_dark()
        var chip := StyleBoxFlat.new()
        chip.bg_color = Color(0.17, 0.17, 0.19, 0.85) if dark else Color(0.82, 0.80, 0.75, 0.95)
        chip.set_corner_radius_all(9)
        chip.content_margin_left = 10.0
        chip.content_margin_right = 10.0
        chip.content_margin_top = 2.0
        chip.content_margin_bottom = 2.0
        label.add_theme_stylebox_override("normal", chip)
        label.add_theme_color_override("font_color",
                        Color(0.91, 0.90, 0.89) if dark else Color(0.16, 0.15, 0.13))
        label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
