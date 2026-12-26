class_name AudioController
extends Node

## Lightweight procedural PCM SFX synthesizer using pre-generated AudioStreamWAV clips
## and a small polyphonic AudioStreamPlayer pool (zero external .wav dependencies,
## safe in --headless and live 4K Windows builds).

const SAMPLE_RATE: int = 22050
const POOL_SIZE: int = 12
const VOICE_BUS_NAME: String = "VoiceAI"
const MUSIC_BUS_NAME: String = "Music"
const MUSIC_MANIFEST_PATH: String = "res://data/music_manifest.json"
const MUSIC_ASSET_DIR: String = "res://assets/audio/music"
const MUSIC_USER_DIR: String = "user://music"
const MUSIC_DUCK_DB: float = -5.5
const CARRIER_BASE_DB: float = -30.0

const FX_IDX_HPF: int = 0
const FX_IDX_LPF: int = 1
const FX_IDX_EQ: int = 2
const FX_IDX_DIST: int = 3
const FX_IDX_COMP: int = 4
const FX_IDX_REV: int = 5
const FX_IDX_CHORUS: int = 6

static var _music_path_cache: Dictionary = {}
static var _music_path_scanned: bool = false
static var _music_manifest_cache: Array = []
static var _music_duck_db_offset: float = 0.0
static var _global_menu_audio: AudioController = null

var _headless_dummy_audio: bool = false
var _clips: Dictionary = {}
var _voice_clips: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_cursor: int = 0
var _charge_player: AudioStreamPlayer = null
var _voice_player: AudioStreamPlayer = null
var _carrier_player: AudioStreamPlayer = null
var _carrier_tween: Tween = null
var _charge_active: bool = false
var _voice_transmission_active: bool = false
var _voice_uses_radio_ptt: bool = false
var _voice_seq: int = 0
var _last_voice_gain: float = 0.90

# Adaptive persistent Music deck state (used on GlobalMenuAudio root controller)
var _music_deck_a: AudioStreamPlayer = null
var _music_deck_b: AudioStreamPlayer = null
var _music_active_deck: int = 0
var _music_xfade_tween: Tween = null
var _music_duck_tween: Tween = null
var _music_context: String = ""
var _music_biome_id: int = -1
var _music_playlist: Array[Dictionary] = []
var _music_playlist_idx: int = -1
var _music_current_id: String = ""
var _music_missing_logged: bool = false
var _pending_music_context: String = ""
var _pending_music_biome: int = -1
var _pending_voice_cue: Dictionary = {}

const FACTION_TURN_VOICES := [
	"res://assets/audio/voice/turn_ironworks.mp3",
	"res://assets/audio/voice/turn_biosphere.mp3",
	"res://assets/audio/voice/turn_aetherium.mp3",
	"res://assets/audio/voice/turn_rustbelt.mp3",
]

const WEATHER_VOICES := {
	"solar_flare": "res://assets/audio/voice/weather_solar_flare.mp3",
	"meteor_shower": "res://assets/audio/voice/weather_meteor_shower.mp3",
	"storm_squall": "res://assets/audio/voice/weather_storm_squall.mp3",
	"lightning_storm": "res://assets/audio/voice/weather_lightning_storm.mp3",
	"seismic_quake": "res://assets/audio/voice/weather_seismic_quake.mp3",
	"cryo_geyser": "res://assets/audio/voice/weather_cryo_geyser.mp3",
}

const FACTION_VOICE_PROFILES := [
	{ # 0: IRONWORKS — Deep warm Ship AI (foundry warmth)
		"pitch": 0.96,
		"chime": "faction_chime_0",
		"lp_hz": 8800.0,
		"drive": 0.05,
		"eq_chest_db": 2.2,
		"eq_pres_db": 0.6,
		"chorus": false,
	},
	{ # 1: BIOSPHERE — Warm alto Ship AI (velvet resonance)
		"pitch": 1.00,
		"chime": "faction_chime_1",
		"lp_hz": 9400.0,
		"drive": 0.03,
		"eq_chest_db": 1.8,
		"eq_pres_db": 0.8,
		"chorus": false,
	},
	{ # 2: AETHERIUM — Warm alto Ship AI (crystalline halo shimmer)
		"pitch": 1.01,
		"chime": "faction_chime_2",
		"lp_hz": 9800.0,
		"drive": 0.03,
		"eq_chest_db": 1.5,
		"eq_pres_db": 1.1,
		"chorus": true,
	},
	{ # 3: RUSTBELT — Deepest warm Ship AI (heavy industrial bass)
		"pitch": 0.95,
		"chime": "faction_chime_3",
		"lp_hz": 8400.0,
		"drive": 0.06,
		"eq_chest_db": 2.5,
		"eq_pres_db": 0.5,
		"chorus": false,
	},
]

const DEFAULT_VOICE_PROFILE := {
	"pitch": 1.00,
	"chime": "menu_confirm",
	"lp_hz": 9200.0,
	"drive": 0.04,
	"eq_chest_db": 1.8,
	"eq_pres_db": 0.7,
	"chorus": false,
}

const ALERT_VOICE_PROFILE := {
	"pitch": 0.99,
	"chime": "enemy_turn",
	"lp_hz": 9600.0,
	"drive": 0.05,
	"eq_chest_db": 2.0,
	"eq_pres_db": 1.2,
	"chorus": false,
}


static func get_voice_mode() -> int:
	var gs: Object = GameSession
	var raw: Variant = gs.get("voice_mode")
	if raw == null:
		return 0
	return clampi(int(raw), 0, 1)


static func ensure_voice_ai_bus() -> int:
	var bus_idx: int = AudioServer.get_bus_index(VOICE_BUS_NAME)
	var needs_rack: bool = false
	if bus_idx == -1:
		bus_idx = AudioServer.bus_count
		AudioServer.add_bus(bus_idx)
		AudioServer.set_bus_name(bus_idx, VOICE_BUS_NAME)
		AudioServer.set_bus_send(bus_idx, "Master")
		needs_rack = true
	else:
		var cnt: int = AudioServer.get_bus_effect_count(bus_idx)
		if cnt == 0:
			needs_rack = true
		else:
			for i in range(cnt):
				if AudioServer.get_bus_effect(bus_idx, i) is AudioEffectDelay:
					needs_rack = true
					break

	if needs_rack:
		AudioServer.set_bus_send(bus_idx, "Master")
		while AudioServer.get_bus_effect_count(bus_idx) > 0:
			AudioServer.remove_bus_effect(bus_idx, 0)

		# 0: High-pass filter (65 Hz) — clears sub-rumble while preserving deep bass warmth
		var hpf := AudioEffectHighPassFilter.new()
		hpf.cutoff_hz = 65.0
		hpf.resonance = 0.50
		hpf.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(bus_idx, hpf)

		# 1: Silky warm low-pass (~9.2 kHz) — natural human breath with zero harsh/screechy highs
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 9200.0
		lpf.resonance = 0.50
		lpf.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(bus_idx, lpf)

		# 2: 10-band ship-AI broadcast EQ (deep velvety bass warmth + smooth natural mids)
		var eq := AudioEffectEQ10.new()
		eq.set_band_gain_db(0, -3.5)  # 31 Hz headroom cleanup
		eq.set_band_gain_db(1, 0.5)   # 62 Hz deep sub weight
		eq.set_band_gain_db(2, 2.0)   # 125 Hz rich ship-AI bass warmth
		eq.set_band_gain_db(3, 1.8)   # 250 Hz velvety chest body
		eq.set_band_gain_db(4, -1.2)  # 500 Hz clear boxiness
		eq.set_band_gain_db(5, 0.8)   # 1000 Hz smooth articulation
		eq.set_band_gain_db(6, -0.6)  # 2000 Hz non-fatiguing mids
		eq.set_band_gain_db(7, 0.7)   # 4000 Hz crisp presence
		eq.set_band_gain_db(8, -1.5)  # 8000 Hz tame sibilance
		eq.set_band_gain_db(9, -3.5)  # 16000 Hz zero harsh air
		AudioServer.add_bus_effect(bus_idx, eq)

		# 3: Ultra-subtle analog console warmth (keeps voices vivid and human)
		var dist := AudioEffectDistortion.new()
		dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
		dist.drive = 0.04
		dist.pre_gain = 0.0
		dist.post_gain = 0.0
		dist.keep_hf_hz = 9500.0
		AudioServer.add_bus_effect(bus_idx, dist)

		# 4: Clean studio broadcast compressor for smooth theatrical vocal glue
		var comp := AudioEffectCompressor.new()
		comp.threshold = -14.0
		comp.ratio = 2.4
		comp.gain = 1.6
		comp.attack_us = 3500.0
		comp.release_ms = 120.0
		comp.mix = 1.0
		AudioServer.add_bus_effect(bus_idx, comp)

		# 5: Sleek orbital bridge room depth (complements mastered holographic stereo echo)
		var rev := AudioEffectReverb.new()
		rev.predelay_msec = 20.0
		rev.predelay_feedback = 0.05
		rev.room_size = 0.22
		rev.damping = 0.68
		rev.spread = 0.65
		rev.hipass = 0.14
		rev.wet = 0.08
		rev.dry = 0.95
		AudioServer.add_bus_effect(bus_idx, rev)

		# 6: Refined harmonic shimmer reserved for Aetherium (disabled by default)
		var chorus := AudioEffectChorus.new()
		chorus.voice_count = 2
		chorus.dry = 0.95
		chorus.wet = 0.08
		chorus.set_voice_delay_ms(0, 11.0)
		chorus.set_voice_rate_hz(0, 0.70)
		chorus.set_voice_depth_ms(0, 0.9)
		chorus.set_voice_level_db(0, -6.5)
		chorus.set_voice_cutoff_hz(0, 6800.0)
		chorus.set_voice_pan(0, -0.35)
		chorus.set_voice_delay_ms(1, 16.5)
		chorus.set_voice_rate_hz(1, 1.05)
		chorus.set_voice_depth_ms(1, 1.1)
		chorus.set_voice_level_db(1, -7.0)
		chorus.set_voice_cutoff_hz(1, 6800.0)
		chorus.set_voice_pan(1, 0.35)
		AudioServer.add_bus_effect(bus_idx, chorus)
		AudioServer.set_bus_effect_enabled(bus_idx, FX_IDX_CHORUS, false)
	return bus_idx


static func apply_voice_profile(profile: Dictionary) -> void:
	var bus_idx: int = ensure_voice_ai_bus()
	if bus_idx < 0:
		return
	var cnt: int = AudioServer.get_bus_effect_count(bus_idx)
	if cnt > FX_IDX_LPF:
		var lpf := AudioServer.get_bus_effect(bus_idx, FX_IDX_LPF) as AudioEffectLowPassFilter
		if lpf != null:
			lpf.cutoff_hz = float(profile.get("lp_hz", 10500.0))
	if cnt > FX_IDX_EQ:
		var eq := AudioServer.get_bus_effect(bus_idx, FX_IDX_EQ) as AudioEffectEQ10
		if eq != null:
			eq.set_band_gain_db(3, float(profile.get("eq_chest_db", 1.2)))
			eq.set_band_gain_db(7, float(profile.get("eq_pres_db", 1.2)))
	if cnt > FX_IDX_DIST:
		var dist := AudioServer.get_bus_effect(bus_idx, FX_IDX_DIST) as AudioEffectDistortion
		if dist != null:
			dist.drive = float(profile.get("drive", 0.04))
	if cnt > FX_IDX_CHORUS:
		AudioServer.set_bus_effect_enabled(bus_idx, FX_IDX_CHORUS, bool(profile.get("chorus", false)))


static func ensure_music_bus() -> int:
	var bus_idx: int = AudioServer.get_bus_index(MUSIC_BUS_NAME)
	if bus_idx == -1:
		bus_idx = AudioServer.bus_count
		AudioServer.add_bus(bus_idx)
		AudioServer.set_bus_name(bus_idx, MUSIC_BUS_NAME)
		AudioServer.set_bus_send(bus_idx, "Master")
	sync_music_bus_volume()
	return bus_idx


static func sync_music_bus_volume() -> void:
	var bus_idx: int = AudioServer.get_bus_index(MUSIC_BUS_NAME)
	if bus_idx == -1:
		return
	var vol: float = clampf(GameSession.music_volume * GameSession.master_volume, 0.0, 1.5)
	if vol <= 0.001:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(vol) - 5.0 + _music_duck_db_offset)


static func apply_music_volume() -> void:
	sync_music_bus_volume()


