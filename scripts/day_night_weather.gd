class_name DayNightWeather
extends Node3D
## Dynamic day/night cycle with Genshin/Shinkai anime_sky.gdshader, golden sunset vs cool lavender-indigo shadows, drifting pink sakura petals, anime rain, lightning & graphics scaling.

const ANIME_SKY_SHADER_PATH := "res://shaders/anime_sky.gdshader"
const SAKURA_PETAL_TEX_PATH := "res://assets/textures/anime/sakura_petal.png"

var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: Material
var rain_particles: CPUParticles3D
var mist_particles: CPUParticles3D
var petal_particles: CPUParticles3D

var _anime_sky_mat: ShaderMaterial = null
var _target_node: Node3D
var _rain_intensity: float = 0.0 # Start dry & radiant in golden anime sunset!
var _rain_target: float = 0.0
var _weather_timer: float = 78.0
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
	_setup_sakura_petals()
	GameState.graphics_changed.connect(_apply_graphics_preset)
	_apply_graphics_preset(GameState.graphics_preset)
	_update_lighting()


func set_follow_target(node: Node3D) -> void:
	_target_node = node


func _setup_environment() -> void:
	world_env = WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	if ResourceLoader.exists(ANIME_SKY_SHADER_PATH):
		var sh: Shader = load(ANIME_SKY_SHADER_PATH) as Shader
		if sh:
			_anime_sky_mat = ShaderMaterial.new()
			_anime_sky_mat.shader = sh
			_anime_sky_mat.set_shader_parameter("sun_dir", Vector3(0.28, 0.24, -0.92).normalized())
			_anime_sky_mat.set_shader_parameter("dusk_amount", 0.92)
			_anime_sky_mat.set_shader_parameter("night_amount", 0.0)
			_anime_sky_mat.set_shader_parameter("storm_amount", 0.0)
			_anime_sky_mat.set_shader_parameter("cloud_speed", 0.014)
			_anime_sky_mat.set_shader_parameter("cloud_density", 0.56)
			_anime_sky_mat.set_shader_parameter("horizon_glow", 1.05)
			sky_mat = _anime_sky_mat
	if sky_mat == null:
		var proc := ProceduralSkyMaterial.new()
		proc.sky_top_color = Color(0.18, 0.42, 0.82)
		proc.sky_horizon_color = Color(0.98, 0.72, 0.48)
		proc.ground_bottom_color = Color(0.12, 0.10, 0.20)
		proc.ground_horizon_color = Color(0.68, 0.56, 0.68)
		sky_mat = proc

	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.50, 0.44, 0.78)
	env.ambient_light_sky_contribution = 0.56
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.89
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.58, 0.74)
	env.fog_density = 0.0046
	env.fog_sky_affect = 0.35
	env.glow_enabled = true
	env.glow_intensity = 0.18
	env.glow_bloom = 0.012
	env.glow_hdr_threshold = 1.65
	world_env.environment = env
	add_child(world_env)


func _setup_sun() -> void:
	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-19.0, -24.0, 0.0)
	sun_light.light_color = Color(1.0, 0.74, 0.44)
	sun_light.light_energy = 1.12
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun_light.directional_shadow_max_distance = 72.0
	add_child(sun_light)


func _setup_rain() -> void:
	rain_particles = CPUParticles3D.new()
	rain_particles.amount = 240
	rain_particles.lifetime = 0.85
	rain_particles.preprocess = 0.4
	rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_particles.emission_box_extents = Vector3(24.0, 1.0, 24.0)
	rain_particles.direction = Vector3(0.14, -1.0, 0.06)
	rain_particles.spread = 3.0
	rain_particles.initial_velocity_min = 27.0
	rain_particles.initial_velocity_max = 35.0
	rain_particles.gravity = Vector3(0.0, -14.0, 0.0)
	var drop := BoxMesh.new()
	drop.size = Vector3(0.024, 1.35, 0.024)
	var drop_mat := StandardMaterial3D.new()
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.80, 0.90, 1.0, 0.42)
	drop.material = drop_mat
	rain_particles.mesh = drop
	rain_particles.emitting = false
	add_child(rain_particles)


func _setup_mist() -> void:
	mist_particles = CPUParticles3D.new()
	mist_particles.amount = 18
	mist_particles.lifetime = 5.2
	mist_particles.preprocess = 2.0
	mist_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist_particles.emission_box_extents = Vector3(26.0, 0.5, 26.0)
	mist_particles.direction = Vector3(1.0, 0.04, 0.35)
	mist_particles.spread = 20.0
	mist_particles.initial_velocity_min = 1.0
	mist_particles.initial_velocity_max = 2.2
	mist_particles.gravity = Vector3.ZERO
	var puff := BoxMesh.new()
	puff.size = Vector3(6.2, 0.95, 4.4)
	var puff_mat := StandardMaterial3D.new()
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.albedo_color = Color(0.84, 0.72, 0.86, 0.045)
	puff.material = puff_mat
	mist_particles.mesh = puff
	mist_particles.emitting = false
	add_child(mist_particles)


