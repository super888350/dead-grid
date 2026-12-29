class_name WorldManager
extends Node3D
## Expanding procedural city & highway grid with district variation, environmental storytelling, landmark compounds, loot, vehicles & smart horde spawning.

const CHUNK_SIZE := 56.0
const VIEW_RADIUS := 2 # 5x5 chunks streamed around player (~280m view)
const ROAD_WIDTH := 14.0
const MAX_ZOMBIES := 28

const LANDMARKS := {
	Vector2i(0, 0): "gas_station",
	Vector2i(0, -2): "hospital",
	Vector2i(2, 0): "police",
	Vector2i(-2, 2): "overpass",
	Vector2i(2, -2): "radio_tower",
	Vector2i(0, -4): "extraction"
}

var _chunks: Dictionary = {}
var _player: Node3D
var _last_chunk := Vector2i(999, 999)
var _spawn_timer: float = 1.5
var _beacon_timer: float = 0.0
var _dropped_bag_node: LootPickup = null

# Cached shared materials for fast chunk streaming
var _downtown_mats: Array[Material] = []
var _suburban_mats: Array[Material] = []
var _industrial_mats: Array[Material] = []
var _sidewalk_mat: Material
var _window_warm_mat: Material
var _window_cool_mat: Material
var _stripe_mat: Material
var _crosswalk_mat: Material
var _concrete_mat: Material
var _dark_metal_mat: Material
var _rust_mat: Material
var _wood_mat: Material
var _hazard_yellow_mat: Material
var _cone_orange_mat: Material
var _dumpster_green_mat: Material
var _bark_mat: Material
var _foliage_mat: Material
var _sign_green_mat: Material
var _awning_mats: Array[Material] = []
var _materials_ready: bool = false


func _ready() -> void:
	_init_materials()
	GameState.player_died.connect(_on_player_died)


func _init_materials() -> void:
	if _materials_ready:
		return
	_materials_ready = true

	_sidewalk_mat = MeshFactory.make_cel_material(Color(0.32, 0.33, 0.36), 0.9, Color.BLACK, 0.0, 0.0)
	_window_warm_mat = MeshFactory.make_cel_material(Color(0.95, 0.78, 0.42), 0.2, Color(0.98, 0.74, 0.32), 1.15, 0.0)
	_window_cool_mat = MeshFactory.make_cel_material(Color(0.54, 0.84, 0.96), 0.2, Color(0.32, 0.78, 0.95), 0.95, 0.0)
	_stripe_mat = MeshFactory.make_cel_material(Color(0.86, 0.72, 0.26), 0.7, Color.BLACK, 0.0, 0.0)
	_crosswalk_mat = MeshFactory.make_cel_material(Color(0.76, 0.78, 0.8), 0.82, Color.BLACK, 0.0, 0.0)
	_concrete_mat = MeshFactory.make_cel_material(Color(0.52, 0.51, 0.49), 0.9, Color.BLACK, 0.0, 0.024)
	_dark_metal_mat = MeshFactory.make_cel_material(Color(0.2, 0.22, 0.26), 0.6, Color.BLACK, 0.0, 0.022)
	_rust_mat = MeshFactory.make_cel_material(Color(0.52, 0.31, 0.22), 0.84, Color.BLACK, 0.0, 0.024)
	_wood_mat = MeshFactory.make_cel_material(Color(0.48, 0.35, 0.22), 0.9, Color.BLACK, 0.0, 0.02)
	_hazard_yellow_mat = MeshFactory.make_cel_material(Color(0.94, 0.74, 0.16), 0.52, Color(0.7, 0.5, 0.08), 0.35, 0.018)
	_cone_orange_mat = MeshFactory.make_cel_material(Color(0.95, 0.38, 0.12), 0.55, Color(0.8, 0.28, 0.08), 0.35, 0.016)
	_dumpster_green_mat = MeshFactory.make_cel_material(Color(0.2, 0.38, 0.26), 0.76, Color.BLACK, 0.0, 0.024)
	_bark_mat = MeshFactory.make_cel_material(Color(0.28, 0.22, 0.18), 0.94, Color.BLACK, 0.0, 0.02)
	_foliage_mat = MeshFactory.make_cel_material(Color(0.32, 0.36, 0.22), 0.9, Color.BLACK, 0.0, 0.022)
	_sign_green_mat = MeshFactory.make_cel_material(Color(0.14, 0.42, 0.28), 0.52, Color(0.08, 0.22, 0.14), 0.25, 0.02)

	var d_idx: int = 0
	for col in [Color(0.31, 0.35, 0.41), Color(0.28, 0.31, 0.36), Color(0.36, 0.35, 0.4), Color(0.24, 0.29, 0.35)]:
		_downtown_mats.append(MeshFactory.make_facade_material(col, 0.34, d_idx % 2 == 0, 10 + d_idx))
		d_idx += 1
	var s_idx: int = 0
	for col in [Color(0.48, 0.43, 0.37), Color(0.44, 0.36, 0.32), Color(0.52, 0.46, 0.39), Color(0.39, 0.42, 0.38)]:
		_suburban_mats.append(MeshFactory.make_facade_material(col, 0.26, true, 30 + s_idx))
		s_idx += 1
	var i_idx: int = 0
	for col in [Color(0.35, 0.34, 0.33), Color(0.4, 0.35, 0.3), Color(0.31, 0.33, 0.34), Color(0.43, 0.39, 0.35)]:
		_industrial_mats.append(MeshFactory.make_facade_material(col, 0.16, true, 50 + i_idx))
		i_idx += 1

	for col in [Color(0.68, 0.22, 0.2), Color(0.2, 0.44, 0.54), Color(0.66, 0.46, 0.18), Color(0.24, 0.46, 0.32)]:
		_awning_mats.append(MeshFactory.make_cel_material(col, 0.78, Color.BLACK, 0.0, 0.02))


