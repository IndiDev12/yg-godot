# settings.gd - SETTINGS section split out of DeckEditor.gd (R50).
# Everything the Settings button / dialog drives: UI size bases + apply
# functions, theme panelling, panel splitters and the search box
# panel / popup window mode.
#
# NOTE: the global class name is EditorSettingsModule, NOT EditorSettings -
# Godot ships a built-in editor-only EditorSettings class that shadows any
# user class_name with that exact name (instantiation fails at runtime),
# verified with a headless probe during the R50 split.
class_name EditorSettingsModule
extends RefCounted

var view: DeckEditor

# settings popup (deck status bar "Settings" button) - moved from the root
# (single module)
const SettingsDialogScript := preload("res://gdscripts/settings_dialog.gd")
# synced copy of the search box shown inside the popup window
const SearchBoxScene := preload("res://scenes/reusable_components/search_box.tscn")

# where the search box lives when docked ("panel" mode) - moved from the
# root (single module)
enum SearchBoxMode { PANEL, POPUP }


func _init(v: DeckEditor) -> void:
        view = v


func _add_settings_button() -> void:
        var status_box := view.get_node_or_null(view.DECK_STATUS_PATH) as HBoxContainer
        if status_box == null:
                return
        view._settings_button = Button.new()
        view._settings_button.text = "Settings"
        view._settings_button.tooltip_text = "Editor settings: theme, splitters, UI sizes, search box mode"
        view._settings_button.pressed.connect(_on_settings_pressed)
        status_box.add_child(view._settings_button)


## The dialog is built lazily on first open: a hidden Window sitting in the
## tree the whole time would (with embedded subwindows) intercept the input
## of everything behind it, and it is dead weight otherwise.
func _on_settings_pressed() -> void:
        if view._settings_dialog == null or not is_instance_valid(view._settings_dialog):
                view._settings_dialog = SettingsDialogScript.new(view)
                view.add_child(view._settings_dialog)
        # the dialog is a themed in-scene overlay (see settings_dialog.gd);
        # open() re-syncs the widgets and rebuilds the theme / wallpaper /
        # music registries so files dropped in while running are picked up
        if view._settings_dialog.has_method("open"):
                view._settings_dialog.call("open")
        else:
                view._settings_dialog.visible = true


# ------------------------------------------------------------
# UI SIZE BASES + APPLY FUNCTIONS
# ------------------------------------------------------------

## Captures the default sizes of every scalable preview element so settings
## can be applied relative to them (no compounding on repeated changes).
func _capture_ui_bases() -> void:
        if view.card_preview == null:
                return
        var badges := view.card_preview.get_node_or_null("PreviewContainer/HBoxContainer/ScrollContainer/CardProperiesBadgesBar")
        if badges != null:
                _capture_size_tree(badges)
        var img := view.card_preview.get_node_or_null("PreviewContainer/HBoxContainer/CardPreviewTexture") as TextureRect
        if img != null:
                view._base_icon_sizes[img] = img.custom_minimum_size
        var atkdef := view.card_preview.get_node_or_null("PreviewContainer/CardInfo/HeaderPanel/CardProperties/MonsterAtkDef")
        if atkdef != null:
                _capture_font_tree(atkdef)


func _capture_size_tree(node: Node) -> void:
        if node is TextureRect:
                view._base_icon_sizes[node] = (node as TextureRect).custom_minimum_size
        elif node is Label:
                view._base_icon_sizes[node] = (node as Label).get_theme_font_size("font_size")
        for child in node.get_children():
                _capture_size_tree(child)


func _capture_font_tree(node: Node) -> void:
        if node is Label:
                view._base_atkdef_fonts[node] = (node as Label).get_theme_font_size("font_size")
        for child in node.get_children():
                _capture_font_tree(child)


