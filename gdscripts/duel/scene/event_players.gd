# scene/event_players.gd
# Event-player module of the Duel scene (DuelScene). Plays ONE parsed
# engine event (view animations, banners, reveals, videos) - the
# ANIMATING stage (4) of the event lifecycle. ROUND 65: the DUEL
# SEQUENCE CONTROLLER (sequence/duel_sequence_controller.gd) is the ONE
# authority that advances ordered events now - it runs the state
# application BEFORE this dispatcher (stage 3) and AWAITS the event's
# whole animation group after it (stage 5, the completion barrier);
# the pacing hold and the drain (prompts / results) stay here.
class_name SceneEventPlayers
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
								view = v



## Plays one parsed engine event: view animations, banners, reveals.
## STAGE 4 of the event lifecycle - called by the sequence controller
## AFTER the event's presentation state application (stage 3) and
## awaited BY it before the completion barrier (stage 5) opens.
func _play_event(e: Dictionary) -> void:
								if view.view == null or view.driver == null:
																return
								match int(e["id"]):
																C.MSG_NEW_TURN:
																								var p := int(e["player"])
																								AudioManager.play_duel("turn")
																								if view.duel_mode == C.MODE_SELF:
																																view.view.set_perspective(p)
																																view.banners.show_turn("%s'S TURN" % view._side_name(p).to_upper())
																								elif p == view.driver.local_player:
																																view.banners.show_turn("YOUR TURN")
																								else:
																																view.banners.show_turn("%s'S TURN" % view.opponent_nickname.to_upper())
																								# ROUND 41: the console re-tints on the turn change
																								# (red while the opponent holds the turn)
																								view.hud_mod._refresh_hud_static()
																								view.hud_mod._update_phase_bar()
																C.MSG_NEW_PHASE:
																								view.banners.show_phase(C.PHASE_NAMES.get(int(e["phase"]), "..."))
																								AudioManager.play_duel("phase")
																								view.hud_mod._refresh_hud_static()
																								view.hud_mod._update_phase_bar()
																C.MSG_DRAW:
																								# REBUILD (A1): the draw plays through the INSERT-FLIGHT
																								# primitive dispatch (the mapping table's single source)
																								_play_draw_event(e)
																C.MSG_MOVE:
																								# ROUND 53: a resolve move (a spell/trap leaving the
																								# field for the grave / banished pile right after a
																								# chain resolved) waits for the effect's animation
																								# to finish FIRST - never "immediately"
																								# ROUND 67: AWAITED - the resolve-move gate is part of THIS
																								# event's own lifecycle (the doc's design); the old fire-and-forget
																								# call detached the gate: the barrier saw no flight while the beat
																								# still ran, the next event popped at the beat's end and the two
																								# moves' arcs STARTED TOGETHER (the "at once" report)
																								await _play_move_event(e)
																C.MSG_POS_CHANGE, C.MSG_SET:
																								view.view.refresh_card(int(e["con"]), int(e["loc"]), int(e["seq"]))
																								AudioManager.play_duel("flip")
																								# ROUND 44: the card being placed / set is the
																								# acting card (its thumbnail rides the prompts that
																								# follow - position / zone selection)
																								view._action_card_code = int(e.get("code", view._action_card_code))
																C.MSG_SUMMONING:
																								# ROUND 56: the board transition runs FIRST - the card
																								# flies out of the hand onto its field slot / turns into
																								# its new pose, and only when that animation FINISHED
																								# (and the state reads resolved) does the embedded
																								# summon animation start ("an effect or event resolved
																								# first and its animation finished before going to the
																								# next one and before going to play the next animation").
																								var st := view.view.refresh_card(int(e["con"]), int(e["loc"]), int(e["seq"]))
																								view._action_card_code = int(e["code"])
																								_play_summon_anim(int(e["code"]), st)
																								_play_video(int(e["code"]), &"summon")
																C.MSG_SPSUMMONING:
																								# ROUND 56: the board transition runs FIRST - the card
																								# flies out of the hand onto its field slot / turns into
																								# its new pose, and only when that animation FINISHED
																								# (and the state reads resolved) does the embedded
																								# summon animation start ("an effect or event resolved
																								# first and its animation finished before going to the
																								# next one and before going to play the next animation").
																								var st2 := view.view.refresh_card(int(e["con"]), int(e["loc"]), int(e["seq"]))
																								view._action_card_code = int(e["code"])
																								_play_summon_anim(int(e["code"]), st2)
																								_play_video(int(e["code"]), &"summon")
																C.MSG_FLIPSUMMONING:
																								# ROUND 56: the board transition runs FIRST - the card
																								# flies out of the hand onto its field slot / turns into
																								# its new pose, and only when that animation FINISHED
																								# (and the state reads resolved) does the embedded
																								# summon animation start ("an effect or event resolved
																								# first and its animation finished before going to the
																								# next one and before going to play the next animation").
																								var st3 := view.view.refresh_card(int(e["con"]), int(e["loc"]), int(e["seq"]))
																								view._action_card_code = int(e["code"])
																								_play_summon_anim(int(e["code"]), st3)
																								_play_video(int(e["code"]), &"summon")
																C.MSG_CHAINING:
																								# ROUND 38: the activation plays in the EMBEDDED
																								# animation view (shockwave echo, no physical mesh
																								# movement on the board) + the chain badge
																								# ROUND 41: the chain overlay only marks chains of
																								# TWO OR MORE links (a single activation is the
																								# anim view's business alone)
																								view._action_card_code = int(e.get("code", view._action_card_code))
																								if view._anim_view_on():
																																view.anim_view.play_activate(int(e["code"]))
																								if view.driver.state.chain.size() >= 2:
																																view.view.show_chain_badge(e["handler"], view.driver.state.chain.size())
																C.MSG_CHAINED:
																								view.view.settle_chain_link(int(e["chain_count"]))
																C.MSG_CHAIN_SOLVED:
																								view.view.remove_chain_badge(view.driver.state.chain.size() + 1)
																C.MSG_CHAIN_END:
																								view.view.clear_chain_badges()
																C.MSG_CHAIN_NEGATED:
																								if not view.driver.state.chain.is_empty():
																																AudioManager.play_anim("negate")
																																var link: Dictionary = view.driver.state.chain[mini(int(e["chain_count"]) - 1, view.driver.state.chain.size() - 1)]
																																view.view.play_vfx(&"negate", _view_at_loc(link["handler"]))
																C.MSG_ATTACK:
																								view.view.play_attack(e["attacker"], e["target"])
																								AudioManager.play_anim("attack")
																								var atk_card := view.driver.state.get_card(int(e["attacker"]["con"]), int(e["attacker"]["loc"]), int(e["attacker"]["seq"]))
																								if atk_card != null:
																																_play_video(atk_card.code, &"attack")
																C.MSG_BATTLE:
																								view.view.play_battle_result(int(e["bd"]), int(e["bd2"]), e["attacker"], e["target"])
																								AudioManager.play_anim("battle")
																C.MSG_DAMAGE:
																								view.hud_mod._note_lp_change(int(e["player"]), -int(e["amount"]), "damage")
																								AudioManager.play_duel("lp")
																								view.hud_mod._animate_lp()
																C.MSG_RECOVER:
																								view.hud_mod._note_lp_change(int(e["player"]), int(e["amount"]), "recovery")
																								AudioManager.play_duel("lp")
																								view.hud_mod._animate_lp()
																C.MSG_PAY_LPCOST:
																								view.hud_mod._note_lp_change(int(e["player"]), -int(e["amount"]), "cost")
																								view.hud_mod._animate_lp()
																C.MSG_LPUPDATE:
																								# the state already applied the event - the last
																								# RENDERED value (_lp_shown) is the pre-change LP
																								view.hud_mod._note_lp_change(int(e["player"]),
																																								int(e["lp"]) - int(view._lp_shown[int(e["player"])]),
																																								"set")
																								view.hud_mod._animate_lp()
																C.MSG_SHUFFLE_DECK:
																								# REBUILD (A1): the deck shuffle plays through the PILE-SHUFFLE
																								# primitive dispatch (shortened when a draw follows in the
																								# same cluster - Q4)
																								_play_shuffle_deck_event(e, false)
																C.MSG_HINT:
																								_play_hint(e)
																C.MSG_SHUFFLE_HAND:
																								# REBUILD (Q5, DECIDED): the LOCAL side's hand is already
																								# face-up to the viewer - a full gather+deal resort of it
																								# reads as the SPURIOUS client shuffle (D4); it plays the
																								# LIGHT REORDER GLIDE instead (following the engine's exact
																								# permutation - it never invents an order). The OPPONENT
																								# side keeps the full privacy choreography (SH4).
																								var sh_p := int(e["player"])
																								if DuelAnimPrimitives.hand_shuffle_uses_glide(sh_p,
																														view.driver.local_player, view.driver.state.reveal_all):
																														view.view.glide_hand_reorder(sh_p)
																								else:
																														view.view.resort_hand(sh_p)
																								AudioManager.play_duel("shuffle")
																C.MSG_CONFIRM_CARDS:
																								# ROUND 48: a REVEAL - hand cards flip FACE-UP toward
																								# the viewer, a notice popup waits for the OK, then the
																								# flip reverses and the cards return to their original
																								# visibility (the owner's spec). Non-hand confirms get
																								# a status line only.
																								_play_confirm_cards(e)
																C.MSG_SHUFFLE_EXTRA, C.MSG_SWAP_GRAVE_DECK, \
																C.MSG_TAG_SWAP, C.MSG_REMOVE_CARDS:
																								view.view.sync_from_events([e])
																								AudioManager.play_duel("shuffle")
																								if int(e["id"]) == C.MSG_TAG_SWAP:
																																view._on_tag_swap(int(e["player"]))
																_:
																								pass


