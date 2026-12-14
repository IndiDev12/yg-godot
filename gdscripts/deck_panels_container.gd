# deck_panels_container.gd
# Owns the deck model (main / extra / side card id lists) and drives the
# three deck grid panels.
#
# Interactions:
#   - Left-click a card in the SEARCH results  -> add_card() (wired by root)
#   - Right-click a card in a deck grid        -> remove one copy
#   - Shift + right-click a card in a deck grid-> remove all copies
#
# Layout modes (persisted through AppSettings as "deck_layout"):
#   0 TABS        - each zone in its own tab (Main / Extra / Side)
#   1 MAIN_SIDE   - main and side share one tab, extra in another
#   2 MAIN_EXTRA  - main and extra share one tab, side in another
#   3 SIDE_EXTRA  - main alone, side and extra share another tab
#   4 ALL         - everything in one panel, no tabs
extends Container

signal deck_changed(main: Array[int], extra: Array[int], side: Array[int])

# layout mode ids (order matches LAYOUT_NAMES)
const MODE_TABS := 0
const MODE_MAIN_SIDE := 1
const MODE_MAIN_EXTRA := 2
const MODE_SIDE_EXTRA := 3
const MODE_ALL := 4

const ZONE_MAIN := "main"
const ZONE_EXTRA := "extra"
const ZONE_SIDE := "side"

# Master Rule deck size limits (mirrored in DeckRules)
const MAIN_MAX := 60
const EXTRA_MAX := 15
const SIDE_MAX := 15

const LAYOUT_NAMES := [
        "Each in a tab",
        "Main + Side / Extra",
        "Main + Extra / Side",
        "Main / Side + Extra",
        "All in one panel",
]

# deck state
var main_ids: Array[int] = []
var extra_ids: Array[int] = []
var side_ids: Array[int] = []

# NOTE: named deck_layout_mode - "layout_mode" is a built-in engine property
# of Control and cannot be redeclared.
var deck_layout_mode: int = MODE_TABS
var active_tab: String = ZONE_MAIN

@onready var header: Control = $"../Header"

@onready var main_panel: Panel = $MainDeckCardsGrid
@onready var extra_panel: Panel = $ExtraCardsGrid
@onready var side_panel: Panel = $SideDeckCardsGrid

@onready var main_grid: SpreadFlowContainer = $MainDeckCardsGrid/ScrollContainer/DeckGridTest
@onready var extra_grid: SpreadFlowContainer = $ExtraCardsGrid/ScrollContainer/DeckGridTest
@onready var side_grid: SpreadFlowContainer = $SideDeckCardsGrid/ScrollContainer/DeckGridTest

@onready var main_scroll: ScrollContainer = $MainDeckCardsGrid/ScrollContainer
@onready var extra_scroll: ScrollContainer = $ExtraCardsGrid/ScrollContainer
@onready var side_scroll: ScrollContainer = $SideDeckCardsGrid/ScrollContainer

@onready var tabs_box: HBoxContainer
@onready var main_tab: Button
@onready var extra_tab: Button
@onready var side_tab: Button
@onready var layout_select: OptionButton

var _card_preview: Control

# tab button -> group key it selects ("main" / "extra" / "side")
var _tab_groups: Dictionary = {}


