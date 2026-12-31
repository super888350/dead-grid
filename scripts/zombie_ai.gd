class_name ZombieAI
extends CharacterBody3D
## Zombie AI supporting 5 archetypes: shambler, runner, brute, crawler, riot.
## Features boid separation, Brute telegraphed ground-slam AoE, Runner flanking weave,
## Crawler ambush leap, Riot shield ricochet sparks, hit-flash/squash juice & world HP bars.

@export var archetype: String = "shambler"

var hp: float = 75.0
var max_hp: float = 75.0
var base_speed: float = 2.6
var attack_damage: float = 11.0
var attack_range: float = 1.75
var detection_range: float = 26.0
var is_dead: bool = false

var _rig: Dictionary = {}
var _target_pos: Vector3 = Vector3.ZERO
var _state: String = "wander" # wander, investigate, chase
var _attack_cd: float = 0.0
var _wander_timer: float = 2.0
var _anim_t: float = 0.0
var _hit_flash: float = 0.0
var _flash_active: bool = false
var _squash: float = 0.0
var _flare_target: Vector3 = Vector3.INF
var _flare_timer: float = 0.0
var _groan_timer: float = 4.0
var _knockback: Vector3 = Vector3.ZERO
var _last_hit_dir: Vector3 = Vector3.BACK
var _base_scale: float = 1.0

# Cached rig references
var _flash_meshes: Array[MeshInstance3D] = []
var _vein_mats: Array[ShaderMaterial] = []
var _hp_bar_root: Node3D = null
var _hp_bar_fill: Node3D = null
var _shield_node: Node3D = null
var _jaw_node: Node3D = null
var _shield_kick: float = 0.0

# Boid separation steering (throttled per-agent for Android FPS)
var _sep_timer: float = 0.0
var _sep_vec: Vector3 = Vector3.ZERO

# Runner flanking weave
var _weave_phase: float = 0.0
var _weave_sign: float = 1.0

# Brute ground-slam telegraph state
var _slam_state: String = "none" # none, windup, recover
var _slam_timer: float = 0.0
var _slam_cd: float = 2.0
var _slam_ring: MeshInstance3D = null

# Crawler ambush leap state
var _leap_cd: float = 1.2
var _leap_windup: float = 0.0
var _leap_active: float = 0.0
var _leap_vel: Vector3 = Vector3.ZERO

# Diegetic audio telegraph & obstacle-slide steering
var _shriek_cd: float = 0.0
var _was_chasing: bool = false
var _slide_timer: float = 0.0
var _slide_bias: float = 1.0


func _ready() -> void:
	add_to_group("zombies")
	collision_layer = 4 # Zombie layer
	collision_mask = 1 | 2 | 4 | 8

	_setup_stats()
	_rig = MeshFactory.build_zombie_rig(archetype)
	add_child(_rig["root"] as Node3D)

	_base_scale = float(_rig.get("scale_base", 1.0))
	_hp_bar_root = _rig.get("hp_bar_root") as Node3D
	_hp_bar_fill = _rig.get("hp_bar_fill") as Node3D
	_shield_node = _rig.get("shield") as Node3D
	_jaw_node = _rig.get("jaw") as Node3D

	var fm: Variant = _rig.get("flash_meshes")
	if fm is Array:
		for m: Variant in fm:
			if m is MeshInstance3D:
				_flash_meshes.append(m as MeshInstance3D)

	var vm: Variant = _rig.get("vein_mats")
	if vm is Array:
		for mat_v: Variant in vm:
			if mat_v is ShaderMaterial:
				_vein_mats.append(mat_v as ShaderMaterial)

	if _hp_bar_root != null and archetype == "riot":
		_hp_bar_root.visible = false

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	if archetype == "crawler":
		cap.radius = 0.42
		cap.height = 0.65
		cs.position = Vector3(0.0, 0.4, 0.0)
	elif archetype == "brute":
		cap.radius = 0.85
		cap.height = 3.1
		cs.position = Vector3(0.0, 1.55, 0.0)
	else:
		cap.radius = 0.42
		cap.height = 1.75
		cs.position = Vector3(0.0, 0.88, 0.0)
	cs.shape = cap
	add_child(cs)

	if position.y < 0.0:
		position.y = 0.0
	_target_pos = global_position
	_groan_timer = randf_range(3.0, 9.0)
	_sep_timer = randf_range(0.0, 0.09)
	_weave_phase = randf() * TAU
	_weave_sign = -1.0 if randf() < 0.5 else 1.0
	_slide_bias = -1.0 if randf() < 0.5 else 1.0


