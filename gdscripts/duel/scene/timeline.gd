# scene/timeline.gd
# Event-timeline module of the Duel scene (DuelScene) - split from
# duel_scene.gd, zero behavior change. Ingests the driver's event
# batches, tracks the pending hand cards, gates the duel start on the
# card textures, runs the turn clock / AI surrender and the _process
# playback pulse (the paced event queue).
class_name SceneTimeline
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

var view: DuelScene

func _init(v: DuelScene) -> void:
				view = v

# ============================================================
# EVENT TIMELINE (the paced playback - the duel FLOWS)
# ============================================================

## Every parsed event batch lands here (state already applied by the
## driver). The events are PLAYED BACK in order with small holds so
## the duel reads like a duel; the prompt UI waits for the drain.
func _on_events_batch(events: Array) -> void:
				view._event_queue.append_array(events.duplicate())
				# ROUND 45: the state is now AHEAD of the played-back view -
				# hand cards whose presentation event has not played yet must
				# not get views at their final slots (the draw glitch)
				if view.view != null and is_instance_valid(view.view) and not events.is_empty():
								view.view.set_timeline_ahead(true)
				# ROUND 46: track the cards the QUEUED events will present into the
				# hand (draw tails / moves to hand) so the view never pre-places
				# them at their final slots
				_track_pending_hand_events(events)
				_maybe_ai_surrender()


