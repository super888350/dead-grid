class_name PlayerController
extends CharacterBody3D
## Survivor controller with 3 switchable cameras (3rd, 1st, Isometric), full manual twin-stick + drag-aim,
## firearms/melee/throwables, flashlight, survival stats, vehicle driving, and safehouse respawn.

enum CameraMode { THIRD_PERSON, FIRST_PERSON, ISOMETRIC }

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
var _fp_weapon_holder: Node3D
var _fp_weapon_mesh: Node3D
var _tp_weapon_mesh: Node3D
var _bat_node: Node3D

# Public HUD-facing gunfeel state
var current_spread: float = 0.02
var is_reloading: bool = false
var active_muzzle_scale: float = 1.0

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
var _step_timer: float = 0.0
var _shell_clink_timer: float = -1.0
var _shake: float = 0.0
var _yaw: float = 0.0
var _pitch: float = -0.14
var _iso_yaw: float = 0.785
var _anim_t: float = 0.0
var _bob_t: float = 0.0
var _hurt_flash: float = 0.0
var _recoil_pitch_kick: float = 0.0
var _recoil_yaw_kick: float = 0.0
var _bloom: float = 0.0
var _gun_kick_z: float = 0.0
var _gun_kick_pitch: float = 0.0
var _hitstop_timer: float = 0.0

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

	GameState.weapon_changed.connect(_on_weapon_changed)
	_swap_weapon_visuals(GameState.current_weapon)

	camera_mode = clampi(GameState.camera_mode_index, 0, 2) as CameraMode
	_apply_camera_mode(false)


func _on_weapon_changed(weapon_id: String) -> void:
	_reload_timer = 0.0
	is_reloading = false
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
				KEY_Q: GameState.cycle_weapon(1)
				KEY_ESCAPE:
					Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED)


func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_update_survival_stats(delta)
	_read_keyboard_fallback()

	if active_vehicle != null:
		global_position = active_vehicle.global_position
		active_vehicle.throttle_input = move_input.y
		active_vehicle.steer_input = move_input.x
		_fp_weapon_holder.visible = false
		_update_camera(delta)
		return

	# Character movement relative to camera yaw
	var speed: float = 5.6
	if GameState.is_crouching:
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

	velocity.x = move_dir.x * speed
	velocity.z = move_dir.z * speed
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
	if spd > 1.0:
		var foot_noise: float = 4.0 if GameState.is_crouching else (16.0 if is_sprinting else 9.0)
		GameState.noise_level = maxf(GameState.noise_level, foot_noise)
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.28 if is_sprinting else 0.44
			AudioSynth.play("step", -16.0, 0.18)
	GameState.noise_level = maxf(0.0, GameState.noise_level - delta * 24.0)

	# Dynamic crosshair spread calculation
	var stats: Dictionary = GameState.get_weapon_stats(GameState.current_weapon)
	var base_sp: float = float(stats["spread"])
	var move_pen: float = clampf(spd / 8.4, 0.0, 1.0) * 0.032
	if GameState.is_crouching:
		base_sp *= 0.78
	var target_spread: float = (base_sp + move_pen + _bloom) * (0.42 if is_ads else 1.0)
	current_spread = lerpf(current_spread, target_spread, minf(1.0, delta * 14.0))

	_animate_survivor(delta, spd)
	_animate_weapons(delta, spd)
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
			_muzzle_light.light_energy = 7.2 * active_muzzle_scale
			_muzzle_flash_mesh.visible = true
			_muzzle_flash_mesh.scale = Vector3.ONE * active_muzzle_scale * randf_range(0.85, 1.25)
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
		if _reload_timer <= 0.0:
			_finish_reload()


func _update_survival_stats(delta: float) -> void:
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
	var leg_l: Node3D = _rig["leg_l"] as Node3D
	var leg_r: Node3D = _rig["leg_r"] as Node3D
	if speed > 0.2:
		_anim_t += delta * (speed * 2.1)
		leg_l.rotation.x = sin(_anim_t) * 0.65
		leg_r.rotation.x = -sin(_anim_t) * 0.65
	else:
		leg_l.rotation.x = lerpf(leg_l.rotation.x, 0.0, minf(1.0, delta * 10.0))
		leg_r.rotation.x = lerpf(leg_r.rotation.x, 0.0, minf(1.0, delta * 10.0))
	vis.scale.y = lerpf(vis.scale.y, 0.72 if GameState.is_crouching else 1.0, minf(1.0, delta * 10.0))


