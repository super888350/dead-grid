extends Node
## Global game state, survival stats, inventory, weapons, quests, and auto-save/load.

signal stats_changed
signal inventory_changed
signal weapon_changed(weapon_id: String)
signal quest_updated(quest: Dictionary)
signal notification_pushed(text: String, color: Color)
signal graphics_changed(preset: String)
signal time_changed(day: int, hour: float, is_night: bool)
signal player_died(dropped_pos: Vector3)
signal game_won
signal settings_changed
signal hit_confirmed(is_headshot: bool, is_kill: bool)
signal damage_taken(amount: float, source_pos: Vector3)
signal kill_feed_event(label: String, is_headshot: bool, is_special: bool)
signal damage_popup(world_pos: Vector3, amount: int, is_headshot: bool, is_kill: bool)
signal combo_changed(count: int, timer_ratio: float)
signal dash_triggered

const SAVE_PATH := "user://dead_grid_save.json"
const DAY_LENGTH_SECONDS := 600.0 # ~10 minutes per full day/night cycle

const WEAPON_DEFS := {
	"pistol": {
		"name": "9mm Pistol",
		"role": "STEALTH",
		"damage": 28.0,
		"fire_rate": 0.21,
		"mag_size": 12,
		"reload_time": 1.05,
		"range": 56.0,
		"spread": 0.022,
		"noise": 20.0,
		"pellets": 1,
		"auto": false,
		"ammo_type": "9mm",
		"recoil": 0.018,
		"hs_mult": 2.0,
		"armor_pierce": 0.35,
		"ads_fov": 56.0,
		"knockback": 2.5
	},
	"revolver": {
		"name": ".44 Magnum",
		"role": "CANNON",
		"damage": 66.0,
		"fire_rate": 0.42,
		"mag_size": 6,
		"reload_time": 1.75,
		"range": 68.0,
		"spread": 0.015,
		"noise": 46.0,
		"pellets": 1,
		"auto": false,
		"ammo_type": "9mm",
		"recoil": 0.048,
		"hs_mult": 2.3,
		"armor_pierce": 0.74,
		"ads_fov": 52.0,
		"knockback": 7.4
	},
	"smg": {
		"name": "MP5 SMG",
		"role": "MOBILITY",
		"damage": 19.0,
		"fire_rate": 0.085,
		"mag_size": 30,
		"reload_time": 1.45,
		"range": 48.0,
		"spread": 0.042,
		"noise": 25.0,
		"pellets": 1,
		"auto": true,
		"ammo_type": "9mm",
		"recoil": 0.013,
		"hs_mult": 1.75,
		"armor_pierce": 0.3,
		"ads_fov": 55.0,
		"knockback": 1.9
	},
	"shotgun": {
		"name": "Pump Shotgun",
		"role": "CROWD",
		"damage": 16.0,
		"fire_rate": 0.72,
		"mag_size": 6,
		"reload_time": 1.9,
		"range": 26.0,
		"spread": 0.105,
		"noise": 44.0,
		"pellets": 8,
		"auto": false,
		"ammo_type": "shells",
		"recoil": 0.056,
		"hs_mult": 1.5,
		"armor_pierce": 0.45,
		"ads_fov": 58.0,
		"knockback": 8.6
	},
	"rifle": {
		"name": "M4 Rifle",
		"role": "VERSATILE",
		"damage": 34.0,
		"fire_rate": 0.125,
		"mag_size": 24,
		"reload_time": 1.75,
		"range": 88.0,
		"spread": 0.018,
		"noise": 36.0,
		"pellets": 1,
		"auto": true,
		"ammo_type": "556",
		"recoil": 0.024,
		"hs_mult": 1.95,
		"armor_pierce": 0.56,
		"ads_fov": 50.0,
		"knockback": 3.4
	},
	"sniper": {
		"name": "Marksman DMR",
		"role": "ANTI-ARMOR",
		"damage": 98.0,
		"fire_rate": 0.86,
		"mag_size": 5,
		"reload_time": 2.25,
		"range": 130.0,
		"spread": 0.005,
		"noise": 54.0,
		"pellets": 1,
		"auto": false,
		"ammo_type": "556",
		"recoil": 0.062,
		"hs_mult": 2.5,
		"armor_pierce": 0.90,
		"ads_fov": 36.0,
		"knockback": 9.4
	}
}

