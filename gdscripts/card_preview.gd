extends PanelContainer

const BASE_ASSET_PATH := "res://assets/themes/default/textures/"

## Duel-zone constants (LOCATION_MZONE for the trap-monster check)
const DC := preload("res://gdscripts/duel/DuelConstants.gd")

# ROUND 32 counter badges: counter TYPE values the script pack itself
# names (card_counter_constants.lua) plus the common script conventions
# -> display name + matching texture in textures/counters/. Unknown
# types fall back to the generic counter texture (the count is the
# information; the type name shows in the tooltip).
const COUNTER_NAMES := {
				0x1: "Spell Counter", 0x3: "Bushido Counter", 0x10: "Feather Counter",
				0x37: "Kaiju Counter", 0x1009: "Venom Counter", 0x100e: "A-Counter",
				0x1019: "Fog Counter", 0x1041: "Predator Counter", 0x217: "EC Counter",
				0x211: "Resonance Counter", 0x1148: "Signal Counter",
}
const COUNTER_TEX_HINTS := {
				0x1: "Spell", 0x3: "Bushido", 0x10: "BlackFeather", 0x37: "Kaiju",
				0x1009: "Venom", 0x100e: "A", 0x1019: "Fog", 0x1041: "Predator",
}

# Special Egyptian Divine Beast Card IDs
const SLIFER_ID := 10000020
const OBELISK_ID := 10000000
const RA_ID := 10000010

# --- Link Arrow Lookup Arrays (from def value) ---
const TL_ARROW := [64,66,68,69,77,196,325,448,490]
const T_ARROW := [128,130,131,132,133,134,135,136,138,139,160,161,162,163,166,168,170,173,175,196,387,388,390,422,448,490,384]
const TR_ARROW := [256,257,260,325,387,388,390,422,448,490,288,384]
const L_ARROW := [8,9,10,12,14,40,41,42,43,45,46,47,77,136,138,139,168,170,173,175,490]
const R_ARROW := [32,33,34,36,38,39,40,41,42,43,45,46,47,160,161,162,163,166,168,170,173,175,422,490,37,288]
const BL_ARROW := [1,3,5,7,9,33,39,41,43,45,47,69,77,131,133,135,139,161,163,173,175,257,325,387,37]
const B_ARROW := [2,3,6,7,10,14,34,38,39,42,43,46,47,66,130,131,134,135,138,139,162,163,166,170,175,387,390,422,490]
const BR_ARROW := [4,5,6,7,12,14,36,38,39,45,46,47,68,69,77,132,133,134,135,166,173,175,196,260,325,388,390,422,37]

var current_card_id := -1

# ---- ROUND 29: live duel values styling ----
# The duel scene passes the engine's live query values (QUERY_FULL) so
# changes to a hovered card show on the preview:
#   - atk/def/level/rank/scale INCREASED or DECREASED -> green / red
#   - atk/def REPLACED (the engine's base was set - "becomes X") and
#     name / desc / race replaced -> dark foreground (no color), the
#     race icon swaps its texture with a dark background behind it
#   - attribute / card-type changes just swap the related icon / badge
#     (the art stays the original card)
const LIVE_GREEN := Color(0.30, 0.85, 0.40)
const LIVE_RED := Color(0.92, 0.30, 0.28)

## the dark "replaced" foreground - muted so it reads on light AND dark
## themes (a fixed dark gray on light panels, a dimmer gray on dark).
func _replaced_color() -> Color:
				return Color(0.55, 0.57, 0.60) if ThemeManager.is_dark() \
												else Color(0.26, 0.28, 0.30)

## the dark plate behind a REPLACED race icon
var _race_backdrop: ColorRect
## identity of the last rendered live-values snapshot (skip re-render
## when re-hovering an unchanged card)
var _live_key := ""
## ROUND 47: the code whose FULL art is still upgrading in the background
## (the preview already shows the small / 3D art; the worker thread lands
## the full-size one here)
var _want_full_art := 0

# themed styleboxes for the description backdrop (normal / focused)
var _desc_base_style: StyleBoxFlat
var _desc_focus_style: StyleBoxFlat

# --- Node References ---
@onready var card_preview_texture = $PreviewContainer/HBoxContainer/CardPreviewTexture
@onready var badges_bar = $PreviewContainer/HBoxContainer/ScrollContainer/CardProperiesBadgesBar

@onready var pendulum_preview = badges_bar.get_node("PendulumScalePreview")
@onready var links_preview = badges_bar.get_node("LinksPreview")
@onready var level_rank_preview = badges_bar.get_node("LevelRankPreview")
@onready var monster_type_preview = badges_bar.get_node("MonsterTypePreview")
@onready var spell_trap_type_preview = badges_bar.get_node("SpellTrapTypePreview")
## ROUND 32: the dormant CountersPreview template (same design as the
## level / rank badge) - shown per counter type on the card, cloned for
## MULTIPLE counters (one badge per type).
@onready var counters_preview = badges_bar.get_node("CountersPreview")
var _counter_clones: Array = []

