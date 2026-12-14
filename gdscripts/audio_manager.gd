# AudioManager.gd
# Autoload: background music + interface sound effects.
#
# Music (per-context, ROUND 41/42):
#   - Built-in procedurally synthesized ambient loop (no files needed)
#   - Deck editor / general music: drop .ogg / .mp3 / .wav into
#     res://assets/audio/music/ or user://audio/music/
#   - MAIN MENU music: res://assets/audio/menu_music/ or user://audio/menu_music/
#   - DUEL background music: res://assets/audio/duel_music/ or
#     user://audio/duel_music/
#   - Each context has its own selected track (settings dialog / duel
#     settings panel); EVERY music track is forced to loop
#
# SFX (mouse + keyboard feedback):
#   - Built-in procedural blips: click, hover, key, add, remove
#   - Optional overrides: <event>.ogg/.mp3/.wav in
#     res://assets/audio/sfx/ or user://audio/sfx/
#   - Every button press / hover is wired automatically
#
# DUEL board interaction sounds (ROUND 41/42: assets/audio/duel_sfx/):
#   - Built-in procedural one-shots; file overrides by name: draw, move,
#     flip, shuffle, lp, phase, turn, click, hover, select, confirm,
#     cancel (a duel_sfx click/hover override ALSO feeds the generic
#     button sounds when no sfx/ file exists)
#
# Animation sounds (ROUND 41/42: assets/audio/anim/):
#   - summon, activate, attack, battle, destroy, negate - played by the
#     duel animation paths; missing files fall back to the matching
#     duel_sfx one-shot, then silence
#
# Settings (persisted through AppSettings):
#   music_enabled, music_volume, music_track, sfx_enabled, sfx_volume
#   main_menu_track, duel_music_enabled, duel_music_track,
#   duel_music_volume, duel_sfx_enabled, duel_sfx_volume
extends Node

const MUSIC_RES_ROOT := "res://assets/audio/music"
const MUSIC_USER_ROOT := "user://audio/music"
const SFX_RES_ROOT := "res://assets/audio/sfx"
const SFX_USER_ROOT := "user://audio/sfx"
# ROUND 41/42: the per-context music + duel sound registries
const MENU_MUSIC_RES_ROOT := "res://assets/audio/menu_music"
const MENU_MUSIC_USER_ROOT := "user://audio/menu_music"
const DUEL_MUSIC_RES_ROOT := "res://assets/audio/duel_music"
const DUEL_MUSIC_USER_ROOT := "user://audio/duel_music"
const DUEL_SFX_RES_ROOT := "res://assets/audio/duel_sfx"
const DUEL_SFX_USER_ROOT := "user://audio/duel_sfx"
const ANIM_RES_ROOT := "res://assets/audio/anim"
const ANIM_USER_ROOT := "user://audio/anim"

const BUILT_IN_TRACK := "(Built-in ambient)"
const MIX_RATE := 44100

var _music_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_round_robin := 0

# event name -> AudioStream
var _sfx_streams: Dictionary = {}
var _music_streams: Dictionary = {}   # track name -> AudioStream
# ROUND 41: per-context track lists (name -> AudioStream)
var _menu_music_streams: Dictionary = {}
var _duel_music_streams: Dictionary = {}
# ROUND 41: duel interaction one-shots + animation sound overrides
var _duel_streams: Dictionary = {}
var _anim_streams: Dictionary = {}
## The music context currently playing ("editor" / "main_menu" / "duel").
var _music_context := "editor"

# unmodified procedural SFX (base for rescan: file overrides replace the
# built-in blips, a rescan without the file restores them)
var _sfx_builtin: Dictionary = {}
var _duel_builtin: Dictionary = {}

var _music_thread: Thread