func _setup_sakura_petals() -> void:
	petal_particles = CPUParticles3D.new()
	petal_particles.name = "SakuraPetals"
	petal_particles.amount = 96
	petal_particles.lifetime = 5.6
	petal_particles.preprocess = 3.2
	petal_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	petal_particles.emission_box_extents = Vector3(18.0, 5.5, 18.0)
	petal_particles.direction = Vector3(-0.75, -0.45, 0.35).normalized()
	petal_particles.spread = 26.0
	petal_particles.initial_velocity_min = 1.8
	petal_particles.initial_velocity_max = 3.6
	petal_particles.gravity = Vector3(0.18, -0.42, 0.08)
	petal_particles.angular_velocity_min = -110.0
	petal_particles.angular_velocity_max = 110.0
	petal_particles.angle_min = -180.0
	petal_particles.angle_max = 180.0
	petal_particles.scale_amount_min = 0.75
	petal_particles.scale_amount_max = 1.35

	var qm := QuadMesh.new()
	qm.size = Vector2(0.24, 0.24)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pm.albedo_color = Color(1.0, 0.84, 0.90, 0.92)
	if ResourceLoader.exists(SAKURA_PETAL_TEX_PATH):
		var tex: Texture2D = load(SAKURA_PETAL_TEX_PATH) as Texture2D
		if tex:
			pm.albedo_texture = tex
	qm.material = pm
	petal_particles.mesh = qm
	petal_particles.emitting = true
	add_child(petal_particles)


func _process(delta: float) -> void:
	_wind_phase += delta
	if _target_node:
		var tpos: Vector3 = _target_node.global_position
		rain_particles.global_position = tpos + Vector3(0.0, 17.5, 0.0)
		if mist_particles:
			mist_particles.global_position = tpos + Vector3(0.0, 1.0, 0.0)
		if petal_particles:
			petal_particles.global_position = tpos + Vector3(2.5, 6.2, -3.5)

	_weather_timer -= delta
	if _weather_timer <= 0.0:
		_weather_timer = randf_range(60.0, 110.0)
		var roll: float = randf()
		if roll < 0.52:
			_rain_target = 0.0 # Mostly sunlit golden anime sky!
		elif roll < 0.82:
			_rain_target = 0.48
		else:
			_rain_target = 0.95
			GameState.push_notification("EVENING SHOWER APPROACHING", Color(0.68, 0.84, 1.0))

	_rain_intensity = lerpf(_rain_intensity, _rain_target, delta * 0.22)
	rain_particles.emitting = _rain_intensity > 0.08
	var wind_x: float = 0.08 + sin(_wind_phase * 0.5) * 0.08 + _rain_intensity * 0.14
	rain_particles.direction = Vector3(wind_x, -1.0, 0.06).normalized()
	if mist_particles:
		mist_particles.emitting = _preset != "low" and (_rain_intensity > 0.42 or GameState.is_night())
	if petal_particles:
		var breeze: float = -0.78 + sin(_wind_phase * 0.65) * 0.28
		petal_particles.direction = Vector3(breeze, -0.44, 0.34 + cos(_wind_phase * 0.45) * 0.16).normalized()
		petal_particles.emitting = _rain_intensity < 0.72

	AudioSynth.set_rain_intensity(_rain_intensity)
	var road_mat: ShaderMaterial = MeshFactory.get_road_material()
	if road_mat:
		road_mat.set_shader_parameter("wetness", lerpf(0.24, 0.92, _rain_intensity))

	# Storm lightning double-flash & delayed thunder
	var lightning_chance: float = 0.16 if GameState.is_night() else 0.05
	if _rain_intensity > 0.72 and _lightning_flash <= 0.05 and randf() < delta * lightning_chance:
		_trigger_lightning()

	if _lightning_has_second_flash:
		_lightning_stage_timer -= delta
		if _lightning_stage_timer <= 0.0:
			_lightning_has_second_flash = false
			_lightning_flash = maxf(_lightning_flash, 2.0)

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
		var lamps_on: bool = GameState.time_of_day >= 17.8 or GameState.time_of_day < 6.4
		for lamp in get_tree().get_nodes_in_group("streetlamps"):
			if lamp is OmniLight3D:
				lamp.visible = lamps_on