@onready var header_panel = $PreviewContainer/CardInfo/HeaderPanel
@onready var card_info_panel = $PreviewContainer/CardInfo
@onready var card_name_label = $PreviewContainer/CardInfo/HeaderPanel/CardProperties/CardName
@onready var monster_atk_def = $PreviewContainer/CardInfo/HeaderPanel/CardProperties/MonsterAtkDef
@onready var atk_count = $PreviewContainer/CardInfo/HeaderPanel/CardProperties/MonsterAtkDef/HFlowContainer/Atk/Count
@onready var def_count = $PreviewContainer/CardInfo/HeaderPanel/CardProperties/MonsterAtkDef/HFlowContainer/Def/Count
@onready var card_desc_label = $PreviewContainer/CardInfo/CardDescription/ScrollContainer/RichTextLabel
@onready var desc_scroll = $PreviewContainer/CardInfo/CardDescription/ScrollContainer

func _ready() -> void:
				card_name_label.bbcode_enabled = true
				card_desc_label.bbcode_enabled = true
				# the description label sizes itself to its full text so the outer
				# ScrollContainer can actually scroll it (its own scrolling is off,
				# so the wheel always reaches the ScrollContainer)
				card_desc_label.fit_content = true
				card_desc_label.scroll_active = false
				# the RichTextLabel would otherwise EAT mouse wheel events even with
				# its scrolling disabled - ignoring mouse input entirely hands the
				# wheel over to the surrounding ScrollContainer (keyboard scrolling
				# still works through the ScrollContainer's own focus + gui_input)
				card_desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				card_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				# the description box is part of the keyboard navigation: focus it
				# (click or arrow keys) and scroll it with Up/Down
				desc_scroll.focus_mode = Control.FOCUS_ALL
				desc_scroll.tooltip_text = "Click, then use Up/Down to scroll the description"
				desc_scroll.gui_input.connect(_on_desc_scroll_input)
				# bright frame around the description box while it holds focus
				_setup_desc_focus_frame()
				# panel colors follow the theme brightness (light theme -> light
				# panels with dark text, dark theme -> dark panels with light text)
				_apply_theme_colors()
				# capture each stat label's scene color BEFORE any live styling
				# touches them (see _clear_label_color)
				_capture_base_label_colors()
				if not ThemeManager.theme_changed.is_connected(_on_theme_changed):
								ThemeManager.theme_changed.connect(_on_theme_changed)
				# ROUND 47: the full-size art lands silently when the worker
				# thread finishes it (the preview already shows the small art)
				if not CardThumbnailLoader.thumbnail_loaded.is_connected(_on_full_thumb):
								CardThumbnailLoader.thumbnail_loaded.connect(_on_full_thumb)


## ROUND 47: the hovered card's FULL art arrived from the loader's worker
## thread - swap it in directly (no flip; the preview already showed the
## small / 3D art for this card).
func _on_full_thumb(code: int, texture: Texture2D) -> void:
				if texture == null or texture == CardThumbnailLoader.DEFAULT_TEXTURE:
								return
				if code != _want_full_art or code != current_card_id:
								return
				_want_full_art = 0
				card_preview_texture.set_texture_direct(texture)


func _on_theme_changed(_theme_name: String) -> void:
				_apply_theme_colors()


## Recolors the preview-internal panels (ATK/DEF box, description backdrop)
## for the current theme so their text always keeps a readable contrast.
func _apply_theme_colors() -> void:
				var dark := ThemeManager.is_dark()

				# ATK / DEF box (labels use the theme text color)
				var atkdef_box := StyleBoxFlat.new()
				atkdef_box.bg_color = Color(0.2, 0.2, 0.2, 0.68) if dark else Color(0.93, 0.92, 0.88, 0.85)
				atkdef_box.corner_radius_top_left = 20
				atkdef_box.corner_radius_top_right = 20
				monster_atk_def.add_theme_stylebox_override("panel", atkdef_box)

				# description backdrop
				_desc_base_style = StyleBoxFlat.new()
				_desc_base_style.bg_color = Color(0.122, 0.122, 0.122, 1.0) if dark else Color(0.97, 0.96, 0.93, 1.0)
				_desc_base_style.corner_radius_bottom_right = 30
				_desc_base_style.corner_radius_bottom_left = 30
				var desc_panel := desc_scroll.get_parent() as Control
				if desc_panel != null and not desc_scroll.has_focus():
								desc_panel.add_theme_stylebox_override("panel", _desc_base_style)

				# refresh the focus frame styles too (they duplicate the base shape)
				if _desc_focus_style != null:
								var focus_style: StyleBoxFlat = _desc_base_style.duplicate() as StyleBoxFlat
								focus_style.set_border_width_all(3)
								focus_style.border_color = Color(1.0, 0.97, 0.55, 0.9)
								_desc_focus_style = focus_style
								if desc_panel != null and desc_scroll.has_focus():
												desc_panel.add_theme_stylebox_override("panel", _desc_focus_style)


