# settings_dialog.gd
# In-scene themed modal settings dialog, opened from the "Settings" button
# in the deck status bar.
#
# ROUND 41 (settings split): the dialog works WITHOUT an editor root too -
# the HOME MENU's Settings button opens it with a null editor: the
# editor-only sections (search box mode / splitters / UI sizes) skip
# themselves and a MAIN MENU music section joins the general ones.
# The duel-only options live in the duel scene's own panel
# (duel_settings_panel.gd) instead.
#
# Deliberately NOT a Window: Godot 4.6 window frames do not reliably pick
# up runtime theme changes - the scene root's theme reaches the CONTENT
# controls but the window frame keeps Godot's default gray palette, which
# produced dark-on-dark text in the light theme. A Control-based modal
# overlay is themed through the normal scene theme chain, always matches
# the active palette and behaves identically in every environment.
#
# Sections:
#   - Theme selection (applied instantly through ThemeManager)
#   - Wallpaper selection + dim (WallpaperManager)
#   - Audio: background music + interface sfx (AudioManager) + the
#     main menu's own track (editor-less mode)
#   - Search box mode: docked panel or detached popup window (editor)
#   - Lock / unlock the sliding splitters between the panels (editor)
#   - UI sizes: preview text size, preview icons / numbers scale,
#     card thumbnail scale (editor)
#
# Every change applies immediately and persists through AppSettings.
extends Control

signal closed

var editor  # DeckEditor root (null = general-only mode; untyped on purpose)

# stored controls so refresh_state() can re-sync the widgets with the
# current state every time the dialog opens
var _theme_option: OptionButton
var _wallpaper_option: OptionButton
var _wallpaper_dim: HSlider
var _music_track_option: OptionButton
var _menu_track_option: OptionButton
var _music_enabled: CheckBox
var _music_volume: HSlider
var _sfx_enabled: CheckBox
var _sfx_volume: HSlider
var _mode_option: OptionButton
var _lock_check: CheckBox
var _spins: Dictionary = {}   # settings key -> SpinBox
var _hint_label: Label                      # registry hint (theme-aware dimming)


func _init(editor_root: Control) -> void:
        editor = editor_root


func _ready() -> void:
        if editor == null:
                return

        # full-rect modal overlay: blocks the editor behind it
        set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        mouse_filter = Control.MOUSE_FILTER_STOP
        visible = false

        # dim backdrop - clicking it closes the dialog
        var dim := ColorRect.new()
        dim.name = "DimBackdrop"
        dim.color = Color(0, 0, 0, 0.45)
        dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        dim.mouse_filter = Control.MOUSE_FILTER_STOP
        dim.gui_input.connect(_on_backdrop_input)
        add_child(dim)

        # centered dialog panel
        var center := CenterContainer.new()
        center.name = "Center"
        center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        center.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(center)

        var panel := PanelContainer.new()
        panel.name = "DialogPanel"
        panel.custom_minimum_size = Vector2(580, 0)
        center.add_child(panel)

        var box := VBoxContainer.new()
        box.name = "DialogBox"
        box.add_theme_constant_override("separation", 6)
        panel.add_child(box)

        # title row
        var title_row := HBoxContainer.new()
        var title := Label.new()
        title.text = "Settings" if editor != null else "General Settings"
        title.add_theme_font_size_override("font_size", 19)
        title_row.add_child(title)
        var spacer := Control.new()
        spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        title_row.add_child(spacer)
        var close_btn := Button.new()
        close_btn.text = "Close"
        close_btn.pressed.connect(close)
        title_row.add_child(close_btn)
        box.add_child(title_row)
        box.add_child(HSeparator.new())

        # scrollable sections
        var scroll := ScrollContainer.new()
        scroll.name = "ScrollContainer"
        scroll.custom_minimum_size = Vector2(540, 520)
        scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
        box.add_child(scroll)

        # the fixed 540x520 minimum would clip out of small windows: fit the
        # dialog (and with it the scroll area) into the current viewport
        # every time it opens
        _fit_to_viewport()
        if not resized.is_connected(_fit_to_viewport):
                resized.connect(_fit_to_viewport)

        var sections := VBoxContainer.new()
        sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        sections.add_theme_constant_override("separation", 10)
        scroll.add_child(sections)

        _build_theme_section(sections)
        _build_wallpaper_section(sections)
        _build_audio_section(sections)
        if editor != null:
                _build_search_box_section(sections)
                _build_splitter_section(sections)
                _build_size_section(sections)
        else:
                _build_menu_music_section(sections)

        refresh_state()

        # the hint text color follows the theme brightness, so it must be
        # re-applied when the user switches themes from inside this dialog
        if not ThemeManager.theme_changed.is_connected(_on_theme_changed):
                ThemeManager.theme_changed.connect(_on_theme_changed)