func _ready() -> void:
        _card_preview = get_node_or_null("../../../../../CardPreview")

        # The main deck ships with TWO grid variants in the scene (the author was
        # A/B testing layouts). Unify on the SpreadFlowContainer ("DeckGridTest")
        # that extra & side also use, and hide the second variant.
        var main_grid2 := get_node_or_null("MainDeckCardsGrid/ScrollContainer/DeckGridTest2")
        if main_grid2 != null:
                main_grid2.visible = false
        main_grid.visible = true

        if header != null:
                tabs_box = header.get_node_or_null("HBoxContainer/DeckPanelsTabs")
                if not header.deck_loaded.is_connected(_on_deck_loaded):
                        header.deck_loaded.connect(_on_deck_loaded)
                # Clear button (original behaviour: also resets the deck selector)
                var clear_btn: Button = header.get_node_or_null("HBoxContainer/DeckTools/Clear")
                if clear_btn and not clear_btn.pressed.is_connected(_on_clear):
                        clear_btn.pressed.connect(_on_clear)

        main_tab = header.get_node_or_null("HBoxContainer/DeckPanelsTabs/MainTab") if tabs_box != null else null
        extra_tab = header.get_node_or_null("HBoxContainer/DeckPanelsTabs/ExtraTab") if tabs_box != null else null
        side_tab = header.get_node_or_null("HBoxContainer/DeckPanelsTabs/SideTab") if tabs_box != null else null

        _setup_layout_selector()
        _setup_tabs()

        _wire_grid(main_grid, ZONE_MAIN)
        _wire_grid(extra_grid, ZONE_EXTRA)
        _wire_grid(side_grid, ZONE_SIDE)

        # restore persisted layout
        var saved := int(AppSettings.get_setting("deck_layout", MODE_TABS))
        if saved < MODE_TABS or saved > MODE_ALL:
                saved = MODE_TABS
        set_layout_mode(saved, false)

        _refresh_all()


# ============================================================
# WIRING
# ============================================================

func _wire_grid(grid: SpreadFlowContainer, zone: String) -> void:
        var scene_hover := Callable(_card_preview, "_on_deck_card_card_hovered") if _card_preview != null else Callable()
        for child in grid.get_children():
                var card := child as TextureRect
                if card == null or not card.has_signal("card_clicked"):
                        continue
                if not card.card_clicked.is_connected(_on_deck_card_clicked):
                        card.card_clicked.connect(_on_deck_card_clicked.bind(zone))
                # hover -> card preview (skip when the scene already wired it)
                if _card_preview != null and _card_preview.has_method("update_preview"):
                        if card.has_signal("card_hovered") \
                                        and not card.card_hovered.is_connected(scene_hover) \
                                        and not card.card_hovered.is_connected(_card_preview.update_preview):
                                card.card_hovered.connect(_card_preview.update_preview)


func _setup_tabs() -> void:
        if main_tab == null or extra_tab == null or side_tab == null:
                return
        for tab: Button in [main_tab, extra_tab, side_tab]:
                tab.toggle_mode = true
                tab.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
                if not tab.pressed.is_connected(_on_tab_pressed):
                        tab.pressed.connect(_on_tab_pressed.bind(tab))
                _fix_tab_button(tab)


## The scene's icon-only tab buttons carry a 20px minimum size and 512px
## source icons: the expand_icon squeeze shrunk them to nothing under the
## themed margins, and the raw natural size explodes the header. Pre-scale
## the icon texture to a compact size instead. The colored "normal"
## stylebox also had no margins while the themed hover/pressed ones do -
## which made the tabs jump on hover. Give every state the same colored
## stylebox and let the tab size itself.
func _fix_tab_button(tab: Button) -> void:
        tab.custom_minimum_size = Vector2(0, 0)
        tab.expand_icon = false
        tab.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
        if tab.icon != null:
                tab.icon = _scaled_tab_icon(tab.icon, 20)
        if tab.has_theme_stylebox_override("normal"):
                var base := tab.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
                if base != null:
                        base.content_margin_left = 10.0
                        base.content_margin_right = 10.0
                        base.content_margin_top = 4.0
                        base.content_margin_bottom = 4.0
                        for state_name in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
                                tab.add_theme_stylebox_override(state_name, base.duplicate())


## Texture copy scaled so its longest side is max_px - keeps both the drawn
## icon and the button's minimum size compact.
func _scaled_tab_icon(tex: Texture2D, max_px: int) -> Texture2D:
        if tex == null or (tex.get_width() <= max_px and tex.get_height() <= max_px):
                return tex
        var img := tex.get_image()
        if img.is_compressed():
                img.decompress()
        var scale := minf(float(max_px) / float(img.get_width()), float(max_px) / float(img.get_height()))
        img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)),
                        Image.INTERPOLATE_LANCZOS)
        return ImageTexture.create_from_image(img)