const THROWABLE_ORDER := ["grenade", "molotov", "flare"]

const UPGRADE_COSTS := {
	"silencer": 25,
	"extended_mag": 20,
	"red_dot": 18,
	"heavy_barrel": 30
}

# Survival & player stats
var hp: float = 100.0
var max_hp: float = 100.0
var stamina: float = 100.0
var max_stamina: float = 100.0
var hunger: float = 100.0
var thirst: float = 100.0
var noise_level: float = 0.0
var is_crouching: bool = false

# Time & weather
var day: int = 1
var time_of_day: float = 16.8 # Start in vibrant golden-blue anime sunset
var kills: int = 0
var headshots: int = 0

# World & safehouse
var safehouse_pos: Vector3 = Vector3(0.0, 0.0, 0.0)
var has_dropped_bag: bool = false
var dropped_bag_pos: Vector3 = Vector3.ZERO
var dropped_bag_contents: Dictionary = {}

# Weapons
var weapon_order: Array[String] = ["pistol", "revolver", "shotgun", "smg", "rifle", "sniper"]
var unlocked_weapons: Dictionary = {
	"pistol": true,
	"revolver": true,
	"shotgun": true,
	"smg": false,
	"rifle": true,
	"sniper": true
}
var current_weapon: String = "rifle"
var mag_ammo: Dictionary = {
	"pistol": 12,
	"revolver": 6,
	"smg": 30,
	"shotgun": 6,
	"rifle": 24,
	"sniper": 5
}
var reserve_ammo: Dictionary = {
	"9mm": 64,
	"shells": 20,
	"556": 108
}
var attachments: Dictionary = {
	"silencer": false,
	"extended_mag": false,
	"red_dot": false,
	"heavy_barrel": false
}
var current_throwable: String = "grenade"
var throwables: Dictionary = {
	"grenade": 2,
	"molotov": 1,
	"flare": 2
}

# Consumables & resources
var medkits: int = 2
var food_cans: int = 2
var water_bottles: int = 2
var fuel_cans: int = 1
var scrap_parts: int = 15

# Story quest chain & side supply runs
var quest_index: int = 0
var side_mission: Dictionary = {}
var quest_items_collected: Array[String] = []
var game_completed: bool = false

# Settings
var graphics_preset: String = "medium" # low, medium, high
var look_sensitivity: float = 0.0045
var audio_enabled: bool = true
var camera_mode_index: int = 0 # 0=3rd, 1=1st, 2=isometric
var master_vol: float = 0.85
var sfx_vol: float = 0.9
var music_vol: float = 0.55
var voice_vol: float = 1.0
var show_fps: bool = false
var aim_assist_enabled: bool = true

const COMBO_WINDOW: float = 4.5
var combo_count: int = 0
var combo_timer: float = 0.0
var best_combo: int = 0
var _emit_timer: float = 0.0
var _combo_emit_timer: float = 0.0


func _ready() -> void:
	load_game()