## ROUND 48: one MSG_CONFIRM_CARDS event. Hand cards whose faces are
## HIDDEN to the current viewer flip face-up with a smooth rotation
## (their art is blocking-loaded first - the forced texture rule), a
## centered notice popup waits for the player's OK (the timeline HOLDS),
## then the flip animation inverts and every card returns to its
## original visibility. Cards already face-up to the viewer (own hand)
## need no animation - the reveal is a status line.
## In REPLAY mode the notice auto-confirms after a beat (no input).
func _play_confirm_cards(e: Dictionary) -> void:
								if view.view == null or not is_instance_valid(view.view) or view.driver == null or view.driver.state == null:
																return
								var cards: Array = e.get("cards", [])
								if cards.is_empty():
																return
								# ROUND 51: the apply-time IDENTITY list (event_apply tags the
								# exact Card objects while the state still matches this event's
								# stream position) - the reveal can never name the wrong card.
								var tagged: Array = e.get("_cards", [])
								# the HAND cards among the confirmed ones (all one side)
								var side := -1
								for ref in cards:
																var con := int(ref.get("con", -1))
																var loc := int(ref.get("loc", 0)) & ~C.LOCATION_OVERLAY
																if loc == C.LOCATION_HAND:
																								side = con
								if side < 0:
																# a non-hand reveal (set cards / piles): say it, move on
																var whose := view._side_name(int((cards[0] as Dictionary).get("con", 0)))
																view.hud_mod._on_status_text("%s reveals %d card(s)" % [whose, cards.size()])
																return
								# ROUND 51: the reveal plays for BOTH sides - the own side's
								# reveal (its hand already face-up to the viewer) turns its faces
								# to the OTHER player: the 180-degree flip ANIMATION is seen by
								# both players whichever side reveals ("should be seen by both
								# players, not just the other player"). The opponent's reveal
								# turns its faces toward the viewer as before.
								var whose_hand := view._side_name(side)
								view._reveal_hold = true
								view._reveal_side = side
								var dur := view.view.reveal_hand_cards(side, cards, tagged)
								# how many of the confirmed refs are hand cards of that side
								var reveal_n := 0
								for ref in cards:
																if int((ref as Dictionary).get("loc", 0)) & ~C.LOCATION_OVERLAY == C.LOCATION_HAND \
																								and int((ref as Dictionary).get("con", -1)) == side:
																								reveal_n += 1
								var hand_total: int = (view.driver.state.zones[side][C.LOCATION_HAND] as Array).size()
								var reveal_title := "%s's hand is revealed" % whose_hand
								if reveal_n < hand_total:
																reveal_title = "%s reveals %d card(s)" % [whose_hand, reveal_n]
								view.popup.show_notice(
																reveal_title,
																"Take a look - OK flips the cards back",
																"OK")
								view.popup.set_message_type(view.prompts._popup_type_name(C.MSG_CONFIRM_CARDS))
								AudioManager.play_duel("flip")
								if view._replay_mode:
																# scripted: no player input - confirm after a beat.
																# ROUND 66: a MANAGED delay (channel timers) - the sequence
																# barrier sees it, and the skip pass confirms instantly
																# instead of losing the reveal's OK to an uncancellable
																# SceneTreeTimer.
																var rdir: DuelTweenDirector = view.view.anim if view.view != null \
																								and is_instance_valid(view.view) \
																								and view.view.anim != null and is_instance_valid(view.view.anim) else null
																if rdir != null:
																								rdir.delay(0.6 + dur + 1.2, DuelTweenDirector.CH_TIMERS,
																																_on_reveal_notice_confirmed)
																else:
																								var tw := view.get_tree().create_timer(0.6 + dur + 1.2)
																								tw.timeout.connect(_on_reveal_notice_confirmed)
								view._event_hold = maxf(view._event_hold, dur + 0.05)


