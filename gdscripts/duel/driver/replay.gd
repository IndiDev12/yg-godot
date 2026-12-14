# replay.gd - the REPLAY module of the duel driver (DuelDriver).
# Split from DuelDriver.gd without behavior change (ROUND 38:
# record + deterministic playback): saving / discarding the
# record, rebuilding a duel from a record, the playback stepping,
# the surrender / time-up finishes and the history side labels.
# All duel state (the record, the response stream, the playback
# queue) stays on the driver root - this module reaches it
# through `view`.
class_name DriverReplay
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The driver root this module works on (all duel state stays there).
var view: DuelDriver


func _init(v: DuelDriver) -> void:
				view = v


# ============================================================
# ROUND 38: REPLAYS (record + deterministic playback)
# ============================================================

## Auto-saves the duel's replay at the finish (user://replays, one JSON
## per duel - the EDOPro model: the exact seed + flags + the fed deck
## lists + every recorded response in order reconstruct the duel
## deterministically; the Home menu's Replays browser plays them back).
## ROUND 47 - the duel's replay record saves ONLY under a GIVEN name (the
## result panel's Save button routes here). Empty-name / closed panels
## auto-DISCARD it - no dated replay-<date>.json files pile up silently.
## Returns the written file name ("" when nothing was saved).
func save_replay_as(name: String) -> String:
				if view._replay.is_empty() or view.replaying:
								return ""
				if (view._replay.get("decks", {}) as Dictionary).is_empty():
								view._replay.clear()  # puzzle / deck-less duels record nothing
								return ""
				var clean := name.strip_edges()
				for ch in ["\\", "/", ":", "*", "?", '"', "<", ">", "|"]:
								clean = clean.replace(ch, "_")
				if clean.is_empty():
								return ""
				view._replay["responses"] = view._replay_responses.duplicate()
				view._replay["result"] = {"winner": int(view._finish_result.get("winner", 0)),
												"reason": int(view._finish_result.get("reason", 0))}
				view._replay["nickname"] = str(view.config.get("nickname", "Player"))
				var dir := "user://replays"
				DirAccess.make_dir_recursive_absolute(dir)
				var fname := "%s.json" % clean
				var f := FileAccess.open(dir.path_join(fname), FileAccess.WRITE)
				if f == null:
								push_warning("[DuelDriver] could not save the replay record")
								view._replay.clear()
								return ""
				f.store_string(JSON.stringify(view._replay, "\t"))
				f.close()
				view._replay.clear()
				view.status_text.emit("Replay saved (%s)" % fname)
				return fname


## ROUND 47: drop the unsaved replay record (the panel closed without a
## name - auto-discard).
func discard_replay() -> void:
				view._replay.clear()


## Rebuilds the duel FROM a replay record: the exact seed + flags +
## deck lists are re-fed (no shuffle - the recorded order IS the duel)
## and the recorded responses queue up as the playback script. The
## duel scene then plays the normal event timeline; every engine pause
## advances through replay_step().
func setup_replay(rec: Dictionary) -> String:
				if not view.extension_available():
								return "The gd_ocg extension is not loaded (bin/libgd_ocg.so missing for this platform)"
				var decks: Dictionary = rec.get("decks", {})
				if decks.is_empty():
								return "The replay record has no deck data"
				view.replaying = true
				view.config = rec
				view.local_player = 0
				view.mode = C.normalize_mode(rec.get("mode", C.MODE_SINGLE))

				view.duel = ClassDB.instantiate("OcgDuel")
				if view.duel == null:
								return "Cannot instantiate OcgDuel"

				# the card database needs every deck's cards (the SAME cdb the
				# record was made with)
				var pool_main: Array = []
				var pool_extra: Array = []
				for key in decks:
								pool_main.append_array((decks[key] as Dictionary).get("deck", []))
								pool_extra.append_array((decks[key] as Dictionary).get("extra", []))
				view._feed_card_database([{"main": pool_main, "extra": pool_extra}])
				view.duel.set_script_roots(view._script_roots())
				view._detect_script_pack()

				var flags := int(rec.get("flags", C.DUEL_MODE_MR5))
				var lp := int(rec.get("lp", 8000))
				var hand := int(rec.get("hand", 5))
				var draw := int(rec.get("draw", 1))
				var status: int = view.duel.recreate(int(rec.get("seed", 1)), flags,
												lp, hand, draw, lp, hand, draw, false)
				if status != 0:
								return "OCG_CreateDuel failed with status %d" % status

				view.state = DuelState.new(flags, view.local_player)
				view.state.mode = view.mode
				view.state.reveal_all = false
				view._replay = {}
				view._replay_responses = []

				# re-feed the recorded decks EXACTLY (the first-two feed swap is
				# part of _feed_deck itself, so the engine's lists rebuild 1:1)
				for key in decks:
								var parts := str(key).split("/")
								if parts.size() != 2:
												continue
								var team := int(parts[0])
								var duelist := int(parts[1])
								var dk: Dictionary = decks[key]
								view._feed_deck(team, duelist, dk.get("deck", []), false)
								view._feed_deck(team, duelist, dk.get("extra", []), true)
								if duelist == 0:
												view._seed_state_deck(team, dk.get("deck", []), false)
												view._seed_state_deck(team, dk.get("extra", []), true)

				# the recorded responses, as the playback queue
				view._replay_steps = []
				for h in (rec.get("responses", []) as Array):
								view._replay_steps.append(view._bytes_from_hex(str(h)))
				view.running = true
				return ""


## Feeds the NEXT recorded response into the engine and pumps (the
## replay's playback pulse - the duel scene calls this once its event
## timeline has drained). Returns false when the record is exhausted.
func replay_step() -> bool:
				if not view.replaying or not view.running or view.duel == null:
								return false
				if view._replay_steps.is_empty():
								return false
				var bytes: PackedByteArray = view._replay_steps.pop_front()
				view.duel.set_response(bytes)
				view.pump()
				return true


## True while more recorded responses remain (the scene's replay
## controls can tell "finished" from "waiting for the next step").
func replay_has_steps() -> bool:
				return view.replaying and not view._replay_steps.is_empty()


## ROUND 32/34 - SURRENDER: a side gives up. There is no engine API for
## it (the ocgapi surface has no end/quit) - the client stops the duel
## and reports the finish state with the surrender reason, the same way
## a deck-out / LP-0 / effect win arrives.
## ROUND 34: `who` names the surrendering SIDE (defaults: self mode ->
## the side whose turn it is; practice -> the local player; the
## practice opponent can also be made to surrender, which is exactly
## the "surrendering of the other player" finish state).
func surrender(who := -1) -> void:
				if not view.running or view.duel == null:
								return
				var loser := who
				if loser < 0 or loser > 1:
								loser = view.state.turn_player if view.mode == C.MODE_SELF else view.local_player
				view.state.winner = 1 - loser
				view.state.win_reason = 4
				view.state.duel_over = true
				view._finish()


## ROUND 34 - TIME-UP: a side's clock ran out. Same client-side finish
## path as surrender (no engine API for it), reason 7 - "opponent timed
## out" from the winner's perspective.
func finish_timeout(loser: int) -> void:
				if not view.running or view.duel == null:
								return
				if loser < 0 or loser > 1:
								return
				view.state.winner = 1 - loser
				view.state.win_reason = 7
				view.state.duel_over = true
				view.status_text.emit("Time up")
				view._finish()


## Side labels for the history record ("You" vs the opponent's seat).
func _history_side_names() -> Array:
				if view.mode == C.MODE_SELF:
								return ["Player A (you)", "Player B (you)"]
				return ["You", "Opponent"]