## The layout mode selector lives in the DECK STATUS BAR
## (../Status/ScrollContainer/HBoxContainer), not in the header.
func _setup_layout_selector() -> void:
        if layout_select != null:
                return
        var status_box: HBoxContainer = get_node_or_null("../Status/ScrollContainer/HBoxContainer")
        if status_box == null:
                return
        layout_select = OptionButton.new()
        layout_select.tooltip_text = "Deck panels layout"
        for layout_name in LAYOUT_NAMES:
                layout_select.add_item(layout_name)
        layout_select.select(deck_layout_mode)
        layout_select.item_selected.connect(_on_layout_selected)
        status_box.add_child(layout_select)


# ============================================================
# LAYOUT MODES
# ============================================================

func set_layout_mode(mode: int, save: bool = true) -> void:
        deck_layout_mode = mode
        if save:
                AppSettings.set_setting("deck_layout", mode)
        if layout_select != null:
                layout_select.select(mode)

        # keep the active group valid for the new mode
        if not _is_group_valid(active_tab):
                active_tab = ZONE_MAIN

        _configure_tabs()
        _apply_panel_visibility()


## Tabs only make sense when zones are split across tabs.
func _uses_tabs() -> bool:
        return deck_layout_mode != MODE_ALL


func _is_group_valid(group: String) -> bool:
        match deck_layout_mode:
                MODE_TABS:
                        return group == ZONE_MAIN or group == ZONE_EXTRA or group == ZONE_SIDE
                MODE_MAIN_SIDE:
                        return group == ZONE_MAIN or group == ZONE_EXTRA
                MODE_MAIN_EXTRA, MODE_SIDE_EXTRA:
                        return group == ZONE_MAIN or group == ZONE_SIDE
                MODE_ALL:
                        return true
        return true


## Relabels / shows / hides the tab buttons for the current layout mode.
func _configure_tabs() -> void:
        if main_tab == null or extra_tab == null or side_tab == null:
                return
        _tab_groups.clear()

        match deck_layout_mode:
                MODE_TABS:
                        _setup_tab(main_tab, "Main", ZONE_MAIN)
                        _setup_tab(extra_tab, "Extra", ZONE_EXTRA)
                        _setup_tab(side_tab, "Side", ZONE_SIDE)
                MODE_MAIN_SIDE:
                        # main + side share one tab, extra in the other
                        _setup_tab(main_tab, "Main + Side", ZONE_MAIN)
                        _setup_tab(extra_tab, "Extra", ZONE_EXTRA)
                        _setup_tab(side_tab, "", ZONE_SIDE)
                MODE_MAIN_EXTRA:
                        # main + extra share one tab, side in the other
                        _setup_tab(main_tab, "Main + Extra", ZONE_MAIN)
                        _setup_tab(extra_tab, "", ZONE_EXTRA)
                        _setup_tab(side_tab, "Side", ZONE_SIDE)
                MODE_SIDE_EXTRA:
                        # main alone, side + extra share the other tab
                        _setup_tab(main_tab, "Main", ZONE_MAIN)
                        _setup_tab(extra_tab, "Side + Extra", ZONE_SIDE)
                        _setup_tab(side_tab, "", ZONE_SIDE)
                MODE_ALL:
                        main_tab.visible = false
                        extra_tab.visible = false
                        side_tab.visible = false

        _update_tab_states()


func _setup_tab(tab: Button, label: String, group: String) -> void:
        if label.is_empty():
                tab.visible = false
                return
        tab.visible = true
        tab.text = label
        _tab_groups[tab] = group


func _apply_panel_visibility() -> void:
        var show_main := true
        var show_extra := true
        var show_side := true

        match deck_layout_mode:
                MODE_TABS:
                        show_main = active_tab == ZONE_MAIN
                        show_extra = active_tab == ZONE_EXTRA
                        show_side = active_tab == ZONE_SIDE
                MODE_MAIN_SIDE:
                        show_main = active_tab == ZONE_MAIN
                        show_side = active_tab == ZONE_MAIN
                        show_extra = active_tab == ZONE_EXTRA
                MODE_MAIN_EXTRA:
                        show_main = active_tab == ZONE_MAIN
                        show_extra = active_tab == ZONE_MAIN
                        show_side = active_tab == ZONE_SIDE
                MODE_SIDE_EXTRA:
                        show_main = active_tab == ZONE_MAIN
                        show_side = active_tab == ZONE_SIDE
                        show_extra = active_tab == ZONE_SIDE
                MODE_ALL:
                        pass

        main_panel.visible = show_main
        extra_panel.visible = show_extra
        side_panel.visible = show_side

        # Main always expands when visible. Extra / side keep their fixed height
        # while sharing the view with main, and expand when main is not visible
        # (own tab, or the Side + Extra view).
        main_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if show_main else Control.SIZE_FILL
        extra_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if (show_extra and not show_main) else Control.SIZE_FILL
        side_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if (show_side and not show_main) else Control.SIZE_FILL

        _update_tab_states()