func _process(delta: float) -> void:
	if combo_count > 0:
		combo_timer = maxf(0.0, combo_timer - delta)
		_combo_emit_timer += delta
		if combo_timer <= 0.0:
			combo_count = 0
			_combo_emit_timer = 0.0
			combo_changed.emit(0, 0.0)
		elif _combo_emit_timer >= 0.08:
			_combo_emit_timer = 0.0
			combo_changed.emit(combo_count, clampf(combo_timer / COMBO_WINDOW, 0.0, 1.0))

	if game_completed:
		return
	var hours_per_sec := 24.0 / DAY_LENGTH_SECONDS
	var prev_night := is_night()
	time_of_day += delta * hours_per_sec
	if time_of_day >= 24.0:
		time_of_day -= 24.0
		day += 1
		push_notification("DAY %02d BEGINS" % day, Color(1.0, 0.85, 0.45))
		save_game()
	var now_night := is_night()
	if now_night != prev_night:
		if now_night:
			push_notification("NIGHTFALL — RUNNERS & HORDES ACTIVE", Color(1.0, 0.35, 0.3))
		else:
			push_notification("DAWN BREAKS — SCAVENGING SAFER", Color(0.95, 0.82, 0.48))

	_emit_timer += delta
	if _emit_timer >= 0.25:
		_emit_timer = 0.0
		time_changed.emit(day, time_of_day, now_night)


func is_night() -> bool:
	return time_of_day >= 20.0 or time_of_day < 5.5


func get_formatted_clock() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "DAY %02d | %02d:%02d" % [day, h, m]


func get_weapon_stats(weapon_id: String) -> Dictionary:
	var base: Dictionary = WEAPON_DEFS.get(weapon_id, WEAPON_DEFS["pistol"]).duplicate()
	if attachments.get("silencer", false):
		base["noise"] = float(base["noise"]) * 0.36
		base["damage"] = float(base["damage"]) * 0.94
	if attachments.get("extended_mag", false):
		base["mag_size"] = int(round(float(base["mag_size"]) * 1.45))
	if attachments.get("red_dot", false):
		base["spread"] = float(base["spread"]) * 0.62
		base["recoil"] = float(base["recoil"]) * 0.70
	if attachments.get("heavy_barrel", false):
		base["damage"] = float(base["damage"]) * 1.28
		base["range"] = float(base["range"]) * 1.18
		base["armor_pierce"] = minf(1.0, float(base.get("armor_pierce", 0.4)) + 0.14)
	return base


func cycle_weapon(dir: int = 1) -> void:
	var count: int = weapon_order.size()
	for i in range(1, count + 1):
		var idx: int = (weapon_order.find(current_weapon) + i * dir + count) % count
		var wid: String = weapon_order[idx]
		if bool(unlocked_weapons.get(wid, false)):
			current_weapon = wid
			weapon_changed.emit(current_weapon)
			return


func select_weapon(weapon_id: String) -> void:
	if bool(unlocked_weapons.get(weapon_id, false)):
		current_weapon = weapon_id
		weapon_changed.emit(current_weapon)


func cycle_throwable() -> void:
	var idx: int = (THROWABLE_ORDER.find(current_throwable) + 1) % THROWABLE_ORDER.size()
	current_throwable = THROWABLE_ORDER[idx]
	inventory_changed.emit()


func add_damage(amount: float, source_pos: Vector3 = Vector3.ZERO) -> bool:
	hp = maxf(0.0, hp - amount)
	damage_taken.emit(amount, source_pos)
	stats_changed.emit()
	return hp <= 0.0


func emit_hit_confirmed(is_headshot: bool, is_kill: bool, target_label: String = "", is_special: bool = false) -> void:
	hit_confirmed.emit(is_headshot, is_kill)
	if is_kill:
		register_combo_kill()
		if not target_label.is_empty():
			kill_feed_event.emit(target_label, is_headshot, is_special)


