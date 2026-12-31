extends CanvasLayer
## Voice Dialogue & Radio Transmission System for Dead Grid.
## Plays radio-processed pre-rendered WAV voice clips (with graceful Godot DisplayServer TTS
## and procedural walkie-talkie squelch fallback), displays a non-blocking bottom-center
## speaker & subtitle card, and auto-wires to GameState signals without editing other scripts.

signal dialogue_started(speaker_id: String, line: String, line_id: String)
signal dialogue_finished(line_id: String)

const VOICE_DIR := "res://assets/audio/voice/"

const SPEAKERS := {
	"survivor": {
		"name": "SURVIVOR",
		"tag": "LIVE",
		"mono": "SV",
		"color": Color(1.0, 0.36, 0.42),
		"radio": false,
		"tts_pitch": 0.95,
		"tts_rate": 1.04,
		"prefer_female": false
	},
	"watchtower": {
		"name": "WATCHTOWER",
		"tag": "CH-04",
		"mono": "WT",
		"color": Color(0.32, 0.90, 1.0),
		"radio": true,
		"tts_pitch": 0.92,
		"tts_rate": 1.00,
		"prefer_female": false
	},
	"elena": {
		"name": "DR. ELENA",
		"tag": "MED-1",
		"mono": "DE",
		"color": Color(1.0, 0.46, 0.68),
		"radio": true,
		"tts_pitch": 1.18,
		"tts_rate": 1.02,
		"prefer_female": true
	},
	"vance": {
		"name": "SGT. VANCE",
		"tag": "TAC-9",
		"mono": "VC",
		"color": Color(0.46, 0.68, 1.0),
		"radio": true,
		"tts_pitch": 0.78,
		"tts_rate": 0.94,
		"prefer_female": false
	},
	"evac": {
		"name": "EVAC PILOT",
		"tag": "AIR-7",
		"mono": "EV",
		"color": Color(0.40, 0.98, 0.66),
		"radio": true,
		"tts_pitch": 1.05,
		"tts_rate": 1.08,
		"prefer_female": false
	}
}

const STORY_SEQUENCES := {
	"fuel_valve": [
		{"speaker": "watchtower", "id": "q_fuel_1", "priority": 3, "line": "Watchtower to survivor. Grid's dark. Grab the fuel valve behind Fuel & Go."},
		{"speaker": "survivor", "id": "q_fuel_2", "priority": 3, "line": "Copy, Watchtower. One valve, then I'm rolling north."}
	],
	"antiviral_case": [
		{"speaker": "watchtower", "id": "q_hosp_1", "priority": 3, "line": "Good work. Dr. Elena is broadcasting from Mercy Hospital, straight north."},
		{"speaker": "elena", "id": "q_hosp_2", "priority": 3, "line": "If anyone hears this, the antiviral case is inside triage. Move fast — they swarm the lot!"},
		{"speaker": "survivor", "id": "q_hosp_3", "priority": 3, "line": "Hang tight, Doc. I'm coming for that case."}
	],
	"police_keycard": [
		{"speaker": "vance", "id": "q_pol_1", "priority": 3, "line": "Sergeant Vance here. East Police HQ still has the armory keycard behind the barricades."},
		{"speaker": "vance", "id": "q_pol_2", "priority": 3, "line": "Watch the Riot units. Aim above the shield, or flank and drop them."},
		{"speaker": "survivor", "id": "q_pol_3", "priority": 3, "line": "Copy that, Sarge. Going loud."}
	],
	"overpass_c4": [
		{"speaker": "watchtower", "id": "q_over_1", "priority": 3, "line": "Route north is blocked. Head southwest to the Broken Overpass for the C4 charge."},
		{"speaker": "survivor", "id": "q_over_2", "priority": 3, "line": "On my way. Hope the bridge is still standing."}
	],
	"radio_transponder": [
		{"speaker": "watchtower", "id": "q_rad_1", "priority": 3, "line": "Last relay piece! Push northeast to the Radio Tower and claim the transponder."},
		{"speaker": "evac", "id": "q_rad_2", "priority": 3, "line": "Air-7 standing by on high altitude. Light that transponder and we'll lock your vector."},
		{"speaker": "survivor", "id": "q_rad_3", "priority": 3, "line": "Lock it in, Air-7. I'm tired of this city."}
	],
	"extraction_beacon": [
		{"speaker": "evac", "id": "q_ext_1", "priority": 3, "line": "Signal lock confirmed! Get to the far-north helipad and pop the extraction beacon!"},
		{"speaker": "elena", "id": "q_ext_2", "priority": 3, "line": "You're carrying humanity's last chance. Don't stop now!"},
		{"speaker": "watchtower", "id": "q_ext_3", "priority": 3, "line": "Brutes are converging on the pad. Clear a lane and punch out!"}
	]
}

const VICTORY_SEQUENCE := [
	{"speaker": "evac", "id": "win_1", "priority": 4, "line": "Beacon's lit — I see your flares! Rotor wash hot, coming in for extraction!"},
	{"speaker": "watchtower", "id": "win_2", "priority": 4, "line": "Against all odds, survivor. You actually made it out of Dead Grid."},
	{"speaker": "survivor", "id": "win_3", "priority": 4, "line": "Tell them to bring more ammo. This ride's just getting started."}
]