func _ready() -> void:
		_music_player = AudioStreamPlayer.new()
		_music_player.name = "MusicPlayer"
		add_child(_music_player)

		for i in 10:
				var p := AudioStreamPlayer.new()
				p.name = "SfxPlayer%d" % i
				add_child(p)
				_sfx_players.append(p)

		_generate_sfx()
		_scan_sfx_overrides()
		_scan_music_files()
		# ROUND 41: the per-context registries
		_scan_context_music()
		_generate_duel_sfx()
		_scan_duel_sound_files()

		# synthesize the built-in ambient loop on a worker thread so the
		# editor starts instantly; music starts once it is ready
		_music_thread = Thread.new()
		_music_thread.start(_synthesize_ambient_loop)

		# wire click / hover sounds onto every button (also future ones)
		get_tree().node_added.connect(_on_node_added)

		_apply_music_settings()
		_apply_sfx_settings()


func _exit_tree() -> void:
		if _music_thread != null and _music_thread.is_started():
				_music_thread.wait_to_finish()


# ============================================================
# PUBLIC API
# ============================================================

## Plays a UI sound effect by event name ("click", "hover", "key",
## "add", "remove"). Silently does nothing when SFX are disabled or the
## event is unknown. ROUND 41/42: a duel_sfx click / hover override
## feeds the generic button sounds when no sfx/ file exists.
func play(event: String) -> void:
		if not sfx_enabled():
				return
		if _sfx_streams.has(event):
				_fire_sfx(_sfx_streams[event], sfx_volume())
		elif _duel_streams.has(event) and (event == "click" or event == "hover"):
				_fire_sfx(_duel_streams[event], duel_sfx_volume())


func _fire_sfx(stream: AudioStream, volume: float) -> void:
		var player := _sfx_players[_sfx_round_robin]
		_sfx_round_robin = (_sfx_round_robin + 1) % _sfx_players.size()
		player.stream = stream
		player.volume_db = linear_to_db(clampf(volume, 0.0001, 1.0))
		player.play()


## ROUND 41/42: plays a DUEL interaction sound by event name (draw /
## move / flip / shuffle / lp / phase / turn / select / confirm /
## cancel). Honors the duel-sfx toggle + volume; unknown events do
## nothing.
func play_duel(event: String) -> void:
		if not duel_sfx_enabled() or not _duel_streams.has(event):
				return
		_fire_duel_stream(_duel_streams[event])


## ROUND 41/42: plays an ANIMATION sound (summon / activate / attack /
## battle / destroy / negate). A file in assets/audio/anim/ wins; a
## missing one falls back to the matching duel_sfx one-shot.
func play_anim(event: String) -> void:
		if not duel_sfx_enabled():
				return
		if _anim_streams.has(event):
				_fire_duel_stream(_anim_streams[event])
		elif _duel_streams.has(event):
				_fire_duel_stream(_duel_streams[event])


func _fire_duel_stream(stream: AudioStream) -> void:
		var player := _sfx_players[_sfx_round_robin]
		_sfx_round_robin = (_sfx_round_robin + 1) % _sfx_players.size()
		player.stream = stream
		player.volume_db = linear_to_db(clampf(duel_sfx_volume(), 0.0001, 1.0))
		player.play()


# ============================================================
# PER-CONTEXT MUSIC (ROUND 41)
# ============================================================

## Switches the one music player to a context's selected track. The
## Home menu plays "main_menu", the duel scene "duel", the deck editor
## "editor" (the classic general music). Unknown contexts fall back to
## the editor music.
func play_context(context: String) -> void:
		if _music_context == context and _music_player != null and _music_player.playing:
				return
		_music_context = context
		_apply_music_settings()


func current_context() -> String:
		return _music_context


## The selectable tracks of one context ("main_menu" / "duel" /
## "editor"). Every list starts with the built-in ambient loop.
func get_context_tracks(context: String) -> Array[String]:
		var out: Array[String] = [BUILT_IN_TRACK]
		var reg := _context_registry(context)
		for key in reg.keys():
				out.append(key)
		return out


## The context's selected track name.
func current_context_track(context: String) -> String:
		var key := "music_track"
		if context == "main_menu":
				key = "main_menu_track"
		elif context == "duel":
				key = "duel_music_track"
		var track := str(AppSettings.get_setting(key, BUILT_IN_TRACK))
		var reg := _context_registry(context)
		if track != BUILT_IN_TRACK and not reg.has(track):
				track = BUILT_IN_TRACK
		return track


