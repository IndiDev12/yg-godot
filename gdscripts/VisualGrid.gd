extends Panel

@onready var h_flow_container: HFlowContainer = $HBoxContainer/HFlowContainer
@onready var scroll_bar: VScrollBar = $HBoxContainer/VScrollBar

# --- ADDED: Reference to the CardPreview node ---
# Adjust the path "../CardPreview" depending on where CardPreview is in your scene tree.
# If CardPreview is a sibling of this Panel, "../CardPreview" works perfectly.
#@onready var card_preview: Control = get_node_or_null("../CardPreview")
@onready var card_preview: PanelContainer = $"../../../../../CardPreview"
#@export var card_preview: Control


const MAX_ROWS := 7
const MAX_COLUMNS := 12
const MAX_VISIBLE := MAX_ROWS * MAX_COLUMNS
const LOADING_RANGE_SIZE := 100 # 84 visible + 16 buffer ahead

var _update_queued := false
var current_row := 0
var previous_row := 0
var results: Array[Dictionary] = []
var start_index := 0
var columns := MAX_COLUMNS
var rows := MAX_ROWS
var visible_slot_count := MAX_VISIBLE

# focus frame drawn around the panel while it is focused
var _focus_style: StyleBoxFlat
var _focus_halo: StyleBoxFlat

# sorting state (driven by the SEARCH status bar sort controls)
var sort_key := CardSorter.Key.NONE
var sort_desc := false

# availability checker (set by DeckEditor): card id -> bool "can still be added"
var _availability_checker: Callable = Callable()

func _ready() -> void:
        # the search results panel is part of the keyboard navigation:
        # focus it (click or arrows) and hold Up/Down to scroll continuously
        focus_mode = Control.FOCUS_ALL
        mouse_filter = Control.MOUSE_FILTER_STOP
        focus_entered.connect(func(): queue_redraw())
        focus_exited.connect(func(): queue_redraw())
        _focus_style = StyleBoxFlat.new()
        _focus_style.draw_center = false
        _focus_style.set_border_width_all(3)
        _focus_style.set_corner_radius_all(8)
        _focus_style.border_color = Color(1.0, 0.97, 0.55)
        _focus_halo = StyleBoxFlat.new()
        _focus_halo.draw_center = false
        _focus_halo.set_border_width_all(6)
        _focus_halo.set_corner_radius_all(10)
        _focus_halo.border_color = Color(1.0, 0.85, 0.2, 0.25)
        # clicks between the cards must reach this panel so it can grab focus
        h_flow_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
        var hbox := get_node_or_null("HBoxContainer") as Control
        if hbox != null and hbox != self:
                hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
        # the scrollbar must never steal keyboard focus from the cards
        scroll_bar.focus_mode = Control.FOCUS_NONE
        
        resized.connect(_queue_update)
        h_flow_container.resized.connect(_queue_update)
        scroll_bar.value_changed.connect(_on_scroll_changed)
        
        # --- ADDED: Connect hover signals for all pre-existing deck_cards ---
        #for card in h_flow_container.get_children():
                #if card.has_signal("card_hovered"):
                        #card.card_hovered.connect(_on_card_hovered)
# --- BULLETPROOF CONNECTION ---
        if card_preview and card_preview.has_method("update_preview"):
                for card in h_flow_container.get_children():
                        if card.has_signal("card_hovered") and not card.card_hovered.is_connected(card_preview.update_preview):
                                card.card_hovered.connect(card_preview.update_preview)
                                
        _queue_update()

# ============================================================
# INPUT: keyboard + mouse wheel scrolling
# ============================================================