func _setup_stats() -> void:
	match archetype:
		"runner":
			max_hp = 55.0
			base_speed = 5.45
			attack_damage = 10.0
			detection_range = 32.0
		"brute":
			max_hp = 380.0
			base_speed = 3.2
			attack_damage = 28.0
			attack_range = 2.65
			detection_range = 36.0
		"crawler":
			max_hp = 48.0
			base_speed = 4.35
			attack_damage = 9.0
			detection_range = 22.0
		"riot":
			max_hp = 165.0
			base_speed = 2.85
			attack_damage = 15.0
			detection_range = 26.0
		_:
			max_hp = 72.0
			base_speed = 2.65
			attack_damage = 11.0
	hp = max_hp


func _physics_process(delta: float) -> void:
	if is_dead:
		return

	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or not is_instance_valid(player):
		return

	# Keep zombies idling peacefully while on the live 3D Title Screen
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("is_in_title") and bool(hud.call("is_in_title")):
		_animate(delta, 0.0)
		if archetype == "brute":
			_update_vein_energy(0.85 + sin(Time.get_ticks_msec() * 0.004) * 0.25)
		return

	var dist_to_player: float = global_position.distance_to(player.global_position)
	# Despawn far behind player to keep Android FPS silky smooth
	if dist_to_player > 125.0:
		queue_free()
		return

	var is_night: bool = GameState.is_night()
	var night_mult: float = 1.36 if (is_night and archetype == "runner") else (1.14 if is_night else 1.0)
	var eff_detection: float = detection_range * (1.18 if (is_night and archetype == "runner") else 1.0)
	var move_speed: float = base_speed * night_mult

	_attack_cd = maxf(0.0, _attack_cd - delta)
	_slam_cd = maxf(0.0, _slam_cd - delta)
	_leap_cd = maxf(0.0, _leap_cd - delta)
	_shriek_cd = maxf(0.0, _shriek_cd - delta)
	_slide_timer = maxf(0.0, _slide_timer - delta)
	_flare_timer = maxf(0.0, _flare_timer - delta)
	if _flare_timer <= 0.0:
		_flare_target = Vector3.INF

	# Update world-space HP bar orientation & visibility
	_update_hp_bar(dist_to_player)

	# Brute ground-slam state machine takes priority over normal chase movement
	if archetype == "brute" and _slam_state != "none":
		_process_brute_slam(delta, player, dist_to_player)
		_update_hit_juice(delta)
		return

	# Target decision
	var chase_pos := Vector3.INF
	if _flare_target != Vector3.INF:
		_state = "investigate"
		chase_pos = _flare_target
	elif dist_to_player <= eff_detection:
		_state = "chase"
		chase_pos = player.global_position
	elif _state == "investigate":
		chase_pos = _target_pos
		if global_position.distance_to(_target_pos) < 2.2:
			_state = "wander"
	else:
		_state = "wander"
		_wander_timer -= delta
		if _wander_timer <= 0.0:
			_wander_timer = randf_range(2.5, 5.5)
			var a: float = randf() * TAU
			_target_pos = global_position + Vector3(cos(a), 0.0, sin(a)) * randf_range(5.0, 12.0)
		chase_pos = _target_pos
		move_speed *= 0.42

	# Runner diegetic alert shriek when engaging chase
	var is_chasing_now: bool = (_state == "chase" and _flare_target == Vector3.INF)
	if is_chasing_now and not _was_chasing and archetype == "runner" and _shriek_cd <= 0.0 and dist_to_player < 28.0:
		_shriek_cd = 7.5
		AudioSynth.play("runner_shriek", -5.0, 0.12)
	_was_chasing = is_chasing_now

	# Trigger Brute telegraphed ground slam AoE
	if archetype == "brute" and is_chasing_now:
		if dist_to_player <= 4.3 and _slam_cd <= 0.0:
			_start_brute_slam()
			_update_hit_juice(delta)
			return

	# Boid-like local separation steering so hordes spread organically
	if dist_to_player < 34.0:
		_sep_timer -= delta
		if _sep_timer <= 0.0:
			_sep_timer = randf_range(0.07, 0.11)
			_sep_vec = _compute_separation()
	else:
		_sep_vec = Vector3.ZERO

	var dir: Vector3 = chase_pos - global_position
	dir.y = 0.0
	var dir_len: float = dir.length()
	var desired_vel := Vector3.ZERO

	# Crawler ambush leap handling
	if archetype == "crawler" and is_chasing_now:
		if _leap_windup > 0.0:
			_leap_windup = maxf(0.0, _leap_windup - delta)
			if dir_len > 0.1:
				var face_yaw: float = atan2(-dir.x, -dir.z)
				rotation.y = lerp_angle(rotation.y, face_yaw, delta * 12.0)
			if _leap_windup <= 0.0:
				var lunge_dir: Vector3 = dir.normalized() if dir_len > 0.1 else -global_transform.basis.z
				_leap_vel = lunge_dir * 11.2
				_leap_active = 0.34
				velocity.y = 4.4
				_leap_cd = 3.8
				AudioSynth.play("crawler_hiss", -5.0, 0.18)
		elif _leap_active > 0.0:
			_leap_active = maxf(0.0, _leap_active - delta)
			_leap_vel = _leap_vel.lerp(Vector3.ZERO, delta * 3.8)
			desired_vel = _leap_vel
		elif is_on_floor() and _leap_cd <= 0.0 and dist_to_player > 2.2 and dist_to_player < 5.8:
			_leap_windup = 0.16
			_squash = 0.7

	if desired_vel == Vector3.ZERO and _leap_windup <= 0.0:
		if dir_len > 0.25:
			var move_dir: Vector3 = dir / dir_len
			# Runner sinusoidal flanking weave while closing
			if archetype == "runner" and _state == "chase" and dist_to_player > 2.1 and dist_to_player < 15.0:
				_weave_phase += delta * (4.8 if is_night else 3.8)
				var side := Vector3(-move_dir.z, 0.0, move_dir.x)
				var weave_amt: float = sin(_weave_phase) * _weave_sign * clampf((dist_to_player - 2.0) / 6.0, 0.15, 0.58)
				move_dir = (move_dir + side * weave_amt).normalized()

			# Smooth obstacle-slide tangent when rubbing against barriers/vehicles
			if _slide_timer > 0.0:
				var tang := Vector3(-move_dir.z, 0.0, move_dir.x) * _slide_bias
				move_dir = (move_dir * 0.45 + tang * 0.85).normalized()

			# Blend separation vector gently so zombies fan out without stalling
			var sep_strength: float = 0.55 if _state == "chase" else 0.75
			if _sep_vec.length_squared() > 0.001:
				move_dir = (move_dir + _sep_vec * sep_strength).normalized()

			var target_yaw: float = atan2(-move_dir.x, -move_dir.z)
			rotation.y = lerp_angle(rotation.y, target_yaw, delta * (8.2 if archetype == "runner" else 6.5))
			desired_vel = move_dir * move_speed

	velocity.x = desired_vel.x + _knockback.x
	velocity.z = desired_vel.z + _knockback.z
	_knockback = _knockback.lerp(Vector3.ZERO, delta * 8.5)

	if not is_on_floor():
		velocity.y -= 18.0 * delta
	elif _leap_active <= 0.0:
		velocity.y = 0.0

	move_and_slide()

	if is_on_wall() and _state in ["chase", "investigate"] and _slide_timer <= 0.0:
		_slide_timer = 0.42
		if randf() < 0.28:
			_slide_bias = -_slide_bias

	# Attack player
	var eff_range: float = attack_range + (0.55 if _leap_active > 0.0 else 0.0)
	if is_chasing_now and dist_to_player <= eff_range and _attack_cd <= 0.0:
		_attack_cd = 1.25 if archetype == "brute" else (0.78 if archetype == "runner" else 0.95)
		if player.has_method("receive_zombie_hit"):
			player.call("receive_zombie_hit", attack_damage)
		if archetype == "brute":
			AudioSynth.play("brute_roar", -3.0)
		_squash = 0.45

	# Ambient groans & Brute idle vein throb (clamped to prevent bloom blowout)
	_groan_timer -= delta
	if _groan_timer <= 0.0 and dist_to_player < 26.0:
		_groan_timer = randf_range(5.0, 12.0)
		AudioSynth.play("brute_roar" if archetype == "brute" else "zombie_groan", -10.0)

	if archetype == "brute":
		_update_vein_energy(0.95 + sin(Time.get_ticks_msec() * 0.005) * 0.3)

	_animate(delta, desired_vel.length())
	_update_hit_juice(delta)


