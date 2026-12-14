# duel_card_view.gd
# The 3D representation of one duel card: a thin body + textured front
# and back quads, built from the SAME texture sources as the deck editor
# (CardThumbnailLoader card art + the themed card cover).
#
# The faces use Godot's built-in QuadMesh primitives (guaranteed
# winding + UVs) with CULL_DISABLED materials - the card art can never
# be lost to a winding/culling edge case, whichever side you look from.
# All materials are UNSHADED (direct albedo texture, no lighting) so
# the art shows at full brightness exactly like the 2D editor.
#
# Pose rules (the field is a real pre-Pendulum table):
#   - face-up cards lie with the ART facing up (front normal -> up);
#     defense positions rotate them 90 degrees in the table plane
#   - face-down cards (set cards, deck / extra piles) lie with the
#     COVER facing up - the card back texture, never the dark body
#     (the old pose only rolled the card around its own normal, which
#     left the cover pointing at the table and the dark body up)
#   - grave / banished piles are public: always art-up
#   - hand cards stand upright and FACE THE CAMERA: the view calls
#     billboard_toward() every frame; hidden hands show the cover
#
# Interactivity: `hoverable` / `clickable` gate the Area3D picking -
# buried pile cards (anything but the top card of a pile) are fully
# passive so only the top card of every pile reacts.
#
# Animation contract (project spec "Duel 3D cards"): every card owns ONE
# tween slot; a new animation cleanly replaces the running one, so card
# animations can never conflict with each other, and board relayouts can
# snap instantly (splitter drags) with `instant`.
class_name DuelCardView
extends Node3D

# NOTE: a global class name can't be used as a const VALUE in Godot's
# analyzer ("isn't a constant expression"), so the constants module is
# aliased through preload() - the canonical pattern.
const C := preload("res://gdscripts/duel/DuelConstants.gd")
# the card-state overlay badge generator (negated / forbidden textures)
const STATE_BADGES := preload("res://gdscripts/duel/duel_state_badges.gd")

## Real-world card size ratio (59x86mm) in scene units.
const CARD_W := 0.63
const CARD_H := 0.91
const CARD_T := 0.014

## Lift applied while hovered / focused.
const HOVER_LIFT := 0.09
const FOCUS_LIFT := 0.16

var code: int = 0
var con: int = 0
var loc: int = C.LOCATION_DECK
var seq: int = 0
var pos_flag: int = C.POS_FACEDOWN_DEFENSE
var face_visible := false
## ROUND 64: TRUE while the RUNNING flight already carries the arrival's
## turn - the reveal / covered rotation is INSIDE the flight's own slerp
## and completes BEFORE the card reaches the hand container's entering
## edge (see board_sync's folded deals / arcs). The landing phase
## (arrival_landed) consumes this flag and plays NO second in-place
## flip: the card lands already in its final orientation, so the whole
## turnover is part of the ONE travel tween - "the flipping of a drawn
## card finished in the tween before it reaches the right side edge of
## the hand cards container" - never a late flip after the arrival.
var flight_turn_folded := false
var selectable := false:
                                set(value):
                                                                selectable = value
                                                                _update_highlight()

## Part of the CURRENT pick set (SELECT_CARD picks): steady bright gold
## (vs the pulsing "selectable" glow) so picked cards read clearly.
var picked := false:
                                set(value):
                                                                if picked == value:
                                                                                                return
                                                                picked = value
                                                                _update_highlight()

## Reacts to hover (lift + preview signal). Buried pile cards are not
## hoverable - only the top card of every pile is.
var hoverable := true:
                                set(value):
                                                                if hoverable == value:
                                                                                                return
                                                                hoverable = value
                                                                _apply_pickable()
## Reacts to clicks. Same rule: buried pile cards are not clickable.
var clickable := true:
                                set(value):
                                                                if clickable == value:
                                                                                                return
                                                                clickable = value
                                                                _apply_pickable()

## True when the local player may peek at this card's face (hover
## preview / action panel). Set by the owning view; hidden cards and
## buried pile cards are not previewable.
var preview_ok := false

signal clicked(card: DuelCardView)
signal hovered(card: DuelCardView, on: bool)

var _body: MeshInstance3D
var _front: MeshInstance3D
var _back: MeshInstance3D
var _glow: MeshInstance3D
var _area: Area3D
## The visible card body (body + faces + glow). The hover / focus lift
## moves THIS node only - the picking Area3D stays a direct child of the
## card root and never moves, so physics picking keeps the hover alive.
var _visual: Node3D
var _tween: Tween = null
## ROUND 46: the destination slot of the running move tween - the hand
## layout reads it to decide whether a mid-flight card's slot moved out
## from under it (camera refit / row re-solve -> re-target the flight)
## or the flight still lands true (leave it alone - the old instant
## re-layout SNAPPED mid-deal cards into the hand, cutting the deal:
## "card appears in hand then disappear then drawing animation").
var _tween_target_pos: Vector3 = Vector3.ZERO
var _tween_target_rot: Vector3 = Vector3.ZERO
## ROUND 51: the completion promise queue (see defer_flight_done) and
## the flight's start stamp (see flight_stuck - the watchdog).
var _flight_done: Array = []
var _flight_t0 := 0

var _focused := false
var _hovered := false
var _base_y := 0.0
var _select_pulse: Tween = null
## True when the current pose shows the art quad (face-up board card /
## grave pile / visible hand). Deck + extra piles always show the cover.
var _front_up := false

