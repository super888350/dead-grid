class_name PlayerController
extends CharacterBody3D
## Survivor controller with 3 switchable cameras (3rd, 1st, Isometric), full manual twin-stick + drag-aim,
## firearms/melee/throwables, flashlight, survival stats, vehicle driving, and safehouse respawn.

enum CameraMode { THIRD_PERSON, FIRST_PERSON, ISOMETRIC }

const SLASH_ARC_SHADER := preload("res://shaders/slash_arc.gdshader")

signal interact_context_changed(text: String)
signal vehicle_mode_changed(in_vehicle: bool, vehicle: VehicleController)
signal camera_mode_changed(mode_name: String)

var camera_mode: CameraMode = CameraMode.THIRD_PERSON
var camera: Camera3D
var _cam_pivot: Node3D
var _rig: Dictionary = {}
var _flashlight: SpotLight3D
var _muzzle_light: OmniLight3D
var _muzzle_flash_mesh: Node3D
var _muzzle_timer: float = 0.0
var _tracers: Array[MeshInstance3D] = []
var _tracer_timers: Array[float] = []
var _shell_particles: CPUParticles3D
var _impact_pool: Array[CPUParticles3D] = []
var _impact_idx: int = 0
var _throw_arc_dots: Array[MeshInstance3D] = []
var _throw_arc_mat: StandardMaterial3D
var _fp_weapon_holder: Node3D
var _fp_weapon_mesh: Node3D
var _tp_weapon_mesh: Node3D
var _bat_node: Node3D

# Public HUD-facing gunfeel state
var current_spread: float = 0.02
var is_reloading: bool = false
var is_aiming_throw: bool = false
var active_muzzle_scale: float = 1.0
var _reload_stage: String = ""
var _reload_mid_cue_done: bool = false
var _reload_end_cue_done: bool = false

# Inputs (driven by mobile HUD or desktop keyboard/mouse fallback)
var move_input: Vector2 = Vector2.ZERO
var is_firing: bool = false
var is_sprinting: bool = false
var is_ads: bool = false
var _fire_cd: float = 0.0
var _dry_click_cd: float = 0.0
var _reload_timer: float = 0.0
var _reload_duration: float = 1.0
var _melee_timer: float = 0.0
var _melee_combo_dir: int = 1
var _melee_lunge: Vector3 = Vector3.ZERO
var _step_timer: float = 0.0
var _shell_clink_timer: float = -1.0
var _shake: float = 0.0
var _yaw: float = 0.0
var _pitch: float = -0.14
var _iso_yaw: float = 0.785
var _anim_t: float = 0.0
var _bob_t: float = 0.0
var _scarf_t: float = 0.0
var _hurt_flash: float = 0.0
var _recoil_pitch_kick: float = 0.0
var _recoil_yaw_kick: float = 0.0
var _bloom: float = 0.0
var _gun_kick_z: float = 0.0
var _gun_kick_pitch: float = 0.0
var _hitstop_timer: float = 0.0
var _sprint_blend: float = 0.0
var _crouch_blend: float = 0.0
var _aim_assist_friction: float = 1.0

# v0.4.0 Anime dash & crescent slash arc
var is_dashing: bool = false
var _dash_timer: float = 0.0
var _dash_cd: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO
var _invuln_timer: float = 0.0
var _dash_fov_boost: float = 0.0
var _dash_roll: float = 0.0
var _slash_arc_mesh: MeshInstance3D
var _slash_arc_mat: ShaderMaterial
var _slash_arc_timer: float = 0.0
var _slash_arc_dur: float = 0.24
var _dash_particles: CPUParticles3D
var _torso_base_y: float = 1.02
var _head_base_y: float = 1.54
var _backpack_base_y: float = 1.06
var _head_direct_child: bool = true
var _backpack_direct_child: bool = true
var _scarf_base_rots: Array[Vector3] = []
var _vis_base_scale: Vector3 = Vector3.ONE
var _impact_pop: float = 0.0

