# vfx.gd - animation hooks from the scene (vfx / attack / battle).
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DVFX
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


# ============================================================
# ANIMATION HOOKS (from the scene on board tags)
# ============================================================
func play_vfx(event: StringName, card: DuelCardView) -> void:
				if view.vfx != null and card != null:
								view.vfx.play_on_card(event, card.global_position, card.rotation)


func show_reveal(code: int, kind: StringName) -> void:
				if view.reveal != null:
								view.reveal.show_card(code, kind)


## Attack lunge: the attacker jumps toward the target and back.
func play_attack(attacker: Dictionary, target: Dictionary) -> void:
				var atk_card := view.state.get_card(int(attacker["con"]), int(attacker["loc"]), int(attacker["seq"]))
				if atk_card == null or not view._views.has(atk_card):
								return
				var atk_view := view._views[atk_card] as DuelCardView
				var start := atk_view.position
				var aim := start
				var tgt_card := view.state.get_card(int(target["con"]), int(target["loc"]) & ~C.LOCATION_OVERLAY, int(target["seq"]))
				if tgt_card != null and view._views.has(tgt_card):
								var tv := view._views[tgt_card] as DuelCardView
								aim = start.lerp(tv.position, 0.55) + Vector3(0, 0.6, 0)
				else:
								aim = start + Vector3(0, 0.8, -1.6 if atk_card.con == 0 else 1.6)
				var tw := view.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
				tw.tween_property(atk_view, "position", aim, 0.16)
				tw.tween_interval(0.08)
				tw.tween_property(atk_view, "position", start, 0.3).set_ease(Tween.EASE_OUT)
				tw.finished.connect(func():
								if not atk_view.is_animating():
												atk_view.position = start
				)
				atk_view.set_base_y(start.y)


## Battle result flash on the cards (destroyed markers come from BATTLE).
func play_battle_result(bd_attacker: int, bd_target: int, attacker: Dictionary, target: Dictionary) -> void:
				var atk_card := view.state.get_card(int(attacker["con"]), int(attacker["loc"]), int(attacker["seq"]))
				if bd_attacker != 0 and atk_card != null and view._views.has(atk_card):
								play_vfx(&"destroy", view._views[atk_card])
				if bd_target != 0 and not target.is_empty():
								var tgt_card := view.state.get_card(int(target["con"]), int(target["loc"]) & ~C.LOCATION_OVERLAY, int(target["seq"]))
								if tgt_card != null and view._views.has(tgt_card):
												play_vfx(&"destroy", view._views[tgt_card])