## Cover texture (theme aware); set by the view on creation.
var cover_texture: Texture2D = null
## The card art. Lazily assigned: deck / hidden cards stay cover-only
## until the duel actually reveals them (resource management rule).
var face_texture: Texture2D = null

## Live card-state overlay (round 29): the engine's QUERY_STATUS word
## carries states like "effects negated" (STATUS_DISABLED) or "cannot
## be used" (STATUS_FORBIDDEN). set_state_overlay() shows a small
## badge quad above BOTH faces (whichever side is up stays marked).
var _state_overlay_front: MeshInstance3D
var _state_overlay_back: MeshInstance3D
var _state_overlay_mat: StandardMaterial3D


func _init(card_code: int, cover: Texture2D, face: Texture2D = null) -> void:
                                code = card_code
                                cover_texture = cover
                                face_texture = face


## Assigns the (downscaled, 3D-sized) card art once it finished loading.
func set_face_texture(texture: Texture2D) -> void:
                                if texture == null or texture == face_texture:
                                                                return
                                face_texture = texture
                                refresh_face()


func _ready() -> void:
                                _build_meshes()
                                _build_collision()
                                apply_pose()


# ============================================================
# CONSTRUCTION
# ============================================================

## Upright quad in the XY plane. normal_dir +1 faces +Z (front),
## -1 faces -Z (back). UV origin top-left. Kept for the reveal overlay
## (DuelRevealOverlay) and any custom quad need.
static func make_quad(w: float, h: float, normal_dir: int) -> ArrayMesh:
                                var st := SurfaceTool.new()
                                st.begin(Mesh.PRIMITIVE_TRIANGLES)
                                var nrm := Vector3(0, 0, normal_dir)
                                # corner positions + uvs (TL, TR, BR, BL)
                                var px := [Vector2(-w, h), Vector2(w, h), Vector2(w, -h), Vector2(-w, -h)]
                                var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
                                var idx := [2, 1, 0, 2, 0, 3] if normal_dir > 0 else [2, 0, 1, 2, 3, 0]
                                for i in idx:
                                                                st.set_normal(nrm)
                                                                st.set_uv(uv[i])
                                                                st.add_vertex(Vector3(px[i].x, px[i].y, 0))
                                st.generate_tangents()
                                return st.commit()


func _build_meshes() -> void:
                                var face_w := CARD_W - 0.003
                                var face_h := CARD_H - 0.003
                                _visual = Node3D.new()
                                _visual.name = "Visual"
                                add_child(_visual)

                                # body: dark edge slab (thick enough to read as a card, not a
                                # paper) - UNSHADED so the scene needs no lights
                                _body = MeshInstance3D.new()
                                _body.name = "Body"
                                var body_mesh := BoxMesh.new()
                                body_mesh.size = Vector3(CARD_W, CARD_H, CARD_T)
                                _body.mesh = body_mesh
                                var body_mat := StandardMaterial3D.new()
                                body_mat.albedo_color = Color(0.075, 0.075, 0.085)
                                body_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
                                _body.material_override = body_mat
                                _visual.add_child(_body)

                                # front face (+Z): the card art - a plain QuadMesh primitive
                                _front = MeshInstance3D.new()
                                _front.name = "Front"
                                var front_mesh := QuadMesh.new()
                                front_mesh.size = Vector2(face_w, face_h)
                                _front.mesh = front_mesh
                                _front.position = Vector3(0, 0, CARD_T * 0.5 + 0.001)
                                _front.material_override = _make_face_mat(face_texture)
                                _visual.add_child(_front)

                                # back face (-Z): the themed cover - same primitive, turned
                                # around (its +Z faces the back)
                                _back = MeshInstance3D.new()
                                _back.name = "Back"
                                var back_mesh := QuadMesh.new()
                                back_mesh.size = Vector2(face_w, face_h)
                                _back.mesh = back_mesh
                                _back.position = Vector3(0, 0, -CARD_T * 0.5 - 0.001)
                                _back.rotation.y = PI
                                _back.material_override = _make_face_mat(cover_texture)
                                _visual.add_child(_back)

                                # selection glow: slightly larger quad just above the front face;
                                # unshaded, depth-test off -> always readable selection aura
                                _glow = MeshInstance3D.new()
                                _glow.name = "Glow"
                                _glow.mesh = make_quad(CARD_W * 0.5 + 0.05, CARD_H * 0.5 + 0.05, 1)
                                _glow.position = Vector3(0, 0, CARD_T * 0.5 + 0.004)
                                var glow_mat := StandardMaterial3D.new()
                                glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
                                glow_mat.albedo_color = Color(1.0, 0.85, 0.25, 0.0)
                                glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
                                glow_mat.no_depth_test = true
                                glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
                                _glow.material_override = glow_mat
                                _visual.add_child(_glow)

                                # card-state overlay (ROUND 30: ONE badge, CENTERED on the card;
                                # ROUND 32: the badge covers the card's whole ZONE - the 0.91
                                # main-zone square (duel_view_3d.ZONE_SIDE), not just the card's
                                # 0.63 width: the overlay texture reads as the ZONE's state
                                # plate, extending past the card edges. One quad per face; only
                                # the quad of the CURRENTLY VISIBLE face shows (refresh_face
                                # drives it) - unshaded + no depth test so it reads over the art.
                                var badge_w := 0.91   # = duel_view_3d.ZONE_SIDE (the main zone tile)
                                var badge_h := 0.91
                                _state_overlay_mat = StandardMaterial3D.new()
                                _state_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
                                _state_overlay_mat.albedo_color = Color(1, 1, 1, 0)
                                _state_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
                                _state_overlay_mat.no_depth_test = true
                                _state_overlay_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
                                # render order lives on the MATERIAL in Godot 4 (GeometryInstance3D
                                # has no render_priority - assigning it on the MeshInstance3D is a
                                # script error); 8 draws the badge after the card faces + glow
                                _state_overlay_mat.render_priority = 8
                                _state_overlay_front = MeshInstance3D.new()
                                _state_overlay_front.name = "StateOverlay"
                                var badge_mesh := QuadMesh.new()
                                badge_mesh.size = Vector2(badge_w, badge_h)
                                _state_overlay_front.mesh = badge_mesh
                                _state_overlay_front.material_override = _state_overlay_mat
                                _state_overlay_front.position = Vector3(0.0, 0.0, CARD_T * 0.5 + 0.012)
                                _visual.add_child(_state_overlay_front)
                                _state_overlay_back = MeshInstance3D.new()
                                _state_overlay_back.name = "StateOverlayBack"
                                var badge_mesh2 := QuadMesh.new()
                                badge_mesh2.size = Vector2(badge_w, badge_h)
                                _state_overlay_back.mesh = badge_mesh2
                                _state_overlay_back.material_override = _state_overlay_mat
                                _state_overlay_back.position = Vector3(0.0, 0.0, -CARD_T * 0.5 - 0.012)
                                _state_overlay_back.rotation.y = PI
                                _visual.add_child(_state_overlay_back)


