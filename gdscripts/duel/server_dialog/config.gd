# server_dialog/config.gd
# CONFIG BUILDING + PERSISTENCE, split from server_settings_dialog.gd in
# R50: turns the dialog's widget state into the one config Dictionary
# consumed by the duel starter and persists every key to AppSettings.
# All widgets / state stay on the root ServerSettingsDialog - this
# module reaches them only through `view` (the root keeps one-line
# delegators under the original method names).

class_name ServerDialogConfig
extends RefCounted

# the owning dialog, referenced ONLY through its global class_name
# (never preloaded - a module must not create a preload cycle with the
# root script)
var view: ServerSettingsDialog


func _init(v: ServerSettingsDialog) -> void:
		view = v


# ============================================================
# CONFIG BUILDING + PERSISTENCE
# ============================================================

## Collects the whole dialog into the config Dictionary consumed by the
## duel starter. Keys (exact): nickname, deck_name, deck_path, mode,
## partner_deck_name, partner_deck_path (tag only), opponent_deck_name,
## opponent_deck_path (self only), host, host_port, room_password,
## join_ip, join_port, format, lp, hand, draw, flag_attack_first,
## flag_no_shuffle.
func _build_config() -> Dictionary:
		var nickname := view._nickname_edit.text.strip_edges()
		if nickname.is_empty():
				nickname = view.DEFAULT_NICKNAME
		var deck_name := view._selected_deck_name()
		var deck_path := ""
		if not deck_name.is_empty():
				deck_path = view._deck_paths[view._deck_option.selected]
		var mode := str(view._mode_option.get_item_metadata(view._mode_option.selected))
		var second_name := ""
		var second_path := ""
		if view._partner_deck_row.visible and view._partner_deck_option != null \
						and view._partner_deck_option.selected >= 0 \
						and view._partner_deck_option.selected < view._partner_deck_paths.size():
				second_name = view._partner_deck_option.get_item_text(view._partner_deck_option.selected)
				second_path = view._partner_deck_paths[view._partner_deck_option.selected]
		return {
				"nickname": nickname,
				"deck_name": deck_name,
				"deck_path": deck_path,
				"mode": mode,
				"partner_deck_name": second_name if mode == view.C.MODE_TAG else "",
				"partner_deck_path": second_path if mode == view.C.MODE_TAG else "",
				"opponent_deck_name": second_name if mode == view.C.MODE_SELF else "",
				"opponent_deck_path": second_path if mode == view.C.MODE_SELF else "",
				# the active tab decides the role: 0 = Host, 1 = Join
				"host": view._tab_container.current_tab == 0,
				"host_port": int(round(view._host_port_spin.value)),
				"room_password": view._room_password_edit.text,
				"join_ip": view._join_ip_edit.text.strip_edges(),
				"join_port": int(round(view._join_port_spin.value)),
				"format": str(view._format_option.get_item_metadata(view._format_option.selected)),
				"lp": int(round(view._lp_spin.value)),
				"hand": int(round(view._hand_spin.value)),
				"draw": int(round(view._draw_spin.value)),
				"time_limit": int(round(view._time_spin.value)),
				"flag_attack_first": view._attack_first_check.button_pressed,
				"flag_no_shuffle": view._no_shuffle_check.button_pressed,
		}


## Saves every key to AppSettings (the project's convention for boolean
## settings: 1 / 0 - AppSettings reloads everything as strings). The
## second deck is remembered PER MODE (partner for tag, opponent for
## self).
func _persist_config(config: Dictionary) -> void:
		AppSettings.set_setting(view.KEY_NICKNAME, config["nickname"])
		AppSettings.set_setting(view.KEY_DECK_NAME, config["deck_name"])
		AppSettings.set_setting(view.KEY_PARTNER_DECK, config["partner_deck_name"])
		AppSettings.set_setting(view.KEY_OPPONENT_DECK, config["opponent_deck_name"])
		AppSettings.set_setting(view.KEY_MODE, config["mode"])
		AppSettings.set_setting(view.KEY_HOST_PORT, config["host_port"])
		AppSettings.set_setting(view.KEY_ROOM_PASSWORD, config["room_password"])
		AppSettings.set_setting(view.KEY_JOIN_IP, config["join_ip"])
		AppSettings.set_setting(view.KEY_JOIN_PORT, config["join_port"])
		AppSettings.set_setting(view.KEY_FORMAT, config["format"])
		AppSettings.set_setting(view.KEY_LP, config["lp"])
		AppSettings.set_setting(view.KEY_HAND, config["hand"])
		AppSettings.set_setting(view.KEY_DRAW, config["draw"])
		AppSettings.set_setting(view.KEY_TIME_LIMIT, config["time_limit"])
		AppSettings.set_setting(view.KEY_ATTACK_FIRST, 1 if config["flag_attack_first"] else 0)
		AppSettings.set_setting(view.KEY_NO_SHUFFLE, 1 if config["flag_no_shuffle"] else 0)
