# duel_debug_panel.gd
# The duel DEBUG CONSOLE: a themed overlay panel that shows the live
# DuelDebugRecorder buffer - the ordered engine events, prompts and
# responses of the duel, colored by kind, with filters and a JSONL dump
# button. Toggle with F12 (or the "Debug" button in the duel status
# line). The panel is pure UI - the recorder does the recording.
#
# ROUND 34 - TWO TABS: "Log" (the classic filterable line list) and
# "History" (the EDOPro-style duel RECORD: every action and event as a
# vertical scroll list - card THUMBNAILS, the battle icon between the
# attacker and the target, cause badges with the causer's card, draws
# and summons - grouped in per-phase containers where they happened).
# The empty states are explicit now: a null recorder / history says so
# instead of silently rendering nothing (the "panel shows nothing even
# with activated tabs" report), the filter row behaves like radio
# buttons, and the stats header reads the recorder's real keys.
class_name DuelDebugPanel
extends PanelContainer

const C := preload("res://gdscripts/duel/DuelConstants.gd")
## The battle / attack event icon (swords) placed between the attacker
## and the target thumbnails of a History row.
const ATK_ICON := preload("res://assets/themes/default/textures/duel_vfx/atk_icon.png")
## History thumbnail size (small art).
const THUMB_W := 42
const THUMB_H := 61

## Set by the duel scene before use (BOTH recorders exist from the
## driver's construction now - a failed setup still shows them).
var recorder: DuelDebugRecorder = null
var history: DuelHistoryRecorder = null

var _filter := "all"
var _list: VBoxContainer
var _scroll: ScrollContainer
var _stats_label: Label
var _dump_label: Label
var _filter_buttons := {}            # filter text -> Button (radio row)

# the History tab
var _hist_scroll: ScrollContainer
var _hist_list: VBoxContainer
var _hist_built := -1                # records.size() of the last build
var _hist_follow := true              # stick to the bottom while new rows land
var _thumb_rects: Array = []          # live TextureRects awaiting async art


