# Draw-glitch / late-texture probe (ROUND 46):
#   godot --headless --path . res://tests/draw_glitch_probe.tscn
#
# Boots the REAL duel scene (single mode, Gem-Knight vs the practice
# partner) and auto-plays it while watching the 3D hand every frame:
#
#   A. POP-IN  - while a MSG_DRAW event still sits UNPLAYED in the duel
#      scene's paced event queue, one of the cards it will deal already
#      rests at its hand slot (no tween). That is exactly the user's
#      report: "before actually draw a card, it appears in hand, then
#      disappears, then the drawing animation of it".
#   B. DEAL-CUT - a drawn card's deal tween dies while the card is still
#      far from its slot (the card pops the rest of the way / or lands
#      early). The deal must run to completion.
#   C. ROTATION-BLINK - a resting hand card's rotation jumps > 0.08 rad
#      in a single frame while the camera did NOT move and no tween ran
#      ("hand cards rotated then back normal in a blink").
#   D. LATE-TEXTURE - a card view whose FACE is visible to the viewer
#      while its art file EXISTS but face_texture is still null (the mesh
#      entered the scene before its texture loaded). Cards with no art
#      file are expected to fall back to the cover and are not flagged.
#
# Prints a PASS/FAIL summary with counts; exits non-zero on any A/B/C/D
# hit (headless CI style).
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")
const DECK := "res://deck/Gem-knight.ydk"
const PROBE_PICS := "/tmp/probe_pics"

var scene: Control
var driver: DuelDriver
var view: DuelView3D

var frame := 0
var prompts := 0
var draws_seen := 0
var _running := true
var _failed := false

# detectors
var popins: Array = []          # {frame, player, code}
var popin_keys := {}
var deal_cuts: Array = []       # {frame, player, code, dist}
var rot_blinks: Array = []      # {frame, player, code, delta}
var late_textures: Array = []
var late_keys := {}   # {frame, code}
var _tracked_deals := {}        # card -> {target, player, code}
var _prev_rest_rot := {}        # card -> {rot: Vector3, cam: Vector3}
var _have_art := {}

const MAX_PROMPTS := 140


func _ready() -> void:
        print("[g] draw-glitch probe ready")
        seed(20231123)
        # point the thumbnail loader at the probe's generated art (the
        # setting alone is not enough - the loader resolved its folder at
        # _ready; the signal is what the real settings dialog emits)
        AppSettings.set_setting("pics_path", PROBE_PICS)
        AppSettings.pics_folder_changed.emit(PROBE_PICS)
        # remember which codes have art files (the rest must cover-fallback)
        for code in _deck_codes():
                _have_art[code] = FileAccess.file_exists("%s/%d.jpg" % [PROBE_PICS, code])
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "Probe",
                "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path(DECK),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        call_deferred("_hook_up")


func _deck_codes() -> Array:
        var out: Array = []
        var f := FileAccess.open(DECK, FileAccess.READ)
        if f == null:
                return out
        while not f.eof_reached():
                var line := f.get_line().strip_edges()
                if line.is_valid_int():
                        out.append(int(line))
        f.close()
        return out


func _hook_up() -> void:
        driver = scene.driver
        view = scene.view
        if driver == null or view == null:
                _running = false
                print("[g] FAIL: duel scene did not start (driver/view missing)")
                get_tree().quit(1)
                return
        driver.message_event.connect(_on_message)
        print("[g] hooked: driver=", driver.running, " art files: ", _have_art.size())
        set_process(true)


func _on_message(e: Dictionary) -> void:
        if int(e["id"]) == C.MSG_NEW_TURN:
                pass
        if int(e["id"]) == C.MSG_DRAW:
                draws_seen += (e["cards"] as Array).size()
                if draws_seen < 12:
                        var codes: Array = (e["cards"] as Array).map(func(x): return int(x.get("code", 0)))
                        var hand0: Array = (driver.state.zones[0][C.LOCATION_HAND] as Array).map(func(x): return int(x.code) if x != null else -1)
                        var hand1: Array = (driver.state.zones[1][C.LOCATION_HAND] as Array).map(func(x): return int(x.code) if x != null else -1)
                        print("[g] DRAW p", int(e["player"]), " codes=", codes,
                                        " hand0=", hand0, " hand1=", hand1)


func _process(delta: float) -> void:
        if not _running:
                return
        frame += 1
        if frame % 300 == 0:
                print("[g] frame ", frame, " prompts ", prompts, " draws ", draws_seen)
        if driver == null or view == null or driver.state == null:
                return
        _detect_popins()
        _track_deals()
        _detect_deal_cuts()
        _detect_rot_blinks()
        _detect_late_textures()
        # keep the duel moving (answer prompts like the main test does)
        if not driver.running:
                _finish_prompts()
                return
        var prompt: Dictionary = driver.get_pending_prompt()
        if not prompt.is_empty() and view != null and not _timeline_busy():
                _answer(prompt)


