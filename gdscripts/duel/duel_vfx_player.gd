# duel_vfx_player.gd
# Reusable VFX playback for duel events (summon / activate / destroy /
# negate / attack).
#
# Two sources, in priority order (project spec "Duel VFX assets"):
#  1. CUSTOM scenes: res://scenes/duel/vfx/custom/<event>.tscn or
#     user://vfx/custom/<event>.tscn - any PackedScene with a Node3D
#     root (auto-freed after 2.5 s; if its script defines play(), it is
#     called with the card position)
#  2. BUILT-IN: a simple colored plane above the card, opacity-animated
#
# Users can add their own VFX by dropping a scene file NAMED AFTER THE
# EVENT into the custom folder - no code changes needed.
class_name DuelVfxPlayer
extends Node3D

## Event -> built-in plane color.
const EVENT_COLORS := {
		&"summon": Color(1.0, 0.84, 0.25),
		&"activate": Color(0.72, 0.35, 0.95),
		&"destroy": Color(0.95, 0.25, 0.2),
		&"negate": Color(0.95, 0.95, 1.0),
		&"attack": Color(1.0, 0.55, 0.15),
}

const CUSTOM_ROOTS := ["res://scenes/duel/vfx/custom", "user://vfx/custom"]
const CUSTOM_LIFETIME := 2.5

## Currently loaded custom scenes: StringName event -> PackedScene.
var _custom_cache := {}


func _ready() -> void:
		_load_customs()


func _load_customs() -> void:
		_custom_cache.clear()
		for event in EVENT_COLORS:
				var scene := _find_custom_scene(String(event))
				if scene != null:
						_custom_cache[event] = scene


func _find_custom_scene(event: String) -> PackedScene:
		for root in CUSTOM_ROOTS:
				var path := "%s/%s.tscn" % [root, event]
				if ResourceLoader.exists(path):
						var packed := load(path) as PackedScene
						if packed != null:
								return packed
		return null


## Rescans the custom folders (call after dropping new scenes in).
func refresh_customs() -> void:
		_load_customs()


## ROUND 66: the lazy animation-director lookup - the vfx player hangs
## off the view's fx root, so the climb finds the view's registry; a
## bare player runs untracked exactly as before.
func _dir() -> DuelTweenDirector:
		var node := get_parent()
		while node != null:
				var dv := node as DuelView3D
				if dv != null and dv.anim != null and is_instance_valid(dv.anim):
						return dv.anim
				node = node.get_parent()
		return null


## Plays the event VFX at a card's world position.
func play_on_card(event: StringName, world_pos: Vector3, world_rot := Vector3.ZERO) -> void:
		if _custom_cache.has(event):
				_play_custom(_custom_cache[event], world_pos)
		else:
				play_builtin(event, world_pos, world_rot)


func _play_custom(packed: PackedScene, world_pos: Vector3) -> void:
		var inst := packed.instantiate() as Node3D
		if inst == null:
				return
		add_child(inst)
		inst.global_position = world_pos + Vector3(0, 0.5, 0)
		if inst.has_method("play"):
				inst.call("play")
		# ROUND 66: a MANAGED lifetime delay (channel fx) - the skip pass
		# frees the scene instantly instead of leaving it behind
		var inst_ref := inst
		var free_inst := func() -> void:
				if is_instance_valid(inst_ref):
						inst_ref.queue_free()
		var dir := _dir()
		if dir != null:
				dir.delay(CUSTOM_LIFETIME, DuelTweenDirector.CH_FX, free_inst)
		else:
				var timer := get_tree().create_timer(CUSTOM_LIFETIME)
				timer.timeout.connect(free_inst)


## Built-in VFX: a colored plane rising above the card while it fades
## out (simple, opacity-animated, exactly as the spec asks for now).
func play_builtin(event: StringName, world_pos: Vector3, _world_rot := Vector3.ZERO) -> void:
		var color: Color = EVENT_COLORS.get(event, Color.WHITE)
		var quad := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(0.85, 1.2)
		plane.orientation = PlaneMesh.FACE_Z
		quad.mesh = plane
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(color.r, color.g, color.b, 0.0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.no_depth_test = true
		quad.material_override = mat
		add_child(quad)
		# stand the plane up over the card, billboarded toward the camera
		quad.global_position = world_pos + Vector3(0, 0.55, 0)
		quad.look_at(get_viewport().get_camera_3d().global_position, Vector3.UP)
		var tween := quad.create_tween().set_parallel(true)
		tween.tween_property(mat, "albedo_color:a", 0.85, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(mat, "albedo_color:a", 0.0, 0.5).set_delay(0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(quad, "global_position", world_pos + Vector3(0, 1.5, 0), 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		# ROUND 66: the quad rides the fx channel (the skip pass can free it)
		var quad_ref := quad
		var free_quad := func() -> void:
				if is_instance_valid(quad_ref):
						quad_ref.queue_free()
		var fdir := _dir()
		if fdir != null:
				fdir.track(tween, DuelTweenDirector.CH_FX, quad, free_quad)
		tween.chain().tween_callback(quad.queue_free)