## Selects a context's track (validates against its registry) and
## applies it immediately when that context is live.
func set_context_track(context: String, track_name: String) -> void:
		var key := "music_track"
		if context == "main_menu":
				key = "main_menu_track"
		elif context == "duel":
				key = "duel_music_track"
		var reg := _context_registry(context)
		if track_name != BUILT_IN_TRACK and not reg.has(track_name):
				return
		AppSettings.set_setting(key, track_name)
		_apply_music_settings()


## The context's music enable / volume read differently for the duel
## (its own settings panel) - helpers used by the duel settings.
func duel_music_enabled() -> bool:
		return int(AppSettings.get_setting("duel_music_enabled", 1)) == 1


func duel_music_volume() -> float:
		return clampf(float(AppSettings.get_setting("duel_music_volume", 0.35)), 0.0, 1.0)


func duel_sfx_enabled() -> bool:
		return int(AppSettings.get_setting("duel_sfx_enabled", 1)) == 1


func duel_sfx_volume() -> float:
		return clampf(float(AppSettings.get_setting("duel_sfx_volume", 0.5)), 0.0, 1.0)


func set_duel_music_enabled(enabled: bool) -> void:
		AppSettings.set_setting("duel_music_enabled", 1 if enabled else 0)
		_apply_music_settings()


func set_duel_music_volume(volume: float) -> void:
		AppSettings.set_setting("duel_music_volume", clampf(volume, 0.0, 1.0))
		_apply_music_settings()


func set_duel_sfx_enabled(enabled: bool) -> void:
		AppSettings.set_setting("duel_sfx_enabled", 1 if enabled else 0)


func set_duel_sfx_volume(volume: float) -> void:
		AppSettings.set_setting("duel_sfx_volume", clampf(volume, 0.0, 1.0))


func _context_registry(context: String) -> Dictionary:
		match context:
				"main_menu":
						return _menu_music_streams
				"duel":
						return _duel_music_streams
		return _music_streams


func _context_enabled(context: String) -> bool:
		if context == "duel":
				return duel_music_enabled()
		return music_enabled()


func _context_volume(context: String) -> float:
		if context == "duel":
				return duel_music_volume()
		return music_volume()


# ============================================================
# EDITOR MUSIC API (the classic general music)
# ============================================================

func get_music_tracks() -> Array[String]:
		return get_context_tracks("editor")


func music_enabled() -> bool:
		return int(AppSettings.get_setting("music_enabled", 1)) == 1


func sfx_enabled() -> bool:
		return int(AppSettings.get_setting("sfx_enabled", 1)) == 1


func music_volume() -> float:
		return clampf(float(AppSettings.get_setting("music_volume", 0.35)), 0.0, 1.0)


func sfx_volume() -> float:
		return clampf(float(AppSettings.get_setting("sfx_volume", 0.5)), 0.0, 1.0)


func current_music_track() -> String:
		return current_context_track("editor")


func set_music_enabled(enabled: bool) -> void:
		AppSettings.set_setting("music_enabled", 1 if enabled else 0)
		_apply_music_settings()


func set_sfx_enabled(enabled: bool) -> void:
		AppSettings.set_setting("sfx_enabled", 1 if enabled else 0)


func set_music_volume(volume: float) -> void:
		AppSettings.set_setting("music_volume", clampf(volume, 0.0, 1.0))
		_apply_music_settings()


func set_sfx_volume(volume: float) -> void:
		AppSettings.set_setting("sfx_volume", clampf(volume, 0.0, 1.0))


func set_music_track(track_name: String) -> void:
		set_context_track("editor", track_name)


## Registry: re-scans the music folders. New files become selectable
## tracks; a removed selected track falls back to the built-in loop.
func rescan_music() -> void:
		for key in _music_streams.keys():
				if key != BUILT_IN_TRACK:
						_music_streams.erase(key)
		_scan_music_files()
		var track := current_music_track()
		if track != BUILT_IN_TRACK and not _music_streams.has(track):
				AppSettings.set_setting("music_track", BUILT_IN_TRACK)
		_apply_music_settings()


## Registry: re-scans the sfx folders. File overrides replace the built-in
## blips again; overrides that disappeared restore the built-in sounds.
func rescan_sfx() -> void:
		_sfx_streams = _sfx_builtin.duplicate()
		_scan_sfx_overrides()