func register_combo_kill() -> void:
	combo_count += 1
	combo_timer = COMBO_WINDOW
	_combo_emit_timer = 0.0
	if combo_count > best_combo:
		best_combo = combo_count
	combo_changed.emit(combo_count, 1.0)
	if combo_count >= 2:
		var synth: Node = get_node_or_null("/root/AudioSynth")
		if synth != null and synth.has_method("has_sfx") and bool(synth.call("has_sfx", "combo_ding")):
			var pitch: float = clampf(1.0 + float(combo_count - 2) * 0.065, 1.0, 1.55)
			var played_pitched: bool = false
			var streams_v: Variant = synth.get("_streams")
			var pool_v: Variant = synth.get("_pool")
			if audio_enabled and streams_v is Dictionary and (streams_v as Dictionary).has("combo_ding") and pool_v is Array:
				var stream_obj: Variant = (streams_v as Dictionary)["combo_ding"]
				if stream_obj is AudioStream:
					for ap_v in (pool_v as Array):
						if ap_v is AudioStreamPlayer and not (ap_v as AudioStreamPlayer).playing:
							var ap := ap_v as AudioStreamPlayer
							ap.stream = stream_obj as AudioStream
							ap.volume_db = -6.5
							ap.pitch_scale = pitch
							ap.play()
							played_pitched = true
							break
			if not played_pitched and synth.has_method("play"):
				synth.call("play", "combo_ding", -6.5, 0.04)


func emit_damage_popup(world_pos: Vector3, amount: float, is_headshot: bool, is_kill: bool) -> void:
	damage_popup.emit(world_pos, maxi(1, int(round(amount))), is_headshot, is_kill)


func emit_dash_triggered() -> void:
	dash_triggered.emit()


func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)
	stats_changed.emit()


func use_medkit() -> bool:
	if medkits <= 0 or hp >= max_hp:
		return false
	medkits -= 1
	heal(48.0)
	inventory_changed.emit()
	push_notification("+48 HP (MEDKIT)", Color(0.45, 1.0, 0.55))
	return true


func use_food() -> bool:
	if food_cans <= 0 or hunger >= 99.0:
		return false
	food_cans -= 1
	hunger = minf(100.0, hunger + 42.0)
	heal(8.0)
	inventory_changed.emit()
	stats_changed.emit()
	push_notification("+42 HUNGER", Color(1.0, 0.85, 0.4))
	return true


func use_water() -> bool:
	if water_bottles <= 0 or thirst >= 99.0:
		return false
	water_bottles -= 1
	thirst = minf(100.0, thirst + 48.0)
	stamina = minf(max_stamina, stamina + 20.0)
	inventory_changed.emit()
	stats_changed.emit()
	push_notification("+48 THIRST", Color(0.45, 0.82, 1.0))
	return true


func buy_attachment(attachment_id: String) -> bool:
	if bool(attachments.get(attachment_id, false)):
		return false
	var cost: int = int(UPGRADE_COSTS.get(attachment_id, 999))
	if scrap_parts < cost:
		push_notification("NEED %d SCRAP" % cost, Color(1.0, 0.45, 0.35))
		return false
	scrap_parts -= cost
	attachments[attachment_id] = true
	inventory_changed.emit()
	weapon_changed.emit(current_weapon)
	push_notification("INSTALLED: %s" % attachment_id.replace("_", " ").to_upper(), Color(0.45, 0.95, 1.0))
	save_game()
	return true


func push_notification(text: String, color: Color = Color(0.95, 0.95, 0.95)) -> void:
	notification_pushed.emit(text, color)


func set_graphics_preset(preset: String) -> void:
	if preset not in ["low", "medium", "high"]:
		return
	graphics_preset = preset
	graphics_changed.emit(preset)
	settings_changed.emit()
	save_game()


func has_save_file() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func set_volumes(master: float, sfx: float, music: float, voice: float) -> void:
	master_vol = clampf(master, 0.0, 1.0)
	sfx_vol = clampf(sfx, 0.0, 1.0)
	music_vol = clampf(music, 0.0, 1.0)
	voice_vol = clampf(voice, 0.0, 1.0)
	settings_changed.emit()
	save_game()


func set_master_vol(v: float) -> void:
	master_vol = clampf(v, 0.0, 1.0)
	settings_changed.emit()
	save_game()


func set_sfx_vol(v: float) -> void:
	sfx_vol = clampf(v, 0.0, 1.0)
	settings_changed.emit()
	save_game()


func set_music_vol(v: float) -> void:
	music_vol = clampf(v, 0.0, 1.0)
	settings_changed.emit()
	save_game()


