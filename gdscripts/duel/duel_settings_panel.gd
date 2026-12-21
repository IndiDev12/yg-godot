# duel_settings_panel.gd
# ROUND 41 (settings split): the DUEL SETTINGS panel of the duel scene -
# duel-only options live HERE, general app options stay in the Home
# menu / deck editor settings dialog:
#   - Music: the duel background music (enabled / track / volume -
#     files dropped into assets/audio/duel_music/ become tracks)
#   - Sounds: duel interaction + animation one-shots (enabled / volume -
#     overrides in assets/audio/duel_sfx/ + /anim/)
#   - Animations: THE ONE SPEED VALUE (R73 P5: a single Animation
#     speed multiplier - the gear LIST is gone; every tween and
#     animation scales by it), the group-move stagger, the embedded
#     card-animation view, the zone stat texts and the phase console
#
# CRASH-PROOF BY DESIGN (round 41 hotfix of the round-40 startup crash
# "Cannot call method 'clear' on a null value" in refresh_state): every
# child is created in _ready() ONLY; refresh_state() early-returns
# until the _built flag is set; there is NO _notification() handler at
# all (adding the panel to the tree fires ENTER_TREE / VISIBILITY /
# THEME notifications BEFORE _ready - a refresh triggered from any of
# them dereferenced null children); the panel opens hidden and only an
# explicit open() (user button) ever refreshes it.
class_name DuelSettingsPanel
extends PanelContainer

## Emitted whenever a setting flips (key, new value) - the duel scene
## applies the live effects (zone texts / phase console / anim view /
## playback speed) it cannot reach from here.
signal setting_changed(key: String, value)

const TRACK_BUILTIN := "(Built-in ambient)"

var _track_option: OptionButton
var _music_enabled: CheckBox
var _music_volume: HSlider
var _sounds_enabled: CheckBox
var _sounds_volume: HSlider
## R73 P5: THE ONE SPEED VALUE slider - a single multiplier every
## animation scales by (1.0 = Normal; the old list is gone).
var _speed_slider: HSlider
## ROUND 67: the GROUP-MOVE STAGGER slider - the seconds between the
## consecutive flights of one move group (the cascade knob)
var _stagger_slider: HSlider
var _anim_view_check: CheckBox
var _zone_texts_check: CheckBox
var _console_check: CheckBox
## ROUND 46: the 3D View section's sliders - the FULL user camera
## rig: rotation on all three axes, zoom, and a camera-relative
## move offset on all three axes
var _view_yaw_slider: HSlider
var _view_pitch_slider: HSlider
var _view_roll_slider: HSlider
var _view_zoom_slider: HSlider
var _view_move_x_slider: HSlider
var _view_move_y_slider: HSlider
var _view_move_z_slider: HSlider

var _built := false


## ROUND 42's second crash layer: a Control defaults to visible = true,
## so an ENTER_TREE notification can fire BEFORE _ready builds the
## children - the panel hides itself HERE, before it ever enters the tree
## (and it carries no _notification handler at all).
func _init() -> void:
                visible = false


func _ready() -> void:
                # full-rect modal overlay shell: dim backdrop + centered panel
                set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
                mouse_filter = Control.MOUSE_FILTER_STOP
                visible = false

                var dim := ColorRect.new()
                dim.name = "Dim"
                dim.color = Color(0, 0, 0, 0.45)
                dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
                dim.mouse_filter = Control.MOUSE_FILTER_STOP
                dim.gui_input.connect(_on_backdrop_input)
                add_child(dim)

                var center := CenterContainer.new()
                center.name = "Center"
                center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
                center.mouse_filter = Control.MOUSE_FILTER_IGNORE
                add_child(center)

                var margin := MarginContainer.new()
                margin.add_theme_constant_override("margin_left", 16)
                margin.add_theme_constant_override("margin_top", 12)
                margin.add_theme_constant_override("margin_right", 16)
                margin.add_theme_constant_override("margin_bottom", 12)
                center.add_child(margin)

                var box := VBoxContainer.new()
                box.add_theme_constant_override("separation", 8)
                margin.add_child(box)

                # title row
                var title_row := HBoxContainer.new()
                var title := Label.new()
                title.text = "Duel Settings"
                title.add_theme_font_size_override("font_size", 18)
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

                var scroll := ScrollContainer.new()
                scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
                scroll.custom_minimum_size = Vector2(460, 380)
                box.add_child(scroll)
                var sections := VBoxContainer.new()
                sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                sections.add_theme_constant_override("separation", 10)
                scroll.add_child(sections)

                _build_music_section(sections)
                _build_sounds_section(sections)
                _build_anim_section(sections)
                _build_view_section(sections)

                var hint := Label.new()
                hint.text = "Drop .ogg/.mp3/.wav files into assets/audio/duel_music\n(duel background music), duel_sfx/ (board interaction sounds) or\nanim/ (animation sounds) - reopening this panel picks them up."
                hint.add_theme_font_size_override("font_size", 11)
                hint.modulate = Color(1, 1, 1, 0.55)
                box.add_child(hint)

                _built = true
                refresh_state()