## Applies every persisted UI setting (called once at startup).
func _apply_persisted_ui_settings() -> void:
        _apply_preview_text_size(int(AppSettings.get_setting("ui_preview_text_size", 18)))
        _apply_preview_icons_scale(float(AppSettings.get_setting("ui_preview_icons_scale", 1.0)))
        _apply_card_scale(float(AppSettings.get_setting("ui_card_scale", 1.0)))
        _apply_splitters_locked(int(AppSettings.get_setting("splitters_locked", 0)) == 1)
        if int(AppSettings.get_setting("search_box_mode", SearchBoxMode.PANEL)) == SearchBoxMode.POPUP:
                # let the scene finish building before detaching the search box
                call_deferred("_set_search_box_mode", SearchBoxMode.POPUP)


## Preview text size (font px) for card name, description and ATK/DEF row.
func _apply_preview_text_size(size_px: int) -> void:
        if view.card_preview == null:
                return
        size_px = clampi(size_px, 8, 48)
        var name_label := view.card_preview.get_node_or_null("PreviewContainer/CardInfo/HeaderPanel/CardProperties/CardName") as RichTextLabel
        if name_label != null:
                name_label.add_theme_font_size_override("normal_font_size", size_px)
        var desc_label := view.card_preview.get_node_or_null("PreviewContainer/CardInfo/CardDescription/ScrollContainer/RichTextLabel") as RichTextLabel
        if desc_label != null:
                desc_label.add_theme_font_size_override("normal_font_size", size_px)
        var ratio := float(size_px) / 18.0
        for key in view._base_atkdef_fonts:
                var label := key as Label
                if label == null:
                        continue
                var base: int = view._base_atkdef_fonts[key]
                label.add_theme_font_size_override("font_size", maxi(8, int(round(float(base) * ratio))))


## Preview icons / textures / numbers scale (badges bar + preview card image).
func _apply_preview_icons_scale(scale: float) -> void:
        if view.card_preview == null:
                return
        scale = clampf(scale, 0.5, 3.0)
        for key in view._base_icon_sizes:
                var base_val: Variant = view._base_icon_sizes[key]
                if base_val is Vector2:
                        var tex := key as TextureRect
                        if tex != null:
                                tex.custom_minimum_size = (base_val as Vector2) * scale
                else:
                        var label := key as Label
                        if label != null:
                                label.add_theme_font_size_override("font_size", maxi(8, int(round(float(base_val) * scale))))


## Card thumbnail scale for every grid (deck panels + search results).
func _apply_card_scale(scale: float) -> void:
        scale = clampf(scale, 0.5, 2.0)
        var new_size := Vector2(48.0, 70.0) * scale
        if view.panels != null:
                for grid_name in ["MainDeckCardsGrid", "ExtraCardsGrid", "SideDeckCardsGrid"]:
                        var zone_panel := view.panels.get_node_or_null(grid_name)
                        if zone_panel == null:
                                continue
                        for grid_variant in _find_flow_grids(zone_panel):
                                var grid := grid_variant as HFlowContainer
                                if grid == null:
                                        continue
                                if grid is SpreadFlowContainer:
                                        (grid as SpreadFlowContainer).item_size = new_size
                                for card in grid.get_children():
                                        if card is Control:
                                                (card as Control).custom_minimum_size = new_size
        if view.search_grid != null:
                var flow = view.search_grid.get("h_flow_container")
                if flow != null:
                        for card in flow.get_children():
                                if card is Control:
                                        (card as Control).custom_minimum_size = new_size


func _find_flow_grids(node: Node) -> Array:
        var grids: Array = []
        for child in node.get_children():
                if child is HFlowContainer:
                        grids.append(child)
                grids.append_array(_find_flow_grids(child))
        return grids


# ------------------------------------------------------------
# THEME PANELLING (panel transparency + contrast refresh)
# ------------------------------------------------------------

# panels that get the theme's self_modulate alpha so the wallpaper shines
# through them (theme.cfg: panel_alpha) - moved from the root (single module)
const _THEME_PANEL_PATHS := [
        "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/Header",
        "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/Status",
        "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/DeckPanelsContainer/MainDeckCardsGrid",
        "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/DeckPanelsContainer/ExtraCardsGrid",
        "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/DeckPanelsContainer/SideDeckCardsGrid",
        "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/VSplitContainer/Search",
        "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/VSplitContainer/Header/SearchBox",
        "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/Status",
]