func set_voice_vol(v: float) -> void:
	voice_vol = clampf(v, 0.0, 1.0)
	settings_changed.emit()
	save_game()


func set_show_fps(enabled: bool) -> void:
	show_fps = enabled
	settings_changed.emit()
	save_game()


func set_aim_assist(enabled: bool) -> void:
	aim_assist_enabled = enabled
	settings_changed.emit()
	save_game()


func set_audio_enabled(enabled: bool) -> void:
	audio_enabled = enabled
	settings_changed.emit()
	save_game()


func set_look_sensitivity(v: float) -> void:
	look_sensitivity = clampf(v, 0.001, 0.015)
	settings_changed.emit()
	save_game()


func drop_backpack_on_death(death_pos: Vector3) -> void:
	has_dropped_bag = true
	dropped_bag_pos = death_pos
	dropped_bag_contents = {
		"9mm": int(float(reserve_ammo.get("9mm", 0)) * 0.45),
		"shells": int(float(reserve_ammo.get("shells", 0)) * 0.45),
		"556": int(float(reserve_ammo.get("556", 0)) * 0.45),
		"medkits": int(medkits / 2),
		"food": int(food_cans / 2),
		"water": int(water_bottles / 2),
		"fuel": int(fuel_cans / 2),
		"scrap": int(float(scrap_parts) * 0.4),
		"grenade": int(int(throwables.get("grenade", 0)) / 2),
		"molotov": int(int(throwables.get("molotov", 0)) / 2),
		"flare": int(int(throwables.get("flare", 0)) / 2)
	}
	reserve_ammo["9mm"] = maxi(12, int(reserve_ammo.get("9mm", 0)) - int(dropped_bag_contents["9mm"]))
	reserve_ammo["shells"] = maxi(6, int(reserve_ammo.get("shells", 0)) - int(dropped_bag_contents["shells"]))
	reserve_ammo["556"] = maxi(24, int(reserve_ammo.get("556", 0)) - int(dropped_bag_contents["556"]))
	medkits = maxi(1, medkits - int(dropped_bag_contents["medkits"]))
	food_cans = maxi(0, food_cans - int(dropped_bag_contents["food"]))
	water_bottles = maxi(0, water_bottles - int(dropped_bag_contents["water"]))
	fuel_cans = maxi(0, fuel_cans - int(dropped_bag_contents["fuel"]))
	scrap_parts = maxi(0, scrap_parts - int(dropped_bag_contents["scrap"]))
	throwables["grenade"] = maxi(0, int(throwables.get("grenade", 0)) - int(dropped_bag_contents["grenade"]))
	throwables["molotov"] = maxi(0, int(throwables.get("molotov", 0)) - int(dropped_bag_contents["molotov"]))
	throwables["flare"] = maxi(0, int(throwables.get("flare", 0)) - int(dropped_bag_contents["flare"]))
	hp = max_hp
	stamina = max_stamina
	hunger = maxf(60.0, hunger)
	thirst = maxf(60.0, thirst)
	inventory_changed.emit()
	stats_changed.emit()
	player_died.emit(death_pos)
	save_game()


func recover_dropped_bag() -> void:
	if not has_dropped_bag:
		return
	reserve_ammo["9mm"] = int(reserve_ammo.get("9mm", 0)) + int(dropped_bag_contents.get("9mm", 0))
	reserve_ammo["shells"] = int(reserve_ammo.get("shells", 0)) + int(dropped_bag_contents.get("shells", 0))
	reserve_ammo["556"] = int(reserve_ammo.get("556", 0)) + int(dropped_bag_contents.get("556", 0))
	medkits += int(dropped_bag_contents.get("medkits", 0))
	food_cans += int(dropped_bag_contents.get("food", 0))
	water_bottles += int(dropped_bag_contents.get("water", 0))
	fuel_cans += int(dropped_bag_contents.get("fuel", 0))
	scrap_parts += int(dropped_bag_contents.get("scrap", 0))
	throwables["grenade"] = int(throwables.get("grenade", 0)) + int(dropped_bag_contents.get("grenade", 0))
	throwables["molotov"] = int(throwables.get("molotov", 0)) + int(dropped_bag_contents.get("molotov", 0))
	throwables["flare"] = int(throwables.get("flare", 0)) + int(dropped_bag_contents.get("flare", 0))
	has_dropped_bag = false
	dropped_bag_contents = {}
	inventory_changed.emit()
	push_notification("BACKPACK RECOVERED!", Color(0.45, 1.0, 0.7))
	save_game()


