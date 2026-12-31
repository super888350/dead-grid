class_name Projectile
extends Node3D
## Throwables: Grenade (explosion AoE), Molotov (burning fire zone DoT), Flare (light + distracts zombies).

@export var kind: String = "grenade"
var velocity: Vector3 = Vector3.ZERO
var _fuse: float = 1.9
var _active: bool = false
var _effect_time: float = 0.0
var _tick_timer: float = 0.0
var _visual: Node3D
var _light: OmniLight3D
var _trail_particles: CPUParticles3D
var _effect_particles: CPUParticles3D
var _shockwave: MeshInstance3D
var _shockwave_age: float = 0.0
var _scorch_mesh: MeshInstance3D
var _base_light_energy: float = 4.5


func _ready() -> void:
	_visual = Node3D.new()
	add_child(_visual)

	match kind:
		"molotov":
			_fuse = 1.4
			var glass_mat := MeshFactory.make_cel_material(Color(0.76, 0.36, 0.12), 0.25, Color(0.95, 0.42, 0.08), 0.75, 0.018)
			var neck_mat := MeshFactory.make_cel_material(Color(0.56, 0.28, 0.1), 0.3, Color.BLACK, 0.0, 0.015)
			var rag_mat := MeshFactory.make_cel_material(Color(1.0, 0.72, 0.2), 0.15, Color(1.0, 0.48, 0.1), 3.0, 0.0)
			MeshFactory.add_cyl(_visual, 0.09, 0.1, 0.24, Vector3(0, -0.02, 0), glass_mat, 8)
			MeshFactory.add_cyl(_visual, 0.04, 0.07, 0.12, Vector3(0, 0.15, 0), neck_mat, 8)
			MeshFactory.add_box(_visual, Vector3(0.08, 0.11, 0.08), Vector3(0.02, 0.24, 0), rag_mat, Vector3(0.35, 0.2, 0.2))
			_trail_particles = _make_box_particles(Color(1.0, 0.56, 0.14), 12, 0.32, 0.055, Vector3(0, 1.4, 0), 0.4, 0.8)
			add_child(_trail_particles)
		"flare":
			_fuse = 0.65
			var body_mat := MeshFactory.make_cel_material(Color(0.95, 0.16, 0.14), 0.4, Color(1.0, 0.14, 0.12), 1.4, 0.018)
			var band_mat := MeshFactory.make_cel_material(Color(0.92, 0.9, 0.84), 0.6, Color.BLACK, 0.0, 0.012)
			var tip_mat := MeshFactory.make_cel_material(Color(1.0, 0.55, 0.45), 0.1, Color(1.0, 0.12, 0.12), 3.4, 0.0)
			MeshFactory.add_cyl(_visual, 0.045, 0.045, 0.34, Vector3.ZERO, body_mat, 8, Vector3(0.0, 0.0, 0.0))
			MeshFactory.add_cyl(_visual, 0.049, 0.049, 0.06, Vector3(0, -0.04, 0), band_mat, 8)
			MeshFactory.add_cyl(_visual, 0.05, 0.04, 0.06, Vector3(0, 0.18, 0), tip_mat, 8)
			_trail_particles = _make_box_particles(Color(1.0, 0.26, 0.22), 14, 0.45, 0.06, Vector3(0, 1.8, 0), 0.5, 0.9)
			add_child(_trail_particles)
		_:
			_fuse = 1.85
			var body_mat := MeshFactory.make_cel_material(Color(0.28, 0.42, 0.24), 0.48, Color.BLACK, 0.0, 0.02)
			var cap_mat := MeshFactory.make_cel_material(Color(0.68, 0.72, 0.75), 0.38, Color.BLACK, 0.0, 0.015)
			var blink_mat := MeshFactory.make_cel_material(Color(1.0, 0.28, 0.14), 0.1, Color(1.0, 0.22, 0.1), 2.8, 0.0)
			MeshFactory.add_cyl(_visual, 0.095, 0.105, 0.2, Vector3.ZERO, body_mat, 8)
			MeshFactory.add_cyl(_visual, 0.05, 0.07, 0.07, Vector3(0, 0.12, 0), cap_mat, 8)
			MeshFactory.add_box(_visual, Vector3(0.035, 0.14, 0.055), Vector3(0.09, 0.05, 0), cap_mat, Vector3(0, 0, -0.22))
			MeshFactory.add_box(_visual, Vector3(0.04, 0.04, 0.04), Vector3(0, 0.17, 0), blink_mat)
			_trail_particles = _make_box_particles(Color(0.95, 0.72, 0.36), 10, 0.28, 0.04, Vector3(0, 0.5, 0), 0.3, 0.6)
			add_child(_trail_particles)


