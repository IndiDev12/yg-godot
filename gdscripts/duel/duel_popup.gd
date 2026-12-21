# duel_popup.gd
# THE reusable duel popup control node
# (scenes/reusable_components/DuelPopup.tscn).
#
# ROUND 44 - the user's ask: "for better maintaince and early
# discovering of popup issues, make a reusable tscn as reusable
# control node of popup, that has modes based on event message, amd
# switch of collapseability, and use card cover texture to visualize
# where could be a card thumbnail(s) and how it looks".
#
# ONE component owns the CANONICAL POPUP CHROME for EVERY engine
# prompt UI. The old duel_prompt_panel.gd + duel_response_popup.gd
# duplicated this chrome, and the duplication bred the round-44 bug
# batch - the art row that leaked between prompts ("a played card's
# thumbnail stuck in any popup after, even a third thumbnail in the
# monster summon position selection"), the collapse whose EXPAND
# branch never showed the content again ("a popup when uncollapsed is
# hidding all card thumbails and conformation button"), the thumbnails
# that arrived after the popup ("card thumbnails ... sometimes
# missing") and the popups stacking behind popups. All four died with
# the merge: content is CLEARED per show, the expand restores EVERY
# sub-panel, thumbnails use the BLOCKING art fetch (the cover is the
# placeholder wherever the art is missing), and the scene runs exactly
# ONE popup instance - no popup can ever sit behind another.
#
# CANONICAL LAYOUT (top to bottom):
#       title row:  [title] [Pass] [collapse chevron]   (no thumbnail)
#       content:    the horizontal CARD STRIP or the vertical EFFECT
#                   LIST (one scroll, the inactive container detached)
#                   or the plain BUTTONS row (yes / no / options /
#                   the position prompt's thumbnail buttons)
#       note box:   the boxed hint line
#       footer:     the running count + Cancel + Confirm
#
# MODES (one per engine message family - see the Mode enum).
# COLLAPSE: the slim bar (short title + expand) parks at the view
# center; EVERYTHING else hides; expanding restores it all.
# `allow_collapse` is the per-instance switch.
# THUMBNAILS: every thumbnail slot uses CardThumbnailLoader's BLOCKING
# fetch, so the art (or the themed card COVER when the file is
# missing) is on the entry BEFORE the popup opens - the cover
# visualizes exactly where a card thumbnail sits and how it looks.
# TITLE: ROUND 45 - no thumbnail chip beside the title (any mode), the
# title never trims (autowrap), every popup centers EXACTLY in the view
# (the smart positioning is retired), an empty chains list hides the
# picking section, and the gold selection frame draws ON TOP of the
# entry's click button. The scene tags each popup with its OCG API
# message type (message_type) for the bottom-corner debug circle.
#
# MODULE SPLIT (this refactor, ZERO behavior change): the behavior
# lives in the gdscripts/duel/popup/ modules (RefCounted objects
# holding a `view` back-reference to this node) - popup/modes.gd
# (mode management), popup/questions.gd (question modes),
# popup/card_lists.gd (card-list modes), popup/pick_state.gd (pick
# state), popup/entries.gd (entry widgets) and popup/layout.gd
# (collapse / placement / feedback). The ROOT keeps the class header,
# the signals, the consts, ALL member state, the virtuals (_ready
# builds the chrome once) and one-line delegators for every moved
# method, so the external API (duel_scene.gd, the tests, the .tscn)
# is EXACTLY unchanged.
@tool
class_name DuelPopup
extends PanelContainer

# ---- question-mode signals (MSG_SELECT_YESNO / EFFECTYN / OPTION /
# ---- POSITION / the pick-status flow)
signal option_picked(index: int)
signal yes_no_picked(yes: bool)
signal cancel_pressed
signal confirm_pressed
signal made_choice
## ROUND 48: a purely informational notice (the hand-reveal confirm) -
## answered ONLY by its OK button, NEVER sent to the engine.
signal notice_confirmed

# ---- card-list-mode signals (SELECT_CARD family / CHAINS / piles)
signal card_inspected(code: int)
signal selection_toggled(index: int, selected: bool)
signal selection_confirmed()
signal selection_cancel_requested()
signal activation_confirmed(index: int)
## ROUND 65: the pile SUMMON pick's answer - the picked entry's index
## into the live idle prompt's SPSUMMONABLE list (command 1). The
## activation-strip chrome serves both flows; the ENTRY's kind decides
## which signal the pick emits ("spsummon" vs the default "activate").
signal summon_confirmed(index: int)
signal unselect_entry_picked(global_index: int)
signal unselect_finished()

