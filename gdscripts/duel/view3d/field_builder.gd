# field_builder.gd - world + duel-field construction, zone slot geometry.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DFieldBuilder
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


## ROUND 46: the reference ANGULAR text size of a field text - the
## level / rank badge's on-screen size (font 96 x pixel 0.0008 at the
## BADGE_DIST 2.6 ride). The pile counters / ATK-DEF rows / captions
## solve their pixel_size from their live distance to the camera so
## they read at (a fraction of) this size whatever the side of the
## board they sit on (the user: "deck/extra deck, grave..etc, field
## texts are very small, except level/rank/rating is good").
const FIELD_TEXT_ANGULAR := 0.0296


# ============================================================
# WORLD CONSTRUCTION
# ============================================================
func _build_world() -> void:
				view.camera = Camera3D.new()
				view.camera.fov = view.CAM_FOV
				view.camera.near = 0.05
				view.camera.far = 120.0
				view.camera.current = true
				view.add_child(view.camera)

				# dark frame behind the mat (the old game's abstract background);
				# the field materials are unshaded so this is pure clear color
				var world_env := WorldEnvironment.new()
				var env := Environment.new()
				env.background_mode = Environment.BG_COLOR
				env.background_color = Color(0.045, 0.05, 0.075)
				env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
				env.ambient_light_color = Color.WHITE
				env.ambient_light_energy = 1.0
				world_env.environment = env
				view.add_child(world_env)

				# NO lights: every material in the scene is UNSHADED direct
				# albedo texture (no PBR, no physical lighting, textures at
				# full color)

				view.field_root = Node3D.new()
				view.field_root.name = "Field"
				view.add_child(view.field_root)
				view.cards_root = Node3D.new()
				view.cards_root.name = "Cards"
				view.add_child(view.cards_root)
				view.fx_root = Node3D.new()
				view.fx_root.name = "Fx"
				view.add_child(view.fx_root)
				view.buttons_root = Node3D.new()
				view.buttons_root.name = "Buttons"
				view.add_child(view.buttons_root)
				view.reveal_anchor = Node3D.new()
				view.reveal_anchor.name = "Reveal"
				view.add_child(view.reveal_anchor)

				view.vfx = DuelVfxPlayer.new()
				view.vfx.name = "VfxPlayer"
				view.fx_root.add_child(view.vfx)

				view.reveal = DuelRevealOverlay.new()
				view.reveal.name = "RevealOverlay"
				view.reveal_anchor.add_child(view.reveal)

				# ROUND 36: both hand rows are real HBox3D containers - one per
				# side, sitting at the row planes; their slot markers solve the
				# centered / bounded / compressing row (see _layout_hands), and
				# the NEAR row RIDES the camera when the pane narrows (the row
				# keeps its distance from the view - see _update_hand_row_shift)
				for p in 2:
								var row := HBox3D.new()
								row.name = "HandRow%d" % p
								row.position = Vector3(0.0, view.HAND_Y, view.HAND_Z * (1.0 if p == 0 else -1.0))
								row.separation = view.HAND_PREFERRED_GAP
								view.cards_root.add_child(row)
								view._hand_rows.append(row)


## Flat unshaded quad facing up at the given height.
func _add_mat_patch(size_w: float, size_d: float, y: float, color: Color, patch_name := "Patch") -> MeshInstance3D:
				var patch := MeshInstance3D.new()
				patch.name = patch_name
				var plane := PlaneMesh.new()
				plane.size = Vector2(size_w, size_d)
				patch.mesh = plane
				patch.position = Vector3(0, y, 0)
				var mat := StandardMaterial3D.new()
				mat.albedo_color = color
				# ROUND 43: the gray panels are FULLY TRANSPARENT (the user's
				# "make them transparent completely") - only the zone outline
				# tiles + the dark void behind them render
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				patch.material_override = mat
				view.field_root.add_child(patch)
				return patch