## Loads a texture relative to the current theme's textures/ folder with
## automatic fallback to the default theme.
func _tex(rel: String) -> Texture2D:
				var t := ThemeManager.get_texture("textures/" + rel)
				if t != null:
								return t
				return load(BASE_ASSET_PATH + rel) as Texture2D

## Highlight frame drawn around the description box while it is focused, so
## the keyboard focus position is always visible.
func _setup_desc_focus_frame() -> void:
				var desc_panel := desc_scroll.get_parent() as Control
				if desc_panel == null:
								return
				var focus_style := StyleBoxFlat.new()
				focus_style.set_border_width_all(3)
				focus_style.border_color = Color(1.0, 0.97, 0.55, 0.9)
				focus_style.corner_radius_bottom_right = 30
				focus_style.corner_radius_bottom_left = 30
				_desc_focus_style = focus_style
				var halo := focus_style.duplicate() as StyleBoxFlat
				halo.set_border_width_all(6)
				halo.border_color = Color(1.0, 0.85, 0.2, 0.28)
				desc_scroll.focus_entered.connect(func():
								if _desc_focus_style != null:
												desc_panel.add_theme_stylebox_override("panel", _desc_focus_style)
								desc_panel.queue_redraw()
				)
				desc_scroll.focus_exited.connect(func():
								if _desc_base_style != null:
												desc_panel.add_theme_stylebox_override("panel", _desc_base_style)
								desc_panel.queue_redraw()
				)
				# soft halo ring: painted on every panel repaint while focused
				desc_panel.draw.connect(func():
								if desc_scroll.has_focus():
												desc_panel.draw_style_box(halo, Rect2(Vector2(-2, -2), desc_panel.size + Vector2(4, 4)))
				)

## Keyboard scrolling of the card description (hold to scroll continuously).
## At the scroll limits the event is released so keyboard focus transitions
## to the neighboring regions (deck / search panels).
func _on_desc_scroll_input(event: InputEvent) -> void:
				if not (event is InputEventKey and event.pressed):
								return
				var handled := false
				match event.keycode:
								KEY_UP:
												handled = _desc_scroll_by(-28)
								KEY_DOWN:
												handled = _desc_scroll_by(28)
								KEY_PAGEUP:
												handled = _desc_scroll_by(-200)
								KEY_PAGEDOWN:
												handled = _desc_scroll_by(200)
								KEY_HOME:
												desc_scroll.scroll_vertical = 0
												handled = true
								KEY_END:
												desc_scroll.scroll_vertical = 1000000
												handled = true
				if handled:
								desc_scroll.accept_event()

func _desc_scroll_by(delta: int) -> bool:
				var target := maxi(0, desc_scroll.scroll_vertical + delta)
				if target == desc_scroll.scroll_vertical:
								return false
				desc_scroll.scroll_vertical = target
				return true

func update_preview(card_data: Dictionary, live: Dictionary = {}) -> void:
				var new_id = card_data.get("id", 0)
				# live updates re-render even for the same card (values changed) -
				# but only when the live values actually moved (a re-hover of an
				# unchanged card must not replay the flip animation)
				if new_id == current_card_id:
								if live.is_empty() and _live_key.is_empty():
												return
								if _live_key == _live_values_key(live):
												return
				current_card_id = new_id
				_live_key = _live_values_key(live)
				_apply_card_data(card_data, live)


## ROUND 47: the UNKNOWN-card presentation - for a card the viewer may
## NOT identify (the far side's hand, an opponent's set card, a deck top,
## a code the card database lacks): the CARD COVER texture (no flip), a
## GRAYED TRANSLUCENT info column (header + description), every badge
## HIDDEN and EMPTY text - never a fabricated level-0 / ATK-0 monster
## panel (the owner: "hover on unknown cards reflected in preview ui by
## card cover texture, gray transparent CardInfo/HeaderPanel...hidden
## badges and empty text").
func show_unknown() -> void:
				current_card_id = -1
				_live_key = ""
				_want_full_art = 0
				card_preview_texture.set_cover_direct()
				level_rank_preview.visible = false
				pendulum_preview.visible = false
				links_preview.visible = false
				monster_type_preview.visible = false
				spell_trap_type_preview.visible = false
				counters_preview.visible = false
				for clone in _counter_clones:
								(clone as Control).visible = false
				header_panel.modulate = Color(0.62, 0.64, 0.68, 0.55)
				card_info_panel.modulate = Color(0.62, 0.64, 0.68, 0.45)
				monster_atk_def.visible = false
				card_name_label.text = ""
				card_desc_label.clear()
				card_desc_label.text = ""


