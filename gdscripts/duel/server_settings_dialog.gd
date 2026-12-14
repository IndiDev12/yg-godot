# server_settings_dialog.gd
# EDOPro-inspired "Duel Server" setup popup, opened from the Home menu's
# "Duel Server" button: player nickname + deck (shared by both tabs),
# the host / join connection settings (tabs) and the duel rules. Every
# value persists through AppSettings; confirming hands the whole setup
# to the caller as one config Dictionary (signal start_duel_requested).
#
# Built exactly like settings_dialog.gd: deliberately NOT a Window -
# Godot 4.6 window frames do not reliably pick up runtime theme changes,
# so this is a themed in-scene modal overlay (dim backdrop + centered
# panel) styled through the normal scene theme chain. It never gets an
# explicit theme (rule R9.3): it inherits the theme from the scene root
# (the Home menu) like every other dialog in the project.
#
# Networking is not implemented yet - the Host / Join tabs are prefilled
# and informational; Start Duel confirms an OFFLINE practice duel setup
# (the duel scene itself arrives in a later round).
#
# R50 SPLIT (zero behavior change): the single-responsibility parts
# moved to gdscripts/duel/server_dialog/ - config.gd (config building +
# persistence), duel_mode.gd (deck list + duel mode; the planned
# deck_list.gd was merged into it, see its header) and sections.gd
# (section builders). This root keeps the class_name, the scene
# attachment, ALL signals + member state, the public API, the dialog
# flow and the small helpers, plus one-line delegators so every
# original method name still resolves here.


class_name ServerSettingsDialog
extends Control

const C := preload("res://gdscripts/duel/DuelConstants.gd")

signal start_duel_requested(config: Dictionary)
signal cancelled

# ------------------------------------------------------------
# PERSISTED SETTINGS KEYS (AppSettings) + DEFAULTS
# ------------------------------------------------------------

const KEY_NICKNAME := "duel_nickname"
const KEY_DECK_NAME := "duel_deck_name"
const KEY_PARTNER_DECK := "duel_partner_deck_name"
const KEY_OPPONENT_DECK := "duel_opponent_deck_name"
const KEY_MODE := "duel_mode"
const KEY_HOST_PORT := "duel_host_port"
const KEY_ROOM_PASSWORD := "duel_room_password"
const KEY_JOIN_IP := "duel_join_ip"
const KEY_JOIN_PORT := "duel_join_port"
const KEY_FORMAT := "duel_format"
const KEY_LP := "duel_lp"
const KEY_HAND := "duel_hand"
const KEY_DRAW := "duel_draw"
const KEY_TIME_LIMIT := "duel_time_limit"
const KEY_ATTACK_FIRST := "duel_flag_attack_first"
const KEY_NO_SHUFFLE := "duel_flag_no_shuffle"

const DEFAULT_NICKNAME := "Player"
const DEFAULT_ROOM_PASSWORD := ""
const DEFAULT_HOST_PORT := 7911
const DEFAULT_JOIN_IP := "127.0.0.1"
const DEFAULT_JOIN_PORT := 7911
const DEFAULT_FORMAT := "GOAT"
const DEFAULT_LP := 8000
const DEFAULT_HAND := 5
const DEFAULT_DRAW := 1
## ROUND 34: the per-player turn clock default (seconds, 0 = off). 240
## matches EDOPro's standard practice clock.
const DEFAULT_TIME_LIMIT := 240
const DEFAULT_MODE := "single"

# format choices: [menu label, stored value] - the order is the menu
# order. EVERY duel format the core knows, each with the zone layout it
# implies (DuelConstants.FORMAT_FLAGS + layout_for_flags):
#   GOAT / MR1  - pre-Pendulum mats (no pendulum, no extra monster zones)
#   MR3         - the Pendulum era: DEDICATED pendulum zone tiles
#   MR4 / MR5   - the Link era: extra monster zones, the OUTER spell/trap
#                 zones double as the pendulum zones (no dedicated tiles)
#   SPEED       - Speed Duel: 3 columns, no pendulum / extra monster
const FORMATS := [
		["GOAT (2005 classic)", "GOAT"],
		["Master Rule 1 (2000, pre-Pendulum)", "MR1"],
		["Master Rule 3 (2014, Pendulum era)", "MR3"],
		["Master Rule 4 (2017, Link era)", "MR4"],
		["Master Rule 5 (2020, current)", "MR5"],
		["Speed Duel (3 zones)", "SPEED"],
]

