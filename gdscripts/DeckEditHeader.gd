extends Control

signal deck_loaded(deck_data: Dictionary)
signal new_pressed
signal save_pressed
signal saveas_pressed
signal rename_pressed
signal menu_pressed

@onready var select_decks: OptionButton = $HBoxContainer/SelectDecks
var _item_to_path: Array[String] = []
const PLACEHOLDER := "(select deck)"

func _ready() -> void:
        _add_menu_button()
        refresh_deck_list()
        if not select_decks.item_selected.is_connected(_on_deck_selected):
                select_decks.item_selected.connect(_on_deck_selected)

        # the themed button styleboxes carry wide content margins; the tool
        # buttons are icon-only, so their icons get pre-scaled to a small
        # size (icon_max_width alone does not constrain the button's minimum
        # height, a 512px source icon would blow the header up)
        _fix_tool_button_icons()

        # deck management tools
        _connect_tool("New", func(): new_pressed.emit())
        _connect_tool("Save", func(): save_pressed.emit())
        _connect_tool("SaveAs", func(): saveas_pressed.emit())
        _connect_tool("Rename", func(): rename_pressed.emit())

        # tooltips for the icon-only tool buttons
        _set_tool_tooltip("New", "New deck")
        _set_tool_tooltip("Clear", "Clear deck")
        _set_tool_tooltip("Save", "Save deck")
        _set_tool_tooltip("SaveAs", "Save deck as...")
        _set_tool_tooltip("Rename", "Rename deck")
        select_decks.tooltip_text = "Select a deck to load"

        # keep the list in sync when decks are saved / renamed / deleted
        if not YdkParser.decks_changed.is_connected(_on_decks_changed):
                YdkParser.decks_changed.connect(_on_decks_changed)

        # the header is a plain Panel: it does NOT propagate its toolbar's
        # minimum size, so a squeezed deck column would let the toolbar
        # bleed over the neighboring search column. Publish the toolbar's
        # minimum width as the panel's own minimum.
        var toolbar := get_node_or_null("HBoxContainer") as Control
        if toolbar != null:
                var need := int(ceil(toolbar.get_combined_minimum_size().x)) + 16
                custom_minimum_size.x = maxi(int(custom_minimum_size.x), need)


## Icon-only tool buttons: pre-scale their (512px) source icons down to a
## compact 22px so the buttons stay small AND the icons stay clearly
## visible. Scaling the texture itself keeps BOTH the drawn icon and the
## button's minimum size under control.
func _fix_tool_button_icons() -> void:
        var tools := get_node_or_null("HBoxContainer/DeckTools")
        if tools == null:
                return
        for child in tools.get_children():
                var btn := child as Button
                if btn == null:
                        continue
                btn.custom_minimum_size = Vector2(0, 0)
                btn.expand_icon = false
                btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
                if btn.icon != null:
                        btn.icon = _scaled_icon(btn.icon, 22)


## Returns a copy of the texture scaled so its longest side is max_px.
func _scaled_icon(tex: Texture2D, max_px: int) -> Texture2D:
        if tex == null or tex.get_width() <= max_px and tex.get_height() <= max_px:
                return tex
        var img := tex.get_image()
        if img.is_compressed():
                img.decompress()
        var scale_x := float(max_px) / float(img.get_width())
        var scale_y := float(max_px) / float(img.get_height())
        var scale := minf(scale_x, scale_y)
        img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)),
                        Image.INTERPOLATE_LANCZOS)
        return ImageTexture.create_from_image(img)

## Home menu button: prepended to the header row in code (Deck.tscn
## stays untouched) - navigates back to the Home scene.
func _add_menu_button() -> void:
        var row := get_node_or_null("HBoxContainer") as HBoxContainer
        if row == null or get_node_or_null("HBoxContainer/MenuButton") != null:
                return
        var btn := Button.new()
        btn.name = "MenuButton"
        btn.text = "Menu"
        btn.tooltip_text = "Back to the Home menu"
        btn.pressed.connect(func(): menu_pressed.emit())
        row.add_child(btn)
        row.move_child(btn, 0)


func _connect_tool(button_name: String, handler: Callable) -> void:
        var btn: Button = get_node_or_null("HBoxContainer/DeckTools/" + button_name)
        if btn and not btn.pressed.is_connected(handler):
                btn.pressed.connect(handler)

func _set_tool_tooltip(button_name: String, text: String) -> void:
        var btn: Button = get_node_or_null("HBoxContainer/DeckTools/" + button_name)
        if btn:
                btn.tooltip_text = text

func _on_decks_changed() -> void:
        refresh_deck_list()

func refresh_deck_list() -> void:
        # keep the current selection (by name) so saving / renaming does not
        # disturb the deck being edited
        var keep := get_selected_deck_name()
        select_decks.clear()
        _item_to_path.clear()
        select_decks.add_item(PLACEHOLDER)
        select_decks.set_item_disabled(0, true)
        _item_to_path.append("")

        var listing := YdkParser.list_decks()
        for i in listing.paths.size():
                select_decks.add_item(listing.names[i])
                _item_to_path.append(listing.paths[i])

        # re-select without reloading the deck from disk
        var keep_idx := 0
        if keep != "":
                for i in select_decks.item_count:
                        if i > 0 and select_decks.get_item_text(i) == keep:
                                keep_idx = i
                                break
        select_decks.select(keep_idx)

func get_selected_deck_name() -> String:
        var idx := select_decks.selected
        if idx <= 0:
                return ""
        return select_decks.get_item_text(idx)

## Selects the deck with the given display name. When reload is true the deck
## is also loaded from disk (same as clicking it in the dropdown).
func select_deck_by_name(deck_name: String, reload: bool = false) -> bool:
        for i in select_decks.item_count:
                if i == 0:
                        continue
                if select_decks.get_item_text(i) == deck_name:
                        select_decks.select(i)
                        if reload:
                                _on_deck_selected(i)
                        return true
        return false

func _on_deck_selected(index: int) -> void:
        if index < 0 or index >= _item_to_path.size(): return
        var path := _item_to_path[index]
        if path.is_empty(): return

        var parsed := YdkParser.parse_file(path)
        deck_loaded.emit({
                "name": select_decks.get_item_text(index),
                "path": path,
                "main": parsed["main"],
                "extra": parsed["extra"],
                "side": parsed["side"]
        })
