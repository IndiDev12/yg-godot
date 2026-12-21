# duel_scene.gd
# Root controller of the Duel scene (scenes/Duel.tscn).
#
# Layout (project spec "Dueling scene structure"): the SAME card preview
# as the deck editor + the SAME custom splitter; the other side of the
# splitter is the 3D view section (SubViewportContainer with the duel
# world) with the HUD overlaid on top of the 3D view.
#
# It owns:
#   - the DuelDriver (engine loop + prompts) and the DuelView3D (board)
#   - the EVENT TIMELINE: parsed engine events are played back IN ORDER
#     with small per-event holds, so the duel reads like a duel - turn
#     banners, phase banners, staggered draw deals, card flights - and
#     the prompt UI waits until the playback drained (no rigid scene)
#   - the HUD: avatar plates + life point bars, turn / phase, the status
#     line (top) and the PHASE BUTTON BAR between the two players' fields
#     (always visible); ROUND 38: a DYNAMIC RICH TEXT line under each
#     life bar (value + the last colored change), the LP bar itself
#     snaps (no tween), and the win / lose / draw result panel is truly
#     CENTERED
#   - the hover_on-style CARD ACTION PANEL: ROUND 38 - the HAND cards'
#     box follows the HOVER (top-centered over the card, leaves with the
#     hover); field cards keep the click popup; faceup_icon.png left the
#     box (the flip_summon / face_up_def / def_set position icons)
#   - the EMBEDDED ANIMATION VIEW (ROUND 38): the standalone transparent
#     half-size viewport - the drawbridge SUMMON animation and the
#     SHOCKWAVE ECHO ACTIVATION (see duel_anim_view.gd); chain links
#     carry the chains.png icon badge with the link number + a settle
#     flash
#   - the monster POSITION prompt shows the card itself as thumbnails
#     (face-up attack / face-up defense rotated / set cover); the
#     activate-effect yes/no prompt shows the effect card's art
#   - REPLAY PLAYBACK (ROUND 38, EDOPRO-style): every duel auto-saves a
#     record (seed + flags + the fed deck lists + every response) at its
#     finish; the Home menu's Replays browser plays it back through this
#     scene with pause / 1x-2x-4x speed controls - all animations intact
#   - pile context menus (View / Shuffle) + the horizontal PILE VIEWER
#     popup with grave / banished reasons
#   - the prompt bar (TOP of the view - the bottom belongs to the hand),
#     the video cutscene player + the VFX triggers
class_name DuelScene
extends Control

const C := preload("res://gdscripts/duel/DuelConstants.gd")

@onready var splitter: CustomSplitContainer = $Splitter
@onready var preview: PanelContainer = $Splitter/CardPreview
@onready var viewport_pane: Control = $Splitter/ViewportPane
@onready var viewport_container: SubViewportContainer = $Splitter/ViewportPane/ViewportContainer
@onready var sub_viewport: SubViewport = $Splitter/ViewportPane/ViewportContainer/DuelViewport

var driver: DuelDriver
var view: DuelView3D
var videos: DuelVideoCutscenes
## ROUND 44: THE ONE reusable duel popup (scenes/reusable_components/
## DuelPopup.tscn - duel_popup.gd). Every engine prompt UI runs through
## it: the question prompts (yes / no, options, position, the pick
## status) AND the card-list popups (select strip, chains list, pile
## activation, unselect). One instance = no popup can ever sit behind
## another popup; the old prompt bar + response popup pair duplicated
## the chrome and stacked (the round-44 "other popup behind it" report).
var popup: DuelPopup
## ROUND 45: the bottom-corner debug circle - hover it to see the
## CURRENT popup's type by the OCG API definition (message id +
## name + the popup's mode), so popup issues can be reported by
## type. Small, always present, bottom-right of the 3D pane.
var _popup_debug_circle: Button
## ROUND 46: the popup-type circle's custom hover card (instant, no
## native tooltip delay) + live-prompt tracking that keeps the info
## truthful for prompts rendering through the phase console
## (MSG_SELECT_IDLECMD / MSG_SELECT_BATTLECMD), not the popup panel.
var _popup_debug_panel: PanelContainer
var _popup_debug_label: Label
var _popup_debug_hovered := false
var _live_prompt_id := -1
var _live_prompt_player := -1
## ROUND 46: hand cards whose presentation event (a queued MSG_DRAW /
## MSG_MOVE into the hand) has not PLAYED yet - the view skips them
## so nothing pre-places a not-yet-dealt card at its hand slot (the
## draw pop-in). Fed to the view through set_pending_hand_cards.
var _pending_hand_cards: Dictionary = {}
## ROUND 57: hand cards whose LEAVING event (a queued MSG_MOVE out of
## the hand) has not PLAYED yet. The state already dropped them from
## its hand array, but their views still rest at their slots until each
## one's own flight plays. The row's solve EXCLUDES the whole group UP
## FRONT, so a run of hand-departures in one batch (a spell returning
## the whole hand to the deck, a multi-card cost, tributes) re-solves
## the row ONCE - the ONE tween-animated group the owner's order asks
## for - instead of one visible "resort" wave per card (the "resorting
## animation looped 2, 3 or even 4 times" report). Fed to the view
## through set_departing_hand_cards.
var _departing_hand_cards: Dictionary = {}
## ROUND 48: true while a hand-REVEAL notice popup waits for its OK - the
## paced timeline must not run on (the cards stay flipped until the
## player confirms; see MSG_CONFIRM_CARDS in _play_event).
var _reveal_hold := false
## ROUND 48: the side whose hand is currently revealed (the flip-back).
var _reveal_side := -1
var context_menu: DuelContextualMenu
var action_panel: DuelCardActionPanel
var pile_viewer: DuelPileViewer
var banners: DuelBannerVfx
var debug_panel: DuelDebugPanel
## ROUND 38: the EMBEDDED ANIMATION VIEW (the standalone transparent
## half-size viewport: the drawbridge summon / shockwave activate card
## animations - see duel_anim_view.gd)
var anim_view: DuelAnimView