## The popup's MODES, one per engine message family.
enum Mode {
				MODE_TEXT,         # plain question line + note
				MODE_YESNO,        # MSG_SELECT_YESNO / MSG_SELECT_EFFECTYN
				MODE_OPTION,       # MSG_SELECT_OPTION / MSG_SELECT_POSITION
				MODE_PICK_STATUS,  # board-only picks / MSG_SELECT_PLACE / DISFIELD
				MODE_SELECT,       # MSG_SELECT_CARD / TRIBUTE / SUM (thumbnail strip)
				MODE_CHAINS,       # MSG_SELECT_CHAIN (vertical effect list)
				MODE_ACTIVATE,     # the pile activation pick (one click answers)
				MODE_UNSELECT,     # MSG_SELECT_UNSELECT_CARD (multi-round release)
}

## The title chip API is RETAINED for compatibility but the chip is
## GONE (round 45): the "card of that action" thumbnail beside the
## title never shows anymore - the response / chains / select popups
## and the non-card action prompts all render the TITLE ALONE (the
## user's round-45 rules: the "other player may respond" popup and
## every picking / non-card-action popup carry no small thumbnail
## beside the title).
const ART_W := 132
const ART_H := 192
## ROUND 53: the compact strip-bar entry size is RETIRED - every
## SELECT-family popup renders the SAME full-size 132x192 thumbnails
## as the other popups (the owner: "its card thumbnails same size in
## other popups").

const C := preload("res://gdscripts/duel/DuelConstants.gd")
# the card-state overlay badge generator (negated / forbidden textures)
const STATE_BADGES := preload("res://gdscripts/duel/duel_state_badges.gd")

# ---- the behavior modules (see the MODULE SPLIT note above); the
# ---- root preloads them and hands each one a `view` = self. The
# ---- modules NEVER preload this root - they type `view` through the
# ---- global class_name only, so there is no preload cycle.
const Modes := preload("res://gdscripts/duel/popup/modes.gd")
const Questions := preload("res://gdscripts/duel/popup/questions.gd")
const CardLists := preload("res://gdscripts/duel/popup/card_lists.gd")
const PickState := preload("res://gdscripts/duel/popup/pick_state.gd")
const Entries := preload("res://gdscripts/duel/popup/entries.gd")
const Layout := preload("res://gdscripts/duel/popup/layout.gd")

var modes: Modes
var questions: Questions
var card_lists: CardLists
var pick_state: PickState
var entries: Entries
var layout: Layout

# ---- INSPECTOR (ROUND 54) ----
## The popup's MODE - one per OCG API message family. Pickable in the
## Inspector as a dropdown; the script runs as @tool, so the chosen
## mode PREVIEWS LIVE in the editor (placeholder entries render with
## the cover texture) and a popup's layout can be inspected and
## tweaked without running a duel (the owner: "popup's modes ... and
## switch of collapseability accessible as custom control properties
## in godot engine's inspector, not just in scripts").
@export var mode: Mode = Mode.MODE_TEXT:
				set(v):
								mode = v
								_editor_preview()

## The COLLAPSE switch (the "switch of collapseability"): false pins
## the popup open (no chevron, no slim bar).
@export var allow_collapse := true:
				set(v):
								allow_collapse = v
								_editor_preview()

## The CARD COVER texture - visualizes exactly WHERE a card thumbnail
## slot sits and HOW it looks while the real art is missing / hidden
## (the editor preview renders it in every thumbnail slot; at runtime
## it replaces the loader's cover fallback for hidden / missing art
## when set).
@export var cover_texture: Texture2D:
				set(v):
								cover_texture = v
								_editor_preview()

@export_group("Editor Preview")
## How many placeholder thumbnails the @tool editor preview renders
## for the card-strip modes (SELECT / CHAINS / ACTIVATE / UNSELECT).
@export var preview_entries := 4:
				set(v):
								preview_entries = clampi(v, 0, 12)
								_editor_preview()

## The preview's title line.
@export var preview_title := "Select cards":
				set(v):
								preview_title = v
								_editor_preview()

var _editor_previewing := false
var _editor_cover: Texture2D = null

