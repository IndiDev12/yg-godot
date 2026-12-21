# state/presentation_log.gd
# REBUILD (docs/animation-rebuild-spec.md, rev 2) - THE PRESENTATION
# INSTRUCTION LOG: the foundation of the rebuilt presentation layer.
#
# L1: at APPLY time, while the state still matches this event's stream
# position, every list-flow event emits PRESENTATION INSTRUCTIONS
# alongside the state mutation - built by the same code that mutates
# the state (event_apply.gd), never by the playback. Each instruction
# carries the EXACT Card object references and the list operation, so
# playback never re-derives identity, order or slots from the live
# (already-advanced) state (L2).
#
# R1 (exactly-once): every instruction has a unique, monotonically
# increasing instruction_id, an explicit source_event reference and a
# STATUS machine  PENDING -> PREPARING -> RUNNING -> exactly ONE
# terminal status (COMPLETED / SNAPPED / CANCELLED / UNPLAYABLE). An
# instruction never executes twice - not on a re-received batch, not
# during recovery, not across a batch seam.
#
# A4 (one completion vocabulary): terminal instructions also record a
# completion RESULT from the uniform set
#   COMPLETED / SNAPPED / CANCELLED / SUPERSEDED / OWNER_LOST / FAILED
# so a waiting sequence learns that the task finished AND whether its
# final visual state was applied.
#
# R5 (batch partition invariance): the instruction stream is a function
# of the ENGINE event stream only. Each event is stamped with a
# monotonically increasing _stream_index at APPLY time (in stream
# order), so the same events arriving in one batch or several batches
# produce the same instructions in the same order.
class_name PresentationLog
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

# ---- operation set (L1) ----
const OP_REMOVE := &"remove"    # a card leaves a zone's list
const OP_INSERT := &"insert"    # a card enters a zone's list
const OP_SHUFFLE := &"shuffle"  # a zone's list was (re)ordered by shuffle
const OP_REORDER := &"reorder"  # a zone's list was reordered (engine order)
const OP_REVEAL := &"reveal"    # faces become public (no membership change)

# ---- status machine (R1) ----
const ST_PENDING := &"pending"
const ST_PREPARING := &"preparing"
const ST_RUNNING := &"running"
const ST_COMPLETED := &"completed"
const ST_SNAPPED := &"snapped"
const ST_CANCELLED := &"cancelled"
const ST_UNPLAYABLE := &"unplayable"

# ---- completion results (A4) ----
const RESULT_COMPLETED := &"COMPLETED"      # natural finish; final state applied
const RESULT_SNAPPED := &"SNAPPED"          # skip / watchdog; final state applied instantly
const RESULT_CANCELLED := &"CANCELLED"      # explicitly canceled; fallback state applied
const RESULT_SUPERSEDED := &"SUPERSEDED"    # a same-slot re-claim won; payload swallowed
const RESULT_OWNER_LOST := &"OWNER_LOST"    # the owner was freed; promises still drain
const RESULT_FAILED := &"FAILED"            # unexpected error; fallback + report

## The global instruction log (every instruction ever emitted, in
## stream order). Entries are Dictionaries; see emit() for the schema.
var _instructions: Array = []
## id -> instruction
var _by_id := {}
## id -> true once the instruction's presentation was CONSUMED (R1's
## exactly-once bookkeeping; the fold refuses a second consumption).
var _consumed := {}
## The next instruction id (monotonic per duel).
var _next_id := 1
## The next engine-stream index (stamped per APPLIED event - R5).
var _next_stream_index := 0

# ---- probe-visible counters (V2 / V4 read these) ----
var consumed_count := 0
var terminal_count := 0
var unplayable_count := 0
var correction_count := 0


func reset() -> void:
	_instructions = []
	_by_id = {}
	_consumed = {}
	_next_id = 1
	_next_stream_index = 0
	consumed_count = 0
	terminal_count = 0
	unplayable_count = 0
	correction_count = 0


## R5: stamp one applied event with its stream ordinal (called by
## event_apply at the head of apply_event, in stream order).
func take_stream_index() -> int:
	var idx := _next_stream_index
	_next_stream_index += 1
	return idx


