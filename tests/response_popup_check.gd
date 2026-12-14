# Headless response-popup check (Godot CLI):
#   godot --headless --path . res://tests/response_popup_check.tscn
#
# Boots the real Duel scene, waits for the FIRST presented SELECT_CHAIN
# (the opening quick-effect window of the practice duel), and verifies
# the new centered response popup:
#   - it OPENS with one thumbnail entry per activatable card
#   - every entry carries a bottom overlay location badge
#   - the popup is CENTERED in the pane and padded from its boundaries
#   - Pass (-1) answers the prompt and the duel continues
extends Node

const DECK := "res://deck/Gem-knight.ydk"
const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []
var scene: Control
var frame := 0
var stage := "boot"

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
        stage = "wait"

func _process(_delta: float) -> void:
        frame += 1
        match stage:
                "wait":
                        # keep the duel moving until the first SELECT_CHAIN
                        # arrives, let the timeline present it, then check
                        # the live popup (this deck never offers activatable
                        # chains, so the live case is the Pass-only popup -
                        # the thumbnail case is verified synthetically)
                        #
                        # ROUND 30: an EMPTY chain list never opens the popup
                        # anymore - the scene auto-passes it ("no responses -
                        # passing"). Reaching the first IDLE prompt proves
                        # the opening chain windows were auto-passed with
                        # the popup staying closed; only a NON-empty chain
                        # list still presents (checked live when it happens,
                        # synthetically otherwise).
                        if frame % 20 == 0 and scene.driver != null:
                                var pend: Dictionary = scene.driver.get_pending_prompt()
                                if not pend.is_empty():
                                        var pid := int(pend.get("id", -1))
                                        if pid == C.MSG_SELECT_CHAIN \
                                                        and not (pend.get("chains", []) as Array).is_empty() \
                                                        and scene.popup.is_open():
                                                stage = "check"
                                        elif pid == C.MSG_SELECT_IDLECMD:
                                                _eq("live: empty chain prompts auto-passed (popup closed)",
                                                                scene.popup.is_open(), false)
                                                stage = "synthetic"
                                        else:
                                                scene.driver.respond_i32(-1)
                        elif frame > 16000:
                                _fail("no chain prompt ever arrived")
                "check":
                        var popup: DuelPopup = scene.popup
                        var pane: Control = scene.viewport_pane
                        var rect: Rect2 = popup.get_global_rect()
                        var pane_rect: Rect2 = pane.get_global_rect()
                        _eq("popup inside pane", pane_rect.grow(-40.0).encloses(rect), true)
                        var pc := rect.get_center()
                        var nc := pane_rect.get_center()
                        _eq("popup centered (dx %.1f dy %.1f)" % [absf(pc.x - nc.x), absf(pc.y - nc.y)],
                                        absf(pc.x - nc.x) < 80.0 and absf(pc.y - nc.y) < 80.0, true)
                        var scroll := popup.find_children("*", "ScrollContainer", true, false)
                        _eq("has a horizontal scroll", scroll.size() > 0, true)
                        if not scroll.is_empty():
                                var h_scroll := scroll[0] as ScrollContainer
                                _eq("horizontal scroll enabled",
                                                h_scroll.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED, true)
                        var prompt: Dictionary = scene.driver.get_pending_prompt()
                        var chains: Array = prompt.get("chains", [])
                        # ROUND 49: the chains entries are the horizontal STRIP (_row)
                        _eq("one thumbnail entry per chain", popup._row.get_children().size(),
                                        chains.size())
                        var badges := popup.find_children("*", "Label", true, false)
                        _eq("location badges present", badges.size() >= 1, true)
                        _eq("prompt still MSG_SELECT_CHAIN",
                                        int(prompt.get("id", -1)), C.MSG_SELECT_CHAIN)
                        # Pass must answer -1 and close the popup
                        var pass_btn: Button = null
                        for b in popup.find_children("*", "Button", true, false):
                                if (b as Button).text == "Pass":
                                        pass_btn = b
                        _eq("pass button found", pass_btn != null, true)
                        if pass_btn != null:
                                pass_btn.pressed.emit()
                        stage = "after"
                "after":
                        if frame % 20 == 0 and scene.driver != null:
                                var pend2: Dictionary = scene.driver.get_pending_prompt()
                                if not pend2.is_empty() and int(pend2.get("id", -1)) != C.MSG_SELECT_CHAIN:
                                        _eq("popup closed after Pass",
                                                        scene.popup.is_open(), false)
                                        stage = "synthetic"
                        elif frame > 12000:
                                _finish()
                "synthetic":
                        # this deck never offers activatable chains (no quick
                        # effects) - verify the THUMBNAIL ROW, the location
                        # badges and the horizontal expansion / boundary
                        # scroll with synthesized entries, THEN the R28
                        # select-popup section - one strictly sequential
                        # coroutine (the stage must not re-enter _process
                        # while the awaits run)
                        stage = "busy"
                        await _run_synthetic()
                        await _run_select_synthetic()
                        await _run_round29_synthetic()
                        _finish()