## Registry: re-scans the per-context music + duel sound folders (the
## duel settings panel and the settings dialog call this on open, so
## files dropped in while the app runs become selectable immediately).
func rescan_context_audio() -> void:
		_scan_context_music()
		_scan_duel_sound_files()
		_apply_music_settings()


func _apply_music_settings() -> void:
		if _music_player == null:
				return
		var context := _music_context
		_music_player.volume_db = linear_to_db(clampf(
						_context_volume(context), 0.0001, 1.0))
		if not _context_enabled(context):
				_music_player.stop()
				return
		var stream: AudioStream = null
		var track := current_context_track(context)
		var reg := _context_registry(context)
		if track == BUILT_IN_TRACK:
				stream = reg.get(BUILT_IN_TRACK, null)
		else:
				stream = reg.get(track, null)
		if stream == null:
				return   # built-in loop still synthesizing
		if _music_player.stream != stream:
				_music_player.stream = stream
		if not _music_player.playing:
				_music_player.play()


func _apply_sfx_settings() -> void:
		# volume is applied per play(); nothing else to do
		pass


# ============================================================
# AUTOMATIC BUTTON HOOKS
# ============================================================

func _on_node_added(node: Node) -> void:
		if node is BaseButton:
				var btn := node as BaseButton
				if not btn.pressed.is_connected(_on_button_pressed):
						btn.pressed.connect(_on_button_pressed)
				if not btn.mouse_entered.is_connected(_on_button_hovered):
						btn.mouse_entered.connect(_on_button_hovered)


func _on_button_pressed() -> void:
		play("click")


func _on_button_hovered() -> void:
		play("hover")


# ============================================================
# FILE DISCOVERY
# ============================================================

func _scan_sfx_overrides() -> void:
		var folders := [SFX_RES_ROOT, SFX_USER_ROOT]
		for event in ["click", "hover", "key", "add", "remove"]:
				for folder in folders:
						var stream := _load_first_audio(folder, event)
						if stream != null:
								_sfx_streams[event] = stream
								break


## ROUND 41: the per-context music registries (main menu + duel).
func _scan_context_music() -> void:
		_scan_music_folder_pair(MENU_MUSIC_RES_ROOT, MENU_MUSIC_USER_ROOT, _menu_music_streams)
		_scan_music_folder_pair(DUEL_MUSIC_RES_ROOT, DUEL_MUSIC_USER_ROOT, _duel_music_streams)


func _scan_music_folder_pair(res_root: String, user_root: String, into: Dictionary) -> void:
		for key in into.keys():
				if key != BUILT_IN_TRACK:
						into.erase(key)
		for folder in [res_root, user_root]:
				var dir := DirAccess.open(folder)
				if dir == null:
						continue
				dir.list_dir_begin()
				var fname := dir.get_next()
				while fname != "":
						if not dir.current_is_dir() and fname.get_extension().to_lower() in ["ogg", "mp3", "wav"]:
								var stream := _load_audio(folder.path_join(fname))
								if stream != null:
										_force_music_loop(stream)
										into[fname.get_basename()] = stream
						fname = dir.get_next()
				dir.list_dir_end()


## ROUND 41/42: duel interaction overrides + animation sound files.
## Interactions replace the built-in one-shots per event name; the
## anim folder is a straight name -> stream registry.
func _scan_duel_sound_files() -> void:
		_duel_streams = _duel_builtin.duplicate()
		_anim_streams.clear()
		var duel_events := ["draw", "move", "flip", "shuffle", "lp",
						"phase", "turn", "click", "hover", "select",
						"confirm", "cancel", "summon", "activate",
						"attack", "battle", "destroy", "negate"]
		for event in duel_events:
				for folder in [DUEL_SFX_RES_ROOT, DUEL_SFX_USER_ROOT]:
						var stream := _load_first_audio(folder, event)
						if stream != null:
								_duel_streams[event] = stream
								break
		for folder in [ANIM_RES_ROOT, ANIM_USER_ROOT]:
				var dir := DirAccess.open(folder)
				if dir == null:
						continue
				dir.list_dir_begin()
				var fname := dir.get_next()
				while fname != "":
						if not dir.current_is_dir() and fname.get_extension().to_lower() in ["ogg", "mp3", "wav"]:
								var stream := _load_audio(folder.path_join(fname))
								if stream != null:
										_anim_streams[fname.get_basename()] = stream
						fname = dir.get_next()
				dir.list_dir_end()


