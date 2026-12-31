extends Node
## Launch-ready procedural audio engine for Dead Grid v0.4.0 (Style 4: Anime Sunset Tokyo).
## Zero external assets: 22050 Hz mono 16-bit WAV synthesis with bright presence gunshots,
## anime action cues (dash_whoosh, slash_arc, combo_ding, crit_burst), diegetic zombie
## telegraphs, warm dusk breeze + higurashi cicadas, dual-mood 135 BPM anime synth-rock
## soundtrack (wistful sunset arpeggio <-> driving action bass/drums), 5 AudioServer buses,
## -9 dB dialogue ducking, and priority voice stealing.

const SAMPLE_RATE := 22050
const POOL_SIZE := 16

const BUS_MASTER := "Master"
const BUS_SFX := "SFX"
const BUS_AMBIENCE := "Ambience"
const BUS_MUSIC := "Music"
const BUS_VOICE := "Voice"

const DUCK_DEPTH_DB := -9.0
const DUCK_ATTACK_SEC := 0.18
const DUCK_RELEASE_SEC := 0.35

# 135 BPM exact integer sample length at 22050 Hz:
# 1 bar (4 beats) = 22050 * 16 / 9 = 39200 samples; 2 bars = 78400 samples (3.5556s)
const ANIME_LOOP_SAMPLES := 78400
const ANIME_LOOP_DUR := 3.5555556

const SFX_PRIORITY := {
	"headshot_dink": 3,
	"crit_burst": 3,
	"kill_chime": 3,
	"combo_ding": 3,
	"dash_whoosh": 3,
	"slash_arc": 3,
	"explosion": 3,
	"brute_slam": 3,
	"armor_ricochet": 3,
	"hurt": 3,
	"quest": 3,
	"ui_upgrade": 3,
	"reload": 3,
	"empty_click": 3,
	"pistol": 2,
	"revolver": 2,
	"smg": 2,
	"shotgun": 2,
	"rifle": 2,
	"sniper": 2,
	"silenced": 2,
	"melee": 2,
	"melee_hit": 2,
	"brute_roar": 2,
	"runner_shriek": 2,
	"thunder": 2,
	"horn": 2,
	"flare": 2,
	"molotov_burn": 2,
	"pickup": 2,
	"ui_click": 2,
	"hit": 1,
	"crawler_hiss": 1,
	"shell_clink": 1,
	"step": 0,
	"footstep_asphalt": 0,
	"footstep_gravel": 0,
	"zombie_groan": 0
}

const SFX_COOLDOWN_MS := {
	"step": 90,
	"footstep_asphalt": 90,
	"footstep_gravel": 90,
	"zombie_groan": 140,
	"crawler_hiss": 160,
	"runner_shriek": 220,
	"brute_roar": 260,
	"shell_clink": 45,
	"armor_ricochet": 30,
	"hit": 24,
	"combo_ding": 40
}

const SFX_VOL_JITTER_DB := {
	"pistol": 0.6,
	"revolver": 0.6,
	"smg": 0.55,
	"shotgun": 0.55,
	"rifle": 0.6,
	"sniper": 0.5,
	"silenced": 0.45,
	"step": 0.9,
	"footstep_asphalt": 0.9,
	"footstep_gravel": 1.1,
	"zombie_groan": 1.3,
	"shell_clink": 1.0,
	"hit": 0.6
}

# Stream libraries
var _streams: Dictionary = {}
var _variants: Dictionary = {}
var _last_variant_idx: Dictionary = {}

# Voice pool (priority-managed SFX)
var _pool: Array[AudioStreamPlayer] = []
var _pool_prio: Array[int] = []
var _pool_started_ms: Array[int] = []
var _last_play_ms: Dictionary = {}

# Continuous ambience, vehicle, heartbeat, and beat-locked dual-mood anime music players
var _rain_player: AudioStreamPlayer
var _wind_player: AudioStreamPlayer
var _cicada_player: AudioStreamPlayer
var _siren_player: AudioStreamPlayer
var _engine_player: AudioStreamPlayer
var _heartbeat_player: AudioStreamPlayer
var _sunset_arp_player: AudioStreamPlayer
var _tension_bass_player: AudioStreamPlayer
var _tension_pad_player: AudioStreamPlayer

# Resolved bus names (safe fallback to "Master" on Dummy/restricted drivers)
var _bus_sfx: String = BUS_MASTER
var _bus_ambience: String = BUS_MASTER
var _bus_music: String = BUS_MASTER
var _bus_voice: String = BUS_MASTER
var _buses_ready: bool = false

# Mix levels (0..1 linear)
var _master_vol: float = 0.85
var _sfx_vol: float = 0.90
var _music_vol: float = 0.55
var _voice_vol: float = 1.00

# Dialogue ducking state
var _dialogue_active: bool = false
var _duck_db: float = 0.0

# Dynamic ambience & tension state
var _rain_intensity: float = 0.0
var _engine_active: bool = false
var _engine_speed: float = 0.0
var _hp_ratio: float = 1.0
var _combat_heat: float = 0.0
var _external_tension: float = -1.0
var _external_tension_timer: float = 0.0
var _tension_current: float = 0.10
var _tension_target: float = 0.10
var _nearby_zombies: int = 0
var _in_safehouse_calm: bool = false
var _pacing_state: String = "buildup"
var _holdout_active: bool = false
var _threat_poll_timer: float = 0.0
var _siren_timer: float = 0.0
var _last_audio_enabled: bool = true

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_siren_timer = _rng.randf_range(50.0, 96.0)

	ensure_buses()
	_sync_volumes_from_game_state()
	_build_voice_pool()
	_build_sfx_library()
	_build_loop_players()
	_start_ambient_beds()

	call_deferred("_connect_external_signals")


func _exit_tree() -> void:
	_stop_dynamic_loops()
	for p in _pool:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	for lp in [
		_rain_player, _wind_player, _cicada_player, _siren_player,
		_engine_player, _heartbeat_player, _sunset_arp_player,
		_tension_bass_player, _tension_pad_player
	]:
		if is_instance_valid(lp):
			lp.stream = null
	_streams.clear()
	_variants.clear()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.1)
	var audio_on: bool = _is_audio_enabled()
	if audio_on != _last_audio_enabled:
		_last_audio_enabled = audio_on
		_apply_bus_volumes()
		if not audio_on:
			_stop_dynamic_loops()
		else:
			_start_ambient_beds()

	# Smooth dialogue sidechain ducking even while paused so UI sliders/voicing feel seamless
	var target_duck: float = DUCK_DEPTH_DB if _dialogue_active else 0.0
	if not is_equal_approx(_duck_db, target_duck):
		var rate_db: float = absf(DUCK_DEPTH_DB) / (DUCK_ATTACK_SEC if target_duck < _duck_db else DUCK_RELEASE_SEC)
		_duck_db = move_toward(_duck_db, target_duck, rate_db * dt)
		_apply_ducked_buses()

	if not audio_on:
		return

	var paused: bool = get_tree() != null and get_tree().paused
	var in_title: bool = _is_in_title()

	if not paused:
		# Decay combat heat smoothly for L4D-style Build-Up -> Peak -> Relax music flow
		_combat_heat = maxf(0.0, _combat_heat - dt * 0.072)
		if _external_tension_timer > 0.0:
			_external_tension_timer = maxf(0.0, _external_tension_timer - dt)
			if _external_tension_timer <= 0.0:
				_external_tension = -1.0

		# Periodic low-cost threat & MissionManager pacing check (4 Hz)
		_threat_poll_timer -= dt
		if _threat_poll_timer <= 0.0:
			_threat_poll_timer = 0.25
			_poll_threat_context()

		# Compute target adaptive tension
		_tension_target = _compute_tension_target(in_title)

		# Random distant muffled city siren during active play
		if not in_title:
			_siren_timer -= dt
			if _siren_timer <= 0.0:
				_siren_timer = _rng.randf_range(52.0, 96.0)
				_trigger_distant_siren()
	else:
		_tension_target = 0.06

	var blend_speed: float = 1.45 if _tension_target > _tension_current else 0.45
	_tension_current = lerpf(_tension_current, _tension_target, clampf(dt * blend_speed, 0.0, 1.0))
	_update_ambient_and_music_mix(paused, in_title)


# --- Public Bus & Volume API ---

func ensure_buses() -> void:
	if _buses_ready:
		return
	var master_idx: int = AudioServer.get_bus_index(BUS_MASTER)
	if master_idx < 0:
		_bus_sfx = BUS_MASTER
		_bus_ambience = BUS_MASTER
		_bus_music = BUS_MASTER
		_bus_voice = BUS_MASTER
		_buses_ready = true
		return

	_bus_sfx = _ensure_bus(BUS_SFX, BUS_MASTER)
	_bus_ambience = _ensure_bus(BUS_AMBIENCE, BUS_MASTER)
	_bus_music = _ensure_bus(BUS_MUSIC, BUS_MASTER)
	_bus_voice = _ensure_bus(BUS_VOICE, BUS_MASTER)
	_buses_ready = true
	_apply_bus_volumes()


func get_bus_name(role: String) -> String:
	ensure_buses()
	match role.to_lower():
		"sfx":
			return _bus_sfx
		"ambience", "ambient":
			return _bus_ambience
		"music":
			return _bus_music
		"voice":
			return _bus_voice
		_:
			return BUS_MASTER


func set_master_volume(v: float) -> void:
	ensure_buses()
	_master_vol = clampf(v, 0.0, 1.0)
	_apply_bus_volumes()


func set_sfx_volume(v: float) -> void:
	ensure_buses()
	_sfx_vol = clampf(v, 0.0, 1.0)
	_apply_bus_volumes()


func set_music_volume(v: float) -> void:
	ensure_buses()
	_music_vol = clampf(v, 0.0, 1.0)
	_apply_bus_volumes()


func set_voice_volume(v: float) -> void:
	ensure_buses()
	_voice_vol = clampf(v, 0.0, 1.0)
	_apply_bus_volumes()


