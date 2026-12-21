# Headless format-layout check (Godot CLI):
#   godot --headless --path . res://tests/FormatCheck.tscn
#
# Boots the real Duel scene once per offered format and verifies the
# FORMAT-DRIVEN 3D ZONE GRID:
#   - monster / spell rows: 5 columns (3 in Speed Duel)
#   - left column:  field zone at the monster row depth, extra deck at
#     the BACK corner (behind the spell row), pendulum-left tile at the
#     spell row depth (Pendulum era only)
#   - right column: banished toward the center, graveyard at the monster
#     row depth, pendulum-right tile (Pendulum era only), deck at the
#     BACK corner
#   - Link formats: shared extra monster zones IN FRONT of the 4th
#     monster column (registered under both sides' mirrored slots), no
#     dedicated pendulum tiles
#   - the phase console (6 real 3D billboard buttons) and the centered
#     pile counters exist in every format (the counters are DEPTH-TESTED:
#     they float above the tallest pile so the stack never occludes
#     the count, while standing hand cards occlude them like physical
#     objects)
#
# The z / x checks are RELATION-based (the corner piles sit BEHIND the
# spell row, the graveyard in front of the deck, ... - derived from the
# live row constants) instead of frozen absolute coordinates: the mat
# spacing evolved across rounds and absolute expectations rot.
extends Node

const DECK := "res://deck/TestDeck.ydk"
const FORMATS := ["GOAT", "MR1", "MR3", "MR4", "MR5", "SPEED"]
const C := preload("res://gdscripts/duel/DuelConstants.gd")

var checks := 0
var failures: Array[String] = []

func _ready() -> void:
        seed(20231123)
        get_window().size = Vector2i(1280, 720)
        await get_tree().process_frame
        await get_tree().process_frame
        for fmt in FORMATS:
                await _boot_and_check(fmt)
        print("format checks: ", checks, " failures: ", failures.size())
        for f in failures:
                print("[fc] FAIL: ", f)
        print("RESULT: ", "PASS" if failures.is_empty() else "FAIL")
        await get_tree().process_frame
        get_tree().quit(0 if failures.is_empty() else 1)


