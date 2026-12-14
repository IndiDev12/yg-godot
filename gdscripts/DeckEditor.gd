# DeckEditor.gd
# Root script of the main scene. Wires the search grid, the deck panels,
# the ban list menus, the sort controls (search + deck, independent),
# the card type counters and the deck save / load tools together.
#
# R50 split: the section bodies live in single-responsibility modules under
# gdscripts/deck_editor/ (status bars, counters, sort controls, ban menus,
# settings, deck files). The root keeps every member state variable, the
# search grid + card images folder sections and one-line delegators for
# every moved method - behavior is unchanged.
class_name DeckEditor
extends Control

# R50 module preloads (the root instantiates them at the top of _ready;
# the modules reach back ONLY through this global class, never preload it)
const StatusBars := preload("res://gdscripts/deck_editor/status_bars.gd")
const Counters := preload("res://gdscripts/deck_editor/counters.gd")
const SortControls := preload("res://gdscripts/deck_editor/sort_controls.gd")
const BanMenus := preload("res://gdscripts/deck_editor/ban_menus.gd")
const SettingsModule := preload("res://gdscripts/deck_editor/settings.gd")
const DeckFiles := preload("res://gdscripts/deck_editor/deck_files.gd")

const PANELS_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/DeckPanelsContainer"
const HEADER_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/Header"
const SEARCH_GRID_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/VSplitContainer/Search"
const SEARCH_BOX_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/VSplitContainer/Header/SearchBox"
const DECK_STATUS_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/Deck/Status/ScrollContainer/HBoxContainer"
const SEARCH_STATUS_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/VBoxContainer/Status/ScrollContainer/HBoxContainer"
const CARD_PREVIEW_PATH := "HSplitContainer/CardPreview"

# R50 module instances (created at the top of _ready)
var status_bars: StatusBars
var counters: Counters
var sort_controls: SortControls
var ban_menus: BanMenus
var settings: SettingsModule
var deck_files: DeckFiles

var panels: Container
var header: Control
var search_grid: Control
var search_box: Control
var card_preview: Control

var main_count_label: Label
var extra_count_label: Label
var side_count_label: Label
var result_count_label: Label

var badge_nodes: Dictionary = {}       # type name -> CenterContainer
var badge_labels: Dictionary = {}      # type name -> Label
var bar_panels: Dictionary = {}        # type name -> Panel

# sort controls (search and deck are fully independent)
var _search_sort_key: OptionButton
var _search_sort_dir: BaseButton
var _deck_sort_key: OptionButton
var _deck_sort_dir: BaseButton

# current deck file being edited
var current_deck_name := ""
var current_deck_path := ""

# settings button + dialog
var _settings_button: Button
var _settings_dialog: Control

# search box popup mode: the docked box stays in place (hidden) and a synced
# COPY of it lives in a detached window; a wide button at the original spot
# re-opens that window
var _search_popup_window: Window
var _search_popup_box: Control
var _search_open_button: Button
var _search_popup_bg: Panel

# dragging the borderless popup window by its header
var _popup_drag_active := false
var _popup_drag_mouse := Vector2i.ZERO
var _popup_drag_origin := Vector2i.ZERO

# status bar counter labels (re-themed whenever the theme changes)
var _counter_labels: Array[Label] = []

# base UI sizes captured once at startup, before any setting is applied
var _base_icon_sizes := {}     # TextureRect -> Vector2 / Label -> int (badges bar)
var _base_atkdef_fonts := {}   # Label -> int (ATK / DEF row)