func _unhandled_input(event: InputEvent) -> void:
                if visible and event is InputEventKey and event.pressed \
                                                and not event.echo and event.keycode == KEY_ESCAPE:
                                close()
                                get_viewport().set_input_as_handled()


# ============================================================
# OPEN / CLOSE
# ============================================================

func open() -> void:
                # rescan first so dropped-in files become tracks, then sync the
                # widgets with the live state (only ever called on user click -
                # never from a notification, so children always exist)
                AudioManager.rescan_context_audio()
                refresh_state()
                visible = true


func close() -> void:
                visible = false


func _on_backdrop_input(event: InputEvent) -> void:
                if event is InputEventMouseButton and event.pressed \
                                                and event.button_index == MOUSE_BUTTON_LEFT:
                                close()


# ============================================================
# STATE SYNC (guarded - the round-40 crash fix)
# ============================================================

func refresh_state() -> void:
                if not _built:
                                # _ready() has not built the children yet (an early open /
                                # add_child notification) - nothing to sync, nothing to
                                # crash on
                                return
                if _track_option == null:
                                return
                # the track list first: files dropped in while the duel runs
                _track_option.clear()
                for track in AudioManager.get_context_tracks("duel"):
                                _track_option.add_item(track)
                for i in _track_option.item_count:
                                if _track_option.get_item_text(i) == AudioManager.current_context_track("duel"):
                                                _track_option.select(i)
                                                break
                _music_enabled.set_pressed_no_signal(AudioManager.duel_music_enabled())
                _music_volume.set_value_no_signal(AudioManager.duel_music_volume() * 100.0)
                _sounds_enabled.set_pressed_no_signal(AudioManager.duel_sfx_enabled())
                _sounds_volume.set_value_no_signal(AudioManager.duel_sfx_volume() * 100.0)
                _speed_slider.set_value_no_signal(_speed_value_from_key())
                _stagger_slider.set_value_no_signal(float(AppSettings.get_setting("duel_move_stagger", 0.08)))
                _anim_view_check.set_pressed_no_signal(int(AppSettings.get_setting("duel_anim_view", 1)) == 1)
                _zone_texts_check.set_pressed_no_signal(int(AppSettings.get_setting("duel_zone_texts", 1)) == 1)
                _console_check.set_pressed_no_signal(int(AppSettings.get_setting("duel_phase_console", 1)) == 1)
                _view_yaw_slider.set_value_no_signal(float(AppSettings.get_setting("duel_view_yaw", 0.0)))
                _view_pitch_slider.set_value_no_signal(float(AppSettings.get_setting("duel_view_pitch", 0.0)))
                _view_roll_slider.set_value_no_signal(float(AppSettings.get_setting("duel_view_roll", 0.0)))
                var zoom := float(AppSettings.get_setting("duel_view_zoom", 0.0))
                if zoom <= 0.001:
                        zoom = 1.0 / clampf(float(AppSettings.get_setting("duel_view_dist", 1.0)), 0.45, 2.2)
                _view_zoom_slider.set_value_no_signal(clampf(zoom, 0.4, 2.5))
                _view_move_x_slider.set_value_no_signal(float(AppSettings.get_setting("duel_view_move_x", 0.0)))
                _view_move_y_slider.set_value_no_signal(float(AppSettings.get_setting("duel_view_move_y", 0.0)))
                _view_move_z_slider.set_value_no_signal(float(AppSettings.get_setting("duel_view_move_z", 0.0)))