func _update_tab_states() -> void:
        if main_tab == null:
                return
        main_tab.set_pressed_no_signal(active_tab == ZONE_MAIN and _tab_groups.get(main_tab, ZONE_MAIN) == ZONE_MAIN)
        extra_tab.set_pressed_no_signal(_tab_groups.get(extra_tab, ZONE_EXTRA) == active_tab)
        side_tab.set_pressed_no_signal(_tab_groups.get(side_tab, ZONE_SIDE) == active_tab)


func _on_tab_pressed(tab: Button) -> void:
        if not _uses_tabs():
                return
        var group: String = _tab_groups.get(tab, active_tab)
        if group != active_tab:
                active_tab = group
                _apply_panel_visibility()


func _on_layout_selected(index: int) -> void:
        set_layout_mode(index)


# ============================================================
# DECK LOADING / CLEARING
# ============================================================

func _on_deck_loaded(deck_data: Dictionary) -> void:
        load_deck(deck_data)


func load_deck(deck_data: Dictionary) -> void:
        main_ids = _clamp_ids(deck_data.get("main", []), MAIN_MAX)
        extra_ids = _clamp_ids(deck_data.get("extra", []), EXTRA_MAX)
        side_ids = _clamp_ids(deck_data.get("side", []), SIDE_MAX)
        _refresh_all()
        main_scroll.scroll_vertical = 0
        extra_scroll.scroll_vertical = 0
        side_scroll.scroll_vertical = 0


func clear_deck() -> void:
        main_ids.clear()
        extra_ids.clear()
        side_ids.clear()
        _refresh_all()


func _on_clear() -> void:
        clear_deck()
        if header and header.has_node("HBoxContainer/SelectDecks"):
                header.get_node("HBoxContainer/SelectDecks").select(0)


static func _clamp_ids(ids: Variant, limit: int) -> Array[int]:
        var out: Array[int] = []
        if ids is Array:
                for id in ids:
                        out.append(int(id))
        while out.size() > limit:
                out.pop_back()
        return out


# ============================================================
# ADD / REMOVE (game rules)
# ============================================================

## Adds a card following deck building rules. Returns the zone it was added
## to, or "" when the add was rejected.
func add_card(card_id: int, force_side: bool = false) -> String:
        var data: Dictionary = CardDatabase.get_card_data(card_id)
        if data.is_empty():
                return ""

        var ctype := int(data.get("type", 0))

        # tokens are not allowed in decks
        if ctype & SearchMaps.TYPE_TOKEN:
                return ""

        var zone := ZONE_MAIN
        if force_side:
                zone = ZONE_SIDE
        elif CardTypeHelper.is_extra_deck_monster(ctype):
                zone = ZONE_EXTRA

        # zone size limits
        var zone_count := _zone_size(zone)
        if zone == ZONE_MAIN and zone_count >= MAIN_MAX:
                return ""
        if zone == ZONE_EXTRA and zone_count >= EXTRA_MAX:
                return ""
        if zone == ZONE_SIDE and zone_count >= SIDE_MAX:
                return ""

        # copy limit across main + extra + side (ban list aware, alias aware)
        if count_copies(card_id) >= _max_copies(card_id):
                return ""

        match zone:
                ZONE_MAIN: main_ids.append(card_id)
                ZONE_EXTRA: extra_ids.append(card_id)
                ZONE_SIDE: side_ids.append(card_id)

        _refresh_zone(zone)
        deck_changed.emit(main_ids, extra_ids, side_ids)
        return zone


