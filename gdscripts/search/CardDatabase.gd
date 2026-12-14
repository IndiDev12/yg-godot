extends Node

signal database_opened
signal database_closed

## Card database layer.
##
## EVERY *.cdb file found in the cdb folders is loaded, WHATEVER ITS NAME
## and HOWEVER MANY there are. SQLite allows at most 10 ATTACHed
## databases per connection, so the files are NOT all attached at once:
## all sources are MERGED into one unified database file
## (user://cdb_cache/merged.cdb). Each source is attached ALONE, copied
## in column-by-column BY NAME, and detached again - the attach limit
## can never be reached, any number of cdb files merges.
##
## The merged database is CACHED: a manifest (path / size / modified
## time of every source that actually merged) is compared on startup,
## so the merge re-runs only when a cdb file was added, removed or
## changed - or was skipped last time (retry). All queries go
## through the all_datas / all_texts views over the merged tables, so
## search, deck rules, ban lists and previews see one unified card pool.
## Drop a new .cdb into the folder and restart the editor - no code or
## config change needed.

## Scanned folders, in priority order. On file-name conflicts the earlier
## folder wins (project data over user:// overrides).
const CDB_FOLDERS := ["res://cdb", "user://cdb"]

## Preferred first source: cards.cdb (when present) is merged FIRST, so
## on duplicate card ids its data wins over any later file's.
const MAIN_DB_NAME := "cards.cdb"

## Cache folder: merged database + manifest + copies of PCK-packed
## source files.
const CACHE_DIR := "user://cdb_cache"
const MERGED_DB_NAME := "merged.cdb"
const MANIFEST_NAME := "manifest.json"
## Bump to force a rebuild of an existing cache (merge logic / merged
## schema changed). v2 (round 11): round 10's merge SQL had a string
## format bug, so every source failed to copy while the manifest still
## claimed success - all round-10 caches are empty and MUST rebuild.
const MERGE_VERSION := 2

## Standard ygopro column sets - the merge anchor. Source files may list
## the columns in ANY order and may carry EXTRA columns (ignored). A
## source missing a required column is skipped with a warning; missing
## str columns are simply left NULL.
const DATAS_COLUMNS: PackedStringArray = [
		"id", "ot", "alias", "setcode", "type",
		"atk", "def", "level", "race", "attribute", "category",
]
const TEXTS_REQUIRED: PackedStringArray = ["id", "name", "desc"]
const TEXTS_ALL: PackedStringArray = [
		"id", "name", "desc",
		"str1", "str2", "str3", "str4", "str5", "str6", "str7", "str8",
		"str9", "str10", "str11", "str12", "str13", "str14", "str15", "str16",
]

const _CREATE_DATAS_SQL := """
CREATE TABLE "datas" (
\t"id" INTEGER PRIMARY KEY,
\t"ot" INTEGER,
\t"alias" INTEGER,
\t"setcode" INTEGER,
\t"type" INTEGER,
\t"atk" INTEGER,
\t"def" INTEGER,
\t"level" INTEGER,
\t"race" INTEGER,
\t"attribute" INTEGER,
\t"category" INTEGER
);"""

const _CREATE_TEXTS_SQL := """
CREATE TABLE "texts" (
\t"id" INTEGER PRIMARY KEY,
\t"name" TEXT,
\t"desc" TEXT,
\t"str1" TEXT, "str2" TEXT, "str3" TEXT, "str4" TEXT,
\t"str5" TEXT, "str6" TEXT, "str7" TEXT, "str8" TEXT,
\t"str9" TEXT, "str10" TEXT, "str11" TEXT, "str12" TEXT,
\t"str13" TEXT, "str14" TEXT, "str15" TEXT, "str16" TEXT
);"""

var db: SQLite
var current_path := ""

var _card_cache: Dictionary[int, Dictionary] = {}
var _name_cache: Dictionary[int, String] = {}
var _desc_cache: Dictionary[int, String] = {}

