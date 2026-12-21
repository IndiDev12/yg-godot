# duel_view_3d.gd
# The 3D duel world: builds the FORMAT-DRIVEN field (monster row +
# spell/trap row of square zones; the corner columns: deck BEHIND the
# spell row with the graveyard in front of it and the BANISHED tile in
# the spell-row depth of the right column, extra deck BEHIND the spell
# row with the field zone in front of it; dedicated pendulum tiles in
# the Pendulum era, the outer spell zones double as pendulum zones in
# the Link era, extra monster zones in front of the 4th monster column
# in Link formats; 3 columns in Speed Duel), renders every board card
# as a DuelCardView, and owns the view-side mechanics:
#
#   - PILE COUNTERS: every deck / extra / grave / banished tile carries
#     a live card count; ROUND 38 - the counters AND the zone stat texts
#     (level / rank / link above, ATK / DEF below) are PROJECTED badges:
#     per frame they ride a fixed distance in front of the camera ON THE
#     VIEW RAY through their zone's projected center, so each text sits
#     exactly CENTERED over its zone through the view (no fixed-3D
#     parallax offset), and the ATK / DEF colors match the card preview
#     UI (non-active positions read darker)
#   - the PHASE BUTTONS: a custom HBox3D container sitting IN the strip
#     between the two players' fields, each button a textured BILLBOARD
#     SPRITE (Sprite3D) + Area3D picking - interactive like a regular UI
#     button; ROUND 38: the row sits nearly ON the mat (0.04 - the old
#     0.09 still read slightly floating) and the ACTIVE pill holds a
#     steady vivid tint with NO breathing scale
#   - the HAND rows: ROUND 38 - STRAIGHT rows: every card of a row shares
#     ONE rotation (the yaw from the row's center + a shared pitch), so
#     the current player's hand reads as a FLAT orthogonal strip (no
#     per-card fan / arc) while the opponent's hand stands VERTICAL with
#     the card backs square to the viewer; the rows are the custom HBox3D
#     containers (centered, compressing) and the far row's slot order is
#     PLAYER-RELATIVE (the newest card lands on THAT player's right);
#     draws deal to the row's end while the old cards slide left IN
#     PARALLEL (no shuffle but engine events)
#   - camera: the SubViewport is a WINDOW (reference-width framing);
#     ROUND 38 - the view rise dropped to 0.3 (the user's "move the 3D
#     scene down 0.5 m": the whole content sits visibly lower in frame,
#     the near hand row included) and the self-mode perspective swing is
#     INSTANT (no orbit tween - one of the jitter sources)
#   - CHAIN BADGES (ROUND 38): every live chain link shows the chains.png
#     game icon with the link's sequence number inside it, floating over
#     the handler card; the settle flash pops the resolving link
#   - DRAW / MOVE animations SPAWN AT THE SOURCE (deck top / previous
#     slot), so draws and plays read as card flights, not teleports -
#     the ONLY animations left in the 3D world (draws, card moves, and
#     the chain settle flash) per the user's no-extra-tweens rule
#   - only the TOP card of every pile is hoverable / clickable; hidden
#     information never previews
#   - hover / focus highlighting, selection glow, zone picking
#   - reveal overlay + reusable VFX playback (see duel_vfx_player.gd)
#
# The scene (Duel.tscn) hosts this under a SubViewport; the 2D HUD is a
# Control overlay in the SAME pane (life point plates, prompt bar).
class_name DuelView3D
extends Node3D


const C := preload("res://gdscripts/duel/DuelConstants.gd")


signal card_hovered(card: DuelCardView, on: bool)


signal card_clicked(card: DuelCardView)


signal zone_clicked(zone: Dictionary)


signal selection_picked(card: DuelCardView)


## A 3D billboard phase button was clicked (command ids match the
## engine's idle / battle transition commands: 6 = to battle,
## 2 = to main 2, 7 = end turn).
signal command_button_pressed(command: int)


## Card-art diagnostics: emitted once when most loaded faces fell back
## to the cover (images folder missing / wrong) - the scene turns it
## into an actionable status hint.
signal art_status(missing: int, loaded: int)


# ---- VIEW3D MODULES (split out of this file, one responsibility each;
# reached through the `view` back-reference; the root keeps all state) ----
const OutlineTex := preload("res://gdscripts/duel/view3d/outline_textures.gd")
const FieldBuilder := preload("res://gdscripts/duel/view3d/field_builder.gd")
const PhaseConsoleMod := preload("res://gdscripts/duel/view3d/phase_console.gd")
const BoardSync := preload("res://gdscripts/duel/view3d/board_sync.gd")
const PileBadges := preload("res://gdscripts/duel/view3d/pile_badges.gd")
const HandAnim := preload("res://gdscripts/duel/view3d/hand_animator.gd")
const HandLayout := preload("res://gdscripts/duel/view3d/hand_layout.gd")
const CameraRig := preload("res://gdscripts/duel/view3d/camera_rig.gd")
const SelectionMod := preload("res://gdscripts/duel/view3d/selection.gd")
const InputFocus := preload("res://gdscripts/duel/view3d/input_focus.gd")
const RevealMod := preload("res://gdscripts/duel/view3d/reveal.gd")
const BadgesMod := preload("res://gdscripts/duel/view3d/badges.gd")
const ScreenMap := preload("res://gdscripts/duel/view3d/screen_map.gd")
const VfxMod := preload("res://gdscripts/duel/view3d/vfx.gd")


## Spacing between hand cards (card edges) before compression kicks in
## (the MAX separation - kept until the visible width runs out).
## ROUND 36: 0.1 - the user's cap ("very small about 0.1m, not more").
## The row NEVER expands past this gap (the old code accidentally used
## card_w + gap as the EDGE separation - 0.68 units, wider than the card
## itself - which read as the "expanded separation" report); a row that
## would run past its width bound compresses BELOW this instead.
const HAND_PREFERRED_GAP := 0.10


