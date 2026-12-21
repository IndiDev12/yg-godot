# duel_anim_view.gd
#
# ROUND 38 - the EMBEDDED ANIMATION VIEW, redone per the user's spec:
#   - a STANDALONE little 3D scene in its OWN SubViewport with a
#     TRANSPARENT background, always centered at HALF the duel pane's
#     size (it never occludes the whole main view - the duel board
#     stays fully visible around it), and completely click-through (the
#     mouse keeps reaching the 3D cards under it).
#   - SUMMON animation ("medieval drawbridge"): the card mesh starts
#     lying flat at the BOTTOM edge of the view and rotates up around
#     its bottom edge - like a drawbridge rising - until the card
#     stands face-up; then it holds and fades.
#   - EFFECT ACTIVATION: the card is face-up from the start with NO
#     physical movement of the mesh - instead a SHOCKWAVE ECHO GLOW: two
#     additive, expanding copies of the card texture pulse out of the
#     card (the glowing texture echoes) plus a brightness flash.
#   - the card art is requested BEFORE the animation starts (the
#     loader's cache answers instantly or queues; if the art is
#     missing the COVER texture is the fallback - never a blank card),
#     and a late-arriving art swaps in mid-animation.
#
# The duel scene owns one instance over the 3D pane; it is the ONLY
# animation surface besides the draw / card-move flights (the user's
# round-38 no-extra-tweens rule).
class_name DuelAnimView
extends Control

const CARD_W := 0.63
const CARD_H := 0.91

var _container: SubViewportContainer
var _vp: SubViewport
var _camera: Camera3D
var _hinge: Node3D
var _card: Node3D
var _front: MeshInstance3D
var _back: MeshInstance3D
var _echo_a: MeshInstance3D
var _echo_b: MeshInstance3D
var _tween: Tween = null
## The code currently playing (late texture swaps key on it).
var _code := 0
## ROUND 53: when the current animation started + its total length
## (seconds) - the resolve-move gate (event_players._play_move_event)
## asks remaining_time() so a spell/trap only LEAVES THE FIELD for the
## grave / banished pile after the effect's animation finished.
var _anim_t0 := 0
var _anim_len := 0.0
## ROUND 66: the animation director (the sequence barrier joins the
## ECHO channel, so the next event can never start while the embedded
## summon / activation animation is still on screen - the old design
## left this tween invisible to the barrier). Lazily resolved through
## the owning scene's view.
var dir: DuelTweenDirector = null

## R73 - P5: THE ONE SPEED VALUE's DURATION factor for the embedded
## animations too (1.0 = Normal). The old design never scaled these
## ("the anim view never speeds up") and each echo froze the board
## 1.3-1.5 s in REAL time, several times per turn - the r71 probe's
## biggest dead span. The scene pushes it on every settings change.
var speed_scale := 1.0


func _ready() -> void:
				mouse_filter = Control.MOUSE_FILTER_IGNORE
				_build()
				if not CardThumbnailLoader.thumbnail_loaded.is_connected(_on_face_loaded):
								CardThumbnailLoader.thumbnail_loaded.connect(_on_face_loaded)


## The little world: camera + the drawbridge card + the echo quads. NO
## environment (the SubViewport's TRANSPARENT background composites
## straight over the duel view).
func _build() -> void:
				_container = SubViewportContainer.new()
				_container.stretch = true
				_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				add_child(_container)

				_vp = SubViewport.new()
				_vp.transparent_bg = true
				_vp.own_world_3d = true
				_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
				_container.add_child(_vp)

				_camera = Camera3D.new()
				_camera.fov = 35.0
				# ROUND 43: the mesh sits FARTHER from the camera (z 3.5, up from
				# 2.95) - the rising drawbridge AND the echo glow stay well
				# inside the embedded frame at every pane size (the user's "make
				# the 3d mesh of the embedded viewport farther from view")
				_camera.position = Vector3(0.0, 0.0, 3.5)
				_camera.near = 0.05
				_camera.far = 20.0
				_vp.add_child(_camera)

				# the drawbridge: the hinge sits at the card's BOTTOM edge
				_hinge = Node3D.new()
				_hinge.name = "Hinge"
				_hinge.position = Vector3(0.0, -CARD_H * 0.5 - 0.06, 0.0)
				_vp.add_child(_hinge)
				_card = Node3D.new()
				_card.name = "Card"
				_card.position = Vector3(0.0, CARD_H * 0.5, 0.0)
				_hinge.add_child(_card)

				_front = _make_quad(CARD_W, CARD_H, 1, 0.008)
				_front.material_override = _make_mat(null, false, 3)
				_card.add_child(_front)
				_back = _make_quad(CARD_W, CARD_H, -1, -0.008)
				_back.material_override = _make_mat(null, false, 2)
				_card.add_child(_back)

				# the shockwave echo quads (additive copies of the card texture)
				_echo_a = _make_quad(CARD_W * 1.02, CARD_H * 1.02, 1, -0.03)
				_echo_a.material_override = _make_mat(null, true, 1)
				_card.add_child(_echo_a)
				_echo_b = _make_quad(CARD_W * 1.02, CARD_H * 1.02, 1, -0.035)
				_echo_b.material_override = _make_mat(null, true, 1)
				_card.add_child(_echo_b)
				_hide_all()