func set_player(player: Node3D) -> void:
	_init_materials()
	_player = player
	_update_chunks()
	_spawn_dropped_bag_if_needed()


func _process(delta: float) -> void:
	if _player == null:
		return
	_update_chunks()

	# Flicker ambulance emergency beacons
	_beacon_timer += delta * 6.5
	for b in get_tree().get_nodes_in_group("emergency_beacons"):
		if b is OmniLight3D:
			b.light_energy = 5.5 if sin(_beacon_timer) > 0.0 else 0.7

	# Pulse extraction helipad flares
	for f in get_tree().get_nodes_in_group("extraction_flares"):
		if f is OmniLight3D:
			f.light_energy = 3.2 + sin(_beacon_timer * 1.4 + f.position.x) * 1.4

	# Dynamic zombie population scaled by Day/Night
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		var is_n: bool = GameState.is_night()
		_spawn_timer = 2.4 if is_n else 4.6
		var cap: int = MAX_ZOMBIES if is_n else int(float(MAX_ZOMBIES) * 0.65)
		if get_tree().get_nodes_in_group("zombies").size() < cap:
			_spawn_zombie_near_player(is_n)


func _get_district(coord: Vector2i) -> String:
	if absi(coord.x) <= 1 and coord.y <= 0 and coord.y >= -3:
		return "downtown"
	if coord.x >= 1 or coord.y <= -3:
		return "industrial"
	return "suburban"


func _update_chunks() -> void:
	var cx: int = int(floor((_player.global_position.x + CHUNK_SIZE * 0.5) / CHUNK_SIZE))
	var cz: int = int(floor((_player.global_position.z + CHUNK_SIZE * 0.5) / CHUNK_SIZE))
	var cur := Vector2i(cx, cz)
	if cur == _last_chunk:
		return
	_last_chunk = cur

	var keep: Dictionary = {}
	for dx in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
		for dz in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
			var coord := Vector2i(cx + dx, cz + dz)
			keep[coord] = true
			if not _chunks.has(coord):
				_chunks[coord] = _build_chunk(coord)

	var to_remove: Array = []
	for coord in _chunks:
		if not keep.has(coord):
			to_remove.append(coord)
	for coord in to_remove:
		var node: Node3D = _chunks[coord]
		if is_instance_valid(node):
			node.queue_free()
		_chunks.erase(coord)