func _on_theme_changed(_theme_name: String) -> void:
        _apply_theme_panelling()
        _refresh_counter_theme()
        view._style_type_badge_labels()
        _style_popup_background()


## Applies the per-theme panel transparency (theme.cfg alphas) through
## self_modulate: deck + search panels and the card description get the
## theme's alpha values so the wallpaper shines through them.
## FIXED PROJECT RULES (not themeable, see AGENT/RULES.md):
##   - the CardPreview panel itself is ALWAYS fully transparent (alpha 0)
##   - the preview properties badges are ALWAYS fully opaque (alpha 1)
func _apply_theme_panelling() -> void:
        var panel_alpha := ThemeManager.get_theme_cfg_value("panel_alpha", 1.0)
        var desc_alpha := ThemeManager.get_theme_cfg_value("desc_alpha", 1.0)
        for path in _THEME_PANEL_PATHS:
                var panel := view.get_node_or_null(path) as Control
                if panel != null:
                        panel.self_modulate = Color(1, 1, 1, panel_alpha)
        if view.card_preview != null:
                # ALWAYS invisible: only the badges / header / description
                # inside the preview show, the panel background never does
                (view.card_preview as Control).self_modulate = Color(1, 1, 1, 0.0)
                # the badges bar is a plain container - the alpha rule is
                # applied to it AND its badge panels so every badge stays
                # fully opaque in every theme
                var badges := view.card_preview.get_node_or_null("PreviewContainer/HBoxContainer/ScrollContainer/CardProperiesBadgesBar") as Control
                if badges != null:
                        badges.self_modulate = Color(1, 1, 1, 1.0)
                        for child in badges.get_children():
                                var badge_panel := child as Control
                                if badge_panel != null:
                                        badge_panel.self_modulate = Color(1, 1, 1, 1.0)
                var desc_panel := view.card_preview.get_node_or_null("PreviewContainer/CardInfo/CardDescription") as Control
                if desc_panel != null:
                        desc_panel.self_modulate = Color(1, 1, 1, desc_alpha)


## Re-applies the counter chips + count colors after a theme switch.
func _refresh_counter_theme() -> void:
        for label in view._counter_labels:
                if label != null and is_instance_valid(label):
                        view._apply_counter_style(label)
        view._on_deck_changed([], [], [])


# ------------------------------------------------------------
# PANEL SPLITTERS + SEARCH BOX MODE
# ------------------------------------------------------------

## Locks / unlocks the sliding splitters. The two horizontal splitters
## (preview | workspace, deck | search) are CustomSplitContainer nodes, the
## search-box one is a built-in VSplitContainer - both react to their
## mouse_filter, so locking simply disables their input.
func _apply_splitters_locked(locked: bool) -> void:
        for path in [
                "HSplitContainer",
                "HSplitContainer/EditorWorkspace/HSplitContainer",
                "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/VSplitContainer",
        ]:
                var splitter := view.get_node_or_null(path) as Control
                if splitter != null:
                        splitter.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP


## Search box mode: docked panel (default) or detached popup window.
## The docked search box ALWAYS stays in the scene (hidden while the popup
## mode is active). The popup window shows a synced COPY of the search box
## inside a vertical ScrollContainer, and a wide button at the original
## place re-opens that window.
func _set_search_box_mode(mode: int) -> void:
        if view.search_box == null:
                return
        AppSettings.set_setting("search_box_mode", mode)
        if mode == SearchBoxMode.POPUP:
                _build_search_popup()
                if view._search_popup_box != null:
                        _sync_search_state(view._search_popup_box, view.search_box)
                view.search_box.visible = false
                _update_search_open_button(true)
                if view._search_popup_window != null:
                        view._search_popup_window.popup_centered()
        else:
                # bring whatever was configured in the popup back to the docked box
                if view._search_popup_box != null:
                        _sync_search_state(view.search_box, view._search_popup_box)
                if view._search_popup_window != null:
                        view._search_popup_window.hide()
                _update_search_open_button(false)
                view.search_box.visible = true
                if view.search_box.has_method("refresh_search"):
                        view.search_box.call("refresh_search")