# HUD
var hud: Control
var lp_bars := {}
var lp_labels := {}
## ROUND 38: the DYNAMIC RICH TEXT line under each life bar - the live
## LP value plus the last change (colored delta + why) in one line
var lp_rich: Array = []
var name_labels := {}
var turn_label: Label
var phase_label: Label
## ROUND 41/42: the thinking BUBBLE of each player plate - a small
## auto-hiding "I'm thinking" bubble with three animated dots that
## shows while the engine pauses awaiting THAT side's response
var _thinking_bubbles := {}
var _thinking_dots := {}
var _thinking_t := 0.0
## ROUND 41 (settings split): the duel-only settings panel
var settings_panel: DuelSettingsPanel
var status_label: Label
var result_banner: PanelContainer
var result_label: Label
## ROUND 32: the record save/discard prompt (the finish panel)
var result_save_edit: LineEdit
var record_status: Label
## ROUND 38: the save row (hidden during replay playback).
var result_save_row: HBoxContainer
var _record_discarded := false
var menu_button: Button
var local_nickname := "Player"
var opponent_nickname := "Practice Partner"
var partner_nickname := "Partner"
var duel_mode := "single"

# ---- ROUND 34: the per-side turn clock (the time-up finish state) ----
## Per-player think clock (seconds; 0 = off - set from the config's
## "time_limit"). The ACTIVE turn player's clock ticks while the duel
## runs; hitting zero ends the duel with reason 7 ("opponent timed
## out" from the winner's perspective).
var _time_limit := 0.0
var _time_left := [0.0, 0.0]
var timer_label: Label
var _ai_surrendered := false

# ---- ROUND 38: replay playback ----
## True while this duel is a REPLAY (the Home menu's Replays browser fed
## a record in): no prompts, no surrender / clocks - the recorded
## responses drive the engine, the timeline plays the animations.
var _replay_mode := false
## The replay path being played (for the HUD tag).
var _replay_path := ""
var _replay_paused := false
var _replay_speed := 1.0
var replay_speed_button: Button
var replay_pause_button: Button
var replay_label: Label

## ROUND 38: the last LP delta per side (colored rich text line).
var _lp_delta := [0, 0]
var _lp_delta_why := ["", ""]

var _lp_shown := [0, 0]
var _idle_prompt := {}      # live IDLECMD for the local player (menus)
var _battle_prompt := {}    # live BATTLECMD
var _pick_prompt := {}      # live SELECT_CARD
var _place_prompt := {}     # live SELECT_PLACE / DISFIELD
var _pick_indices: Array[int] = []
var _place_picks: Array[Dictionary] = []
## How many times the CURRENT auto-fallback prompt was auto-answered.
## A retried auto-answered prompt must never be answered the same way
## again - the core would reject it forever (MSG_RETRY loop = freeze).
var _auto_answered_count := {}
var _auto_answered_id := -1

# ---- event timeline ----
var _event_queue: Array = []
var _event_hold := 0.0
var _pending_prompt := {}   # prompt waiting for the playback to drain
var _pending_result := {}   # WIN waiting for the playback to drain
var _timeline_active := false
## ROUND 57: true while ONE event's playback coroutine is still
## RUNNING (its own internal waits included - the resolve-move gate
## that holds a spell/trap's grave flight until the effect animation
## finished). The timeline never pops the NEXT event while this is
## true: every event resolves - animation INCLUDED - before the next
## one starts (the owner's "effect resolved first and its animation
## finished before going to the next one", and the fix for the hand
## transitions playing AT THE SAME TIME as the spell card's grave
## flight - the old un-gated call let the queue run on while the move
## was still awaiting its gate, so the two animations collided).
var _event_playing := false
var _debug_refresh_accum := 0.0
## ROUND 38: the hand's hover-toggled action box - the card whose box is
## open (the box closes when its hover ends, with a grace for moving
## the pointer INTO the box to click an action).
var _hover_action_card: DuelCardView = null
var _hover_close_gen := 0

## ROUND 44: the code of the card the player is currently ACTING with -
## set on the action-box / context-menu picks (summon / set / activate /
## attack ...) and on the engine's own SUMMONING / SET / CHAINING
## events. ROUND 59: this is the GENERAL acting-card tracker only - the
## prompt thumbnails never read it (they are prompt-context gated - see
## select_flows._action_card_art).
var _action_card_code := 0

## ROUND 59: the RETIRED _effect_card_code tracker - the small
## related-card thumbnail is now gated purely by the PROMPT CONTEXT
## (see select_flows._action_card_art): a prompt's own effect-question
## code (YESNO / EFFECTYN / OPTION) or a question asked MID-RESOLUTION
## (the live chain non-empty). No stale per-action tracker can leak a
## thumbnail into a regular tribute / material / hand-limit prompt.