func to_save_dict() -> Dictionary:
	return {
		"day": day,
		"time_of_day": time_of_day,
		"kills": kills,
		"headshots": headshots,
		"hp": hp,
		"hunger": hunger,
		"thirst": thirst,
		"quest_index": quest_index,
		"quest_items_collected": quest_items_collected,
		"game_completed": game_completed,
		"unlocked_weapons": unlocked_weapons,
		"current_weapon": current_weapon,
		"mag_ammo": mag_ammo,
		"reserve_ammo": reserve_ammo,
		"attachments": attachments,
		"throwables": throwables,
		"medkits": medkits,
		"food_cans": food_cans,
		"water_bottles": water_bottles,
		"fuel_cans": fuel_cans,
		"scrap_parts": scrap_parts,
		"has_dropped_bag": has_dropped_bag,
		"dropped_bag_pos": [dropped_bag_pos.x, dropped_bag_pos.y, dropped_bag_pos.z],
		"dropped_bag_contents": dropped_bag_contents,
		"graphics_preset": graphics_preset,
		"look_sensitivity": look_sensitivity,
		"audio_enabled": audio_enabled,
		"camera_mode_index": camera_mode_index,
		"master_vol": master_vol,
		"sfx_vol": sfx_vol,
		"music_vol": music_vol,
		"voice_vol": voice_vol,
		"show_fps": show_fps,
		"aim_assist_enabled": aim_assist_enabled,
		"best_combo": best_combo
	}


func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(to_save_dict(), "\t"))
	f.close()


func _merge_bool_dict(defaults: Dictionary, saved: Dictionary) -> Dictionary:
	var out: Dictionary = defaults.duplicate()
	for k in saved.keys():
		var ks: String = str(k)
		if out.has(ks):
			out[ks] = bool(saved[k])
	return out