func _ready() -> void:
        visible = false
        z_index = 90
        mouse_filter = Control.MOUSE_FILTER_STOP

        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.03, 0.033, 0.045, 0.96)
        style.set_corner_radius_all(6)
        style.set_border_width_all(1)
        style.border_color = Color(0.35, 0.55, 0.45, 0.7)
        add_theme_stylebox_override("panel", style)

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", 10)
        margin.add_theme_constant_override("margin_top", 8)
        margin.add_theme_constant_override("margin_right", 10)
        margin.add_theme_constant_override("margin_bottom", 8)
        add_child(margin)
        var box := VBoxContainer.new()
        box.add_theme_constant_override("separation", 6)
        margin.add_child(box)

        # header (above the tabs - applies to both)
        var header := HBoxContainer.new()
        header.add_theme_constant_override("separation", 8)
        box.add_child(header)
        var title := Label.new()
        title.text = "DUEL CONSOLE"
        title.add_theme_font_size_override("font_size", 14)
        title.modulate = Color(0.7, 0.9, 0.8)
        header.add_child(title)
        _stats_label = Label.new()
        _stats_label.add_theme_font_size_override("font_size", 11)
        _stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        _stats_label.modulate = Color(0.8, 0.85, 0.8)
        _stats_label.clip_text = true
        _stats_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        header.add_child(_stats_label)
        var dump := Button.new()
        dump.text = "Save log"
        dump.tooltip_text = "Write the full recorded session to user://debug/duel_debug_*.jsonl"
        dump.pressed.connect(_on_dump_pressed)
        header.add_child(dump)
        var open_folder := Button.new()
        open_folder.text = "Open folder"
        open_folder.tooltip_text = "Open the user://debug folder in the system file manager"
        open_folder.pressed.connect(_on_open_folder_pressed)
        header.add_child(open_folder)
        var close := Button.new()
        close.text = "Close  [F12]"
        close.pressed.connect(toggle)
        header.add_child(close)

        # ROUND 34: the two tabs - Log (filters + lines) and History
        # (the rich duel record)
        var tabs := TabContainer.new()
        tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
        box.add_child(tabs)

        # ---- LOG TAB ----
        var log_tab := VBoxContainer.new()
        log_tab.name = "Log"
        tabs.add_child(log_tab)

        var filters := HBoxContainer.new()
        filters.add_theme_constant_override("separation", 4)
        log_tab.add_child(filters)
        for f in ["all", "desync", "log", "prompt", "response", "event"]:
                var b := Button.new()
                b.text = f
                b.toggle_mode = true
                b.button_pressed = f == "all"
                b.custom_minimum_size = Vector2(0, 26)
                b.pressed.connect(func() -> void: _set_filter(f))
                filters.add_child(b)
                _filter_buttons[f] = b

        _scroll = ScrollContainer.new()
        _scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
        log_tab.add_child(_scroll)
        _list = VBoxContainer.new()
        _list.add_theme_constant_override("separation", 1)
        _scroll.add_child(_list)

        _dump_label = Label.new()
        _dump_label.add_theme_font_size_override("font_size", 10)
        _dump_label.modulate = Color(0.6, 0.75, 0.65)
        log_tab.add_child(_dump_label)

        # ---- HISTORY TAB ----
        var hist_tab := VBoxContainer.new()
        hist_tab.name = "History"
        tabs.add_child(hist_tab)

        var hist_note := Label.new()
        hist_note.text = "The duel record - every action and event (cards by thumbnail and passcode), grouped by the phase it happened in."
        hist_note.add_theme_font_size_override("font_size", 11)
        hist_note.modulate = Color(0.75, 0.85, 0.75)
        hist_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        hist_note.custom_minimum_size = Vector2(0, 30)
        hist_tab.add_child(hist_note)

        _hist_scroll = ScrollContainer.new()
        _hist_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _hist_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
        hist_tab.add_child(_hist_scroll)
        _hist_list = VBoxContainer.new()
        _hist_list.add_theme_constant_override("separation", 4)
        _hist_scroll.add_child(_hist_list)
        # stick-to-bottom tracking (connect AFTER the bar exists in-tree)
        _hist_scroll.get_v_scroll_bar().value_changed.connect(_on_hist_scrolled)

        # downscaled art loads land on the History thumbnails
        if not CardThumbnailLoader.small_thumbnail_loaded.is_connected(_on_thumbnail_arrived):
                CardThumbnailLoader.small_thumbnail_loaded.connect(_on_thumbnail_arrived)


## Show / hide the console.
func toggle() -> void:
        visible = not visible
        if visible:
                refresh()


## Radio-style filter selection (ROUND 34: pressing one filter releases
## every other - the old row let two stay pressed and toggling the
## active one OFF left the filter stuck).
func _set_filter(filter: String) -> void:
        _filter = filter
        for f in _filter_buttons:
                var b: Button = _filter_buttons[f]
                if b != null:
                        b.set_pressed_no_signal(f == filter)
        refresh()


## Rebuilds the log list (last ~300 entries) and, when new records
## landed, the History tab. Called by the scene's 0.5 s poll while open.
func refresh() -> void:
        _refresh_stats()
        _refresh_log_list()
        _refresh_history()


func _refresh_stats() -> void:
        if recorder == null:
                _stats_label.text = "no recorder - the duel did not start (engine missing / setup failed)"
                return
        var stats := recorder.stats()
        # the recorder's stats() carries the phase as its DISPLAY NAME
        # already (ROUND 34: the old reader int()-coerced it into 0 and
        # looked up the phase-name table backwards - the column was
        # always blank)
        _stats_label.text = "T%d %s   ev %d  sel %d  resp %d  retry %d  err %d  desync %d" % [
                        int(stats.get("turn", -1)), str(stats.get("phase", "")),
                        int(stats.get("events", 0)), int(stats.get("prompts", 0)),
                        int(stats.get("responses", 0)), int(stats.get("retries", 0)),
                        int(stats.get("core_errors", 0)), int(stats.get("desyncs", 0)),
        ]