# ---- MAT GEOMETRY (the far field = the near field ROTATED 180 deg) ----
## Card mesh footprint: 0.63 x 0.91 (DuelCardView.CARD_W / CARD_H).
## MAIN zones (monster / spell-trap squares): side = the card's LENGTH.
const ZONE_SIDE := 0.91


## PILE / FIELD / PENDULUM zones: exactly the card's footprint.
const ZONE_PW := 0.63


const ZONE_PD := 0.91


## Small separation between every zone of the grid.
const ZONE_GAP := 0.10


## x step between the main zone tiles of a row.
const GRID_STEP := ZONE_SIDE + ZONE_GAP


## Half-width of the 5-column grid's outer edge.
const GRID_HALF := GRID_STEP * 2.0 + ZONE_SIDE * 0.5


## Pile column x distance (outside the grid + a gap).
const COL_EDGE := GRID_HALF + ZONE_GAP + ZONE_PW * 0.5


## The CENTER strip half-depth (the phase console floats over it; the
## shared extra monster zones sit inside it). The classic 5x2 mat (the
## reference screenshot) keeps the two fields CLOSE - just the slim
## strip between them; Link-era formats widen the center only as much
## as the shared extra monster zone tiles need (see _compute_rows).
const CENTER_HALF := 0.20


## Legacy zone-size aliases (colliders / highlights).
const ZONE_W := ZONE_SIDE


const ZONE_H := ZONE_SIDE


## ROUND 36: the hand row never grows wider than the side columns' INNER
## edges - the right side of the extra deck zone to the left side of the
## main deck zone (the user's bound: "should not its horizontal dimension
## exceeding right side of extra deck zone and left side of main deck").
const HAND_ROW_MAX_W := (COL_EDGE - ZONE_PW * 0.5) * 2.0


# ---- ROW DEPTHS (per-format; computed by _compute_rows at _ready) ----
## ROUND 35 layout - the user's alignment rules, matching the reference
## screenshot exactly:
##   - the RIGHT column (banished -> graveyard -> main deck) steps
##     toward the center with the SAME edge-to-edge separation as the
##     main zones, and the MAIN DECK's CENTER sits at the BACK EDGE of
##     the last spell/trap zone (the column moves clearly FORWARD - the
##     old deck corner sat a full zone-gap + half card behind it);
##   - the LEFT column (field spell + extra deck) uses that same
##     separation, moved forward so the EXTRA DECK's back edge aligns
##     with the MAIN DECK's back edge (hence ROW_EXTRA == ROW_DECK and
##     the field spell mirrors the graveyard depth);
##   - the two 5x2 grids sit CLOSE together - just the slim phase
##     strip between them, like the reference's nearly-touching grids.
var ROW_FRONT := 0.655   # banished slot (right column's front, toward the center)


var ROW_MZONE := 0.755   # monster row depth


var ROW_SZONE := 1.765   # spell/trap row depth


var ROW_GRAVE := 1.21    # graveyard depth (the field spell mirrors it)


var ROW_DECK := 2.22     # main deck depth (the extra deck mirrors it)


var ROW_FIELD := 1.21    # field spell depth (= ROW_GRAVE)


var ROW_EXTRA := 2.22    # extra deck depth (= ROW_DECK)


var HAND_Z := 2.72       # hand row z (ROUND 43: flush with the deck's back edge - closer to the field)


## ROUND 41: the near hand row's ONE fixed recline - a straight,
## horizontal Tag-Force strip (the old camera-clamped pitch tilted the
## whole strip as the pane narrowed)
const HAND_RECLINE := -0.62


## Camera: the reference screenshot - fov 45, ~40 degrees down (the
## gentle table slope of the reference layout), look target biased
## toward the near player. ROUND 36: the SubViewport is a WINDOW, not a
## zoom driver - the framing is solved ONCE for the reference view size
## (VIEW_REF_W x VIEW_REF_H, the "custom minimum of view width"), a pane
## WIDER than the reference keeps this exact camera (the window simply
## shows more of the 3D world - no zoom in/out), and a pane NARROWER
## pushes the camera back proportionally (no zoom-out either: the field
## and the far player recede) while the NEAR hand row rides along the
## view axis so it keeps its distance from the view and its width
## shrinks with the pane. The camera also sits CAM_RISE_Y higher than
## the content without moving any of it (the near hand's bottoms crop
## below the frame edge) - see _apply_camera_pose.
const CAM_FOV := 45.0


## Hand row height (world y of both hand rows).
const HAND_Y := 0.72


var state: DuelState = null


var local_player := 0


## Which team's field sits at the NEAR side (bottom) of the view. Self
## mode flips this every turn so whoever plays is always in front.
var perspective := 0


var camera: Camera3D


var cards_root: Node3D


var field_root: Node3D


var fx_root: Node3D


var reveal_anchor: Node3D


var buttons_root: Node3D


var phase_console: Node3D = null


var phase_button_nodes := {}  # phase const -> {root, mesh, label, mat, area}


var vfx: DuelVfxPlayer = null

## ROUND 66: THE ANIMATION DIRECTOR - the rebuilt tween system's ONE
## registry (see anim/duel_tween_director.gd): every card flight, the
## attack lunge, the embedded anim view's tween and every managed
## delay (the SceneTreeTimer replacements) tracks here, so the sequence
## controller's completion barrier can never be blind to a still-
## running animation again ("animations happen at once" is dead).
var anim: DuelTweenDirector = null


var reveal: DuelRevealOverlay = null


# state card -> view, view -> state card
var _views := {}  # Dictionary<ObjectID(actually Card object), DuelCardView>


