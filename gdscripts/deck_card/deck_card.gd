extends TextureRect


signal card_hovered(card_data: Dictionary)
signal card_clicked(card_data: Dictionary, button: int)



enum BanState { NONE, FORBIDDEN, LIMITED, SEMI_LIMITED, UNLIMITED }
enum OTState { HIDDEN, OCG, TCG, BOTH, ANIMEMANGA, RUSH }
enum NewState { NORMAL, NEW }

var card_data: Dictionary = {}
var card_id := 0

var card_type := 0
var attribute := 0
var race := 0
var attack := 0
var defense := 0
var level := 0

var has_card := false
var in_grid_visible := true

# search-result cards only: false when the card can no longer be added
# (copy limit reached / banned / zone full) - rendered darkened
var addable := true

# true while a mouse click is moving focus, so the focus sound is not
# played on top of the click sound
var _suppress_focus_sfx := false

# selection frame drawn around the focused card: bright thick border + soft halo
var _focus_style: StyleBoxFlat
var _focus_halo: StyleBoxFlat

@onready var ban_tag: PanelContainer = $Tags/BanTag
@onready var ban_label: Label = $Tags/BanTag/Label
@onready var ot_tag: PanelContainer = $Tags/OtTag
@onready var ot_label: Label = $Tags/OtTag/Label
@onready var new_tag: Label = $Tags/NewTag

@export var ban_state: BanState = BanState.NONE:
        set(value):
                ban_state = value
                if is_node_ready(): _update_ban_tag()

@export var ot_state: OTState = OTState.HIDDEN:
        set(value):
                ot_state = value
                if is_node_ready(): _update_ot_tag()

@export var new_state: NewState = NewState.NORMAL:
        set(value):
                new_state = value
                if is_node_ready(): _update_new_tag()

func _ready() -> void:
        mouse_filter = Control.MOUSE_FILTER_STOP
        focus_mode = Control.FOCUS_NONE
        mouse_entered.connect(_on_mouse_entered)
        gui_input.connect(_on_gui_input)
        focus_entered.connect(_on_focus_entered)
        focus_exited.connect(func(): queue_redraw())

        _focus_style = StyleBoxFlat.new()
        _focus_style.draw_center = false
        _focus_style.set_border_width_all(4)
        _focus_style.set_corner_radius_all(4)
        _focus_style.border_color = Color(1.0, 0.97, 0.55)

        _focus_halo = StyleBoxFlat.new()
        _focus_halo.draw_center = false
        _focus_halo.set_border_width_all(7)
        _focus_halo.set_corner_radius_all(7)
        _focus_halo.border_color = Color(1.0, 0.85, 0.2, 0.32)

        # readable badge text on every ban color
        ban_label.add_theme_constant_override("outline_size", 4)
        ban_label.add_theme_color_override("font_outline_color", Color.BLACK)

        _update_ban_tag()
        _update_ot_tag()
        _update_new_tag()
        _update_visibility()
        _apply_modulate()

func _exit_tree() -> void:
        if CardThumbnailLoader.thumbnail_loaded.is_connected(_on_thumbnail_loaded):
                CardThumbnailLoader.thumbnail_loaded.disconnect(_on_thumbnail_loaded)