func _trigger_lightning() -> void:
	_lightning_flash = 2.6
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
	var sun_angle: float = (h - 6.0) / 12.0 * PI
	var elev: float = sin(sun_angle)

	var dusk_w: float = 0.0
	if h >= 15.2 and h <= 19.6:
		dusk_w = 1.0 - absf(h - 17.1) / 2.2
	elif h >= 5.0 and h <= 7.8:
		dusk_w = 1.0 - absf(h - 6.4) / 1.4
	dusk_w = clampf(dusk_w, 0.0, 1.0)
	var day_w: float = clampf((elev - 0.05) / 0.55, 0.0, 1.0)
	var night_w: float = clampf((-elev + 0.08) / 0.45, 0.0, 1.0)
	var storm_w: float = clampf((_rain_intensity - 0.4) / 0.6, 0.0, 1.0)

	# Drive sun direction right down the Tokyo avenue at golden sunset!
	var sun_dir: Vector3
	if elev >= -0.05:
		var pitch_rad: float = deg_to_rad(lerpf(14.0, 54.0, clampf(elev, 0.0, 1.0)))
		var yaw_rad: float = deg_to_rad(lerpf(22.0, -34.0, clampf((h - 6.0) / 12.0, 0.0, 1.0)))
		sun_dir = Vector3(sin(yaw_rad) * cos(pitch_rad), sin(pitch_rad), -cos(yaw_rad) * cos(pitch_rad)).normalized()
		sun_light.rotation_degrees = Vector3(-rad_to_deg(pitch_rad), rad_to_deg(yaw_rad) + 180.0, 0.0)
		var warm_sun: Color = Color(1.0, 0.72, 0.42).lerp(Color(1.0, 0.94, 0.86), clampf(elev * 1.4, 0.0, 1.0))
		sun_light.light_color = warm_sun.lerp(Color(0.74, 0.82, 0.96), storm_w * 0.45)
		sun_light.light_energy = lerpf(0.95, 1.30, day_w) * lerpf(1.0, 0.74, storm_w) + minf(_lightning_flash, 1.8)
	else:
		# Luminous anime moonlit indigo-periwinkle (never pitch black mud!)
		sun_dir = Vector3(0.32, 0.48, -0.82).normalized()
		sun_light.rotation_degrees = Vector3(-36.0, -28.0, 0.0)
		sun_light.light_color = Color(0.52, 0.64, 0.98)
		sun_light.light_energy = 0.50 * lerpf(1.0, 0.82, storm_w) + minf(_lightning_flash, 1.8)

	# Drive Genshin/Shinkai anime sky shader uniforms
	if _anime_sky_mat:
		_anime_sky_mat.set_shader_parameter("sun_dir", sun_dir)
		_anime_sky_mat.set_shader_parameter("dusk_amount", dusk_w)
		_anime_sky_mat.set_shader_parameter("night_amount", night_w)
		_anime_sky_mat.set_shader_parameter("storm_amount", storm_w)
		_anime_sky_mat.set_shader_parameter("horizon_glow", lerpf(0.82, 1.08, dusk_w))
	elif sky_mat is ProceduralSkyMaterial:
		var pmat: ProceduralSkyMaterial = sky_mat as ProceduralSkyMaterial
		pmat.sky_top_color = Color(0.18, 0.42, 0.82).lerp(Color(0.06, 0.08, 0.22), night_w)
		pmat.sky_horizon_color = Color(0.98, 0.70, 0.48).lerp(Color(0.18, 0.22, 0.44), night_w)

	# Crisp aerial perspective: luminous lavender-rose dusk, cool azure day, indigo-violet night!
	var night_fog := Color(0.14, 0.14, 0.32)
	var day_fog := Color(0.64, 0.76, 0.90)
	var dusk_fog := Color(0.70, 0.56, 0.72)
	var fog_col: Color = night_fog.lerp(day_fog, day_w).lerp(dusk_fog, dusk_w * 0.92)
	fog_col = fog_col.lerp(Color(0.30, 0.34, 0.48), storm_w * 0.52)

	if _lightning_flash > 0.01:
		var ft: float = clampf(_lightning_flash / 2.6, 0.0, 1.0)
		fog_col = fog_col.lerp(Color(0.72, 0.80, 1.0), ft * 0.45)

	env.fog_light_color = fog_col
	var min_fog: float = 0.0036 if _preset == "low" else 0.0046
	var max_fog: float = 0.0082 if _preset == "low" else 0.0105
	env.fog_density = lerpf(min_fog, max_fog, _rain_intensity)

	# Deeper cool lavender-indigo shadow fill so warm sunset vs cool violet cel shadows pop!
	env.ambient_light_color = Color(0.50, 0.44, 0.78).lerp(Color(0.28, 0.32, 0.62), night_w)
	var base_amb: float = lerpf(0.38, 0.68, day_w)
	base_amb = lerpf(base_amb, 0.54, dusk_w * 0.62)
	base_amb *= lerpf(1.0, 0.84, storm_w)
	env.ambient_light_energy = base_amb + minf(_lightning_flash, 1.8) * 0.22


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
			if petal_particles:
				petal_particles.amount = 36
			MeshFactory.set_outlines_enabled(false)
			get_viewport().scaling_3d_scale = 0.75
		"medium":
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_max_distance = 72.0
			env.glow_enabled = true
			rain_particles.amount = 220
			if mist_particles:
				mist_particles.amount = 18
			if petal_particles:
				petal_particles.amount = 88
			MeshFactory.set_outlines_enabled(true)
			get_viewport().scaling_3d_scale = 0.9
		"high":
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_max_distance = 92.0
			env.glow_enabled = true
			rain_particles.amount = 420
			if mist_particles:
				mist_particles.amount = 34
			if petal_particles:
				petal_particles.amount = 150
			MeshFactory.set_outlines_enabled(true)
			get_viewport().scaling_3d_scale = 1.0