func _scan_music_files() -> void:
		for folder in [MUSIC_RES_ROOT, MUSIC_USER_ROOT]:
				var dir := DirAccess.open(folder)
				if dir == null:
						continue
				dir.list_dir_begin()
				var fname := dir.get_next()
				while fname != "":
						if not dir.current_is_dir() and fname.get_extension().to_lower() in ["ogg", "mp3", "wav"]:
								var stream := _load_audio(folder.path_join(fname))
								if stream != null:
										_force_music_loop(stream)
										_music_streams[fname.get_basename()] = stream
						fname = dir.get_next()
				dir.list_dir_end()


func _load_first_audio(folder: String, stem: String) -> AudioStream:
		var dir := DirAccess.open(folder)
		if dir == null:
				return null
		for ext in ["ogg", "mp3", "wav"]:
				var path := folder.path_join("%s.%s" % [stem, ext])
				if FileAccess.file_exists(path):
						var stream := _load_audio(path)
						if stream != null:
								return stream
		return null


## Loads an audio file - imported project files via ResourceLoader, loose
## user:// files through the per-format static loaders.
func _load_audio(path: String) -> AudioStream:
		if ResourceLoader.exists(path):
				var res := ResourceLoader.load(path)
				if res is AudioStream:
						return res
		match path.get_extension().to_lower():
				"ogg":
						return AudioStreamOggVorbis.load_from_file(path)
				"mp3":
						return AudioStreamMP3.load_from_file(path)
				"wav":
						return AudioStreamWAV.load_from_file(path)
		return


## Background music never stops: force the loop flag onto every loaded
## MUSIC stream, for every format. The static loaders (load_from_file)
## default to loop OFF, and an imported resource only carries a loop flag
## when the import options happen to set one - without this, a freshly
## added track played once and fell silent until the next rescan. SFX are
## never looped (they stay one-shot blips).
func _force_music_loop(stream: AudioStream) -> void:
		if stream is AudioStreamOggVorbis:
				(stream as AudioStreamOggVorbis).loop = true
		elif stream is AudioStreamMP3:
				(stream as AudioStreamMP3).loop = true
		elif stream is AudioStreamWAV:
				var wav := stream as AudioStreamWAV
				if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
						wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
						wav.loop_begin = 0
						wav.loop_end = _wav_frame_count(wav)


## Sample-frame count of a WAV stream (loop_end is in sample frames), so
## files without embedded loop points loop over their whole length.
func _wav_frame_count(wav: AudioStreamWAV) -> int:
		if wav.format == AudioStreamWAV.FORMAT_IMA_ADPCM:
				# two 4-bit samples packed per byte
				return int((wav.data.size() * 2) / (2.0 if wav.stereo else 1.0))
		var bytes_per_frame := 2   # FORMAT_16_BITS
		if wav.format == AudioStreamWAV.FORMAT_8_BITS:
				bytes_per_frame = 1
		if wav.stereo:
				bytes_per_frame *= 2
		return int(wav.data.size() / float(bytes_per_frame))

# ============================================================
# PROCEDURAL SYNTHESIS
# ============================================================

## Short interface blips, generated once at startup (tiny, instant).
func _generate_sfx() -> void:
		_sfx_streams["click"] = _blip(0.05, 1400.0, 900.0, 0.5, 0.002)
		_sfx_streams["hover"] = _blip(0.022, 1900.0, 1700.0, 0.16, 0.001)
		_sfx_streams["key"] = _blip(0.03, 980.0, 860.0, 0.28, 0.0015)
		_sfx_streams["add"] = _two_tone(0.07, 660.0, 990.0, 0.4)
		_sfx_streams["remove"] = _two_tone(0.07, 620.0, 370.0, 0.4)
		_sfx_builtin = _sfx_streams.duplicate()