func setup(data: Dictionary) -> void:
        if !data.has("id"):
                clear_card()
                return

        has_card = true
        focus_mode = Control.FOCUS_ALL
        card_data = data 
        card_id = data["id"]

        card_type = data.get("type", 0)
        attribute = data.get("attribute", 0)
        race = data.get("race", 0)
        # cards.cdb uses "atk"/"def" column names
        attack = data.get("atk", data.get("attack", 0))
        defense = data.get("def", data.get("defense", 0))
        level = data.get("level", 0)

        tooltip_text = str(data.get("name", ""))

        # Ban / OT tags from the active ban list and the card's ot field
        _apply_ban_tag()
        _apply_ot_tag()

        # fresh slots start addable; the search grid re-evaluates right after
        addable = true
        _apply_modulate()

        # CRITICAL FIX FOR JUMPING:
        # Always disconnect old listener and instantly reset texture to default cover.
        if CardThumbnailLoader.thumbnail_loaded.is_connected(_on_thumbnail_loaded):
                CardThumbnailLoader.thumbnail_loaded.disconnect(_on_thumbnail_loaded)
                
        texture = CardThumbnailLoader.DEFAULT_TEXTURE

        var tex := CardThumbnailLoader.get_texture(card_id)
        
        if tex != CardThumbnailLoader.DEFAULT_TEXTURE:
                texture = tex
        else:
                if !CardThumbnailLoader.thumbnail_loaded.is_connected(_on_thumbnail_loaded):
                        CardThumbnailLoader.thumbnail_loaded.connect(_on_thumbnail_loaded)

        _update_visibility()

        # during virtual scrolling the focused slot keeps its focus while its
        # content changes - refresh the preview for the newly shown card
        if has_focus():
                card_hovered.emit(card_data)

func clear_card() -> void:
        has_card = false
        focus_mode = Control.FOCUS_NONE
        card_data = {} 
        card_id = 0
        card_type = 0
        attribute = 0
        race = 0
        attack = 0
        defense = 0
        level = 0
        tooltip_text = ""
        ban_state = BanState.NONE
        ot_state = OTState.HIDDEN
        addable = true

        if CardThumbnailLoader.thumbnail_loaded.is_connected(_on_thumbnail_loaded):
                CardThumbnailLoader.thumbnail_loaded.disconnect(_on_thumbnail_loaded)

        texture = CardThumbnailLoader.DEFAULT_TEXTURE
        _update_visibility()
        _apply_modulate()

func set_grid_visible(value: bool) -> void:
        if in_grid_visible == value: return
        in_grid_visible = value
        _update_visibility()

## Search-result cards: mark whether the card can still be added to the deck.
func set_addable(value: bool) -> void:
        if addable == value: return
        addable = value
        _apply_modulate()

func _apply_modulate() -> void:
        # darkened "disabled" look for cards that cannot be added anymore
        modulate = Color(0.35, 0.35, 0.35) if (has_card and not addable) else Color.WHITE

func _update_visibility() -> void:
        visible = has_card and in_grid_visible
        _apply_modulate()

## Re-applies the ban tag from the currently active ban list.
## Call this on every card after switching ban lists.
func refresh_ban_tag() -> void:
        if has_card:
                _apply_ban_tag()
        else:
                ban_state = BanState.NONE

func _apply_ban_tag() -> void:
        # With an active ban list cards show their status:
        #   0 red (forbidden) / 1 orange (limited) / 2 yellow (semi-limited)
        #   unlimited (3) and "no ban list" cards show no badge.
        if not BanListManager.is_list_active():
                ban_state = BanState.NONE
                return
        var limit := BanListManager.get_limit(card_id)
        match limit:
                BanListManager.BAN_FORBIDDEN: ban_state = BanState.FORBIDDEN
                BanListManager.BAN_LIMITED: ban_state = BanState.LIMITED
                BanListManager.BAN_SEMI_LIMITED: ban_state = BanState.SEMI_LIMITED
                _: ban_state = BanState.UNLIMITED

func _apply_ot_tag() -> void:
        var ot := int(card_data.get("ot", 0))
        if ot & 512:
                ot_state = OTState.RUSH          # rush duel cards (cards-rush.cdb)
        elif ot == 1:
                ot_state = OTState.OCG
        elif ot == 2:
                ot_state = OTState.TCG
        elif ot == 3:
                ot_state = OTState.BOTH           # OCG + TCG -> no badge
        elif ot == 4:
                ot_state = OTState.ANIMEMANGA
        else:
                ot_state = OTState.HIDDEN

