# updater_dialog.gd
# ROUND 33 - the EDOPro-style online updater: downloads the latest
# card SCRIPTS (ProjectIgnis/CardScripts) and CARD DATABASES
# (ProjectIgnis/BabelCDB) straight from GitHub into user://script and
# user://cdb, then re-merges the card database so the editor (and the
# next duel) picks up new cards + scripts immediately.
#
# Opened from the Home menu ("Update card data"). The two sources can
# be toggled independently; the download streams to disk and extracts
# through Godot's ZIPReader (no external tools).
#
# ROUND 33 fixes the two reported problems:
#
# 1. FREEZE ("clicking update freezes the app"): round 32 unzipped the
#    archive (23k+ lua files!) and re-merged the card database ON THE
#    MAIN THREAD - minutes of an unresponsive window. The extraction
#    now runs in a background Thread that reports progress back via
#    call_deferred, so the dialog (and the whole app) stays responsive
#    the entire time. The only remaining main-thread step is the cdb
#    re-merge itself (a few seconds, with the status line painted
#    BEFORE it starts - and the merge is skipped unless the cdb
#    source actually changed).
#
# 2. REDUNDANT DOWNLOADS ("compare local to online to avoid
#    downloading if already current"): before anything is fetched,
#    the ONLINE VERSION of each repository is checked through the
#    GitHub commits API (a few-KB request - the same model EDOPro's
#    updater uses: the latest commit sha IS the version). The sha is
#    compared with the locally recorded one in
#    user://card_data_sync.json, and a source whose sha already
#    matches - and whose files are actually present - is SKIPPED
#    entirely. "Update now" then reports "already up to date, nothing
#    downloaded" instead of pulling 25 MB again. When the check fails
#    (offline, rate-limited) the source falls back to a full refresh,
#    so a failed check never leaves stale data in place.
#
# HOTFIX (same day): the first cut defined the request headers as
# `const HTTP_HEADERS := PackedStringArray([...])` - a constructor
# call is NOT a constant expression, a hard parse error ("Assigned
# value for constant ... isn't a constant expression"). The
# constant is a plain ARRAY LITERAL now (always legal) that the two
# request call sites convert with PackedStringArray(...), and the
# per-source label map became a plain member variable - the script
# carries zero constant-expression edge cases after this.
class_name UpdateDataDialog
extends AcceptDialog

## Emitted once everything requested finished successfully.
signal update_completed

# ------------------------------------------------------------
# the two online sources (the same feeds EDOPro updates from)
# ------------------------------------------------------------
const SCRIPTS_URL := "https://github.com/ProjectIgnis/CardScripts/archive/refs/heads/master.zip"
const CDB_URL := "https://github.com/ProjectIgnis/BabelCDB/archive/refs/heads/master.zip"

# Cheap version probes: the latest commit sha of each repository.
# api.github.com REQUIRES a User-Agent, so every request carries one.
# NOTE: PackedStringArray(...) is a constructor call - NOT a constant
# expression - so the const holds a plain array literal and the
# conversion happens at the call sites.
const SCRIPTS_API := "https://api.github.com/repos/ProjectIgnis/CardScripts/commits/master"
const CDB_API := "https://api.github.com/repos/ProjectIgnis/BabelCDB/commits/master"
const HTTP_HEADERS := [
		"User-Agent: yg-deck-and-duel-simulator",
		"Accept: application/vnd.github+json",
]

# The local "what is installed" record: which commit sha of each
# source was extracted, when, and with how many files.
const SYNC_FILE := "user://card_data_sync.json"
const SYNC_VERSION := 1

const SRC_SCRIPTS := "scripts"
const SRC_CDB := "cdb"

## Per-source outcome of the online version check.
enum CheckState { PENDING, CURRENT, STALE, ERROR }

