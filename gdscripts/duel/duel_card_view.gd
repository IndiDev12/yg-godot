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
## ROUND 66: THE FLIGHT HANDLE - the rebuilt tween system's unit of
## completion. One card owns ONE current flight; the handle carries
## the flight's own tween, its recorded targets, its OWN promise list
## and its exactly-once gate, so:
##   - a REPLACEMENT flight TRANSFERS the old handle's unresolved
##     promises to the new one (they ride the new tween - a killed
##     tween can never swallow a completion);
##   - a DELAYED flight leaves the old one running: if it completes
##     naturally during the delay, only ITS OWN promises fire - the
##     old per-CARD promise list's early-fire leak (a deferral made
##     after the delayed request firing at the OLD tween's end) is
##     gone;
##   - the animation director keeps the handle alive through a freed
##     card and fires its promises (the hand ledgers can never wedge
##     on a card freed mid-flight).
class FlightHandle extends RefCounted:
                                ## The flight's tween (null once ended).
                                var tween: Tween = null
                                ## ROUND 69: the flight's own SCHEDULED SPAN (delay + duration,
                                ## seconds, already speed-scaled) - the animation director extends
                                ## the watchdog by it, so a legitimately long cascade (a big group
                                ## stagger) is never snapped mid-flight.
                                var span_s := 0.0
                                ## The recorded destination slot + orientation.
                                var target_pos: Vector3 = Vector3.ZERO
                                var target_rot: Vector3 = Vector3.ZERO
                                ## The completion promises (see defer_flight_done).
                                var promises: Array = []
                                ## The exactly-once completion gate.
                                var resolved := false
                                ## The request stamp (the watchdog reads it).
                                var t0 := 0

                                ## EXACTLY-ONCE promise dispatch - the ONLY
                                ## completion path (natural finish, snap, lost).
                                func fire() -> void:
                                                                if resolved:
                                                                                                return
                                                                resolved = true
                                                                tween = null
                                                                var cbs := promises.duplicate()
                                                                promises = []
                                                                for cb in cbs:
                                                                                                cb.call()

                                ## A replacement TAKES OVER an unresolved
                                ## handle's promises (they ride the new
                                ## flight); the old gate closes WITHOUT
                                ## firing - a transfer, never a loss.
                                func take_promises_of(other: FlightHandle) -> void:
                                                                if other == null or other.resolved:
                                                                                                return
                                                                for cb in other.promises:
                                                                                                promises.append(cb)
                                                                other.promises = []
                                                                other.resolved = true

## ROUND 66: the card's CURRENT flight (the latest request owns the
## card; null while it rests).
var flight: FlightHandle = null

## Every unresolved live flight of this card (the current one plus any
## stray still running through a delayed take-over window - the next
## immediate request or the take-over's first step retires them).
var _live_flights: Array = []

## The cached animation director (the view owns it; a bare card with no
## view in its ancestry - the headless checks - runs untracked, exactly
## the old behavior).
var _dir: DuelTweenDirector = null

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
func animate_to(target_pos: Vector3, target_rot: Vector3, duration := 0.28,
                                instant := false, delay := 0.0) -> void:
                                if instant:
                                                                # ROUND 66: an instant relayout ends EVERY live flight (a
                                                                # delayed take-over stray included), lands the card on
                                                                # the target, then resolves each handle's promises
                                                                # EXACTLY once (the arrival ledgers drain, the gated
                                                                # settle runs). Flights the callbacks start are
                                                                # untouched - they land on their own.
                                                                for i in range(_live_flights.size() - 1, -1, -1):
                                                                                                var fh0: FlightHandle = _live_flights[i]
                                                                                                if fh0.tween != null and fh0.tween.is_valid():
                                                                                                                                fh0.tween.kill()
                                                                position = target_pos
                                                                rotation = target_rot
                                                                var fired: Array = _live_flights.duplicate()
                                                                _live_flights = []
                                                                flight = null
                                                                for fh in fired:
                                                                                                fh.fire()
                                                                return
                                # ROUND 67: the trailing delay (the MOVE BURST stagger) rides
                                # inside the ONE tracked tween (delay + flight).
                                _start_move_tween(target_pos, target_rot, duration, 0.0, delay)


