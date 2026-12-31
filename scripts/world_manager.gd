class_name WorldManager
extends Node3D
## Overgrown Sunset Tokyo open-world grid (Style 4 Anime Cel-Shaded) with 6 handcrafted landmark arenas, explosive hazard barrels, konbini/sakura/bus/utility-pole storytelling & pacing-coupled horde spawning.

const CHUNK_SIZE := 56.0
const VIEW_RADIUS := 2 # 5x5 chunks streamed around player (~280m view)
const ROAD_WIDTH := 14.0
const MAX_ZOMBIES := 28

const ASPHALT_TEX_PATH := "res://assets/textures/anime/asphalt_tokyo.png"
const SIDEWALK_TEX_PATH := "res://assets/textures/anime/sidewalk_tokyo.png"
const FACADE_A_TEX_PATH := "res://assets/textures/anime/facade_tokyo_a.png"
const FACADE_B_TEX_PATH := "res://assets/textures/anime/facade_tokyo_b.png"
const BILLBOARD_TEX_PATH := "res://assets/textures/anime/billboard_tokyo.png"

const LANDMARKS := {
	Vector2i(0, 0): "gas_station",
	Vector2i(0, -2): "hospital",
	Vector2i(2, 0): "police",
	Vector2i(-2, 2): "overpass",
	Vector2i(2, -2): "radio_tower",
	Vector2i(0, -4): "extraction"
}