const NO_DECKS_TEXT := "No decks found"
const NO_DECKS_TOOLTIP := "You need at least one .ydk deck"
const PANEL_WIDTH := 600.0
const CONTENT_HEIGHT := 560.0

# stored controls so refresh_state() can re-sync the widgets with the
# persisted settings every time the dialog opens
var _nickname_edit: LineEdit
var _deck_option: OptionButton
var _deck_paths: Array[String] = []   # option index -> deck file path
var _mode_option: OptionButton
var _partner_deck_option: OptionButton
var _partner_deck_paths: Array[String] = []   # second deck file paths
var _partner_deck_row: Control            # tag/self: the second-deck row
var _partner_deck_caption: Label          # "Partner deck" / "Opponent deck"
var _mode_note: Label                     # per-mode explanation
var _tab_container: TabContainer
var _host_port_spin: SpinBox
var _room_password_edit: LineEdit
var _join_ip_edit: LineEdit
var _join_port_spin: SpinBox
var _format_option: OptionButton
var _lp_spin: SpinBox
var _hand_spin: SpinBox
var _draw_spin: SpinBox
## ROUND 34: the per-player turn clock (seconds, 0 = off) - running
## out finishes the duel with the time-up state.
var _time_spin: SpinBox
var _attack_first_check: CheckBox
var _no_shuffle_check: CheckBox
var _start_button: Button
var _header_note: Label               # header note (theme-aware dimming)
var _offline_note: Label              # bottom note (theme-aware dimming)


## Unsaved second-deck picks of THIS dialog session, per mode key (the
## tag partner's and the self opponent's deck keep separate memories
## while toggling modes, on top of the persisted settings).
# (R50: this var used to sit inside the old DUEL MODE section - member
# state stays on the root, so it moved up here when that section split
# out to server_dialog/duel_mode.gd, which reaches it as
# view._second_deck_picks.)
var _second_deck_picks := {}


# R50 split modules (gdscripts/duel/server_dialog/): RefCounted
# single-responsibility helpers holding only a `view` reference back to
# this dialog - they never preload the root, and all state stays here.
var _config: ServerDialogConfig
var _duel_mode: ServerDialogDuelMode
var _sections: ServerDialogSections


func _init() -> void:
		_config = ServerDialogConfig.new(self)
		_duel_mode = ServerDialogDuelMode.new(self)
		_sections = ServerDialogSections.new(self)


func _ready() -> void:
		# full-rect modal overlay: blocks the Home menu behind it
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		visible = false

		# dim backdrop - clicking it cancels the dialog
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
		panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
		center.add_child(panel)

		var margin := MarginContainer.new()
		margin.name = "Margin"
		margin.add_theme_constant_override("margin_left", 16)
		margin.add_theme_constant_override("margin_top", 16)
		margin.add_theme_constant_override("margin_right", 16)
		margin.add_theme_constant_override("margin_bottom", 16)
		panel.add_child(margin)

		var box := VBoxContainer.new()
		box.name = "DialogBox"
		box.add_theme_constant_override("separation", 12)
		margin.add_child(box)

		# header row: title + right-aligned offline note
		box.add_child(_build_header())
		box.add_child(HSeparator.new())

		# scrollable content (clamped into the viewport every time it opens)
		var scroll := ScrollContainer.new()
		scroll.name = "Scroll"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		box.add_child(scroll)
		_fit_to_viewport()
		if not resized.is_connected(_fit_to_viewport):
				resized.connect(_fit_to_viewport)

		var content := VBoxContainer.new()
		content.name = "Content"
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.add_theme_constant_override("separation", 10)
		scroll.add_child(content)

		_build_player_section(content)
		_build_connection_tabs(content)
		_build_rules_section(content)
		box.add_child(_build_button_row())

		refresh_state()

		# theme reaction (tab restyle + dimmed notes), same as settings_dialog
		if not ThemeManager.theme_changed.is_connected(_on_theme_changed):
				ThemeManager.theme_changed.connect(_on_theme_changed)


func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED and visible:
				# re-fit before showing so the dialog never opens larger than the
				# window (a clipped dialog cannot reach its own scrollbar)
				_fit_to_viewport()


func _unhandled_input(event: InputEvent) -> void:
		if visible and event is InputEventKey and event.pressed \
						and not event.echo and event.keycode == KEY_ESCAPE:
				_cancel()
				get_viewport().set_input_as_handled()


# ============================================================
# PUBLIC API
# ============================================================

