extends Node
## Procedural synthesized audio engine (no external audio assets required).

const SAMPLE_RATE := 22050

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _rain_player: AudioStreamPlayer
var _engine_player: AudioStreamPlayer
var _heartbeat_player: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for i in range(14):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_pool.append(p)

	_streams["pistol"] = _make_gunshot(0.16, 170.0, 0.72, 22.0)
	_streams["revolver"] = _make_revolver_shot(0.42)
	_streams["smg"] = _make_gunshot(0.11, 210.0, 0.58, 28.0)
	_streams["shotgun"] = _make_gunshot(0.34, 88.0, 0.96, 10.5)
	_streams["rifle"] = _make_gunshot(0.21, 132.0, 0.86, 17.5)
	_streams["sniper"] = _make_sniper_shot(0.55)
	_streams["silenced"] = _make_gunshot(0.08, 320.0, 0.34, 42.0)
	_streams["reload"] = _make_click(0.18, 620.0, 880.0)
	_streams["empty_click"] = _make_empty_click(0.075)
	_streams["shell_clink"] = _make_shell_clink(0.16)
	_streams["headshot_dink"] = _make_headshot_dink(0.18)
	_streams["kill_chime"] = _make_chime(0.24, 780.0, 1170.0)
	_streams["armor_ricochet"] = _make_ricochet(0.22)
	_streams["melee"] = _make_whoosh(0.18, 260.0)
	_streams["melee_hit"] = _make_melee_crunch(0.18)
	_streams["hit"] = _make_thud(0.14, 140.0)
	_streams["zombie_groan"] = _make_groan(0.55, 88.0)
	_streams["brute_roar"] = _make_groan(0.85, 52.0)
	_streams["explosion"] = _make_explosion(0.78)
	_streams["thunder"] = _make_thunder(2.1)
	_streams["horn"] = _make_horn(0.52)
	_streams["flare"] = _make_whoosh(0.45, 1200.0)
	_streams["pickup"] = _make_chime(0.26, 520.0, 780.0)
	_streams["quest"] = _make_chime(0.55, 440.0, 880.0)
	_streams["step"] = _make_thud(0.06, 90.0)
	_streams["hurt"] = _make_thud(0.22, 68.0)

	_rain_player = AudioStreamPlayer.new()
	_rain_player.stream = _make_rain_loop(2.0)
	_rain_player.volume_db = -18.0
	add_child(_rain_player)

	_engine_player = AudioStreamPlayer.new()
	_engine_player.stream = _make_engine_loop(0.5)
	_engine_player.volume_db = -24.0
	add_child(_engine_player)

	_heartbeat_player = AudioStreamPlayer.new()
	_heartbeat_player.stream = _make_heartbeat_loop(0.85)
	_heartbeat_player.volume_db = -14.0
	add_child(_heartbeat_player)


func set_rain_intensity(intensity: float) -> void:
	if not GameState.audio_enabled or intensity <= 0.05:
		if _rain_player.playing:
			_rain_player.stop()
		return
	_rain_player.volume_db = lerpf(-34.0, -14.0, clampf(intensity, 0.0, 1.0))
	if not _rain_player.playing:
		_rain_player.play()


func set_engine_active(active: bool, speed_ratio: float = 0.0) -> void:
	if not GameState.audio_enabled or not active:
		if _engine_player.playing:
			_engine_player.stop()
		return
	_engine_player.pitch_scale = lerpf(0.8, 1.75, clampf(speed_ratio, 0.0, 1.0))
	_engine_player.volume_db = lerpf(-20.0, -11.0, clampf(speed_ratio, 0.0, 1.0))
	if not _engine_player.playing:
		_engine_player.play()


