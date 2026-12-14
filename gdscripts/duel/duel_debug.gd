# duel_debug.gd
# The duel DEBUG RECORDER: records every engine event, prompt, response
# and log line of a duel into a bounded ring buffer, tracks stats, and
# VERIFIES the client's board mirror against the engine's own queries
# after every message batch (the exact tool that answers "cards or
# effects switched between the players" - a desync is logged with the
# engine's true list next to the client's mirror).
#
# The buffer dumps to a JSONL file (user://debug/) on demand or
# automatically when the duel ends with errors / desyncs / retries, so
# a bug report carries the FULL event history of the duel that went
# wrong: which message arrived, in what order, what the engine really
# held at that point and what the client mirrored.
#
# The debug PANEL (duel_debug_panel.gd) shows the live buffer; the
# recorder itself is always on (cheap) - open the panel with F12.
class_name DuelDebugRecorder
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## Ring buffer capacity (oldest entries drop when full).
const MAX_ENTRIES := 8000

# ---------------- stats ----------------
var events_seen := 0
var select_prompts := 0
var responses_sent := 0
var retry_loops := 0
var core_errors := 0
var core_warnings := 0
var mirror_desyncs := 0
var cause_notes := 0

var config: Dictionary = {}
var started_at := ""
var session := {}

## [ {t: String, kind: String, text: String, data: Dictionary} ]
var entries: Array = []
var _seq := 0


## Starts a recording session (config = the duel setup dictionary).
func begin(cfg: Dictionary) -> void:
        config = cfg.duplicate(true)
        started_at = Time.get_datetime_string_from_system().replace(":", "-")
        entries = []
        _seq = 0
        events_seen = 0
        select_prompts = 0
        responses_sent = 0
        retry_loops = 0
        core_errors = 0
        core_warnings = 0
        mirror_desyncs = 0
        cause_notes = 0
        record("session", "Duel started", {
                        "mode": str(cfg.get("mode", C.MODE_SINGLE)),
                        "format": str(cfg.get("format", "MR5")),
                        "deck": str(cfg.get("deck_name", str(cfg.get("deck_path", "")))),
        })


## Appends one entry to the ring buffer (kind = event / prompt / response
## / log / desync / note / session / result).
func record(kind: String, text: String, data: Dictionary = {}) -> void:
        _seq += 1
        entries.append({
                        "seq": _seq,
                        "t": Time.get_ticks_msec(),
                        "kind": kind,
                        "text": text,
                        "data": data,
        })
        if entries.size() > MAX_ENTRIES:
                entries = entries.slice(entries.size() - MAX_ENTRIES)


## Records a batch of parsed engine events (each message event is one
## entry; the summary keeps the interesting fields compact).
func record_events(events: Array, state) -> void:
        for e in events:
                events_seen += 1
                record("event", _event_summary(e), _event_data(e, state))


## Records a select prompt waiting for a response.
func record_prompt(prompt: Dictionary) -> void:
        select_prompts += 1
        if bool(prompt.get("retry", false)):
                retry_loops += 1
        record("prompt", "SELECT %s -> player %d%s" % [
                        str(prompt.get("name", prompt.get("id", "?"))),
                        int(prompt.get("player", -1)),
                        " (RETRY)" if bool(prompt.get("retry", false)) else "",
        ], _prompt_data(prompt))


## Records the response that was sent for the pending prompt.
func record_response(prompt: Dictionary, summary: Dictionary) -> void:
        responses_sent += 1
        record("response", "answered %s" % str(prompt.get("name", prompt.get("id", "?"))), summary)


## Records engine log lines (already split type/text).
func record_logs(lines: PackedStringArray) -> void:
        for line in lines:
                var tab := line.find("\t")
                var type := line.substr(0, tab).to_int() if tab > 0 else 0
                var text := line.substr(tab + 1) if tab >= 0 else str(line)
                if type == 0:
                        core_errors += 1
                        record("log", "ERROR %s" % text, {})
                else:
                        core_warnings += 1
                        record("log", "%s %s" % ["WARN" if type == 1 else "INFO", text], {})


