# state/event_apply.gd
# EVENT APPLICATION, split out of DuelState.gd: applies the parsed
# engine event stream to the board mirror. The bodies are VERBATIM
# from DuelState.gd's EVENT APPLICATION section (single-responsibility
# split, zero behavior change) - root members / methods / the Card
# inner class are qualified through `view` (the owning DuelState),
# everything else is unchanged. Entry points: apply_event,
# rebuild_deck_from_codes, resync_zone_from_engine (the DuelState root
# keeps one-line delegators for them).
class_name StateEventApply
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelState

func _init(v: DuelState) -> void:
								view = v

# ============================================================
# EVENT APPLICATION
# ============================================================

## Applies one parsed event to the board. Returns an Array of change
## tags (["draw", 0] etc.) the driver can forward to the view for
## animation decisions.
func apply_event(e: Dictionary) -> Array:
								# REBUILD (R5): stamp the event's ENGINE-STREAM ordinal at apply
								# time - the presentation instruction stream is a function of the
								# event stream only, never of the batch partitioning it arrived in.
								e["_stream_index"] = view.presentation_log.take_stream_index()
								var tag := str(e["name"])
								match e["id"]:
																C.MSG_NEW_TURN:
																								view.turn_player = e["player"]
																								view.turn_count += 1
																								view._cause_battle_code = 0
																								view.turn_draws = [0, 0]
																								view.turn_summons = [0, 0]
																								view.turn_spsummons = [0, 0]
																								view.turn_attacks = [0, 0]
																								view.turn_draw_code = 0
																								return [tag, view.turn_player]
																C.MSG_NEW_PHASE:
																								view.phase = e["phase"]
																								return [tag, view.phase]
																C.MSG_DRAW:
																								var drew := int((e["cards"] as Array).size())
																								view.turn_draws[int(e["player"])] += drew
																								if drew > 1 and view._cause_chain_code != 0:
																																# a multi-draw while a chain link is live: that
																																# link's card is why the draw count is not 1
																																view.turn_draw_code = view._cause_chain_code
																								return [tag, _apply_draw(e)]
																C.MSG_MOVE:
																								return [tag, _apply_move(e)]
																C.MSG_POS_CHANGE:
																								var card := view.get_card(e["con"], e["loc"], e["seq"])
																								if card != null:
																																card.pos = e["pos"]
																								return [tag, e]
																C.MSG_SET:
																								# the card was set face-down; its MOVE event precedes this
																								return [tag, e]
																C.MSG_SWAP:
																								_apply_swap(e)
																								return [tag, e]
																C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING:
																								var card2 := view.get_card(int(e["con"]), int(e["loc"]), int(e["seq"]))
																								if card2 != null:
																																card2.pos = int(e["pos"])
																								if e["id"] == C.MSG_SPSUMMONING:
																																view.turn_spsummons[int(e["con"])] += 1
																								else:
																																view.turn_summons[int(e["con"])] += 1
																								# every pending tribute / material was consumed by
																								# THIS summon - backfill their cause card
																								_resolve_pending_causes(int(e["code"]))
																								return [tag, e]
																C.MSG_DAMAGE:
																								view.lp[e["player"]] = maxi(0, view.lp[e["player"]] - e["amount"])
																								return [tag, e]
																C.MSG_RECOVER:
																								view.lp[e["player"]] += e["amount"]
																								return [tag, e]
																C.MSG_PAY_LPCOST:
																								view.lp[e["player"]] = maxi(0, view.lp[e["player"]] - e["amount"])
																								return [tag, e]
																C.MSG_LPUPDATE:
																								view.lp[e["player"]] = e["lp"]
																								return [tag, e]
																C.MSG_WIN:
																								view.winner = e["player"]
																								view.win_reason = e["reason"]
																								view.duel_over = true
																								# ROUND 32: the card whose effect WON the duel (an
																								# Exodia-style effect win): the resolving chain's
																								# trigger is still live at MSG_WIN
																								view.win_cause_code = view._cause_chain_code if int(e["reason"]) == 3 else 0
																								return [tag, e]
																C.MSG_SHUFFLE_DECK:
																								# ROUND 69: the client RANDOMIZES ITS OWN MIRROR list (the
																								# owner: "then apply random shuffling"). The engine's true
																								# permutation is unknowable (the deck is face-down) - but the
																								# mirror's order decides WHICH OBJECT the next MSG_DRAW
																								# pops: without a shuffle, a card returned to the deck's
																								# bottom sits there forever while the engine drew it back
																								# from ITS shuffled top, and the draw stamped the drawn
																								# code onto an INNOCENT object (the "returned card stays in
																								# the pile / the wrong mesh comes back" class). A random
																								# mirror shuffle is the statistically faithful stand-in:
																								# the next draw-by-code then finds the right card wherever
																								# the shuffle placed it.
																								var deck_zone: Array = view.zones[int(e["player"])][C.LOCATION_DECK]
																								deck_zone.shuffle()
																								for i in deck_zone.size():
																																if deck_zone[i] != null:
																																								(deck_zone[i] as DuelState.Card).seq = i
																								# ROUND 31 (kept): a shuffled card's POSITION is not known
																								# anymore either (the identity survives, but the pile viewer
																								# must not show faces at slots)
																								for c in deck_zone:
																																if c != null:
																																								c.known_face = false
																								# REBUILD (L1): the SHUFFLE instruction - the exact Card objects in
																								# their new (client-random) order; the fold consumes it into the
																								# presented deck projection (the wiggle itself is PILE-SHUFFLE, A1).
																								view.presentation_log.emit(e, view.presentation_log.OP_SHUFFLE,
																									deck_zone.duplicate(), int(e["player"]),
																									C.LOCATION_DECK, 0, C.LOCATION_DECK, 0)
																								return [tag, e["player"]]
																C.MSG_SHUFFLE_HAND, C.MSG_SHUFFLE_EXTRA:
																								var loc := C.LOCATION_HAND if e["id"] == C.MSG_SHUFFLE_HAND else C.LOCATION_EXTRA
																								_reorder_from_codes(e["player"], loc, e["codes"])
																								# REBUILD (L1): the SHUFFLE / REORDER instruction - the zone's exact
																								# Card objects in the ENGINE's new order; the fold adopts it for the
																								# hand (the privacy resort / the local glide play on top, SH1/SH2).
																								view.presentation_log.emit(e, view.presentation_log.OP_SHUFFLE,
																									(view.zones[int(e["player"])][loc] as Array).duplicate(),
																									int(e["player"]), loc, 0, loc, 0)
																								return [tag, e["player"]]
																C.MSG_SWAP_GRAVE_DECK:
																								var g := view.zones[e["player"]][C.LOCATION_GRAVE] as Array
																								var dk := view.zones[e["player"]][C.LOCATION_DECK] as Array
																								view.zones[e["player"]][C.LOCATION_GRAVE] = dk
																								view.zones[e["player"]][C.LOCATION_DECK] = g
																								_resequence(e["player"], C.LOCATION_GRAVE)
																								_resequence(e["player"], C.LOCATION_DECK)
																								return [tag, e["player"]]
																C.MSG_REVERSE_DECK:
																								(view.zones[e.get("player", view.local_player)][C.LOCATION_DECK] as Array).reverse()
																								return [tag]
																C.MSG_TAG_SWAP:
																								_apply_tag_swap(e)
																								return [tag, e]
																C.MSG_ADD_COUNTER, C.MSG_REMOVE_COUNTER:
																								var cc := view.get_card(e["con"], e["loc"], e["seq"])
																								if cc != null:
																																var cur := int(cc.live.get("counter_%d" % e["counter_type"], 0))
																																var delta: int = int(e["count"]) if int(e["id"]) == C.MSG_ADD_COUNTER else -int(e["count"])
																																cc.live["counter_%d" % e["counter_type"]] = maxi(0, cur + delta)
																								return [tag, e]
																C.MSG_BATTLE:
																								# the attacker explains every BATTLE destroy that
																								# follows in this battle
																								var attacker := view.get_card(int(e["attacker"]["con"]),
																																								int(e["attacker"]["loc"]), int(e["attacker"]["seq"]))
																								view._cause_battle_code = attacker.code if attacker != null else int(e["attacker"].get("code", 0))
																								return [tag, e]
																C.MSG_CHAINING:
																								# the chain's triggering card explains every EFFECT
																								# move resolved while this chain is live - and
																								# ROUND 31: it also consumes the pending COST moves
																								# that PRECEDED it (activation costs - discard /
																								# tribute / banish to activate - are paid BEFORE
																								# the chain link forms; they used to carry no cause
																								# or the STALE previous chain's card)
																								_resolve_pending_causes(int(e["code"]))
																								view._cause_chain_code = int(e["code"])
																								view.chain.append(e)
																								return [tag, e]
																C.MSG_CHAINED:
																								return [tag, e]
																C.MSG_CHAIN_SOLVED:
																								if not view.chain.is_empty():
																																view.chain.pop_back()
																								return [tag, e]
																C.MSG_CHAIN_END:
																								view.chain.clear()
																								# ROUND 31: the chain is fully resolved - effect
																								# moves from HERE ON are not this chain's doing
																								# (costs of the NEXT activation, idle-game moves);
																								# without the clear the stale trigger card kept
																								# getting blamed for unrelated later moves
																								view._cause_chain_code = 0
																								return [tag, e]
																C.MSG_REMOVE_CARDS:
																								for loc_ref in e["cards"]:
																																_remove_at(int(loc_ref["con"]), int(loc_ref["loc"]), int(loc_ref["seq"]))
																								return [tag, e]
																C.MSG_TOSS_COIN, C.MSG_TOSS_DICE:
																								return [tag, e]
																C.MSG_PLAYER_HINT:
																								_apply_player_hint(e)
																								return [tag, e]
																C.MSG_CARD_HINT:
																								_apply_card_hint(e)
																								return [tag, e]
																C.MSG_ATTACK:
																								view.turn_attacks[int(e["attacker"]["con"])] += 1
																								return [tag, e]
																C.MSG_CONFIRM_CARDS:
																								# ROUND 51: resolve every ref to its EXACT Card object NOW - the
																								# state matches this event's stream position at APPLY time. The
																								# paced playback runs later against an ALREADY-ADVANCED state: a
																								# later reorder in the same batch left the refs' (con, loc, seq)
																								# pointing at DIFFERENT cards, so the reveal flipped and the
																								# hover preview showed the info of OTHER card(s) in the hand
																								# instead of the actually revealed one(s).
																								var tagged_c: Array = []
																								for ref in (e.get("cards", []) as Array):
																																var loc_c := int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY
																																tagged_c.append(view.get_card(int(ref.get("con", -1)), loc_c,
																																								int(ref.get("seq", -1))))
																								e["_cards"] = tagged_c
																								# REBUILD (L1): the REVEAL instruction - the exact confirmed
																								# objects (a presentation EFFECT, never a list operation: A1).
																								view.presentation_log.emit(e, view.presentation_log.OP_REVEAL,
																									tagged_c.duplicate(), -1, 0, 0, 0, 0)
																								return [tag, e]
																_:
																								return [tag, e]


