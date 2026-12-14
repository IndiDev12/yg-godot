# Headless end-to-end duel scene test (Godot CLI):
#   godot --headless --path . res://tests/TestDuel.tscn
#
# Boots the real Duel scene with the Gem-Knight deck, waits for the first
# prompt, then
#   1. pushes synthetic MOUSE events through the SubViewport input
#      pipeline (hover + click a hand card) - the ACTION PANEL must open
#      (3D picking works; the event timeline's paced playback must have
#      drained first),
#   2. picks "Summon" from that panel, clicks a highlighted monster zone
#      through the mouse pipeline, answers the position prompt,
#   3. auto-plays the rest of the duel for many engine responses
#      (battle, attacks, phases, opponent turns) while counting RETRY
#      loops (broken responses) and core/GDScript errors,
#   4. prints a PASS/FAIL summary.
extends Node

const DECK := "res://deck/Gem-knight.ydk"

var scene: Control
var driver: DuelDriver
var view: DuelView3D
var sub_vp: SubViewport

var frame := 0
var stage := "boot"
var stage_frame := 0
var _end_frame := -1
var _passed := false

var stats := {
        "prompts": 0,
        "responses": 0,
        "retries": 0,
        "messages": 0,
        "summons": 0,
        "battles": 0,
        "turns": 0,
        "errors": 0,
}
var mouse_pick_hits := 0
var menu_opened := false
var zone_pick_hits := 0
var summon_flow_done := false
var _select_rotate := 0
## summon-flow sub-step (paced prompts need sub-stages, not frame counts)
var _flow_step := 0


func _ready() -> void:
        print("[t] test ready")
        # deterministic deck shuffle (the client Fisher-Yates feeds from
        # the global RNG) - a stable hand order keeps the mouse-pick
        # stages reproducible run to run
        seed(20231123)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        print("[t] window size now: ", get_window().size)
        DuelSession.set_config({
                "nickname": "Tester",
                "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path(DECK),
                "mode": (OS.get_environment("DUEL_TEST_MODE")
                                if OS.get_environment("DUEL_TEST_MODE") != ""
                                else "single"),
                # SELF mode feeds a SECOND deck for the opponent side - the
                # exact "player B" configuration (its cards must reach the
                # engine's card database or they all play as type 0)
                "opponent_deck_name": "User-Chimera",
                "opponent_deck_path": ProjectSettings.globalize_path(
                                "res://deck/UserChimera.ydk"),
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
        })
        print("[t] test mode: ", DuelSession.config.get("mode", "single"),
                        " opponent deck: ", DuelSession.config.get("opponent_deck_name", ""))
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        print("[t] duel scene loaded")
        scene = packed.instantiate()
        print("[t] duel scene instantiated")
        get_tree().root.add_child.call_deferred(scene)
        print("[t] duel scene add deferred")
        call_deferred("_hook_up")


func state_hand_size(p: int) -> int:
        return (driver.state.zones[p][preload("res://gdscripts/duel/DuelConstants.gd").LOCATION_HAND] as Array).size()


func state_zone_count(p: int, loc: int) -> int:
        return (driver.state.zones[p][loc] as Array).size()


func _hook_up() -> void:
        driver = scene.driver
        view = scene.view
        sub_vp = scene.sub_viewport
        if driver == null or view == null or sub_vp == null:
                _fail("duel scene did not finish starting (driver/view/viewport missing)")
                return
        driver.message_event.connect(_on_message)
        driver.logs_logged.connect(_on_logs)
        print("[t] hooked up: driver=", driver.running, " view=", view != null)
        _check_prompt_texts()
        stage = "wait_first_prompt"


## Round 27 regression: option / yes-no prompt texts decode through the
## card string tables + strings.conf (the "options need useful
## explanations" report).
func _check_prompt_texts() -> void:
        var sys31 := CardDatabase.get_sys_string(31)
        print("[t] sys string 31: ", sys31)
        if sys31 != "Direct attack?":
                _fail("strings.conf system string 31 wrong: '%s'" % sys31)
                return
        # card-string description: Nightmare-Eyes Restrict (30138615)
        # str1 = "Equip 1 monster your opponent controls to this card as an
        # Equip Spell"; desc = (code << 20) | index
        var desc: int = (30138615 << 20) | 0
        var text := CardDatabase.decode_description(desc)
        print("[t] decoded c30138615 str1: ", text)
        if not text.begins_with("Equip 1 monster"):
                _fail("card string table decode failed: '%s'" % text)
                return
        print("[t] prompt text decodes OK")