## ROUND 30 - the multi-round release selection (SELECT_UNSELECT_CARD):
## ritual tributes, kaiju-style releases ... The core asks ONE card at a
## time: pick (click a selectable card) -> it re-asks with that card
## moved to the picked list (click it again to take it back out); the
## Finish button (or Esc) ends the selection when the core allows it.
## One combined list (select cards first, then already-picked cards) is
## exactly how the core indexes the [1][index] answer.
var _unselect_prompt := {}
var _unselect_entries: Array = []
var _unselect_pick_glow: Array = []   # board-glow subset (select cards)

## The latest HINT_SELECTMSG decoded through the card string tables
## ("Select cards to destroy", ...) - the engine sends it right before
## the select it explains.
var _last_select_hint := ""

var _player_state_popup: PanelContainer


# ---- scene modules (split out of duel_scene.gd; the moved method
# bodies live there and reach back through their view reference) ----
const Timeline := preload("res://gdscripts/duel/scene/timeline.gd")
const EventPlayers := preload("res://gdscripts/duel/scene/event_players.gd")
const HUD := preload("res://gdscripts/duel/scene/hud.gd")
const Prompts := preload("res://gdscripts/duel/scene/prompts.gd")
const SelectFlows := preload("res://gdscripts/duel/scene/select_flows.gd")
const ViewBridge := preload("res://gdscripts/duel/scene/view_bridge.gd")
const ActionPanel := preload("res://gdscripts/duel/scene/action_panel.gd")
const PlayerPopup := preload("res://gdscripts/duel/scene/player_popup.gd")
const Navigation := preload("res://gdscripts/duel/scene/navigation.gd")
const Sequence := preload("res://gdscripts/duel/sequence/duel_sequence_controller.gd")
const PresentedHand := preload("res://gdscripts/duel/sequence/presented_hand.gd")
const PresentedStateSrc := preload("res://gdscripts/duel/state/presented_duel_state.gd")

var timeline: Timeline
var event_players: EventPlayers
## ROUND 65: THE DUEL SEQUENCE CONTROLLER - the ONE authority that
## advances ordered presentation events (the queue, the event
## lifecycle QUEUED -> PREPARING -> STATE APPLICATION -> ANIMATING ->
## WAITING -> FINALIZING -> COMPLETED, the completion barrier between
## events, the skip pass). The old flags (_event_queue / _event_playing
## / _event_hold) stay as its state surface so every call site keeps
## working.
var seq: Sequence
## ROUND 65: THE PRESENTATION HAND PROJECTION (the presentation state
## next to the authoritative gameplay state) - the ordered per-player
## hand lists of cards whose presentation events have PLAYED; every
## hand solve reads it (see sequence/presented_hand.gd).
var hand_presented: PresentedHand
## REBUILD (L3): THE PRESENTED DUEL STATE - the first-class presentation
## projection of EVERY relevant zone, mechanically folded from the
## consumed presentation instructions (the hand projection above is
## its hand zone; state/presented_duel_state.gd).
var presented: PresentedStateSrc
var hud_mod: HUD
var prompts: Prompts
var select_flows: SelectFlows
var view_bridge: ViewBridge
var action_panel_mod: ActionPanel
var player_popup: PlayerPopup
var navigation: Navigation

# ============================================================
# SETUP
# ============================================================

func _ready() -> void:
																timeline = Timeline.new(self)
																event_players = EventPlayers.new(self)
																seq = Sequence.new(self)
																hand_presented = PresentedHand.new()
																presented = PresentedStateSrc.new(hand_presented)
																hud_mod = HUD.new(self)
																prompts = Prompts.new(self)
																select_flows = SelectFlows.new(self)
																view_bridge = ViewBridge.new(self)
																action_panel_mod = ActionPanel.new(self)
																player_popup = PlayerPopup.new(self)
																navigation = Navigation.new(self)
																_apply_theme_panelling()
																_build_hud()
																_build_panels()
																# ROUND 41: the duel's own music context (files in
																# assets/audio/duel_music/ - see the duel settings panel)
																AudioManager.play_context("duel")
																var config := DuelSession.take_config()
																if not config.is_empty():
																																local_nickname = str(config.get("nickname", "Player"))

																if not DuelDriver.extension_available():
																																_show_fatal("The duel engine (gd_ocg GDExtension) is not loaded.\n"
																																																																+ "bin/libgd_ocg.so is missing for this platform - see "
																																																																+ "rust-extension/_.md for how to build it.")
																																return

																driver = DuelDriver.new()
																driver.name = "DuelDriver"
																add_child(driver)
																# ROUND 34: attach BOTH recorders right away (they exist from the
																# driver's _init) - the console shows real state even when the
																# setup below fails, instead of rendering nothing
																if debug_panel != null:
																																debug_panel.recorder = driver.debug
																																debug_panel.history = driver.history

																_start_with(config)


