class_name MissionManager
extends Node
## Story mission chain across 6 handcrafted arenas + L4D-style Build-Up/Peak/Relax pacing + Extraction holdout + compass helper + supply drops.

const STORY_QUESTS := [
	{
		"id": "fuel_valve",
		"landmark": "Gas Station Safehouse",
		"compass": "SAFEHOUSE • ORIGIN",
		"district": "downtown",
		"title": "Start at Fuel & Go",
		"objective": "Grab the Fuel Valve behind the gas station",
		"target": Vector3(-11.0, 0.0, -3.0),
		"spawn_brute": false,
		"horde_count": 2
	},
	{
		"id": "antiviral_case",
		"landmark": "Mercy Hospital",
		"compass": "N • MERCY HOSPITAL",
		"district": "downtown",
		"title": "Medical Run",
		"objective": "Travel North to Hospital & retrieve Antiviral Case",
		"target": Vector3(0.0, 0.0, -112.0),
		"spawn_brute": false,
		"horde_count": 3
	},
	{
		"id": "police_keycard",
		"landmark": "East Police HQ",
		"compass": "E • POLICE HQ",
		"district": "industrial",
		"title": "Armory Access",
		"objective": "Travel East to Police HQ & grab Armory Keycard",
		"target": Vector3(112.0, 0.0, 0.0),
		"spawn_brute": true,
		"horde_count": 4
	},
	{
		"id": "overpass_c4",
		"landmark": "Broken Overpass",
		"compass": "SW • BROKEN OVERPASS",
		"district": "suburban",
		"title": "Highway Detour",
		"objective": "Head SW to Broken Overpass & secure C4 Charge",
		"target": Vector3(-112.0, 0.0, 112.0),
		"spawn_brute": true,
		"horde_count": 4
	},
	{
		"id": "radio_transponder",
		"landmark": "North-East Radio Tower",
		"compass": "NE • RADIO TOWER",
		"district": "industrial",
		"title": "Signal Boost",
		"objective": "Reach Radio Tower (NE) & claim Transponder",
		"target": Vector3(112.0, 0.0, -112.0),
		"spawn_brute": true,
		"horde_count": 5
	},
	{
		"id": "extraction_beacon",
		"landmark": "Extraction Helipad",
		"compass": "N • EXTRACTION HELIPAD",
		"district": "industrial",
		"title": "Final Extraction",
		"objective": "Reach Far-North Helipad & trigger Extraction Beacon!",
		"target": Vector3(0.0, 0.0, -224.0),
		"spawn_brute": true,
		"horde_count": 6
	}
]

const EXTRACTION_HOLDOUT_DURATION := 25.0

var _world_node: Node3D
var _active_quest_pickup: LootPickup = null
var _quest_beacon_root: Node3D = null
var _active_supply_pickup: LootPickup = null
var _beacon_pulse_time: float = 0.0
var _supply_timer: float = 85.0
var _supply_count: int = 0

# L4D-style pacing director: "buildup" -> "peak" -> "relax"
var _pacing_state: String = "buildup"
var _pacing_timer: float = 0.0

# Optional Extraction holdout climax state
var _holdout_active: bool = false
var _holdout_timer: float = 0.0
var _holdout_wave_timer: float = 0.0


func _ready() -> void:
	add_to_group("mission_manager")


func setup(world_node: Node3D) -> void:
	_world_node = world_node
	_spawn_current_quest()