func _compute_separation() -> Vector3:
	var sep_radius: float = 2.8 if archetype == "brute" else 1.85
	var sep_sq: float = sep_radius * sep_radius
	var push := Vector3.ZERO
	var count: int = 0
	for n: Node in get_tree().get_nodes_in_group("zombies"):
		if n == self or not (n is ZombieAI):
			continue
		var other := n as ZombieAI
		if other.is_dead:
			continue
		var diff: Vector3 = global_position - other.global_position
		diff.y = 0.0
		var dsq: float = diff.length_squared()
		if dsq > 0.0004 and dsq < sep_sq:
			var d: float = sqrt(dsq)
			var weight: float = 1.0 - (d / sep_radius)
			push += (diff / d) * weight
			count += 1
			if count >= 6:
				break
	if push.length_squared() > 1.21:
		push = push.normalized() * 1.1
	return push


func _start_brute_slam() -> void:
	_slam_state = "windup"
	_slam_timer = 0.78
	_slam_cd = 4.6
	velocity.x = 0.0
	velocity.z = 0.0
	AudioSynth.play("brute_roar", -2.0, 0.06)

	if _slam_ring == null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.24, 0.1, 0.48)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_slam_ring = MeshFactory.add_cyl(self, 1.0, 1.0, 0.05, Vector3(0.0, 0.08, 0.0), mat, 20)
	_slam_ring.visible = true
	_slam_ring.scale = Vector3(0.8, 1.0, 0.8)