var active_vehicle: VehicleController = null
var _nearby_interact_kind: String = ""
var _nearby_vehicle: VehicleController = null
var _has_mf_weapon_builder: bool = false


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2 # Player layer
	collision_mask = 1 | 4 | 8

	var mf_script := MeshFactory as Script
	if mf_script != null:
		for m in mf_script.get_script_method_list():
			var md: Dictionary = m
			if str(md.get("name", "")) == "build_weapon_mesh":
				_has_mf_weapon_builder = true
				break

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.75
	cs.shape = cap
	cs.position = Vector3(0, 0.88, 0)
	add_child(cs)

	_rig = MeshFactory.build_survivor_rig()
	add_child(_rig["root"])
	_bat_node = _rig.get("bat") as Node3D
	var vis_init := _rig.get("root") as Node3D
	if vis_init != null:
		_vis_base_scale = vis_init.scale
	var torso_init := _rig.get("torso") as Node3D
	if torso_init != null:
		_torso_base_y = torso_init.position.y
	var head_init := _rig.get("head") as Node3D
	if head_init != null:
		_head_base_y = head_init.position.y
		_head_direct_child = (head_init.get_parent() == vis_init)
	var pack_init := _rig.get("backpack") as Node3D
	if pack_init != null:
		_backpack_base_y = pack_init.position.y
		_backpack_direct_child = (pack_init.get_parent() == vis_init)
	if _rig.has("scarf_segments") and _rig["scarf_segments"] is Array:
		for seg_v in (_rig["scarf_segments"] as Array):
			if seg_v is Node3D:
				_scarf_base_rots.append((seg_v as Node3D).rotation)

	# Stylized anime crescent melee slash ribbon
	_slash_arc_mesh = MeshInstance3D.new()
	var sq := QuadMesh.new()
	sq.size = Vector2(2.75, 2.75)
	_slash_arc_mat = ShaderMaterial.new()
	_slash_arc_mat.shader = SLASH_ARC_SHADER
	_slash_arc_mat.set_shader_parameter("core_color", Color(1.0, 0.96, 0.84, 1.0))
	_slash_arc_mat.set_shader_parameter("edge_color", Color(1.0, 0.34, 0.46, 0.95))
	_slash_arc_mat.set_shader_parameter("progress", 0.0)
	_slash_arc_mat.set_shader_parameter("arc_power", 1.8)
	_slash_arc_mat.set_shader_parameter("intensity", 1.25)
	_slash_arc_mat.set_shader_parameter("flip_uv", false)
	_slash_arc_mesh.mesh = sq
	_slash_arc_mesh.material_override = _slash_arc_mat
	_slash_arc_mesh.position = Vector3(0.0, 1.18, -1.25)
	_slash_arc_mesh.rotation = Vector3(-PI * 0.5 + 0.16, 0.0, 0.0)
	_slash_arc_mesh.visible = false
	add_child(_slash_arc_mesh)

	# Crisp crimson/white anime dash burst particles
	_dash_particles = CPUParticles3D.new()
	_dash_particles.one_shot = true
	_dash_particles.explosiveness = 0.92
	_dash_particles.amount = 14
	_dash_particles.lifetime = 0.34
	_dash_particles.emitting = false
	var db := BoxMesh.new()
	db.size = Vector3(0.11, 0.11, 0.28)
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.albedo_color = Color(1.0, 0.42, 0.52)
	db.material = dmat
	_dash_particles.mesh = db
	_dash_particles.direction = Vector3(0.0, 0.15, 1.0).normalized()
	_dash_particles.spread = 32.0
	_dash_particles.initial_velocity_min = 3.0
	_dash_particles.initial_velocity_max = 6.5
	_dash_particles.gravity = Vector3.ZERO
	_dash_particles.position = Vector3(0.0, 1.05, 0.35)
	add_child(_dash_particles)

	_cam_pivot = Node3D.new()
	_cam_pivot.position = Vector3(0, 1.55, 0)
	add_child(_cam_pivot)

	camera = Camera3D.new()
	camera.current = true
	camera.fov = 68.0
	camera.near = 0.12
	camera.far = 260.0
	_cam_pivot.add_child(camera)

	# First-person weapon viewmodel holder (visible only in FIRST_PERSON)
	_fp_weapon_holder = Node3D.new()
	_fp_weapon_holder.position = Vector3(0.28, -0.26, -0.52)
	camera.add_child(_fp_weapon_holder)

	# Mounted tactical flashlight (iconic look across dark rainy streets!)
	_flashlight = SpotLight3D.new()
	_flashlight.light_color = Color(1.0, 0.96, 0.84)
	_flashlight.light_energy = 7.5
	_flashlight.spot_range = 38.0
	_flashlight.spot_angle = 32.0
	_flashlight.spot_attenuation = 1.15
	_flashlight.position = Vector3(0.26, 1.32, -0.35)
	_cam_pivot.add_child(_flashlight)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color(1.0, 0.62, 0.18)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 11.0
	_muzzle_light.position = Vector3(0.28, 1.24, -1.05)
	add_child(_muzzle_light)

	# Stylized crossed-star muzzle flash mesh
	_muzzle_flash_mesh = Node3D.new()
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color(1.0, 0.82, 0.32)
	var fin1 := MeshInstance3D.new()
	var b1 := BoxMesh.new()
	b1.size = Vector3(0.32, 0.07, 0.07)
	b1.material = fmat
	fin1.mesh = b1
	_muzzle_flash_mesh.add_child(fin1)
	var fin2 := MeshInstance3D.new()
	var b2 := BoxMesh.new()
	b2.size = Vector3(0.07, 0.32, 0.07)
	b2.material = fmat
	fin2.mesh = b2
	_muzzle_flash_mesh.add_child(fin2)
	var fin3 := MeshInstance3D.new()
	var b3 := BoxMesh.new()
	b3.size = Vector3(0.12, 0.12, 0.36)
	b3.material = fmat
	fin3.mesh = b3
	_muzzle_flash_mesh.add_child(fin3)
	_muzzle_flash_mesh.visible = false
	_muzzle_flash_mesh.position = Vector3(0.26, 1.2, -1.08)
	add_child(_muzzle_flash_mesh)

	# Brass shell ejection spark burst
	_shell_particles = CPUParticles3D.new()
	_shell_particles.one_shot = true
	_shell_particles.explosiveness = 1.0
	_shell_particles.amount = 2
	_shell_particles.lifetime = 0.48
	_shell_particles.emitting = false
	var sbox := BoxMesh.new()
	sbox.size = Vector3(0.035, 0.025, 0.075)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.96, 0.78, 0.24)
	sbox.material = smat
	_shell_particles.mesh = sbox
	_shell_particles.direction = Vector3(0.85, 0.65, 0.15).normalized()
	_shell_particles.spread = 22.0
	_shell_particles.initial_velocity_min = 2.6
	_shell_particles.initial_velocity_max = 4.2
	_shell_particles.gravity = Vector3(0, -14.0, 0)
	_shell_particles.angular_velocity_min = 6.0
	_shell_particles.angular_velocity_max = 16.0
	_shell_particles.position = Vector3(0.32, 1.22, -0.5)
	add_child(_shell_particles)

	# Mini tracer pool (supports shotgun pellet fan visually!)
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.albedo_color = Color(1.0, 0.85, 0.42)
	for i in range(4):
		var tm := MeshInstance3D.new()
		var tbox := BoxMesh.new()
		tbox.size = Vector3(0.032, 0.032, 1.0)
		tbox.material = tmat
		tm.mesh = tbox
		tm.visible = false
		tm.top_level = true
		add_child(tm)
		_tracers.append(tm)
		_tracer_timers.append(0.0)

	# Reusable bullet impact spark/dust/blood particle pool
	for i in range(4):
		var ip := CPUParticles3D.new()
		ip.one_shot = true
		ip.explosiveness = 1.0
		ip.amount = 7
		ip.lifetime = 0.28
		ip.emitting = false
		ip.top_level = true
		var ibox := BoxMesh.new()
		ibox.size = Vector3(0.06, 0.06, 0.06)
		var imat := StandardMaterial3D.new()
		imat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		imat.albedo_color = Color(1.0, 0.78, 0.28)
		ibox.material = imat
		ip.mesh = ibox
		ip.direction = Vector3.UP
		ip.spread = 68.0
		ip.initial_velocity_min = 2.2
		ip.initial_velocity_max = 5.4
		ip.gravity = Vector3(0, -11.0, 0)
		add_child(ip)
		_impact_pool.append(ip)

	# Live 3D throwable trajectory arc preview dots
	_throw_arc_mat = StandardMaterial3D.new()
	_throw_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_throw_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_throw_arc_mat.albedo_color = Color(1.0, 0.72, 0.22, 0.85)
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.1
	dot_mesh.height = 0.2
	dot_mesh.radial_segments = 6
	dot_mesh.rings = 4
	dot_mesh.material = _throw_arc_mat
	for i in range(8):
		var dot := MeshInstance3D.new()
		dot.mesh = dot_mesh
		dot.visible = false
		dot.top_level = true
		add_child(dot)
		_throw_arc_dots.append(dot)

	GameState.weapon_changed.connect(_on_weapon_changed)
	_swap_weapon_visuals(GameState.current_weapon)

	camera_mode = clampi(GameState.camera_mode_index, 0, 2) as CameraMode
	_apply_camera_mode(false)


func _on_weapon_changed(weapon_id: String) -> void:
	_reload_timer = 0.0
	is_reloading = false
	_reload_stage = ""
	_reload_mid_cue_done = false
	_reload_end_cue_done = false
	_bloom = 0.0
	_recoil_pitch_kick = 0.0
	_recoil_yaw_kick = 0.0
	_swap_weapon_visuals(weapon_id)


func _build_weapon_node(weapon_id: String) -> Node3D:
	if _has_mf_weapon_builder:
		var mf_script := MeshFactory as Script
		if mf_script != null:
			var built: Variant = mf_script.call("build_weapon_mesh", weapon_id)
			if built is Node3D:
				return built as Node3D
	# Safe distinct low-poly fallback if MeshFactory helper isn't present yet
	var node := Node3D.new()
	var gun_metal := MeshFactory.make_cel_material(Color(0.16, 0.17, 0.2), 0.42, Color.BLACK, 0.0, 0.016)
	var accent_mat := MeshFactory.make_cel_material(Color(0.55, 0.38, 0.22), 0.7, Color.BLACK, 0.0, 0.016)
	match weapon_id:
		"pistol":
			MeshFactory.add_box(node, Vector3(0.06, 0.09, 0.3), Vector3(0, 0.02, -0.08), gun_metal)
			MeshFactory.add_box(node, Vector3(0.05, 0.13, 0.07), Vector3(0, -0.06, 0.02), gun_metal)
		"revolver":
			var chrome := MeshFactory.make_cel_material(Color(0.74, 0.76, 0.8), 0.25, Color.BLACK, 0.0, 0.016)
			MeshFactory.add_box(node, Vector3(0.06, 0.08, 0.42), Vector3(0, 0.03, -0.16), chrome)
			MeshFactory.add_cyl(node, 0.048, 0.048, 0.12, Vector3(0, 0.02, -0.04), gun_metal, 8, Vector3(PI * 0.5, 0, 0))
			MeshFactory.add_box(node, Vector3(0.05, 0.14, 0.08), Vector3(0, -0.07, 0.04), accent_mat)
		"smg":
			MeshFactory.add_box(node, Vector3(0.075, 0.12, 0.42), Vector3(0, 0.01, -0.12), gun_metal)
			MeshFactory.add_box(node, Vector3(0.045, 0.18, 0.07), Vector3(0, -0.12, -0.16), gun_metal)
		"shotgun":
			MeshFactory.add_box(node, Vector3(0.085, 0.12, 0.82), Vector3(0, 0.02, -0.22), gun_metal)
			MeshFactory.add_box(node, Vector3(0.095, 0.08, 0.24), Vector3(0, -0.03, -0.28), accent_mat)
			MeshFactory.add_box(node, Vector3(0.07, 0.12, 0.28), Vector3(0, -0.02, 0.2), accent_mat)
		"sniper":
			MeshFactory.add_box(node, Vector3(0.075, 0.11, 1.05), Vector3(0, 0.01, -0.34), gun_metal)
			MeshFactory.add_cyl(node, 0.036, 0.036, 0.28, Vector3(0, 0.1, -0.12), gun_metal, 8, Vector3(PI * 0.5, 0, 0))
			MeshFactory.add_box(node, Vector3(0.07, 0.11, 0.3), Vector3(0, -0.02, 0.22), accent_mat)
		_:
			MeshFactory.add_box(node, Vector3(0.08, 0.13, 0.68), Vector3(0, 0.01, -0.18), gun_metal)
			MeshFactory.add_box(node, Vector3(0.055, 0.17, 0.08), Vector3(0, -0.1, -0.12), gun_metal)
			MeshFactory.add_box(node, Vector3(0.06, 0.05, 0.14), Vector3(0, 0.09, -0.08), gun_metal)
	return node