## MSG_PLAYER_HINT: PHINT_DESC_ADD puts an ongoing effect description
## onto a player (the engine's own "cannot attack" style states);
## PHINT_DESC_REMOVE drops it again. The avatar state popup lists them.
func _apply_player_hint(e: Dictionary) -> void:
								var p := int(e.get("player", 0))
								var hint_type := int(e.get("hint_type", 0))
								var value := int(e.get("value", 0))
								if p < 0 or p > 1:
																return
								var hints: Array = view.player_hints[p]
								if hint_type == C.PHINT_DESC_ADD:
																if not hints.has(value):
																								hints.append(value)
								elif hint_type == C.PHINT_DESC_REMOVE:
																hints.erase(value)


## MSG_CARD_HINT: CHINT_DESC_ADD / REMOVE are ongoing per-card effect
## descriptions (rendered under the preview description); CHINT_TURN is
## a turn counter on the card (counted into its live values).
func _apply_card_hint(e: Dictionary) -> void:
								var loc: Dictionary = e.get("card", {})
								var card := view.get_card(int(loc.get("con", -1)),
																								int(loc.get("loc", 0)) & ~C.LOCATION_OVERLAY, int(loc.get("seq", 0)))
								if card == null:
																return
								var hint_type := int(e.get("hint_type", 0))
								if hint_type == C.CHINT_TURN:
																card.live["turns"] = int(e.get("value", 0))
								elif hint_type == C.CHINT_DESC_ADD or hint_type == C.CHINT_DESC_REMOVE:
																var value := int(e.get("value", 0))
																if hint_type == C.CHINT_DESC_ADD:
																								if not card.hints.has(value):
																																card.hints.append(value)
																else:
																								card.hints.erase(value)