## Prompt-string + query modules (round 50 split of this file into
## single-responsibility modules, zero behavior change - the public
## methods below delegate 1:1). This autoload script deliberately
## has NO class_name: an autoload script with a class_name of the
## same name is a Godot 4 parse error ("Class ... hides an autoload
## singleton"), so the modules hold a loosely typed back-reference
## instead (see db/prompt_strings.gd).
const _DbPromptStrings := preload("res://gdscripts/search/db/prompt_strings.gd")
const _DbQuery := preload("res://gdscripts/search/db/queries.gd")

var _prompt_strings: _DbPromptStrings
var _queries: _DbQuery


func _init() -> void:
		_prompt_strings = _DbPromptStrings.new(self)
		_queries = _DbQuery.new(self)


func _ready() -> void:
		open_database()


## Opens the database layer. Without an argument the cdb folders are
## scanned and EVERY *.cdb file is merged into one unified database
## (cached in user://cdb_cache), with the all_datas / all_texts views
## over the merged tables. An explicit path merges exactly that one file
## into a throwaway database (the normal cache stays untouched).
func open_database(path: String = "") -> bool:
		var files: Array[String] = []
		if path == "":
				files = discover_cdb_files()
		else:
				files.append(path)
		if files.is_empty():
				push_error("No .cdb card database found in: " + ", ".join(CDB_FOLDERS))
				return false

		if db != null:
				close_database()

		# Merge order: cards.cdb first (wins duplicate ids), then the rest
		# alphabetically - deterministic, official data never gets shadowed.
		var ordered := _priority_order(files)

		# One-off opens (explicit path) use their own throwaway merge file
		# so the normal cache is never polluted.
		var use_cache := path == ""
		var merged_path := CACHE_DIR.path_join(MERGED_DB_NAME)
		if not use_cache:
				merged_path = CACHE_DIR.path_join("oneoff.cdb")

		if not use_cache or _merge_needed(ordered, merged_path):
				if not _rebuild_merged_database(ordered, merged_path, use_cache):
						return false
		else:
				# Fast path: sources unchanged since the last successful merge.
				print("cdb: merged cache up to date, opening it directly")

		if not _open_merged(merged_path):
				if not use_cache:
						return false
				# A cache this broken would break every startup - rebuild
				print("cdb: merged cache unreadable, rebuilding...")
				if not _rebuild_merged_database(ordered, merged_path, use_cache):
						return false
				if not _open_merged(merged_path):
						return false

		# Safety net: a corrupt or foreign cache file must rebuild, not
		# break the editor.
		if not _has_all_columns(_table_columns_on(db, "main", "datas"), DATAS_COLUMNS):
				if not use_cache:
						push_error("cdb: merged database has no standard datas table")
						close_database()
						return false
				print("cdb: merged cache invalid, rebuilding...")
				close_database()
				if not _rebuild_merged_database(ordered, merged_path, use_cache):
						return false
				if not _open_merged(merged_path):
						return false

		_card_cache.clear()
		_name_cache.clear()
		_desc_cache.clear()
		_load_sys_strings()

		_create_unified_views()

		# PRELOAD ALL CARDS INTO MEMORY (from the merged database via views)
		print("Preloading card database into memory...")
		_preload_all_cards()

		database_opened.emit()
		return true


## Opens the merged database file on `db` (fresh connection).
func _open_merged(merged_path: String) -> bool:
		db = SQLite.new()
		db.path = merged_path
		if db.open_db():
				current_path = merged_path
				return true
		push_error("Failed to open merged card database: " + merged_path)
		db = null
		return false


## Scans every cdb folder and returns the .cdb files found (any file
## name, case-insensitive extension). The list is sorted by file name so
## the merge order - and with it the duplicate-id resolution - is
## deterministic.
func discover_cdb_files() -> Array[String]:
		var by_name := {}   # file name -> first folder's path for it
		for folder in CDB_FOLDERS:
				var dir := DirAccess.open(folder)
				if dir == null:
						continue
				dir.list_dir_begin()
				var fname := dir.get_next()
				while fname != "":
						if not dir.current_is_dir() \
										and fname.get_extension().to_lower() == "cdb" \
										and not by_name.has(fname):
								by_name[fname] = folder.path_join(fname)
						fname = dir.get_next()
				dir.list_dir_end()
		var names := by_name.keys()
		names.sort()
		var paths: Array[String] = []
		for fname in names:
				paths.append(by_name[fname])
		return paths