func _gui_input(event: InputEvent) -> void:
        if event is InputEventMouseButton and event.pressed:
                match event.button_index:
                        MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
                                # clicking anywhere in the results grabs focus
                                # so Up/Down start scrolling
                                grab_focus()
                        MOUSE_BUTTON_WHEEL_UP:
                                _scroll_by(-_wheel_rows(event))
                                accept_event()
                        MOUSE_BUTTON_WHEEL_DOWN:
                                _scroll_by(_wheel_rows(event))
                                accept_event()
        elif event is InputEventKey and event.pressed:
                # arrow keys bubbling up from a focused CARD that could not
                # handle them (grid / scroll at its limit) must LEAVE the
                # grid so focus transitions to the neighboring bars
                var focus_owner := get_viewport().gui_get_focus_owner()
                if focus_owner != null and focus_owner != self \
                                and focus_owner.get_parent() == h_flow_container:
                        return
                # Up / Down put the focus onto the result cards (the virtual
                # grid then scrolls along with the focused card). Echo events
                # (key held) keep flowing through the card navigation, so
                # holding the key scrolls + focuses continuously.
                # PageUp / PageDown / Home / End stay on the panel for fast
                # browsing without moving the focus.
                match event.keycode:
                        KEY_UP:
                                if _focus_row_slot(rows - 1, 0) or _scroll_by(-1):
                                        accept_event()
                        KEY_DOWN:
                                if _focus_row_slot(0, 0) or _scroll_by(1):
                                        accept_event()
                        KEY_PAGEUP:
                                if _scroll_by(-rows):
                                        accept_event()
                        KEY_PAGEDOWN:
                                if _scroll_by(rows):
                                        accept_event()
                        KEY_HOME:
                                scroll_bar.value = 0
                                accept_event()
                        KEY_END:
                                scroll_bar.value = _max_scroll_row()
                                accept_event()

## Bright frame around the panel while it holds keyboard focus.
func _draw() -> void:
        if has_focus():
                if _focus_halo != null:
                        draw_style_box(_focus_halo, Rect2(Vector2(-2, -2), size + Vector2(4, 4)))
                if _focus_style != null:
                        draw_style_box(_focus_style, Rect2(Vector2.ZERO, size))

func _wheel_rows(event: InputEventMouseButton) -> int:
        # one row per wheel notch (factor is 1 for a normal notch)
        return maxi(1, int(abs(event.factor)))

## Effective last scrollable row (Range clamps the value to max - page).
func _max_scroll_row() -> float:
        return maxf(scroll_bar.min_value, scroll_bar.max_value - scroll_bar.page)

## Scrolls by whole rows. Returns false when already at the limit (used to
## decide whether the key event should stay in the panel or transition
## keyboard focus to the next region).
func _scroll_by(delta_rows: int) -> bool:
        if columns <= 0:
                return false
        var target := clampf(scroll_bar.value + delta_rows, scroll_bar.min_value, _max_scroll_row())
        if target == scroll_bar.value:
                return false
        scroll_bar.value = target
        return true

## Called by a focused card that sits on the first / last visible row:
## scroll the virtual grid one more row and KEEP THE FOCUS ON THE CARDS -
## after the virtual row shift the same slot holds the next / previous
## result, so focus moves onto it. Holding the arrow key therefore walks
## through the results card by card while the grid scrolls along.
## Returns false when the results cannot scroll any further - the event is
## then released so focus transitions out of the grid.
func navigate_card_edge(card: Control, dir: int) -> bool:
        if columns <= 0:
                return false
        var target := clampf(scroll_bar.value + dir, scroll_bar.min_value, _max_scroll_row())
        if target == scroll_bar.value:
                return false
        var col := card.get_index() % columns
        scroll_bar.value = target   # shifts the virtual rows synchronously
        # the edge row now holds the next (dir > 0) / previous (dir < 0)
        # results - focus the card in the same column on that row
        var edge_row := rows - 1 if dir > 0 else 0
        if not _focus_row_slot(edge_row, col):
                # nothing focusable on that row (short result row) - keep the
                # panel focused so holding the key keeps scrolling
                grab_focus()
        return true


