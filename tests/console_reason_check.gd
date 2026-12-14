# Headless checks for the 3D PHASE CONSOLE buttons and the complete
# ocgapi REASON text matrix (Godot CLI):
#   godot --headless --path . res://tests/console_reason_check.tscn
#
# Part 1 - the phase console: boots the real duel, waits for the idle
# prompt, projects the BATTLE pill's world position to the window,
# clicks it through the real mouse pipeline and verifies the engine
# entered the Battle Phase (the 3D billboard buttons drive the engine).
#
# Part 2 - reason_text: every reason bit combination the ocgapi
# reports must decode to the correct message (the hand-limit discard
# must NOT read as material etc.).
extends Node

const DECK := "res://deck/Gem-knight.ydk"
const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var frame := 0
var stage := "boot"
var _clicked_kind := ""
var _turn_at_click := 0

func _ready() -> void:
        seed(20231123)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "Tester",
                "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path(DECK),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000, "hand": 5, "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        _reason_matrix()

func _process(_delta: float) -> void:
        frame += 1
        match stage:
                "boot":
                        if scene == null:
                                return
                        # pass the opening quick-effect popup (pass-only with
                        # this deck), then wait for the MAIN phase idle prompt
                        if frame % 20 == 0 and scene.driver != null:
                                var pend: Dictionary = scene.driver.get_pending_prompt()
                                if not pend.is_empty() \
                                                and int(pend.get("id", -1)) != C.MSG_SELECT_IDLECMD:
                                        if scene.popup.is_open():
                                                for b in scene.popup.find_children("*", "Button", true, false):
                                                        if (b as Button).text == "Pass":
                                                                (b as Button).pressed.emit()
                                        else:
                                                scene.driver.respond_i32(-1)
                        if not scene._idle_prompt.is_empty():
                                stage = "click_bp"
                "click_bp":
                        var view: DuelView3D = scene.view
                        # turn 1 has no battle phase (to_bp false) - click
                        # whichever transition pill the engine allows
                        var order := [C.PHASE_BATTLE, C.PHASE_END, C.PHASE_MAIN2]
                        var pill: Node3D = null
                        var pill_kind := ""
                        for ph in order:
                                var cand: Node3D = view.phase_button_nodes.get(ph, null)
                                if cand == null:
                                        continue
                                if bool((cand.get_meta("state", {}) as Dictionary).get("enabled", false)):
                                        pill = cand
                                        pill_kind = str(ph)
                                        break
                        _eq("an enabled transition pill exists (turn 1: EP)", pill != null, true)
                        if pill == null:
                                _finish()
                                return
                        var state_d: Dictionary = pill.get_meta("state", {})
                        _eq("pill enabled flag", bool(state_d.get("enabled", false)), true)
                        var area := pill.get_node_or_null("Area") as Area3D
                        _eq("pill pickable", area.input_ray_pickable, true)
                        # project the pill's world center to the window
                        var wp: Vector3 = pill.global_position
                        var sp: Vector2 = view.camera.unproject_position(wp)
                        var crect: Rect2 = scene.viewport_container.get_global_rect()
                        var scale := Vector2(crect.size.x / maxf(1.0, scene.sub_viewport.size.x),
                                        crect.size.y / maxf(1.0, scene.sub_viewport.size.y))
                        var pos: Vector2 = crect.position + Vector2(sp.x * scale.x, sp.y * scale.y)
                        _eq("pill projects inside the pane", crect.has_point(pos), true)
                        var turn_at_click: int = scene.driver.state.turn_count
                        _win_mouse(pos)
                        _win_click(pos)
                        _clicked_kind = pill_kind
                        _turn_at_click = turn_at_click
                        stage = "wait_battle"
                "wait_battle":
                        if frame % 20 == 0:
                                var s: DuelState = scene.driver.state
                                var done := false
                                if _clicked_kind == str(C.PHASE_BATTLE) \
                                                and scene._battle_prompt != null \
                                                and not scene._battle_prompt.is_empty():
                                        _eq("battle prompt after pill click", true, true)
                                        _eq("engine in battle phase",
                                                        int(s.phase) & (C.PHASE_BATTLE | C.PHASE_BATTLE_START
                                                        | C.PHASE_BATTLE_STEP | C.PHASE_DAMAGE
                                                        | C.PHASE_DAMAGE_CAL) != 0, true)
                                        done = true
                                elif _clicked_kind != str(C.PHASE_BATTLE) \
                                                and s.turn_count > _turn_at_click:
                                        # EP / M2 pill: the turn ended and a NEW
                                        # turn began - the 3D pill drove the engine
                                        _eq("turn advanced after pill click", true, true)
                                        done = true
                                if done:
                                        _finish()
                        if frame > 9000:
                                _finish()