func _animate_weapons(delta: float, speed: float) -> void:
	if _hitstop_timer > 0.0:
		return
	if speed > 0.25:
		_bob_t += delta * (10.5 if is_sprinting else 6.8)
	else:
		_bob_t += delta * 1.6
	var bob_amp: float = (0.024 if is_sprinting else 0.012) if speed > 0.25 else 0.003
	if is_ads:
		bob_amp *= 0.28
	var bob_x: float = cos(_bob_t * 0.5) * bob_amp
	var bob_y: float = absf(sin(_bob_t)) * bob_amp

	# Third-person pivot kick/sway
	var tp_pivot: Node3D = _rig.get("weapon_pivot") as Node3D
	if tp_pivot != null and _melee_timer <= 0.12:
		tp_pivot.position = Vector3(0.26, 1.15 + bob_y * 0.7, -0.45 + _gun_kick_z)
		tp_pivot.rotation.x = _gun_kick_pitch

	# First-person viewmodel positioning
	if _fp_weapon_holder != null:
		_fp_weapon_holder.visible = (camera_mode == CameraMode.FIRST_PERSON) and (active_vehicle == null)
		if _fp_weapon_holder.visible:
			var target_pos: Vector3 = Vector3(0.0, -0.17, -0.36) if is_ads else Vector3(0.26, -0.24, -0.5)
			if is_reloading:
				target_pos.y -= 0.16
			target_pos += Vector3(bob_x, -bob_y, _gun_kick_z * 1.45)
			_fp_weapon_holder.position = _fp_weapon_holder.position.lerp(target_pos, minf(1.0, delta * 15.0))
			var reload_tilt: float = -0.55 if is_reloading else 0.0
			_fp_weapon_holder.rotation.x = lerpf(_fp_weapon_holder.rotation.x, _gun_kick_pitch * 1.35 + reload_tilt, minf(1.0, delta * 16.0))