func _make_face_mat(texture: Texture2D) -> StandardMaterial3D:
                                var mat := StandardMaterial3D.new()
                                mat.albedo_texture = texture
                                mat.albedo_color = Color.WHITE
                                mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
                                mat.cull_mode = BaseMaterial3D.CULL_DISABLED
                                mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
                                if texture == null:
                                                                mat.albedo_color = Color(0.55, 0.55, 0.5)
                                return mat


func _build_collision() -> void:
                                _area = Area3D.new()
                                var shape := CollisionShape3D.new()
                                var box := BoxShape3D.new()
                                box.size = Vector3(CARD_W * 1.05, CARD_H * 1.05, CARD_T + 0.12)
                                shape.shape = box
                                _area.add_child(shape)
                                add_child(_area)
                                _area.input_event.connect(_on_area_input)
                                _area.mouse_entered.connect(func(): _emit_hovered(true))
                                _area.mouse_exited.connect(func(): _emit_hovered(false))


## ROUND 37: hand cards carry the FULL card collider again - the whole
## visible card reacts to the mouse ("you had to aim at the card's
## bottom to get it recognized"). The per-card billboards keep the
## collider plane exactly under the drawn quad, and the row sits below
## the spell/trap row's rays (the card tops no longer form the wall
## that swallowed clicks aimed at the field - see duel_view_3d's row
## geometry), so a full-height box costs nothing but comfort.
func set_hand_collider(hand: bool) -> void:
                                if _area == null or _area.get_child_count() == 0:
                                                                return
                                var box := (_area.get_child(0) as CollisionShape3D).shape as BoxShape3D
                                if box == null:
                                                                return
                                if hand:
                                                                box.size = Vector3(CARD_W * 1.05, CARD_H * 1.05, CARD_T + 0.12)
                                                                _area.position = Vector3.ZERO
                                else:
                                                                box.size = Vector3(CARD_W * 1.05, CARD_H * 1.05, CARD_T + 0.12)
                                                                _area.position = Vector3.ZERO


## The Area3D is pickable only while the card may react to the pointer;
## buried pile cards turn picking off so the pile's TOP card owns it.
func _apply_pickable() -> void:
                                if _area == null:
                                                                return
                                _area.input_ray_pickable = hoverable or clickable
                                if not hoverable and _hovered:
                                                                _emit_hovered(false)


func _emit_hovered(on: bool) -> void:
                                if on and not hoverable:
                                                                return
                                _hovered = on and hoverable
                                hovered.emit(self, on and hoverable)


func _on_area_input(_camera: Camera3D, event: InputEvent, _pos: Vector3, _normal: Vector3, _shape: int) -> void:
                                if not clickable:
                                                                return
                                if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
                                                                clicked.emit(self)


# ============================================================
# POSE
# ============================================================

## Flat, ART up: front normal (+Z) points at the sky. `yaw` spins the
## card in the table plane (reading orientation + defense rotation).
static func face_up_rotation(yaw: float) -> Vector3:
                                return Vector3(-PI / 2.0, yaw, 0.0)


## Flat, COVER up: back normal (-Z) points at the sky. Used by set
## cards and the deck / extra piles - the card back is the only thing
## the table ever sees. (The old pose rolled the card PI around its
## own normal, which leaves the cover pointing DOWN - the piles read
## as dark slabs from above.)
static func face_down_rotation(yaw: float) -> Vector3:
                                return Vector3(PI / 2.0, yaw, 0.0)


