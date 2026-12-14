# duel_pile_viewer.gd
# The pile viewer popup (reference project "check_details_popup" style):
# clicking a pile (extra deck / graveyard / banished / deck) opens ONE
# popup with the pile's cards in a HORIZONTAL SCROLLING row - each entry
# shows the card image (cover for hidden piles) and, for grave / banished
# piles, WHY the card got there (destroyed by battle / effect, sent,
# tributed, used as material ...). Hovering an entry previews the card
# in the side preview panel.
class_name DuelPileViewer
extends PanelContainer

## Emitted whenever an entry is hovered - the scene routes it to the
## card preview panel (code 0 = clear).
signal card_inspected(code: int)

const C := preload("res://gdscripts/duel/DuelConstants.gd")

const ICONS := {
				C.LOCATION_DECK: preload("res://assets/themes/default/textures/duel_vfx/deck_icon.png"),
				C.LOCATION_EXTRA: preload("res://assets/themes/default/textures/duel_vfx/extra_icon.png"),
				C.LOCATION_GRAVE: preload("res://assets/themes/default/textures/duel_vfx/grave_icon.png"),
				C.LOCATION_REMOVED: preload("res://assets/themes/default/textures/duel_vfx/removed_icon2.png"),
}

const PILE_NAMES := {
				C.LOCATION_DECK: "Deck",
				C.LOCATION_EXTRA: "Extra Deck",
				C.LOCATION_GRAVE: "Graveyard",
				C.LOCATION_REMOVED: "Banished",
}

const ART_W := 132
const ART_H := 192

var _title: Label
var _icon: TextureRect
var _row: HBoxContainer
var _scroll: ScrollContainer


func _ready() -> void:
				visible = false
				# downscaled art loads land on the entries as they arrive
				if not CardThumbnailLoader.small_thumbnail_loaded.is_connected(_on_art_loaded):
								CardThumbnailLoader.small_thumbnail_loaded.connect(_on_art_loaded)
				z_index = 55
				mouse_filter = Control.MOUSE_FILTER_STOP

				var style := StyleBoxFlat.new()
				style.bg_color = Color(0.04, 0.045, 0.06, 0.92)
				style.set_corner_radius_all(8)
				style.set_border_width_all(1)
				style.border_color = Color(1.0, 0.82, 0.35, 0.6)
				add_theme_stylebox_override("panel", style)

				var margin := MarginContainer.new()
				margin.add_theme_constant_override("margin_left", 12)
				margin.add_theme_constant_override("margin_top", 10)
				margin.add_theme_constant_override("margin_right", 12)
				margin.add_theme_constant_override("margin_bottom", 10)
				add_child(margin)
				var box := VBoxContainer.new()
				box.add_theme_constant_override("separation", 8)
				margin.add_child(box)

				# header: pile icon + title + close
				var header := HBoxContainer.new()
				header.add_theme_constant_override("separation", 8)
				box.add_child(header)
				_icon = TextureRect.new()
				_icon.custom_minimum_size = Vector2(24, 24)
				_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				header.add_child(_icon)
				_title = Label.new()
				_title.add_theme_font_size_override("font_size", 16)
				_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				header.add_child(_title)
				var close := Button.new()
				close.text = "Close"
				close.pressed.connect(func() -> void: close_viewer())
				header.add_child(close)

				# the horizontal card scroll
				_scroll = ScrollContainer.new()
				_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
				_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
				_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				box.add_child(_scroll)
				_row = HBoxContainer.new()
				_row.add_theme_constant_override("separation", 10)
				# ROUND 43: the card thumbnails CENTER horizontally in the popup
				# (the user's "cards thumbnail horizontally centered in container
				# in popups") - the row expands to the scroll's width and centers
				# its children when they do not fill it
				_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				_row.alignment = BoxContainer.ALIGNMENT_CENTER
				_scroll.add_child(_row)