# ============================================================
# MIRROR VERIFICATION
# ============================================================

## Compares the client's board mirror (DuelState) against the ENGINE's
## own per-zone card lists - the differential that proves / disproves
## "cards switched between the players": every zone of both players is
## queried (QUERY_CODE) and compared card-by-card; any mismatch is
## recorded with both code lists. A mirror slot holding code 0 means
## "deliberately unknown" (the tag-partner's deck stays placeholder
## until MSG_TAG_SWAP, S20) and matches ANY engine card. Returns the
## number of desyncs found.
func verify_mirror(driver) -> int:
        if driver == null or driver.state == null or driver.duel == null:
                return 0
        var state = driver.state
        var found := 0
        for p in 2:
                for loc in [C.LOCATION_DECK, C.LOCATION_HAND, C.LOCATION_GRAVE,
                                C.LOCATION_REMOVED, C.LOCATION_EXTRA,
                                C.LOCATION_MZONE, C.LOCATION_SZONE]:
                        var engine_codes := _engine_zone_codes(driver, p, loc)
                        var mirror_codes := _mirror_zone_codes(state, p, loc)
                        if engine_codes.size() != mirror_codes.size() \
                                        or not _zone_codes_match(engine_codes, mirror_codes,
                                                        loc != C.LOCATION_MZONE and loc != C.LOCATION_SZONE):
                                # NOTE: the fragments are parenthesized before
                                # the % operator - "%" binds TIGHTER than "+"
                                # (project rule R13.3's classic trap)
                                push_warning(("[DuelDebug] mirror desync: %s of player %d "
                                                + "- engine %s vs mirror %s")
                                                % [C.location_name(loc), p,
                                                str(engine_codes), str(mirror_codes)])
                                # ROUND 28 SELF-HEAL: the engine is fully
                                # queryable locally, so a drifted mirror is
                                # repairable on the spot - resync the zone
                                # from the engine's authoritative list and
                                # re-verify. Left unrepaired, a drift
                                # poisons identities (a trap answering
                                # prompts as the monster sharing its slot,
                                # grave thumbnails of the wrong card).
                                if driver.heal_zone(p, loc):
                                        var engine_after := _engine_zone_codes(driver, p, loc)
                                        var mirror_after := _mirror_zone_codes(state, p, loc)
                                        if engine_after.size() == mirror_after.size() \
                                                        and _zone_codes_match(engine_after, mirror_after):
                                                healed_zones += 1
                                                record("desync", "MIRROR DESYNC %s of player %d (healed - resynced from the engine)" % [
                                                                C.location_name(loc), p], {
                                                                "engine": engine_after,
                                                })
                                                continue
                                # could not heal - a REAL unresolved desync
                                found += 1
                                record("desync", "MIRROR DESYNC %s of player %d" % [
                                                C.location_name(loc), p], {
                                                "engine": engine_codes,
                                                "mirror": mirror_codes,
                                })
        mirror_desyncs += found
        return found


## Total zones repaired by the round-28 self-heal (reported at finish).
var healed_zones := 0


## Element-wise zone comparison; on LIST zones a mirror 0 = "unknown
## by design" (tag-partner deck placeholders) and never mismatches. On
## the FIXED-slot zones (MZONE / SZONE) a null hole is a REAL hole - it
## must match an engine hole exactly, never a live engine card.
func _zone_codes_match(engine_codes: Array, mirror_codes: Array,
                zero_is_wildcard := true) -> bool:
        for i in engine_codes.size():
                var m := int(mirror_codes[i]) if i < mirror_codes.size() else -1
                if m == 0 and zero_is_wildcard:
                        continue
                if m != int(engine_codes[i]):
                        return false
        return true


## The engine's true card codes for one zone (read-only query).
func _engine_zone_codes(driver, con: int, loc: int) -> Array:
        var block: PackedByteArray = driver.duel.query_location(con, loc, C.QUERY_CODE)
        if block.size() < 4:
                return []
        var decoded: Array = DuelState.decode_location(block)
        var out: Array = []
        for info in decoded:
                out.append(int(info.get("code", 0)) if info != null else 0)
        return out


