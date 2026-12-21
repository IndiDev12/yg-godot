# anim/duel_tween_director.gd
# ROUND 66 - THE ANIMATION DIRECTOR: the rebuilt tween system's ONE
# registry. The old design left every subsystem to create its own
# tweens and the sequence controller's completion barrier could only
# see TWO of them (the per-card flight slots + the hand ledgers) -
# the attack lunge, the summon-echo delay, the embedded anim view's
# own tween, the resort deal-out SceneTreeTimer, the reveal-restore
# timer and the replay confirm timer were all INVISIBLE to it, so an
# event could complete while its animations were still running and
# the NEXT event started on top of them ("animations of objects
# happen at once"). Every uncancellable SceneTreeTimer could also
# fire into a later event, and a card freed mid-flight took its
# completion promise to the grave and WEDGED the hand ledgers (the
# barrier burned its whole 5 s bound on every such event).
#
# THE DIRECTOR'S CONTRACT (stability, by construction):
#   1. ONE REGISTRY - every tracked animation lives in one list with
#      its channel, its owner, its final-state snap and its exactly-
#      once payload. "Is anything still animating?" is one query,
#      `is_alive(channel)` - the barrier can never be blind again.
#   2. CHANNELS - flights (card move / flip tweens), board (board-
#      level card motion: the attack lunge), echo (the embedded anim
#      view + its scheduled starts), timers (gameplay-relevant
#      delays: the resort deal-out, the reveal restore, the replay
#      confirm - the SceneTreeTimers REPLACED), fx (cosmetic: vfx
#      quads, badges, flashes). The sequence barrier joins the first
#      four; fx is tracked only for snap / skip support.
#   3. EXACTLY-ONCE COMPLETION - a tracked tween's resolution runs
#      through ONE gated path (`_resolve`): natural finish, snap
#      (skip / watchdog / claim replacement) or lost (the tween died
#      without its finished signal - a freed owner, an external
#      kill). Whichever way an animation ends, its payload fires
#      EXACTLY ONCE - a killed tween can never swallow a completion
#      and the queue can never hang on a dead signal.
#   4. DEAD-OBJECT SWEEP - the per-frame pass resolves entries whose
#      tween vanished (the bound node was freed) so the hand ledgers
#      always drain; the payload closures keep the card's FlightHandle
#      alive and fire its promises even after the card node died.
#   5. WATCHDOG - any tracked animation wedged longer than 4.5 s is
#      snapped to its recorded final state and resolved. One
#      authority replaces the scattered per-card checks.
#   6. SNAP (skip / fast-forward) - `snap_channels` calls every
#      live entry's final-state callable in bounded passes (payloads
#      may legitimately start follow-up work - the resort deal-out -
#      which the next pass snaps too; 4 passes converge).
#   7. PER-OBJECT KEYS - `key` claims an object+key slot (the attack
#      lunge owns (card, "lunge"), the anim view owns (view,
#      "main")); a new claim resolves the previous entry first, so
#      one object can never run two animations of the same kind.
class_name DuelTweenDirector
extends Node

# -- the channels (joined by the sequence barrier) --
const CH_FLIGHTS := &"flights"
const CH_BOARD := &"board"
const CH_ECHO := &"echo"
const CH_TIMERS := &"timers"
# -- cosmetic (tracked for snap support, never joined) --
const CH_FX := &"fx"

## All channels the sequence barrier waits out (ordered: flights first,
## timers / echo payloads may start new flights, the loop re-snaps).
const BARRIER_CHANNELS: Array = [CH_FLIGHTS, CH_BOARD, CH_TIMERS, CH_ECHO]

## A wedged animation is snapped after this long (ms) - strictly above
## the old per-card 4 s watchdog so a legitimately slow machine still
## sees the full animation before the snap.
const WATCHDOG_MS := 4500

## The resolution mode (internal).
enum { MODE_FINISH, MODE_SNAP, MODE_LOST, MODE_SUPERSEDE }

## ROUND 69: THE ANIMATION SPEED SCALE - the duel settings' playback
## speed (Instant / Fast / Normal / Slow -> 0 / 0.55 / 1 / 1.6) drives
## every MANAGED DELAY's span too (the same factor the card views scale
## their flights by - see DuelView3D.anim_speed_scale). Pushed by the
## view at startup / on every settings change.
var speed_scale := 1.0