func _merge_int_dict(defaults: Dictionary, saved: Dictionary) -> Dictionary:
	var out: Dictionary = defaults.duplicate()
	for k in saved.keys():
		var ks: String = str(k)
		if out.has(ks):
			out[ks] = maxi(0, int(saved[k]))
	return out


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	day = int(d.get("day", day))
	time_of_day = float(d.get("time_of_day", time_of_day))
	kills = int(d.get("kills", kills))
	headshots = int(d.get("headshots", headshots))
	hp = clampf(float(d.get("hp", hp)), 25.0, max_hp)
	hunger = clampf(float(d.get("hunger", hunger)), 20.0, 100.0)
	thirst = clampf(float(d.get("thirst", thirst)), 20.0, 100.0)
	quest_index = int(d.get("quest_index", 0))
	game_completed = bool(d.get("game_completed", false))
	if typeof(d.get("quest_items_collected")) == TYPE_ARRAY:
		quest_items_collected.clear()
		var qarr: Array = d["quest_items_collected"]
		for item in qarr:
			quest_items_collected.append(str(item))
	if typeof(d.get("unlocked_weapons")) == TYPE_DICTIONARY:
		var uw: Dictionary = d["unlocked_weapons"]
		unlocked_weapons = _merge_bool_dict(unlocked_weapons, uw)
	var saved_wid: String = str(d.get("current_weapon", current_weapon))
	if WEAPON_DEFS.has(saved_wid) and bool(unlocked_weapons.get(saved_wid, false)):
		current_weapon = saved_wid
	else:
		current_weapon = "rifle"
	if typeof(d.get("mag_ammo")) == TYPE_DICTIONARY:
		var ma: Dictionary = d["mag_ammo"]
		mag_ammo = _merge_int_dict(mag_ammo, ma)
	if typeof(d.get("reserve_ammo")) == TYPE_DICTIONARY:
		var ra: Dictionary = d["reserve_ammo"]
		reserve_ammo = _merge_int_dict(reserve_ammo, ra)
	if typeof(d.get("attachments")) == TYPE_DICTIONARY:
		var att: Dictionary = d["attachments"]
		attachments = _merge_bool_dict(attachments, att)
	if typeof(d.get("throwables")) == TYPE_DICTIONARY:
		var thr: Dictionary = d["throwables"]
		throwables = _merge_int_dict(throwables, thr)
	medkits = int(d.get("medkits", medkits))
	food_cans = int(d.get("food_cans", food_cans))
	water_bottles = int(d.get("water_bottles", water_bottles))
	fuel_cans = int(d.get("fuel_cans", fuel_cans))
	scrap_parts = int(d.get("scrap_parts", scrap_parts))
	has_dropped_bag = bool(d.get("has_dropped_bag", false))
	if typeof(d.get("dropped_bag_pos")) == TYPE_ARRAY:
		var p: Array = d["dropped_bag_pos"]
		if p.size() == 3:
			dropped_bag_pos = Vector3(float(p[0]), float(p[1]), float(p[2]))
	if typeof(d.get("dropped_bag_contents")) == TYPE_DICTIONARY:
		var dbc: Dictionary = d["dropped_bag_contents"]
		dropped_bag_contents = dbc
	graphics_preset = str(d.get("graphics_preset", graphics_preset))
	look_sensitivity = float(d.get("look_sensitivity", look_sensitivity))
	audio_enabled = bool(d.get("audio_enabled", audio_enabled))
	camera_mode_index = int(d.get("camera_mode_index", camera_mode_index))
	master_vol = clampf(float(d.get("master_vol", master_vol)), 0.0, 1.0)
	sfx_vol = clampf(float(d.get("sfx_vol", sfx_vol)), 0.0, 1.0)
	music_vol = clampf(float(d.get("music_vol", music_vol)), 0.0, 1.0)
	voice_vol = clampf(float(d.get("voice_vol", voice_vol)), 0.0, 1.0)
	show_fps = bool(d.get("show_fps", show_fps))
	aim_assist_enabled = bool(d.get("aim_assist_enabled", aim_assist_enabled))
	best_combo = maxi(0, int(d.get("best_combo", best_combo)))


func reset_new_game() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	hp = 100.0
	stamina = 100.0
	hunger = 100.0
	thirst = 100.0
	noise_level = 0.0
	day = 1
	time_of_day = 16.8
	kills = 0
	headshots = 0
	combo_count = 0
	combo_timer = 0.0
	best_combo = 0
	quest_index = 0
	quest_items_collected.clear()
	game_completed = false
	has_dropped_bag = false
	dropped_bag_contents = {}
	unlocked_weapons = {
		"pistol": true,
		"revolver": true,
		"shotgun": true,
		"smg": false,
		"rifle": true,
		"sniper": true
	}
	current_weapon = "rifle"
	mag_ammo = {
		"pistol": 12,
		"revolver": 6,
		"smg": 30,
		"shotgun": 6,
		"rifle": 24,
		"sniper": 5
	}
	reserve_ammo = {"9mm": 64, "shells": 20, "556": 108}
	attachments = {"silencer": false, "extended_mag": false, "red_dot": false, "heavy_barrel": false}
	throwables = {"grenade": 2, "molotov": 1, "flare": 2}
	medkits = 2
	food_cans = 2
	water_bottles = 2
	fuel_cans = 1
	scrap_parts = 15
	side_mission = {}
	inventory_changed.emit()
	stats_changed.emit()
	combo_changed.emit(0, 0.0)
	weapon_changed.emit(current_weapon)