func _start_with(config: Dictionary) -> void:
																# ROUND 38: REPLAY playback - the Home menu's Replays browser fed a
																# record; the duel rebuilds from it (same seed / decks / flags /
																# response stream) and plays through the normal timeline with
																# NO prompts, NO clocks, NO surrender
																if not config.is_empty() and not str(config.get("replay_path", "")).is_empty():
																																_start_replay(str(config.get("replay_path", "")))
																																return
																var err := driver.setup(config)
																if err != "":
																																_show_fatal("Duel setup failed:\n%s" % err)
																																return
																if not config.is_empty():
																																local_nickname = str(config.get("nickname", "Player"))
																# ROUND 34: the per-side turn clock (0 = no time-up)
																_time_limit = maxf(0.0, float(int(config.get("time_limit", 0))))
																_time_left = [_time_limit, _time_limit]
																_ai_surrendered = false
																if timer_label != null:
																																timer_label.text = ""
																																timer_label.visible = _time_limit > 0.0
																duel_mode = driver.mode
																match duel_mode:
																																C.MODE_TAG:
																																																partner_nickname = str(config.get("partner_name", "Partner"))
																																																opponent_nickname = "Opponent team"
																																C.MODE_SELF:
																																																# both plates are the user; the deck names keep the
																																																# sides distinguishable while the view flips
																																																local_nickname = "%s (A)" % local_nickname
																																																var oppo_deck := str(config.get("opponent_deck_name", ""))
																																																opponent_nickname = "%s (B)" % (oppo_deck \
																																																																																if oppo_deck != "" \
																																																																																else str(config.get("nickname", "Player")))
																																_:
																																																opponent_nickname = str("Dummy (%s)" % str(config.get("deck_name", "deck")))

																view = DuelView3D.new(driver.state, driver.local_player)
																view.hand_presented = hand_presented
																# ROUND 69: the settings' playback speed drives the tween durations
																# (the view's speed scale) - push it before anything animates
																_refresh_anim_speed_scale()
																# ROUND 46: the driver deals the opening hands as MSG_DRAW events the
																# moment begin() runs - the state ALREADY holds them, so mark every
																# opening hand card as pending BEFORE the view builds its first
																# layout (the view then shows an empty hand until the deals fly in;
																# the old first layout placed the cards at their hand slots and they
																# "appeared in hand, disappeared, then the drawing animation played")
																_prepare_view_for_timeline()
																sub_viewport.add_child(view)
																_apply_duel_settings_to_view()

																# the debug console follows the driver's recorder from here on
																# (ROUND 34: attached already at driver creation - the success
																# path re-affirms it, harmless)
																if debug_panel != null:
																																debug_panel.recorder = driver.debug
																																debug_panel.history = driver.history

																# driver -> view / hud wiring (the timeline consumes the batches)
																driver.events_batch.connect(timeline._on_events_batch)
																driver.prompt_ready.connect(prompts._on_prompt_ready)
																driver.duel_finished.connect(player_popup._on_duel_finished)
																driver.status_text.connect(_on_status_text)
																driver.board_tag.connect(event_players._on_board_tag)

																# view -> scene wiring
																view.card_hovered.connect(view_bridge._on_card_hovered)
																view.card_clicked.connect(view_bridge._on_card_clicked)
																view.zone_clicked.connect(view_bridge._on_zone_clicked)
																view.selection_picked.connect(view_bridge._on_selection_picked)
																view.art_status.connect(action_panel_mod._on_art_status)
																# the 3D billboard phase buttons between the fields
																view.command_button_pressed.connect(hud_mod._on_phase_button)

																# (downscaled) thumbnail loads land on the 3D faces
																if not CardThumbnailLoader.small_thumbnail_loaded.is_connected(view_bridge._on_small_thumbnail_loaded):
																																CardThumbnailLoader.small_thumbnail_loaded.connect(view_bridge._on_small_thumbnail_loaded)

																videos.scan()
																_on_status_text("Starting the duel...")
																_refresh_hud_static()
																# ROUND 47: FORCED TEXTURE GATE - no duel start before the card
																# series the scene will show carries its textures (cover fallback).
																_on_status_text("Loading card art before the duel starts...")
																var _series := _known_card_series()
																await _await_card_series(_series)
																driver.begin()
																if duel_mode == C.MODE_SELF:
																																_on_status_text("You play BOTH sides - %s starts" % _side_name(driver.state.turn_player))
																elif duel_mode == C.MODE_TAG:
																																_on_status_text("Your team's turn" if driver.state.turn_player == driver.local_player
																																																																else "Opponent team's turn")
																else:
																																_on_status_text("Your move" if driver.state.turn_player == driver.local_player
																																																																else "Opponent's turn")