## R73 P5: the ONE SPEED VALUE read from the settings. A legacy INT
## 0..3 (the old list index) migrates through the scene's own
## _anim_speed_value mapping, so old installs land on the closest
## multiplier and the stored value becomes the float at once.
func _speed_value_from_key() -> float:
                var raw: Variant = AppSettings.get_setting("duel_anim_speed", 1.0)
                if raw is float:
                                var v := float(raw)
                                if v > 0.005:
                                                return clampf(v, 0.25, 3.0)
                var idx := clampi(int(raw), 0, 3)
                var mapped: float = [3.0, 1.8, 1.0, 0.625][idx]
                return clampf(mapped, 0.25, 3.0)


# ============================================================
# SECTION BUILDERS
# ============================================================

func _build_music_section(box: VBoxContainer) -> void:
                _section_title(box, "Music")

                _music_enabled = CheckBox.new()
                _music_enabled.text = "Duel background music"
                _music_enabled.tooltip_text = "The duel's own music track (separate from the menu / editor music)"
                _music_enabled.toggled.connect(func(pressed: bool) -> void:
                                AudioManager.set_duel_music_enabled(pressed)
                )
                box.add_child(_music_enabled)

                _track_option = OptionButton.new()
                _track_option.tooltip_text = "Track - drop .ogg/.mp3/.wav files into assets/audio/duel_music/ to add more"
                _track_option.item_selected.connect(func(index: int) -> void:
                                AudioManager.set_context_track("duel", _track_option.get_item_text(index))
                )
                var track_row := _row(box, "Track")
                track_row.add_child(_track_option)

                _music_volume = _slider(box, "Music volume",
                                                AudioManager.duel_music_volume() * 100.0,
                                                func(value: float) -> void:
                                                                AudioManager.set_duel_music_volume(value / 100.0)
                )


func _build_sounds_section(box: VBoxContainer) -> void:
                _section_title(box, "Sounds")

                _sounds_enabled = CheckBox.new()
                _sounds_enabled.text = "Interaction + animation sounds"
                _sounds_enabled.tooltip_text = "Duel one-shots: draw / move / flip / shuffle / LP / phase / turn + the summon / activate / attack / battle / destroy / negate animations - files in assets/audio/duel_sfx/ override them, assets/audio/anim/ feeds the animations"
                _sounds_enabled.toggled.connect(func(pressed: bool) -> void:
                                AudioManager.set_duel_sfx_enabled(pressed)
                )
                box.add_child(_sounds_enabled)

                _sounds_volume = _slider(box, "Sounds volume",
                                                AudioManager.duel_sfx_volume() * 100.0,
                                                func(value: float) -> void:
                                                                AudioManager.set_duel_sfx_volume(value / 100.0)
                )