## Builds the whole field: the flat mat + one OUTLINED SQUARE PLANE per
## zone (the simple method - borders read at any zoom, nothing depends
## on a painted texture). The ZONE GRID follows the duel format
## (monster / spell row columns, corner piles, pendulum tiles in the
## Pendulum era, shared outer-spell pendulum + extra monster zones in
## the Link era, 3 columns in Speed Duel - see state.layout).
func _build_field() -> void:
				# ROUND 43: the gray VOID / MAT / CENTER-BAND panels are now
				# FULLY TRANSPARENT (alpha 0) - the 3D duel world shows only the
				# dark backdrop + the zone outline tiles (the user's "gray panels
				# .. make them transparent completely"); the patches stay in the
				# tree so any future mat texture can be dropped onto them
				_add_mat_patch(view.FIELD_HALF_W * 2.0 + 9.0, view.FIELD_HALF_D * 2.0 + 9.0, -0.06,
																Color(0.315, 0.325, 0.345, 0.0), "Void")
				_add_mat_patch(view.FIELD_HALF_W * 2.0 + 1.5, view.FIELD_HALF_D * 2.0 + 1.9, -0.002,
																Color(0.415, 0.425, 0.44, 0.0), "Mat")
				_add_mat_patch(view.FIELD_HALF_W * 2.0 + 1.1, (view.ROW_MZONE - view.ZONE_SIDE * 0.5) * 2.0, 0.0,
																Color(0.465, 0.475, 0.49, 0.0), "CenterBand")

				# PER-SIDE tints like the reference screenshot: YOUR zones (team 0,
				# near side) SALMON / PINK outlines, the OPPONENT's (team 1, far
				# side) RED - every zone of a side shares the side's color.
				var mine_mat := _make_zone_material(Color(0.96, 0.52, 0.5))
				var theirs_mat := _make_zone_material(Color(0.85, 0.2, 0.16))

				var mzones: int = view.state.layout["monster_zones"]
				var szones: int = view.state.layout["spell_zones"]

				# THE FORMAT MAT (per player, mirrored across the center line -
				# ROUND 35 = the reference screenshot's layout exactly:
				#   pink 5x2 main grid (monster row toward the center, spell/trap
				#   row toward the player);
				#   LEFT column  = field spell + extra deck (the orange strip) -
				#                  every column slot steps with the MAIN-ZONE
				#                  separation, the extra deck's back edge aligns
				#                  with the main deck's, the field spell mirrors
				#                  the graveyard depth (between the two rows,
				#                  like the official mat);
				#   RIGHT column = banished (front slot, toward the center) ->
				#                  graveyard -> main deck (the purple strip) -
				#                  the deck's CENTER sits at the back edge of the
				#                  last spell/trap zone.
				#   The Pendulum era fills both columns' third slot with its
				#   pendulum tiles (field spell moves to the front slot); the
				#   Link era adds the shared extra monster zones in the strip.
				var pendulum_tiles: int = view.state.layout.get("pendulum_zones", 0)
				var pendulum_shared: bool = view.state.layout.get("pendulum_shared", false)
				for p in 2:
								var side_mat := mine_mat if p == 0 else theirs_mat
								for i in mzones:
												var pos := _side_pos(p, _grid_x(i, mzones), view.ROW_MZONE)
												_add_zone_tile(p, C.LOCATION_MZONE, i, pos.x, pos.z, side_mat)
								for i in szones:
												var spos := _side_pos(p, _grid_x(i, szones), view.ROW_SZONE)
												_add_zone_tile(p, C.LOCATION_SZONE, i, spos.x, spos.z, side_mat)
								# LEFT column (orange): field spell + extra deck. The
								# 180-degree rotation places the opponent's on the
								# viewer's right. Pendulum era: field spell to the front
								# slot + its pendulum tile at the mid depth.
								var field_row := view.ROW_FIELD if pendulum_tiles <= 0 else view.ROW_FRONT
								var fpos := _side_pos(p, -view.COL_EDGE, field_row)
								_add_zone_tile(p, C.LOCATION_SZONE, 5, fpos.x, fpos.z, side_mat, "FIELD")
								var epos := _side_pos(p, -view.COL_EDGE, view.ROW_EXTRA)
								_add_zone_tile(p, C.LOCATION_EXTRA, 0, epos.x, epos.z, side_mat)
								# RIGHT column (purple): banished (front) -> graveyard ->
								# main deck, all stepping with the main-zone separation
								var rpos := _side_pos(p, view.COL_EDGE, view.ROW_FRONT)
								_add_zone_tile(p, C.LOCATION_REMOVED, 0, rpos.x, rpos.z, side_mat)
								var gpos := _side_pos(p, view.COL_EDGE, view.ROW_GRAVE)
								_add_zone_tile(p, C.LOCATION_GRAVE, 0, gpos.x, gpos.z, side_mat)
								var dpos := _side_pos(p, view.COL_EDGE, view.ROW_DECK)
								_add_zone_tile(p, C.LOCATION_DECK, 0, dpos.x, dpos.z, side_mat)
								# PENDULUM ERA: pendulum tiles - the left one at the column's
								# mid depth (between field spell and extra deck), the right
								# one at the slot the deck pile vacated (between graveyard
								# and deck)
								if pendulum_tiles > 0:
												var pl := _side_pos(p, -view.COL_EDGE, view.ROW_GRAVE)
												_add_zone_tile(p, C.LOCATION_SZONE, 6, pl.x, pl.z, side_mat, "P")
												var pr := _side_pos(p, view.COL_EDGE, view.ROW_GRAVE + (view.ZONE_PD + view.ZONE_GAP))
												_add_zone_tile(p, C.LOCATION_SZONE, 7, pr.x, pr.z, side_mat, "P")
								# LINK ERA: the outer spell/trap zones double as the
								# pendulum zones - a P badge beside each outer tile
								if pendulum_shared:
												var cap_l := _side_pos(p, _grid_x(0, szones) - 0.62, view.ROW_SZONE)
												_add_side_caption("P", cap_l.x, cap_l.z)
												var cap_r := _side_pos(p, _grid_x(szones - 1, szones) + 0.62, view.ROW_SZONE)
												_add_side_caption("P", cap_r.x, cap_r.z)

				# extra monster zones exist ONLY in Link formats (MR4 / MR5) -
				# each shared spot sits in the center strip IN FRONT OF the
				# fourth monster column of the side that owns the slot
				for i in int(view.state.layout["extra_monster_zones"]):
								_add_em_zone_tile(i)

				view._build_phase_console()