## ROUND 38: REPLAY PLAYBACK (EDOPRO-style): the record JSON rebuilds the
## duel exactly (seed / flags / the fed deck lists / the response
## stream) and the normal event timeline plays it - every draw, flight,
## banner and LP change animates as it happened. The engine pauses at
## each response point; _finish_timeline feeds the next recorded
## response (replay_step), so the pacing is readable and the PAUSE /
## SPEED controls work. No prompts open, no clocks tick, no surrender.
func _start_replay(path: String) -> void:
																var f := FileAccess.open(path, FileAccess.READ)
																if f == null:
																																_show_fatal("Replay could not be opened:\n%s" % path)
																																return
																var rec_text := f.get_as_text()
																f.close()
																var rec: Variant = JSON.parse_string(rec_text)
																if rec == null or not (rec is Dictionary):
																																_show_fatal("The replay file is not a valid record:\n%s" % path.get_file())
																																return
																_replay_mode = true
																_replay_path = path
																_replay_paused = false
																_replay_speed = 1.0
																var err := driver.setup_replay(rec as Dictionary)
																if err != "":
																																_show_fatal("Replay setup failed:\n%s" % err)
																																return
																duel_mode = driver.mode
																local_nickname = "%s (replay)" % str((rec as Dictionary).get("nickname", "Player"))
																opponent_nickname = "Practice Partner"
																match duel_mode:
																																C.MODE_TAG:
																																																opponent_nickname = "Opponent team"
																																C.MODE_SELF:
																																																opponent_nickname = "Player B (replay)"
																view = DuelView3D.new(driver.state, driver.local_player)
																view.hand_presented = hand_presented
																# ROUND 69: the settings' playback speed drives the tween durations
																# (the view's speed scale) - push it before anything animates
																_refresh_anim_speed_scale()
																# ROUND 46: the driver deals the opening hands as MSG_DRAW events the
																# moment begin() runs - the state ALREADY holds them, so mark every
																# opening hand card as pending BEFORE the view builds its first
																# layout (the view then shows an empty hand until the deals fly in;
																# the old first layout placed the cards at their hand slots and they
																# "appeared in hand, disappeared, then the drawing animation played")
																_prepare_view_for_timeline()
																sub_viewport.add_child(view)
																_apply_duel_settings_to_view()
																if debug_panel != null:
																																debug_panel.recorder = driver.debug
																																debug_panel.history = driver.history
																# driver -> view / hud wiring (the timeline consumes the batches)
																driver.events_batch.connect(timeline._on_events_batch)
																driver.duel_finished.connect(player_popup._on_duel_finished)
																driver.status_text.connect(_on_status_text)
																driver.board_tag.connect(event_players._on_board_tag)
																# view -> scene wiring
																view.card_hovered.connect(view_bridge._on_card_hovered)
																view.card_clicked.connect(view_bridge._on_card_clicked)
																view.zone_clicked.connect(view_bridge._on_zone_clicked)
																view.selection_picked.connect(view_bridge._on_selection_picked)
																view.art_status.connect(action_panel_mod._on_art_status)
																view.command_button_pressed.connect(hud_mod._on_phase_button)
																if not CardThumbnailLoader.small_thumbnail_loaded.is_connected(view_bridge._on_small_thumbnail_loaded):
																																CardThumbnailLoader.small_thumbnail_loaded.connect(view_bridge._on_small_thumbnail_loaded)
																_show_replay_controls()
																videos.scan()
																_on_status_text("Replay: %s" % path.get_file())
																_refresh_hud_static()
																# ROUND 47: the same forced texture gate before a replay duel starts
																await _await_card_series(_known_card_series())
																driver.begin()


## ROUND 38: the replay HUD strip (center-bottom of the pane): the REPLAY
## tag, the pause / resume toggle and the speed cycle (1x / 2x / 4x).
func _show_replay_controls() -> void:
																var bar := HBoxContainer.new()
																bar.add_theme_constant_override("separation", 8)
																bar.anchor_left = 0.5
																bar.anchor_right = 0.5
																bar.anchor_top = 1.0
																bar.anchor_bottom = 1.0
																bar.alignment = BoxContainer.ALIGNMENT_CENTER
																bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
																replay_label = Label.new()
																replay_label.text = "REPLAY"
																replay_label.add_theme_font_size_override("font_size", 12)
																replay_label.modulate = Color(1.0, 0.82, 0.35, 0.95)
																bar.add_child(replay_label)
																replay_pause_button = Button.new()
																replay_pause_button.text = "Pause"
																replay_pause_button.pressed.connect(func() -> void:
																																_replay_paused = not _replay_paused
																																replay_pause_button.text = "Resume" if _replay_paused else "Pause"
																)
																bar.add_child(replay_pause_button)
																replay_speed_button = Button.new()
																replay_speed_button.text = "Speed 1x"
																replay_speed_button.pressed.connect(func() -> void:
																																_replay_speed = 2.0 if _replay_speed == 1.0 else (4.0 if _replay_speed == 2.0 else 1.0)
																																replay_speed_button.text = "Speed %dx" % int(_replay_speed)
																)
																bar.add_child(replay_speed_button)
																# center the strip horizontally + sit it just above the pane's
																# bottom edge (the HBox sizes from its children)
																var ms := bar.get_combined_minimum_size()
																bar.offset_left = -ms.x * 0.5
																bar.offset_right = ms.x * 0.5
																bar.offset_top = -ms.y - 10.0
																bar.offset_bottom = -10.0
																hud.add_child(bar)


# ============================================================
# PANELS (prompt bar, action panel, pile menu, pile viewer)
# ============================================================