func _process(_delta: float) -> void:
        frame += 1
        stage_frame += 1
        if stage == "fail" or stage == "done":
                if _end_frame > 0 and frame > _end_frame:
                        _summary()
                        get_tree().quit(0 if _passed else 1)
                return
        match stage:
                "wait_first_prompt":
                        # wait for the PRESENTED idle prompt (the event
                        # timeline plays the opening first - banners,
                        # staggered draw deals - and only then presents
                        # the prompt UI)
                        if scene != null and not scene._idle_prompt.is_empty():
                                print("[t] first IDLE prompt presented after %d frames" % frame)
                                stage = "mouse_test"
                                stage_frame = 0
                        elif driver != null and not driver.get_pending_prompt().is_empty():
                                var wait_id := int(driver.get_pending_prompt().get("id", -1))
                                if wait_id != 11:  # MSG_SELECT_IDLECMD: let it present
                                        _auto_step()
                        elif stage_frame > 3000:
                                _fail("no idle prompt presented within 3000 frames")
                "mouse_test":
                        if stage_frame == 40:
                                # let the draw / move animations settle first
                                _do_mouse_test()
                        elif stage_frame > 5 and menu_opened:
                                stage = "summon_flow"
                                stage_frame = 0
                        elif stage_frame > 90 and not menu_opened:
                                _fail("mouse click on a hand card did not open the contextual menu")
                "summon_flow":
                        _do_summon_flow()
                "field_click":
                        _do_field_click_test()
                "autoplay":
                        if stage_frame % 2 == 0:
                                _auto_step()
                        var resp_cap := int(OS.get_environment("DUEL_TEST_MAX_RESP"))
                        if stats["responses"] > (resp_cap if resp_cap > 0 else 400) or not driver.running:
                                stage = "done"
                                _finish()


# ------------------------------------------------------------------
# message / log observers
# ------------------------------------------------------------------

func _on_message(e: Dictionary) -> void:
        stats["messages"] += 1
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        match int(e["id"]):
                C.MSG_RETRY:
                        stats["retries"] += 1
                C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING:
                        stats["summons"] += 1
                C.MSG_NEW_TURN:
                        stats["turns"] += 1
                C.MSG_BATTLE, C.MSG_ATTACK:
                        stats["battles"] += 1


func _on_logs(lines: PackedStringArray) -> void:
        for line in lines:
                var tab := line.find("\t")
                var type := line.substr(0, tab).to_int() if tab > 0 else 0
                var text := line.substr(tab + 1) if tab >= 0 else line
                # scriptless-card warnings are expected without a pack
                if type == 0 and not _is_scriptless_warning(text):
                        stats["errors"] += 1
                        print("[core-error] ", text)


func _is_scriptless_warning(text: String) -> bool:
        return text.contains("attempt to call an error function") \
                        or text.begins_with("[string \"c")


# ------------------------------------------------------------------
# stage 1: synthetic mouse events through the SubViewport
# ------------------------------------------------------------------