## Maps a NEAR-side (team 0) mat position to the given team's side:
## team 0 keeps it, team 1 is the SAME mat ROTATED 180 DEGREES about
## the table center (x -> -x, z -> -z) - a clone, never a mirror (each
## player's deck stays on their OWN right, like a real table).
func _side_pos(p: int, x: float, z: float) -> Vector3:
				if p == 0:
								return Vector3(x, 0.0, z)
				return Vector3(-x, 0.0, -z)


## Small dim caption beside a zone tile (the P badges marking the
## Link-era outer spell/trap zones as pendulum zones).
func _add_side_caption(text: String, x: float, z: float) -> void:
				var label := Label3D.new()
				label.text = text
				label.font_size = 40
				label.pixel_size = 0.0035
				label.modulate = Color(0.75, 0.78, 0.72, 0.85)
				label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
				label.outline_size = 6
				label.position = Vector3(x, 0.012, z)
				view.field_root.add_child(label)
				# ROUND 46: tracked for the distance-compensated text scaling
				view._caption_labels.append(label)


## The x position of grid column `i` out of `count` (centered).
func _grid_x(i: int, count: int) -> float:
				return (float(i) - (count - 1) * 0.5) * view.GRID_STEP


## Zone material: the shared white outline texture tinted per zone.
func _make_zone_material(tint: Color) -> StandardMaterial3D:
				var mat := StandardMaterial3D.new()
				mat.albedo_texture = view.make_outline_texture()
				mat.albedo_color = tint
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				return mat