func _apply_draw(e: Dictionary) -> Dictionary:
								var p := int(e["player"])
								var deck := view.zones[p][C.LOCATION_DECK] as Array
								var hand_list := view.zones[p][C.LOCATION_HAND] as Array
								# ROUND 47: tag the EXACT Card objects onto the event - the
								# scene's pending-hand tracking and the draw animation key on
								# IDENTITY, never on index math (the state keeps ADVANCING while
								# the paced playback lags behind: "hand.size() - drawn + i" solved
								# at track time pointed at different cards at erase time, which
								# pre-placed a not-yet-drawn card at its slot - the pop-in glitch).
								var tagged: Array = []
								for drawn in e["cards"]:
																var card: DuelState.Card = null
																# ROUND 69: DRAW BY CODE - the engine names the drawn card's
																# code; the mirror finds the TOPMOST same-code card in ITS
																# (shuffled) deck list and pops THAT one, so the identity
																# survives end to end: a card returned to the deck and drawn
																# back is THE SAME OBJECT - its own view flies out of the pile
																# ("remove from deck list then adding to hand list"), never a
																# restamped innocent. Duplicates are interchangeable; the
																# blind top pop + the code stamp stay the FALLBACK (a rebuilt
																# placeholder deck, a code the mirror does not hold).
																var want_code := int(drawn["code"])
																for di in range(deck.size() - 1, -1, -1):
																								var cand: DuelState.Card = deck[di]
																								if cand != null and (want_code == 0 or cand.code == want_code):
																																card = cand
																																deck.remove_at(di)
																																break
																if card == null:
																								# the fallback: the blind top pop (list back = deck top)
																								if not deck.is_empty():
																																card = deck.pop_back() as DuelState.Card
																								if card == null:
																																card = view.Card.new()
																																card.owner = p
																card.code = int(drawn["code"])
																card.con = p
																card.loc = C.LOCATION_HAND
																card.pos = int(drawn["pos"])
																card.seq = hand_list.size()
																hand_list.append(card)
																# ROUND 57: the arrival RANK - the draw appends at the array's
																# END and the card takes the FRESH, HIGHEST visual rank, so its
																# row slot is the MOST RIGHT one by construction
																view.note_hand_arrival(p, card)
																tagged.append(card)
								# ROUND 69: a mid-list pop (the draw-by-code) leaves a seq hole
								# behind - re-stamp the deck's indices
								_resequence(p, C.LOCATION_DECK)
								e["_cards"] = tagged
								# REBUILD (L1): the draw's instructions - the EXACT popped objects
								# leave the deck list and join the hand list (S2's literal steps,
								# emitted at the mutation moment; playback consumes these ONLY -
								# L2 deletes the play-time tail-index guesswork).
								view.presentation_log.emit(e, view.presentation_log.OP_REMOVE,
									tagged.duplicate(), p, C.LOCATION_DECK, 0, C.LOCATION_HAND, 0)
								view.presentation_log.emit(e, view.presentation_log.OP_INSERT,
									tagged.duplicate(), p, C.LOCATION_DECK, 0, C.LOCATION_HAND,
									(view.zones[p][C.LOCATION_HAND] as Array).size() - 1)
								return e