var _title: Label
var _pass_button: Button
var _chevron: Button
var _collapse_bar: HBoxContainer
var _collapse_title: Label
var _expand_button: Button
var _collapsed := false
var _pass_visible := false
## ROUND 45: false while a card-list popup has NOTHING to pick (an
## empty chains list) - the picking section (scroll + footer) stays
## hidden so the popup reads as a plain question instead of a
## confusing empty selection box.
var _content_visible := true

# ROUND 45: the OCG API message this popup was opened for (set by the
# scene right before it opens the popup; e.g. "MSG_SELECT_CHAIN (16)").
# The duel scene's bottom-corner debug circle reads it on hover so a
# popup type can be named in issue reports.
var message_type := ""
## ROUND 45: the human-readable name of the current Mode (for the
## debug circle's hover text).
var mode_name := ""

var _box: VBoxContainer
var _scroll: ScrollContainer
var _row: HBoxContainer
var _list: VBoxContainer
var _actions: HBoxContainer
var _note_box: PanelContainer
var _note: Label
var _note_visible := false
var _footer: HBoxContainer
var _footer_visible := false
var _count_lbl: Label
var _confirm_btn: Button
var _cancel_btn: Button

# the current mode + its placement (question modes sit TOP-CENTER like
# the old prompt bar; card-list modes sit near their anchor / centered)
# ROUND 54: `mode` is an INSPECTOR-exported property now (see the
# exports block above) - the runtime mode switches still drive it.
var _top_anchored := true

# SELECT mode state
var _select_mode := false
var _sel_min := 1
var _sel_max := 1
var _selected := {}          # prompt-list index -> true
var _holders := {}           # prompt-list index -> entry Control

# ACTIVATE-PICK mode state (single choice; the pick IS the answer and
# carries the entry's CHAIN INDEX into the live prompt's chains list)
var _activate_mode := false
var _activated_index := -1
var _activate_entries: Array = []

# UNSELECT-PICK mode state (multi-round release selection)
var _unselect_mode := false

# CHAINS list pick state (-1 = none selected yet)
var _chain_pick := -1

# ROUND 45: the smart-placement state is RETIRED - every popup
# centers exactly in the view (see _apply_placement). The open_*
# signatures still accept anchor / hand_band for compatibility;
# they are ignored.

# the question modes' art rows (freed on every reset - the round-44
# "stuck thumbnail" leak lived exactly here)
var _art_rows: Array = []

# ROUND 47: the small RELATED-CARD chip beside the title (OPTION /
# SELECT prompts carry the acting card the question came from) and the
# centered BAR layout of the zone (PLACE) prompt.
var _title_chip: TextureRect = null
var _bar_row: HBoxContainer = null
var _bar_art: TextureRect = null
var _bar_title: Label = null
var _bar_msg: Label = null
var _bar_cancel: Button = null
var _bar_confirm: Button = null
var _bar_mode := false
## ROUND 53: the SELECT strip-bar chrome (title / count / Cancel /
## Confirm riding BESIDE the thumbnails in one compact row) is
## RETIRED - the MSG_SELECT_CARD popup is back to the CANONICAL layout:
## its OWN title in the header, full-size card thumbnails in the scroll
## strip and the running count + Cancel + Confirm in the FOOTER AT THE
## BOTTOM of the popup (the owner: "confirmation button should be
## bottom of this popup not beside the card thumbnails selection box,
## and lost its own title"). The thin-one-row look stays the design of
## the PLACE / unselect BAR popups (the picking-field-cards bars),
## which are now a FLAT single HBox - no sub-vbox - centered in the
## view (the owner: "popups of picking field cards even thinner, all
## its items in hbox and centered to view, should be even no
## sub-vbox").
var _bar_base_title := ""
var _place_picked := 0
var _place_total := 1


func _init() -> void:
				modes = Modes.new(self)
				questions = Questions.new(self)
				card_lists = CardLists.new(self)
				pick_state = PickState.new(self)
				entries = Entries.new(self)
				layout = Layout.new(self)