## ROUND 41/42: the duel interaction one-shots (procedural, instant;
## files in assets/audio/duel_sfx/ override any of them by name).
func _generate_duel_sfx() -> void:
		# turn / phase: rising ceremonial two-tone
		_duel_builtin["turn"] = _two_tone(0.12, 523.0, 784.0, 0.34)
		_duel_builtin["phase"] = _blip(0.07, 660.0, 880.0, 0.4, 0.004)
		# draw / move / flip / shuffle: soft airy sweeps
		_duel_builtin["draw"] = _noise_sweep(0.12, 0.2)
		_duel_builtin["move"] = _noise_sweep(0.10, 0.22)
		_duel_builtin["flip"] = _blip(0.06, 480.0, 720.0, 0.3, 0.004)
		_duel_builtin["shuffle"] = _noise_sweep(0.22, 0.3)
		# lp: soft tick
		_duel_builtin["lp"] = _blip(0.06, 990.0, 660.0, 0.3, 0.006)
		# select / confirm / cancel: the prompt trio
		_duel_builtin["select"] = _two_tone(0.06, 660.0, 880.0, 0.3)
		_duel_builtin["confirm"] = _two_tone(0.09, 587.0, 880.0, 0.4)
		_duel_builtin["cancel"] = _two_tone(0.09, 523.0, 330.0, 0.35)
		# summon: rising fanfare triad; activate: shimmer sweep up
		_duel_builtin["summon"] = _triad(0.5)
		_duel_builtin["activate"] = _blip(0.16, 900.0, 1900.0, 0.3, 0.03)
		# attack: fast punch down; battle: double knock
		_duel_builtin["attack"] = _blip(0.12, 1600.0, 240.0, 0.55, 0.01)
		_duel_builtin["battle"] = _two_tone(0.08, 700.0, 350.0, 0.5)
		# destroy / negate: descending crunch
		_duel_builtin["destroy"] = _noise_sweep(0.18, 0.4)
		_duel_builtin["negate"] = _blip(0.14, 420.0, 160.0, 0.45, 0.02)
		# click / hover: the generic button feel (files may override)
		_duel_builtin["click"] = _blip(0.05, 1400.0, 900.0, 0.5, 0.002)
		_duel_builtin["hover"] = _blip(0.022, 1900.0, 1700.0, 0.16, 0.001)
		_duel_streams = _duel_builtin.duplicate()


## One sine sweep with an exponential decay envelope.
func _blip(duration: float, f_from: float, f_to: float, gain: float, decay: float) -> AudioStreamWAV:
		var n := int(duration * MIX_RATE)
		var data := PackedByteArray()
		data.resize(n * 2)
		for i in n:
				var t := float(i) / MIX_RATE
				var phase_progress := float(i) / maxf(1.0, float(n - 1))
				var freq := lerpf(f_from, f_to, phase_progress)
				var env := exp(-t / maxf(0.0001, decay))
				var s := sin(TAU * freq * t) * env * gain
				var v := int(clampf(s, -1.0, 1.0) * 32767.0)
				data.encode_s16(i * 2, v)
		return _wav_from_mono(data)


## Two sequential tones (rising = add, falling = remove).
func _two_tone(half_len: float, f1: float, f2: float, gain: float) -> AudioStreamWAV:
		var half := int(half_len * MIX_RATE)
		var n := half * 2
		var data := PackedByteArray()
		data.resize(n * 2)
		for i in n:
				var t := float(i) / MIX_RATE
				var freq := f1 if i < half else f2
				var local_t := t if i < half else t - half_len
				var env := exp(-local_t / (half_len * 0.6)) * (1.0 if i < half else 0.9)
				var s := sin(TAU * freq * t) * env * gain
				var v := int(clampf(s, -1.0, 1.0) * 32767.0)
				data.encode_s16(i * 2, v)
		return _wav_from_mono(data)