## Removes copies of a card from a zone. Returns the number removed.
func remove_card(zone: String, card_id: int, remove_all: bool = false) -> int:
        if not _has_zone(zone):
                return 0
        var list := _zone_list(zone)

        var removed := 0
        var i := 0
        while i < list.size():
                if list[i] == card_id:
                        list.remove_at(i)
                        removed += 1
                        if not remove_all:
                                break
                else:
                        i += 1

        if removed > 0:
                _refresh_zone(zone)
                deck_changed.emit(main_ids, extra_ids, side_ids)
                AudioManager.play("remove")
        return removed


func _on_deck_card_clicked(card_data: Dictionary, button: int, zone: String) -> void:
        if button == MOUSE_BUTTON_RIGHT and card_data.has("id"):
                remove_card(zone, int(card_data["id"]), Input.is_key_pressed(KEY_SHIFT))


## Total copies of a card (and its alternate artworks) across all zones.
func count_copies(card_id: int) -> int:
        return DeckRules.count_copies(card_id, main_ids, extra_ids, side_ids)


func _max_copies(card_id: int) -> int:
        return DeckRules.max_copies(card_id)


# ============================================================
# SORTING
# ============================================================

## Sorts every zone of the deck by the given CardSorter.Key.
## Called from the deck status bar sort controls.
func sort_deck(key: int, descending: bool) -> void:
        if key == CardSorter.Key.NONE:
                return
        CardSorter.sort_card_ids(main_ids, key, descending)
        CardSorter.sort_card_ids(extra_ids, key, descending)
        CardSorter.sort_card_ids(side_ids, key, descending)
        _refresh_all()


func _zone_list(zone: String) -> Array[int]:
        match zone:
                ZONE_MAIN: return main_ids
                ZONE_EXTRA: return extra_ids
                ZONE_SIDE: return side_ids
        return []


func _has_zone(zone: String) -> bool:
        return zone == ZONE_MAIN or zone == ZONE_EXTRA or zone == ZONE_SIDE


func _zone_size(zone: String) -> int:
        var list := _zone_list(zone)
        return list.size()


# ============================================================
# GRID REFRESH
# ============================================================

func _refresh_all() -> void:
        _refresh_zone(ZONE_MAIN)
        _refresh_zone(ZONE_EXTRA)
        _refresh_zone(ZONE_SIDE)
        _apply_panel_visibility()
        deck_changed.emit(main_ids, extra_ids, side_ids)


func _refresh_zone(zone: String) -> void:
        match zone:
                ZONE_MAIN: _populate_grid(main_grid, main_ids)
                ZONE_EXTRA: _populate_grid(extra_grid, extra_ids)
                ZONE_SIDE: _populate_grid(side_grid, side_ids)


func _populate_grid(grid: SpreadFlowContainer, card_ids: Array[int]) -> void:
        var valid_slots: Array[TextureRect] = []
        for child in grid.get_children():
                if child is TextureRect and child.has_method("setup"):
                        valid_slots.append(child)

        grid.set_visible_slot_count(maxi(card_ids.size(), 1))

        for i in range(valid_slots.size()):
                if i < card_ids.size():
                        var card_id: int = card_ids[i]
                        var data := CardDatabase.get_card_data(card_id)
                        if not data.is_empty():
                                valid_slots[i].setup(data)
                        else:
                                valid_slots[i].clear_card()
                else:
                        valid_slots[i].clear_card()

        grid.queue_sort()


# ============================================================
# BAN LIST
# ============================================================

## Re-applies ban badges on every card in every grid.
func refresh_ban_tags() -> void:
        _refresh_tags_in_grid(main_grid)
        _refresh_tags_in_grid(extra_grid)
        _refresh_tags_in_grid(side_grid)


func _refresh_tags_in_grid(grid: SpreadFlowContainer) -> void:
        for child in grid.get_children():
                if child.has_method("refresh_ban_tag"):
                        child.refresh_ban_tag()


# ============================================================
# PUBLIC GETTERS
# ============================================================

func get_deck() -> Dictionary:
        return {
                "main": main_ids.duplicate(),
                "extra": extra_ids.duplicate(),
                "side": side_ids.duplicate(),
        }


func get_zone_counts() -> Dictionary:
        return {
                "main": main_ids.size(),
                "extra": extra_ids.size(),
                "side": side_ids.size(),
        }