## L1: emit one instruction for `source_event`. `cards` holds the
## EXACT Card object references. The instruction is appended to the
# global log AND attached to the event under "_instructions".
## Schema (spec L1/R1):
##   instruction_id : unique, monotonically increasing
##   source_event_id: the engine message id that produced it
##   source_stream_index: the engine stream ordinal of that event
##   op             : OP_REMOVE | OP_INSERT | OP_SHUFFLE | OP_REORDER | OP_REVEAL
##   cards          : the exact Card object references
##   side           : which player's zone (owner of the source list)
##   from_loc/from_seq / to_loc/to_seq : the list positions
##   rebuild        : true when the zone was wholesale rebuilt (tag swap)
##   status         : ST_PENDING -> ... (R1)
##   result         : terminal completion result (A4)
func emit(source_event: Dictionary, op: StringName, cards: Array,
		side: int, from_loc: int, from_seq: int, to_loc: int, to_seq: int,
		extra := {}) -> Dictionary:
	var inst := {
		"instruction_id": _next_id,
		"source_event_id": int(source_event.get("id", -1)),
		"source_stream_index": int(source_event.get("_stream_index", -1)),
		"op": op,
		"cards": cards,
		"side": side,
		"from_loc": from_loc,
		"from_seq": from_seq,
		"to_loc": to_loc,
		"to_seq": to_seq,
		"rebuild": bool(extra.get("rebuild", false)),
		"status": ST_PENDING,
		"result": &"",
	}
	_next_id += 1
	_instructions.append(inst)
	_by_id[inst["instruction_id"]] = inst
	if not source_event.has("_instructions"):
		source_event["_instructions"] = []
	(source_event["_instructions"] as Array).append(inst)
	return inst


## The instructions one applied event emitted (in emission order).
static func instructions_of(e: Dictionary) -> Array:
	return e.get("_instructions", [])


## R1's consumption gate: claim the instruction for presentation.
## Advances PENDING -> PREPARING -> RUNNING and answers whether the
## claim was LEGAL (false = already consumed or terminal - the caller
## must not execute it again).
func begin_instruction(id: int) -> bool:
	var inst: Dictionary = _by_id.get(id, {})
	if inst.is_empty():
		return false
	var status: StringName = inst["status"]
	if status == ST_PENDING or status == ST_PREPARING:
		inst["status"] = ST_RUNNING
		return true
	return false


## R1: mark the instruction CONSUMED - exactly once. Answers false on
## a double consumption attempt (a probe-visible defect).
func note_consumed(id: int) -> bool:
	if _consumed.has(id):
		return false
	_consumed[id] = true
	consumed_count += 1
	return true


## A4: record the terminal completion of an instruction. Exactly-once:
## a terminal instruction never changes again (answers false on a
## second terminal attempt).
func complete_instruction(id: int, result: StringName, status := ST_COMPLETED) -> bool:
	var inst: Dictionary = _by_id.get(id, {})
	if inst.is_empty():
		return false
	var status_now: StringName = inst["status"]
	if status_now == ST_COMPLETED or status_now == ST_SNAPPED \
			or status_now == ST_CANCELLED or status_now == ST_UNPLAYABLE:
		return false
	inst["status"] = status
	inst["result"] = result
	terminal_count += 1
	if status == ST_UNPLAYABLE:
		unplayable_count += 1
	return true


## L2's recovery marking: an instruction that cannot be built, aimed or
## completed is UNPLAYABLE - the drain reconcile snaps that zone from
## the authoritative lists (R7's fallback table).
func mark_unplayable(id: int, reason := "") -> bool:
	var inst: Dictionary = _by_id.get(id, {})
	if inst.is_empty():
		return false
	if reason != "":
		inst["reason"] = reason
	return complete_instruction(id, RESULT_FAILED, ST_UNPLAYABLE)


## Was this instruction ever consumed (folded into the projection)?
func was_consumed(id: int) -> bool:
	return _consumed.has(id)


## Instructions never consumed - what the drain reconcile must snap
## (R4's input).
func unconsumed_instructions() -> Array:
	var out: Array = []
	for inst in _instructions:
		if not _consumed.has(inst["instruction_id"]):
			out.append(inst)
	return out


## Every instruction still awaiting a terminal status (a wedge sweep -
## R3's "no waiting task remains indefinitely").
func nonterminal_instructions() -> Array:
	var out: Array = []
	for inst in _instructions:
		var s: StringName = inst["status"]
		if s == ST_PENDING or s == ST_PREPARING or s == ST_RUNNING:
			out.append(inst)
	return out


func all_instructions() -> Array:
	return _instructions