## Focuses the card at (row, col); when that slot is empty it falls back to
## the nearest filled slot of the same row. Returns false when the whole
## row has no focusable card.
func _focus_row_slot(row: int, col: int) -> bool:
        if h_flow_container == null or columns <= 0:
                return false
        var row_start := row * columns
        var count := h_flow_container.get_child_count()
        # try the exact column first, then the nearest columns left / right
        var offsets: Array[int] = [0]
        var dist := 1
        while dist < columns:
                offsets.append(-dist)
                offsets.append(dist)
                dist += 1
        for off in offsets:
                var c := col + off
                if c < 0 or c >= columns:
                        continue
                var slot := row_start + c
                if slot < 0 or slot >= count:
                        continue
                var card := h_flow_container.get_child(slot)
                var ctrl := card as Control
                if ctrl == null or not ctrl.is_visible_in_tree():
                        continue
                if ctrl.focus_mode == Control.FOCUS_NONE:
                        continue
                ctrl.grab_focus()
                return true
        return false

# ============================================================
# SORTING (search status bar sort controls)
# ============================================================

func set_sort(key: int, descending: bool) -> void:
        if sort_key == key and sort_desc == descending:
                return
        sort_key = key
        sort_desc = descending
        _apply_sort()
        _refresh_card_data()
        _update_loading_range()

func _apply_sort() -> void:
        CardSorter.sort_card_datas(results, sort_key, sort_desc)

# ============================================================
# AVAILABILITY (cards that can no longer be added get darkened)
# ============================================================

func set_availability_checker(checker: Callable) -> void:
        _availability_checker = checker
        refresh_availability()

func refresh_availability() -> void:
        if not _availability_checker.is_valid():
                return
        for slot in visible_slot_count:
                _update_slot_addable(slot, start_index + slot)

func _update_slot_addable(slot: int, result_index: int) -> void:
        if slot >= h_flow_container.get_child_count():
                return
        var card = h_flow_container.get_child(slot)
        if not card.has_method("set_addable"):
                return
        if result_index < 0 or result_index >= results.size():
                return
        var data: Dictionary = results[result_index]
        card.set_addable(bool(_availability_checker.call(int(data.get("id", 0)))))

func set_results(card_ids: Array[int]) -> void:
        results.clear()
        for id in card_ids:
                var data := CardDatabase.get_card_data(id)
                if !data.is_empty():
                        results.append(data)

        _apply_sort()
        start_index = 0
        scroll_bar.value = 0
        current_row = 0
        previous_row = 0
        _update_scrollbar()
        _refresh_card_data()
        refresh_availability()

func _on_scroll_changed(value: float) -> void:
        var row := int(value)
        if row == current_row: return
        previous_row = current_row
        current_row = row
        start_index = current_row * columns
        _virtual_scroll_rows()

func _update_scrollbar() -> void:
        if columns <= 0: return
        var total_rows := ceili(float(results.size()) / columns)
        scroll_bar.min_value = 0
        scroll_bar.step = 1
        scroll_bar.page = rows
        scroll_bar.max_value = max(rows, total_rows)
        var max_scroll := maxi(0, total_rows - rows)
        scroll_bar.set_value_no_signal(clampf(scroll_bar.value, 0.0, float(max_scroll)))

func _queue_update() -> void:
        if _update_queued: return
        _update_queued = true
        call_deferred("_update_visible_items")

