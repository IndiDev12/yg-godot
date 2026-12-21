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

# ============================================================
# EVENT TIMELINE (the paced playback - the duel FLOWS)
# ============================================================

## ROUND 65: every parsed event batch (state already applied by the
## driver) lands in the DUEL SEQUENCE CONTROLLER - the ONE authority
## that advances ordered presentation events. An event may run MANY
## parallel animations, but the NEXT event starts only after the
## current event's animation group completed (the completion
## barrier): activate -> resolve -> send-to-grave -> draw is an
## ORDERED sequence, never a parallel race. The controller also
## owns the PRESENTATION HAND PROJECTION (the per-event state
## application), so the old batch-time pending/departing guess-work
## is gone (the sets DERIVE from projection-vs-state at each event's
## play - see sequence/duel_sequence_controller.gd).
func _on_events_batch(events: Array) -> void:
								view.seq.enqueue_batch(events)
								_maybe_ai_surrender()


## ROUND 65: the queue drained - the projection adopts the full state
## hands (every event played), the derived pending/departing track
## empties, and the catch-up sync places whatever never animated.
func _clear_pending_hand_cards() -> void:
								view.seq.reconcile_at_drain()


## ROUND 65: called BEFORE the view enters the tree (both duel
## starts): the projection starts EMPTY - the state already holds
## the opening hands, and their MSG_DRAW events present them one by
## one (the derived pending set covers the whole seeded hands, so
## the first layout shows an empty hand and the opening deals fly
## in - exactly the old behavior, derived instead of tracked).
func _prepare_view_for_timeline() -> void:
								view.seq.prepare_for_timeline()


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
										# ROUND 56: THE ANIMATION GATE (kept) - the embedded anim view's
										# animation FINISHES before the next event plays (the owner:
										# "should be an effect or event resolved first and its
										# animation finished before going to the next one and before
										# going to play the next animation"). Instant playback and
										# fast-forward replays skip the wait by design.
										if _anim_view_playing():
												return
										# ROUND 65: THE SEQUENCE CONTROLLER - the ONE authority that
										# advances ordered events. The old "pop one event per pulse"
										# raced: an event's coroutine could still be mid-run when the
										# next pulse fired (the flag-only gate), and the batch-time
										# pending tracking drifted between passes - the resort-loop /
										# racing-events classes. The controller runs the FULL lifecycle
										# now (state application -> animation group -> the COMPLETION
										# BARRIER over every in-flight task -> finalizing) and only
										# releases the next event after it.
										if view.seq.is_busy():
												return
										if not view.seq.can_advance():
												return
										view._timeline_active = true
										view.seq.play_next()
										return
								if view._timeline_active:
										# the queue drained AND the last event's hold elapsed
										# (ROUND 65: and the controller's lifecycle is not running)
										if view.seq.is_busy():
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
