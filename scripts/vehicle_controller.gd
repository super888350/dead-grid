class_name VehicleController
extends CharacterBody3D
## Drivable weathered pickup truck with suspension pitch/roll, headlights, horn, fuel, impact sparks & meaty roadkill.

@export var max_speed: float = 22.0
@export var fuel: float = 100.0
@export var max_fuel: float = 100.0

var is_occupied: bool = false
var headlights_on: bool = true
var steer_input: float = 0.0
var throttle_input: float = 0.0

var _headlights: Array[SpotLight3D] = []
var _body_pivot: Node3D
var _current_speed: float = 0.0
var _prev_speed: float = 0.0
var _susp_pitch: float = 0.0
var _susp_roll: float = 0.0
var _impact_shake: float = 0.0
var _wall_hit_cd: float = 0.0
var _horn_cd: float = 0.0
var _hit_cooldowns: Dictionary = {}
var _rumble_time: float = 0.0


func _ready() -> void:
	add_to_group("vehicles")
	collision_layer = 8 # Vehicle layer
	collision_mask = 1 | 4 | 8

	_body_pivot = Node3D.new()
	_body_pivot.name = "BodyPivot"
	add_child(_body_pivot)

	var visual: Node3D = MeshFactory.build_pickup_truck(true)
	_body_pivot.add_child(visual)

	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 1.8, 4.6)
	cs.shape = box
	cs.position = Vector3(0.0, 0.9, 0.0)
	add_child(cs)

	for lx in [-0.75, 0.75]:
		var sl := SpotLight3D.new()
		sl.light_color = Color(1.0, 0.88, 0.62)
		sl.light_energy = 4.2
		sl.spot_range = 34.0
		sl.spot_angle = 40.0
		sl.position = Vector3(lx, 1.0, -2.4)
		_body_pivot.add_child(sl)
		_headlights.append(sl)


func _physics_process(delta: float) -> void:
	for sl in _headlights:
		sl.visible = headlights_on and (is_occupied or GameState.is_night())

	_wall_hit_cd = maxf(0.0, _wall_hit_cd - delta)
	_horn_cd = maxf(0.0, _horn_cd - delta)
	_impact_shake = maxf(0.0, _impact_shake - delta * 3.8)
	_prune_hit_cooldowns(delta)

	if not is_occupied:
		_current_speed = lerpf(_current_speed, 0.0, delta * 4.2)
		_susp_pitch = lerpf(_susp_pitch, 0.0, delta * 5.0)
		_susp_roll = lerpf(_susp_roll, 0.0, delta * 5.0)
		_apply_body_suspension(delta, 0.0)
		AudioSynth.set_engine_active(false)
		return

	_prev_speed = _current_speed
	var has_fuel: bool = fuel > 0.0
	var drive_input: float = throttle_input if has_fuel else 0.0

	if absf(drive_input) > 0.05 and has_fuel:
		fuel = maxf(0.0, fuel - delta * 0.92)
		var is_braking: bool = (_current_speed > 1.2 and drive_input < -0.1) or (_current_speed < -1.2 and drive_input > 0.1)
		var target_spd: float = drive_input * (max_speed if drive_input > 0.0 else max_speed * 0.56)
		var accel_rate: float = 5.8 if is_braking else (3.4 if drive_input > 0.0 else 3.8)
		_current_speed = lerpf(_current_speed, target_spd, delta * accel_rate)
	else:
		_current_speed = lerpf(_current_speed, 0.0, delta * 3.8)

	var spd_ratio: float = absf(_current_speed) / max_speed
	if absf(_current_speed) > 0.5:
		var dir_sign: float = 1.0 if _current_speed > 0.0 else -1.0
		var steer_curve: float = clampf(absf(_current_speed) / 7.5, 0.48, 1.0)
		if absf(_current_speed) > 14.0:
			steer_curve *= lerpf(1.0, 0.84, clampf((absf(_current_speed) - 14.0) / 8.0, 0.0, 1.0))
		rotation.y -= steer_input * dir_sign * delta * 2.35 * steer_curve

	var fwd: Vector3 = -global_transform.basis.z
	velocity = Vector3(fwd.x * _current_speed, velocity.y, fwd.z * _current_speed)
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	# Detect solid obstacle bumps for punchy feedback
	if get_slide_collision_count() > 0 and _wall_hit_cd <= 0.0:
		for i in range(get_slide_collision_count()):
			var col: KinematicCollision3D = get_slide_collision(i)
			if col == null:
				continue
			var n: Vector3 = col.get_normal()
			if absf(n.y) < 0.55 and absf(fwd.dot(n)) > 0.35 and absf(_current_speed) > 5.0:
				_wall_hit_cd = 0.45
				_impact_shake = maxf(_impact_shake, clampf(spd_ratio * 0.9, 0.25, 0.9))
				_spawn_impact_burst(col.get_position(), Color(1.0, 0.78, 0.35), 10)
				_current_speed *= 0.45
				AudioSynth.play("hit", -1.5, 0.14)
				break

	# Suspension pitch (accel squats back, brake dives forward) & turn roll
	var accel_val: float = (_current_speed - _prev_speed) / maxf(delta, 0.001)
	var target_pitch: float = clampf(accel_val * 0.0048, -0.075, 0.065)
	var target_roll: float = clampf(steer_input * spd_ratio * 0.105, -0.1, 0.1)
	_susp_pitch = lerpf(_susp_pitch, target_pitch, delta * 7.5)
	_susp_roll = lerpf(_susp_roll, target_roll, delta * 8.0)
	_apply_body_suspension(delta, spd_ratio)

	AudioSynth.set_engine_active(true, spd_ratio)
	GameState.noise_level = maxf(GameState.noise_level, 35.0 + spd_ratio * 58.0)

	# Engine alerts zombies & meaty roadkill impacts with cooldown
	if spd_ratio > 0.16:
		for z in get_tree().get_nodes_in_group("zombies"):
			if z is Node3D:
				var d: float = z.global_position.distance_to(global_position)
				if d < 3.1:
					var zid: int = z.get_instance_id()
					if not _hit_cooldowns.has(zid) and z.has_method("take_damage"):
						_hit_cooldowns[zid] = 0.65
						var dmg: float = 55.0 + 140.0 * spd_ratio
						z.take_damage(dmg, false, global_position)
						_spawn_impact_burst(z.global_position + Vector3(0.0, 0.9, 0.0), Color(0.95, 0.72, 0.25), 12)
						_impact_shake = maxf(_impact_shake, clampf(0.35 + spd_ratio * 0.55, 0.35, 0.9))
						_susp_pitch -= 0.032
						_current_speed *= 0.94
						AudioSynth.play("hit", -0.8, 0.12)
						var player: Node = get_tree().get_first_node_in_group("player")
						if player and player.has_method("add_camera_shake"):
							player.add_camera_shake(0.28 * spd_ratio)
				elif d < 34.0 and z.has_method("hear_noise"):
					z.hear_noise(global_position, 34.0)
		if absf(_current_speed) > 6.5:
			for bar in get_tree().get_nodes_in_group("explosive_barrels"):
				if bar is Node3D and bar.global_position.distance_to(global_position) < 2.95 and bar.has_method("take_damage"):
					bar.take_damage(45.0, false, global_position)
					_impact_shake = maxf(_impact_shake, 0.75)


