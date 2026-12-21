# pile_badges.gd - pile counters / glows + zone stat badges.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DPileBadges
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


## ROUND 29 - piles holding an activatable card glow softly: the
## highlight quad of that pile tile pulses gold. Called by the scene
## whenever a new idle / battle prompt lists the activatable cards.
func set_pile_highlight(con: int, loc: int, on: bool) -> void:
				var key := "%d/%d" % [con, loc]
				if on:
								view._pile_active[key] = true
				else:
								view._pile_active.erase(key)
								_set_pile_glow(con, loc, 0.0)


func _set_pile_glow(con: int, loc: int, alpha: float) -> void:
				var tile: Dictionary = view._zone_tiles.get("%d/%d/0" % [con, loc], {})
				var hi := tile.get("highlight") as MeshInstance3D
				if hi == null:
								return
				var mat := hi.material_override as StandardMaterial3D
				if mat == null:
								return
				mat.albedo_color = Color(1.0, 0.62, 0.2, alpha)


## Alpha of every active pile glow, animated in _process (one sin wave
## shared by all glowing piles - cheap and always in sync).
## ROUND 65: lazily creates one pile's GLOW BOX - an unshaded,
## emissive, transparent box wrapping the whole pile stack (the cards'
## extent plus margins; the height follows the pile's live count in
## _animate_pile_glows). The box sits at the pile tile's position, its
## bottom resting on the mat.
func _ensure_pile_glow_box(con: int, loc: int) -> void:
				var key := "%d/%d" % [con, loc]
				var box := view._pile_glow_boxes.get(key, null) as MeshInstance3D
				if box != null and is_instance_valid(box):
								box.visible = true
								return
				if not is_instance_valid(view):
								return
				var tile: Dictionary = view._zone_tiles.get("%d/%d/0" % [con, loc], {})
				if tile.is_empty():
								return
				box = MeshInstance3D.new()
				box.name = "PileGlowBox_%s" % key.replace("/", "_")
				var mesh := BoxMesh.new()
				mesh.size = Vector3(DuelCardView.CARD_W * 1.22, 0.18, DuelCardView.CARD_H * 1.22)
				box.mesh = mesh
				var mat := StandardMaterial3D.new()
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.cull_mode = BaseMaterial3D.CULL_BACK
				mat.albedo_color = Color(1.0, 0.62, 0.2, 0.0)
				mat.emission_enabled = true
				mat.emission = Color(1.0, 0.62, 0.2)
				mat.emission_energy_multiplier = 1.4
				box.material_override = mat
				var tile_node := tile.get("tile", null) as Node3D
				var base: Vector3 = tile_node.position if tile_node != null else Vector3.ZERO
				box.position = base + Vector3(0.0, mesh.size.y * 0.5 + 0.02, 0.0)
				view.add_child(box)
				view._pile_glow_boxes[key] = box


## ROUND 65: one glowing box's live extent - the height wraps the pile's
## CURRENT view stack (the presentation-driven count) plus a readable
## margin; the pulse drives the alpha and the emission.
func _update_pile_glow_box(con: int, loc: int, alpha: float) -> void:
				var key := "%d/%d" % [con, loc]
				var box := view._pile_glow_boxes.get(key, null) as MeshInstance3D
				if box == null or not is_instance_valid(box):
								return
				var mat := box.material_override as StandardMaterial3D
				if mat == null:
								return
				var zone: Array = view.state.zones[con].get(loc, [])
				var hold: int = view.pile_inflight_to(con, loc)
				for card in view._departing_hand_cards:
								if card != null and int(card.con) == con and int(card.loc) == loc:
												hold += 1
				var shown: int = maxi(zone.size() - hold, 0)
				var mesh := box.mesh as BoxMesh
				if mesh != null:
								var h: float = 0.10 + mini(shown, 40) * 0.0055 + 0.09
								if absf(mesh.size.y - h) > 0.002:
												var tile_node := (view._zone_tiles.get("%d/%d/0" % [con, loc], {}) as Dictionary).get("tile", null) as Node3D
												mesh.size.y = h
												if tile_node != null:
													box.position.y = tile_node.position.y + h * 0.5 + 0.02
				mat.albedo_color = Color(1.0, 0.62, 0.2, alpha)
				mat.emission_energy_multiplier = 0.9 + alpha * 1.6
				box.visible = alpha > 0.005



func _animate_pile_glows() -> void:
				if view._pile_active.is_empty():
								return
				# ROUND 65: the box pulse is BRIGHTER than the old flat quad's -
				# the glowing box is the visible affordance now
				var alpha := 0.16 + 0.18 * absf(sin(view._pile_t * 2.4))
				for key in view._pile_active:
								var parts := (key as String).split("/")
								if parts.size() == 2:
												_set_pile_glow(int(parts[0]), int(parts[1]), alpha)
												_update_pile_glow_box(int(parts[0]), int(parts[1]), alpha)