static func load_music_manifest() -> Array:
	if not _music_manifest_cache.is_empty():
		return _music_manifest_cache
	if not FileAccess.file_exists(MUSIC_MANIFEST_PATH):
		return []
	var raw: String = FileAccess.get_file_as_string(MUSIC_MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and (parsed as Dictionary).has("tracks") and (parsed as Dictionary)["tracks"] is Array:
		_music_manifest_cache = (parsed as Dictionary)["tracks"]
	return _music_manifest_cache


static func play_menu_music(tree: SceneTree) -> void:
	var ctrl := ensure_global_menu_audio(tree)
	if ctrl == null:
		return
	ctrl.start_music_context("menu", -1)


static func play_planet_music(tree: SceneTree, biome_id: int) -> void:
	var ctrl := ensure_global_menu_audio(tree)
	if ctrl == null:
		return
	ctrl.start_music_context("map", biome_id)


static func stop_global_music(tree: SceneTree) -> void:
	var ctrl := ensure_global_menu_audio(tree)
	if ctrl == null:
		return
	ctrl.stop_music()


static func set_music_ducked(tree: SceneTree, ducked: bool) -> void:
	var ctrl := ensure_global_menu_audio(tree)
	if ctrl == null:
		return
	ctrl._apply_music_duck(ducked)


static func ensure_global_menu_audio(tree: SceneTree) -> AudioController:
	if tree == null or tree.root == null:
		return null
	var existing := tree.root.get_node_or_null("GlobalMenuAudio") as AudioController
	if existing != null and is_instance_valid(existing):
		_global_menu_audio = existing
		return existing
	if _global_menu_audio != null and is_instance_valid(_global_menu_audio) and not _global_menu_audio.is_queued_for_deletion():
		return _global_menu_audio
	var ctrl := AudioController.new()
	ctrl.name = "GlobalMenuAudio"
	_global_menu_audio = ctrl
	if tree.root.is_node_ready():
		tree.root.add_child(ctrl)
	else:
		tree.root.add_child.call_deferred(ctrl)
	return ctrl


static func play_global_voice_cue(tree: SceneTree, voice_path: String, chime_key: String = "menu_confirm", gain: float = 0.90) -> void:
	var ctrl := ensure_global_menu_audio(tree)
	if ctrl == null:
		return
	ctrl.play_comms_voice(voice_path, chime_key, gain, -1)


func _ready() -> void:
	_headless_dummy_audio = _is_dummy_audio()
	ensure_voice_ai_bus()
	ensure_music_bus()
	_build_clips()
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "SfxPlayer_%d" % i
		add_child(p)
		_pool.append(p)

	_charge_player = AudioStreamPlayer.new()
	_charge_player.name = "ChargeLoopPlayer"
	_charge_player.stream = _clips.get("charge_loop")
	_charge_player.volume_db = -14.0
	add_child(_charge_player)

	_carrier_player = AudioStreamPlayer.new()
	_carrier_player.name = "CommsCarrierPlayer"
	_carrier_player.stream = _clips.get("comms_carrier_bed")
	_carrier_player.volume_db = -60.0
	add_child(_carrier_player)

	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "VoiceAIPlayer"
	_voice_player.bus = VOICE_BUS_NAME
	_voice_player.finished.connect(_on_voice_finished)
	add_child(_voice_player)

	if name == "GlobalMenuAudio":
		_music_deck_a = AudioStreamPlayer.new()
		_music_deck_a.name = "MusicDeckA"
		_music_deck_a.bus = MUSIC_BUS_NAME
		_music_deck_a.volume_db = -60.0
		_music_deck_a.finished.connect(_on_music_deck_a_finished)
		add_child(_music_deck_a)

		_music_deck_b = AudioStreamPlayer.new()
		_music_deck_b.name = "MusicDeckB"
		_music_deck_b.bus = MUSIC_BUS_NAME
		_music_deck_b.volume_db = -60.0
		_music_deck_b.finished.connect(_on_music_deck_b_finished)
		add_child(_music_deck_b)

	var settings_bus := GameSession.get_settings_bus()
	if settings_bus != null and not settings_bus.settings_changed.is_connected(_on_settings_changed):
		settings_bus.settings_changed.connect(_on_settings_changed)

	if not _pending_music_context.is_empty():
		var ctx: String = _pending_music_context
		var bid: int = _pending_music_biome
		_pending_music_context = ""
		_pending_music_biome = -1
		start_music_context(ctx, bid)
	if not _pending_voice_cue.is_empty():
		var vc: Dictionary = _pending_voice_cue.duplicate()
		_pending_voice_cue.clear()
		play_comms_voice(String(vc.get("path", "")), String(vc.get("chime", "menu_confirm")), float(vc.get("gain", 0.90)), int(vc.get("faction", -1)))


func _is_dummy_audio() -> bool:
	return AudioServer.get_driver_name() == "Dummy" or DisplayServer.get_name() == "headless"


func _safe_play(p: AudioStreamPlayer, from_pos: float = 0.0) -> void:
	if p == null or _headless_dummy_audio:
		return
	p.play(from_pos)


func _release_player(p: AudioStreamPlayer) -> void:
	if p != null and is_instance_valid(p):
		p.stop()
		p.stream = null


func _exit_tree() -> void:
	if _global_menu_audio == self:
		_global_menu_audio = null
	var settings_bus := GameSession.get_settings_bus()
	if settings_bus != null and settings_bus.settings_changed.is_connected(_on_settings_changed):
		settings_bus.settings_changed.disconnect(_on_settings_changed)
	if _carrier_tween != null and is_instance_valid(_carrier_tween):
		_carrier_tween.kill()
		_carrier_tween = null
	if _music_xfade_tween != null and is_instance_valid(_music_xfade_tween):
		_music_xfade_tween.kill()
		_music_xfade_tween = null
	if _music_duck_tween != null and is_instance_valid(_music_duck_tween):
		_music_duck_tween.kill()
		_music_duck_tween = null
	for p in _pool:
		_release_player(p)
	_release_player(_charge_player)
	_release_player(_carrier_player)
	_release_player(_voice_player)
	_release_player(_music_deck_a)
	_release_player(_music_deck_b)
	for child in get_children():
		if child is AudioStreamPlayer:
			_release_player(child as AudioStreamPlayer)
	_clips.clear()
	_voice_clips.clear()
	_pending_voice_cue.clear()


func _on_music_deck_a_finished() -> void:
	_on_music_deck_finished(0)


func _on_music_deck_b_finished() -> void:
	_on_music_deck_finished(1)


func _set_music_duck_db_offset(v: float) -> void:
	_music_duck_db_offset = v
	sync_music_bus_volume()


func _on_settings_changed() -> void:
	sync_music_bus_volume()
	if get_voice_mode() == 1 and (_voice_transmission_active or (_voice_player != null and _voice_player.playing)):
		stop_voice_transmission()


func _apply_music_duck(ducked: bool) -> void:
	if not is_inside_tree():
		return
	if _music_duck_tween != null and is_instance_valid(_music_duck_tween):
		_music_duck_tween.kill()
	var target: float = MUSIC_DUCK_DB if ducked else 0.0
	var dur: float = 0.16 if ducked else 0.45
	_music_duck_tween = create_tween()
	_music_duck_tween.tween_method(_set_music_duck_db_offset, _music_duck_db_offset, target, dur)


func _load_music_stream_by_path(path: String) -> AudioStream:
	if path.is_empty():
		return null
	if path.begins_with("res://"):
		var res := load(path) as AudioStream
		if res != null:
			return res
	var ext: String = path.get_extension().to_lower()
	if FileAccess.file_exists(path):
		var abs_p: String = ProjectSettings.globalize_path(path)
		if ext == "mp3" and ClassDB.class_exists(&"AudioStreamMP3"):
			var mp3 := AudioStreamMP3.load_from_file(abs_p)
			if mp3 != null:
				return mp3
		elif ext == "ogg":
			var ogg := AudioStreamOggVorbis.load_from_file(abs_p)
			if ogg != null:
				return ogg
	return null


func _load_music_stream_by_id(track_id: String) -> AudioStream:
	_scan_music_paths_once()
	return _load_music_stream_by_path(String(_music_path_cache.get(track_id, "")))


func _scan_dir_for_audio(dir_path: String, dir_priority: int, found_priorities: Dictionary) -> void:
	var files: PackedStringArray = DirAccess.get_files_at(dir_path)
	for raw_fname in files:
		var fname: String = raw_fname
		if fname.ends_with(".import"):
			fname = fname.substr(0, fname.length() - 7)
		elif fname.ends_with(".remap"):
			fname = fname.substr(0, fname.length() - 6)
		var ext: String = fname.get_extension().to_lower()
		var ext_priority: int = 0
		if ext == "mp3":
			ext_priority = 30
		elif ext == "ogg":
			ext_priority = 20
		elif ext == "wav":
			ext_priority = 10
		else:
			continue
		var tid: String = fname.get_basename()
		if tid.is_empty():
			continue
		var score: int = ext_priority + dir_priority
		if score > int(found_priorities.get(tid, 0)):
			found_priorities[tid] = score
			_music_path_cache[tid] = "%s/%s" % [dir_path, fname]


func _scan_music_paths_once() -> void:
	if _music_path_scanned:
		return
	_music_path_scanned = true
	var found_priorities: Dictionary = {}
	_scan_dir_for_audio(MUSIC_ASSET_DIR, 2, found_priorities)
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(MUSIC_USER_DIR)):
		_scan_dir_for_audio(MUSIC_USER_DIR, 1, found_priorities)


func _collect_available_tracks(context: String, biome_id: int) -> Array[Dictionary]:
	_scan_music_paths_once()
	var manifest: Array = load_music_manifest()
	var primary: Array[Dictionary] = []
	var secondary: Array[Dictionary] = []
	for item in manifest:
		if not (item is Dictionary):
			continue
		var d := item as Dictionary
		var tid: String = String(d.get("id", ""))
		if tid.is_empty() or not _music_path_cache.has(tid):
			continue
		var entry := {"id": tid, "title": String(d.get("title", tid)), "path": String(_music_path_cache[tid])}
		var ctx: String = String(d.get("context", "map"))
		var bid: int = int(d.get("biome_id", -1))
		if context == "menu":
			if ctx == "menu":
				primary.append(entry)
			else:
				secondary.append(entry)
		else:
			if ctx == "map" and bid == biome_id:
				primary.append(entry)
			elif ctx == "map":
				secondary.append(entry)
	if not primary.is_empty():
		return primary
	return secondary


func start_music_context(context: String, biome_id: int = -1) -> void:
	ensure_music_bus()
	if DisplayServer.get_name() == "headless":
		return
	if not is_inside_tree() or _music_deck_a == null or _music_deck_b == null:
		_pending_music_context = context
		_pending_music_biome = biome_id
		return
	var active_player: AudioStreamPlayer = _music_deck_a if _music_active_deck == 0 else _music_deck_b
	if _music_context == context and _music_biome_id == biome_id and active_player != null and active_player.playing:
		return
	_music_context = context
	_music_biome_id = biome_id
	_music_playlist = _collect_available_tracks(context, biome_id)
	if _music_playlist.is_empty():
		if not _music_missing_logged:
			_music_missing_logged = true
			print("[AudioController] Music engine ready (45-track manifest loaded). Run tools/generate_soundtrack_45.ps1 to populate assets/audio/music/.")
		return
	_music_playlist.shuffle()
	_music_playlist_idx = 0
	_crossfade_to_track(_music_playlist[0], 1.5)


func stop_music() -> void:
	_pending_music_context = ""
	_pending_music_biome = -1
	_music_context = ""
	_music_biome_id = -1
	_music_playlist.clear()
	_music_playlist_idx = -1
	_music_current_id = ""
	if _music_xfade_tween != null and is_instance_valid(_music_xfade_tween):
		_music_xfade_tween.kill()
		_music_xfade_tween = null
	if _music_deck_a != null and is_instance_valid(_music_deck_a):
		_music_deck_a.stop()
	if _music_deck_b != null and is_instance_valid(_music_deck_b):
		_music_deck_b.stop()


func _on_music_deck_finished(deck_idx: int) -> void:
	if deck_idx != _music_active_deck or _music_playlist.is_empty():
		return
	_music_playlist_idx = (_music_playlist_idx + 1) % _music_playlist.size()
	if _music_playlist_idx == 0 and _music_playlist.size() > 1:
		var last_id: String = _music_current_id
		_music_playlist.shuffle()
		if String(_music_playlist[0]["id"]) == last_id:
			_music_playlist.push_back(_music_playlist.pop_front())
	_crossfade_to_track(_music_playlist[_music_playlist_idx], 1.2)


