# dummy.gd - the DUMMY OPPONENT module of the duel driver
# (DuelDriver): the practice mode auto-answerer for the
# non-local side's prompts. Split from DuelDriver.gd without
# behavior change. All duel state (including the once-per-turn
# _dummy_chained budget) stays on the driver root - this module
# reaches it through `view`.
class_name DriverDummy
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## The driver root this module works on (all duel state stays there).
var view: DuelDriver


func _init(v: DuelDriver) -> void:
				view = v


# ============================================================
# DUMMY OPPONENT (practice mode, non-local prompts)
# ============================================================

## DUMMY OPPONENT (practice mode, non-local prompts). Every select gets
## a VALID response - an invalid one (e.g. i32 -1 on a non-cancelable
## zone pick) makes the core reply MSG_RETRY in a loop (the reported
## zone-pick freeze: CPU/RAM storm until the streak breaker fires). The
## response formats were verified against the core with the game_core
## harness (36k+ responses, zero retries). The dummy NEVER shuffles
## (nobody shuffles decks or hands manually).
## ROUND 31: the dummy now USES its optional effects like the core's own
## DUEL_SIMPLE_AI does (SelectEffectYesNo / SelectYesNo answered YES,
## and the first chain entry taken once per turn instead of always
## passing) - the practice opponent's on-summon / ignition triggers
## actually resolve now instead of silently declining everything.