func set_combat_tension(level: float, hold_seconds: float = 4.0) -> void:
	_external_tension = clampf(level, 0.0, 1.0)
	_external_tension_timer = maxf(hold_seconds, 0.5)


func is_ducking() -> bool:
	return _dialogue_active or _duck_db < -0.5


func get_tension_level() -> float:
	return _tension_current


func get_stream_keys() -> PackedStringArray:
	var out := PackedStringArray()
	for k in _streams.keys():
		out.append(str(k))
	return out


func has_sfx(sfx_name: String) -> bool:
	return _streams.has(sfx_name)


# --- Backward-Compatible Public Playback API ---

func set_rain_intensity(intensity: float) -> void:
	_rain_intensity = clampf(intensity, 0.0, 1.0)
	if not is_instance_valid(_rain_player):
		return
	if not _is_audio_enabled() or _rain_intensity <= 0.04:
		if _rain_player.playing:
			_rain_player.stop()
		return
	_rain_player.volume_db = lerpf(-34.0, -13.5, _rain_intensity)
	if not _rain_player.playing:
		_rain_player.play()


func set_engine_active(active: bool, speed_ratio: float = 0.0) -> void:
	_engine_active = active
	_engine_speed = clampf(speed_ratio, 0.0, 1.0)
	if not is_instance_valid(_engine_player):
		return
	if not _is_audio_enabled() or not active:
		if _engine_player.playing:
			_engine_player.stop()
		return
	_engine_player.pitch_scale = lerpf(0.78, 1.82, _engine_speed)
	_engine_player.volume_db = lerpf(-19.5, -10.5, _engine_speed)
	if not _engine_player.playing:
		_engine_player.play()


func set_low_hp_heartbeat(hp_ratio: float) -> void:
	_hp_ratio = clampf(hp_ratio, 0.0, 1.0)
	if not is_instance_valid(_heartbeat_player):
		return
	if not _is_audio_enabled() or _hp_ratio > 0.38:
		if _heartbeat_player.playing:
			_heartbeat_player.stop()
		return
	var urgency: float = clampf(_hp_ratio / 0.38, 0.0, 1.0)
	_heartbeat_player.pitch_scale = lerpf(1.38, 0.88, urgency)
	_heartbeat_player.volume_db = lerpf(-5.5, -19.0, urgency)
	if not _heartbeat_player.playing:
		_heartbeat_player.play()


func play_thunder(volume_db: float = -3.0) -> void:
	play("thunder", volume_db, 0.14)


func play(sfx_name: String, volume_db: float = -4.0, pitch_jitter: float = 0.08) -> void:
	if not _is_audio_enabled():
		return
	var stream: AudioStreamWAV = _pick_stream(sfx_name)
	if stream == null:
		return

	var now_ms: int = Time.get_ticks_msec()
	var cooldown: int = int(SFX_COOLDOWN_MS.get(sfx_name, 0))
	if cooldown > 0:
		var prev_ms: int = int(_last_play_ms.get(sfx_name, -10000))
		if now_ms - prev_ms < cooldown:
			return
	_last_play_ms[sfx_name] = now_ms

	_spike_combat_heat_for_sfx(sfx_name)

	var prio: int = int(SFX_PRIORITY.get(sfx_name, 1))
	var chosen_idx: int = _acquire_voice_slot(prio, now_ms)
	if chosen_idx < 0:
		return

	var vj: float = float(SFX_VOL_JITTER_DB.get(sfx_name, 0.0))
	var vol_final: float = volume_db + (_rng.randf_range(-vj, vj) if vj > 0.0 else 0.0)
	var pitch_final: float = maxf(0.45, 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter))

	var p: AudioStreamPlayer = _pool[chosen_idx]
	p.stream = stream
	p.bus = _bus_sfx
	p.volume_db = vol_final
	p.pitch_scale = pitch_final
	p.play()
	_pool_prio[chosen_idx] = prio
	_pool_started_ms[chosen_idx] = now_ms


# --- Bus, Volume & Signal Plumbing ---

func _ensure_bus(bus_name: String, send_to: String) -> String:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.get_bus_count() - 1
		if idx < 0:
			return BUS_MASTER
		AudioServer.set_bus_name(idx, bus_name)
	var send_idx: int = AudioServer.get_bus_index(send_to)
	if send_idx >= 0 and idx != 0:
		AudioServer.set_bus_send(idx, send_to)
	return bus_name


func _apply_bus_volumes() -> void:
	var audio_on: bool = _is_audio_enabled()
	_set_bus_linear(BUS_MASTER, _master_vol, not audio_on, 0.0)
	_set_bus_linear(_bus_sfx, _sfx_vol, not audio_on, 0.0)
	_set_bus_linear(_bus_voice, _voice_vol, not audio_on, 0.0)
	_apply_ducked_buses()


func _apply_ducked_buses() -> void:
	var audio_on: bool = _is_audio_enabled()
	var amb_lin: float = clampf(_sfx_vol * 0.88, 0.0, 1.0)
	_set_bus_linear(_bus_ambience, amb_lin, not audio_on, _duck_db)
	_set_bus_linear(_bus_music, _music_vol, not audio_on, _duck_db)


func _set_bus_linear(bus_name: String, lin: float, force_mute: bool, offset_db: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var clamped: float = clampf(lin, 0.0, 1.0)
	if force_mute or clamped <= 0.001:
		AudioServer.set_bus_mute(idx, true)
		AudioServer.set_bus_volume_db(idx, -60.0)
	else:
		AudioServer.set_bus_mute(idx, false)
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped) + offset_db)


func _sync_volumes_from_game_state() -> void:
	if not is_instance_valid(GameState):
		return
	if "master_vol" in GameState:
		_master_vol = clampf(float(GameState.get("master_vol")), 0.0, 1.0)
	if "sfx_vol" in GameState:
		_sfx_vol = clampf(float(GameState.get("sfx_vol")), 0.0, 1.0)
	if "music_vol" in GameState:
		_music_vol = clampf(float(GameState.get("music_vol")), 0.0, 1.0)
	if "voice_vol" in GameState:
		_voice_vol = clampf(float(GameState.get("voice_vol")), 0.0, 1.0)
	_last_audio_enabled = _is_audio_enabled()
	_apply_bus_volumes()


func _connect_external_signals() -> void:
	if is_instance_valid(GameState):
		if GameState.has_signal("settings_changed"):
			var cb := Callable(self, "_sync_volumes_from_game_state")
			if not GameState.is_connected("settings_changed", cb):
				GameState.connect("settings_changed", cb)
		if GameState.has_signal("hit_confirmed"):
			var cb_hit := Callable(self, "_on_hit_confirmed")
			if not GameState.is_connected("hit_confirmed", cb_hit):
				GameState.connect("hit_confirmed", cb_hit)
		if GameState.has_signal("damage_taken"):
			var cb_dmg := Callable(self, "_on_damage_taken")
			if not GameState.is_connected("damage_taken", cb_dmg):
				GameState.connect("damage_taken", cb_dmg)
		if GameState.has_signal("player_died"):
			var cb_die := Callable(self, "_on_player_died")
			if not GameState.is_connected("player_died", cb_die):
				GameState.connect("player_died", cb_die)
		if GameState.has_signal("game_won"):
			var cb_win := Callable(self, "_on_game_won")
			if not GameState.is_connected("game_won", cb_win):
				GameState.connect("game_won", cb_win)
		if GameState.has_signal("dash_triggered"):
			var cb_dash := Callable(self, "_on_dash_triggered")
			if not GameState.is_connected("dash_triggered", cb_dash):
				GameState.connect("dash_triggered", cb_dash)

	var vd: Node = get_node_or_null("/root/VoiceDialogue")
	if is_instance_valid(vd):
		if vd.has_signal("dialogue_started"):
			var cb_ds := Callable(self, "_on_dialogue_started")
			if not vd.is_connected("dialogue_started", cb_ds):
				vd.connect("dialogue_started", cb_ds)
		if vd.has_signal("dialogue_finished"):
			var cb_df := Callable(self, "_on_dialogue_finished")
			if not vd.is_connected("dialogue_finished", cb_df):
				vd.connect("dialogue_finished", cb_df)


func _on_dialogue_started(_speaker_id: String, _line: String, _line_id: String) -> void:
	_dialogue_active = true


func _on_dialogue_finished(_line_id: String) -> void:
	_dialogue_active = false


func _on_hit_confirmed(_is_headshot: bool, is_kill: bool) -> void:
	_combat_heat = minf(1.0, _combat_heat + (0.14 if is_kill else 0.06))


func _on_damage_taken(amount: float, _source_pos: Vector3) -> void:
	_combat_heat = minf(1.0, _combat_heat + clampf(amount * 0.015, 0.12, 0.35))


func _on_dash_triggered() -> void:
	_combat_heat = minf(1.0, _combat_heat + 0.06)


func _on_player_died(_dropped_pos: Vector3) -> void:
	_combat_heat = 0.0
	set_engine_active(false)
	set_low_hp_heartbeat(1.0)


func _on_game_won() -> void:
	_combat_heat = 0.0


func _is_audio_enabled() -> bool:
	if is_instance_valid(GameState):
		return bool(GameState.audio_enabled)
	return true


func _is_in_title() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	var hud: Node = tree.get_first_node_in_group("hud")
	if is_instance_valid(hud) and hud.has_method("is_in_title"):
		return bool(hud.call("is_in_title"))
	return false


# --- Adaptive Ambience & Dual-Mood Anime Music Helpers ---