## ROUND 64: `rot_span` (0 < rot_span <= 1) is the FOLDED-arrival turn's
## share of the flight: the rotation slerp completes at rot_span OF THE
## POSITION'S OWN PROGRESS, so the card is already fully in its final
## orientation while it still has (1 - rot_span) of the road ahead -
## the reveal finishes strictly BEFORE the card reaches the hand
## container's edge (see hand_animator._arrival_flip_span). Default 1.0
## = rotation and position finish together (every ordinary flight).
func animate_arc_to(target_pos: Vector3, target_rot: Vector3, duration := 0.45,
                                                                rot_span := 1.0, delay := 0.0) -> void:
                                # ROUND 67: the trailing delay (the MOVE BURST stagger) rides
                                # inside the ONE tracked tween (delay + flight).
                                _start_move_tween(target_pos, target_rot, duration, 0.8, delay, rot_span)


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
                                # ROUND 66: the deal ALWAYS takes the card over at once (the
                                # old flights die here, their unresolved promises transfer)
                                # - force_replace carries the rule even for a staggered deal
                                position = spawn_pos
                                rotation = spawn_rot
                                _base_y = target_pos.y
                                _start_move_tween(target_pos, target_rot, duration, 0.55, delay, rot_span, true)



## ROUND 51: the REVEAL FLIP - a pure 180-degree rotation of the card
## AROUND ITS OWN CENTER (the card stays at its hand slot; only the
## orientation turns, quaternion-slerped so the path is always the
## clean half-turn about the card's vertical axis, never an euler
## long-way-around). The face texture must already be in place BEFORE
## the flip starts (the caller gates it) - the audience side sees the
## art the moment the card passes edge-on.
func animate_flip_180(end_rot: Vector3, duration := 0.45) -> void:
                                # ROUND 69: the flip scales with the playback speed; at INSTANT it
                                # lands immediately (the rotation snaps, the promises fire once)
                                var scale := _view_scale()
                                if scale <= 0.005:
                                                _land_immediately(position, end_rot)
                                                return
                                duration = maxf(duration * scale, 0.016)
                                # ROUND 66: the flip replaces the running flight (its promises
                                # transfer); the pure-rotation tween rides its own handle
                                var fh := _begin_flight(position, end_rot)
                                var end_q := Quaternion.from_euler(end_rot)
                                var st := {"init": false, "q": Quaternion.from_euler(rotation)}
                                var step := func(t: float) -> void:
                                                                if not st["init"]:
                                                                                                st["q"] = Quaternion.from_euler(rotation)
                                                                                                st["init"] = true
                                                                var q: Quaternion = (st["q"] as Quaternion).slerp(end_q, t)
                                                                rotation = q.get_euler()
                                var tw := create_tween()
                                tw.set_trans(Tween.TRANS_CUBIC)
                                tw.set_ease(Tween.EASE_IN_OUT)
                                tw.tween_method(step, 0.0, 1.0, duration)
                                fh.tween = tw
                                var fh_c := fh
                                tw.finished.connect(func() -> void:
                                                                if fh_c.resolved:
                                                                                                return
                                                                rotation = end_rot
                                                                _flight_finished(fh_c)
                                )
                                _register_flight(tw, fh)


## ROUND 66: the FLIGHT-COMPLETION PROMISE - per FLIGHT now, not per
## card: the callback rides the CURRENT flight (the latest request)
## and fires at ITS end; a replaced flight's unresolved promises
## TRANSFER to the replacing one (the callbacks ride the new tween);
## an instant snap resolves everything at once. Exactly-once
## semantics: fired only from the handle's gate, never inside a kill
## path (no reentrancy).
func defer_flight_done(cb: Callable) -> void:
                                if is_animating():
                                                                flight.promises.append(cb)
                                else:
                                                                cb.call()

## ROUND 51/66: the stuck-flight watchdog query - a flight that has
## been running for seconds without completing is wedged. THE
## ANIMATION DIRECTOR's per-frame sweep is the one authority now
## (every tracked channel, not just the card slots); this query stays
## for the diagnostic panel and the bare-card fallback.
func flight_stuck() -> bool:
                                return is_animating() and Time.get_ticks_msec() - flight.t0 > 4000