## True while the paced event timeline is still playing (the answer must
## wait or it can fight the playback).
func _timeline_busy() -> bool:
        return not (scene._event_queue as Array).is_empty()


func _finish_prompts() -> void:
        _running = false
        _summarize()


func _answer(prompt: Dictionary) -> void:
        prompts += 1
        if prompts >= MAX_PROMPTS:
                _running = false
                _summarize()
                return
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        var summonable: Array = prompt.get("summonable", [])
                        var settable: Array = prompt.get("settable", [])
                        var activatable: Array = prompt.get("activatable", [])
                        if not summonable.is_empty():
                                driver.respond_command(0, 0)
                        elif not settable.is_empty():
                                driver.respond_command(4, 0)
                        elif not activatable.is_empty():
                                driver.respond_command(5, 0)
                        elif bool(prompt.get("to_ep", false)):
                                driver.respond_command(7, 0)
                        else:
                                driver.respond_command(7, 0)
                C.MSG_SELECT_BATTLECMD:
                        var attackable: Array = prompt.get("attackable", [])
                        if not attackable.is_empty():
                                driver.respond_command(1, 0)
                        elif bool(prompt.get("to_ep", false)):
                                driver.respond_command(3, 0)
                        else:
                                driver.respond_i32(-1)
                C.MSG_SELECT_CARD, C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_SUM:
                        var cards: Array = prompt["cards"]
                        var n := clampi(int(prompt.get("min", 1)), 0, cards.size())
                        var indices: Array[int] = []
                        for j in n:
                                indices.append(j % maxi(1, cards.size()))
                        driver.respond_card_indices(indices)
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        # ROUND 47 probe fix: the answer needs the {con, loc, seq} zone form -
                        # decode the first set bit of the asked player's flag mask into its
                        # zone (mzone 0-4 / szone 8-12 / the far side's 16+)
                        var flag := int(prompt["flag"])
                        var who := int(prompt.get("player", 0))
                        var bit := -1
                        for s in 32:
                                if (flag & (1 << s)) != 0:
                                        bit = s
                                        break
                        var zone_pick := {"con": who, "loc": C.LOCATION_MZONE, "seq": 0}
                        if bit >= 0:
                                if bit < 8:
                                        zone_pick = {"con": who, "loc": C.LOCATION_MZONE, "seq": bit}
                                elif bit < 16:
                                        zone_pick = {"con": who, "loc": C.LOCATION_SZONE, "seq": bit - 8}
                                else:
                                        zone_pick = {"con": 1 - who, "loc": C.LOCATION_MZONE, "seq": bit - 16}
                        driver.respond_places([zone_pick])
                C.MSG_SELECT_POSITION:
                        var positions := int(prompt["positions"])
                        var pick: int
                        if positions & C.POS_FACEUP_ATTACK:
                                pick = C.POS_FACEUP_ATTACK
                        elif positions & C.POS_FACEDOWN_ATTACK:
                                pick = C.POS_FACEDOWN_ATTACK
                        else:
                                pick = positions & -positions
                        driver.respond_i32(pick)
                C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN:
                        driver.respond_i32(1)
                C.MSG_SELECT_OPTION:
                        driver.respond_i32(0)
                C.MSG_SELECT_CHAIN:
                        driver.respond_i32(-1 if not bool(prompt.get("forced", false)) else 0)
                _:
                        driver.respond_i32(0)


# ------------------------------------------------------------------
# A. POP-IN: a queued (unplayed) MSG_DRAW whose card already rests at
# its hand slot
# ------------------------------------------------------------------
func _detect_popins() -> void:
        for e in (scene._event_queue as Array):
                if int(e["id"]) != C.MSG_DRAW:
                        continue
                var p := int(e["player"])
                var hand: Array = driver.state.zones[p][C.LOCATION_HAND]
                var drawn: int = (e["cards"] as Array).size()
                var first := hand.size() - drawn
                for i in drawn:
                        var idx := first + i
                        if idx < 0 or idx >= hand.size():
                                continue
                        var card = hand[idx]
                        if card == null:
                                continue
                        var v: DuelCardView = view._views.get(card, null)
                        if v == null or v.loc != C.LOCATION_HAND:
                                continue
                        if v.is_animating():
                                continue
                        var slot: Vector3 = view._hand_slot_at(p, idx, hand.size())
                        if v.position.distance_to(slot) < 0.15:
                                var key := "%d/%d/%d" % [frame / 30, p, int(card.code)]
                                if not popin_keys.has(key):
                                        popin_keys[key] = true
                                        popins.append({"frame": frame, "player": p, "code": int(card.code)})
                                        var qids: Array = (scene._event_queue as Array).map(func(x): return int(x["id"]))
                                        print("[g!!] POP-IN f", frame, " p", p, " card ", card.code,
                                                        " v.loc=", v.loc, " v.con=", v.con, " anim=", v.is_animating(), " queue=", qids)