func _refresh_log_list() -> void:
        for child in _list.get_children():
                child.queue_free()
        if recorder == null:
                _list.add_child(_hint_line("The debug recorder is not attached - the duel "
                                + "never started (engine missing or setup failed)."))
                return
        var entries: Array = recorder.entries
        var shown := 0
        var from := maxi(0, entries.size() - 300)
        for i in range(from, entries.size()):
                var entry: Dictionary = entries[i]
                if _filter != "all" and str(entry.get("kind", "")) != _filter:
                        continue
                _list.add_child(_make_line(entry))
                shown += 1
        if shown == 0:
                _list.add_child(_hint_line("No %s entries yet%s." % [
                                _filter,
                                " - a clean duel emits no engine log lines" if _filter == "log"
                                else ""]))


func _hint_line(text: String) -> Label:
        var label := Label.new()
        label.add_theme_font_size_override("font_size", 12)
        label.modulate = Color(0.65, 0.7, 0.68)
        label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        label.text = text
        return label


func _make_line(entry: Dictionary) -> Control:
        var label := Label.new()
        label.add_theme_font_size_override("font_size", 11)
        var kind := str(entry.get("kind", "?"))
        var color := Color(0.75, 0.78, 0.8)
        match kind:
                "desync":
                        color = Color(1.0, 0.42, 0.42)
                "log":
                        color = Color(1.0, 0.8, 0.45)
                "prompt":
                        color = Color(0.55, 0.85, 1.0)
                "response":
                        color = Color(0.45, 0.9, 0.55)
                "result":
                        color = Color(1.0, 0.7, 0.3)
                "session":
                        color = Color(0.8, 0.9, 0.8)
        label.modulate = color
        label.text = "%6d  %-8s %s" % [int(entry.get("seq", 0)), kind,
                        str(entry.get("text", ""))]
        label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        return label


# ============================================================
# THE HISTORY TAB (ROUND 34 - the EDOPro-style duel record)
# ============================================================

## Rebuilds the record list when new structured records landed. Rows
## are grouped into per-(turn, phase) containers - "each events group
## in phase container where happened in" - and every row renders the
## card THUMBNAILS with the event's iconography: the battle icon
## between the attacker and the target, the cause badge + the causer's
## thumbnail on moves, draws / summons / activations as they happened.
func _refresh_history() -> void:
        if history == null:
                if _hist_built != -2:
                        _hist_built = -2
                        for child in _hist_list.get_children():
                                child.queue_free()
                        _hist_list.add_child(_hint_line("No history attached - the duel "
                                        + "never started."))
                return
        var recs: Array = history.records
        if recs.size() == _hist_built:
                return
        _hist_built = recs.size()
        for child in _hist_list.get_children():
                child.queue_free()
        _thumb_rects.clear()
        if recs.is_empty():
                _hist_list.add_child(_hint_line("Nothing recorded yet - the duel is "
                                + "still in its first events."))
                return
        var group: VBoxContainer = null
        var group_key := ""
        for r in recs:
                var rec: Dictionary = r
                var key := "%d|%s" % [int(rec.get("turn", 0)), str(rec.get("phase", ""))]
                if key != group_key:
                        group_key = key
                        group = _make_phase_group(int(rec.get("turn", 0)),
                                        str(rec.get("phase", "")))
                        _hist_list.add_child(group)
                group.add_child(_make_history_row(rec))
        if _hist_follow:
                _scroll_to_bottom.call_deferred()


func _make_phase_group(turn: int, phase: String) -> VBoxContainer:
        var group := VBoxContainer.new()
        group.add_theme_constant_override("separation", 3)
        var head := PanelContainer.new()
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.07, 0.085, 0.10, 0.9)
        style.set_corner_radius_all(4)
        style.content_margin_left = 8.0
        style.content_margin_top = 2.0
        style.content_margin_right = 8.0
        style.content_margin_bottom = 2.0
        head.add_theme_stylebox_override("panel", style)
        var lbl := Label.new()
        var ph := phase if phase != "" else "-"
        lbl.text = ("Turn %d  -  %s" % [turn, ph]) if turn > 0 else ph
        lbl.add_theme_font_size_override("font_size", 12)
        lbl.modulate = Color(0.95, 0.85, 0.55)
        head.add_child(lbl)
        group.add_child(head)
        return group