## The outlined square plane facing up.
func _make_zone_quad(x: float, y: float, z: float, mat: StandardMaterial3D, size := Vector2(view.ZONE_W, view.ZONE_H)) -> MeshInstance3D:
				var tile := MeshInstance3D.new()
				var plane := PlaneMesh.new()
				plane.size = size
				tile.mesh = plane
				tile.position = Vector3(x, y, z)
				tile.material_override = mat
				return tile


## The tile size of one zone: the MAIN monster / spell-trap squares
## have the card's LENGTH as their side; every other zone (piles,
## field, pendulum) is exactly the card mesh's footprint.
func _zone_size(_con: int, loc: int, seq: int) -> Vector2:
				var main := (loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE) and seq <= 4
				return Vector2(view.ZONE_SIDE, view.ZONE_SIDE) if main else Vector2(view.ZONE_PW, view.ZONE_PD)


## Plain colored quad facing up (highlights).
func _make_plain_quad(x: float, y: float, z: float, size: Vector2, color: Color) -> MeshInstance3D:
				var quad := MeshInstance3D.new()
				var plane := PlaneMesh.new()
				plane.size = size
				quad.mesh = plane
				quad.position = Vector3(x, y, z)
				var mat := StandardMaterial3D.new()
				mat.albedo_color = color
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				quad.material_override = mat
				return quad


## One outlined zone plane + highlight + picking collider (+ a small
## caption for the named zones). Pile zones (deck / extra / grave /
## banished) instead carry a CENTERED, ALWAYS-ON-TOP billboard COUNTER
## (live card count - readable through the meshes whatever the pile
## height, projected toward the camera).
## ROUND 45: one stat text of the ATK / DEF HBox3D row - a small
## billboarded Label3D with depth testing ON (real 3D text, occluded
## correctly by whatever stands in front of it).
func _make_stat_label() -> Label3D:
				var lbl := Label3D.new()
				lbl.text = ""
				lbl.font_size = 96
				lbl.pixel_size = 0.00062
				lbl.outline_size = 12
				lbl.outline_modulate = Color(0.03, 0.03, 0.05, 0.92)
				lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				# ROUND 47: the stat row OVERLAYS the monster card meshes (the owner:
				# "atk/def field text 3d container not overlays other player's monster
				# card meshes..should overlay these meshes") - no depth test + the same
				# render priority the pile counters use.
				lbl.no_depth_test = true
				lbl.render_priority = 20
				lbl.modulate = Color(1, 1, 1, 0)
				return lbl


## ROUND 45: the HBox3D layout width of a stat label - the measured
## string width (font units x pixel_size) plus the outline padding,
## so the [ATK][/][DEF] row packs edge-to-edge with ZERO separation
## and stays exactly centered on the zone's local bottom edge.
func _set_label_box_width(lbl: Label3D, text: String) -> void:
				var w := 0.0
				if not text.is_empty():
								var font := lbl.font
								if font == null:
																font = ThemeDB.fallback_font
								if font != null:
																var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
																								-1, lbl.font_size)
																w = sz.x * lbl.pixel_size
								else:
																w = text.length() * 0.05
				lbl.set_meta("box_width", maxf(w + lbl.outline_size * lbl.pixel_size, 0.001))