func _build_anim_section(box: VBoxContainer) -> void:
                _section_title(box, "Animations")

                _speed_slider = _range_slider(box, "Animation speed", 0.25, 3.0, 0.05,
                        _speed_value_from_key(), "%.2fx",
                        func(v: float) -> void:
                                AppSettings.set_setting("duel_anim_speed", v)
                                setting_changed.emit("duel_anim_speed", v)
                )
                _speed_slider.tooltip_text = ("R73: the ONE speed value - every tween and animation "
                        + "(card flights, deals, resort waves, flips, pile shuffles, the effect / summon "
                        + "animations, the banners and the event pacing) scales by this single value; "
                        + "1.00x is the classic Normal pace")

                # ROUND 67/69: the group-move stagger - a cascade of flights for one
                # multi-card move (hand->deck, field->grave, ...); 0 = everything
                # at once. The range runs to 2.0 s (the owner: "make max is 2.0s
                # instead of 0.3s").
                _stagger_slider = _range_slider(box, "Group move stagger", 0.0, 2.0, 0.01,
                        clampf(float(AppSettings.get_setting("duel_move_stagger", 0.08)), 0.0, 2.0), "%.2fs",
                        func(v: float) -> void:
                                AppSettings.set_setting("duel_move_stagger", v)
                                setting_changed.emit("duel_move_stagger", v)
                )

                _anim_view_check = CheckBox.new()
                _anim_view_check.text = "Show the card animation view"
                _anim_view_check.tooltip_text = "The embedded half-size viewport with the drawbridge summon / shockwave activation animations"
                _anim_view_check.toggled.connect(func(pressed: bool) -> void:
                                AppSettings.set_setting("duel_anim_view", 1 if pressed else 0)
                                setting_changed.emit("duel_anim_view", 1 if pressed else 0)
                )
                box.add_child(_anim_view_check)

                _zone_texts_check = CheckBox.new()
                _zone_texts_check.text = "Show zone stat texts"
                _zone_texts_check.tooltip_text = "The level / rank text above and the ATK / DEF texts under every monster zone"
                _zone_texts_check.toggled.connect(func(pressed: bool) -> void:
                                AppSettings.set_setting("duel_zone_texts", 1 if pressed else 0)
                                setting_changed.emit("duel_zone_texts", 1 if pressed else 0)
                )
                box.add_child(_zone_texts_check)

                _console_check = CheckBox.new()
                _console_check.text = "Show the phase button console"
                _console_check.tooltip_text = "The 3D pill row between the two fields (SP DP M1 BP M2 EP)"
                _console_check.toggled.connect(func(pressed: bool) -> void:
                                AppSettings.set_setting("duel_phase_console", 1 if pressed else 0)
                                setting_changed.emit("duel_phase_console", 1 if pressed else 0)
                )
                box.add_child(_console_check)


## ROUND 46: the 3D VIEW controls - the FULL user camera rig the user
## asked for: ROTATION on all three axes (X tilt / Y orbit / Z roll),
## a ZOOM multiplier (distance to the field) and a MOVE offset on all
## three camera-relative axes (screen right / screen up / dolly toward
## the field). Every slider applies LIVE (setting_changed -> the scene
## refits the camera + the hand rows re-billboard to the new view).
## A Reset row puts the whole rig back to the default framing.
func _build_view_section(box: VBoxContainer) -> void:
                _section_title(box, "3D View")
                _view_pitch_slider = _range_slider(box, "Rotate X (tilt)", -50.0, 55.0, 1.0,
                                                float(AppSettings.get_setting("duel_view_pitch", 0.0)), "%d deg",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_pitch", v)
                                                                setting_changed.emit("duel_view_pitch", v))
                _view_pitch_slider.tooltip_text = "Tilts the duel camera down / up (degrees)"
                _view_yaw_slider = _range_slider(box, "Rotate Y (orbit)", -180.0, 180.0, 1.0,
                                                float(AppSettings.get_setting("duel_view_yaw", 0.0)), "%d deg",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_yaw", v)
                                                                setting_changed.emit("duel_view_yaw", v))
                _view_yaw_slider.tooltip_text = "Orbits the duel camera around the field center (degrees, positive = clockwise)"
                _view_roll_slider = _range_slider(box, "Rotate Z (roll)", -45.0, 45.0, 1.0,
                                                float(AppSettings.get_setting("duel_view_roll", 0.0)), "%d deg",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_roll", v)
                                                                setting_changed.emit("duel_view_roll", v))
                _view_roll_slider.tooltip_text = "Spins the camera around its own view axis - the whole scene tilts on screen (the hand rows follow it)"
                _view_zoom_slider = _range_slider(box, "Zoom", 0.4, 2.5, 0.05,
                                                maxf(0.4, minf(2.5, 1.0 / clampf(
                                                                                float(AppSettings.get_setting("duel_view_dist", 1.0)), 0.45, 2.2))),
                                                "%.2fx",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_zoom", v)
                                                                setting_changed.emit("duel_view_zoom", v))
                _view_zoom_slider.tooltip_text = "Scales how big the field reads (2.00x = the camera at half its distance, 0.50x = double)"
                _view_move_x_slider = _range_slider(box, "Move X (right)", -4.0, 4.0, 0.05,
                                                float(AppSettings.get_setting("duel_view_move_x", 0.0)), "%.2f",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_move_x", v)
                                                                setting_changed.emit("duel_view_move_x", v))
                _view_move_x_slider.tooltip_text = "Slides the camera along its screen-right axis (world units)"
                _view_move_y_slider = _range_slider(box, "Move Y (up)", -2.5, 2.5, 0.05,
                                                float(AppSettings.get_setting("duel_view_move_y", 0.0)), "%.2f",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_move_y", v)
                                                                setting_changed.emit("duel_view_move_y", v))
                _view_move_y_slider.tooltip_text = "Slides the camera along its screen-up axis (world units)"
                _view_move_z_slider = _range_slider(box, "Move Z (toward field)", -4.0, 4.0, 0.05,
                                                float(AppSettings.get_setting("duel_view_move_z", 0.0)), "%.2f",
                                                func(v: float) -> void:
                                                                AppSettings.set_setting("duel_view_move_z", v)
                                                                setting_changed.emit("duel_view_move_z", v))
                _view_move_z_slider.tooltip_text = "Dollies the camera toward / away from the field along its view axis (world units)"
                # Reset row: the whole rig back to defaults in one click
                var reset_row := _row(box, " ")
                var reset_btn := Button.new()
                reset_btn.text = "Reset 3D view"
                reset_btn.tooltip_text = "Puts rotation / zoom / move back to the default framing"
                reset_btn.pressed.connect(func() -> void:
                                                for entry in [["duel_view_pitch", 0.0], ["duel_view_yaw", 0.0],
                                                                                                                ["duel_view_roll", 0.0], ["duel_view_zoom", 1.0],
                                                                                                                ["duel_view_move_x", 0.0], ["duel_view_move_y", 0.0],
                                                                                                                ["duel_view_move_z", 0.0]]:
                                                                                AppSettings.set_setting(str(entry[0]), float(entry[1]))
                                                                                setting_changed.emit(str(entry[0]), float(entry[1]))
                                                refresh_state()
                )
                reset_row.add_child(reset_btn)