## Merge order: cards.cdb first (its data wins duplicate card ids),
## every other file alphabetically after it.
func _priority_order(files: Array[String]) -> Array[String]:
		var ordered: Array[String] = []
		for path in files:
				if path.get_file() == MAIN_DB_NAME:
						ordered.append(path)
		for path in files:
				if path.get_file() != MAIN_DB_NAME:
						ordered.append(path)
		return ordered


## True when the merged cache must be (re)built: no cache yet, no
## readable manifest, a different merge version, or any source file
## added / removed / changed (path, size or modified time). The
## manifest lists only sources that actually merged, so a file skipped
## last time also forces a rebuild - a transient failure (e.g. a file
## locked by antivirus) heals itself on the next start.
func _merge_needed(files: Array[String], merged_path: String) -> bool:
		if not FileAccess.file_exists(merged_path):
				return true
		var f := FileAccess.open(CACHE_DIR.path_join(MANIFEST_NAME), FileAccess.READ)
		if f == null:
				return true
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) != TYPE_DICTIONARY:
				return true
		if int(parsed.get("version", 0)) != MERGE_VERSION:
				return true
		var stored = parsed.get("files", [])
		if typeof(stored) != TYPE_ARRAY or stored.size() != files.size():
				return true
		for i in files.size():
				var entry = stored[i]
				if typeof(entry) != TYPE_DICTIONARY:
						return true
				var fp := _file_fingerprint(files[i])
				if str(entry.get("p", "")) != files[i] \
								or int(entry.get("s", -1)) != fp[0] \
								or int(entry.get("m", -1)) != fp[1]:
						return true
		return false


## [size, mtime] of a file ([-1, 0] when unreadable).
func _file_fingerprint(path: String) -> Array:
		var size := -1
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
				size = f.get_length()
				f.close()
		return [size, int(FileAccess.get_modified_time(path))]


## Writes the manifest describing exactly what was merged, so the next
## startup can skip the merge until a cdb file changes.
func _write_manifest(files: Array[String]) -> void:
		var entries: Array = []
		for path in files:
				var fp := _file_fingerprint(path)
				entries.append({"p": path, "s": fp[0], "m": fp[1]})
		var f := FileAccess.open(CACHE_DIR.path_join(MANIFEST_NAME), FileAccess.WRITE)
		if f == null:
				push_warning("cdb: could not write manifest (cache will be rebuilt next start)")
				return
		f.store_string(JSON.stringify({"version": MERGE_VERSION, "files": entries}, "\t"))
		f.close()


