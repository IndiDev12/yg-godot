# DuelDriver.gd
# Orchestrates one duel: owns the OcgDuel extension instance (created
# dynamically through ClassDB so scripts still load when the native
# binary is absent - availability is checked with extension_available()),
# feeds it the card database + lua script roots, loads the decks for the
# practice MODE (single / tag / self, see DuelConstants.MODE_*), then
# runs the engine loop: process() -> parse messages -> apply to the
# DuelState mirror -> forward everything to the view as signals.
#
# When the engine needs a response there are three cases:
#   - the LOCAL player is asked -> prompt_ready is emitted and the loop
#     pauses until one of the respond_* methods is called
#   - SELF mode -> every prompt is the user's (both sides)
#   - the opponent side (practice dummy) is asked -> auto-answered
#     (idle/battle commands pass; other selects are handled by the
#     core's DUEL_SIMPLE_AI flag, which is skipped in self mode
#     precisely because both sides must reach the UI)
#
# MODULES (split out without behavior change): the puzzle setup +
# deck feed (driver/puzzle.gd - DriverPuzzleSetup), the replay
# record + playback (driver/replay.gd - DriverReplay), the practice
# dummy (driver/dummy.gd - DriverDummy), the live engine queries
# (driver/queries.gd - DriverQueries) and the helpers (driver/
# helpers.gd - DriverHelpers) are RefCounted modules working on this
# node's state through a `view` back-reference. The root keeps the
# setup, the engine loop, the responses and one-line delegators for
# every moved method - its public API is unchanged.
class_name DuelDriver
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## Every parsed message event (already applied to the state).
signal message_event(event: Dictionary)
## A select prompt for the local player; respond via respond_*.
signal prompt_ready(prompt: Dictionary)
## Engine log lines arrived (already printed when relevant).
signal logs_logged(lines: PackedStringArray)
## The duel ended (result: {winner: int, reason: int}).
signal duel_finished(result: Dictionary)
## Free-form status line for the HUD ("opponent's turn", ...).
signal status_text(text: String)
## Board-level change tag (name + payload) for animation hooks.
signal board_tag(tag: String, data)
## One full message batch (parsed events, state already applied) - the
## 3D view syncs its card meshes from this once per engine pump.
signal events_batch(events: Array)

## The duel debug recorder (see DuelDebugRecorder) - records events,
## prompts, responses, log lines and MIRROR VERIFICATION results; the
## duel scene's debug console (F12) shows its buffer and its JSONL
## dump lands in user://debug/.
var debug: DuelDebugRecorder = null

var state: DuelState = null
var config: Dictionary = {}
var duel = null  # OcgDuel extension instance (untyped on purpose)
var local_player := 0
var running := false
## ROUND 32: the duel's human-readable history recorder (save/discard
## from the finish panel)
var history: DuelHistoryRecorder = null
## Practice mode (C.MODE_SINGLE / MODE_TAG / MODE_SELF).
var mode := C.MODE_SINGLE

var _pending_prompt: Dictionary = {}
var _pump_guard := 0
## ROUND 38: the REPLAY recording (EDOPRO-style) - the exact duel
## reconstruction set (the engine seed + flags + the exact fed deck
## lists) plus every raw response in order; it auto-saves to
## user://replays at the duel's finish and replays deterministically
## through setup_replay + replay_step (the duel scene's Home-menu
## Replays browser feeds it back in).
var _replay: Dictionary = {}
var _replay_responses: Array = []
## Replay playback state: true while the duel runs from a record (every
## engine pause feeds the next recorded response - never a live answer).
var replaying := false
## The queued recorded responses (byte arrays) of a running replay.
var _replay_steps: Array = []
## Consecutive MSG_RETRY cycles while answering for the practice
## dummy. A rejected dummy answer re-asks the same prompt; if this
## climbs the answer is invalid for the core's current state and the
## loop must break out instead of spinning forever (game freeze).
var _dummy_retry_streak := 0
## Card codes whose "missing script" notice was already shown (the core
## logs one error per scriptless card - expected when no script pack is
## installed, so it is downgraded to a one-time warning per card).
var _warned_scripts := {}
## True when the script roots hold at least one c*.lua (the EDOPro
## script pack is installed) - makes the scriptless-card message say
## "the PACK is missing this card" instead of "no pack installed".
var _script_pack_found := false
## The duel's finish-result snapshot (written by _finish; the replay
## module's save_replay_as reads it through its `view` reference).
var _finish_result := {}
## ROUND 31: the practice dummy's once-per-turn chain budget (set by
## the dummy module, reset by _after_event on MSG_NEW_TURN).
var _dummy_chained := false