## Populates the controls from AppSettings and shows the dialog.
func open() -> void:
		refresh_state()
		visible = true
		# Start Duel is the dialog's accept button: focus it so pressing
		# Enter confirms (Cancel / Escape stay one keypress away). Without a
		# usable deck it is disabled - then the nickname field takes the
		# focus so keyboard navigation still starts somewhere.
		if not _start_button.disabled:
				_start_button.grab_focus()
		elif _nickname_edit != null:
				_nickname_edit.grab_focus()


## Hides the dialog (no signal - see _cancel / start_duel_requested).
func close() -> void:
		visible = false


## Re-reads the persisted settings into the widgets (called on every
## open so the dialog never shows stale values).
func refresh_state() -> void:
		_refresh_deck_list()
		_refresh_partner_deck_list()
		_nickname_edit.text = str(AppSettings.get_setting(KEY_NICKNAME, DEFAULT_NICKNAME))
		_host_port_spin.set_value_no_signal(float(_get_int(KEY_HOST_PORT, DEFAULT_HOST_PORT)))
		_room_password_edit.text = str(AppSettings.get_setting(KEY_ROOM_PASSWORD, DEFAULT_ROOM_PASSWORD))
		_join_ip_edit.text = str(AppSettings.get_setting(KEY_JOIN_IP, DEFAULT_JOIN_IP))
		_join_port_spin.set_value_no_signal(float(_get_int(KEY_JOIN_PORT, DEFAULT_JOIN_PORT)))
		var want_mode := C.normalize_mode(AppSettings.get_setting(KEY_MODE, DEFAULT_MODE))
		for i in _mode_option.item_count:
				if str(_mode_option.get_item_metadata(i)) == want_mode:
						_mode_option.select(i)
						break
		_on_mode_selected(_mode_option.selected)
		var want_format := str(AppSettings.get_setting(KEY_FORMAT, DEFAULT_FORMAT))
		for i in _format_option.item_count:
				if str(_format_option.get_item_metadata(i)) == want_format:
						_format_option.select(i)
						break
		_lp_spin.set_value_no_signal(float(_get_int(KEY_LP, DEFAULT_LP)))
		_hand_spin.set_value_no_signal(float(_get_int(KEY_HAND, DEFAULT_HAND)))
		_draw_spin.set_value_no_signal(float(_get_int(KEY_DRAW, DEFAULT_DRAW)))
		_time_spin.set_value_no_signal(float(_get_int(KEY_TIME_LIMIT, DEFAULT_TIME_LIMIT)))
		_attack_first_check.set_pressed_no_signal(_get_flag(KEY_ATTACK_FIRST, false))
		_no_shuffle_check.set_pressed_no_signal(_get_flag(KEY_NO_SHUFFLE, false))
		_update_start_availability()


# ============================================================
# DIALOG FLOW
# ============================================================

func _cancel() -> void:
		cancelled.emit()
		close()


func _on_start_pressed() -> void:
		if _start_button.disabled:
				return
		var config := _build_config()
		_persist_config(config)
		start_duel_requested.emit(config)
		close()


func _on_backdrop_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed \
						and event.button_index == MOUSE_BUTTON_LEFT:
				_cancel()


func _on_refresh_decks_pressed() -> void:
		_refresh_deck_list()


func _on_theme_changed(_theme_name: String) -> void:
		# dimmed notes pick up the new palette; the TabContainer styles are
		# pulled fresh from the (already switched) theme chain
		_style_secondary_text(_header_note)
		_style_secondary_text(_offline_note)
		_style_tabs()


## Clamps the dialog panel + scroll area into the current viewport so
## every section stays reachable with the scrollbar on any window size.
## Called on build, on every open and when the window is resized.
func _fit_to_viewport() -> void:
		var panel := get_node_or_null("Center/DialogPanel") as PanelContainer
		var scroll := get_node_or_null("Center/DialogPanel/Margin/DialogBox/Scroll") as ScrollContainer
		if panel == null or scroll == null:
				return
		var avail := get_viewport_rect().size
		var width := minf(PANEL_WIDTH, maxf(360.0, avail.x - 32.0))
		var height := minf(CONTENT_HEIGHT, maxf(220.0, avail.y - 150.0))
		panel.custom_minimum_size = Vector2(width, 0)
		scroll.custom_minimum_size = Vector2(maxf(320.0, width - 72.0), height)


# ============================================================
# CONFIG BUILDING + PERSISTENCE
# ============================================================
# (R50: bodies moved to server_dialog/config.gd - the one-line
# delegators below keep every original call site working.)


func _build_config() -> Dictionary:
		return _config._build_config()