## Marks a pile's interactivity: ONLY the top card may be hovered /
## clicked; grave + banished tops are previewable (public), deck /
## extra tops are not (hidden even from their owner). Own extra deck
## top previews (you know your own extra deck).
## ROUND 61: the pile's VIEW list rules here too - a card still IN
## FLIGHT toward the pile is not part of it yet (no interactivity), and
## the top is the top of what the viewer SEES (the card below the one
## still in the air).
func _mark_pile(p: int, loc: int) -> void:
				if loc != C.LOCATION_DECK and loc != C.LOCATION_EXTRA \
												and loc != C.LOCATION_GRAVE and loc != C.LOCATION_REMOVED:
								return
				var zone: Array = view.state.zones[p][loc]
				var held: int = view.pile_inflight_to(p, loc)
				var top: int = zone.size() - 1 - held
				for i in zone.size():
								var card = zone[i]
								if card == null:
												continue
								var cview: DuelCardView = view._views.get(card)
								if cview == null:
												continue
								if (zone.size() - 1 - i) < held:
												# ROUND 61: one of the pile's still-in-flight arrivals -
												# not part of the VIEW pile yet, no interactivity
												cview.hoverable = false
												cview.clickable = false
												cview.preview_ok = false
												continue
								var is_top := i == top
								cview.hoverable = is_top
								cview.clickable = is_top
								if not is_top:
												cview.preview_ok = false
								elif loc == C.LOCATION_GRAVE or loc == C.LOCATION_REMOVED:
												cview.preview_ok = true  # public piles
								elif loc == C.LOCATION_EXTRA and p == view.perspective:
												cview.preview_ok = true  # you know your own extra deck
								else:
												cview.preview_ok = false  # deck tops: hidden info


## Refreshes every pile's caption: name + live count.
## ROUND 61: the count is the pile's VIEW list, not the raw state list -
## a card still IN FLIGHT toward the pile (board_sync's per-card
## pile-flight ledger) has not JOINED it yet ("when its own tween is
## finished as returned to deck, it is removed from hand cards list and
## added to deck list ... regardless other cards in same animation of
## event"): the badge holds the pre-flight count while the card is in
## the air and flips the moment the card's own tween lands, per card.
func _update_pile_badges() -> void:
				for key in view._pile_badges:
								var parts := (key as String).split("/")
								var p := int(parts[0])
								var loc := int(parts[1])
								var zone: Array = view.state.zones[p].get(loc, [])
								# ROUND 65: the pile's VIEW list is PRESENTATION-driven: a card
								# whose arrival event has not PLAYED yet (its leaving event still
								# queued - the state already placed it in this pile, but its view
								# still rests where it was and no flight exists) is NOT part of
								# the pile yet, exactly like the in-flight holds ("when its own
								# tween is finished as returned to deck, it is removed from hand
								# cards list and added to deck list"). The derived departing
								# track holds those slots; the drain reconcile clears it.
								var hold: int = view.pile_inflight_to(p, loc)
								for card in view._departing_hand_cards:
									if card == null:
										continue
									if int(card.con) == p and int(card.loc) == loc:
										hold += 1
								var shown: int = maxi(zone.size() - hold, 0)
								var badge := view._pile_badges[key] as Label3D
								if badge == null:
												continue
								# NUMBER ONLY: the tile caption already names the zone -
								# the badge reads "3", not "GRAVE 3"
								badge.text = str(shown)
								# ROUND 45: the counter is a REAL 3D label now - it rides just
								# above the pile's own top card (the stack height), never
								# projected onto the view ray (which painted it over
								# out-of-zone items like the owner's hand row)
								# ROUND 61: the stack height follows the VIEW list too - the
								# badge sits at the pile the viewer SEES, not the pile the
								# state already promised
								badge.position.y = 0.04 + mini(shown, 40) * 0.0055 + 0.07
				_update_zone_stat_badges()