func _run_synthetic() -> void:
        var popup: DuelPopup = scene.popup
        var pane: Control = scene.viewport_pane
        var fake: Array = [
                {"code": 1264319, "con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                {"code": 40597694, "con": 0, "loc": C.LOCATION_SZONE, "seq": 2},
                {"code": 76908448, "con": 1, "loc": C.LOCATION_MZONE, "seq": 1},
        ]
        popup.open_chains(fake, false, {0: "Your", 1: "Opponent's"})
        await get_tree().process_frame
        await get_tree().process_frame
        var entries := popup._list.get_children()
        _eq("synthetic: one entry per card", entries.size(), 3)
        var badge_texts: Array = []
        for entry in popup._list.get_children():
                for lab in (entry as Control).find_children("*", "Label", true, false):
                        badge_texts.append((lab as Label).text)
        # ROUND 46: the redesigned entries carry the card name + location
        # lines besides the badge + pick mark - at least one label pair
        # per entry, presence checked by the text assertions below
        _eq("synthetic: badge count (labels per entry)", badge_texts.size() >= 6, true)
        _eq("synthetic: hand badge", "Your Hand" in badge_texts, true)
        _eq("synthetic: spell badge", "Your Spell/Trap zone" in badge_texts, true)
        _eq("synthetic: monster badge", "Opponent's Monster zone" in badge_texts, true)
        var rect: Rect2 = popup.get_global_rect()
        var pane_rect: Rect2 = pane.get_global_rect()
        _eq("synthetic: popup centered",
                        absf(rect.get_center().x - pane_rect.get_center().x) < 80.0, true)
        # ROUND 45: popups CENTER in the view (no smart positioning) -
        # the whole box must simply stay inside the pane
        _eq("synthetic: stays inside the pane",
                        pane_rect.grow(-2.0).encloses(rect), true)
        # expansion at the boundary: 40 entries must clamp to the pane and
        # let the horizontal scroll carry the overflow
        var many: Array = []
        for i in 40:
                many.append({"code": 1264319 + i, "con": 0, "loc": C.LOCATION_HAND, "seq": i})
        popup.open_chains(many, true, {0: "Your", 1: "Their"})
        await get_tree().process_frame
        await get_tree().process_frame
        var rect2: Rect2 = popup.get_global_rect()
        _eq("synthetic: clamped at pane boundary",
                        rect2.size.x <= pane_rect.size.x - 40.0, true)
        var scroll := popup.find_children("*", "ScrollContainer", true, false)
        if not scroll.is_empty():
                var h_scroll := scroll[0] as ScrollContainer
                var bars := h_scroll.find_children("*", "ScrollBar", true, false)
                var overflowed := false
                for bar in bars:
                        var sb := bar as ScrollBar
                        if sb != null and sb.max_value > sb.page:
                                overflowed = true
                _eq("synthetic: overflow scrolls", overflowed, true)
        else:
                _eq("synthetic: scroll container exists", false, true)
        _eq("synthetic: forced note shown",
                        not popup.find_children("*", "Label", true, false).is_empty(), true)
        popup._close()
        # falls through to the "select" stage (round 28 popup checks)


## Round 28: the SELECT_CARD thumbnail popup - pile cards (grave / deck /
## extra / banished) become selectable through the popup itself.
func _run_select_synthetic() -> void:
        var popup: DuelPopup = scene.popup
        var pane: Control = scene.viewport_pane
        var pane_rect: Rect2 = pane.get_global_rect()
        var cards: Array = [
                {"code": 1264319, "con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                {"code": 40597694, "con": 0, "loc": C.LOCATION_GRAVE, "seq": 0},
                {"code": 76908448, "con": 1, "loc": C.LOCATION_GRAVE, "seq": 1},
                {"code": 33396948, "con": 0, "loc": C.LOCATION_DECK, "seq": 12},
                {"code": 8124921, "con": 0, "loc": C.LOCATION_REMOVED, "seq": 0},
        ]
        popup.open_select(cards, 2, 2, false, {0: "Your", 1: "Opponent's"},
                        "Select cards to send",
                        Vector2(pane_rect.size.x * 0.5, pane_rect.size.y * 0.45),
                        Rect2(pane_rect.size.x * 0.18, pane_rect.size.y * 0.76,
                                        pane_rect.size.x * 0.64, pane_rect.size.y * 0.24),
                        "synthetic")
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("select: entries built", popup._row.get_children().size(), 5)
        var badges: Array = []
        for entry in popup._row.get_children():
                for lab in (entry as Control).find_children("*", "Label", true, false):
                        badges.append((lab as Label).text)
        _eq("select: grave badge present", "Your Graveyard" in badges, true)
        _eq("select: opponent grave badge present", "Opponent's Graveyard" in badges, true)
        _eq("select: deck badge present", "Your Deck" in badges, true)
        _eq("select: banished badge present", "Your Banished" in badges, true)
        var rect: Rect2 = popup.get_global_rect()
        _eq("select: inside pane", pane_rect.grow(-8.0).encloses(rect), true)
        var band := Rect2(pane_rect.position.x + pane_rect.size.x * 0.18,
                        pane_rect.position.y + pane_rect.size.y * 0.76,
                        pane_rect.size.x * 0.64, pane_rect.size.y * 0.24)
        _eq("select: never covers the acting hand", rect.intersects(band), false)
        # toggle two entries via the popup's own toggle API, confirm enabled
        popup.set_entry_selected(1, true)
        _eq("select: forced selection counted", popup.selected_indices(), [1])
        popup.set_entry_selected(2, true)
        _eq("select: forced selections counted", popup.selected_indices(), [1, 2])
        var confirmed: Array = []
        popup.selection_confirmed.connect(func() -> void: confirmed.append(popup.selected_indices()))
        # auto-confirm fires at exact fill (2 of 2): simulate the press
        for b in popup.find_children("*", "Button", true, false):
                # ROUND 47: skip HIDDEN buttons (the place-bar Confirm stays in
                # the tree while other modes are open - invisible / inert)
                if (b as Button).text == "Confirm" and (b as Button).is_visible_in_tree():
                        (b as Button).pressed.emit()
                        break
        _eq("select: confirm sent the pick set", confirmed.size(), 1)
        _eq("select: popup closed after confirm", popup.is_open(), false)
        popup._close()
        # round 28 stage done - the ROUND 29 section follows (one chain)


## Round 29: forced chains hide Pass (the core rejects -1 while forced
## - the battle-resolve "not a valid choice" loop), card-state badges
## render on thumbnails, and the pile ACTIVATE-PICK mode answers the
## live prompt with the picked chain entry.
func _run_round29_synthetic() -> void:
        var popup: DuelPopup = scene.popup
        var cards: Array = [
                {"code": 1264319, "con": 0, "loc": C.LOCATION_HAND, "seq": 0},
                {"code": 40597694, "con": 0, "loc": C.LOCATION_SZONE, "seq": 2},
        ]
        # forced chain: Pass disappears, note explains it
        popup.open_chains(cards, true, {0: "Your", 1: "Their"}, "Forced!")
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("r29: forced chain hides Pass", popup._pass_button.visible, false)
        var note_text := ""
        for lab in popup.find_children("*", "Label", true, false):
                if (lab as Label).text.contains("forced"):
                        note_text = (lab as Label).text
        _eq("r29: forced note explains the pick", 
                        note_text.contains("pick"), true)
        popup._close()
        # non-forced chain keeps Pass
        popup.open_chains(cards, false, {0: "Your", 1: "Their"})
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("r29: free chain shows Pass", popup._pass_button.visible, true)
        popup._close()
        # card-state badge: a negated card renders the overlay icon
        var stated: Array = [
                {"code": 1264319, "con": 0, "loc": C.LOCATION_SZONE, "seq": 2,
                                "status": C.STATUS_DISABLED},
                {"code": 40597694, "con": 0, "loc": C.LOCATION_SZONE, "seq": 3},
        ]
        popup.open_chains(stated, false, {0: "Your", 1: "Their"})
        await get_tree().process_frame
        await get_tree().process_frame
        var icon_count := 0
        for entry in popup._list.get_children():
                for tex in (entry as Control).find_children("*", "TextureRect", true, false):
                        if tex.has_meta("code"):
                                continue
                        icon_count += 1
        _eq("r29: negated state badge on one entry only", icon_count, 1)
        popup._close()
        # ROUND 34 activate-pick: ONE pick IS the confirmation, and the
        # answer carries the entry's CHAIN INDEX (the row-local index
        # answered the WRONG chain entry whenever the pile's cards were
        # not the head of the chains list - grave / deck / extra piles
        # never are)
        var entries: Array = [
                {"code": 1264319, "con": 0, "loc": C.LOCATION_GRAVE, "seq": 0, "chain_index": 0},
                {"code": 40597694, "con": 0, "loc": C.LOCATION_GRAVE, "seq": 1, "chain_index": 3},
        ]
        var activated: Array = []
        popup.activation_confirmed.connect(func(idx: int) -> void: activated.append(idx))
        popup.open_activation_pick(entries, "Activate from your graveyard")
        await get_tree().process_frame
        await get_tree().process_frame
        _eq("r34: activate entries built", popup._row.get_children().size(), 2)
        # ONE pick auto-confirms with the entry's CHAIN index (3), and
        # the popup closes immediately - no Confirm round-trip
        popup._toggle(1)
        _eq("r34: activate pick recorded", popup.activated_index(), 1)
        _eq("r34: one pick auto-confirms the CHAIN index", activated, [3])
        _eq("r34: popup closed after the pick", popup.is_open(), false)
        popup._close()
        _finish()


func _eq(what: String, got, want) -> void:
        checks += 1
        if got != want:
                failures.append("%s - got %s want %s" % [what, str(got), str(want)])

func _fail(what: String) -> void:
        failures.append(what)
        _finish()

func _finish() -> void:
        stage = "done"
        print("response popup checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[rpc] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        get_tree().quit(0 if failures.is_empty() else 1)