func _process(delta: float) -> void:
	if _world_node == null:
		return

	_beacon_pulse_time += delta
	if is_instance_valid(_quest_beacon_root):
		var pulse: float = 0.84 + sin(_beacon_pulse_time * 3.2) * 0.2
		_quest_beacon_root.scale = Vector3(pulse, 1.0, pulse)
		_quest_beacon_root.rotation.y += delta * 0.75

	# Pacing state transitions (Peak -> Relax -> Build-Up)
	if _pacing_state != "buildup":
		_pacing_timer -= delta
		if _pacing_timer <= 0.0:
			if _pacing_state == "peak":
				_pacing_state = "relax"
				_pacing_timer = 16.0
				GameState.push_notification("WAVE CLEARED — BREATHE & RESUPPLY", Color(0.55, 0.92, 0.78))
			else:
				_pacing_state = "buildup"

	# Optional Extraction holdout climax wave ticker
	if _holdout_active:
		_holdout_timer -= delta
		_holdout_wave_timer -= delta
		if _holdout_wave_timer <= 0.0:
			_holdout_wave_timer = 7.5
			var ext_pos := Vector3(0.0, 0.0, -224.0)
			_trigger_horde_alert(ext_pos, 3, randf() < 0.35)
		if _holdout_timer <= 0.0:
			_holdout_active = false
			if not GameState.game_completed:
				complete_quest_item("extraction_beacon", "Extraction Helipad")

	# Pause random supply drops during intense holdout
	if not _holdout_active:
		_supply_timer -= delta
		if _supply_timer <= 0.0:
			_supply_timer = randf_range(85.0, 130.0)
			_spawn_random_supply_drop()

	# Clean stale side mission entry if crate was collected or freed
	if not GameState.side_mission.is_empty() and not is_instance_valid(_active_supply_pickup):
		GameState.side_mission = {}


func get_pacing_state() -> String:
	return _pacing_state


func is_holdout_active() -> bool:
	return _holdout_active


func get_holdout_remaining() -> float:
	return maxf(0.0, _holdout_timer)


func start_extraction_holdout(duration: float = EXTRACTION_HOLDOUT_DURATION) -> void:
	if _holdout_active or GameState.game_completed:
		return
	_holdout_active = true
	_holdout_timer = duration
	_holdout_wave_timer = 5.0
	_pacing_state = "peak"
	_pacing_timer = duration + 4.0
	GameState.push_notification("EVAC INBOUND — HOLD HELIPAD (%ds)!" % int(duration), Color(0.32, 1.0, 0.62))
	_trigger_horde_alert(Vector3(0.0, 0.0, -224.0), 5, true)


func get_current_quest() -> Dictionary:
	if GameState.quest_index >= STORY_QUESTS.size():
		return {
			"id": "done",
			"landmark": "Free Roam",
			"compass": "SAFEHOUSE • FREE ROAM",
			"title": "Grid Secured",
			"objective": "Continue surviving, run Supply Drops, or restart from Menu",
			"target": GameState.safehouse_pos
		}
	return STORY_QUESTS[GameState.quest_index]


func get_objective_compass_info(from_pos: Vector3) -> Dictionary:
	var target: Vector3 = GameState.safehouse_pos
	var landmark: String = "SAFEHOUSE"
	var is_side: bool = false

	if _holdout_active:
		target = Vector3(0.0, 0.0, -224.0)
		landmark = "HOLD HELIPAD • %ds" % int(ceilf(_holdout_timer))
	elif GameState.quest_index < STORY_QUESTS.size():
		var q: Dictionary = STORY_QUESTS[GameState.quest_index]
		target = q["target"]
		landmark = str(q.get("landmark", "OBJECTIVE")).to_upper()
	elif not GameState.side_mission.is_empty():
		target = GameState.side_mission.get("target", GameState.safehouse_pos)
		landmark = "SUPPLY DROP"
		is_side = true

	var delta_v := Vector3(target.x - from_pos.x, 0.0, target.z - from_pos.z)
	var dist_m: int = int(roundf(delta_v.length()))
	var dir_str: String = _get_compass_direction(delta_v) if dist_m > 6 else "HERE"
	return {
		"landmark": landmark,
		"direction": dir_str,
		"distance_m": dist_m,
		"text": "%s • %s • %dm" % [dir_str, landmark, dist_m] if not _holdout_active else landmark,
		"target": target,
		"is_side": is_side
	}