## Short per-source labels used in the status lines. A plain member
# variable, NOT a const: constant dictionaries keyed by identifier
# constants are legal, but after the round-33 const hotfix this
# stays a member so the script has no constant-expression edge
# cases at all.
var _src_names := {
		SRC_SCRIPTS: "card scripts",
		SRC_CDB: "card databases",
}

var _sources := {
		SRC_SCRIPTS: {
				"label": "Card scripts (ProjectIgnis CardScripts - ~25 MB)",
				"url": SCRIPTS_URL,
				"api": SCRIPTS_API,
				"strip_prefix": "CardScripts-master/",
				"target_dir": "user://script",
				"is_cdb": false,
		},
		SRC_CDB: {
				"label": "Card databases (ProjectIgnis BabelCDB - the cards.cdb set)",
				"url": CDB_URL,
				"api": CDB_API,
				"strip_prefix": "BabelCDB-master/",
				"target_dir": "user://cdb",
				"is_cdb": true,
		},
}

var _checks := {}                # src -> CheckBox
var _row_status := {}            # src -> Label (the per-source version line)
var _progress: ProgressBar
var _status: Label
var _update_btn: Button
var _http: HTTPRequest
var _thread: Thread

# the op queue: [{"op": "check"|"download", "src": SRC_...}]
var _queue: Array = []
var _op: Dictionary = {}
var _op_active := false          # an HTTP request is in flight
var _thread_active := false      # the extraction thread is running
var _running := false             # a real update run (button disabled)
var _update_requested := false   # Update pressed while checks still ran

var _sync: Dictionary = {}       # parsed local sync record
var _check_state := {}           # src -> CheckState
var _online_sha := {}            # src -> latest commit sha online
var _status_refresh_t := 0.0


func _init() -> void:
		title = "Update card data"
		min_size = Vector2i(560, 360)
		ok_button_text = "Close"


func _ready() -> void:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 10)
		add_child(box)

		var intro := Label.new()
		intro.text = "Fetch the latest card scripts and card databases from the ProjectIgnis" + " online repositories (the same sources EDOPro updates from). The online" + " version is checked first - anything already current is skipped."
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		intro.custom_minimum_size = Vector2(520, 0)
		box.add_child(intro)

		for src in [SRC_SCRIPTS, SRC_CDB]:
				var cb := CheckBox.new()
				cb.text = str(_sources[src].get("label", ""))
				cb.button_pressed = true
				box.add_child(cb)
				_checks[src] = cb

				var row := Label.new()
				row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				row.custom_minimum_size = Vector2(520, 0)
				row.add_theme_font_size_override("font_size", 13)
				row.text = "Checking the online version..."
				box.add_child(row)
				_row_status[src] = row

		_progress = ProgressBar.new()
		_progress.min_value = 0.0
		_progress.max_value = 1.0
		_progress.show_percentage = true
		_progress.custom_minimum_size = Vector2(520, 22)
		box.add_child(_progress)

		_status = Label.new()
		_status.text = ""
		_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_status.custom_minimum_size = Vector2(520, 40)
		box.add_child(_status)

		_update_btn = Button.new()
		_update_btn.text = "Update now"
		_update_btn.custom_minimum_size = Vector2(520, 42)
		_update_btn.pressed.connect(_on_update_pressed)
		box.add_child(_update_btn)

		_http = HTTPRequest.new()
		_http.timeout = 12.0
		_http.use_threads = true
		add_child(_http)
		_http.request_completed.connect(_on_request_completed)

		# auto-check the online version every time the dialog opens
		# (two tiny API requests - never a download unless needed),
		# and cancel any in-flight request when it closes.
		about_to_popup.connect(_begin_checks)
		canceled.connect(_on_dialog_closed)
		confirmed.connect(_on_dialog_closed)