func _crossfade_to_track(track: Dictionary, fade_sec: float = 1.5) -> void:
	if _music_deck_a == null or _music_deck_b == null:
		return
	var stream: AudioStream = track.get("stream") as AudioStream
	if stream == null:
		var cached_path: String = String(track.get("path", ""))
		if not cached_path.is_empty():
			stream = _load_music_stream_by_path(cached_path)
		else:
			stream = _load_music_stream_by_id(String(track.get("id", "")))
	if stream == null:
		return
	var from_deck: AudioStreamPlayer = _music_deck_a if _music_active_deck == 0 else _music_deck_b
	var next_idx: int = 1 - _music_active_deck
	var to_deck: AudioStreamPlayer = _music_deck_a if next_idx == 0 else _music_deck_b
	_music_active_deck = next_idx
	_music_current_id = String(track.get("id", ""))

	if _music_xfade_tween != null and is_instance_valid(_music_xfade_tween):
		_music_xfade_tween.kill()
	to_deck.stream = stream
	to_deck.volume_db = -50.0
	_safe_play(to_deck)
	_music_xfade_tween = create_tween()
	_music_xfade_tween.set_parallel(true)
	_music_xfade_tween.tween_property(to_deck, "volume_db", 0.0, fade_sec).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if from_deck.playing:
		_music_xfade_tween.tween_property(from_deck, "volume_db", -50.0, fade_sec).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_music_xfade_tween.chain().tween_callback(from_deck.stop)


func _start_carrier_bed(gain: float) -> void:
	if _carrier_player == null:
		return
	var bed := _clips.get("comms_carrier_bed") as AudioStream
	if bed == null:
		return
	if _carrier_tween != null and is_instance_valid(_carrier_tween):
		_carrier_tween.kill()
	_carrier_player.stream = bed
	var vol_scale: float = clampf(gain * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.5)
	var target_db: float = CARRIER_BASE_DB + linear_to_db(vol_scale)
	if not _carrier_player.playing:
		_carrier_player.volume_db = -54.0
		_safe_play(_carrier_player)
	_carrier_tween = create_tween()
	_carrier_tween.tween_property(_carrier_player, "volume_db", target_db, 0.045)


func _stop_carrier_bed(immediate: bool = false) -> void:
	if _carrier_player == null:
		return
	if _carrier_tween != null and is_instance_valid(_carrier_tween):
		_carrier_tween.kill()
		_carrier_tween = null
	if immediate or not _carrier_player.playing:
		_carrier_player.stop()
		_carrier_player.volume_db = -60.0
		return
	_carrier_tween = create_tween()
	_carrier_tween.tween_property(_carrier_player, "volume_db", -60.0, 0.14)
	_carrier_tween.tween_callback(_carrier_player.stop)


func _on_voice_finished() -> void:
	if not _voice_transmission_active:
		return
	var had_radio_ptt: bool = _voice_uses_radio_ptt
	_voice_transmission_active = false
	_voice_uses_radio_ptt = false
	_stop_carrier_bed(false)
	set_music_ducked(get_tree(), false)
	apply_voice_profile(DEFAULT_VOICE_PROFILE)
	if had_radio_ptt:
		play_sfx("comms_ptt_out", clampf(_last_voice_gain * 0.42, 0.15, 0.55), 1.0)


func stop_voice_transmission() -> void:
	_voice_seq += 1
	_voice_transmission_active = false
	_voice_uses_radio_ptt = false
	if _voice_player != null and _voice_player.playing:
		_voice_player.stop()
	_stop_carrier_bed(true)
	set_music_ducked(get_tree(), false)
	apply_voice_profile(DEFAULT_VOICE_PROFILE)


func play_comms_voice(voice_path: String, chime_key: String = "menu_confirm", gain: float = 0.90, faction_id: int = -1) -> void:
	if not is_inside_tree() or _voice_player == null:
		_pending_voice_cue = {"path": voice_path, "chime": chime_key, "gain": gain, "faction": faction_id}
		return
	var profile: Dictionary = DEFAULT_VOICE_PROFILE
	var use_radio_ptt: bool = (faction_id >= 0)
	if faction_id >= 0:
		profile = FACTION_VOICE_PROFILES[posmod(faction_id, FACTION_VOICE_PROFILES.size())]
	var resolved_chime: String = chime_key if (not chime_key.is_empty() and _clips.has(chime_key)) else String(profile.get("chime", "menu_confirm"))
	var voice_mode: int = get_voice_mode()

	# Tactical Chimes Only mode: zero TTS playback, lush layered bridge chime + subtle mic click
	if voice_mode == 1:
		stop_voice_transmission()
		if use_radio_ptt:
			play_sfx("comms_ptt_in", clampf(gain * 0.28, 0.12, 0.42), 1.0)
		play_sfx(resolved_chime, clampf(gain * 0.88, 0.25, 1.15), 1.0)
		return

	# Comms Voices mode: clean futuristic bridge chime for UI (faction_id < 0),
	# or full tactical radio PTT + carrier bed for battlefield faction comms (faction_id >= 0)
	if use_radio_ptt:
		play_sfx("comms_ptt_in", clampf(gain * 0.40, 0.16, 0.52), 1.0)
	var chime_gain: float = gain * (0.64 if faction_id >= 0 else 0.42)
	play_sfx(resolved_chime, clampf(chime_gain, 0.20, 0.95), 1.0)

	if _voice_player == null:
		return
	var stream: AudioStream = _voice_clips.get(voice_path) as AudioStream
	if stream == null and not voice_path.is_empty() and ResourceLoader.exists(voice_path):
		stream = load(voice_path) as AudioStream
		_voice_clips[voice_path] = stream
	if stream == null:
		stop_voice_transmission()
		return

	_voice_seq += 1
	_last_voice_gain = gain
	_voice_transmission_active = true
	_voice_uses_radio_ptt = use_radio_ptt
	apply_voice_profile(profile)
	if use_radio_ptt:
		_start_carrier_bed(gain)
	else:
		_stop_carrier_bed(true)

	_voice_player.stream = stream
	_voice_player.pitch_scale = clampf(float(profile.get("pitch", 1.0)), 0.80, 1.25)
	var linear: float = clampf(gain * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.5)
	_voice_player.volume_db = linear_to_db(linear)
	set_music_ducked(get_tree(), true)
	_safe_play(_voice_player)


func play_faction_turn_voice(faction_id: int, gain: float = 0.95) -> void:
	var fid: int = posmod(faction_id, FACTION_TURN_VOICES.size())
	var path: String = FACTION_TURN_VOICES[fid]
	var chime_key: String = String(FACTION_VOICE_PROFILES[fid]["chime"])
	play_comms_voice(path, chime_key, gain, fid)


func play_enemy_turn_alert(gain: float = 0.82) -> void:
	# Non-TTS multi-harmonic orbital threat radar pulse (clean in both Comms Voices & Tactical Chimes modes)
	play_sfx("comms_ptt_in", clampf(gain * 0.24, 0.10, 0.34), 0.92)
	play_sfx("enemy_turn", clampf(gain * 0.94, 0.25, 1.25), 1.0)


func play_weather_event(fx_kind: String, gain: float = 0.95) -> void:
	var key: String = fx_kind.to_lower().strip_edges()
	if not WEATHER_VOICES.has(key):
		key = "storm_squall"
	var stinger_key: String = "sfx_weather_" + key
	play_sfx(stinger_key, clampf(gain * 0.98, 0.25, 1.30), 1.0)

	var voice_mode: int = get_voice_mode()
	if voice_mode == 1:
		stop_voice_transmission()
		play_sfx("comms_ptt_in", clampf(gain * 0.26, 0.10, 0.38), 0.95)
		play_sfx("enemy_turn", clampf(gain * 0.72, 0.20, 0.95), 1.06)
		return

	var voice_path: String = String(WEATHER_VOICES[key])
	if _voice_player == null:
		return
	var stream: AudioStream = _voice_clips.get(voice_path) as AudioStream
	if stream == null and ResourceLoader.exists(voice_path):
		stream = load(voice_path) as AudioStream
		_voice_clips[voice_path] = stream
	if stream == null:
		return

	play_sfx("comms_ptt_in", clampf(gain * 0.36, 0.14, 0.48), 1.04)
	_voice_seq += 1
	_last_voice_gain = gain
	_voice_transmission_active = true
	_voice_uses_radio_ptt = true
	apply_voice_profile(ALERT_VOICE_PROFILE)
	_start_carrier_bed(gain * 0.85)

	_voice_player.stream = stream
	_voice_player.pitch_scale = float(ALERT_VOICE_PROFILE["pitch"])
	var linear: float = clampf(gain * 1.02 * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.5)
	_voice_player.volume_db = linear_to_db(linear)
	set_music_ducked(get_tree(), true)
	_safe_play(_voice_player)


func play_sfx(sfx_name: String, gain: float = 0.85, pitch: float = 1.0) -> void:
	var key := _map_event_name(sfx_name)
	var clip := _clips.get(key) as AudioStream
	if clip == null or _pool.is_empty():
		return
	var p: AudioStreamPlayer = _pool[_pool_cursor]
	_pool_cursor = (_pool_cursor + 1) % _pool.size()
	p.stream = clip
	var linear: float = clampf(gain * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.5)
	p.volume_db = linear_to_db(linear)
	p.pitch_scale = clampf(pitch, 0.5, 2.5)
	_safe_play(p)


func set_charge_loop(active: bool, power01: float = 0.0) -> void:
	if _charge_player == null:
		return
	if active:
		var p01: float = clampf(power01, 0.0, 1.0)
		var swell: float = lerpf(0.28, 0.96, pow(p01, 0.80))
		var linear: float = clampf(swell * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.4)
		_charge_player.volume_db = linear_to_db(linear)
		_charge_player.pitch_scale = lerpf(0.82, 1.24, p01)
		if not _charge_active or not _charge_player.playing:
			_safe_play(_charge_player)
		_charge_active = true
	else:
		if _charge_active and _charge_player.playing:
			_charge_player.stop()
		_charge_active = false


func _map_event_name(raw: String) -> String:
	if _clips.has(raw):
		return raw
	var lower := raw.to_lower()
	if lower.contains("shield"):
		return "shield_fry"
	if lower.contains("virus"):
		return "virus_spread"
	if lower.contains("balloon"):
		return "balloon_open"
	if lower.contains("repair"):
		return "repair_launch"
	if lower.contains("launch_weapon"):
		return "launch_weapon"
	if lower.contains("splash") or lower.contains("water") or lower.contains("sink"):
		return "water_splash"
	if lower.contains("core"):
		return "explosion_core"
	if lower.contains("large") or lower.contains("tsar") or lower.contains("nuke"):
		return "explosion_large"
	if lower.contains("explos") or lower.contains("hit") or lower.contains("impact"):
		return "explosion_small"
	if lower.contains("fry") or lower.contains("tether") or lower.contains("burn"):
		return "tether_fry"
	if lower.contains("launch") or lower.contains("fire") or lower.contains("shoot"):
		return "launch"
	if lower.contains("error") or lower.contains("block") or lower.contains("deny"):
		return "ui_error"
	if lower.contains("emp") or lower.contains("zap") or lower.contains("pylon"):
		return "emp_zap"
	if lower.contains("turn") or lower.contains("ready"):
		return "turn_chime"
	if lower.contains("click") or lower.contains("select") or lower.contains("ui"):
		return "ui_click"
	return "ui_click"


func _load_sfx_or(key: String, fallback: Callable) -> AudioStream:
	var path: String = "res://assets/audio/sfx/%s.wav" % key
	if ResourceLoader.exists(path):
		var stream := load(path)
		if stream is AudioStream:
			return stream
	return fallback.call()


const CLIP_CACHE_VERSION := 1


func _clip_cache_path() -> String:
	var t: int = FileAccess.get_modified_time("res://scripts/AudioController.gd")
	return "user://sfx_cache_v%d_%d.bin" % [CLIP_CACHE_VERSION, t]


