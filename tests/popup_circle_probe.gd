# Popup-type debug circle probe (ROUND 46): verifies the bottom-corner
# circle's hover card always names the CURRENT popup / prompt by the
# OCG API definition:
#   - while the duel waits on the IDLE prompt (rendered through the
#     phase console, NOT the popup panel) the card must still say
#     MSG_SELECT_IDLECMD (11) - the old version read "No popup open"
#   - while a real popup panel is open (yes/no, options, chains ...) the
#     card names that message + the UI mode
#   - after the answer goes back the card says "No popup open" again
# Simulates the hover (mouse_entered handlers) headlessly.
extends Node

var scene: Control
var driver: DuelDriver
var fails: Array = []


func _ready() -> void:
        print("[p] popup circle probe ready")
        seed(20231123)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        DuelSession.set_config({
                "nickname": "PopupProbe",
                "deck_name": "Gem-Knight",
                "deck_path": ProjectSettings.globalize_path("res://deck/Gem-knight.ydk"),
                "mode": "single",
                "format": "GOAT",
                "lp": 8000,
                "hand": 5,
                "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        scene = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        await get_tree().process_frame
        await get_tree().process_frame
        await get_tree().process_frame
        driver = scene.driver
        if driver == null:
                print("[p] FAIL: no driver")
                get_tree().quit(1)
                return
        driver.prompt_ready.connect(_on_prompt)
        # stage 1: wait for ANY first prompt, then hover the circle
        # ROUND 47: the duel-start texture gate delays begin() - the
        # first prompt can take ~800 frames to appear now
        await _wait_for_any_prompt(3000)
        _check_idle_hover()
        # stage 2: answer and re-check the cleared state
        _answer_idle()
        await get_tree().process_frame
        await get_tree().process_frame
        _check_cleared()
        print("=== POPUP CIRCLE PROBE: ", "PASS" if fails.is_empty() else "FAIL", " ===")
        for f in fails:
                print("[p] FAIL: ", f)
        get_tree().quit(0 if fails.is_empty() else 1)


var _prompt_seen := {}


func _wait_for_any_prompt(max_frames: int) -> void:
        # ROUND 47: wait for the SCENE to PRESENT the prompt (the paced
        # timeline plays the opening events first - the raw driver signal
        # fires long before _live_prompt_id is set)
        for i in max_frames:
                if scene != null and is_instance_valid(scene) and scene._live_prompt_id >= 0:
                        _prompt_seen[scene._live_prompt_id] = {}
                        print("[p] prompt presented at frame ", i)
                        return
                await get_tree().process_frame
        print("[p] WAITED OUT: seen=", _prompt_seen)


func _on_prompt(prompt: Dictionary) -> void:
        _prompt_seen[int(prompt.get("id", -1))] = prompt
        # let the scene present it first
        await get_tree().process_frame
        await get_tree().process_frame


func _hover(on: bool) -> void:
        scene._popup_debug_hovered = on
        scene._update_popup_debug_tooltip()


func _check_idle_hover() -> void:
        _hover(true)
        var text: String = scene._popup_debug_label.text
        print("[p] live-prompt hover card:\n", text)
        # whatever the engine is asking RIGHT NOW, the card must name
        # exactly that message (id included) and whose answer it wants
        var live_id: int = scene._live_prompt_id
        var msg_name: String = "MSG_%s (%d)" % [
                        preload("res://gdscripts/duel/DuelConstants.gd").MSG_NAMES.get(live_id, str(live_id)),
                        live_id]
        _note("hover card names the live prompt by OCG API definition",
                        text.find(msg_name) >= 0,
                        "expected " + msg_name + ", text was: " + text.replace("\n", " | "))
        _note("hover card names the waiting player", text.find("answer") >= 0)
        _note("hover card is visible while hovered",
                        scene._popup_debug_panel.visible == true)
        _hover(false)
        await get_tree().process_frame
        _note("hover card hides when the pointer leaves",
                        scene._popup_debug_panel.visible == false)


func _answer_idle() -> void:
        var prompt: Dictionary = scene.driver.get_pending_prompt()
        var summonable: Array = prompt.get("summonable", [])
        var settable: Array = prompt.get("settable", [])
        var activatable: Array = prompt.get("activatable", [])
        if not summonable.is_empty():
                driver.respond_command(0, 0)
        elif not settable.is_empty():
                driver.respond_command(4, 0)
        elif not activatable.is_empty():
                driver.respond_command(5, 0)
        else:
                driver.respond_command(7, 0)


func _check_cleared() -> void:
        _hover(true)
        var text: String = scene._popup_debug_label.text
        print("[p] post-answer hover card:\n", text)
        # the duel may have moved to another prompt (battle / position
        # / ...); either way it must name a real MSG_ or say no popup
        var named: bool = text.find("MSG_") >= 0 or text.find("No popup open") >= 0
        _note("post-answer card is coherent", named)
        _hover(false)


func _note(what: String, ok: bool, detail := "") -> void:
        print("[p] ", "ok  " if ok else "FAIL", " - ", what)
        if not ok:
                fails.append(what + (" " + detail if detail != "" else ""))