func _persist_config(config: Dictionary) -> void:
		_config._persist_config(config)


# ============================================================
# DECK LIST
# ============================================================
# (R50: bodies moved to server_dialog/duel_mode.gd - the one-line
# delegators below keep every original call site working.)


func _refresh_deck_list() -> void:
		_duel_mode._refresh_deck_list()


func _selected_deck_name() -> String:
		return _duel_mode._selected_deck_name()


func _update_start_availability() -> void:
		_duel_mode._update_start_availability()


# ============================================================
# DUEL MODE
# ============================================================
# (R50: bodies moved to server_dialog/duel_mode.gd - the one-line
# delegators below keep every original call site working.)


func _on_mode_selected(index: int) -> void:
		_duel_mode._on_mode_selected(index)


func _refresh_partner_deck_list() -> void:
		_duel_mode._refresh_partner_deck_list()


func _on_second_deck_selected(_index: int) -> void:
		_duel_mode._on_second_deck_selected(_index)


# ============================================================
# SECTION BUILDERS
# ============================================================
# (R50: bodies moved to server_dialog/sections.gd - the one-line
# delegators below keep every original call site working.)


func _build_header() -> HBoxContainer:
		return _sections._build_header()


func _build_player_section(box: VBoxContainer) -> void:
		_sections._build_player_section(box)


func _build_connection_tabs(box: VBoxContainer) -> void:
		_sections._build_connection_tabs(box)


func _build_rules_section(box: VBoxContainer) -> void:
		_sections._build_rules_section(box)


func _build_button_row() -> HBoxContainer:
		return _sections._build_button_row()


# ============================================================
# SMALL HELPERS (settings_dialog.gd style)
# ============================================================

func _add_section_title(box: VBoxContainer, title: String) -> void:
		var label := Label.new()
		label.text = title
		label.add_theme_font_size_override("font_size", 16)
		box.add_child(label)
		box.add_child(HSeparator.new())


func _make_caption(text: String) -> Label:
		var label := Label.new()
		label.text = text
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return label


## Two-column caption/field grid, h separation 16, v separation 8.
func _make_grid() -> GridContainer:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 8)
		return grid


func _make_spin(min_value: float, max_value: float, step: float, value: float) -> SpinBox:
		var spin := SpinBox.new()
		spin.min_value = min_value
		spin.max_value = max_value
		spin.step = step
		spin.value = value
		spin.custom_minimum_size = Vector2(110, 0)
		return spin


## The theme carries no TabContainer styles, so the tabs borrow the
## Button / Panel styles of the ACTIVE theme (pulled through the normal
## theme chain) - they follow every theme and are re-pulled on change.
func _style_tabs() -> void:
		if _tab_container == null:
				return
		_tab_container.add_theme_stylebox_override("panel", get_theme_stylebox("panel", "Panel"))
		_tab_container.add_theme_stylebox_override("tab_selected", get_theme_stylebox("pressed", "Button"))
		_tab_container.add_theme_stylebox_override("tab_unselected", get_theme_stylebox("normal", "Button"))
		_tab_container.add_theme_stylebox_override("tab_hovered", get_theme_stylebox("hover", "Button"))
		_tab_container.add_theme_color_override("font_selected_color",
						get_theme_color("font_pressed_color", "Button"))
		_tab_container.add_theme_color_override("font_unselected_color",
						get_theme_color("font_color", "Button"))
		_tab_container.add_theme_color_override("font_hovered_color",
						get_theme_color("font_hover_color", "Button"))


## Dimmed secondary text, per theme brightness: translucent white on
## dark themes, translucent black on light ones (settings_dialog.gd).
func _style_secondary_text(label: Label) -> void:
		if label == null:
				return
		var dark := ThemeManager.is_dark()
		label.add_theme_color_override("font_color",
						Color(1, 1, 1, 0.55) if dark else Color(0.12, 0.11, 0.09, 0.62))


## Int setting that also accepts the string form it becomes after an
## AppSettings reload.
func _get_int(key: String, default_value: int) -> int:
		var raw := str(AppSettings.get_setting(key, default_value))
		return int(raw) if raw.is_valid_int() else default_value


## Boolean setting stored as 1 / 0 (the project's convention) that also
## accepts bools and strings after a reload.
func _get_flag(key: String, default_value: bool) -> bool:
		var raw = AppSettings.get_setting(key, null)
		if raw == null:
				return default_value
		if typeof(raw) == TYPE_BOOL:
				return bool(raw)
		return str(raw).to_lower() in ["1", "true", "yes"]