const HEADSHOT_LINES := [
	{"id": "combat_hs_1", "line": "Clean headshot."},
	{"id": "combat_hs_2", "line": "Right through the visor."},
	{"id": "combat_hs_3", "line": "Lights out."}
]

const KILL_LINES := [
	{"id": "combat_kill_1", "line": "Stay down!"},
	{"id": "combat_kill_2", "line": "One less shambler."}
]

const WEAPON_LINES := {
	"revolver": {"id": "wpn_revolver", "line": ".44 Magnum. Make every shot count."},
	"sniper": {"id": "wpn_sniper", "line": "Marksman locked. Picking them off from downtown."},
	"shotgun": {"id": "wpn_shotgun", "line": "Pump loaded. Time to clear the porch."},
	"smg": {"id": "wpn_smg", "line": "MP5 online. Light and fast."}
}

const MAX_QUEUE := 10
const MIN_GAP_SECONDS := 0.28


class WaveformView:
	extends Control
	var bar_color: Color = Color(0.22, 0.89, 1.0)
	var is_active: bool = false
	var is_radio: bool = true
	var _phase: float = 0.0

	func _process(delta: float) -> void:
		if is_active:
			_phase += delta * 14.0
			queue_redraw()

	func _draw() -> void:
		var count: int = 7
		var bw: float = 3.0
		var gap: float = 2.5
		var total_w: float = float(count) * bw + float(count - 1) * gap
		var x0: float = (size.x - total_w) * 0.5
		var mid_y: float = size.y * 0.5
		for i in range(count):
			var fi: float = float(i)
			var env: float = 1.0 - absf(fi - 3.0) * 0.16
			var amp: float
			if is_active:
				var w1: float = 0.5 + 0.5 * sin(_phase + fi * 1.15)
				var w2: float = 0.5 + 0.5 * sin(_phase * 1.73 - fi * 0.82)
				amp = maxf(0.18, (w1 * 0.65 + w2 * 0.35) * env)
			else:
				amp = 0.15
			var bh: float = maxf(3.0, size.y * 0.88 * amp)
			var col := Color(bar_color.r, bar_color.g, bar_color.b, 0.92 if is_active else 0.35)
			if is_radio and is_active and i % 2 == 1:
				col = col.lightened(0.18)
			draw_rect(Rect2(x0 + fi * (bw + gap), mid_y - bh * 0.5, bw, bh), col)


# Audio backends
var _voice_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer
var _voice_bus: String = "Master"
var _voice_volume: float = 1.0
var _squelch_open_wav: AudioStreamWAV
var _squelch_close_wav: AudioStreamWAV
var _stream_cache: Dictionary = {}
var _tts_available: bool = false
var _tts_voices_male: Array[String] = []
var _tts_voices_female: Array[String] = []

# Playback state
var _queue: Array[Dictionary] = []
var _is_playing: bool = false
var _active_entry: Dictionary = {}
var _active_timer: float = 0.0
var _active_duration: float = 0.0
var _gap_timer: float = 0.0
var _dialogue_count: int = 0
var _active_backend: String = "none" # "wav", "tts", "subtitle_only"

# Cooldowns & deduplication
var _cooldowns: Dictionary = {}
var _played_quest_ids: Dictionary = {}
var _deferred_quest_seq: Array[Dictionary] = []
var _was_in_title: bool = false
var _time_seeded: bool = false
var _last_is_night: bool = false
var _weapon_seeded: bool = false
var _last_weapon: String = ""
var _hs_streak: int = 0
var _kill_since_quip: int = 0
var _has_won_played: bool = false

# UI nodes
var _root: Control
var _card: PanelContainer
var _accent_bar: ColorRect
var _badge_panel: PanelContainer
var _badge_lbl: Label
var _speaker_lbl: Label
var _tag_lbl: Label
var _waveform: WaveformView
var _subtitle_lbl: Label
var _skip_btn: Button
var _card_tween: Tween
var _safe_bottom: float = 16.0
var _card_rest_top: float = 12.0
var _card_height: float = 52.0


func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_audio()
	_init_tts()
	_build_ui()
	_connect_game_state()
	_sync_voice_volume_from_state()
	_was_in_title = _is_hud_in_title()


func _exit_tree() -> void:
	if is_instance_valid(_voice_player):
		_voice_player.stop()
		_voice_player.stream = null
	if is_instance_valid(_sfx_player):
		_sfx_player.stop()
		_sfx_player.stream = null
	_stream_cache.clear()
	_squelch_open_wav = null
	_squelch_close_wav = null
	if _tts_available and DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()