## Field orientation from the card's state. Face-up cards show the art,
## face-down cards show the cover to the FAR side, defense rotates 90
## degrees, and each player's cards read from their own side of the
## table. YOUR OWN set cards render with the ART up (you know what you
## set - like ygopro / EDOPro clients, the card stays sideways for
## defense but its face is readable by its owner); only the opponent's
## set cards show the cover.
static func board_rotation(pos_bits: int, face_up: bool, owner_con: int) -> Vector3:
                                var yaw := PI if owner_con == 1 else 0.0
                                if (pos_bits & C.POS_DEFENSE) != 0:
                                                                # ROUND 45: the defense rotation is applied CLOCKWISE (the
                                                                # user's "should be field monster def position applied by
                                                                # rotation to clockwise") - the yaw offset flips from +90 to
                                                                # -90 degrees so the card's top edge sweeps toward the
                                                                # viewer's RIGHT on the near side (and clockwise from the far
                                                                # player's own side of the table: yaw PI - 90).
                                                                yaw -= PI / 2.0
                                if not face_up:
                                                                # hidden to the viewer (opponent's set cards): cover up
                                                                return face_down_rotation(yaw)
                                return face_up_rotation(yaw)


## ROUND 43/44: EVERY face-up spell/trap-zone card sits VERTICAL in
## its zone - the card's LONG AXIS points at the opponent, exactly like
## an ATK-position monster (the old +PI/2 yaw put them sideways like a
## defense monster - the user's "currently horizontal orientation,
## like monster def position.. that is wrong... should vertical").
## ROUND 44: the field spell (seq 5) and SET spells use the same
## vertical pose (see apply_pose).
static func szone_rotation(owner_con: int) -> Vector3:
                                return face_up_rotation(PI if owner_con == 1 else 0.0)


## Hand pose without a camera reference (fallback / tween start).
## ROUND 34: the recline sign follows FACE VISIBILITY (= the row's
## side - the face-up row is always the perspective side): a face-up
## row leans back with a NEGATIVE pitch; a face-down row (the far
## side's cover toward the camera) needs the POSITIVE pitch so its top
## edge reclines the SAME way in world space (the yaw PI flip would
## otherwise mirror the tilt forward).
static func hand_rotation(face_up: bool) -> Vector3:
                                return Vector3(-0.35 if face_up else 0.35, 0.0 if face_up else PI, 0.0)


## Hand pose: standing, leaning back a touch, FRONT toward the camera
## when the face is visible - the cover toward the camera otherwise.
## ROUND 34: the far (cover) row reclines the SAME way as the near
## (face-up) row: with the yaw +PI flip the identical world tilt needs
## the NEGATED pitch (see hand_rotation).
## ROUND 43: the face-up row now solves the FULL BILLBOARD toward the
## view (the card's plane perpendicular to the view ray through its
## slot, so the projection draws it undistorted - see the view's
## _billboard_euler); only the far / cover row keeps the fixed tilt.
static func hand_rotation_toward(cam_global: Vector3, card_global: Vector3, face_up: bool) -> Vector3:
                                var to_cam := cam_global - card_global
                                if not face_up:
                                                                to_cam.y = 0.0
                                                                if to_cam.length_squared() < 0.0001:
                                                                                                to_cam = Vector3(0.0, 0.0, 1.0)
                                                                var yaw := atan2(to_cam.x, to_cam.z) + PI
                                                                return Vector3(0.42, yaw, 0.0)
                                if to_cam.length_squared() < 0.0001:
                                                                return hand_rotation(true)
                                var fwd := to_cam.normalized()
                                if absf(fwd.dot(Vector3.UP)) > 0.995:
                                                                return Vector3(-fwd.y * PI * 0.5, 0.0, 0.0)
                                return Basis.looking_at(-fwd, Vector3.UP).get_euler()


## Pile pose (grave / removed): flat, art up toward its owner.
static func pile_rotation(owner_con: int) -> Vector3:
                                return face_up_rotation(PI if owner_con == 1 else 0.0)


## Stack pose (deck / extra): flat, cover up - the piles are hidden
## information even for their owner.
static func stack_rotation() -> Vector3:
                                return face_down_rotation(PI)


## ROUND 55: the pose ROTATION a card takes in a given zone state -
## apply_pose's match arm, COMPUTE-ONLY (nothing is applied to the
## mesh). The paced transition paths (moves / POS_CHANGE / SET /
## summon refreshes) use this as the flight's / flip's rotation
## TARGET so the card's quaternion SLERPS into its new pose - a real
## transition animation - instead of the pose snapping onto the mesh
## at spawn (the owner's transition rule: "based on card transition
## states, u may add transition animations, like card flip animation,
## change position..for relatic movements").
static func pose_rotation_for(loc: int, pos_bits: int, face_up: bool,
                                owner_con: int) -> Vector3:
                                match loc:
                                                                C.LOCATION_MZONE:
                                                                                                return board_rotation(pos_bits, face_up, owner_con)
                                                                C.LOCATION_SZONE:
                                                                                                # ROUND 44: EVERY spell/trap-zone card sits VERTICAL
                                                                                                # (the card's LONG AXIS points at the opponent -
                                                                                                # portrait, like an ATK-position monster): face-up
                                                                                                # spells INCLUDING the field spell (seq 5) and the
                                                                                                # pendulum slots, and SET (face-down) spells too -
                                                                                                # cover up, long axis toward the opponent.
                                                                                                if (pos_bits & C.POS_FACEUP) != 0:
                                                                                                                                return szone_rotation(owner_con)
                                                                                                return face_down_rotation(PI if owner_con == 1 else 0.0)
                                                                C.LOCATION_DECK, C.LOCATION_EXTRA:
                                                                                                # hidden information: always cover up, art never up
                                                                                                return stack_rotation()
                                                                _:
                                                                                                # grave / banished: public piles, always art up
                                                                                                return pile_rotation(owner_con)


