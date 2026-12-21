# r70_script_load.gd - direct lua-load diagnostic for the millennium
# hand-to-spell scripts: preloads the res://script scriptlib the way the
# real duel does, then loads each card script manually and prints every
# engine log line (the lua error text surfaces there).
#
#   godot --headless --path . -s tests/r70_script_load.gd
extends SceneTree

const C := preload("res://gdscripts/duel/DuelConstants.gd")

const SCRIPTS := [
        "c38775407.lua",  # Sengenjin Wakes from a Millennium
        "c74169516.lua",  # Golem that Guards the Millennium Treasures
        "c1164211.lua",   # Shield of the Millennium Dynasty
        "c63947968.lua",  # Fiend Reflection of the Millennium
        "c37552929.lua",  # Maiden of the Millennium Moon
        "c22589918.lua",  # Reload
]


func _init() -> void:
        var duel = ClassDB.instantiate("OcgDuel")
        var roots := PackedStringArray()
        roots.append(ProjectSettings.globalize_path("res://script"))
        duel.set_script_roots(roots)
        print("[sld] recreate: ", duel.recreate(7, C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE,
                        8000, 0, 0, 8000, 0, 0, false))
        var pre: int = 0
        for line in duel.drain_logs():
                print("[sld] pre-log: ", line)
                pre += 1
        print("[sld] prelogs=", pre)
        for name in SCRIPTS:
                var path := "res://script/official/%s" % name
                if not FileAccess.file_exists(path):
                        print("[sld] %s MISSING FILE" % name)
                        continue
                var bytes := FileAccess.get_file_as_bytes(path)
                var ok: bool = duel.load_script(name, bytes)
                print("[sld] %s load_script -> %s (%d bytes)" % [name, str(ok), bytes.size()])
                for line in duel.drain_logs():
                        print("[sld]   log: ", line)
        quit()