## ROUND 48: the reveal notice's OK - flip the cards back (the inverting
## animation), hold the timeline for the flip, then resume the playback.
func _on_reveal_notice_confirmed() -> void:
								if not view._reveal_hold:
																return
								view._reveal_hold = false
								if view.view == null or not is_instance_valid(view.view):
																return
								var dur := view.view.unreveal_hand_cards(view._reveal_side)
								view._reveal_side = -1
								AudioManager.play_duel("flip")
								if view.popup != null and is_instance_valid(view.popup) and view.popup.is_open():
																view.popup._close()
								view._event_hold = maxf(view._event_hold, dur + 0.2)


## ROUND 53: the MSG_MOVE playback. A card leaving the FIELD for the
## grave / banished pile right after a chain resolves is the RESOLVE
## move ("Pot of Greed" drawing out, a normal spell finishing, a trap
## going to the grave) - the card must move ONLY AFTER the effect's
## animation (the embedded anim view's activation / summon echo)
## finished, not immediately while the echo is still on screen (the
## owner: "should be spell/trap move from field or whereever its place
## to whereever (mostly like sending to grave after resolve) only
## after effect and animation resolved..not immedetly"). The wait is
## skipped at Instant playback speed (everything plays back-to-back by
## design) and at fast-forward replay speeds, and is bounded at 2 s.
func _play_move_event(e: Dictionary, gate_burned := false) -> void:
								# ROUND 67 (the MOVE BURST): a burst member's resolve gate burned
								# ONCE for the whole run before the first flight (the controller
								# awaits it); a lone move keeps its own gate as before.
								if not gate_burned:
												var wait := _resolve_move_wait(e)
												if wait > 0.0:
																await _await_move_gate(wait)
								view.view.animate_move(e)
								# ROUND 67 (the MOVE BURST): a cascade member's move sound rides the
								# director's FX delay channel - one sound per card, spaced by the
								# flight stagger (N identical sounds at once was a bang)
								var burst_delay := float(e.get("_burst_delay", 0.0))
								if burst_delay > 0.0:
												var adir: DuelTweenDirector = view.view.anim if view.view != null \
																and is_instance_valid(view.view) \
																and view.view.anim != null and is_instance_valid(view.view.anim) else null
												if adir != null:
																var move_sfx := func() -> void:
																				AudioManager.play_duel("move")
																adir.delay(burst_delay, DuelTweenDirector.CH_FX, move_sfx)
												else:
																AudioManager.play_duel("move")
								else:
												AudioManager.play_duel("move")
								if int(e["reason"]) & C.REASON_DESTROY:
																AudioManager.play_anim("destroy")
																view.view.play_vfx(&"destroy", _view_at_loc(e["from"]))
								_announce_move_reason(e)