func _process_brute_slam(delta: float, player: Node3D, dist_to_player: float) -> void:
	_slam_timer -= delta
	var torso: Node3D = _rig.get("torso") as Node3D
	var arm_l: Node3D = _rig.get("arm_l") as Node3D
	var arm_r: Node3D = _rig.get("arm_r") as Node3D

	if _slam_state == "windup":
		var t: float = clampf(1.0 - (_slam_timer / 0.78), 0.0, 1.0)
		var to_p: Vector3 = player.global_position - global_position
		to_p.y = 0.0
		if to_p.length() > 0.2:
			rotation.y = lerp_angle(rotation.y, atan2(-to_p.x, -to_p.z), delta * 4.0)
		velocity.x = _knockback.x * 0.25
		velocity.z = _knockback.z * 0.25
		_knockback = _knockback.lerp(Vector3.ZERO, delta * 9.0)
		if not is_on_floor():
			velocity.y -= 18.0 * delta
		move_and_slide()

		# Exaggerated anime anticipation crouch -> coil upward before slam!
		var root_vis: Node3D = _rig["root"] as Node3D
		if t < 0.45:
			var c: float = t / 0.45
			root_vis.scale = _base_scale * Vector3(1.0 + c * 0.14, 1.0 - c * 0.16, 1.0 + c * 0.14)
		else:
			var u: float = (t - 0.45) / 0.55
			root_vis.scale = _base_scale * Vector3(1.14 - u * 0.22, 0.84 + u * 0.28, 1.14 - u * 0.22)
		if torso != null:
			torso.rotation.x = lerpf(0.18, -0.38, t)
		if arm_l != null:
			arm_l.rotation.x = lerpf(0.18, -1.55, t)
		if arm_r != null:
			arm_r.rotation.x = lerpf(0.2, -1.55, t)
		if _jaw_node != null:
			_jaw_node.rotation.x = lerpf(0.15, 0.62, t)
		_update_vein_energy(1.0 + t * 1.15 + sin(t * 26.0) * 0.28)

		if _slam_ring != null:
			var r_scale: float = lerpf(1.0, 4.4, t)
			_slam_ring.scale = Vector3(r_scale, 1.0, r_scale)

		if _slam_timer <= 0.0:
			_execute_brute_slam(player, dist_to_player)
	else:
		# Recover pause
		var t: float = clampf(1.0 - (_slam_timer / 0.42), 0.0, 1.0)
		velocity.x = _knockback.x * 0.2
		velocity.z = _knockback.z * 0.2
		_knockback = _knockback.lerp(Vector3.ZERO, delta * 9.0)
		if not is_on_floor():
			velocity.y -= 18.0 * delta
		move_and_slide()
		if torso != null:
			torso.rotation.x = lerpf(0.48, 0.18, t)
		if arm_l != null:
			arm_l.rotation.x = lerpf(0.65, 0.18, t)
		if arm_r != null:
			arm_r.rotation.x = lerpf(0.65, 0.2, t)
		_update_vein_energy(lerpf(2.1, 0.9, t))
		if _slam_timer <= 0.0:
			_slam_state = "none"
			if _jaw_node != null:
				_jaw_node.rotation.x = 0.15