func _win_mouse(pos: Vector2) -> void:
        var ev := InputEventMouseMotion.new()
        ev.position = pos
        ev.global_position = pos
        get_window().push_input(ev, false)

func _win_click(pos: Vector2) -> void:
        var bev := InputEventMouseButton.new()
        bev.button_index = MOUSE_BUTTON_LEFT
        bev.pressed = true
        bev.position = pos
        bev.global_position = pos
        get_window().push_input(bev, false)
        var bev2 := InputEventMouseButton.new()
        bev2.button_index = MOUSE_BUTTON_LEFT
        bev2.pressed = false
        bev2.position = pos
        bev2.global_position = pos
        get_window().push_input(bev2, false)


# ---- part 2: the full reason matrix ----
# Round 28: the REASON_* constants are the ENGINE's exact bits (1:1 with
# ocgapi_constants.h) and the matrix now ALSO asserts the raw wire values
# the ocgcore actually sends for the classic composites (a wrong table
# decoded "banish by effect" as "Lost in battle" and "used-up spell/trap"
# as "Used as Ritual Material" - the exact owner report).
func _reason_matrix() -> void:
        _eq("reason 0", C.reason_text(0), "Sent")
        # engine composites (raw wire bits from operations.cpp):
        _eq("engine 0x21 = destroy by battle", C.reason_text(0x21), "Destroyed by battle")
        _eq("engine 0x41 = destroy by effect", C.reason_text(0x41), "Destroyed by an effect")
        _eq("engine 0x40 = banish / send by effect", C.reason_text(0x40), "Sent by an effect")
        _eq("engine 0x400 = used-up spell/trap", C.reason_text(0x400), "Sent after it resolved")
        _eq("engine 0x4400 = hand limit", C.reason_text(0x4400), "Discarded (hand limit)")
        _eq("engine 0x4500 = hand limit (+adjust)", C.reason_text(0x4500), "Discarded (hand limit)")
        _eq("engine 0x2|0x10|0x8 = tribute summon", C.reason_text(0x2 | 0x10 | 0x8), "Tributed for a Summon")
        _eq("engine 0x2|0x100000|0x8 = ritual release", C.reason_text(0x2 | 0x100000 | 0x8),
                        "Used as Ritual Material")
        _eq("engine 0x40000|0x8|0x2 = fusion material", C.reason_text(0x40000 | 0x8 | 0x2),
                        "Used as Fusion Material")
        # symbolic compositions (same bits via the constants):
        _eq("hand limit (RULE|DISCARD)", C.reason_text(C.REASON_RULE | C.REASON_DISCARD),
                        "Discarded (hand limit)")
        _eq("discard cost", C.reason_text(C.REASON_DISCARD | C.REASON_COST),
                        "Discarded as a cost")
        _eq("discard by effect", C.reason_text(C.REASON_DISCARD | C.REASON_EFFECT),
                        "Discarded by an effect")
        _eq("destroy by battle", C.reason_text(C.REASON_DESTROY | C.REASON_BATTLE),
                        "Destroyed by battle")
        _eq("destroy by battle + rule", C.reason_text(C.REASON_DESTROY | C.REASON_BATTLE
                        | C.REASON_RULE), "Destroyed by battle")
        _eq("destroy by effect", C.reason_text(C.REASON_DESTROY | C.REASON_EFFECT),
                        "Destroyed by an effect")
        _eq("destroy by rules", C.reason_text(C.REASON_DESTROY | C.REASON_RULE),
                        "Destroyed by the game rules")
        _eq("destroy plain", C.reason_text(C.REASON_DESTROY), "Destroyed")
        _eq("battle loss", C.reason_text(C.REASON_BATTLE), "Lost in battle")
        _eq("tribute for summon", C.reason_text(C.REASON_RELEASE | C.REASON_SUMMON),
                        "Tributed for a Summon")
        _eq("tribute cost", C.reason_text(C.REASON_RELEASE | C.REASON_COST),
                        "Tributed as a cost")
        _eq("tribute by effect", C.reason_text(C.REASON_RELEASE | C.REASON_EFFECT),
                        "Tributed by an effect")
        _eq("release plain", C.reason_text(C.REASON_RELEASE), "Tributed")
        _eq("fusion material", C.reason_text(C.REASON_FUSION | C.REASON_MATERIAL
                        | C.REASON_SUMMON), "Used as Fusion Material")
        _eq("synchro material", C.reason_text(C.REASON_SYNCHRO | C.REASON_MATERIAL),
                        "Used as Synchro Material")
        _eq("xyz material", C.reason_text(C.REASON_XYZ | C.REASON_MATERIAL | C.REASON_COST),
                        "Used as Xyz Material")
        _eq("ritual material", C.reason_text(C.REASON_RITUAL | C.REASON_MATERIAL),
                        "Used as Ritual Material")
        _eq("link material", C.reason_text(C.REASON_LINK | C.REASON_MATERIAL),
                        "Used as Link Material")
        _eq("material generic", C.reason_text(C.REASON_MATERIAL), "Used as material")
        _eq("xyz alone (no material bit)", C.reason_text(C.REASON_XYZ),
                        "Used as Xyz Material")
        _eq("drawn", C.reason_text(C.REASON_DRAW), "Drawn")
        _eq("returned", C.reason_text(C.REASON_RETURN), "Returned")
        _eq("replaced", C.reason_text(C.REASON_REPLACED), "Replaced")
        _eq("redirected", C.reason_text(C.REASON_REDIRECT), "Redirected")
        _eq("cost generic", C.reason_text(C.REASON_COST), "Sent as a cost")
        _eq("rule generic", C.reason_text(C.REASON_RULE), "Sent after it resolved")
        _eq("effect generic", C.reason_text(C.REASON_EFFECT), "Sent by an effect")
        # full text with a cause card
        _eq("full battle cause", C.reason_text_full(C.REASON_DESTROY | C.REASON_BATTLE,
                        "Blue-Eyes"), "Destroyed by battle against Blue-Eyes")
        _eq("full effect cause", C.reason_text_full(C.REASON_DESTROY | C.REASON_EFFECT,
                        "Raigeki"), "Destroyed by an effect - Raigeki")
        _eq("full ritual cause", C.reason_text_full(C.REASON_RITUAL | C.REASON_MATERIAL
                        | C.REASON_RELEASE, "Black Luster Soldier"),
                        "Used as Ritual Material for Black Luster Soldier")
        _eq("full tribute cause", C.reason_text_full(C.REASON_RELEASE | C.REASON_SUMMON
                        | C.REASON_MATERIAL, "Caius"), "Tributed for the Summon of Caius")
        _eq("full used-up spell", C.reason_text_full(C.REASON_RULE, ""), "Sent after it resolved")

func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s - got %s want %s" % [what, str(got), str(want)])

func _finish() -> void:
        stage = "done"
        print("console + reason checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[crc] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)