class ExplosiveBarrel extends StaticBody3D:
	## Shootable/rammable red industrial hazard barrel with smoke telegraph, shockwave blast, and 0.12s chain detonation.
	var hp: float = 35.0
	var _exploded: bool = false
	var _chain_fuse: float = -1.0
	var _chain_source: Vector3 = Vector3.ZERO
	var _glow_mat: ShaderMaterial = null

	func _init() -> void:
		add_to_group("explosive_barrels")
		collision_layer = 1 # World/Environment layer (matches player bullet raycast mask 1|4)
		collision_mask = 0

	func _ready() -> void:
		var cs := CollisionShape3D.new()
		var cyl_sh := CylinderShape3D.new()
		cyl_sh.radius = 0.42
		cyl_sh.height = 1.18
		cs.shape = cyl_sh
		cs.position = Vector3(0.0, 0.59, 0.0)
		add_child(cs)

		var red_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.86, 0.16, 0.16), 0.46, Color(0.55, 0.08, 0.08), 0.22, 0.012)
		var band_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.98, 0.80, 0.20), 0.40, Color(0.75, 0.55, 0.10), 0.30, 0.01)
		var rim_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.18, 0.16, 0.22), 0.52, Color.BLACK, 0.0, 0.011)
		_glow_mat = band_mat

		MeshFactory.add_cyl(self, 0.36, 0.38, 1.12, Vector3(0.0, 0.56, 0.0), red_mat, 12)
		MeshFactory.add_cyl(self, 0.385, 0.385, 0.2, Vector3(0.0, 0.62, 0.0), band_mat, 12)
		MeshFactory.add_cyl(self, 0.4, 0.4, 0.06, Vector3(0.0, 1.12, 0.0), rim_mat, 12)
		MeshFactory.add_cyl(self, 0.4, 0.4, 0.06, Vector3(0.0, 0.06, 0.0), rim_mat, 12)
		MeshFactory.add_cyl(self, 0.09, 0.09, 0.08, Vector3(0.14, 1.16, 0.0), band_mat, 8)

	func _process(delta: float) -> void:
		if _chain_fuse > 0.0 and not _exploded:
			_chain_fuse -= delta
			if _chain_fuse <= 0.0:
				take_damage(100.0, false, _chain_source)

	func arm_chain_fuse(delay: float, source_pos: Vector3) -> void:
		if _exploded or _chain_fuse > 0.0:
			return
		_chain_fuse = maxf(0.04, delay)
		_chain_source = source_pos
		if _glow_mat:
			_glow_mat.set_shader_parameter("emission_energy", 1.2)

	func take_damage(amount: float, _is_headshot: bool = false, _source_pos: Vector3 = Vector3.ZERO) -> void:
		if _exploded:
			return
		hp -= amount
		if hp > 0.0:
			if _glow_mat:
				_glow_mat.set_shader_parameter("emission_energy", 1.1)
			_spawn_burst(global_position + Vector3(0.0, 1.05, 0.0), Color(1.0, 0.72, 0.28), 8, 0.35, 5.5)
			AudioSynth.play("armor_ricochet" if AudioSynth.has_method("play") else "hit", -6.0, 0.12)
			return
		_detonate()

	func _detonate() -> void:
		if _exploded:
			return
		_exploded = true
		remove_from_group("explosive_barrels")
		var origin: Vector3 = global_position
		var world_parent: Node = get_parent()

		AudioSynth.play("explosion", 0.0, 0.08)
		GameState.noise_level = maxf(GameState.noise_level, 98.0)

		_spawn_burst(origin + Vector3(0.0, 0.8, 0.0), Color(1.0, 0.52, 0.18), 22, 0.55, 13.0)
		_spawn_burst(origin + Vector3(0.0, 1.1, 0.0), Color(0.28, 0.22, 0.32), 14, 0.9, 6.0)
		if world_parent and world_parent is Node3D:
			var ring_mat := StandardMaterial3D.new()
			ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ring_mat.albedo_color = Color(1.0, 0.58, 0.24, 0.72)
			var ring := MeshInstance3D.new()
			var rc := CylinderMesh.new()
			rc.top_radius = 1.1
			rc.bottom_radius = 1.35
			rc.height = 0.14
			rc.radial_segments = 16
			rc.material = ring_mat
			ring.mesh = rc
			world_parent.add_child(ring)
			ring.global_position = origin + Vector3(0.0, 0.12, 0.0)
			var tw: Tween = ring.create_tween()
			tw.tween_property(ring, "scale", Vector3(7.2, 0.4, 7.2), 0.26)
			tw.parallel().tween_property(ring_mat, "albedo_color:a", 0.0, 0.28)
			tw.tween_callback(ring.queue_free)

			var flash := OmniLight3D.new()
			flash.light_color = Color(1.0, 0.58, 0.24)
			flash.light_energy = 6.5
			flash.omni_range = 17.0
			world_parent.add_child(flash)
			flash.global_position = origin + Vector3(0.0, 1.8, 0.0)
			var ltw: Tween = flash.create_tween()
			ltw.tween_property(flash, "light_energy", 0.0, 0.28)
			ltw.tween_callback(flash.queue_free)

		for z in get_tree().get_nodes_in_group("zombies"):
			if z is Node3D:
				var d: float = z.global_position.distance_to(origin)
				if d < 9.5 and z.has_method("take_damage"):
					var dmg: float = lerpf(165.0, 48.0, clampf(d / 9.5, 0.0, 1.0))
					z.take_damage(dmg, false, origin)
					if GameState.has_method("emit_hit_confirmed"):
						GameState.emit_hit_confirmed(false, d < 6.0)
				elif d < 65.0 and z.has_method("hear_noise"):
					z.hear_noise(origin, 65.0)

		var player: Node = get_tree().get_first_node_in_group("player")
		if player is Node3D:
			var pd: float = player.global_position.distance_to(origin)
			if pd < 4.8 and GameState.has_method("add_damage"):
				GameState.add_damage(lerpf(28.0, 8.0, clampf(pd / 4.8, 0.0, 1.0)), origin)
			if player.has_method("add_camera_shake") and pd < 28.0:
				player.add_camera_shake(lerpf(0.55, 0.12, pd / 28.0))

		for other in get_tree().get_nodes_in_group("explosive_barrels"):
			if other != self and is_instance_valid(other) and other is Node3D:
				var bd: float = other.global_position.distance_to(origin)
				if bd < 8.8 and other.has_method("arm_chain_fuse"):
					other.arm_chain_fuse(0.12, origin)

		queue_free()

	func _spawn_burst(world_pos: Vector3, col: Color, count: int, life: float, vel: float) -> void:
		var parent_node: Node = get_parent()
		if parent_node == null:
			return
		var p := CPUParticles3D.new()
		p.one_shot = true
		p.explosiveness = 0.92
		p.amount = count
		p.lifetime = life
		p.direction = Vector3(0.0, 1.0, 0.0)
		p.spread = 85.0
		p.initial_velocity_min = vel * 0.45
		p.initial_velocity_max = vel
		p.gravity = Vector3(0.0, -14.0, 0.0)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.24, 0.24, 0.24)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		mesh.material = mat
		p.mesh = mesh
		parent_node.add_child(p)
		p.global_position = world_pos
		p.emitting = true
		var timer: SceneTreeTimer = get_tree().create_timer(life + 0.3)
		timer.timeout.connect(p.queue_free)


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
var _curb_mat: Material
var _park_grass_mat: Material
var _stripe_mat: Material
var _crosswalk_mat: Material
var _concrete_mat: Material
var _dark_metal_mat: Material
var _wire_mat: Material
var _rust_mat: Material
var _wood_mat: Material
var _hazard_yellow_mat: Material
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

	# Configure wet_road.gdshader with painterly sunlit Tokyo asphalt + moss cracks + sakura petals
	var road_mat: ShaderMaterial = MeshFactory.get_road_material()
	if road_mat:
		road_mat.set_shader_parameter("base_color", Color(0.28, 0.27, 0.32))
		road_mat.set_shader_parameter("puddle_color", Color(0.76, 0.64, 0.72))
		road_mat.set_shader_parameter("moss_color", Color(0.28, 0.42, 0.26))
		road_mat.set_shader_parameter("petal_color", Color(1.0, 0.74, 0.84))
		road_mat.set_shader_parameter("uv_scale", 0.14)
		road_mat.set_shader_parameter("moss_amount", 0.30)
		road_mat.set_shader_parameter("petal_amount", 0.45)
		road_mat.set_shader_parameter("wetness", 0.26)
		if ResourceLoader.exists(ASPHALT_TEX_PATH):
			var atex: Texture2D = load(ASPHALT_TEX_PATH) as Texture2D
			if atex:
				road_mat.set_shader_parameter("albedo_tex", atex)
				road_mat.set_shader_parameter("use_texture", true)

	# Sidewalk material with painted pale concrete + iconic yellow tactile strip
	var sw_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.78, 0.76, 0.78), 0.86, Color.BLACK, 0.0, 0.0)
	if ResourceLoader.exists(SIDEWALK_TEX_PATH):
		var stex: Texture2D = load(SIDEWALK_TEX_PATH) as Texture2D
		if stex:
			sw_mat.set_shader_parameter("albedo_tex", stex)
			sw_mat.set_shader_parameter("use_texture", true)
			sw_mat.set_shader_parameter("uv_scale", Vector2(2.0, 2.0))
	_sidewalk_mat = sw_mat

	_curb_mat = MeshFactory.make_cel_material(Color(0.60, 0.58, 0.62), 0.86, Color.BLACK, 0.0, 0.0)
	_park_grass_mat = MeshFactory.make_cel_material(Color(0.32, 0.52, 0.30), 0.90, Color.BLACK, 0.0, 0.0)
	_stripe_mat = MeshFactory.make_cel_material(Color(0.95, 0.86, 0.58), 0.72, Color.BLACK, 0.0, 0.0)
	_crosswalk_mat = MeshFactory.make_cel_material(Color(0.90, 0.88, 0.86), 0.82, Color.BLACK, 0.0, 0.0)
	_concrete_mat = MeshFactory.make_cel_material(Color(0.62, 0.60, 0.64), 0.86, Color.BLACK, 0.0, 0.012)
	_dark_metal_mat = MeshFactory.make_cel_material(Color(0.24, 0.22, 0.28), 0.58, Color.BLACK, 0.0, 0.012)
	_wire_mat = MeshFactory.make_cel_material(Color(0.14, 0.10, 0.18), 0.7, Color.BLACK, 0.0, 0.0)
	_rust_mat = MeshFactory.make_cel_material(Color(0.58, 0.36, 0.30), 0.84, Color.BLACK, 0.0, 0.012)
	_wood_mat = MeshFactory.make_cel_material(Color(0.56, 0.38, 0.26), 0.88, Color.BLACK, 0.0, 0.012)
	_hazard_yellow_mat = MeshFactory.make_cel_material(Color(0.98, 0.78, 0.24), 0.50, Color(0.75, 0.55, 0.14), 0.25, 0.011)
	_sign_green_mat = MeshFactory.make_cel_material(Color(0.16, 0.48, 0.36), 0.50, Color(0.10, 0.28, 0.20), 0.22, 0.011)

	# Textured anime Tokyo apartment & office facades (prefers facade_tokyo_a/b via make_facade_material!)
	var d_idx: int = 0
	for col in [Color(0.78, 0.74, 0.78), Color(0.58, 0.66, 0.78), Color(0.84, 0.76, 0.72), Color(0.54, 0.60, 0.72)]:
		var fm: Material = MeshFactory.make_facade_material(col, 0.36, d_idx % 2 == 0, 10 + d_idx)
		_apply_tokyo_facade_tex(fm, d_idx % 2 == 0)
		_downtown_mats.append(fm)
		d_idx += 1
	var s_idx: int = 0
	for col in [Color(0.86, 0.80, 0.74), Color(0.82, 0.74, 0.70), Color(0.78, 0.82, 0.76), Color(0.88, 0.82, 0.76)]:
		var fm: Material = MeshFactory.make_facade_material(col, 0.28, true, 30 + s_idx)
		_apply_tokyo_facade_tex(fm, true)
		_suburban_mats.append(fm)
		s_idx += 1
	var i_idx: int = 0
	for col in [Color(0.62, 0.64, 0.68), Color(0.68, 0.62, 0.60), Color(0.56, 0.60, 0.66), Color(0.70, 0.66, 0.64)]:
		var fm: Material = MeshFactory.make_facade_material(col, 0.18, true, 50 + i_idx)
		_apply_tokyo_facade_tex(fm, false)
		_industrial_mats.append(fm)
		i_idx += 1

	for col in [Color(0.84, 0.28, 0.28), Color(0.18, 0.62, 0.46), Color(0.92, 0.56, 0.22), Color(0.26, 0.48, 0.76)]:
		_awning_mats.append(MeshFactory.make_cel_material(col, 0.72, Color.BLACK, 0.0, 0.011))


