# DuelMessages.gd
# Wire-protocol parser for the ocgapi (ygopro-core v11) message stream.
#
# The core produces a byte buffer per OcgDuel.process() call: a sequence of
# LENGTH-PREFIXED packets, each one `[u32 size][u8 msg id][payload...]`.
# This parser turns that buffer into an Array of event Dictionaries the
# duel view / driver can consume (see DuelConstants.MSG_* for the ids and
# AGENT/SPECIFICATIONS.md "Duel message wire format" for the full spec).
#
# All integers are LITTLE ENDIAN, exactly as the core writes them.
class_name DuelMessages
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

# Split modules: the PARSE / big-select-parser / response-builder
# bodies moved to gdscripts/duel/messages/ (MessagesParse,
# MessagesSelectParsers, MessagesResponses). This file keeps the
# Reader, the shared small list helpers and one-line delegators, so
# every DuelMessages.* call site (driver, duel scene, tests) and the
# DuelMessages.Reader type stay unchanged.
const ParseMod := preload("res://gdscripts/duel/messages/parse.gd")
const SelectParsersMod := preload("res://gdscripts/duel/messages/select_parsers.gd")
const ResponsesMod := preload("res://gdscripts/duel/messages/responses.gd")

# ============================================================
# READER
# ============================================================

## Sequential little-endian reader over a PackedByteArray slice.
## Bounds-safe: reads past the end clamp to the buffer and log ONE
## warning per packet (a truncated event still flows on with zeros,
## so one drifted message can never spam C++ errors or kill a duel).
class Reader:
		var buf: PackedByteArray
		var pos: int = 0
		var truncated := false

		func _init(buffer: PackedByteArray, start: int = 0) -> void:
				buf = buffer
				pos = start

		func remaining() -> int:
				return buf.size() - pos

		func _take(n: int) -> int:
				if pos + n > buf.size():
						truncated = true
						n = buf.size() - pos
				var at := pos
				pos += n
				return at

		func u8() -> int:
				var at := _take(1)
				return buf.decode_u8(at) if at >= 0 and at + 1 <= buf.size() else 0

		func i8() -> int:
				var at := _take(1)
				return buf.decode_s8(at) if at >= 0 and at + 1 <= buf.size() else 0

		func u16() -> int:
				var at := _take(2)
				return buf.decode_u16(at) if at >= 0 and at + 2 <= buf.size() else 0

		func i16() -> int:
				var at := _take(2)
				return buf.decode_s16(at) if at >= 0 and at + 2 <= buf.size() else 0

		func u32() -> int:
				var at := _take(4)
				return buf.decode_u32(at) if at >= 0 and at + 4 <= buf.size() else 0

		func i32() -> int:
				var at := _take(4)
				return buf.decode_s32(at) if at >= 0 and at + 4 <= buf.size() else 0

		func u64() -> int:
				var at := _take(8)
				return buf.decode_s64(at) if at >= 0 and at + 8 <= buf.size() else 0

		## A card location: u8 con, u8 loc, u32 seq, u32 pos (the core's
		## loc_info struct - used by MOVE, SELECT_CARD, CHAINING handler,
		## ATTACK targets...).
		func loc_info() -> Dictionary:
				return {
						"con": u8(),
						"loc": u8(),
						"seq": u32(),
						"pos": u32(),
				}

		## One entry of the select-card style lists: u32 code + loc_info
		## (SELECT_CARD / SELECT_UNSELECT_CARD / SELECT_CHAIN entries).
		func card_ref() -> Dictionary:
				var d := {"code": u32()}
				d.merge(loc_info())
				return d

		## The SHORT command-list entry the core writes inside
		## MSG_SELECT_IDLECMD / MSG_SELECT_BATTLECMD lists:
		## u32 code, u8 con, u8 loc, u32 seq (no position - the core
		## writes these field-by-field, not as loc_info).
		func cmd_ref() -> Dictionary:
				return {
						"code": u32(),
						"con": u8(),
						"loc": u8(),
						"seq": u32(),
				}

		## The REPOSITION list entry inside MSG_SELECT_IDLECMD: the
		## core writes u32 code, u8 con, u8 loc, **u8 seq** (7 bytes -
		## NOT the 10-byte cmd_ref; a wrong size desyncs the rest of
		## the idle prompt: phase flags then read garbage and every
		## dummy response gets MSG_RETRY'd forever, freezing the game).
		func repos_ref() -> Dictionary:
				return {
						"code": u32(),
						"con": u8(),
						"loc": u8(),
						"seq": u8(),
				}