# ============================================================
# DRIVER MODULES (single-responsibility splits of this driver)
# ============================================================

## Puzzle / deck feed / card database (DriverPuzzleSetup), replay
## record + playback (DriverReplay), the practice dummy
## (DriverDummy), the live engine queries (DriverQueries) and the
## helpers (DriverHelpers). RefCounted - never in the scene tree;
## created in _init below.
const Puzzle := preload("res://gdscripts/duel/driver/puzzle.gd")
const Replay := preload("res://gdscripts/duel/driver/replay.gd")
const Dummy := preload("res://gdscripts/duel/driver/dummy.gd")
const Queries := preload("res://gdscripts/duel/driver/queries.gd")
const Helpers := preload("res://gdscripts/duel/driver/helpers.gd")

## The module instances (see the consts above).
var puzzle = null
var replay = null
var dummy = null
var queries = null
var helpers = null

## True when the gd_ocg GDExtension is loaded (bin/libgd_ocg.so).
static func extension_available() -> bool:
				return ClassDB.class_exists("OcgDuel")


## ROUND 34: both recorders exist from the START - the debug console
## attaches them right after the driver is created, so even a FAILED
## setup (missing extension, bad deck) leaves the console showing the
## recorder state instead of a silent empty panel (the "debug and log
## panel doesnt show anything even with activated tabs" report).
func _init() -> void:
				puzzle = Puzzle.new(self)
				replay = Replay.new(self)
				dummy = Dummy.new(self)
				queries = Queries.new(self)
				helpers = Helpers.new(self)
				if debug == null:
								debug = DuelDebugRecorder.new()
				if history == null:
								history = DuelHistoryRecorder.new()


# ============================================================
# SETUP
# ============================================================