func _execute_brute_slam(player: Node3D, dist_to_player: float) -> void:
	_slam_state = "recover"
	_slam_timer = 0.42
	_squash = 1.0
	if _slam_ring != null:
		_slam_ring.visible = false

	# Expanding shockwave ring burst + rock/dust debris + dark-violet energy sparks
	var parent_node: Node = get_parent()
	if parent_node != null:
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.albedo_color = Color(1.0, 0.24, 0.48, 0.88)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var wave := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 1.0
		cyl.bottom_radius = 1.0
		cyl.height = 0.14
		cyl.radial_segments = 18
		wave.mesh = cyl
		wave.material_override = ring_mat
		wave.position = global_position + Vector3(0.0, 0.12, 0.0)
		parent_node.add_child(wave)
		var tw := wave.create_tween()
		tw.set_parallel(true)
		tw.tween_property(wave, "scale", Vector3(5.2, 0.4, 5.2), 0.36)
		tw.tween_property(ring_mat, "albedo_color:a", 0.0, 0.36)
		tw.chain().tween_callback(wave.queue_free)

		_spawn_burst(global_position + Vector3(0.0, 0.35, 0.0), Color(0.58, 0.48, 0.52), 14, 7.5, true, 0.75)
		_spawn_burst(global_position + Vector3(0.0, 0.5, 0.0), Color(0.76, 0.22, 0.92), 10, 8.2, false, 0.9)

	AudioSynth.play("brute_slam", -1.0, 0.08)
	AudioSynth.play("brute_roar", -4.5, 0.1)
	if dist_to_player <= 4.6:
		if player.has_method("receive_zombie_hit"):
			player.call("receive_zombie_hit", attack_damage * 1.15)
		if player is CharacterBody3D:
			var push_dir: Vector3 = player.global_position - global_position
			push_dir.y = 0.0
			if push_dir.length() > 0.05:
				var pb := player as CharacterBody3D
				pb.velocity += push_dir.normalized() * 8.5

	# Knock nearby smaller zombies slightly outward for boss weight
	for n: Node in get_tree().get_nodes_in_group("zombies"):
		if n == self or not (n is ZombieAI):
			continue
		var z := n as ZombieAI
		if z.is_dead:
			continue
		var diff: Vector3 = z.global_position - global_position
		diff.y = 0.0
		if diff.length() < 5.0 and diff.length() > 0.1:
			z._knockback += diff.normalized() * 6.0


func _update_vein_energy(energy: float) -> void:
	for vm: ShaderMaterial in _vein_mats:
		vm.set_shader_parameter("emission_energy", energy)