func _boot_and_check(fmt: String) -> void:
        print("[fc] === format ", fmt, " ===")
        DuelSession.set_config({
                "nickname": "Tester",
                "deck_name": "TestDeck",
                "deck_path": ProjectSettings.globalize_path(DECK),
                "mode": "single",
                "format": fmt,
                "lp": 8000, "hand": 5, "draw": 1,
        })
        var packed: PackedScene = load("res://scenes/Duel.tscn")
        var scene: Control = packed.instantiate()
        get_tree().root.add_child.call_deferred(scene)
        await get_tree().process_frame
        await get_tree().process_frame
        await get_tree().process_frame
        await get_tree().process_frame
        var view: DuelView3D = scene.view
        if view == null or scene.driver == null:
                failures.append("%s: scene did not start" % fmt)
                scene.queue_free()
                return
        var layout: Dictionary = view.state.layout
        var cols := int(layout.get("monster_zones", 5))
        var pendulum := bool(layout.get("pendulum_zones", 0) > 0)
        var shared_pz := bool(layout.get("pendulum_shared", false))
        var emz := int(layout.get("extra_monster_zones", 0))

        _eq(fmt, "columns", cols, 3 if fmt == "SPEED" else 5)
        _eq(fmt, "pendulum tiles (layout)", int(layout.get("pendulum_zones", 0)),
                        2 if fmt == "MR3" else 0)
        _eq(fmt, "shared outer spell pendulum", int(shared_pz),
                        1 if fmt in ["MR4", "MR5"] else 0)
        _eq(fmt, "extra monster zones", emz, 2 if fmt in ["MR4", "MR5"] else 0)

        for p in 2:
                for i in cols:
                        _tile(view, fmt, "mzone %d" % i, p, C.LOCATION_MZONE, i, true)
                        _tile(view, fmt, "szone %d" % i, p, C.LOCATION_SZONE, i, true)
                _tile(view, fmt, "field zone", p, C.LOCATION_SZONE, 5, true)
                _tile(view, fmt, "extra pile", p, C.LOCATION_EXTRA, 0, true)
                _tile(view, fmt, "graveyard", p, C.LOCATION_GRAVE, 0, true)
                _tile(view, fmt, "deck pile", p, C.LOCATION_DECK, 0, true)
                _tile(view, fmt, "banished", p, C.LOCATION_REMOVED, 0, true)
                _tile(view, fmt, "pendulum-left", p, C.LOCATION_SZONE, 6, pendulum)
                _tile(view, fmt, "pendulum-right", p, C.LOCATION_SZONE, 7, pendulum)
                # RELATION-based pile placement: the back corner piles sit
                # BEHIND the spell row (z > ROW_SZONE + half a zone), the
                # graveyard IN FRONT of the deck, the banished pile in
                # front of the graveyard, the field zone at the monster
                # row depth - checked against the live row constants
                var row_mz := _tile_z(view, p, C.LOCATION_MZONE, 0)
                var row_sz := _tile_z(view, p, C.LOCATION_SZONE, 0)
                var row_field := _tile_z(view, p, C.LOCATION_SZONE, 5)
                var row_deck := _tile_z(view, p, C.LOCATION_DECK, 0)
                var row_grave := _tile_z(view, p, C.LOCATION_GRAVE, 0)
                var row_banish := _tile_z(view, p, C.LOCATION_REMOVED, 0)
                var row_extra := _tile_z(view, p, C.LOCATION_EXTRA, 0)
                var row_pendl := _tile_z(view, p, C.LOCATION_SZONE, 6)
                _rel(fmt, "deck behind spell row",
                                absf(row_deck) > absf(row_sz) + 0.3, row_deck)
                _rel(fmt, "extra behind spell row",
                                absf(row_extra) > absf(row_sz) + 0.3, row_extra)
                _rel(fmt, "grave in front of deck",
                                absf(row_grave) < absf(row_deck) - 0.3, row_grave)
                _rel(fmt, "banish in front of grave",
                                absf(row_banish) < absf(row_grave) - 0.3, row_banish)
                # ROUND 68: the field spell sits at the FIELD-spell depth (the
                # grave-depth left corner - the mat's field art box); a
                # pendulum era moves it to the FRONT slot. The old assertion
                # (monster-row depth) described the round-46 grid.
                _rel(fmt, "field at the field-spell depth",
                                absf(absf(row_field) - (view.ROW_FRONT if pendulum else view.ROW_FIELD)) < 0.02,
                                row_field)
                _rel(fmt, "corner piles outside the columns",
                                _tile_x(view, p, C.LOCATION_DECK, 0)
                                > absf(_tile_x(view, p, C.LOCATION_SZONE,
                                                int(cols) - 1)) + 0.1, 0.0)
                if pendulum:
                        # ROUND 68: the dedicated pendulum tiles sit at the MID depth
                        # (the left one at the grave depth, between the field and
                        # the extra deck; the right one between the grave and deck)
                        _rel(fmt, "pendulum at the mid depth",
                                        absf(absf(row_pendl) - view.ROW_GRAVE) < 0.02,
                                        row_pendl)
                # the corner columns: extra deck + field + pendulum-left on
                # ONE side, deck + grave + banished on the OTHER (mirrored
                # 180 deg per side - a clone, not a mirror)
                _rel(fmt, "extra+field same column",
                                absf(_tile_x(view, p, C.LOCATION_EXTRA, 0)
                                - _tile_x(view, p, C.LOCATION_SZONE, 5)) < 0.02, 0.0)
                _rel(fmt, "deck+grave same column",
                                absf(_tile_x(view, p, C.LOCATION_DECK, 0)
                                - _tile_x(view, p, C.LOCATION_GRAVE, 0)) < 0.02, 0.0)

        # LINK formats: the shared extra monster tiles sit IN FRONT of the
        # 4th monster column (x == the 4th column's x), registered under
        # BOTH sides' mirrored slots, on the center strip (z == 0)
        if emz > 0:
                var x4 := _tile_x(view, 0, C.LOCATION_MZONE, 3)
                for con in 2:
                        for seq in [5, 6]:
                                var t: Dictionary = view._zone_tiles.get(
                                                "%d/%d/%d" % [con, C.LOCATION_MZONE, seq], {})
                                _eq(fmt, "em tile %d/%d present" % [con, seq],
                                                int(t.is_empty()), 0)
                                if not t.is_empty():
                                        var pos: Vector3 = (t["tile"] as MeshInstance3D).position
                                        _eq(fmt, "em tile %d at 4th column" % con,
                                                        absf(absf(pos.x) - x4) < 0.01, true)
                                        _eq(fmt, "em tile %d on center strip" % con,
                                                        absf(pos.z) < 0.01, true)
        else:
                for con in 2:
                        for seq in [5, 6]:
                                var t2: Dictionary = view._zone_tiles.get(
                                                "%d/%d/%d" % [con, C.LOCATION_MZONE, seq], {})
                                _eq(fmt, "no em tile %d/%d" % [con, seq],
                                                int(t2.is_empty()), 1)

        # the 3D phase console + the pile counters exist in every format
        _eq(fmt, "phase console built", int(view.phase_console != null), 1)
        _eq(fmt, "phase button count", view.phase_button_nodes.size(), 6)
        _eq(fmt, "pile counter count", view._pile_badges.size(), 8)
        for key in view._pile_badges:
                var badge: Label3D = view._pile_badges[key]
                _eq(fmt, "counter depth-tested (floats above the piles)",
                                int(badge.no_depth_test), 0)
                _eq(fmt, "counter billboarded",
                                int(badge.billboard == BaseMaterial3D.BILLBOARD_ENABLED), 1)
                var zone: Array = view.state.zones[int((key as String).split("/")[0])] \
                                [int((key as String).split("/")[1])]
                _eq(fmt, "counter text live", badge.text.ends_with(str(zone.size())), true)
        scene.driver.shutdown()
        scene.queue_free()
        await get_tree().process_frame
        await get_tree().process_frame