func _build_chunk(coord: Vector2i) -> Node3D:
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [coord.x, coord.y]
	chunk.position = Vector3(float(coord.x) * CHUNK_SIZE, 0.0, float(coord.y) * CHUNK_SIZE)
	add_child(chunk)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(coord.x * 73856093, coord.y * 19349663))
	var district: String = _get_district(coord)
	var is_artery_ns: bool = coord.x == 0
	var is_artery_ew: bool = coord.y == 0

	# Base ground plane (wet asphalt road grid)
	var ground := MeshInstance3D.new()
	var plane := BoxMesh.new()
	plane.size = Vector3(CHUNK_SIZE, 0.2, CHUNK_SIZE)
	ground.mesh = plane
	ground.material_override = MeshFactory.get_road_material()
	ground.position = Vector3(0.0, -0.1, 0.0)
	chunk.add_child(ground)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box_sh := BoxShape3D.new()
	box_sh.size = Vector3(CHUNK_SIZE, 0.2, CHUNK_SIZE)
	cs.shape = box_sh
	sb.add_child(cs)
	ground.add_child(sb)

	# Road dashes & crosswalk zebra stripes for crisp intersection readability
	for i in [-22.0, -14.0, 14.0, 22.0]:
		MeshFactory.add_box(chunk, Vector3(0.32, 0.02, 3.6), Vector3(0.0, 0.01, i), _stripe_mat)
		MeshFactory.add_box(chunk, Vector3(3.6, 0.02, 0.32), Vector3(i, 0.01, 0.0), _stripe_mat)

	for s in [-5.0, -3.0, -1.0, 1.0, 3.0, 5.0]:
		MeshFactory.add_box(chunk, Vector3(0.85, 0.02, 2.2), Vector3(s, 0.012, -8.2), _crosswalk_mat)
		MeshFactory.add_box(chunk, Vector3(0.85, 0.02, 2.2), Vector3(s, 0.012, 8.2), _crosswalk_mat)
		MeshFactory.add_box(chunk, Vector3(2.2, 0.02, 0.85), Vector3(-8.2, 0.012, s), _crosswalk_mat)
		MeshFactory.add_box(chunk, Vector3(2.2, 0.02, 0.85), Vector3(8.2, 0.012, s), _crosswalk_mat)

	# Sidewalk pads at four corners
	var quad_size: float = (CHUNK_SIZE - ROAD_WIDTH) * 0.5
	var offset: float = (ROAD_WIDTH + quad_size) * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MeshFactory.add_box(chunk, Vector3(quad_size, 0.16, quad_size), Vector3(sx * offset, 0.08, sz * offset), _sidewalk_mat)

	# Streetlamps at opposing corners
	for sx in [-1.0, 1.0]:
		var lamp: Node3D = MeshFactory.build_streetlamp()
		lamp.position = Vector3(sx * (ROAD_WIDTH * 0.5 + 1.0), 0.0, -sx * (ROAD_WIDTH * 0.5 + 1.0))
		lamp.rotation.y = 0.0 if sx > 0.0 else PI
		chunk.add_child(lamp)

	# Highway artery guardrails & overhead gantry arches for dramatic leading lines
	if is_artery_ns and coord != Vector2i(0, 0) and coord != Vector2i(0, -4):
		_add_guardrail(chunk, Vector3(-ROAD_WIDTH * 0.5 - 0.35, 0.0, -18.5), 11.0, 0.0)
		_add_guardrail(chunk, Vector3(ROAD_WIDTH * 0.5 + 0.35, 0.0, 18.5), 11.0, 0.0)
		if absi(coord.y) % 2 == 1:
			_add_highway_arch(chunk, Vector3(0.0, 0.0, -19.0), 0.0)
	if is_artery_ew and coord != Vector2i(0, 0) and coord != Vector2i(2, 0):
		_add_guardrail(chunk, Vector3(-18.5, 0.0, ROAD_WIDTH * 0.5 + 0.35), 11.0, PI * 0.5)
		_add_guardrail(chunk, Vector3(18.5, 0.0, -ROAD_WIDTH * 0.5 - 0.35), 11.0, PI * 0.5)
		if absi(coord.x) % 2 == 1:
			_add_highway_arch(chunk, Vector3(19.0, 0.0, 0.0), PI * 0.5)

	if LANDMARKS.has(coord):
		var lm: String = str(LANDMARKS[coord])
		_populate_landmark(chunk, lm, rng)
		return chunk

	# Procedural city blocks styled by district
	var mat_pool: Array[Material] = _downtown_mats if district == "downtown" else (_industrial_mats if district == "industrial" else _suburban_mats)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			if rng.randf() < 0.86:
				var w: float = rng.randf_range(9.0, 15.0)
				var d: float = rng.randf_range(9.0, 15.0)
				var h: float = 12.0
				match district:
					"downtown":
						h = rng.randf_range(12.0, 27.0)
					"industrial":
						h = rng.randf_range(7.5, 15.5)
					_:
						h = rng.randf_range(6.0, 12.5)
				var bmat: Material = mat_pool[rng.randi() % mat_pool.size()]
				var bpos := Vector3(sx * offset, h * 0.5, sz * offset)
				MeshFactory.add_box(chunk, Vector3(w, h, d), bpos, bmat, Vector3.ZERO, true)
				# Roof parapet rim
				MeshFactory.add_box(chunk, Vector3(w + 0.4, 0.55, d + 0.4), Vector3(bpos.x, h + 0.2, bpos.z), _dark_metal_mat)

				# Multi-band lit windows (warm amber + occasional cool office cyan)
				var band_count: int = 2 if h > 14.0 else 1
				for bi in range(band_count):
					if rng.randf() < 0.78:
						var wy: float = lerpf(3.2, h - 2.2, (float(bi) + 0.45) / float(band_count))
						var wmat: Material = _window_cool_mat if (district == "downtown" and rng.randf() < 0.35) else _window_warm_mat
						MeshFactory.add_box(chunk, Vector3(w + 0.14, 0.65, minf(d - 2.0, 4.2)), Vector3(bpos.x, wy, bpos.z), wmat)
						if rng.randf() < 0.55:
							MeshFactory.add_box(chunk, Vector3(minf(w - 2.0, 4.2), 0.65, d + 0.14), Vector3(bpos.x, wy, bpos.z), wmat)

				# Storefront awning facing the road
				if rng.randf() < 0.62:
					var amat: Material = _awning_mats[rng.randi() % _awning_mats.size()]
					var awning_z: float = bpos.z - sz * (d * 0.5 + 0.85)
					MeshFactory.add_box(chunk, Vector3(minf(w - 2.0, 6.2), 0.28, 1.8), Vector3(bpos.x, 3.3, awning_z), amat, Vector3(sz * 0.24, 0.0, 0.0))

				# Rooftop clutter: AC unit, water tower, or billboard
				var roof_roll: float = rng.randf()
				if district == "industrial" and roof_roll < 0.32:
					_add_water_tower(chunk, Vector3(bpos.x + rng.randf_range(-1.8, 1.8), h + 0.45, bpos.z + rng.randf_range(-1.8, 1.8)))
				elif district == "downtown" and roof_roll < 0.24:
					_add_billboard(chunk, Vector3(bpos.x, h + 0.45, bpos.z - sz * (d * 0.3)), 0.0 if sz > 0.0 else PI)
				elif roof_roll < 0.72:
					_add_ac_unit(chunk, Vector3(bpos.x + rng.randf_range(-2.2, 2.2), h + 0.45, bpos.z + rng.randf_range(-2.2, 2.2)))
			else:
				# Open lot vignette: dead trees + rubble or barricade
				_add_dead_tree(chunk, Vector3(sx * offset + rng.randf_range(-3.0, 3.0), 0.16, sz * offset + rng.randf_range(-3.0, 3.0)), rng)
				_add_rubble_pile(chunk, Vector3(sx * offset + rng.randf_range(-4.0, 4.0), 0.16, sz * offset + rng.randf_range(-4.0, 4.0)))

	# Environmental storytelling props along sidewalks
	_scatter_street_props(chunk, district, rng)

	# Occasional parked wreck / ambulance near crashed barriers
	if rng.randf() < 0.58:
		var is_amb: bool = rng.randf() < 0.26
		var veh: Node3D = MeshFactory.build_ambulance() if is_amb else MeshFactory.build_pickup_truck(false)
		var vx: float = rng.randf_range(-4.2, 4.2)
		var vz: float = rng.randf_range(-16.0, 16.0)
		veh.position = Vector3(vx, 0.0, vz)
		veh.rotation.y = rng.randf_range(-0.42, 0.42) + (0.0 if rng.randf() < 0.5 else PI)
		chunk.add_child(veh)
		if is_amb:
			var b: Node = veh.find_child("EmergencyBeacon", true, false)
			if b:
				b.add_to_group("emergency_beacons")
		# Micro-vignette: cones next to stalled wreck
		_add_traffic_cone(chunk, Vector3(vx + 2.1, 0.0, vz + 2.4))
		_add_traffic_cone(chunk, Vector3(vx - 1.8, 0.0, vz - 2.6))

	# Procedural loot pickups along sidewalks
	var loot_count: int = rng.randi_range(1, 3)
	for i in range(loot_count):
		var lt: Dictionary = _pick_random_loot(rng)
		var p := LootPickup.new()
		p.loot_type = str(lt["type"])
		p.amount = int(lt["amount"])
		p.position = Vector3(rng.randf_range(-12.0, 12.0), 0.0, rng.randf_range(-12.0, 12.0))
		if absf(p.position.x) < 4.0 and absf(p.position.z) < 4.0:
			p.position.x += 9.0
		chunk.add_child(p)

	return chunk