func _apply_tokyo_facade_tex(mat: Material, warm_variant: bool) -> void:
	if mat == null:
		return
	var tex_path: String = FACADE_A_TEX_PATH if warm_variant else FACADE_B_TEX_PATH
	if not ResourceLoader.exists(tex_path):
		return
	var tex: Texture2D = load(tex_path) as Texture2D
	if tex == null:
		return
	if mat is ShaderMaterial:
		var sm: ShaderMaterial = mat as ShaderMaterial
		sm.set_shader_parameter("albedo_tex", tex)
		sm.set_shader_parameter("use_texture", true)
		sm.set_shader_parameter("uv_scale", Vector2(1.0, 1.0))
	elif mat is StandardMaterial3D:
		var stm: StandardMaterial3D = mat as StandardMaterial3D
		stm.albedo_texture = tex
		if not stm.uv1_triplanar:
			stm.uv1_scale = Vector3(1.0, 1.0, 1.0)


func set_player(player: Node3D) -> void:
	_init_materials()
	_player = player
	_update_chunks()
	_spawn_dropped_bag_if_needed()


func spawn_explosive_barrel(parent: Node3D, pos: Vector3) -> StaticBody3D:
	var barrel := ExplosiveBarrel.new()
	barrel.position = pos
	parent.add_child(barrel)
	return barrel


func get_district_at(pos: Vector3) -> String:
	var cx: int = int(floor((pos.x + CHUNK_SIZE * 0.5) / CHUNK_SIZE))
	var cz: int = int(floor((pos.z + CHUNK_SIZE * 0.5) / CHUNK_SIZE))
	return _get_district(Vector2i(cx, cz))