var _zone_tiles := {}  # "%d/%d/%d" -> {tile, collider, highlight}


var _pile_badges := {}  # "%d/%d" -> Label3D (centered always-on-top counters)


## ROUND 32: per-monster-zone live texts - the LEVEL / RANK at the zone
## center and the ATK / DEF line at the zone bottom (keys "%d/%d/%d").
var _zone_level_badges := {}  # "%d/%d/%d" -> Label3D (level / rank text)


var _zone_stat_badges := {}   # "%d/%d/%d" -> Label3D (the ATK text, left of the zone)


## ROUND 41: the DEF text - its own label right of the zone (the ATK / DEF
## texts are SEPARATE, smaller, and side by side now)
var _zone_def_badges := {}


## ROUND 45: the ATK / DEF line is ONE custom 3D HBox (HBox3D) per
## monster zone: [ATK] ["/"] [DEF], ZERO separation, sitting at the
## zone's LOCAL bottom edge. Keys "%d/%d/%d" (con / loc / seq).
var _zone_stat_rows := {}


## ROUND 41: the duel settings' zone-texts toggle + the phase-texture
## cache (theme duel_vfx textures; cleared on theme change)
var _zone_texts_on := true


var _phase_tex_cache := {}


## ROUND 41: the duel settings' phase-console toggle. Hiding the Node3D
## stops the rendering; the pickable flags gate the ray picking.
var _phase_console_on := true


## Pile tiles with an ACTIVATABLE card inside (round 29): the engine's
## idle / battle chain list includes cards sitting in deck / extra /
## grave / banished - those piles glow so the player knows where to
## look (keys are "%d/%d" con/loc).
var _pile_active := {}


var _pile_t := 0.0


## ROUND 38: the PROJECTED badges - every pile counter and every zone
## stat text rides a fixed distance in front of the camera ON THE VIEW
## RAY through its zone's projected center, so the text sits CENTERED
## over its zone through the view projection (not at a fixed 3D offset
## above it, which reads displaced by parallax). Entries:
## {label: Label3D, world: Vector3 (zone center), dy: float (screen
## offset, fraction of the view height)}.
var _projected_badges: Array = []


## ROUND 38: the chain-link badges - the chains.png game icon + the
## link's sequence number rendered inside it, floating over the
## chain's handler card (see show_chain_badge / settle_chain_link).
var _chain_badges: Array = []


var _focused_view: DuelCardView = null


var _hovered_view: DuelCardView = null


var _selectable_keys := {}  # card object -> true while selection mode


var _picked_keys: Array = []  # card objects currently in the pick set


var _zone_selection_flag := 0


var _zone_selection_count := 0


var _zone_selection_asked := -1


var _last_aspect := 0.0


## Caption texts (FIELD / P / EX tags) created during the field build.
var _caption_labels: Array = []


## ROUND 44 - screen offset (fraction of the view HEIGHT) from the
## zone's projected center to its LOCAL bottom edge, where the ATK /
## DEF pair sits centered (the level / rank / link text sits at the
## zone's own center - dy 0). The "local" flag on a badge flips this
## offset with the perspective so the FAR side's stats sit on ITS own
## bottom edge (the edge nearest that zone's owner).
const STAT_DY := 0.12


## Last pointer position in SubViewport coordinates (see _input).
var _last_mouse := Vector2.INF


## Last hand-plane camera depth per side (ROUND 34: detects that the
## squeeze budget moved - a camera refit / perspective swing - and
## re-solves the hand row).
var _hand_fit_depth := [0.0, 0.0]


## ROUND 36: the two hand row containers (real HBox3D nodes - one per
## side; the NEAR one rides the camera on narrower panes, keeping its
## distance from the view).
var _hand_rows: Array[HBox3D] = []


## ROUND 36: the live pane size (the SubViewport's visible rect) - the
## WINDOW whose width is compared against VIEW_REF_W (no zoom when it
## changes; only a narrower-than-reference pane recedes the camera).
var _pane_w := 0.0


var _pane_h := 0.0


## ROUND 45: true while the paced event timeline runs BEHIND the
## state (the driver applies events to the state BEFORE the scene
## plays them back). Hand cards that entered through a DRAW / MOVE
## but whose presentation event has not played yet must NOT get
## views at their final slots - they would pop into the hand and
## teleport away again when the deal flight starts (the round-45
## "card appears in hand then disappear then drawing animation"
## glitch). See set_timeline_ahead / _layout_hands.
var _timeline_ahead := false


## ROUND 46: the cards whose hand-arrival presentation event (a queued
## MSG_DRAW / MSG_MOVE-to-hand) has NOT played yet. The scene feeds this
## set; _layout_hands skips these cards WHATEVER their view state (the
## round-45 guard only skipped cards with NO view - a card that already
## had a view (its deck pile mesh) got re-purposed AT ITS HAND SLOT
## while its deal still sat in the queue: the card appeared in the hand,
## vanished when the deal teleported it back to the deck, then flew in -
## exactly the user's draw-phase report).
var _pending_hand_cards: Dictionary = {}


## ROUND 57: the hand cards whose LEAVING event (a queued MSG_MOVE out
## of the hand) has not played yet. The state already dropped them
## from its hand array; their views still rest at their slots until
## each one's own flight plays. Every hand-row solve EXCLUDES the whole
## group UP FRONT, so a run of departures in one batch re-solves the
## row ONCE (one tween-animated group), never one "resort" wave per
## card. Fed by the scene through set_departing_hand_cards.
var _departing_hand_cards: Dictionary = {}