func _on_gui_input(event: InputEvent) -> void:
        if not has_card:
                return
        if event is InputEventMouseButton and event.pressed:
                _suppress_focus_sfx = true
                grab_focus()
                _suppress_focus_sfx = false
                AudioManager.play("click")
                card_clicked.emit(card_data, event.button_index)
        elif event is InputEventKey and event.pressed:
                match event.keycode:
                        KEY_ENTER, KEY_KP_ENTER:
                                # Enter adds the card (search results only);
                                # Shift+Enter adds it straight to the side deck
                                if not event.echo:
                                        if not _in_deck_grid():
                                                var btn := MOUSE_BUTTON_RIGHT if event.shift_pressed else MOUSE_BUTTON_LEFT
                                                card_clicked.emit(card_data, btn)
                                                accept_event()
                        KEY_DELETE:
                                # Del removes the card from its deck zone
                                # (Shift+Del removes every copy - handled by
                                # the deck grid click handler)
                                if not event.echo and _in_deck_grid():
                                        card_clicked.emit(card_data, MOUSE_BUTTON_RIGHT)
                                        accept_event()
                        # arrow navigation also reacts to echo (key held down)
                        # so focus keeps flowing while the key is held
                        KEY_UP:
                                if _navigate_vertical(-1):
                                        accept_event()
                        KEY_DOWN:
                                if _navigate_vertical(1):
                                        accept_event()
                        KEY_LEFT:
                                if _navigate_horizontal(-1):
                                        accept_event()
                        KEY_RIGHT:
                                if _navigate_horizontal(1):
                                        accept_event()

## Selection frame around the currently focused card: a crisp thick bright
## border plus a soft outer halo so it pops on any background.
func _draw() -> void:
        if has_focus():
                if _focus_halo != null:
                        draw_style_box(_focus_halo, Rect2(Vector2(-3, -3), size + Vector2(6, 6)))
                if _focus_style != null:
                        draw_style_box(_focus_style, Rect2(Vector2.ZERO, size))

func _on_focus_entered() -> void:
        queue_redraw()
        if not _suppress_focus_sfx:
                AudioManager.play("key")
        # keyboard navigation updates the card preview too
        if has_card:
                card_hovered.emit(card_data)

## True when this card sits in one of the deck grids (main / extra / side).
func _in_deck_grid() -> bool:
        return get_parent() is SpreadFlowContainer

## Moves focus to the card visually above / below in the same grid.
## Returns false at the grid edge so the event can leave the grid
## (focus transition to the other panels / bars).
func _navigate_vertical(dir: int) -> bool:
        return _navigate_in_direction(Vector2(0, dir))

## Moves focus to the previous / next card in the same row.
## Returns false at the row edge so the event can leave the panel
## (transition to the neighboring region - deck / search / preview).
func _navigate_horizontal(dir: int) -> bool:
        return _navigate_in_direction(Vector2(dir, 0))

## Shared arrow navigation: finds the nearest focusable card in the given
## direction (dir components are -1/0/1). Vertical moves strongly prefer
## staying in the same column, horizontal moves prefer the same row.
func _navigate_in_direction(dir: Vector2) -> bool:
        var parent := get_parent()
        if not parent is Control:
                return false
        var my: Rect2 = get_global_rect()
        var best: Control = null
        var best_score := INF
        for sibling in parent.get_children():
                var c := sibling as Control
                if c == null or c == self:
                        continue
                if not c.is_visible_in_tree() or c.focus_mode == Control.FOCUS_NONE:
                        continue
                if not c.has_method("setup"):
                        continue
                var r: Rect2 = c.get_global_rect()
                if (r.get_center().x - my.get_center().x) * dir.x < 0.0:
                        continue
                if (r.get_center().y - my.get_center().y) * dir.y < 0.0:
                        continue
                if dir.x == 0.0 and absf(r.get_center().x - my.get_center().x) > r.size.x * 0.75:
                        # vertical move: skip cards too far off the column
                        continue
                if dir.y == 0.0 and absf(r.get_center().y - my.get_center().y) > r.size.y * 0.75:
                        # horizontal move: skip cards on other rows
                        continue
                var h_dist := absf(r.get_center().x - my.get_center().x)
                var v_dist := absf(r.get_center().y - my.get_center().y)
                # vertical moves: staying in the column matters most,
                # horizontal moves: staying in the row matters most
                var h_w := 3.0 if dir.y != 0.0 else 1.0
                var v_w := 1.0 if dir.y != 0.0 else 3.0
                var score := h_dist * h_w + v_dist * v_w
                if score < best_score:
                        best_score = score
                        best = c
        if best != null:
                best.grab_focus()
                return true
        # edge of the grid - virtual grids (search results) can scroll one
        # more row on VERTICAL moves instead of losing the key; horizontal
        # edges release the event so focus transitions to the next region
        if dir.y != 0.0:
                var ancestor := parent
                while ancestor != null:
                        if ancestor.has_method("navigate_card_edge"):
                                return bool(ancestor.call("navigate_card_edge", self, int(dir.y)))
                        ancestor = ancestor.get_parent()
        return false