func add_look_delta(delta_px: Vector2) -> void:
	var sens: float = GameState.look_sensitivity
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
			var target_y: float = 1.25 if GameState.is_crouching else 1.62
			_cam_pivot.position = Vector3(0, target_y, 0)
			_cam_pivot.rotation = Vector3(clampf(_pitch + _recoil_pitch_kick, -0.82, 0.72), 0.0, 0.0)
			var dest: Vector3 = Vector3(0.78, 0.42, 3.05) if is_ads else Vector3(0.95, 0.72, 4.6)
			camera.position = camera.position.lerp(dest, minf(1.0, delta * 10.5)) + shake_off
			camera.rotation = Vector3.ZERO
			camera.fov = lerpf(camera.fov, ads_fov if is_ads else 68.0, minf(1.0, delta * 11.0))
			_flashlight.position = Vector3(0.26, 0.0, -0.35)
			_flashlight.rotation = Vector3.ZERO
		CameraMode.FIRST_PERSON:
			var target_y: float = 1.15 if GameState.is_crouching else 1.62
			_cam_pivot.position = Vector3(0, target_y, 0)
			_cam_pivot.rotation = Vector3(clampf(_pitch + _recoil_pitch_kick, -0.82, 0.72), 0.0, 0.0)
			camera.position = Vector3(0, 0, -0.08) + shake_off
			camera.rotation = Vector3.ZERO
			camera.fov = lerpf(camera.fov, ads_fov if is_ads else 74.0, minf(1.0, delta * 11.5))
			_flashlight.position = Vector3(0.2, -0.1, -0.25)
			_flashlight.rotation = Vector3.ZERO
		CameraMode.ISOMETRIC:
			_cam_pivot.position = Vector3(0, 1.0, 0)
			_cam_pivot.rotation = Vector3(-0.78, _iso_yaw - rotation.y, 0.0)
			camera.position = camera.position.lerp(Vector3(0, 0.0, 18.0), minf(1.0, delta * 8.0)) + shake_off
			camera.rotation = Vector3.ZERO
			camera.fov = lerpf(camera.fov, 54.0, minf(1.0, delta * 8.0))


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
	var any_hit: bool = false
	var any_head: bool = false
	var any_kill: bool = false
	var any_ricochet: bool = false

	for p in range(pellets):
		var dir: Vector3 = (base_dir + Vector3(randf_range(-sp, sp), randf_range(-sp, sp), randf_range(-sp, sp))).normalized()
		var hit_end: Vector3 = origin + dir * float(stats["range"])
		var query := PhysicsRayQueryParameters3D.create(origin, hit_end)
		query.exclude = [get_rid()]
		query.collision_mask = 1 | 4
		var res: Dictionary = space.intersect_ray(query)
		if res.size() > 0:
			hit_end = res["position"] as Vector3
			var collider: Object = res["collider"] as Object
			if collider is Node and (collider as Node).is_in_group("zombies") and collider.has_method("take_damage"):
				var z_node := collider as Node3D
				if not bool(z_node.get("is_dead")):
					var arch: String = str(z_node.get("archetype"))
					var rel_y: float = hit_end.y - z_node.global_position.y
					var hs_thresh: float = 2.25 if arch == "brute" else (0.42 if arch == "crawler" else 1.32)
					var is_head: bool = rel_y > hs_thresh
					var dmg: float = float(stats["damage"])
					if is_head:
						# Scale relative to ZombieAI's built-in 1.85x headshot bonus so weapons feel distinct
						dmg *= (hs_mult / 1.85)
					elif arch == "riot":
						var z_fwd: Vector3 = -z_node.global_transform.basis.z
						var to_src: Vector3 = (global_position - z_node.global_position).normalized()
						if z_fwd.dot(to_src) > 0.35:
							any_ricochet = true
							# Allow high-pierce weapons (sniper/revolver/heavy_barrel) to punch through Riot shield better
							dmg *= lerpf(1.0, 1.0 / 0.45, armor_pierce) * 0.85

					z_node.call("take_damage", dmg, is_head, global_position)
					any_hit = true
					if is_head:
						any_head = true
					var now_dead: bool = bool(z_node.get("is_dead"))
					if now_dead:
						any_kill = true
						var k_label: String = "%s HS" % arch.to_upper() if is_head else "%s DOWN" % arch.to_upper()
						GameState.emit_hit_confirmed(is_head, true, k_label, arch in ["brute", "riot"])

		if p < _tracers.size():
			_spawn_tracer(p, start_visual, hit_end)

	# Layered audio & hitmarker feedback
	if any_hit:
		if any_head:
			AudioSynth.play("headshot_dink", -2.5, 0.06)
		elif any_ricochet:
			AudioSynth.play("armor_ricochet", -4.0, 0.09)
		else:
			AudioSynth.play("hit", -5.5, 0.14)
		if any_kill:
			AudioSynth.play("kill_chime", -5.0, 0.05)
			if wid in ["revolver", "sniper"] and any_head:
				_hitstop_timer = 0.032
		else:
			GameState.emit_hit_confirmed(any_head, false)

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
	is_reloading = true
	AudioSynth.play("reload", -4.0)
	GameState.push_notification("RELOADING...", Color(0.95, 0.88, 0.45))


func _finish_reload() -> void:
	is_reloading = false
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
	if _melee_timer > 0.0 or active_vehicle != null:
		return
	_melee_timer = 0.40
	var combo_sign: float = float(_melee_combo_dir)
	_melee_combo_dir = -_melee_combo_dir
	AudioSynth.play("melee", -3.0, 0.14)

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
	var fwd: Vector3 = -global_transform.basis.z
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
			if d < 3.25 and (d < 0.5 or fwd.dot(diff.normalized()) > 0.08):
				hits += 1
				var arch: String = str(zn.get("archetype"))
				zn.call("take_damage", 56.0, false, global_position)
				var now_dead: bool = bool(zn.get("is_dead"))
				if now_dead:
					any_kill = true
					GameState.emit_hit_confirmed(false, true, "%s BAT" % arch.to_upper(), arch in ["brute", "riot"])
	if hits > 0:
		AudioSynth.play("melee_hit", -1.5, 0.12)
		if any_kill:
			AudioSynth.play("kill_chime", -5.0, 0.08)
		else:
			GameState.emit_hit_confirmed(false, false)
		_shake = minf(0.42, _shake + 0.2)
		_hitstop_timer = 0.032
	GameState.noise_level = maxf(GameState.noise_level, 8.5)


func throw_current() -> void:
	if active_vehicle != null:
		return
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
	if active_vehicle != null:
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

