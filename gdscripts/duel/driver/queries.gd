# queries.gd - the QUERIES / LIVE VALUES module of the duel
# driver (DuelDriver). Split from DuelDriver.gd without behavior
# change: re-reading the true deck order, the mirror self-heal
# and the per-card / per-zone live refreshes off the engine's
# queries. All duel state stays on the driver root - this module
# reaches it through `view`.
class_name DriverQueries
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The driver root this module works on (all duel state stays there).
var view: DuelDriver


func _init(v: DuelDriver) -> void:
				view = v


# ============================================================
# QUERIES / LIVE VALUES
# ============================================================

## Re-reads one player's true DECK order from the engine (a query over
## the core's deck list; back = top = next draw) and rebuilds the state
## mirror - card objects are preserved by code, so 3D views survive.
func sync_deck_order(p: int) -> void:
				if view.duel == null or view.state == null:
								return
				var block: PackedByteArray = view.duel.query_location(p, C.LOCATION_DECK, C.QUERY_CODE)
				if block.size() < 4:
								return
				var decoded: Array = DuelState.decode_location(block)
				var codes: Array = []
				for entry in decoded:
								if entry == null:
												continue
								codes.append(int((entry as Dictionary).get("code", 0)))
				view.state.rebuild_deck_from_codes(p, codes)


## MIRROR SELF-HEAL (round 28): resyncs one player's zone straight from
## the engine's authoritative query so a drifted mirror never poisons
## card identities. Called by the debug verifier whenever a zone's codes
## disagree. Returns true when the zone was resynced.
func heal_zone(p: int, loc: int) -> bool:
				if view.duel == null or view.state == null:
								return false
				var block: PackedByteArray = view.duel.query_location(p, loc, C.QUERY_CODE)
				if block.size() < 4:
								return false
				var decoded: Array = DuelState.decode_location(block)
				if decoded.is_empty():
								return false
				view.state.resync_zone_from_engine(p, loc, decoded)
				return true


## Updates a single card's live values from the engine.
func refresh_card_live(con: int, loc: int, seq: int) -> void:
				if view.duel == null or view.state == null:
								return
				if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
								var host = view.state.zones[con][loc]
								if seq >= host.size() or host[seq] == null:
												return
				var block: PackedByteArray = view.duel.query_card(con, loc, seq, 0, C.QUERY_FULL)
				if block.size() < 6:
								return
				var decoded: Dictionary = DuelState.decode_card_block(block)
				var card := view.state.get_card(con, loc, seq)
				if card != null:
								card.live.merge(decoded, true)
								if decoded.has("pos"):
												card.pos = int(decoded["pos"])


## Refreshes every visible zone (both players' M/S zones + the hand(s)
## the user can act on - BOTH hands in self mode) so the HUD / preview
## always show current ATK/DEF and positions.
func refresh_visible() -> void:
				if view.duel == null or view.state == null:
								return
				for p in 2:
								_refresh_zone(p, C.LOCATION_MZONE)
								_refresh_zone(p, C.LOCATION_SZONE)
				if view.mode == C.MODE_SELF:
								# the user plays both sides - both hands are "local"
								_refresh_zone(0, C.LOCATION_HAND)
								_refresh_zone(1, C.LOCATION_HAND)
				else:
								_refresh_zone(view.local_player, C.LOCATION_HAND)


func _refresh_zone(p: int, loc: int) -> void:
				var block: PackedByteArray = view.duel.query_location(p, loc, C.QUERY_FULL)
				if block.size() < 4:
								return
				var decoded: Array = DuelState.decode_location(block)
				var zone = view.state.zones[p][loc]
				for i in mini(decoded.size(), zone.size()):
								var info = decoded[i]
								if info == null:
												if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
																zone[i] = null
												continue
								var card: DuelState.Card
								if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
												card = zone[i]
								elif i < zone.size():
												card = zone[i]
								else:
												continue
								if card == null:
												# unknown card object (e.g. token) - synthesize
												card = DuelState.Card.new()
												card.owner = p
												card.con = p
												card.loc = loc
												card.seq = i
												if not (loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE):
																while zone.size() <= i:
																				zone.append(null)
																zone[i] = card
												else:
																zone[i] = card
								card.live.merge(info, true)
								if info.has("pos"):
												card.pos = int(info["pos"])
								if info.has("code"):
												card.code = int(info["code"])