## ROUND 51/66: the watchdog's / the skip pass's resolution - kill the
## wedged flight and land the card at its recorded target (the
## position it was always flying to), then resolve the completion
## promise (exactly once).
func finish_flight_now() -> void:
                                var fh := flight
                                if fh == null or fh.resolved:
                                                                return
                                if fh.tween != null and fh.tween.is_valid():
                                                                fh.tween.kill()
                                _snap_flight(fh)
                                _flight_finished(fh)
                                # ROUND 66: a take-over stray (the delayed pair's old
                                # flight) dies with the group - its own promises fire
                                # too (they must not ride a FINISHED flight), each
                                # exactly once through its own handle's gate.
                                for i in range(_live_flights.size() - 1, -1, -1):
                                                                var other: FlightHandle = _live_flights[i]
                                                                if other.tween != null and other.tween.is_valid():
                                                                                                other.tween.kill()
                                                                other.fire()
                                                                _live_flights.remove_at(i)

## ROUND 69: THE ANIMATION SPEED SCALE lookup (lazy, cached): the
## view owns the factor (the duel settings' Instant / Fast / Normal /
## Slow list); a bare card with no view in its ancestry (the headless
## checks) runs at 1.0 - the raw spans, exactly the old behavior.
var _scale_view: DuelView3D = null

func _view_scale() -> float:
                                if _scale_view != null and is_instance_valid(_scale_view):
                                                return _scale_view.anim_speed_scale
                                var node := get_parent()
                                while node != null:
                                                var dv := node as DuelView3D
                                                if dv != null:
                                                                _scale_view = dv
                                                                return _scale_view.anim_speed_scale
                                                node = node.get_parent()
                                return 1.0

## ROUND 69: the INSTANT LANDING - every flight-bearing entry point
## (animate_to / animate_arc_to / animate_shuffle_to / animate_deal_from
## / animate_flip_180) collapses to this at Instant playback: the card
## lands on its target AT ONCE and every live handle's promises fire
## EXACTLY ONCE - the completion ledgers drain, nothing visibly tweens.
func _land_immediately(target_pos: Vector3, target_rot: Vector3) -> void:
                                for i in range(_live_flights.size() - 1, -1, -1):
                                                var fh0: FlightHandle = _live_flights[i]
                                                if fh0.tween != null and fh0.tween.is_valid():
                                                                fh0.tween.kill()
                                position = target_pos
                                rotation = target_rot
                                _base_y = position.y
                                var fired: Array = _live_flights.duplicate()
                                _live_flights = []
                                flight = null
                                for fh in fired:
                                                fh.fire()

## ROUND 66: the ANIMATION DIRECTOR lookup (lazy, cached): the view
## owns the director; a bare card with no view in its ancestry (the
## headless checks) runs untracked - exactly the old behavior.
func _director() -> DuelTweenDirector:
                                if _dir != null and is_instance_valid(_dir):
                                                                return _dir
                                var node := get_parent()
                                while node != null:
                                                                var dv := node as DuelView3D
                                                                if dv != null and dv.anim != null and is_instance_valid(dv.anim):
                                                                                                _dir = dv.anim
                                                                                                return _dir
                                                                node = node.get_parent()
                                return null


## ROUND 66: opens a NEW flight - the latest request owns the card.
## `replace_now`: an IMMEDIATE replacement kills every other live
## flight and TRANSFERS its unresolved promises into the new handle;
## a DELAYED request leaves the old one running (the delayed
## take-over: the old flight animates through the delay, the new
## flight's first step kills whatever is left of it). A real flight
## also releases a tracked board-level animation on the same card
## (the attack lunge snaps back to rest first) - exactly ONE motion
## owns the transform.
func _begin_flight(target_pos: Vector3, target_rot: Vector3,
                                                                replace_now := true) -> FlightHandle:
                                var fh := FlightHandle.new()
                                fh.target_pos = target_pos
                                fh.target_rot = target_rot
                                fh.t0 = Time.get_ticks_msec()
                                flight = fh
                                _live_flights.append(fh)
                                if replace_now:
                                                                _retire_other_flights(fh)
                                var dir := _director()
                                if dir != null:
                                                                dir.kill_key(self, &"lunge")
                                return fh