## The compact identity of a live-values snapshot (the fields the
## preview renders - any change re-renders, identical values do not).
func _live_values_key(live: Dictionary) -> String:
				if live.is_empty():
								return ""
				return "%d/%d/%d/%d/%d/%d/%d/%d/%d/%d/%d/%s/%s/%d" % [
												int(live.get("atk", 0)), int(live.get("base_atk", 0)),
												int(live.get("def", 0)), int(live.get("base_def", 0)),
												int(live.get("level", 0)), int(live.get("rank", 0)),
												int(live.get("race", 0)), int(live.get("attribute", 0)),
												int(live.get("type", 0)), int(live.get("alias", 0)),
												int(live.get("status", 0)),
												str(live.get("hints", [])),
												str(live.get("counters", _counter_fallback_key(live))),
												int(live.get("loc", -1)),
				]


## The event-tracked counters (MSG_ADD_COUNTER / REMOVE_COUNTER keys)
## when no authoritative QUERY_COUNTERS list arrived yet.
func _counter_fallback_key(live: Dictionary) -> String:
				var parts: Array[String] = []
				for k in live.keys():
								if k.begins_with("counter_") and int(live[k]) > 0:
												parts.append(k + "=" + str(int(live[k])))
				return ",".join(parts)

func _apply_card_data(data: Dictionary, live: Dictionary = {}) -> void:
				var ctype: int = data.get("type", 0)
				var attribute: int = data.get("attribute", 0)
				var race: int = data.get("race", 0)
				var raw_level: int = data.get("level", 0)

				# Fix for ATK/DEF: Check both "attack"/"atk" and "defense"/"def" keys
				var attack: int = data.get("atk", data.get("attack", 0))
				var defense: int = data.get("def", data.get("defense", 0))

				# Unpack level and pendulum scales
				# (cdb level field: bits 0-7 level, bits 16-23 right scale, bits 24-31 left scale)
				var actual_level := raw_level & 0xFF
				var lscale := (raw_level >> 24) & 0xFF
				var rscale := (raw_level >> 16) & 0xFF

				# LIVE values from the engine (duel preview only): a monster on
				# the field may have modified stats / race / attribute / type /
				# alias - those render in place of the printed ones with their
				# color rules
				var live_type := int(live.get("type", ctype))
				var live_level := int(live.get("level", actual_level))
				var live_race := int(live.get("race", race))
				var live_attribute := int(live.get("attribute", attribute))
				var live_lscale := int(live.get("lscale", lscale))
				var live_rscale := int(live.get("rscale", rscale))

				var is_spell = live_type & SearchMaps.TYPE_SPELL
				var is_trap = live_type & SearchMaps.TYPE_TRAP
				var is_monster = not (is_spell or is_trap)
				var is_link = live_type & SearchMaps.TYPE_LINK
				# ROUND 32 trap monsters ("summoned as an effect monster" traps:
				# Silhouhatte Trick, Embodiment of Apophis, Zoma ...): the type
				# KEEPS the trap bit while the card stands in a MONSTER zone -
				# the preview then shows its monster side (level badge, race /
				# attribute icons, ATK / DEF) NEXT TO the trap type badge,
				# exactly like the real clients render an on-field trap monster.
				var is_trap_monster := is_trap and int(live.get("loc", -1)) == DC.LOCATION_MZONE
				var shows_monster := is_monster or is_trap_monster

				# 1. Update Texture and Play Animation
				# ROUND 47: reset the unknown mode's grayed panels, then fetch
				# the art: full-size cache first; a COLD miss falls back to the
				# small (3D) cache (instant decode, no flip-on-cover wait) and
				# the full art upgrades silently when the worker lands it.
				header_panel.modulate = Color(1, 1, 1, 1)
				card_info_panel.modulate = Color(1, 1, 1, 1)
				# ROUND 49: the hover preview is INSTANT - the full cache, then
				# the small (3D) cache, then a BLOCKING small decode (a few ms,
				# one card): the preview never sits on the cover waiting for
				# the worker thread while the user hovers a thumbnail ("late
				# and delay in card preview ui animation when hover on
				# thumbnails in deck, grave, banish..etc preview popups").
				# The full art still upgrades silently when the worker lands it.
				var card_texture: Texture2D = CardThumbnailLoader.get_texture(current_card_id)
				if card_texture == CardThumbnailLoader.DEFAULT_TEXTURE and current_card_id > 0:
								card_texture = CardThumbnailLoader.get_texture_small_blocking(current_card_id)
								_want_full_art = current_card_id
				else:
								_want_full_art = 0
				card_preview_texture.play_flip_animation(card_texture)

				# 2. Update Badges Visibility & Textures
				_update_badges(live_type, live_attribute, live_race, live_level,
												int(live.get("def", defense)), live_lscale, live_rscale,
												is_link, data, is_trap_monster)

				# 2b. ROUND 32: counter badges (one per counter type, only when
				# the card actually has counters)
				_update_counter_badges(live)

				# 3. Update Header Color
				_update_header_color(live_type, current_card_id)

				# 4. Update Name & Description
				_update_texts(data, current_card_id, live)

				# 5. Update ATK / DEF (trap monsters show their monster stats too)
				monster_atk_def.visible = shows_monster
				if shows_monster:
								_update_stat_label(atk_count, live, "atk", "base_atk", attack)
								var def_node = monster_atk_def.get_node("HFlowContainer/Def")
								def_node.visible = not is_link
								if not is_link:
												_update_stat_label(def_count, live, "def", "base_def", defense)

				# 6. level / rank / pendulum scale colors (increased / decreased)
				_style_level_badges(live, actual_level, lscale, rscale)