func _swap_weapon_visuals(weapon_id: String) -> void:
	var pivot: Node3D = _rig.get("weapon_pivot") as Node3D
	if pivot != null:
		var old_gun: Node = _rig.get("gun_body") as Node
		if old_gun != null and is_instance_valid(old_gun):
			old_gun.queue_free()
		if _tp_weapon_mesh != null and is_instance_valid(_tp_weapon_mesh):
			_tp_weapon_mesh.queue_free()
		_tp_weapon_mesh = _build_weapon_node(weapon_id)
		pivot.add_child(_tp_weapon_mesh)
		_rig["gun_body"] = _tp_weapon_mesh
	if _fp_weapon_holder != null:
		if _fp_weapon_mesh != null and is_instance_valid(_fp_weapon_mesh):
			_fp_weapon_mesh.queue_free()
		_fp_weapon_mesh = _build_weapon_node(weapon_id)
		_fp_weapon_holder.add_child(_fp_weapon_mesh)


func get_crosshair_spread() -> float:
	return current_spread


func get_reload_progress() -> float:
	if not is_reloading or _reload_duration <= 0.01:
		return 0.0
	return clampf(1.0 - (_reload_timer / _reload_duration), 0.0, 1.0)


func get_reload_stage() -> String:
	return _reload_stage if is_reloading else ""


func set_throw_preview_active(active: bool) -> void:
	is_aiming_throw = active and active_vehicle == null and int(GameState.throwables.get(GameState.current_throwable, 0)) > 0
	if not is_aiming_throw:
		for dot in _throw_arc_dots:
			dot.visible = false


func get_throw_arc_points(steps: int = 8) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var start_pos: Vector3 = global_position + Vector3(0, 1.5, 0) - global_transform.basis.z * 0.8
	var aim_dir: Vector3 = -camera.global_transform.basis.z if camera_mode != CameraMode.ISOMETRIC else -global_transform.basis.z
	var v0: Vector3 = aim_dir.normalized() * 14.5 + Vector3(0, 5.5, 0)
	for i in range(steps):
		var t: float = float(i) * 0.14
		var p: Vector3 = start_pos + v0 * t + Vector3(0, -9.0 * t * t, 0)
		pts.append(p)
		if p.y <= 0.08:
			break
	return pts


func _update_throw_arc_preview() -> void:
	if not is_aiming_throw or active_vehicle != null or _is_in_title_screen():
		for dot in _throw_arc_dots:
			dot.visible = false
		return
	var kind: String = GameState.current_throwable
	if _throw_arc_mat != null:
		_throw_arc_mat.albedo_color = Color(1.0, 0.22, 0.2, 0.9) if kind == "flare" else (Color(1.0, 0.54, 0.12, 0.88) if kind == "molotov" else Color(1.0, 0.78, 0.26, 0.85))
	var pts: PackedVector3Array = get_throw_arc_points(_throw_arc_dots.size())
	for i in range(_throw_arc_dots.size()):
		var dot: MeshInstance3D = _throw_arc_dots[i]
		if i < pts.size():
			dot.visible = true
			dot.global_position = pts[i]
			var s: float = lerpf(0.75, 1.45, float(i) / maxf(1.0, float(_throw_arc_dots.size() - 1)))
			dot.scale = Vector3.ONE * s
		else:
			dot.visible = false


func _spawn_impact(pos: Vector3, normal: Vector3, kind: String) -> void:
	if _impact_pool.is_empty():
		return
	var ip: CPUParticles3D = _impact_pool[_impact_idx]
	_impact_idx = (_impact_idx + 1) % _impact_pool.size()
	ip.global_position = pos + normal * 0.04
	var d: Vector3 = normal.normalized() if normal.length() > 0.01 else Vector3.UP
	ip.direction = d
	var col := Color(0.84, 0.82, 0.76) # Asphalt/stone dust default
	match kind:
		"metal":
			col = Color(1.0, 0.86, 0.32)
			ip.initial_velocity_min = 3.2
			ip.initial_velocity_max = 6.8
			ip.lifetime = 0.22
		"flesh":
			col = Color(0.72, 0.09, 0.11)
			ip.initial_velocity_min = 1.8
			ip.initial_velocity_max = 4.2
			ip.lifetime = 0.32
		_:
			ip.initial_velocity_min = 1.6
			ip.initial_velocity_max = 3.6
			ip.lifetime = 0.28
	var bm := ip.mesh as BoxMesh
	if bm != null and bm.material is StandardMaterial3D:
		(bm.material as StandardMaterial3D).albedo_color = col
	ip.restart()
	ip.emitting = true


func _play_surface_footstep() -> void:
	var gx: float = absf(fposmod(global_position.x + 28.0, 56.0) - 28.0)
	var gz: float = absf(fposmod(global_position.z + 28.0, 56.0) - 28.0)
	var on_road: bool = (gx < 7.0) or (gz < 7.0)
	var target_key: String = "footstep_asphalt" if on_road else "footstep_gravel"
	var streams_v: Variant = AudioSynth.get("_streams")
	if streams_v is Dictionary and (streams_v as Dictionary).has(target_key):
		AudioSynth.play(target_key, -15.5, 0.16)
	else:
		AudioSynth.play("step", -16.0, 0.18)


func _is_in_title_screen() -> bool:
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("is_in_title"):
		return bool(hud.call("is_in_title"))
	return false


func _find_aim_assist_target(origin: Vector3, base_dir: Vector3, max_range: float, max_angle_deg: float) -> Vector3:
	if not GameState.aim_assist_enabled or camera_mode == CameraMode.ISOMETRIC:
		return Vector3.INF
	var min_dot: float = cos(deg_to_rad(max_angle_deg))
	var best_dot: float = min_dot
	var best_pos: Vector3 = Vector3.INF
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D:
			var zn := z as Node3D
			if bool(zn.get("is_dead")):
				continue
			var arch: String = str(zn.get("archetype"))
			var aim_h: float = 1.9 if arch == "brute" else (0.32 if arch == "crawler" else 1.25)
			var target_pt: Vector3 = zn.global_position + Vector3(0.0, aim_h, 0.0)
			var to_z: Vector3 = target_pt - origin
			var dist: float = to_z.length()
			if dist < 1.2 or dist > max_range:
				continue
			var dt: float = base_dir.dot(to_z / dist)
			if dt > best_dot:
				best_dot = dt
				best_pos = target_pt
	return best_pos


func _find_explosive_barrel(collider: Object) -> Node:
	if collider == null or not (collider is Node):
		return null
	var n := collider as Node
	if n.is_in_group("explosive_barrels") and n.has_method("take_damage"):
		return n
	var p: Node = n.get_parent()
	if p != null and p.is_in_group("explosive_barrels") and p.has_method("take_damage"):
		return p
	return null


func perform_dash() -> bool:
	if active_vehicle != null or _is_in_title_screen():
		return false
	if is_dashing or _dash_cd > 0.0 or GameState.stamina < 18.0:
		return false
	GameState.stamina = maxf(0.0, GameState.stamina - 18.0)
	is_dashing = true
	_dash_timer = 0.24
	_dash_cd = 1.10
	_invuln_timer = 0.28
	_dash_fov_boost = 7.0
	var basis_yaw: float = _iso_yaw if camera_mode == CameraMode.ISOMETRIC else _yaw
	var fwd := Vector3(-sin(basis_yaw), 0.0, -cos(basis_yaw))
	var right := Vector3(cos(basis_yaw), 0.0, -sin(basis_yaw))
	var input_dir: Vector3 = right * move_input.x + fwd * move_input.y
	if input_dir.length() > 0.15:
		_dash_dir = input_dir.normalized()
	else:
		_dash_dir = fwd.normalized()
	var local_side: float = clampf(move_input.x, -1.0, 1.0)
	_dash_roll = -local_side * 0.085 if absf(local_side) > 0.1 else 0.045
	_shake = minf(0.32, _shake + 0.14)
	_impact_pop = 0.09
	if _dash_particles != null:
		_dash_particles.restart()
		_dash_particles.emitting = true
	_play_sfx_with_fallback("dash_whoosh", "melee", -2.5, 0.1)
	if GameState.has_method("emit_dash_triggered"):
		GameState.emit_dash_triggered()
	return true


func get_dash_cooldown_ratio() -> float:
	if _dash_cd <= 0.0:
		return 0.0
	return clampf(_dash_cd / 1.10, 0.0, 1.0)