## The ONE registry. Entries are Dictionaries:
##   tween   Tween          the tracked tween (null for pure timers)
##   channel StringName     one of the CH_* channels
##   owner   Object         the animated owner (death-swept, never called)
##   oid     int            the owner's instance id at track time
##   key     String         "" (no claim) or the per-object claim key
##   final   Callable       snap to the final state (MODE_SNAP only)
##   payload Callable        the exactly-once completion payload
##   t0      int            track time (watchdog)
##   resolved bool          the exactly-once gate
var _entries: Array = []

## "<oid>/<key>" -> entry (the per-object claim slots).
var _claims := {}


# ============================================================
# REGISTRATION
# ============================================================

## Tracks a live tween in a channel. `final_cb` snaps the subject to
## its end state (skip / watchdog / claim replacement); `payload_cb`
## is the exactly-once completion payload (a FlightHandle's promise
## fire, a delay's callback). A non-empty `key` claims the (owner,
## key) slot, resolving any previous entry there first.
## ROUND 69: `span_s` = the tween's own SCHEDULED span (delay +
## duration, seconds) - the watchdog's budget extends by it, so a
## legitimately long cascade (a 2.0 s group stagger) is never
## snapped mid-flight; the watchdog still catches a WEDGED tween
## the moment it outlives its own schedule.
func track(tween: Tween, channel: StringName, owner_obj: Object,
                final_cb: Callable, key := &"", payload_cb: Callable = Callable(),
                span_s := 0.0) -> void:
        if key != &"" and owner_obj != null:
                # ROUND 68: a RE-CLAIM SUPERSEDES - the old entry's visual
                # final state still applies (snap the subject to its end
                # pose) but its PAYLOAD is swallowed: the new registration
                # of the same (owner, key) slot IS the same work, re-
                # scheduled - firing both was the double deal-out / double
                # echo class (the same callback registered twice read as
                # the resort "looping"). An explicit kill_key() keeps the
                # old cancel-and-snap semantics (payload + final).
                _kill_key_internal(owner_obj, key, MODE_SUPERSEDE)
        if tween == null or not tween.is_valid():
                # dead on arrival (the bound node was freed between the
                # creation and the registration): the payload still
                # fires - a completion is never lost
                if payload_cb.is_valid():
                        payload_cb.call()
                return
        var entry := {
                "tween": tween,
                "channel": channel,
                "owner": owner_obj,
                "oid": owner_obj.get_instance_id() if owner_obj != null else 0,
                "key": String(key),
                "final": final_cb,
                "payload": payload_cb,
                "t0": Time.get_ticks_msec(),
                "ttl": WATCHDOG_MS + int(span_s * 1000.0),
                "resolved": false,
        }
        _entries.append(entry)
        if entry["key"] != "" and int(entry["oid"]) != 0:
                _claims["%d/%s" % [int(entry["oid"]), String(entry["key"])] ] = entry
        tween.finished.connect(_on_entry_finished.bind(entry))


## A MANAGED DELAY - the SceneTreeTimer replacement: cancellable,
## snappable and visible to the sequence barrier through `channel`.
## The callback runs EXACTLY ONCE - as the payload it fires at the
## natural end of the delay, at a snap (skip: the pending work still
## happens, instantly) or at a lost tween (the delay was killed - the
## work is never swallowed). NO final callable: the payload IS the
## work, so a snap cannot double-run it.
func delay(seconds: float, channel: StringName, cb: Callable,
                key := &"", owner_obj: Object = null) -> void:
        if not cb.is_valid():
                return
        var tw := create_tween()
        # ROUND 69: the managed delay scales with the playback speed - the
        # same factor the flights scale by (the deal-out beat, the burst's
        # scheduled close, the replay confirm all follow the speed list).
        var span := maxf(seconds * speed_scale, 0.0)
        tw.tween_interval(span)
        track(tw, channel, owner_obj if owner_obj != null else self, Callable(), key, cb, span)


## Resolves the (owner, key) claim with a snap (the previous animation
## of that kind is ended - its final state applied, its payload fired).
func kill_key(owner_obj: Object, key: StringName) -> void:
        _kill_key_internal(owner_obj, key, MODE_SNAP)


func _kill_key_internal(owner_obj: Object, key: StringName, mode: int) -> void:
        if owner_obj == null:
                return
        var ck := "%d/%s" % [owner_obj.get_instance_id(), String(key)]
        if not _claims.has(ck):
                return
        var e: Dictionary = _claims[ck]
        if e["resolved"]:
                return
        var tw: Tween = e["tween"]
        if tw != null and tw.is_valid():
                tw.kill()
        _resolve(e, mode)


