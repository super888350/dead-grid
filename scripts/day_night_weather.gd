class_name DayNightWeather
extends Node3D
## 10-minute dynamic day/night cycle with smooth golden-hour/dusk/night grading, storm lightning + delayed thunder, rain curtain, ground mist & graphics scaling.

var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var rain_particles: CPUParticles3D
var mist_particles: CPUParticles3D

var _target_node: Node3D
var _rain_intensity: float = 0.55
var _rain_target: float = 0.55
var _weather_timer: float = 65.0
var _lightning_flash: float = 0.0
var _lightning_stage_timer: float = 0.0
var _lightning_has_second_flash: bool = false
var _thunder_delay_timer: float = -1.0
var _lamp_timer: float = 0.0
var _wind_phase: float = 0.0
var _preset: String = "medium"


func _ready() -> void:
	_setup_environment()
	_setup_sun()
	_setup_rain()
	_setup_mist()
	GameState.graphics_changed.connect(_apply_graphics_preset)
	_apply_graphics_preset(GameState.graphics_preset)


func set_follow_target(node: Node3D) -> void:
	_target_node = node


func _setup_environment() -> void:
	world_env = WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.11, 0.14, 0.25)
	sky_mat.sky_horizon_color = Color(0.82, 0.44, 0.24)
	sky_mat.ground_bottom_color = Color(0.05, 0.06, 0.09)
	sky_mat.ground_horizon_color = Color(0.24, 0.19, 0.22)
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.26, 0.22, 0.28)
	env.fog_density = 0.011
	env.fog_sky_affect = 0.55
	env.glow_enabled = true
	env.glow_intensity = 0.22
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.65
	world_env.environment = env
	add_child(world_env)


func _setup_sun() -> void:
	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-30.0, -38.0, 0.0)
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun_light.directional_shadow_max_distance = 65.0
	add_child(sun_light)


func _setup_rain() -> void:
	rain_particles = CPUParticles3D.new()
	rain_particles.amount = 260
	rain_particles.lifetime = 0.9
	rain_particles.preprocess = 0.45
	rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_particles.emission_box_extents = Vector3(24.0, 1.0, 24.0)
	rain_particles.direction = Vector3(0.14, -1.0, 0.07)
	rain_particles.spread = 3.5
	rain_particles.initial_velocity_min = 26.0
	rain_particles.initial_velocity_max = 34.0
	rain_particles.gravity = Vector3(0.0, -14.0, 0.0)
	var drop := BoxMesh.new()
	drop.size = Vector3(0.028, 1.25, 0.028)
	var drop_mat := StandardMaterial3D.new()
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.72, 0.84, 0.98, 0.46)
	drop.material = drop_mat
	rain_particles.mesh = drop
	add_child(rain_particles)


func _setup_mist() -> void:
	mist_particles = CPUParticles3D.new()
	mist_particles.amount = 30
	mist_particles.lifetime = 4.6
	mist_particles.preprocess = 2.0
	mist_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist_particles.emission_box_extents = Vector3(26.0, 0.4, 26.0)
	mist_particles.direction = Vector3(1.0, 0.05, 0.35)
	mist_particles.spread = 22.0
	mist_particles.initial_velocity_min = 1.2
	mist_particles.initial_velocity_max = 2.8
	mist_particles.gravity = Vector3.ZERO
	var puff := BoxMesh.new()
	puff.size = Vector3(6.5, 1.15, 4.8)
	var puff_mat := StandardMaterial3D.new()
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.albedo_color = Color(0.56, 0.64, 0.76, 0.075)
	puff.material = puff_mat
	mist_particles.mesh = puff
	add_child(mist_particles)