func _process(delta: float) -> void:
	if _player == null:
		return
	_update_chunks()

	# Flicker ambulance & police emergency beacons (clamped cleanly)
	_beacon_timer += delta * 6.5
	for b in get_tree().get_nodes_in_group("emergency_beacons"):
		if b is OmniLight3D:
			b.light_energy = 2.8 if sin(_beacon_timer) > 0.0 else 0.55

	# Pulse extraction helipad flares
	for f in get_tree().get_nodes_in_group("extraction_flares"):
		if f is OmniLight3D:
			f.light_energy = 2.4 + sin(_beacon_timer * 1.4 + f.position.x) * 0.9

	# Pacing-coupled zombie spawn director (reads MissionManager.get_pacing_state()!)
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		var is_n: bool = GameState.is_night()
		var pacing: String = "buildup"
		var mm: Node = get_tree().get_first_node_in_group("mission_manager")
		if mm and mm.has_method("get_pacing_state"):
			pacing = str(mm.get_pacing_state())
		if mm and mm.has_method("is_holdout_active") and bool(mm.is_holdout_active()):
			pacing = "peak"

		var base_cd: float = 2.4 if is_n else 4.6
		var cap: int = MAX_ZOMBIES if is_n else int(float(MAX_ZOMBIES) * 0.65)
		match pacing:
			"relax":
				base_cd = 10.5
				cap = int(float(cap) * 0.5)
			"peak":
				base_cd = 1.8 if is_n else 2.6
				cap = MAX_ZOMBIES
		_spawn_timer = base_cd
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

	# Base ground plane (sun-warmed cracked Tokyo asphalt)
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

	# Road dashes & crosswalk zebra stripes
	for i in [-22.0, -14.0, 14.0, 22.0]:
		MeshFactory.add_box(chunk, Vector3(0.30, 0.02, 3.6), Vector3(0.0, 0.01, i), _stripe_mat)
		MeshFactory.add_box(chunk, Vector3(3.6, 0.02, 0.30), Vector3(i, 0.01, 0.0), _stripe_mat)

	for s in [-5.0, -3.0, -1.0, 1.0, 3.0, 5.0]:
		MeshFactory.add_box(chunk, Vector3(0.85, 0.02, 2.2), Vector3(s, 0.012, -8.2), _crosswalk_mat)
		MeshFactory.add_box(chunk, Vector3(0.85, 0.02, 2.2), Vector3(s, 0.012, 8.2), _crosswalk_mat)
		MeshFactory.add_box(chunk, Vector3(2.2, 0.02, 0.85), Vector3(-8.2, 0.012, s), _crosswalk_mat)
		MeshFactory.add_box(chunk, Vector3(2.2, 0.02, 0.85), Vector3(8.2, 0.012, s), _crosswalk_mat)

	# Sidewalk pads (sidewalk_tokyo.png!) + crisp raised curbs
	var quad_size: float = (CHUNK_SIZE - ROAD_WIDTH) * 0.5
	var offset: float = (ROAD_WIDTH + quad_size) * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MeshFactory.add_box(chunk, Vector3(quad_size, 0.16, quad_size), Vector3(sx * offset, 0.08, sz * offset), _sidewalk_mat)
			MeshFactory.add_box(chunk, Vector3(quad_size, 0.2, 0.28), Vector3(sx * offset, 0.1, sz * (ROAD_WIDTH * 0.5 + 0.14)), _curb_mat)
			MeshFactory.add_box(chunk, Vector3(0.28, 0.2, quad_size), Vector3(sx * (ROAD_WIDTH * 0.5 + 0.14), 0.1, sz * offset), _curb_mat)

	# Streetlamps at opposing corners
	for sx in [-1.0, 1.0]:
		var lamp: Node3D = MeshFactory.build_streetlamp()
		lamp.position = Vector3(sx * (ROAD_WIDTH * 0.5 + 1.0), 0.0, -sx * (ROAD_WIDTH * 0.5 + 1.0))
		lamp.rotation.y = 0.0 if sx > 0.0 else PI
		chunk.add_child(lamp)

	# Arterial highway guardrails, utility poles + drooping wires & overhead arches
	if is_artery_ns and coord != Vector2i(0, 0) and coord != Vector2i(0, -4):
		_add_guardrail(chunk, Vector3(-ROAD_WIDTH * 0.5 - 0.35, 0.0, -18.5), 11.0, 0.0)
		_add_guardrail(chunk, Vector3(ROAD_WIDTH * 0.5 + 0.35, 0.0, 18.5), 11.0, 0.0)
		_add_utility_pole(chunk, Vector3(-7.8, 0.16, -10.5), 0.0)
		_add_utility_pole(chunk, Vector3(7.8, 0.16, -10.5), PI)
		_add_catenary_wires(chunk, Vector3(-7.8, 9.06, -10.5), Vector3(7.8, 9.06, -10.5), 1.05, 3)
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

	# Procedural Tokyo city blocks styled by district
	var mat_pool: Array[Material] = _downtown_mats if district == "downtown" else (_industrial_mats if district == "industrial" else _suburban_mats)
	var konbini_placed: bool = false
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			if not konbini_placed and district != "industrial" and rng.randf() < 0.24:
				konbini_placed = true
				var kpos := Vector3(sx * 14.5, 0.16, sz * 14.5)
				# build_konbini() already includes a vending machine & recycling bins right in front
				_add_konbini(chunk, kpos, -PI * 0.5 if sx > 0.0 else PI * 0.5)
				continue

			if rng.randf() < 0.84:
				var w: float = rng.randf_range(9.0, 14.5)
				var d: float = rng.randf_range(9.0, 14.5)
				var h: float = 12.0
				match district:
					"downtown":
						h = rng.randf_range(13.0, 28.0)
					"industrial":
						h = rng.randf_range(7.5, 15.0)
					_:
						h = rng.randf_range(6.5, 12.5)
				var bmat: Material = mat_pool[rng.randi() % mat_pool.size()]
				var bpos := Vector3(sx * offset, h * 0.5, sz * offset)
				MeshFactory.add_box(chunk, Vector3(w, h, d), bpos, bmat, Vector3.ZERO, true)
				MeshFactory.add_box(chunk, Vector3(w + 0.4, 0.55, d + 0.4), Vector3(bpos.x, h + 0.2, bpos.z), _dark_metal_mat)

				if rng.randf() < 0.62:
					var amat: Material = _awning_mats[rng.randi() % _awning_mats.size()]
					var awning_z: float = bpos.z - sz * (d * 0.5 + 0.85)
					MeshFactory.add_box(chunk, Vector3(minf(w - 2.0, 6.2), 0.28, 1.8), Vector3(bpos.x, 3.3, awning_z), amat, Vector3(sz * 0.24, 0.0, 0.0))

				var roof_roll: float = rng.randf()
				if district == "industrial" and roof_roll < 0.34:
					_add_water_tower(chunk, Vector3(bpos.x + rng.randf_range(-1.8, 1.8), h + 0.45, bpos.z + rng.randf_range(-1.8, 1.8)))
				elif district == "downtown" and roof_roll < 0.30:
					_add_billboard(chunk, Vector3(bpos.x, h + 0.45, bpos.z - sz * (d * 0.3)), 0.0 if sz > 0.0 else PI)
				elif roof_roll < 0.72:
					_add_ac_unit(chunk, Vector3(bpos.x + rng.randf_range(-2.2, 2.2), h + 0.45, bpos.z + rng.randf_range(-2.2, 2.2)))
			else:
				var qpos := Vector3(sx * offset, 0.16, sz * offset)
				if district == "suburban":
					_build_pocket_park(chunk, qpos, rng)
				elif district == "industrial":
					_build_fuel_depot(chunk, qpos, rng)
				else:
					_add_sakura_tree(chunk, qpos + Vector3(rng.randf_range(-2.5, 2.5), 0.0, rng.randf_range(-2.5, 2.5)), rng)
					_add_grass_tuft(chunk, qpos + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0)), 1.3)

	_scatter_street_props(chunk, district, is_artery_ns or is_artery_ew, rng)

	# Occasional abandoned Tokyo City Bus, ambulance, or pickup wreck
	if rng.randf() < 0.56:
		var vroll: float = rng.randf()
		var vx: float = 3.8 if rng.randf() < 0.5 else -3.8
		var vz: float = rng.randf_range(-17.0, 17.0)
		if vroll < 0.22:
			_add_city_bus(chunk, Vector3(vx, 0.0, vz), rng.randf_range(-0.28, 0.28) + (0.0 if rng.randf() < 0.5 else PI))
		else:
			var is_amb: bool = vroll < 0.42
			var veh: Node3D = MeshFactory.build_ambulance() if is_amb else MeshFactory.build_pickup_truck(false)
			veh.position = Vector3(vx, 0.0, vz)
			veh.rotation.y = rng.randf_range(-0.35, 0.35) + (0.0 if rng.randf() < 0.5 else PI)
			chunk.add_child(veh)
			if is_amb:
				var b: Node = veh.find_child("EmergencyBeacon", true, false)
				if b:
					b.add_to_group("emergency_beacons")
		_add_traffic_cone(chunk, Vector3(vx + (1.7 if vx < 0.0 else -1.7), 0.0, vz + 2.6))

	# Procedural loot pickups along sidewalks
	var loot_count: int = rng.randi_range(1, 3)
	for i in range(loot_count):
		var lt: Dictionary = _pick_random_loot(rng)
		var p := LootPickup.new()
		p.loot_type = str(lt["type"])
		p.amount = int(lt["amount"])
		p.position = Vector3(rng.randf_range(-12.0, 12.0), 0.0, rng.randf_range(-12.0, 12.0))
		if absf(p.position.x) < 4.5 and absf(p.position.z) < 4.5:
			p.position.x += 9.5
		chunk.add_child(p)

	return chunk