func _update_hp_bar(dist_to_player: float) -> void:
	if _hp_bar_root == null or _hp_bar_fill == null:
		return
	var should_show: bool = (archetype == "brute" and dist_to_player < 38.0) or (hp < max_hp and dist_to_player < 32.0)
	_hp_bar_root.visible = should_show
	if not should_show:
		return
	var ratio: float = clampf(hp / maxf(max_hp, 1.0), 0.001, 1.0)
	_hp_bar_fill.scale.x = ratio
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		_hp_bar_root.look_at(cam.global_position, Vector3.UP)


func _animate(delta: float, speed: float) -> void:
	_anim_t += delta * (1.8 + speed * (2.15 if archetype == "runner" else 1.45))
	var root_vis: Node3D = _rig["root"] as Node3D
	var leg_l: Node3D = _rig.get("leg_l") as Node3D
	var leg_r: Node3D = _rig.get("leg_r") as Node3D
	var arm_l: Node3D = _rig.get("arm_l") as Node3D
	var arm_r: Node3D = _rig.get("arm_r") as Node3D
	var torso: Node3D = _rig.get("torso") as Node3D
	var head: Node3D = _rig.get("head") as Node3D

	if speed > 0.2:
		if archetype == "crawler":
			if arm_l != null: arm_l.rotation.y = sin(_anim_t * 1.45) * 0.34
			if arm_r != null: arm_r.rotation.y = sin(_anim_t * 1.45) * 0.34
			if torso != null: torso.rotation.z = sin(_anim_t * 1.2) * 0.14
			root_vis.position.y = absf(sin(_anim_t * 1.45)) * 0.04
		elif archetype == "shambler":
			# Asymmetric shambler limp/drag + shoulder roll + slight stomp bob
			if leg_l != null: leg_l.rotation.x = sin(_anim_t) * 0.6
			if leg_r != null: leg_r.rotation.x = -sin(_anim_t) * 0.34 + 0.12
			if arm_l != null: arm_l.rotation.x = sin(_anim_t) * 0.24
			if arm_r != null: arm_r.rotation.x = -sin(_anim_t) * 0.14 + 0.12
			if torso != null:
				torso.rotation.z = sin(_anim_t) * 0.095 + 0.06
			root_vis.position.y = absf(sin(_anim_t)) * 0.065
		elif archetype == "runner":
			# Explosive forward-pitched anime sprint + hop bob
			if leg_l != null: leg_l.rotation.x = sin(_anim_t) * 0.78
			if leg_r != null: leg_r.rotation.x = -sin(_anim_t) * 0.78
			if arm_l != null: arm_l.rotation.x = sin(_anim_t) * 0.44
			if arm_r != null: arm_r.rotation.x = -sin(_anim_t) * 0.44
			if torso != null:
				torso.rotation.z = sin(_anim_t) * 0.08
				torso.rotation.x = 0.46 + sin(_anim_t * 2.0) * 0.07
			root_vis.position.y = absf(sin(_anim_t)) * 0.13
		else:
			var stride: float = 0.44 if archetype == "brute" else 0.52
			if leg_l != null: leg_l.rotation.x = sin(_anim_t) * stride
			if leg_r != null: leg_r.rotation.x = -sin(_anim_t) * stride
			var arm_amp: float = 0.26 if archetype == "brute" else 0.18
			if arm_l != null: arm_l.rotation.x = sin(_anim_t) * arm_amp
			if arm_r != null: arm_r.rotation.x = -sin(_anim_t) * arm_amp
			if torso != null:
				torso.rotation.z = sin(_anim_t) * (0.09 if archetype == "brute" else 0.05)
			root_vis.position.y = absf(sin(_anim_t)) * (0.1 if archetype == "brute" else 0.05)
	else:
		# Expressive idle hunched breathing/sway so live world & title screen breathe
		if leg_l != null: leg_l.rotation.x = lerpf(leg_l.rotation.x, 0.0, delta * 6.0)
		if leg_r != null: leg_r.rotation.x = lerpf(leg_r.rotation.x, 0.0, delta * 6.0)
		if torso != null and archetype != "runner" and archetype != "crawler":
			torso.rotation.z = sin(_anim_t * 0.58) * 0.045
		root_vis.position.y = sin(_anim_t * 0.85) * 0.02

	if head != null and archetype != "crawler":
		head.rotation.y = sin(_anim_t * 0.35) * 0.11

	if _shield_node != null:
		if _shield_kick > 0.0:
			_shield_kick = maxf(0.0, _shield_kick - delta * 6.0)
			_shield_node.rotation.y = sin(_shield_kick * PI) * 0.35
		else:
			_shield_node.rotation.y = 0.0