func _build_clips() -> void:
	# Synthesis is expensive; cache the finished clips on disk so later launches load instantly.
	var path: String = _clip_cache_path()
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var data: Variant = f.get_var()
			if typeof(data) == TYPE_DICTIONARY and not data.is_empty():
				var ok: bool = true
				var loaded: Dictionary = {}
				for k in data:
					var d: Dictionary = data[k]
					var w := AudioStreamWAV.new()
					w.format = int(d["format"]) as AudioStreamWAV.Format
					w.mix_rate = int(d["mix_rate"])
					w.stereo = bool(d["stereo"])
					w.data = d["data"]
					w.loop_mode = int(d["loop_mode"]) as AudioStreamWAV.LoopMode
					w.loop_begin = int(d["loop_begin"])
					w.loop_end = int(d["loop_end"])
					loaded[k] = w
				if ok:
					_clips = loaded
					return
	_build_clips_synth()
	var out: Dictionary = {}
	for k in _clips:
		var w: AudioStreamWAV = _clips[k] as AudioStreamWAV
		if w == null:
			return # unknown stream type: don't cache
		out[k] = {"format": int(w.format), "mix_rate": w.mix_rate, "stereo": w.stereo, "data": w.data,
			"loop_mode": int(w.loop_mode), "loop_begin": w.loop_begin, "loop_end": w.loop_end}
	var wf := FileAccess.open(path, FileAccess.WRITE)
	if wf != null:
		wf.store_var(out)


