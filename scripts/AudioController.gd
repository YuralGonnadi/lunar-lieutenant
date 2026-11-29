class_name AudioController
extends Node

## Lightweight procedural PCM SFX synthesizer using pre-generated AudioStreamWAV clips
## and a small polyphonic AudioStreamPlayer pool (zero external .wav dependencies,
## safe in --headless and live 4K Windows builds).

const SAMPLE_RATE: int = 22050
const POOL_SIZE: int = 12

var _clips: Dictionary = {}
var _voice_clips: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_cursor: int = 0
var _charge_player: AudioStreamPlayer = null
var _voice_player: AudioStreamPlayer = null
var _charge_active: bool = false

const FACTION_TURN_VOICES := [
	"res://assets/audio/voice/turn_ironworks.mp3",
	"res://assets/audio/voice/turn_biosphere.mp3",
	"res://assets/audio/voice/turn_aetherium.mp3",
	"res://assets/audio/voice/turn_rustbelt.mp3",
]


static func ensure_voice_ai_bus() -> int:
	var bus_idx: int = AudioServer.get_bus_index("VoiceAI")
	if bus_idx == -1:
		bus_idx = AudioServer.bus_count
		AudioServer.add_bus(bus_idx)
		AudioServer.set_bus_name(bus_idx, "VoiceAI")
		AudioServer.set_bus_send(bus_idx, "Master")

		var eq := AudioEffectEQ6.new()
		eq.set_band_gain_db(0, 2.5)   # deep sub warmth
		eq.set_band_gain_db(1, 5.5)   # rich bass/chest presence
		eq.set_band_gain_db(2, 3.0)   # warm low-mids
		eq.set_band_gain_db(3, 0.5)
		eq.set_band_gain_db(4, -1.5)  # tame harsh highs
		eq.set_band_gain_db(5, -3.5)
		AudioServer.add_bus_effect(bus_idx, eq)

		# Multi-tap tactical comms echo (warm low-passed echo)
		var delay := AudioEffectDelay.new()
		delay.tap1_active = true
		delay.tap1_delay_ms = 240.0
		delay.tap1_level_db = -11.5
		delay.tap1_pan = -0.15
		delay.tap2_active = true
		delay.tap2_delay_ms = 480.0
		delay.tap2_level_db = -18.5
		delay.tap2_pan = 0.15
		delay.feedback_active = true
		delay.feedback_delay_ms = 240.0
		delay.feedback_level_db = -13.0
		delay.feedback_lowpass = 1600.0
		AudioServer.add_bus_effect(bus_idx, delay)

		var rev := AudioEffectReverb.new()
		rev.room_size = 0.24
		rev.damping = 0.55
		rev.spread = 0.45
		rev.wet = 0.14
		rev.dry = 0.92
		AudioServer.add_bus_effect(bus_idx, rev)
	return bus_idx


func _ready() -> void:
	ensure_voice_ai_bus()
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

	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "VoiceAIPlayer"
	_voice_player.bus = "VoiceAI"
	add_child(_voice_player)


func play_faction_turn_voice(faction_id: int, gain: float = 0.95) -> void:
	if _voice_player == null:
		return
	var path: String = FACTION_TURN_VOICES[posmod(faction_id, FACTION_TURN_VOICES.size())]
	var stream: AudioStream = _voice_clips.get(path) as AudioStream
	if stream == null and ResourceLoader.exists(path):
		stream = load(path) as AudioStream
		_voice_clips[path] = stream
	if stream == null:
		play_sfx("turn_chime", 0.7)
		return
	_voice_player.stream = stream
	var linear: float = clampf(gain * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.5)
	_voice_player.volume_db = linear_to_db(linear)
	_voice_player.play()


func play_enemy_turn_alert(gain: float = 0.82) -> void:
	if _voice_player == null:
		return
	var clip: AudioStreamWAV = _clips.get("enemy_turn") as AudioStreamWAV
	if clip == null:
		return
	_voice_player.stream = clip
	var linear: float = clampf(gain * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.3)
	_voice_player.volume_db = linear_to_db(linear)
	_voice_player.play()


func play_sfx(sfx_name: String, gain: float = 0.85, pitch: float = 1.0) -> void:
	var key := _map_event_name(sfx_name)
	var clip: AudioStreamWAV = _clips.get(key)
	if clip == null or _pool.is_empty():
		return
	var p: AudioStreamPlayer = _pool[_pool_cursor]
	_pool_cursor = (_pool_cursor + 1) % _pool.size()
	p.stream = clip
	var linear: float = clampf(gain * GameSession.sfx_volume * GameSession.master_volume, 0.001, 1.5)
	p.volume_db = linear_to_db(linear)
	p.pitch_scale = clampf(pitch, 0.5, 2.5)
	p.play()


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
			_charge_player.play()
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