## ROUND 38/45: the live LEVEL / RANK / LINK text (projected at the
## zone's center - see _update_projected_badges) and the ATK / DEF line
## (the HBox3D [ATK][/][DEF] row at the zone's LOCAL bottom edge):
##   - level line: rank (xyz) dark blue, tuners yellow, LINK monsters
##     show their LINK RATING, everything else white
##   - ATK / DEF: the CARD PREVIEW UI's exact rules - boosted green /
##     reduced red / untouched near-white ("?" for unknown); the ACTIVE
##     attack position reads at full brightness, non-active (defense)
##     positions read noticeably DARKER
## Face-down zones carry no texts (their values are not public).
func _update_zone_stat_badges() -> void:
				if view.state == null:
								return
				if not view._zone_texts_on:
								for key in view._zone_stat_badges:
												var a0 := view._zone_stat_badges[key] as Label3D
												var d0 := view._zone_def_badges.get(key) as Label3D
												var lv0 := view._zone_level_badges.get(key) as Label3D
												if a0 != null:
																a0.modulate.a = 0.0
																a0.text = ""
												if d0 != null:
																d0.modulate.a = 0.0
																d0.text = ""
												if lv0 != null:
																lv0.modulate.a = 0.0
												# ROUND 45: the stat row's "/" separator hides with the pair
												var rd0: Dictionary = view._zone_stat_rows.get(key, {})
												var sl0 := rd0.get("slash", null) as Label3D
												if sl0 != null:
																sl0.modulate.a = 0.0
								return
				for key in view._zone_stat_badges:
								var parts := (key as String).split("/")
								if parts.size() != 3:
												continue
								var con := int(parts[0])
								var seq := int(parts[2])
								var stat_lbl := view._zone_stat_badges[key] as Label3D
								var def_lbl := view._zone_def_badges.get(key) as Label3D
								var level_lbl := view._zone_level_badges.get(key) as Label3D
								if stat_lbl == null or level_lbl == null or def_lbl == null:
												continue
								var card = view.state.get_card(con, C.LOCATION_MZONE, seq)
								# ROUND 34: when the monster LEAVES the zone (or sits
								# face-down / carries no live data) ALL texts hide -
								# alpha zero AND the text cleared, so nothing lingers
								if card == null or (card.pos & C.POS_FACEUP) == 0 or card.live.is_empty():
												stat_lbl.modulate.a = 0.0
												def_lbl.modulate.a = 0.0
												level_lbl.modulate.a = 0.0
												stat_lbl.text = ""
												def_lbl.text = ""
												level_lbl.text = ""
												var rd_e: Dictionary = view._zone_stat_rows.get(key, {})
												var sl_e := rd_e.get("slash", null) as Label3D
												if sl_e != null:
																sl_e.modulate.a = 0.0
												continue
								# ---- level / rank / link ----
								var ctype := int(card.live.get("type", 0))
								var rank := int(card.live.get("rank", 0))
								var level := int(card.live.get("level", 0))
								var is_link := (ctype & C.TYPE_LINK) != 0
								var lcolor := Color(0.93, 0.93, 0.90)          # regular: white
								if (ctype & C.TYPE_TUNER) != 0:
												lcolor = Color(0.98, 0.86, 0.22)        # tuner: yellow
								if rank > 0 and (ctype & C.TYPE_XYZ) != 0:
												level = rank
												lcolor = Color(0.30, 0.42, 0.95)        # rank: dark blue
								if is_link:
												# ROUND 38: link monsters show their LINK RATING
												# (no level / rank exists for them)
												level = int(card.live.get("link", 0))
												lcolor = Color(0.93, 0.93, 0.90)
								if level <= 0 and rank <= 0:
												level_lbl.modulate.a = 0.0
								else:
												level_lbl.text = str(level)
												level_lbl.modulate = Color(lcolor.r, lcolor.g, lcolor.b, 0.95)
								# ---- ATK / DEF (ROUND 45: the ONE HBox3D row [ATK][/][DEF] at
								# the zone's local bottom edge - no separation between the three
								# texts; boosted green, reduced red, the ACTIVE position bright
								# and the other one dimmer; "?" for unknown values, link cards
								# carry no DEF so the slot reads "-") ----
								var row_d: Dictionary = view._zone_stat_rows.get(key, {})
								var atk := int(card.live.get("atk", 0))
								var atk_base := int(card.live.get("base_atk", atk))
								var defense := int(card.live.get("def", 0))
								var def_base := int(card.live.get("base_def", defense))
								stat_lbl.text = "?" if atk < 0 else str(atk)
								def_lbl.text = "-" if is_link else ("?" if defense < 0 else str(defense))
								view._set_label_box_width(stat_lbl, stat_lbl.text)
								view._set_label_box_width(def_lbl, def_lbl.text)
								var a_color := Color(0.93, 0.93, 0.90)
								var d_color := Color(0.93, 0.93, 0.90)
								# ROUND 47: each stat colors by ITS OWN direction whenever the live
								# value moved from its base (a 0-base monster that gained ATK reads
								# green now too); unknown values stay uncolored.
								if atk >= 0 and atk_base >= 0 and atk != atk_base:
												a_color = Color(0.30, 0.85, 0.40) if atk > atk_base else Color(0.92, 0.30, 0.28)
								if defense >= 0 and def_base >= 0 and defense != def_base:
												d_color = Color(0.30, 0.85, 0.40) if defense > def_base else Color(0.92, 0.30, 0.28)
								var atk_active: bool = (int(card.pos) & C.POS_ATTACK) != 0
								stat_lbl.modulate = Color(a_color.r, a_color.g, a_color.b, 1.0 if atk_active else 0.42)
								def_lbl.modulate = Color(d_color.r, d_color.g, d_color.b, 1.0 if not atk_active else 0.42)
								# the shared "/" separator dims with the pair's idle state
								var slash_lbl := row_d.get("slash", null) as Label3D
								if slash_lbl != null:
												slash_lbl.modulate = Color(0.78, 0.74, 0.62, 0.42)
								var srow := row_d.get("row", null) as HBox3D
								if srow != null:
												srow.relayout()