func _do_mouse_test() -> void:
        print("[t] layout sizes: scene=", scene.size, " splitter=", scene.splitter.size,
                        " pane=", scene.viewport_pane.size, " container=", scene.viewport_container.size,
                        " subvp=", sub_vp.size, " window=", get_window().size)
        var candidates: Array = view._focusable_views()
        if candidates.is_empty():
                print("[t] pending prompt: ", driver.get_pending_prompt())
                print("[t] state hand sizes: ", (state_hand_size(0)), " ", (state_hand_size(1)))
                print("[t] state mzone: ", (state_zone_count(0, 3)))
                _fail("no focusable card views - hand empty?")
                return
        var card: DuelCardView = candidates[0]
        # card position in SubViewport space -> window space through the
        # container rect (the real input path: window -> control picking
        # -> SubViewportContainer -> SubViewport -> 3D picking)
        var sp: Vector2 = view._screen_pos(card)
        var crect: Rect2 = scene.viewport_container.get_global_rect()
        var scale := Vector2(crect.size.x / maxf(1.0, sub_vp.size.x),
                        crect.size.y / maxf(1.0, sub_vp.size.y))
        var pos: Vector2 = crect.position + Vector2(sp.x * scale.x, sp.y * scale.y)
        print("[t] hovering hand card ", card.code, " subvp pos ", sp,
                        " -> window pos ", pos, " container ", crect)
        if not crect.has_point(pos):
                _fail("card projects outside the 3D pane - layout broken")
                return
        var card_view := card as DuelCardView
        var hover_sig_count := 0
        card_view.hovered.connect(func(c, on):
                print("[t] hovered signal: on=", on, " physics_frame=", Engine.get_physics_frames(), " process_frame=", Engine.get_process_frames()))
        _window_mouse(MOUSE_BUTTON_NONE, false, pos)
        # picking is evaluated on PHYSICS frames - wait for a few
        for i in 4:
                await get_tree().physics_frame
        print("[t] after motion 1: hovered=", view.get_hovered(), " at physics ", Engine.get_physics_frames())
        _window_mouse(MOUSE_BUTTON_NONE, false, pos + Vector2(1, 0))
        for i in 4:
                await get_tree().physics_frame
        print("[t] after motion 2: hovered=", view.get_hovered(), " at physics ", Engine.get_physics_frames())
        var hovered = view.get_hovered()
        print("[t] hovered control: ", get_window().gui_get_hovered_control())
        if hovered == null:
                _dump_controls_under(scene, pos)
                print("[t] subvp name: ", sub_vp.name, " physics_object_picking: ", sub_vp.physics_object_picking, " handle_input_locally: ", sub_vp.handle_input_locally, " container mouse_filter: ", scene.viewport_container.mouse_filter)
                # physics-space sanity: does a ray from the camera through
                # the card position hit the card's Area3D?
                var cam := view.camera
                var ray_from: Vector3 = cam.project_ray_origin(sp)
                var ray_dir: Vector3 = cam.project_ray_normal(sp)
                var rq := PhysicsRayQueryParameters3D.create(ray_from, ray_from + ray_dir * 12.0)
                rq.collide_with_areas = true
                var rhit: Dictionary = view.get_world_3d().direct_space_state.intersect_ray(rq)
                print("[t] manual ray hit: ", rhit)
        if hovered != null:
                mouse_pick_hits += 1
        # re-unproject right before clicking (cards animate)
        var pos_now: Vector2 = view._screen_pos(card)
        var crect2: Rect2 = scene.viewport_container.get_global_rect()
        var scale2 := Vector2(crect2.size.x / maxf(1.0, sub_vp.size.x),
                        crect2.size.y / maxf(1.0, sub_vp.size.y))
        pos = crect2.position + Vector2(pos_now.x * scale2.x, pos_now.y * scale2.y)
        _window_mouse(MOUSE_BUTTON_LEFT, true, pos)
        _window_mouse(MOUSE_BUTTON_LEFT, false, pos)
        for i in 4:
                await get_tree().physics_frame
        menu_opened = scene.action_panel != null and scene.action_panel.is_open()
        print("[t] action panel open after click: ", menu_opened)


## Prints every Control in the scene under the given window position.
func _dump_controls_under(root_node: Node, pos: Vector2) -> void:
        print("[t] controls under ", pos, ":")
        _walk_controls(root_node, pos, "")

func _walk_controls(node: Node, pos: Vector2, indent: String) -> void:
        if node is Control:
                var c := node as Control
                var in_rect: bool = c.get_global_rect().has_point(pos)
                var mf: String = ["STOP", "PASS", "IGNORE"][c.mouse_filter]
                if in_rect and c.is_visible_in_tree():
                        print("[t] ", indent, c.name, " filter=", mf,
                                        " rect=", c.get_global_rect())
                if in_rect or c is Container or node is SubViewportContainer or true:
                        for child in c.get_children():
                                _walk_controls(child, pos, indent + "  ")
        else:
                for child in node.get_children():
                        _walk_controls(child, pos, indent + "  ")