func _process(delta: float) -> void:
	if not _active:
		velocity.y -= 18.0 * delta
		global_position += velocity * delta
		if global_position.y <= 0.14:
			global_position.y = 0.14
			if absf(velocity.y) > 2.2 and kind != "molotov":
				AudioSynth.play("shell_clink", -14.0, 0.25)
			velocity.y = absf(velocity.y) * 0.28
			velocity.x *= 0.62
			velocity.z *= 0.62
			if kind == "molotov":
				_fuse = 0.0
		_visual.rotation += Vector3(5.2, 6.4, 3.8) * delta
		_fuse -= delta
		if _fuse <= 0.0:
			_trigger()
	else:
		_effect_time -= delta
		_tick_timer -= delta
		if _shockwave != null:
			_shockwave_age += delta
			var t: float = clampf(_shockwave_age / 0.38, 0.0, 1.0)
			var s: float = lerpf(0.6, 8.2, 1.0 - pow(1.0 - t, 2.2))
			_shockwave.scale = Vector3(s, 1.0, s)
			var sw_mat := _shockwave.material_override as StandardMaterial3D
			if sw_mat != null:
				sw_mat.albedo_color = Color(1.0, 0.72, 0.28, lerpf(0.85, 0.0, t))
			if t >= 1.0:
				_shockwave.visible = false
		if _tick_timer <= 0.0:
			_tick_timer = 0.42
			if kind == "molotov":
				_apply_aoe_damage(4.8, 16.0, false)
			elif kind == "flare":
				_attract_zombies(52.0)
		if _light != null:
			var flicker: float = sin(float(Time.get_ticks_msec()) * 0.022) * 1.4
			var fade: float = clampf(_effect_time / 1.2, 0.0, 1.0) if kind != "grenade" else clampf(_effect_time / 0.45, 0.0, 1.0)
			_light.light_energy = maxf(0.0, (_base_light_energy + flicker) * fade)
		if _effect_time <= 0.0:
			queue_free()


func _trigger() -> void:
	_active = true
	if _trail_particles != null:
		_trail_particles.emitting = false
	match kind:
		"grenade":
			AudioSynth.play("explosion", -0.5)
			_apply_aoe_damage(7.8, 138.0, true)
			_attract_zombies(68.0)
			_spawn_flash(Color(1.0, 0.62, 0.2), 16.0, 11.5)
			_spawn_shockwave()
			_spawn_scorch_disc(2.8, Color(0.08, 0.08, 0.09, 0.82))
			_effect_particles = _make_box_particles(Color(1.0, 0.56, 0.16), 34, 0.75, 0.24, Vector3(0, 6.5, 0), 3.8, 9.5, true)
			add_child(_effect_particles)
			var smoke := _make_box_particles(Color(0.24, 0.24, 0.27), 20, 1.4, 0.52, Vector3(0, 3.8, 0), 1.6, 4.2, true)
			add_child(smoke)
			_effect_time = 1.65
			_visual.visible = false
			var player := get_tree().get_first_node_in_group("player")
			if player != null and player.has_method("add_camera_shake"):
				player.call("add_camera_shake", 0.62)
		"molotov":
			AudioSynth.play("explosion", -5.5, 0.25)
			AudioSynth.play("molotov_burn", -9.0, 0.1)
			_spawn_flash(Color(1.0, 0.4, 0.08), 12.0, 6.0)
			_spawn_scorch_disc(3.9, Color(0.14, 0.07, 0.04, 0.78))
			var fire_mat := MeshFactory.make_cel_material(Color(1.0, 0.42, 0.1), 0.1, Color(1.0, 0.36, 0.06), 3.4, 0.0)
			MeshFactory.add_cyl(self, 3.4, 3.7, 0.07, Vector3(0, -0.05, 0), fire_mat, 16)
			_effect_particles = _make_box_particles(Color(1.0, 0.48, 0.12), 28, 0.9, 0.18, Vector3(0, 3.2, 0), 0.6, 2.2)
			_effect_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			_effect_particles.emission_sphere_radius = 2.6
			add_child(_effect_particles)
			_visual.visible = false
			_effect_time = 7.8
			_attract_zombies(40.0)
			_apply_aoe_damage(4.8, 22.0, false)
		"flare":
			AudioSynth.play("flare", -4.5)
			add_to_group("flares")
			_spawn_flash(Color(1.0, 0.15, 0.14), 18.0, 5.8)
			_effect_particles = _make_box_particles(Color(1.0, 0.22, 0.2), 24, 2.2, 0.26, Vector3(0.15, 3.6, 0), 0.4, 1.3)
			add_child(_effect_particles)
			var sparks := _make_box_particles(Color(1.0, 0.78, 0.55), 18, 0.38, 0.06, Vector3(0, 4.2, 0), 1.4, 3.0)
			add_child(sparks)
			_effect_time = 11.5
			_attract_zombies(58.0)