func _process(delta: float) -> void:
	var in_title: bool = _is_hud_in_title()
	if _was_in_title and not in_title and not _deferred_quest_seq.is_empty():
		var pending: Array[Dictionary] = _deferred_quest_seq.duplicate()
		_deferred_quest_seq.clear()
		queue_sequence(pending)
	_was_in_title = in_title

	var suppressed: bool = _is_card_suppressed()
	if suppressed:
		if is_instance_valid(_card) and _card.visible:
			_card.visible = false
		if is_instance_valid(_waveform):
			_waveform.is_active = false
	elif _is_playing and is_instance_valid(_card) and not _card.visible:
		_card.visible = true
		_card.modulate.a = 1.0
		_card.offset_top = _card_rest_top
		_card.offset_bottom = _card_rest_top + _card_height
		if is_instance_valid(_waveform):
			_waveform.is_active = true
			_waveform.queue_redraw()

	if get_tree().paused:
		return

	# Tick cooldowns
	var expired: Array[String] = []
	for key_v in _cooldowns.keys():
		var key: String = str(key_v)
		var left: float = float(_cooldowns[key]) - delta
		if left <= 0.0:
			expired.append(key)
		else:
			_cooldowns[key] = left
	for k in expired:
		_cooldowns.erase(k)

	# Keep safe area synced if screen resizes
	if _gap_timer > 0.0:
		_gap_timer = maxf(0.0, _gap_timer - delta)
		if _gap_timer <= 0.0 and not _is_playing and not _queue.is_empty():
			_play_next()
		return

	if _is_playing:
		_active_timer += delta
		var audio_still_going: bool = false
		if _active_backend == "wav" and is_instance_valid(_voice_player):
			audio_still_going = _voice_player.playing
		elif _active_backend == "tts" and _tts_available:
			audio_still_going = DisplayServer.tts_is_speaking()

		# Finish once minimum reading time AND audio clip have completed (or hard safety cap)
		var min_done: bool = _active_timer >= _active_duration
		var safety_done: bool = _active_timer >= _active_duration + 3.5
		if (min_done and not audio_still_going) or safety_done:
			_finish_active()
	elif not _queue.is_empty():
		_play_next()


# --- Public API ---

func play_dialogue(speaker_id: String, line: String, line_id: String = "", priority: int = 1) -> void:
	var clean_line: String = line.strip_edges()
	if clean_line.is_empty():
		return
	var sid: String = speaker_id if SPEAKERS.has(speaker_id) else "watchtower"
	var entry: Dictionary = {
		"speaker": sid,
		"line": clean_line,
		"id": line_id,
		"priority": priority
	}

	# Higher-priority dramatic lines interrupt lower-priority chatter cleanly
	if _is_playing:
		var cur_prio: int = int(_active_entry.get("priority", 1))
		if priority >= 3 and cur_prio < priority:
			_interrupt_for(entry)
			return
		# Drop duplicate if already speaking or queued
		if not line_id.is_empty() and str(_active_entry.get("id", "")) == line_id:
			return
		for q in _queue:
			if not line_id.is_empty() and str(q.get("id", "")) == line_id:
				return
		# Ignore low-priority ambient bark if higher-priority queue is already full
		if _queue.size() >= MAX_QUEUE:
			if priority <= 1:
				return
			_queue.pop_back()
		_insert_sorted(entry)
	else:
		_queue.append(entry)
		if _gap_timer <= 0.0:
			_play_next()


func queue_sequence(lines: Array[Dictionary]) -> void:
	if lines.is_empty():
		return
	var top_prio: int = 1
	for item in lines:
		top_prio = maxi(top_prio, int(item.get("priority", 2)))

	if _is_playing and top_prio >= 3 and int(_active_entry.get("priority", 1)) < top_prio:
		var prev_id: String = str(_active_entry.get("id", ""))
		_stop_audio_only()
		_is_playing = false
		_active_entry = {}
		dialogue_finished.emit(prev_id)
		# Clear stale low-priority chatter before cinematic sequence
		var keep: Array[Dictionary] = []
		for q in _queue:
			if int(q.get("priority", 1)) >= top_prio:
				keep.append(q)
		_queue = keep

	for item in lines:
		var sid: String = str(item.get("speaker", "watchtower"))
		if not SPEAKERS.has(sid):
			sid = "watchtower"
		var text: String = str(item.get("line", "")).strip_edges()
		if text.is_empty():
			continue
		var entry: Dictionary = {
			"speaker": sid,
			"line": text,
			"id": str(item.get("id", "")),
			"priority": int(item.get("priority", 2))
		}
		if _queue.size() >= MAX_QUEUE:
			_queue.pop_back()
		_queue.append(entry)

	if not _is_playing and _gap_timer <= 0.0 and not _queue.is_empty():
		_play_next()


func stop_all() -> void:
	var was_playing: bool = _is_playing
	var prev_id: String = str(_active_entry.get("id", ""))
	_queue.clear()
	_stop_audio_only()
	_is_playing = false
	_gap_timer = 0.0
	_active_entry = {}
	_active_timer = 0.0
	_active_duration = 0.0
	_active_backend = "none"
	_hide_card(true)
	if was_playing:
		dialogue_finished.emit(prev_id)


func skip_current() -> void:
	if not _is_playing:
		return
	_stop_audio_only()
	_finish_active()


func get_dialogue_count() -> int:
	return _dialogue_count


func get_active_subtitle() -> String:
	if not _is_playing:
		return ""
	return str(_active_entry.get("line", ""))


func get_active_speaker() -> String:
	if not _is_playing:
		return ""
	return str(_active_entry.get("speaker", ""))