## Pushes a mouse event through the ROOT window viewport (the same path
## real user input takes).
func _window_mouse(button: int, pressed: bool, pos: Vector2) -> void:
        var ev: InputEvent
        if button == MOUSE_BUTTON_NONE:
                var motion := InputEventMouseMotion.new()
                motion.position = pos
                motion.global_position = pos
                ev = motion
        else:
                var bev := InputEventMouseButton.new()
                bev.button_index = button as MouseButton
                bev.pressed = pressed
                bev.position = pos
                bev.global_position = pos
                ev = bev
        get_window().push_input(ev, false)


# ------------------------------------------------------------------
# stage 2: summon through the real UI flow (menu -> zone click)
# ------------------------------------------------------------------

func _do_summon_flow() -> void:
        if _flow_step == 0:
                _flow_step = 1
                var menu_card = scene.action_panel._card
                var actions: Array = []
                if menu_card is DuelCardView:
                        actions = scene._build_card_actions(menu_card)
                print("[t] card actions: ", actions.map(func(a): return a.get("id")))
                var found := false
                for a in actions:
                        var aid := str(a.get("id", ""))
                        if aid.begins_with("summon") and not bool(a.get("disabled", false)):
                                found = true
                                scene._on_context_action(aid, menu_card)
                                break
                print("[t] summon action available: ", found)
                if not found:
                        # the clicked card was not summonable (spell hand
                        # order): fall back to whatever the live idle
                        # prompt allows - a monster SET picks a zone the
                        # same way, so the mouse zone-click path still
                        # gets exercised
                        print("[t] fallback: direct idle-command summon/set")
                        var pm: Dictionary = scene._idle_prompt
                        if not (pm.get("summonable", []) as Array).is_empty():
                                driver.respond_command(0, 0)
                        elif not (pm.get("msetable", []) as Array).is_empty():
                                driver.respond_command(3, 0)
                        elif not (pm.get("ssetable", []) as Array).is_empty():
                                driver.respond_command(4, 0)
                        else:
                                summon_flow_done = true
                                stage = "field_click"
                                stage_frame = 0
                                return
                        _flow_step = 1
        elif _flow_step == 1:
                # wait for the paced presentation of the zone prompt (the
                # timeline drains first); timeout falls back to a direct answer
                if scene._place_prompt.is_empty() and stage_frame < 300:
                        return
                _flow_step = 2
                var prompt: Dictionary = driver.get_pending_prompt()
                var C = preload("res://gdscripts/duel/DuelConstants.gd")
                if int(prompt.get("id", -1)) == C.MSG_SELECT_PLACE:
                        var picked := false
                        for key in view._zone_tiles:
                                var tile: Dictionary = view._zone_tiles[key]
                                if bool(tile.get("selectable", false)) \
                                                and int(tile.get("loc", -1)) == C.LOCATION_MZONE:
                                        var wp: Vector3 = (tile["tile"] as MeshInstance3D).position \
                                                        + Vector3(0, 0.06, 0)
                                        var spz: Vector2 = view.camera.unproject_position(wp)
                                        var crect: Rect2 = scene.viewport_container.get_global_rect()
                                        var scalez := Vector2(crect.size.x / maxf(1.0, sub_vp.size.x),
                                                        crect.size.y / maxf(1.0, sub_vp.size.y))
                                        var pos: Vector2 = crect.position + Vector2(spz.x * scalez.x, spz.y * scalez.y)
                                        print("[t] clicking selectable zone ", key, " at window pos ", pos)
                                        _window_mouse(MOUSE_BUTTON_LEFT, true, pos)
                                        _window_mouse(MOUSE_BUTTON_LEFT, false, pos)
                                        zone_pick_hits += 1
                                        picked = true
                                        break
                        if not picked:
                                print("[t] no highlighted mzone tile - answering directly")
                                _pick_zone(prompt)
                else:
                        print("[t] pending prompt after summon: ", prompt.get("id", -1))
        elif _flow_step == 2:
                # position prompt (waited for like the zone prompt - paced flow)
                var prompt2: Dictionary = driver.get_pending_prompt()
                var C2 = preload("res://gdscripts/duel/DuelConstants.gd")
                if int(prompt2.get("id", -1)) == C2.MSG_SELECT_POSITION:
                        var positions := int(prompt2["positions"])
                        var pick: int
                        if positions & C2.POS_FACEUP_ATTACK:
                                pick = C2.POS_FACEUP_ATTACK
                        elif positions & C2.POS_FACEDOWN_ATTACK:
                                pick = C2.POS_FACEDOWN_ATTACK
                        else:
                                pick = positions & -positions
                        driver.respond_i32(pick)
                        print("[t] position answered: ", pick)
                elif not prompt2.is_empty() and int(prompt2.get("id", -1)) != C2.MSG_SELECT_PLACE:
                        print("[t] pending prompt after zone pick: ", prompt2.get("id", -1))
                summon_flow_done = true
                stage = "field_click"
                stage_frame = 0