func _build_pocket_park(chunk: Node3D, center: Vector3, rng: RandomNumberGenerator) -> void:
	MeshFactory.add_box(chunk, Vector3(13.0, 0.08, 13.0), center + Vector3(0.0, 0.04, 0.0), _park_grass_mat)
	MeshFactory.add_box(chunk, Vector3(13.4, 0.14, 0.35), center + Vector3(0.0, 0.07, 6.5), _curb_mat)
	MeshFactory.add_box(chunk, Vector3(13.4, 0.14, 0.35), center + Vector3(0.0, 0.07, -6.5), _curb_mat)
	_add_sakura_tree(chunk, center + Vector3(-3.4, 0.08, -2.8), rng)
	_add_sakura_tree(chunk, center + Vector3(3.4, 0.08, 2.6), rng)
	_add_grass_tuft(chunk, center + Vector3(-1.8, 0.08, 2.6), 1.2)
	_add_grass_tuft(chunk, center + Vector3(2.2, 0.08, -3.2), 1.3)
	MeshFactory.add_box(chunk, Vector3(2.4, 0.14, 0.6), center + Vector3(0.0, 0.55, 0.0), _wood_mat, Vector3.ZERO, true)
	MeshFactory.add_box(chunk, Vector3(2.4, 0.52, 0.12), center + Vector3(0.0, 0.85, -0.26), _wood_mat)


func _build_fuel_depot(chunk: Node3D, center: Vector3, _rng: RandomNumberGenerator) -> void:
	MeshFactory.add_box(chunk, Vector3(12.0, 0.1, 12.0), center + Vector3(0.0, 0.05, 0.0), _concrete_mat)
	_add_oil_drum(chunk, center + Vector3(-2.6, 0.1, -1.8), false)
	_add_oil_drum(chunk, center + Vector3(-1.4, 0.1, -2.1), true)
	spawn_explosive_barrel(chunk, center + Vector3(0.4, 0.1, 0.6))
	_add_jersey_barrier(chunk, center + Vector3(0.0, 0.1, 4.4), 0.0)