func _play_sfx_with_fallback(key: String, fallback_key: String, volume_db: float = -4.0, jitter: float = 0.08) -> void:
	if AudioSynth.has_method("has_sfx") and bool(AudioSynth.call("has_sfx", key)):
		AudioSynth.play(key, volume_db, jitter)
	else:
		AudioSynth.play(fallback_key, volume_db, jitter)


func _unhandled_input(event: InputEvent) -> void:
	# Desktop fallback controls for quick testing in editor
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		add_look_delta((event as InputEventMouseMotion).relative)
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			match ke.keycode:
				KEY_C: cycle_camera_mode()
				KEY_F: toggle_flashlight()
				KEY_R: start_reload()
				KEY_E: trigger_interact()
				KEY_G: throw_current()
				KEY_V: perform_melee()
				KEY_SPACE: perform_dash()
				KEY_SHIFT: perform_dash()
				KEY_Q: GameState.cycle_weapon(1)
				KEY_ESCAPE:
					Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED)


func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_update_survival_stats(delta)
	if _is_in_title_screen():
		_update_throw_arc_preview()
		_animate_survivor(delta, 0.0)
		_animate_weapons(delta, 0.0)
		_update_camera(delta)
		return
	_read_keyboard_fallback()

	if active_vehicle != null:
		global_position = active_vehicle.global_position
		active_vehicle.throttle_input = move_input.y
		active_vehicle.steer_input = move_input.x
		_fp_weapon_holder.visible = false
		_update_throw_arc_preview()
		_update_camera(delta)
		return

	# Character movement relative to camera yaw
	var speed: float = 5.6
	if is_dashing:
		speed = 17.5
	elif GameState.is_crouching:
		speed = 3.1
	elif is_sprinting and GameState.stamina > 6.0 and move_input.length() > 0.2:
		speed = 8.4
		GameState.stamina = maxf(0.0, GameState.stamina - delta * 18.0)
	else:
		GameState.stamina = minf(GameState.max_stamina, GameState.stamina + delta * 12.0)

	var basis_yaw: float = _iso_yaw if camera_mode == CameraMode.ISOMETRIC else _yaw
	var fwd := Vector3(-sin(basis_yaw), 0.0, -cos(basis_yaw))
	var right := Vector3(cos(basis_yaw), 0.0, -sin(basis_yaw))
	var move_dir: Vector3 = right * move_input.x + fwd * move_input.y
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	if is_dashing:
		velocity.x = _dash_dir.x * speed + _melee_lunge.x * 0.35
		velocity.z = _dash_dir.z * speed + _melee_lunge.z * 0.35
	else:
		velocity.x = move_dir.x * speed + _melee_lunge.x
		velocity.z = move_dir.z * speed + _melee_lunge.z
	_melee_lunge = _melee_lunge.lerp(Vector3.ZERO, minf(1.0, delta * 11.0))
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	if camera_mode != CameraMode.ISOMETRIC:
		rotation.y = _yaw + _recoil_yaw_kick
	elif move_dir.length() > 0.15:
		rotation.y = lerp_angle(rotation.y, atan2(-move_dir.x, -move_dir.z), delta * 10.0)

	# Footstep & noise meter
	var spd: float = Vector2(velocity.x, velocity.z).length()
	var wants_sprint_pose: bool = (is_sprinting and spd > 5.8 and not is_firing and not is_ads) or is_dashing
	_sprint_blend = lerpf(_sprint_blend, 1.0 if wants_sprint_pose else 0.0, minf(1.0, delta * 10.0))
	if spd > 1.0 and not is_dashing:
		var foot_noise: float = 4.0 if GameState.is_crouching else (16.0 if is_sprinting else 9.0)
		GameState.noise_level = maxf(GameState.noise_level, foot_noise)
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.28 if is_sprinting else 0.44
			_play_surface_footstep()
	GameState.noise_level = maxf(0.0, GameState.noise_level - delta * 24.0)

	# Dynamic crosshair spread calculation
	var stats: Dictionary = GameState.get_weapon_stats(GameState.current_weapon)
	var base_sp: float = float(stats["spread"])
	var move_pen: float = clampf(spd / 8.4, 0.0, 1.0) * 0.032
	if GameState.is_crouching:
		base_sp *= 0.78
	var target_spread: float = (base_sp + move_pen + _bloom) * (0.42 if is_ads else 1.0)
	current_spread = lerpf(current_spread, target_spread, minf(1.0, delta * 14.0))

	# Gentle reticle friction when aiming near a living zombie (mobile aim-assist option)
	if GameState.aim_assist_enabled and camera_mode != CameraMode.ISOMETRIC:
		var aa_pt: Vector3 = _find_aim_assist_target(camera.global_position, -camera.global_transform.basis.z, float(stats["range"]), 6.5)
		_aim_assist_friction = 0.62 if aa_pt != Vector3.INF else 1.0
	else:
		_aim_assist_friction = 1.0

	_animate_survivor(delta, spd)
	_animate_weapons(delta, spd)
	_update_throw_arc_preview()
	_update_camera(delta)
	_update_interact_context()

	if is_firing and _fire_cd <= 0.0 and _reload_timer <= 0.0:
		_fire_weapon()


func _read_keyboard_fallback() -> void:
	var kb := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): kb.y += 1.0
	if Input.is_key_pressed(KEY_S): kb.y -= 1.0
	if Input.is_key_pressed(KEY_D): kb.x += 1.0
	if Input.is_key_pressed(KEY_A): kb.x -= 1.0
	if kb.length() > 0.01:
		move_input = kb.normalized()
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		is_firing = true


func _update_timers(delta: float) -> void:
	_fire_cd = maxf(0.0, _fire_cd - delta)
	_dry_click_cd = maxf(0.0, _dry_click_cd - delta)
	_melee_timer = maxf(0.0, _melee_timer - delta)
	_hurt_flash = maxf(0.0, _hurt_flash - delta * 3.0)
	_shake = maxf(0.0, _shake - delta * 2.1)
	_hitstop_timer = maxf(0.0, _hitstop_timer - delta)
	_invuln_timer = maxf(0.0, _invuln_timer - delta)
	_dash_cd = maxf(0.0, _dash_cd - delta)
	_impact_pop = lerpf(_impact_pop, 0.0, minf(1.0, delta * 18.0))
	_dash_fov_boost = lerpf(_dash_fov_boost, 0.0, minf(1.0, delta * 8.5))
	_dash_roll = lerpf(_dash_roll, 0.0, minf(1.0, delta * 9.0))

	if _dash_timer > 0.0:
		_dash_timer -= delta
		if _dash_timer <= 0.0:
			is_dashing = false

	# Animate anime crescent melee slash arc
	if _slash_arc_timer > 0.0 and _slash_arc_mesh != null and _slash_arc_mat != null:
		_slash_arc_timer -= delta
		var p: float = clampf(1.0 - (_slash_arc_timer / maxf(0.01, _slash_arc_dur)), 0.0, 1.0)
		_slash_arc_mat.set_shader_parameter("progress", p)
		var sc: float = lerpf(0.88, 1.18, p)
		_slash_arc_mesh.scale = Vector3(sc, sc, sc)
		_slash_arc_mesh.visible = (_slash_arc_timer > 0.0)
	elif _slash_arc_mesh != null and _slash_arc_mesh.visible:
		_slash_arc_mesh.visible = false

	# Recoil & bloom smooth spring recovery
	_recoil_pitch_kick = lerpf(_recoil_pitch_kick, 0.0, minf(1.0, delta * 11.5))
	_recoil_yaw_kick = lerpf(_recoil_yaw_kick, 0.0, minf(1.0, delta * 12.0))
	_bloom = maxf(0.0, _bloom - delta * 0.14)
	_gun_kick_z = lerpf(_gun_kick_z, 0.0, minf(1.0, delta * 16.0))
	_gun_kick_pitch = lerpf(_gun_kick_pitch, 0.0, minf(1.0, delta * 14.0))

	if _shell_clink_timer >= 0.0:
		_shell_clink_timer -= delta
		if _shell_clink_timer < 0.0:
			AudioSynth.play("shell_clink", -18.0, 0.16)

	if _muzzle_timer > 0.0:
		_muzzle_timer -= delta
		if _muzzle_timer > 0.0:
			_muzzle_light.light_energy = 6.2 * active_muzzle_scale
			_muzzle_flash_mesh.visible = true
			_muzzle_flash_mesh.scale = Vector3.ONE * active_muzzle_scale * randf_range(0.88, 1.3)
			_muzzle_flash_mesh.rotation.z = randf() * TAU
		else:
			_muzzle_light.light_energy = 0.0
			_muzzle_flash_mesh.visible = false

	for i in range(_tracers.size()):
		if _tracer_timers[i] > 0.0:
			_tracer_timers[i] -= delta
			if _tracer_timers[i] <= 0.0:
				_tracers[i].visible = false

	if _reload_timer > 0.0:
		_reload_timer -= delta
		is_reloading = true
		var prog: float = get_reload_progress()
		if prog < 0.40:
			_reload_stage = "MAG OUT"
		elif prog < 0.84:
			_reload_stage = "MAG IN"
			if not _reload_mid_cue_done:
				_reload_mid_cue_done = true
				_play_sfx_with_fallback("ui_click", "shell_clink", -11.0, 0.08)
		else:
			_reload_stage = "CHAMBER"
			if not _reload_end_cue_done:
				_reload_end_cue_done = true
				AudioSynth.play("shell_clink", -11.5, 0.06)
		if _reload_timer <= 0.0:
			_finish_reload()


