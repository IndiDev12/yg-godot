# duel_session.gd
# Tiny static hand-off for the duel setup: the Home menu stores the
# confirmed ServerSettingsDialog config here right before switching to
# the Duel scene, which reads (and clears) it on ready.
class_name DuelSession
extends RefCounted

static var config := {}


static func set_config(cfg: Dictionary) -> void:
	config = cfg


static func take_config() -> Dictionary:
	var cfg := config
	config = {}
	return cfg