func _ready() -> void:
        # R50 split: create the section modules before any wiring call
        status_bars = StatusBars.new(self)
        counters = Counters.new(self)
        sort_controls = SortControls.new(self)
        ban_menus = BanMenus.new(self)
        settings = SettingsModule.new(self)
        deck_files = DeckFiles.new(self)

        panels = get_node_or_null(PANELS_PATH)
        header = get_node_or_null(HEADER_PATH)
        search_grid = get_node_or_null(SEARCH_GRID_PATH)
        search_box = get_node_or_null(SEARCH_BOX_PATH)
        card_preview = get_node_or_null(CARD_PREVIEW_PATH)

        _wire_search_grid()
        _wire_search_status()
        _wire_deck_status()
        _wire_sort_controls()
        _wire_counters()
        _wire_ban_menus()

        if header:
                if header.has_signal("deck_loaded") and not header.deck_loaded.is_connected(_on_deck_loaded):
                        header.deck_loaded.connect(_on_deck_loaded)
                if header.has_signal("new_pressed") and not header.new_pressed.is_connected(_on_new_pressed):
                        header.new_pressed.connect(_on_new_pressed)
                if header.has_signal("save_pressed") and not header.save_pressed.is_connected(_on_save_pressed):
                        header.save_pressed.connect(_on_save_pressed)
                if header.has_signal("saveas_pressed") and not header.saveas_pressed.is_connected(_on_saveas_pressed):
                        header.saveas_pressed.connect(_on_saveas_pressed)
                if header.has_signal("rename_pressed") and not header.rename_pressed.is_connected(_on_rename_pressed):
                        header.rename_pressed.connect(_on_rename_pressed)
                if header.has_signal("menu_pressed") and not header.menu_pressed.is_connected(_on_menu_pressed):
                        header.menu_pressed.connect(_on_menu_pressed)

        if panels and panels.has_signal("deck_changed") and not panels.deck_changed.is_connected(_on_deck_changed):
                panels.deck_changed.connect(_on_deck_changed)

        if BanListManager.ban_list_changed.is_connected(_on_ban_list_changed) == false:
                BanListManager.ban_list_changed.connect(_on_ban_list_changed)

        # card images folder can be changed at runtime through AppSettings
        if not AppSettings.pics_folder_changed.is_connected(_on_pics_folder_changed):
                AppSettings.pics_folder_changed.connect(_on_pics_folder_changed)

        # search result cards darken when they cannot be added anymore
        if search_grid != null and search_grid.has_method("set_availability_checker"):
                search_grid.set_availability_checker(_check_card_addable)

        # settings: capture base sizes first, then apply persisted values and
        # add the Settings button to the deck status bar
        _capture_ui_bases()
        _apply_persisted_ui_settings()
        _add_settings_button()

        # theme-driven panel transparency + contrast, refreshed on theme change
        if not ThemeManager.theme_changed.is_connected(_on_theme_changed):
                ThemeManager.theme_changed.connect(_on_theme_changed)
        _apply_theme_panelling()

        # initial counter paint
        _on_deck_changed([], [], [])


# ============================================================
# SEARCH GRID  (left click = add, right click = side deck)
# ============================================================

func _wire_search_grid() -> void:
        if search_grid == null:
                return
        var flow = search_grid.get("h_flow_container")
        if flow == null or not flow is HFlowContainer:
                return
        for child in flow.get_children():
                if child.has_signal("card_clicked") and not child.card_clicked.is_connected(_on_search_card_clicked):
                        child.card_clicked.connect(_on_search_card_clicked)


func _on_search_card_clicked(card_data: Dictionary, button: int) -> void:
        if not card_data.has("id"):
                return
        if panels == null or not panels.has_method("add_card"):
                return
        if button == MOUSE_BUTTON_LEFT:
                # add to the suitable zone by game rules (main or extra deck)
                var zone: String = panels.add_card(int(card_data["id"]), false)
                if not zone.is_empty():
                        AudioManager.play("add")
        elif button == MOUSE_BUTTON_RIGHT:
                # right click adds straight to the side deck
                var zone: String = panels.add_card(int(card_data["id"]), true)
                if not zone.is_empty():
                        AudioManager.play("add")


func _check_card_addable(card_id: int) -> bool:
        if panels == null:
                return true
        return DeckRules.can_add(card_id, panels.main_ids, panels.extra_ids, panels.side_ids)


# ============================================================
# STATUS BARS  (moved to deck_editor/status_bars.gd in the R50 split)
# ============================================================

func _wire_search_status() -> void:
        status_bars._wire_search_status()


func _on_search_finished(card_ids: Array[int]) -> void:
        status_bars._on_search_finished(card_ids)