## A filtered-noise whoosh (card slides / deck shuffles).
func _noise_sweep(duration: float, gain: float) -> AudioStreamWAV:
		var n := int(duration * MIX_RATE)
		var data := PackedByteArray()
		data.resize(n * 2)
		var rng := RandomNumberGenerator.new()
		rng.seed = 20261204
		var prev := 0.0
		for i in n:
				var t := float(i) / maxf(1.0, float(n - 1))
				# band-pass-ish: low-passed noise, envelope humped mid-way
				prev = lerpf(prev, rng.randf() * 2.0 - 1.0, 0.35)
				var env := sin(PI * t)
				var s := prev * env * gain
				var v := int(clampf(s, -1.0, 1.0) * 32767.0)
				data.encode_s16(i * 2, v)
		return _wav_from_mono(data)


## A short rising fanfare triad (summon).
func _triad(total: float) -> AudioStreamWAV:
		var n := int(total * MIX_RATE)
		var data := PackedByteArray()
		data.resize(n * 2)
		var notes := [392.0, 494.0, 587.0, 784.0]
		var seg := n / notes.size()
		for i in n:
				var t := float(i) / MIX_RATE
				var idx := mini(i / seg, notes.size() - 1)
				var local := t - (float(idx) * total / notes.size())
				var env := exp(-local / 0.16)
				var s := sin(TAU * float(notes[idx]) * t) * env * 0.4
				s += sin(TAU * float(notes[idx]) * 2.0 * t) * env * 0.08
				var v := int(clampf(s, -1.0, 1.0) * 32767.0)
				data.encode_s16(i * 2, v)
		return _wav_from_mono(data)


func _wav_from_mono(data: PackedByteArray) -> AudioStreamWAV:
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = MIX_RATE
		wav.stereo = false
		wav.data = data
		return wav


## Slow ambient pad loop: four detuned sine voices over a soft sub bass,
## moving through a dark chord progression with gentle crossfades and a
## breathing LFO. Runs on a worker thread and registers itself when done.
func _synthesize_ambient_loop() -> void:
		var rate := 22050
		var chord_len := 6.0
		# Am - F - C - G (mellow, slightly melancholic)
		var chords := [
				[110.0, 164.81, 220.0, 261.63],        # A2 E3 A3 C4
				[87.31, 130.81, 174.61, 220.0],        # F2 C3 F3 A3
				[130.81, 196.0, 261.63, 329.63],       # C3 G3 C4 E4
				[98.0, 146.83, 196.0, 246.94],         # G2 D3 G3 B3
		]
		var n := int(chord_len * 4.0 * rate)
		var data := PackedByteArray()
		data.resize(n * 2)

		for i in n:
				var t := float(i) / rate
				var chord_idx := int(t / chord_len) % chords.size()
				var chord_t := fmod(t, chord_len)
				var chord: Array = chords[chord_idx]

				# gentle crossfade envelope per chord
				var env := 1.0
				if chord_t < 1.2:
						env = chord_t / 1.2
				elif chord_t > chord_len - 1.2:
						env = (chord_len - chord_t) / 1.2
				env = clampf(env, 0.0, 1.0)

				# breathing LFO
				var lfo := 0.85 + 0.15 * sin(TAU * 0.05 * t)

				var s := 0.0
				for voice in 4:
						var f: float = chord[voice]
						# main + slightly detuned copy for chorus width
						s += sin(TAU * f * t) * 0.20
						s += sin(TAU * f * 1.003 * t + 0.7) * 0.11
				# soft sub bass on the chord root
				var root: float = chord[0] * 0.5
				s += sin(TAU * root * t) * 0.22

				s *= env * lfo * 0.16
				var v := int(clampf(s, -1.0, 1.0) * 32767.0)
				data.encode_s16(i * 2, v)

		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = rate
		wav.stereo = false
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
		wav.data = data

		# hand the result back to the main thread
		call_deferred("_register_builtin_music", wav)


func _register_builtin_music(wav: AudioStreamWAV) -> void:
		_music_streams[BUILT_IN_TRACK] = wav
		_menu_music_streams[BUILT_IN_TRACK] = wav
		_duel_music_streams[BUILT_IN_TRACK] = wav
		if _music_thread != null and _music_thread.is_started():
				_music_thread.wait_to_finish()
		# the user may have enabled music before the loop was ready
		_apply_music_settings()