func _update_hit_juice(delta: float) -> void:
	var root: Node3D = _rig["root"] as Node3D

	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 8.0)
		root.rotation.x = sin(_hit_flash * PI) * 0.24
		root.rotation.z = sin(_hit_flash * PI * 2.0) * 0.09
		if _hit_flash <= 0.0 and _flash_active:
			_set_flash_overlay(null)
	else:
		root.rotation.x = lerpf(root.rotation.x, 0.0, delta * 12.0)
		root.rotation.z = lerpf(root.rotation.z, 0.0, delta * 12.0)

	if _squash > 0.0:
		_squash = maxf(0.0, _squash - delta * 6.5)
		root.scale = _base_scale * Vector3(1.0 + _squash * 0.18, 1.0 - _squash * 0.16, 1.0 + _squash * 0.18)
	elif _slam_state != "windup":
		root.scale = Vector3.ONE * _base_scale


func _set_flash_overlay(mat: Material) -> void:
	_flash_active = mat != null
	for m: MeshInstance3D in _flash_meshes:
		if is_instance_valid(m):
			m.material_overlay = mat


func _spawn_burst(pos: Vector3, color: Color, count: int, speed: float, large: bool = false, upward: float = 0.45) -> void:
	var parent_node: Node = get_parent()
	if parent_node == null:
		return
	var p := CPUParticles3D.new()
	p.position = pos
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = count
	p.lifetime = 0.48 if large else 0.34
	p.mesh = MeshFactory.get_particle_box_mesh(large)
	p.direction = Vector3(0.0, upward, 0.0)
	p.spread = 82.0
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, -14.0, 0.0)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.25

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	p.material_override = mat

	parent_node.add_child(p)
	p.emitting = true
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.create_timer(p.lifetime + 0.15).timeout.connect(p.queue_free)


func hear_noise(world_pos: Vector3, radius: float, is_flare: bool = false) -> void:
	if is_dead:
		return
	if global_position.distance_to(world_pos) <= radius:
		if is_flare:
			_flare_target = world_pos
			_flare_timer = 8.0
		else:
			_target_pos = world_pos
			if _state != "chase":
				_state = "investigate"


func take_damage(amount: float, is_headshot: bool = false, source_pos: Vector3 = Vector3.ZERO) -> void:
	if is_dead:
		return
	var dmg: float = amount
	var blocked_by_riot: bool = false
	if is_headshot:
		dmg *= 1.85
	# Riot armor reduces frontal body shots w/ metallic ricochet feedback!
	if archetype == "riot" and not is_headshot and source_pos != Vector3.ZERO:
		var fwd: Vector3 = -global_transform.basis.z
		var to_src: Vector3 = (source_pos - global_position).normalized()
		if fwd.dot(to_src) > 0.35:
			dmg *= 0.45
			blocked_by_riot = true
			_shield_kick = 1.0
			AudioSynth.play("armor_ricochet", -4.0, 0.14)

	hp -= dmg
	_hit_flash = 0.78
	_squash = 0.9 if is_headshot else 0.58

	var flash_col: Color = Color(0.68, 0.88, 1.0, 0.85) if blocked_by_riot else (Color(1.0, 0.84, 0.32, 0.9) if is_headshot else Color(1.0, 0.94, 0.9, 0.82))
	_set_flash_overlay(MeshFactory.get_hit_flash_material(flash_col))

	var hit_height: float = 0.32 if archetype == "crawler" else (2.1 if archetype == "brute" else 1.25)
	if is_headshot:
		hit_height += 0.35
	if blocked_by_riot:
		_spawn_burst(global_position + Vector3(0.0, 1.0, 0.0) - global_transform.basis.z * 0.48, Color(0.95, 0.86, 0.45), 6, 5.2, false, 0.35)
	else:
		# Crisp anime dark-violet + crimson spark bursts on flesh hits!
		_spawn_burst(global_position + Vector3(0.0, hit_height, 0.0), Color(0.92, 0.18, 0.34) if is_headshot else Color(0.68, 0.12, 0.24), 8 if is_headshot else 5, 5.6 if is_headshot else 4.2, false, 0.44)
		_spawn_burst(global_position + Vector3(0.0, hit_height, 0.0), Color(0.72, 0.28, 0.96), 4 if is_headshot else 2, 6.2, false, 0.6)

	if source_pos != Vector3.ZERO:
		var push: Vector3 = global_position - source_pos
		push.y = 0.0
		if push.length() > 0.01:
			_last_hit_dir = push.normalized()
			var kb_force: float = 1.9 if archetype == "brute" else (2.6 if blocked_by_riot else (7.0 if is_headshot else 5.5))
			_knockback += _last_hit_dir * kb_force
		hear_noise(source_pos, 40.0)

	if hp <= 0.0:
		_die(is_headshot)