func _update_survival_stats(delta: float) -> void:
	if _is_in_title_screen():
		return
	GameState.hunger = maxf(0.0, GameState.hunger - delta * 0.095)
	GameState.thirst = maxf(0.0, GameState.thirst - delta * 0.13)
	if GameState.hunger <= 0.0 or GameState.thirst <= 0.0:
		if GameState.add_damage(delta * 1.4, global_position):
			_handle_death()
	AudioSynth.set_low_hp_heartbeat(GameState.hp / GameState.max_hp)


func _animate_survivor(delta: float, speed: float) -> void:
	var vis: Node3D = _rig["root"] as Node3D
	vis.visible = (camera_mode != CameraMode.FIRST_PERSON) and (active_vehicle == null)
	if not vis.visible:
		return

	var leg_l: Node3D = _rig.get("leg_l") as Node3D
	var leg_r: Node3D = _rig.get("leg_r") as Node3D
	var arm_l: Node3D = _rig.get("arm_l") as Node3D
	var torso: Node3D = _rig.get("torso") as Node3D
	var head: Node3D = _rig.get("head") as Node3D
	var backpack: Node3D = _rig.get("backpack") as Node3D

	var is_crouch: bool = GameState.is_crouching and not is_dashing
	_crouch_blend = lerpf(_crouch_blend, 1.0 if is_crouch else 0.0, minf(1.0, delta * 12.0))
	var moving: bool = speed > 0.25 and not is_dashing

	# Idle breathing & walk/sprint bounce
	if moving:
		_anim_t += delta * (speed * 2.05)
	else:
		_anim_t += delta * 2.4
	var bounce_y: float = absf(sin(_anim_t)) * (0.085 if is_sprinting else 0.045) if moving else sin(_anim_t) * 0.018
	var crouch_drop: float = -0.24 * _crouch_blend
	var dash_dip: float = -0.10 if is_dashing else 0.0

	# Legs stride + real bent-knee crouch stance (never squash vis.scale.y flat!)
	if is_dashing:
		if leg_l != null: leg_l.rotation.x = lerpf(leg_l.rotation.x, 0.58, minf(1.0, delta * 16.0))
		if leg_r != null: leg_r.rotation.x = lerpf(leg_r.rotation.x, -0.45, minf(1.0, delta * 16.0))
	elif moving:
		var stride_amp: float = 0.72 if is_sprinting else (0.48 if is_crouch else 0.58)
		if leg_l != null: leg_l.rotation.x = sin(_anim_t) * stride_amp + _crouch_blend * 0.22
		if leg_r != null: leg_r.rotation.x = -sin(_anim_t) * stride_amp - _crouch_blend * 0.22
	else:
		if leg_l != null: leg_l.rotation.x = lerpf(leg_l.rotation.x, _crouch_blend * 0.34, minf(1.0, delta * 10.0))
		if leg_r != null: leg_r.rotation.x = lerpf(leg_r.rotation.x, -_crouch_blend * 0.26, minf(1.0, delta * 10.0))

	# Upper body crouch dip + breathing bob + sprint/dash lean + strafe aim twist
	if torso != null:
		torso.position.y = _torso_base_y + bounce_y + crouch_drop + dash_dip
		torso.rotation.x = lerpf(torso.rotation.x, -0.16 * _sprint_blend - 0.22 * _crouch_blend - (0.18 if is_dashing else 0.0), minf(1.0, delta * 12.0))
		torso.rotation.y = lerpf(torso.rotation.y, -clampf(move_input.x, -1.0, 1.0) * 0.14, minf(1.0, delta * 10.0))
	if head != null:
		if _head_direct_child:
			head.position.y = _head_base_y + bounce_y * 0.9 + crouch_drop + dash_dip
		head.rotation.x = lerpf(head.rotation.x, clampf(_pitch * 0.45, -0.3, 0.3) + 0.06 * _sprint_blend, minf(1.0, delta * 10.0))
	if backpack != null:
		if _backpack_direct_child:
			backpack.position.y = _backpack_base_y + bounce_y + crouch_drop + dash_dip
		backpack.rotation.x = lerpf(backpack.rotation.x, -0.12 * _sprint_blend - 0.16 * _crouch_blend, minf(1.0, delta * 12.0))

	# Left arm counter-swing during sprint/run
	if arm_l != null:
		var arm_swing: float = -sin(_anim_t) * (0.34 if is_sprinting else 0.16) if moving else sin(_anim_t) * 0.04
		arm_l.rotation.x = lerpf(arm_l.rotation.x, 0.65 + arm_swing, minf(1.0, delta * 12.0))

	# Hero root: clean forward athletic lean + subtle elastic pop on dash/impact (NO flat crouch squash!)
	var target_lean: float = -0.18 * _sprint_blend - (0.20 if is_dashing else 0.0)
	vis.rotation.x = lerpf(vis.rotation.x, target_lean, minf(1.0, delta * 12.0))
	vis.position.y = lerpf(vis.position.y, -0.06 * _crouch_blend, minf(1.0, delta * 12.0))
	var pop_xz: float = 1.0 + _impact_pop * 0.35
	var pop_y: float = 1.0 - _impact_pop * 0.25
	vis.scale = _vis_base_scale * Vector3(pop_xz, pop_y, pop_xz)

	# Multi-segment flowing crimson scarf spring-wave physics
	_update_scarf_wave(delta, speed)


func _update_scarf_wave(delta: float, speed: float) -> void:
	if not _rig.has("scarf_segments") or not (_rig["scarf_segments"] is Array):
		return
	var segs: Array = _rig["scarf_segments"] as Array
	if segs.is_empty():
		return
	var wind_speed: float = 4.2 + clampf(speed, 0.0, 18.0) * 0.58 + (5.2 if is_dashing else 0.0)
	_scarf_t += delta * wind_speed
	var speed_lift: float = clampf(speed / 9.5, 0.0, 1.2) + (0.45 if is_dashing else 0.0)
	var side_whip: float = -clampf(move_input.x, -1.0, 1.0) * 0.14
	for i in range(segs.size()):
		if not (segs[i] is Node3D):
			continue
		var seg := segs[i] as Node3D
		var base_r: Vector3 = _scarf_base_rots[i] if i < _scarf_base_rots.size() else Vector3.ZERO
		var phase: float = _scarf_t - float(i) * 0.85
		# Nested chain pivots accumulate rotation across links — keep per-link deltas sleek!
		var amp: float = 0.055 + float(i) * 0.022 + speed_lift * 0.035
		var lift_x: float = (speed_lift * 0.14) if i == 0 else (speed_lift * 0.035)
		var wave_x: float = sin(phase) * amp + lift_x
		var wave_y: float = cos(phase * 0.72) * (amp * 0.9) + side_whip * (0.42 if i == 0 else 0.18)
		var wave_z: float = sin(phase * 0.55) * (amp * 0.35)
		seg.rotation = seg.rotation.lerp(base_r + Vector3(wave_x, wave_y, wave_z), minf(1.0, delta * 14.0))