func _build_clips_synth() -> void:
	_clips["launch"] = _synth_launch()
	_clips["launch_weapon"] = _load_sfx_or("launch_weapon", _synth_launch_weapon)
	_clips["repair_launch"] = _load_sfx_or("repair_launch", _synth_repair_launch)
	_clips["balloon_open"] = _load_sfx_or("balloon_open", _synth_balloon_open)
	_clips["shield_fry"] = _load_sfx_or("shield_fry", _synth_shield_fry)
	_clips["virus_spread"] = _load_sfx_or("virus_spread", _synth_virus_spread)
	_clips["explosion_small"] = _load_sfx_or("explosion_small", func() -> AudioStreamWAV: return _synth_explosion(1.75, 46.0, 0.93))
	_clips["explosion_large"] = _load_sfx_or("explosion_large", func() -> AudioStreamWAV: return _synth_explosion_huge(1.95, 0.90))
	_clips["explosion_core"] = _load_sfx_or("explosion_core", func() -> AudioStreamWAV: return _synth_explosion_huge(2.45, 0.94))
	_clips["water_splash"] = _load_sfx_or("water_splash", _synth_water_splash)
	_clips["tether_fry"] = _synth_tether_fry()
	_clips["emp_zap"] = _synth_emp_zap()
	_clips["ui_click"] = _synth_ui_click()
	_clips["ui_error"] = _synth_ui_error()
	_clips["turn_chime"] = _synth_turn_chime()
	_clips["enemy_turn"] = _synth_enemy_turn()
	_clips["charge_loop"] = _synth_charge_loop()
	_clips["comms_ptt_in"] = _synth_comms_ptt_in()
	_clips["comms_ptt_out"] = _synth_comms_ptt_out()
	_clips["comms_carrier_bed"] = _synth_comms_carrier_bed()
	_clips["menu_confirm"] = _synth_menu_confirm()
	_clips["launch_confirm"] = _synth_launch_confirm()
	for fid in range(4):
		_clips["faction_chime_%d" % fid] = _synth_faction_chime(fid)
	_clips["sfx_weather_solar_flare"] = _synth_weather_solar_flare()
	_clips["sfx_weather_meteor_shower"] = _synth_weather_meteor_shower()
	_clips["sfx_weather_storm_squall"] = _synth_weather_storm_squall()
	_clips["sfx_weather_lightning_storm"] = _synth_weather_lightning_storm()
	_clips["sfx_weather_seismic_quake"] = _synth_weather_seismic_quake()
	_clips["sfx_weather_cryo_geyser"] = _synth_weather_cryo_geyser()


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var n: int = samples.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var s: float = samples[i]
		if is_nan(s) or is_inf(s):
			s = 0.0
		var v: int = clampi(int(round(s * 32767.0)), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav


func _synth_launch() -> AudioStreamWAV:
	# Studio-layered orbital catapult dispatch: heavy 44-130Hz sub piston + metallic breech snap + sweeping turbine rush + room tail
	var dur: float = 0.44
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 2027)
	var pn := _make_pink_noise(n, 2039)
	var snap_bp := _biquad_const(wn, 1950.0, 1.3, 1)
	var sweep_f := PackedFloat32Array()
	sweep_f.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		sweep_f[i] = 175.0 + 780.0 * exp(-t * 6.8)
	var rush_bp := _biquad_sweep(pn, sweep_f, 1.5, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase_sub: float = 0.0
	var phase_turb: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var atk: float = minf(1.0, t * 480.0)
		# 1. Crisp mechanical breech double-clack (0ms & 20ms) + high metallic transient
		var c1: float = atk * exp(-t * 115.0) * (sin(TAU * 250.0 * t) * 0.58 + sin(TAU * 420.0 * t) * 0.34 + snap_bp[i] * 1.45)
		var t2: float = maxf(0.0, t - 0.020)
		var c2: float = (minf(1.0, t2 * 450.0) * exp(-t2 * 95.0) * (sin(TAU * 215.0 * t2) * 0.56 + sin(TAU * 355.0 * t2) * 0.30)) if t >= 0.020 else 0.0
		# 2. Deep chest-thumping piston sub-kick (128Hz -> 44Hz)
		var sub_f: float = lerpf(128.0, 44.0, pow(u, 0.38))
		phase_sub += TAU * sub_f / float(SAMPLE_RATE)
		var sub_env: float = minf(1.0, t * 340.0) * exp(-u * 4.5)
		var piston: float = (sin(phase_sub) * 0.84 + sin(phase_sub * 2.0) * 0.32 + sin(phase_sub * 3.0) * 0.12) * sub_env
		# 3. Pneumatic rail-turbine sweep + filtered air-rush tail
		var turb_f: float = lerpf(560.0, 145.0, pow(u, 0.52))
		phase_turb += TAU * turb_f / float(SAMPLE_RATE)
		var turb_env: float = minf(1.0, maxf(0.0, (t - 0.012) * 70.0)) * pow(1.0 - u, 1.45)
		var tail: float = (sin(phase_turb) * 0.24 + rush_bp[i] * 2.8) * turb_env
		buf[i] = tanh(((c1 + c2 * 0.82) * 0.52 + piston * 0.86 + tail * 0.80) * 1.32)
	buf = _biquad_const(buf, 30.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.18)
	return _make_wav(_normalize_peak(buf, 0.90))


func _make_white_noise(n: int, seed_start: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var s: int = seed_start
	for i in range(n):
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		out[i] = (float(s) / float(0x3FFFFFFF)) - 1.0
	return out


func _biquad_const(buf: PackedFloat32Array, f0: float, q: float, mode: int) -> PackedFloat32Array:
	# 2nd-order Direct Form II Transposed biquad (mode: 0=lowpass, 1=bandpass, 2=highpass)
	var n: int = buf.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var fc: float = clampf(f0, 20.0, float(SAMPLE_RATE) * 0.45)
	var w0: float = TAU * fc / float(SAMPLE_RATE)
	var cw: float = cos(w0)
	var sw: float = sin(w0)
	var alpha: float = sw / (2.0 * maxf(0.1, q))
	var bb0: float = 0.0
	var bb1: float = 0.0
	var bb2: float = 0.0
	if mode == 0:
		bb0 = (1.0 - cw) * 0.5
		bb1 = 1.0 - cw
		bb2 = bb0
	elif mode == 1:
		bb0 = alpha
		bb1 = 0.0
		bb2 = -alpha
	else:
		bb0 = (1.0 + cw) * 0.5
		bb1 = -(1.0 + cw)
		bb2 = bb0
	var aa0: float = 1.0 + alpha
	var b0: float = bb0 / aa0
	var b1: float = bb1 / aa0
	var b2: float = bb2 / aa0
	var a1: float = (-2.0 * cw) / aa0
	var a2: float = (1.0 - alpha) / aa0
	var z1: float = 0.0
	var z2: float = 0.0
	for i in range(n):
		var xi: float = buf[i]
		var yi: float = b0 * xi + z1
		z1 = b1 * xi - a1 * yi + z2
		z2 = b2 * xi - a2 * yi
		out[i] = yi
	return out


func _biquad_sweep(buf: PackedFloat32Array, freqs: PackedFloat32Array, q: float, mode: int) -> PackedFloat32Array:
	var n: int = buf.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var z1: float = 0.0
	var z2: float = 0.0
	var last_f: float = -10.0
	var b0: float = 0.0
	var b1: float = 0.0
	var b2: float = 0.0
	var a1: float = 0.0
	var a2: float = 0.0
	for i in range(n):
		var fc: float = clampf(freqs[i], 20.0, float(SAMPLE_RATE) * 0.45)
		if i == 0 or absf(fc - last_f) > 0.5:
			last_f = fc
			var w0: float = TAU * fc / float(SAMPLE_RATE)
			var cw: float = cos(w0)
			var sw: float = sin(w0)
			var alpha: float = sw / (2.0 * maxf(0.1, q))
			var bb0: float = 0.0
			var bb1: float = 0.0
			var bb2: float = 0.0
			if mode == 0:
				bb0 = (1.0 - cw) * 0.5
				bb1 = 1.0 - cw
				bb2 = bb0
			elif mode == 1:
				bb0 = alpha
				bb1 = 0.0
				bb2 = -alpha
			else:
				bb0 = (1.0 + cw) * 0.5
				bb1 = -(1.0 + cw)
				bb2 = bb0
			var aa0: float = 1.0 + alpha
			b0 = bb0 / aa0
			b1 = bb1 / aa0
			b2 = bb2 / aa0
			a1 = (-2.0 * cw) / aa0
			a2 = (1.0 - alpha) / aa0
		var xi: float = buf[i]
		var yi: float = b0 * xi + z1
		z1 = b1 * xi - a1 * yi + z2
		z2 = b2 * xi - a2 * yi
		out[i] = yi
	return out


func _make_pink_noise(n: int, seed_start: int) -> PackedFloat32Array:
	var w := _make_white_noise(n, seed_start)
	var out := PackedFloat32Array()
	out.resize(n)
	var b0: float = 0.0
	var b1: float = 0.0
	var b2: float = 0.0
	for i in range(n):
		var white: float = w[i]
		b0 = 0.99765 * b0 + white * 0.0990460
		b1 = 0.96300 * b1 + white * 0.2965164
		b2 = 0.57000 * b2 + white * 1.0526913
		out[i] = (b0 + b1 + b2 + white * 0.1848) * 0.22
	return _biquad_const(out, 26.0, 0.707, 2)


func _normalize_peak(buf: PackedFloat32Array, target: float) -> PackedFloat32Array:
	var n: int = buf.size()
	var pk: float = 0.0
	for i in range(n):
		pk = maxf(pk, absf(buf[i]))
	var gain: float = (target / pk) if pk > 0.00001 else 1.0
	for i in range(n):
		buf[i] = clampf(buf[i] * gain, -0.96, 0.96)
	return buf


func _interp_grid(vals: Array[float], n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var m: int = vals.size()
	if m == 0:
		return out
	if m == 1:
		for i in range(n):
			out[i] = vals[0]
		return out
	for i in range(n):
		var pos: float = (float(i) / float(maxi(1, n - 1))) * float(m - 1)
		var i0: int = clampi(int(floor(pos)), 0, m - 2)
		out[i] = lerpf(vals[i0], vals[i0 + 1], pos - float(i0))
	return out


func _synth_explosion(dur: float, base_freq: float, amp: float) -> AudioStreamWAV:
	# Turbulent multi-surge low mortar detonation (35-110Hz punch + soft-clipped pressure churn, zero laser sweep)
	var n: int = int(dur * SAMPLE_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8011
	var surge_grid: Array[float] = [1.0, 0.95, 0.45, 0.58, 0.85, 0.65, 0.55, 0.92, 0.98, 0.55, 0.88, 0.68, 0.90, 0.78, 0.88, 0.52, 0.65, 0.62, 0.70, 0.65]
	for k in range(45):
		var u_late: float = float(k) / 44.0
		surge_grid.append(rng.randf_range(0.45, 0.95) * exp(-u_late * 2.6) * 0.62)
	var full_env := _interp_grid(surge_grid, n)
	var pn1 := _make_pink_noise(n, 8021)
	var pn2 := _make_pink_noise(n, 8033)
	var sub_rumble := _biquad_const(pn1, base_freq, 1.35, 1)
	var punch_lo := _biquad_const(pn2, 95.0, 0.85, 0)
	var pop := _biquad_const(pn1, 165.0, 1.0, 1)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = full_env[i] * minf(1.0, t * 260.0)
		var raw: float = (sub_rumble[i] * 6.5 + punch_lo[i] * 4.5 + pop[i] * exp(-t * 14.0) * 1.4) * env
		mix[i] = tanh(raw * 1.65)
	mix = _biquad_const(mix, 28.0, 0.707, 2)
	mix = _biquad_const(mix, 240.0, 0.707, 0)
	return _make_wav(_normalize_peak(mix, clampf(amp, 0.4, 0.94)))


func _synth_explosion_huge(dur: float, amp: float) -> AudioStreamWAV:
	# Tearing collector / crawler overload: fierce 340->165Hz industrial crack + 0.42s secondary spike + surging canyon roar
	var n: int = int(dur * SAMPLE_RATE)
	var pn1 := _make_pink_noise(n, 7011)
	var pn2 := _make_pink_noise(n, 7022)
	var wn := _make_white_noise(n, 7033)
	var crack_f := PackedFloat32Array()
	var roar_cut := PackedFloat32Array()
	crack_f.resize(n)
	roar_cut.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		crack_f[i] = 165.0 + 210.0 * exp(-t * 22.0)
		roar_cut[i] = 130.0 + 180.0 * exp(-t * 2.2)
	var crack := _biquad_sweep(wn, crack_f, 1.0, 1)
	var shrap := _biquad_const(wn, 780.0, 0.85, 1)
	var spike2 := _biquad_const(wn, 275.0, 1.0, 1)
	var roar_low := _biquad_sweep(pn2, roar_cut, 0.75, 0)
	var roar_sub := _biquad_const(pn1, 52.0, 1.1, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7044
	var turb_grid: Array[float] = []
	for _k in range(75):
		turb_grid.append(rng.randf_range(0.45, 1.0))
	var turb := _interp_grid(turb_grid, n)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var t2: float = maxf(0.0, t - 0.42)
		var cr: float = crack[i] * minf(1.0, t * 320.0) * exp(-t * 7.5) * 4.5 + shrap[i] * exp(-t * 11.0) * 1.8
		var sp2: float = (spike2[i] * minf(1.0, t2 * 120.0) * exp(-t2 * 5.2) * 3.8) if t >= 0.42 else 0.0
		var s2_env: float = (minf(1.0, t2 * 10.0) * 1.15) if t >= 0.42 else 0.0
		var roar_env: float = (minf(1.0, t * 18.0) * 0.48 + s2_env) * exp(-t * 1.30) * turb[i]
		var rr: float = (roar_low[i] * 5.2 + roar_sub[i] * 4.2) * roar_env
		mix[i] = tanh((cr + sp2 + rr) * 1.35)
	mix = _biquad_const(mix, 28.0, 0.707, 2)
	mix = _biquad_const(mix, 1800.0, 0.707, 0)
	return _make_wav(_normalize_peak(mix, clampf(amp, 0.4, 0.94)))


func _synth_water_splash() -> AudioStreamWAV:
	# Water mass displacement splash + dense cavitation bubbles during impact + quiet drain spray
	var dur: float = 0.95
	var n: int = int(dur * SAMPLE_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6017
	var wn := _make_white_noise(n, 6021)
	var wg1: Array[float] = []
	var wg2: Array[float] = []
	for _k in range(65):
		wg1.append(rng.randf_range(0.3, 1.0))
	for _k in range(80):
		wg2.append(rng.randf_range(0.3, 1.0))
	var wob1 := _interp_grid(wg1, n)
	var wob2 := _interp_grid(wg2, n)
	var wn_w1 := PackedFloat32Array()
	var wn_w2 := PackedFloat32Array()
	wn_w1.resize(n)
	wn_w2.resize(n)
	for i in range(n):
		wn_w1[i] = wn[i] * wob1[i]
		wn_w2[i] = wn[i] * wob2[i]
	var imp_lo := _biquad_const(wn_w1, 185.0, 1.4, 1)
	var imp_lm := _biquad_const(wn_w2, 420.0, 1.2, 1)
	var imp_hi := _biquad_const(wn_w1, 1650.0, 0.9, 1)
	var drops := PackedFloat32Array()
	drops.resize(n)
	for k in range(52):
		var t0: float = rng.randf_range(0.028, 0.24) if k < 36 else rng.randf_range(0.22, 0.72)
		var dd: float = rng.randf_range(0.014, 0.032)
		var f0: float = rng.randf_range(160.0, 680.0) if k < 36 else rng.randf_range(620.0, 2100.0)
		var gain: float = 0.16 if k < 36 else (0.06 * exp(-(t0 - 0.22) * 2.5))
		var i0: int = int(t0 * SAMPLE_RATE)
		var m: int = mini(n - i0, int(dd * SAMPLE_RATE))
		var dph: float = 0.0
		for j in range(m):
			var lu: float = float(j) / float(maxi(1, m - 1))
			var df: float = f0 * (1.0 + 0.85 * lu)
			dph += TAU * df / float(SAMPLE_RATE)
			drops[i0 + j] += sin(dph) * sin(PI * lu) * gain
	var rg: Array[float] = []
	for _k in range(60):
		rg.append(pow(rng.randf_range(0.15, 1.0), 1.6))
	var ripples := _interp_grid(rg, n)
	var tail_in := PackedFloat32Array()
	tail_in.resize(n)
	var wn_tail := _make_white_noise(n, 6033)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var t_tail: float = maxf(0.0, t - 0.09)
		var t_env: float = (exp(-t_tail * 4.0) * ripples[i]) if t >= 0.09 else 0.0
		tail_in[i] = wn_tail[i] * t_env
	var tail := _biquad_const(tail_in, 2100.0, 0.85, 1)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var burst_env: float = exp(-pow((t - 0.062) / 0.026, 2.0)) * 1.15 + exp(-pow((t - 0.115) / 0.042, 2.0)) * 0.55
		mix[i] = (imp_lo[i] * 4.5 + imp_lm[i] * 3.8 + imp_hi[i] * 1.6) * burst_env + drops[i] * 1.35 + tail[i] * 0.55
	return _make_wav(_normalize_peak(mix, 0.90))


func _synth_launch_weapon() -> AudioStreamWAV:
	# Crisp breach fire snap + descending mechanical-plasma blast roar + swelling rocket/cannon exhaust
	var dur: float = 1.95
	var n: int = int(dur * SAMPLE_RATE)
	var pn := _make_pink_noise(n, 2011)
	var wn1 := _make_white_noise(n, 2022)
	var wn2 := _make_white_noise(n, 2033)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2044
	var tg: Array[float] = []
	for _k in range(68):
		tg.append(rng.randf_range(0.60, 1.0))
	var turb := _interp_grid(tg, n)
	var wn2_turb := PackedFloat32Array()
	var roar_f := PackedFloat32Array()
	var sub_cut := PackedFloat32Array()
	wn2_turb.resize(n)
	roar_f.resize(n)
	sub_cut.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		wn2_turb[i] = wn2[i] * turb[i]
		roar_f[i] = 340.0 + 1150.0 * exp(-t * 5.2)
		sub_cut[i] = 115.0 + 180.0 * exp(-t * 2.5)
	var snap_hi := _biquad_const(wn1, 2300.0, 0.85, 1)
	var roar_mid := _biquad_sweep(wn2_turb, roar_f, 0.85, 1)
	var roar_sub := _biquad_sweep(pn, sub_cut, 0.707, 0)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var ph_k: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		ph_k += TAU * (46.0 + 86.0 * exp(-t * 20.0)) / float(SAMPLE_RATE)
		var kick: float = sin(ph_k) * minf(1.0, t * 300.0) * exp(-t * 7.2) * 0.65
		var sh: float = snap_hi[i] * minf(1.0, t * 480.0) * exp(-t * 28.0) * 5.2
		var rm: float = roar_mid[i] * minf(1.0, t * 140.0) * exp(-t * 3.8) * 6.5
		var sub_env: float = (minf(1.0, t * 18.0) * 0.40 + exp(-pow((t - 0.30) / 0.22, 2.0)) * 0.85) * exp(-t * 1.45)
		var rs: float = roar_sub[i] * sub_env * turb[i] * 3.8
		mix[i] = tanh((sh + rm + kick + rs) * 1.25)
	mix = _biquad_const(mix, 28.0, 0.707, 2)
	mix = _biquad_const(mix, 4200.0, 0.707, 0)
	return _make_wav(_normalize_peak(mix, 0.92))


func _synth_shield_fry() -> AudioStreamWAV:
	# Sharp 1685Hz electric impact zap + 105Hz AC transformer buzz + jagged crackling plasma sizzle
	var dur: float = 0.60
	var n: int = int(dur * SAMPLE_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1091
	var gg: Array[float] = []
	for k in range(52):
		var d: float = lerpf(1.0, 0.48, float(k) / 51.0)
		gg.append(pow(rng.randf_range(0.05, 1.0), 1.45) * d)
	var gates := _interp_grid(gg, n)
	var wn_zap := _make_white_noise(n, 1081)
	var wn_s1 := _make_white_noise(n, 1109)
	var wn_s2 := _make_white_noise(n, 1117)
	var zap_in := PackedFloat32Array()
	var s1_in := PackedFloat32Array()
	var s2_in := PackedFloat32Array()
	zap_in.resize(n)
	s1_in.resize(n)
	s2_in.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var zap_env: float = minf(1.0, t * 420.0) * exp(-t * 40.0)
		zap_in[i] = wn_zap[i] * zap_env
		s1_in[i] = wn_s1[i] * gates[i]
		s2_in[i] = wn_s2[i] * pow(gates[i], 1.3)
	var zap_bp := _biquad_const(zap_in, 1685.0, 2.8, 1)
	var spark1 := _biquad_const(s1_in, 3850.0, 1.0, 1)
	var spark2 := _biquad_const(s2_in, 5600.0, 1.2, 1)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var zap_env: float = minf(1.0, t * 420.0) * exp(-t * 40.0)
		var zap: float = zap_bp[i] * 4.2 + sin(TAU * 1685.0 * t) * zap_env * 0.35
		var buzz: float = tanh((sin(TAU * 105.0 * t) + 0.65 * sin(TAU * 210.0 * t) + 0.45 * sin(TAU * 315.0 * t)) * 2.0) * minf(1.0, t * 120.0) * exp(-u * 1.8) * 0.22
		var fry_env: float = minf(1.0, t * 200.0) * exp(-u * 0.85)
		mix[i] = zap + buzz + (spark1[i] * 2.8 + spark2[i] * 1.6) * fry_env
	return _make_wav(_normalize_peak(mix, 0.90))


func _synth_virus_spread() -> AudioStreamWAV:
	# Crisp multi-phrase digital telemetry/infection bursts with gritty bandpass static & FM chatter
	var dur: float = 0.94
	var n: int = int(dur * SAMPLE_RATE)
	var events := [
		[0.000, 0.030, 2680.0, 2400.0, 0.75],
		[0.032, 0.072, 1440.0, 1460.0, 0.55],
		[0.072, 0.145, 1840.0, 1720.0, 0.85],
		[0.175, 0.205, 1240.0, 1320.0, 0.55],
		[0.205, 0.232, 2040.0, 1940.0, 0.58],
		[0.232, 0.268, 1080.0, 1140.0, 0.75],
		[0.268, 0.325, 1840.0, 1780.0, 0.95],
		[0.375, 0.405, 1280.0, 1340.0, 0.50],
		[0.405, 0.430, 2040.0, 1920.0, 0.58],
		[0.430, 0.500, 1680.0, 1660.0, 1.00],
		[0.500, 0.530, 1960.0, 1880.0, 0.90],
		[0.530, 0.650, 1660.0, 1580.0, 0.95],
		[0.650, 0.700, 1280.0, 1760.0, 0.48],
		[0.770, 0.920, 1240.0, 1060.0, 0.62],
	]
	var sig := PackedFloat32Array()
	sig.resize(n)
	var wn := _make_white_noise(n, 3071)
	var ph: float = 0.0
	for ev in events:
		var i0: int = int(ev[0] * SAMPLE_RATE)
		var i1: int = mini(n, int(ev[1] * SAMPLE_RATE))
		var m: int = i1 - i0
		if m <= 2:
			continue
		var chunk := PackedFloat32Array()
		chunk.resize(m)
		for j in range(m):
			chunk[j] = wn[i0 + j]
		var grit := _biquad_const(chunk, (ev[2] + ev[3]) * 0.5, 4.0, 1)
		for j in range(m):
			var lu: float = float(j) / float(m - 1)
			var lt: float = float(j) / float(SAMPLE_RATE)
			var f_inst: float = lerpf(ev[2], ev[3], lu) + 140.0 * sin(TAU * 85.0 * lt) + 180.0 * chunk[j]
			ph += TAU * f_inst / float(SAMPLE_RATE)
			var tone: float = tanh(2.2 * sin(ph) + 0.9 * sin(ph * 1.414))
			var edge: float = minf(1.0, lu * 16.0) * minf(1.0, (1.0 - lu) * 12.0)
			sig[i0 + j] = (tone * 0.58 + grit[j] * 2.8 * 0.55) * edge * ev[4]
	sig = _biquad_const(sig, 880.0, 0.707, 2)
	sig = _biquad_const(sig, 2700.0, 0.707, 0)
	return _make_wav(_normalize_peak(sig, 0.84))


func _synth_balloon_open() -> AudioStreamWAV:
	# Crisp 0.27s pressurized air snap + taut canopy inflate thump
	var dur: float = 0.27
	var n: int = int(dur * SAMPLE_RATE)
	var burst := _biquad_const(_make_white_noise(n, 4041), 460.0, 0.95, 1)
	var thump_n := _biquad_const(_make_pink_noise(n, 4053), 145.0, 1.3, 1)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var b: float = burst[i] * exp(-pow((t - 0.068) / 0.036, 2.0)) * 3.8
		var th: float = 0.0
		if t >= 0.080:
			var t_p: float = t - 0.080
			th = thump_n[i] * exp(-t_p * 18.0) * 3.2 + sin(TAU * 125.0 * t_p) * minf(1.0, t_p * 120.0) * exp(-t_p * 24.0) * 0.28
		var env: float = minf(1.0, t * 55.0) * minf(1.0, maxf(0.0, (dur - t) * 40.0))
		mix[i] = (b + th) * env
	mix = _biquad_const(mix, 2200.0, 0.707, 0)
	return _make_wav(_normalize_peak(mix, 0.88))


func _synth_repair_launch() -> AudioStreamWAV:
	# Mechanical 114->78Hz punch + 1.85kHz pneumatic valve snap + sleek resonant 760->200Hz air tube whoosh
	var dur: float = 0.65
	var n: int = int(dur * SAMPLE_RATE)
	var kick_n := _biquad_const(_make_pink_noise(n, 5011), 105.0, 1.2, 1)
	var rush_hi := _biquad_const(_make_white_noise(n, 5022), 1850.0, 1.2, 1)
	var f_sw := PackedFloat32Array()
	f_sw.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var t_pop: float = maxf(0.0, t - 0.055)
		f_sw[i] = 195.0 + 610.0 * exp(-t_pop * 8.2)
	var swoosh := _biquad_sweep(_make_white_noise(n, 5033), f_sw, 4.2, 1)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var ph_k: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		ph_k += TAU * (76.0 + 42.0 * exp(-t * 25.0)) / float(SAMPLE_RATE)
		var kick: float = sin(ph_k) * minf(1.0, t * 240.0) * exp(-t * 14.0) * 0.72 + kick_n[i] * exp(-t * 16.0) * 2.2
		var rhi: float = rush_hi[i] * exp(-pow((t - 0.082) / 0.030, 2.0)) * 2.4
		var t_pop: float = maxf(0.0, t - 0.055)
		var sw_env: float = (minf(1.0, t_pop * 50.0) * exp(-t_pop * 6.5)) if t >= 0.055 else 0.0
		mix[i] = kick + rhi + swoosh[i] * sw_env * 5.6
	mix = _biquad_const(mix, 3600.0, 0.707, 0)
	return _make_wav(_normalize_peak(mix, 0.90))


func _synth_tether_fry() -> AudioStreamWAV:
	# Multi-layered high-voltage conduit overload: sharp arc snap + 110Hz transformer groan + surging plasma crackle
	var dur: float = 0.62
	var n: int = int(dur * SAMPLE_RATE)
	var wn1 := _make_white_noise(n, 7711)
	var wn2 := _make_white_noise(n, 7727)
	var arc_mid := _biquad_const(wn1, 2250.0, 1.4, 1)
	var arc_hi := _biquad_const(wn2, 4350.0, 1.3, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7733
	var gate_grid: Array[float] = []
	for k in range(58):
		gate_grid.append(pow(rng.randf_range(0.08, 1.0), 1.35))
	var gates := _interp_grid(gate_grid, n)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var snap: float = minf(1.0, t * 500.0) * exp(-t * 32.0) * (arc_mid[i] * 3.8 + sin(TAU * 1420.0 * t) * 0.42)
		var sub_hum: float = tanh((sin(TAU * 82.0 * t) * 0.55 + sin(TAU * 164.0 * t) * 0.40 + sin(TAU * 246.0 * t) * 0.25) * 2.1) * minf(1.0, t * 90.0) * exp(-u * 2.1) * 0.36
		var crackle: float = (arc_mid[i] * 2.2 + arc_hi[i] * 1.9) * gates[i] * minf(1.0, t * 140.0) * exp(-u * 1.3)
		buf[i] = tanh((snap + sub_hum + crackle) * 1.28)
	buf = _biquad_const(buf, 36.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.20)
	return _make_wav(_normalize_peak(buf, 0.88))


func _synth_emp_zap() -> AudioStreamWAV:
	# Punchy electromagnetic shockwave: deep sub-drop (150->44Hz) + jagged plasma spark + resonant harmonic zap ring
	var dur: float = 0.48
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 7817)
	var spark_hi := _biquad_const(wn, 3200.0, 1.5, 1)
	var spark_mid := _biquad_const(wn, 1450.0, 2.0, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph_sub: float = 0.0
	var ph_zap: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var f_sub: float = lerpf(150.0, 44.0, pow(u, 0.42))
		var f_zap: float = lerpf(640.0, 96.0, pow(u, 0.50))
		ph_sub += TAU * f_sub / float(SAMPLE_RATE)
		ph_zap += TAU * f_zap / float(SAMPLE_RATE)
		var sub_env: float = minf(1.0, t * 320.0) * exp(-u * 3.8)
		var zap_env: float = minf(1.0, t * 420.0) * exp(-u * 5.2)
		var sub_body: float = (sin(ph_sub) * 0.82 + sin(ph_sub * 2.0) * 0.28) * sub_env
		var zap_tone: float = (sin(ph_zap) * 0.55 + sin(ph_zap * 2.01) * 0.28 + sin(ph_zap * 3.0) * 0.14) * zap_env
		var crack: float = (spark_hi[i] * 2.4 + spark_mid[i] * 2.0) * minf(1.0, t * 500.0) * exp(-t * 18.0)
		buf[i] = tanh((sub_body * 0.85 + zap_tone * 0.65 + crack * 0.72) * 1.25)
	buf = _biquad_const(buf, 32.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.22)
	return _make_wav(_normalize_peak(buf, 0.88))


func _add_room_tail(buf: PackedFloat32Array, wet: float = 0.18) -> PackedFloat32Array:
	# Tight orbital bridge early-reflection micro-reverb (3 prime-spaced damped taps)
	var n: int = buf.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var d1: int = int(0.017 * SAMPLE_RATE)
	var d2: int = int(0.029 * SAMPLE_RATE)
	var d3: int = int(0.043 * SAMPLE_RATE)
	var lp: float = 0.0
	for i in range(n):
		var refl: float = 0.0
		if i >= d1:
			refl += buf[i - d1] * 0.50
		if i >= d2:
			refl += buf[i - d2] * 0.34
		if i >= d3:
			refl += buf[i - d3] * 0.22
		lp = lp + (refl - lp) * 0.30
		out[i] = buf[i] * (1.0 - wet * 0.25) + lp * wet
	return out


func _add_rich_note(
	buf: PackedFloat32Array,
	t0: float,
	note_dur: float,
	freq: float,
	gain: float,
	warm_2nd: float = 0.30,
	bell_3rd: float = 0.14,
	detune_ratio: float = 0.0035,
	attack_rate: float = 95.0,
	decay_rate: float = 4.6
) -> void:
	# Multi-harmonic detuned unison voice for warm studio-grade orbital chimes
	var n: int = buf.size()
	var i0: int = clampi(int(t0 * SAMPLE_RATE), 0, n)
	var m: int = mini(n - i0, int(note_dur * SAMPLE_RATE))
	if m <= 2:
		return
	var f_lo: float = freq * (1.0 - detune_ratio)
	var f_hi: float = freq * (1.0 + detune_ratio)
	for j in range(m):
		var lt: float = float(j) / float(SAMPLE_RATE)
		var lu: float = float(j) / float(m - 1)
		var atk: float = minf(1.0, lt * attack_rate)
		var rel: float = minf(1.0, (1.0 - lu) * 14.0)
		var env: float = atk * exp(-lu * decay_rate) * rel
		var fund: float = 0.52 * sin(TAU * f_lo * lt) + 0.48 * sin(TAU * f_hi * lt + 0.35)
		var h2: float = sin(TAU * freq * 2.0 * lt + 0.12) * warm_2nd * exp(-lu * 1.4)
		var h3: float = sin(TAU * freq * 3.0 * lt + 0.27) * bell_3rd * exp(-lu * 2.6)
		buf[i0 + j] += (fund + h2 + h3) * env * gain


func _synth_comms_ptt_in() -> AudioStreamWAV:
	# ~55ms crisp, non-fatiguing tactical bridge mic-key click + filtered squelch carrier lock
	var dur: float = 0.055
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 9101)
	var squelch_air := _biquad_const(wn, 2050.0, 2.2, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		# Soft mechanical key switch micro-transient (0..9ms)
		var sw_env: float = minf(1.0, t * 900.0) * exp(-t * 260.0)
		var sw: float = (sin(TAU * 580.0 * t) * 0.58 + sin(TAU * 1380.0 * t) * 0.34) * sw_env
		# Smooth upward radio carrier lock chirp (4..48ms)
		var chirp: float = 0.0
		if t >= 0.004 and t <= 0.048:
			var lu: float = (t - 0.004) / 0.044
			var cf: float = lerpf(880.0, 1260.0, lu)
			ph += TAU * cf / float(SAMPLE_RATE)
			var c_env: float = sin(PI * lu)
			chirp = (sin(ph) * 0.46 + sin(ph * 2.0) * 0.12) * c_env
		var air_env: float = sin(PI * clampf(u, 0.0, 1.0)) * 0.35
		buf[i] = sw * 0.72 + chirp * 0.52 + squelch_air[i] * air_env
	buf = _biquad_const(buf, 260.0, 0.707, 2)
	buf = _biquad_const(buf, 3600.0, 0.707, 0)
	return _make_wav(_normalize_peak(buf, 0.58))


func _synth_comms_ptt_out() -> AudioStreamWAV:
	# ~75ms subtle radio unkey tail + faint band-limited static decay
	var dur: float = 0.075
	var n: int = int(dur * SAMPLE_RATE)
	var pn := _make_pink_noise(n, 9203)
	var tail_air := _biquad_const(pn, 1650.0, 1.6, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var rel_env: float = minf(1.0, t * 750.0) * exp(-t * 210.0)
		var rel_click: float = (sin(TAU * 460.0 * t) * 0.52 + sin(TAU * 1020.0 * t) * 0.28) * rel_env
		var down_chirp: float = 0.0
		if t >= 0.006 and t <= 0.058:
			var lu: float = (t - 0.006) / 0.052
			var cf: float = lerpf(1080.0, 740.0, lu)
			ph += TAU * cf / float(SAMPLE_RATE)
			down_chirp = sin(ph) * sin(PI * lu) * 0.36
		var static_env: float = minf(1.0, t * 180.0) * exp(-t * 38.0) * (1.0 - u)
		buf[i] = rel_click * 0.62 + down_chirp * 0.45 + tail_air[i] * static_env * 1.45
	buf = _biquad_const(buf, 240.0, 0.707, 2)
	buf = _biquad_const(buf, 3400.0, 0.707, 0)
	return _make_wav(_normalize_peak(buf, 0.48))


func _synth_comms_carrier_bed() -> AudioStreamWAV:
	# Seamless looping band-limited orbital radio hiss + faint bridge carrier hum (played at -26 dB behind voice)
	var cycles: int = 176
	var hum_freq: float = 110.0
	var dur: float = float(cycles) / hum_freq # 1.600s exact integer loop
	var n: int = int(round(dur * SAMPLE_RATE))
	var xf: int = int(0.18 * SAMPLE_RATE)
	var raw_pn := _make_pink_noise(n + xf, 9311)
	raw_pn = _biquad_const(raw_pn, 420.0, 0.707, 2)
	raw_pn = _biquad_const(raw_pn, 2850.0, 0.707, 0)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var u: float = float(i) / float(n)
		var hiss: float = raw_pn[i]
		if i < xf:
			var w: float = float(i) / float(maxi(1, xf))
			var fade_in: float = sin(w * PI * 0.5)
			var fade_out: float = cos(w * PI * 0.5)
			hiss = raw_pn[i] * fade_in + raw_pn[n + i] * fade_out
		var ph: float = TAU * float(cycles) * u
		var drift: float = 0.92 + 0.08 * sin(TAU * 2.0 * u)
		var hum: float = (sin(ph) * 0.16 + sin(ph * 2.0) * 0.08 + sin(ph * 3.0) * 0.03) * drift
		buf[i] = hiss * 1.35 + hum
	return _make_wav(_normalize_peak(buf, 0.55), true)


func _synth_faction_chime(faction_id: int) -> AudioStreamWAV:
	# Distinct studio-mastered multi-harmonic signature chime per faction (with sub weight + room air)
	var fid: int = posmod(faction_id, 4)
	var dur: float = 0.64
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)

	if fid == 0:
		# IRONWORKS: Heavy forged titanium anvil fifth + commanding foundry brass bloom
		var clack_n := _biquad_const(_make_white_noise(n, 9401), 920.0, 2.0, 1)
		for i in range(mini(n, int(0.035 * SAMPLE_RATE))):
			var t: float = float(i) / float(SAMPLE_RATE)
			buf[i] += clack_n[i] * minf(1.0, t * 1200.0) * exp(-t * 140.0) * 0.55
		_add_rich_note(buf, 0.000, 0.54, 110.00, 0.44, 0.25, 0.08, 0.0025, 110.0, 3.6) # A2 sub foundation
		_add_rich_note(buf, 0.000, 0.44, 220.00, 0.46, 0.40, 0.24, 0.0040, 140.0, 4.4) # A3 forge body
		_add_rich_note(buf, 0.045, 0.46, 329.63, 0.42, 0.36, 0.22, 0.0042, 130.0, 4.2) # E4 steel fifth
		_add_rich_note(buf, 0.115, 0.50, 440.00, 0.36, 0.30, 0.18, 0.0048, 100.0, 4.5) # A4 commanding octave
		for i in range(n):
			buf[i] = tanh(buf[i] * 1.18)
		buf = _add_room_tail(buf, 0.22)
		return _make_wav(_normalize_peak(buf, 0.86))

	elif fid == 1:
		# BIOSPHERE: Warm organic crystalline major-9th triad bloom over velvet cello sub
		_add_rich_note(buf, 0.000, 0.60, 146.83, 0.40, 0.22, 0.05, 0.0030, 55.0, 3.2)  # D3 warm sub pad
		_add_rich_note(buf, 0.000, 0.48, 293.66, 0.40, 0.28, 0.10, 0.0036, 85.0, 4.0)  # D4
		_add_rich_note(buf, 0.065, 0.48, 369.99, 0.38, 0.26, 0.10, 0.0038, 85.0, 4.0)  # F#4
		_add_rich_note(buf, 0.130, 0.48, 440.00, 0.38, 0.24, 0.09, 0.0040, 80.0, 4.1)  # A4
		_add_rich_note(buf, 0.195, 0.44, 554.37, 0.32, 0.20, 0.08, 0.0042, 75.0, 4.4)  # C#5 lush 7th
		buf = _biquad_const(buf, 4200.0, 0.707, 0)
		buf = _add_room_tail(buf, 0.26)
		return _make_wav(_normalize_peak(buf, 0.84))

	elif fid == 2:
		# AETHERIUM: Crisp resonant cryo-glass harmonic shimmer (C3 sub + G4-C5-G5-B5 crystalline cascade)
		_add_rich_note(buf, 0.000, 0.58, 130.81, 0.36, 0.18, 0.06, 0.0028, 80.0, 3.4)  # C3 sub anchor
		_add_rich_note(buf, 0.000, 0.46, 392.00, 0.38, 0.26, 0.18, 0.0052, 130.0, 4.2) # G4
		_add_rich_note(buf, 0.055, 0.50, 523.25, 0.40, 0.24, 0.16, 0.0056, 120.0, 4.0) # C5
		_add_rich_note(buf, 0.115, 0.50, 783.99, 0.34, 0.20, 0.14, 0.0060, 115.0, 4.3) # G5 shimmer
		_add_rich_note(buf, 0.175, 0.46, 987.77, 0.24, 0.16, 0.10, 0.0064, 100.0, 4.8) # B5 glass crown
		buf = _add_room_tail(buf, 0.28)
		return _make_wav(_normalize_peak(buf, 0.82))

	else:
		# RUSTBELT: Gritty heavy hydraulic relay double-click + industrial salvage bass fifth
		var grit_n := _biquad_const(_make_white_noise(n, 9409), 640.0, 1.8, 1)
		for i in range(n):
			var t: float = float(i) / float(SAMPLE_RATE)
			var c1: float = minf(1.0, t * 1200.0) * exp(-t * 165.0)
			var t2: float = maxf(0.0, t - 0.065)
			var c2: float = (minf(1.0, t2 * 1200.0) * exp(-t2 * 145.0)) if t >= 0.065 else 0.0
			buf[i] += grit_n[i] * (c1 * 0.52 + c2 * 0.42)
		_add_rich_note(buf, 0.000, 0.56, 92.50, 0.48, 0.34, 0.14, 0.0032, 120.0, 3.4)  # F#2 heavy sub
		_add_rich_note(buf, 0.018, 0.46, 185.00, 0.46, 0.46, 0.26, 0.0046, 130.0, 4.0) # F#3 gritty body
		_add_rich_note(buf, 0.095, 0.50, 277.18, 0.42, 0.42, 0.24, 0.0048, 115.0, 4.2) # C#4 industrial fifth
		for i in range(n):
			buf[i] = tanh(buf[i] * 1.42)
		buf = _biquad_const(buf, 2800.0, 0.707, 0)
		buf = _add_room_tail(buf, 0.18)
		return _make_wav(_normalize_peak(buf, 0.86))


func _synth_menu_confirm() -> AudioStreamWAV:
	# Sleek orbital bridge menu acknowledgment chime (warm sub + luminous glass-titanium triad)
	var dur: float = 0.44
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.000, 0.38, 130.81, 0.36, 0.20, 0.06, 0.0025, 110.0, 4.2) # C3 warm sub
	_add_rich_note(buf, 0.000, 0.32, 329.63, 0.40, 0.28, 0.14, 0.0040, 140.0, 4.8) # E4
	_add_rich_note(buf, 0.055, 0.35, 493.88, 0.38, 0.26, 0.14, 0.0044, 135.0, 4.6) # B4
	_add_rich_note(buf, 0.110, 0.33, 659.25, 0.32, 0.22, 0.12, 0.0048, 120.0, 5.0) # E5
	buf = _add_room_tail(buf, 0.22)
	return _make_wav(_normalize_peak(buf, 0.82))


func _synth_launch_confirm() -> AudioStreamWAV:
	# Dramatic mission-launch orbital bridge telemetry chord (deep ignition sub + heroic rising fifth)
	var dur: float = 0.66
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.000, 0.62, 82.41, 0.46, 0.28, 0.10, 0.0026, 65.0, 3.0)   # E2 deep orbital weight
	_add_rich_note(buf, 0.000, 0.52, 246.94, 0.40, 0.32, 0.16, 0.0040, 110.0, 3.8) # B3
	_add_rich_note(buf, 0.070, 0.54, 329.63, 0.44, 0.32, 0.16, 0.0044, 105.0, 3.6) # E4
	_add_rich_note(buf, 0.145, 0.50, 493.88, 0.42, 0.28, 0.16, 0.0048, 100.0, 3.9) # B4
	_add_rich_note(buf, 0.215, 0.44, 659.25, 0.32, 0.22, 0.12, 0.0052, 95.0, 4.4)  # E5
	for i in range(n):
		buf[i] = tanh(buf[i] * 1.12)
	buf = _add_room_tail(buf, 0.25)
	return _make_wav(_normalize_peak(buf, 0.88))


func _synth_ui_click() -> AudioStreamWAV:
	# Tactile aerospace console switch: micro sub-thump + metallic body + crisp damped glass click + subtle air
	var dur: float = 0.075
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 9501)
	var air_snap := _biquad_const(wn, 2600.0, 1.8, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var env_sub: float = minf(1.0, t * 650.0) * exp(-u * 7.5)
		var env_mid: float = minf(1.0, t * 800.0) * exp(-u * 11.5)
		var env_hi: float = minf(1.0, t * 950.0) * exp(-u * 18.0)
		var sub_thump: float = sin(TAU * 135.0 * t) * 0.44 * env_sub
		var body: float = (sin(TAU * 360.0 * t) * 0.40 + sin(TAU * 720.0 * t) * 0.22) * env_mid
		var glass_tap: float = (sin(TAU * 1440.0 * t) * 0.20 + air_snap[i] * 0.85) * env_hi
		buf[i] = sub_thump + body + glass_tap
	buf = _add_room_tail(buf, 0.14)
	return _make_wav(_normalize_peak(buf, 0.62))


func _synth_ui_error() -> AudioStreamWAV:
	# Tactile dual-pulse bridge lockout thud (sub-bass weight + muted dissonant harmonic lock)
	var dur: float = 0.28
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.000, 0.12, 73.42, 0.42, 0.22, 0.08, 0.003, 180.0, 5.2)  # D2 sub thud
	_add_rich_note(buf, 0.000, 0.12, 146.83, 0.46, 0.36, 0.14, 0.006, 170.0, 5.4)
	_add_rich_note(buf, 0.000, 0.12, 155.56, 0.34, 0.26, 0.10, 0.005, 170.0, 5.4) # minor-2nd rub
	_add_rich_note(buf, 0.120, 0.16, 65.41, 0.48, 0.24, 0.08, 0.003, 160.0, 4.6)  # C2 sub thud
	_add_rich_note(buf, 0.120, 0.16, 110.00, 0.50, 0.38, 0.16, 0.006, 155.0, 4.8)
	_add_rich_note(buf, 0.120, 0.16, 116.54, 0.36, 0.28, 0.10, 0.005, 155.0, 4.8)
	for i in range(n):
		buf[i] = tanh(buf[i] * 1.25)
	buf = _biquad_const(buf, 2000.0, 0.707, 0)
	buf = _add_room_tail(buf, 0.16)
	return _make_wav(_normalize_peak(buf, 0.78))


func _synth_turn_chime() -> AudioStreamWAV:
	# Rich multi-harmonic orbital command turn motif (replaces flat single-sine beep)
	var dur: float = 0.54
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.000, 0.50, 146.83, 0.42, 0.24, 0.08, 0.0030, 90.0, 3.6)  # D3 sub anchor
	_add_rich_note(buf, 0.000, 0.38, 293.66, 0.42, 0.30, 0.14, 0.0040, 120.0, 4.4) # D4
	_add_rich_note(buf, 0.075, 0.42, 369.99, 0.40, 0.28, 0.14, 0.0044, 115.0, 4.2) # F#4
	_add_rich_note(buf, 0.155, 0.38, 440.00, 0.38, 0.26, 0.14, 0.0046, 110.0, 4.4) # A4
	buf = _add_room_tail(buf, 0.24)
	return _make_wav(_normalize_peak(buf, 0.84))


func _synth_enemy_turn() -> AudioStreamWAV:
	# Cinematic deep orbital threat-radar horn/pulse (deep E2 sub + tense minor triad + sonar overtone)
	var dur: float = 0.74
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.000, 0.70, 82.41, 0.56, 0.30, 0.10, 0.0030, 62.0, 2.8)   # E2 deep orbital sub
	_add_rich_note(buf, 0.000, 0.64, 164.81, 0.44, 0.36, 0.18, 0.0048, 80.0, 3.2)  # E3 brassy body
	_add_rich_note(buf, 0.032, 0.58, 196.00, 0.34, 0.26, 0.14, 0.0052, 76.0, 3.4)  # G3 tense minor-3rd
	_add_rich_note(buf, 0.072, 0.60, 246.94, 0.36, 0.28, 0.14, 0.0046, 72.0, 3.4)  # B3 ominous fifth
	_add_rich_note(buf, 0.018, 0.36, 659.25, 0.20, 0.14, 0.08, 0.0042, 145.0, 5.0) # E5 tactical sonar ping
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var pulse: float = 0.89 + 0.11 * sin(TAU * 8.5 * t)
		buf[i] = tanh(buf[i] * pulse * 1.22)
	buf = _biquad_const(buf, 3600.0, 0.707, 0)
	buf = _add_room_tail(buf, 0.26)
	return _make_wav(_normalize_peak(buf, 0.86))


func _synth_weather_solar_flare() -> AudioStreamWAV:
	# Cataclysmic Solar Flare: deep coronal sub-swell + blazing golden plasma choir fifth + magnetic sizzle sweep
	var dur: float = 1.65
	var n: int = int(dur * SAMPLE_RATE)
	var pn := _make_pink_noise(n, 9601)
	var f_sw := PackedFloat32Array()
	f_sw.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		f_sw[i] = 680.0 + 2600.0 * sin(PI * clampf(u, 0.0, 1.0))
	var coronal_wash := _biquad_sweep(pn, f_sw, 1.35, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.00, 1.55, 55.00, 0.56, 0.30, 0.12, 0.004, 18.0, 1.8)   # A1 coronal sub swell
	_add_rich_note(buf, 0.04, 1.48, 110.00, 0.44, 0.34, 0.18, 0.005, 22.0, 2.0)  # A2 warm power
	_add_rich_note(buf, 0.08, 1.40, 220.00, 0.36, 0.32, 0.20, 0.006, 24.0, 2.2)  # A3 flare body
	_add_rich_note(buf, 0.14, 1.32, 329.63, 0.30, 0.28, 0.18, 0.007, 26.0, 2.4)  # E4 radiant fifth
	_add_rich_note(buf, 0.20, 1.24, 659.25, 0.20, 0.18, 0.14, 0.008, 30.0, 2.8)  # E5 golden shimmer
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var wash_env: float = sin(PI * clampf(u, 0.0, 1.0)) * minf(1.0, t * 14.0)
		var pulse: float = 0.88 + 0.12 * sin(TAU * 6.0 * t)
		buf[i] = tanh((buf[i] * pulse + coronal_wash[i] * wash_env * 2.2) * 1.25)
	buf = _biquad_const(buf, 30.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.28)
	return _make_wav(_normalize_peak(buf, 0.90))


func _synth_weather_meteor_shower() -> AudioStreamWAV:
	# Cataclysmic Meteor Shower: hypersonic incoming Doppler streaks + 3 staggered deep crater booms + debris
	var dur: float = 1.80
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 9613)
	var pn := _make_pink_noise(n, 9623)
	var f_whoosh := PackedFloat32Array()
	f_whoosh.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var cyc: float = fmod(t, 0.56) / 0.56
		f_whoosh[i] = lerpf(2100.0, 220.0, pow(cyc, 0.55))
	var streaks := _biquad_sweep(wn, f_whoosh, 2.4, 1)
	var boom_sub := _biquad_const(pn, 62.0, 1.1, 1)
	var boom_crackle := _biquad_const(wn, 920.0, 1.0, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var impacts := [0.28, 0.74, 1.18]
	var ph_imp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var s: float = streaks[i] * 1.45 * minf(1.0, t * 22.0) * (1.0 - u * 0.45)
		for k in range(impacts.size()):
			var t0: float = float(impacts[k])
			if t >= t0:
				var dt: float = t - t0
				var imp_env: float = minf(1.0, dt * 260.0) * exp(-dt * 4.4)
				var gain_k: float = 1.0 if k == 1 else 0.82
				var kick_f: float = 42.0 + 78.0 * exp(-dt * 16.0)
				ph_imp += TAU * kick_f / float(SAMPLE_RATE)
				s += (sin(ph_imp) * 0.65 + boom_sub[i] * 4.2 + boom_crackle[i] * exp(-dt * 12.0) * 1.8) * imp_env * gain_k
		var tail_fade: float = minf(1.0, maxf(0.0, (dur - t) * 12.0))
		buf[i] = tanh(s * 1.20) * tail_fade
	buf = _biquad_const(buf, 28.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.24)
	return _make_wav(_normalize_peak(buf, 0.92))


func _synth_weather_storm_squall() -> AudioStreamWAV:
	# Cataclysmic Storm Squall: heavy sub-pressure gale rumble + sweeping atmospheric howl + ominous warning chord
	var dur: float = 1.85
	var n: int = int(dur * SAMPLE_RATE)
	var pn1 := _make_pink_noise(n, 9631)
	var pn2 := _make_pink_noise(n, 9643)
	var f_howl := PackedFloat32Array()
	f_howl.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		f_howl[i] = 460.0 + 360.0 * sin(TAU * 0.62 * t) + 140.0 * sin(TAU * 1.55 * t)
	var gale_sub := _biquad_const(pn1, 78.0, 0.85, 0)
	var gale_howl := _biquad_sweep(pn2, f_howl, 2.6, 1)
	var gale_air := _biquad_const(pn1, 1650.0, 0.9, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	_add_rich_note(buf, 0.02, 1.65, 65.41, 0.36, 0.20, 0.08, 0.004, 14.0, 1.6)  # C2 ominous wind sub
	_add_rich_note(buf, 0.08, 1.50, 196.00, 0.22, 0.18, 0.10, 0.006, 18.0, 2.0) # G3 distant storm horn
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var env: float = minf(1.0, t * 7.5) * minf(1.0, maxf(0.0, (dur - t) * 4.5))
		var gust: float = 0.68 + 0.32 * sin(TAU * 1.15 * t + 0.4)
		var wind: float = (gale_sub[i] * 3.8 + gale_howl[i] * 3.4 + gale_air[i] * 1.35) * env * gust
		buf[i] = tanh((buf[i] * 0.72 + wind) * 1.18)
	buf = _biquad_const(buf, 28.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.26)
	return _make_wav(_normalize_peak(buf, 0.90))


func _synth_weather_lightning_storm() -> AudioStreamWAV:
	# Cataclysmic Lightning / Ion Storm: 3 jagged high-voltage crack snaps + 120Hz arc hum + rolling sub thunder
	var dur: float = 1.65
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 9661)
	var pn := _make_pink_noise(n, 9677)
	var snap_hi := _biquad_const(wn, 3400.0, 1.1, 1)
	var snap_mid := _biquad_const(wn, 1280.0, 1.3, 1)
	var thunder_lo := _biquad_const(pn, 88.0, 0.85, 0)
	var thunder_sub := _biquad_const(pn, 48.0, 1.2, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var strikes := [0.04, 0.36, 0.76]
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.0
		for k in range(strikes.size()):
			var t0: float = float(strikes[k])
			if t >= t0:
				var dt: float = t - t0
				var g: float = 1.0 if k == 0 else (0.78 if k == 1 else 0.88)
				var crack: float = minf(1.0, dt * 650.0) * exp(-dt * 24.0) * (snap_hi[i] * 3.6 + snap_mid[i] * 2.8)
				var arc: float = minf(1.0, dt * 320.0) * exp(-dt * 11.0) * tanh((sin(TAU * 120.0 * dt) + 0.6 * sin(TAU * 240.0 * dt)) * 2.2) * 0.38
				var rumble: float = minf(1.0, dt * 28.0) * exp(-dt * 2.6) * (thunder_lo[i] * 4.4 + thunder_sub[i] * 3.8)
				s += (crack + arc + rumble) * g
		var fade_out: float = minf(1.0, maxf(0.0, (dur - t) * 8.0))
		buf[i] = tanh(s * 1.24) * fade_out
	buf = _biquad_const(buf, 28.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.25)
	return _make_wav(_normalize_peak(buf, 0.92))


func _synth_weather_seismic_quake() -> AudioStreamWAV:
	# Cataclysmic Seismic Quake: massive tectonic subterranean 36-78Hz groan + basalt rock-grinding surges
	var dur: float = 1.90
	var n: int = int(dur * SAMPLE_RATE)
	var pn1 := _make_pink_noise(n, 9689)
	var pn2 := _make_pink_noise(n, 9719)
	var sub_groan := _biquad_const(pn1, 46.0, 1.3, 1)
	var low_mass := _biquad_const(pn2, 115.0, 0.85, 0)
	var rock_grit := _biquad_const(pn1, 340.0, 1.4, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9721
	var surge_g: Array[float] = []
	for _k in range(52):
		surge_g.append(rng.randf_range(0.35, 1.0))
	var surges := _interp_grid(surge_g, n)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = minf(1.0, t * 9.0) * minf(1.0, maxf(0.0, (dur - t) * 3.8))
		var f_sub: float = 40.0 + 16.0 * sin(TAU * 1.8 * t) + 10.0 * sin(TAU * 4.3 * t)
		ph += TAU * f_sub / float(SAMPLE_RATE)
		var tremor: float = (sin(ph) * 0.58 + sin(ph * 2.0) * 0.26) * (0.70 + 0.30 * sin(TAU * 7.5 * t))
		var mass: float = (sub_groan[i] * 5.2 + low_mass[i] * 4.2 + rock_grit[i] * 2.1 * surges[i]) * surges[i]
		buf[i] = tanh((tremor * 0.85 + mass) * env * 1.32)
	buf = _biquad_const(buf, 26.0, 0.707, 2)
	buf = _biquad_const(buf, 950.0, 0.707, 0)
	buf = _add_room_tail(buf, 0.22)
	return _make_wav(_normalize_peak(buf, 0.92))


func _synth_weather_cryo_geyser() -> AudioStreamWAV:
	# Cataclysmic Cryo-Geyser: subterranean ice-fracture crack + pressurized vapor column roar + crystalline shimmer
	var dur: float = 1.75
	var n: int = int(dur * SAMPLE_RATE)
	var wn := _make_white_noise(n, 9733)
	var pn := _make_pink_noise(n, 9749)
	var ice_snap := _biquad_const(wn, 2400.0, 1.8, 1)
	var f_jet := PackedFloat32Array()
	f_jet.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		f_jet[i] = 360.0 + 1350.0 * (1.0 - exp(-t * 3.2)) * exp(-maxf(0.0, t - 0.55) * 1.4)
	var vapor_jet := _biquad_sweep(pn, f_jet, 1.3, 1)
	var sub_vent := _biquad_const(pn, 68.0, 1.1, 1)
	var buf := PackedFloat32Array()
	buf.resize(n)
	# Shimmering crystalline cryo-vapor harmonics
	_add_rich_note(buf, 0.08, 1.45, 130.81, 0.34, 0.18, 0.08, 0.003, 35.0, 2.2)  # C3 sub vent
	_add_rich_note(buf, 0.10, 1.30, 523.25, 0.28, 0.22, 0.16, 0.0055, 65.0, 2.8) # C5 ice shimmer
	_add_rich_note(buf, 0.18, 1.25, 783.99, 0.24, 0.18, 0.14, 0.0060, 60.0, 3.0) # G5 crystal fifth
	_add_rich_note(buf, 0.28, 1.18, 1046.5, 0.18, 0.14, 0.12, 0.0065, 55.0, 3.2) # C6 vapor crown
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var snap: float = minf(1.0, t * 550.0) * exp(-t * 36.0) * ice_snap[i] * 3.6
		var jet_env: float = minf(1.0, maxf(0.0, (t - 0.03) * 16.0)) * minf(1.0, maxf(0.0, (dur - t) * 4.5))
		var jet: float = (vapor_jet[i] * 3.2 + sub_vent[i] * 3.6) * jet_env
		buf[i] = tanh((buf[i] * 0.85 + snap + jet) * 1.20)
	buf = _biquad_const(buf, 30.0, 0.707, 2)
	buf = _add_room_tail(buf, 0.28)
	return _make_wav(_normalize_peak(buf, 0.90))


func _synth_charge_loop() -> AudioStreamWAV:
	# Audible, warm 75Hz glowing energy hum (75Hz + 150Hz + 225Hz so it never vanishes on desktop/laptop speakers)
	var cycles: int = 120
	var freq: float = 75.0
	var dur: float = float(cycles) / freq # 1.600s exact integer loop
	var n: int = int(round(dur * SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var u: float = float(i) / float(n)
		var ph: float = TAU * float(cycles) * u
		var glow_pulse: float = 0.88 + 0.12 * sin(TAU * 2.0 * u)
		var s: float = (sin(ph) * 0.64 + sin(ph * 2.0) * 0.44 + sin(ph * 3.0) * 0.20) * glow_pulse
		buf[i] = clampf(tanh(s * 1.10) * 0.72, -0.95, 0.95)
	return _make_wav(buf, true)