# ------------------------------------------------------------------
# stage 2b: FIELD card click (round 27 regression - "cannot interact
# with field's cards"): the summoned monster must hover, click and
# open its action panel through the real mouse pipeline. The zone
# tiles' colliders sit BELOW the card colliders now, so the pick ray
# reaches the CARD (before, the tile collider ate every click).
# ------------------------------------------------------------------

var field_click_done := false
var field_menu_opened := false
var field_hover_hit := false

func _do_field_click_test() -> void:
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        # wait for the next presented idle/battle prompt (the summon
        # animations + any effect prompts play first); non-idle prompts
        # that pop up mid-flow are auto-answered so the duel keeps
        # moving toward the next idle prompt
        if scene._idle_prompt.is_empty() and scene._battle_prompt.is_empty():
                var pending: Dictionary = driver.get_pending_prompt()
                if not pending.is_empty() \
                                and int(pending.get("id", -1)) != 11 \
                                and int(pending.get("id", -1)) != 10 \
                                and stage_frame % 30 == 0:
                        _auto_step_only(pending)
                if stage_frame < 900:
                        return
                print("[t] no idle/battle prompt after the summon - skipping field click")
                field_click_done = true
                stage = "autoplay"
                stage_frame = 0
                return
        if stage_frame < 75:
                return
        # the self-mode perspective swing can still be running (the camera
        # parks at a lifted mid-orbit pose): retry until a field card
        # projects INSIDE the window, up to ~15s
        var target := _find_in_window_field_card()
        if target == null:
                if stage_frame < 900:
                        return
                print("[t] no field card in window - positions: ")
                print("[t]    camera=", view.camera.global_position,
                                " dist_fit=", view._camera_state().get("dist", 0.0))
                for con in 2:
                        for loc_f in [C.LOCATION_MZONE, C.LOCATION_SZONE]:
                                for card in driver.state.zones[con][loc_f]:
                                        if card == null:
                                                continue
                                        var vd: DuelCardView = view._views.get(card, null)
                                        if vd == null:
                                                continue
                                        print("[t]    c", card.code, " con=", con, " loc=", loc_f,
                                                        " subvp=", view._screen_pos(vd),
                                                        " perspective=", view.perspective)
                print("[t] no field card to click - skipped")
                stage = "autoplay"
                stage_frame = 0
                return
        _do_field_click_now(target)


## Any field card (mzone / szone) whose projection lands inside the
## window (the self-mode camera swing makes the first samples miss).
func _find_in_window_field_card() -> DuelCardView:
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        var crect_f: Rect2 = scene.viewport_container.get_global_rect()
        var scale_f := Vector2(crect_f.size.x / maxf(1.0, sub_vp.size.x),
                        crect_f.size.y / maxf(1.0, sub_vp.size.y))
        for con in [driver.local_player, 1 - driver.local_player]:
                for loc_f in [C.LOCATION_MZONE, C.LOCATION_SZONE]:
                        for card in driver.state.zones[con][loc_f]:
                                if card == null:
                                        continue
                                var v: DuelCardView = view._views.get(card, null)
                                if v == null or not v.clickable:
                                        continue
                                var sp_t: Vector2 = view._screen_pos(v)
                                var wpos: Vector2 = crect_f.position + Vector2(
                                                sp_t.x * scale_f.x, sp_t.y * scale_f.y)
                                if get_window().get_visible_rect().has_point(wpos):
                                        return v
        return null