## One record row: the side tag + the kind's visual - thumbnails, the
## battle icon between attacker and target, the cause badge + causer
## thumbnail, or the plain text for non-card events.
func _make_history_row(rec: Dictionary) -> Control:
        var kind := str(rec.get("kind", "info"))
        var row := HBoxContainer.new()
        row.add_theme_constant_override("separation", 6)
        var side := int(rec.get("side", -1))
        var extra: Dictionary = rec.get("extra", {})
        if typeof(extra) != TYPE_DICTIONARY:
                extra = {}

        match kind:
                "draw":
                        row.add_child(_side_tag(side))
                        var cards: Array = rec.get("cards", [])
                        if cards.is_empty():
                                row.add_child(_row_text("%s drew (hidden)" % _side_name(side)))
                        else:
                                for i in mini(cards.size(), 8):
                                        row.add_child(_thumb(int(cards[i])))
                                if cards.size() > 8:
                                        row.add_child(_row_text("+%d more" % (cards.size() - 8)))
                "summon":
                        row.add_child(_side_tag(side))
                        row.add_child(_thumb(_first_code(rec)))
                        row.add_child(_row_text("Normal Summon"))
                "spsummon":
                        row.add_child(_side_tag(side))
                        row.add_child(_thumb(_first_code(rec)))
                        row.add_child(_row_text("Special Summon"))
                "flipsummon":
                        row.add_child(_side_tag(side))
                        row.add_child(_thumb(_first_code(rec)))
                        row.add_child(_row_text("Flip Summon"))
                "activate":
                        row.add_child(_side_tag(side))
                        row.add_child(_thumb(_first_code(rec)))
                        var link := int(extra.get("chain_link", 0))
                        row.add_child(_row_text("activates (chain link %d)" % link))
                "attack":
                        row.add_child(_side_tag(side))
                        row.add_child(_thumb(_first_code(rec)))
                        var icon := TextureRect.new()
                        icon.texture = ATK_ICON
                        icon.custom_minimum_size = Vector2(22, 22)
                        icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
                        icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
                        icon.modulate = Color(1.0, 0.62, 0.42)
                        icon.tooltip_text = "Battle"
                        row.add_child(icon)
                        var t_code := int(extra.get("target_code", 0))
                        if t_code != 0:
                                row.add_child(_thumb(t_code))
                                row.add_child(_row_text("vs target"))
                        else:
                                row.add_child(_row_text("direct attack"))
                "move":
                        row.add_child(_side_tag(side))
                        row.add_child(_thumb(_first_code(rec)))
                        var cause := int(rec.get("cause_code", 0))
                        var reason := int(extra.get("reason", 0))
                        var to_loc := int(extra.get("to_loc", 0))
                        var badge_text := str(C.reason_text_full(reason,
                                        _cause_name(cause), to_loc == C.LOCATION_REMOVED))
                        if badge_text.is_empty():
                                badge_text = C.reason_text(reason)
                        row.add_child(_cause_badge(badge_text))
                        if cause != 0:
                                row.add_child(_row_text("by"))
                                row.add_child(_thumb(cause))
                "damage":
                        row.add_child(_side_tag(side))
                        row.add_child(_row_text(str(rec.get("text", "")),
                                        Color(1.0, 0.5, 0.42)))
                "recover":
                        row.add_child(_side_tag(side))
                        row.add_child(_row_text(str(rec.get("text", "")),
                                        Color(0.45, 0.9, 0.55)))
                "cost":
                        row.add_child(_side_tag(side))
                        row.add_child(_row_text(str(rec.get("text", "")),
                                        Color(1.0, 0.8, 0.45)))
                "counter":
                        row.add_child(_thumb(_first_code(rec)))
                        var cnt := int(extra.get("count", 0))
                        row.add_child(_row_text("%s %d counter(s)" % [
                                        "gains" if cnt > 0 else "loses", absi(cnt)]))
                "win":
                        row.add_child(_side_tag(side))
                        row.add_child(_row_text(str(rec.get("text", "")),
                                        Color(1.0, 0.82, 0.4)))
                _:
                        # info / turn / phase / end / shuffle: plain text
                        row.add_child(_row_text(str(rec.get("text", ""))))
        return row