## ROUND 55: the RESOLVE-MOVE WAIT (the owner's rule: "should be
## spell/trap move from field or whereever its place to whereever
## (mostly like sending to grave after resolve) only after effect and
## animation resolved..not immedetly"). The OLD gate only held the
## move while the embedded effect animation was STILL ON SCREEN - a
## long chain (or the animations toggle off, or the echo ended before
## the paced playback reached the MOVE) let the card leave the instant
## the move played. The wait is now TWO layers, both keyed on the
## same field->grave/banish resolve move:
##   1. the effect animation still playing: wait it out (as before);
##   2. NO animation on screen (off / already ended) and the move is
##      an EFFECT-sent card (REASON_EFFECT): hold the RESOLVE BEAT
##      (a short fixed pause) so the resolve reads as finished before
##      the card flies - never an immediate leave.
## Battle destroys (REASON_BATTLE) and cost sends (REASON_COST) keep
## their own pacing - the beat is the RESOLVE case only. Instant
## playback and fast-forward replays skip everything by design.
const RESOLVE_BEAT := 0.35


func _resolve_move_wait(e: Dictionary) -> float:
								if not _is_resolve_zone_move(e):
																return 0.0
								# Instant playback: no holds by design; a fast-forward replay
								# skips the wait too (the anim view itself never speeds up)
								if not view._replay_mode and view._anim_speed_factor() <= 0.01:
																return 0.0
								if view._replay_mode and view._replay_speed > 1.0:
																return 0.0
								if view.anim_view != null and is_instance_valid(view.anim_view) \
																and view.anim_view.is_playing():
																# R73 - P6: under BACKLOG the echo wait clamps to the cap - the
																# echo is a decorative presentation overlay (R6), not a
																# dependency: a deep queue must not starve behind several real-
																# time echoes in a row (the r71 probe's 12s dead span). The echo
																# itself now scales with the ONE speed value (P5), so the normal
																# case stays short anyway.
																var rem := view.anim_view.remaining_time() + 0.05
																if view.seq != null and is_instance_valid(view.seq) \
																				and view.seq._backlog_engaged():
																				return minf(rem, DuelSequenceController.ECHO_BACKLOG_CAP_S \
																								* view._anim_speed_factor())
																return rem
								# ROUND 55: the effect echo is over (or never played) - the
								# beat still separates the resolve from the leave. ROUND 69: the
								# beat scales with the playback speed list like every other span.
								if (int(e.get("reason", 0)) & C.REASON_EFFECT) != 0:
																return RESOLVE_BEAT * view._anim_speed_factor()
								return 0.0