func _ready() -> void:
				if not Engine.is_editor_hint():
								visible = false
				z_index = 58
				mouse_filter = Control.MOUSE_FILTER_IGNORE

				var style := StyleBoxFlat.new()
				style.bg_color = Color(0.04, 0.045, 0.06, 0.92)
				style.set_corner_radius_all(8)
				style.set_border_width_all(1)
				style.border_color = Color(1.0, 0.82, 0.35, 0.6)
				add_theme_stylebox_override("panel", style)

				# ROUND 53: the CANONICAL POPUP CHROME lives in the reusable
				# TSCN now (scenes/reusable_components/DuelPopup.tscn - the
				# owner's "make a reusable tscn as reusable control node of
				# popup, for better maintaince and early discovering of
				# popup issues"). Every slot below is a REAL, editor-visible
				# node of that scene: the header (title + Pass + chevron),
				# the collapse bar, the PLACE bar, the scroll with the card
				# strip, the effect list, the buttons row, the note box and
				# the footer (count + Cancel + Confirm). This script only
				# FETCHES the slots and wires them - the layout can be
				# inspected and tweaked in the editor without touching code.
				# The duel scene instances the popup FROM that tscn; the
				# tests preload it too.
				_box = $Chrome/Box as VBoxContainer
				_title = $Chrome/Box/Header/Title as Label
				_pass_button = $Chrome/Box/Header/PassButton as Button
				_chevron = $Chrome/Box/Header/Chevron as Button
				_collapse_bar = $Chrome/Box/CollapseBar as HBoxContainer
				_collapse_title = $Chrome/Box/CollapseBar/CollapseTitle as Label
				_expand_button = $Chrome/Box/CollapseBar/ExpandButton as Button
				# ROUND 53: the PLACE / unselect BAR is ONE FLAT HBox -
				# [title][message][Confirm] side by side, centered to the
				# view, NO sub-vbox (the owner: "popups of picking field
				# cards even thinner, all its items in hbox and centered
				# to view, should be even no sub-vbox").
				_bar_row = $Chrome/Box/BarRow as HBoxContainer
				_bar_art = $Chrome/Box/BarRow/BarArt as TextureRect
				_bar_title = $Chrome/Box/BarRow/BarTitle as Label
				_bar_msg = $Chrome/Box/BarRow/BarMsg as Label
				_bar_cancel = $Chrome/Box/BarRow/BarCancel as Button
				_bar_confirm = $Chrome/Box/BarRow/BarConfirm as Button
				# ROUND 59: the TRIMMABLE bar labels take the mouse (PASS) so
				# their TOOLTIPS - the full, untrimmed text - actually show on
				# hover (a Label's default mouse_filter is IGNORE, which is
				# why the trimmed title / sub-title never showed anything;
				# PASS keeps the board / cards below clickable through the
				# bar - the popup itself stays MOUSE_FILTER_IGNORE in bar
				# mode, the labels alone receive the hover).
				if _bar_title != null:
								_bar_title.mouse_filter = Control.MOUSE_FILTER_PASS
				if _bar_msg != null:
								_bar_msg.mouse_filter = Control.MOUSE_FILTER_PASS
				_scroll = $Chrome/Box/Scroll as ScrollContainer
				_row = $Chrome/Box/Scroll/Row as HBoxContainer
				_list = $Chrome/Box/List as VBoxContainer
				_actions = $Chrome/Box/Actions as HBoxContainer
				_note_box = $Chrome/Box/NoteBox as PanelContainer
				_note = $Chrome/Box/NoteBox/NoteMargin/Note as Label
				_footer = $Chrome/Box/Footer as HBoxContainer
				_count_lbl = $Chrome/Box/Footer/CountLabel as Label
				_cancel_btn = $Chrome/Box/Footer/CancelButton as Button
				_confirm_btn = $Chrome/Box/Footer/ConfirmButton as Button

				# the note box's backdrop (runtime-built stylebox)
				var msg_style := StyleBoxFlat.new()
				msg_style.bg_color = Color(0.02, 0.025, 0.04, 0.55)
				msg_style.set_corner_radius_all(6)
				_note_box.add_theme_stylebox_override("panel", msg_style)

				# ---- wiring (identical to the old built chrome) ----
				_pass_button.pressed.connect(func() -> void:
								option_picked.emit(-1)
								_close()
				)
				_chevron.pressed.connect(_toggle_collapse)
				_expand_button.pressed.connect(_toggle_collapse)
				_cancel_btn.pressed.connect(func() -> void:
								if _select_mode:
												selection_cancel_requested.emit()
								else:
												cancel_pressed.emit()
								_close()
				)
				_confirm_btn.pressed.connect(_on_confirm_pressed)
				# ROUND 47: the PLACE BAR's Confirm (one flat row, right of
				# the title + message)
				_bar_confirm.pressed.connect(func() -> void:
								confirm_pressed.emit()
								made_choice.emit()
				)
				# ROUND 57: the BAR's Cancel (the pick-status bars that CAN
				# cancel - attack-target picks, field-card selections) - the
				# same signal pair the old footer Cancel emitted
				_bar_cancel.pressed.connect(func() -> void:
								cancel_pressed.emit()
								made_choice.emit()
				)

				# ROUND 47: late thumbnail art swaps straight onto the entries (the
				# strip / list entries open on the cached-or-cover fetch; the worker
				# thread lands the real art here)
				if not Engine.is_editor_hint() \
								and not CardThumbnailLoader.small_thumbnail_loaded.is_connected(_on_small_thumb):
								CardThumbnailLoader.small_thumbnail_loaded.connect(_on_small_thumb)
				if Engine.is_editor_hint():
								# ROUND 54: the @tool preview - the Inspector's mode /
								# collapse / cover / preview properties render the
								# selected popup layout right in the editor
								_editor_preview()
				else:
								# ROUND 54: the pane-resize follow - an open console-
								# anchored bar re-projects the console strip and
								# re-anchors over it on every view-dimension change
								var pane := get_parent_control()
								if pane != null:
												pane.resized.connect(layout._on_pane_resized)