func _update_badges(ctype: int, attribute: int, race: int, level: int, def_val: int, lscale: int, rscale: int,
								is_link := (ctype & SearchMaps.TYPE_LINK) != 0, data: Dictionary = {},
								trap_monster := false) -> void:
				var is_spell = ctype & SearchMaps.TYPE_SPELL
				var is_trap = ctype & SearchMaps.TYPE_TRAP
				var is_monster = not (is_spell or is_trap) or trap_monster
				var is_xyz = ctype & SearchMaps.TYPE_XYZ
				var is_pendulum = ctype & SearchMaps.TYPE_PENDULUM

				# Level/Rank (Link monsters don't show standard level/rank badge)
				level_rank_preview.visible = is_monster and not is_link
				if level_rank_preview.visible:
								var tex_path := "level_rank_pendulum_links/rank.png" if is_xyz else "level_rank_pendulum_links/level.png"
								level_rank_preview.get_node("VBoxContainer/LevelRankTexture").texture = _tex(tex_path)
								level_rank_preview.get_node("VBoxContainer/Count").text = str(level)

				# Pendulum
				pendulum_preview.visible = is_pendulum
				if pendulum_preview.visible:
								pendulum_preview.get_node("VBoxContainer/PendulumScaleTexture").texture = _tex("level_rank_pendulum_links/pendulum_scale.png")
								# single number - use the left scale, or the higher one for
								# asymmetric cards
								var scale_value := lscale if lscale >= rscale else rscale
								pendulum_preview.get_node("VBoxContainer/Count").text = str(scale_value)

				# Link Arrows
				links_preview.visible = is_link
				if links_preview.visible:
								var link_count = _update_link_arrows(def_val)
								# Update the Count node right in the middle of the link grid
								links_preview.get_node("GridContainer/Count").text = str(link_count)

				# Monster Type (Race & Attribute) - trap monsters show their
				# monster side here too (their cdb rows carry race / attribute)
				monster_type_preview.visible = is_monster
				if monster_type_preview.visible:
								monster_type_preview.get_node("VBoxContainer/MonsterAttribute").texture = _get_attribute_texture(attribute)
								var race_icon: TextureRect = monster_type_preview.get_node("VBoxContainer/MonsterRace")
								race_icon.texture = _get_race_texture(race)
								_set_race_backdrop(race_icon, race, int(data.get("race", race)))

				# Spell/Trap Type - stays visible for a trap monster as well (an
				# on-field Apophis is BOTH: a standing monster AND a trap card)
				spell_trap_type_preview.visible = is_spell or is_trap
				if spell_trap_type_preview.visible:
								var st_attr_tex := _tex("attributes/spell.png" if is_spell else "attributes/trap.png")
								spell_trap_type_preview.get_node("VBoxContainer/SpellTrapAttribute").texture = st_attr_tex
								var st_type_tex = _get_spell_trap_type_texture(ctype)
								spell_trap_type_preview.get_node("VBoxContainer/SpellTrapType").texture = st_type_tex


# ============================================================
# ROUND 32 - counter badges (one per counter type on the card)
# ============================================================

## Counter badges in the SAME design as the level / rank badge: one
## badge per counter TYPE the card carries (QUERY_COUNTERS list, or the
## event-tracked counter_%d keys before a query lands), each showing
## the count over the counter's texture (a named counter picks its own
## texture, unknown types use the generic one). A card with no
## counters shows nothing at all.
func _update_counter_badges(live: Dictionary) -> void:
				var counters: Array = []
				if live.has("counters"):
								counters = live["counters"]
				else:
								for k in live.keys():
												if k.begins_with("counter_") and int(live[k]) > 0:
																counters.append({"type": k.substr(8).to_int(), "count": int(live[k])})
				# hide every existing badge first (template + clones)
				counters_preview.visible = false
				counters_preview.tooltip_text = ""
				for clone in _counter_clones:
								(clone as Control).visible = false
				for i in counters.size():
								var entry: Dictionary = counters[i]
								var ctype := int(entry.get("type", 0))
								var count := int(entry.get("count", 0))
								if count <= 0:
												continue
								var badge: Control = counters_preview if i == 0 else _counter_clone(i)
								badge.visible = true
								(badge.get_node("VBoxContainer/Count") as Label).text = str(count)
								(badge.get_node("VBoxContainer/CounterTexture") as TextureRect).texture = _counter_texture(ctype)
								badge.tooltip_text = _counter_name(ctype) + " x%d" % count