## ROUND 65: THE PRESENTATION HAND PROJECTION (the presentation state
## next to the authoritative gameplay state) - set by the scene right
## after this view is created. The ordered per-player lists of cards
## whose presentation events have PLAYED; every hand solve reads it (the
## sequence controller maintains it - see sequence/presented_hand.gd).
## Null only for a bare view no scene wired (headless checks fall back
## to the derived filter).
var hand_presented: DuelPresentedHand = null


## ROUND 61: THE PER-CARD PILE-FLIGHT LEDGER - keyed by the card VIEW,
## each entry {"con": p, "loc": pile} is one card still IN FLIGHT toward
## that pile: the state list already gained it (the mirror applies at
## parse time) but the VIEW list - the pile badge count and the rendered
## stack - only gains it when the card's OWN tween lands
## (board_sync.register_pile_flight / _pile_flight_arrived /
## pile_inflight_to; "when its own tween ... is finished as returned to
## deck, it is removed from hand cards list and added to deck list ...
## regardless other cards in same animation of event").
var _pile_flights: Dictionary = {}


## ROUND 65: the per-pile GLOW BOXES - one 3D box mesh per glowing pile
## (set_pile_highlight), wrapping the WHOLE pile stack so an
## activatable / summonable group reads at a glance (the owner: "let
## highlighting of them as glowing box that wrapp the group to be more
## visible"). Keyed "p/loc" -> MeshInstance3D.
var _pile_glow_boxes: Dictionary = {}


## ROUND 51: retired - the add's phase-2 resort now rides the
## flight-completion promise (see board_sync.animate_move).


## ROUND 48: per-side reveal state - while true the row's resting
## rotation faces the FRONTS to the camera (a revealed hand) instead of
## the backs (see reveal_hand_cards / _hand_row_rotation).
## ROUND 49: the LIVE reveal set - the individual cards the engine
## CONFIRMED (MSG_CONFIRM_CARDS) that are currently flipped face-up to
## the viewer. Only these flip (the partial reveal); they are hoverable /
## previewable while the reveal notice waits, and their resting rotation
## is the faces-to-camera plane (see _hand_card_rotation).
var _revealed_cards: Dictionary = {}

## ROUND 51: the per-card reveal rotation while the reveal lives -
## the FACES point at the reveal's audience (the other side of the
## revealing player), so the resting loop and every re-solve hold
## exactly that orientation (see reveal.gd).
var _revealed_rots: Dictionary = {}


## ROUND 48: per-side count of markers APPENDED past the last full row
## solve (the draw / add append path). Reset by _refresh_hand_markers;
## read by _hand_slot_at's edge fallback so a missing marker never crashes
## their positions between draws.
var _appended_markers := [0, 0]


## Center points used for camera fitting (mat incl. piles + hand).
const FIELD_HALF_W := COL_EDGE + ZONE_PW * 0.5 + 0.20


var FIELD_HALF_D := 3.45


## Card-art fallback counters (cover = missing image).
var _art_missing := 0


var _art_loaded := 0


var _art_reported := false


## Card codes whose small texture was already requested (lazy faces).
var _face_requested := {}


# the module instances (created in _init; RefCounted helpers operating
# on this node's state through `view`)
var outline_tex: View3DOutlineTextures
var field_builder: View3DFieldBuilder
var console_mod: View3DPhaseConsole
var board_sync: View3DBoardSync
var pile_badges: View3DPileBadges
var hand_anim: View3DHandAnimator
var hand_layout: View3DHandLayout
var camera_rig: View3DCameraRig
var selection: View3DSelection
var input_focus: View3DInputFocus
var reveal_mod: View3DReveal
var badges_mod: View3DBadges
var screen_map: View3DScreenMap
var vfx_mod: View3DVFX


func _init(duel_state: DuelState, local: int) -> void:
																outline_tex = OutlineTex.new(self)
																field_builder = FieldBuilder.new(self)
																console_mod = PhaseConsoleMod.new(self)
																board_sync = BoardSync.new(self)
																pile_badges = PileBadges.new(self)
																hand_anim = HandAnim.new(self)
																hand_layout = HandLayout.new(self)
																camera_rig = CameraRig.new(self)
																selection = SelectionMod.new(self)
																input_focus = InputFocus.new(self)
																reveal_mod = RevealMod.new(self)
																badges_mod = BadgesMod.new(self)
																screen_map = ScreenMap.new(self)
																vfx_mod = VfxMod.new(self)
																state = duel_state
																local_player = local


## ROUND 35 - the format-dependent row depths (see the ROW_* var block
## for the full alignment rules). Runs before anything builds; the
## values only depend on the layout dictionary.
func _compute_rows() -> void:
																var em_zones := int(state.layout.get("extra_monster_zones", 0))
																var pendulum_dedicated := int(state.layout.get("pendulum_zones", 0)) > 0 \
																																																and not bool(state.layout.get("pendulum_shared", false))
																if em_zones > 0:
																																# Link era: the shared extra monster tiles (0.91 deep at
																																# z = 0) need one zone-gap of clearance from each grid
																																ROW_MZONE = ZONE_SIDE + ZONE_GAP
																else:
																																# classic mat: the monster front edge one gap past the strip
																																ROW_MZONE = CENTER_HALF + ZONE_GAP + ZONE_SIDE * 0.5
																ROW_SZONE = ROW_MZONE + ZONE_SIDE * 0.5 + ZONE_GAP + ZONE_SIDE * 0.5
																# the MAIN DECK's CENTER at the BACK EDGE of the last spell/trap
																# zone (the user's alignment rule); the column then steps toward
																# the center with the main zones' edge-to-edge separation
																ROW_DECK = ROW_SZONE + ZONE_SIDE * 0.5
																ROW_GRAVE = ROW_DECK - (ZONE_PD + ZONE_GAP)
																ROW_FRONT = ROW_GRAVE - (ZONE_PD + ZONE_GAP)
																# the EXTRA DECK's back edge aligns with the main deck's back
																# edge (same center depth); the field spell mirrors the grave
																ROW_EXTRA = ROW_DECK
																ROW_FIELD = ROW_GRAVE
																if pendulum_dedicated:
																																# the dedicated Pendulum era (pre-MR4) needs a 4th slot
																																# in the right column (banished / grave / pendulum /
																																# deck): the deck pile steps one more full slot back so
																																# nothing overlaps (its pendulum tile takes the slot the
																																# deck vacates - see _build_field)
																																ROW_DECK = ROW_GRAVE + (ZONE_PD + ZONE_GAP) * 2.0
																# ROUND 44: the row plane steps 0.30 TOWARD the field from the
																# deck's back edge (the user's round-44 report: "still need to
																# make hand cards of players closer to field") - the strip reads
																# nearly attached to the bottom of the field like the reference
																# screenshot; the near row's shared recline leans the card tops
																# over that edge and _clip_near_hand_row parks the card BOTTOMS
																# past the frame's bottom edge.
																HAND_Z = ROW_DECK + ZONE_PD * 0.5 - 0.30
																FIELD_HALF_D = HAND_Z + 0.42