func _build_clips() -> void:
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


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var n: int = samples.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var v: int = clampi(int(round(samples[i] * 32767.0)), -32768, 32767)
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
	# Textured futuristic mechanical dispatch: low-mid breech double-clack + chest-thumping piston + 520->140Hz pneumatic turbine sweep
	var dur: float = 0.36
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase_sub: float = 0.0
	var phase_turb: float = 0.0
	var lp1: float = 0.0
	var lp2: float = 0.0
	var seed_val: int = 2027
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		# 1. Mechanical breech double-clack (at 0ms and 22ms, low-mid 240/380Hz)
		var c1: float = exp(-t * 110.0) * (sin(TAU * 240.0 * t) * 0.65 + sin(TAU * 380.0 * t) * 0.35)
		var t2: float = maxf(0.0, t - 0.022)
		var c2: float = (1.0 if t >= 0.022 else 0.0) * exp(-t2 * 95.0) * (sin(TAU * 210.0 * t2) * 0.65 + sin(TAU * 330.0 * t2) * 0.35)
		# 2. Chest-thumping piston kick (135Hz -> 48Hz)
		var sub_f: float = lerpf(135.0, 48.0, pow(u, 0.40))
		phase_sub += TAU * sub_f / float(SAMPLE_RATE)
		var sub_env: float = minf(1.0, t * 320.0) * exp(-u * 4.8)
		var piston: float = (sin(phase_sub) * 0.80 + sin(phase_sub * 2.0) * 0.28) * sub_env
		# 3. Warm descending pneumatic turbine/rail sweep (520Hz -> 140Hz) + low-mid air rush
		var turb_f: float = lerpf(520.0, 140.0, pow(u, 0.55))
		phase_turb += TAU * turb_f / float(SAMPLE_RATE)
		var turb_env: float = minf(1.0, maxf(0.0, (t - 0.015) * 65.0)) * pow(1.0 - u, 1.55)
		seed_val = (seed_val * 1103515245 + 12345) & 0x7FFFFFFF
		var noise: float = (float(seed_val) / float(0x3FFFFFFF)) - 1.0
		lp1 = lp1 + (noise - lp1) * lerpf(0.16, 0.04, u)
		lp2 = lp2 + (lp1 - lp2) * 0.35
		var s: float = (c1 + c2 * 0.85) * 0.55 + piston * 0.82 + (sin(phase_turb) * 0.24 + lp2 * 1.15) * turb_env
		buf[i] = clampf(tanh(s * 1.38) * 0.90, -0.95, 0.95)
	return _make_wav(buf)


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
	var dur: float = 0.52
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var seed_val: int = 7711
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		seed_val = (seed_val * 1103515245 + 12345) & 0x7FFFFFFF
		var noise: float = (float(seed_val) / float(0x3FFFFFFF)) - 1.0
		var crackle: float = 1.0 if absf(noise) > 0.78 else 0.18
		var buzz: float = sin(TAU * (120.0 + sin(t * 90.0) * 45.0) * t) * 0.45
		var hiss: float = noise * crackle * 0.85
		var env: float = minf(1.0, t * 50.0) * (1.0 - u * 0.88)
		buf[i] = clampf((buzz + hiss) * env * 0.65, -0.95, 0.95)
	return _make_wav(buf)


func _synth_emp_zap() -> AudioStreamWAV:
	var dur: float = 0.36
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var freq: float = lerpf(420.0, 62.0, pow(u, 0.45))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(1.0, t * 120.0) * exp(-u * 4.2)
		var w: float = (sin(phase) * 0.75 + 0.30 * sin(phase * 2.0)) * env * 0.68
		buf[i] = clampf(w, -0.95, 0.95)
	return _make_wav(buf)


func _synth_ui_click() -> AudioStreamWAV:
	var dur: float = 0.055
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var env: float = minf(1.0, t * 400.0) * exp(-u * 10.0)
		var s: float = (sin(TAU * 340.0 * t) * 0.65 + sin(TAU * 680.0 * t) * 0.35) * env * 0.45
		buf[i] = clampf(s, -0.95, 0.95)
	return _make_wav(buf)


func _synth_ui_error() -> AudioStreamWAV:
	var dur: float = 0.20
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var freq: float = 125.0 if u < 0.45 else 88.0
		var env: float = minf(1.0, t * 160.0) * (1.0 - u)
		var s: float = (sin(TAU * freq * t) * 0.72 + sin(TAU * freq * 1.5 * t) * 0.28) * env * 0.60
		buf[i] = clampf(s, -0.95, 0.95)
	return _make_wav(buf)


func _synth_turn_chime() -> AudioStreamWAV:
	var dur: float = 0.28
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var f1: float = 220.0 if u < 0.45 else 277.18
		var env: float = minf(1.0, t * 100.0) * exp(-u * 3.8)
		buf[i] = clampf(sin(TAU * f1 * t) * env * 0.48, -0.95, 0.95)
	return _make_wav(buf)


func _synth_enemy_turn() -> AudioStreamWAV:
	# Single sustained, attention-getting futuristic radar/comms tone (bass + mid, no descending "fail" drop)
	var dur: float = 0.56
	var n: int = int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / dur
		var env: float = minf(1.0, t * 48.0) * exp(-maxf(0.0, u - 0.22) * 3.8)
		var shimmer: float = 0.90 + 0.10 * sin(TAU * 11.0 * t)
		var bass: float = sin(TAU * 110.0 * t) * 0.58
		var mid: float = sin(TAU * 220.0 * t) * 0.48 + sin(TAU * 330.0 * t) * 0.18
		var s: float = (bass + mid) * env * shimmer
		buf[i] = clampf(tanh(s * 1.15) * 0.68, -0.95, 0.95)
	return _make_wav(buf)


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