func _poll_threat_context() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		_nearby_zombies = 0
		_in_safehouse_calm = false
		return

	var player: Node3D = tree.get_first_node_in_group("player") as Node3D
	if not is_instance_valid(player):
		_nearby_zombies = 0
		_in_safehouse_calm = false
		return

	var ppos: Vector3 = player.global_position
	var count: int = 0
	var zombies: Array[Node] = tree.get_nodes_in_group("zombies")
	for z_node in zombies:
		var z := z_node as Node3D
		if is_instance_valid(z) and z.visible:
			if z.global_position.distance_squared_to(ppos) <= 484.0:
				count += 1
	_nearby_zombies = count

	var safe_pos: Vector3 = GameState.safehouse_pos if is_instance_valid(GameState) else Vector3.ZERO
	_in_safehouse_calm = ppos.distance_squared_to(safe_pos) <= 361.0 and count <= 1 and _combat_heat < 0.25

	var mm: Node = tree.get_first_node_in_group("mission_manager")
	if is_instance_valid(mm):
		if mm.has_method("get_pacing_state"):
			_pacing_state = str(mm.call("get_pacing_state"))
		if mm.has_method("is_holdout_active"):
			_holdout_active = bool(mm.call("is_holdout_active"))
	else:
		_pacing_state = "buildup"
		_holdout_active = false


func _compute_tension_target(in_title: bool) -> float:
	if in_title:
		return 0.14

	var t: float = 0.08
	var is_night: bool = is_instance_valid(GameState) and GameState.is_night()
	if is_night:
		t += 0.30

	var hp_r: float = 1.0
	if is_instance_valid(GameState) and GameState.max_hp > 0.0:
		hp_r = clampf(GameState.hp / GameState.max_hp, 0.0, 1.0)
	if hp_r < 0.45:
		t += lerpf(0.32, 0.0, hp_r / 0.45)

	t += clampf(float(_nearby_zombies) * 0.08, 0.0, 0.40)
	t += _combat_heat * 0.48

	if _holdout_active:
		t = maxf(t, 0.92)
	elif _pacing_state == "peak":
		t = maxf(t, 0.72)
	elif _pacing_state == "relax" and _combat_heat < 0.25:
		t *= 0.48

	if _in_safehouse_calm and not is_night and not _holdout_active:
		t *= 0.38

	if _external_tension >= 0.0:
		t = maxf(t, _external_tension)

	return clampf(t, 0.04, 1.0)


func _spike_combat_heat_for_sfx(sfx_name: String) -> void:
	match sfx_name:
		"explosion":
			_combat_heat = minf(1.0, _combat_heat + 0.28)
		"brute_slam", "brute_roar":
			_combat_heat = minf(1.0, _combat_heat + 0.22)
		"runner_shriek":
			_combat_heat = minf(1.0, _combat_heat + 0.15)
		"crit_burst", "combo_ding":
			_combat_heat = minf(1.0, _combat_heat + 0.09)
		"dash_whoosh", "slash_arc":
			_combat_heat = minf(1.0, _combat_heat + 0.07)
		"pistol", "revolver", "smg", "shotgun", "rifle", "sniper":
			_combat_heat = minf(1.0, _combat_heat + 0.075)
		"silenced":
			_combat_heat = minf(1.0, _combat_heat + 0.025)
		"hurt":
			_combat_heat = minf(1.0, _combat_heat + 0.18)


func _cicada_time_factor() -> float:
	if not is_instance_valid(GameState):
		return 0.85
	var h: float = fposmod(float(GameState.time_of_day), 24.0)
	var factor: float = 0.0
	if h >= 15.0 and h <= 19.2:
		# Classic golden-hour Japanese evening higurashi peak around 16.5-18.0h
		factor = sin(PI * clampf((h - 15.0) / 4.2, 0.0, 1.0))
	elif h > 6.5 and h < 15.0:
		factor = 0.35
	elif h > 19.2 and h < 20.3:
		factor = lerpf(0.25, 0.0, (h - 19.2) / 1.1)
	# Fade smoothly out in rain/storms
	var rain_fade: float = clampf(1.0 - _rain_intensity * 1.9, 0.0, 1.0)
	return clampf(factor * rain_fade, 0.0, 1.0)


func _update_ambient_and_music_mix(paused: bool, in_title: bool) -> void:
	# Warm sunset breeze
	if is_instance_valid(_wind_player):
		var wind_db: float = -22.5 if not _rain_player.playing else lerpf(-22.5, -28.0, _rain_intensity)
		if paused:
			wind_db -= 6.0
		_wind_player.volume_db = wind_db
		if not _wind_player.playing:
			_wind_player.play()

	# Nostalgic Japanese evening cicada shimmer (clear dusk/day only)
	if is_instance_valid(_cicada_player):
		var cic: float = _cicada_time_factor()
		if cic <= 0.03:
			if _cicada_player.playing:
				_cicada_player.stop()
		else:
			var cic_db: float = lerpf(-38.0, -21.5, cic)
			if paused:
				cic_db -= 6.5
			elif _tension_current > 0.55:
				cic_db -= lerpf(0.0, 8.0, (_tension_current - 0.55) / 0.45)
			_cicada_player.volume_db = cic_db
			if not _cicada_player.playing:
				_cicada_player.play()

	# Dual-mood beat-locked 135 BPM anime soundtrack (always stays phase-aligned)
	var music_missing: bool = false
	for mp in [_sunset_arp_player, _tension_bass_player, _tension_pad_player]:
		if is_instance_valid(mp) and not mp.playing:
			music_missing = true
	if music_missing:
		_start_music_locked()

	# Layer 1: Warm wistful sunset arpeggio (leads in Title/Calm/Relax, steps back slightly in Peak)
	if is_instance_valid(_sunset_arp_player):
		var arp_db: float = lerpf(-13.5, -21.5, clampf(_tension_current, 0.0, 1.0))
		if paused:
			arp_db -= 8.0
		elif in_title:
			arp_db = -14.5
		_sunset_arp_player.volume_db = arp_db

	# Layer 2: Driving 135 BPM anime rock-synth bassline (rises smoothly above tension 0.16)
	if is_instance_valid(_tension_bass_player):
		var bass_norm: float = clampf((_tension_current - 0.16) / 0.84, 0.0, 1.0)
		var bass_db: float = lerpf(-48.0, -9.5, bass_norm)
		if paused:
			bass_db -= 14.0
		elif in_title:
			bass_db = minf(bass_db, -36.0)
		_tension_bass_player.volume_db = bass_db

	# Layer 3: Crisp synthesized kick/snare/hi-hat battle pulse (kicks in above tension 0.34)
	if is_instance_valid(_tension_pad_player):
		var drum_norm: float = clampf((_tension_current - 0.34) / 0.66, 0.0, 1.0)
		var drum_db: float = lerpf(-52.0, -11.0, drum_norm)
		if paused:
			drum_db -= 16.0
		elif in_title:
			drum_db = minf(drum_db, -44.0)
		_tension_pad_player.volume_db = drum_db


func _trigger_distant_siren() -> void:
	if not is_instance_valid(_siren_player) or _siren_player.playing:
		return
	if not _is_audio_enabled():
		return
	_siren_player.pitch_scale = _rng.randf_range(0.88, 1.08)
	_siren_player.volume_db = _rng.randf_range(-26.0, -19.0)
	_siren_player.play()


func _start_ambient_beds() -> void:
	if not _is_audio_enabled():
		return
	if is_instance_valid(_wind_player) and not _wind_player.playing:
		_wind_player.play()
	if is_instance_valid(_cicada_player) and not _cicada_player.playing and _cicada_time_factor() > 0.05:
		_cicada_player.play()
	_start_music_locked()


func _start_music_locked() -> void:
	if not _is_audio_enabled():
		return
	if is_instance_valid(_sunset_arp_player) and not _sunset_arp_player.playing:
		_sunset_arp_player.play(0.0)
	var pos: float = _sunset_arp_player.get_playback_position() if is_instance_valid(_sunset_arp_player) and _sunset_arp_player.playing else 0.0
	pos = clampf(pos, 0.0, ANIME_LOOP_DUR - 0.01)
	if is_instance_valid(_tension_bass_player) and not _tension_bass_player.playing:
		_tension_bass_player.play(pos)
	if is_instance_valid(_tension_pad_player) and not _tension_pad_player.playing:
		_tension_pad_player.play(pos)


func _stop_dynamic_loops() -> void:
	for lp in [
		_rain_player, _wind_player, _cicada_player, _siren_player,
		_engine_player, _heartbeat_player, _sunset_arp_player,
		_tension_bass_player, _tension_pad_player
	]:
		if is_instance_valid(lp) and lp.playing:
			lp.stop()


# --- Voice Pool Management ---

func _build_voice_pool() -> void:
	for _i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = _bus_sfx
		add_child(p)
		_pool.append(p)
		_pool_prio.append(-1)
		_pool_started_ms.append(0)


func _acquire_voice_slot(incoming_prio: int, now_ms: int) -> int:
	for i in range(_pool.size()):
		if not _pool[i].playing:
			return i

	var steal_idx: int = -1
	var worst_prio: int = incoming_prio + 1
	var oldest_age: int = -1
	for i in range(_pool.size()):
		var cur_prio: int = _pool_prio[i]
		if cur_prio > incoming_prio:
			continue
		var age: int = now_ms - _pool_started_ms[i]
		if cur_prio < worst_prio or (cur_prio == worst_prio and age > oldest_age):
			worst_prio = cur_prio
			oldest_age = age
			steal_idx = i
	return steal_idx


func _pick_stream(sfx_name: String) -> AudioStreamWAV:
	if _variants.has(sfx_name):
		var list: Array = _variants[sfx_name] as Array
		if list.size() >= 2:
			var prev: int = int(_last_variant_idx.get(sfx_name, -1))
			var idx: int = _rng.randi_range(0, list.size() - 1)
			if idx == prev:
				idx = (idx + 1) % list.size()
			_last_variant_idx[sfx_name] = idx
			return list[idx] as AudioStreamWAV
	return _streams.get(sfx_name) as AudioStreamWAV


# --- Library & Loop Player Construction ---