func _ready() -> void:
																# ROUND 66: THE ANIMATION DIRECTOR - the rebuilt tween system's
																# ONE registry (every flight / lunge / echo / delay registers
																# here; the sequence barrier reads its channels). Created
																# FIRST so every card spawned later finds it through the
																# parent climb (DuelCardView._director).
																anim = DuelTweenDirector.new()
																anim.name = "AnimDirector"
																add_child(anim)
																# ROUND 69: the director's managed delays scale with the
																# same speed list as the flights
																anim.speed_scale = anim_speed_scale
																_compute_rows()
																_build_world()
																_build_field()
																_layout_all(true)
																# card art that lands later must reach the 3D faces directly
																# (the scene also listens - two listeners, zero missed updates)
																if not CardThumbnailLoader.small_thumbnail_loaded.is_connected(_on_thumbnail_arrived):
																																CardThumbnailLoader.small_thumbnail_loaded.connect(_on_thumbnail_arrived)
																# relayout + camera fit on every viewport resize (realtime splitter):
																# the camera refits FIRST so the hand row immediately re-solves its
																# squeeze budget against the NEW live plane distance (the _process
																# drift check catches any later camera movement as well)
																# ROUND 59: INSTANT again - the row's width-follow / compression
																# is NEVER tweened (the owner: "should not be related by tween
																# nor animation ever ... original repo of this repo didnt goet
																# that problem"): resting cards snap to the re-solved slots in
																# realtime; an in-flight card keeps its own flight (re-aimed by
																# the held-shape ride) and its group's settle lands it at the
																# CURRENT width.
																var vp := get_viewport()
																if vp != null:
																																vp.size_changed.connect(func() -> void:
																																																_fit_camera()
																																																_layout_hands(true)
																																)
																# ROUND 41: the phase-pill textures follow theme switches
																if not ThemeManager.theme_changed.is_connected(_on_theme_changed_tex):
																																ThemeManager.theme_changed.connect(_on_theme_changed_tex)


func _on_theme_changed_tex(_theme_name: String) -> void:
																_phase_tex_cache.clear()
																for phase_const in phase_button_nodes:
																																var btn := phase_button_nodes[phase_const] as Node3D
																																if btn != null:
																																																_apply_phase_visual(btn)


## Tracks the pointer in the SubViewport's own coordinates (the
## positions the SubViewportContainer forwards) - the reliable source
## for the hover-verification ray.
func _input(event: InputEvent) -> void:
																if event is InputEventMouse:
																																_last_mouse = (event as InputEventMouse).position


## Per-frame pass - the body lives in the input-focus module now (see
## process_frame in view3d/input_focus.gd; the original notes moved
## with it).
func _process(delta: float) -> void:
																input_focus.process_frame(delta)


# ============================================================
# CARD ART LOADING
# ============================================================
## Direct listener on the thumbnail loader: applies the texture to
## every matching view AND tracks how many codes fell back to the
## cover (missing image files) for the one-time art_status hint.
func _on_thumbnail_arrived(card_code: int, texture: Texture2D) -> void:
																if texture == null or texture == CardThumbnailLoader.DEFAULT_TEXTURE:
																																_art_missing += 1
																else:
																																_art_loaded += 1
																if not _art_reported and _art_missing + _art_loaded >= 8:
																																_art_reported = true
																																if _art_missing > _art_loaded:
																																																art_status.emit(_art_missing, _art_loaded)
																on_small_thumbnail_loaded(card_code, texture)


## Updates a card's face texture once its (downscaled) art finished
## loading (the lazy thumbnail pipeline).
func on_small_thumbnail_loaded(card_code: int, texture: Texture2D) -> void:
																if texture == null or texture == CardThumbnailLoader.DEFAULT_TEXTURE:
																																return
																for card in _views:
																																var view := _views[card] as DuelCardView
																																if view.code == card_code:
																																																view.face_texture = texture
																																																view.refresh_face()


## The currently hovered card view (for the preview panel).
func get_hovered() -> DuelCardView:
																return _hovered_view


## View lookup from a state card.
func view_of_card(card) -> DuelCardView:
																return _views.get(card) if _views.has(card) else null


# ---- MODULE DELEGATORS (one-line forwarders; the bodies live in
# gdscripts/duel/view3d/ - external callers, the root code and the other
# modules all go through these) ----

static func make_outline_texture() -> ImageTexture: return OutlineTex.make_outline_texture()
static func make_pill_texture(bright := 1.0, inset := false) -> ImageTexture: return OutlineTex.make_pill_texture(bright, inset)