func _spawn_flash(col: Color, rng: float, energy: float) -> void:
	_base_light_energy = energy
	_light = OmniLight3D.new()
	_light.light_color = col
	_light.omni_range = rng
	_light.light_energy = energy
	_light.position = Vector3(0, 0.95, 0)
	add_child(_light)


func _spawn_shockwave() -> void:
	_shockwave = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 0.12
	cyl.radial_segments = 20
	_shockwave.mesh = cyl
	var sw_mat := StandardMaterial3D.new()
	sw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sw_mat.albedo_color = Color(1.0, 0.72, 0.28, 0.85)
	_shockwave.material_override = sw_mat
	_shockwave.position = Vector3(0, 0.18, 0)
	_shockwave.scale = Vector3(0.6, 1.0, 0.6)
	add_child(_shockwave)


func _spawn_scorch_disc(radius: float, col: Color) -> void:
	_scorch_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.03
	cyl.radial_segments = 16
	_scorch_mesh.mesh = cyl
	var s_mat := StandardMaterial3D.new()
	s_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s_mat.albedo_color = col
	_scorch_mesh.material_override = s_mat
	_scorch_mesh.position = Vector3(0, -0.11, 0)
	add_child(_scorch_mesh)


func _make_box_particles(col: Color, amount: int, lifetime: float, box_size: float, dir_bias: Vector3, v_min: float, v_max: float, one_shot: bool = false) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = one_shot
	p.explosiveness = 0.92 if one_shot else 0.0
	p.emitting = true
	var bm := BoxMesh.new()
	bm.size = Vector3(box_size, box_size, box_size)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = col
	bm.material = bmat
	p.mesh = bm
	p.direction = dir_bias.normalized() if dir_bias.length() > 0.01 else Vector3.UP
	p.spread = 72.0 if one_shot else 22.0
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.gravity = Vector3(0, -7.5, 0) if one_shot else Vector3(0, 1.4, 0)
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.25
	p.position = Vector3(0, 0.25, 0)
	return p


func _apply_aoe_damage(radius: float, dmg: float, emit_feedback: bool) -> void:
	var any_hit: bool = false
	var any_kill: bool = false
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D:
			var zd := z as Node3D
			var dist: float = zd.global_position.distance_to(global_position)
			if dist <= radius and z.has_method("take_damage"):
				var was_dead: bool = bool(z.get("is_dead"))
				if was_dead:
					continue
				var falloff: float = 1.0 - (dist / (radius * 1.35))
				var raw_dmg: float = dmg * maxf(0.32, falloff)
				var pre_hp: float = float(z.get("hp"))
				z.call("take_damage", raw_dmg, false, global_position)
				var post_hp: float = float(z.get("hp"))
				var actual_dmg: float = maxf(1.0, pre_hp - post_hp) if pre_hp > 0.0 else raw_dmg
				any_hit = true
				var now_dead: bool = bool(z.get("is_dead"))
				if GameState.has_method("emit_damage_popup"):
					GameState.emit_damage_popup(zd.global_position + Vector3(0.0, 1.55, 0.0), actual_dmg, false, now_dead)
				if now_dead:
					any_kill = true
					var arch: String = str(z.get("archetype"))
					var label: String = "%s BLAST" % arch.to_upper() if kind == "grenade" else "%s BURNED" % arch.to_upper()
					GameState.emit_hit_confirmed(false, true, label, arch in ["brute", "riot"])
	# Trigger nearby explosive hazard barrels!
	for b in get_tree().get_nodes_in_group("explosive_barrels"):
		if b is Node3D and is_instance_valid(b):
			var bd := b as Node3D
			var bdist: float = bd.global_position.distance_to(global_position)
			if bdist <= radius and b.has_method("take_damage"):
				var bfalloff: float = 1.0 - (bdist / (radius * 1.35))
				b.call("take_damage", dmg * maxf(0.35, bfalloff), false, global_position)
	if any_hit and (emit_feedback or any_kill):
		if any_kill:
			AudioSynth.play("kill_chime", -5.5, 0.08)
		else:
			GameState.emit_hit_confirmed(false, false)
			AudioSynth.play("hit", -6.0, 0.14)


func _attract_zombies(radius: float) -> void:
	for z in get_tree().get_nodes_in_group("zombies"):
		if z is Node3D:
			var zd := z as Node3D
			if zd.global_position.distance_to(global_position) <= radius and z.has_method("hear_noise"):
				z.call("hear_noise", global_position, radius, kind == "flare")