# ============================================================
# MODE MANAGEMENT (body: popup/modes.gd)
# ============================================================

func _set_mode(new_mode: Mode, top: bool) -> void:
				modes._set_mode(new_mode, top)


func _use_scroll(scroll_on: bool) -> void:
				modes._use_scroll(scroll_on)


func _use_strip(strip_on: bool) -> void:
				modes._use_strip(strip_on)


func _refresh_sub_panels() -> void:
				modes._refresh_sub_panels()


func _set_note(note: String) -> void:
				modes._set_note(note)


func set_title_art(tex: Texture2D) -> void:
				modes.set_title_art(tex)


func set_message_type(text: String) -> void:
				modes.set_message_type(text)


# ============================================================
# QUESTION MODES (the old prompt-bar flows; body: popup/questions.gd)
# ============================================================

func show_text(text: String, note := "") -> void:
				questions.show_text(text, note)


func show_yes_no(text: String, note := "", art: Texture2D = null) -> void:
				questions.show_yes_no(text, note, art)


func show_buttons(text: String, buttons: Array, note := "",
								art: Texture2D = null) -> void:
				questions.show_buttons(text, buttons, note, art)


func show_place_bar(text: String, note := "", total := 1,
								title_art: Texture2D = null) -> void:
				questions.show_place_bar(text, note, total, title_art)


func update_place_count(picked: int, total: int) -> void:
				questions.update_place_count(picked, total)


func show_pick_status(text: String, count: int, min_count: int,
								cancelable: bool, note := "", title_art: Texture2D = null) -> void:
				questions.show_pick_status(text, count, min_count, cancelable,
												note, title_art)


func show_notice(text: String, note := "", button := "OK") -> void:
				questions.show_notice(text, note, button)


func hide_panel() -> void:
				questions.hide_panel()


# ============================================================
# CARD-LIST MODES (the old response-popup flows; body:
# popup/card_lists.gd)
# ============================================================

func open_chains(chains: Array, forced: bool, side_names: Dictionary,
								title := "", anchor := Vector2.ZERO, hand_band := Rect2(),
								title_art: Texture2D = null) -> void:
				card_lists.open_chains(chains, forced, side_names, title, anchor,
												hand_band, title_art)


func open_select(cards: Array, min_n: int, max_n: int, cancelable: bool,
								side_names: Dictionary, title := "",
								anchor := Vector2.ZERO, hand_band := Rect2(), note := "",
								title_art: Texture2D = null) -> void:
				card_lists.open_select(cards, min_n, max_n, cancelable,
												side_names, title, anchor, hand_band, note,
												title_art)


func open_activation_pick(entries: Array, title := "", note := "",
								title_art: Texture2D = null) -> void:
				card_lists.open_activation_pick(entries, title, note, title_art)


func open_unselect_pick(entries: Array, min_n: int, max_n: int,
								can_finish: bool, title := "", note := "",
								title_art: Texture2D = null) -> void:
				card_lists.open_unselect_pick(entries, min_n, max_n, can_finish,
												title, note, title_art)