func set_low_hp_heartbeat(hp_ratio: float) -> void:
	if not GameState.audio_enabled or hp_ratio > 0.35:
		if _heartbeat_player.playing:
			_heartbeat_player.stop()
		return
	_heartbeat_player.pitch_scale = lerpf(1.35, 0.9, clampf(hp_ratio / 0.35, 0.0, 1.0))
	_heartbeat_player.volume_db = lerpf(-6.0, -18.0, clampf(hp_ratio / 0.35, 0.0, 1.0))
	if not _heartbeat_player.playing:
		_heartbeat_player.play()


func play_thunder(volume_db: float = -3.5) -> void:
	play("thunder", volume_db, 0.14)


func play(sfx_name: String, volume_db: float = -4.0, pitch_jitter: float = 0.08) -> void:
	if not GameState.audio_enabled:
		return
	var stream: AudioStreamWAV = _streams.get(sfx_name) as AudioStreamWAV
	if stream == null:
		return
	for p in _pool:
		if not p.playing:
			p.stream = stream
			p.volume_db = volume_db
			p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
			p.play()
			return


func _wrap_pcm(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v: int = int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _make_gunshot(dur: float, freq: float, gain: float, decay: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * decay)
		var boom: float = sin(TAU * freq * t * exp(-t * 8.0)) * 0.65
		var crack: float = _rng.randf_range(-1.0, 1.0) * 0.78 * exp(-t * decay * 1.45)
		buf[i] = clampf((boom + crack) * env * gain, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_revolver_shot(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.28)
		var sub: float = sin(TAU * 78.0 * t * exp(-t * 5.2)) * 0.85 * exp(-t * 8.5)
		var crack: float = noise * 0.9 * exp(-t * 24.0)
		var tail: float = lp * 0.45 * exp(-t * 6.0)
		var ring: float = sin(TAU * 1340.0 * t) * 0.08 * exp(-t * 16.0)
		buf[i] = clampf((sub + crack + tail + ring) * 0.92, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_sniper_shot(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.14)
		var snap: float = noise * 1.0 * exp(-t * 36.0)
		var punch: float = sin(TAU * 112.0 * t * exp(-t * 9.0)) * 0.78 * exp(-t * 11.0)
		var canyon_tail: float = lp * 0.55 * exp(-t * 4.2) * clampf(t * 18.0, 0.0, 1.0)
		buf[i] = clampf((snap + punch + canyon_tail) * 0.95, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_headshot_dink(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * 28.0)
		var ping1: float = sin(TAU * 2140.0 * t) * 0.58
		var ping2: float = sin(TAU * 3190.0 * t) * 0.34
		var snap: float = _rng.randf_range(-1.0, 1.0) * 0.35 * exp(-t * 75.0)
		buf[i] = clampf((ping1 + ping2) * env + snap * 0.5, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_empty_click(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * 85.0)
		var metallic: float = sin(TAU * 1450.0 * t) * 0.45 + _rng.randf_range(-0.6, 0.6)
		buf[i] = clampf(metallic * env * 0.55, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_shell_clink(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		if t < 0.06:
			s += (sin(TAU * 4200.0 * t) * 0.32 + sin(TAU * 6100.0 * t) * 0.16) * exp(-t * 58.0)
		if t > 0.075:
			var t2: float = t - 0.075
			s += (sin(TAU * 4480.0 * t2) * 0.24 + sin(TAU * 6450.0 * t2) * 0.12) * exp(-t2 * 64.0)
		buf[i] = clampf(s * 0.65, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_ricochet(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var freq: float = lerpf(3200.0, 920.0, clampf(t / dur, 0.0, 1.0))
		var ping: float = sin(TAU * freq * t) * 0.45 + sin(TAU * freq * 1.47 * t) * 0.25
		var env: float = exp(-t * 16.0)
		buf[i] = clampf(ping * env * 0.72, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_melee_crunch(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.35)
		var thump: float = sin(TAU * 92.0 * t * exp(-t * 14.0)) * 0.72 * exp(-t * 18.0)
		var crunch: float = lp * 0.85 * exp(-t * 26.0)
		buf[i] = clampf((thump + crunch) * 0.88, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_explosion(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var low: float = 0.0
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * 4.5)
		var white: float = _rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.12)
		var sub: float = sin(TAU * (52.0 - t * 28.0) * t) * 0.72
		buf[i] = clampf((low * 1.45 + sub) * env * 0.95, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_thunder(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, w, 0.08)
		lp2 = lerpf(lp2, lp1, 0.18)
		var crack: float = w * 0.48 * exp(-t * 14.0)
		var swell: float = clampf(t * 7.5, 0.0, 1.0) * exp(-t * 1.45)
		var rumble_mod: float = 0.72 + 0.28 * sin(TAU * 3.8 * t) + 0.15 * sin(TAU * 8.5 * t)
		buf[i] = clampf(crack + lp2 * 2.1 * swell * rumble_mod, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_horn(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var on_gate: bool = (t < 0.18) or (t > 0.25 and t < 0.48)
		var env: float = 1.0 if on_gate else 0.0
		var s: float = (sin(TAU * 365.0 * t) + 0.55 * sin(TAU * 730.0 * t) + sin(TAU * 462.0 * t) + 0.45 * sin(TAU * 924.0 * t)) * 0.22
		buf[i] = clampf(s * env, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_groan(dur: float, base_freq: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = sin(PI * clampf(t / dur, 0.0, 1.0))
		var f: float = base_freq + sin(TAU * 4.5 * t) * 14.0
		var growl: float = sin(TAU * f * t) * 0.55 + sin(TAU * f * 1.5 * t) * 0.25
		var rasp: float = _rng.randf_range(-0.2, 0.2)
		buf[i] = clampf((growl + rasp) * env * 0.52, -1.0, 1.0)
	return _wrap_pcm(buf)


func _make_whoosh(dur: float, cutoff: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var alpha: float = clampf(cutoff / SAMPLE_RATE, 0.02, 0.5)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = sin(PI * clampf(t / dur, 0.0, 1.0))
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), alpha)
		buf[i] = lp * env * 0.75
	return _wrap_pcm(buf)


func _make_thud(dur: float, freq: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * (5.0 / maxf(dur, 0.04)))
		buf[i] = sin(TAU * freq * t * exp(-t * 10.0)) * env * 0.65
	return _wrap_pcm(buf)


func _make_click(dur: float, f1: float, f2: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		if t < dur * 0.35:
			s = sin(TAU * f1 * t) * exp(-t * 45.0)
		elif t > dur * 0.55:
			var t2: float = t - dur * 0.55
			s = sin(TAU * f2 * t2) * exp(-t2 * 45.0)
		buf[i] = s * 0.5
	return _wrap_pcm(buf)


func _make_chime(dur: float, f1: float, f2: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * (3.2 / maxf(dur, 0.1)))
		var freq: float = f1 if t < dur * 0.42 else f2
		buf[i] = (sin(TAU * freq * t) * 0.6 + sin(TAU * freq * 2.0 * t) * 0.2) * env * 0.42
	return _wrap_pcm(buf)


func _make_rain_loop(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, w, 0.16)
		buf[i] = (lp * 0.45 + w * 0.08)
	return _wrap_pcm(buf, true)


func _make_engine_loop(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var chug: float = sin(TAU * 42.0 * t) * 0.45 + sin(TAU * 84.0 * t) * 0.22
		var mod: float = 0.75 + 0.25 * sin(TAU * 14.0 * t)
		buf[i] = (chug * mod + _rng.randf_range(-0.08, 0.08)) * 0.4
	return _wrap_pcm(buf, true)


func _make_heartbeat_loop(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / SAMPLE_RATE
		var b1: float = exp(-pow((t - 0.12) * 28.0, 2.0)) * sin(TAU * 58.0 * t)
		var b2: float = exp(-pow((t - 0.30) * 32.0, 2.0)) * sin(TAU * 52.0 * t) * 0.7
		buf[i] = clampf((b1 + b2) * 0.85, -1.0, 1.0)
	return _wrap_pcm(buf, true)