## ROUND 46: distance-compensated sizing for every 3D field text. The
## pile counters / ATK-DEF stat rows / zone captions sit at very
## different distances from the camera (the far side's deck is 2.5x the
## near side's) - a fixed pixel_size made the far texts unreadably tiny
## while the level / rank badges (which ride the camera at a fixed
## distance) stayed readable. Each text now solves its pixel_size from
## its live camera distance so it reads at a CONSTANT angular size:
## the pile counters at the level badge's exact size, the ATK / DEF
## row at 0.72x (a composite row), the captions at 0.55x (tags).
## Re-run on every camera refit / perspective swing / zoom change.
func _refresh_field_text_scales() -> void:
				if view.camera == null:
								return
				# pile counters: the deck / extra / grave / banished counts
				for key in view._pile_badges:
								var badge := view._pile_badges[key] as Label3D
								if badge == null or not is_instance_valid(badge):
												continue
								var d := view.camera.global_position.distance_to(badge.global_position)
								badge.pixel_size = clampf(d * FIELD_TEXT_ANGULAR / badge.font_size,
																0.0009, 0.0052)
				# the ATK / DEF HBox rows: one shared scale, box widths re-solved
				for key in view._zone_stat_rows:
								var rd: Dictionary = view._zone_stat_rows[key]
								var row := rd.get("row", null) as HBox3D
								if row == null or not is_instance_valid(row):
												continue
								var d2 := view.camera.global_position.distance_to(row.global_position)
								var ps := clampf(d2 * FIELD_TEXT_ANGULAR * 0.72 / 96.0, 0.00062, 0.0038)
								for entry in [rd.get("atk", null), rd.get("slash", null),
																rd.get("def", null)]:
												var l := entry as Label3D
												if l == null:
																continue
												l.pixel_size = ps
												_set_label_box_width(l, l.text)
								row.relayout()
				# the small static captions (FIELD / P / EX)
				for entry in view._caption_labels:
								var cap := entry as Label3D
								if cap == null or not is_instance_valid(cap):
												continue
								var d3 := view.camera.global_position.distance_to(cap.global_position)
								cap.pixel_size = clampf(d3 * FIELD_TEXT_ANGULAR * 0.55 / 40.0,
																0.0012, 0.0060)