func _process(_delta: float) -> void:
		# live download progress (the download itself already runs on
		# its own thread - this only refreshes the bar / status line)
		if not (_op_active and str(_op.get("op", "")) == "download"):
				return
		var now := Time.get_ticks_msec()
		if now - _status_refresh_t < 100:
				return
		_status_refresh_t = now
		var downloaded := _http.get_downloaded_bytes()
		var total := _http.get_body_size()
		if total > 0:
				_progress.value = clampf(float(downloaded) / float(total), 0.0, 1.0)
		var src := str(_op.get("src", ""))
		if total > 0:
				_status.text = "Downloading %s - %s / %s" % [
						_src_names.get(src, src), _human(downloaded), _human(total)]
		else:
				# chunked transfer without a total: keep the byte
				# counter moving so a slow link never looks frozen
				_status.text = "Downloading %s - %s" % [
						_src_names.get(src, src), _human(downloaded)]


func _human(bytes: int) -> String:
		if bytes > 1024 * 1024:
				return "%.1f MB" % (bytes / 1024.0 / 1024.0)
		if bytes > 1024:
				return "%.0f KB" % (bytes / 1024.0)
		return "%d B" % bytes


# ============================================================
# the flow
# ============================================================

## Auto-run on every open: probe the online version of BOTH sources
## (tick boxes untouched - the version lines are pure information).
func _begin_checks() -> void:
		if _op_active or _thread_active or _running or not _queue.is_empty():
				return
		_sync = _read_sync()
		_check_state = {
				SRC_SCRIPTS: CheckState.PENDING,
				SRC_CDB: CheckState.PENDING,
		}
		_online_sha = {}
		_update_requested = false
		_queue = [
				{"op": "check", "src": SRC_SCRIPTS},
				{"op": "check", "src": SRC_CDB},
		]
		for src in [SRC_SCRIPTS, SRC_CDB]:
				_set_row_status(src, "Checking the online version...")
		_advance()


func _on_update_pressed() -> void:
		if _thread_active or _running:
				return
		if _op_active or not _queue.is_empty():
				# version checks still running - remember the intent
				# and start downloading the moment they settle
				_update_requested = true
				_status.text = "Version check still running - the download starts right after."
				return
		_plan_downloads()


## Decides what actually needs downloading: only sources that are NOT
## up to date (or whose check failed / never ran / local files went
## missing). Everything already current is skipped - no download.
func _plan_downloads() -> void:
		var plan: Array = []
		var any_selected := false
		for src in [SRC_SCRIPTS, SRC_CDB]:
				var cb: CheckBox = _checks.get(src)
				if cb == null or not cb.button_pressed:
						continue
				any_selected = true
				var state := int(_check_state.get(src, CheckState.PENDING))
				if state == CheckState.CURRENT and _target_dir_has_files(src):
						# the whole point of round 33: this source is
						# skipped, its ~25 MB never leave the network
						continue
				plan.append({"op": "download", "src": src})
		if not any_selected:
				_status.text = "Nothing selected - tick at least one source."
				return
		if plan.is_empty():
				_progress.value = 1.0
				_status.text = "Everything selected is already up to date - nothing downloaded."
				return
		_queue = plan
		_running = true
		_update_btn.disabled = true
		_status.text = "Starting the download..."
		_advance()


## Runs the next queued operation (checks and downloads share the one
## HTTPRequest node, strictly sequential).
func _advance() -> void:
		if _op_active or _thread_active:
				return
		if _queue.is_empty():
				return
		_op = _queue.pop_front()
		if str(_op.get("op", "")) == "check":
				_start_check(_op)
		else:
				_start_download(_op)


func _start_check(op: Dictionary) -> void:
		var src := str(op.get("src", ""))
		_op_active = true
		_http.timeout = 12.0          # a tiny API call must fail fast
		_http.set_download_file("")    # body through the signal, not a file
		var err := _http.request(str(_sources[src].get("api", "")), PackedStringArray(HTTP_HEADERS))
		if err != OK:
				_op_active = false
				_check_state[src] = CheckState.ERROR
				_set_row_status(src, "Cannot check online (error %d) - Update now re-downloads." % err)
				_advance()