func _animate_weapons(delta: float, speed: float) -> void:
	if _hitstop_timer > 0.0:
		return
	if speed > 0.25:
		_bob_t += delta * (10.5 if is_sprinting else 6.8)
	else:
		_bob_t += delta * 1.6
	var bob_amp: float = (0.022 if is_sprinting else 0.011) if speed > 0.25 else 0.003
	if is_ads:
		bob_amp *= 0.25
	var bob_x: float = cos(_bob_t * 0.5) * bob_amp
	var bob_y: float = absf(sin(_bob_t)) * bob_amp

	# Third-person pivot kick/sway + crouch drop
	var tp_pivot: Node3D = _rig.get("weapon_pivot") as Node3D
	if tp_pivot != null and _melee_timer <= 0.12:
		tp_pivot.position = Vector3(0.26, 1.15 + bob_y * 0.7 - 0.22 * _crouch_blend, -0.45 + _gun_kick_z)
		tp_pivot.rotation.x = _gun_kick_pitch

	# First-person viewmodel positioning (per-weapon clean sightline + sprint-to-fire drop)
	if _fp_weapon_holder != null:
		_fp_weapon_holder.visible = (camera_mode == CameraMode.FIRST_PERSON) and (active_vehicle == null)
		if _fp_weapon_holder.visible:
			var wid: String = GameState.current_weapon
			var hip_pos := Vector3(0.26, -0.24, -0.50)
			var ads_pos := Vector3(0.0, -0.175, -0.36)
			match wid:
				"pistol", "revolver":
					hip_pos = Vector3(0.23, -0.21, -0.46)
					ads_pos = Vector3(0.0, -0.145, -0.34)
				"shotgun":
					hip_pos = Vector3(0.27, -0.25, -0.52)
					ads_pos = Vector3(0.0, -0.18, -0.38)
				"sniper":
					hip_pos = Vector3(0.28, -0.26, -0.58)
					ads_pos = Vector3(0.0, -0.205, -0.44)
			var target_pos: Vector3 = ads_pos if is_ads else hip_pos
			if is_reloading:
				target_pos.y -= 0.16
			target_pos += Vector3(bob_x - _sprint_blend * 0.06, -bob_y - _sprint_blend * 0.09, _gun_kick_z * 1.45)
			_fp_weapon_holder.position = _fp_weapon_holder.position.lerp(target_pos, minf(1.0, delta * 15.0))
			var reload_tilt: float = -0.55 if is_reloading else 0.0
			var sprint_tilt: float = -0.28 * _sprint_blend
			_fp_weapon_holder.rotation.x = lerpf(_fp_weapon_holder.rotation.x, _gun_kick_pitch * 1.35 + reload_tilt + sprint_tilt, minf(1.0, delta * 16.0))
			_fp_weapon_holder.rotation.y = lerpf(_fp_weapon_holder.rotation.y, 0.34 * _sprint_blend, minf(1.0, delta * 12.0))


func add_look_delta(delta_px: Vector2) -> void:
	var sens: float = GameState.look_sensitivity * _aim_assist_friction
	if is_ads:
		var stats: Dictionary = GameState.get_weapon_stats(GameState.current_weapon)
		var fov_scale: float = float(stats.get("ads_fov", 52.0)) / 68.0
		sens *= clampf(fov_scale * 0.78, 0.35, 0.72)
	if camera_mode == CameraMode.ISOMETRIC:
		_iso_yaw -= delta_px.x * sens
	else:
		_yaw -= delta_px.x * sens
		_pitch = clampf(_pitch - delta_px.y * sens, -0.78, 0.62)


func cycle_camera_mode() -> void:
	camera_mode = ((int(camera_mode) + 1) % 3) as CameraMode
	GameState.camera_mode_index = int(camera_mode)
	GameState.save_game()
	_apply_camera_mode(true)


func _apply_camera_mode(notify: bool) -> void:
	var mname: String = "3RD PERSON"
	match camera_mode:
		CameraMode.THIRD_PERSON: mname = "3RD PERSON"
		CameraMode.FIRST_PERSON: mname = "1ST PERSON"
		CameraMode.ISOMETRIC: mname = "ISOMETRIC"
	camera_mode_changed.emit(mname)
	if notify:
		GameState.push_notification("CAMERA: %s" % mname, Color(0.75, 0.9, 1.0))


func _update_camera(delta: float) -> void:
	var shake_off := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * _shake * 0.25
	if active_vehicle != null:
		_cam_pivot.global_position = active_vehicle.global_position + Vector3(0, 2.6, 0)
		_cam_pivot.rotation = Vector3(-0.28, active_vehicle.rotation.y, 0.0)
		camera.position = camera.position.lerp(Vector3(0, 2.2, 9.2), minf(1.0, delta * 6.0)) + shake_off
		camera.rotation = Vector3.ZERO
		camera.fov = lerpf(camera.fov, 76.0, minf(1.0, delta * 5.0))
		return

	var stats: Dictionary = GameState.get_weapon_stats(GameState.current_weapon)
	var ads_fov: float = float(stats.get("ads_fov", 50.0))

	match camera_mode:
		CameraMode.THIRD_PERSON:
			var target_y: float = 1.24 if GameState.is_crouching else 1.56
			_cam_pivot.position = Vector3(0, target_y, 0)
			_cam_pivot.rotation = Vector3(clampf(_pitch + _recoil_pitch_kick, -0.82, 0.72), 0.0, 0.0)
			# Rule-of-thirds heroic shoulder offset: hero + red scarf on left-center, clean Tokyo avenue sightline
			var dest: Vector3 = Vector3(0.72, 0.36, 2.8) if is_ads else Vector3(0.86, 0.56, 4.15)
			camera.position = camera.position.lerp(dest, minf(1.0, delta * 10.5)) + shake_off
			camera.rotation = Vector3(0.0, 0.0, _dash_roll)
			camera.fov = lerpf(camera.fov, (ads_fov if is_ads else 68.0) + _dash_fov_boost, minf(1.0, delta * 11.0))
			_flashlight.position = Vector3(0.26, 0.0, -0.35)
			_flashlight.rotation = Vector3.ZERO
		CameraMode.FIRST_PERSON:
			var target_y: float = 1.15 if GameState.is_crouching else 1.62
			_cam_pivot.position = Vector3(0, target_y, 0)
			_cam_pivot.rotation = Vector3(clampf(_pitch + _recoil_pitch_kick, -0.82, 0.72), 0.0, 0.0)
			camera.position = Vector3(0, 0, -0.08) + shake_off
			camera.rotation = Vector3(0.0, 0.0, _dash_roll * 0.75)
			camera.fov = lerpf(camera.fov, (ads_fov if is_ads else 74.0) + _dash_fov_boost, minf(1.0, delta * 11.5))
			_flashlight.position = Vector3(0.2, -0.1, -0.25)
			_flashlight.rotation = Vector3.ZERO
		CameraMode.ISOMETRIC:
			_cam_pivot.position = Vector3(0, 1.0, 0)
			_cam_pivot.rotation = Vector3(-0.78, _iso_yaw - rotation.y, 0.0)
			camera.position = camera.position.lerp(Vector3(0, 0.0, 18.0), minf(1.0, delta * 8.0)) + shake_off
			camera.rotation = Vector3.ZERO
			camera.fov = lerpf(camera.fov, 54.0 + _dash_fov_boost * 0.4, minf(1.0, delta * 8.0))


func toggle_flashlight() -> void:
	_flashlight.visible = not _flashlight.visible
	AudioSynth.play("reload", -12.0, 0.2)