func _add_zone_tile(con: int, loc: int, seq: int, x: float, z: float, mat: StandardMaterial3D, caption := "") -> void:
				var zsize := _zone_size(con, loc, seq)
				var tile := _make_zone_quad(x, 0.002, z, mat, zsize)
				view.field_root.add_child(tile)

				# selection highlight quad (same shape, brighter, initially hidden)
				var hi := _make_plain_quad(x, 0.006, z, zsize + Vector2(0.06, 0.06),
												Color(1.0, 0.85, 0.25, 0.0))
				view.field_root.add_child(hi)

				# picking collider - LOW: the top stays BELOW the card
				# colliders (~0.097 high) so a card lying on the tile ALWAYS
				# wins the pick ray (Godot physics picking delivers the input to
				# the CLOSEST collider only - a taller tile collider here ate
				# every click aimed at field cards, "cannot interact with
				# field's cards"). Empty zones / pile tiles stay clickable.
				var area := Area3D.new()
				area.position = Vector3(x, 0.015, z)
				var shape := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3(zsize.x + 0.06, 0.03, zsize.y + 0.06)
				shape.shape = box
				area.add_child(shape)
				view.field_root.add_child(area)
				area.input_event.connect(func(_cam, event, _pos, _n, _s):
								if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
												view.zone_clicked.emit({"con": con, "loc": loc, "seq": seq})
				)

				view._zone_tiles["%d/%d/%d" % [con, loc, seq]] = {
								"tile": tile, "highlight": hi, "area": area,
								"con": con, "loc": loc, "seq": seq,
								"base_tint": (mat.albedo_color as Color),
				}

				# ROUND 44: the BANISHED zone's old negate-texture plate is GONE -
				# the zone reads as a plain outline FRAME like every other zone
				# (the user's "banished/removed cards zone still has a gray fill,
				# should be just a frame just as other zones"). Negated CARDS
				# still wear their own negate badge overlay.
				if loc == C.LOCATION_DECK or loc == C.LOCATION_EXTRA \
												or loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED:
								# PILE COUNTER (ROUND 45): the zone's live card count as a REAL 3D
								# label riding just above the pile's own top card (the y follows
								# the stack height - see _update_pile_badges). Depth testing
								# stays ON, so whatever stands in front of the pile (the owner's
								# hand row) occludes the counter instead of the counter floating
								# OVER out-of-zone items (the old camera-ray projection at
								# BADGE_DIST painted over the hand cards - the user's "deck /
								# extra deck ... overlay on out of zone items like hand
								# cards").
								var counter := Label3D.new()
								counter.text = "0"
								counter.font_size = 96
								counter.pixel_size = 0.0009
								counter.modulate = Color(1.0, 0.93, 0.6, 0.96)
								counter.outline_size = 14
								counter.outline_modulate = Color(0.05, 0.04, 0.0, 0.9)
								counter.billboard = BaseMaterial3D.BILLBOARD_ENABLED
								counter.no_depth_test = false
								counter.render_priority = 20
								counter.position = Vector3(x, 0.42, z)
								view.field_root.add_child(counter)
								view._pile_badges["%d/%d" % [con, loc]] = counter
								return
				if loc == C.LOCATION_MZONE and seq <= 4:
								# ROUND 38/45: the LEVEL / RANK / LINK text sits at the
								# CENTER of the zone itself (projected per-frame, see
								# _update_projected_badges). The ATK / DEF line is the ONE
								# custom 3D HBox row below (ROUND 45). Colors match the
								# card preview UI (green boosted / red reduced / white
								# untouched, non-active positions darker).
								var level_lbl := Label3D.new()
								level_lbl.text = ""
								level_lbl.font_size = 96
								level_lbl.pixel_size = 0.0008
								level_lbl.outline_size = 14
								level_lbl.outline_modulate = Color(0.03, 0.03, 0.05, 0.92)
								level_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
								level_lbl.no_depth_test = false
								level_lbl.render_priority = 20
								level_lbl.position = Vector3(x, 0.42, z)
								level_lbl.modulate = Color(1, 1, 1, 0)
								view.field_root.add_child(level_lbl)
								view._zone_level_badges["%d/%d/%d" % [con, loc, seq]] = level_lbl
								view._projected_badges.append({"label": level_lbl,
																"world": Vector3(x, 0.05, z), "dy": 0.0,
																"con": con})
								# ROUND 45: the ATK / DEF line is ONE custom 3D HBox (HBox3D)
								# row - [ATK] ["/"] [DEF] with ZERO separation between the
								# three texts - sitting at the zone's LOCAL bottom edge (the
								# edge nearest the zone's OWNER; the far side's row flips
								# toward the far player). Real 3D placement with depth
								# testing ON: cards standing in front (the owner's hand row)
								# occlude the stat line correctly - it never floats far
								# under the spell / trap row nor over out-of-zone items
								# anymore (the old projected dy/dx pair read displaced
								# underneath the spell/trap zones with a wide gap).
								var stat_row := HBox3D.new()
								stat_row.name = "StatRow%d_%d" % [con, seq]
								stat_row.separation = 0.0
								var edge_z := z + (view.ZONE_SIDE * 0.5 + 0.03) * (1.0 if con == 0 else -1.0)
								stat_row.position = Vector3(x, 0.05, edge_z)
								view.field_root.add_child(stat_row)
								var stat_lbl := _make_stat_label()
								var slash_lbl := _make_stat_label()
								slash_lbl.text = "/"
								slash_lbl.modulate = Color(0.78, 0.74, 0.62, 0.92)
								_set_label_box_width(slash_lbl, "/")
								var def_lbl := _make_stat_label()
								stat_row.add_child(stat_lbl)
								stat_row.add_child(slash_lbl)
								stat_row.add_child(def_lbl)
								stat_row.relayout()
								view._zone_stat_badges["%d/%d/%d" % [con, loc, seq]] = stat_lbl
								view._zone_def_badges["%d/%d/%d" % [con, loc, seq]] = def_lbl
								view._zone_stat_rows["%d/%d/%d" % [con, loc, seq]] = {
																"row": stat_row, "atk": stat_lbl, "slash": slash_lbl, "def": def_lbl,
																"x": x, "edge_z": edge_z, "con": con,
								}
				if caption != "":
								var label := Label3D.new()
								label.text = caption
								# ROUND 46: tracked for the distance-compensated text scaling
								view._caption_labels.append(label)
								label.font_size = 40
								label.pixel_size = 0.0035
								label.modulate = Color(0.75, 0.78, 0.72, 0.85)
								label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
								label.no_depth_test = false
								label.outline_size = 6
								# beside the zone, on the outer mat margin - never on a tile
								label.position = Vector3(x + (0.62 if x >= 0.0 else -0.62), 0.012, z)
								view.field_root.add_child(label)