## The client mirror's codes for the same zone (same order semantics).
func _mirror_zone_codes(state, p: int, loc: int) -> Array:
        var out: Array = []
        for card in state.zones[p][loc]:
                out.append(int(card.code) if card != null else 0)
        return out


# ============================================================
# DUMP
# ============================================================

## Writes the whole session to user://debug/duel_debug_<stamp>.jsonl
## (one JSON object per line). Returns the path, "" on failure.
func dump_jsonl() -> String:
        var dir := DirAccess.open("user://")
        dir.make_dir_recursive("debug")
        var stamp := started_at.replace(" ", "_")
        var path := "user://debug/duel_debug_%s.jsonl" % stamp
        var file := FileAccess.open(path, FileAccess.WRITE)
        if file == null:
                push_error("[DuelDebug] cannot write %s" % path)
                return ""
        file.store_line(JSON.stringify({
                        "kind": "meta",
                        "config": config,
                        "stats": stats(),
                        "ocgcore": str(config.get("core_version", "")),
        }))
        for entry in entries:
                file.store_line(JSON.stringify(entry))
        file.close()
        return ProjectSettings.globalize_path(path)


## Ends the session (result dictionary from the driver's duel_finished).
## Auto-dumps when the duel had errors / desyncs / retries - the file is
## the reproduction case for the bug.
func finish(result: Dictionary) -> void:
        record("result", "Duel over - %s" % str(result), result)
        if core_errors > 0 or mirror_desyncs > 0 or retry_loops > 0:
                var path := dump_jsonl()
                if path != "":
                        push_warning("[DuelDebug] duel ended with errors - log written to %s" % path)


## One-line stats block for the panel.
func stats() -> Dictionary:
        return {
                        "events": events_seen,
                        "prompts": select_prompts,
                        "responses": responses_sent,
                        "retries": retry_loops,
                        "core_errors": core_errors,
                        "core_warnings": core_warnings,
                        "desyncs": mirror_desyncs,
                        "healed": healed_zones,
                        "turn": session.get("turn", -1),
                        "phase": session.get("phase_name", ""),
        }


## Updates the live turn/phase the panel stamps on entries.
func note_context(turn: int, phase: int) -> void:
        session["turn"] = turn
        session["phase_name"] = str(C.PHASE_NAMES.get(phase, "%x" % phase))


# ============================================================
# SUMMARIES
# ============================================================