## Kills every OTHER unresolved live flight of this card, transferring
## its promises into `keep` (a transfer, never a loss - a killed
## tween's completion rides the replacing flight).
func _retire_other_flights(keep: FlightHandle) -> void:
                                for i in range(_live_flights.size() - 1, -1, -1):
                                                                var fh: FlightHandle = _live_flights[i]
                                                                if fh == keep:
                                                                                                continue
                                                                if fh.resolved:
                                                                                                _live_flights.remove_at(i)
                                                                                                continue
                                                                if fh.tween != null and fh.tween.is_valid():
                                                                                                fh.tween.kill()
                                                                keep.take_promises_of(fh)
                                                                _live_flights.remove_at(i)


## The flight's completion bookkeeping (every resolution path ends
## here): the handle leaves the live list, the card's current pointer
## clears, the promises fire EXACTLY once.
func _flight_finished(fh: FlightHandle) -> void:
                                for i in range(_live_flights.size() - 1, -1, -1):
                                                                if _live_flights[i] == fh:
                                                                                                _live_flights.remove_at(i)
                                if flight == fh:
                                                                flight = null
                                fh.fire()


## The final-transform snap (the skip / watchdog / lunge-release
## paths): lands the card on the flight's recorded targets.
func _snap_flight(fh: FlightHandle) -> void:
                                if fh == null:
                                                                return
                                if fh.target_pos != Vector3.ZERO:
                                                                position = fh.target_pos
                                if fh.target_rot != Vector3.ZERO:
                                                                rotation = fh.target_rot
                                _base_y = position.y


## Registers the flight's tween with the ANIMATION DIRECTOR (the ONE
## registry the sequence barrier reads): channel flights, the final-
## transform snap for the skip / watchdog paths, and the handle's
## exactly-once promise fire as the payload - a card freed mid-flight
## can no longer wedge the hand ledgers (the director keeps the handle
## alive and fires it).
func _register_flight(tw: Tween, fh: FlightHandle) -> void:
                                var dir := _director()
                                if dir == null:
                                                                return
                                var card_ref := self
                                var fh_c := fh
                                var snap := func() -> void:
                                                                if is_instance_valid(card_ref):
                                                                                                card_ref._snap_flight(fh_c)
                                dir.track(tw, DuelTweenDirector.CH_FLIGHTS, self, snap, &"",
                                                                Callable(fh, "fire"), fh.span_s)