func apply_pose() -> void:
                                match loc:
                                                                C.LOCATION_HAND:
                                                                                                rotation = hand_rotation(face_visible)
                                                                                                _front_up = face_visible
                                                                _:
                                                                                                # ROUND 55: every non-hand pose routes through the
                                                                                                # compute-only helper (ONE source of truth for the zone
                                                                                                # poses; apply_pose stays the SNAP path)
                                                                                                rotation = pose_rotation_for(loc, pos_flag, face_visible, con)
                                                                                                _front_up = face_visible
                                refresh_face()


## Billboard projection toward the camera (the "2D hand" look of the
## old game, in pure 3D): yaw fully around so the card face points at
## the view, pitch softened so the hand still reads as held cards.
## `origin` (optional): compute the yaw from a SHARED point instead of
## the card's own position - every card of the hand then gets the EXACT
## SAME rotation (one uniform row, no per-card splay). `pitch_override`
## (optional): a shared recline angle - BOTH hands use the near row's
## angle, so the opponent's hand stands up like the player's instead of
## lying almost flat (the far row's raw camera angle is much steeper).
## ROUND 34: the caller passes the NEGATED angle for the far (cover)
## row so its vertical rotation matches the near row's world recline
## exactly (the yaw PI flip mirrors the tilt otherwise).
## ROUND 37: the clamp now reaches -1.45 rad (~83 degrees) - the risen
## camera looks down the near hand at ~70 degrees, so the old -1.05 cap
## (~60 degrees) left every hand card 10+ degrees shy of perpendicular:
## they read foreshortened, not as the flat ORTHOGONAL rectangles the
## old Tag Force games draw (the view calls this per card now - each
## hand card faces the camera exactly, whatever its slot in the row).
func billboard_toward(cam_pos: Vector3, origin := Vector3.INF, pitch_override := INF) -> void:
                                if loc != C.LOCATION_HAND:
                                                                return
                                if origin == Vector3.INF:
                                                                origin = global_position
                                var d := cam_pos - origin
                                if d.length_squared() < 0.0001:
                                                                return
                                d = d.normalized()
                                var yaw := atan2(d.x, d.z)
                                if not face_visible:
                                                                # face-down hand: show the COVER (back quad) to the camera
                                                                yaw += PI
                                var pitch := pitch_override if pitch_override != INF \
                                                                                                else clampf(-asin(clampf(d.y, -1.0, 1.0)), -1.45, -0.20)
                                rotation = Vector3(pitch, yaw, 0.0)


## Updates textures + quad visibility after pose / visibility changed.
func refresh_face() -> void:
                                if _front == null:
                                                                return
                                var mat := _front.material_override as StandardMaterial3D
                                if mat == null:
                                                                return
                                if _front_up:
                                                                if face_texture != null:
                                                                                                mat.albedo_texture = face_texture
                                                                                                mat.albedo_color = Color.WHITE
                                                                elif cover_texture != null:
                                                                                                # ROUND 46: the art failed to load (or has not
                                                                                                # arrived yet): the themed COVER is the face-up
                                                                                                # fallback, never a gray blank quad (the user's
                                                                                                # "or cover texture if failed to load related
                                                                                                # card texture" rule).
                                                                                                mat.albedo_texture = cover_texture
                                                                                                mat.albedo_color = Color(1, 1, 1, 0.92)
                                _front.visible = _front_up
                                # the state overlay stays on the VISIBLE face (round 30)
                                _refresh_state_overlay_quads(_state_overlay_mat != null \
                                                                                                and _state_overlay_mat.albedo_texture != null)


## ROUND 45: sets which face renders WITHOUT touching the rotation.
## The hand rows own their cards' rotation (the camera-plane billboard
## the view's _process loop holds) - routing a resting hand card through
## apply_pose() would snap it to the generic hand pose for a frame and
## the per-frame loop would snap it right back (the "hand cards rotated
## then back normal in a blink" glitch).
func note_face(face_up: bool) -> void:
                                _front_up = face_up
                                refresh_face()


# ============================================================
# ANIMATION (single slot per card - ordered, conflict free)
# ============================================================

## Animates to a target transform; replaces any running animation so a
## card's animations never conflict (project spec). `instant` snaps
## (realtime relayouts like splitter drags).
func animate_to(target_pos: Vector3, target_rot: Vector3, duration := 0.28, instant := false) -> void:
                                if instant:
                                                                if _tween != null and _tween.is_valid():
                                                                                                _tween.kill()
                                                                position = target_pos
                                                                rotation = target_rot
                                                                # ROUND 51: an instant relayout ENDS the flight (into its final
                                                                # state) - the completion promise resolves right here
                                                                _fire_flight_done()
                                                                return
                                _start_move_tween(target_pos, target_rot, duration, 0.0)