func _make_quad(w: float, h: float, normal_dir: int, z: float) -> MeshInstance3D:
				var quad := MeshInstance3D.new()
				quad.mesh = DuelCardView.make_quad(w, h, normal_dir)
				quad.position = Vector3(0.0, 0.0, z)
				return quad


func _make_mat(texture: Texture2D, additive: bool, priority: int) -> StandardMaterial3D:
				var mat := StandardMaterial3D.new()
				mat.albedo_texture = texture
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color = Color(1, 1, 1, 0)
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				mat.no_depth_test = true
				if additive:
								mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				# render order lives on the MATERIAL in Godot 4 (MeshInstance3D
				# has no render_priority - assigning it on the node is a script
				# error that aborts the whole _ready chain); front 3 > back 2 >
				# echoes 1, so the card faces draw over the glow copies
				mat.render_priority = priority
				return mat


## Sizes + centers the view over the pane. ROUND 43: TALLER STILL (75%
## of the pane's height, up from 66%; the top edge rides higher too) so
## the rising drawbridge card never clips - together with the farther
## camera (z 3.5) and the narrower echo domain (1.12) the whole animation
## stays inside the embedded frame (the user's "we may make the
## embedded viewport has more hight, and make domain of shaders less
## wide"). The duel scene calls this on every pane resize.
func fit(pane_size: Vector2) -> void:
				var half := Vector2(pane_size.x * 0.5, pane_size.y * 0.75)
				size = half
				position = Vector2(pane_size.x * 0.25, pane_size.y * 0.12)


func _hide_all() -> void:
				_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
				_hinge.rotation = Vector3.ZERO
				_card.scale = Vector3.ONE
				for m in [_front, _back, _echo_a, _echo_b]:
								var mat := (m as MeshInstance3D).material_override as StandardMaterial3D
								if mat != null:
												mat.albedo_color = Color(1, 1, 1, 0)
				_echo_a.scale = Vector3.ONE
				_echo_b.scale = Vector3.ONE


## A late-arriving art lands on the playing card face (the anim started
## on the cover fallback).
func _on_face_loaded(code: int, texture: Texture2D) -> void:
				if texture == null or texture == CardThumbnailLoader.DEFAULT_TEXTURE:
								return
				if code != _code:
								return
				var fm := _front.material_override as StandardMaterial3D
				if fm != null and fm.albedo_color.a > 0.01:
								fm.albedo_texture = texture
				var ea := _echo_a.material_override as StandardMaterial3D
				var eb := _echo_b.material_override as StandardMaterial3D
				if ea != null:
								ea.albedo_texture = texture
				if eb != null:
								eb.albedo_texture = texture


## The art (cover fallback) for the card about to animate - requested
## BEFORE the animation starts (round 38: no blank-card transitions).
func _art(code: int) -> Texture2D:
				return CardThumbnailLoader.get_texture_small_blocking(code)


# ============================================================
# THE TWO ANIMATIONS
# ============================================================

## SUMMON - the drawbridge: the mesh starts lying flat at the bottom
## edge of the view and rotates up around its bottom edge (a medieval
## drawbridge rising) until the card stands face-up; hold, then fade.
func play_summon(code: int) -> void:
				_start(code)
				# R73 P5: the whole span scales by the ONE speed value
				_anim_len = _scaled(1.3)   # rise 0.5 + hold 0.5 + fade 0.3
				AudioManager.play_anim("summon")
				_hinge.rotation.x = -PI * 0.5  # flat at the bottom edge
				var fm := _front.material_override as StandardMaterial3D
				var bm := _back.material_override as StandardMaterial3D
				var ea := _echo_a.material_override as StandardMaterial3D
				var eb := _echo_b.material_override as StandardMaterial3D
				ea.albedo_color = Color(1, 1, 1, 0)
				eb.albedo_color = Color(1, 1, 1, 0)
				# start on the cover, settle face-up (the flip reads as the
				# drawbridge's own turn)
				fm.albedo_texture = _art(code)
				bm.albedo_texture = CardThumbnailLoader.DEFAULT_TEXTURE
				bm.albedo_color = Color(1, 1, 1, 1)
				fm.albedo_color = Color(1, 1, 1, 0)
				_tween = create_tween()
				# 1) the drawbridge rises (the card rotates up around its bottom
				#    edge) while the front face fades in (R73 P5: every span scales)
				_tween.set_parallel(true)
				_tween.tween_property(_hinge, "rotation:x", 0.0, _scaled(0.5)) \
												.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				_tween.tween_property(fm, "albedo_color:a", 1.0, _scaled(0.2)).set_delay(_scaled(0.22))
				_tween.tween_property(bm, "albedo_color:a", 0.0, _scaled(0.2)).set_delay(_scaled(0.30))
				# 2) hold the face-up card
				_tween.chain().tween_interval(_scaled(0.5))
				# 3) fade out
				_tween.chain().tween_property(fm, "albedo_color:a", 0.0, _scaled(0.3))
				_tween.chain().tween_callback(func() -> void:
								_hide_all()
				)
				_register_echo()