func _fire_weapon() -> void:
	var wid: String = GameState.current_weapon
	var stats: Dictionary = GameState.get_weapon_stats(wid)
	var mag: int = int(GameState.mag_ammo.get(wid, 0))
	if mag <= 0:
		if _dry_click_cd <= 0.0:
			AudioSynth.play("empty_click", -3.0, 0.06)
			_dry_click_cd = 0.24
		start_reload()
		if not bool(stats["auto"]):
			is_firing = false
		return

	GameState.mag_ammo[wid] = mag - 1
	_fire_cd = float(stats["fire_rate"])
	var recoil: float = float(stats["recoil"])
	var silenced: bool = bool(GameState.attachments.get("silencer", false))

	active_muzzle_scale = 0.36 if silenced else (1.45 if wid in ["shotgun", "revolver", "sniper"] else 1.0)
	_muzzle_timer = 0.065
	_muzzle_light.light_energy = 7.2 * active_muzzle_scale
	_shake = minf(0.55, _shake + recoil * 3.6)

	# Punchy vertical recoil kick + subtle horizontal drift + firing bloom
	var ads_recoil_mult: float = 0.62 if is_ads else 1.0
	_recoil_pitch_kick = clampf(_recoil_pitch_kick + recoil * 0.92 * ads_recoil_mult, 0.0, 0.22)
	_recoil_yaw_kick = clampf(_recoil_yaw_kick + randf_range(-recoil, recoil) * 0.28 * ads_recoil_mult, -0.08, 0.08)
	_bloom = clampf(_bloom + recoil * 0.72, 0.0, 0.095)
	_gun_kick_z = clampf(recoil * 2.1, 0.04, 0.14)
	_gun_kick_pitch = clampf(recoil * 2.8, 0.06, 0.24)

	# Eject spent brass shell (not for revolver cylinder mid-shot!)
	if wid != "revolver" and _shell_particles != null:
		_shell_particles.restart()
		_shell_particles.emitting = true
		_shell_clink_timer = randf_range(0.24, 0.38)

	AudioSynth.play("silenced" if silenced else wid, -3.0 if wid in ["revolver", "sniper", "shotgun"] else -3.8)
	GameState.noise_level = maxf(GameState.noise_level, float(stats["noise"]) * 1.6)
	_alert_zombies_noise(float(stats["noise"]))

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = camera.global_position if camera_mode != CameraMode.ISOMETRIC else global_position + Vector3(0, 1.35, 0)
	var base_dir: Vector3 = -camera.global_transform.basis.z if camera_mode != CameraMode.ISOMETRIC else -global_transform.basis.z
	var start_visual: Vector3 = global_position + Vector3(0, 1.25, 0) - global_transform.basis.z * 0.65
	if camera_mode == CameraMode.FIRST_PERSON and _fp_weapon_holder != null:
		start_visual = _fp_weapon_holder.global_position - camera.global_transform.basis.z * 0.32
	_muzzle_flash_mesh.global_position = start_visual

	var pellets: int = int(stats["pellets"])
	var hs_mult: float = float(stats.get("hs_mult", 1.85))
	var armor_pierce: float = float(stats.get("armor_pierce", 0.45))
	var sp: float = current_spread
	# Subtle mobile aim-assist snap cone (4.5° max, ADS/touch friendly, never auto-aiming)
	if GameState.aim_assist_enabled and camera_mode != CameraMode.ISOMETRIC:
		var snap_cone: float = 4.6 if is_ads else 3.2
		var aa_target: Vector3 = _find_aim_assist_target(origin, base_dir, float(stats["range"]), snap_cone)
		if aa_target != Vector3.INF:
			var aa_dir: Vector3 = (aa_target - origin).normalized()
			base_dir = base_dir.slerp(aa_dir, 0.55 if is_ads else 0.35).normalized()

	var any_hit: bool = false
	var any_head: bool = false
	var any_kill: bool = false
	var any_ricochet: bool = false
	var any_barrel: bool = false

	for p in range(pellets):
		var dir: Vector3 = (base_dir + Vector3(randf_range(-sp, sp), randf_range(-sp, sp), randf_range(-sp, sp))).normalized()
		var hit_end: Vector3 = origin + dir * float(stats["range"])
		var query := PhysicsRayQueryParameters3D.create(origin, hit_end)
		query.exclude = [get_rid()]
		query.collision_mask = 1 | 4
		var res: Dictionary = space.intersect_ray(query)
		if res.size() > 0:
			hit_end = res["position"] as Vector3
			var hit_normal: Vector3 = res.get("normal", Vector3.UP) as Vector3
			var collider: Object = res["collider"] as Object
			var barrel_node: Node = _find_explosive_barrel(collider)
			if barrel_node != null:
				barrel_node.call("take_damage", float(stats["damage"]), false, global_position)
				any_barrel = true
				_spawn_impact(hit_end, hit_normal, "metal")
			elif collider is Node and (collider as Node).is_in_group("zombies") and collider.has_method("take_damage"):
				var z_node := collider as Node3D
				if not bool(z_node.get("is_dead")):
					var arch: String = str(z_node.get("archetype"))
					var rel_y: float = hit_end.y - z_node.global_position.y
					var hs_thresh: float = 2.25 if arch == "brute" else (0.42 if arch == "crawler" else 1.32)
					var is_head: bool = rel_y > hs_thresh
					var dmg: float = float(stats["damage"])
					var hit_metal: bool = false
					if is_head:
						# Scale relative to ZombieAI's built-in 1.85x headshot bonus so weapons feel distinct
						dmg *= (hs_mult / 1.85)
					elif arch == "riot":
						var z_fwd: Vector3 = -z_node.global_transform.basis.z
						var to_src: Vector3 = (global_position - z_node.global_position).normalized()
						if z_fwd.dot(to_src) > 0.35:
							any_ricochet = true
							hit_metal = true
							# Allow high-pierce weapons (sniper/revolver/heavy_barrel) to punch through Riot shield better
							dmg *= lerpf(1.0, 1.0 / 0.45, armor_pierce) * 0.85

					var pre_hp: float = float(z_node.get("hp"))
					z_node.call("take_damage", dmg, is_head, global_position)
					var post_hp: float = float(z_node.get("hp"))
					var actual_dmg: float = maxf(1.0, pre_hp - post_hp) if pre_hp > 0.0 else dmg
					_spawn_impact(hit_end, hit_normal, "metal" if hit_metal else "flesh")
					any_hit = true
					if is_head:
						any_head = true
					var now_dead: bool = bool(z_node.get("is_dead"))
					GameState.emit_damage_popup(hit_end + Vector3(0.0, 0.25, 0.0), actual_dmg, is_head, now_dead)
					if now_dead:
						any_kill = true
						var k_label: String = "%s HS" % arch.to_upper() if is_head else "%s DOWN" % arch.to_upper()
						GameState.emit_hit_confirmed(is_head, true, k_label, arch in ["brute", "riot"])
			else:
				_spawn_impact(hit_end, hit_normal, "dust")

		if p < _tracers.size():
			_spawn_tracer(p, start_visual, hit_end)

	# Layered audio & hitmarker feedback
	if any_hit:
		if any_head:
			_play_sfx_with_fallback("crit_burst", "headshot_dink", -2.2, 0.05)
			_impact_pop = maxf(_impact_pop, 0.06)
		elif any_ricochet:
			AudioSynth.play("armor_ricochet", -4.0, 0.09)
		else:
			AudioSynth.play("hit", -5.5, 0.14)
		if any_kill:
			AudioSynth.play("kill_chime", -5.0, 0.05)
			if wid in ["revolver", "sniper"] and any_head:
				_hitstop_timer = 0.032
				_impact_pop = maxf(_impact_pop, 0.10)
		else:
			GameState.emit_hit_confirmed(any_head, false)
	elif any_barrel:
		AudioSynth.play("armor_ricochet", -3.0, 0.12)
		GameState.emit_hit_confirmed(false, false)

	if not bool(stats["auto"]):
		is_firing = false
	GameState.inventory_changed.emit()


func _spawn_tracer(idx: int, start_pos: Vector3, end_pos: Vector3) -> void:
	var tm: MeshInstance3D = _tracers[idx]
	var mid: Vector3 = (start_pos + end_pos) * 0.5
	var dist: float = start_pos.distance_to(end_pos)
	tm.global_position = mid
	tm.scale = Vector3(1.0, 1.0, clampf(dist, 0.5, 42.0))
	if dist > 0.25:
		tm.look_at(end_pos, Vector3.UP)
	tm.visible = true
	_tracer_timers[idx] = 0.048


func start_reload() -> void:
	if _reload_timer > 0.0:
		return
	var wid: String = GameState.current_weapon
	var stats: Dictionary = GameState.get_weapon_stats(wid)
	var ammo_type: String = str(stats["ammo_type"])
	if int(GameState.mag_ammo.get(wid, 0)) >= int(stats["mag_size"]):
		return
	if int(GameState.reserve_ammo.get(ammo_type, 0)) <= 0:
		GameState.push_notification("OUT OF %s AMMO" % ammo_type.to_upper(), Color(1.0, 0.42, 0.3))
		return
	_reload_duration = float(stats["reload_time"])
	_reload_timer = _reload_duration
	_reload_stage = "MAG OUT"
	_reload_mid_cue_done = false
	_reload_end_cue_done = false
	is_reloading = true
	AudioSynth.play("reload", -4.0)
	GameState.push_notification("RELOADING...", Color(0.95, 0.88, 0.45))