## ROUND 64: `rot_span` (0 < rot_span <= 1) is the FOLDED-arrival turn's
## share of the flight: the rotation slerp completes at rot_span OF THE
## POSITION'S OWN PROGRESS, so the card is already fully in its final
## orientation while it still has (1 - rot_span) of the road ahead -
## the reveal finishes strictly BEFORE the card reaches the hand
## container's edge (see hand_animator._arrival_flip_span). Default 1.0
## = rotation and position finish together (every ordinary flight).
func animate_arc_to(target_pos: Vector3, target_rot: Vector3, duration := 0.45,
                                                                rot_span := 1.0) -> void:
                                _start_move_tween(target_pos, target_rot, duration, 0.8, 0.0, rot_span)


## ROUND 47: a resort glide (MSG_SHUFFLE_HAND / hand re-slot): a smooth
## low-arc move with a per-card stagger delay - the shuffle / resort read
## (replaces the old simultaneous straight slide that snapped every card).
func animate_shuffle_to(target_pos: Vector3, target_rot: Vector3,
                                                                duration := 0.3, delay := 0.0) -> void:
                                _start_move_tween(target_pos, target_rot, duration, 0.12, delay)


## Draw-style deal: from `spawn_pos` to the target with a delay
## (staggered per card) - the movement starts after the delay.
## ROUND 64: `rot_span` is the FOLDED turn's share of the flight (see
## animate_arc_to): the deal's rotation slerp - the drawn card's
## turnover - completes at rot_span of the road, strictly BEFORE the
## card reaches the hand container's entering edge; the remaining
## (1 - rot_span) of the flight glides in the ALREADY-final orientation.
## Default 1.0 keeps the ordinary covered deal (rotation ends with the
## position) for the flows a live engine reveal owns.
func animate_deal_from(spawn_pos: Vector3, spawn_rot: Vector3, target_pos: Vector3,
                                                                target_rot: Vector3, duration := 0.42, delay := 0.0,
                                                                rot_span := 1.0) -> void:
                                if _tween != null and _tween.is_valid():
                                                                _tween.kill()
                                position = spawn_pos
                                rotation = spawn_rot
                                _base_y = target_pos.y
                                _start_move_tween(target_pos, target_rot, duration, 0.55, delay, rot_span)



## ROUND 51: the REVEAL FLIP - a pure 180-degree rotation of the card
## AROUND ITS OWN CENTER (the card stays at its hand slot; only the
## orientation turns, quaternion-slerped so the path is always the
## clean half-turn about the card's vertical axis, never an euler
## long-way-around). The face texture must already be in place BEFORE
## the flip starts (the caller gates it) - the audience side sees the
## art the moment the card passes edge-on.
func animate_flip_180(end_rot: Vector3, duration := 0.45) -> void:
                                if _tween != null and _tween.is_valid():
                                                                _tween.kill()
                                var end_q := Quaternion.from_euler(end_rot)
                                var st := {"init": false, "q": Quaternion.from_euler(rotation)}
                                var step := func(t: float) -> void:
                                                                if not st["init"]:
                                                                                                st["q"] = Quaternion.from_euler(rotation)
                                                                                                st["init"] = true
                                                                var q: Quaternion = (st["q"] as Quaternion).slerp(end_q, t)
                                                                rotation = q.get_euler()
                                _tween_target_pos = position
                                _tween_target_rot = end_rot
                                _flight_t0 = Time.get_ticks_msec()
                                _tween = create_tween()
                                _tween.set_trans(Tween.TRANS_CUBIC)
                                _tween.set_ease(Tween.EASE_IN_OUT)
                                _tween.tween_method(step, 0.0, 1.0, duration)
                                _tween.finished.connect(func() -> void:
                                                                rotation = end_rot
                                                                _fire_flight_done()
                                )


## ROUND 51: the FLIGHT-COMPLETION PROMISE. The hand-add's phase 2
## (the resort that must follow the add's phase-1 flight "directly
## after completing that animation") is queued here instead of a
## floating timer: the callback fires when the CURRENT flight really
## finishes. A flight that gets REPLACED (retargeted / re-aimed by a
## relayout or the reveal) keeps the promise alive - the callbacks ride
## the new tween and fire at ITS end; an instant snap resolves it at
## once. Exactly-once semantics: fired only from the finished handler
## or the snap, never inside a kill path (no reentrancy).
func defer_flight_done(cb: Callable) -> void:
                                if not is_animating():
                                                                cb.call()
                                                                return
                                _flight_done.append(cb)

func _fire_flight_done() -> void:
                                if _flight_done.is_empty():
                                                                return
                                var cbs := _flight_done.duplicate()
                                _flight_done.clear()
                                for cb in cbs:
                                                                cb.call()

## ROUND 51: the stuck-flight watchdog query - a flight that has been
## "running" for seconds without completing is wedged (the "frozen or
## cutted before finishing ... fixed only by new event" report). The
## view's process loop asks this every frame and snaps the card into
## its correct final state (finish_flight_now) - every animation ENDS
## in its final state, whatever interrupted it.
func flight_stuck() -> bool:
                                return is_animating() and Time.get_ticks_msec() - _flight_t0 > 4000


## ROUND 51: the watchdog's resolution - kill the wedged flight and
## land the card at its recorded target (the position it was always
## flying to), then resolve the completion promise.
func finish_flight_now() -> void:
                                if _tween != null and _tween.is_valid():
                                                                _tween.kill()
                                                                _tween = null
                                if _tween_target_pos != Vector3.ZERO:
                                                                position = _tween_target_pos
                                if _tween_target_rot != Vector3.ZERO:
                                                                rotation = _tween_target_rot
                                                                _base_y = position.y
                                _fire_flight_done()