func _build_world() -> void: field_builder._build_world()
func _build_field() -> void: field_builder._build_field()
func _set_label_box_width(lbl: Label3D, text: String) -> void: field_builder._set_label_box_width(lbl, text)
func _refresh_field_text_scales() -> void: field_builder._refresh_field_text_scales()
func _stack_position(p: int, loc: int, seq: int, _is_fixed: bool) -> Vector3: return field_builder._stack_position(p, loc, seq, _is_fixed)

func _build_phase_console() -> void: console_mod._build_phase_console()
func _order_phase_console() -> void: console_mod._order_phase_console()
func _apply_phase_visual(btn: Node3D) -> void: console_mod._apply_phase_visual(btn)
func set_phase_button_states(phase: int, allow_bp: bool, allow_m2: bool, allow_ep: bool) -> void: console_mod.set_phase_button_states(phase, allow_bp, allow_m2, allow_ep)
func set_phase_console_visible(on: bool) -> void: console_mod.set_phase_console_visible(on)
func set_zone_texts_visible(on: bool) -> void: console_mod.set_zone_texts_visible(on)
func _resolve_em_zone(phys: int) -> Dictionary: return console_mod._resolve_em_zone(phys)

func sync_from_events(events: Array) -> void: board_sync.sync_from_events(events)
func _state_card_at(con: int, loc: int, seq: int) -> DuelState.Card: return board_sync._state_card_at(con, loc, seq)
func animate_draw(e: Dictionary) -> void: board_sync.animate_draw(e)
func animate_move(e: Dictionary) -> void: board_sync.animate_move(e)
## ROUND 56: returns the pose transition's duration (seconds) - the
## event layer sequences the embedded summon animation behind a flip.
func refresh_card(con: int, loc: int, seq: int) -> float: return board_sync.refresh_card(con, loc, seq)
func _sync_board(animating: Dictionary) -> void: board_sync._sync_board(animating)
func _face_visible(card, loc: int) -> bool: return board_sync._face_visible(card, loc)
func _update_view_flags(card, view: DuelCardView) -> void: board_sync._update_view_flags(card, view)
func _ensure_view(card) -> DuelCardView: return board_sync._ensure_view(card)
func _blocking_face_texture(code: int) -> Texture2D: return board_sync._blocking_face_texture(code)
func _ensure_face(cview: DuelCardView) -> void: board_sync._ensure_face(cview)
func _ready_face_texture(code: int) -> Texture2D: return board_sync._ready_face_texture(code)
func _ensure_face_noblock(cview: DuelCardView) -> void: board_sync._ensure_face_noblock(cview)

## ROUND 51: the STATE CARD behind a view, by IDENTITY (the reverse
## of _views) - the hover preview reads the card's live values
## through this, never through a (con, loc, seq) that a reorder in
## the meantime may have re-pointed at a different card (the
## "preview shows the info of other card in hand" bug).
func state_card_of(cview: DuelCardView):
																if cview == null:
																																return null
																for card in _views:
																																if _views[card] == cview:
																																																return card
																return null

func set_pile_highlight(con: int, loc: int, on: bool) -> void: pile_badges.set_pile_highlight(con, loc, on)
func _animate_pile_glows() -> void: pile_badges._animate_pile_glows()
func _mark_pile(p: int, loc: int) -> void: pile_badges._mark_pile(p, loc)
func _update_pile_badges() -> void: pile_badges._update_pile_badges()
func _update_zone_stat_badges() -> void: pile_badges._update_zone_stat_badges()
## ROUND 61: the per-card PILE-FLIGHT LEDGER - a card still in the air
## toward a pile is NOT yet in that pile's view list (the badge count
## holds until the card's own tween lands); returns true when it took
## the registration (a pile destination), false for the field zones.
func register_pile_flight(con: int, loc: int, cview: DuelCardView) -> bool: return board_sync.register_pile_flight(con, loc, cview)
## ROUND 61: how many cards are still IN FLIGHT toward (con, loc)'s pile.
func pile_inflight_to(con: int, loc: int) -> int: return board_sync.pile_inflight_to(con, loc)

## ROUND 67: the QUEUED-SHUFFLE side flags - true while a
## MSG_SHUFFLE_HAND for side p sits UN-PLAYED in the sequence queue.
## Every hand-row solve / close / settle / generic layout pass holds
## the row's CURRENT shape while one is up (the shuffle's own 3-phase
## gather+deal owns the NEXT shape - an eager wave now reads as the
## resort "looping" after a hand-leaving effect that shuffles).
## Maintained by the sequence controller: recomputed from the live
## queue at every batch enqueue and every pop.
var _shuffle_pending_side := [false, false]


func set_shuffle_pending(p: int, flag: bool) -> void:
								if p >= 0 and p <= 1:
																_shuffle_pending_side[p] = flag


func shuffle_pending(p: int) -> bool:
								if p < 0 or p > 1:
																return false
								return bool(_shuffle_pending_side[p])

## R73 - SH6: per-side QUEUED-CONFIRM markers. A MSG_CONFIRM_CARDS
## (a reveal of side p's hand cards) still UN-PLAYED in the queue holds
## the row's displacement: the arrival lands at the append edge and no
## solve / settle regroups the row until the reveal played (the owner:
## "should be added then revealed and after confirmation the hand
## shuffling"). Maintained by the sequence controller next to the
## shuffle flags.
var _confirm_pending_side := [false, false]


func set_confirm_pending(p: int, flag: bool) -> void:
								if p >= 0 and p <= 1:
																_confirm_pending_side[p] = flag


func confirm_pending(p: int) -> bool:
								if p < 0 or p > 1:
																return false
								return bool(_confirm_pending_side[p])