## Answers ONE non-idle prompt (keeps the field-click wait flowing
## without consuming the idle prompt the test needs presented).
func _auto_step_only(prompt: Dictionary) -> void:
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        match int(prompt["id"]):
                C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN:
                        driver.respond_i32(1)
                C.MSG_SELECT_OPTION:
                        driver.respond_i32(0)
                C.MSG_SELECT_CHAIN:
                        driver.respond_i32(-1 if not bool(prompt.get("forced", false)) else 0)
                _:
                        _auto_step()


## The actual field-card mouse test (hover + click + action panel).
## Runs ONCE (the async physics waits re-enter _process, so a guard
## flag keeps the single invocation).
var _field_click_started := false


func _do_field_click_now(target: DuelCardView) -> void:
        if _field_click_started:
                return
        _field_click_started = true
        field_click_done = true
        print("[t] field click target: card ", target.code, " loc ", target.loc,
                        " seq ", target.seq, " con ", target.con)
        var sp: Vector2 = view._screen_pos(target)
        var crect: Rect2 = scene.viewport_container.get_global_rect()
        var scale := Vector2(crect.size.x / maxf(1.0, sub_vp.size.x),
                        crect.size.y / maxf(1.0, sub_vp.size.y))
        var pos: Vector2 = crect.position + Vector2(sp.x * scale.x, sp.y * scale.y)
        print("[t] field card subvp pos ", sp, " -> window pos ", pos)
        # hover
        _window_mouse(MOUSE_BUTTON_NONE, false, pos)
        for i in 4:
                await get_tree().physics_frame
        var hovered = view.get_hovered()
        if hovered != null:
                field_hover_hit = true
        print("[t] field hover: ", hovered != null,
                        " (manual ray: ", _ray_hits_card(target), ")")
        # click
        _window_mouse(MOUSE_BUTTON_LEFT, true, pos)
        _window_mouse(MOUSE_BUTTON_LEFT, false, pos)
        for i in 4:
                await get_tree().physics_frame
        if scene.action_panel != null:
                if scene.action_panel.is_open():
                        field_menu_opened = true
                        var acts: Array = scene._build_card_actions(target)
                        print("[t] field card actions: ", acts.map(func(a): return a.get("id")))
                        scene.action_panel.close()
                else:
                        print("[t] field click did NOT open the action panel - ",
                                        "actions for the card: ", scene._build_card_actions(target).size())
        print("[t] field click result: hovered=", field_hover_hit,
                        " panel=", field_menu_opened)
        stage = "autoplay"
        stage_frame = 0


## Manual physics ray from the camera through the card's screen
## position - hits the card's own Area3D? (diagnostic when the pick
## misses: shows which collider won the ray)
func _ray_hits_card(target: DuelCardView) -> bool:
        var cam := view.camera
        if cam == null:
                return false
        var sp: Vector2 = view._screen_pos(target)
        var from: Vector3 = cam.project_ray_origin(sp)
        var dir: Vector3 = cam.project_ray_normal(sp)
        var rq := PhysicsRayQueryParameters3D.create(from, from + dir * 80.0)
        rq.collide_with_areas = true
        rq.collide_with_bodies = false
        var hit: Dictionary = view.get_world_3d().direct_space_state.intersect_ray(rq)
        if hit.is_empty():
                return false
        return hit.get("collider") == target._area


# ------------------------------------------------------------------
# stage 3: autoplay the duel to exercise every message/response
# ------------------------------------------------------------------