func _build_sfx_library() -> void:
	# Layered 3-stage weapons with brightened 2.5-4 kHz presence snap & clean soft-clip headroom
	var pistol_a: AudioStreamWAV = _make_pistol_shot(0.22, 188.0, 1.0)
	var pistol_b: AudioStreamWAV = _make_pistol_shot(0.21, 178.0, 0.96)
	_streams["pistol"] = pistol_a
	_variants["pistol"] = [pistol_a, pistol_b]

	_streams["revolver"] = _make_revolver_shot(0.48)

	var smg_a: AudioStreamWAV = _make_smg_shot(0.14, 224.0)
	var smg_b: AudioStreamWAV = _make_smg_shot(0.135, 240.0)
	_streams["smg"] = smg_a
	_variants["smg"] = [smg_a, smg_b]

	_streams["shotgun"] = _make_shotgun_shot(0.56)

	var rifle_a: AudioStreamWAV = _make_rifle_shot(0.28, 142.0)
	var rifle_b: AudioStreamWAV = _make_rifle_shot(0.27, 134.0)
	_streams["rifle"] = rifle_a
	_variants["rifle"] = [rifle_a, rifle_b]

	_streams["sniper"] = _make_sniper_shot(0.68)
	_streams["silenced"] = _make_silenced_shot(0.12)

	# New Style 4 anime action cues
	_streams["dash_whoosh"] = _make_dash_whoosh(0.25)
	_streams["slash_arc"] = _make_slash_arc(0.26)
	_streams["combo_ding"] = _make_combo_ding(0.34)
	_streams["crit_burst"] = _make_crit_burst(0.28)

	# Mechanical gun foley & combat feedback
	_streams["reload"] = _make_reload_3stage(0.82)
	_streams["empty_click"] = _make_empty_click(0.085)
	_streams["shell_clink"] = _make_shell_clink(0.19)
	_streams["headshot_dink"] = _make_headshot_dink(0.22)
	_streams["kill_chime"] = _make_kill_chime(0.28)
	_streams["armor_ricochet"] = _make_ricochet(0.26)
	_streams["melee"] = _make_melee_whoosh(0.22)
	_streams["melee_hit"] = _make_melee_crunch(0.22)
	_streams["hit"] = _make_flesh_hit(0.14)

	# Diegetic zombie telegraphs
	var groan_a: AudioStreamWAV = _make_groan(0.62, 86.0, 4.3)
	var groan_b: AudioStreamWAV = _make_groan(0.56, 74.0, 3.5)
	_streams["zombie_groan"] = groan_a
	_variants["zombie_groan"] = [groan_a, groan_b]
	_streams["runner_shriek"] = _make_runner_shriek(0.46)
	_streams["brute_roar"] = _make_brute_roar(0.95)
	_streams["brute_slam"] = _make_brute_slam(0.62)
	_streams["crawler_hiss"] = _make_crawler_hiss(0.44)

	# Hazards, world & vehicle cues
	_streams["explosion"] = _make_explosion(1.02)
	_streams["molotov_burn"] = _make_molotov_burn(1.30)
	_streams["thunder"] = _make_thunder(2.60)
	_streams["horn"] = _make_horn(0.56)
	_streams["flare"] = _make_flare(0.62)
	_streams["pickup"] = _make_pickup_chime(0.28)
	_streams["quest"] = _make_quest_chord(0.76)
	_streams["hurt"] = _make_hurt(0.26)

	# UI cues
	_streams["ui_click"] = _make_ui_click(0.048)
	_streams["ui_upgrade"] = _make_ui_upgrade(0.42)

	# Surface footsteps
	_streams["step"] = _make_footstep_asphalt(0.085, 108.0)
	var fa_a: AudioStreamWAV = _make_footstep_asphalt(0.09, 104.0)
	var fa_b: AudioStreamWAV = _make_footstep_asphalt(0.085, 118.0)
	_streams["footstep_asphalt"] = fa_a
	_variants["footstep_asphalt"] = [fa_a, fa_b]

	var fg_a: AudioStreamWAV = _make_footstep_gravel(0.125, 0.36)
	var fg_b: AudioStreamWAV = _make_footstep_gravel(0.13, 0.44)
	_streams["footstep_gravel"] = fg_a
	_variants["footstep_gravel"] = [fg_a, fg_b]


func _build_loop_players() -> void:
	_rain_player = AudioStreamPlayer.new()
	_rain_player.name = "RainLoopPlayer"
	_rain_player.bus = _bus_ambience
	_rain_player.stream = _make_rain_loop(2.0)
	_rain_player.volume_db = -24.0
	add_child(_rain_player)

	_wind_player = AudioStreamPlayer.new()
	_wind_player.name = "WindAmbiencePlayer"
	_wind_player.bus = _bus_ambience
	_wind_player.stream = _make_sunset_breeze_loop(3.0)
	_wind_player.volume_db = -22.5
	add_child(_wind_player)

	_cicada_player = AudioStreamPlayer.new()
	_cicada_player.name = "SunsetCicadaPlayer"
	_cicada_player.bus = _bus_ambience
	_cicada_player.stream = _make_cicada_loop(3.0)
	_cicada_player.volume_db = -24.0
	add_child(_cicada_player)

	_siren_player = AudioStreamPlayer.new()
	_siren_player.name = "DistantSirenPlayer"
	_siren_player.bus = _bus_ambience
	_siren_player.stream = _make_distant_siren(2.8)
	_siren_player.volume_db = -22.0
	add_child(_siren_player)

	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "EngineLoopPlayer"
	_engine_player.bus = _bus_sfx
	_engine_player.stream = _make_engine_loop(0.5)
	_engine_player.volume_db = -22.0
	add_child(_engine_player)

	_heartbeat_player = AudioStreamPlayer.new()
	_heartbeat_player.name = "HeartbeatLoopPlayer"
	_heartbeat_player.bus = _bus_sfx
	_heartbeat_player.stream = _make_heartbeat_loop(0.85)
	_heartbeat_player.volume_db = -14.0
	add_child(_heartbeat_player)

	_sunset_arp_player = AudioStreamPlayer.new()
	_sunset_arp_player.name = "SunsetArpPlayer"
	_sunset_arp_player.bus = _bus_music
	_sunset_arp_player.stream = _make_sunset_arp_loop()
	_sunset_arp_player.volume_db = -15.0
	add_child(_sunset_arp_player)

	_tension_bass_player = AudioStreamPlayer.new()
	_tension_bass_player.name = "TensionBassPlayer"
	_tension_bass_player.bus = _bus_music
	_tension_bass_player.stream = _make_anime_rock_bass_loop()
	_tension_bass_player.volume_db = -44.0
	add_child(_tension_bass_player)

	_tension_pad_player = AudioStreamPlayer.new()
	_tension_pad_player.name = "TensionPadPlayer"
	_tension_pad_player.bus = _bus_music
	_tension_pad_player.stream = _make_anime_drum_pulse_loop()
	_tension_pad_player.volume_db = -48.0
	add_child(_tension_pad_player)


# --- DSP Utility Helpers ---

func _soft_clip(x: float) -> float:
	var c: float = clampf(x, -3.0, 3.0)
	var c2: float = c * c
	return c * (27.0 + c2) / (27.0 + 9.0 * c2)