## Prepares the duel from a server-settings config Dictionary (see
## ServerSettingsDialog._build_config). Returns an error string, "" on
## success.
func setup(cfg: Dictionary) -> String:
				if not extension_available():
								return "The gd_ocg extension is not loaded (bin/libgd_ocg.so missing for this platform)"
				config = cfg
				local_player = 0
				mode = C.normalize_mode(cfg.get("mode", C.MODE_SINGLE))

				duel = ClassDB.instantiate("OcgDuel")
				if duel == null:
								return "Cannot instantiate OcgDuel"
				# the debug recorder rides along every duel (cheap ring buffer;
				# the console shows it live, the JSONL dump goes to user://debug)
				# (ROUND 34: both recorders are created in _init already - a
				# failed setup keeps them attached)
				# ROUND 32: the human-readable HISTORY record (cards named by
				# name + passcode, every action / event) - saved from the
				# duel-finish panel (save with a name, or discard)
				if history == null:
								history = DuelHistoryRecorder.new()

				if mode == C.MODE_PUZZLE:
								# EDOPro-style puzzle: the field is PRE-SET through
								# OCG_DuelNewCard placements (no deck file involved) - the
								# board the pile viewers and card popups get exercised with
								# (filled extra deck, LARGE grave, stacked hand, set backrow)
								return _setup_puzzle(cfg)

				var deck_path := str(cfg.get("deck_path", ""))
				var parsed := YdkParser.parse_file(deck_path)
				if (parsed["main"] as Array).is_empty() and (parsed["extra"] as Array).is_empty():
								return "The selected deck has no cards"

				# EVERY deck the duel will feed, parsed up front: single mode
				# reuses the selected deck for both sides, self mode swaps in the
				# OPPONENT'S second deck, tag mode the PARTNER deck. The card
				# database needs them ALL - a deck that isn't fed leaves every
				# card at type 0 (monsters render and act as spell / trap cards,
				# the engine redirects its extra-deck cards into the main deck,
				# and every scripted effect is dead - the "player B cards have
				# broken identities" report).
				var opponent := parsed
				if mode == C.MODE_SELF:
								var oppo_path := str(cfg.get("opponent_deck_path", ""))
								if oppo_path != "" and oppo_path != deck_path:
												var oppo_parsed := YdkParser.parse_file(oppo_path)
												if not ((oppo_parsed["main"] as Array).is_empty() \
																				and (oppo_parsed["extra"] as Array).is_empty()):
																opponent = oppo_parsed
				var partner := parsed
				if mode == C.MODE_TAG:
								var partner_path := str(cfg.get("partner_deck_path", ""))
								if partner_path != "" and partner_path != deck_path:
												var partner_parsed := YdkParser.parse_file(partner_path)
												if not ((partner_parsed["main"] as Array).is_empty() \
																				and (partner_parsed["extra"] as Array).is_empty()):
																partner = partner_parsed

				# card database: ONLY the cards the decks actually use (plus
				# alias targets + every token) - never the whole cdb + script roots
				_feed_card_database([parsed, opponent, partner])
				duel.set_script_roots(_script_roots())
				_detect_script_pack()

				var format_id := str(cfg.get("format", "MR5"))
				var flags: int = C.FORMAT_FLAGS.get(format_id, C.DUEL_MODE_MR5)
				if bool(cfg.get("flag_attack_first", false)):
								flags |= C.DUEL_ATTACK_FIRST_TURN
				var no_shuffle := bool(cfg.get("flag_no_shuffle", false))
				if no_shuffle:
								flags |= C.DUEL_PSEUDO_SHUFFLE
				# practice dummy auto-answers the OPPONENT side's selects - but
				# in self mode both sides are the user, so the core must keep
				# asking for player 1's decisions too
				if mode != C.MODE_SELF:
								flags |= C.DUEL_SIMPLE_AI

				var lp := int(cfg.get("lp", 8000))
				var hand := int(cfg.get("hand", 5))
				var draw := int(cfg.get("draw", 1))
				# ROUND 38: the duel's SEED is chosen here and RECORDED (replays
				# reconstruct the exact engine RNG - coin flips, die, random
				# picks); 0 would make the extension time-randomize, which no
				# record could ever reproduce
				var duel_seed := int(cfg.get("seed", 0))
				if duel_seed == 0:
								duel_seed = (int(Time.get_unix_time_from_system()) % 2147483647) + 1
				var status: int = duel.recreate(duel_seed, flags, lp, hand, draw, lp, hand, draw, false)
				if status != 0:
								return "OCG_CreateDuel failed with status %d" % status

				state = DuelState.new(flags, local_player)
				state.mode = mode
				# NO reveal_all, self mode included: hand visibility follows the
				# VIEW's perspective (the far side's hand stays hidden until the
				# view swings to that side)
				state.reveal_all = false
				if history != null:
								history.side_names = _history_side_names()
								history.begin(cfg)
				# ROUND 38: open the replay record (puzzle duels record nothing -
				# their boards are placements, not decks)
				_replay = {
								"format": "yg-sim-replay", "version": 1,
								"date": Time.get_datetime_string_from_system(),
								"mode": mode, "flags": flags, "seed": duel_seed,
								"lp": lp, "hand": hand, "draw": draw,
								"decks": {},
				}
				_replay_responses = []

				var err := _load_decks({
												"primary": parsed, "opponent": opponent, "partner": partner,
				}, no_shuffle)
				if err != "":
								return err
				running = true
				if debug != null:
								debug.begin(cfg)
				return ""


# ============================================================
# PUZZLE SETUP (EDOPro puzzle style pre-set field)
# ============================================================
# (bodies live in driver/puzzle.gd - DriverPuzzleSetup; the
# delegators below keep every caller unchanged)

func _setup_puzzle(cfg: Dictionary) -> String:
				return puzzle._setup_puzzle(cfg)


func _load_decks(decks: Dictionary, no_shuffle: bool) -> String:
				return puzzle._load_decks(decks, no_shuffle)


func _feed_card_database(decks: Array) -> void:
				puzzle._feed_card_database(decks)


