# duel_banner_vfx.gd
# The screen VFX banners of the reference project (screen_vfx player +
# RTL_turns_vfx / RTL_phases_vfx labels):
#   - TURN banner ("YOUR TURN" / "OPPONENT'S TURN"): big centered label,
#     color flashes between the reference blue and red, slides slightly,
#     fades in and out (~1.8 s) - the "turn_change" animation
#   - PHASE banner ("DRAW PHASE" / "MAIN PHASE" ...): centered label that
#     zooms in (font shrinks 90 -> 56) with letter-spacing settling, fades
#     in and out (~1.0 s) - the "phase_change" animation
# Pure 2D HUD overlay (popups + card info panels stay 2D UI per spec).
class_name DuelBannerVfx
extends Control

const TURN_COLOR := Color(0.25, 0.68, 1.0)
const TURN_FLASH := Color(1.0, 0.25, 0.25)
const TURN_OUTLINE := Color(0.0, 0.215, 1.0)
const HOLD_TURN := 1.25
const HOLD_PHASE := 0.55

var _turn_label: Label
var _phase_label: Label
var _turn_tween: Tween = null
var _phase_tween: Tween = null

## R73 - P5: the ONE speed value's DURATION factor for the banners
## too (1.0 = Normal); pushed by the duel scene on every settings
## change.
var speed_scale := 1.0

## R73 - P5: one span scaled (16 ms floor at extreme speeds).
func _scaled(seconds: float) -> float:
		return maxf(seconds * speed_scale, 0.016)


func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		_turn_label = _make_label(44, TURN_COLOR, TURN_OUTLINE)
		_turn_label.offset_top -= 30.0
		_turn_label.text = "YOUR TURN"
		add_child(_turn_label)

		_phase_label = _make_label(34, Color(1.0, 0.93, 0.55), Color(0.35, 0.3, 0.1))
		_phase_label.offset_top -= 70.0
		_phase_label.text = ""
		add_child(_phase_label)


func _make_label(target_size: int, color: Color, outline: Color) -> Label:
		var label := Label.new()
		label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", target_size)
		label.add_theme_color_override("font_color", color)
		label.add_theme_color_override("font_outline_color", outline)
		label.add_theme_constant_override("outline_size", 10)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.visible = false
		label.z_index = 40
		return label


## "YOUR TURN" / "OPPONENT'S TURN" / custom text banner (turn_change).
func show_turn(text: String) -> void:
		_play_turn(text)


func show_turn_for(is_local: bool, banner_name: String) -> void:
		if is_local:
				_play_turn("YOUR TURN")
		else:
				_play_turn("%s'S TURN" % banner_name.to_upper())


## Phase name banner (phase_change) - "DRAW PHASE", "MAIN PHASE", ...
func show_phase(phase_name: String) -> void:
		if _phase_tween != null and _phase_tween.is_valid():
				_phase_tween.kill()
		_phase_label.visible = true
		_phase_label.text = phase_name
		_phase_label.modulate = Color(1, 1, 1, 0)
		_phase_label.add_theme_font_size_override("font_size", 62)
		_phase_tween = create_tween()
		# zoom in: big font settles smaller while fading in (the reference
		# animation shrinks 90 -> 60 with the letter spacing collapsing)
		_phase_tween.set_parallel(true)
		_phase_tween.tween_property(_phase_label, "modulate:a", 1.0, _scaled(0.22)) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		var shrink := func(v: float) -> void:
				_phase_label.add_theme_font_size_override("font_size", int(round(v)))
		_phase_tween.tween_method(shrink, 62.0, 30.0, _scaled(0.4)) \
						.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_phase_tween.tween_interval(_scaled(0.22 + HOLD_PHASE))
		_phase_tween.chain().tween_property(_phase_label, "modulate:a", 0.0, _scaled(0.26)) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_phase_tween.chain().tween_callback(func() -> void:
				_phase_label.visible = false
				_phase_tween = null
		)


func _play_turn(text: String) -> void:
		if _turn_tween != null and _turn_tween.is_valid():
				_turn_tween.kill()
		_turn_label.visible = true
		_turn_label.text = text
		_turn_label.modulate = Color(1, 1, 1, 0)
		_turn_label.add_theme_color_override("font_color", TURN_COLOR)
		_turn_label.add_theme_color_override("font_outline_color", TURN_OUTLINE)
		_turn_tween = create_tween()
		# fade in ...
		_turn_tween.tween_property(_turn_label, "modulate:a", 1.0, _scaled(0.28)) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		# ... flash the font color blue <-> red through the hold ...
		var flash := func(on: float) -> void:
				var color := TURN_FLASH if on > 0.5 else TURN_COLOR
				_turn_label.add_theme_color_override("font_color", color)
				_turn_label.add_theme_color_override("font_outline_color",
										Color(1, 0, 0, 1) if on > 0.5 else TURN_OUTLINE)
		_turn_tween.tween_method(flash, 0.0, 1.0, _scaled(HOLD_TURN))
		# ... slide a touch and fade out
		_turn_tween.tween_property(_turn_label, "modulate:a", 0.0, _scaled(0.3)) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_turn_tween.tween_callback(func() -> void:
				_turn_label.visible = false
				_turn_tween = null
		)