func _start_move_tween(target_pos: Vector3, target_rot: Vector3, duration: float,
                                                                arc_height: float, delay := 0.0, rot_span := 1.0) -> void:
                                # ROUND 49: a DELAYED tween does NOT kill the running flight at
                                # creation - the flight keeps animating through the delay (a
                                # delayed resort created mid-flight used to freeze the card in
                                # mid-air for the whole delay window). Only an IMMEDIATE tween
                                # replaces the running one; a delayed one takes over from
                                # wherever the card is when its delay ends (the old flight is
                                # killed at that moment, by the first step call below).
                                var prev := _tween
                                if delay <= 0.0 and prev != null and prev.is_valid():
                                                                prev.kill()
                                # ROUND 64: the FOLDED turn's share of the road (see
                                # animate_deal_from / animate_arc_to). The deal's horizontal
                                # progress is LINEAR in the tween's parameter t (the quadratic
                                # bezier bends only the HEIGHT - x(t) = x0 + (x1 - x0) * t),
                                # so a rotation slerp driven by rt = t / rot_span completes
                                # EXACTLY when the card's x has covered rot_span of the run -
                                # the geometric edge-crossing math in
                                # hand_animator._arrival_flip_span maps 1:1 onto this. Any
                                # degenerate value falls back to the ordinary 1.0 (rotation
                                # and position finish together).
                                var span: float = float(rot_span) \
                                                                if float(rot_span) > 0.0 and float(rot_span) <= 1.0 \
                                                                else 1.0
                                _flight_t0 = Time.get_ticks_msec()
                                _tween_target_pos = target_pos
                                _tween_target_rot = target_rot
                                # ROUND 49: the flight's START is captured LAZILY - when the
                                # tween actually RUNS (after its delay), never at creation time.
                                # A delayed tween (an add's phase-2 resort glide, a staggered
                                # deal) created while the card was still on its EARLIER flight
                                # used to capture the PRE-flight position and teleport the card
                                # back the moment the delay ended ("resorting in a blink and
                                # not smooth", the round-49 report). The state rides a
                                # Dictionary (GDScript lambdas capture locals by value; a
                                # Dictionary's CONTENTS are shared with the closure) and
                                # initializes on the first step call from wherever the card
                                # REALLY is at that moment.
                                var end_q := Quaternion.from_euler(target_rot)
                                var st := {
                                                                "init": false,
                                                                "prev": prev,
                                                                "pos": position,
                                                                "rot": rotation,
                                                                "mid": position.lerp(target_pos, 0.5) + Vector3(0, arc_height, 0),
                                                                "q": Quaternion.from_euler(rotation),
                                }
                                var step := func(t: float) -> void:
                                                                if not st["init"]:
                                                                                                # the delayed take-over: the OLD flight (if any
                                                                                                # survived the delay) dies NOW, not at creation
                                                                                                var old := st["prev"] as Tween
                                                                                                if old != null and old.is_valid():
                                                                                                                                old.kill()
                                                                                                st["pos"] = position
                                                                                                st["rot"] = rotation
                                                                                                st["mid"] = (st["pos"] as Vector3).lerp(target_pos, 0.5) \
                                                                                                                                + Vector3(0, arc_height, 0)
                                                                                                st["q"] = Quaternion.from_euler(st["rot"])
                                                                                                st["init"] = true
                                                                # quadratic bezier for the arc, slerp for the rotation.
                                                                # ROUND 64: the rotation rides rt = t / span, so the
                                                                # turnover COMPLETES at `span` of the road while the
                                                                # position keeps gliding on to the slot.
                                                                var a: Vector3 = (st["pos"] as Vector3).lerp(st["mid"], t)
                                                                var b: Vector3 = (st["mid"] as Vector3).lerp(target_pos, t)
                                                                position = a.lerp(b, t)
                                                                var rt: float = clampf(t / span, 0.0, 1.0)
                                                                var q: Quaternion = (st["q"] as Quaternion).slerp(end_q, rt)
                                                                rotation = q.get_euler()
                                _tween = create_tween()
                                if delay > 0.0:
                                                                _tween.tween_interval(delay)
                                _tween.set_trans(Tween.TRANS_CUBIC)
                                _tween.set_ease(Tween.EASE_OUT)
                                _tween.tween_method(step, 0.0, 1.0, duration)
                                _tween.finished.connect(func() -> void:
                                                                position = target_pos
                                                                rotation = target_rot
                                                                _fire_flight_done()
                                )


func set_hover(on: bool) -> void:
                                _hovered = on
                                _apply_lift()


func set_focus(on: bool) -> void:
                                _focused = on
                                _apply_lift()