## Copies the full filter state (text, toggles, tri-states, options, folds)
## from one search box to the other. Setters are signal-free, so syncing
## never re-triggers searches on its own.
func _sync_search_state(target: Control, source: Control) -> void:
        if target == null or source == null:
                return
        if not target.has_method("apply_state") or not source.has_method("capture_state"):
                return
        target.call("apply_state", source.call("capture_state"))


func _build_search_popup() -> void:
        if view._search_popup_window != null:
                return
        view._search_popup_window = Window.new()
        view._search_popup_window.title = "Card Search"
        view._search_popup_window.size = Vector2i(760, 640)
        # borderless: the native window frame keeps Godot's default gray
        # palette and its close button sits ABOVE the popup content ("upper
        # out of it"). The themed in-content header below replaces the frame,
        # and its close button lives INSIDE the header.
        view._search_popup_window.borderless = true
        # closing the window just hides it - the placeholder button stays
        # so it can be re-opened; only the settings switch back to panel mode
        view._search_popup_window.close_requested.connect(func():
                view._search_popup_window.hide()
        )
        view.add_child(view._search_popup_window)

        # solid themed backdrop: a borderless window has no frame, and the
        # (translucent) theme panels would show the desktop through the popup
        view._search_popup_bg = Panel.new()
        view._search_popup_bg.name = "PopupBackground"
        view._search_popup_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        view._search_popup_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
        view._search_popup_window.add_child(view._search_popup_bg)
        _style_popup_background()

        # a plain Window does not lay its children out: the content box must
        # anchor itself to the window's content rect or it stays at size 0
        # (an empty popup). The copy sits in this vertical scroll so the
        # whole filter panel is reachable even in a small window.
        var box := VBoxContainer.new()
        box.name = "PopupBox"
        box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        box.offset_left = 10.0
        box.offset_top = 10.0
        box.offset_right = -10.0
        box.offset_bottom = -10.0
        box.add_theme_constant_override("separation", 8)
        view._search_popup_bg.add_child(box)

        # popup header: title on the left, the close button INSIDE it on the
        # right. The header also doubles as the grip that drags the
        # borderless window around the screen.
        var header := PanelContainer.new()
        header.name = "Header"
        header.mouse_default_cursor_shape = Control.CURSOR_MOVE
        var header_row := HBoxContainer.new()
        header_row.add_theme_constant_override("separation", 10)
        var title := Label.new()
        title.name = "Title"
        title.text = "Card Search"
        title.add_theme_font_size_override("font_size", 16)
        header_row.add_child(title)
        var spacer := Control.new()
        spacer.name = "Spacer"
        spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
        header_row.add_child(spacer)
        var close_btn := Button.new()
        close_btn.name = "CloseButton"
        close_btn.text = "Close"
        close_btn.tooltip_text = "Hide the card search window"
        close_btn.pressed.connect(func():
                view._search_popup_window.hide()
        )
        header_row.add_child(close_btn)
        header.add_child(header_row)
        box.add_child(header)

        var scroll := ScrollContainer.new()
        scroll.name = "ScrollContainer"
        scroll.follow_focus = true
        scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
        scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
        box.add_child(scroll)

        view._search_popup_box = SearchBoxScene.instantiate()
        view._search_popup_box.name = "SearchBoxPopupCopy"
        view._search_popup_box.custom_minimum_size = Vector2(560, 0)
        scroll.add_child(view._search_popup_box)

        # the copy drives the exact same result pipeline as the docked box
        if view._search_popup_box.has_signal("search_finished"):
                view._search_popup_box.search_finished.connect(view._on_search_finished)
                view._search_popup_box.search_finished.connect(_on_popup_search_finished)
        # every change in the popup mirrors into the docked box so both stay
        # in sync (the docked one is hidden, but its state is the source of
        # truth when switching back to panel mode)
        if view._search_popup_box.has_signal("state_changed_by_user"):
                view._search_popup_box.state_changed_by_user.connect(func():
                        _sync_search_state(view.search_box, view._search_popup_box)
                )

        _wire_popup_header_drag(header)