## True when this MOVE is a FIELD card being sent to the grave / banish
## pile - the resolve-move family (whatever waits for the effect's
## animation applies only to these).
func _is_resolve_zone_move(e: Dictionary) -> bool:
								var from_loc := int(e.get("from", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
								var to_loc := int(e.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
								if from_loc != C.LOCATION_MZONE and from_loc != C.LOCATION_SZONE:
																return false
								if to_loc != C.LOCATION_GRAVE and to_loc != C.LOCATION_REMOVED:
																return false
								return true


## Waits out the move gate: the embedded effect animation while it is
## on screen, then the residual beat (or the whole beat when no
## animation plays) - bounded.
func _await_move_gate(min_wait: float) -> void:
								# R73 - P5: the echo-wait cap scales with the ONE speed value (the
								# echo itself is scaled now); a 0.3 s floor keeps the gate sane.
								var waited := 0.0
								var cap := maxf(2.0 * view._anim_speed_factor(), 0.3)
								while waited < cap:
																if view.anim_view == null or not is_instance_valid(view.anim_view):
																								break
																if not view.anim_view.is_playing():
																								break
																await view.get_tree().process_frame
																waited += view.get_process_delta_time()
								while waited < min_wait:
																await view.get_tree().process_frame
																waited += view.get_process_delta_time()


## A card moved to a public pile: say WHY (and by WHICH card) on the
## status line - every case gets a message (hand limit, fusion material,
## tribute, battle, cost, effect, game rules ...) straight from the
## engine's REASON bits + the tracked cause card.
func _announce_move_reason(e: Dictionary) -> void:
								var to: Dictionary = e["to"]
								var loc := int(to.get("loc", 0)) & ~C.LOCATION_OVERLAY
								if loc != C.LOCATION_GRAVE and loc != C.LOCATION_REMOVED:
																return
								var card_name := view.hud_mod._card_name(int(e.get("code", 0)))
								var pile := "graveyard" if loc == C.LOCATION_GRAVE else "banished zone"
								var whose := view._side_name(int(to.get("con", 0)))
								# the state already applied the MOVE - read the tracked cause card
								# (the chain's effect card, the battle attacker, the summoned
								# card that used tributes / materials)
								var cause_name := ""
								if view.driver != null and view.driver.state != null:
																var card = view.driver.state.get_card(int(to.get("con", 0)), loc,
																																int(to.get("seq", 0)))
																if card != null and int(card.cause_code) != 0:
																								cause_name = view.hud_mod._card_name(int(card.cause_code))
								view.hud_mod._on_status_text("%s was sent to %s's %s - %s" % [
																								card_name, whose, pile,
																								C.reason_text_full(int(e.get("reason", 0)), cause_name),
								])


## REBUILD (A1): the DRAW's primitive dispatch - the INSERT-FLIGHT into
## the hand (the deal flights + the folded turnover + the parallel row
## displacement all ride board_sync.animate_draw; the mapping table's
## single source for the scheduler's chain cluster too).
func _play_draw_event(e: Dictionary) -> void:
								view.view.animate_draw(e)
								AudioManager.play_duel("draw")

## REBUILD (A1/Q4): the DECK SHUFFLE's primitive dispatch - the
## PILE-SHUFFLE wiggle (shortened when the chain's draw follows in the
## same cluster - the shuffle is game-relevant information, and the
## state's permutation already committed at apply time: SH3).
func _play_shuffle_deck_event(e: Dictionary, shortened := false) -> void:
								var p := int(e["player"])
								view.view.play_shuffle_wiggle(p, shortened)
								AudioManager.play_duel("shuffle")
								if p == view.driver.local_player:
												view.hud_mod._on_status_text("Your deck was shuffled")

## One HINT message: SELECTMSG texts become the header of the select
## they precede; MESSAGE texts reach the status line; OPSELECTED /
## others are logged only (the engine hint stream is debug-visible in
## the F12 console).
func _play_hint(e: Dictionary) -> void:
								var htype := int(e.get("hint_type", 0))
								var value := int(e.get("value", 0))
								match htype:
																3:  # HINT_SELECTMSG - decodes through the string tables
																								var text := CardDatabase.decode_description(value)
																								if not text.is_empty():
																																view._last_select_hint = text
																2:  # HINT_MESSAGE - an engine message line
																								var msg := CardDatabase.decode_description(value)
																								if not msg.is_empty():
																																view.hud_mod._on_status_text(msg)
																_:
																								pass


## How long the timeline holds after one event (seconds) - the pacing
## of the duel flow. ROUND 38: replays divide the hold by the replay
## speed (1x / 2x / 4x).
## P1 (rev 2): the beat PARTS of one event - X = the DISPOSABLE reading
## beat (speed-scaled), Y = the DEPENDENCY wait that rides after it (the
## resolve-move's effect-animation wait runs in REAL time - the anim
## view never speeds up - so the P2 backlog catch-up may NEVER compress
## it: beats compress, dependencies do not).
func _event_delay_parts(e: Dictionary) -> Vector2:
								var base := 0.04
								# ROUND 53: the resolve-move's effect-animation wait runs in REAL
								# time (the anim view never speeds up), so it is NOT scaled by
								# the playback speed - it rides AFTER the speed factor.
								var anim_wait := 0.0
								match int(e["id"]):
																C.MSG_NEW_TURN: base = 1.0
																C.MSG_NEW_PHASE: base = 0.65
																C.MSG_DRAW:
																								# ROUND 60/64: the completion await covers the staggered
																								# deals (0.12s per card, 0.4s each), the parallel
																								# arrangement glides (0.26s, started the same instant)
																								# AND each arrival's folded turnover - the reveal
																								# rides the deal's OWN rotation slerp now (it
																								# completes before the card reaches the hand
																								# container's edge, no separate post-landing flip)
																								# - the ONE settle runs after the LAST member's
																								# flight confirms, so the hold is the pure PACING
																								# beat between the draw and the next event.
																								base = 0.12
																C.MSG_MOVE:
																								# ROUND 60/64: the completion await already covers the
																								# 0.42s flight AND the arrival's folded turnover - a
																								# hand arrival: the covered takeoff plus the
																								# in-tween reveal plus the arrangement glides; a hand
																								# departure: the flight plus the parallel gap-close
																								# glides; any other move: the arc - so the hold is
																								# the pure PACING beat (the old holds existed to
																								# cover the flight; the await now does, so "stuck in
																								# 3d at deck mesh" stays impossible while the duel
																								# stays tight).
																								var to_loc := int(e.get("to", {}).get("loc", 0)) & ~C.LOCATION_OVERLAY
																								base = 0.10
																								# ROUND 53/55: a resolve move holds FIRST while the
																								# effect animation finishes (or the RESOLVE BEAT
																								# when no animation is on screen - the move
																								# itself waited for it), then the arc plays
																								if to_loc != C.LOCATION_HAND and _is_resolve_zone_move(e):
																																anim_wait = _resolve_move_wait(e)
																C.MSG_POS_CHANGE, C.MSG_SET:
																								# ROUND 59: the completion await covers the 0.38s
																								# pose transition ("its animation finished before
																								# going to the next one") - the hold is the beat.
																								base = 0.10
																C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING: base = 0.2
																# ROUND 59: the completion await covers the board transition;
																# the _process anim gate holds the next pop while the summon
																# echo still plays - the hold is the pacing beat only.
																C.MSG_CHAINING: base = 0.2
																# ROUND 56: the attack lunge runs 0.16 + 0.08 + 0.30 - the hold
																# covers the attacker's RETURN so the next event never starts
																# while the lunge is still settling (the animation-finishes-
																# first rule)
																C.MSG_ATTACK: base = 0.62
																C.MSG_BATTLE: base = 0.4
																C.MSG_SHUFFLE_DECK:
																								# ROUND 71: the barrier covers the reseat glides
																								# (tracked flights); only the decorative wiggle
																								# rides untracked, and the draws that follow fly
																								# OUT of the pile anyway - the hold is a beat.
																								base = 0.15
																C.MSG_SHUFFLE_HAND:
																								# ROUND 71: the hold is the PURE PACING BEAT
																								# now. The round-51 formula (gather + beat +
																								# deal + staggers + tail) existed because the
																								# timeline did NOT await animations - since
																								# r65/66 the COMPLETION BARRIER waits the gather
																								# tweens AND the deal-out's own managed delay,
																								# so paying the full span AGAIN as a hold left
																								# ~0.6-1.2s of DEAD AIR after every resort (the
																								# r71 probe: the resort finished at 4.93s and
																								# the timeline idled to 6.18s on its hold -
																								# the owner's "a time gap in place of loops").
																								base = 0.10
																C.MSG_CONFIRM_CARDS:
																								# ROUND 51: the reveal flip (0.45) plays before anything else;
																								# the notice itself holds the timeline until the OK
																								base = 0.5
																C.MSG_DAMAGE, C.MSG_RECOVER, C.MSG_PAY_LPCOST, C.MSG_LPUPDATE: base = 0.2
																_: base = 0.04
								if view._replay_mode:
												return Vector2(base / view._replay_speed, anim_wait)
								# ROUND 41: the duel settings' playback speed (Instant = 0: every
								# event plays back-to-back with no holds)
								return Vector2(base * view._anim_speed_factor(), anim_wait)

## The whole post-event hold (beat + dependency wait) - kept for every
## existing caller.
func _event_delay(e: Dictionary) -> float:
								var parts := _event_delay_parts(e)
								return parts.x + parts.y

## The queue drained: catch the board up, then present whatever was
## waiting for the playback (prompt UI / duel result). ROUND 38: in
## REPLAY mode the next recorded response feeds the engine here (the
## playback pulse - the recorded responses drive the whole duel).
func _finish_timeline() -> void:
								view._timeline_active = false
								if view.view != null and is_instance_valid(view.view):
																# ROUND 45: the playback caught up with the state - hand
																# cards may get views again (any card whose event never
																# animated lands now)
																view.view.set_timeline_ahead(false)
																# ROUND 46: the queue drained - every presentation event
																# played, no hand card stays pending (safety net: a card
																# whose event never animated lands through the sync below)
																view.timeline._clear_pending_hand_cards()
																view.view.sync_from_events([])
																# ROUND 55: the drain resolves every armed arrival group -
																# a pass that was held waiting for a queued arrival whose
																# event never played (it left the hand in the state flow)
																# runs now instead of wedging the ledger
																for fp in 2:
																								# ROUND 56: the drain settle - the ledger clears and
																								# the idempotent pass nudges only a stray (a no-op on
																								# the normal path: the parallel solve placed everyone)
																								view.view.flush_arrival_group(fp)
								view.hud_mod._refresh_hud_static()
								view.hud_mod._update_phase_bar()
								if view._replay_mode:
																if view.driver != null and view.driver.running:
																								if not view._replay_paused:
																																view.driver.replay_step()
																								return
																# the replay ran to its end - the result panel takes over
								if not view._pending_result.is_empty():
																var result := view._pending_result
																view._pending_result = {}
																view.player_popup._show_result(result)
								elif not view._pending_prompt.is_empty():
																var prompt := view._pending_prompt
																view._pending_prompt = {}
																view.prompts._present_prompt(prompt)


func _on_board_tag(tag: String, _data) -> void:
								if tag in ["NEW_TURN", "NEW_PHASE"]:
																view.hud_mod._refresh_hud_static()
																view.hud_mod._update_phase_bar()
																# ROUND 54: an open board-pick BAR re-anchors over the 3D
																# phase console - a perspective swing re-projects the
																# console's strip, and the bar must follow it
																if view.popup != null and is_instance_valid(view.popup) \
																								and view.popup.visible \
																								and view.popup.mode == view.popup.Mode.MODE_PICK_STATUS:
																								view.popup.reanchor()



## ROUND 56: the SUMMON animation of the embedded view, SEQUENCED behind
## the card's board transition: a flip summon (DEF face-down -> face-up)
## plays its FLIP transition FIRST, and only when that animation FINISHED
## - and the state reads resolved - does the embedded 3D subviewport's
## summon animation start, never both at once ("should be flipping state
## transition animation finished first and state resolved before playing
## the animation of monster summon in the embedded 3d subviewport"). The
## wait rides a GODOT TWEEN (an interval on the scene node - the same
## clock every other animation tween uses); at Instant playback the
## summon starts immediately (everything plays back-to-back by design).
func _play_summon_anim(code: int, after: float) -> void:
								if not view._anim_view_on():
																return
								var start_echo := func() -> void:
																if is_instance_valid(view) and view.anim_view != null \
																								and is_instance_valid(view.anim_view) and view._anim_view_on():
																								view.anim_view.play_summon(code)
								if after <= 0.01 or (not view._replay_mode and view._anim_speed_factor() <= 0.01):
																start_echo.call()
																return
								# ROUND 66: the echo's DELAY is a MANAGED animation (channel echo):
								# the sequence barrier SEES it - the next event can never start
								# before the summon echo even BEGAN (the old untracked tween could
								# fire it into a later event's animations), and the skip pass runs
								# it instantly.
								var dir: DuelTweenDirector = view.view.anim if view.view != null \
																and is_instance_valid(view.view) \
																and view.view.anim != null and is_instance_valid(view.view.anim) else null
								if dir != null:
																dir.delay(after + 0.05, DuelTweenDirector.CH_ECHO, start_echo)
																return
								var tw := view.create_tween()
								tw.tween_interval(after + 0.05)
								tw.tween_callback(start_echo)


func _view_at(e: Dictionary) -> DuelCardView:
								return _view_at_loc(e)


func _view_at_loc(loc: Dictionary) -> DuelCardView:
								if view.view == null or view.driver == null:
																return null
								var card := view.driver.state.get_card(int(loc["con"]), int(loc["loc"]) & ~C.LOCATION_OVERLAY, int(loc["seq"]))
								if card == null:
																return null
								return view.view.view_of_card(card)


func _play_video(code: int, kind: StringName) -> void:
								if view.videos != null and view.videos.has_video(code, kind):
																view.videos.play(code, kind)