func _start_download(op: Dictionary) -> void:
		var src := str(op.get("src", ""))
		_op_active = true
		_progress.value = 0.0
		var tmp := "user://update_tmp_%d.zip" % Time.get_ticks_msec()
		op["zip_tmp"] = tmp
		_http.timeout = 900.0         # 25+ MB on slow links
		_http.set_download_file(tmp)  # stream to disk (never in RAM)
		var err := _http.request(str(_sources[src].get("url", "")), PackedStringArray(HTTP_HEADERS))
		if err != OK:
				_abort_run("Request failed (%d) - check your connection and retry." % err)


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		_op_active = false
		var op := _op
		_op = {}
		match str(op.get("op", "")):
				"check":
						_handle_check_result(op, result, response_code, body)
				"download":
						_handle_download_result(op, result, response_code)


func _handle_check_result(op: Dictionary, result: int, code: int, body: PackedByteArray) -> void:
		var src := str(op.get("src", ""))
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
				# offline / rate-limited (api.github.com allows 60
				# anonymous calls per hour) - fall back to re-download
				_check_state[src] = CheckState.ERROR
				_set_row_status(src, "Cannot check online (result %d, HTTP %d) - Update now re-downloads." % [result, code])
		else:
				var parsed = JSON.parse_string(body.get_string_from_utf8())
				var sha := ""
				var online_date := ""
				if typeof(parsed) == TYPE_DICTIONARY:
						sha = str(parsed.get("sha", ""))
						var commit = parsed.get("commit", {})
						if typeof(commit) == TYPE_DICTIONARY:
								var committer = commit.get("committer", {})
								if typeof(committer) == TYPE_DICTIONARY:
										# "2026-11-30T18:01:11Z" -> date part
										online_date = str(committer.get("date", "")).substr(0, 10)
				if sha.length() < 7:
						_check_state[src] = CheckState.ERROR
						_set_row_status(src, "Cannot read the online version - Update now re-downloads.")
				else:
						_online_sha[src] = sha
						var local := _local_commit(src)
						if local != "" and local == sha and _target_dir_has_files(src):
								_check_state[src] = CheckState.CURRENT
								_set_row_status(src, "Up to date - the installed version (%s) matches the online one." % _short_sha(local))
						elif local != "" and local == sha:
								# record matches but the files are gone
								# (user wiped user://script etc.) - refresh
								_check_state[src] = CheckState.STALE
								_set_row_status(src, "Files missing locally - %s will be re-downloaded." % _src_names.get(src, src))
						else:
								_check_state[src] = CheckState.STALE
								if local == "":
										_set_row_status(src, "Update available - online %s%s." % [
														_short_sha(sha), _when(online_date)])
								else:
										_set_row_status(src, "Update available - online %s%s, installed %s." % [
														_short_sha(sha), _when(online_date), _short_sha(local)])
		if _queue.is_empty() and _update_requested:
				_update_requested = false
				_plan_downloads()
				return
		_advance()


func _handle_download_result(op: Dictionary, result: int, code: int) -> void:
		if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
				_abort_run("Download failed (result %d, HTTP %d) - retry when online." % [result, code])
				return
		var src := str(op.get("src", ""))
		var job := {
				"src": src,
				"zip_tmp": str(op.get("zip_tmp", "")),
				"strip_prefix": str(_sources[src].get("strip_prefix", "")),
				"target_dir": str(_sources[src].get("target_dir", "")),
				"commit": str(_online_sha.get(src, "")),
				"is_cdb": bool(_sources[src].get("is_cdb", false)),
		}
		# ROUND 33 freeze fix: the 23k-file extraction runs in a
		# background thread and reports back via call_deferred, so
		# the app never blocks. (Round 32 extracted inline here.)
		# NOTE: Thread.start() returns an Error code (0 = success),
		# so the outcome is tested through is_started(), not truthy.
		_thread_active = true
		_thread = Thread.new()
		_thread.start(_extract_thread.bind(job))
		if _thread.is_started():
				_status.text = "Extracting %s in the background - the app stays responsive..." % _src_names.get(src, src)
		else:
				# the thread could not start (extremely rare): fall
				# back to an inline extraction rather than failing
				_thread_active = false
				_extract_thread(job)