## Tag hand-off (MSG_TAG_SWAP): the team's deck / hand / extra switch
## to the tag partner's. The message carries the hand and extra CONTENTS
## (code + position); the new deck is secret, so it is rebuilt as
## face-down placeholders - MSG_DRAW pops them and assigns the real
## codes, exactly like the seeded deck worked before the duel started.
func _apply_tag_swap(e: Dictionary) -> void:
								var p := int(e["player"])
								view.active_duelist[p] = 1 - view.active_duelist[p]
								# deck: count-only, face-down placeholders
								var deck: Array[DuelState.Card] = []
								for i in int(e["main_count"]):
																var dc := view.Card.new()
																dc.code = 0
																dc.owner = p
																dc.con = p
																dc.loc = C.LOCATION_DECK
																dc.seq = i
																dc.pos = C.POS_FACEDOWN_ATTACK
																deck.append(dc)
								view.zones[p][C.LOCATION_DECK] = deck
								# hand: full contents
								var hand_list: Array[DuelState.Card] = []
								for entry in (e["hand"] as Array):
																var hc := view.Card.new()
																hc.code = int(entry["code"])
																hc.owner = p
																hc.con = p
																hc.loc = C.LOCATION_HAND
																hc.pos = int(entry["pos"])
																hc.seq = hand_list.size()
																hand_list.append(hc)
								view.zones[p][C.LOCATION_HAND] = hand_list
								# ROUND 57: the rebuilt hand ranks follow the new array order
								view.reorder_hand_ranks(p)
								# extra deck: full contents
								var extra_list: Array[DuelState.Card] = []
								for entry in (e["extra"] as Array):
																var ec := view.Card.new()
																ec.code = int(entry["code"])
																ec.owner = p
																ec.con = p
																ec.loc = C.LOCATION_EXTRA
																ec.pos = int(entry["pos"])
																ec.seq = extra_list.size()
																extra_list.append(ec)
								view.zones[p][C.LOCATION_EXTRA] = extra_list
								# REBUILD (L1): the tag hand-off rebuilt three zones - REORDER
								# instructions with the new exact object lists (the hand's is a
								# rebuild: the projection replaces its whole membership).
								var _plog2 = view.presentation_log
								_plog2.emit(e, _plog2.OP_REORDER, (hand_list as Array).duplicate(),
									p, C.LOCATION_HAND, 0, C.LOCATION_HAND, 0, {"rebuild": true})
								_plog2.emit(e, _plog2.OP_REORDER, (extra_list as Array).duplicate(),
									p, C.LOCATION_EXTRA, 0, C.LOCATION_EXTRA, 0)
								_plog2.emit(e, _plog2.OP_REORDER, (deck as Array).duplicate(),
									p, C.LOCATION_DECK, 0, C.LOCATION_DECK, 0)