func _auto_step() -> void:
        if driver == null or not driver.running:
                return
        var prompt: Dictionary = driver.get_pending_prompt()
        if prompt.is_empty():
                return
        stats["prompts"] += 1
        print("[p] #", stats["prompts"], " id=", int(prompt.get("id", -1)),
                        " turn=", stats["turns"], " t=", Time.get_ticks_msec(),
                        " retries=", stats["retries"])
        if stats["prompts"] > 112:
                print("[p] full: ", prompt)
        if stats["prompts"] >= 26:
                print("[p] detail #", stats["prompts"], ": ", prompt)
        if stats["prompts"] % 25 == 0:
                print("[t] progress: ", stats["prompts"], " prompts, ", stats["messages"],
                                " messages, retries ", stats["retries"], ", last id ",
                                int(prompt.get("id", -1)), " turn ", stats["turns"])
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        match int(prompt["id"]):
                C.MSG_SELECT_IDLECMD:
                        stats["responses"] += 1
                        var summonable: Array = prompt.get("summonable", [])
                        var settable: Array = prompt.get("settable", [])
                        var activatable: Array = prompt.get("activatable", [])
                        var i: int = stats["responses"]
                        if not summonable.is_empty() and i % 3 == 0:
                                driver.respond_command(0, 0)
                        elif not settable.is_empty() and i % 3 == 1:
                                driver.respond_command(4, 0)  # sset (t=4), not mset
                        elif not activatable.is_empty() and i % 3 == 2:
                                driver.respond_command(5, 0)
                        elif bool(prompt.get("to_bp", false)):
                                driver.respond_command(6, 0)
                        elif bool(prompt.get("to_ep", false)):
                                driver.respond_command(7, 0)
                        else:
                                driver.respond_command(7, 0)
                C.MSG_SELECT_BATTLECMD:
                        stats["responses"] += 1
                        var attackable: Array = prompt.get("attackable", [])
                        if not attackable.is_empty():
                                driver.respond_command(1, 0)
                        elif bool(prompt.get("to_m2", false)):
                                driver.respond_command(2, 0)
                        elif bool(prompt.get("to_ep", false)):
                                driver.respond_command(3, 0)
                        else:
                                driver.respond_i32(-1)
                C.MSG_SELECT_CARD:
                        stats["responses"] += 1
                        var cards: Array = prompt["cards"]
                        var n := clampi(int(prompt.get("min", 1)), 0, cards.size())
                        var indices: Array[int] = []
                        for j in n:
                                indices.append((_select_rotate + j) % maxi(1, cards.size()))
                        if bool(prompt.get("retry", false)):
                                _select_rotate += 1
                        driver.respond_card_indices(indices)
                C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
                        stats["responses"] += 1
                        # try the REAL UI path first: mouse-click a
                        # highlighted zone tile in the 3D view
                        if _click_zone_via_mouse():
                                zone_pick_hits += 1
                        else:
                                _pick_zone(prompt)
                C.MSG_SELECT_POSITION:
                        stats["responses"] += 1
                        var positions := int(prompt["positions"])
                        var pick: int
                        if positions & C.POS_FACEUP_ATTACK:
                                pick = C.POS_FACEUP_ATTACK
                        elif positions & C.POS_FACEDOWN_ATTACK:
                                pick = C.POS_FACEDOWN_ATTACK
                        elif positions & C.POS_FACEUP_DEFENSE:
                                pick = C.POS_FACEUP_DEFENSE
                        else:
                                pick = positions & -positions
                        driver.respond_i32(pick)
                C.MSG_SELECT_YESNO, C.MSG_SELECT_EFFECTYN:
                        stats["responses"] += 1
                        driver.respond_i32(1)
                C.MSG_SELECT_OPTION:
                        stats["responses"] += 1
                        driver.respond_i32(0)
                C.MSG_SELECT_CHAIN:
                        stats["responses"] += 1
                        # forced chains cannot be cancelled - -1 would be
                        # rejected and RETRY-loop the engine
                        if bool(prompt.get("forced", false)) and not (prompt.get("chains", []) as Array).is_empty():
                                driver.respond_i32(0)
                        else:
                                driver.respond_i32(-1)
                C.MSG_SELECT_TRIBUTE:
                        stats["responses"] += 1
                        var tcards: Array = prompt["cards"]
                        var tn := clampi(int(prompt.get("min", 1)), 0, tcards.size())
                        var tindices: Array[int] = []
                        for j in tn:
                                tindices.append(j)
                        driver.respond_card_indices(tindices)
                C.MSG_SELECT_SUM:
                        stats["responses"] += 1
                        var scards: Array = prompt["cards"]
                        var sn := clampi(int(prompt.get("min", 1)), 0, scards.size())
                        var sindices: Array[int] = []
                        for j in sn:
                                sindices.append(j)
                        driver.respond_sum(sindices)
                C.MSG_SORT_CHAIN, C.MSG_SORT_CARD:
                        stats["responses"] += 1
                        driver.respond_i32(-1)
                _:
                        stats["responses"] += 1
                        scene._auto_fallback_prompt(prompt)