func _notification(what: int) -> void:
        if what == NOTIFICATION_VISIBILITY_CHANGED and visible:
                # re-fit before showing so the dialog never opens larger than
                # the window (a clipped dialog cannot reach its own scrollbar)
                _fit_to_viewport()
                # focus the dialog content so keyboard navigation works
                var first: Control = _theme_option
                if first != null:
                        first.grab_focus()


## Clamps the dialog panel + scroll area into the current viewport so every
## section stays reachable with the scrollbar on any window size. Called on
## build, on every open and when the window is resized while open.
func _fit_to_viewport() -> void:
        var panel := get_node_or_null("Center/DialogPanel") as PanelContainer
        var scroll := get_node_or_null("Center/DialogPanel/DialogBox/ScrollContainer") as ScrollContainer
        if panel == null or scroll == null:
                return
        var avail := get_viewport_rect().size
        # frame: CenterContainer margins + panel content margins + title row
        var width := minf(580.0, maxf(360.0, avail.x - 32.0))
        var height := minf(520.0, maxf(220.0, avail.y - 132.0))
        panel.custom_minimum_size = Vector2(width, 0)
        scroll.custom_minimum_size = Vector2(maxf(320.0, width - 40.0), height)


func _unhandled_input(event: InputEvent) -> void:
        if visible and event is InputEventKey and event.pressed \
                        and not event.echo and event.keycode == KEY_ESCAPE:
                close()
                get_viewport().set_input_as_handled()


func open() -> void:
        refresh_state()
        visible = true


func close() -> void:
        visible = false
        closed.emit()


func _on_backdrop_input(event: InputEvent) -> void:
        if event is InputEventMouseButton and event.pressed \
                        and event.button_index == MOUSE_BUTTON_LEFT:
                close()


func _on_theme_changed(_theme_name: String) -> void:
        # the hint text is dimmed per theme brightness; captions and other
        # widgets pick up the new theme automatically through the scene
        if _hint_label != null:
                _style_secondary_text(_hint_label)


## Re-reads the current state into the widgets (called on every open so the
## dialog never shows stale values). The registry option lists are rebuilt
## first so themes / wallpapers / music files dropped into their folders
## while the editor runs are caught and become selectable.
func refresh_state() -> void:
        _rebuild_theme_options()
        _rebuild_wallpaper_options()
        _rebuild_music_options()
        if _theme_option != null:
                for i in _theme_option.item_count:
                        if _theme_option.get_item_text(i) == ThemeManager.current_theme:
                                _theme_option.select(i)
                                break
        if _wallpaper_option != null:
                for i in _wallpaper_option.item_count:
                        if _wallpaper_option.get_item_metadata(i) == WallpaperManager.current_wallpaper:
                                _wallpaper_option.select(i)
                                break
        if _wallpaper_dim != null:
                _wallpaper_dim.set_value_no_signal(WallpaperManager.get_dim() * 100.0)
        if _music_track_option != null:
                for i in _music_track_option.item_count:
                        if _music_track_option.get_item_text(i) == AudioManager.current_music_track():
                                _music_track_option.select(i)
                                break
        if _menu_track_option != null:
                for i in _menu_track_option.item_count:
                        if _menu_track_option.get_item_text(i) == AudioManager.current_context_track("main_menu"):
                                _menu_track_option.select(i)
                                break
        if _music_enabled != null:
                _music_enabled.set_pressed_no_signal(AudioManager.music_enabled())
        if _music_volume != null:
                _music_volume.set_value_no_signal(AudioManager.music_volume() * 100.0)
        if _sfx_enabled != null:
                _sfx_enabled.set_pressed_no_signal(AudioManager.sfx_enabled())
        if _sfx_volume != null:
                _sfx_volume.set_value_no_signal(AudioManager.sfx_volume() * 100.0)
        if _mode_option != null:
                _mode_option.select(1 if int(AppSettings.get_setting("search_box_mode", 0)) == 1 else 0)
        if _lock_check != null:
                _lock_check.set_pressed_no_signal(int(AppSettings.get_setting("splitters_locked", 0)) == 1)
        for key in _spins:
                var spin: SpinBox = _spins[key]
                if spin != null:
                        spin.set_value_no_signal(float(AppSettings.get_setting(key, spin.value)))


