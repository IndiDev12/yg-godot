# state/queries.gd
# QUERY DECODING, split out of DuelState.gd: decodes engine query
# buffers straight from OcgDuel. The bodies are VERBATIM from
# DuelState.gd's QUERY DECODING section (single-responsibility split,
# zero behavior change) - these are pure static decoders with no
# DuelState instance state, so the root's static delegators
# (DuelState.decode_card_block / DuelState.decode_location) forward
# to them 1:1.
class_name StateQueries
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelState

func _init(v: DuelState) -> void:
				view = v

# ============================================================
# QUERY DECODING (buffers straight from OcgDuel)
# ============================================================

## Decodes one card query block: (u16 size, u32 flag, payload)* until
## QUERY_END. Returns {} for an empty buffer.
static func decode_card_block(buf: PackedByteArray, start: int = 0) -> Dictionary:
				var out := {}
				var pos := start
				while pos + 6 <= buf.size():
								var tuple_size := buf.decode_u16(pos)
								pos += 2
								if pos + 4 > buf.size():
												break
								var flag := buf.decode_u32(pos)
								pos += 4
								var payload := tuple_size - 4
								match flag:
												C.QUERY_CODE: out["code"] = _u32(buf, pos); pos += 4
												C.QUERY_POSITION: out["pos"] = _u32(buf, pos); pos += 4
												C.QUERY_ALIAS: out["alias"] = _u32(buf, pos); pos += 4
												C.QUERY_TYPE: out["type"] = _u32(buf, pos); pos += 4
												C.QUERY_LEVEL: out["level"] = _u32(buf, pos); pos += 4
												C.QUERY_RANK: out["rank"] = _u32(buf, pos); pos += 4
												C.QUERY_ATTRIBUTE: out["attribute"] = _u32(buf, pos); pos += 4
												C.QUERY_RACE: out["race"] = _s64(buf, pos); pos += 8
												C.QUERY_ATTACK: out["atk"] = _s32(buf, pos); pos += 4
												C.QUERY_DEFENSE: out["def"] = _s32(buf, pos); pos += 4
												C.QUERY_BASE_ATTACK: out["base_atk"] = _s32(buf, pos); pos += 4
												C.QUERY_BASE_DEFENSE: out["base_def"] = _s32(buf, pos); pos += 4
												C.QUERY_REASON: out["reason"] = _u32(buf, pos); pos += 4
												C.QUERY_COVER: out["cover"] = _u32(buf, pos); pos += 4
												C.QUERY_LSCALE: out["lscale"] = _u32(buf, pos); pos += 4
												C.QUERY_RSCALE: out["rscale"] = _u32(buf, pos); pos += 4
												C.QUERY_OWNER: out["owner"] = buf.decode_u8(pos); pos += 1
												C.QUERY_STATUS: out["status"] = _u32(buf, pos); pos += 4
												C.QUERY_IS_PUBLIC: out["is_public"] = buf.decode_u8(pos) != 0; pos += 1
												C.QUERY_IS_HIDDEN: out["is_hidden"] = buf.decode_u8(pos) != 0; pos += 1
												C.QUERY_LINK:
																out["link"] = _u32(buf, pos)
																out["link_marker"] = _u32(buf, pos + 4)
																pos += 8
												C.QUERY_REASON_CARD, C.QUERY_EQUIP_CARD:
																# u8 con, u8 loc, u32 seq, u32 pos (or a zero block)
																out["ref"] = {
																				"con": buf.decode_u8(pos), "loc": buf.decode_u8(pos + 1),
																				"seq": _u32(buf, pos + 2), "pos": _u32(buf, pos + 6),
																}
																pos += 10
												C.QUERY_TARGET_CARD:
																# counts read off the wire are CLAMPED to what
																# the remaining bytes can hold - a drifted count
																# must never turn into a billion-iteration loop
																var n := _clamp_count(_u32(buf, pos), 10, buf.size() - pos - 4)
																pos += 4
																var targets: Array[Dictionary] = []
																for i in n:
																				targets.append({
																								"con": buf.decode_u8(pos), "loc": buf.decode_u8(pos + 1),
																								"seq": _u32(buf, pos + 2), "pos": _u32(buf, pos + 6),
																				})
																				pos += 10
																out["targets"] = targets
												C.QUERY_OVERLAY_CARD:
																var n2 := _clamp_count(_u32(buf, pos), 4, buf.size() - pos - 4)
																pos += 4
																var codes: Array[int] = []
																for i in n2:
																				codes.append(_u32(buf, pos)); pos += 4
																out["overlay"] = codes
												C.QUERY_COUNTERS:
																var n3 := _clamp_count(_u32(buf, pos), 4, buf.size() - pos - 4)
																pos += 4
																var counters: Array[Dictionary] = []
																for i in n3:
																				var packed := _u32(buf, pos); pos += 4
																				counters.append({
																								"type": packed & 0xFFFF,
																								"count": (packed >> 16) & 0xFFFF,
																				})
																out["counters"] = counters
												C.QUERY_END:
																return out
												_:
																# unknown tuple: skip its payload, but NEVER
																# move backwards (a corrupt length would loop
																# the parser forever - the reported freeze)
																pos += maxi(payload, 0)
				return out


## Clamps a wire-read element count to what the remaining buffer bytes
## can actually hold (each element is at least `entry_size` bytes).
static func _clamp_count(n: int, entry_size: int, remaining: int) -> int:
				return clampi(n, 0, int(maxi(0, remaining) / maxf(1, entry_size)))


## Decodes a location query: u32 total size, then per-card blocks
## (a lone u16 zero marks an empty fixed slot). Returns an Array with
## one entry per slot/card (null for empty slots, else the decoded dict).
static func decode_location(buf: PackedByteArray) -> Array:
				var out: Array = []
				var pos := 4  # skip the total size header
				while pos < buf.size():
								if pos + 2 > buf.size():
												break
								var first := buf.decode_u16(pos)
								if first == 0:
												out.append(null)
												pos += 2
												continue
								# decode_card_block re-reads the u16; advance PAST the
								# block - _advance_block returns a SIZE (the old code
								# ASSIGNED it to pos, jumping to a garbage offset and
								# looping the walk forever: the engine freeze)
								var block_len := _advance_block(buf, pos)
								out.append(decode_card_block(buf, pos))
								if block_len <= 0:
												break
								pos += block_len
				return out


## Returns how many bytes the card block starting at pos occupies.
static func _advance_block(buf: PackedByteArray, pos: int) -> int:
				var cursor := pos
				while cursor + 6 <= buf.size():
								var tuple_size := buf.decode_u16(cursor)
								var flag := buf.decode_u32(cursor + 2)
								# a tuple is at least [u16 len][u32 flag] - anything less is
								# a corrupt stream; skip the minimum so the walk ALWAYS
								# moves forward and can never spin
								cursor += 2 + maxi(tuple_size, 4)
								if flag == C.QUERY_END:
												break
				return cursor - pos


static func _u32(buf: PackedByteArray, pos: int) -> int:
				return buf.decode_u32(pos) if pos + 4 <= buf.size() else 0


static func _s32(buf: PackedByteArray, pos: int) -> int:
				return buf.decode_s32(pos) if pos + 4 <= buf.size() else 0


static func _s64(buf: PackedByteArray, pos: int) -> int:
				return buf.decode_s64(pos) if pos + 8 <= buf.size() else 0
