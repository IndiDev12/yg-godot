# Direct script-load diagnostic: manually load specific card scripts into a
# fresh duel and report whether initial_effect became callable + ALL core
# log lines (the actual lua error text surfaces there).
extends Node

const C := preload("res://gdscripts/duel/DuelConstants.gd")

const SCRIPTS := [
        "c55144554.lua",  # Pot of Greed
        "c74212164.lua",  # Raise Moon Blade Shayna (draw trigger)
        "c41172955.lua",  # Green Gadget
        "c69228245.lua",  # Performapal Changeraffe
        "c89631139.lua",  # Blue-Eyes
]


func _ready() -> void:
        var duel = ClassDB.instantiate("OcgDuel")
        var flags: int = C.DUEL_MODE_MR5 | C.DUEL_PSEUDO_SHUFFLE
        print("[sld] recreate: ", duel.recreate(7, flags, 8000, 0, 0, 8000, 0, 0, false))
        for name in SCRIPTS:
                for root in ["res://script", "res://script/official"]:
                        var path := "%s/%s" % [root, name]
                        if FileAccess.file_exists(path):
                                var bytes := FileAccess.get_file_as_bytes(path)
                                var ok: bool = duel.load_script(name, bytes)
                                print("[sld] %s load_script -> %s (%d bytes from %s)" % [
                                                name, str(ok), bytes.size(), root])
                                for line in duel.drain_logs():
                                        print("[sld]   log: ", line)
                                break
        get_tree().quit()