# ------------------------------------------------------------------
# B. track running deals; a deal that stops tweening far from its slot
# ------------------------------------------------------------------
func _track_deals() -> void:
        for p in 2:
                var hand: Array = driver.state.zones[p][C.LOCATION_HAND]
                for i in hand.size():
                        var card = hand[i]
                        if card == null:
                                continue
                        var v: DuelCardView = view._views.get(card, null)
                        if v == null or v.loc != C.LOCATION_HAND:
                                continue
                        if v.is_animating():
                                _tracked_deals[card] = {"target": view._hand_slot_at(p, i, hand.size()),
                                                "player": p, "code": int(card.code)}


func _detect_deal_cuts() -> void:
        var done := []
        for card in _tracked_deals:
                var info: Dictionary = _tracked_deals[card]
                var v: DuelCardView = view._views.get(card, null)
                if v == null or not is_instance_valid(v) or v.loc != C.LOCATION_HAND:
                        done.append(card)
                        continue
                if v.is_animating():
                        continue
                # the tween ENDED (or was killed) - the card must rest at its slot
                var dist := v.position.distance_to(info["target"] as Vector3)
                if dist > 0.25:
                        deal_cuts.append({"frame": frame, "player": int(info["player"]),
                                        "code": int(info["code"]), "dist": dist})
                        print("[g!!] DEAL-CUT f", frame, " p", info["player"],
                                        " card ", info["code"], " stopped tweening ", dist, " from its slot")
                done.append(card)
        for card in done:
                _tracked_deals.erase(card)


# ------------------------------------------------------------------
# C. ROTATION BLINK: resting hand card rotation jumps while the camera
# holds still and no tween runs
# ------------------------------------------------------------------
func _detect_rot_blinks() -> void:
        var cam_pos: Vector3 = view.camera.global_position if view.camera != null else Vector3.ZERO
        for p in 2:
                var hand: Array = driver.state.zones[p][C.LOCATION_HAND]
                for card in hand:
                        if card == null:
                                continue
                        var v: DuelCardView = view._views.get(card, null)
                        if v == null or v.loc != C.LOCATION_HAND or v.is_animating():
                                continue
                        var prev: Dictionary = _prev_rest_rot.get(card, {})
                        _prev_rest_rot[card] = {"rot": v.rotation, "cam": cam_pos}
                        if prev.is_empty():
                                continue
                        var cam_moved := cam_pos.distance_to(prev["cam"] as Vector3) > 0.05
                        if cam_moved:
                                continue
                        var delta := (v.rotation - (prev["rot"] as Vector3)).length()
                        if delta > 0.08:
                                rot_blinks.append({"frame": frame, "player": p,
                                                "code": int(card.code), "delta": delta})
                                print("[g!!] ROT-BLINK f", frame, " p", p, " card ",
                                                card.code, " rotation jumped ", delta, " rad with a still camera")


# ------------------------------------------------------------------
# D. LATE TEXTURE: face visible + art file exists + face still null
# ------------------------------------------------------------------
func _detect_late_textures() -> void:
        for card in view._views:
                var v: DuelCardView = view._views[card]
                if v == null or not is_instance_valid(v):
                        continue
                if not v.face_visible or v.face_texture != null:
                        continue
                if not bool(_have_art.get(int(card.code), false)):
                        continue
                var key := "%d/%d" % [frame / 30, int(card.code)]
                if late_keys.has(key):
                        continue
                late_keys[key] = true
                late_textures.append({"frame": frame, "code": int(card.code)})
                print("[g!!] LATE-TEXTURE f", frame, " card ", card.code, " card.con=", card.con,
                                " v.loc=", v.loc, " v.con=", v.con, " has_small=",
                                CardThumbnailLoader.has_small(int(card.code)),
                                " face_requested=", (view._face_requested as Dictionary).has(int(card.code)),
                                " face_visible_flag=", v.face_visible)


func _summarize() -> void:
        print("=== DRAW GLITCH PROBE SUMMARY ===")
        print("frames: ", frame)
        print("prompts answered: ", prompts, "  cards drawn: ", draws_seen)
        print("A pop-ins (card in hand before its deal): ", popins.size())
        print("B deal-cuts (tween died mid-air): ", deal_cuts.size())
        print("C rotation blinks: ", rot_blinks.size())
        print("D late textures (art exists, never applied while visible): ", late_textures.size())
        var bad: bool = not popins.is_empty() or not deal_cuts.is_empty() \
                        or not rot_blinks.is_empty() or not late_textures.is_empty()
        print("RESULT: ", "FAIL" if bad else "PASS")
        get_tree().quit(1 if bad else 0)