func _process(delta: float) -> void:
	_wind_phase += delta
	if _target_node:
		rain_particles.global_position = _target_node.global_position + Vector3(0.0, 17.5, 0.0)
		if mist_particles:
			mist_particles.global_position = _target_node.global_position + Vector3(0.0, 1.1, 0.0)

	_weather_timer -= delta
	if _weather_timer <= 0.0:
		_weather_timer = randf_range(50.0, 95.0)
		var roll: float = randf()
		if roll < 0.28:
			_rain_target = 0.0
		elif roll < 0.68:
			_rain_target = 0.55
		else:
			_rain_target = 1.0
			GameState.push_notification("STORM FRONT APPROACHING", Color(0.65, 0.8, 1.0))

	_rain_intensity = lerpf(_rain_intensity, _rain_target, delta * 0.24)
	rain_particles.emitting = _rain_intensity > 0.08
	var wind_x: float = 0.08 + sin(_wind_phase * 0.5) * 0.08 + _rain_intensity * 0.14
	rain_particles.direction = Vector3(wind_x, -1.0, 0.06).normalized()
	if mist_particles:
		mist_particles.emitting = _preset != "low" and (_rain_intensity > 0.35 or GameState.is_night())

	AudioSynth.set_rain_intensity(_rain_intensity)
	var road_mat: ShaderMaterial = MeshFactory.get_road_material()
	if road_mat:
		road_mat.set_shader_parameter("wetness", lerpf(0.22, 0.94, _rain_intensity))

	# Storm lightning double-flash & delayed thunder
	var lightning_chance: float = 0.18 if GameState.is_night() else 0.06
	if _rain_intensity > 0.72 and _lightning_flash <= 0.05 and randf() < delta * lightning_chance:
		_trigger_lightning()

	if _lightning_has_second_flash:
		_lightning_stage_timer -= delta
		if _lightning_stage_timer <= 0.0:
			_lightning_has_second_flash = false
			_lightning_flash = maxf(_lightning_flash, 2.35)

	if _thunder_delay_timer > 0.0:
		_thunder_delay_timer -= delta
		if _thunder_delay_timer <= 0.0:
			_thunder_delay_timer = -1.0
			_play_thunder()

	_lightning_flash = maxf(0.0, _lightning_flash - delta * 6.8)
	_update_lighting()

	# Periodically toggle streetlamps
	_lamp_timer += delta
	if _lamp_timer >= 0.4:
		_lamp_timer = 0.0
		var lamps_on: bool = GameState.time_of_day >= 17.2 or GameState.time_of_day < 6.6
		for lamp in get_tree().get_nodes_in_group("streetlamps"):
			if lamp is OmniLight3D:
				lamp.visible = lamps_on


func _trigger_lightning() -> void:
	_lightning_flash = 3.2
	_lightning_has_second_flash = randf() < 0.65
	_lightning_stage_timer = 0.14
	_thunder_delay_timer = randf_range(0.45, 1.75)


func _play_thunder() -> void:
	if AudioSynth.has_method("play_thunder"):
		AudioSynth.play_thunder()
	else:
		AudioSynth.play("explosion", -9.0, 0.28)