# ============================================================
# the extraction worker (runs OFF the main thread)
# ============================================================

## Unzips the downloaded archive into the job's target dir (stripping
## the repository's top-level folder), replacing the previous content,
## then records the installed commit sha. Pure file I/O + JSON - all
## of it safe off the main thread. UI updates go through
## call_deferred (thread-safe by contract).
func _extract_thread(job: Dictionary) -> void:
		var installed := 0
		var zip_path := str(job.get("zip_tmp", ""))
		var strip := str(job.get("strip_prefix", ""))
		var target := str(job.get("target_dir", ""))
		var src := str(job.get("src", ""))
		var reader := ZIPReader.new()
		var err := reader.open(zip_path)
		if err == OK:
				var files := reader.get_files()
				var total := files.size()
				# a clean target dir first (a half-old / half-new pack
				# is worse than the old one alone) - recursively now,
				# the old wipe only saw the top level
				_wipe_dir(target)
				var report := 0
				for f in files:
						var inner: String = f
						if strip != "" and inner.begins_with(strip):
								inner = inner.substr(strip.length())
						if inner.is_empty():
								continue
						var dest := target.path_join(inner)
						if inner.ends_with("/"):
								DirAccess.make_dir_recursive_absolute(dest)
								continue
						DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
						var out := FileAccess.open(dest, FileAccess.WRITE)
						if out != null:
								out.store_buffer(reader.read_file(f))
								out.close()
								installed += 1
								report += 1
								if report >= 400:
										report = 0
										_report_extract_progress.call_deferred(src, installed, total)
				reader.close()
		# the temp zip has done its job (also when the zip was bad -
		# never leave multi-MB litter in user://)
		DirAccess.remove_absolute(zip_path)
		if installed > 0 and str(job.get("commit", "")) != "":
				_write_sync_entry(src, str(job.get("commit", "")), installed)
		_on_extract_done.call_deferred(src, installed)


func _report_extract_progress(src: String, done: int, total: int) -> void:
		if not is_inside_tree():
				return
		_progress.value = float(done) / float(max(total, 1))
		_status.text = "Extracting %s - %d / %d files (background)..." % [
				_src_names.get(src, src), done, total]


## Back on the main thread: join the worker, refresh the row, re-merge
## the card database when a cdb source landed, then continue the queue.
func _on_extract_done(src: String, installed: int) -> void:
		if _thread != null and _thread.is_started():
				_thread.wait_to_finish()
		_thread_active = false
		if installed <= 0:
				_abort_run("The downloaded archive could not be extracted - retry.")
				return
		var tag := ""
		var sha := str(_online_sha.get(src, ""))
		if sha != "":
				tag = " (%s)" % _short_sha(sha)
		_set_row_status(src, "Installed %d files%s." % [installed, tag])
		if not _running:
				# the dialog was closed while extracting: the files and
				# the sync record are already in place, a fresh cdb is
				# picked up at the next start - just stop here
				return
		if bool(_sources[src].get("is_cdb", false)):
				_status.text = "Re-merging the card database (a few seconds)..."
				# let the status paint BEFORE the blocking merge
				await get_tree().process_frame
				CardDatabase.open_database()
				_status.text = "Card database re-merged - new cards are live."
		if _queue.is_empty():
				_finish_run()
		else:
				_advance()


func _finish_run() -> void:
		_running = false
		_update_btn.disabled = false
		_progress.value = 1.0
		_status.text = "Update complete - new cards are live in the editor, and the" + " next duel loads the new scripts. Nothing more to download until" + " the repositories publish a newer commit."
		update_completed.emit()