func is_playing() -> bool:
	return _is_playing


func has_voice_clip(line_id: String) -> bool:
	if line_id.is_empty():
		return false
	return ResourceLoader.exists("%s%s.wav" % [VOICE_DIR, line_id])


func get_voice_bus() -> String:
	return _voice_bus


func set_voice_volume(v: float) -> void:
	_voice_volume = clampf(v, 0.0, 1.0)
	_apply_voice_bus_volume(_voice_volume)


# --- Internal Queue & Playback ---

func _insert_sorted(entry: Dictionary) -> void:
	var prio: int = int(entry.get("priority", 1))
	for i in range(_queue.size()):
		if prio > int(_queue[i].get("priority", 1)):
			_queue.insert(i, entry)
			return
	_queue.append(entry)


func _interrupt_for(entry: Dictionary) -> void:
	var was_playing: bool = _is_playing
	var prev_id: String = str(_active_entry.get("id", ""))
	_stop_audio_only()
	_is_playing = false
	_active_entry = {}
	if was_playing:
		dialogue_finished.emit(prev_id)
	_insert_sorted(entry)
	_play_next()


func _play_next() -> void:
	if _queue.is_empty():
		return
	var entry: Dictionary = _queue.pop_front()
	_active_entry = entry
	_is_playing = true
	_active_timer = 0.0
	_dialogue_count += 1

	var sid: String = str(entry.get("speaker", "watchtower"))
	var cfg: Dictionary = SPEAKERS.get(sid, SPEAKERS["watchtower"])
	var line: String = str(entry.get("line", ""))
	var line_id: String = str(entry.get("id", ""))
	var is_radio: bool = bool(cfg.get("radio", true))

	# Estimate crisp reading duration (1.9s .. 5.2s)
	_active_duration = clampf(1.35 + float(line.length()) * 0.044, 2.0, 5.4)
	_active_backend = "subtitle_only"

	var audio_on: bool = true
	if _has_autoload_game_state():
		audio_on = bool(GameState.audio_enabled)

	if audio_on:
		var stream: AudioStream = _get_voice_stream(line_id)
		if stream != null:
			_voice_player.stream = stream
			_voice_player.volume_db = -1.5 if is_radio else -0.5
			_voice_player.play()
			_active_backend = "wav"
			var slen: float = stream.get_length()
			if slen > 0.25:
				_active_duration = clampf(slen + 0.35, 1.9, 8.0)
		elif _tts_available:
			if is_radio and _squelch_open_wav != null:
				_sfx_player.stream = _squelch_open_wav
				_sfx_player.volume_db = -9.0
				_sfx_player.play()
			var vid: String = _pick_tts_voice(bool(cfg.get("prefer_female", false)))
			var pitch: float = float(cfg.get("tts_pitch", 1.0))
			var rate: float = float(cfg.get("tts_rate", 1.0))
			DisplayServer.tts_speak(line, vid, 85, pitch, rate, 0, true)
			_active_backend = "tts"
		elif is_radio and _squelch_open_wav != null:
			_sfx_player.stream = _squelch_open_wav
			_sfx_player.volume_db = -10.0
			_sfx_player.play()

	_show_card(cfg, line)
	dialogue_started.emit(sid, line, line_id)


func _finish_active() -> void:
	var finished_id: String = str(_active_entry.get("id", ""))
	var sid: String = str(_active_entry.get("speaker", "watchtower"))
	var cfg: Dictionary = SPEAKERS.get(sid, SPEAKERS["watchtower"])
	if _active_backend == "tts" and bool(cfg.get("radio", true)):
		if _has_autoload_game_state() and bool(GameState.audio_enabled) and _squelch_close_wav != null:
			_sfx_player.stream = _squelch_close_wav
			_sfx_player.volume_db = -10.5
			_sfx_player.play()

	_is_playing = false
	_active_entry = {}
	_active_backend = "none"
	dialogue_finished.emit(finished_id)

	if _queue.is_empty():
		_hide_card(false)
	else:
		_waveform.is_active = false
		_gap_timer = MIN_GAP_SECONDS


func _stop_audio_only() -> void:
	if is_instance_valid(_voice_player) and _voice_player.playing:
		_voice_player.stop()
	if is_instance_valid(_sfx_player) and _sfx_player.playing:
		_sfx_player.stop()
	if _tts_available and DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()


# --- Audio & TTS Initialization ---

func _ensure_voice_bus() -> String:
	var idx: int = AudioServer.get_bus_index("Voice")
	if idx == -1 and AudioServer.get_bus_count() > 0:
		AudioServer.add_bus()
		idx = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(idx, "Voice")
		AudioServer.set_bus_send(idx, "Master")
	if idx >= 0:
		return "Voice"
	return "Master"


func _apply_voice_bus_volume(vol: float) -> void:
	var clamped: float = clampf(vol, 0.0, 1.0)
	var bus_name: String = _ensure_voice_bus()
	_voice_bus = bus_name
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx >= 0 and bus_name == "Voice":
		AudioServer.set_bus_mute(idx, clamped <= 0.001)
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, clamped)))
	if is_instance_valid(_voice_player):
		_voice_player.bus = _voice_bus
	if is_instance_valid(_sfx_player):
		_sfx_player.bus = _voice_bus