## A clone of the CountersPreview template for the Nth counter type
## (same stylebox, same layout - the tscn node is the design source).
func _counter_clone(index: int) -> Control:
				while _counter_clones.size() < index:
								var clone := counters_preview.duplicate() as Control
								badges_bar.add_child(clone)
								_counter_clones.append(clone)
				return _counter_clones[index - 1]


## The counter's display name (known types are named, unknown ones say
## the type value - still fully truthful).
func _counter_name(ctype: int) -> String:
				if COUNTER_NAMES.has(ctype):
								return str(COUNTER_NAMES[ctype])
				return "Counter (type 0x%x)" % ctype


## The counter's badge texture: known types try their named texture
## (counters/<Name>Counter-DULI.png), everything else the generic one.
func _counter_texture(ctype: int) -> Texture2D:
				if COUNTER_TEX_HINTS.has(ctype):
								var hint := str(COUNTER_TEX_HINTS[ctype])
								for suffix in ["-DULI", "-DG", ""]:
												var tex := _tex("counters/%sCounter%s.png" % [hint, suffix])
												if tex != null:
																return tex
				return _tex("counters/Counter-DULI.png")


# ============================================================
# ROUND 29 - live duel value styling
# ============================================================

## One ATK / DEF label with the engine's live values:
##   - live != base -> a temporary modification is active: GREEN when
##     higher than the base, RED when lower
##   - base != the printed stat (or a \"?\" turned concrete) -> the stat
##     was REPLACED by an effect: dark foreground, no color
##   - untouched -> the default theme label color
func _update_stat_label(label: Label, live: Dictionary, key: String, base_key: String,
								printed: int) -> void:
				var current := int(live.get(key, printed))
				var base := int(live.get(base_key, printed))
				label.text = "?" if current < 0 else str(current)
				if live.is_empty():
								label.remove_theme_color_override("font_color")
								return
				if current != base:
								label.add_theme_color_override("font_color",
																LIVE_GREEN if current > base else LIVE_RED)
				elif base != printed or (printed < 0 and current >= 0):
								label.add_theme_color_override("font_color", _replaced_color())
				else:
								label.remove_theme_color_override("font_color")


## Level / rank / pendulum scale counts: higher than the printed value
## -> green, lower -> red (the engine reports one combined value - no
## base split exists for levels, so a \"becomes X\" reads by its sign).
func _style_level_badges(live: Dictionary, printed_level: int, printed_lscale: int,
								printed_rscale: int) -> void:
				if live.is_empty():
								_clear_label_color(level_rank_preview.get_node("VBoxContainer/Count"))
								_clear_label_color(pendulum_preview.get_node("VBoxContainer/Count"))
								return
				var level_lbl: Label = level_rank_preview.get_node("VBoxContainer/Count")
				var live_level := int(live.get("level", printed_level))
				if live_level != printed_level:
								level_lbl.add_theme_color_override("font_color",
																LIVE_GREEN if live_level > printed_level else LIVE_RED)
				else:
								_clear_label_color(level_lbl)
				var scale_lbl: Label = pendulum_preview.get_node("VBoxContainer/Count")
				var live_lscale := int(live.get("lscale", printed_lscale))
				var live_rscale := int(live.get("rscale", printed_rscale))
				var live_scale := live_lscale if live_lscale >= live_rscale else live_rscale
				var printed_scale := printed_lscale if printed_lscale >= printed_rscale else printed_rscale
				if live_scale != printed_scale and pendulum_preview.visible:
								scale_lbl.add_theme_color_override("font_color",
																LIVE_GREEN if live_scale > printed_scale else LIVE_RED)
				else:
								_clear_label_color(scale_lbl)


## Each stat label's ORIGINAL (scene-defined) font color, captured once
## at ready. ROUND 30: `remove_theme_color_override` also strips the
## .tscn's own BLACK theme_override - the label then falls back to the
## THEME's default (light) color and the level / rank count turned
## light in every live (duel) preview. Restoring the captured color
## keeps the dark scene default.
var _label_base_colors := {}