func _tile(view: DuelView3D, fmt: String, what: String, p: int, loc: int, seq: int, expect: bool) -> void:
        var t: Dictionary = view._zone_tiles.get("%d/%d/%d" % [p, loc, seq], {})
        _eq(fmt, "%s tile present" % what, int(not t.is_empty()), int(expect))


## The z coordinate of one zone tile (0.0 when the tile is missing).
func _tile_z(view: DuelView3D, p: int, loc: int, seq: int) -> float:
        var t: Dictionary = view._zone_tiles.get("%d/%d/%d" % [p, loc, seq], {})
        if t.is_empty():
                return 0.0
        return (t["tile"] as MeshInstance3D).position.z


## The |x| coordinate of one zone tile (0.0 when the tile is missing).
func _tile_x(view: DuelView3D, p: int, loc: int, seq: int) -> float:
        var t: Dictionary = view._zone_tiles.get("%d/%d/%d" % [p, loc, seq], {})
        if t.is_empty():
                return 0.0
        return absf((t["tile"] as MeshInstance3D).position.x)


## One relation check (ok = the relation holds; detail is diagnostic).
func _rel(fmt: String, what: String, ok: bool, detail := 0.0) -> void:
        checks += 1
        if not ok:
                failures.append("%s: %s (at %.2f) - relation does not hold" % [fmt, what, detail])


func _eq(fmt: String, what: String, got, want, tol := -1.0) -> void:
        checks += 1
        var ok: bool
        if tol >= 0.0:
                ok = absf(float(got) - float(want)) <= tol
        else:
                ok = got == want
        if not ok:
                failures.append("%s: %s - got %s want %s" % [fmt, what, str(got), str(want)])
        elif int(OS.get_environment("FC_VERBOSE")) != 0:
                print("[fc] ok: ", fmt, " ", what)