# ============================================================
# SMALL LIST HELPERS
# ============================================================

static func _draw_list(r: Reader) -> Array[Dictionary]:
		var cards: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				cards.append({"code": r.u32(), "pos": r.u32()})
		return cards


static func _u8_list(r: Reader) -> Array[int]:
		var out: Array[int] = []
		var n := r.u8()
		for i in n:
				out.append(r.u8())
		return out


## u32 count followed by that many SHORT command-list entries
## (code, con, loc, seq).
static func _cmd_count_list(r: Reader) -> Array[Dictionary]:
		var cards: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				cards.append(r.cmd_ref())
		return cards


## u32 count followed by that many SHORT reposition entries (u8 seq).
static func _repos_count_list(r: Reader) -> Array[Dictionary]:
		var cards: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				cards.append(r.repos_ref())
		return cards


## u32 count followed by that many card_refs (code + loc_info).
static func _card_count_list(r: Reader) -> Array[Dictionary]:
		var cards: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				cards.append(r.card_ref())
		return cards


## u32 count followed by that many bare locations.
static func _loc_count_list(r: Reader) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				out.append(r.loc_info())
		return out


static func _strip_loc(loc: Dictionary) -> Dictionary:
		return {"con": loc["con"], "loc": loc["loc"], "seq": loc["seq"], "pos": loc["pos"]}


# ============================================================
# PUBLIC API DELEGATORS (bodies moved to gdscripts/duel/messages/)
# ============================================================

static func parse(buffer: PackedByteArray) -> Array[Dictionary]:
		return ParseMod.parse(buffer)

## MSG_SELECT_BATTLECMD / MSG_SELECT_IDLECMD bodies (MessagesParse
## dispatches to them through these root delegators).
static func _parse_battle_cmd(r: Reader, d: Dictionary) -> void:
		SelectParsersMod._parse_battle_cmd(r, d)

static func _parse_idle_cmd(r: Reader, d: Dictionary) -> void:
		SelectParsersMod._parse_idle_cmd(r, d)

## int32 response: the (index << 16) | command form (resp_command).
static func resp_command(command: int, index: int = 0) -> PackedByteArray:
		return ResponsesMod.resp_command(command, index)

static func resp_i32(value: int) -> PackedByteArray:
		return ResponsesMod.resp_i32(value)

static func resp_i64(value: int) -> PackedByteArray:
		return ResponsesMod.resp_i64(value)

static func resp_card_indices(indices: Array) -> PackedByteArray:
		return ResponsesMod.resp_card_indices(indices)

static func resp_unselect_card(index: int) -> PackedByteArray:
		return ResponsesMod.resp_unselect_card(index)

static func resp_places(picks: Array) -> PackedByteArray:
		return ResponsesMod.resp_places(picks)

static func resp_counters(counts: Array) -> PackedByteArray:
		return ResponsesMod.resp_counters(counts)

static func resp_sum(indices: Array) -> PackedByteArray:
		return ResponsesMod.resp_sum(indices)

static func solve_sum(prompt: Dictionary) -> Array:
		return ResponsesMod.solve_sum(prompt)

static func validate_sum(prompt: Dictionary, picked: Array) -> Dictionary:
		return ResponsesMod.validate_sum(prompt, picked)