func _scatter_street_props(chunk: Node3D, district: String, is_artery: bool, rng: RandomNumberGenerator) -> void:
	if rng.randf() < 0.65:
		var sx: float = -1.0 if rng.randf() < 0.5 else 1.0
		var sz: float = -1.0 if rng.randf() < 0.5 else 1.0
		_add_jersey_barrier(chunk, Vector3(sx * 9.5, 0.16, sz * 11.2), rng.randf_range(-0.22, 0.22))
		_add_traffic_cone(chunk, Vector3(sx * 7.8, 0.0, sz * 10.6))

	if rng.randf() < 0.58:
		var dx: float = 10.5 if rng.randf() < 0.5 else -10.5
		_add_dumpster(chunk, Vector3(dx, 0.16, rng.randf_range(10.0, 15.0) * (-1.0 if rng.randf() < 0.5 else 1.0)), rng.randf_range(-0.18, 0.18))

	# Lush blooming Sakura trees along Tokyo avenues & sidewalks
	var sakura_count: int = 2 if district == "suburban" else 1
	for t in range(sakura_count):
		if rng.randf() < (0.85 if district != "industrial" else 0.35):
			var tx: float = (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(9.2, 12.8)
			var tz: float = (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(9.5, 16.5)
			_add_sakura_tree(chunk, Vector3(tx, 0.16, tz), rng)

	# Glowing vending machine along downtown/suburban curbs
	if district != "industrial" and rng.randf() < 0.45:
		var vx_side: float = 1.0 if rng.randf() < 0.5 else -1.0
		_add_vending_machine(chunk, Vector3(vx_side * 8.6, 0.16, rng.randf_range(-16.0, 16.0)), -PI * 0.5 if vx_side > 0.0 else PI * 0.5, rng.randi() % 2)

	# Overgrown grass tufts hugging cracked road curbs
	for gi in range(3):
		var gx_side: float = 1.0 if rng.randf() < 0.5 else -1.0
		_add_grass_tuft(chunk, Vector3(gx_side * rng.randf_range(6.4, 7.6), 0.05, rng.randf_range(-20.0, 20.0)), rng.randf_range(0.85, 1.25))

	if not is_artery and rng.randf() < 0.42:
		_add_barricade(chunk, Vector3(rng.randf_range(-4.5, 4.5), 0.0, 22.0 if rng.randf() < 0.5 else -22.0), rng.randf_range(-0.3, 0.3))
	if rng.randf() < 0.62:
		_add_road_sign(chunk, Vector3(-8.4, 0.16, -8.4), rng.randf_range(-0.22, 0.22))
	if district == "industrial" and rng.randf() < 0.55:
		_add_oil_drum(chunk, Vector3(rng.randf_range(9.5, 13.0), 0.16, rng.randf_range(-13.0, -9.5)), false)
		if rng.randf() < 0.45:
			spawn_explosive_barrel(chunk, Vector3(11.4, 0.16, -10.6))


func _populate_landmark(chunk: Node3D, kind: String, rng: RandomNumberGenerator) -> void:
	match kind:
		"gas_station":
			# ICONIC OPENING TOKYO SUNSET AVENUE (chunk 0,0 looking north -Z!)
			# West side: weathered Japanese fuel stop + workbench + drivable pickup (pylon at x=-13.2!)
			var gs: Node3D = MeshFactory.build_gas_station()
			gs.position = Vector3(-5.0, 0.0, -5.0)
			chunk.add_child(gs)
			var truck := VehicleController.new()
			truck.name = "StarterPickup"
			truck.position = Vector3(-9.5, 0.0, 6.5)
			truck.rotation.y = -0.4
			chunk.add_child(truck)
			var wb_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.18, 0.24, 0.3), 0.55, Color.BLACK, 0.0, 0.012)
			var wb_trim: ShaderMaterial = MeshFactory.make_cel_material(Color(0.16, 0.78, 0.94), 0.2, Color(0.14, 0.76, 0.92), 0.85, 0.0)
			var wb: MeshInstance3D = MeshFactory.add_box(chunk, Vector3(1.9, 0.95, 1.0), Vector3(-6.0, 0.48, -2.5), wb_mat, Vector3.ZERO, true)
			MeshFactory.add_box(wb, Vector3(2.0, 0.1, 1.1), Vector3(0.0, 0.48, 0.0), _wood_mat)
			MeshFactory.add_box(wb, Vector3(1.85, 0.06, 0.08), Vector3(0.0, 0.42, 0.54), wb_trim)
			wb.add_to_group("workbenches")

			# East side: iconic Konbini (includes built-in vending + recycling bins) + extra glowing street vending pair cleanly south!
			_add_konbini(chunk, Vector3(15.2, 0.16, -13.2), -PI * 0.5)
			_add_vending_machine(chunk, Vector3(9.0, 0.16, -5.6), -PI * 0.5, 0)
			_add_vending_machine(chunk, Vector3(9.0, 0.16, -3.9), -PI * 0.5, 1)

			# Framing Sakura trees dropping pink petals right over the sunset avenue!
			_add_sakura_tree(chunk, Vector3(11.4, 0.16, 10.2), rng)
			_add_sakura_tree(chunk, Vector3(10.8, 0.16, -22.2), rng)
			_add_sakura_tree(chunk, Vector3(-13.8, 0.16, -18.5), rng)
			_add_sakura_tree(chunk, Vector3(-16.2, 0.16, 14.5), rng)

			# Utility poles (height 9.4m, insulators at local y=8.2 & 8.9 -> world y=8.36 & 9.06) + drooping power lines!
			_add_utility_pole(chunk, Vector3(-7.8, 0.16, -15.5), 0.0)
			_add_utility_pole(chunk, Vector3(7.8, 0.16, -15.5), PI)
			_add_utility_pole(chunk, Vector3(-7.8, 0.16, 14.0), 0.0)
			_add_utility_pole(chunk, Vector3(7.8, 0.16, 14.0), PI)
			_add_catenary_wires(chunk, Vector3(-7.8, 9.06, -15.5), Vector3(7.8, 9.06, -15.5), 1.15, 3)
			_add_catenary_wires(chunk, Vector3(-7.8, 8.36, 14.0), Vector3(-7.8, 8.36, -15.5), 1.35, 2)
			_add_catenary_wires(chunk, Vector3(7.8, 8.36, 14.0), Vector3(7.8, 8.36, -15.5), 1.35, 2)

			# Abandoned City Bus angled cleanly down the avenue (leaves wide west flank for vehicles & camera!)
			_add_city_bus(chunk, Vector3(2.8, 0.0, -25.0), 0.24)
			var amb: Node3D = MeshFactory.build_ambulance()
			amb.position = Vector3(13.2, 0.0, 2.2)
			amb.rotation.y = -0.82
			chunk.add_child(amb)
			var b: Node = amb.find_child("EmergencyBeacon", true, false)
			if b:
				b.add_to_group("emergency_beacons")

			# Overgrown Tokyo curb grass tufts & perimeter props
			for gp in [
				Vector3(-6.9, 0.04, -10.5), Vector3(-7.1, 0.04, -16.8), Vector3(6.9, 0.04, -6.2),
				Vector3(7.0, 0.04, -16.0), Vector3(6.8, 0.04, 8.2), Vector3(-6.8, 0.04, 12.2)
			]:
				_add_grass_tuft(chunk, gp, rng.randf_range(0.95, 1.35))

			_add_jersey_barrier(chunk, Vector3(-16.5, 0.16, -1.0), 0.18)
			_add_jersey_barrier(chunk, Vector3(-16.5, 0.16, 4.0), -0.1)
			_add_dumpster(chunk, Vector3(-16.0, 0.16, -11.5), 0.08)
			_add_oil_drum(chunk, Vector3(-14.2, 0.16, -11.8), false)
			_add_oil_drum(chunk, Vector3(-13.4, 0.16, -10.9), true)
			_add_barricade(chunk, Vector3(15.2, 0.0, 10.2), -0.45)
			_add_traffic_cone(chunk, Vector3(7.6, 0.0, -3.5))
			_add_traffic_cone(chunk, Vector3(-2.5, 0.0, 10.5))
			_add_road_sign(chunk, Vector3(8.5, 0.16, 8.5), 0.12)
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
			var tent_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.68, 0.71, 0.74), 0.84, Color.BLACK, 0.0, 0.012)
			var red_stripe: ShaderMaterial = MeshFactory.make_cel_material(Color(0.78, 0.18, 0.16), 0.45, Color(0.75, 0.16, 0.14), 0.52, 0.0)
			MeshFactory.add_box(chunk, Vector3(7.5, 0.35, 5.5), Vector3(-11.5, 3.1, 10.0), tent_mat)
			MeshFactory.add_box(chunk, Vector3(7.6, 0.22, 0.6), Vector3(-11.5, 3.2, 12.5), red_stripe)
			for tx in [-14.8, -8.2]:
				for tz in [7.7, 12.3]:
					MeshFactory.add_box(chunk, Vector3(0.22, 3.1, 0.22), Vector3(tx, 1.55, tz), _dark_metal_mat)
			var amb: Node3D = MeshFactory.build_ambulance()
			amb.position = Vector3(10.5, 0.0, 10.0)
			amb.rotation.y = 0.55
			chunk.add_child(amb)
			var b: Node = amb.find_child("EmergencyBeacon", true, false)
			if b:
				b.add_to_group("emergency_beacons")
			_add_sakura_tree(chunk, Vector3(-16.5, 0.16, -2.0), rng)
			_add_vending_machine(chunk, Vector3(-8.2, 0.16, 6.2), PI * 0.5, 1)
			_add_jersey_barrier(chunk, Vector3(-5.2, 0.0, 15.8), 0.12)
			_add_jersey_barrier(chunk, Vector3(5.2, 0.0, 15.8), -0.12)
			_add_jersey_barrier(chunk, Vector3(0.0, 0.0, 10.8), 0.0)
			_add_barricade(chunk, Vector3(15.5, 0.0, -2.0), PI * 0.5)
			_add_traffic_cone(chunk, Vector3(-1.8, 0.0, 15.8))
			_add_traffic_cone(chunk, Vector3(1.8, 0.0, 15.8))
			spawn_explosive_barrel(chunk, Vector3(6.8, 0.0, 9.2))
			_spawn_landmark_loot(chunk, rng, ["medkit", "water", "ammo_556"])
			var bonus_med := LootPickup.new()
			bonus_med.loot_type = "medkit"
			bonus_med.amount = 1
			bonus_med.position = Vector3(14.5, 0.0, -8.5)
			chunk.add_child(bonus_med)

		"police":
			var pol: Node3D = MeshFactory.build_landmark_building("police")
			pol.position = Vector3(0.0, 0.0, -10.0)
			chunk.add_child(pol)
			var truck2 := VehicleController.new()
			truck2.position = Vector3(-13.5, 0.0, 6.0)
			chunk.add_child(truck2)
			_add_sakura_tree(chunk, Vector3(15.8, 0.16, 13.0), rng)
			_add_vending_machine(chunk, Vector3(10.5, 0.16, -2.0), -PI * 0.5, 0)
			_add_jersey_barrier(chunk, Vector3(-6.2, 0.0, 12.2), 0.24)
			_add_jersey_barrier(chunk, Vector3(6.2, 0.0, 12.2), -0.24)
			_add_barricade(chunk, Vector3(0.0, 0.0, 14.0), 0.0)
			_add_jersey_barrier(chunk, Vector3(-12.5, 0.0, -4.0), PI * 0.5)
			_add_jersey_barrier(chunk, Vector3(12.5, 0.0, -4.0), PI * 0.5)
			_add_traffic_cone(chunk, Vector3(9.4, 0.0, 11.2))
			_add_traffic_cone(chunk, Vector3(-9.4, 0.0, 11.2))
			spawn_explosive_barrel(chunk, Vector3(-4.2, 0.0, 10.8))
			spawn_explosive_barrel(chunk, Vector3(4.2, 0.0, 10.8))
			var blue_light := OmniLight3D.new()
			blue_light.light_color = Color(0.28, 0.62, 1.0)
			blue_light.light_energy = 2.4
			blue_light.omni_range = 16.0
			blue_light.position = Vector3(0.0, 2.5, 11.5)
			blue_light.add_to_group("emergency_beacons")
			chunk.add_child(blue_light)
			_spawn_landmark_loot(chunk, rng, ["ammo_shells", "ammo_556", "throwable"])
			var bonus_ammo := LootPickup.new()
			bonus_ammo.loot_type = "ammo_shells"
			bonus_ammo.amount = 10
			bonus_ammo.position = Vector3(-14.5, 0.0, -10.5)
			chunk.add_child(bonus_ammo)

		"overpass":
			var op: Node3D = MeshFactory.build_landmark_building("overpass")
			chunk.add_child(op)
			_add_rubble_pile(chunk, Vector3(-4.2, 0.0, 8.8))
			_add_rubble_pile(chunk, Vector3(4.5, 0.0, -7.8))
			_add_city_bus(chunk, Vector3(-10.5, 0.0, 11.0), 0.72)
			_add_jersey_barrier(chunk, Vector3(-7.0, 0.0, 4.5), 0.55)
			_add_jersey_barrier(chunk, Vector3(7.0, 0.0, -2.5), -0.55)
			_add_barricade(chunk, Vector3(0.0, 0.0, 13.8), 0.18)
			_add_traffic_cone(chunk, Vector3(-5.0, 0.0, 12.5))
			_add_traffic_cone(chunk, Vector3(5.0, 0.0, 12.5))
			spawn_explosive_barrel(chunk, Vector3(-1.8, 0.0, 10.2))
			spawn_explosive_barrel(chunk, Vector3(5.8, 0.0, 6.2))
			var wreck: Node3D = MeshFactory.build_pickup_truck(false)
			wreck.position = Vector3(9.2, 0.0, 11.2)
			wreck.rotation.y = 0.85
			chunk.add_child(wreck)
			_spawn_landmark_loot(chunk, rng, ["fuel", "scrap", "throwable"])

		"radio_tower":
			var rt: Node3D = MeshFactory.build_landmark_building("radio_tower")
			chunk.add_child(rt)
			for fx in [-12.5, 12.5]:
				for fz in [-12.0, -4.0, 4.0, 12.0]:
					MeshFactory.add_box(chunk, Vector3(0.32, 2.8, 0.32), Vector3(fx, 1.4, fz), _dark_metal_mat, Vector3.ZERO, true)
				MeshFactory.add_box(chunk, Vector3(0.14, 0.18, 8.0), Vector3(fx, 2.3, -8.0), _dark_metal_mat)
				MeshFactory.add_box(chunk, Vector3(0.14, 0.18, 8.0), Vector3(fx, 2.3, 8.0), _dark_metal_mat)
				MeshFactory.add_box(chunk, Vector3(0.14, 0.18, 8.0), Vector3(fx, 1.3, -8.0), _dark_metal_mat)
				MeshFactory.add_box(chunk, Vector3(0.14, 0.18, 8.0), Vector3(fx, 1.3, 8.0), _dark_metal_mat)
			_add_ac_unit(chunk, Vector3(-7.0, 0.0, 6.0))
			_add_jersey_barrier(chunk, Vector3(-5.0, 0.0, 12.2), 0.1)
			_add_jersey_barrier(chunk, Vector3(5.0, 0.0, 12.2), -0.1)
			_add_traffic_cone(chunk, Vector3(-3.8, 0.0, 12.8))
			_add_traffic_cone(chunk, Vector3(3.8, 0.0, 12.8))
			spawn_explosive_barrel(chunk, Vector3(-10.2, 0.0, 0.5))
			spawn_explosive_barrel(chunk, Vector3(10.2, 0.0, 0.5))
			_spawn_landmark_loot(chunk, rng, ["scrap", "ammo_556", "medkit"])

		"extraction":
			var ex: Node3D = MeshFactory.build_landmark_building("extraction")
			chunk.add_child(ex)
			var flare_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.28, 1.0, 0.56), 0.2, Color(0.22, 0.95, 0.48), 1.3, 0.0)
			for i in range(8):
				var ang: float = float(i) * TAU / 8.0
				var fp := Vector3(cos(ang) * 10.2, 0.38, sin(ang) * 10.2)
				MeshFactory.add_cyl(chunk, 0.2, 0.26, 0.52, fp, flare_mat, 8)
				if i % 2 == 0:
					var fl := OmniLight3D.new()
					fl.light_color = Color(0.25, 1.0, 0.52)
					fl.light_energy = 2.4
					fl.omni_range = 10.0
					fl.position = fp + Vector3(0.0, 0.8, 0.0)
					fl.add_to_group("extraction_flares")
					chunk.add_child(fl)
			_add_sakura_tree(chunk, Vector3(-17.5, 0.16, -16.5), rng)
			_add_sakura_tree(chunk, Vector3(17.5, 0.16, -16.5), rng)
			_add_jersey_barrier(chunk, Vector3(-13.8, 0.0, 5.5), 0.4)
			_add_jersey_barrier(chunk, Vector3(13.8, 0.0, 5.5), -0.4)
			_add_jersey_barrier(chunk, Vector3(-13.8, 0.0, -5.5), -0.4)
			_add_jersey_barrier(chunk, Vector3(13.8, 0.0, -5.5), 0.4)
			spawn_explosive_barrel(chunk, Vector3(-7.8, 0.0, 12.2))
			spawn_explosive_barrel(chunk, Vector3(7.8, 0.0, -12.2))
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