## Solid backdrop color for the borderless popup window: follows the theme's
## panel color but stays fully opaque, so the desktop never shows through
## the popup. Re-applied whenever the theme changes.
func _style_popup_background() -> void:
        if view._search_popup_bg == null:
                return
        var c := ThemeManager.get_panel_bg_color()
        var style := StyleBoxFlat.new()
        style.bg_color = Color(c.r, c.g, c.b, 1.0)
        style.border_width_left = 1
        style.border_width_top = 1
        style.border_width_right = 1
        style.border_width_bottom = 1
        style.border_color = Color(1, 1, 1, 0.06) if ThemeManager.is_dark() \
                        else Color(0, 0, 0, 0.10)
        view._search_popup_bg.add_theme_stylebox_override("panel", style)


## A borderless window has no native title bar, so the popup header doubles
## as the window grip: press and drag anywhere on the header (its buttons
## keep their own clicks) to move the popup window around the screen.
func _wire_popup_header_drag(header: Control) -> void:
        header.gui_input.connect(func(event: InputEvent) -> void:
                if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
                        if event.pressed:
                                view._popup_drag_active = true
                                view._popup_drag_mouse = DisplayServer.mouse_get_position()
                                view._popup_drag_origin = view._search_popup_window.position
                        else:
                                view._popup_drag_active = false
                elif event is InputEventMouseMotion and view._popup_drag_active:
                        var mouse := DisplayServer.mouse_get_position()
                        view._search_popup_window.position = view._popup_drag_origin \
                                        + (mouse - view._popup_drag_mouse)
        )


func _on_popup_search_finished(card_ids: Array[int]) -> void:
        if view.search_grid != null and view.search_grid.has_method("_on_search_box_search_finished"):
                view.search_grid.call("_on_search_box_search_finished", card_ids)


## Copy of a texture scaled so its longest side is max_px (the theme icons
## are 512px and would explode the button's minimum size).
func _scaled_icon(tex: Texture2D, max_px: int) -> Texture2D:
        if tex == null or (tex.get_width() <= max_px and tex.get_height() <= max_px):
                return tex
        var img := tex.get_image()
        if img.is_compressed():
                img.decompress()
        var scale := minf(float(max_px) / float(img.get_width()), float(max_px) / float(img.get_height()))
        img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)),
                        Image.INTERPOLATE_LANCZOS)
        return ImageTexture.create_from_image(img)


## Shows / hides the wide button that occupies the search box's original
## place while the search box lives in its detached popup window.
func _update_search_open_button(popup_mode: bool) -> void:
        var header := view.search_box.get_parent() if view.search_box != null else null
        if header == null:
                return
        if popup_mode:
                if view._search_open_button == null:
                        view._search_open_button = Button.new()
                        view._search_open_button.text = "Card Search"
                        view._search_open_button.tooltip_text = "Open the detached card search window"
                        # trim-able text: when the search column gets narrow
                        # the label shrinks with an ellipsis instead of
                        # overflowing the button (same mechanism the ban /
                        # OT filter buttons use in the search box)
                        view._search_open_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
                        var icon := ThemeManager.get_icon("format-list-text")
                        if icon != null:
                                view._search_open_button.icon = _scaled_icon(icon, 20)
                        view._search_open_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                        view._search_open_button.pressed.connect(_on_search_open_pressed)
                        header.add_child(view._search_open_button)
                view._search_open_button.visible = true
        else:
                if view._search_open_button != null:
                        view._search_open_button.visible = false


func _on_search_open_pressed() -> void:
        if view._search_popup_window != null:
                view._search_popup_window.popup_centered()