# ============================================================
# QUERIES
# ============================================================

## Is ANY animation of this channel still live?
func is_alive(channel: StringName) -> bool:
        for e in _entries:
                if not e["resolved"] and e["channel"] == channel:
                        return true
        return false


## Is any animation of ANY of these channels still live?
func any_alive(channels: Array) -> bool:
        for e in _entries:
                if e["resolved"]:
                        continue
                if channels.has(e["channel"]):
                        return true
        return false


## How many live entries a channel holds (debug / diagnostics).
func channel_count(channel: StringName) -> int:
        var n := 0
        for e in _entries:
                if not e["resolved"] and e["channel"] == channel:
                        n += 1
        return n


# ============================================================
# SNAP (skip / fast-forward)
# ============================================================

## Snaps every live entry of the channels to its final state and
## fires every payload - bounded passes, because a payload may start
## legitimate follow-up work (the resort deal-out delay starts the
## deal glides; a summon-echo delay starts the anim view) which the
## next pass snaps too. Four passes converge; a fifth never happens.
func snap_channels(channels: Array) -> void:
        for _pass in 4:
                var pending: Array = []
                for e in _entries:
                        if e["resolved"]:
                                continue
                        if channels.has(e["channel"]):
                                pending.append(e)
                if pending.is_empty():
                        return
                for e in pending:
                        var tw: Tween = e["tween"]
                        if tw != null and tw.is_valid():
                                tw.kill()
                        _resolve(e, MODE_SNAP)


# ============================================================
# RESOLUTION (the exactly-once path)
# ============================================================

func _on_entry_finished(entry: Dictionary) -> void:
        _resolve(entry, MODE_FINISH)


## The ONE resolution path. MODE_FINISH: the tween ended naturally
## (the payload runs - the visual final state is the site's own
## finished-handler business). MODE_SNAP: skip / watchdog / explicit
## kill_key - the final-state callable runs first, then the payload.
## MODE_LOST: the tween vanished without its finished signal (freed
## owner / external kill) - the payload still runs, so no completion
## is ever lost. MODE_SUPERSEDE (ROUND 68): a same-slot RE-CLAIM ended
## the entry - the final state applies (the subject snaps to its end
## pose for the new claim to animate from) but the payload is
## swallowed (the re-registration IS the same work, re-scheduled -
## firing both double-ran the callback). `resolved` gates the
## double-fire away.
func _resolve(entry: Dictionary, mode: int) -> void:
        if entry["resolved"]:
                return
        entry["resolved"] = true
        _unclaim(entry)
        _entries.erase(entry)
        if mode == MODE_SNAP or mode == MODE_SUPERSEDE:
                var fin: Callable = entry["final"]
                if fin.is_valid():
                        fin.call()
        if mode != MODE_SUPERSEDE:
                var pl: Callable = entry["payload"]
                if pl.is_valid():
                        pl.call()


func _unclaim(entry: Dictionary) -> void:
        var key: String = entry["key"]
        if key == "" or int(entry["oid"]) == 0:
                return
        var ck := "%d/%s" % [int(entry["oid"]), key]
        if _claims.get(ck) == entry:
                _claims.erase(ck)


# ============================================================
# THE PER-FRAME PASS (dead-object sweep + watchdog)
# ============================================================

## One authority for the stuck-animation checks: an entry whose tween
## vanished (the bound node was freed - the finished signal never
## comes) is resolved LOST so its payload (the flight promises) still
## drains the ledgers; a wedged entry (valid tween, no progress for
## WATCHDOG_MS) is snapped into its final state.
func _process(_delta: float) -> void:
        var now := Time.get_ticks_msec()
        for i in range(_entries.size() - 1, -1, -1):
                var e: Dictionary = _entries[i]
                if e["resolved"]:
                        continue
                var tw: Tween = e["tween"]
                if tw == null or not tw.is_valid():
                        _resolve(e, MODE_LOST)
                        continue
                if now - int(e["t0"]) > int(e.get("ttl", WATCHDOG_MS)):
                        tw.kill()
                        _resolve(e, MODE_SNAP)


## True when NOTHING tracked is live in the barrier channels - the
## drain-time catch-up query (nothing may still be mid-air when the
## prompt UI takes over).
func board_quiet() -> bool:
        return not any_alive(BARRIER_CHANNELS)