## (Re)builds the merged database from every source file. Sources are
## attached ONE AT A TIME (attach, copy, detach), so SQLite's limit of
## 10 attached databases per connection can never be reached - ANY
## number of cdb files merges. A file that cannot be attached, is not a
## database, or lacks the required columns is skipped with a warning -
## it must never block the editor. Returns false only when the merge
## file itself cannot be created. With write_cache the manifest lists
## ONLY the sources that actually merged, so a skipped file is retried
## on the next start instead of the gap being cached forever; one-off
## merges never touch the cache manifest.
func _rebuild_merged_database(files: Array[String], merged_path: String, write_cache: bool) -> bool:
		var t0 := Time.get_ticks_msec()
		DirAccess.make_dir_recursive_absolute(CACHE_DIR)

		# Drop the old cache first: a half-finished merge must never be
		# mistaken for a complete one later (manifest is only written after
		# a successful merge).
		_delete_cache_file(MANIFEST_NAME)
		_delete_cache_file(MERGED_DB_NAME)

		var dbm := SQLite.new()
		dbm.path = merged_path
		if not dbm.open_db():
				push_error("cdb: cannot create merged database: " + merged_path)
				return false
		dbm.query("PRAGMA journal_mode=MEMORY;")
		dbm.query("PRAGMA synchronous=OFF;")
		dbm.query(_CREATE_DATAS_SQL)
		dbm.query(_CREATE_TEXTS_SQL)

		var merged := 0
		var merged_files: Array[String] = []
		var alias_no := 0
		for path in files:
				var abs_path := _prepare_source_path(path)
				if abs_path == "":
						push_warning("cdb: file not accessible, skipped: " + path)
						continue
				alias_no += 1
				var alias := "cdb%d" % alias_no
				# Single quotes inside the OS path must be doubled for SQL.
				var sql_attach := "ATTACH DATABASE '%s' AS %s;" % [abs_path.replace("'", "''"), alias]
				if not dbm.query(sql_attach):
						push_warning("cdb: ATTACH failed, skipped: " + abs_path)
						continue
				if _merge_one_source(dbm, alias, path):
						merged += 1
						merged_files.append(path)
				dbm.query("DETACH DATABASE %s;" % alias)

		dbm.close_db()
		if write_cache:
				_write_manifest(merged_files)
		print("cdb: merged %d/%d databases into %s (%d ms)" % [
				merged, files.size(), merged_path, Time.get_ticks_msec() - t0,
		])
		return true


## Copies one attached source into the merged tables. Columns are
## selected BY NAME, so a cdb with the same columns in a different
## order still merges correctly, and extra columns in the source are
## ignored. Duplicate card ids: INSERT OR IGNORE keeps the earlier
## file's row (cards.cdb, merged first, wins).
func _merge_one_source(dbm: SQLite, alias: String, path: String) -> bool:
		var d_cols := _table_columns_on(dbm, alias, "datas")
		var t_cols := _table_columns_on(dbm, alias, "texts")
		if not _has_all_columns(d_cols, DATAS_COLUMNS) \
						or not _has_all_columns(t_cols, TEXTS_REQUIRED):
				push_warning("cdb: structure mismatch (needs standard ygopro"
								+ " datas/texts tables), merged without it: " + path)
				return false
		var d_list := _quoted(DATAS_COLUMNS)
		# Only the str columns the source actually has - missing ones stay
		# NULL instead of failing the whole file.
		var t_src: PackedStringArray = []
		for col in TEXTS_ALL:
				if col == "id" or col == "name" or col == "desc" or t_cols.has(col):
						t_src.append(col)
		var t_list := _quoted(t_src)
		# The % format operator binds TIGHTER than +, so a concatenated
		# query MUST be parenthesized before % is applied to it - formatting
		# only the second fragment was round 11's bug (a raw "%s" then
		# reached SQLite: 'near "%": syntax error', every merge failed).
		var sql_d := ("INSERT OR IGNORE INTO main.datas (%s)"
						+ " SELECT %s FROM %s.datas;") % [d_list, d_list, alias]
		var ok_d := dbm.query(sql_d)
		var sql_t := ("INSERT OR IGNORE INTO main.texts (%s)"
						+ " SELECT %s FROM %s.texts;") % [t_list, t_list, alias]
		var ok_t := dbm.query(sql_t)
		if not ok_d or not ok_t:
				push_warning("cdb: merging failed, skipped: " + path)
				return false
		return true


## SQLite ATTACH needs a real OS file path. res:// / user:// paths are
## globalized (real folders in the editor); a file that only exists in
## the virtual FS (packed inside an exported PCK) is copied once to
## user://cdb_cache/sources/ and the copy is attached.
func _prepare_source_path(path: String) -> String:
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path):
				return abs_path
		if not FileAccess.file_exists(path):
				return ""   # does not exist at all
		var src_dir := CACHE_DIR.path_join("sources")
		DirAccess.make_dir_recursive_absolute(src_dir)
		var cached := src_dir.path_join(path.get_file())
		if not FileAccess.file_exists(cached) \
						or FileAccess.get_md5(path) != FileAccess.get_md5(cached):
				var bytes := FileAccess.get_file_as_bytes(path)
				if bytes.is_empty():
						return ""
				var f := FileAccess.open(cached, FileAccess.WRITE)
				if f == null:
						return ""
				f.store_buffer(bytes)
				f.close()
		return ProjectSettings.globalize_path(cached)