# --- Tokyo Anime Props (direct static calls to @characters MeshFactory builders) ---

func _add_konbini(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_konbini()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_vending_machine(parent: Node3D, pos: Vector3, rot_y: float, variant: int) -> void:
	var n: Node3D = MeshFactory.build_vending_machine(variant)
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_sakura_tree(parent: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var n: Node3D = MeshFactory.build_sakura_tree(rng.randi())
	n.position = pos
	n.rotation.y = rng.randf() * TAU
	parent.add_child(n)


func _add_city_bus(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_city_bus()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_utility_pole(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_utility_pole()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_grass_tuft(parent: Node3D, pos: Vector3, scale_val: float) -> void:
	var seed_val: int = int(absf(pos.x * 5.0 + pos.z * 11.0))
	var n: Node3D = MeshFactory.build_grass_tuft(seed_val)
	n.position = pos
	n.scale = Vector3.ONE * scale_val
	n.rotation.y = float(seed_val % 8) * 0.78
	parent.add_child(n)


func _add_recycling_bins(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var n: Node3D = MeshFactory.build_recycling_bins()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)


func _add_catenary_wires(parent: Node3D, a: Vector3, b: Vector3, sag: float, wire_count: int) -> void:
	var segments: int = 5
	var offsets: Array[float] = [-1.18, 1.18]
	if wire_count >= 3:
		offsets = [-1.18, 0.0, 1.18]
	for wi in range(mini(wire_count, offsets.size())):
		var lat: float = offsets[wi]
		var span_dir: Vector3 = (b - a).normalized()
		var side_vec: Vector3 = Vector3(-span_dir.z, 0.0, span_dir.x)
		var off: Vector3 = side_vec * lat
		var pa: Vector3 = a + off
		var pb: Vector3 = b + off
		for si in range(segments):
			var t0: float = float(si) / float(segments)
			var t1: float = float(si + 1) / float(segments)
			var p0: Vector3 = pa.lerp(pb, t0) - Vector3(0.0, sin(t0 * PI) * sag, 0.0)
			var p1: Vector3 = pa.lerp(pb, t1) - Vector3(0.0, sin(t1 * PI) * sag, 0.0)
			var mid: Vector3 = (p0 + p1) * 0.5
			var diff: Vector3 = p1 - p0
			var len_val: float = diff.length()
			if len_val < 0.05:
				continue
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.045, 0.045, len_val + 0.04)
			mi.mesh = bm
			mi.material_override = _wire_mat
			mi.position = mid
			parent.add_child(mi)
			if parent.is_inside_tree():
				mi.look_at(p1 + parent.global_position, Vector3.UP)
			else:
				mi.look_at_from_position(mid, p1, Vector3.UP)


# --- Standard prop wrappers (delegating to existing MeshFactory builders) ---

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
	var n: Node3D = MeshFactory.build_dumpster(Color(0.22, 0.38, 0.30))
	n.position = pos
	n.rotation.y = rot_y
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
	var col: Color = Color(0.76, 0.28, 0.24) if not tipped else Color(0.28, 0.38, 0.50)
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
	if not is_night and base_pos.distance_to(GameState.safehouse_pos) < 22.0:
		return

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