func _spawn_current_quest() -> void:
	if is_instance_valid(_active_quest_pickup):
		_active_quest_pickup.queue_free()
	_active_quest_pickup = null
	_quest_beacon_root = null

	var q: Dictionary = get_current_quest()
	if str(q.get("id", "done")) == "done":
		GameState.quest_updated.emit(q)
		return

	var qid: String = str(q["id"])
	var p := LootPickup.new()
	p.loot_type = "quest_item"
	p.quest_item_id = qid
	p.label_text = str(q["landmark"])
	var base_target: Vector3 = q["target"]
	p.position = base_target + Vector3(0.0, 0.0, 7.5 if qid != "fuel_valve" else 0.0)
	_world_node.add_child(p)
	_active_quest_pickup = p

	# Restrained skyward pulsing light beacon pillar (visible across 56m chunks without bloom blowout)
	_quest_beacon_root = _build_sky_beacon(Color(1.0, 0.76, 0.38), 44.0, 0.48)
	p.add_child(_quest_beacon_root)

	GameState.quest_updated.emit(q)


func _build_sky_beacon(col: Color, height: float, outer_radius: float) -> Node3D:
	var root := Node3D.new()
	root.name = "QuestBeaconPillar"

	var inner_mat := StandardMaterial3D.new()
	inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	inner_mat.albedo_color = Color(col.r, col.g, col.b, 0.34)
	inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var outer_mat := StandardMaterial3D.new()
	outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	outer_mat.albedo_color = Color(col.r, col.g, col.b, 0.10)
	outer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var inner_cyl := CylinderMesh.new()
	inner_cyl.top_radius = outer_radius * 0.18
	inner_cyl.bottom_radius = outer_radius * 0.26
	inner_cyl.height = height
	inner_cyl.radial_segments = 10
	inner_cyl.material = inner_mat
	var inner_mi := MeshInstance3D.new()
	inner_mi.mesh = inner_cyl
	inner_mi.position = Vector3(0.0, height * 0.5, 0.0)
	root.add_child(inner_mi)

	var outer_cyl := CylinderMesh.new()
	outer_cyl.top_radius = outer_radius * 1.1
	outer_cyl.bottom_radius = outer_radius
	outer_cyl.height = height
	outer_cyl.radial_segments = 12
	outer_cyl.material = outer_mat
	var outer_mi := MeshInstance3D.new()
	outer_mi.mesh = outer_cyl
	outer_mi.position = Vector3(0.0, height * 0.5, 0.0)
	root.add_child(outer_mi)

	# Elevated diamond marker visible above rooftops
	var diamond := BoxMesh.new()
	diamond.size = Vector3(1.1, 1.1, 1.1)
	diamond.material = inner_mat
	var dmi := MeshInstance3D.new()
	dmi.mesh = diamond
	dmi.position = Vector3(0.0, 14.5, 0.0)
	dmi.rotation = Vector3(0.78, 0.0, 0.78)
	root.add_child(dmi)

	return root


func complete_quest_item(quest_id: String, landmark_name: String) -> void:
	var q: Dictionary = get_current_quest()
	if str(q.get("id", "")) != quest_id:
		return

	var claim_pos: Vector3 = q["target"]
	if is_instance_valid(_active_quest_pickup):
		claim_pos = _active_quest_pickup.global_position

	_holdout_active = false
	GameState.quest_items_collected.append(quest_id)
	GameState.scrap_parts += 25
	GameState.reserve_ammo["556"] += 24
	GameState.medkits += 1
	GameState.push_notification("OBJECTIVE COMPLETE: %s (+25 SCRAP)" % landmark_name.to_upper(), Color(1.0, 0.88, 0.25))

	# L4D-style Peak wave on story claim -> auto-transitions into Relax breathing window
	_pacing_state = "peak"
	_pacing_timer = 18.0
	_trigger_horde_alert(claim_pos, int(q.get("horde_count", 3)), bool(q.get("spawn_brute", false)))

	GameState.quest_index += 1
	if GameState.quest_index >= STORY_QUESTS.size():
		GameState.game_completed = true
		GameState.save_game()
		GameState.game_won.emit()
	else:
		_spawn_current_quest()
		var next_q: Dictionary = get_current_quest()
		GameState.push_notification("NEW OBJECTIVE: %s (%s)" % [str(next_q["title"]).to_upper(), str(next_q.get("compass", ""))], Color(0.4, 0.92, 1.0))
	GameState.save_game()