## Compact one-line summary of an event for the console.
func _event_summary(e: Dictionary) -> String:
        var id := int(e.get("id", 0))
        var name := str(e.get("name", "MSG_%d" % id))
        match id:
                C.MSG_NEW_TURN:
                        return "%s -> player %d" % [name, int(e.get("player", 0))]
                C.MSG_NEW_PHASE:
                        return "%s -> %s" % [name, str(C.PHASE_NAMES.get(int(e.get("phase", 0)),
                                        "%x" % int(e.get("phase", 0))))]
                C.MSG_DRAW:
                        return "%s player %d: %d cards" % [name, int(e.get("player", 0)),
                                        (e.get("cards", []) as Array).size()]
                C.MSG_MOVE:
                        return "%s c%d %s -> %s (%s)" % [name, int(e.get("code", 0)),
                                        _loc_short(e.get("from", {})), _loc_short(e.get("to", {})),
                                        C.reason_text(int(e.get("reason", 0)))]
                C.MSG_POS_CHANGE:
                        return "%s c%d -> %d" % [name, int(e.get("code", 0)), int(e.get("pos", 0))]
                C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING:
                        return "%s c%d at %s" % [name, int(e.get("code", 0)),
                                        _loc_short(e)]
                C.MSG_DAMAGE, C.MSG_RECOVER, C.MSG_PAY_LPCOST:
                        return "%s player %d: %d" % [name, int(e.get("player", 0)),
                                        int(e.get("amount", 0))]
                C.MSG_BATTLE:
                        return "%s: c%d vs c%d" % [name, _code_at(e.get("attacker", {})),
                                        _code_at(e.get("target", {}))]
                C.MSG_CHAINING:
                        return "%s c%d (chain %d)" % [name, int(e.get("code", 0)),
                                        int(e.get("chain_count", 0))]
                C.MSG_WIN:
                        return "%s player %d (%s)" % [name, int(e.get("player", 0)),
                                        str(C.WIN_REASONS.get(int(e.get("reason", 0)), "?"))]
                _:
                        if id in [C.MSG_SELECT_IDLECMD, C.MSG_SELECT_BATTLECMD,
                                        C.MSG_SELECT_CARD, C.MSG_SELECT_CHAIN,
                                        C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD,
                                        C.MSG_SELECT_TRIBUTE, C.MSG_SELECT_SUM,
                                        C.MSG_SELECT_POSITION, C.MSG_SELECT_COUNTER,
                                        C.MSG_SELECT_UNSELECT_CARD, C.MSG_SELECT_EFFECTYN,
                                        C.MSG_SELECT_YESNO, C.MSG_SELECT_OPTION,
                                        C.MSG_SORT_CHAIN, C.MSG_SORT_CARD,
                                        C.MSG_ANNOUNCE_RACE, C.MSG_ANNOUNCE_ATTRIB,
                                        C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER]:
                                return "%s player %d" % [name, int(e.get("player", 0))]
                        return name


## The full data of an event (truncated lists keep the dump readable).
func _event_data(e: Dictionary, state) -> Dictionary:
        var data: Dictionary = {}
        for key in ["id", "name", "player", "code", "reason", "amount", "phase",
                        "chain_count", "forced", "cancelable", "min", "max", "count",
                        "hint_timing"]:
                if e.has(key):
                        data[key] = e[key]
        if e.has("from"):
                data["from"] = _loc_full(e["from"])
                data["to"] = _loc_full(e["to"])
        if e.has("cards"):
                data["cards"] = mini((e["cards"] as Array).size(), 60)
        if e.has("chains"):
                data["chains"] = mini((e["chains"] as Array).size(), 60)
        # move cause (when the state already tracked it)
        if int(e.get("id", 0)) == C.MSG_MOVE and state != null:
                var to := e.get("to", {}) as Dictionary
                var card = state.get_card(int(to.get("con", 0)),
                                int(to.get("loc", 0)) & ~C.LOCATION_OVERLAY,
                                int(to.get("seq", 0)))
                if card != null:
                        data["cause_code"] = int(card.cause_code)
        return data


func _prompt_data(prompt: Dictionary) -> Dictionary:
        var data: Dictionary = {}
        for key in ["id", "name", "player", "cancelable", "forced", "min", "max",
                        "count", "flag", "finishable", "retry", "to_bp", "to_ep", "to_m2"]:
                if prompt.has(key):
                        data[key] = prompt[key]
        for key in ["summonable", "spsummonable", "repositionable", "msetable",
                        "ssetable", "chains", "attackable", "cards", "must_select"]:
                if prompt.has(key):
                        data[key] = mini((prompt[key] as Array).size(), 60)
        return data


func _loc_short(loc: Dictionary) -> String:
        if loc.is_empty():
                return "?"
        if loc.has("code"):
                return "%s c%d" % [C.location_name(int(loc.get("loc", 0))),
                                int(loc.get("code", 0))]
        return "%s/%d/%d" % [C.location_name(int(loc.get("loc", 0))),
                        int(loc.get("con", 0)), int(loc.get("seq", 0))]


func _loc_full(loc: Dictionary) -> String:
        if loc.is_empty():
                return "?"
        return "%d:%d:%d:%d" % [int(loc.get("con", 0)), int(loc.get("loc", 0)),
                        int(loc.get("seq", 0)), int(loc.get("pos", 0))]


func _code_at(loc: Dictionary) -> int:
        return int(loc.get("code", 0))