## EFFECT ACTIVATION - the card is face-up standing with NO physical
## mesh movement; instead the SHOCKWAVE ECHO GLOW: two additive copies
## of the card texture expand out of it (the glowing texture echoes),
## staggered, plus a brightness flash on the card itself.
func play_activate(code: int) -> void:
				_start(code)
				# R73 P5: the whole span scales by the ONE speed value
				_anim_len = _scaled(1.46)   # echoes 0.71 + hold 0.45 + fade 0.3
				AudioManager.play_anim("activate")
				var fm := _front.material_override as StandardMaterial3D
				var bm := _back.material_override as StandardMaterial3D
				var ea := _echo_a.material_override as StandardMaterial3D
				var eb := _echo_b.material_override as StandardMaterial3D
				var art := _art(code)
				fm.albedo_texture = art
				ea.albedo_texture = art
				eb.albedo_texture = art
				bm.albedo_texture = CardThumbnailLoader.DEFAULT_TEXTURE
				fm.albedo_color = Color(1.55, 1.55, 1.55, 0)  # the brightness flash
				bm.albedo_color = Color(1, 1, 1, 0)
				ea.albedo_color = Color(1, 1, 1, 0.9)
				eb.albedo_color = Color(1, 1, 1, 0.9)
				_echo_a.scale = Vector3.ONE * 0.98
				_echo_b.scale = Vector3.ONE * 0.98
				_tween = create_tween()
				_tween.set_parallel(true)
				# the brightness flash settles into the plain white modulate while
				# the card fades in (R73 P5: every span scales)
				_tween.tween_property(fm, "albedo_color", Color(1, 1, 1, 1.0), _scaled(0.3))
				# the two shockwave echoes: expanding, additive, fading
				# (ROUND 43: NARROWER domains - the echo stops well inside the
				# viewport, no edge clipping; 1.12, down from 1.22)
				_tween.tween_property(_echo_a, "scale", Vector3.ONE * 1.12, _scaled(0.55)) \
												.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				_tween.tween_property(ea, "albedo_color:a", 0.0, _scaled(0.55)) \
												.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				_tween.tween_property(_echo_b, "scale", Vector3.ONE * 1.12, _scaled(0.55)) \
												.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT) \
												.set_delay(_scaled(0.16))
				_tween.tween_property(eb, "albedo_color:a", 0.0, _scaled(0.55)) \
												.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN) \
												.set_delay(_scaled(0.16))
				# hold, then fade
				_tween.chain().tween_interval(_scaled(0.45))
				_tween.chain().tween_property(fm, "albedo_color:a", 0.0, _scaled(0.3))
				_tween.chain().tween_callback(func() -> void:
								_hide_all()
				)
				_register_echo()


func _start(code: int) -> void:
				# ROUND 66: resolve the previous claim first (its snap hides
				# the old animation) so one embedded animation runs at a time
				var d0 := _dir()
				if d0 != null:
								d0.kill_key(self, &"main")
				if _tween != null and _tween.is_valid():
								_tween.kill()
				_code = code
				_hide_all()
				_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				_anim_t0 = Time.get_ticks_msec()


## ROUND 66: the lazy director lookup - the anim view lives under the
## scene's HUD pane, so the climb looks for the scene and reads its
## view's registry.
func _dir() -> DuelTweenDirector:
				if dir != null and is_instance_valid(dir):
								return dir
				var node := get_parent()
				while node != null:
								var sc := node as DuelScene
								if sc != null and sc.view != null and is_instance_valid(sc.view) \
												and sc.view.anim != null and is_instance_valid(sc.view.anim):
												dir = sc.view.anim
												return dir
								node = node.get_parent()
				return null


## ROUND 66: tracks the embedded animation in the ECHO channel (the
## sequence barrier waits it out; the skip pass hides it at once). The
## (self, "main") claim means a new animation cleanly replaces a
## still-running one.
func _register_echo() -> void:
				var d := _dir()
				if d == null or not is_instance_valid(d):
								return
				var self_ref := self
				var hide := func() -> void:
								if is_instance_valid(self_ref):
												self_ref._hide_all()
				d.track(_tween, DuelTweenDirector.CH_ECHO, self, hide, &"main")


func is_playing() -> bool:
				return _tween != null and _tween.is_valid()


## R73 - P5: one span scaled by the ONE speed value (a 16 ms floor
## keeps the tween machinery happy at extreme speeds).
func _scaled(seconds: float) -> float:
				return maxf(seconds * speed_scale, 0.016)


## ROUND 53: how many seconds of the current animation still have to
## play (0 when none is running) - the resolve-move gate asks this so a
## spell / trap leaving the field waits out the effect animation.
func remaining_time() -> float:
				if not is_playing():
								return 0.0
				return maxf(0.0, _anim_len - float(Time.get_ticks_msec() - _anim_t0) * 0.001)