func _update_lighting() -> void:
	var h: float = GameState.time_of_day
	var sun_angle: float = (h - 6.0) / 12.0 * PI # 0 at 6am, PI at 6pm
	var elev: float = sin(sun_angle)

	# Smooth phase weights for dramatic transitions
	var dusk_w: float = 0.0
	if h >= 15.5 and h <= 19.5:
		dusk_w = 1.0 - absf(h - 17.5) / 2.0
	elif h >= 5.0 and h <= 7.8:
		dusk_w = 1.0 - absf(h - 6.4) / 1.4
	dusk_w = clampf(dusk_w, 0.0, 1.0)
	var day_w: float = clampf((elev - 0.05) / 0.55, 0.0, 1.0)
	var storm_w: float = clampf((_rain_intensity - 0.45) / 0.55, 0.0, 1.0)

	# Base palette blend: Night -> Day -> Golden Hour Dusk
	var night_top := Color(0.03, 0.055, 0.14)
	var night_hor := Color(0.09, 0.17, 0.30)
	var night_fog := Color(0.06, 0.10, 0.18)

	var day_top := Color(0.24, 0.38, 0.58)
	var day_hor := Color(0.68, 0.72, 0.76)
	var day_fog := Color(0.42, 0.48, 0.56)

	var dusk_top := Color(0.14, 0.14, 0.36)
	var dusk_hor := Color(0.96, 0.48, 0.22)
	var dusk_fog := Color(0.40, 0.24, 0.24)

	var sky_top: Color = night_top.lerp(day_top, day_w).lerp(dusk_top, dusk_w * 0.9)
	var sky_hor: Color = night_hor.lerp(day_hor, day_w).lerp(dusk_hor, dusk_w * 0.94)
	var fog_col: Color = night_fog.lerp(day_fog, day_w).lerp(dusk_fog, dusk_w * 0.85)

	# Overcast storm desaturation / moody teal-slate tint
	sky_top = sky_top.lerp(Color(0.08, 0.12, 0.18), storm_w * 0.55)
	sky_hor = sky_hor.lerp(Color(0.22, 0.28, 0.36), storm_w * 0.48)
	fog_col = fog_col.lerp(Color(0.13, 0.18, 0.25), storm_w * 0.48)

	# Lightning illuminates horizon and fog briefly (clamped to prevent whiteout)
	if _lightning_flash > 0.01:
		var flash_t: float = clampf(_lightning_flash / 3.2, 0.0, 1.0)
		sky_top = sky_top.lerp(Color(0.55, 0.68, 0.92), flash_t * 0.58)
		sky_hor = sky_hor.lerp(Color(0.76, 0.86, 0.98), flash_t * 0.68)
		fog_col = fog_col.lerp(Color(0.42, 0.52, 0.70), flash_t * 0.42)

	sky_mat.sky_top_color = sky_top
	sky_mat.sky_horizon_color = sky_hor
	sky_mat.ground_horizon_color = fog_col.darkened(0.25)
	env.fog_light_color = fog_col

	if elev > 0.0:
		sun_light.rotation_degrees.x = -lerpf(12.0, 62.0, elev)
		sun_light.rotation_degrees.y = lerpf(-58.0, 38.0, clampf((h - 6.0) / 12.0, 0.0, 1.0))
		var warm_sun: Color = Color(1.0, 0.58, 0.28).lerp(Color(0.98, 0.95, 0.88), clampf(elev * 1.45, 0.0, 1.0))
		sun_light.light_color = warm_sun.lerp(Color(0.72, 0.82, 0.96), storm_w * 0.46)
		sun_light.light_energy = lerpf(0.82, 1.48, elev) * lerpf(1.0, 0.72, storm_w) + minf(_lightning_flash, 2.2)
	else:
		# Crisp cool teal-blue moonlight for sculpted silhouette readability at night
		sun_light.rotation_degrees.x = -38.0
		sun_light.rotation_degrees.y = -36.0
		sun_light.light_color = Color(0.40, 0.56, 0.90)
		sun_light.light_energy = 0.42 * lerpf(1.0, 0.82, storm_w) + minf(_lightning_flash, 2.2)

	var base_amb: float = lerpf(0.35, 0.78, day_w)
	base_amb = lerpf(base_amb, 0.58, dusk_w * 0.55)
	base_amb *= lerpf(1.0, 0.82, storm_w)
	env.ambient_light_energy = base_amb + minf(_lightning_flash, 2.2) * 0.24

	var min_fog: float = 0.0062 if _preset == "low" else 0.0078
	var max_fog: float = 0.0125 if _preset == "low" else 0.0165
	env.fog_density = lerpf(min_fog, max_fog, _rain_intensity)


func _apply_graphics_preset(preset: String) -> void:
	_preset = preset
	match preset:
		"low":
			sun_light.shadow_enabled = false
			env.glow_enabled = false
			rain_particles.amount = 90
			if mist_particles:
				mist_particles.amount = 1
				mist_particles.emitting = false
			MeshFactory.set_outlines_enabled(false)
			get_viewport().scaling_3d_scale = 0.75
		"medium":
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_max_distance = 65.0
			env.glow_enabled = true
			rain_particles.amount = 240
			if mist_particles:
				mist_particles.amount = 28
			MeshFactory.set_outlines_enabled(true)
			get_viewport().scaling_3d_scale = 0.9
		"high":
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_max_distance = 88.0
			env.glow_enabled = true
			rain_particles.amount = 460
			if mist_particles:
				mist_particles.amount = 52
			MeshFactory.set_outlines_enabled(true)
			get_viewport().scaling_3d_scale = 1.0
