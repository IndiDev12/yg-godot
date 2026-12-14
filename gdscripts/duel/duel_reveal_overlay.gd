# duel_reveal_overlay.gd
# The (YU-GI-OH! TAG FORCE inspired) card reveal animation embedded in
# the CENTER of the 3D view: a big semi-transparent card mesh that
# starts on the card cover texture, flips over to the actual card art
# (same texture source as the deck editor) and fades away.
#
# Used for summons / activations / negations: the view hosts it in the
# reveal anchor in front of the camera, so it never leaves the center
# of the duel view section regardless of pane size.
class_name DuelRevealOverlay
extends Node3D

## Reveal scale (the card mesh is the standard card size * this).
const SCALE := 2.6
const SHOW_TIME := 0.18
const HOLD_TIME := 1.0
const FADE_TIME := 0.3

var _card: Node3D = null
var _front: MeshInstance3D = null
var _back: MeshInstance3D = null
var _tween: Tween = null
var _tint: MeshInstance3D = null
## The code whose art is being revealed (async face swap).
var _reveal_code := 0

## Event kind -> accent glow color behind the card.
const KIND_COLORS := {
		&"summon": Color(1.0, 0.8, 0.2),
		&"activate": Color(0.72, 0.35, 0.95),
		&"negate": Color(0.95, 0.95, 1.0),
		&"flip": Color(1.0, 0.65, 0.3),
		&"attack": Color(1.0, 0.5, 0.15),
}


func _ready() -> void:
		visible = false
		_build()
		# when the big art finishes loading (async), land it on the
		# reveal - the flip animation buys the loading time
		if not CardThumbnailLoader.thumbnail_loaded.is_connected(_on_face_loaded):
				CardThumbnailLoader.thumbnail_loaded.connect(_on_face_loaded)


func _build() -> void:
		_card = Node3D.new()
		_card.name = "BigCard"
		add_child(_card)

		var w := DuelCardView.CARD_W * 0.5
		var h := DuelCardView.CARD_H * 0.5
		_front = MeshInstance3D.new()
		_front.mesh = DuelCardView.make_quad(w, h, 1)
		_front.position = Vector3(0, 0, 0.008)
		_front.material_override = _make_mat(null)
		_card.add_child(_front)

		_back = MeshInstance3D.new()
		_back.mesh = DuelCardView.make_quad(w, h, -1)
		_back.position = Vector3(0, 0, -0.008)
		_back.material_override = _make_mat(null)
		_card.add_child(_back)

		# accent glow quad behind the card (kind colored)
		_tint = MeshInstance3D.new()
		_tint.mesh = DuelCardView.make_quad(w + 0.06, h + 0.06, 1)
		_tint.position = Vector3(0, 0, -0.012)
		var tint_mat := _make_mat(null)
		tint_mat.albedo_color = Color(1, 1, 1, 0)
		_tint.material_override = tint_mat
		_card.add_child(_tint)

		_card.scale = Vector3.ONE * SCALE


func _make_mat(texture: Texture2D) -> StandardMaterial3D:
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = texture
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1, 1, 1, 0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.no_depth_test = true
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		return mat


## Plays the reveal for a card code. kind: "summon" / "activate" /
## "negate" / "flip" (color hint).
func _on_face_loaded(code: int, texture: Texture2D) -> void:
		if texture == null or texture == CardThumbnailLoader.DEFAULT_TEXTURE:
				return
		if code == _reveal_code and _front != null:
				var mat := _front.material_override as StandardMaterial3D
				if mat != null:
						mat.albedo_texture = texture


func show_card(code: int, kind: StringName) -> void:
		if _tween != null and _tween.is_valid():
				_tween.kill()
		_reveal_code = code
		# ROUND 45: blocking fetch - the reveal starts on the real art
		# (or the cover fallback), never on a blank card
		var face := CardThumbnailLoader.get_texture_small_blocking(code)
		var cover := CardThumbnailLoader.DEFAULT_TEXTURE
		var front_mat := _front.material_override as StandardMaterial3D
		var back_mat := _back.material_override as StandardMaterial3D
		var tint_mat := _tint.material_override as StandardMaterial3D
		front_mat.albedo_texture = face
		back_mat.albedo_texture = cover
		front_mat.albedo_color = Color(1, 1, 1, 0)
		back_mat.albedo_color = Color(1, 1, 1, 0)
		var tint_color: Color = KIND_COLORS.get(kind, Color(1, 1, 1))
		tint_mat.albedo_color = Color(tint_color.r, tint_color.g, tint_color.b, 0)

		visible = true
		# start on the COVER (project rule: reveals start face-down on the
		# card back, then flip over) and slightly smaller, settling in
		_card.rotation.y = PI
		_card.scale = Vector3.ONE * (SCALE * 0.82)

		# strictly ordered reveal script: cover fades in and settles ->
		# flip to the face -> hold -> everything fades out
		_tween = create_tween()
		# 1) cover + tint fade in, card scales up to full
		_tween.set_parallel(true)
		_tween.tween_property(back_mat, "albedo_color:a", 1.0, SHOW_TIME)
		_tween.tween_property(_card, "scale", Vector3.ONE * SCALE, 0.4) \
						.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		# 2) the flip: cover -> face (tag-force style turn over)
		_tween.chain().set_parallel(false)
		_tween.tween_property(_card, "rotation:y", 0.0, 0.34) \
						.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_property(front_mat, "albedo_color:a", 1.0, 0.08)
		_tween.parallel().tween_property(tint_mat, "albedo_color:a", 0.55, 0.5)
		# 3) hold ...
		_tween.tween_interval(HOLD_TIME)
		# 4) ... then fade everything out
		_tween.tween_property(front_mat, "albedo_color:a", 0.0, FADE_TIME)
		_tween.parallel().tween_property(back_mat, "albedo_color:a", 0.0, FADE_TIME)
		_tween.parallel().tween_property(tint_mat, "albedo_color:a", 0.0, FADE_TIME)
		_tween.chain().tween_callback(func() -> void:
				visible = false
				_card.rotation.y = PI
		)