func _wrap_pcm(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var count: int = samples.size()
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in range(count):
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
		wav.loop_end = count
	return wav


func _crossfade_loop(raw: PackedFloat32Array, loop_len: int, fade_len: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(loop_len)
	for i in range(loop_len):
		if i < fade_len and loop_len + i < raw.size():
			var w: float = float(i) / float(fade_len)
			var ang: float = w * PI * 0.5
			out[i] = raw[i] * sin(ang) + raw[loop_len + i] * cos(ang)
		else:
			out[i] = raw[i]
	return out


func _add_slap_echo(buf: PackedFloat32Array, delay_s: float, gain: float, lp_alpha: float) -> void:
	var d_idx: int = int(SAMPLE_RATE * delay_s)
	var n: int = buf.size()
	var lp: float = 0.0
	for i in range(d_idx, n):
		lp = lerpf(lp, buf[i - d_idx], lp_alpha)
		buf[i] = _soft_clip(buf[i] + lp * gain)


# --- Layered Weapon Synthesis (Bright 2.5-4 kHz Presence Snap + Clean Headroom) ---

func _make_pistol_shot(dur: float, body_freq: float, tone: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_body: float = 0.0
	var lp_hp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_hp = lerpf(lp_hp, noise, 0.36)
		var hp_crack: float = noise - lp_hp
		lp_body = lerpf(lp_body, noise, 0.25)
		var snap: float = hp_crack * 1.02 * exp(-t * 92.0)
		var presence: float = sin(TAU * 3150.0 * t) * 0.22 * exp(-t * 115.0)
		var freq: float = body_freq * exp(-t * 14.0) + 64.0
		var body: float = (sin(TAU * freq * t) * 0.58 + lp_body * 0.80) * exp(-t * 24.0)
		var slide: float = 0.0
		if t > 0.068:
			var ts: float = t - 0.068
			slide = (sin(TAU * 1980.0 * ts) * 0.22 + hp_crack * 0.28) * exp(-ts * 75.0)
		buf[i] = _soft_clip((snap + presence + body + slide) * 0.72 * tone)
	_add_slap_echo(buf, 0.062, 0.18, 0.26)
	return _wrap_pcm(buf)


func _make_revolver_shot(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var lp_hp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.20)
		lp_hp = lerpf(lp_hp, noise, 0.32)
		var crack: float = (noise - lp_hp) * 1.20 * exp(-t * 56.0)
		var presence: float = sin(TAU * 2820.0 * t) * 0.26 * exp(-t * 78.0)
		var sub_f: float = 108.0 * exp(-t * 9.0) + 42.0
		var sub: float = (sin(TAU * sub_f * t) * 0.84 + sin(TAU * sub_f * 2.0 * t) * 0.22) * exp(-t * 10.5)
		var roar: float = lp * 1.04 * exp(-t * 8.4)
		var cylinder_ring: float = sin(TAU * 1440.0 * t) * 0.11 * exp(-t * 22.0)
		buf[i] = _soft_clip((crack + presence + sub + roar + cylinder_ring) * 0.78)
	_add_slap_echo(buf, 0.088, 0.27, 0.22)
	_add_slap_echo(buf, 0.175, 0.15, 0.16)
	return _wrap_pcm(buf)


func _make_smg_shot(dur: float, body_freq: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var lp_hp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.38)
		lp_hp = lerpf(lp_hp, noise, 0.44)
		var snap: float = (noise - lp_hp) * 0.90 * exp(-t * 116.0)
		var presence: float = sin(TAU * 3550.0 * t) * 0.18 * exp(-t * 135.0)
		var pop: float = sin(TAU * (body_freq * exp(-t * 18.0) + 80.0) * t) * 0.46 * exp(-t * 34.0)
		var blast: float = lp * 0.66 * exp(-t * 36.0)
		var bolt: float = 0.0
		if t > 0.036:
			var tb: float = t - 0.036
			bolt = (sin(TAU * 1720.0 * tb) * 0.19 + noise * 0.17) * exp(-tb * 95.0)
		buf[i] = _soft_clip((snap + presence + pop + blast + bolt) * 0.68)
	return _wrap_pcm(buf)


func _make_shotgun_shot(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_sub: float = 0.0
	var lp_mid: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_sub = lerpf(lp_sub, noise, 0.14)
		lp_mid = lerpf(lp_mid, noise, 0.36)
		var blast_crack: float = noise * 1.12 * exp(-t * 34.0)
		var presence: float = sin(TAU * 2650.0 * t) * 0.20 * exp(-t * 62.0)
		var boom_f: float = 96.0 * exp(-t * 8.5) + 34.0
		var boom: float = sin(TAU * boom_f * t) * 0.86 * exp(-t * 9.5)
		var chest: float = (lp_sub * 1.12 + lp_mid * 0.50) * exp(-t * 7.8)
		var pump: float = 0.0
		if t > 0.29 and t < 0.37:
			var tp1: float = t - 0.29
			pump += (sin(TAU * 620.0 * tp1) * 0.26 + lp_mid * 0.34) * exp(-tp1 * 48.0)
		elif t > 0.405 and t < 0.51:
			var tp2: float = t - 0.405
			pump += (sin(TAU * 880.0 * tp2) * 0.30 + lp_mid * 0.38) * exp(-tp2 * 52.0)
		buf[i] = _soft_clip((blast_crack + presence + boom + chest) * 0.74 + pump * 0.62)
	_add_slap_echo(buf, 0.095, 0.22, 0.18)
	return _wrap_pcm(buf)


func _make_rifle_shot(dur: float, body_freq: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var lp_hp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.22)
		lp_hp = lerpf(lp_hp, noise, 0.34)
		var whip: float = (noise - lp_hp) * 1.18 * exp(-t * 66.0)
		var presence: float = sin(TAU * 3100.0 * t) * 0.24 * exp(-t * 92.0)
		var body_f: float = body_freq * exp(-t * 11.5) + 56.0
		var body: float = (sin(TAU * body_f * t) * 0.66 + lp * 0.86) * exp(-t * 16.5)
		var spring: float = sin(TAU * 1180.0 * t) * 0.06 * exp(-t * 18.0)
		var bolt: float = 0.0
		if t > 0.058:
			var tb: float = t - 0.058
			bolt = (sin(TAU * 2120.0 * tb) * 0.16 + noise * 0.15) * exp(-tb * 84.0)
		buf[i] = _soft_clip((whip + presence + body + spring + bolt) * 0.74)
	_add_slap_echo(buf, 0.078, 0.21, 0.22)
	return _wrap_pcm(buf)


func _make_sniper_shot(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var lp_hp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.13)
		lp_hp = lerpf(lp_hp, noise, 0.30)
		var whip: float = (noise - lp_hp) * 1.25 * exp(-t * 46.0)
		var presence: float = sin(TAU * 2950.0 * t) * 0.28 * exp(-t * 68.0)
		var punch_f: float = 118.0 * exp(-t * 8.0) + 38.0
		var punch: float = sin(TAU * punch_f * t) * 0.86 * exp(-t * 9.0)
		var canyon: float = lp * 0.96 * exp(-t * 4.2) * clampf(t * 22.0, 0.0, 1.0)
		var bolt_ping: float = 0.0
		if t > 0.44:
			var tb: float = t - 0.44
			bolt_ping = (sin(TAU * 1820.0 * tb) * 0.18 + sin(TAU * 2960.0 * tb) * 0.10) * exp(-tb * 42.0)
		buf[i] = _soft_clip((whip + presence + punch + canyon) * 0.78 + bolt_ping)
	_add_slap_echo(buf, 0.115, 0.26, 0.18)
	_add_slap_echo(buf, 0.225, 0.17, 0.14)
	_add_slap_echo(buf, 0.340, 0.10, 0.12)
	return _wrap_pcm(buf)


func _make_silenced_shot(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, noise, 0.52)
		lp_lo = lerpf(lp_lo, noise, 0.14)
		var gas_bp: float = (lp_hi - lp_lo) * 0.94 * exp(-t * 38.0)
		var thwip: float = sin(TAU * (340.0 * exp(-t * 28.0) + 120.0) * t) * 0.40 * exp(-t * 48.0)
		var action_clack: float = 0.0
		if t > 0.032:
			var ta: float = t - 0.032
			action_clack = (sin(TAU * 1820.0 * ta) * 0.28 + (noise - lp_lo) * 0.18) * exp(-ta * 88.0)
		buf[i] = _soft_clip((gas_bp + thwip + action_clack) * 0.62)
	return _wrap_pcm(buf)


# --- Style 4 Anime Action SFX Synthesis ---

func _make_dash_whoosh(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = clampf(prog * 18.0, 0.0, 1.0) * pow(1.0 - prog, 1.35)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		var cut_hi: float = lerpf(0.62, 0.18, prog)
		var cut_lo: float = lerpf(0.20, 0.04, prog)
		lp_hi = lerpf(lp_hi, noise, cut_hi)
		lp_lo = lerpf(lp_lo, noise, cut_lo)
		var zip_air: float = (lp_hi - lp_lo) * 1.45 * env
		var f: float = lerpf(1180.0, 220.0, prog * prog)
		phase += TAU * f / float(SAMPLE_RATE)
		var anime_zip: float = sin(phase) * 0.22 * exp(-t * 16.0)
		var kick: float = sin(TAU * (150.0 * exp(-t * 22.0) + 55.0) * t) * 0.45 * exp(-t * 24.0)
		buf[i] = _soft_clip((zip_air + anime_zip + kick) * 0.78)
	return _wrap_pcm(buf)


func _make_slash_arc(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = sin(PI * clampf(prog * 1.12, 0.0, 1.0)) * (1.0 - prog * 0.35)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, noise, lerpf(0.72, 0.22, prog))
		lp_lo = lerpf(lp_lo, noise, 0.08)
		var wind_cut: float = (lp_hi - lp_lo) * 1.38 * env
		var steel_f: float = lerpf(3600.0, 1480.0, prog)
		phase += TAU * steel_f / float(SAMPLE_RATE)
		var gleam: float = (sin(phase) * 0.28 + sin(phase * 1.5) * 0.14) * exp(-t * 13.0)
		var snap: float = noise * 0.45 * exp(-t * 72.0)
		buf[i] = _soft_clip((wind_cut + gleam + snap) * 0.76)
	return _wrap_pcm(buf)


func _make_combo_ding(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = clampf(t * 220.0, 0.0, 1.0) * exp(-t * 10.5)
		# Radiant bright anime bell triad (E5 + B5 + F#6 shimmer — fits E minor / G major!)
		var c1: float = sin(TAU * 659.25 * t) * 0.46
		var c2: float = sin(TAU * 987.77 * t) * 0.30
		var c3: float = sin(TAU * 1479.98 * t) * 0.18 * exp(-t * 14.0)
		var glint: float = sin(TAU * 1975.53 * t) * 0.12 * exp(-t * 22.0)
		buf[i] = _soft_clip((c1 + c2 + c3 + glint) * env * 0.68)
	return _wrap_pcm(buf)


func _make_crit_burst(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.32)
		var crack: float = noise * 0.85 * exp(-t * 68.0)
		var pop: float = sin(TAU * (215.0 * exp(-t * 24.0) + 88.0) * t) * 0.56 * exp(-t * 28.0)
		var crystal_env: float = exp(-t * 16.0)
		var crystal: float = (
			sin(TAU * 2489.0 * t) * 0.42 +
			sin(TAU * 3729.0 * t) * 0.28 +
			sin(TAU * 4978.0 * t) * 0.16 * exp(-t * 26.0)
		) * crystal_env
		buf[i] = _soft_clip((crack + pop + crystal + lp * 0.35 * exp(-t * 22.0)) * 0.78)
	return _wrap_pcm(buf)


# --- Foley, Mechanical & Combat Feedback Synthesis ---

func _make_reload_3stage(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.30)
		var s: float = 0.0
		if t >= 0.02 and t < 0.16:
			var t1: float = t - 0.02
			s += (sin(TAU * 820.0 * t1) * 0.42 + (noise - lp) * 0.35) * exp(-t1 * 48.0)
			if t1 > 0.045:
				s += lp * 0.24 * exp(-(t1 - 0.045) * 24.0)
		if t >= 0.34 and t < 0.49:
			var t2: float = t - 0.34
			s += (sin(TAU * 235.0 * exp(-t2 * 16.0) * t2) * 0.56 + lp * 0.36) * exp(-t2 * 30.0)
			if t2 > 0.032:
				var tl: float = t2 - 0.032
				s += (sin(TAU * 1380.0 * tl) * 0.42 + (noise - lp) * 0.26) * exp(-tl * 65.0)
		if t >= 0.60:
			var t3: float = t - 0.60
			s += (sin(TAU * 1050.0 * t3) * 0.32 + (noise - lp) * 0.38) * exp(-t3 * 44.0)
			if t3 > 0.075:
				var ts: float = t3 - 0.075
				s += (sin(TAU * 1720.0 * ts) * 0.44 + sin(TAU * 2650.0 * ts) * 0.20 + noise * 0.24) * exp(-ts * 56.0)
		buf[i] = _soft_clip(s * 0.78)
	return _wrap_pcm(buf)


func _make_empty_click(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = (sin(TAU * 1680.0 * t) * 0.48 + _rng.randf_range(-0.55, 0.55)) * exp(-t * 105.0)
		if t > 0.020:
			var t2: float = t - 0.020
			s += sin(TAU * 2420.0 * t2) * 0.26 * exp(-t2 * 120.0)
		buf[i] = _soft_clip(s * 0.68)
	return _wrap_pcm(buf)


func _make_shell_clink(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var taps: Array[float] = [0.0, 0.068, 0.118]
	var gains: Array[float] = [0.34, 0.22, 0.13]
	var pitches: Array[float] = [4280.0, 4610.0, 4870.0]
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.0
		for k in range(3):
			if t >= taps[k]:
				var tk: float = t - taps[k]
				var pk: float = pitches[k]
				s += (sin(TAU * pk * tk) * 0.70 + sin(TAU * pk * 1.46 * tk) * 0.35) * gains[k] * exp(-tk * (56.0 + float(k) * 14.0))
		buf[i] = _soft_clip(s * 0.88)
	return _wrap_pcm(buf)


func _make_headshot_dink(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 24.0)
		var ping1: float = sin(TAU * 2240.0 * t) * 0.52
		var ping2: float = sin(TAU * 3360.0 * t) * 0.32
		var skull_pop: float = sin(TAU * (195.0 * exp(-t * 28.0) + 95.0) * t) * 0.42 * exp(-t * 36.0)
		var crack: float = _rng.randf_range(-1.0, 1.0) * 0.38 * exp(-t * 82.0)
		buf[i] = _soft_clip((ping1 + ping2) * env + skull_pop + crack * 0.55)
	return _wrap_pcm(buf)


func _make_kill_chime(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		# Crisp E5 -> B5 fifth matching our anime sunset soundtrack key
		var note1: float = (sin(TAU * 659.25 * t) * 0.52 + sin(TAU * 1318.5 * t) * 0.16) * exp(-t * 16.0)
		var note2: float = 0.0
		if t >= 0.062:
			var t2: float = t - 0.062
			note2 = (sin(TAU * 987.77 * t2) * 0.56 + sin(TAU * 1975.5 * t2) * 0.18) * exp(-t2 * 11.5)
		buf[i] = _soft_clip((note1 + note2) * 0.50)
	return _wrap_pcm(buf)


func _make_ricochet(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var freq: float = lerpf(3650.0, 860.0, prog * prog)
		phase += TAU * freq / float(SAMPLE_RATE)
		var ping: float = sin(phase) * 0.52 + sin(phase * 1.48) * 0.28
		var clang: float = sin(TAU * 2680.0 * t) * 0.25 * exp(-t * 42.0)
		var spark: float = _rng.randf_range(-1.0, 1.0) * 0.42 * exp(-t * 78.0)
		buf[i] = _soft_clip((ping * exp(-t * 13.0) + clang + spark) * 0.72)
	return _wrap_pcm(buf)


func _make_melee_whoosh(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = sin(PI * prog)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, noise, lerpf(0.08, 0.30, env))
		lp_lo = lerpf(lp_lo, noise, 0.03)
		buf[i] = _soft_clip((lp_hi - lp_lo) * env * 1.25)
	return _wrap_pcm(buf)


func _make_melee_crunch(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.34)
		var thump: float = sin(TAU * (112.0 * exp(-t * 16.0) + 46.0) * t) * 0.76 * exp(-t * 18.0)
		var crunch: float = lp * 0.88 * exp(-t * 24.0)
		var snap: float = noise * 0.45 * exp(-t * 68.0)
		buf[i] = _soft_clip((thump + crunch + snap) * 0.76)
	return _wrap_pcm(buf)


func _make_flesh_hit(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.18)
		var thud: float = sin(TAU * (145.0 * exp(-t * 20.0) + 60.0) * t) * 0.65 * exp(-t * 26.0)
		var wet: float = lp * 0.58 * exp(-t * 36.0)
		buf[i] = _soft_clip((thud + wet) * 0.72)
	return _wrap_pcm(buf)


# --- Zombie Telegraph Synthesis ---

func _make_groan(dur: float, base_freq: float, wobble_hz: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = sin(PI * prog) * (0.85 + 0.15 * sin(TAU * 7.2 * t))
		var f: float = base_freq * lerpf(1.06, 0.84, prog) + sin(TAU * wobble_hz * t) * 9.5
		phase += TAU * f / float(SAMPLE_RATE)
		var glottal: float = sin(phase) * 0.52 + sin(phase * 2.0) * 0.24 + sin(phase * 3.0) * 0.12
		var rasp_raw: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, rasp_raw, 0.22)
		var rasp: float = (lp * 0.45 + rasp_raw * 0.12) * (0.65 + 0.35 * sin(phase))
		buf[i] = _soft_clip((glottal + rasp) * env * 0.58)
	return _wrap_pcm(buf)


func _make_runner_shriek(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = clampf(prog * 14.0, 0.0, 1.0) * pow(1.0 - prog, 0.85)
		var sweep: float = lerpf(430.0, 1020.0, clampf(prog * 2.4, 0.0, 1.0)) if prog < 0.42 else lerpf(1020.0, 560.0, (prog - 0.42) / 0.58)
		var f: float = sweep + sin(TAU * 28.0 * t) * 34.0
		phase += TAU * f / float(SAMPLE_RATE)
		var screech: float = sin(phase) * 0.42 + sin(phase * 1.98) * 0.26 + sin(phase * 3.01) * 0.16
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, noise, 0.45)
		lp_lo = lerpf(lp_lo, noise, 0.16)
		var rasp: float = (lp_hi - lp_lo) * 0.72
		buf[i] = _soft_clip((screech + rasp) * env * 0.62)
	return _wrap_pcm(buf)


func _make_brute_roar(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = clampf(prog * 10.0, 0.0, 1.0) * pow(1.0 - prog, 0.65)
		var f: float = lerpf(72.0, 40.0, prog) + sin(TAU * 6.5 * t) * 6.0
		phase += TAU * f / float(SAMPLE_RATE)
		var bellow: float = sin(phase) * 0.65 + sin(phase * 1.5) * 0.34 + sin(phase * 2.0) * 0.28 + sin(phase * 3.0) * 0.14
		var grit: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, grit, 0.18)
		var breath: float = (lp * 0.72 + grit * 0.16) * (0.55 + 0.45 * sin(phase * 0.5))
		buf[i] = _soft_clip((bellow + breath) * env * 0.78)
	_add_slap_echo(buf, 0.11, 0.24, 0.16)
	return _wrap_pcm(buf)


func _make_brute_slam(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_sub: float = 0.0
	var lp_mid: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_sub = lerpf(lp_sub, noise, 0.09)
		lp_mid = lerpf(lp_mid, noise, 0.34)
		var sub_f: float = 92.0 * exp(-t * 6.8) + 25.0
		var sub: float = sin(TAU * sub_f * t) * 0.96 * exp(-t * 6.5)
		var crack: float = noise * 0.72 * exp(-t * 28.0)
		var gravel: float = (lp_sub * 1.05 + lp_mid * 0.50) * exp(-t * 7.2)
		buf[i] = _soft_clip((sub + crack + gravel) * 0.78)
	_add_slap_echo(buf, 0.095, 0.22, 0.16)
	return _wrap_pcm(buf)


func _make_crawler_hiss(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = clampf(prog * 12.0, 0.0, 1.0) * pow(1.0 - prog, 1.15)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, noise, 0.65)
		lp_lo = lerpf(lp_lo, noise, 0.28)
		var sibilant: float = (lp_hi - lp_lo) * (0.78 + 0.22 * sin(TAU * 18.0 * t))
		var wet_rasp: float = sin(TAU * (155.0 + 45.0 * prog) * t) * 0.14
		buf[i] = _soft_clip((sibilant * 1.15 + wet_rasp) * env * 0.76)
	return _wrap_pcm(buf)


# --- World, Hazard, Vehicle & UI Synthesis ---

func _make_explosion(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, w, 0.15)
		lp2 = lerpf(lp2, lp1, 0.22)
		var shock: float = w * 1.10 * exp(-t * 32.0)
		var sub_f: float = 72.0 * exp(-t * 3.8) + 24.0
		var sub: float = sin(TAU * sub_f * t) * 0.86 * exp(-t * 4.2)
		var fireball: float = lp2 * 1.65 * exp(-t * 3.6) * clampf(t * 28.0, 0.0, 1.0)
		var debris: float = (w - lp1) * 0.26 * exp(-t * 5.8) if _rng.randf() < 0.18 else 0.0
		buf[i] = _soft_clip((shock + sub + fireball + debris) * 0.80)
	_add_slap_echo(buf, 0.14, 0.22, 0.14)
	return _wrap_pcm(buf)


func _make_molotov_burn(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var lp_hp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, w, 0.22)
		lp_hp = lerpf(lp_hp, w, 0.45)
		var shatter: float = 0.0
		if t < 0.09:
			shatter = (sin(TAU * 3150.0 * t) * 0.28 + sin(TAU * 4720.0 * t) * 0.20 + (w - lp_hp) * 0.72) * exp(-t * 46.0)
		var ignite: float = lp * 1.12 * clampf(t * 14.0, 0.0, 1.0) * exp(-t * 2.2)
		var crackle: float = 0.0
		if t > 0.06 and _rng.randf() < 0.045:
			crackle = (w - lp_hp) * 0.65 * (1.0 - prog)
		buf[i] = _soft_clip((shatter + ignite + crackle) * 0.78)
	return _wrap_pcm(buf)


func _make_thunder(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var lp_mid: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, w, 0.07)
		lp2 = lerpf(lp2, lp1, 0.16)
		lp_mid = lerpf(lp_mid, w, 0.22)
		var crack: float = lp_mid * 0.75 * exp(-t * 13.0) + w * 0.34 * exp(-t * 32.0)
		var swell: float = clampf(t * 6.0, 0.0, 1.0) * exp(-t * 1.25)
		var sky_roll: float = 0.62 + 0.30 * sin(TAU * 2.9 * t) + 0.20 * sin(TAU * 6.7 * t) + 0.12 * sin(TAU * 11.3 * t)
		var sub_wave: float = sin(TAU * (40.0 - t * 6.0) * t) * 0.25 * swell
		buf[i] = _soft_clip(crack + lp2 * 2.4 * swell * sky_roll + sub_wave)
	return _wrap_pcm(buf)


func _make_horn(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = 0.0
		if t < 0.19:
			env = clampf(t / 0.014, 0.0, 1.0) * clampf((0.19 - t) / 0.022, 0.0, 1.0)
		elif t > 0.26 and t < 0.54:
			var t2: float = t - 0.26
			env = clampf(t2 / 0.014, 0.0, 1.0) * clampf((0.54 - t) / 0.035, 0.0, 1.0)
		var s1: float = sin(TAU * 349.2 * t) + 0.52 * sin(TAU * 698.4 * t) + 0.22 * sin(TAU * 1047.6 * t)
		var s2: float = sin(TAU * 440.0 * t) + 0.45 * sin(TAU * 880.0 * t) + 0.18 * sin(TAU * 1320.0 * t)
		buf[i] = _soft_clip((s1 + s2) * 0.21 * env)
	return _wrap_pcm(buf)


func _make_flare(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, w, lerpf(0.28, 0.56, prog))
		lp_lo = lerpf(lp_lo, w, 0.12)
		var pop: float = (sin(TAU * 480.0 * t) * 0.35 + w * 0.65) * exp(-t * 48.0)
		var fizz: float = (lp_hi - lp_lo) * 0.92 * sin(PI * clampf(prog * 1.1, 0.0, 1.0))
		buf[i] = _soft_clip((pop + fizz) * 0.72)
	return _wrap_pcm(buf)


func _make_pickup_chime(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var zip: float = _rng.randf_range(-1.0, 1.0) * 0.18 * exp(-t * 58.0)
		var n1: float = (sin(TAU * 659.25 * t) * 0.50 + sin(TAU * 1318.5 * t) * 0.18) * exp(-t * 14.0)
		var n2: float = 0.0
		if t >= 0.072:
			var t2: float = t - 0.072
			n2 = (sin(TAU * 987.77 * t2) * 0.54 + sin(TAU * 1975.5 * t2) * 0.16) * exp(-t2 * 11.0)
		buf[i] = _soft_clip((zip + n1 + n2) * 0.50)
	return _wrap_pcm(buf)


func _make_quest_chord(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	# Bright anime E5-G#? No, Em9 uplifting twilight chord: E4 B4 D5 F#5
	var freqs: Array[float] = [329.63, 493.88, 587.33, 739.99]
	var starts: Array[float] = [0.0, 0.07, 0.14, 0.22]
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.0
		for k in range(freqs.size()):
			if t >= starts[k]:
				var tk: float = t - starts[k]
				var env: float = clampf(tk * 45.0, 0.0, 1.0) * exp(-tk * 3.8)
				s += (sin(TAU * freqs[k] * tk) * 0.34 + sin(TAU * freqs[k] * 2.0 * tk) * 0.10) * env
		buf[i] = _soft_clip(s * 0.54)
	return _wrap_pcm(buf)


func _make_hurt(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, w, 0.18)
		var punch: float = sin(TAU * (110.0 * exp(-t * 14.0) + 44.0) * t) * 0.82 * exp(-t * 14.0)
		var gasp: float = lp * 0.62 * exp(-t * 16.0)
		buf[i] = _soft_clip((punch + gasp) * 0.78)
	return _wrap_pcm(buf)


func _make_ui_click(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var tick: float = sin(TAU * 1420.0 * t) * 0.42 + sin(TAU * 2840.0 * t) * 0.14
		buf[i] = _soft_clip(tick * exp(-t * 110.0) * 0.60)
	return _wrap_pcm(buf)


func _make_ui_upgrade(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.0
		if t < 0.05:
			s += (sin(TAU * 1480.0 * t) * 0.35 + _rng.randf_range(-0.35, 0.35)) * exp(-t * 88.0)
		elif t >= 0.075 and t < 0.14:
			var tr: float = t - 0.075
			s += (sin(TAU * 1840.0 * tr) * 0.42 + _rng.randf_range(-0.3, 0.3)) * exp(-tr * 82.0)
		if t >= 0.14:
			var tc: float = t - 0.14
			var env: float = clampf(tc * 50.0, 0.0, 1.0) * exp(-tc * 9.0)
			s += (sin(TAU * 659.25 * tc) * 0.34 + sin(TAU * 987.77 * tc) * 0.28 + sin(TAU * 1318.5 * tc) * 0.18) * env
		buf[i] = _soft_clip(s * 0.72)
	return _wrap_pcm(buf)


# --- Surface Footstep Synthesis ---

func _make_footstep_asphalt(dur: float, heel_freq: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, w, 0.25)
		var heel: float = sin(TAU * (heel_freq * exp(-t * 24.0) + 52.0) * t) * 0.65 * exp(-t * 46.0)
		var scuff: float = lp * 0.48 * exp(-t * 38.0)
		buf[i] = _soft_clip((heel + scuff) * 0.68)
	return _wrap_pcm(buf)


func _make_footstep_gravel(dur: float, grit_density: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp_hi = lerpf(lp_hi, w, 0.48)
		lp_lo = lerpf(lp_lo, w, 0.14)
		var env: float = sin(PI * prog)
		var crunch: float = (lp_hi - lp_lo) * (0.65 + (0.85 if _rng.randf() < grit_density * 0.25 else 0.0))
		var thump: float = sin(TAU * 84.0 * t) * 0.34 * exp(-t * 34.0)
		buf[i] = _soft_clip((crunch * env * 0.80 + thump) * 0.72)
	return _wrap_pcm(buf)


# --- Seamless Sunset Tokyo Ambience, Vehicle & Heartbeat Loops ---

func _make_rain_loop(dur: float) -> AudioStreamWAV:
	var loop_len: int = int(SAMPLE_RATE * dur)
	var fade_len: int = int(SAMPLE_RATE * 0.12)
	var raw := PackedFloat32Array()
	raw.resize(loop_len + fade_len)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var drop_env: float = 0.0
	for i in range(raw.size()):
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, w, 0.18)
		lp2 = lerpf(lp2, lp1, 0.36)
		if i > fade_len and i < loop_len - fade_len and _rng.randf() < 0.0018:
			drop_env = _rng.randf_range(0.18, 0.36)
		drop_env *= 0.94
		var drop: float = lp1 * drop_env
		raw[i] = _soft_clip(lp2 * 0.56 + (lp1 - lp2) * 0.14 + drop)
	return _wrap_pcm(_crossfade_loop(raw, loop_len, fade_len), true)


func _make_sunset_breeze_loop(dur: float) -> AudioStreamWAV:
	var loop_len: int = int(SAMPLE_RATE * dur)
	var fade_len: int = int(SAMPLE_RATE * 0.18)
	var raw := PackedFloat32Array()
	raw.resize(loop_len + fade_len)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(raw.size()):
		var t: float = float(i) / float(SAMPLE_RATE)
		var w: float = _rng.randf_range(-1.0, 1.0)
		var sway: float = 0.5 + 0.5 * sin(TAU * (1.0 / dur) * t)
		# Warm airy rooftop breeze brushing sakura leaves (no bleak horror bass rumble!)
		lp_hi = lerpf(lp_hi, w, lerpf(0.08, 0.15, sway))
		lp_lo = lerpf(lp_lo, w, 0.018)
		var breeze: float = (lp_hi - lp_lo) * (0.62 + 0.38 * sway)
		raw[i] = _soft_clip(breeze * 0.58)
	return _wrap_pcm(_crossfade_loop(raw, loop_len, fade_len), true)


func _make_cicada_loop(dur: float) -> AudioStreamWAV:
	# Tasteful Japanese evening cicada shimmer ("higurashi" kana-kana rhythmic twilight choir)
	var loop_len: int = int(SAMPLE_RATE * dur)
	var fade_len: int = int(SAMPLE_RATE * 0.15)
	var raw := PackedFloat32Array()
	raw.resize(loop_len + fade_len)
	var lp_hi: float = 0.0
	var lp_lo: float = 0.0
	for i in range(raw.size()):
		var t: float = float(i) / float(SAMPLE_RATE)
		var w: float = _rng.randf_range(-1.0, 1.0)
		# Two overlapping gentle rhythmic calls inside the 3.0s loop
		var call_a: float = clampf(sin(PI * clampf((t - 0.15) / 1.15, 0.0, 1.0)), 0.0, 1.0) if (t > 0.15 and t < 1.30) else 0.0
		var call_b: float = clampf(sin(PI * clampf((t - 1.55) / 1.15, 0.0, 1.0)), 0.0, 1.0) if (t > 1.55 and t < 2.70) else 0.0
		var pulse_a: float = pow(0.5 + 0.5 * sin(TAU * 9.5 * t), 2.2) * call_a
		var pulse_b: float = pow(0.5 + 0.5 * sin(TAU * 11.0 * t + 0.8), 2.4) * call_b * 0.65
		var env: float = clampf(pulse_a + pulse_b, 0.0, 1.0)
		# Soft crystalline insect harmonic (3.6kHz / 4.3kHz) + light airy buzz
		var tone: float = sin(TAU * 3620.0 * t) * 0.42 + sin(TAU * 4280.0 * t) * 0.24
		lp_hi = lerpf(lp_hi, w, 0.68)
		lp_lo = lerpf(lp_lo, w, 0.42)
		var buzz: float = (lp_hi - lp_lo) * 0.34
		# Distant soft wash bed
		var wash: float = sin(TAU * 3950.0 * t) * 0.05 * (0.65 + 0.35 * sin(TAU * (1.0 / dur) * t))
		raw[i] = _soft_clip((tone + buzz) * env * 0.24 + wash)
	return _wrap_pcm(_crossfade_loop(raw, loop_len, fade_len), true)


func _make_distant_siren(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var env: float = sin(PI * prog) * sin(PI * prog)
		var freq: float = lerpf(560.0, 810.0, 0.5 + 0.5 * sin(TAU * 0.72 * t - PI * 0.5))
		phase += TAU * freq / float(SAMPLE_RATE)
		var raw_siren: float = sin(phase) * 0.55 + sin(phase * 2.0) * 0.14
		lp = lerpf(lp, raw_siren, 0.16)
		buf[i] = _soft_clip(lp * env * 0.52)
	_add_slap_echo(buf, 0.28, 0.34, 0.12)
	_add_slap_echo(buf, 0.58, 0.18, 0.10)
	return _wrap_pcm(buf)


func _make_engine_loop(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var chug: float = sin(TAU * 42.0 * t) * 0.45 + sin(TAU * 84.0 * t) * 0.24 + sin(TAU * 126.0 * t) * 0.10
		var mod: float = 0.74 + 0.26 * sin(TAU * 14.0 * t)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.18)
		buf[i] = _soft_clip((chug * mod + lp * 0.20) * 0.44)
	return _wrap_pcm(buf, true)


func _make_heartbeat_loop(dur: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var d1: float = (t - 0.12) * 26.0
		var d2: float = (t - 0.31) * 30.0
		var b1: float = exp(-d1 * d1) * sin(TAU * 56.0 * t)
		var b2: float = exp(-d2 * d2) * sin(TAU * 48.0 * t) * 0.72
		buf[i] = _soft_clip((b1 + b2) * 0.85)
	return _wrap_pcm(buf, true)


# --- Beat-Locked 135 BPM Dual-Mood Anime Soundtrack (Em9 -> Cmaj7 -> Gmaj7 -> Dadd9) ---

func _make_sunset_arp_loop() -> AudioStreamWAV:
	# 2 bars at 135 BPM (78400 samples = 32/9s EXACT); 16 eighth-notes (4 per chord)
	var n: int = ANIME_LOOP_SAMPLES
	var buf := PackedFloat32Array()
	buf.resize(n)
	# Exact integer cycles over T = 32/9s: freq = m * 9 / 32
	var step_m: Array[int] = [
		# Em9 (E3 B3 F#4 G4)
		586, 878, 1316, 1394,
		# Cmaj7 (C4 G4 B4 E4)
		930, 1394, 1756, 1172,
		# Gmaj7 (G3 D4 F#4 B4)
		697, 1044, 1316, 1756,
		# Dadd9 (D3 A3 E4 F#4)
		522, 782, 1172, 1316
	]
	var pad_roots_m: Array[int] = [293, 232, 348, 261] # E2 C2 G2 D2
	var pad_fifths_m: Array[int] = [439, 348, 522, 391] # B2 G2 D3 A2
	var step_len: float = ANIME_LOOP_DUR / 16.0
	var chord_len: float = ANIME_LOOP_DUR / 4.0
	var d_phase_unit: float = TAU / ANIME_LOOP_DUR
	var sr_f: float = float(SAMPLE_RATE)
	var arp_phase: float = 0.0
	var prev_step: int = -1
	for i in range(n):
		var t: float = float(i) / sr_f
		var step: int = clampi(int(t / step_len), 0, 15)
		var chord: int = clampi(int(t / chord_len), 0, 3)
		var lt: float = t - float(step) * step_len
		var ct: float = t - float(chord) * chord_len
		if step != prev_step:
			prev_step = step
			arp_phase = 0.0
		var f_arp: float = float(step_m[step]) / ANIME_LOOP_DUR
		arp_phase += TAU * f_arp / sr_f
		# Warm nostalgic anime synth-bell pluck (subtle chorus harmonic)
		var pluck_env: float = clampf(lt * 85.0, 0.0, 1.0) * exp(-lt * 6.8)
		var bell: float = (sin(arp_phase) * 0.52 + sin(arp_phase * 2.0) * 0.14 * exp(-lt * 10.0) + sin(arp_phase * 3.0) * 0.05) * pluck_env
		# Soft warm chord bed with gentle attack/release across each half-bar
		var pad_env: float = sin(PI * clampf(ct / chord_len, 0.0, 1.0)) * 0.45 + 0.55
		var pr: float = d_phase_unit * float(pad_roots_m[chord]) * t
		var pf: float = d_phase_unit * float(pad_fifths_m[chord]) * t
		var pad: float = (sin(pr) * 0.30 + sin(pf) * 0.20 + sin(pr * 2.0) * 0.08) * pad_env
		buf[i] = _soft_clip((bell * 0.55 + pad * 0.48) * 0.72)
	_add_slap_echo(buf, step_len * 1.5, 0.26, 0.28)
	for i in range(60):
		buf[i] *= float(i) / 60.0
	for i in range(220):
		buf[n - 1 - i] *= float(i) / 220.0
	return _wrap_pcm(buf, true)


func _make_anime_rock_bass_loop() -> AudioStreamWAV:
	# Driving 135 BPM J-rock / anime action synth bassline locked to the same Em->C->G->D progression
	var n: int = ANIME_LOOP_SAMPLES
	var buf := PackedFloat32Array()
	buf.resize(n)
	var step_m: Array[int] = [
		# Em pumping octave bounce
		146, 146, 293, 146,
		# C pumping
		116, 116, 232, 116,
		# G pumping
		174, 174, 348, 174,
		# D pumping turnaround
		131, 131, 261, 293
	]
	var step_len: float = ANIME_LOOP_DUR / 16.0
	var sr_f: float = float(SAMPLE_RATE)
	var phase: float = 0.0
	var lp: float = 0.0
	var prev_step: int = -1
	for i in range(n):
		var t: float = float(i) / sr_f
		var step: int = clampi(int(t / step_len), 0, 15)
		var lt: float = t - float(step) * step_len
		if step != prev_step:
			prev_step = step
			phase = 0.0
		var f_bass: float = float(step_m[step]) / ANIME_LOOP_DUR
		phase += TAU * f_bass / sr_f
		var env: float = clampf(lt * 110.0, 0.0, 1.0) * exp(-lt * 8.2)
		# Gritty anime synth-rock saw-blend (fundamental + 2nd + 3rd + faint 4th harmonic)
		var raw_b: float = (
			sin(phase) * 0.62 +
			sin(phase * 2.0) * 0.34 +
			sin(phase * 3.0) * 0.18 +
			sin(phase * 4.0) * 0.08
		) * env
		lp = lerpf(lp, raw_b, lerpf(0.42, 0.18, clampf(lt / step_len, 0.0, 1.0)))
		var accent: float = 1.0 if (step % 4 == 0 or step % 4 == 2) else 0.72
		var tail_env: float = clampf(float(n - 1 - i) / 220.0, 0.0, 1.0)
		buf[i] = _soft_clip(lp * accent * 0.88) * tail_env
	return _wrap_pcm(buf, true)


func _make_anime_drum_pulse_loop() -> AudioStreamWAV:
	# Tight 135 BPM anime battle percussion (kick on 1/3 + syncopated pickup, snappy snare 2/4, driving hats)
	var n: int = ANIME_LOOP_SAMPLES
	var buf := PackedFloat32Array()
	buf.resize(n)
	var step_len: float = ANIME_LOOP_DUR / 16.0
	var sr_f: float = float(SAMPLE_RATE)
	var lp_hat: float = 0.0
	var lp_snare: float = 0.0
	for i in range(n):
		var t: float = float(i) / sr_f
		var step: int = clampi(int(t / step_len), 0, 15)
		var lt: float = t - float(step) * step_len
		var w: float = _rng.randf_range(-1.0, 1.0)
		lp_hat = lerpf(lp_hat, w, 0.56)
		lp_snare = lerpf(lp_snare, w, 0.28)
		var s: float = 0.0
		# Kick on steps 0, 4, 8, 11, 12 (classic J-rock anime OP bounce!)
		if step == 0 or step == 4 or step == 8 or step == 11 or step == 12:
			var kf: float = 128.0 * exp(-lt * 26.0) + 46.0
			s += sin(TAU * kf * lt) * 0.76 * exp(-lt * 16.5)
			s += w * 0.20 * exp(-lt * 95.0)
		# Snappy anime rock snare/clap on beats 2 & 4 of both bars (2, 6, 10, 14) + fill on 15
		if step == 2 or step == 6 or step == 10 or step == 14:
			s += (lp_snare * 0.72 + (w - lp_snare) * 0.45) * exp(-lt * 22.0)
			s += sin(TAU * 192.0 * lt) * 0.34 * exp(-lt * 32.0)
		elif step == 15:
			s += (lp_snare * 0.42 + (w - lp_snare) * 0.26) * exp(-lt * 28.0)
		# Driving metallic hi-hat on every eighth note (louder on offbeats!)
		var hat_amp: float = 0.32 if (step % 2 == 1) else 0.16
		s += (w - lp_hat) * hat_amp * exp(-lt * 52.0)
		var edge_env: float = clampf(float(i) / 44.0, 0.0, 1.0) * clampf(float(n - 1 - i) / 260.0, 0.0, 1.0)
		buf[i] = _soft_clip(s * 0.72) * edge_env
	return _wrap_pcm(buf, true)