func _sync_voice_volume_from_state() -> void:
	if not _has_autoload_game_state():
		return
	var vol: float = 1.0
	if "voice_vol" in GameState:
		vol = float(GameState.voice_vol)
	_voice_volume = clampf(vol, 0.0, 1.0)
	_apply_voice_bus_volume(_voice_volume)


func _init_audio() -> void:
	_voice_bus = _ensure_voice_bus()

	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "VoiceStreamPlayer"
	_voice_player.bus = _voice_bus
	add_child(_voice_player)

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "RadioSquelchPlayer"
	_sfx_player.bus = _voice_bus
	add_child(_sfx_player)

	_squelch_open_wav = _build_squelch_wav(true)
	_squelch_close_wav = _build_squelch_wav(false)


func _init_tts() -> void:
	_tts_available = false
	if DisplayServer.get_name() == "headless":
		return
	# Avoid Godot Linux 'synth is null' log spam when speech-dispatcher is absent
	if OS.get_name() == "Linux" and not FileAccess.file_exists("/usr/bin/speech-dispatcher"):
		return
	var voices: Array[Dictionary] = DisplayServer.tts_get_voices()
	if voices.is_empty():
		return
	_tts_available = true
	for v in voices:
		var vid: String = str(v.get("id", ""))
		var lang: String = str(v.get("language", "")).to_lower()
		if not lang.is_empty() and not lang.begins_with("en"):
			continue
		var vname: String = str(v.get("name", "")).to_lower()
		if "female" in vname or "woman" in vname or "samantha" in vname or "zira" in vname or "slt" in vname:
			_tts_voices_female.append(vid)
		else:
			_tts_voices_male.append(vid)
	if _tts_voices_male.is_empty() and _tts_voices_female.is_empty():
		_tts_voices_male.append(str(voices[0].get("id", "")))


func _pick_tts_voice(prefer_female: bool) -> String:
	if prefer_female and not _tts_voices_female.is_empty():
		return _tts_voices_female[0]
	if not _tts_voices_male.is_empty():
		return _tts_voices_male[0]
	if not _tts_voices_female.is_empty():
		return _tts_voices_female[0]
	return ""


func _get_voice_stream(line_id: String) -> AudioStream:
	if line_id.is_empty():
		return null
	if _stream_cache.has(line_id):
		return _stream_cache[line_id] as AudioStream
	var path: String = "%s%s.wav" % [VOICE_DIR, line_id]
	if not ResourceLoader.exists(path):
		return null
	var loaded: Resource = load(path)
	if loaded is AudioStream:
		_stream_cache[line_id] = loaded
		return loaded as AudioStream
	return null


