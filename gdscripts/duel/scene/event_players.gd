# scene/event_players.gd
# Event-player module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. Plays one parsed engine event
# (view animations, banners, reveals, videos), holds the per-event
# pacing and drains the timeline into prompts / results.
class_name SceneEventPlayers
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

## ROUND 57: THE GATED PLAYBACK WRAPPER - one event plays FULLY (its
## own internal waits included - the resolve-move gate that holds a
## spell/trap's grave flight until the effect animation finished)
## before the timeline pops the next one. The wrapper raises the
## scene's _event_playing flag for the whole run; the _process pulse
## never starts a new event while it is up. The pacing hold is
## recomputed AFTER the event completes: a suspended event (a gate
## that awaited seconds) already burned its pre-gate hold, so without
## the recompute the next event would pop the very frame the gate
## opened and cut the just-started flight mid-air.
## ROUND 59: "fully" now means the ANIMATIONS TOO - after the event's
## own coroutine the wrapper AWAITS every in-flight card tween of the
## event's tween-animated GROUP (deals, arcs, pose transitions, the
## hand's ONE settle wave itself) before the flag drops. An ordered
## series of events, each fully resolved - animation included - before
## the next one starts: no parallel overlap, no tween cancellations
## between events, no result visible ahead of its own animation (the
## "racing events" report).
func play_event_gated(e: Dictionary) -> void:
				view._event_playing = true
				await _play_event(e)
				await _await_playback_flights()
				view._event_playing = false
				view._event_hold = maxf(view._event_hold, _event_delay(e))


## ROUND 59: waits out the playback's in-flight card animations - every
## move/deal/pose tween the event launched, plus any settle wave its
## flight-group completions started while we waited. ROUND 64: a hand
## arrival's REVEAL rides the arrival's OWN flight tween now (the folded
## rotation slerp - the turnover completes before the card reaches the
## hand container's edge), so waiting for the flight IS waiting for the
## reveal: an arrival event is only done when its add -> turn -> land
## sequence fully played and the next event can never cut a reveal
## mid-flip. The timeline can never pop the next
## event into a running one. Instant playback (speed factor 0) and
## fast-forward replays skip the wait by design (everything plays
## back-to-back); a wedged flight cannot hang the timeline - the
## view's stuck-flight watchdog (4 s) snaps it and this wait is
## bounded at 5 s regardless.
func _await_playback_flights() -> void:
				if view.view == null or not is_instance_valid(view.view):
								return
				if not view._replay_mode and view._anim_speed_factor() <= 0.01:
								return
				if view._replay_mode and view._replay_speed > 1.0:
								return
				var waited := 0.0
				while waited < 5.0:
								if not is_instance_valid(view) or view.view == null \
												or not is_instance_valid(view.view):
												return
								if not view.view.any_card_flight_alive():
												return
								await view.get_tree().process_frame
								waited += view.get_process_delta_time()


## Plays one parsed engine event: view animations, banners, reveals.
func _play_event(e: Dictionary) -> void:
				if view.view == null or view.driver == null:
								return
				# ROUND 46: this event PRESENTS the cards it moves into the hand -
				# they leave the pending set right now (animate_draw / animate_move
				# own them from here on)
				view.timeline._untrack_pending_hand_event(e)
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
												view.view.animate_draw(e)
												AudioManager.play_duel("draw")
								C.MSG_MOVE:
												# ROUND 53: a resolve move (a spell/trap leaving the
												# field for the grave / banished pile right after a
												# chain resolved) waits for the effect's animation
												# to finish FIRST - never "immediately"
												_play_move_event(e)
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
												view.view.play_shuffle_wiggle(int(e["player"]))
												AudioManager.play_duel("shuffle")
												if int(e["player"]) == view.driver.local_player:
																view.hud_mod._on_status_text("Your deck was shuffled")
								C.MSG_HINT:
												_play_hint(e)
								C.MSG_SHUFFLE_HAND:
												# ROUND 47: a hand shuffle RESORTS smoothly - the state
												# already holds the engine's new order (the ocgapi
												# shuffle case); every card GLIDES to its new slot with a
												# small stagger + arc instead of the old whole-board
												# re-sync that snapped all cards at once
												view.view.resort_hand(int(e["player"]))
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
								# scripted: no player input - confirm after a beat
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
func _play_move_event(e: Dictionary) -> void:
				var wait := _resolve_move_wait(e)
				if wait > 0.0:
								await _await_move_gate(wait)
				view.view.animate_move(e)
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
								return view.anim_view.remaining_time() + 0.05
				# ROUND 55: the effect echo is over (or never played) - the
				# beat still separates the resolve from the leave
				if (int(e.get("reason", 0)) & C.REASON_EFFECT) != 0:
								return RESOLVE_BEAT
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
				var waited := 0.0
				while waited < 2.0:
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
func _event_delay(e: Dictionary) -> float:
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
								C.MSG_SHUFFLE_DECK: base = 0.35
								C.MSG_SHUFFLE_HAND:
												# ROUND 51/52: the 3-phase privacy resort - the
												# gather (0.26 + a 0.02 stagger per card), the
												# stacked beat (0.12), the deal-out (0.30 + a
												# 0.045 stagger per card). The hold covers the
												# whole sequence or the next event cuts the
												# resort mid-deal.
												var sh_n := 0
												if view.driver != null and view.driver.state != null:
																sh_n = (view.driver.state.zones[int(e["player"])][C.LOCATION_HAND] as Array).size()
												base = 0.26 + 0.02 * maxi(sh_n - 1, 0) + 0.12 \
																+ 0.30 + 0.045 * maxi(sh_n - 1, 0) + 0.15
								C.MSG_CONFIRM_CARDS:
												# ROUND 51: the reveal flip (0.45) plays before anything else;
												# the notice itself holds the timeline until the OK
												base = 0.5
								C.MSG_DAMAGE, C.MSG_RECOVER, C.MSG_PAY_LPCOST, C.MSG_LPUPDATE: base = 0.2
								_: base = 0.04
				if view._replay_mode:
								return base / view._replay_speed + anim_wait
				# ROUND 41: the duel settings' playback speed (Instant = 0: every
				# event plays back-to-back with no holds)
				return base * view._anim_speed_factor() + anim_wait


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
				if after <= 0.01 or (not view._replay_mode and view._anim_speed_factor() <= 0.01):
								view.anim_view.play_summon(code)
								return
				var tw := view.create_tween()
				tw.tween_interval(after + 0.05)
				tw.tween_callback(func() -> void:
								if is_instance_valid(view) and view.anim_view != null \
												and is_instance_valid(view.anim_view) and view._anim_view_on():
												view.anim_view.play_summon(code)
				)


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
