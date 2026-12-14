# duel_contextual_menu.gd
# TAG FORCE inspired contextual card menu: clicking a 3D card (or a
# pile) opens a compact command list NEXT TO THE CARD'S POSITION in the
# view (position supplied by the scene, projected from the card's world
# position). The available commands come from the duel state + the
# current prompt (what the engine currently allows), built by the
# DuelScene; this class only renders and reports the pick.
#
# Layout: a dark rounded panel with a gold header (the card / pile
# name), a separator and the action rows. It flips to the LEFT of the
# card when the card sits in the right half of the pane, and clamps
# itself fully inside the pane.
class_name DuelContextualMenu
extends PanelContainer

signal action_chosen(action_id: String, card)
signal dismissed

const MIN_WIDTH := 216.0

var _title: Label
var _buttons: VBoxContainer
var _card = null


func _ready() -> void:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.09, 0.10, 0.12, 0.97)
		style.border_color = Color(0.62, 0.52, 0.24, 0.9)
		style.set_border_width_all(1)
		style.set_corner_radius_all(6)
		style.set_content_margin_all(4)
		add_theme_stylebox_override("panel", style)
		custom_minimum_size = Vector2(MIN_WIDTH, 0)

		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 3)
		add_child(box)

		_title = Label.new()
		_title.add_theme_font_size_override("font_size", 14)
		_title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
		_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_title)

		var sep := HSeparator.new()
		sep.add_theme_constant_override("separation", 4)
		box.add_child(sep)

		_buttons = VBoxContainer.new()
		_buttons.add_theme_constant_override("separation", 2)
		box.add_child(_buttons)

		visible = false
		z_index = 100
		mouse_filter = Control.MOUSE_FILTER_STOP
		# unbuffered clicks INSIDE the menu must not close it
		gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed:
						accept_event()
		)


## actions: [{id: String, label: String, disabled: bool}]
## `card` is whatever the scene associates with the menu (usually the
## DuelCardView or a pile descriptor). `title` heads the panel.
func open(card, actions: Array, screen_pos: Vector2, title := "") -> void:
		_card = card
		_title.text = title if title != "" else "Actions"
		for child in _buttons.get_children():
				_buttons.remove_child(child)
				child.queue_free()
		var _any_enabled := false
		for action in actions:
				var btn := _make_action_button(action)
				if not btn.disabled:
						_any_enabled = true
				_buttons.add_child(btn)
		if actions.is_empty():
				var none := Label.new()
				none.text = "No actions right now"
				none.add_theme_font_size_override("font_size", 12)
				none.modulate = Color(1, 1, 1, 0.55)
				none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				_buttons.add_child(none)
		visible = true
		# popup_appear: quick fade-in (reference screen_vfx "popup_appear")
		modulate = Color(1, 1, 1, 0)
		var fade := create_tween()
		fade.tween_property(self, "modulate:a", 1.0, 0.1)
		# position next to the card (needs the laid-out size), clamped
		# inside the pane and flipped when the card is on the right side
		await get_tree().process_frame
		if not visible:
				return
		var pane := get_parent_control()
		if pane == null:
				return
		var pane_size := pane.size
		var menu_size := size
		var flip := screen_pos.x > pane_size.x * 0.55
		var x := clampf(
						(screen_pos.x - menu_size.x - 14.0) if flip else (screen_pos.x + 14.0),
						4.0, maxf(4.0, pane_size.x - menu_size.x - 4.0))
		var y := clampf(screen_pos.y - menu_size.y * 0.35,
						4.0, maxf(4.0, pane_size.y - menu_size.y - 4.0))
		position = Vector2(x, y)


func _make_action_button(action: Dictionary) -> Button:
		var btn := Button.new()
		btn.text = str(action.get("label", "?"))
		btn.disabled = bool(action.get("disabled", false))
		btn.tooltip_text = str(action.get("tooltip", ""))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(MIN_WIDTH - 18.0, 30.0)
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color(0.14, 0.15, 0.18, 0.85)
		normal.set_corner_radius_all(4)
		var hover := StyleBoxFlat.new()
		hover.bg_color = Color(0.34, 0.29, 0.13, 0.95)
		hover.set_corner_radius_all(4)
		var pressed := StyleBoxFlat.new()
		pressed.bg_color = Color(0.5, 0.42, 0.18, 1.0)
		pressed.set_corner_radius_all(4)
		var disabled_sb := StyleBoxFlat.new()
		disabled_sb.bg_color = Color(0.11, 0.12, 0.13, 0.6)
		disabled_sb.set_corner_radius_all(4)
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", pressed)
		btn.add_theme_stylebox_override("disabled", disabled_sb)
		btn.add_theme_color_override("font_color", Color(0.93, 0.93, 0.9))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.8))
		btn.add_theme_color_override("font_disabled_color", Color(0.5, 0.5, 0.5))
		btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.8))
		btn.add_theme_font_size_override("font_size", 13)
		var action_id := str(action.get("id", ""))
		btn.pressed.connect(func() -> void:
				action_chosen.emit(action_id, _card)
				_close()
		)
		return btn


func _close() -> void:
		visible = false
		dismissed.emit()


func _unhandled_input(event: InputEvent) -> void:
		if visible and event is InputEventMouseButton and event.pressed:
				_close()
				get_viewport().set_input_as_handled()


func is_open() -> bool:
		return visible