func _update_new_tag() -> void:
        new_tag.visible = (new_state == NewState.NEW)

func _update_ban_tag() -> void:
        # red 0 (banned) / orange 1 (limited) / yellow 2 (semi-limited).
        # Unlimited (3) and "no ban list" cards show no badge at all.
        match ban_state:
                BanState.NONE, BanState.UNLIMITED:
                        ban_tag.visible = false
                        ban_tag.tooltip_text = ""
                BanState.FORBIDDEN:
                        ban_tag.visible = true
                        ban_label.text = "0"
                        ban_label.add_theme_color_override("font_color", Color.WHITE)
                        ban_label.add_theme_color_override("font_outline_color", Color.BLACK)
                        ban_tag.self_modulate = Color.RED
                        ban_tag.tooltip_text = "Banned - 0 copies allowed"
                BanState.LIMITED:
                        ban_tag.visible = true
                        ban_label.text = "1"
                        ban_label.add_theme_color_override("font_color", Color.WHITE)
                        ban_label.add_theme_color_override("font_outline_color", Color.BLACK)
                        ban_tag.self_modulate = Color.ORANGE
                        ban_tag.tooltip_text = "Limited - 1 copy allowed"
                BanState.SEMI_LIMITED:
                        ban_tag.visible = true
                        ban_label.text = "2"
                        ban_label.add_theme_color_override("font_color", Color.BLACK)
                        ban_label.add_theme_color_override("font_outline_color", Color.WHITE)
                        ban_tag.self_modulate = Color.YELLOW
                        ban_tag.tooltip_text = "Semi-limited - 2 copies allowed"

func _update_ot_tag() -> void:
        match ot_state:
                OTState.HIDDEN: ot_tag.visible = false
                OTState.OCG:
                        ot_tag.visible = true
                        ot_label.text = "O"
                        ot_label.modulate = Color.WHITE
                        ot_tag.self_modulate = Color.GREEN
                OTState.TCG:
                        ot_tag.visible = true
                        ot_label.text = "T"
                        ot_label.modulate = Color.WHITE
                        ot_tag.self_modulate = Color.BLUE
                OTState.BOTH: ot_tag.visible = false
                OTState.ANIMEMANGA:
                        ot_tag.visible = true
                        ot_label.text = "A"
                        ot_label.modulate = Color.WHITE
                        ot_tag.self_modulate = Color.HOT_PINK
                OTState.RUSH:
                        ot_tag.visible = true
                        ot_label.text = "R"
                        ot_label.modulate = Color.WHITE
                        ot_tag.self_modulate = Color.ORANGE

func _on_thumbnail_loaded(id: int, texture_: Texture2D) -> void:
        if !has_card: return
        if id == card_id:
                texture = texture_
                if CardThumbnailLoader.thumbnail_loaded.is_connected(_on_thumbnail_loaded):
                        CardThumbnailLoader.thumbnail_loaded.disconnect(_on_thumbnail_loaded)


func _on_mouse_entered() -> void:
        if has_card:
                AudioManager.play("hover")
                card_hovered.emit(card_data)