func _finish_reload() -> void:
	is_reloading = false
	_reload_stage = ""
	_reload_mid_cue_done = false
	_reload_end_cue_done = false
	var wid: String = GameState.current_weapon
	var stats: Dictionary = GameState.get_weapon_stats(wid)
	var ammo_type: String = str(stats["ammo_type"])
	var need: int = int(stats["mag_size"]) - int(GameState.mag_ammo.get(wid, 0))
	var avail: int = int(GameState.reserve_ammo.get(ammo_type, 0))
	var take: int = mini(need, avail)
	GameState.mag_ammo[wid] = int(GameState.mag_ammo.get(wid, 0)) + take
	GameState.reserve_ammo[ammo_type] = avail - take
	GameState.inventory_changed.emit()


func perform_melee() -> void:
	if _melee_timer > 0.0 or active_vehicle != null or _is_in_title_screen():
		return
	_melee_timer = 0.38
	var combo_sign: float = float(_melee_combo_dir)
	_melee_combo_dir = -_melee_combo_dir
	var has_stam: bool = GameState.stamina >= 10.0
	if has_stam:
		GameState.stamina = maxf(0.0, GameState.stamina - 10.0)
	_play_sfx_with_fallback("slash_arc", "melee", -2.5, 0.12)

	# Glowing anime crescent slash ribbon sweep
	if _slash_arc_mesh != null and _slash_arc_mat != null:
		_slash_arc_timer = _slash_arc_dur
		_slash_arc_mat.set_shader_parameter("progress", 0.0)
		_slash_arc_mat.set_shader_parameter("flip_uv", combo_sign < 0.0)
		_slash_arc_mesh.rotation = Vector3(-PI * 0.5 + 0.16, 0.0, 0.24 * combo_sign)
		_slash_arc_mesh.visible = true

	# Crisp forward step lunge on swing (extra punch during dash-cleave!)
	var fwd: Vector3 = -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() > 0.01:
		fwd = fwd.normalized()
	_melee_lunge = fwd * (6.2 if is_dashing else (4.6 if has_stam else 1.8))

	var pivot: Node3D = _rig.get("weapon_pivot") as Node3D
	if _bat_node != null and pivot != null:
		_bat_node.visible = true
		var tw := create_tween()
		tw.tween_property(pivot, "rotation:y", 1.45 * combo_sign, 0.11)
		tw.tween_property(pivot, "rotation:y", 0.0, 0.19)
		tw.tween_callback(func() -> void:
			if _bat_node != null:
				_bat_node.visible = false
		)

	# L4D2-style ~110° forward cleave hitting up to 3 zombies + shove knockback
	var dmg: float = (74.0 if is_dashing else 58.0) if has_stam else 38.0
	var hits: int = 0
	var any_kill: bool = false
	for z in get_tree().get_nodes_in_group("zombies"):
		if hits >= 3:
			break
		if z is Node3D:
			var zn := z as Node3D
			if bool(zn.get("is_dead")):
				continue
			var diff: Vector3 = zn.global_position - global_position
			diff.y = 0.0
			var d: float = diff.length()
			if d < 3.45 and (d < 0.55 or fwd.dot(diff.normalized()) > 0.06):
				hits += 1
				var arch: String = str(zn.get("archetype"))
				var pre_hp: float = float(zn.get("hp"))
				zn.call("take_damage", dmg, false, global_position)
				var post_hp: float = float(zn.get("hp"))
				var actual_dmg: float = maxf(1.0, pre_hp - post_hp) if pre_hp > 0.0 else dmg
				var hit_pt: Vector3 = zn.global_position + Vector3(0, 1.25, 0)
				_spawn_impact(hit_pt, -fwd, "flesh")
				var now_dead: bool = bool(zn.get("is_dead"))
				GameState.emit_damage_popup(hit_pt + Vector3(0.0, 0.25, 0.0), actual_dmg, is_dashing, now_dead)
				if now_dead:
					any_kill = true
					GameState.emit_hit_confirmed(false, true, "%s SLASH" % arch.to_upper(), arch in ["brute", "riot"])
	for b in get_tree().get_nodes_in_group("explosive_barrels"):
		if b is Node3D and is_instance_valid(b) and b.has_method("take_damage"):
			var bd := b as Node3D
			var bdiff: Vector3 = bd.global_position - global_position
			bdiff.y = 0.0
			if bdiff.length() < 3.0 and (bdiff.length() < 0.5 or fwd.dot(bdiff.normalized()) > 0.1):
				b.call("take_damage", 35.0, false, global_position)
				_spawn_impact(bd.global_position + Vector3(0, 0.7, 0), -fwd, "metal")
	if hits > 0:
		AudioSynth.play("melee_hit", -1.5, 0.12)
		if any_kill:
			AudioSynth.play("kill_chime", -5.0, 0.08)
		else:
			GameState.emit_hit_confirmed(false, false)
		_shake = minf(0.42, _shake + 0.2)
		_hitstop_timer = 0.032
		_impact_pop = maxf(_impact_pop, 0.11)
	GameState.noise_level = maxf(GameState.noise_level, 8.5)


func throw_current() -> void:
	if active_vehicle != null or _is_in_title_screen():
		return
	set_throw_preview_active(false)
	var kind: String = GameState.current_throwable
	if int(GameState.throwables.get(kind, 0)) <= 0:
		GameState.push_notification("NO %sS LEFT" % kind.to_upper(), Color(1.0, 0.48, 0.35))
		return
	GameState.throwables[kind] = maxi(0, int(GameState.throwables.get(kind, 0)) - 1)
	GameState.inventory_changed.emit()
	var proj := Projectile.new()
	proj.kind = kind
	proj.position = global_position + Vector3(0, 1.5, 0) - global_transform.basis.z * 0.8
	var aim_dir: Vector3 = -camera.global_transform.basis.z if camera_mode != CameraMode.ISOMETRIC else -global_transform.basis.z
	proj.velocity = aim_dir.normalized() * 14.5 + Vector3(0, 5.5, 0)
	get_parent().add_child(proj)
	_gun_kick_pitch = 0.12
	AudioSynth.play("melee", -5.0, 0.25)


func _alert_zombies_noise(radius: float) -> void:
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D and z.has_method("hear_noise"):
			z.call("hear_noise", global_position, radius)


func _update_interact_context() -> void:
	_nearby_interact_kind = ""
	_nearby_vehicle = null
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v is VehicleController and (v as VehicleController).global_position.distance_to(global_position) < 4.5:
			_nearby_vehicle = v as VehicleController
			_nearby_interact_kind = "drive"
			interact_context_changed.emit("DRIVE PICKUP")
			return
	for wb in get_tree().get_nodes_in_group("workbenches"):
		if wb is Node3D and (wb as Node3D).global_position.distance_to(global_position) < 4.0:
			_nearby_interact_kind = "workbench"
			interact_context_changed.emit("WORKBENCH")
			return
	interact_context_changed.emit("")


func trigger_interact() -> void:
	if active_vehicle != null:
		exit_vehicle()
		return
	if _nearby_interact_kind == "drive" and _nearby_vehicle != null:
		active_vehicle = _nearby_vehicle
		active_vehicle.is_occupied = true
		collision_layer = 0
		collision_mask = 0
		vehicle_mode_changed.emit(true, active_vehicle)
		GameState.push_notification("DRIVING PICKUP TRUCK", Color(0.95, 0.82, 0.4))
	elif _nearby_interact_kind == "workbench":
		var hud: Node = get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("open_workbench"):
			hud.call("open_workbench")


func exit_vehicle() -> void:
	if active_vehicle == null:
		return
	var exit_pos: Vector3 = active_vehicle.get_exit_position()
	active_vehicle.is_occupied = false
	active_vehicle.throttle_input = 0.0
	active_vehicle.steer_input = 0.0
	active_vehicle = null
	global_position = exit_pos
	collision_layer = 2
	collision_mask = 1 | 4 | 8
	vehicle_mode_changed.emit(false, null)


func add_camera_shake(amount: float) -> void:
	_shake = minf(0.85, _shake + amount)


func receive_zombie_hit(dmg: float, source_pos: Vector3 = Vector3.ZERO) -> void:
	if active_vehicle != null or _is_in_title_screen() or _invuln_timer > 0.0:
		return
	_hurt_flash = 0.45
	_shake = minf(0.7, _shake + 0.35)
	AudioSynth.play("hurt", -2.0)
	if GameState.add_damage(dmg, source_pos):
		_handle_death()


func _handle_death() -> void:
	if active_vehicle != null:
		exit_vehicle()
	var death_pos: Vector3 = global_position
	GameState.drop_backpack_on_death(death_pos)
	global_position = GameState.safehouse_pos + Vector3(0, 0.5, 4.0)
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_death_banner"):
		hud.call("show_death_banner")

