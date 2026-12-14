# selection.gd - card / zone selection modes.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DSelection
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


# ============================================================
# SELECTION MODES
# ============================================================
## SELECT_CARD style: highlight exactly the given cards (refs are
## {con, loc, seq} dictionaries).
func set_selectable_cards(refs: Array) -> void:
				clear_selection()
				# zone tiles stop picking while CARDS are the pick targets: a
				# tile collider under a field card would eat its click ray (the
				# tiles sit lower, but a direct hit on a covered card still
				# passes through the card's collider first only when the tile
				# is not pickable - keep the pick unambiguous)
				_set_tile_picking(false)
				for ref in refs:
								var card := view.state.get_card(int(ref["con"]), int(ref["loc"]), int(ref["seq"]))
								if card != null and view._views.has(card):
												var cview := view._views[card] as DuelCardView
												cview.selectable = true
												view._selectable_keys[card] = true


## SELECT_PLACE / SELECT_DISFIELD: highlight the pickable zones from
## the core's disabled-flag bitmask (bit set = zone NOT selectable).
## Layout: bits 0-4 the ASKED player's mzone, 8-12 their szone, 16-31
## the OTHER side's zones - the core builds the mask from the
## perspective of the player answering the select, so `for_player`
## must be that prompt's player (defaults to the local player).
func set_zone_selection(flag: int, count: int, for_player: int = -1) -> void:
				clear_selection()
				var asked := for_player if for_player >= 0 else view.local_player
				view._zone_selection_flag = flag
				view._zone_selection_count = count
				view._zone_selection_asked = asked
				_set_all_card_picking(false)
				for key in view._zone_tiles:
								var tile: Dictionary = view._zone_tiles[key]
								var con: int = tile["con"]
								var loc: int = tile["loc"]
								var seq: int = tile["seq"]
								if loc != C.LOCATION_MZONE and loc != C.LOCATION_SZONE:
												continue
								if seq > 4:
												continue  # field / pendulum slots are never place targets
								var bit := seq if loc == C.LOCATION_MZONE else 8 + seq
								if con != asked:
												bit += 16
								var disabled := (flag & (1 << bit)) != 0
								if not disabled:
												_highlight_tile(tile, true)
								tile["selectable"] = not disabled
				# extra monster zones: each physical spot carries both players'
				# MIRRORED slots - it lights up when either of them is pickable
				# for the ASKED player, and both logical entries stay pickable
				# so the click resolver can map to whoever's slot is available
				for phys in int(view.state.layout["extra_monster_zones"]):
								var any_pickable := false
								for con in 2:
												var seq_e := (5 + phys) if con == 0 else (6 - phys)
												var tile_e: Dictionary = view._zone_tiles.get(
																				"%d/%d/%d" % [con, C.LOCATION_MZONE, seq_e], {})
												if tile_e.is_empty():
																continue
												var bit_e := seq_e if con == asked else 16 + seq_e
												var disabled_e := (flag & (1 << bit_e)) != 0
												tile_e["selectable"] = not disabled_e
												if not disabled_e:
																any_pickable = true
								if any_pickable:
												var spot: Dictionary = view._zone_tiles.get(
																				"0/%d/%d" % [C.LOCATION_MZONE, 5 + phys], {})
												if not spot.is_empty():
																_highlight_tile(spot, true)


## Sets or clears one zone tile's highlight quad.
func _highlight_tile(tile: Dictionary, on: bool) -> void:
				var hi := tile["highlight"] as MeshInstance3D
				if hi == null:
								return
				var mat := hi.material_override as StandardMaterial3D
				if mat != null:
								mat.albedo_color = Color(1.0, 0.85, 0.25, 0.30) if on \
																else Color(1, 1, 1, 0)


func is_zone_picking() -> bool:
				return view._zone_selection_count > 0


func _consume_zone_pick() -> void:
				# single-pick zones auto-clear after one response
				if view._zone_selection_count <= 1:
								clear_selection()


func clear_selection() -> void:
				for card in view._selectable_keys:
								if view._views.has(card):
												var v := view._views[card] as DuelCardView
												v.selectable = false
												v.picked = false
				view._selectable_keys.clear()
				view._picked_keys.clear()
				view._zone_selection_flag = 0
				view._zone_selection_count = 0
				for key in view._zone_tiles:
								var tile: Dictionary = view._zone_tiles[key]
								_highlight_tile(tile, false)
								tile["selectable"] = false
				_set_tile_picking(true)
				_set_all_card_picking(true)


## Marks the PICKED subset of a live SELECT_CARD selection (refs from the
## same prompt's card list): steady bright gold on the 3D board, in sync
## with the select popup's thumbnails (round 28).
func set_picked_cards(refs: Array) -> void:
				for card in view._picked_keys:
								if view._views.has(card):
												(view._views[card] as DuelCardView).picked = false
				view._picked_keys.clear()
				for ref in refs:
								var card := view.state.get_card(int(ref["con"]), int(ref["loc"]), int(ref["seq"]))
								if card != null and view._views.has(card):
												(view._views[card] as DuelCardView).picked = true
												view._picked_keys.append(card)


## All zone tiles pickable or not (see set_selectable_cards).
func _set_tile_picking(pickable: bool) -> void:
				for key in view._zone_tiles:
								var tile: Dictionary = view._zone_tiles[key]
								var area := tile.get("area") as Area3D
								if area != null:
												area.input_ray_pickable = pickable


## While a ZONE selection is active the hand cards AND the lying
## field / pile-top cards stop picking: the pick ray must reach the
## zone TILES - a standing hand card in front of a near zone, or a
## field card lying ON a selectable zone, would otherwise swallow the
## click (Godot physics picking delivers the input to the CLOSEST
## collider only). Restoring re-derives every card's flags from the
## state (the same per-location rules as _update_view_flags /
## _mark_pile).
func _set_all_card_picking(enabled: bool) -> void:
				if not enabled:
								for card in view._views:
												var cview: DuelCardView = view._views[card]
												if is_instance_valid(cview):
																cview.hoverable = false
																cview.clickable = false
								return
				for card in view._views:
								var cview: DuelCardView = view._views[card]
								if is_instance_valid(cview):
												view._update_view_flags(card, cview)
				for p in 2:
								for loc in [C.LOCATION_DECK, C.LOCATION_EXTRA, C.LOCATION_GRAVE,
																C.LOCATION_REMOVED]:
												view._mark_pile(p, loc)

## (superseded by _set_all_card_picking - kept for reference history in
## the docs; zone selection now disables ALL card picking)