func _build_squelch_wav(is_open: bool) -> AudioStreamWAV:
	var sr: int = 16000
	var dur: float = 0.058 if is_open else 0.05
	var n: int = int(float(sr) * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4041 if is_open else 4042
	for i in range(n):
		var t: float = float(i) / float(sr)
		var prog: float = float(i) / float(n)
		var env: float = sin(PI * prog) if is_open else maxf(0.0, 1.0 - prog)
		var freq: float = (1040.0 + 420.0 * prog) if is_open else (980.0 - 340.0 * prog)
		var chirp: float = sin(TAU * freq * t) * 0.34 * env
		var hiss: float = rng.randf_range(-1.0, 1.0) * 0.28 * (maxf(0.0, 1.0 - prog * 1.8) if is_open else sin(PI * prog))
		var sample_f: float = clampf(chirp + hiss, -1.0, 1.0)
		var sample_i: int = int(round(sample_f * 26000.0))
		data[i * 2] = sample_i & 0xFF
		data[i * 2 + 1] = (sample_i >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.data = data
	return wav


# --- GameState Auto-Wiring ---

func _has_autoload_game_state() -> bool:
	return is_instance_valid(GameState)


func _connect_game_state() -> void:
	if not _has_autoload_game_state():
		return
	if GameState.has_signal("quest_updated"):
		GameState.quest_updated.connect(_on_quest_updated)
	if GameState.has_signal("time_changed"):
		GameState.time_changed.connect(_on_time_changed)
	if GameState.has_signal("player_died"):
		GameState.player_died.connect(_on_player_died)
	if GameState.has_signal("game_won"):
		GameState.game_won.connect(_on_game_won)
	if GameState.has_signal("hit_confirmed"):
		GameState.hit_confirmed.connect(_on_hit_confirmed)
	if GameState.has_signal("weapon_changed"):
		GameState.weapon_changed.connect(_on_weapon_changed)
	if GameState.has_signal("stats_changed"):
		GameState.stats_changed.connect(_on_stats_changed)
	if GameState.has_signal("notification_pushed"):
		GameState.notification_pushed.connect(_on_notification_pushed)
	if GameState.has_signal("settings_changed"):
		GameState.settings_changed.connect(_sync_voice_volume_from_state)


func _is_hud_in_title() -> bool:
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("is_in_title"):
		return bool(hud.call("is_in_title"))
	return false


func _is_card_suppressed() -> bool:
	if get_tree().paused:
		return true
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null:
		if hud.has_method("is_in_title") and bool(hud.call("is_in_title")):
			return true
		if hud.has_method("is_modal_open") and bool(hud.call("is_modal_open")):
			return true
	return false


func _can_trigger(key: String, cooldown_s: float) -> bool:
	if _cooldowns.has(key):
		return false
	_cooldowns[key] = cooldown_s
	return true


func _on_quest_updated(quest: Dictionary) -> void:
	var qid: String = str(quest.get("id", ""))
	if qid.is_empty() or qid == "done" or _played_quest_ids.has(qid):
		return
	if STORY_SEQUENCES.has(qid):
		_played_quest_ids[qid] = true
		var seq: Array[Dictionary] = []
		var raw: Array = STORY_SEQUENCES[qid]
		for entry_v in raw:
			if entry_v is Dictionary:
				seq.append(entry_v as Dictionary)
		if _is_hud_in_title():
			_deferred_quest_seq = seq
			return
		queue_sequence(seq)


func _on_time_changed(_day: int, _hour: float, is_night: bool) -> void:
	if not _time_seeded:
		_time_seeded = true
		_last_is_night = is_night
		return
	if is_night == _last_is_night:
		return
	_last_is_night = is_night
	if is_night:
		if _can_trigger("time_night", 45.0):
			play_dialogue("watchtower", "Heads up, sun's gone. Nightfall brings out the runners. Keep moving.", "time_night", 2)
	else:
		if _can_trigger("time_dawn", 45.0):
			play_dialogue("survivor", "First light. Made it through another night.", "time_dawn", 2)


func _on_player_died(_dropped_pos: Vector3) -> void:
	var seq: Array[Dictionary] = [
		{"speaker": "survivor", "id": "died_1", "priority": 3, "line": "Ugh... going down!"},
		{"speaker": "watchtower", "id": "died_2", "priority": 3, "line": "Hold on! Pulling you back to the safehouse. Your pack's marked on radar."}
	]
	queue_sequence(seq)


func _on_game_won() -> void:
	if _has_won_played:
		return
	_has_won_played = true
	var seq: Array[Dictionary] = []
	for entry_v in VICTORY_SEQUENCE:
		if entry_v is Dictionary:
			seq.append(entry_v as Dictionary)
	queue_sequence(seq)


func _on_hit_confirmed(is_headshot: bool, is_kill: bool) -> void:
	if not is_kill:
		if is_headshot:
			_hs_streak += 1
		return
	_kill_since_quip += 1
	if is_headshot:
		_hs_streak += 1
		if (_hs_streak >= 2 or randf() < 0.22) and not _is_playing and _can_trigger("combat_quip", 18.0):
			_hs_streak = 0
			_kill_since_quip = 0
			var pick: Dictionary = HEADSHOT_LINES[randi() % HEADSHOT_LINES.size()]
			play_dialogue("survivor", str(pick["line"]), str(pick["id"]), 0)
	else:
		_hs_streak = 0
		if _kill_since_quip >= 6 and not _is_playing and _can_trigger("combat_quip", 22.0):
			_kill_since_quip = 0
			var pick: Dictionary = KILL_LINES[randi() % KILL_LINES.size()]
			play_dialogue("survivor", str(pick["line"]), str(pick["id"]), 0)


func _on_weapon_changed(weapon_id: String) -> void:
	if not _weapon_seeded:
		_weapon_seeded = true
		_last_weapon = weapon_id
		return
	if weapon_id == _last_weapon:
		return
	_last_weapon = weapon_id
	if WEAPON_LINES.has(weapon_id) and not _is_playing and _can_trigger("wpn_%s" % weapon_id, 38.0) and _can_trigger("wpn_any", 10.0):
		var info: Dictionary = WEAPON_LINES[weapon_id]
		play_dialogue("survivor", str(info["line"]), str(info["id"]), 0)


func _on_stats_changed() -> void:
	if not _has_autoload_game_state():
		return
	if GameState.hp > 0.0 and GameState.hp <= 28.0:
		if _can_trigger("hp_low", 42.0):
			play_dialogue("survivor", "I'm bleeding out. Need a medkit, fast!", "hp_low", 2)


func _on_notification_pushed(text: String, _color: Color) -> void:
	var up: String = text.to_upper()
	if "SUPPLY DROP (" in up:
		if _can_trigger("supply_drop", 45.0):
			play_dialogue("watchtower", "Supply drop inbound. Check the cyan beacon on your radar.", "supply_drop", 2)
	elif "STORM FRONT" in up:
		if _can_trigger("wx_storm", 90.0):
			play_dialogue("watchtower", "Heavy storm front moving in. Watch your sightlines and stick to lit roads.", "wx_storm", 2)
	elif "BACKPACK RECOVERED" in up:
		if _can_trigger("bag_recover", 15.0):
			play_dialogue("survivor", "Got my pack back. Back in business.", "bag_recover", 2)
	elif "UNLOCKED: MP5 SMG" in up:
		if _can_trigger("smg_unlock", 60.0):
			play_dialogue("vance", "Nice find. That MP5 melts runners at close range.", "smg_unlock", 2)
	elif "DRIVING PICKUP" in up:
		if _can_trigger("veh_in", 28.0):
			play_dialogue("survivor", "Engine's alive. Buckle up.", "veh_in", 1)
	elif "BRUTE INBOUND" in up:
		if _can_trigger("brute_warn", 25.0):
			play_dialogue("watchtower", "Warning! Heavy Brute signature inbound. Keep your distance!", "brute_warn", 2)
	elif "HORDE ALERTED" in up:
		if _can_trigger("horde_warn", 25.0):
			play_dialogue("watchtower", "Signal drew a horde. Lock and load!", "horde_warn", 2)
	elif up.begins_with("RELOADING"):
		if not _is_playing and randf() < 0.35 and _can_trigger("combat_reload", 16.0):
			play_dialogue("survivor", "Reloading! Cover me!", "combat_reload", 0)
	elif up.begins_with("OUT OF "):
		if _can_trigger("combat_dry", 14.0):
			play_dialogue("survivor", "Dry! Need more ammo!", "combat_dry", 1)


# --- Radio Subtitle & Speaker Card UI ---

func _build_ui() -> void:
	var safe_top: float = 12.0
	if DisplayServer.get_name() != "headless":
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		var win_sz: Vector2i = DisplayServer.window_get_size()
		if safe.size.y > 0 and win_sz.y > 0:
			safe_top = maxf(12.0, float(safe.position.y) * (720.0 / float(win_sz.y)) + 8.0)

	# Positioned cleanly at top-center so the 3D survivor & street remain completely unobstructed
	_card_rest_top = safe_top

	_root = Control.new()
	_root.name = "VoiceDialogueRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_card = PanelContainer.new()
	_card.name = "RadioSubtitleCard"
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.anchor_left = 0.5
	_card.anchor_right = 0.5
	_card.anchor_top = 0.0
	_card.anchor_bottom = 0.0
	_card.offset_left = -270.0
	_card.offset_right = 270.0
	_card.offset_top = _card_rest_top
	_card.offset_bottom = _card_rest_top + _card_height
	_card.clip_contents = true
	_card.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_card.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.05, 0.13, 0.86)
	sb.border_color = Color(0.32, 0.90, 1.0, 0.72)
	sb.border_width_left = 3
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 10
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	_card.add_theme_stylebox_override("panel", sb)
	_root.add_child(_card)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 8)
	_card.add_child(hbox)

	# Left anime slash accent strip
	_accent_bar = ColorRect.new()
	_accent_bar.custom_minimum_size = Vector2(3.0, 0.0)
	_accent_bar.color = Color(1.0, 0.46, 0.68)
	_accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_accent_bar)

	# Speaker monogram badge (34x34 chamfered anime emblem keeps card strictly <= 52px tall)
	_badge_panel = PanelContainer.new()
	_badge_panel.custom_minimum_size = Vector2(34.0, 34.0)
	_badge_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.14, 0.08, 0.22, 0.96)
	bsb.border_color = Color(0.32, 0.90, 1.0)
	bsb.border_width_left = 2
	bsb.border_width_right = 2
	bsb.border_width_top = 2
	bsb.border_width_bottom = 2
	bsb.corner_radius_top_left = 10
	bsb.corner_radius_top_right = 3
	bsb.corner_radius_bottom_left = 3
	bsb.corner_radius_bottom_right = 10
	_badge_panel.add_theme_stylebox_override("panel", bsb)
	hbox.add_child(_badge_panel)

	_badge_lbl = Label.new()
	_badge_lbl.text = "WT"
	_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge_lbl.add_theme_font_size_override("font_size", 11)
	_badge_lbl.add_theme_color_override("font_color", Color(0.99, 0.95, 0.94))
	_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel.add_child(_badge_lbl)

	# Speaker header + subtitle text using explicit bounds so fallback font ascent/descent
	# never inflates card height past 52px or suppresses wrapped subtitle text.
	var text_col := Control.new()
	text_col.name = "TextColumn"
	text_col.custom_minimum_size = Vector2(440.0, 44.0)
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(text_col)

	var header := HBoxContainer.new()
	header.name = "HeaderRow"
	header.anchor_left = 0.0
	header.anchor_right = 1.0
	header.anchor_top = 0.0
	header.anchor_bottom = 0.0
	header.offset_left = 0.0
	header.offset_right = 0.0
	header.offset_top = 0.0
	header.offset_bottom = 18.0
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 6)
	text_col.add_child(header)

	_speaker_lbl = Label.new()
	_speaker_lbl.text = "WATCHTOWER"
	_speaker_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_speaker_lbl.add_theme_font_size_override("font_size", 11)
	_speaker_lbl.add_theme_color_override("font_color", Color(0.32, 0.90, 1.0))
	_speaker_lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.04, 0.14, 0.9))
	_speaker_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_speaker_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_speaker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_speaker_lbl)

	_tag_lbl = Label.new()
	_tag_lbl.text = "[CH-04]"
	_tag_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tag_lbl.add_theme_font_size_override("font_size", 9)
	_tag_lbl.add_theme_color_override("font_color", Color(0.95, 0.86, 0.92, 0.82))
	_tag_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_tag_lbl)

	_waveform = WaveformView.new()
	_waveform.custom_minimum_size = Vector2(34.0, 10.0)
	_waveform.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_waveform.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_waveform)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(spacer)

	_skip_btn = Button.new()
	_skip_btn.text = "SKIP"
	_skip_btn.custom_minimum_size = Vector2(38.0, 14.0)
	_skip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_skip_btn.add_theme_font_size_override("font_size", 8)
	_skip_btn.add_theme_color_override("font_color", Color(0.99, 0.93, 0.90, 0.90))
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.24, 0.12, 0.28, 0.72)
	ssb.border_color = Color(1.0, 0.46, 0.62, 0.52)
	ssb.border_width_left = 1
	ssb.border_width_right = 1
	ssb.border_width_top = 1
	ssb.border_width_bottom = 1
	ssb.corner_radius_top_left = 4
	ssb.corner_radius_top_right = 1
	ssb.corner_radius_bottom_left = 1
	ssb.corner_radius_bottom_right = 4
	ssb.content_margin_left = 5
	ssb.content_margin_right = 5
	ssb.content_margin_top = 0
	ssb.content_margin_bottom = 0
	_skip_btn.add_theme_stylebox_override("normal", ssb)
	_skip_btn.add_theme_stylebox_override("hover", ssb)
	_skip_btn.add_theme_stylebox_override("pressed", ssb)
	_skip_btn.add_theme_stylebox_override("focus", ssb)
	_skip_btn.pressed.connect(skip_current)
	header.add_child(_skip_btn)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.name = "SubtitleText"
	_subtitle_lbl.text = ""
	_subtitle_lbl.anchor_left = 0.0
	_subtitle_lbl.anchor_right = 1.0
	_subtitle_lbl.anchor_top = 0.0
	_subtitle_lbl.anchor_bottom = 0.0
	_subtitle_lbl.offset_left = 0.0
	_subtitle_lbl.offset_right = 0.0
	_subtitle_lbl.offset_top = 15.0
	_subtitle_lbl.offset_bottom = 45.0
	_subtitle_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_subtitle_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_lbl.max_lines_visible = 2
	_subtitle_lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_subtitle_lbl.add_theme_font_size_override("font_size", 11)
	_subtitle_lbl.add_theme_constant_override("line_spacing", -3)
	_subtitle_lbl.add_theme_color_override("font_color", Color(0.99, 0.96, 0.94))
	_subtitle_lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.04, 0.12, 0.92))
	_subtitle_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_subtitle_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_subtitle_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(_subtitle_lbl)


