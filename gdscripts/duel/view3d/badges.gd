# badges.gd - projected badges + chain-link badges.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DBadges
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


## The chains.png overlay texture (all themes; the default theme's copy
## is the fallback for custom themes without it).
const CHAIN_ICON := "res://assets/themes/default/textures/game_icons/chains.png"


## ROUND 38 - the distance the projected badges ride in front of the
## camera (on the view ray through the zone's projected center). At
## this distance the badge's tuned pixel size reads about as large as
## the old fixed-height counters did from the camera's field distance,
## and NO pile mesh can ever occlude it (it sits in front of them all).
const BADGE_DIST := 2.6


## ROUND 38: places every projected badge on the VIEW RAY through its
## zone's projected center (+ its screen offset). The label rides a
## fixed distance (BADGE_DIST) in front of the camera, so the text lands
## exactly centered over its zone in the image whatever the camera pose
## - and no pile mesh can ever occlude it (it sits in front of them all
## along the same ray). Hidden badges are skipped (cheap and stable).
## ROUND 44: a badge carrying "local" (the monster zones' ATK / DEF
## pair) sits at the zone's LOCAL bottom edge - the dy flips with the
## perspective (near side: below the zone center; the far side's own
## bottom edge reads ABOVE its center through the flipped view).
func _update_projected_badges() -> void:
				if view.camera == null:
								return
				var vp := view.get_viewport()
				if vp == null:
								return
				var vis := vp.get_visible_rect().size
				if vis.x <= 1.0 or vis.y <= 1.0:
								return
				var cam_origin := view.camera.global_position
				for b in view._projected_badges:
								var label := b["label"] as Label3D
								if label == null or not is_instance_valid(label):
												continue
								if label.modulate.a <= 0.01:
												continue  # hidden badge: leave it parked
								var sp := view.camera.unproject_position(b["world"] as Vector3)
								var dy := float(b.get("dy", 0.0))
								if bool(b.get("local", false)):
												# the zone's LOCAL bottom edge flips with the view
												dy *= 1.0 if int(b.get("con", view.perspective)) == view.perspective else -1.0
								sp.y += dy * vis.y
								# ROUND 41: the horizontal offset (the separate ATK / DEF
								# texts ride left / right of the zone center)
								sp.x += float(b.get("dx", 0.0)) * vis.x
								# keep the text inside the view frame (never off-pane)
								sp = Vector2(clampf(sp.x, 20.0, vis.x - 20.0),
																clampf(sp.y, 20.0, vis.y - 20.0))
								var ray := view.camera.project_ray_normal(sp)
								label.global_position = cam_origin + ray * BADGE_DIST


## ROUND 38: the CHAIN-LINK BADGE - the chains.png game icon with the
## link's sequence number rendered INSIDE it, floating over the chain's
## handler card (billboarded through the material + no depth test, so it
## stays readable over the card whatever the pose). One badge per live
## chain link; the settle / removal flow is settle_chain_link /
## clear_chain_badges.
func show_chain_badge(loc: Dictionary, link: int) -> void:
				var con := int(loc.get("con", 0))
				var l := int(loc.get("loc", 0)) & ~C.LOCATION_OVERLAY
				var seq := int(loc.get("seq", 0))
				var card := view._state_card_at(con, l, seq)
				var anchor := Vector3.ZERO
				var cview: DuelCardView = null
				if card != null and view._views.has(card):
								cview = view._views[card] as DuelCardView
								anchor = cview.global_position
				else:
								anchor = view._stack_position(con, l, seq, false)
				var root := Node3D.new()
				root.name = "ChainBadge%d" % link
				view.fx_root.add_child(root)
				# ROUND 41: the chain overlay is FLATTENED onto the handler card
				# and scaled like the negate zone plate (no billboard tumble as
				# the camera moves - the badge lies on the zone plane, the WHITE
				# order number reads from any angle)
				var icon := MeshInstance3D.new()
				var quad := QuadMesh.new()
				quad.size = Vector2(0.85, 0.85)
				icon.mesh = quad
				var mat := StandardMaterial3D.new()
				mat.albedo_texture = load(_chain_icon_path())
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color = Color(1.0, 0.96, 0.8, 0.92)
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				mat.no_depth_test = true
				# render order on the MATERIAL (MeshInstance3D has no
				# render_priority in Godot 4 - node assignment is a script
				# error); 24 keeps the icon over the chain card
				mat.render_priority = 24
				icon.material_override = mat
				# flattened onto the zone plane, like the negate overlay
				icon.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
				root.add_child(icon)
				var num := Label3D.new()
				num.text = str(link)
				num.font_size = 96
				num.pixel_size = 0.0014
				num.modulate = Color(1.0, 1.0, 1.0, 0.98)
				num.outline_size = 10
				num.outline_modulate = Color(0.05, 0.04, 0.02, 0.9)
				num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				num.no_depth_test = true
				num.render_priority = 25
				root.add_child(num)
				root.global_position = anchor + Vector3(0.0, 0.06, 0.0)
				view._chain_badges.append({"root": root, "icon": icon, "label": num,
												"link": link, "card": card, "view": cview})


## The chains icon of the ACTIVE theme (fallback: the default theme's
## copy - every theme folder carries it from round 38 on).
func _chain_icon_path() -> String:
				var themed := "res://assets/themes/%s/textures/game_icons/chains.png" \
												% ThemeManager.current_theme
				if ResourceLoader.exists(themed):
								return themed
				return CHAIN_ICON


## The CHAIN SETTLE effect (ROUND 38): the resolving link's badge pops
## (a scale pulse + a white flash on the handler card) - the chain link
## visibly resolves before its badge leaves.
func settle_chain_link(link: int) -> void:
				for b in view._chain_badges:
								if int(b.get("link", 0)) != link:
												continue
								var root := b["root"] as Node3D
								if root == null or not is_instance_valid(root):
												continue
								var icon := b["icon"] as MeshInstance3D
								var mat: StandardMaterial3D = null
								if icon != null:
												mat = icon.material_override as StandardMaterial3D
								var tw := view.create_tween()
								tw.set_parallel(true)
								tw.tween_property(root, "scale", Vector3(1.35, 1.35, 1.0), 0.12) \
																.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
								if mat != null:
												tw.tween_property(mat, "albedo_color", Color(1.0, 1.0, 1.0, 1.0), 0.12)
								tw.chain().tween_property(root, "scale", Vector3.ONE, 0.18) \
																.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
								# ROUND 66: the badge pulse rides the fx channel (the skip pass can
								# snap it out)
								if view.anim != null and is_instance_valid(view.anim):
																view.anim.track(tw, DuelTweenDirector.CH_FX, root, Callable())
								var v: DuelCardView = b.get("view")
								if v != null and is_instance_valid(v):
												v.flash(Color(1.0, 0.95, 0.7))


## Removes ONE link's badge (MSG_CHAIN_SOLVED: the last link resolved).
func remove_chain_badge(link: int) -> void:
				for i in range(view._chain_badges.size() - 1, -1, -1):
								var b: Dictionary = view._chain_badges[i]
								if int(b.get("link", 0)) != link:
												continue
								var root := b["root"] as Node3D
								if root != null and is_instance_valid(root):
												root.queue_free()
								view._chain_badges.remove_at(i)


## Clears every chain badge (MSG_CHAIN_END - the whole chain resolved).
func clear_chain_badges() -> void:
				for b in view._chain_badges:
								var root := b["root"] as Node3D
								if root != null and is_instance_valid(root):
												root.queue_free()
				view._chain_badges.clear()