func _apply_move(e: Dictionary) -> Dictionary:
								var from: Dictionary = e["from"]
								var to: Dictionary = e["to"]
								var expected_code := int(e["code"])
								var card := _remove_at(int(from["con"]), int(from["loc"]), int(from["seq"]))
								# ROUND 68: THE ENGINE IS THE AUTHORITY ON IDENTITY, resolved BEFORE
								# anything travels. A whole-batch apply re-sequences the zones under
								# a later event's frozen from-seq (the second deck-bottom return of a
								# pair re-sequences the hand under the first), so the blind slot
								# removal could grab an INNOCENT card; the old code then overwrote
								# the innocent's code and let IT travel - the engine-named card
								# stayed in the zone (the "returned card reappears in hand and
								# stays" class). On a mismatch the RIGHT object is resolved BY
								# CODE inside the same zone (nearest to the reported slot first -
								# batch drift shifts by one or two) and the innocent goes back
								# where it was; the in-place repair below stays the LAST resort.
								if card != null and expected_code != 0 and card.code != expected_code:
																card = _resolve_drifted_removal(card, int(from["con"]), int(from["loc"]),
																								int(from["seq"]), expected_code)
								if card == null:
																card = view.Card.new()
																card.owner = int(from["con"])
								elif card.code != expected_code and expected_code != 0:
																# THE ENGINE IS THE AUTHORITY on card identity: if the
																# from-slot held a different code than the message says,
																# the mirror's slot mapping drifted (e.g. a prior move
																# desynced the hand order). Repair the object in place -
																# without this the wrong card object travels on with its
																# stale code and every later pile shows the wrong card.
																view.last_identity_repair = {"slot": "from %d:%d:%d" % [int(from["con"]), int(from["loc"]), int(from["seq"])],
																																"had": card.code, "engine": expected_code}
																card.code = expected_code
								# ROUND 31 known_face: capture whether the card was PUBLIC to the
								# viewing side BEFORE the move lands it in a cover pile (DECK /
								# EXTRA) - a face-up field card returned to the deck top, a card
								# taken from the (public) grave, ... stays KNOWN to the viewer.
								# The grave is public to BOTH sides by rule.
								var was_public := card.loc == C.LOCATION_GRAVE \
																								or card.visible_to(view.local_player, view.reveal_all)
								var into_cover := int(to["loc"]) in [C.LOCATION_DECK, C.LOCATION_EXTRA, C.LOCATION_HAND]
								var card_to_overlay := (int(to["loc"]) & C.LOCATION_OVERLAY) != 0
								if card_to_overlay:
																# xyz material: hosted on the monster at (to.con, to.seq), at the
																# material index in to.pos
																var host := view.get_card(int(to["con"]), int(to["loc"]) & ~C.LOCATION_OVERLAY, int(to["seq"]))
																if host != null:
																								card.con = int(to["con"])
																								card.loc = int(to["loc"])
																								card.seq = int(to["seq"])
																								card.pos = int(to["pos"])
																								var idx := int(to["pos"])
																								while host.overlay.size() < idx:
																																host.overlay.append(null)
																								if idx < host.overlay.size():
																																host.overlay[idx] = card
																								else:
																																host.overlay.append(card)
								else:
																card.con = int(to["con"])
																card.loc = int(to["loc"])
																card.pos = int(to["pos"])
																var zone = view.zones[card.con].get(card.loc)
																if zone == null:
																								return e
																if card.loc == C.LOCATION_MZONE or card.loc == C.LOCATION_SZONE:
																								# fixed slot arrays
																								while zone.size() <= int(to["seq"]):
																																zone.append(null)
																								zone[int(to["seq"])] = card
																								card.seq = int(to["seq"])
																elif card.loc == C.LOCATION_DECK or card.loc == C.LOCATION_EXTRA:
																								# The engine's deck-list: index 0 = BOTTOM, back
																								# = TOP (the next draw pops the back - see
																								# _apply_draw). A MOVE into the deck reports the
																								# card's FINAL list index in the `to` block
																								# (field.cpp add_card + get_info_location):
																								#   seq 0  -> put on the BOTTOM (insert at front)
																								#   seq >= size-1 -> put on the TOP (append)
																								# Anything else cannot be a fresh insert's result;
																								# insert at the reported index to stay faithful.
																								var seq_d := int(to["seq"])
																								if seq_d <= 0:
																																zone.push_front(card)
																																card.seq = 0
																								elif seq_d >= zone.size():
																																card.seq = zone.size()
																																zone.append(card)
																								else:
																																zone.insert(seq_d, card)
																																card.seq = seq_d
																								_resequence(card.con, card.loc)
																else:
																								var seq := int(to["seq"])
																								if seq >= zone.size():
																																card.seq = zone.size()
																																zone.append(card)
																								else:
																																zone.insert(seq, card)
																								_resequence(card.con, card.loc)
																								# ROUND 57: the ENGINE's seq is the mirror's faithful
																								# array index, but it can name a MID-HAND slot for a
																								# move INTO the hand - the VIEW's row order keys on
																								# the ARRIVAL RANK instead, so the newest card lands
																								# at the row's MOST RIGHT slot whatever index the
																								# engine reported (the hand->hand reorders and
																								# MSG_SHUFFLE_HAND re-solve the ranks themselves)
																								if card.loc == C.LOCATION_HAND:
																																view.note_hand_arrival(card.con, card)
								# a card that changed zone loses its stale live values
								card.live.clear()
								# ROUND 47: identity tag for the MOVE - the scene's pending-hand
								# tracking keys on the object, never on a slot lookup that can
								# drift while later events of the same batch land (see _apply_draw).
								if (int(to["loc"]) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
																e["_card"] = card
								# ROUND 67: THE GENERAL MOVE IDENTITY TAG - every move carries
								# the EXACT Card object it transported, applied at the moment
								# the mirror still matched this event's stream position. The
								# playback (board_sync.animate_move / sync_from_events) used to
								# re-resolve identity BY SLOT at play time; a whole-batch state
								# apply shuffles slot indices underneath (a second deck-bottom
								# return re-sequences the first card to seq 1, a fixed-slot
								# insert shifts the row), so a queued event could then name the
								# WRONG card: the wrong view flew out, the real card's view sat
								# in the hand until the drain teleported it (the "returned card
								# stays in hand" + "first card flies, the rest disappear at
								# once" report class). The tag pins the playback to the right
								# object whatever the state does afterwards.
								e["_moved_card"] = card
								# ROUND 57: the DEPARTURE identity tag - the scene's departing-hand
								# tracking keys on the object exactly like the arrival tag, so a
								# GROUP of hand-leaving moves in one batch re-solves the row ONCE
								# (see the sequence controller's presentation projection)
								if (int(from["loc"]) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND \
																and (int(to["loc"]) & ~C.LOCATION_OVERLAY) != C.LOCATION_HAND:
																e["_depart_card"] = card
								# ROUND 31 known_face: entering a cover pile - keep the identity
								# ONLY when the card was PUBLIC to both sides before the move
								# (a face-up card returned to the deck / extra top, a card taken
								# from the public grave); everything else hides (drawn to the
								# hidden hand, set from the hand, shuffled ...).
								# ROUND 32: the owner's own-extra-deck knowledge is NOT a card
								# flag - it is the viewer's perspective rule (the seed-time
								# marking showed A's extra faces to both sides and never showed
								# B its own - duel_scene._open_pile_viewer keys on the current
								# perspective instead).
								card.known_face = false
								if into_cover:
																if was_public:
																								card.known_face = true
								# remember WHY the card was sent - the grave / banished popup shows
								# the decoded reason (destroyed by battle / effect, sent, tributed ...)
								# and WHO / WHAT sent it (the cause card: the chain's triggering
								# card for effect moves, the attacker for battle, the summoned
								# card for tributes / materials - see _assign_cause)
								if int(to["loc"]) == C.LOCATION_GRAVE or int(to["loc"]) == C.LOCATION_REMOVED:
																card.move_reason = int(e.get("reason", 0))
																_assign_cause(card)
								# REBUILD (L1): the move's instructions - the EXACT transported
								# object leaves the source list and enters the destination list
								# (raw loc bits kept: an overlay bit marks the xyz-material case).
								var _plog = view.presentation_log
								_plog.emit(e, _plog.OP_REMOVE, [card], int(from["con"]),
									int(from["loc"]), int(from["seq"]), int(to["loc"]), int(to["seq"]))
								_plog.emit(e, _plog.OP_INSERT, [card], card.con,
									int(from["loc"]), int(from["seq"]), int(to["loc"]), int(to["seq"]))
								return e


## Chooses the CAUSE CARD for a card that just landed in the grave /
## banished pile from the live cause context:
##   - battle destroys name the attacker of the current battle
##   - effect moves name the live chain's triggering card
##   - COST moves: the core pays an ACTIVATION cost AFTER the consumer's
##     MSG_CHAINING (processor.cpp AddChain: step 2 writes the CHAINING,
##     step 6 runs ExecuteCost - verified against the real core), so a
##     cost move while a chain is LIVE names that chain's card; only a
##     cost paid with NO live chain (a summon-procedure cost, a
##     pre-activation EFFECT_ACTIVATE_COST) defers to the consuming
##     CHAINING / SUMMONING that follows (ROUND 32: the old unconditional
##     deferral blamed the NEXT chain's card or a LATER summon - the
##     Trade-In discard badge naming a continuous spell / the Golem
##     summoned afterwards)
##   - tributes / materials WAIT for the summon event that consumes them
##     (MSG_MOVE arrives before MSG_SUMMONING / MSG_SPSUMMONING - the
##     cause is backfilled when that event lands)
##   - rule moves (hand limit ...) carry no cause card
func _assign_cause(card: DuelState.Card) -> void:
								card.cause_code = 0
								var reason := card.move_reason
								if (reason & C.REASON_BATTLE) != 0 and view._cause_battle_code != 0:
																card.cause_code = view._cause_battle_code
								elif (reason & C.REASON_EFFECT) != 0 and view._cause_chain_code != 0:
																card.cause_code = view._cause_chain_code
								if (reason & (C.REASON_RELEASE | C.REASON_SUMMON | C.REASON_MATERIAL
																								| C.REASON_FUSION | C.REASON_SYNCHRO | C.REASON_XYZ
																								| C.REASON_RITUAL | C.REASON_LINK)) != 0:
																# the summon / special summon that USES this card follows
																# within the same event batch - defer to it
																view._cause_pending.append({"card": card})
								elif (reason & C.REASON_COST) != 0 and (reason & C.REASON_EFFECT) == 0 \
																								and (reason & C.REASON_BATTLE) == 0:
																if view._cause_chain_code != 0:
																								# ROUND 32: the activation cost's consumer is the
																								# LIVE chain's card (the engine writes its
																								# MSG_CHAINING first, pays the cost after) - the
																								# engine's own order, straight from processor.cpp
																								card.cause_code = view._cause_chain_code
																else:
																								# no live chain: a procedure cost - the consuming
																								# summon / pre-activation cost follows later
																								view._cause_pending.append({"card": card})


## The summon that consumed the pending tributes / materials landed:
## they were sent FOR this card.
func _resolve_pending_causes(summoned_code: int) -> void:
								if view._cause_pending.is_empty() or summoned_code == 0:
																view._cause_pending.clear()
																return
								for entry in view._cause_pending:
																var card: DuelState.Card = entry["card"]
																if card != null:
																								card.cause_code = summoned_code
								view._cause_pending.clear()


func _apply_swap(e: Dictionary) -> void:
								var c1 := view.get_card(int(e["card1"]["con"]), int(e["card1"]["loc"]), int(e["card1"]["seq"]))
								var c2 := view.get_card(int(e["card2"]["con"]), int(e["card2"]["loc"]), int(e["card2"]["seq"]))
								if c1 == null or c2 == null:
																return
								var zone1 = view.zones[c1.con][c1.loc]
								var zone2 = view.zones[c2.con][c2.loc]
								if c1.loc == C.LOCATION_MZONE or c1.loc == C.LOCATION_SZONE:
																zone1[c1.seq] = c2
								else:
																zone1[c1.seq] = c2
								if c2.loc == C.LOCATION_MZONE or c2.loc == C.LOCATION_SZONE:
																zone2[c2.seq] = c1
								else:
																zone2[c2.seq] = c1
								var old_con := c1.con
								var old_loc := c1.loc
								var old_seq := c1.seq
								c1.con = c2.con
								c1.loc = c2.loc
								c1.seq = c2.seq
								c2.con = old_con
								c2.loc = old_loc
								c2.seq = old_seq
								# ROUND 65: the swapped identities tag onto the event - the
								# sequence controller's presentation projection keys on the
								# objects (never on a slot lookup that can drift later)
								e["_card1"] = c1
								e["_card2"] = c2
								# REBUILD (L1): the swap's instructions - each object leaves its
								# old list and enters its new one (the fold tracks the hand
								# membership change on BOTH sides of the exchange).
								var _plog3 = view.presentation_log
								_plog3.emit(e, _plog3.OP_REMOVE, [c1], old_con, old_loc, old_seq,
									c1.loc, c1.seq)
								_plog3.emit(e, _plog3.OP_INSERT, [c1], c1.con, old_loc, old_seq,
									c1.loc, c1.seq)
								_plog3.emit(e, _plog3.OP_REMOVE, [c2], c1.con, c1.loc, c1.seq,
									c2.loc, c2.seq)
								_plog3.emit(e, _plog3.OP_INSERT, [c2], c2.con, c1.loc, c1.seq,
									c2.loc, c2.seq)


## ROUND 68: the DRIFTED-REMOVAL RESOLVER - the from-slot held a
## different code than the engine's message names (a same-batch
## predecessor re-sequenced the zone under this event's frozen
## from-seq). Put the innocent occupant back at its slot, find the
## engine-named code in the SAME zone scanning OUTWARD from the
## reported slot (a shift moves neighbours by one or two; duplicates
## of the code are interchangeable), and remove THAT object instead.
## Returns null when the zone holds no card of the named code (the
## caller falls back to the in-place repair).
func _resolve_drifted_removal(removed: DuelState.Card, con: int, loc: int,
								seq: int, want_code: int) -> DuelState.Card:
								var zone = view.zones[con].get(loc)
								if zone == null or removed == null:
																return null
								# restore the innocent first - the zone is exactly as it was
								# before the blind removal, so the right card's own index is
								# stable during the scan
								if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
																if seq < 0 or seq >= zone.size():
																								return null
																zone[seq] = removed
								else:
																zone.insert(mini(seq, zone.size()), removed)
								_resequence(con, loc)
								var n: int = zone.size()
								for dist in n:
																for j in [seq + dist, seq - dist]:
																								if j < 0 or j >= n:
																																continue
																								if dist == 0 and j != seq:
																																continue
																								var cand = zone[j]
																								if cand != null and cand.code == want_code:
																																return _remove_at(con, loc, j)
								# the named code is nowhere in the zone: the innocent STAYS
								# restored in the zone and the caller's null path builds the
								# traveling card fresh (the old in-place repair stays the
								# last resort for the caller)
								return null


func _remove_at(con: int, loc: int, seq: int) -> DuelState.Card:
								var zone = view.zones[con].get(loc)
								if zone == null:
																return null
								if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
																if seq < 0 or seq >= zone.size():
																								return null
																var card := zone[seq] as DuelState.Card
																zone[seq] = null
																return card
								if seq < 0 or seq >= zone.size():
																return null
								var card2 := zone[seq] as DuelState.Card
								zone.remove_at(seq)
								_resequence(con, loc)
								return card2


## Rebuilds one player's deck mirror from the ENGINE's true order (the
## front-to-back code list a query returned; back = top = next draw).
## Card OBJECTS are preserved wherever a code matches an existing
## mirror card, so the 3D views and animations survive the resync.
func rebuild_deck_from_codes(p: int, codes: Array) -> void:
								var pool: Array = (view.zones[p][C.LOCATION_DECK] as Array).duplicate()
								var rebuilt: Array[DuelState.Card] = []
								for code in codes:
																var found: DuelState.Card = null
																for i in pool.size():
																								var cand: DuelState.Card = pool[i] as DuelState.Card
																								if cand != null and cand.code == int(code):
																																found = cand
																																pool[i] = null
																																break
																if found == null:
																								found = view.Card.new()
																								found.code = int(code)
																								found.owner = p
																								found.con = p
																								found.loc = C.LOCATION_DECK
																								found.pos = C.POS_FACEDOWN_ATTACK
																found.con = p
																found.loc = C.LOCATION_DECK
																found.seq = rebuilt.size()
																rebuilt.append(found)
								view.zones[p][C.LOCATION_DECK] = rebuilt


func _resequence(con: int, loc: int) -> void:
								var zone = view.zones[con][loc]
								for i in zone.size():
																if zone[i] != null:
																								(zone[i] as DuelState.Card).seq = i


## MIRROR SELF-HEAL (round 28): rebuilds ANY zone from the engine's
## authoritative code list so a drifted mirror never poisons card
## identities (wrong object at a slot = wrong actions, wrong pile
## thumbnails). List zones reorder their existing Card objects by code
## (identical cards are interchangeable); fixed-slot zones (MZONE /
## SZONE) get per-slot code corrections from the slot-indexed decode.
## `infos` is DuelState.decode_location output: [{code:...} or null per
## slot]. Placeholder code-0 cards never desync (they match anything),
## so this only ever runs on a REAL mismatch.
func resync_zone_from_engine(p: int, loc: int, infos: Array) -> void:
								var zone: Array = view.zones[p][loc]
								if loc == C.LOCATION_MZONE or loc == C.LOCATION_SZONE:
																while zone.size() < infos.size():
																								zone.append(null)
																for i in infos.size():
																								var info = infos[i]
																								if info == null:
																																if zone[i] != null:
																																								zone[i] = null
																																continue
																								var card := zone[i] as DuelState.Card
																								if card == null:
																																card = view.Card.new()
																																card.owner = p
																																card.con = p
																																card.loc = loc
																																card.seq = i
																																zone[i] = card
																								if info.has("code"):
																																card.code = int(info["code"])
								else:
																# compact list zone: reorder by code, keep objects
																var codes: Array = []
																for info in infos:
																								codes.append(int(info.get("code", 0)) if info != null else 0)
																_reorder_from_codes(p, loc, codes)


func _reorder_from_codes(p: int, loc: int, codes: Array) -> void:
								var zone := view.zones[p][loc] as Array
								var pool := zone.duplicate()
								var rebuilt: Array = []
								for code in codes:
																var found := false
																for i in pool.size():
																								if pool[i] != null and (pool[i] as DuelState.Card).code == int(code):
																																rebuilt.append(pool[i])
																																pool[i] = null
																																found = true
																																break
																if not found:
																								# unknown card object (shouldn't happen) - synthesize
																								var card := view.Card.new()
																								card.code = int(code)
																								card.owner = p
																								card.con = p
																								card.loc = loc
																								rebuilt.append(card)
								# keep any leftovers (codes list should cover everything)
								for leftover in pool:
																if leftover != null:
																								rebuilt.append(leftover)
								view.zones[p][loc] = rebuilt
								_resequence(p, loc)
								# ROUND 57: a hand REORDER (MSG_SHUFFLE_HAND) - the visual order
								# follows the engine's new array order: fresh ranks left-to-right
								if loc == C.LOCATION_HAND:
																view.reorder_hand_ranks(p)
