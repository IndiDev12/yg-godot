# all_scripts_check.gd - ROUND 65 compile gate: load EVERY project .gd
# (parse + static analysis pass) and report the failures one by one.
# REBUILD (r72, spec V4): the gate ALSO runs the animation-rebuild
# TEMPORAL-CORRECTNESS logic suite (tests/animation_rebuild_check.gd)
# after the compile pass - the iron rule stays ONE command.
# Run headless: godot --headless --path . -s tests/all_scripts_check.gd
extends SceneTree

const RebuildCheck := preload("res://tests/animation_rebuild_check.gd")

var _fails: Array[String] = []
var _loads := 0


func _initialize() -> void:
        var roots := ["res://gdscripts", "res://tests", "res://scenes"]
        var files: Array[String] = []
        for root in roots:
                _collect(root, files)
        files.sort()
        for f in files:
                if f.ends_with("all_scripts_check.gd"):
                        continue
                _load_one(f)
        print("[allcheck] scripts load-attempted: %d, failed: %d" % [_loads, _fails.size()])
        for f in _fails:
                print("[allcheck] FAIL: %s" % f)
        # REBUILD (r72): the V4 logic suite - instruction emission,
        # identity round-trip, exactly-once, batch partition invariance,
        # the presented fold, the drain detector, instant equivalence,
        # the primitive map + the Q5 decision.
        var rebuild_fails := RebuildCheck.run()
        print("[allcheck] rebuild logic suite: %d failure(s)" % rebuild_fails.size())
        for f in rebuild_fails:
                print("[allcheck] REBUILD FAIL: %s" % f)
        quit(1 if (_fails.size() + rebuild_fails.size()) > 0 else 0)


func _collect(path: String, out: Array[String]) -> void:
        var d := DirAccess.open(path)
        if d == null:
                return
        d.list_dir_begin()
        var name := d.get_next()
        while name != "":
                var full := path + "/" + name
                if d.current_is_dir() and not name.begins_with("."):
                        _collect(full, out)
                elif name.ends_with(".gd"):
                        out.append(full)
                name = d.get_next()


func _load_one(path: String) -> void:
        _loads += 1
        # load() runs the FULL parse + compile; a broken script answers null
        # (a script with required _init args still loads - can_instantiate is
        # NOT a failure, so it is not consulted here)
        var res = load(path)
        if res == null:
                _fails.append(path + "  (parse/compile failed)")