func _abort_run(msg: String) -> void:
		_queue.clear()
		_running = false
		_update_btn.disabled = false
		_progress.value = 0.0
		_status.text = msg


## Closing the dialog mid-run: kill any in-flight HTTP request (a
## running extraction thread is left to finish on its own - it is in
## the background and its result is written safely).
func _on_dialog_closed() -> void:
		_update_requested = false
		if _thread_active:
				_queue.clear()
				_running = false
				_update_btn.disabled = false
				return
		if _op_active:
				_http.cancel_request()
				_op_active = false
				# drop a half-downloaded temp zip (best effort)
				if str(_op.get("op", "")) == "download":
						DirAccess.remove_absolute(str(_op.get("zip_tmp", "")))
				_op = {}
		_queue.clear()
		_running = false
		_update_btn.disabled = false


# ============================================================
# the local version record (user://card_data_sync.json)
# ============================================================

func _read_sync() -> Dictionary:
		var f := FileAccess.open(SYNC_FILE, FileAccess.READ)
		if f == null:
				return {}
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) != TYPE_DICTIONARY:
				return {}
		if int(parsed.get("version", 0)) != SYNC_VERSION:
				return {}
		return parsed


## The locally installed commit sha of a source ("" when never synced
## or the record predates this format).
func _local_commit(src: String) -> String:
		var sources = _sync.get("sources", {})
		if typeof(sources) != TYPE_DICTIONARY:
				return ""
		var entry = (sources as Dictionary).get(src, {})
		if typeof(entry) != TYPE_DICTIONARY:
				return ""
		return str((entry as Dictionary).get("commit", ""))


## Called from the extraction thread: pure file I/O, no UI, so it is
## safe to run off the main thread (nothing else touches the record
## while a source extracts).
func _write_sync_entry(src: String, commit: String, files: int) -> void:
		var data := _read_sync()
		if int(data.get("version", 0)) != SYNC_VERSION:
				data = {"version": SYNC_VERSION, "sources": {}}
		var sources = data.get("sources", {})
		if typeof(sources) != TYPE_DICTIONARY:
				sources = {}
		sources[src] = {
				"commit": commit,
				"files": files,
				"synced_at": int(Time.get_unix_time_from_system()),
		}
		data["sources"] = sources
		var f := FileAccess.open(SYNC_FILE, FileAccess.WRITE)
		if f == null:
				push_warning("[updater] could not write the version record"
								+ " - the next update re-downloads once")
				return
		f.store_string(JSON.stringify(data, "\t"))
		f.close()


# ============================================================
# small helpers
# ============================================================

func _set_row_status(src: String, text: String) -> void:
		var row: Label = _row_status.get(src)
		if row != null:
				row.text = text


func _target_dir_has_files(src: String) -> bool:
		var target := str(_sources[src].get("target_dir", ""))
		if not DirAccess.dir_exists_absolute(target):
				return false
		if not DirAccess.get_files_at(target).is_empty():
				return true
		return not DirAccess.get_directories_at(target).is_empty()


func _short_sha(sha: String) -> String:
		if sha.length() > 7:
				return sha.substr(0, 7)
		return sha


func _when(date: String) -> String:
		if date.is_empty():
				return ""
		return " (committed %s)" % date


## Recursive directory wipe (files AND subdirectories - the round-32
## wipe only saw the top level, so an older nested layout survived a
## "replace"). Deletes bottom-up, then the emptied folder itself.
func _wipe_dir(path: String) -> void:
		var dir := DirAccess.open(path)
		if dir == null:
				return
		var names: Array[String] = []
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
				if fname != "." and fname != "..":
						names.append(fname)
				fname = dir.get_next()
		dir.list_dir_end()
		for entry_name in names:
				var full := path.path_join(entry_name)
				if DirAccess.dir_exists_absolute(full):
						_wipe_dir(full)
				else:
						dir.remove(entry_name)
		DirAccess.remove_absolute(path)