func _update_visible_items() -> void:
        _update_queued = false
        if h_flow_container.get_child_count() == 0: return

        var item: Control = h_flow_container.get_child(0)
        if not results.is_empty(): item.visible = true

        var h_sep := h_flow_container.get_theme_constant("h_separation")
        var v_sep := h_flow_container.get_theme_constant("v_separation")
        var item_w := item.size.x if item.size.x > 0 else item.custom_minimum_size.x
        var item_h := item.size.y if item.size.y > 0 else item.custom_minimum_size.y

        if item_w <= 0 or item_h <= 0:
                call_deferred("_update_visible_items")
                _update_queued = true
                return

        var column_width := item_w + h_sep
        var row_height := item_h + v_sep

        columns = clampi(int(floor((h_flow_container.size.x + h_sep) / column_width)), 1, MAX_COLUMNS)
        rows = clampi(int(floor((size.y + v_sep) / row_height)), 1, MAX_ROWS)
        visible_slot_count = columns * rows

        var total_rows := ceili(float(results.size()) / columns)
        var max_row := maxi(0, total_rows - rows)
        current_row = clampi(start_index / columns, 0, max_row)
        previous_row = current_row
        start_index = current_row * columns

        _update_scrollbar()
        scroll_bar.set_value_no_signal(float(current_row))
        _refresh_card_data()
        _update_grid_visibility()
        refresh_availability()

func _update_grid_visibility() -> void:
        var child_count := h_flow_container.get_child_count()
        for i in child_count:
                var card = h_flow_container.get_child(i)
                card.set_grid_visible(i < visible_slot_count)

# Called on jumps, fast scrolls, and initial load
func _refresh_card_data() -> void:
        for slot in visible_slot_count:
                _assign_slot(slot, start_index + slot)
        _update_loading_range()

func _virtual_scroll_rows() -> void:
        var delta_rows := current_row - previous_row
        match delta_rows:
                0: return
                1: update_bottom_row()
                -1: update_top_row()
                _:
                        # Large jump triggers full refresh and queue drop
                        _refresh_card_data()

func _assign_slot(slot: int, result_index: int) -> void:
        if slot >= h_flow_container.get_child_count(): return
        var card = h_flow_container.get_child(slot)

        if result_index < 0 or result_index >= results.size():
                card.clear_card()
                return

        var data: Dictionary = results[result_index]
        if !data.has("id"):
                card.clear_card()
                return

        card.setup(data)

# Gathers the 100 IDs in range and tells the loader to drop everything else
func _update_loading_range() -> void:
        var active_ids: Array[int] = []
        var start = start_index
        var end = start_index + LOADING_RANGE_SIZE
        
        for i in range(start, end):
                if i >= 0 and i < results.size():
                        var data = results[i]
                        if data.has("id"):
                                active_ids.append(data["id"])
                                
        CardThumbnailLoader.set_active_range(active_ids)

func update_bottom_row() -> void:
        for row in range(0, rows - 1):
                var source_row := row + 1
                for col in columns:
                        var dst_slot := row * columns + col
                        var src_slot := source_row * columns + col
                        if src_slot >= h_flow_container.get_child_count() or dst_slot >= h_flow_container.get_child_count(): continue
                        
                        var src_card = h_flow_container.get_child(src_slot)
                        var dst_card = h_flow_container.get_child(dst_slot)
                        if src_card.has_card: dst_card.setup(src_card.card_data)
                        else: dst_card.clear_card()

        var bottom_row := rows - 1
        for col in columns:
                var slot := bottom_row * columns + col
                var result_index := start_index + slot
                _assign_slot(slot, result_index)
                
        _update_loading_range()

func update_top_row() -> void:
        for row in range(rows - 1, 0, -1):
                var source_row := row - 1
                for col in columns:
                        var dst_slot := row * columns + col
                        var src_slot := source_row * columns + col
                        if src_slot >= h_flow_container.get_child_count() or dst_slot >= h_flow_container.get_child_count(): continue
                        
                        var src_card = h_flow_container.get_child(src_slot)
                        var dst_card = h_flow_container.get_child(dst_slot)
                        if src_card.has_card: dst_card.setup(src_card.card_data)
                        else: dst_card.clear_card()

        for col in columns:
                var slot := col
                var result_index := start_index + slot
                _assign_slot(slot, result_index)
                
        _update_loading_range()

func _on_search_box_search_finished(card_ids: Array[int]) -> void:
        set_results(card_ids)