func _show_card(cfg: Dictionary, line: String) -> void:
	if not is_instance_valid(_card):
		return
	var col: Color = cfg.get("color", Color(0.22, 0.89, 1.0))
	var is_radio: bool = bool(cfg.get("radio", true))

	_accent_bar.color = col
	_badge_lbl.text = str(cfg.get("mono", "WT"))
	_badge_lbl.add_theme_color_override("font_color", col)
	_speaker_lbl.text = str(cfg.get("name", "WATCHTOWER"))
	_speaker_lbl.add_theme_color_override("font_color", col)
	_tag_lbl.text = "[%s]" % str(cfg.get("tag", "CH-04"))
	_subtitle_lbl.text = line

	var card_sb: StyleBoxFlat = _card.get_theme_stylebox("panel") as StyleBoxFlat
	if card_sb != null:
		card_sb.border_color = Color(col.r, col.g, col.b, 0.72)
	var badge_sb: StyleBoxFlat = _badge_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if badge_sb != null:
		badge_sb.border_color = col

	_waveform.bar_color = col
	_waveform.is_radio = is_radio
	if _is_card_suppressed():
		_waveform.is_active = false
		_card.visible = false
		return

	_waveform.is_active = true
	_waveform.queue_redraw()

	_card.visible = true
	if _card_tween != null and _card_tween.is_valid():
		_card_tween.kill()
	_card_tween = create_tween()
	_card_tween.set_parallel(true)
	_card_tween.tween_property(_card, "modulate:a", 1.0, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_card_tween.tween_property(_card, "offset_top", _card_rest_top, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	_card_tween.tween_property(_card, "offset_bottom", _card_rest_top + _card_height, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)


func _hide_card(immediate: bool) -> void:
	if not is_instance_valid(_card):
		return
	_waveform.is_active = false
	_waveform.queue_redraw()
	if _card_tween != null and _card_tween.is_valid():
		_card_tween.kill()
	if immediate:
		_card.modulate.a = 0.0
		_card.offset_top = _card_rest_top - 16.0
		_card.offset_bottom = _card_rest_top - 16.0 + _card_height
		_card.visible = false
		return
	_card_tween = create_tween()
	_card_tween.set_parallel(true)
	_card_tween.tween_property(_card, "modulate:a", 0.0, 0.26).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_card_tween.tween_property(_card, "offset_top", _card_rest_top - 14.0, 0.28).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_card_tween.tween_property(_card, "offset_bottom", _card_rest_top - 14.0 + _card_height, 0.28).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_card_tween.chain().tween_callback(func() -> void:
		if not _is_playing and is_instance_valid(_card):
			_card.visible = false
	)