func _build_panels() -> void:
																# ROUND 44/53: THE ONE reusable duel popup, INSTANCED FROM ITS
																# TSCN (scenes/reusable_components/DuelPopup.tscn) - the canonical
																# chrome lives in the scene (every slot is editor-visible), the
																# script fetches and wires it. One instance, one chrome, no
																# stacking popups.
																var popup_scene := preload("res://scenes/reusable_components/DuelPopup.tscn")
																popup = popup_scene.instantiate() as DuelPopup
																viewport_pane.add_child(popup)
																# ROUND 54: the thin board-pick bars (zone picking / attack-target
																# status / unselect) overlay the 3D PHASE CONSOLE and follow it
																# through view-dimension changes - the anchor projects the
																# console's strip into the pane's space (see screen_map)
																popup.console_anchor = Callable(self, "_popup_console_rect")
																popup.option_picked.connect(select_flows._on_popup_option)
																popup.yes_no_picked.connect(select_flows._on_prompt_yes_no)
																popup.cancel_pressed.connect(select_flows._on_prompt_cancel)
																# ROUND 48: the reveal notice's OK - flips the revealed
																# hand back and resumes the timeline (never answers the engine)
																popup.notice_confirmed.connect(_on_reveal_notice_confirmed)
																popup.selection_cancel_requested.connect(select_flows._on_prompt_cancel)
																popup.confirm_pressed.connect(select_flows._on_prompt_confirm)
																popup.card_inspected.connect(action_panel_mod._on_pile_inspect)
																popup.selection_toggled.connect(select_flows._on_popup_selection_toggled)
																popup.selection_confirmed.connect(select_flows._on_prompt_confirm)
																popup.activation_confirmed.connect(action_panel_mod._on_pile_activation_confirmed)
																popup.summon_confirmed.connect(action_panel_mod._on_pile_summon_confirmed)
																popup.unselect_entry_picked.connect(select_flows._on_unselect_entry)
																popup.unselect_finished.connect(select_flows._on_unselect_finish)
																# ROUND 45/46: the popup-type debug circle (bottom-right corner).
																# Hover it to read EXACTLY what type of popup / prompt the OCG API
																# is asking right now (message name + id + the UI mode + whose
																# answer it wants) - so a popup problem can be reported BY TYPE.
																# ROUND 46: a CUSTOM hover card shows the info INSTANTLY (the old
																# native tooltip had a delay, and the idle / battle prompts that
																# render through the phase console - not the popup panel - made it
																# read "No popup open"; the message now tracks EVERY live prompt,
																# panel or not).
																_popup_debug_circle = Button.new()
																_popup_debug_circle.flat = true
																_popup_debug_circle.focus_mode = Control.FOCUS_NONE
																_popup_debug_circle.custom_minimum_size = Vector2(26, 26)
																var circ_style := StyleBoxFlat.new()
																circ_style.bg_color = Color(1.0, 0.82, 0.35, 0.30)
																circ_style.set_corner_radius_all(13)
																circ_style.set_border_width_all(1)
																circ_style.border_color = Color(1.0, 0.82, 0.35, 0.85)
																circ_style.set_content_margin_all(4)
																_popup_debug_circle.add_theme_stylebox_override("normal", circ_style)
																_popup_debug_circle.add_theme_stylebox_override("hover", circ_style)
																_popup_debug_circle.add_theme_stylebox_override("pressed", circ_style)
																_popup_debug_circle.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
																_popup_debug_circle.offset_left = -38.0
																_popup_debug_circle.offset_top = -38.0
																_popup_debug_circle.offset_right = -12.0
																_popup_debug_circle.offset_bottom = -12.0
																_popup_debug_circle.z_index = 55
																# the "i" glyph marks the info spot
																var circ_lbl := Label.new()
																circ_lbl.text = "i"
																circ_lbl.add_theme_font_size_override("font_size", 14)
																circ_lbl.modulate = Color(1.0, 0.86, 0.5, 0.95)
																circ_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
																circ_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
																circ_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
																circ_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
																_popup_debug_circle.add_child(circ_lbl)
																viewport_pane.add_child(_popup_debug_circle)
																# the custom hover card: instant, readable, no tooltip delay
																_popup_debug_panel = PanelContainer.new()
																var card_style := StyleBoxFlat.new()
																card_style.bg_color = Color(0.06, 0.07, 0.10, 0.95)
																card_style.set_corner_radius_all(8)
																card_style.set_border_width_all(1)
																card_style.border_color = Color(1.0, 0.82, 0.35, 0.55)
																card_style.set_content_margin_all(10)
																_popup_debug_panel.add_theme_stylebox_override("panel", card_style)
																_popup_debug_label = Label.new()
																_popup_debug_label.add_theme_font_size_override("font_size", 12)
																_popup_debug_label.modulate = Color(1.0, 0.95, 0.85, 0.98)
																_popup_debug_panel.add_child(_popup_debug_label)
																_popup_debug_panel.visible = false
																_popup_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
																_popup_debug_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
																_popup_debug_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
																_popup_debug_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
																_popup_debug_panel.offset_left = -370.0
																_popup_debug_panel.offset_right = -46.0
																_popup_debug_panel.offset_top = -140.0
																_popup_debug_panel.offset_bottom = -44.0
																_popup_debug_panel.z_index = 60
																viewport_pane.add_child(_popup_debug_panel)
																_popup_debug_circle.mouse_entered.connect(func() -> void:
																								_popup_debug_hovered = true
																								_update_popup_debug_tooltip()
																)
																_popup_debug_circle.mouse_exited.connect(func() -> void:
																								_popup_debug_hovered = false
																								_popup_debug_panel.visible = false
																)

																action_panel = DuelCardActionPanel.new()
																viewport_pane.add_child(action_panel)
																action_panel.action_chosen.connect(_on_context_action)
																# ROUND 38/44: the hover box closes once the pointer leaves the
																# box itself (the grace timer keeps it alive while inside)
																action_panel.mouse_exited.connect(func() -> void:
																																view_bridge._schedule_action_box_close()
																)

																context_menu = DuelContextualMenu.new()
																context_menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
																context_menu.action_chosen.connect(_on_context_action)
																viewport_pane.add_child(context_menu)

																pile_viewer = DuelPileViewer.new()
																viewport_pane.add_child(pile_viewer)
																pile_viewer.card_inspected.connect(action_panel_mod._on_pile_inspect)

																banners = DuelBannerVfx.new()
																viewport_pane.add_child(banners)

																# ROUND 38: the EMBEDDED ANIMATION VIEW - the standalone
																# transparent half-size viewport over the 3D pane (drawbridge
																# summons + shockwave activations; click-through, never covering
																# the whole view). Kept under the prompt bar so popups win.
																anim_view = DuelAnimView.new()
																viewport_pane.add_child(anim_view)
																anim_view.fit(viewport_pane.size)
																viewport_pane.resized.connect(func() -> void:
																																if anim_view != null and is_instance_valid(anim_view):
																																																anim_view.fit(viewport_pane.size)
																)

																videos = DuelVideoCutscenes.new()
																viewport_pane.add_child(videos)

																# the duel debug console (F12): live view of the recorder's
																# buffer - events, prompts, responses, engine logs and MIRROR
																# VERIFICATION results
																debug_panel = DuelDebugPanel.new()
																debug_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
																debug_panel.offset_left = 24.0
																debug_panel.offset_right = -24.0
																debug_panel.offset_top = 48.0
																debug_panel.offset_bottom = -40.0
																add_child(debug_panel)

																# ROUND 41 (settings split): the DUEL SETTINGS panel - built with
																# its own children IN _ready() and only ever refreshed on an
																# explicit open() (the round-40 startup crash fired refresh_state
																# from an add_child NOTIFICATION before the children existed -
																# this panel cannot crash that way by construction)
																settings_panel = DuelSettingsPanel.new()
																settings_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
																settings_panel.setting_changed.connect(_on_duel_setting_changed)
																add_child(settings_panel)