## Clicks the first highlighted zone tile through the window mouse
## pipeline (the same path a real click takes). Returns true when a
## tile was clicked.
func _click_zone_via_mouse() -> bool:
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        for key in view._zone_tiles:
                var tile: Dictionary = view._zone_tiles[key]
                if not bool(tile.get("selectable", false)):
                        continue
                if int(tile.get("loc", -1)) != C.LOCATION_MZONE                                 and int(tile.get("loc", -1)) != C.LOCATION_SZONE:
                        continue
                var tile_node: MeshInstance3D = tile["tile"]
                if tile_node == null:
                        continue
                var wp: Vector3 = tile_node.position + Vector3(0, 0.06, 0)
                var sp: Vector2 = view.camera.unproject_position(wp)
                var crect: Rect2 = scene.viewport_container.get_global_rect()
                var scale := Vector2(crect.size.x / maxf(1.0, sub_vp.size.x),
                                crect.size.y / maxf(1.0, sub_vp.size.y))
                var pos: Vector2 = crect.position + Vector2(sp.x * scale.x, sp.y * scale.y)
                if not crect.has_point(pos):
                        continue
                _window_mouse(MOUSE_BUTTON_NONE, false, pos)
                _window_mouse(MOUSE_BUTTON_LEFT, true, pos)
                _window_mouse(MOUSE_BUTTON_LEFT, false, pos)
                print("[t] zone clicked via mouse: ", key)
                return true
        return false


func _pick_zone(prompt: Dictionary) -> void:
        var flag := int(prompt.get("flag", 0))
        var count := int(prompt.get("count", 1))
        var asked := int(prompt.get("player", 0))
        var C = preload("res://gdscripts/duel/DuelConstants.gd")
        var picks: Array = []
        for region: int in 4:
                var loc: int = C.LOCATION_MZONE if region % 2 == 0 else C.LOCATION_SZONE
                var maxseq := 7 if region % 2 == 0 else 8
                for seq in maxseq:
                        var con: int = asked if region < 2 else 1 - asked
                        var bit: int = seq if loc == C.LOCATION_MZONE else 8 + seq
                        if con != asked:
                                bit += 16
                        if (flag & (1 << bit)) == 0:
                                picks.append({"con": con, "loc": loc, "seq": seq})
                                if picks.size() >= count:
                                        break
                if picks.size() >= count:
                        break
        if picks.is_empty():
                driver.respond_i32(-1)
        else:
                driver.respond_places(picks)


# ------------------------------------------------------------------
# summary
# ------------------------------------------------------------------

func _finish() -> void:
        _end_frame = frame + 30
        var desyncs := 0
        var debug_entries := 0
        if driver != null and driver.debug != null:
                desyncs = driver.debug.mirror_desyncs
                debug_entries = driver.debug.entries.size()
        # a couple of rejected picks are legitimate with scripted cards
        # (the auto-player's choices are not always what a Lua effect
        # wants); real failures are error storms or no progress
        _passed = stats["retries"] <= 8 and stats["prompts"] > 10 \
                        and menu_opened and stats["errors"] == 0 \
                        and desyncs == 0
        print("")
        print("=== DUEL SCENE TEST SUMMARY ===")
        print("frames: ", frame)
        print("messages seen: ", stats["messages"])
        print("prompts answered: ", stats["prompts"], " responses: ", stats["responses"])
        print("MSG_RETRY loops: ", stats["retries"])
        print("summon events: ", stats["summons"], " battle events: ", stats["battles"])
        print("turns: ", stats["turns"])
        print("core errors: ", stats["errors"])
        print("MIRROR DESYNCS: ", desyncs, " (must be 0 - R17)")
        print("debug entries recorded: ", debug_entries)
        print("mouse hover pick: ", (mouse_pick_hits > 0))
        print("context menu via mouse: ", menu_opened)
        print("zone pick via mouse: ", zone_pick_hits)
        print("summon flow: ", summon_flow_done)
        print("FIELD card click: ", field_menu_opened,
                        " hover: ", field_hover_hit, " (round 27)")


func _summary() -> void:
        if _passed:
                print("RESULT: PASS")
        else:
                print("RESULT: FAIL")


func _fail(reason: String) -> void:
        print("[t] FAIL: ", reason)
        stage = "fail"
        _finish()