func _scatter_street_props(chunk: Node3D, district: String, rng: RandomNumberGenerator) -> void:
	# Corner jersey barriers & cones
	if rng.randf() < 0.65:
		var sx: float = -1.0 if rng.randf() < 0.5 else 1.0
		var sz: float = -1.0 if rng.randf() < 0.5 else 1.0
		_add_jersey_barrier(chunk, Vector3(sx * 9.5, 0.16, sz * 11.2), rng.randf_range(-0.25, 0.25))
		_add_traffic_cone(chunk, Vector3(sx * 7.8, 0.0, sz * 10.6))

	# Alley dumpster
	if rng.randf() < 0.58:
		var dx: float = 10.5 if rng.randf() < 0.5 else -10.5
		_add_dumpster(chunk, Vector3(dx, 0.16, rng.randf_range(10.0, 15.0) * (-1.0 if rng.randf() < 0.5 else 1.0)), rng.randf_range(-0.18, 0.18))

	# Dead trees & scrub bushes (stronger in suburban district)
	var tree_count: int = 2 if district == "suburban" else 1
	for t in range(tree_count):
		if rng.randf() < 0.72:
			var tx: float = (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(9.2, 13.5)
			var tz: float = (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(9.2, 13.5)
			_add_dead_tree(chunk, Vector3(tx, 0.16, tz), rng)

	# Road barricade or skewed stop sign
	if rng.randf() < 0.45:
		_add_barricade(chunk, Vector3(rng.randf_range(-5.0, 5.0), 0.0, 22.0 if rng.randf() < 0.5 else -22.0), rng.randf_range(-0.3, 0.3))
	if rng.randf() < 0.62:
		_add_road_sign(chunk, Vector3(-8.4, 0.16, -8.4), rng.randf_range(-0.22, 0.22))
	if district == "industrial" and rng.randf() < 0.55:
		_add_oil_drum(chunk, Vector3(rng.randf_range(9.5, 13.0), 0.16, rng.randf_range(-13.0, -9.5)), false)
		if rng.randf() < 0.5:
			_add_oil_drum(chunk, Vector3(11.4, 0.16, -10.8), true)


func _populate_landmark(chunk: Node3D, kind: String, rng: RandomNumberGenerator) -> void:
	match kind:
		"gas_station":
			var gs: Node3D = MeshFactory.build_gas_station()
			gs.position = Vector3(-5.0, 0.0, -5.0)
			chunk.add_child(gs)
			# Iconic Ambulance across the intersection
			var amb: Node3D = MeshFactory.build_ambulance()
			amb.position = Vector3(11.0, 0.0, -7.0)
			amb.rotation.y = -0.65
			chunk.add_child(amb)
			var b: Node = amb.find_child("EmergencyBeacon", true, false)
			if b:
				b.add_to_group("emergency_beacons")
			# Starter Drivable Pickup Truck!
			var truck := VehicleController.new()
			truck.name = "StarterPickup"
			truck.position = Vector3(-9.5, 0.0, 6.5)
			truck.rotation.y = -0.4
			chunk.add_child(truck)
			# Starter Workbench marker near the gas station
			var wb_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.18, 0.24, 0.3), 0.55, Color.BLACK, 0.0, 0.015)
			var wb_trim: ShaderMaterial = MeshFactory.make_cel_material(Color(0.16, 0.78, 0.94), 0.2, Color(0.14, 0.76, 0.92), 0.9, 0.0)
			var wb: MeshInstance3D = MeshFactory.add_box(chunk, Vector3(1.9, 0.95, 1.0), Vector3(-6.0, 0.48, -2.5), wb_mat, Vector3.ZERO, true)
			MeshFactory.add_box(wb, Vector3(2.0, 0.1, 1.1), Vector3(0.0, 0.48, 0.0), _wood_mat)
			MeshFactory.add_box(wb, Vector3(1.85, 0.06, 0.08), Vector3(0.0, 0.42, 0.54), wb_trim)
			wb.add_to_group("workbenches")
			# Gas station perimeter storytelling (leave center & truck lane wide open!)
			_add_jersey_barrier(chunk, Vector3(-16.5, 0.16, -1.0), 0.18)
			_add_jersey_barrier(chunk, Vector3(-16.5, 0.16, 4.0), -0.1)
			_add_dumpster(chunk, Vector3(-16.0, 0.16, -11.5), 0.08)
			_add_oil_drum(chunk, Vector3(-14.2, 0.16, -11.8), false)
			_add_oil_drum(chunk, Vector3(-13.4, 0.16, -10.9), true)
			_add_barricade(chunk, Vector3(14.5, 0.0, 9.5), -0.45)
			_add_traffic_cone(chunk, Vector3(7.6, 0.0, -3.5))
			_add_traffic_cone(chunk, Vector3(-2.5, 0.0, 10.5))
			_add_dead_tree(chunk, Vector3(18.0, 0.16, 16.0), rng)
			_add_dead_tree(chunk, Vector3(-19.0, 0.16, 18.0), rng)
			_add_road_sign(chunk, Vector3(8.5, 0.16, 8.5), 0.12)
			# Starter loot crates
			for item in [
				{"type": "ammo_556", "amount": 24, "pos": Vector3(-3.0, 0.0, 6.0)},
				{"type": "medkit", "amount": 1, "pos": Vector3(6.5, 0.0, 5.0)},
				{"type": "fuel", "amount": 1, "pos": Vector3(-13.0, 0.0, 2.0)},
				{"type": "weapon_smg", "amount": 1, "pos": Vector3(12.0, 0.0, 6.0)}
			]:
				var lp := LootPickup.new()
				lp.loot_type = str(item["type"])
				lp.amount = int(item["amount"])
				lp.position = item["pos"]
				chunk.add_child(lp)

		"hospital":
			var hosp: Node3D = MeshFactory.build_landmark_building("hospital")
			hosp.position = Vector3(0.0, 0.0, -10.0)
			chunk.add_child(hosp)
			# Triage canopy tent & quarantine barrier line
			var tent_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.84, 0.86, 0.88), 0.78, Color.BLACK, 0.0, 0.025)
			var red_stripe: ShaderMaterial = MeshFactory.make_cel_material(Color(0.92, 0.2, 0.18), 0.4, Color(0.85, 0.18, 0.14), 1.2, 0.0)
			MeshFactory.add_box(chunk, Vector3(7.5, 0.35, 5.5), Vector3(-10.5, 3.1, 10.5), tent_mat)
			MeshFactory.add_box(chunk, Vector3(7.6, 0.22, 0.6), Vector3(-10.5, 3.2, 13.0), red_stripe)
			for tx in [-13.8, -7.2]:
				for tz in [8.2, 12.8]:
					MeshFactory.add_box(chunk, Vector3(0.22, 3.1, 0.22), Vector3(tx, 1.55, tz), _dark_metal_mat)
			# Parked ambulance with flashing beacon
			var amb: Node3D = MeshFactory.build_ambulance()
			amb.position = Vector3(10.5, 0.0, 10.0)
			amb.rotation.y = 0.55
			chunk.add_child(amb)
			var b: Node = amb.find_child("EmergencyBeacon", true, false)
			if b:
				b.add_to_group("emergency_beacons")
			_add_jersey_barrier(chunk, Vector3(-5.0, 0.0, 16.0), 0.05)
			_add_jersey_barrier(chunk, Vector3(5.0, 0.0, 16.0), -0.05)
			_add_traffic_cone(chunk, Vector3(-1.5, 0.0, 15.8))
			_add_traffic_cone(chunk, Vector3(1.5, 0.0, 15.8))
			_spawn_landmark_loot(chunk, rng, ["medkit", "water", "ammo_556"])

		"police":
			var pol: Node3D = MeshFactory.build_landmark_building("police")
			pol.position = Vector3(0.0, 0.0, -10.0)
			chunk.add_child(pol)
			var truck2 := VehicleController.new()
			truck2.position = Vector3(-12.0, 0.0, 6.0)
			chunk.add_child(truck2)
			# Police barricade perimeter + flashing blue light
			_add_jersey_barrier(chunk, Vector3(-6.0, 0.0, 12.0), 0.12)
			_add_jersey_barrier(chunk, Vector3(6.0, 0.0, 12.0), -0.12)
			_add_barricade(chunk, Vector3(0.0, 0.0, 12.4), 0.0)
			_add_traffic_cone(chunk, Vector3(9.2, 0.0, 11.2))
			_add_traffic_cone(chunk, Vector3(-9.2, 0.0, 11.2))
			var blue_light := OmniLight3D.new()
			blue_light.light_color = Color(0.22, 0.58, 1.0)
			blue_light.light_energy = 4.2
			blue_light.omni_range = 16.0
			blue_light.position = Vector3(0.0, 2.5, 11.5)
			blue_light.add_to_group("emergency_beacons")
			chunk.add_child(blue_light)
			_spawn_landmark_loot(chunk, rng, ["ammo_shells", "ammo_556", "throwable"])

		"overpass":
			var op: Node3D = MeshFactory.build_landmark_building("overpass")
			chunk.add_child(op)
			_add_rubble_pile(chunk, Vector3(-3.5, 0.0, 8.5))
			_add_rubble_pile(chunk, Vector3(4.0, 0.0, -7.5))
			_add_barricade(chunk, Vector3(0.0, 0.0, 13.5), 0.25)
			_add_traffic_cone(chunk, Vector3(-5.0, 0.0, 12.5))
			_add_traffic_cone(chunk, Vector3(5.0, 0.0, 12.5))
			var wreck: Node3D = MeshFactory.build_pickup_truck(false)
			wreck.position = Vector3(8.5, 0.0, 11.0)
			wreck.rotation.y = 0.9
			chunk.add_child(wreck)
			_spawn_landmark_loot(chunk, rng, ["fuel", "scrap", "throwable"])

		"radio_tower":
			var rt: Node3D = MeshFactory.build_landmark_building("radio_tower")
			chunk.add_child(rt)
			# Fenced compound perimeter posts & rails
			for fx in [-12.0, 12.0]:
				for fz in [-12.0, 0.0, 12.0]:
					MeshFactory.add_box(chunk, Vector3(0.32, 2.8, 0.32), Vector3(fx, 1.4, fz), _dark_metal_mat, Vector3.ZERO, true)
				MeshFactory.add_box(chunk, Vector3(0.14, 0.18, 24.0), Vector3(fx, 2.3, 0.0), _dark_metal_mat)
				MeshFactory.add_box(chunk, Vector3(0.14, 0.18, 24.0), Vector3(fx, 1.3, 0.0), _dark_metal_mat)
			_add_ac_unit(chunk, Vector3(-7.0, 0.0, 6.0))
			_add_traffic_cone(chunk, Vector3(-4.5, 0.0, 12.5))
			_add_traffic_cone(chunk, Vector3(4.5, 0.0, 12.5))
			_spawn_landmark_loot(chunk, rng, ["scrap", "ammo_556", "medkit"])

		"extraction":
			var ex: Node3D = MeshFactory.build_landmark_building("extraction")
			chunk.add_child(ex)
			# Pulsing green/amber extraction flare circle
			var flare_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.28, 1.0, 0.52), 0.1, Color(0.22, 1.0, 0.45), 4.2, 0.0)
			for i in range(8):
				var ang: float = float(i) * TAU / 8.0
				var fp := Vector3(cos(ang) * 10.2, 0.38, sin(ang) * 10.2)
				MeshFactory.add_cyl(chunk, 0.2, 0.26, 0.52, fp, flare_mat, 8)
				if i % 2 == 0:
					var fl := OmniLight3D.new()
					fl.light_color = Color(0.25, 1.0, 0.48)
					fl.light_energy = 3.2
					fl.omni_range = 10.0
					fl.position = fp + Vector3(0.0, 0.8, 0.0)
					fl.add_to_group("extraction_flares")
					chunk.add_child(fl)
			_add_jersey_barrier(chunk, Vector3(-13.5, 0.0, 6.0), 0.35)
			_add_jersey_barrier(chunk, Vector3(13.5, 0.0, 6.0), -0.35)
			_spawn_landmark_loot(chunk, rng, ["medkit", "ammo_556", "ammo_shells"])

		_:
			var lm_node: Node3D = MeshFactory.build_landmark_building(kind)
			chunk.add_child(lm_node)
			_spawn_landmark_loot(chunk, rng, ["ammo_556", "medkit", "scrap"])