## (Re)creates the TEMP views every query uses: all_datas / all_texts
## over the merged tables, with the standard columns in standard order.
func _create_unified_views() -> void:
		db.query("DROP VIEW IF EXISTS temp.all_datas;")
		db.query("DROP VIEW IF EXISTS temp.all_texts;")
		db.query("CREATE TEMP VIEW all_datas AS SELECT %s FROM main.datas;"
						% _quoted(DATAS_COLUMNS))
		db.query("CREATE TEMP VIEW all_texts AS SELECT %s FROM main.texts;"
						% _quoted(TEXTS_ALL))


## Deletes a file from the cache folder (missing files are fine).
func _delete_cache_file(file_name: String) -> void:
		var dir := DirAccess.open(CACHE_DIR)
		if dir != null and dir.file_exists(file_name):
				var err := dir.remove(file_name)
				if err != OK:
						push_warning("cdb: could not delete cache file: " + file_name)


## Column names of <schema>.<table> (empty when the table is missing or
## the query fails - e.g. a corrupt file).
func _table_columns_on(conn: SQLite, schema: String, table: String) -> PackedStringArray:
		var cols: PackedStringArray = []
		if conn == null or not conn.query("PRAGMA %s.table_info(%s);" % [schema, table]):
				return cols
		for row in conn.query_result:
				cols.append(str(row.get("name", "")))
		return cols


## Does `have` contain every column in `required`? Extra columns are
## fine - they are simply not merged.
func _has_all_columns(have: PackedStringArray, required: PackedStringArray) -> bool:
		for col in required:
				if not have.has(col):
						return false
		return true


## Comma-separated quoted column list: "id", "ot", ...
func _quoted(columns: PackedStringArray) -> String:
		var quoted: PackedStringArray = []
		for col in columns:
				quoted.append('"%s"' % col)
		return ", ".join(quoted)


func _preload_all_cards() -> void:
		# Query the unified views instead of the base tables
		var rows := query("""
		SELECT *
		FROM all_datas
		JOIN all_texts ON all_datas.id = all_texts.id
		""")

		for row in rows:
				var card_id = int(row["id"])
				_card_cache[card_id] = row
				_name_cache[card_id] = row.get("name", "")
				_desc_cache[card_id] = row.get("desc", "")

		print("Preloaded ", _card_cache.size(), " cards.")


func close_database() -> void:

		if db == null:
				return

		db.close_db()
		db = null
		current_path = ""

		database_closed.emit()


func query(sql: String) -> Array:

		if db == null:
				push_error("Database not opened")
				return []

		var success := db.query(sql)

		if !success:
				push_error("SQL error:\n" + sql)
				return []

		return db.query_result


func query_single(sql: String) -> Dictionary:

		var rows := query(sql)

		if rows.is_empty():
				return {}

		return rows[0]


func execute(sql: String) -> bool:

		if db == null:
				return false

		return db.query(sql)


func card_exists(card_id: int) -> bool:
		return _queries.card_exists(card_id)


#
# CARD CACHE
#


func get_cards_batch(ids: Array[int]) -> Array[Dictionary]:
		var cards: Array[Dictionary] = []
		for id in ids:
				var card := get_card(id)
				if !card.is_empty():
						cards.append(card)
		return cards


func get_card(card_id: int) -> Dictionary:
		if _card_cache.has(card_id):
				return _card_cache[card_id]
		return {}


# ============================================================
# PROMPT STRINGS (effect descriptions / system strings)
# - moved to db/prompt_strings.gd (DbPromptStrings module); the
# autoload API below delegates 1:1 (round 50 split, zero change).
# ============================================================

## One system string by its classic index ("", when unknown).
func get_sys_string(index: int) -> String:
		return _prompt_strings.get_sys_string(index)

## The card's str-table entry for a 0-based string index (str1..str16).
func get_card_string(code: int, string_index: int) -> String:
		return _prompt_strings.get_card_string(code, string_index)