## ROUND 67: the GROUP-MOVE STAGGER setting (seconds between the
## consecutive flights of one move group - a cascade; 0 = everything
## at once). The user-adjustable knob behind the move bursts, the
## catch-up glides and the catch-up arcs.
## ROUND 69: the range runs to 2.0 s (the owner: "should be range
## higher, so make max is 2.0s instead of 0.3s") - a real cascade
## pace for big multi-card moves. The watchdog / barrier bounds
## follow the span (each tracked tween carries its own schedule).
func _move_stagger() -> float:
								return clampf(float(AppSettings.get_setting("duel_move_stagger", 0.08)), 0.0, 2.0)


## ROUND 69: THE ANIMATION SPEED SCALE - the duel settings' playback
## speed list (Instant / Fast / Normal / Slow -> 0 / 0.55 / 1 / 1.6)
## now drives the DURATIONS of the tween system itself, not just the
## pacing holds: every card flight, glide, deal, resort and managed
## delay scales its span through _span(); at INSTANT the flights SNAP
## (the card lands at once and its completion promises fire exactly
## once - nothing visibly tweens). Maintained by the scene
## (duel_scene._refresh_anim_speed_scale) at startup and on every
## settings change; 1.0 for a bare view (headless checks). The setter
## pushes the factor into the ANIMATION DIRECTOR too (its managed
## delays scale by the same list).
var anim_speed_scale := 1.0:
		set(v):
				anim_speed_scale = v
				if anim != null and is_instance_valid(anim):
						anim.speed_scale = v


## One span in the CURRENT speed scale. Instant (0) collapses to a
## snap at the flight layer; everything else scales linearly.
func _span(t: float) -> float:
								return maxf(t * anim_speed_scale, 0.0)


func _anim_scale_is_instant() -> bool:
								return anim_speed_scale <= 0.005


func resort_hand(p: int, delay := 0.0) -> void: hand_anim.resort_hand(p, delay)
## REBUILD (Q5): the LOCAL side's MSG_SHUFFLE_HAND - the light reorder
## glide (the engine's exact permutation, never an invented order)
func glide_hand_reorder(p: int, delay := 0.0) -> void: hand_anim.glide_hand_reorder(p, delay)
func recenter_hand(p: int, delay := 0.0) -> void: hand_anim.recenter_hand(p, delay)
## ROUND 60: the PARALLEL REALTIME GROUP SOLVES - the ONE wave of each
## hand-layout-changing event, fired at the INSTANT its own flights
## start (the drawing / the arrangement / the gap-close run as ONE
## tween-animated group, in realtime). Both are held while queued hand
## departures still sit un-flown in the row (the conflict rules).
## ROUND 69: `extra` = the still-queued arrival members of the same
## burst - the marker solve runs for the FINAL width at the FIRST
## member's flight (idempotent at the later members), so the row
## rearranges the instant the first card starts, never after the last.
func parallel_arrival_solve(p: int, exclude: Array, extra := 0) -> void: hand_anim.parallel_arrival_solve(p, exclude, extra)
func parallel_departure_close(p: int) -> void: hand_anim.parallel_departure_close(p)
## ROUND 60: the HELD-ROW APPEND SLOT - the flight target for an
## arrival batch whose row is HELD (queued hand departures still sit
## un-flown behind the arrival's event); the LAST leaver's parallel
## close later pulls the whole row in ONE wave.
func append_batch_slot(p: int, k: int, batch_n: int, resting_n: int) -> Vector3: return hand_anim.append_batch_slot(p, k, batch_n, resting_n)
func _refresh_stat_row_orders() -> void: hand_anim._refresh_stat_row_orders()
func play_shuffle_wiggle(p: int, shortened := false) -> void: hand_anim.play_shuffle_wiggle(p, shortened)
func _refresh_hand_markers(p: int, n: int) -> void: hand_anim._refresh_hand_markers(p, n)
func _refresh_hand_row_budget(p: int) -> void: hand_anim._refresh_hand_row_budget(p)
func _hand_slot_at(p: int, i: int, n: int) -> Vector3: return hand_anim._hand_slot_at(p, i, n)
func _hand_marker_x(p: int, i: int, n: int, row: HBox3D) -> float: return hand_anim._hand_marker_x(p, i, n, row)
func _hand_stack_step(p: int) -> Vector3: return hand_anim._hand_stack_step(p)
## ROUND 54: the PRESENTED hand cards (their DRAW / MOVE event played) -
## pending arrivals are excluded; the presented INDEX of one card (-1
## while it is still pending).
func presented_hand_cards(p: int) -> Array: return hand_anim.presented_hand_cards(p)
func presented_hand_index(p: int, card) -> int: return hand_anim.presented_hand_index(p, card)
## ROUND 65: the RIDING projection (solve members + the still-sitting
## leavers) - the held-row ride moves exactly these.
func presented_riding_cards(p: int) -> Array: return hand_anim.presented_riding_cards(p)
## ROUND 56: the ARRIVAL FLIGHT-GROUP LEDGER - the row's arrivals are
## ONE tween-animated group; the group's completion runs the ONE SETTLE
## (the single resort wave; and is flushed at the timeline drain). The
## board paths register / forget members. ROUND 59: the DEPARTURE group
## is the symmetric ledger for hand exits; `settle_hand_row` is the ONE
## wave's gate (queued events / active groups hold it).
func register_hand_arrival(p: int, cview: DuelCardView) -> void: hand_anim.register_hand_arrival(p, cview)
func register_hand_departure(p: int, cview: DuelCardView) -> void: hand_anim.register_hand_departure(p, cview)
func forget_arrival(p: int, cview: DuelCardView) -> void: hand_anim.forget_arrival(p, cview)
func flush_arrival_group(p: int) -> void: hand_anim.flush_arrival_group(p)
func settle_hand_row(p: int) -> void: hand_anim._settle_hand_row(p)
func is_arrival_in_flight(p: int, cview: DuelCardView) -> bool: return hand_anim.is_arrival_in_flight(p, cview)
func arrival_group_size(p: int) -> int: return hand_anim.arrival_group_size(p)