func _script_roots() -> PackedStringArray:
				return puzzle._script_roots()


func _feed_deck(team: int, duelist: int, codes: Array, to_extra: bool) -> void:
				puzzle._feed_deck(team, duelist, codes, to_extra)


func _seed_state_deck(team: int, codes: Array, to_extra: bool) -> void:
				puzzle._seed_state_deck(team, codes, to_extra)


# ============================================================
# ENGINE LOOP
# ============================================================

## Starts the duel (initial draws + first turn) and pumps until the
## first prompt or the end.
func begin() -> void:
				if not running:
								return
				duel.start_duel()
				pump()


## Runs the engine until it needs input or ends. Safe to re-enter.
func pump() -> void:
				if not running or duel == null:
								return
				_pump_guard = 0
				var status := 1
				while true:
								# EVERY loop pass counts - not only the CONTINUE status:
								# a dummy answer that leads to another dummy prompt would
								# otherwise spin this loop forever on the main thread
								_pump_guard += 1
								if _pump_guard > 2000:
												push_error("[DuelDriver] pump guard tripped (possible engine loop)")
												status_text.emit("The duel hit an invalid state and was stopped")
												_finish()
												return
								status = duel.process()
								var buffer: PackedByteArray = duel.get_message()
								if buffer.size() > 0:
												_dispatch_messages(buffer)
								_drain_logs()
								# ROUND 37 - THE duel end: the engine NEVER returns
								# STATUS_END after a win (its turn loop restarts forever -
								# every classic client ygopro / EDOPro STOPS THE MOMENT IT
								# RECEIVES MSG_WIN, and so does the core's own duel
								# termination in a real game). The old loop only finished
								# on STATUS_END, which after MSG_WIN never arrives: deck
								# out, LP 0 and effect wins (Exodia) just kept playing
								# turns. The state marks the winner the instant MSG_WIN is
								# dispatched above - finish right there.
								if state.duel_over or state.winner >= 0:
												_finish()
												return
								if status == C.STATUS_END:
												_finish()
												return
								if status == C.STATUS_AWAITING:
												# ROUND 38: REPLAY playback - the engine's pause
												# points gate the recorded response stream; the
												# duel scene's event timeline drains between the
												# steps (replay_step feeds the next recorded
												# response). No prompts, no dummy - pure playback.
												if replaying:
																return
												var prompt := _pending_prompt
												if prompt.is_empty():
																# a select was requested but parsing missed it: bail out
																push_error("[DuelDriver] awaiting response but no prompt parsed")
																_finish()
																return
												# self mode: EVERY prompt belongs to the user (they
												# play both sides); otherwise only the local side's
												if mode == C.MODE_SELF or int(prompt.get("player", -1)) == local_player:
																refresh_visible()
																prompt_ready.emit(prompt)
																return
												# opponent side (idle/battle) - dummy answer, keep pumping
												if _dummy_retry_streak >= 8:
																# the dummy answer keeps being rejected - a
																# desynced / impossible prompt: end the duel
																# with a visible message instead of freezing
																push_error("[DuelDriver] opponent response rejected "
																								+ str(_dummy_retry_streak)
																								+ " times (prompt " + str(prompt.get("id", -1))
																								+ ") - aborting the duel")
																status_text.emit("The duel hit an invalid state and was stopped")
																_finish()
																return
												if bool(prompt.get("retry", false)):
																_dummy_retry_streak += 1
												_respond_dummy(prompt)
												continue