## Decodes one engine effect-description number (delegated).
func decode_description(desc: int, context_code := 0) -> String:
		return _prompt_strings.decode_description(desc, context_code)

## Fills the [%ls] / %s placeholders of a decoded prompt string (delegated).
func substitute_description(text: String, context_code := 0) -> String:
		return _prompt_strings.substitute_description(text, context_code)

## Loads the system-string table from strings.conf (delegated).
func _load_sys_strings() -> void:
		_prompt_strings._load_sys_strings()


func get_card_data(card_id: int) -> Dictionary:
		return get_card(card_id)


## True when the card exists in the loaded database.
func has_card(card_id: int) -> bool:
		return _card_cache.has(card_id)


## Any card code whose setcode list contains the given setcode
## (announce_card auto-answer needs a real, declarable card code).
## Returns 0 when nothing matches.
func first_card_with_setcode(setcode: int) -> int:
		var needle := "0x%x" % setcode
		for card_id in _card_cache:
				var row: Dictionary = _card_cache[card_id]
				var raw := str(row.get("setcode", ""))
				if raw.is_empty():
						continue
				for token in raw.split(" ", false):
						var value := 0
						if token.begins_with("0x") or token.begins_with("0X"):
								value = token.substr(2).hex_to_int()
						else:
								value = token.to_int()
						if value == setcode or token.to_lower() == needle:
								return int(card_id)
		return 0


func get_cards(ids: Array[int]) -> Array[Dictionary]:

		var cards: Array[Dictionary] = []

		for id in ids:
				cards.append(
						get_card(id)
				)

		return cards


#
# NAME CACHE
#


func get_card_name(card_id: int) -> String:
		if _name_cache.has(card_id):
				return _name_cache[card_id]

		var row := query_single(
				"SELECT name FROM all_texts WHERE id=%d" % card_id
		)

		var card_name := ""

		if !row.is_empty():
				card_name = row.name

		_name_cache[card_id] = card_name

		return card_name


#
# DESCRIPTION CACHE
#


func get_card_description(card_id: int) -> String:
		if _desc_cache.has(card_id):
				return _desc_cache[card_id]

		var row := query_single(
				"SELECT desc FROM all_texts WHERE id=%d" % card_id
		)

		var desc := ""

		if !row.is_empty():
				desc = row.desc

		_desc_cache[card_id] = desc

		return desc


func get_all_card_ids() -> Array[int]:
		return _queries.get_all_card_ids()


## Duel-time engine feed (see db/queries.gd for the full doc).
func get_ocg_feed_arrays_for(codes: Array[int]) -> Dictionary:
		return _queries.get_ocg_feed_arrays_for(codes)


func get_ocg_feed_arrays_from_rows(rows: Array) -> Dictionary:
		return _queries.get_ocg_feed_arrays_from_rows(rows)


func get_ocg_feed_arrays() -> Dictionary:
		var codes := PackedInt32Array()
		var aliases := PackedInt32Array()
		var types := PackedInt32Array()
		var levels := PackedInt32Array()
		var attributes := PackedInt32Array()
		var races := PackedInt64Array()
		var attacks := PackedInt32Array()
		var defenses := PackedInt32Array()
		var setcodes := PackedStringArray()
		for card_id in _card_cache:
				var row: Dictionary = _card_cache[card_id]
				codes.append(int(row.get("id", card_id)))
				aliases.append(int(row.get("alias", 0)))
				types.append(int(row.get("type", 0)))
				levels.append(int(row.get("level", 0)))
				attributes.append(int(row.get("attribute", 0)))
				races.append(int(row.get("race", 0)))
				attacks.append(int(row.get("atk", 0)))
				defenses.append(int(row.get("def", 0)))
				setcodes.append(str(row.get("setcode", "")))
		return {
				"codes": codes, "aliases": aliases, "types": types,
				"levels": levels, "attributes": attributes, "races": races,
				"attacks": attacks, "defenses": defenses, "setcodes": setcodes,
		}