func _die(is_headshot: bool) -> void:
	is_dead = true
	GameState.kills += 1
	if is_headshot:
		GameState.headshots += 1
	collision_layer = 0
	collision_mask = 0
	if _hp_bar_root != null:
		_hp_bar_root.visible = false
	if _slam_ring != null:
		_slam_ring.visible = false
	_set_flash_overlay(null)

	# Stylized anime death burst (crimson + dark-violet aura dissipate + dust)
	var burst_y: float = 0.35 if archetype == "crawler" else (1.7 if archetype == "brute" else 1.15)
	_spawn_burst(global_position + Vector3(0.0, burst_y, 0.0), Color(0.84, 0.14, 0.28), 16 if (is_headshot or archetype == "brute") else 10, 7.2 if archetype == "brute" else 5.8, archetype == "brute" or is_headshot, 0.55)
	_spawn_burst(global_position + Vector3(0.0, burst_y, 0.0), Color(0.68, 0.24, 0.95), 8 if archetype in ["brute", "runner", "riot"] else 4, 6.0, false, 0.7)
	_spawn_burst(global_position + Vector3(0.0, 0.25, 0.0), Color(0.55, 0.48, 0.54), 6, 3.2, false, 0.3)

	# Drop loot occasionally (Brutes & Riot always drop goodies!)
	var drop_chance: float = 1.0 if archetype in ["brute", "riot"] else 0.32
	if randf() < drop_chance and get_parent() != null:
		var lp := LootPickup.new()
		if archetype == "brute":
			lp.loot_type = "supply_crate"
		elif archetype == "riot":
			lp.loot_type = "ammo_556"
			lp.amount = 24
		else:
			lp.loot_type = "scrap" if randf() < 0.5 else "ammo_9mm"
			lp.amount = 6 if lp.loot_type == "scrap" else 12
		lp.position = global_position
		get_parent().add_child(lp)

	# Smooth ragdoll-like collapse & arm flail resting above the asphalt
	var root_vis: Node3D = _rig["root"] as Node3D
	var arm_l: Node3D = _rig.get("arm_l") as Node3D
	var arm_r: Node3D = _rig.get("arm_r") as Node3D
	var fall_angle: float = -PI * 0.48
	var local_dir: Vector3 = global_transform.basis.inverse() * _last_hit_dir
	var side_tilt: float = clampf(local_dir.x * 0.42, -0.42, 0.42)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(root_vis, "rotation:x", fall_angle, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(root_vis, "rotation:z", side_tilt, 0.28)
	tw.tween_property(root_vis, "position:y", 0.14, 0.28)
	if arm_l != null:
		tw.tween_property(arm_l, "rotation:z", -0.85, 0.26)
	if arm_r != null:
		tw.tween_property(arm_r, "rotation:z", 0.85, 0.26)
	tw.chain().tween_interval(1.1)
	tw.tween_property(root_vis, "position:y", -0.35, 0.45)
	tw.chain().tween_callback(queue_free)