func _first_code(rec: Dictionary) -> int:
        var cards: Array = rec.get("cards", [])
        if cards.is_empty():
                return 0
        return int(cards[0])


func _side_name(side: int) -> String:
        if history == null:
                return "Player %d" % side
        var names_arr: Array = history.side_names
        if side < 0 or side > 1 or side >= names_arr.size():
                return "?"
        return str(names_arr[side])


func _cause_name(code: int) -> String:
        if code == 0:
                return ""
        var data: Dictionary = CardDatabase.get_card(code)
        var card_name := str(data.get("name", ""))
        return card_name if card_name != "" else "card %d" % code


func _side_tag(side: int) -> Label:
        var tag := Label.new()
        tag.add_theme_font_size_override("font_size", 11)
        var who := _side_name(side)
        tag.text = (who.substr(0, mini(10, who.length())) + ":") if side in [0, 1] else "-"
        tag.modulate = Color(1.0, 0.86, 0.55) if side == 0 else Color(1.0, 0.55, 0.5)
        tag.custom_minimum_size = Vector2(72, 0)
        return tag


func _row_text(text: String, color := Color(0.82, 0.86, 0.84)) -> Label:
        var label := Label.new()
        label.add_theme_font_size_override("font_size", 11)
        label.modulate = color
        label.clip_text = true
        label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        label.text = text
        return label


func _cause_badge(text: String) -> Control:
        var badge := PanelContainer.new()
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.55, 0.12, 0.10, 0.55)
        style.set_corner_radius_all(4)
        style.content_margin_left = 6.0
        style.content_margin_right = 6.0
        style.content_margin_top = 1.0
        style.content_margin_bottom = 1.0
        badge.add_theme_stylebox_override("panel", style)
        var lbl := Label.new()
        lbl.add_theme_font_size_override("font_size", 10)
        lbl.modulate = Color(1.0, 0.75, 0.7)
        lbl.clip_text = true
        lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        lbl.text = text
        badge.add_child(lbl)
        return badge


func _thumb(code: int) -> TextureRect:
        var art := TextureRect.new()
        art.custom_minimum_size = Vector2(THUMB_W, THUMB_H)
        art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        art.stretch_mode = TextureRect.STRETCH_SCALE
        art.texture = CardThumbnailLoader.get_texture_small(code)
        art.set_meta("code", code)
        art.tooltip_text = _cause_name(code) if code != 0 else "?"
        _thumb_rects.append(art)
        return art


## Async art arrival: swap into every History thumbnail still holding
## the default cover for this code.
func _on_thumbnail_arrived(id: int, texture: Texture2D) -> void:
        if not visible:
                return
        for tr in _thumb_rects:
                var art: TextureRect = tr
                if art != null and is_instance_valid(art) \
                                and int(art.get_meta("code", 0)) == id:
                        art.texture = texture


## Stick to the bottom of the record while the user has not scrolled
## away from it (new events keep the newest rows in sight).
func _on_hist_scrolled(value: float) -> void:
        var bar := _hist_scroll.get_v_scroll_bar()
        if bar == null:
                return
        _hist_follow = value >= bar.max_value - 24.0


func _scroll_to_bottom() -> void:
        var bar := _hist_scroll.get_v_scroll_bar()
        if bar != null:
                bar.value = bar.max_value


func _on_dump_pressed() -> void:
        if recorder == null:
                _dump_label.text = "no recorder attached"
                return
        var path := recorder.dump_jsonl()
        _dump_label.text = "log written: %s" % path if path != "" else "dump failed (see console)"


## Opens the debug folder in the OS file manager - the saved JSONL
## files live under the (hidden) user:// directory; this is the visible
## path to them (created first so a fresh install has it).
func _on_open_folder_pressed() -> void:
        var dir := DirAccess.open("user://")
        if dir != null:
                dir.make_dir_recursive("debug")
        var global_path := ProjectSettings.globalize_path("user://debug")
        var opened := OS.shell_open(global_path)
        if opened == OK:
                _dump_label.text = "debug folder: %s" % global_path
        else:
                _dump_label.text = "folder at %s (open it manually)" % global_path