## One shared extra-monster-zone spot (Link formats, MR4+): a square
## tile in the center strip IN FRONT OF the fourth monster column of
## the side that owns the slot, registered under BOTH players'
## MIRRORED logical slots (physical left = team 0's mzone
## seq 5 = team 1's seq 6 - the core's is_location_useable conflicts
## 0-seq-5 with 1-seq-6, so ONE clickable tile serves both picks).
func _add_em_zone_tile(phys: int) -> void:
				# the fourth monster column's x (grid columns are shared), the
				# physical right spot (phys 0) flanks the near side's 4th zone
				var x := _grid_x(3, int(view.state.layout["monster_zones"])) * (1.0 if phys == 0 else -1.0)
				var em_mat := _make_zone_material(Color(0.85, 0.7, 0.25))
				var em_size := Vector2(view.ZONE_SIDE, view.ZONE_SIDE)
				var tile := _make_zone_quad(x, 0.002, 0.0, em_mat, em_size)
				view.field_root.add_child(tile)
				var hi := _make_plain_quad(x, 0.006, 0.0,
																				em_size + Vector2(0.06, 0.06), Color(1.0, 0.85, 0.25, 0.0))
				view.field_root.add_child(hi)
				var area := Area3D.new()
				area.position = Vector3(x, 0.015, 0.0)
				var shape := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3(em_size.x + 0.06, 0.03, em_size.y + 0.06)
				shape.shape = box
				area.add_child(shape)
				view.field_root.add_child(area)
				area.input_event.connect(func(_cam, event, _pos, _n, _s):
								if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
												view.zone_clicked.emit(view._resolve_em_zone(phys))
				)
				for con in 2:
								var seq := (5 + phys) if con == 0 else (6 - phys)
								view._zone_tiles["%d/%d/%d" % [con, C.LOCATION_MZONE, seq]] = {
																"tile": tile, "highlight": hi, "area": area,
																"con": con, "loc": C.LOCATION_MZONE, "seq": seq,
																"base_tint": Color(0.85, 0.7, 0.25),
																"em": true, "em_phys": phys,
								}
				var label := Label3D.new()
				label.text = "EX"
				# ROUND 46: tracked for the distance-compensated text scaling
				view._caption_labels.append(label)
				label.font_size = 40
				label.pixel_size = 0.0035
				label.modulate = Color(0.8, 0.72, 0.45, 0.85)
				label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
				label.outline_size = 6
				# small corner tag INSIDE the tile (the strip is fully packed)
				label.position = Vector3(x - em_size.x * 0.28, 0.012, em_size.y * 0.30)
				view.field_root.add_child(label)