func _start_move_tween(target_pos: Vector3, target_rot: Vector3, duration: float,
                                                                arc_height: float, delay := 0.0, rot_span := 1.0,
                                                                force_replace := false) -> void:
                                # ROUND 69: THE SPEED SCALE - every flight's duration AND delay scale
                                # with the duel settings' playback speed (Instant / Fast / Normal /
                                # Slow); at INSTANT the flight collapses to the immediate landing
                                # (the card snaps to its target, every promise fires exactly once).
                                var scale := _view_scale()
                                if scale <= 0.005:
                                                                _land_immediately(target_pos, target_rot)
                                                                return
                                duration = maxf(duration * scale, 0.016)
                                delay = maxf(delay * scale, 0.0)
                                # ROUND 66: the flight REQUEST. An IMMEDIATE flight (no delay, or a
                                # forced replacement - the deal) takes the card over at once:
                                # every other live flight dies, its unresolved promises transfer.
                                # A DELAYED flight leaves the old one animating through the delay
                                # (the delayed take-over) and kills what is left of it at its
                                # FIRST step - from wherever the card REALLY is at that moment
                                # (the lazy start capture, ROUND 49 kept).
                                var replace_now: bool = force_replace or delay <= 0.0
                                var fh := _begin_flight(target_pos, target_rot, replace_now)
                                # ROUND 69: the flight's own scheduled span (scaled) - the director's
                                # per-entry watchdog budget (a 2.0 s stagger cascade must never snap).
                                fh.span_s = delay + duration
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
                                "retire": delay > 0.0,
                                                                "pos": position,
                                                                "rot": rotation,
                                                                "mid": position.lerp(target_pos, 0.5) + Vector3(0, arc_height, 0),
                                                                "q": Quaternion.from_euler(rotation),
                                }
                                var step := func(t: float) -> void:
                                                                if not st["init"]:
                                                                                                # ROUND 68: ONLY a DELAYED flight takes over at its first
                                                                                                # step (the old one kept animating through the delay). An
                                                                                                # IMMEDIATE flight retired the others AT CREATION - its
                                                                                                # first step runs a frame LATER, and the old code re-ran
                                                                                                # the retire there, killing a delayed take-over flight
                                                                                                # created in the SAME frame: the new request's promises
                                                                                                # transferred to the OLD flight and fired at the old
                                                                                                # tween's end (the early-fire leak; is_animating() read
                                                                                                # false while the delayed flight sat unstarted, so every
                                                                                                # waiter loop broke one frame in and callers read the
                                                                                                # hand as settled mid-take-over).
                                                                                                if st["retire"]:
                                                                                                                _retire_other_flights(fh)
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
                                var tw := create_tween()
                                if delay > 0.0:
                                                                tw.tween_interval(delay)
                                tw.set_trans(Tween.TRANS_CUBIC)
                                tw.set_ease(Tween.EASE_OUT)
                                tw.tween_method(step, 0.0, 1.0, duration)
                                fh.tween = tw
                                var fh_c := fh
                                tw.finished.connect(func() -> void:
                                                                if fh_c.resolved:
                                                                                                return
                                                                position = target_pos
                                                                rotation = target_rot
                                                                _flight_finished(fh_c)
                                )
                                _register_flight(tw, fh)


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
                                if not is_animating():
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
                                return flight != null and not flight.resolved


## ROUND 46/66: the running flight's destination slot (ZERO when none).
func tween_target() -> Vector3:
                                return flight.target_pos if is_animating() else Vector3.ZERO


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


## One-shot color flash (used by VFX hooks). ROUND 66: tracked in
## the fx channel - the skip pass can snap it out.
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
                                var dir := _director()
                                if dir != null:
                                                                var card_ref := self
                                                                var restore := func() -> void:
                                                                                                if is_instance_valid(card_ref):
                                                                                                                                card_ref._update_highlight()
                                                                dir.track(tw, DuelTweenDirector.CH_FX, self, restore, &"flash")


## Brief pile wiggle (deck shuffle feedback): rotates the card around
## its up axis and back. Never interrupts a real movement animation.
func play_wiggle(strength := 0.35, duration := 0.5) -> void:
                                # R73 - P5: the wiggle scales with the ONE speed value, and it is a
                                # TRACKED director entry now (CH_BOARD): the pile shuffle is a REAL
                                # awaited animation - the barrier (and the chain's draw dependency)
                                # sees it, and the skip pass snaps it (rule E1 of the rebuild spec).
                                var scale := _view_scale()
                                if scale <= 0.005:
                                                                return
                                duration = maxf(duration * scale, 0.016)
                                var base_rot := rotation
                                if is_animating():
                                                                return
                                var tw := create_tween().set_loops(2)
                                tw.tween_property(self, "rotation:y", rotation.y + strength, duration * 0.25) \
                                                                                                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
                                tw.tween_property(self, "rotation:y", rotation.y - strength * 0.6, duration * 0.25) \
                                                                                                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
                                tw.tween_property(self, "rotation:y", rotation.y, duration * 0.25) \
                                                                                                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
                                # R73: tracked so the barrier / skip pass see the shuffle
                                var dir := _director()
                                if dir != null and is_instance_valid(dir):
                                                                var card_ref := self
                                                                var snap := func() -> void:
                                                                                if is_instance_valid(card_ref):
                                                                                                card_ref.rotation = base_rot
                                                                dir.track(tw, DuelTweenDirector.CH_BOARD, self, snap, &"", Callable(),
                                                                                duration * 2.0)