## ROUND 46/47: mark every card the QUEUED events will present into the
## hand as pending - the view's hand layout skips them until their event
## actually plays (no pre-placed cards, no pop-in).
## ROUND 47: IDENTITY-based. The events carry the EXACT Card objects
## (tagged by DuelState at apply time: "_cards" / "_card"), so the pending
## set can never drift off the real card. The old index math
## ("hand.size() - drawn + i") was solved at TRACK time but re-solved at
## ERASE time after later events had advanced the state again - it
## un-pended the WRONG card, a relayout pre-placed that not-yet-drawn card
## at its hand slot, and the deal then teleported it back to the deck
## (the reported "appears in hand, disappears, then the drawing anim").
func _track_pending_hand_events(events: Array) -> void:
				if view.view == null or not is_instance_valid(view.view) or view.driver == null or view.driver.state == null:
								return
				var changed := false
				var dep_changed := false
				for e in events:
								match int(e["id"]):
												C.MSG_DRAW:
																var tagged: Array = e.get("_cards", [])
																if not tagged.is_empty():
																				for card in tagged:
																								if card != null and not view._pending_hand_cards.has(card):
																												view._pending_hand_cards[card] = true
																												changed = true
																else:
																				# untagged event: tail fallback
																				var p := int(e["player"])
																				var hand: Array = view.driver.state.zones[p][C.LOCATION_HAND]
																				var drawn: int = (e["cards"] as Array).size()
																				for i in drawn:
																								var idx := hand.size() - drawn + i
																								if idx < 0 or idx >= hand.size() or hand[idx] == null:
																												continue
																								if not view._pending_hand_cards.has(hand[idx]):
																												view._pending_hand_cards[hand[idx]] = true
																												changed = true
												C.MSG_MOVE:
																var to: Dictionary = e["to"]
																if (int(to["loc"]) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
																				var moved = e.get("_card", null)
																				if moved == null:
																								moved = view.driver.state.get_card(int(to["con"]), int(to["loc"]), int(to["seq"]))
																				if moved != null and not view._pending_hand_cards.has(moved):
																								view._pending_hand_cards[moved] = true
																								changed = true
																else:
																				# ROUND 57: a hand DEPARTURE (from the hand to ANYWHERE
																				# else) joins the DEPARTING group - the row's solve skips
																				# the whole group up front, so a run of hand-leaving moves
																				# in one batch re-solves the row ONCE (one tween-animated
																				# group) instead of one "resort" wave per card. Identity-
																				# keyed on the apply-time _depart_card tag (the state
																				# already dropped the card from its hand array, so a
																				# slot lookup cannot find it anymore)
																				var from_d: Dictionary = e["from"]
																				if (int(from_d["loc"]) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
																								var leaver = e.get("_depart_card", null)
																								if leaver != null and not view._departing_hand_cards.has(leaver):
																												view._departing_hand_cards[leaver] = true
																												dep_changed = true
				if changed and view.view != null and is_instance_valid(view.view):
								view.view.set_pending_hand_cards(view._pending_hand_cards)
				if dep_changed and view.view != null and is_instance_valid(view.view):
								view.view.set_departing_hand_cards(view._departing_hand_cards)


## ROUND 46/47: the event is ABOUT to play - its cards leave the pending
## set (animate_draw / animate_move present them from here). Identity-
## based (the events carry their exact Card objects) so the erase can
## never hit the wrong card while the state runs ahead of the playback.
func _untrack_pending_hand_event(e: Dictionary) -> void:
				# ROUND 57: the departing group is served here too - an
				# all-departures batch (no arrivals at all) must still erase
				if view._pending_hand_cards.is_empty() and view._departing_hand_cards.is_empty():
								return
				var changed := false
				var dep_changed := false
				match int(e["id"]):
								C.MSG_DRAW:
												var tagged: Array = e.get("_cards", [])
												if not tagged.is_empty():
																for card in tagged:
																				if card != null and view._pending_hand_cards.has(card):
																								view._pending_hand_cards.erase(card)
																								changed = true
												else:
																var p := int(e["player"])
																if view.driver != null and view.driver.state != null:
																				var hand: Array = view.driver.state.zones[p][C.LOCATION_HAND]
																				var drawn: int = (e["cards"] as Array).size()
																				for i in drawn:
																								var idx := hand.size() - drawn + i
																								if idx >= 0 and idx < hand.size() and hand[idx] != null and view._pending_hand_cards.has(hand[idx]):
																												view._pending_hand_cards.erase(hand[idx])
																												changed = true
								C.MSG_MOVE:
												var to: Dictionary = e["to"]
												if (int(to["loc"]) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
																var moved = e.get("_card", null)
																if moved == null and view.driver != null and view.driver.state != null:
																				moved = view.driver.state.get_card(int(to["con"]), int(to["loc"]), int(to["seq"]))
																if moved != null and view._pending_hand_cards.has(moved):
																				view._pending_hand_cards.erase(moved)
																				changed = true
												# ROUND 57: the DEPARTURE is about to play - its flight owns the
												# card from here, so it leaves the departing group (the row's
												# solve stops skipping it; the state hand no longer holds it
												# anyway, so the solve stays consistent)
												var from_d2: Dictionary = e["from"]
												if (int(from_d2["loc"]) & ~C.LOCATION_OVERLAY) == C.LOCATION_HAND:
																var leaver = e.get("_depart_card", null)
																if leaver != null and view._departing_hand_cards.has(leaver):
																				view._departing_hand_cards.erase(leaver)
																				dep_changed = true
				if changed and view.view != null and is_instance_valid(view.view):
								view.view.set_pending_hand_cards(view._pending_hand_cards)
				if dep_changed and view.view != null and is_instance_valid(view.view):
								view.view.set_departing_hand_cards(view._departing_hand_cards)


## ROUND 46: no hand card stays pending (queue drained / duel ended).
## ROUND 57: no hand card stays DEPARTING either - a batch cut short by
## a prompt can leave a departure unplayed; the drain's catch-up sync
## re-places whatever still sits in the state hand.
func _clear_pending_hand_cards() -> void:
				if view._pending_hand_cards.is_empty() and view._departing_hand_cards.is_empty():
								return
				view._pending_hand_cards.clear()
				view._departing_hand_cards.clear()
				if view.view != null and is_instance_valid(view.view):
								view.view.set_pending_hand_cards(view._pending_hand_cards)
								view.view.set_departing_hand_cards(view._departing_hand_cards)


## ROUND 46: called BEFORE the view enters the tree (both duel starts):
## the state already holds the OPENING hands (the driver deals them as
## MSG_DRAW events once begin() runs) - mark them pending and arm the
## timeline-ahead flag so the view's first layout shows an empty hand
## and the opening deals fly in one by one.
func _prepare_view_for_timeline() -> void:
				view._pending_hand_cards.clear()
				if view.driver != null and view.driver.state != null:
								for p in 2:
												for card in (view.driver.state.zones[p][C.LOCATION_HAND] as Array):
																		if card != null:
																								view._pending_hand_cards[card] = true
				view.view.set_timeline_ahead(true)
				view.view.set_pending_hand_cards(view._pending_hand_cards)


## ROUND 47: every KNOWN card code in the state mirror (both sides' decks
## and extra decks) - the full series of card 3D meshes the duel can
## generate at the start.
func _known_card_series() -> Array:
				var codes: Array = []
				var seen := {}
				if view.driver == null or view.driver.state == null:
								return codes
				for p in 2:
								for loc in view.driver.state.zones[p]:
												for card in (view.driver.state.zones[p][loc] as Array):
																if card == null:
																				continue
																var code := int(card.code)
																if code != 0 and not seen.has(code):
																				seen[code] = true
																				codes.append(code)
				return codes


## ROUND 47: THE FORCED TEXTURE GATE - the duel does not START (and no
## series of card 3D meshes is generated) before the card series' TEXTURES
## are loaded; a card whose art file is missing / fails to decode resolves
## to the themed COVER. The loader's worker thread decodes the queue while
## the scene idles on the status line; this waits (max 15 s) until every
## known code is resolved, so the opening hands, the piles and every first
## reveal already carry their art (the owner's forced rule: "no duel starts
## nor generating series of card 3D meshes before getting textures").
func _await_card_series(codes: Array) -> void:
				var pending: Array[int] = []
				for code in codes:
								var c := int(code)
								if c == 0 or CardThumbnailLoader.has_small(c):
												continue
								CardThumbnailLoader.request_small(c)
								pending.append(c)
				if pending.is_empty():
								return
				var waited := 0.0
				while waited < 15.0:
								var missing := 0
								for c in pending:
												if not CardThumbnailLoader.has_small(c):
																missing += 1
								if missing == 0:
												break
								# frame-driven polling: the gate exits the FRAME after the
								# last decode lands (a timer ladder added up to 0.4 s of pure
								# granularity waiting while the worker was already done)
								await view.get_tree().process_frame
								waited += view.get_process_delta_time()
				if not view._replay_mode:
								view.hud_mod._on_status_text("Card art ready - starting the duel")


## ROUND 34: the practice opponent can SURRENDER - the exact "other
## player surrenders" finish state. Once its LP is at or below a
## quarter of the starting LP AND it controls no monsters, it concedes
## (the same hopeless-board heuristic EDOPro bots use). ROUND 38: never
## during replay playback (the record owns the duel).
func _maybe_ai_surrender() -> void:
				if view._replay_mode or view._ai_surrendered or view.driver == null or not view.driver.running:
								return
				if view.driver.mode != C.MODE_SINGLE:
								return
				var opp := 1 - view.driver.local_player
				var start_lp := int(view.driver.config.get("lp", 8000))
				if start_lp <= 0 or int(view.driver.state.lp[opp]) > start_lp * 0.25:
								return
				if not (view.driver.state.zones[opp][C.LOCATION_MZONE] as Array).is_empty():
								return
				view._ai_surrendered = true
				view.hud_mod._on_status_text("%s surrenders - a hopeless board" % view.opponent_nickname)
				view.driver.surrender(opp)


## The turn clock HUD line ("You 3:45 - Opp 4:12" - the active side
## bright, a clock under 30 seconds red).
func _refresh_timer_label() -> void:
				if view.timer_label == null:
								return
				if view._time_limit <= 0.0:
								view.timer_label.text = ""
								return
				var active := int(view.driver.state.turn_player) if view.driver != null \
												and view.driver.state != null else -1
				var parts: Array[String] = []
				for p in 2:
								var secs := int(ceilf(float(view._time_left[p])))
								var txt := "%d:%02d" % [int(secs / 60), secs % 60]
								if p == active:
												txt = "[%s]" % txt
								parts.append(txt)
				view.timer_label.text = "%s  %s  -  %s" % [_short_side(0), parts[0], parts[1]]
				var low := float(view._time_left[active]) < 30.0 if active in [0, 1] else false
				view.timer_label.modulate = Color(1.0, 0.35, 0.3, 0.9) if low else Color(1, 1, 1, 0.55)


func _short_side(p: int) -> String:
				if view.duel_mode == C.MODE_SELF:
								return "A" if p == 0 else "B"
				return "You" if p == view.driver.local_player else "Opp"


## ROUND 34: a side's clock ran out - the TIME-UP finish state.
func _on_time_up(loser: int) -> void:
				if view.driver == null or not view.driver.running:
								return
				view.hud_mod._on_status_text("Time up - %s ran out of time" % view._side_name(loser))
				view.driver.finish_timeout(loser)


## ROUND 56: is the embedded animation view still playing an animation
## the paced timeline must wait out? (Instant playback and fast-forward
## replays never wait - the anim view itself runs in real time either
## way.)
func _anim_view_playing() -> bool:
				if view.anim_view == null or not is_instance_valid(view.anim_view):
								return false
				if not view.anim_view.is_playing():
								return false
				if view._replay_mode and view._replay_speed > 1.0:
								return false
				if not view._replay_mode and view._anim_speed_factor() <= 0.01:
								return false
				return true


func _process(delta: float) -> void:
				# the debug console refreshes itself while open (twice a second
				# is plenty for a human scanning it)
				if view.debug_panel != null and view.debug_panel.visible:
								view._debug_refresh_accum += delta
								if view._debug_refresh_accum >= 0.5:
												view._debug_refresh_accum = 0.0
												view.debug_panel.refresh()
				# ROUND 34: the per-side turn clock - the ACTIVE side's clock
				# ticks while the duel runs; zero finishes with reason 7
				# (ROUND 38: replays never tick a clock)
				if not view._replay_mode and view.driver != null and view.driver.running and view.driver.state != null \
												and view._time_limit > 0.0:
								var active := int(view.driver.state.turn_player)
								if active in [0, 1]:
												view._time_left[active] = maxf(0.0, float(view._time_left[active]) - delta)
												_refresh_timer_label()
												if float(view._time_left[active]) <= 0.0:
																_on_time_up(active)
				# ROUND 38: a PAUSED replay holds the timeline (nothing pops)
				if view._replay_mode and view._replay_paused:
								return
				# ROUND 48: a hand-reveal notice holds the timeline - the
				# events wait until the player confirms the reveal
				if view._reveal_hold:
								return
				if view._event_hold > 0.0:
								view._event_hold -= delta
								if view._event_hold > 0.0:
												return
				if not view._event_queue.is_empty():
								# ROUND 56: THE ANIMATION GATE - the embedded anim view's
								# animation FINISHES before the next event plays (the owner:
								# "should be an effect or event resolved first and its
								# animation finished before going to the next one and before
								# going to play the next animation"). The gate holds the
								# paced queue while the summon drawbridge / the activation
								# echo is still on screen, so the NEXT animation only ever
								# starts behind the finished one. Instant playback and
								# fast-forward replays skip the wait by design (the same
								# skip rule as the resolve-move gate).
								if _anim_view_playing():
												return
								# ROUND 57: the EVENT gate - one event's playback coroutine
								# is still RUNNING (a resolve-move holding its grave flight
								# behind the effect animation). The queue NEVER pops the
								# next event into a running one: the old un-gated call let
								# the hold burn down while the move was awaiting its gate,
								# so the NEXT events (hand transitions, draws) played AT THE
								# SAME TIME as the grave flight - the "animation tweens
								# confilctions" report. Every event now fully resolves,
								# animation included, before the next one starts.
								if view._event_playing:
												return
								view._timeline_active = true
								var e: Dictionary = view._event_queue.pop_front()
								view.event_players.play_event_gated(e)
								return
				if view._timeline_active:
								# the queue drained AND the last event's hold elapsed
								# (ROUND 57: and no event's coroutine is still running)
								if view._event_playing:
												return
								view.event_players._finish_timeline()
				# ROUND 41/42: the ACTIVE side's thinking-bubble dots tick (a
				# left-to-right wave, ~0.9s period)
				if not view._thinking_bubbles.is_empty():
								view._thinking_t += delta
								for p in 2:
												var bub := view._thinking_bubbles.get(p) as PanelContainer
												if bub == null or not bub.visible:
																continue
												var dots: Array = view._thinking_dots.get(p, [])
												for di in dots.size():
																var ph := fposmod(view._thinking_t * 0.9 - float(di) * 0.22, 1.0)
																var a := clampf((sin(ph * TAU) * 0.5 + 0.5) * 1.4, 0.0, 1.0)
																(dots[di] as Label).modulate = Color(1.0, 0.85, 0.4, a)