func _dispatch_messages(buffer: PackedByteArray) -> void:
				var events := DuelMessages.parse(buffer)
				for e in events:
								var tag_data := state.apply_event(e)
								_after_event(e)
								message_event.emit(e)
								# forward board tags the view can animate on
								if tag_data is Array and not tag_data.is_empty():
												board_tag.emit(str(tag_data[0]), tag_data)
				# one board sync per batch
				events_batch.emit(events)
				# debug: record the batch + verify the client mirror against the
				# engine's own zone lists (the differential that catches cards
				# ending up on the wrong side / wrong slot)
				# (ROUND 38: the human-readable HISTORY record is live-duel only -
				# a replay is already the record)
				if history != null and not replaying:
								history.record_events(events, state)
				if debug != null:
								debug.record_events(events, state)
								debug.note_context(state.turn_count, state.phase)
								if not state.last_identity_repair.is_empty():
												# the engine's MOVE code overruled a drifted
												# mirror slot - recorded so the JSONL shows the
												# exact repair (slot, had, engine)
												debug.record("note", "IDENTITY REPAIRED %s - was %d, engine says %d" % [
																				str(state.last_identity_repair.get("slot", "?")),
																				int(state.last_identity_repair.get("had", 0)),
																				int(state.last_identity_repair.get("engine", 0)),
												], state.last_identity_repair.duplicate())
												state.last_identity_repair = {}
								debug.verify_mirror(self)
				# recompute the pending prompt: last select in the batch, RETRY keeps
				# the previous one alive
				var found := {}
				for e in events:
								if _is_select(e["id"]):
												found = e
												if debug != null:
																debug.record_prompt(e)
				if not found.is_empty():
								# ROUND 30 - the false-retry bug: a select in the batch is a
								# FRESH prompt, ALWAYS. Marking it "retry" just because its id
								# matched the previous prompt turned the engine's legitimate
								# multi-round selects (SELECT_UNSELECT_CARD asks once per
								# picked card, SELECT_CHAIN asks both players in sequence)
								# into "That was not a valid choice - try again" storms and
								# could stop the duel via the auto-fallback escalation.
								# Only an actual MSG_RETRY event means a rejected answer.
								found["retry"] = false
								_pending_prompt = found
								# a fresh select clears the opponent retry streak (a
								# previous streak only belonged to the re-asked prompt)
								_dummy_retry_streak = 0
				elif not events.is_empty() and events.any(func(e): return e["id"] == C.MSG_RETRY):
								# core rejected a response: same prompt still pending
								if not _pending_prompt.is_empty():
												_pending_prompt["retry"] = true



func _after_event(e: Dictionary) -> void:
				# keep live values of freshly placed cards current (summon reveals,
				# chain activations, position changes)
				match e["id"]:
								C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING:
												refresh_card_live(int(e["con"]), int(e["loc"]), int(e["seq"]))
								C.MSG_POS_CHANGE:
												refresh_card_live(int(e["con"]), int(e["loc"]), int(e["seq"]))
								C.MSG_ADD_COUNTER, C.MSG_REMOVE_COUNTER:
												# ROUND 32: a counter changed - the next live query
												# carries the new counters list (QUERY_COUNTERS is
												# part of QUERY_FULL now) so the preview's counter
												# badges stay truthful
												refresh_card_live(int(e["con"]), int(e["loc"]), int(e["seq"]))
								C.MSG_SHUFFLE_DECK, C.MSG_REVERSE_DECK:
												# the deck order changed inside the engine (a
												# shuffle / reverse effect): re-read the true
												# order so the client mirror - and the
												# top-of-deck prefetch - stays exact
												sync_deck_order(int(e["player"]))
								C.MSG_NEW_TURN, C.MSG_NEW_PHASE:
												if e["id"] == C.MSG_NEW_TURN:
																# ROUND 31: the dummy's once-per-turn chain
																# budget resets (SIMPLE_AI semantics)
																_dummy_chained = false
												refresh_visible()
								C.MSG_BATTLE:
												refresh_visible()


func _finish() -> void:
				running = false
				_pending_prompt = {}
				var result := {"winner": state.winner, "reason": state.win_reason,
												"win_cause": state.win_cause_code}
				status_text.emit("Duel over")
				if history != null and not replaying:
								history.finish(result)
				if debug != null:
								debug.finish(result)
				# ROUND 47: the replay is NO LONGER auto-saved by date at the finish -
				# the result panel's Save button saves it under a GIVEN name; closing
				# without a name auto-DISCARDS it (the owner: "currently auto-saved,
				# should be auto-discarded").
				_finish_result = result.duplicate()
				duel_finished.emit(result)


# ============================================================
# ROUND 38: REPLAYS (record + deterministic playback)
# ============================================================
# (bodies live in driver/replay.gd - DriverReplay; the delegators
# below keep the driver's public replay / surrender API unchanged)