func _apply_body_suspension(delta: float, spd_ratio: float) -> void:
	if _body_pivot == null:
		return
	_rumble_time += delta * (18.0 + spd_ratio * 28.0)
	var shake_x: float = sin(_rumble_time * 1.9) * _impact_shake * 0.08
	var shake_y: float = absf(cos(_rumble_time * 2.3)) * _impact_shake * 0.06
	var idle_bob: float = sin(_rumble_time) * (0.014 if is_occupied else 0.0)
	_body_pivot.position = Vector3(shake_x, idle_bob + shake_y, 0.0)
	_body_pivot.rotation = Vector3(_susp_pitch + shake_y * 0.25, 0.0, _susp_roll + shake_x * 0.4)


func _prune_hit_cooldowns(delta: float) -> void:
	if _hit_cooldowns.is_empty():
		return
	var expired: Array = []
	for key in _hit_cooldowns:
		var t: float = float(_hit_cooldowns[key]) - delta
		if t <= 0.0:
			expired.append(key)
		else:
			_hit_cooldowns[key] = t
	for key in expired:
		_hit_cooldowns.erase(key)


func _spawn_impact_burst(world_pos: Vector3, color: Color, amount_count: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = amount_count
	p.lifetime = 0.36
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 80.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 9.5
	p.gravity = Vector3(0.0, -18.0, 0.0)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.14, 0.14, 0.14)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mesh.material = mat
	p.mesh = mesh
	var parent_node: Node = get_parent()
	if parent_node:
		parent_node.add_child(p)
		p.global_position = world_pos
		p.emitting = true
		var timer: SceneTreeTimer = get_tree().create_timer(0.6)
		timer.timeout.connect(p.queue_free)


func toggle_headlights() -> bool:
	headlights_on = not headlights_on
	for sl in _headlights:
		sl.visible = headlights_on and (is_occupied or GameState.is_night())
	AudioSynth.play("reload", -8.0, 0.05)
	GameState.push_notification("HEADLIGHTS %s" % ("ON" if headlights_on else "OFF"), Color(1.0, 0.92, 0.65))
	return headlights_on


func honk_horn() -> void:
	if _horn_cd > 0.0:
		return
	_horn_cd = 0.75
	_susp_pitch += 0.015
	AudioSynth.play("horn", -2.0, 0.03)
	GameState.noise_level = maxf(GameState.noise_level, 88.0)
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D and z.global_position.distance_to(global_position) < 48.0 and z.has_method("hear_noise"):
			z.hear_noise(global_position, 48.0)


func refuel() -> bool:
	if GameState.fuel_cans <= 0 or fuel >= max_fuel - 2.0:
		return false
	GameState.fuel_cans -= 1
	fuel = minf(max_fuel, fuel + 55.0)
	GameState.inventory_changed.emit()
	GameState.push_notification("TRUCK REFUELED (+55%)", Color(1.0, 0.72, 0.28))
	AudioSynth.play("pickup", -3.0)
	return true


func get_fuel_ratio() -> float:
	return clampf(fuel / maxf(max_fuel, 1.0), 0.0, 1.0)


func get_speed_kmh() -> int:
	return int(absf(_current_speed) * 4.2)


func get_exit_position() -> Vector3:
	return global_position + global_transform.basis.x * -2.6 + Vector3(0.0, 0.35, 0.0)