func _capture_base_label_colors() -> void:
				for node in [
												level_rank_preview.get_node("VBoxContainer/Count"),
												pendulum_preview.get_node("VBoxContainer/Count"),
												links_preview.get_node("GridContainer/Count"),
												atk_count, def_count,
				]:
								var lbl := node as Label
								if lbl != null:
												_label_base_colors[lbl.get_instance_id()] = \
																				lbl.get_theme_color("font_color")


func _clear_label_color(label: Label) -> void:
				if label == null:
								return
				var base = _label_base_colors.get(label.get_instance_id())
				if base != null:
								label.add_theme_color_override("font_color", base)
				else:
								# unknown label: fall back to the remove (no captured base)
								label.remove_theme_color_override("font_color")


## The race was REPLACED ("this card is treated as a ..."): the icon
## swaps to the new race and a dark plate appears BEHIND it so the change
## reads at a glance (round 29 rule: dark foreground, dark background,
## swapped texture).
func _set_race_backdrop(race_icon: TextureRect, live_race: int, printed_race: int) -> void:
				if live_race == printed_race:
								if _race_backdrop != null:
												_race_backdrop.visible = false
								return
				if _race_backdrop == null:
								_race_backdrop = ColorRect.new()
								_race_backdrop.color = Color(0.16, 0.05, 0.02, 0.92)
								_race_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
								_race_backdrop.show_behind_parent = true
								_race_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
								race_icon.add_child(_race_backdrop)
				_race_backdrop.visible = race_icon.visible


# Uses the exact lookup lists provided to determine active arrows and count
func _update_link_arrows(def_value: int) -> int:
				var grid = links_preview.get_node("GridContainer")
				var count := 0
				
				if T_ARROW.has(def_value):
								grid.get_node("t").texture = _tex("level_rank_pendulum_links/t_active.png")
								count += 1
				else:
								grid.get_node("t").texture = _tex("level_rank_pendulum_links/t.png")

				if TL_ARROW.has(def_value):
								grid.get_node("tl").texture = _tex("level_rank_pendulum_links/tl_active.png")
								count += 1
				else:
								grid.get_node("tl").texture = _tex("level_rank_pendulum_links/tl.png")

				if TR_ARROW.has(def_value):
								grid.get_node("tr").texture = _tex("level_rank_pendulum_links/tr_active.png")
								count += 1
				else:
								grid.get_node("tr").texture = _tex("level_rank_pendulum_links/tr.png")

				if L_ARROW.has(def_value):
								grid.get_node("l").texture = _tex("level_rank_pendulum_links/l_active.png")
								count += 1
				else:
								grid.get_node("l").texture = _tex("level_rank_pendulum_links/l.png")

				if R_ARROW.has(def_value):
								grid.get_node("r").texture = _tex("level_rank_pendulum_links/r_active.png")
								count += 1
				else:
								grid.get_node("r").texture = _tex("level_rank_pendulum_links/r.png")

				if BL_ARROW.has(def_value):
								grid.get_node("bl").texture = _tex("level_rank_pendulum_links/bl_active.png")
								count += 1
				else:
								grid.get_node("bl").texture = _tex("level_rank_pendulum_links/bl.png")

				if B_ARROW.has(def_value):
								grid.get_node("b").texture = _tex("level_rank_pendulum_links/b_active.png")
								count += 1
				else:
								grid.get_node("b").texture = _tex("level_rank_pendulum_links/b.png")

				if BR_ARROW.has(def_value):
								grid.get_node("br").texture = _tex("level_rank_pendulum_links/br_active.png")
								count += 1
				else:
								grid.get_node("br").texture = _tex("level_rank_pendulum_links/br.png")
								
				return count

func _update_header_color(ctype: int, card_id: int) -> void:
				var color = Color.WHITE
				
				match card_id:
								OBELISK_ID: color = Color("3352b2ff")
								SLIFER_ID: color = Color("b61100ff")
								RA_ID: color = Color("fada00ff")
								_:
												if ctype & SearchMaps.TYPE_LINK: color = Color("22497dff")
												elif ctype & SearchMaps.TYPE_XYZ: color = Color("0c071bff")
												elif ctype & SearchMaps.TYPE_SYNCHRO: color = Color("c5c5c5ff")
												elif ctype & SearchMaps.TYPE_FUSION: color = Color("693374ff")
												elif ctype & SearchMaps.TYPE_RITUAL: color = Color("3f70bbff")
												elif ctype & SearchMaps.TYPE_SPELL: color = Color("389563ff")
												elif ctype & SearchMaps.TYPE_TRAP: color = Color("a22f52ff")
												elif ctype & SearchMaps.TYPE_TOKEN: color = Color("716d61ff")
												elif ctype & SearchMaps.TYPE_NORMAL: color = Color("e4be44ff")
												elif ctype & SearchMaps.TYPE_EFFECT: color = Color("c06932ff")

				
				header_panel.self_modulate = color