## ROUND 59: is ANY tracked card flight (a move tween on a card view)
## still in the air? The paced event playback awaits this going FALSE
## before an event counts as finished: one event's animations - every
## tween of its tween-animated GROUP, the settle wave included - fully
## complete before the next event starts (an ordered series of events,
## never parallel; no tween cancellations between events).
func any_card_flight_alive() -> bool:
								for k in _views:
																var v := _views[k] as DuelCardView
																if v != null and is_instance_valid(v) and v.is_animating():
																								return true
								return false

## ROUND 65: the sequence controller's SKIP pass - every in-flight card
## snaps to its recorded FINAL transform (its own completion promise
## resolves, so the ledgers drain through their normal callbacks and the
## gated settle still runs exactly once). A canceled animation reports
## its outcome; the queue can never hang on a dead signal.
func snap_all_flights() -> void:
																for k in _views:
																		var v := _views[k] as DuelCardView
																		if v != null and is_instance_valid(v) and v.is_animating():
																				v.finish_flight_now()

func _layout_hands(instant := true) -> void: hand_layout._layout_hands(instant)
func _plane_depth(p: int) -> float: return hand_layout._plane_depth(p)
func set_pending_hand_cards(pending: Dictionary) -> void: hand_layout.set_pending_hand_cards(pending)
func set_departing_hand_cards(departing: Dictionary) -> void: hand_layout.set_departing_hand_cards(departing)
func set_timeline_ahead(ahead: bool) -> void: hand_layout.set_timeline_ahead(ahead)
func _layout_all(instant := true) -> void: hand_layout._layout_all(instant)

func refresh_camera() -> void: camera_rig.refresh_camera()
func _camera_state() -> Dictionary: return camera_rig._camera_state()
func _fit_camera() -> void: camera_rig._fit_camera()
func set_perspective(p: int, _animate := true) -> void: camera_rig.set_perspective(p, _animate)

func set_selectable_cards(refs: Array) -> void: selection.set_selectable_cards(refs)
func set_zone_selection(flag: int, count: int, for_player: int = -1) -> void: selection.set_zone_selection(flag, count, for_player)
func clear_selection() -> void: selection.clear_selection()
func set_picked_cards(refs: Array) -> void: selection.set_picked_cards(refs)

func _on_card_hovered(card: DuelCardView, on: bool) -> void: input_focus._on_card_hovered(card, on)
func _on_card_clicked(card: DuelCardView) -> void: input_focus._on_card_clicked(card)
func zone_pickable(con: int, loc: int, seq: int) -> bool: return input_focus.zone_pickable(con, loc, seq)
func _focusable_views() -> Array: return input_focus._focusable_views()
func focus_next() -> void: input_focus.focus_next()
func focus_previous() -> void: input_focus.focus_previous()
func focus_direction(dir_screen: Vector2) -> void: input_focus.focus_direction(dir_screen)
func trigger_focused() -> void: input_focus.trigger_focused()

func _hand_row_rotation(p: int, row: HBox3D) -> Vector3: return reveal_mod._hand_row_rotation(p, row)
func _hand_card_rotation(p: int, card, row: HBox3D) -> Vector3: return reveal_mod._hand_card_rotation(p, card, row)
func reveal_hand_cards(p: int, refs: Array, tagged: Array = []) -> float:
																return reveal_mod.reveal_hand_cards(p, refs, tagged)
func unreveal_hand_cards(p: int) -> float: return reveal_mod.unreveal_hand_cards(p)
func _hand_rest_rotation(p: int) -> Vector3: return reveal_mod._hand_rest_rotation(p)
## R73 - T4: re-face side p's hand after a perspective swing (the swing
## path calls it for BOTH rows - see camera_rig.set_perspective).
func _refresh_hand_faces(p: int) -> void: reveal_mod.refresh_hand_faces(p)

func _update_projected_badges() -> void: badges_mod._update_projected_badges()
func show_chain_badge(loc: Dictionary, link: int) -> void: badges_mod.show_chain_badge(loc, link)
func settle_chain_link(link: int) -> void: badges_mod.settle_chain_link(link)
func remove_chain_badge(link: int) -> void: badges_mod.remove_chain_badge(link)
func clear_chain_badges() -> void: badges_mod.clear_chain_badges()

func _screen_pos(view: DuelCardView) -> Vector2: return screen_map._screen_pos(view)
func world_to_pane(view: DuelCardView, pane_size: Vector2) -> Vector2: return screen_map.world_to_pane(view, pane_size)
func card_top_pane(view: DuelCardView, pane_size: Vector2) -> Vector2: return screen_map.card_top_pane(view, pane_size)
func pile_pane_point(con: int, loc: int, pane_size: Vector2) -> Vector2: return screen_map.pile_pane_point(con, loc, pane_size)
## ROUND 54: the 3D phase console's projected on-pane rect (the thin
## board-pick bars overlay it and follow it on view-dimension changes).
func phase_console_pane_rect(pane_size: Vector2) -> Rect2: return screen_map.phase_console_pane_rect(pane_size)

func play_vfx(event: StringName, card: DuelCardView) -> void: vfx_mod.play_vfx(event, card)
func show_reveal(code: int, kind: StringName) -> void: vfx_mod.show_reveal(code, kind)
func play_attack(attacker: Dictionary, target: Dictionary) -> void: vfx_mod.play_attack(attacker, target)
func play_battle_result(bd_attacker: int, bd_target: int, attacker: Dictionary, target: Dictionary) -> void: vfx_mod.play_battle_result(bd_attacker, bd_target, attacker, target)