## World position of a slot. Stacks get tiny per-card height offsets so
## piles read as piles without exploding the depth.
##
## Tiles only exist for the first slot of every pile (deck/extra/grave/
## removed) and for the fixed mzone/szone slots, so a lookup CAN come
## back empty: deep stack cards fall back to their pile's seq-0 tile
## (they sit on the same spot, only higher).
func _stack_position(p: int, loc: int, seq: int, _is_fixed: bool) -> Vector3:
				# ROUND 49: a HAND card answers its HAND ROW slot - the old
				# fallback hit the match's `_:` branch and returned the FIELD
				# CENTER (0, 0.03, 0), so a hand view created through the
				# safety-net paths (a presentation event that never played,
				# the drain-time sync) spawned a stray cover mesh in the
				# middle of the board and then flew it into the hand (the
				# "black meshes or empty space in their places before these
				# actually drawn/added" report).
				if loc == C.LOCATION_HAND:
								var hand_n: int = (view.state.zones[p][C.LOCATION_HAND] as Array).size()
								if hand_n > 0:
												return view._hand_slot_at(p, clampi(seq, 0, hand_n - 1), hand_n)
								return Vector3(0.0, view.HAND_Y, view.HAND_Z * (1.0 if p == 0 else -1.0))
				var tile: Dictionary = view._zone_tiles.get("%d/%d/%d" % [p, loc, seq], {})
				var x := 0.0
				var z := 0.0
				if not tile.is_empty():
								var tile_node := tile["tile"] as MeshInstance3D
								if tile_node != null:
												x = tile_node.position.x
												z = tile_node.position.z
				elif loc == C.LOCATION_DECK or loc == C.LOCATION_EXTRA \
												or loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED:
								# deep stack card: sit on the pile's seq-0 tile
								var pile: Dictionary = view._zone_tiles.get("%d/%d/%d" % [p, loc, 0], {})
								if not pile.is_empty():
												var pile_node := pile["tile"] as MeshInstance3D
												if pile_node != null:
																x = pile_node.position.x
																z = pile_node.position.z
				else:
								match loc:
												C.LOCATION_MZONE:
																if seq >= 5:
																				# shared extra monster row, mirrored: team 0's seq 5
																				# is the physical LEFT spot, team 1's the RIGHT
																				x = _grid_x(3, int(view.state.layout["monster_zones"])) \
																												* (1.0 if (seq == 5) == (p == 0) else -1.0)
																				z = 0.0
																else:
																				var mp := _side_pos(p, _grid_x(clampi(seq, 0, 4),
																												int(view.state.layout["monster_zones"])), view.ROW_MZONE)
																				x = mp.x
																				z = mp.z
												C.LOCATION_SZONE:
																# field zone (seq 5) + pendulum zones (seq 6/7):
																# ROUND 35 - the field zone mirrors the
																# graveyard depth (the Pendulum era moves it
																# to the front slot), the pendulum tiles
																# take the columns' mid slots; in LINK
																# formats the pendulum slots live on the
																# OUTER spell/trap tiles instead
																var shared_pz := bool(view.state.layout.get("pendulum_shared", false))
																var pendulum_era := int(view.state.layout.get("pendulum_zones", 0)) > 0
																var sx: float
																var sz: float
																match seq:
																				5:
																								sx = -view.COL_EDGE
																								sz = view.ROW_FRONT if pendulum_era else view.ROW_FIELD
																				6:
																								sx = _grid_x(0, int(view.state.layout["spell_zones"])) if shared_pz else -view.COL_EDGE
																								sz = view.ROW_SZONE if shared_pz else view.ROW_GRAVE
																				7:
																								sx = _grid_x(int(view.state.layout["spell_zones"]) - 1,
																																int(view.state.layout["spell_zones"])) if shared_pz else view.COL_EDGE
																								sz = view.ROW_SZONE if shared_pz else view.ROW_GRAVE + (view.ZONE_PD + view.ZONE_GAP)
																				_:
																								sx = _grid_x(clampi(seq, 0, 4), int(view.state.layout["spell_zones"]))
																								sz = view.ROW_SZONE
																var sp := _side_pos(p, sx, sz)
																x = sp.x
																z = sp.z
												_:
																x = 0.0
																z = 0.0
				var stack_y := 0.0
				if loc == C.LOCATION_DECK or loc == C.LOCATION_EXTRA or loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED:
								stack_y = mini(seq, 40) * 0.0055
				return Vector3(x, 0.03 + stack_y, z)