func _spawn_landmark_loot(chunk: Node3D, rng: RandomNumberGenerator, guaranteed_types: Array) -> void:
	for i in range(guaranteed_types.size()):
		var lt: String = str(guaranteed_types[i])
		var lp := LootPickup.new()
		lp.loot_type = lt
		lp.amount = 24 if lt == "ammo_556" else (8 if lt == "ammo_shells" else (14 if lt == "scrap" else 1))
		lp.position = Vector3(float(i - 1) * 4.5 + rng.randf_range(-1.2, 1.2), 0.0, rng.randf_range(7.0, 14.0))
		chunk.add_child(lp)


# --- Low-poly prop builders (delegating to MeshFactory rich builders) ---

func _add_barricade(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_barricade(3.2, true)
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_jersey_barrier(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_jersey_barrier(3.2, true)
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_dumpster(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_dumpster(Color(0.18, 0.34, 0.24))
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_dead_tree(parent: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var n: Node3D = MeshFactory.build_dead_tree(rng.randi())
	n.position = pos
	n.rotation.y = rng.randf() * TAU
	parent.add_child(n)


func _add_rubble_pile(parent: Node3D, pos: Vector3) -> void:
	var n: Node3D = MeshFactory.build_rubble_pile(1.0)
	n.position = pos
	parent.add_child(n)


func _add_traffic_cone(parent: Node3D, pos: Vector3) -> void:
	var n: Node3D = MeshFactory.build_traffic_cone()
	n.position = pos
	parent.add_child(n)


func _add_road_sign(parent: Node3D, pos: Vector3, tilt: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.z = tilt
	parent.add_child(n)
	MeshFactory.add_cyl(n, 0.055, 0.065, 3.0, Vector3(0.0, 1.5, 0.0), _dark_metal_mat, 6)
	MeshFactory.add_box(n, Vector3(0.85, 0.85, 0.08), Vector3(0.0, 2.95, 0.0), _hazard_yellow_mat, Vector3(0.0, 0.0, 0.78))


func _add_ac_unit(parent: Node3D, pos: Vector3) -> void:
	var n: Node3D = MeshFactory.build_ac_unit()
	n.position = pos
	parent.add_child(n)


func _add_water_tower(parent: Node3D, pos: Vector3) -> void:
	var n: Node3D = MeshFactory.build_water_tower()
	n.position = pos
	parent.add_child(n)


func _add_billboard(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var variant: int = int(absf(pos.x + pos.z)) % 3
	var n: Node3D = MeshFactory.build_billboard(variant)
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_oil_drum(parent: Node3D, pos: Vector3, tipped: bool = false) -> void:
	var col: Color = Color(0.68, 0.22, 0.18) if not tipped else Color(0.24, 0.34, 0.44)
	var n: Node3D = MeshFactory.build_oil_drum(col, tipped)
	n.position = pos
	n.rotation.y = float(int(absf(pos.x * 3.0 + pos.z * 7.0)) % 6)
	parent.add_child(n)


func _add_guardrail(parent: Node3D, pos: Vector3, length: float, rot_y: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)
	MeshFactory.add_box(n, Vector3(0.16, 0.28, length), Vector3(0.0, 0.72, 0.0), _concrete_mat, Vector3.ZERO, true)
	for pz in [-length * 0.42, 0.0, length * 0.42]:
		MeshFactory.add_box(n, Vector3(0.14, 0.8, 0.14), Vector3(0.0, 0.4, pz), _dark_metal_mat)


func _add_highway_arch(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)
	var span: float = ROAD_WIDTH + 2.2
	MeshFactory.add_box(n, Vector3(0.55, 7.6, 0.55), Vector3(-span * 0.5, 3.8, 0.0), _dark_metal_mat, Vector3.ZERO, true)
	MeshFactory.add_box(n, Vector3(0.55, 7.6, 0.55), Vector3(span * 0.5, 3.8, 0.0), _dark_metal_mat, Vector3.ZERO, true)
	MeshFactory.add_box(n, Vector3(span + 0.8, 0.45, 0.45), Vector3(0.0, 7.4, 0.0), _dark_metal_mat)
	MeshFactory.add_box(n, Vector3(6.8, 1.55, 0.28), Vector3(0.0, 7.35, 0.28), _sign_green_mat)
	MeshFactory.add_box(n, Vector3(5.2, 0.24, 0.32), Vector3(0.0, 7.35, 0.3), _crosswalk_mat)


func _pick_random_loot(rng: RandomNumberGenerator) -> Dictionary:
	var r: float = rng.randf()
	if r < 0.24: return {"type": "ammo_556", "amount": 20}
	if r < 0.42: return {"type": "ammo_9mm", "amount": 22}
	if r < 0.56: return {"type": "ammo_shells", "amount": 6}
	if r < 0.68: return {"type": "medkit", "amount": 1}
	if r < 0.78: return {"type": "food", "amount": 1}
	if r < 0.87: return {"type": "water", "amount": 1}
	if r < 0.93: return {"type": "scrap", "amount": rng.randi_range(8, 16)}
	if r < 0.97: return {"type": "fuel", "amount": 1}
	return {"type": "throwable", "amount": 1}


func _spawn_zombie_near_player(is_night: bool) -> void:
	var angle: float = randf() * TAU
	var dist: float = randf_range(26.0, 52.0)
	var base_pos: Vector3 = _player.global_position + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
	base_pos.y = 0.0
	# Keep safe immediate bubble right inside Gas Station safehouse during daytime
	if not is_night and base_pos.distance_to(GameState.safehouse_pos) < 22.0:
		return

	# Check proximity to outer landmarks for themed clusters
	var nearest_lm: String = ""
	var dist_from_origin: float = base_pos.length()
	for coord in LANDMARKS:
		var lm_pos := Vector3(float(coord.x) * CHUNK_SIZE, 0.0, float(coord.y) * CHUNK_SIZE)
		if base_pos.distance_to(lm_pos) < 34.0:
			nearest_lm = str(LANDMARKS[coord])
			break

	var current_count: int = get_tree().get_nodes_in_group("zombies").size()
	var cap: int = MAX_ZOMBIES if is_night else int(float(MAX_ZOMBIES) * 0.65)
	var cluster_size: int = 1
	if (is_night and randf() < 0.42) or (nearest_lm != "" and nearest_lm != "gas_station" and randf() < 0.55):
		cluster_size = mini(3, maxi(1, cap - current_count))

	for i in range(cluster_size):
		var jitter := Vector3(randf_range(-3.2, 3.2), 0.0, randf_range(-3.2, 3.2)) if i > 0 else Vector3.ZERO
		var pos: Vector3 = base_pos + jitter
		var arch: String = _choose_zombie_archetype(is_night, nearest_lm, dist_from_origin)
		var z := ZombieAI.new()
		z.archetype = arch
		z.position = pos
		get_parent().add_child(z)


func _choose_zombie_archetype(is_night: bool, landmark: String, dist_from_origin: float) -> String:
	var roll: float = randf()
	if landmark == "police" and roll < 0.42:
		return "riot"
	if landmark == "overpass" and roll < 0.36:
		return "crawler"
	if landmark == "extraction" and roll < 0.25:
		return "brute"
	if is_night:
		if roll < 0.12: return "brute"
		elif roll < 0.28: return "riot"
		elif roll < 0.60: return "runner"
		elif roll < 0.74: return "crawler"
	else:
		var outer_bonus: float = clampf(dist_from_origin / 220.0, 0.0, 0.12)
		if roll < 0.06 + outer_bonus * 0.5: return "brute"
		elif roll < 0.18 + outer_bonus: return "riot"
		elif roll < 0.34: return "runner"
		elif roll < 0.48: return "crawler"
	return "shambler"


func _on_player_died(death_pos: Vector3) -> void:
	_spawn_dropped_bag_if_needed(death_pos)


func _spawn_dropped_bag_if_needed(override_pos: Vector3 = Vector3.INF) -> void:
	if not GameState.has_dropped_bag:
		return
	if is_instance_valid(_dropped_bag_node):
		_dropped_bag_node.queue_free()
	var bag := LootPickup.new()
	bag.loot_type = "dropped_bag"
	bag.position = GameState.dropped_bag_pos if override_pos == Vector3.INF else override_pos
	get_parent().add_child(bag)
	_dropped_bag_node = bag


func get_landmark_points() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for coord in LANDMARKS:
		out.append({
			"name": LANDMARKS[coord],
			"pos": Vector3(float(coord.x) * CHUNK_SIZE, 0.0, float(coord.y) * CHUNK_SIZE)
		})
	return out