## ROUND 41: applies the persisted duel settings (zone texts, phase
## console, animation speed) to the fresh 3D view.
func _apply_duel_settings_to_view() -> void:
																if view == null:
																																return
																view.set_zone_texts_visible(int(AppSettings.get_setting("duel_zone_texts", 1)) == 1)
																view.set_phase_console_visible(int(AppSettings.get_setting("duel_phase_console", 1)) == 1)
																# ROUND 45: the 3D-view rotation / distance controls
																view.refresh_camera()


## ROUND 41: a duel setting flipped in the panel - apply the live effect.
func _on_duel_setting_changed(key: String, _value) -> void:
																match key:
																																"duel_zone_texts":
																																																if view != null:
																																																																view.set_zone_texts_visible(int(AppSettings.get_setting("duel_zone_texts", 1)) == 1)
																																"duel_phase_console":
																																																if view != null:
																																																																view.set_phase_console_visible(int(AppSettings.get_setting("duel_phase_console", 1)) == 1)
																																"duel_anim_speed":
																																																# ROUND 69: the speed list drives the TWEEN DURATIONS now
																																																# (the view's speed scale) - refresh it live
																																																_refresh_anim_speed_scale()
																																"duel_view_yaw", "duel_view_pitch", "duel_view_roll", \
																																"duel_view_zoom", "duel_view_dist", \
																																"duel_view_move_x", "duel_view_move_y", "duel_view_move_z":
																																																# ROUND 45/46: live 3D-view rig refit (rotation on all
																																																# three axes, zoom, camera-relative move)
																																																if view != null and is_instance_valid(view):
																																																																view.refresh_camera()
																																_:
																																																pass


## ROUND 69 (kept; R73 P5 restated): push the duel settings' playback
## speed into the VIEW's animation speed scale - the factor EVERY tween
## duration / delay scales through (see DuelView3D._span). Called at
## view startup and on every settings change.
func _refresh_anim_speed_scale() -> void:
																var factor := _anim_speed_factor()
																if view != null and is_instance_valid(view):
																				view.anim_speed_scale = factor
																# R73 P5: the ONE factor reaches EVERY animation surface - the
																# embedded effect / summon animations and the banners too (the old
																# design left them REAL-time; they froze the board 1.3-1.5 s each)
																if anim_view != null and is_instance_valid(anim_view):
																				anim_view.speed_scale = factor
																if banners != null and is_instance_valid(banners):
																				banners.speed_scale = factor


## R73 - P5: THE ONE SPEED VALUE. The duel settings carry a single
## "Animation speed" MULTIPLIER (the slider: 0.25x .. 3.00x; 1.0 =
## Normal). The old Instant / Fast / Normal / Slow LIST is GONE - ONE
## value drives every animation: card flights, deals, resort waves,
## flips, pile wiggles, the embedded effect / summon animations, the
## banners, the reading beats and the gates (the owner: "remove speed
## selection list instant normal fast slow, and let it only by that
## value, should all tweens and animations use it"). The DURATION
## factor every span scales by is 1 / speed.
## LEGACY migration: a stored INT 0..3 is an old list index - map it to
## the multiplier that reproduces the old factors (0.0 / 0.55 / 1.0 /
## 1.6): Instant -> 1000 (the instant / fast-forward path), Fast ->
## 1.8, Normal -> 1.0, Slow -> 0.625. The stored value is REWRITTEN as
## the float the first time it is read, so the migration runs exactly
## once per install.
func _anim_speed_value() -> float:
																var raw: Variant = AppSettings.get_setting("duel_anim_speed", 1.0)
																if raw is float:
																				var v := float(raw)
																				if v > 0.005:
																								return clampf(v, 0.05, 1000.0)
																var idx := clampi(int(raw), 0, 3)
																var mapped: float = [1000.0, 1.8, 1.0, 0.625][idx]
																AppSettings.set_setting("duel_anim_speed", mapped)
																AppSettings.save()
																return mapped