func save_replay_as(name: String) -> String:
				return replay.save_replay_as(name)


func discard_replay() -> void:
				replay.discard_replay()


func setup_replay(rec: Dictionary) -> String:
				return replay.setup_replay(rec)


func replay_step() -> bool:
				return replay.replay_step()


func replay_has_steps() -> bool:
				return replay.replay_has_steps()


func surrender(who := -1) -> void:
				replay.surrender(who)


func finish_timeout(loser: int) -> void:
				replay.finish_timeout(loser)


func _history_side_names() -> Array:
				return replay._history_side_names()


# ============================================================
# RESPONSES (local player UI calls these)
# ============================================================

## Raw response bytes - the most direct path. ROUND 38: every response
## of a live duel is RECORDED (the replay's response stream); replay
## playback itself never lands here (it feeds recorded bytes straight
## into the engine through replay_step).
func respond_bytes(bytes: PackedByteArray) -> void:
				if replaying:
								return
				if duel != null:
								_set_engine(bytes)
								if debug != null:
												debug.record_response(_pending_prompt, {
																				"bytes": bytes.size(),
																				"hex": bytes.slice(0, 16).hex_encode(),
												})
				pump()


## ROUND 38: the ONE chokepoint every engine response goes through -
## live duels RECORD the bytes (the replay's response stream, both the
## local player's answers and the practice dummy's) before handing them
## to the engine; replay playback never routes through it (it feeds the
## recorded bytes directly, without re-recording).
func _set_engine(bytes: PackedByteArray) -> void:
				if duel == null:
								return
				_record_response(bytes)
				duel.set_response(bytes)


## ROUND 38: one recorded response (hex) - recorded while a live duel
## runs (never during replay playback).
func _record_response(bytes: PackedByteArray) -> void:
				if replaying or _replay.is_empty():
								return
				_replay_responses.append(bytes.hex_encode())


## ROUND 38: decodes one recorded hex response back into bytes.
static func _bytes_from_hex(h: String) -> PackedByteArray:
				var out := PackedByteArray()
				if h.length() % 2 != 0:
								return out
				for i in range(0, h.length() - 1, 2):
								out.append(h.substr(i, 2).hex_to_int())
				return out


func respond_command(command: int, index: int = 0) -> void:
				respond_bytes(DuelMessages.resp_command(command, index))


func respond_i32(value: int) -> void:
				respond_bytes(DuelMessages.resp_i32(value))


func respond_cancel() -> void:
				respond_i32(-1)


func respond_card_indices(indices: Array) -> void:
				respond_bytes(DuelMessages.resp_card_indices(indices))


func respond_places(picks: Array) -> void:
				respond_bytes(DuelMessages.resp_places(picks))


func respond_counters(counts: Array) -> void:
				respond_bytes(DuelMessages.resp_counters(counts))


func respond_sum(indices: Array) -> void:
				respond_bytes(DuelMessages.resp_sum(indices))


# ============================================================
# DUMMY OPPONENT (practice mode, non-local prompts)
# ============================================================
# (body lives in driver/dummy.gd - DriverDummy)

func _respond_dummy(prompt: Dictionary) -> void:
				dummy._respond_dummy(prompt)


# ============================================================
# QUERIES / LIVE VALUES
# ============================================================
# (bodies live in driver/queries.gd - DriverQueries)

func sync_deck_order(p: int) -> void:
				queries.sync_deck_order(p)


func heal_zone(p: int, loc: int) -> bool:
				return queries.heal_zone(p, loc)


func refresh_card_live(con: int, loc: int, seq: int) -> void:
				queries.refresh_card_live(con, loc, seq)


func refresh_visible() -> void:
				queries.refresh_visible()


# ============================================================
# HELPERS
# ============================================================
# (bodies live in driver/helpers.gd - DriverHelpers)

func get_pending_prompt() -> Dictionary:
				return helpers.get_pending_prompt()


func _is_select(id: int) -> bool:
				return helpers._is_select(id)


func _drain_logs() -> void:
				helpers._drain_logs()


func _detect_script_pack() -> void:
				helpers._detect_script_pack()


func shutdown() -> void:
				helpers.shutdown()
