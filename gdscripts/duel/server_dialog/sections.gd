# server_dialog/sections.gd
# SECTION BUILDERS, split from server_settings_dialog.gd in R50: the
# code that constructs the dialog's widgets (header, player fields,
# Host/Join tabs, duel rules grid + second-deck row, button row) and
# wires the UI signals. All widget references stay on the root
# ServerSettingsDialog - this module assigns them through `view`, and
# the signal handlers resolve through the root's delegators.

class_name ServerDialogSections
extends RefCounted

# the owning dialog, referenced ONLY through its global class_name
# (never preloaded - a module must not create a preload cycle with the
# root script)
var view: ServerSettingsDialog


func _init(v: ServerSettingsDialog) -> void:
		view = v


# ============================================================
# SECTION BUILDERS
# ============================================================

func _build_header() -> HBoxContainer:
		var header := HBoxContainer.new()
		header.name = "Header"
		var title := Label.new()
		title.text = "Duel Setup"
		title.add_theme_font_size_override("font_size", 20)
		header.add_child(title)
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(spacer)
		view._header_note = Label.new()
		view._header_note.text = "Offline practice - networking arrives later"
		view._header_note.add_theme_font_size_override("font_size", 12)
		view._style_secondary_text(view._header_note)
		header.add_child(view._header_note)
		return header


## Shared player fields (they used to live inside the Host tab, but
## both tabs need them - they sit above the TabContainer instead).
func _build_player_section(box: VBoxContainer) -> void:
		view._add_section_title(box, "Player")
		var grid := view._make_grid()
		box.add_child(grid)

		view._nickname_edit = LineEdit.new()
		view._nickname_edit.custom_minimum_size = Vector2(150, 0)
		view._nickname_edit.tooltip_text = "Your player name"
		grid.add_child(view._make_caption("Nickname"))
		grid.add_child(view._nickname_edit)

		var deck_row := HBoxContainer.new()
		deck_row.add_theme_constant_override("separation", 8)
		view._deck_option = OptionButton.new()
		view._deck_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view._deck_option.tooltip_text = "Decks from the deck folder"
		deck_row.add_child(view._deck_option)
		var refresh := Button.new()
		refresh.text = "Refresh"
		refresh.tooltip_text = "Re-list the decks in the deck folder"
		refresh.pressed.connect(view._on_refresh_decks_pressed)
		deck_row.add_child(refresh)
		grid.add_child(view._make_caption("Deck"))
		grid.add_child(deck_row)


## Host / Join tabs. The active tab decides the "host" role of the
## confirmed config; the fields themselves are informational until the
## network layer arrives.
func _build_connection_tabs(box: VBoxContainer) -> void:
		view._tab_container = TabContainer.new()
		box.add_child(view._tab_container)

		var host_wrap := MarginContainer.new()
		host_wrap.name = "Host"
		host_wrap.add_theme_constant_override("margin_left", 8)
		host_wrap.add_theme_constant_override("margin_top", 8)
		host_wrap.add_theme_constant_override("margin_right", 8)
		host_wrap.add_theme_constant_override("margin_bottom", 8)
		view._tab_container.add_child(host_wrap)
		var host_grid := view._make_grid()
		host_wrap.add_child(host_grid)
		view._host_port_spin = view._make_spin(1024.0, 65535.0, 1.0,
						float(view._get_int(view.KEY_HOST_PORT, view.DEFAULT_HOST_PORT)))
		host_grid.add_child(view._make_caption("Port"))
		host_grid.add_child(view._host_port_spin)
		view._room_password_edit = LineEdit.new()
		view._room_password_edit.custom_minimum_size = Vector2(150, 0)
		view._room_password_edit.tooltip_text = "Password guests must enter to join your room"
		host_grid.add_child(view._make_caption("Room password"))
		host_grid.add_child(view._room_password_edit)

		var join_wrap := MarginContainer.new()
		join_wrap.name = "Join"
		join_wrap.add_theme_constant_override("margin_left", 8)
		join_wrap.add_theme_constant_override("margin_top", 8)
		join_wrap.add_theme_constant_override("margin_right", 8)
		join_wrap.add_theme_constant_override("margin_bottom", 8)
		view._tab_container.add_child(join_wrap)
		var join_grid := view._make_grid()
		join_wrap.add_child(join_grid)
		view._join_ip_edit = LineEdit.new()
		view._join_ip_edit.custom_minimum_size = Vector2(150, 0)
		view._join_ip_edit.tooltip_text = "Address of the server to connect to"
		join_grid.add_child(view._make_caption("Server IP"))
		join_grid.add_child(view._join_ip_edit)
		view._join_port_spin = view._make_spin(1024.0, 65535.0, 1.0,
						float(view._get_int(view.KEY_JOIN_PORT, view.DEFAULT_JOIN_PORT)))
		join_grid.add_child(view._make_caption("Port"))
		join_grid.add_child(view._join_port_spin)

		view._style_tabs()