func _apply_lift() -> void:
                                # ROUND 44: the HOVER lift applies to HAND cards only - field
                                # cards, grave / banished / field spell / deck / extra tops stay
                                # perfectly still on hover (the user's "remove hover interaction
                                # animation from field cards and grave, banished, field spell,
                                # deck and extra deck zones"; the hover preview panel carries
                                # the feedback instead). Focus (keyboard navigation) still lifts
                                # any card - it is rare and needs the visibility.
                                var lift := 0.0
                                if _focused:
                                                                lift = FOCUS_LIFT
                                elif _hovered and loc == C.LOCATION_HAND:
                                                                lift = HOVER_LIFT
                                # write transforms ONLY on an actual change: re-writing the same
                                # position still fires a transform notification, the Area3D
                                # re-syncs and Godot's physics picking drops the hover (the
                                # enter -> exit flicker that killed the hover preview)
                                if _tween == null or not _tween.is_valid():
                                                                if not is_equal_approx(position.y, _base_y):
                                                                                                position.y = _base_y
                                # the LIFT moves the visible card body ONLY - never the picking
                                # collider: moving the Area3D while the pointer rests on it makes
                                # Godot's physics picking drop the hover (enter -> exit flicker,
                                # and the preview never stayed up)
                                if _visual != null and not is_equal_approx(_visual.position.y, lift):
                                                                _visual.position.y = lift


## Registers the resting height of the card (set by the layout).
func set_base_y(y: float) -> void:
                                _base_y = y
                                _apply_lift()


func is_animating() -> bool:
                                return _tween != null and _tween.is_valid()


## ROUND 46: the running flight's destination slot (ZERO when none).
func tween_target() -> Vector3:
                                return _tween_target_pos if is_animating() else Vector3.ZERO


## ROUND 46: re-aims a RUNNING flight at a new slot (the old slot moved:
## camera refit / perspective swing re-solved the row). The flight keeps
## its smooth course from the card's CURRENT position - never a snap.
## ROUND 54: the re-aim is a strictly FLAT, HORIZONTAL course correction
## (arc 0, was 0.25 then 0.05) - every mid-flight re-aim used to visibly
## HOP the card upward; the hand resort must read as a straight
## horizontal slide ("resorting horizontal only without any vertical
## shaking, straight horizontal").
func retarget_flight(target_pos: Vector3, target_rot: Vector3) -> void:
                                if not is_animating():
                                                                animate_to(target_pos, target_rot, 0.18)
                                                                return
                                _start_move_tween(target_pos, target_rot, 0.18, 0.0)


# ============================================================
# HIGHLIGHT
# ============================================================

func _update_highlight() -> void:
                                var mat := _glow.material_override as StandardMaterial3D
                                if _select_pulse != null and _select_pulse.is_valid():
                                                                _select_pulse.kill()
                                if picked:
                                                                # steady bright gold: this card is IN the pick set
                                                                mat.albedo_color = Color(1.0, 0.82, 0.25, 0.85)
                                elif selectable:
                                                                mat.albedo_color = Color(1.0, 0.85, 0.25, 0.45)
                                                                _select_pulse = create_tween().set_loops()
                                                                _select_pulse.tween_property(mat, "albedo_color:a", 0.15, 0.45).set_trans(Tween.TRANS_SINE)
                                                                _select_pulse.tween_property(mat, "albedo_color:a", 0.55, 0.45).set_trans(Tween.TRANS_SINE)
                                else:
                                                                mat.albedo_color = Color(1.0, 1.0, 1.0, 0.0)


## Live card-state overlay (round 29): shows the state badge texture on
## the card faces when the engine's STATUS word carries a visible state
## (negated effects / forbidden). `status` is the raw QUERY_STATUS word.
func set_state_overlay(status: int) -> void:
                                if _state_overlay_mat == null:
                                                                return
                                var badges := STATE_BADGES.badges_for_status(status)
                                var tex: Texture2D = null
                                if not badges.is_empty():
                                                                tex = badges[0]["texture"]
                                _state_overlay_mat.albedo_texture = tex
                                _state_overlay_mat.albedo_color = Color(1, 1, 1, 0.92 if tex != null else 0.0)
                                _refresh_state_overlay_quads(tex != null)


## The overlay follows the VISIBLE face: exactly ONE centered badge
## quad shows (front when the card is face-up, back otherwise).
func _refresh_state_overlay_quads(show: bool) -> void:
                                if _state_overlay_front != null:
                                                                _state_overlay_front.visible = show and _front_up
                                if _state_overlay_back != null:
                                                                _state_overlay_back.visible = show and not _front_up


## One-shot color flash (used by VFX hooks).
func flash(color: Color) -> void:
                                var mat := _glow.material_override as StandardMaterial3D
                                if _select_pulse != null and _select_pulse.is_valid():
                                                                _select_pulse.kill()
                                mat.albedo_color = Color(color.r, color.g, color.b, 0.8)
                                var tw := create_tween()
                                tw.tween_property(mat, "albedo_color:a", 0.0, 0.5).set_trans(Tween.TRANS_QUAD)
                                tw.tween_callback(func():
                                                                if selectable:
                                                                                                _update_highlight()
                                )


## Brief pile wiggle (deck shuffle feedback): rotates the card around
## its up axis and back. Never interrupts a real movement animation.
func play_wiggle(strength := 0.35, duration := 0.5) -> void:
                                if _tween != null and _tween.is_valid():
                                                                return
                                var tw := create_tween().set_loops(2)
                                tw.tween_property(self, "rotation:y", rotation.y + strength, duration * 0.25) \
                                                                                                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
                                tw.tween_property(self, "rotation:y", rotation.y - strength * 0.6, duration * 0.25) \
                                                                                                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
                                tw.tween_property(self, "rotation:y", rotation.y, duration * 0.25) \
                                                                                                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