## ROUND 48: MSG_SELECT_UNSELECT_CARD at a REGULAR tribute (the owner:
## "shown at regular two monsters tribute summon.. just let it not
## shown as no need to show cards thumbnails selection popup for
## tributing cards from fields and hands"). When the min equals the max
## the thumbnail popup NEVER opens - the glowing board cards ARE the
## pick UI and the engine stops re-asking once the exact count is
## picked. When the range is open (min < max - release up to N) a
## compact centered BAR (the place-bar design, no thumbnails) carries
## the running count + the Finish button.
var _unselect_bar_mode := false
var _unselect_bar_base := ""
var _unselect_min := 0
var _unselect_max := 0


func show_unselect_bar(text: String, picked: int, min_n: int, max_n: int,
								note := "", title_art: Texture2D = null) -> void:
				card_lists.show_unselect_bar(text, picked, min_n, max_n, note, title_art)


func update_unselect_bar(picked: int) -> void:
				card_lists.update_unselect_bar(picked)


func _reset_bar_kinds() -> void:
				card_lists._reset_bar_kinds()


func is_open() -> bool:
				return card_lists.is_open()


func activated_index() -> int:
				return card_lists.activated_index()


func _close() -> void:
				card_lists._close()


func _on_small_thumb(code: int, tex: Texture2D) -> void:
				card_lists._on_small_thumb(code, tex)


# ============================================================
# PICK STATE (body: popup/pick_state.gd)
# ============================================================

func set_entry_selected(index: int, selected: bool) -> void:
				pick_state.set_entry_selected(index, selected)


func selected_indices() -> Array:
				return pick_state.selected_indices()


func _toggle(index: int) -> void:
				pick_state._toggle(index)


func _pick_chain(index: int) -> void:
				pick_state._pick_chain(index)


func _refresh_activate_chrome() -> void:
				pick_state._refresh_activate_chrome()


func _refresh_select_chrome() -> void:
				pick_state._refresh_select_chrome()


func _on_confirm_pressed() -> void:
				pick_state._on_confirm_pressed()


# ============================================================
# ENTRIES (body: popup/entries.gd)
# ============================================================

func _make_entry(index: int, ref: Dictionary, side_names: Dictionary) -> Control:
				return entries._make_entry(index, ref, side_names)


# ============================================================
# COLLAPSE (park the popup as a slim bar at the view center;
# body: popup/layout.gd)
# ============================================================

func _toggle_collapse() -> void:
				layout._toggle_collapse()


func _uncollapse() -> void:
				layout._uncollapse()


# ============================================================
# PLACEMENT (body: popup/layout.gd)
# ============================================================

func _apply_placement() -> void:
				layout._apply_placement()


# ============================================================
# FEEDBACK (body: popup/layout.gd)
# ============================================================

func _appear() -> void:
				layout._appear()


# ============================================================
# ROUND 54: THE CONSOLE ANCHOR + THE @tool EDITOR PREVIEW
# ============================================================

## ROUND 54: injected by the duel scene (a Callable returning a Rect2
## in the PANE's coordinate space) - the 3D phase console's projected
## on-screen rect. The thin board-pick bars (MODE_PICK_STATUS: the
## zone-picking bar, the attack-target pick status, the unselect bar)
## OVERLAY the console strip and FOLLOW it on every view-dimension
## change (the owner: "make it overlay the 3d container of the phases
## buttons and follows it when changes in view dimensions, and apply
## same layout on any popups of selecting field cards and popups of
## selecting mosters for attacking"). An empty / invalid rect falls
## back to the centered placement.
var console_anchor: Callable = Callable()


## ROUND 54: re-anchor an open console-anchored bar (a pane resize or a
## perspective swing re-projected the console's strip).
func reanchor() -> void:
				layout.reanchor()


## ROUND 54: the cover used wherever a card thumbnail slot needs its
## placeholder - the Inspector's cover_texture when set, the loader's
## themed cover at runtime, a small procedural card-back for the bare
## editor preview.
func _preview_cover() -> Texture2D:
				if cover_texture != null:
								return cover_texture
				if not Engine.is_editor_hint():
								return CardThumbnailLoader.DEFAULT_TEXTURE
				if _editor_cover != null:
								return _editor_cover
				var img := Image.create(132, 192, false, Image.FORMAT_RGBA8)
				img.fill(Color(0.10, 0.11, 0.16, 1.0))
				img.fill_rect(Rect2i(6, 6, 120, 180), Color(0.13, 0.14, 0.20, 1.0))
				img.fill_rect(Rect2i(14, 40, 104, 104), Color(0.08, 0.09, 0.13, 1.0))
				_editor_cover = ImageTexture.create_from_image(img)
				return _editor_cover


