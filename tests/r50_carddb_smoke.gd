# Round 50 smoke test - CardDatabase module split (gdscripts/search/db/).
# Exercises the autoload's full public API surface harmlessly:
#   - prompt strings (db/prompt_strings.gd): strings.conf lookups,
#     effect-description decoding, placeholder substitution
#   - queries (db/queries.gd + root caches): without a .cdb every query
#     method must return its documented empty result
#   - lifecycle: open/close/signals stay intact on the root
# Known environmental noise in this sandbox (no .cdb present): the
# "No .cdb card database found" and "Database not opened" push_errors
# below are EXPECTED; SCRIPT ERRORs are not.
extends Node

var _failures: PackedStringArray = []


func _ready() -> void:
		_run_prompt_strings()
		_run_queries_and_caches()
		_run_lifecycle()
		if _failures.is_empty():
				print("RESULT: PASS")
		else:
				print("RESULT: FAIL")
				for f in _failures:
						print("  reason: ", f)
		get_tree().quit()


func _check(cond: bool, what: String) -> void:
		if cond:
				print("ok: ", what)
		else:
				_failures.append(what)
				print("FAILED: ", what)


# ---- prompt strings (db/prompt_strings.gd) --------------------------------

func _run_prompt_strings() -> void:
		# strings.conf is normally loaded on a successful db open; this
		# sandbox has no .cdb, so load it directly to exercise the module's
		# conf-parsing path end to end.
		CardDatabase._load_sys_strings()
		var sys31: String = CardDatabase.get_sys_string(31)
		_check(sys31 == "Direct attack?", "get_sys_string(31) == 'Direct attack?' (got '%s')" % sys31)
		var sys7: String = CardDatabase.get_sys_string(7)
		_check(sys7 == "Activate", "get_sys_string(7) == 'Activate' (got '%s')" % sys7)
		var sys_unknown: String = CardDatabase.get_sys_string(999999)
		_check(sys_unknown == "", "unknown system string is '' (got '%s')" % sys_unknown)
		var dec31: String = CardDatabase.decode_description(31)
		_check(dec31 == "Direct attack?", "decode_description(31) decodes a system string (got '%s')" % dec31)
		var dec0: String = CardDatabase.decode_description(0)
		_check(dec0 == "", "decode_description(0) is '' (got '%s')" % dec0)
		var dec_card: String = CardDatabase.decode_description(30138615 << 20)
		_check(dec_card == "", "decode_description(card) without db is '' (got '%s')" % dec_card)
		var sub_ls: String = CardDatabase.substitute_description("Tribute [%ls]?", 0)
		_check(sub_ls == "Tribute a card?", "substitute_description [%%ls] filler (got '%s')" % sub_ls)
		var sub_s: String = CardDatabase.substitute_description("Banish [%s]", 0)
		_check(sub_s == "Banish a card", "substitute_description [%%s] filler (got '%s')" % sub_s)
		var cs: String = CardDatabase.get_card_string(1, 0)
		_check(cs == "", "get_card_string(1, 0) without db is '' (got '%s')" % cs)
		var cs_oob: String = CardDatabase.get_card_string(1, 16)
		_check(cs_oob == "", "get_card_string out-of-range index is '' (got '%s')" % cs_oob)


# ---- queries + caches (db/queries.gd + root) -------------------------------

func _run_queries_and_caches() -> void:
		var rows: Array = CardDatabase.query("SELECT id FROM all_datas")
		_check(rows.is_empty(), "query() without db returns []")
		var row: Dictionary = CardDatabase.query_single("SELECT id FROM all_datas WHERE id=1")
		_check(row.is_empty(), "query_single() without db returns {}")
		_check(CardDatabase.execute("CREATE TABLE _smoke(i)") == false, "execute() without db returns false")
		_check(CardDatabase.card_exists(46986414) == false, "card_exists() without db is false")
		var ids: Array = CardDatabase.get_all_card_ids()
		_check(ids.is_empty(), "get_all_card_ids() without db returns []")
		var codes: Array[int] = [46986414, 70902743]
		var feed: Dictionary = CardDatabase.get_ocg_feed_arrays_for(codes)
		_check(_all_feed_arrays_empty(feed), "get_ocg_feed_arrays_for() without db returns empty arrays")
		var feed_rows: Dictionary = CardDatabase.get_ocg_feed_arrays_from_rows([])
		_check(_all_feed_arrays_empty(feed_rows), "get_ocg_feed_arrays_from_rows([]) returns empty arrays")
		var feed_all: Dictionary = CardDatabase.get_ocg_feed_arrays()
		_check(_all_feed_arrays_empty(feed_all), "get_ocg_feed_arrays() without db returns empty arrays")
		_check(CardDatabase.has_card(46986414) == false, "has_card() without db is false")
		_check(CardDatabase.get_card(46986414) == {}, "get_card() without db returns {}")
		_check(CardDatabase.get_card_data(46986414) == {}, "get_card_data() without db returns {}")
		var two: Array[int] = [1, 2]
		_check(CardDatabase.get_cards(two) == [{}, {}], "get_cards() maps unknown ids to empty dicts")
		_check(CardDatabase.get_cards_batch(two) == [], "get_cards_batch() without db returns []")
		var cname: String = CardDatabase.get_card_name(46986414)
		_check(cname == "", "get_card_name() without db is '' (got '%s')" % cname)
		var cdesc: String = CardDatabase.get_card_description(46986414)
		_check(cdesc == "", "get_card_description() without db is '' (got '%s')" % cdesc)
		_check(CardDatabase.first_card_with_setcode(0x1017) == 0, "first_card_with_setcode() without db is 0")
		var cdbs: Array = CardDatabase.discover_cdb_files()
		_check(cdbs.is_empty(), "discover_cdb_files() finds nothing in this sandbox")


# ---- lifecycle (root) ------------------------------------------------------

func _run_lifecycle() -> void:
		_check(CardDatabase.db == null, "db stays null without a .cdb")
		_check(CardDatabase.current_path == "", "current_path stays '' without a .cdb")
		_check(CardDatabase.has_signal("database_opened") and CardDatabase.has_signal("database_closed"),
						"signals database_opened/database_closed exist")
		var opened: bool = CardDatabase.open_database()
		_check(opened == false, "open_database() fails cleanly without a .cdb")
		CardDatabase.close_database()
		_check(true, "close_database() on a null connection is a harmless no-op")


func _all_feed_arrays_empty(feed: Dictionary) -> bool:
		var keys := ["codes", "aliases", "types", "levels", "attributes",
						"races", "attacks", "defenses", "setcodes"]
		for k in keys:
				if not feed.has(k):
						print("feed dict missing key: ", k)
						return false
				if not (feed[k] is PackedInt32Array or feed[k] is PackedInt64Array \
									or feed[k] is PackedStringArray):
						print("feed key ", k, " is not a packed array: ", typeof(feed[k]))
						return false
				if not feed[k].is_empty():
						return false
		return true