## Opens the popup for one pile. `cards` is the DuelState pile array;
## `show_faces` false renders covers (deck / opponent's extra deck);
## `reasons` true shows the "why it got here" line (grave / banished).
## ROUND 30: individual cards the viewer KNOWS (the deck's top cards
## seen via MSG_MOVE before a shuffle, the extra deck the owner knows)
## render their FACE even inside a cover pile - the engine told us.
func open_pile(_con: int, loc: int, cards: Array, owner_name: String,
								show_faces: bool, reasons: bool) -> void:
				for child in _row.get_children():
								child.queue_free()
				_icon.texture = ICONS.get(loc)
				var banished := loc == C.LOCATION_REMOVED
				_title.text = "%s - %s (%d)" % [PILE_NAMES.get(loc, "Pile"), owner_name, cards.size()]
				visible = true

				for card in cards:
								if card == null:
												continue
								# ROUND 31: card.known_face is the mirror's flag for "the
								# viewing side KNOWS this card's identity even inside this
								# cover pile" (was public before the move / the owner's own
								# extra deck) - the entry renders its FACE then. NOTE: this
								# is a DuelState.Card OBJECT, not a Dictionary: property
								# access (the old card.get(key, default) call hit Godot's
								# single-argument Object.get and errored every open).
								var known_face: bool = show_faces or card.known_face
								var entry := _make_entry(card, known_face, reasons, banished)
								_row.add_child(entry)

				# popup_appear: fade + settle (reference screen_vfx "popup_appear")
				modulate = Color(1, 1, 1, 0)
				var tw := create_tween()
				tw.tween_property(self, "modulate:a", 1.0, 0.14)
				await get_tree().process_frame
				# size to content: the popup EXPANDS HORIZONTALLY with its row
				# until it touches the pane's boundary (padding all around),
				# then the horizontal scroll carries the rest. The width is the
				# ROW's combined minimum size (a ScrollContainer reports a min
				# width of 0 - sizing to the popup's own size never grew it)
				var pane := get_parent_control()
				if pane != null:
								var max_w := pane.size.x - 48.0
								var content_w := _row.get_combined_minimum_size().x + 24.0 + 14.0
								custom_minimum_size = Vector2(minf(content_w, max_w), 0)
								size = Vector2(custom_minimum_size.x, 0)
								await get_tree().process_frame
								if visible:
												position = (pane.size - size) * 0.5 + Vector2(0, -30)