## ROUND 54: the @tool editor preview - re-renders the popup in the
## Inspector-selected mode with PLACEHOLDER content (the cover texture
## wherever a card thumbnail sits). Runs ONLY inside the editor, through
## the exact runtime chrome builders (WYSIWYG); the duel scene drives the
## popup at runtime exactly as before.
func _editor_preview() -> void:
				if not Engine.is_editor_hint() or _box == null or _editor_previewing:
								return
				_editor_previewing = true
				var cover := _preview_cover()
				match mode:
								Mode.MODE_YESNO:
												_set_mode(Mode.MODE_YESNO, true)
												_title.text = preview_title
												questions._add_action("Yes", func() -> void: pass)
												questions._add_action("No", func() -> void: pass)
												_set_note("Yes = 1 / No = 0")
												_refresh_sub_panels()
								Mode.MODE_OPTION:
												_set_mode(Mode.MODE_OPTION, false)
												_use_scroll(true)
												_use_strip(false)
												_list.alignment = BoxContainer.ALIGNMENT_CENTER
												_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
												_title.text = preview_title
												for i in 3:
																questions._add_option_button(
																				{"label": "Option %d" % (i + 1), "pressed_index": i})
												var need_h := _list.get_combined_minimum_size().y
												_scroll.custom_minimum_size = Vector2(
																300.0, clampf(need_h + 6.0, 92.0, 248.0))
												_set_note("Options render as a centered vbox in a vertical scroll")
												_refresh_sub_panels()
								Mode.MODE_PICK_STATUS:
												_set_mode(Mode.MODE_PICK_STATUS, true)
												_bar_mode = true
												# ROUND 58: the bar labels' sizing is the tscn's
												# (expand-fill + stretch ratios + minimum floors);
												# the round-57 width-cap fitter is retired
												_bar_art.texture = cover
												_bar_art.visible = true
												_bar_art.custom_minimum_size = Vector2(40, 58)
												_bar_title.text = preview_title
												_bar_title.tooltip_text = preview_title
												_bar_msg.text = "Click a highlighted zone"
												_bar_msg.tooltip_text = _bar_msg.text
												_bar_cancel.visible = true
												_bar_cancel.disabled = false
												_bar_confirm.text = "Confirm"
												_bar_confirm.disabled = true
												_refresh_sub_panels()
								Mode.MODE_SELECT, Mode.MODE_CHAINS, Mode.MODE_ACTIVATE, \
												Mode.MODE_UNSELECT:
												_set_mode(mode, false)
												_use_scroll(true)
												_use_strip(true)
												_title.text = preview_title
												_footer_visible = true
												_cancel_btn.visible = mode != Mode.MODE_UNSELECT
												if mode == Mode.MODE_CHAINS:
																_pass_visible = true
																_count_lbl.text = "Pick an effect, then Confirm"
												elif mode == Mode.MODE_UNSELECT:
																_confirm_btn.text = "Finish"
																_confirm_btn.visible = true
																_confirm_btn.disabled = false
																_count_lbl.text = "0 picked"
												else:
																_count_lbl.text = "0 / 1"
												for i in preview_entries:
																_row.add_child(_editor_strip_entry(i, cover))
												_refresh_sub_panels()
								_:
												_set_mode(Mode.MODE_TEXT, true)
												_title.text = preview_title
												_set_note("A note line preview")
												_refresh_sub_panels()
				_editor_previewing = false


## One placeholder strip entry for the editor preview: the full-size
## 132x192 thumbnail slot rendered with the cover texture + its caption.
func _editor_strip_entry(i: int, cover: Texture2D) -> Control:
				var holder := VBoxContainer.new()
				holder.alignment = BoxContainer.ALIGNMENT_CENTER
				holder.add_theme_constant_override("separation", 2)
				var rect := TextureRect.new()
				rect.texture = cover
				rect.custom_minimum_size = Vector2(ART_W, ART_H)
				rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				rect.stretch_mode = TextureRect.STRETCH_SCALE
				rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				holder.add_child(rect)
				var cap := Label.new()
				cap.text = "Card %d" % (i + 1)
				cap.add_theme_font_size_override("font_size", 11)
				cap.modulate = Color(1, 1, 1, 0.7)
				cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				holder.add_child(cap)
				return holder