# ============================================================
# REGISTRY REBUILD (catch newly added files)
# ============================================================

func _rebuild_theme_options() -> void:
        if _theme_option == null:
                return
        ThemeManager.rescan()
        _theme_option.clear()
        for theme_name in ThemeManager.get_theme_names():
                _theme_option.add_item(theme_name)


func _rebuild_wallpaper_options() -> void:
        if _wallpaper_option == null:
                return
        WallpaperManager.rescan()
        _wallpaper_option.clear()
        var names: Array[String] = WallpaperManager.get_wallpaper_names()
        for i in names.size():
                var folder := names[i]
                var display := WallpaperManager.get_wallpaper_display_name(folder) if folder != WallpaperManager.NONE_WALLPAPER else "None"
                _wallpaper_option.add_item(display)
                _wallpaper_option.set_item_metadata(i, folder)


func _rebuild_music_options() -> void:
        if _music_track_option == null:
                return
        AudioManager.rescan_music()
        AudioManager.rescan_sfx()
        if _menu_track_option != null:
                AudioManager.rescan_context_audio()
                _menu_track_option.clear()
                for track in AudioManager.get_context_tracks("main_menu"):
                        _menu_track_option.add_item(track)
        _music_track_option.clear()
        for track in AudioManager.get_music_tracks():
                _music_track_option.add_item(track)


# ============================================================
# SECTION BUILDERS
# ============================================================

func _build_theme_section(box: VBoxContainer) -> void:
        _add_section_title(box, "Theme")
        _theme_option = OptionButton.new()
        var theme_names: Array = ThemeManager.get_theme_names()
        for theme_name in theme_names:
                _theme_option.add_item(theme_name)
        _theme_option.tooltip_text = "UI theme - panels, bars, buttons, menus and text colors"
        _theme_option.item_selected.connect(func(index: int):
                ThemeManager.set_theme(_theme_option.get_item_text(index))
        )
        var row := _add_row(box, "UI theme")
        row.add_child(_theme_option)


func _build_wallpaper_section(box: VBoxContainer) -> void:
        _add_section_title(box, "Wallpaper")
        _wallpaper_option = OptionButton.new()
        var names: Array[String] = WallpaperManager.get_wallpaper_names()
        for i in names.size():
                var folder := names[i]
                var display := WallpaperManager.get_wallpaper_display_name(folder) if folder != WallpaperManager.NONE_WALLPAPER else "None"
                _wallpaper_option.add_item(display)
                _wallpaper_option.set_item_metadata(i, folder)
        _wallpaper_option.tooltip_text = "Background behind the editor: an actual Panel scene (wallpaper.tscn), or a cfg-guided image / video / shader / panel wallpaper"
        _wallpaper_option.item_selected.connect(func(index: int):
                WallpaperManager.set_wallpaper(str(_wallpaper_option.get_item_metadata(index)))
        )
        var row := _add_row(box, "Wallpaper")
        row.add_child(_wallpaper_option)

        _wallpaper_dim = _add_slider(box, "Dim", 0.0, 85.0, 1.0, WallpaperManager.get_dim() * 100.0,
                func(value: float):
                        WallpaperManager.set_dim(value / 100.0)
        )

        var hint := Label.new()
        hint.text = "Registries: drop new themes into assets/themes/ (or user://themes/),\nwallpapers (wallpaper.tscn scene, or a wallpaper.cfg guide) into\nassets/wallpapers/ or user://wallpapers/, music / sfx files into\nassets/audio/, menu music into assets/audio/menu_music/ - reopening\nthis dialog picks them up automatically."
        hint.add_theme_font_size_override("font_size", 12)
        _hint_label = hint
        _apply_hint_colors()
        box.add_child(hint)