## R73 - P5: the DURATION factor of the one speed value (1 / speed).
## Speed >= 200x collapses to the INSTANT path (factor ~0) - the
## headless probes and the replay fast-forward use it; the slider's
## range never reaches it. A tiny floor keeps 1/speed finite.
func _anim_speed_factor() -> float:
																var speed := _anim_speed_value()
																if speed >= 200.0:
																				return 0.0
																return 1.0 / speed


## ROUND 41: the embedded animation view's on/off setting.
func _anim_view_on() -> bool:
																return int(AppSettings.get_setting("duel_anim_view", 1)) == 1


func _apply_theme_panelling() -> void:
																if not ThemeManager.theme_changed.is_connected(_on_theme_changed):
																																ThemeManager.theme_changed.connect(_on_theme_changed)
																preview.self_modulate = Color(1, 1, 1, 0)


func _on_theme_changed(_theme_name: String) -> void:
																preview.self_modulate = Color(1, 1, 1, 0)


func _show_fatal(message: String) -> void:
																var panel := PanelContainer.new()
																panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
																var margin := MarginContainer.new()
																margin.add_theme_constant_override("margin_left", 24)
																margin.add_theme_constant_override("margin_top", 20)
																margin.add_theme_constant_override("margin_right", 24)
																margin.add_theme_constant_override("margin_bottom", 20)
																panel.add_child(margin)
																var box := VBoxContainer.new()
																box.add_theme_constant_override("separation", 12)
																margin.add_child(box)
																var label := Label.new()
																label.text = message
																label.custom_minimum_size = Vector2(360, 0)
																label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
																box.add_child(label)
																var back := Button.new()
																back.text = "Back to Menu"
																back.pressed.connect(navigation._goto_menu)
																box.add_child(back)
																add_child(panel)
																_on_status_text("Duel unavailable")


# DUEL MODE HELPERS
# ============================================================

## Short name of one side (team) for turn lines and status texts.
func _side_name(p: int) -> String:
																if duel_mode == C.MODE_TAG:
																																if p == driver.local_player:
																																																return "Your team (%s)" % ("you" \
																																																																																if driver.state.active_duelist[p] == 0 else partner_nickname)
																																return "Opponent team (%s)" % ("A" \
																																																																if driver.state.active_duelist[p] == 0 else "B")
																return local_nickname if p == 0 else opponent_nickname


## HUD plate label for one side (team).
func _plate_name(p: int) -> String:
																if duel_mode == C.MODE_TAG:
																																if p == driver.local_player:
																																																return "%s & %s" % [local_nickname, partner_nickname]
																																return "Opponents A & B"
																return local_nickname if p == 0 else opponent_nickname


## TAG: the team's duelists just swapped decks (MSG_TAG_SWAP).
func _on_tag_swap(p: int) -> void:
																if duel_mode != C.MODE_TAG:
																																return
																_refresh_hud_static()
																if p == driver.local_player:
																																_on_status_text("Tag swap - %s takes over for your team" % partner_nickname)
																else:
																																_on_status_text("Tag swap - the opposing team switched duelists")


# ---- virtuals (engine callbacks; the bodies live in the modules) ----
func _process(delta: float) -> void:
																timeline._process(delta)

func _input(event: InputEvent) -> void:
																navigation._input(event)

func _unhandled_input(event: InputEvent) -> void:
																navigation._unhandled_input(event)

# ---- module delegators (kept reachable on the root: root code,
# signal wiring and the test probes) ----
func _build_hud() -> void:
																hud_mod._build_hud()
## ROUND 54: the projected rect of the 3D phase console in the PANE's
## pixel space - feeds the popup bars' console_anchor.
func _popup_console_rect() -> Rect2:
								if view == null or not is_instance_valid(view):
																return Rect2()
								return view.phase_console_pane_rect(viewport_pane.size)


func _prepare_view_for_timeline() -> void:
																timeline._prepare_view_for_timeline()
func _known_card_series() -> Array:
																return timeline._known_card_series()
func _await_card_series(codes: Array) -> void:
																await timeline._await_card_series(codes)
func _on_status_text(text: String) -> void:
																hud_mod._on_status_text(text)
func _refresh_hud_static() -> void:
																hud_mod._refresh_hud_static()
func _build_card_actions(card: DuelCardView) -> Array:
																return action_panel_mod._build_card_actions(card)
func _on_context_action(action_id: String, card) -> void:
																action_panel_mod._on_context_action(action_id, card)
func _auto_fallback_prompt(prompt: Dictionary) -> void:
																select_flows._auto_fallback_prompt(prompt)
func _event_delay(e: Dictionary) -> float:
																return event_players._event_delay(e)
func _play_confirm_cards(e: Dictionary) -> void:
																event_players._play_confirm_cards(e)
func _on_reveal_notice_confirmed() -> void:
																event_players._on_reveal_notice_confirmed()
func _open_pile_viewer(con: int, loc: int) -> void:
																action_panel_mod._open_pile_viewer(con, loc)
func _present_prompt(prompt: Dictionary) -> void:
																prompts._present_prompt(prompt)
func _present_unselect_prompt(prompt: Dictionary) -> void:
																select_flows._present_unselect_prompt(prompt)
func _show_result(result: Dictionary) -> void:
																player_popup._show_result(result)
func _update_popup_debug_tooltip() -> void:
																prompts._update_popup_debug_tooltip()
func _toggle_debug_panel() -> void:
																navigation._toggle_debug_panel()