func _make_entry(card, show_face: bool, with_reason: bool, banished := false) -> Control:
				var entry := PanelContainer.new()
				var style := StyleBoxFlat.new()
				style.bg_color = Color(1, 1, 1, 0.04)
				style.set_corner_radius_all(4)
				style.content_margin_left = 4.0
				style.content_margin_right = 4.0
				style.content_margin_top = 4.0
				style.content_margin_bottom = 4.0
				entry.add_theme_stylebox_override("panel", style)

				var box := VBoxContainer.new()
				box.add_theme_constant_override("separation", 3)
				entry.add_child(box)

				# the art with the CAUSE OVERLAY at its bottom: a smaller
				# thumbnail of the cause card (the effect's card / the attacker /
				# the card that used this one as tribute or material) + the cause
				# icon texture, over a dim backdrop so it reads on any art
				var art_holder := Control.new()
				art_holder.custom_minimum_size = Vector2(ART_W, ART_H)
				box.add_child(art_holder)

				var art := TextureRect.new()
				art.custom_minimum_size = Vector2(ART_W, ART_H)
				art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				art.stretch_mode = TextureRect.STRETCH_SCALE
				var code: int = card.code
				art.set_meta("code", code)
				# ROUND 47: mouse-transparent art (badges / labels never eat hover)
				art.mouse_filter = Control.MOUSE_FILTER_IGNORE
				if show_face:
								# ROUND 47: the INSTANT cached-or-cover fetch - opening a 40-card
								# pile popup no longer decodes 40 images on the open frame (the
								# "heavy to recognize thumbnails" report); the late art swaps
								# in through _on_art_loaded below
								art.texture = CardThumbnailLoader.get_texture_small_cached(code)
				else:
								art.texture = CardThumbnailLoader.DEFAULT_TEXTURE
				art_holder.add_child(art)

				var cause_code := int(card.get("cause_code"))
				if with_reason and cause_code != 0 and cause_code != code:
								var overlay := PanelContainer.new()
								var overlay_style := StyleBoxFlat.new()
								overlay_style.bg_color = Color(0.02, 0.02, 0.04, 0.72)
								overlay_style.set_corner_radius_all(4)
								overlay_style.content_margin_left = 3.0
								overlay_style.content_margin_right = 3.0
								overlay_style.content_margin_top = 3.0
								overlay_style.content_margin_bottom = 3.0
								overlay.add_theme_stylebox_override("panel", overlay_style)
								overlay.anchor_left = 0.0
								overlay.anchor_right = 0.6
								overlay.anchor_top = 1.0
								overlay.anchor_bottom = 1.0
								overlay.offset_left = 2.0
								overlay.offset_top = -40.0
								overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
								var cause_row := HBoxContainer.new()
								cause_row.add_theme_constant_override("separation", 3)
								# ROUND 49: the whole cause overlay (row + icon) is
								# mouse-TRANSPARENT - the badge used to eat the hover,
								# so the preview never fired over the bottom of a
								# thumbnail ("custom badges blocking the preview")
								cause_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
								overlay.add_child(cause_row)
								# the cause texture (small): what HAPPENED (destroyed by
								# battle / effect, tributed, sent, used as material ...)
								var cause_icon := TextureRect.new()
								cause_icon.custom_minimum_size = Vector2(16, 16)
								cause_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
								cause_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
								var icon_path: String = C.reason_icon_path(int(card.get("move_reason")))
								if ResourceLoader.exists(icon_path):
												cause_icon.texture = load(icon_path)
								cause_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
								cause_row.add_child(cause_icon)
								# the smaller thumbnail of the CAUSE CARD
								# (ROUND 47: cached-or-cover, mouse-transparent)
								var cause_art := TextureRect.new()
								cause_art.custom_minimum_size = Vector2(24, 35)
								cause_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
								cause_art.stretch_mode = TextureRect.STRETCH_SCALE
								cause_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
								cause_art.texture = CardThumbnailLoader.get_texture_small_cached(cause_code)
								cause_row.add_child(cause_art)
								art_holder.add_child(overlay)

				if with_reason:
								var reason := Label.new()
								var cause_name := ""
								if cause_code != 0:
												var data: Dictionary = CardDatabase.get_card(cause_code)
												cause_name = str(data.get("name", ""))
								reason.text = C.reason_text_full(int(card.get("move_reason")), cause_name, banished)
								reason.add_theme_font_size_override("font_size", 10)
								reason.custom_minimum_size = Vector2(ART_W, 26)
								reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
								reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
								reason.modulate = Color(1, 1, 1, 0.72)
								# ROUND 47: mouse-transparent (the entry's own hover inspects)
								reason.mouse_filter = Control.MOUSE_FILTER_IGNORE
								box.add_child(reason)

				var full_text := C.reason_text_full(int(card.get("move_reason")),
												str(CardDatabase.get_card(cause_code).get("name", "")), banished)
				if not full_text.is_empty():
								entry.tooltip_text = "%s\n%s" % [str(CardDatabase.get_card(code).get("name", "")), full_text]

				var inspect := func() -> void:
								if show_face and code != 0:
												card_inspected.emit(code)
				entry.mouse_filter = Control.MOUSE_FILTER_STOP
				entry.mouse_entered.connect(inspect)
				return entry


func close_viewer() -> void:
				visible = false
				card_inspected.emit(0)


func _unhandled_input(event: InputEvent) -> void:
				if visible and event is InputEventMouseButton and event.pressed:
								close_viewer()
								get_viewport().set_input_as_handled()


func is_open() -> bool:
				return visible


## A downscaled art finished loading - swap it onto every entry that
## still shows the cover for that code.
func _on_art_loaded(code: int, texture: Texture2D) -> void:
				if texture == null or texture == CardThumbnailLoader.DEFAULT_TEXTURE:
								return
				if not visible or _row == null:
								return
				for entry in _row.get_children():
								var art := (entry as PanelContainer).find_children("*", "TextureRect", true, false)
								if art.is_empty():
												continue
								var tex := art[0] as TextureRect
								if tex.texture == CardThumbnailLoader.DEFAULT_TEXTURE and tex.has_meta("code") \
																and int(tex.get_meta("code")) == code:
												tex.texture = texture