func _build_audio_section(box: VBoxContainer) -> void:
        _add_section_title(box, "Audio")

        _music_enabled = CheckBox.new()
        _music_enabled.text = "Background music"
        _music_enabled.tooltip_text = "Play the selected music track in a loop"
        _music_enabled.toggled.connect(func(pressed: bool):
                AudioManager.set_music_enabled(pressed)
        )
        box.add_child(_music_enabled)

        _music_track_option = OptionButton.new()
        var tracks: Array[String] = AudioManager.get_music_tracks()
        for track in tracks:
                _music_track_option.add_item(track)
        _music_track_option.tooltip_text = "Music track - drop .ogg/.mp3/.wav files into assets/audio/music/ to add more"
        _music_track_option.item_selected.connect(func(index: int):
                AudioManager.set_music_track(_music_track_option.get_item_text(index))
        )
        var track_row := _add_row(box, "Music track")
        track_row.add_child(_music_track_option)

        _music_volume = _add_slider(box, "Music volume", 0.0, 100.0, 1.0, AudioManager.music_volume() * 100.0,
                func(value: float):
                        AudioManager.set_music_volume(value / 100.0)
        )

        _sfx_enabled = CheckBox.new()
        _sfx_enabled.text = "Interface sounds (mouse + keyboard)"
        _sfx_enabled.tooltip_text = "Clicks, hovers, keyboard focus moves, adding and removing cards"
        _sfx_enabled.toggled.connect(func(pressed: bool):
                AudioManager.set_sfx_enabled(pressed)
        )
        box.add_child(_sfx_enabled)

        _sfx_volume = _add_slider(box, "Sounds volume", 0.0, 100.0, 1.0, AudioManager.sfx_volume() * 100.0,
                func(value: float):
                        AudioManager.set_sfx_volume(value / 100.0)
        )


## ROUND 41 (settings split): the main menu's own track (editor-less
## mode) - files dropped into assets/audio/menu_music/ become tracks.
func _build_menu_music_section(box: VBoxContainer) -> void:
        _add_section_title(box, "Main menu")
        _menu_track_option = OptionButton.new()
        for track in AudioManager.get_context_tracks("main_menu"):
                _menu_track_option.add_item(track)
        _menu_track_option.tooltip_text = "The menu's music - drop .ogg/.mp3/.wav files into assets/audio/menu_music/ to add more (the duel carries its own music in the duel settings)"
        _menu_track_option.item_selected.connect(func(index: int):
                AudioManager.set_context_track("main_menu", _menu_track_option.get_item_text(index))
        )
        var row := _add_row(box, "Menu music")
        row.add_child(_menu_track_option)


func _build_search_box_section(box: VBoxContainer) -> void:
        _add_section_title(box, "Search box mode")
        _mode_option = OptionButton.new()
        _mode_option.add_item("Panel (docked)")
        _mode_option.add_item("Popup (separated window)")
        _mode_option.tooltip_text = "Popup detaches the search box from the left panel into its own window"
        _mode_option.item_selected.connect(func(index: int):
                editor._set_search_box_mode(index)
        )
        var row := _add_row(box, "Mode")
        row.add_child(_mode_option)