func _trigger_horde_alert(center: Vector3, count: int, with_brute: bool) -> void:
	# Alert existing zombies within 75m
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D and z.global_position.distance_to(center) < 75.0 and z.has_method("hear_noise"):
			z.hear_noise(center, 75.0)

	var parent_node: Node = _world_node.get_parent() if _world_node else null
	if parent_node == null:
		return

	var existing: int = get_tree().get_nodes_in_group("zombies").size()
	var spawn_budget: int = mini(count, maxi(0, 34 - existing))
	if spawn_budget <= 0:
		return

	if with_brute:
		AudioSynth.play("brute_roar", -3.0, 0.06)
		GameState.push_notification("HORDE ALERT! BRUTE INBOUND!", Color(1.0, 0.28, 0.22))
	elif count >= 3:
		AudioSynth.play("zombie_groan", -4.0, 0.1)
		GameState.push_notification("HORDE ALERTED BY SIGNAL!", Color(1.0, 0.45, 0.25))

	for i in range(spawn_budget):
		var angle: float = randf() * TAU
		var dist: float = randf_range(22.0, 36.0)
		var pos: Vector3 = center + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
		pos.y = 0.0
		var arch: String = "shambler"
		if with_brute and i == 0:
			arch = "brute"
		elif i % 2 == 1:
			arch = "runner"
		elif randf() < 0.3:
			arch = "riot"
		var z := ZombieAI.new()
		z.archetype = arch
		z.position = pos
		parent_node.add_child(z)
		if z.has_method("hear_noise"):
			z.hear_noise(center, 80.0)


func _spawn_random_supply_drop() -> void:
	var player: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var angle: float = randf() * TAU
	var dist: float = randf_range(38.0, 78.0)
	var offset := Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
	var drop_pos: Vector3 = player.global_position + offset
	drop_pos.y = 0.0

	if is_instance_valid(_active_supply_pickup):
		_active_supply_pickup.queue_free()

	var p := LootPickup.new()
	p.loot_type = "supply_crate"
	p.position = drop_pos
	_world_node.add_child(p)
	p.add_child(_build_sky_beacon(Color(0.26, 0.96, 1.0), 28.0, 0.38))
	_active_supply_pickup = p

	_supply_count += 1
	var dir_label: String = _get_compass_direction(offset)
	GameState.side_mission = {
		"id": "supply_%d" % _supply_count,
		"title": "Supply Drop Contract",
		"compass": "%s • %dm" % [dir_label, int(dist)],
		"target": drop_pos,
		"reward": "+18 Scrap, Ammo & Medkit"
	}

	GameState.push_notification("SUPPLY DROP (%s, %dm)!" % [dir_label, int(dist)], Color(0.3, 0.98, 0.95))
	# Alert nearby zombies to keep supply runs tense
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D and z.global_position.distance_to(drop_pos) < 52.0 and z.has_method("hear_noise"):
			z.hear_noise(drop_pos, 52.0)


func _get_compass_direction(delta: Vector3) -> String:
	var ns: String = "N" if delta.z < -0.25 * absf(delta.x) else ("S" if delta.z > 0.25 * absf(delta.x) else "")
	var ew: String = "E" if delta.x > 0.25 * absf(delta.z) else ("W" if delta.x < -0.25 * absf(delta.z) else "")
	var res: String = ns + ew
	return res if res != "" else "N"
