# duel_card_action_panel.gd
# The contextual card action box (the reference "hover_on" style).
#
# ROUND 44 - the user's rules:
#   - ONE style for EVERY card (hand + field / pile tops alike): the box
#     follows the HOVER - it appears TOP-CENTERED over the hovered card
#     (horizontally centered on it, floating just above its top edge) and
#     leaves with the hover (a grace keeps it open while the pointer
#     travels INTO the box to click an action). Its visibility is NEVER
#     click-toggled anymore ("in hand cards and field options box, in
#     any options box in general, should not visibility toggled by
#     click").
#   - NO card thumbnail at all ("should not have card thumbnail at
#     all") - the box is the action ICON row only, so its height is
#     FIXED (the old framed art + name made the box grow taller
#     sometimes, "looks like dimensions of card thumbnail still there").
#   - the icons: the dedicated position / action icons (summon / sp /
#     set / def-set / reposition / activate / attack), tooltips carry
#     the action names.
class_name DuelCardActionPanel
extends PanelContainer

signal action_chosen(action_id: String, card: DuelCardView)
signal dismissed

const ICON_SIZE := 42

const ICONS := {
        "summon": preload("res://assets/themes/default/textures/duel_vfx/s.png"),
        "summon_hover": preload("res://assets/themes/default/textures/duel_vfx/s_hover.png"),
        "summon_pressed": preload("res://assets/themes/default/textures/duel_vfx/s_pressed.png"),
        "spsummon": preload("res://assets/themes/default/textures/duel_vfx/sp.png"),
        "spsummon_hover": preload("res://assets/themes/default/textures/duel_vfx/sp_hover.png"),
        "spsummon_pressed": preload("res://assets/themes/default/textures/duel_vfx/sp_pressed.png"),
        "activate": preload("res://assets/themes/default/textures/duel_vfx/activate.png"),
        "activate_hover": preload("res://assets/themes/default/textures/duel_vfx/activate_hover.png"),
        "activate_pressed": preload("res://assets/themes/default/textures/duel_vfx/activate_pressed.png"),
        "set": preload("res://assets/themes/default/textures/duel_vfx/set.png"),
        "set_hover": preload("res://assets/themes/default/textures/duel_vfx/set_hover.png"),
        "set_pressed": preload("res://assets/themes/default/textures/duel_vfx/set_pressed.png"),
        "defset": preload("res://assets/themes/default/textures/duel_vfx/def_set.png"),
        "defset_hover": preload("res://assets/themes/default/textures/duel_vfx/def_set_hover.png"),
        "defset_pressed": preload("res://assets/themes/default/textures/duel_vfx/def_set_pressed.png"),
        "repos": preload("res://assets/themes/default/textures/game_icons/flip_summon.png"),
        "attack": preload("res://assets/themes/default/textures/duel_vfx/atk_icon.png"),
}

var _options: HBoxContainer
var _card: DuelCardView = null
var _pane: Control = null


func _ready() -> void:
        visible = false
        z_index = 60
        mouse_filter = Control.MOUSE_FILTER_STOP

        # ROUND 45: a HARD fixed height - the icon row plus the panel
        # chrome and nothing else; the box can never grow taller
        # (the user's "should fixed hight where currently sometimes
        # become highter")
        custom_minimum_size = Vector2(ICON_SIZE + 18.0, ICON_SIZE + 16.0)
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.04, 0.045, 0.06, 0.88)
        style.set_corner_radius_all(6)
        style.set_border_width_all(1)
        style.border_color = Color(1.0, 0.82, 0.35, 0.55)
        add_theme_stylebox_override("panel", style)

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", 8)
        margin.add_theme_constant_override("margin_top", 6)
        margin.add_theme_constant_override("margin_right", 8)
        margin.add_theme_constant_override("margin_bottom", 6)
        add_child(margin)
        var box := VBoxContainer.new()
        box.add_theme_constant_override("separation", 6)
        margin.add_child(box)

        # the box IS the icon row (fixed height, no card thumbnail)
        _options = HBoxContainer.new()
        _options.add_theme_constant_override("separation", 8)
        _options.alignment = BoxContainer.ALIGNMENT_CENTER
        box.add_child(_options)

        gui_input.connect(func(event: InputEvent) -> void:
                if event is InputEventMouseButton and event.pressed:
                        accept_event()
        )


## actions: [{id: String, label: String, icon: String, icon_hover: String,
## icon_pressed: String, tooltip: String}]. The box anchors TOP-CENTER
## over the card's screen point (its top-center pane point) and follows
## the hover (see the duel scene's _open_action_box / grace close).
func open(card: DuelCardView, actions: Array, screen_pos: Vector2) -> void:
        _card = card
        for child in _options.get_children():
                child.queue_free()
        for action in actions:
                var btn := TextureButton.new()
                btn.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
                var normal: Texture2D = ICONS.get(str(action.get("icon", "")), null)
                if normal == null:
                        normal = ICONS.get(str(action.get("icon_hover", "")), null)
                if normal == null:
                        continue  # unknown icon: the action is not offered
                btn.texture_normal = normal
                btn.texture_hover = ICONS.get(str(action.get("icon_hover", "")), btn.texture_normal)
                btn.texture_pressed = ICONS.get(str(action.get("icon_pressed", "")), btn.texture_normal)
                btn.ignore_texture_size = true
                btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
                btn.tooltip_text = str(action.get("tooltip", action.get("label", "")))
                var action_id := str(action.get("id", ""))
                btn.pressed.connect(func() -> void:
                        action_chosen.emit(action_id, _card)
                        _close()
                )
                _options.add_child(btn)
        visible = true
        # no pop animation (the user's no-extra-tweens rule) - the box
        # just appears
        modulate = Color(1, 1, 1, 1)
        _pane = get_parent_control()
        await get_tree().process_frame
        if not visible:
                return
        _position_over(screen_pos)


func action_get_name(code: int, _show_face: bool) -> String:
        # kept for external callers; the box renders no name anymore
        var data := CardDatabase.get_card(code)
        if data.is_empty():
                return "Card %d" % code
        return str(data.get("name", "Card %d" % code))


## The box anchors TOP-CENTER over the card's screen point -
## horizontally centered on it, floating just above it, clamped inside
## the pane.
func _position_over(screen_pos: Vector2) -> void:
        if _pane == null:
                return
        var pane_size := _pane.size
        var menu_size := size
        var pos := Vector2(
                        screen_pos.x - menu_size.x * 0.5,
                        screen_pos.y - menu_size.y - 6.0
        )
        pos.x = clampf(pos.x, 4.0, maxf(4.0, pane_size.x - menu_size.x - 4.0))
        pos.y = clampf(pos.y, 4.0, maxf(4.0, pane_size.y - menu_size.y - 4.0))
        position = pos


func _close() -> void:
        visible = false
        dismissed.emit()


func close() -> void:
        _close()


func _unhandled_input(event: InputEvent) -> void:
        if visible and event is InputEventMouseButton and event.pressed:
                _close()
                get_viewport().set_input_as_handled()


func is_open() -> bool:
        return visible