func _respond_dummy(prompt: Dictionary) -> void:
				match int(prompt["id"]):
								C.MSG_SELECT_IDLECMD:
												var cmd := 7
												if not bool(prompt.get("to_ep", false)):
																if bool(prompt.get("to_bp", false)):
																				cmd = 6
																elif not (prompt.get("summonable", []) as Array).is_empty():
																				cmd = 0
																elif not (prompt.get("chains", []) as Array).is_empty():
																				cmd = 5
												view._set_engine(DuelMessages.resp_command(cmd))
								C.MSG_SELECT_BATTLECMD:
												var bcmd := 3
												if not bool(prompt.get("to_ep", false)):
																if bool(prompt.get("to_m2", false)):
																				bcmd = 2
																elif not (prompt.get("attackable", []) as Array).is_empty():
																				bcmd = (0 << 16) | 1
																elif not (prompt.get("chains", []) as Array).is_empty():
																				bcmd = 0
												view._set_engine(DuelMessages.resp_command(bcmd))
								C.MSG_SELECT_CHAIN:
												# ROUND 31 (SIMPLE_AI semantics): forced windows take
												# the first option; a free window takes the first
												# chain entry ONCE per turn (the dummy actually USES
												# its quick effects / trigger responses now) and
												# passes afterwards; an empty window passes
												var chains: Array = prompt.get("chains", [])
												if chains.is_empty():
																view._set_engine(DuelMessages.resp_i32(-1))
												elif bool(prompt.get("forced", false)):
																view._set_engine(DuelMessages.resp_i32(0))
												elif not view._dummy_chained:
																view._dummy_chained = true
																view._set_engine(DuelMessages.resp_i32(0))
												else:
																view._set_engine(DuelMessages.resp_i32(-1))
								C.MSG_SELECT_CARD, C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_SUM:
												# first min cards of the selectable list
												var cards: Array = prompt.get("cards", [])
												var n := mini(int(prompt.get("min", 0)), cards.size())
												var indices: Array[int] = []
												for i in n:
																indices.append(i)
												if int(prompt["id"]) == C.MSG_SELECT_SUM:
																# the core VALIDATES the material sum - a blind
																# pick would be rejected; solve a legal selection
																# (DuelMessages.solve_sum: exact sum + K-greater)
																var solved: Array = DuelMessages.solve_sum(prompt)
																if not solved.is_empty() or cards.is_empty():
																				view._set_engine(DuelMessages.resp_sum(solved))
																else:
																				push_warning("[DuelDriver] opponent SELECT_SUM unsolvable - passing")
																				view._set_engine(DuelMessages.resp_sum(indices))
												else:
																view._set_engine(DuelMessages.resp_card_indices(indices))
								C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
												# pick the first ENABLED zones from the ASKED player's
												# perspective (bit set = disabled; 0-6 asked mzone, 8-15
												# asked szone, +16 the other side)
												var asked := int(prompt.get("player", 1))
												var flag := int(prompt.get("flag", 0))
												var picks: Array = []
												for region in 4:
																if picks.size() >= int(prompt.get("count", 1)):
																				break
																var loc := C.LOCATION_MZONE if region % 2 == 0 else C.LOCATION_SZONE
																var max_seq := 7 if region % 2 == 0 else 8
																var con := asked if region < 2 else 1 - asked
																for seq in max_seq:
																				if picks.size() >= int(prompt.get("count", 1)):
																								break
																				var bit := seq if loc == C.LOCATION_MZONE else 8 + seq
																				if con != asked:
																								bit += 16
																				if (flag & (1 << bit)) == 0:
																								picks.append({"con": con, "loc": loc, "seq": seq})
												if picks.is_empty():
																push_warning("[DuelDriver] dummy found no enabled zone - passing")
																view._set_engine(DuelMessages.resp_i32(-1))
												else:
																view._set_engine(DuelMessages.resp_places(picks))
								C.MSG_SELECT_POSITION:
												var positions := int(prompt.get("positions", 0))
												var pos_cmd := positions & C.POS_FACEUP_ATTACK
												if pos_cmd == 0:
																pos_cmd = positions & C.POS_FACEDOWN_DEFENSE
												if pos_cmd == 0:
																pos_cmd = positions & C.POS_FACEUP_DEFENSE
												if pos_cmd == 0:
																pos_cmd = positions & C.POS_FACEDOWN_ATTACK
												view._set_engine(DuelMessages.resp_i32(pos_cmd if pos_cmd != 0 else C.POS_FACEUP_ATTACK))
								C.MSG_SELECT_COUNTER:
												var counts: Array[int] = []
												var total := int(prompt.get("count", 0))
												var c_cards: Array = prompt.get("cards", [])
												for i in c_cards.size():
																var take := mini(total, int((c_cards[i] as Dictionary).get("count", 0)))
																counts.append(take)
																total -= take
												view._set_engine(DuelMessages.resp_counters(counts))
								C.MSG_SELECT_UNSELECT_CARD:
												if bool(prompt.get("finishable", false)):
																view._set_engine(DuelMessages.resp_i32(-1))
												else:
																view._set_engine(DuelMessages.resp_unselect_card(0))
								C.MSG_SELECT_EFFECTYN, C.MSG_SELECT_YESNO:
												# ROUND 31: the core's own DUEL_SIMPLE_AI answers YES
												# (1) - the dummy's optional trigger effects
												# ("when summoned...", "if this card is drawn...")
												# actually fire in practice duels now
												view._set_engine(DuelMessages.resp_i32(1))
								C.MSG_SELECT_OPTION:
												view._set_engine(DuelMessages.resp_i32(0))
								C.MSG_SORT_CHAIN, C.MSG_SORT_CARD:
												view._set_engine(DuelMessages.resp_i32(-1))
								C.MSG_ANNOUNCE_RACE:
												var avail := int(prompt.get("available", 1))
												var bit := 0
												while bit < 64 and (avail & (1 << bit)) == 0:
																bit += 1
												view._set_engine(DuelMessages.resp_i64(1 << bit if bit < 64 else 1))
								C.MSG_ANNOUNCE_ATTRIB:
												var avail_a := int(prompt.get("available", 1))
												var bit_a := 0
												while bit_a < 32 and (avail_a & (1 << bit_a)) == 0:
																bit_a += 1
												view._set_engine(DuelMessages.resp_i32(1 << bit_a if bit_a < 32 else 1))
								C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER:
												var options: Array = prompt.get("options", [])
												view._set_engine(DuelMessages.resp_i32(int(options[0]) if not options.is_empty() else 0))
								_:
												view._set_engine(DuelMessages.resp_i32(-1))