# ============================================================
# SMALL HELPERS
# ============================================================

## A labeled slider with a custom range / step / readout format
## (the 3D-view controls are not 0-100 percents).
func _range_slider(box: VBoxContainer, caption: String, min_v: float,
                                                                max_v: float, step_v: float, default_value: float, fmt: String,
                                                                on_change: Callable) -> HSlider:
                var row := _row(box, caption)
                var readout := Label.new()
                readout.custom_minimum_size = Vector2(48, 0)
                readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
                var slider := HSlider.new()
                slider.min_value = min_v
                slider.max_value = max_v
                slider.step = step_v
                slider.value = default_value
                slider.custom_minimum_size = Vector2(150, 0)
                slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                slider.value_changed.connect(func(v: float) -> void:
                                                                readout.text = fmt % v
                                                                on_change.call(v)
                )
                readout.text = fmt % default_value
                row.add_child(slider)
                row.add_child(readout)
                return slider

func _section_title(box: VBoxContainer, text: String) -> void:
                var label := Label.new()
                label.text = text
                label.add_theme_font_size_override("font_size", 15)
                box.add_child(label)
                box.add_child(HSeparator.new())


func _row(box: VBoxContainer, caption: String) -> HBoxContainer:
                var row := HBoxContainer.new()
                var cap := Label.new()
                cap.text = caption
                cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                row.add_child(cap)
                box.add_child(row)
                return row


func _slider(box: VBoxContainer, caption: String, default_value: float,
                                on_change: Callable) -> HSlider:
                var row := _row(box, caption)
                var readout := Label.new()
                readout.custom_minimum_size = Vector2(44, 0)
                readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
                var slider := HSlider.new()
                slider.min_value = 0.0
                slider.max_value = 100.0
                slider.step = 1.0
                slider.value = default_value
                slider.custom_minimum_size = Vector2(150, 0)
                slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                slider.value_changed.connect(func(v: float) -> void:
                                readout.text = "%d%%" % int(round(v))
                                on_change.call(v)
                )
                readout.text = "%d%%" % int(round(default_value))
                row.add_child(slider)
                row.add_child(readout)
                return slider