func _build_splitter_section(box: VBoxContainer) -> void:
        _add_section_title(box, "Panels")
        _lock_check = CheckBox.new()
        _lock_check.text = "Lock panel splitters"
        _lock_check.tooltip_text = "Block the sliding splitters between the deck and search panels"
        _lock_check.toggled.connect(func(pressed: bool):
                editor._apply_splitters_locked(pressed)
                AppSettings.set_setting("splitters_locked", 1 if pressed else 0)
        )
        box.add_child(_lock_check)


func _build_size_section(box: VBoxContainer) -> void:
        _add_section_title(box, "UI sizes")

        _add_spin(box, "Preview text font size", 8.0, 48.0, 1.0, "ui_preview_text_size", 18.0,
                func(value: float):
                        var v := int(round(value))
                        editor._apply_preview_text_size(v)
                        AppSettings.set_setting("ui_preview_text_size", v)
        )
        _add_spin(box, "Preview icons / numbers scale", 0.5, 3.0, 0.05, "ui_preview_icons_scale", 1.0,
                func(value: float):
                        editor._apply_preview_icons_scale(value)
                        AppSettings.set_setting("ui_preview_icons_scale", value)
        )
        _add_spin(box, "Card thumbnail scale", 0.5, 2.0, 0.05, "ui_card_scale", 1.0,
                func(value: float):
                        editor._apply_card_scale(value)
                        AppSettings.set_setting("ui_card_scale", value)
        )


# ============================================================
# SMALL HELPERS
# ============================================================

func _add_section_title(box: VBoxContainer, title: String) -> void:
        var label := Label.new()
        label.text = title
        label.add_theme_font_size_override("font_size", 16)
        box.add_child(label)
        var sep := HSeparator.new()
        box.add_child(sep)


func _add_row(box: VBoxContainer, caption: String) -> HBoxContainer:
        var row := HBoxContainer.new()
        row.add_child(_make_caption(caption))
        box.add_child(row)
        return row


func _make_caption(text: String) -> Label:
        var label := Label.new()
        label.text = text
        label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        return label


## The registry hint is dimmed differently per theme: translucent white on
## dark themes, translucent black on light ones - plain white would be
## invisible on the light palette.
func _apply_hint_colors() -> void:
        if _hint_label == null:
                return
        _style_secondary_text(_hint_label)


func _style_secondary_text(label: Label) -> void:
        if label == null:
                return
        var dark := ThemeManager.is_dark()
        label.add_theme_color_override("font_color",
                        Color(1, 1, 1, 0.55) if dark else Color(0.12, 0.11, 0.09, 0.62))


func _add_spin(box: VBoxContainer, caption: String, min_val: float, max_val: float,
                step: float, settings_key: String, default_value: float,
                on_change: Callable) -> void:
        var row := _add_row(box, caption)
        var spin := SpinBox.new()
        spin.min_value = min_val
        spin.max_value = max_val
        spin.step = step
        spin.value = float(AppSettings.get_setting(settings_key, default_value))
        spin.custom_minimum_size = Vector2(110, 0)
        _spins[settings_key] = spin
        # connect after the initial value is set so it does not fire
        spin.value_changed.connect(func(v: float): on_change.call(v))
        row.add_child(spin)


## Caption + slider (0-100 style percentage values) with a live % readout.
func _add_slider(box: VBoxContainer, caption: String, min_val: float, max_val: float,
                step: float, default_value: float, on_change: Callable) -> HSlider:
        var row := _add_row(box, caption)
        var readout := Label.new()
        readout.custom_minimum_size = Vector2(44, 0)
        readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
        var slider := HSlider.new()
        slider.min_value = min_val
        slider.max_value = max_val
        slider.step = step
        slider.value = default_value
        slider.custom_minimum_size = Vector2(150, 0)
        slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        slider.value_changed.connect(func(v: float):
                readout.text = "%d%%" % int(round(v))
                on_change.call(v)
        )
        readout.text = "%d%%" % int(round(default_value))
        row.add_child(slider)
        row.add_child(readout)
        return slider