func _wire_deck_status() -> void:
        status_bars._wire_deck_status()


func _apply_counter_style(label: Label) -> void:
        status_bars._apply_counter_style(label)


# ============================================================
# CARD TYPE COUNTERS  (moved to deck_editor/counters.gd in the R50 split)
# ============================================================

func _wire_counters() -> void:
        counters._wire_counters()


func _style_type_badge_labels() -> void:
        counters._style_type_badge_labels()


func _on_deck_changed(main: Array[int], extra: Array[int], side: Array[int]) -> void:
        counters._on_deck_changed(main, extra, side)


# ============================================================
# SORT CONTROLS (search status bar + deck status bar, independent)
# (moved to deck_editor/sort_controls.gd in the R50 split)
# ============================================================

func _wire_sort_controls() -> void:
        sort_controls._wire_sort_controls()


# ============================================================
# BAN LIST MENUS  (moved to deck_editor/ban_menus.gd in the R50 split)
# ============================================================

func _wire_ban_menus() -> void:
        ban_menus._wire_ban_menus()


func _on_ban_list_changed(list_name: String) -> void:
        ban_menus._on_ban_list_changed(list_name)


# ============================================================
# CARD IMAGES FOLDER
# ============================================================

func _on_pics_folder_changed(_path: String) -> void:
        _refresh_all_thumbnails()


## Re-applies card data on every grid so textures reload from the new folder.
func _refresh_all_thumbnails() -> void:
        if panels != null and panels.has_method("load_deck") and panels.has_method("get_deck"):
                panels.load_deck(panels.get_deck())
        if search_grid != null and search_grid.has_method("_refresh_card_data"):
                search_grid.call("_refresh_card_data")


# ============================================================
# SETTINGS (deck status bar button + popup)
# (moved to deck_editor/settings.gd in the R50 split)
# ============================================================

func _add_settings_button() -> void:
        settings._add_settings_button()


func _capture_ui_bases() -> void:
        settings._capture_ui_bases()


## Applies every persisted UI setting (called once at startup).
func _apply_persisted_ui_settings() -> void:
        settings._apply_persisted_ui_settings()


## Preview text size (font px) for card name, description and ATK/DEF row.
func _apply_preview_text_size(size_px: int) -> void:
        settings._apply_preview_text_size(size_px)


## Preview icons / textures / numbers scale (badges bar + preview card image).
func _apply_preview_icons_scale(scale: float) -> void:
        settings._apply_preview_icons_scale(scale)


## Card thumbnail scale for every grid (deck panels + search results).
func _apply_card_scale(scale: float) -> void:
        settings._apply_card_scale(scale)


func _on_theme_changed(_theme_name: String) -> void:
        settings._on_theme_changed(_theme_name)


func _apply_theme_panelling() -> void:
        settings._apply_theme_panelling()


## Locks / unlocks the sliding splitters. The two horizontal splitters
## (preview | workspace, deck | search) are CustomSplitContainer nodes, the
## search-box one is a built-in VSplitContainer - both react to their
## mouse_filter, so locking simply disables their input.
func _apply_splitters_locked(locked: bool) -> void:
        settings._apply_splitters_locked(locked)


## Search box mode: docked panel (default) or detached popup window.
func _set_search_box_mode(mode: int) -> void:
        settings._set_search_box_mode(mode)


# ============================================================
# DECK FILE OPERATIONS  (moved to deck_editor/deck_files.gd in the R50 split)
# ============================================================

func _on_deck_loaded(deck_data: Dictionary) -> void:
        deck_files._on_deck_loaded(deck_data)


## Home menu button: hand the wallpaper layer over to the tree root
## (it survives scene switches that way) and open the Home scene.
func _on_menu_pressed() -> void:
        deck_files._on_menu_pressed()


func _on_new_pressed() -> void:
        deck_files._on_new_pressed()


func _on_save_pressed() -> void:
        deck_files._on_save_pressed()


func _on_saveas_pressed() -> void:
        deck_files._on_saveas_pressed()


func _on_rename_pressed() -> void:
        deck_files._on_rename_pressed()