func _update_texts(data: Dictionary, card_id: int, live: Dictionary = {}) -> void:
				var card_name = data.get("name", "Unknown")
				var card_desc = data.get("desc", "")

				# ROUND 29 - a REPLACED name (the engine's alias - "this card's
				# name becomes ...") shows the NEW name in the dark replaced
				# style (no color, muted); the description also carries the
				# engine's per-card client hints (CHINT_DESC_ADD) as added lines
				var name_replaced := false
				if not live.is_empty() and int(live.get("alias", 0)) != 0 \
												and int(live.get("alias", 0)) != card_id:
								var alias_data := CardDatabase.get_card(int(live.get("alias", 0)))
								if not alias_data.is_empty() and str(alias_data.get("name", "")) != "":
												card_name = str(alias_data.get("name"))
												name_replaced = true
				match card_id:
								OBELISK_ID:
												#card_name_label.add_theme_color_override("font_color", Color("0062c4ff"))
												#card_name_label.add_theme_color_override("font_outline_color", Color("00005bff"))
												card_name_label.text = "[shake rate=20.0 level=5 connected=1][b][color=0062c4ff][outline_color=00005bff][outline_size=10]" + card_name
								SLIFER_ID:
												#card_name_label.add_theme_color_override("font_color", Color("ff834eff"))
												#card_name_label.add_theme_color_override("font_outline_color", Color("fb0000ff"))
												card_name_label.text = "[wave amp=50 freq=5][color=FFA07A][outline_color=ff0402ff][outline_size=10][b]" + card_name + "[/b]" # [fade start=4 length=14] [tornado radius=10.0 freq=1.0 connected=1]
								RA_ID:
												#card_name_label.add_theme_color_override("font_color", Color("4e2e00ff"))
												#card_name_label.add_theme_color_override("font_outline_color", Color("ff9b32ff"))
												card_name_label.text = "[pulse freq=1.0 color=#d5480055 ease=-2.0][color=4e2e00ff][outline_color=ff9b32ff][outline_size=15][b]" + card_name + "[/b]" # [rainbow freq=1.0 sat=0.8 val=0.8 speed=1.0]
								_:
												card_name_label.remove_theme_color_override("font_color")
												card_name_label.remove_theme_color_override("font_outline_color")
												card_name_label.text = "[b]" + card_name + "[/b]"
				if name_replaced:
								card_name_label.add_theme_color_override("font_color", _replaced_color())
				else:
								card_name_label.remove_theme_color_override("font_color")

				var hints: Array = live.get("hints", [])
				if hints.is_empty():
								card_desc_label.text = card_desc
				else:
								# the engine's ongoing per-card effect hints, appended
								# under the printed text in the dark replaced style
								var hint_lines := ""
								for value in hints:
												var htext := CardDatabase.decode_description(int(value))
												if not htext.is_empty():
																hint_lines += "\n[color=" + _replaced_color().to_html(false) \
																								+ "]\u2022 " + htext + "[/color]"
								card_desc_label.text = card_desc + hint_lines

# --- Helper Functions for Textures ---
func _get_attribute_texture(attr: int) -> Texture2D:
				var attr_name = SearchMaps.ATTRIBUTE_MAP.find_key(attr)
				if attr_name == null: return null
				return _tex("attributes/" + attr_name.to_lower() + ".png")

func _get_race_texture(race: int) -> Texture2D:
				var race_name = SearchMaps.RACE_MAP.find_key(race)
				if race_name == null: return null
				var file_name = race_name.to_lower()
				match file_name:
								"wingedbeast": file_name = "winged-beast"
								"divinebeast": file_name = "divine-beast"
								"divinerbeast": file_name = "diviner-beast"
								"seaserpent" : file_name = "sea-serpent"
								"beastwarrior" : file_name = "beast-warrior"
								"highdragon" : file_name = "high-dragon"
								"magicalknight" : file_name = "magical-knight"
								"omegapsychic" : file_name = "omega-psychic"
								"celestialwarrior" : file_name = "celestial-warrior"
				return _tex("monster_types/" + file_name + ".png")

func _get_spell_trap_type_texture(ctype: int) -> Texture2D:
				if ctype & SearchMaps.TYPE_CONTINUOUS: return _tex("spell_trap_types/continuous.png")
				if ctype & SearchMaps.TYPE_EQUIP: return _tex("spell_trap_types/equip.png")
				if ctype & SearchMaps.TYPE_FIELD: return _tex("spell_trap_types/field.png")
				if ctype & SearchMaps.TYPE_QUICKPLAY: return _tex("spell_trap_types/quick-play.png")
				if ctype & SearchMaps.TYPE_RITUAL: return _tex("spell_trap_types/ritual.png")
				if ctype & SearchMaps.TYPE_COUNTER: return _tex("spell_trap_types/counter.png")
				return null

func _on_deck_card_card_hovered(card_data: Dictionary) -> void:
				update_preview(card_data)