func _build_rules_section(box: VBoxContainer) -> void:
		view._add_section_title(box, "Duel Rules")
		var grid := view._make_grid()
		box.add_child(grid)

		view._mode_option = OptionButton.new()
		for entry in view.C.MODE_LABELS:
				view._mode_option.add_item(str(entry[0]))
				view._mode_option.set_item_metadata(view._mode_option.item_count - 1, str(entry[1]))
		view._mode_option.tooltip_text = "How the practice duel is laid out"
		view._mode_option.item_selected.connect(view._on_mode_selected)
		grid.add_child(view._make_caption("Duel mode"))
		grid.add_child(view._mode_option)

		view._format_option = OptionButton.new()
		for entry in view.FORMATS:
				view._format_option.add_item(str(entry[0]))
				view._format_option.set_item_metadata(view._format_option.item_count - 1, str(entry[1]))
		view._format_option.tooltip_text = "Master rule version the duel follows"
		grid.add_child(view._make_caption("Format"))
		grid.add_child(view._format_option)

		view._lp_spin = view._make_spin(1.0, 999999.0, 500.0, float(view._get_int(view.KEY_LP, view.DEFAULT_LP)))
		grid.add_child(view._make_caption("Life points"))
		grid.add_child(view._lp_spin)

		view._hand_spin = view._make_spin(0.0, 15.0, 1.0, float(view._get_int(view.KEY_HAND, view.DEFAULT_HAND)))
		grid.add_child(view._make_caption("Starting hand"))
		grid.add_child(view._hand_spin)

		view._draw_spin = view._make_spin(0.0, 15.0, 1.0, float(view._get_int(view.KEY_DRAW, view.DEFAULT_DRAW)))
		grid.add_child(view._make_caption("Draw per turn"))
		grid.add_child(view._draw_spin)

		view._time_spin = view._make_spin(0.0, 7200.0, 30.0, float(view._get_int(view.KEY_TIME_LIMIT, view.DEFAULT_TIME_LIMIT)))
		view._time_spin.tooltip_text = "Per-player turn clock in seconds - 0 = no time limit. Running out finishes the duel with the time-up result."
		grid.add_child(view._make_caption("Turn timer (s)"))
		grid.add_child(view._time_spin)

		view._attack_first_check = CheckBox.new()
		view._attack_first_check.text = "First turn attack allowed"
		grid.add_child(view._attack_first_check)

		view._no_shuffle_check = CheckBox.new()
		view._no_shuffle_check.text = "No shuffle (test hands)"
		grid.add_child(view._no_shuffle_check)

		# second deck row - tag: the partner's deck, self: the opponent
		# side's deck (its own line under the grid, so it can show/hide
		# without disturbing the grid's cell pairing)
		view._partner_deck_row = HBoxContainer.new()
		view._partner_deck_row.add_theme_constant_override("separation", 8)
		view._partner_deck_caption = Label.new()
		view._partner_deck_caption.text = "Partner deck"
		view._partner_deck_row.add_child(view._partner_deck_caption)
		view._partner_deck_option = OptionButton.new()
		view._partner_deck_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view._partner_deck_option.tooltip_text = "The tag partner's deck - " \
						+ "both tag teams' second duelists play it"
		view._partner_deck_option.item_selected.connect(view._on_second_deck_selected)
		view._partner_deck_row.add_child(view._partner_deck_option)
		view._partner_deck_row.visible = false
		box.add_child(view._partner_deck_row)

		view._mode_note = Label.new()
		view._mode_note.add_theme_font_size_override("font_size", 12)
		view._mode_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		view._style_secondary_text(view._mode_note)
		box.add_child(view._mode_note)

		view._offline_note = Label.new()
		view._offline_note.text = "Networking arrives in a later round - " \
						+ "Start begins an offline practice duel."
		view._offline_note.add_theme_font_size_override("font_size", 12)
		view._offline_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		view._style_secondary_text(view._offline_note)
		box.add_child(view._offline_note)


func _build_button_row() -> HBoxContainer:
		var row := HBoxContainer.new()
		row.name = "ButtonRow"
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", 8)
		var cancel := Button.new()
		cancel.text = "Cancel"
		cancel.pressed.connect(view._cancel)
		row.add_child(cancel)
		view._start_button = Button.new()
		view._start_button.text = "Start Duel"
		view._start_button.pressed.connect(view._on_start_pressed)
		row.add_child(view._start_button)
		return row
