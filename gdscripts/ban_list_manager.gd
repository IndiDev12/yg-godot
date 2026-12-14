# BanListManager.gd
# Autoload: parses ygopro `lflist.conf` ban list files and provides
# per-card limit lookups (0 = forbidden, 1 = limited, 2 = semi-limited,
# 3 = unlimited).
#
# Supported file locations (first found wins):
#   user://lflist.conf   - user override
#   res://lflist.conf    - bundled with the project
#
# Both common lflist formats are understood:
#   Classic:  [Section Name]  header + "!id count" entries
#   Fork:     !Section Name   header + "id count --card name" entries
extends Node

signal ban_list_changed(list_name: String)

const USER_LFLIST := "user://lflist.conf"
const RES_LFLIST := "res://lflist.conf"

const BAN_FORBIDDEN := 0
const BAN_LIMITED := 1
const BAN_SEMI_LIMITED := 2
const BAN_UNLIMITED := 3

# name -> Dictionary[int, int]
var _lists: Dictionary = {}
var available_lists: Array[String] = []
var current_list := ""


func _ready() -> void:
		load_lists()
		var saved := str(AppSettings.get_setting("ban_list", ""))
		if saved != "" and _lists.has(saved):
				current_list = saved


# ============================================================
# LOADING
# ============================================================

func load_lists() -> void:
		_lists.clear()
		available_lists.clear()
		var path := _find_lflist()
		if path.is_empty():
				push_warning("[BanListManager] no lflist.conf found (looked in %s and %s)" % [USER_LFLIST, RES_LFLIST])
				return
		_parse_file(path)


func _find_lflist() -> String:
		for candidate in [USER_LFLIST, RES_LFLIST]:
				if FileAccess.file_exists(candidate):
						return candidate
		return ""


func _parse_file(path: String) -> void:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
				push_warning("[BanListManager] cannot open: %s" % path)
				return

		var table: Dictionary = {}
		var section_name := ""
		var in_section := false

		while not f.eof_reached():
				var line := f.get_line().strip_edges()
				if line.is_empty() or line.begins_with("#"):
						continue

				# Classic section header:  [2015.4 TCG]  or  [$2015.4]
				if line.begins_with("[") and line.ends_with("]"):
						section_name = line.substr(1, line.length() - 2).strip_edges()
						if section_name.begins_with("$"):
								section_name = section_name.substr(1)
						if not section_name.is_empty():
								table = {}
								in_section = true
								_lists[section_name] = table
								available_lists.append(section_name)
						continue

				# "!" prefixed line: either a classic ban entry (!id count)
				# or a fork-style section header (!2026.10 TCG).
				if line.begins_with("!"):
						var rest := line.substr(1).strip_edges()
						var tokens := rest.replace("\t", " ").split(" ", false)
						if in_section and tokens.size() >= 2 and tokens[0].is_valid_int() and tokens[1].is_valid_int():
								_add_entry(table, tokens[0], tokens[1])
						elif in_section and tokens.size() == 1 and tokens[0].is_valid_int():
								_add_entry(table, tokens[0], "0")
						elif not rest.is_empty():
								section_name = rest
								table = {}
								in_section = true
								_lists[section_name] = table
								available_lists.append(section_name)
						continue

				# Plain "id count --name" entry (fork format)
				if not in_section:
						continue
				var entry_tokens := line.replace("\t", " ").split(" ", false)
				if entry_tokens.size() >= 2 and entry_tokens[0].is_valid_int() and entry_tokens[1].is_valid_int():
						_add_entry(table, entry_tokens[0], entry_tokens[1])

		f.close()


func _add_entry(table: Dictionary, id_text: String, count_text: String) -> void:
		var card_id := id_text.to_int()
		var count := count_text.to_int()
		if card_id <= 0:
				return
		if count < 0 or count > 3:
				count = 0
		table[card_id] = count


# ============================================================
# SELECTION
# ============================================================

func set_current_list(list_name: String) -> void:
		if list_name != "" and not _lists.has(list_name):
				push_warning("[BanListManager] unknown list: %s" % list_name)
				return
		if list_name == current_list:
				return
		current_list = list_name
		AppSettings.set_setting("ban_list", list_name)
		ban_list_changed.emit(current_list)


func get_current_list() -> String:
		return current_list


func is_list_active() -> bool:
		return current_list != "" and _lists.has(current_list)


## The card id -> limit table of the active list (empty when none is active).
func get_active_table() -> Dictionary:
		if not is_list_active():
				return {}
		return _lists[current_list]


# ============================================================
# LIMIT LOOKUP
# ============================================================

## Returns the limit of a card in the ACTIVE list:
## 0 = forbidden, 1 = limited, 2 = semi-limited, 3 = unlimited/no list.
## Respects the cdb `alias` field (alternate artworks share limits).
func get_limit(card_id: int) -> int:
		if not is_list_active():
				return BAN_UNLIMITED
		var table: Dictionary = _lists[current_list]

		var limit := _lookup(table, card_id)
		if limit != -1:
				return limit

		# alias fallback (alternate arts point at the base card)
		var data := CardDatabase.get_card(card_id)
		if not data.is_empty():
				var alias := int(data.get("alias", 0))
				if alias > 0 and alias != card_id:
						limit = _lookup(table, alias)
						if limit != -1:
								return limit

		return BAN_UNLIMITED


## Maximum number of copies allowed in a deck for the given card.
func get_max_copies(card_id: int) -> int:
		var limit := get_limit(card_id)
		if limit == BAN_FORBIDDEN:
				return 0
		if limit == BAN_LIMITED:
				return 1
		if limit == BAN_SEMI_LIMITED:
				return 2
		return 3


static func _lookup(table: Dictionary, card_id: int) -> int:
		if table.has(card_id):
				return int(table[card_id])
		return -1
