class_name MeshFactory
extends RefCounted
## Procedural stylized low-poly 3D mesh & material factory with comic ink outlines.
## Models can be swapped cleanly with imported .glb packs later.

const CEL_SHADER := preload("res://shaders/cel_toon.gdshader")
const OUTLINE_SHADER := preload("res://shaders/ink_outline.gdshader")
const WET_ROAD_SHADER := preload("res://shaders/wet_road.gdshader")

static var _outline_mat_cache: Dictionary = {}
static var _flash_mat_cache: Dictionary = {}
static var _road_mat: ShaderMaterial = null
static var outlines_enabled: bool = true

# Shared low-poly particle mesh cache (avoids allocating new BoxMesh per puff)
static var _particle_box_sm: BoxMesh = null
static var _particle_box_md: BoxMesh = null


static func set_outlines_enabled(enabled: bool) -> void:
	outlines_enabled = enabled
	for key: Variant in _outline_mat_cache:
		var mat: ShaderMaterial = _outline_mat_cache[key]
		mat.set_shader_parameter("outline_thickness", float(key) if enabled else 0.0)


static func get_outline_material(thickness: float = 0.026) -> ShaderMaterial:
	var key: float = snappedf(thickness, 0.005)
	if not _outline_mat_cache.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = OUTLINE_SHADER
		mat.set_shader_parameter("outline_color", Color(0.05, 0.06, 0.09, 1.0))
		mat.set_shader_parameter("outline_thickness", key if outlines_enabled else 0.0)
		_outline_mat_cache[key] = mat
	return _outline_mat_cache[key] as ShaderMaterial


static func get_hit_flash_material(color: Color = Color(1.0, 0.94, 0.86, 0.85)) -> StandardMaterial3D:
	var key: String = "%d_%d_%d" % [int(roundf(color.r * 25.0)), int(roundf(color.g * 25.0)), int(roundf(color.b * 25.0))]
	if not _flash_mat_cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		_flash_mat_cache[key] = mat
	return _flash_mat_cache[key] as StandardMaterial3D


static func get_particle_box_mesh(large: bool = false) -> BoxMesh:
	if large:
		if _particle_box_md == null:
			_particle_box_md = BoxMesh.new()
			_particle_box_md.size = Vector3(0.14, 0.14, 0.14)
		return _particle_box_md
	if _particle_box_sm == null:
		_particle_box_sm = BoxMesh.new()
		_particle_box_sm.size = Vector3(0.075, 0.075, 0.075)
	return _particle_box_sm


static func make_cel_material(
	color: Color,
	roughness: float = 0.78,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0,
	outline_thickness: float = 0.026,
	rim_color: Color = Color(0.32, 0.44, 0.68),
	rim_strength: float = 0.24,
	metallic: float = 0.0
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = CEL_SHADER
	mat.set_shader_parameter("albedo_color", color)
	mat.set_shader_parameter("roughness_val", roughness)
	mat.set_shader_parameter("metallic_val", metallic)
	var clamped_emission: float = minf(emission_energy, 1.35)
	mat.set_shader_parameter("emission_color", emission)
	mat.set_shader_parameter("emission_energy", clamped_emission)
	mat.set_shader_parameter("rim_color", rim_color)
	mat.set_shader_parameter("rim_strength", rim_strength * 0.85)
	if outline_thickness > 0.0:
		# Subtle clean outline so low-poly forms read crisp without jagged box cracks
		mat.next_pass = get_outline_material(minf(outline_thickness * 0.45, 0.013))
	return mat


static var _facade_mat_cache: Dictionary = {}


static func make_facade_material(base_col: Color, lit_chance: float = 0.28, warm_tint: bool = true, seed_val: int = 1) -> StandardMaterial3D:
	var key: String = "%d_%d_%d_%d_%d" % [int(base_col.r * 20.0), int(base_col.g * 20.0), int(base_col.b * 20.0), 1 if warm_tint else 0, seed_val % 4]
	if _facade_mat_cache.has(key):
		return _facade_mat_cache[key] as StandardMaterial3D

	var w: int = 128
	var h: int = 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var em_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 9973 + 17

	# Concrete/brick wall base with subtle weathering gradient & mortar seams
	for y in range(h):
		var vy: float = float(y) / float(h)
		var grime: float = 0.78 + vy * 0.22
		for x in range(w):
			var n: float = rng.randf_range(-0.04, 0.04)
			var panel: float = -0.05 if (y % 32 == 0 or x % 32 == 0) else 0.0
			var c := Color(
				clampf(base_col.r * grime + n + panel, 0.04, 1.0),
				clampf(base_col.g * grime + n + panel, 0.04, 1.0),
				clampf(base_col.b * grime + n + panel, 0.04, 1.0),
				1.0
			)
			img.set_pixel(x, y, c)
			em_img.set_pixel(x, y, Color.BLACK)

	# 4x4 grid of recessed 3D-looking framed windows with sills & dark/lit glass
	var cols: int = 4
	var rows: int = 4
	var cell_w: int = w / cols
	var cell_h: int = h / rows
	for ry in range(rows):
		for cx in range(cols):
			var wx0: int = cx * cell_w + 6
			var wx1: int = (cx + 1) * cell_w - 6
			var wy0: int = ry * cell_h + 6
			var wy1: int = (ry + 1) * cell_h - 6
			var is_lit: bool = rng.randf() < lit_chance
			var is_broken: bool = (not is_lit) and rng.randf() < 0.22
			var win_col: Color
			var em_col := Color.BLACK
			if is_lit:
				win_col = Color(0.95, 0.76, 0.42) if warm_tint else Color(0.55, 0.82, 0.96)
				em_col = win_col * 0.65
			elif is_broken:
				win_col = Color(0.05, 0.05, 0.07)
			else:
				win_col = Color(0.11, 0.16, 0.23)

			for yy in range(wy0 - 2, wy1 + 2):
				for xx in range(wx0 - 2, wx1 + 2):
					if xx < wx0 or xx >= wx1 or yy < wy0 or yy >= wy1:
						# Recessed dark window frame + bright bottom sill
						var fc := base_col.lightened(0.14) if yy >= wy1 else base_col.darkened(0.45)
						img.set_pixel(clampi(xx, 0, w - 1), clampi(yy, 0, h - 1), fc)
					else:
						var grad: float = 0.78 + 0.28 * (1.0 - float(yy - wy0) / float(maxi(1, wy1 - wy0)))
						img.set_pixel(xx, yy, Color(win_col.r * grad, win_col.g * grad, win_col.b * grad, 1.0))
						em_img.set_pixel(xx, yy, em_col * grad)

	var tex := ImageTexture.create_from_image(img)
	var em_tex := ImageTexture.create_from_image(em_img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.82
	mat.metallic = 0.05
	mat.emission_enabled = true
	mat.emission_texture = em_tex
	mat.emission_energy_multiplier = 0.85
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = false
	mat.uv1_scale = Vector3(0.09, 0.09, 0.09)
	_facade_mat_cache[key] = mat
	return mat


static func get_road_material() -> ShaderMaterial:
	if _road_mat == null:
		_road_mat = ShaderMaterial.new()
		_road_mat.shader = WET_ROAD_SHADER
	return _road_mat


static func add_box(
	parent: Node3D,
	size: Vector3,
	pos: Vector3,
	mat: Material,
	rot: Vector3 = Vector3.ZERO,
	add_collision: bool = false
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	if add_collision:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


static func add_cyl(
	parent: Node3D,
	radius_top: float,
	radius_bot: float,
	height: float,
	pos: Vector3,
	mat: Material,
	segments: int = 10,
	rot: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius_top
	cyl.bottom_radius = radius_bot
	cyl.height = height
	cyl.radial_segments = segments
	mi.mesh = cyl
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _jitter_color(rng: RandomNumberGenerator, c: Color, hue_shift: float = 0.04, sat_shift: float = 0.08, val_shift: float = 0.08) -> Color:
	var h: float = fmod(c.h + rng.randf_range(-hue_shift, hue_shift) + 1.0, 1.0)
	var s: float = clampf(c.s + rng.randf_range(-sat_shift, sat_shift), 0.0, 1.0)
	var v: float = clampf(c.v + rng.randf_range(-val_shift, val_shift), 0.06, 0.96)
	return Color.from_hsv(h, s, v, c.a)


static func _collect_meshes(node: Node, out: Array[MeshInstance3D], skip_node: Node = null) -> void:
	if node == skip_node:
		return
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child: Node in node.get_children():
		_collect_meshes(child, out, skip_node)


# ---------------------------------------------------------------------------
# Weapons
# ---------------------------------------------------------------------------

static func build_weapon_mesh(weapon_id: String) -> Node3D:
	## Builds a distinct low-poly firearm silhouette pointing along -Z.
	var root := Node3D.new()
	root.name = "Weapon_%s" % weapon_id

	var dark_steel := make_cel_material(Color(0.14, 0.15, 0.18), 0.42, Color.BLACK, 0.0, 0.016, Color(0.55, 0.65, 0.8), 0.28, 0.65)
	var mid_steel := make_cel_material(Color(0.32, 0.35, 0.39), 0.36, Color.BLACK, 0.0, 0.015, Color(0.65, 0.74, 0.88), 0.34, 0.75)
	var chrome := make_cel_material(Color(0.68, 0.72, 0.76), 0.24, Color.BLACK, 0.0, 0.014, Color(0.85, 0.9, 1.0), 0.42, 0.9)
	var polymer := make_cel_material(Color(0.19, 0.2, 0.22), 0.72, Color.BLACK, 0.0, 0.016)
	var olive := make_cel_material(Color(0.28, 0.32, 0.24), 0.78, Color.BLACK, 0.0, 0.016)
	var wood := make_cel_material(Color(0.46, 0.28, 0.16), 0.74, Color.BLACK, 0.0, 0.016)
	var lens := make_cel_material(Color(0.2, 0.82, 1.0), 0.1, Color(0.16, 0.78, 1.0), 1.6, 0.0)
	var brass := make_cel_material(Color(0.82, 0.64, 0.24), 0.34, Color.BLACK, 0.0, 0.0, Color(1.0, 0.85, 0.5), 0.3, 0.8)

	match weapon_id:
		"smg":
			# Compact receiver + perforated shroud + curved bottom mag + folded wire stock
			add_box(root, Vector3(0.085, 0.125, 0.34), Vector3(0.0, 0.02, -0.08), dark_steel)
			add_box(root, Vector3(0.072, 0.04, 0.26), Vector3(0.0, 0.095, -0.08), mid_steel)
			# Shroud & barrel
			add_cyl(root, 0.03, 0.03, 0.19, Vector3(0.0, 0.03, -0.32), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.017, 0.017, 0.12, Vector3(0.0, 0.03, -0.44), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Rear/front sights
			add_box(root, Vector3(0.04, 0.03, 0.04), Vector3(0.0, 0.115, 0.04), polymer)
			add_box(root, Vector3(0.022, 0.04, 0.025), Vector3(0.0, 0.11, -0.22), polymer)
			# Grip + curved magazine
			add_box(root, Vector3(0.056, 0.15, 0.075), Vector3(0.0, -0.09, 0.02), polymer, Vector3(-0.22, 0.0, 0.0))
			add_box(root, Vector3(0.046, 0.23, 0.068), Vector3(0.0, -0.12, -0.18), mid_steel, Vector3(0.18, 0.0, 0.0))
			# Folded wire stock rails
			add_box(root, Vector3(0.02, 0.022, 0.24), Vector3(0.048, 0.03, 0.16), mid_steel)
			add_box(root, Vector3(0.02, 0.11, 0.03), Vector3(0.048, 0.0, 0.28), polymer)

		"shotgun":
			# Classic pump-action: heavy barrel, tube mag, ribbed wood pump, full stock, shell saddle
			add_box(root, Vector3(0.09, 0.13, 0.28), Vector3(0.0, 0.02, -0.06), mid_steel)
			# Wide barrel & tube mag
			add_cyl(root, 0.028, 0.028, 0.62, Vector3(0.0, 0.055, -0.46), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.024, 0.024, 0.48, Vector3(0.0, -0.002, -0.41), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Ribbed pump forend
			add_box(root, Vector3(0.088, 0.082, 0.22), Vector3(0.0, -0.005, -0.37), wood)
			for i: int in range(3):
				add_box(root, Vector3(0.096, 0.062, 0.022), Vector3(0.0, -0.008, -0.31 - float(i) * 0.06), dark_steel)
			# Side shell saddle (red shells!)
			var shell_red := make_cel_material(Color(0.84, 0.18, 0.16), 0.5, Color.BLACK, 0.0, 0.01)
			add_box(root, Vector3(0.022, 0.058, 0.16), Vector3(-0.056, 0.022, -0.06), polymer)
			for i: int in range(4):
				add_cyl(root, 0.012, 0.012, 0.058, Vector3(-0.062, 0.022, -0.005 - float(i) * 0.036), shell_red, 6)
			# Full wooden stock & rubber buttpad
			add_box(root, Vector3(0.068, 0.11, 0.34), Vector3(0.0, -0.055, 0.22), wood, Vector3(-0.22, 0.0, 0.0))
			add_box(root, Vector3(0.072, 0.145, 0.032), Vector3(0.0, -0.095, 0.39), polymer, Vector3(-0.08, 0.0, 0.0))
			# Front brass bead
			add_cyl(root, 0.011, 0.011, 0.02, Vector3(0.0, 0.09, -0.75), brass, 6)

		"rifle":
			# Tactical assault rifle: rail, holo optic, handguard, angled mag, muzzle brake, collapsible stock
			add_box(root, Vector3(0.085, 0.12, 0.38), Vector3(0.0, 0.025, -0.1), dark_steel)
			# Picatinny top rail
			add_box(root, Vector3(0.052, 0.024, 0.56), Vector3(0.0, 0.095, -0.19), mid_steel)
			# Holo optic + cyan lens
			add_box(root, Vector3(0.064, 0.068, 0.105), Vector3(0.0, 0.138, -0.04), polymer)
			add_box(root, Vector3(0.046, 0.042, 0.02), Vector3(0.0, 0.138, -0.045), lens)
			# Ventilated handguard
			add_box(root, Vector3(0.08, 0.095, 0.3), Vector3(0.0, 0.025, -0.4), olive)
			# Angled foregrip
			add_box(root, Vector3(0.042, 0.095, 0.048), Vector3(0.0, -0.065, -0.42), polymer, Vector3(0.28, 0.0, 0.0))
			# Barrel + muzzle brake
			add_cyl(root, 0.018, 0.018, 0.24, Vector3(0.0, 0.035, -0.64), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.044, 0.044, 0.075), Vector3(0.0, 0.035, -0.76), mid_steel)
			# Grip & angled mag
			add_box(root, Vector3(0.054, 0.15, 0.074), Vector3(0.0, -0.09, 0.03), polymer, Vector3(-0.24, 0.0, 0.0))
			add_box(root, Vector3(0.048, 0.22, 0.078), Vector3(0.0, -0.12, -0.19), olive, Vector3(0.24, 0.0, 0.0))
			# Buffer tube + collapsible stock
			add_cyl(root, 0.024, 0.024, 0.24, Vector3(0.0, 0.035, 0.2), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.064, 0.15, 0.13), Vector3(0.0, 0.0, 0.29), polymer)

		"revolver":
			# .44 Magnum: chunky fluted cylinder, long ribbed chrome barrel, wood grip, hammer
			add_box(root, Vector3(0.072, 0.115, 0.18), Vector3(0.0, 0.025, -0.07), chrome)
			# Chunky revolver cylinder
			add_cyl(root, 0.052, 0.052, 0.095, Vector3(0.0, 0.025, -0.075), mid_steel, 6, Vector3(PI * 0.5, 0.0, 0.0))
			# Long ribbed barrel + underlug
			add_box(root, Vector3(0.044, 0.058, 0.36), Vector3(0.0, 0.052, -0.32), chrome)
			add_box(root, Vector3(0.034, 0.038, 0.31), Vector3(0.0, 0.008, -0.295), mid_steel)
			# Ramp front sight + hammer spur
			add_box(root, Vector3(0.018, 0.036, 0.048), Vector3(0.0, 0.092, -0.475), dark_steel)
			add_box(root, Vector3(0.026, 0.048, 0.034), Vector3(0.0, 0.088, 0.03), dark_steel, Vector3(-0.55, 0.0, 0.0))
			# Carved wood grip
			add_box(root, Vector3(0.056, 0.165, 0.082), Vector3(0.0, -0.088, 0.045), wood, Vector3(-0.34, 0.0, 0.0))
			# Trigger guard ring bar
			add_box(root, Vector3(0.028, 0.018, 0.09), Vector3(0.0, -0.055, -0.06), mid_steel)

		"sniper":
			# Marksman DMR: long fluted barrel, elevated scope w/ cyan lenses, bipod stubs, cheek-rest stock
			add_box(root, Vector3(0.088, 0.12, 0.42), Vector3(0.0, 0.02, -0.14), olive)
			add_box(root, Vector3(0.052, 0.024, 0.44), Vector3(0.0, 0.092, -0.14), dark_steel)
			# Long heavy barrel + suppressor muzzle
			add_cyl(root, 0.018, 0.022, 0.62, Vector3(0.0, 0.038, -0.62), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.032, 0.032, 0.22, Vector3(0.0, 0.038, -0.92), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Elevated high-power scope
			add_box(root, Vector3(0.032, 0.055, 0.032), Vector3(0.0, 0.125, -0.04), mid_steel)
			add_box(root, Vector3(0.032, 0.055, 0.032), Vector3(0.0, 0.125, -0.2), mid_steel)
			add_cyl(root, 0.036, 0.032, 0.34, Vector3(0.0, 0.165, -0.12), dark_steel, 10, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.048, 0.04, 0.11, Vector3(0.0, 0.165, -0.32), dark_steel, 10, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.042, 0.042, 0.02, Vector3(0.0, 0.165, -0.375), lens, 10, Vector3(PI * 0.5, 0.0, 0.0))
			# Folded bipod stubs
			add_cyl(root, 0.013, 0.013, 0.22, Vector3(-0.045, -0.035, -0.46), mid_steel, 6, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.013, 0.013, 0.22, Vector3(0.045, -0.035, -0.46), mid_steel, 6, Vector3(PI * 0.5, 0.0, 0.0))
			# Magazine & grip
			add_box(root, Vector3(0.05, 0.145, 0.085), Vector3(0.0, -0.095, -0.18), dark_steel)
			add_box(root, Vector3(0.054, 0.145, 0.072), Vector3(0.0, -0.09, 0.03), polymer, Vector3(-0.22, 0.0, 0.0))
			# Precision stock + adjustable cheek rest
			add_box(root, Vector3(0.068, 0.12, 0.34), Vector3(0.0, -0.005, 0.22), olive)
			add_box(root, Vector3(0.06, 0.052, 0.16), Vector3(0.0, 0.075, 0.22), polymer)
			add_box(root, Vector3(0.074, 0.16, 0.038), Vector3(0.0, -0.02, 0.39), dark_steel)

		_:
			# "pistol": sleek tactical sidearm w/ slide, grip, under-barrel rail light
			add_box(root, Vector3(0.062, 0.082, 0.29), Vector3(0.0, 0.038, -0.11), mid_steel)
			add_box(root, Vector3(0.054, 0.042, 0.26), Vector3(0.0, -0.012, -0.095), dark_steel)
			add_cyl(root, 0.014, 0.014, 0.07, Vector3(0.0, 0.04, -0.27), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Under-barrel compact tac-light
			add_box(root, Vector3(0.038, 0.034, 0.088), Vector3(0.0, -0.044, -0.18), polymer)
			add_box(root, Vector3(0.026, 0.022, 0.014), Vector3(0.0, -0.044, -0.225), lens)
			# Iron sights
			add_box(root, Vector3(0.032, 0.018, 0.018), Vector3(0.0, 0.086, 0.02), polymer)
			add_box(root, Vector3(0.014, 0.018, 0.016), Vector3(0.0, 0.086, -0.24), lens)
			# Textured grip
			add_box(root, Vector3(0.05, 0.145, 0.078), Vector3(0.0, -0.085, 0.015), polymer, Vector3(-0.22, 0.0, 0.0))

	return root


# ---------------------------------------------------------------------------
# Characters
# ---------------------------------------------------------------------------

static func build_survivor_rig() -> Dictionary:
	var root := Node3D.new()
	root.name = "SurvivorVisual"

	# High-contrast warm survivor palette vs cool desaturated zombies (L4D2 rule!)
	var skin := make_cel_material(Color(0.84, 0.65, 0.51), 0.72, Color.BLACK, 0.0, 0.022, Color(0.55, 0.65, 0.8), 0.22)
	var shirt := make_cel_material(Color(0.24, 0.36, 0.45), 0.84, Color.BLACK, 0.0, 0.026)
	var vest := make_cel_material(Color(0.32, 0.29, 0.23), 0.8, Color.BLACK, 0.0, 0.024)
	var pouch_mat := make_cel_material(Color(0.38, 0.33, 0.25), 0.84, Color.BLACK, 0.0, 0.016)
	var pants := make_cel_material(Color(0.27, 0.26, 0.21), 0.88, Color.BLACK, 0.0, 0.024)
	var boot_mat := make_cel_material(Color(0.14, 0.13, 0.12), 0.86, Color.BLACK, 0.0, 0.02)
	var pad_mat := make_cel_material(Color(0.18, 0.2, 0.22), 0.62, Color.BLACK, 0.0, 0.018)
	var pack_mat := make_cel_material(Color(0.22, 0.28, 0.32), 0.78, Color.BLACK, 0.0, 0.024)
	var bedroll_mat := make_cel_material(Color(0.56, 0.34, 0.22), 0.88, Color.BLACK, 0.0, 0.02)
	var scarf_mat := make_cel_material(Color(0.84, 0.44, 0.18), 0.82, Color.BLACK, 0.0, 0.02, Color(1.0, 0.68, 0.35), 0.28)
	var helmet_mat := make_cel_material(Color(0.24, 0.28, 0.25), 0.68, Color.BLACK, 0.0, 0.022)
	var cyan_trim := make_cel_material(Color(0.18, 0.92, 1.0), 0.18, Color(0.1, 0.9, 1.0), 2.4, 0.0)
	var led_green := make_cel_material(Color(0.25, 1.0, 0.45), 0.1, Color(0.2, 1.0, 0.4), 2.6, 0.0)
	var metal := make_cel_material(Color(0.52, 0.56, 0.6), 0.35, Color.BLACK, 0.0, 0.014, Color(0.8, 0.85, 0.95), 0.3, 0.75)
	var hair := make_cel_material(Color(0.22, 0.14, 0.1), 0.85, Color.BLACK, 0.0, 0.018)
	var visor_glass := make_cel_material(Color(0.26, 0.52, 0.66), 0.18, Color(0.15, 0.38, 0.52), 0.45, 0.012)

	# Legs with boots, knee pads & cargo pouches (children of leg_l/leg_r so swing carries everything)
	var leg_l := add_box(root, Vector3(0.2, 0.7, 0.22), Vector3(-0.14, 0.36, 0.0), pants)
	add_box(leg_l, Vector3(0.22, 0.22, 0.29), Vector3(0.0, -0.25, -0.04), boot_mat)
	add_box(leg_l, Vector3(0.22, 0.14, 0.1), Vector3(0.0, 0.0, -0.11), pad_mat)
	add_box(leg_l, Vector3(0.08, 0.18, 0.15), Vector3(-0.12, 0.16, 0.0), pouch_mat)

	var leg_r := add_box(root, Vector3(0.2, 0.7, 0.22), Vector3(0.14, 0.36, 0.0), pants)
	add_box(leg_r, Vector3(0.22, 0.22, 0.29), Vector3(0.0, -0.25, -0.04), boot_mat)
	add_box(leg_r, Vector3(0.22, 0.14, 0.1), Vector3(0.0, 0.0, -0.11), pad_mat)
	add_box(leg_r, Vector3(0.09, 0.18, 0.12), Vector3(0.12, 0.14, -0.02), pad_mat) # drop-leg holster

	# Torso & layered tactical plate carrier
	var torso := add_box(root, Vector3(0.5, 0.62, 0.3), Vector3(0.0, 1.02, 0.0), shirt)
	add_box(torso, Vector3(0.54, 0.44, 0.35), Vector3(0.0, 0.01, 0.0), vest)
	# Shoulder pads
	add_box(torso, Vector3(0.18, 0.12, 0.28), Vector3(-0.29, 0.27, 0.0), pad_mat, Vector3(0.0, 0.0, 0.18))
	add_box(torso, Vector3(0.18, 0.12, 0.28), Vector3(0.29, 0.27, 0.0), pad_mat, Vector3(0.0, 0.0, -0.18))
	# Front tactical mag pouches
	for px: float in [-0.14, 0.0, 0.14]:
		add_box(torso, Vector3(0.11, 0.14, 0.08), Vector3(px, -0.06, -0.2), pouch_mat)
	# Utility belt + buckle
	add_box(torso, Vector3(0.55, 0.09, 0.36), Vector3(0.0, -0.25, 0.0), boot_mat)
	add_box(torso, Vector3(0.11, 0.1, 0.05), Vector3(0.0, -0.25, -0.18), metal)
	# Walkie radio clipped to upper chest + tiny green status LED
	add_box(torso, Vector3(0.075, 0.13, 0.05), Vector3(-0.18, 0.14, -0.19), pad_mat)
	add_box(torso, Vector3(0.02, 0.02, 0.02), Vector3(-0.18, 0.19, -0.22), led_green)
	# Warm orange-amber neck gaiter/scarf (strong comic focal pop!)
	add_box(torso, Vector3(0.36, 0.12, 0.34), Vector3(0.0, 0.32, -0.01), scarf_mat)

	# Survival backpack w/ iconic cyan glowing trim + bedroll + canteen + whip antenna
	var backpack := add_box(root, Vector3(0.4, 0.48, 0.23), Vector3(0.0, 1.06, 0.26), pack_mat)
	add_box(backpack, Vector3(0.055, 0.36, 0.25), Vector3(-0.13, 0.0, 0.01), cyan_trim)
	add_box(backpack, Vector3(0.055, 0.36, 0.25), Vector3(0.13, 0.0, 0.01), cyan_trim)
	add_box(backpack, Vector3(0.2, 0.14, 0.08), Vector3(0.0, -0.1, 0.13), pouch_mat)
	# Top bedroll
	add_cyl(backpack, 0.085, 0.085, 0.42, Vector3(0.0, 0.31, 0.0), bedroll_mat, 8, Vector3(0.0, 0.0, PI * 0.5))
	# Side metal canteen
	add_cyl(backpack, 0.055, 0.055, 0.18, Vector3(-0.24, -0.08, 0.0), metal, 8)
	# Whip antenna sticking up past shoulder
	add_cyl(backpack, 0.01, 0.014, 0.52, Vector3(0.18, 0.44, 0.06), pad_mat, 6)
	add_box(backpack, Vector3(0.025, 0.025, 0.025), Vector3(0.18, 0.71, 0.06), cyan_trim)

	# Head + tactical helmet + visor goggles + headset & boom mic
	var head := add_box(root, Vector3(0.32, 0.34, 0.32), Vector3(0.0, 1.54, 0.0), skin)
	add_box(head, Vector3(0.35, 0.1, 0.34), Vector3(0.0, 0.1, 0.03), hair)
	# Tactical helmet shell
	add_box(head, Vector3(0.38, 0.18, 0.39), Vector3(0.0, 0.14, 0.01), helmet_mat)
	add_box(head, Vector3(0.36, 0.06, 0.1), Vector3(0.0, 0.08, -0.19), helmet_mat) # brim
	# NVG bracket + pushed-up goggles
	add_box(head, Vector3(0.09, 0.08, 0.06), Vector3(0.0, 0.16, -0.21), pad_mat)
	add_box(head, Vector3(0.33, 0.09, 0.06), Vector3(0.0, 0.11, -0.2), visor_glass)
	# Headset earcups + boom mic
	add_box(head, Vector3(0.07, 0.14, 0.12), Vector3(-0.2, 0.02, 0.01), pad_mat)
	add_box(head, Vector3(0.07, 0.14, 0.12), Vector3(0.2, 0.02, 0.01), pad_mat)
	add_box(head, Vector3(0.02, 0.02, 0.18), Vector3(-0.18, -0.06, -0.09), pad_mat, Vector3(0.18, -0.25, 0.0))

	# Arms with elbow pads & tactical gloves
	var arm_l := add_box(root, Vector3(0.16, 0.56, 0.18), Vector3(-0.34, 1.06, -0.05), shirt, Vector3(0.75, 0.0, 0.0))
	add_box(arm_l, Vector3(0.18, 0.1, 0.2), Vector3(0.0, -0.02, 0.0), pad_mat)
	add_box(arm_l, Vector3(0.16, 0.14, 0.18), Vector3(0.0, -0.26, 0.0), boot_mat)
	# Wristwatch with cyan glow
	add_box(arm_l, Vector3(0.04, 0.06, 0.06), Vector3(-0.08, -0.17, -0.02), cyan_trim)

	var arm_r := add_box(root, Vector3(0.16, 0.56, 0.18), Vector3(0.34, 1.08, -0.18), shirt, Vector3(1.15, 0.0, 0.0))
	add_box(arm_r, Vector3(0.18, 0.1, 0.2), Vector3(0.0, -0.02, 0.0), pad_mat)
	add_box(arm_r, Vector3(0.16, 0.14, 0.18), Vector3(0.0, -0.26, 0.0), boot_mat)

	# Weapon pivot & default gun silhouette
	var weapon_pivot := Node3D.new()
	weapon_pivot.position = Vector3(0.26, 1.15, -0.45)
	root.add_child(weapon_pivot)

	var gun_body: Node3D = build_weapon_mesh("pistol")
	gun_body.name = "GunBody"
	weapon_pivot.add_child(gun_body)

	# Melee baseball bat w/ tape grip & reinforced steel bands (shown on swing)
	var bat_mat := make_cel_material(Color(0.58, 0.38, 0.22), 0.72, Color.BLACK, 0.0, 0.018)
	var bat := add_cyl(weapon_pivot, 0.055, 0.026, 0.88, Vector3(0.1, 0.05, -0.25), bat_mat, 8, Vector3(1.3, 0.0, 0.0))
	add_cyl(bat, 0.032, 0.03, 0.24, Vector3(0.0, -0.28, 0.0), boot_mat, 8)
	add_cyl(bat, 0.056, 0.052, 0.06, Vector3(0.0, 0.28, 0.0), metal, 8)
	add_cyl(bat, 0.052, 0.048, 0.04, Vector3(0.0, 0.16, 0.0), metal, 8)
	bat.visible = false

	return {
		"root": root,
		"leg_l": leg_l,
		"leg_r": leg_r,
		"arm_l": arm_l,
		"arm_r": arm_r,
		"torso": torso,
		"head": head,
		"backpack": backpack,
		"weapon_pivot": weapon_pivot,
		"gun_body": gun_body,
		"bat": bat
	}


static func build_world_hp_bar(width: float = 1.18, fill_color: Color = Color(0.96, 0.22, 0.16)) -> Dictionary:
	## Lightweight 3D world-space HP bar (zero textures/subviewports for fast Android rendering).
	var bar_root := Node3D.new()
	bar_root.name = "WorldHPBar"
	var bg_mat := make_cel_material(Color(0.06, 0.07, 0.1), 0.9, Color.BLACK, 0.0, 0.01)
	var border_mat := make_cel_material(Color(0.24, 0.26, 0.32), 0.6, Color.BLACK, 0.0, 0.0)
	var fill_mat := make_cel_material(fill_color, 0.15, fill_color, 2.0, 0.0)

	add_box(bar_root, Vector3(width + 0.08, 0.16, 0.04), Vector3.ZERO, border_mat)
	add_box(bar_root, Vector3(width + 0.02, 0.11, 0.05), Vector3.ZERO, bg_mat)

	var fill_pivot := Node3D.new()
	fill_pivot.position = Vector3(-width * 0.5, 0.0, 0.025)
	bar_root.add_child(fill_pivot)

	var fill_mesh := add_box(fill_pivot, Vector3(width, 0.095, 0.03), Vector3(width * 0.5, 0.0, 0.0), fill_mat)
	return {
		"root": bar_root,
		"fill": fill_pivot,
		"fill_mesh": fill_mesh
	}


static func build_zombie_rig(archetype: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var root := Node3D.new()
	root.name = "Zombie_%s" % archetype

	var scale_val := 1.0
	var skin_col := Color(0.45, 0.53, 0.42)
	var cloth_col := Color(0.32, 0.27, 0.23)
	var pants_col := Color(0.2, 0.22, 0.27)
	var eye_col := Color(0.96, 0.24, 0.16)
	var rim_col := Color(0.28, 0.42, 0.62)

	var shambler_clothes: Array[Color] = [
		Color(0.33, 0.27, 0.22),
		Color(0.25, 0.31, 0.36),
		Color(0.38, 0.24, 0.24),
		Color(0.3, 0.33, 0.26),
		Color(0.42, 0.38, 0.32),
	]

	match archetype:
		"runner":
			scale_val = rng.randf_range(0.92, 1.02)
			skin_col = _jitter_color(rng, Color(0.55, 0.45, 0.43), 0.03, 0.06, 0.06)
			cloth_col = _jitter_color(rng, Color(0.54, 0.18, 0.16), 0.04, 0.1, 0.08)
			pants_col = _jitter_color(rng, Color(0.16, 0.17, 0.21), 0.02, 0.04, 0.05)
			eye_col = Color(1.0, 0.56, 0.12)
			rim_col = Color(0.62, 0.32, 0.22)
		"brute":
			scale_val = rng.randf_range(1.9, 2.08)
			skin_col = _jitter_color(rng, Color(0.39, 0.44, 0.42), 0.02, 0.05, 0.04)
			cloth_col = _jitter_color(rng, Color(0.22, 0.24, 0.22), 0.02, 0.04, 0.04)
			pants_col = _jitter_color(rng, Color(0.18, 0.2, 0.17), 0.02, 0.04, 0.04)
			eye_col = Color(1.0, 0.18, 0.1)
			rim_col = Color(0.75, 0.22, 0.18)
		"crawler":
			scale_val = rng.randf_range(0.78, 0.9)
			skin_col = _jitter_color(rng, Color(0.46, 0.45, 0.4), 0.03, 0.05, 0.06)
			cloth_col = _jitter_color(rng, Color(0.35, 0.32, 0.28), 0.03, 0.06, 0.06)
			pants_col = Color(0.22, 0.2, 0.18)
			eye_col = Color(0.98, 0.72, 0.18)
		"riot":
			scale_val = rng.randf_range(1.08, 1.16)
			skin_col = _jitter_color(rng, Color(0.41, 0.5, 0.38), 0.02, 0.05, 0.05)
			cloth_col = Color(0.14, 0.17, 0.23)
			pants_col = Color(0.11, 0.13, 0.18)
			eye_col = Color(1.0, 0.8, 0.22)
			rim_col = Color(0.35, 0.58, 0.86)
		_:
			scale_val = rng.randf_range(0.93, 1.07)
			skin_col = _jitter_color(rng, Color(0.45, 0.54, 0.41), 0.04, 0.07, 0.07)
			cloth_col = _jitter_color(rng, shambler_clothes[rng.randi() % shambler_clothes.size()], 0.04, 0.08, 0.08)
			pants_col = _jitter_color(rng, Color(0.21, 0.23, 0.28), 0.03, 0.06, 0.06)

	var skin := make_cel_material(skin_col, 0.8, Color.BLACK, 0.0, 0.025, rim_col, 0.24)
	var cloth := make_cel_material(cloth_col, 0.86, Color.BLACK, 0.0, 0.026, rim_col, 0.22)
	var pants := make_cel_material(pants_col, 0.9, Color.BLACK, 0.0, 0.024, rim_col, 0.18)
	var eye_mat := make_cel_material(eye_col, 0.1, eye_col, 3.0, 0.0)
	var blood_mat := make_cel_material(Color(0.44, 0.08, 0.08), 0.55, Color.BLACK, 0.0, 0.0)
	var bone_mat := make_cel_material(Color(0.84, 0.8, 0.68), 0.72, Color.BLACK, 0.0, 0.015)

	var leg_l: MeshInstance3D = null
	var leg_r: MeshInstance3D = null
	var torso: MeshInstance3D = null
	var arm_l: MeshInstance3D = null
	var arm_r: MeshInstance3D = null
	var head: MeshInstance3D = null
	var shield: MeshInstance3D = null
	var jaw: MeshInstance3D = null
	var hp_bar_root: Node3D = null
	var hp_bar_fill: Node3D = null
	var vein_mats: Array[ShaderMaterial] = []

	if archetype == "crawler":
		torso = add_box(root, Vector3(0.48, 0.26, 0.66), Vector3(0.0, 0.22, 0.0), cloth, Vector3(0.14, 0.0, 0.0))
		# Jagged dorsal spine ridges
		for i: int in range(3):
			add_box(torso, Vector3(0.08, 0.11, 0.12), Vector3(0.0, 0.16, -0.18 + float(i) * 0.19), bone_mat, Vector3(-0.35, 0.0, 0.0))
		# Trailing jagged torn legs dragged behind
		leg_l = add_box(root, Vector3(0.16, 0.12, 0.42), Vector3(-0.18, 0.08, 0.46), pants, Vector3(0.05, 0.18, 0.0))
		leg_r = add_box(root, Vector3(0.14, 0.11, 0.34), Vector3(0.17, 0.08, 0.41), blood_mat, Vector3(0.08, -0.26, 0.0))
		# Low jagged head + open jaw
		head = add_box(root, Vector3(0.32, 0.28, 0.32), Vector3(0.0, 0.31, -0.45), skin, Vector3(-0.28, rng.randf_range(-0.18, 0.18), 0.0))
		add_box(head, Vector3(0.065, 0.052, 0.04), Vector3(-0.08, 0.04, -0.16), eye_mat)
		add_box(head, Vector3(0.065, 0.052, 0.04), Vector3(0.08, 0.04, -0.16), eye_mat)
		jaw = add_box(head, Vector3(0.22, 0.075, 0.14), Vector3(0.0, -0.13, -0.12), bone_mat, Vector3(0.28, 0.0, 0.0))
		# Elongated splayed clawing forearms
		arm_l = add_box(root, Vector3(0.14, 0.13, 0.62), Vector3(-0.36, 0.16, -0.38), skin, Vector3(0.06, 0.24, 0.0))
		add_box(arm_l, Vector3(0.16, 0.06, 0.12), Vector3(0.0, -0.04, -0.32), blood_mat)
		arm_r = add_box(root, Vector3(0.14, 0.13, 0.62), Vector3(0.36, 0.16, -0.38), skin, Vector3(0.06, -0.24, 0.0))
		add_box(arm_r, Vector3(0.16, 0.06, 0.12), Vector3(0.0, -0.04, -0.32), blood_mat)

	elif archetype == "brute":
		# Towering boss silhouette with massive asymmetric shoulders, exposed ribs, glowing veins & crest
		var vein_mat := make_cel_material(Color(1.0, 0.28, 0.12), 0.18, Color(1.0, 0.22, 0.08), 1.8, 0.0)
		vein_mats.append(vein_mat)
		var metal_chain := make_cel_material(Color(0.28, 0.3, 0.34), 0.45, Color.BLACK, 0.0, 0.015, Color(0.65, 0.7, 0.8), 0.25, 0.8)

		leg_l = add_box(root, Vector3(0.26, 0.72, 0.28), Vector3(-0.22, 0.36, 0.0), pants)
		leg_r = add_box(root, Vector3(0.26, 0.72, 0.28), Vector3(0.22, 0.36, 0.0), pants)
		add_box(leg_l, Vector3(0.28, 0.18, 0.32), Vector3(0.0, -0.27, -0.03), metal_chain)
		add_box(leg_r, Vector3(0.28, 0.18, 0.32), Vector3(0.0, -0.27, -0.03), metal_chain)

		torso = add_box(root, Vector3(0.88, 0.74, 0.44), Vector3(0.0, 1.07, 0.0), cloth, Vector3(0.16, 0.0, 0.0))
		# Exposed ribcage cavity & pale bone ribs
		add_box(torso, Vector3(0.42, 0.38, 0.08), Vector3(0.0, 0.02, -0.22), blood_mat)
		for i: int in range(3):
			add_box(torso, Vector3(0.48, 0.055, 0.09), Vector3(0.0, 0.13 - float(i) * 0.11, -0.235), bone_mat)
		# Heavy chain belt
		add_box(torso, Vector3(0.92, 0.12, 0.48), Vector3(0.0, -0.32, 0.0), metal_chain)
		# Asymmetric massive left mutated shoulder + bone spurs
		var sh_l := add_box(torso, Vector3(0.44, 0.38, 0.46), Vector3(-0.54, 0.26, -0.02), skin, Vector3(0.0, 0.0, 0.22))
		add_box(sh_l, Vector3(0.1, 0.28, 0.12), Vector3(-0.1, 0.24, -0.04), bone_mat, Vector3(-0.2, 0.0, 0.35))
		add_box(sh_l, Vector3(0.09, 0.22, 0.11), Vector3(0.06, 0.22, 0.06), bone_mat, Vector3(0.2, 0.0, 0.18))
		add_box(sh_l, Vector3(0.32, 0.07, 0.48), Vector3(0.0, 0.06, 0.0), vein_mat)
		# Smaller armored right shoulder
		add_box(torso, Vector3(0.32, 0.26, 0.38), Vector3(0.5, 0.2, 0.0), metal_chain, Vector3(0.0, 0.0, -0.15))
		# Glowing dorsal fissure veins & boss crest horns along spine
		for i: int in range(3):
			add_box(torso, Vector3(0.12, 0.24, 0.18), Vector3(0.0, 0.28 - float(i) * 0.19, 0.27), bone_mat, Vector3(0.42, 0.0, 0.0))
			add_box(torso, Vector3(0.48 - float(i) * 0.08, 0.06, 0.06), Vector3(0.0, 0.2 - float(i) * 0.18, 0.22), vein_mat)

		# Brute sunken head + jaw tusks
		head = add_box(root, Vector3(0.38, 0.34, 0.38), Vector3(0.0, 1.56, -0.12), skin, Vector3(0.1, 0.0, 0.0))
		add_box(head, Vector3(0.08, 0.055, 0.045), Vector3(-0.095, 0.04, -0.195), eye_mat)
		add_box(head, Vector3(0.08, 0.055, 0.045), Vector3(0.095, 0.04, -0.195), eye_mat)
		# Brow ridge & horn crest
		add_box(head, Vector3(0.4, 0.09, 0.14), Vector3(0.0, 0.12, -0.16), skin)
		add_box(head, Vector3(0.08, 0.2, 0.1), Vector3(-0.16, 0.2, 0.02), bone_mat, Vector3(-0.3, 0.0, 0.38))
		add_box(head, Vector3(0.08, 0.16, 0.1), Vector3(0.16, 0.18, 0.02), bone_mat, Vector3(-0.3, 0.0, -0.35))
		jaw = add_box(head, Vector3(0.32, 0.1, 0.18), Vector3(0.0, -0.16, -0.14), bone_mat, Vector3(0.15, 0.0, 0.0))

		# Massive club-like arms with glowing vein bands
		arm_l = add_box(root, Vector3(0.28, 0.28, 0.88), Vector3(-0.62, 1.18, -0.36), skin, Vector3(0.18, 0.0, 0.0))
		add_box(arm_l, Vector3(0.32, 0.3, 0.24), Vector3(0.0, 0.0, -0.38), blood_mat)
		add_box(arm_l, Vector3(0.3, 0.06, 0.56), Vector3(0.0, 0.11, -0.1), vein_mat)

		arm_r = add_box(root, Vector3(0.24, 0.24, 0.8), Vector3(0.58, 1.14, -0.34), skin, Vector3(0.2, 0.0, 0.0))
		add_box(arm_r, Vector3(0.28, 0.26, 0.22), Vector3(0.0, 0.0, -0.34), blood_mat)
		add_box(arm_r, Vector3(0.26, 0.055, 0.48), Vector3(0.0, 0.1, -0.1), vein_mat)

		# Floating world-space boss HP bar
		var hp_dict: Dictionary = build_world_hp_bar(1.38, Color(0.98, 0.2, 0.14))
		hp_bar_root = hp_dict["root"] as Node3D
		hp_bar_fill = hp_dict["fill"] as Node3D
		hp_bar_root.position = Vector3(0.0, 2.08, 0.0)
		root.add_child(hp_bar_root)

	elif archetype == "runner":
		# Lean hunched sprint pose, frayed tracksuit stripe, glowing amber eyes
		var stripe_mat := make_cel_material(Color(0.86, 0.8, 0.72), 0.82, Color.BLACK, 0.0, 0.01)
		leg_l = add_box(root, Vector3(0.17, 0.74, 0.18), Vector3(-0.13, 0.37, 0.0), pants)
		leg_r = add_box(root, Vector3(0.17, 0.74, 0.18), Vector3(0.13, 0.37, 0.0), pants)
		torso = add_box(root, Vector3(0.44, 0.62, 0.27), Vector3(0.0, 1.0, -0.09), cloth, Vector3(0.36, 0.0, 0.0))
		add_box(torso, Vector3(0.08, 0.6, 0.29), Vector3(-0.19, 0.0, 0.0), stripe_mat)
		add_box(torso, Vector3(0.08, 0.6, 0.29), Vector3(0.19, 0.0, 0.0), stripe_mat)
		add_box(torso, Vector3(0.3, 0.22, 0.04), Vector3(0.0, 0.12, -0.14), blood_mat)
		head = add_box(root, Vector3(0.31, 0.32, 0.31), Vector3(0.0, 1.48, -0.24), skin, Vector3(-0.18, rng.randf_range(-0.14, 0.14), 0.0))
		add_box(head, Vector3(0.072, 0.052, 0.045), Vector3(-0.078, 0.035, -0.16), eye_mat)
		add_box(head, Vector3(0.072, 0.052, 0.045), Vector3(0.078, 0.035, -0.16), eye_mat)
		jaw = add_box(head, Vector3(0.22, 0.07, 0.12), Vector3(0.0, -0.14, -0.12), blood_mat, Vector3(0.24, 0.0, 0.0))
		# Frayed headband
		add_box(head, Vector3(0.33, 0.06, 0.33), Vector3(0.0, 0.1, 0.0), cloth)
		# Long forward-reaching claw arms
		arm_l = add_box(root, Vector3(0.13, 0.14, 0.66), Vector3(-0.3, 1.14, -0.34), skin, Vector3(0.14, -0.1, 0.0))
		add_box(arm_l, Vector3(0.15, 0.08, 0.14), Vector3(0.0, -0.02, -0.34), blood_mat)
		arm_r = add_box(root, Vector3(0.13, 0.14, 0.66), Vector3(0.3, 1.14, -0.34), skin, Vector3(0.14, 0.1, 0.0))
		add_box(arm_r, Vector3(0.15, 0.08, 0.14), Vector3(0.0, -0.02, -0.34), blood_mat)

	elif archetype == "riot":
		var armor := make_cel_material(Color(0.11, 0.14, 0.19), 0.36, Color.BLACK, 0.0, 0.024, Color(0.45, 0.65, 0.9), 0.35, 0.65)
		var armor_trim := make_cel_material(Color(0.56, 0.62, 0.68), 0.32, Color.BLACK, 0.0, 0.015, Color(0.8, 0.88, 1.0), 0.35, 0.82)
		var visor := make_cel_material(Color(0.34, 0.64, 0.84), 0.14, Color(0.18, 0.45, 0.65), 0.55, 0.012)
		var caution := make_cel_material(Color(0.92, 0.72, 0.18), 0.58, Color.BLACK, 0.0, 0.01)

		leg_l = add_box(root, Vector3(0.21, 0.72, 0.22), Vector3(-0.15, 0.36, 0.0), pants)
		leg_r = add_box(root, Vector3(0.21, 0.72, 0.22), Vector3(0.15, 0.36, 0.0), pants)
		# Armored shin/knee guards
		add_box(leg_l, Vector3(0.23, 0.36, 0.1), Vector3(0.0, -0.06, -0.11), armor)
		add_box(leg_r, Vector3(0.23, 0.36, 0.1), Vector3(0.0, -0.06, -0.11), armor)

		torso = add_box(root, Vector3(0.54, 0.64, 0.36), Vector3(0.0, 1.02, 0.0), cloth)
		# Heavy ballistic chest plate + shoulder pauldrons + caution stripe
		add_box(torso, Vector3(0.58, 0.5, 0.42), Vector3(0.0, 0.02, 0.0), armor)
		add_box(torso, Vector3(0.42, 0.07, 0.04), Vector3(0.0, 0.12, -0.22), caution)
		add_box(torso, Vector3(0.2, 0.16, 0.32), Vector3(-0.34, 0.25, 0.0), armor, Vector3(0.0, 0.0, 0.16))
		add_box(torso, Vector3(0.2, 0.16, 0.32), Vector3(0.34, 0.25, 0.0), armor, Vector3(0.0, 0.0, -0.16))
		add_box(torso, Vector3(0.58, 0.1, 0.42), Vector3(0.0, -0.26, 0.0), armor_trim)

		head = add_box(root, Vector3(0.34, 0.34, 0.34), Vector3(0.0, 1.54, -0.05), skin)
		add_box(head, Vector3(0.065, 0.05, 0.04), Vector3(-0.08, 0.03, -0.175), eye_mat)
		add_box(head, Vector3(0.065, 0.05, 0.04), Vector3(0.08, 0.03, -0.175), eye_mat)
		# Ballistic helmet + raised visor leaving glowing amber eyes weakpoint gap
		add_box(head, Vector3(0.42, 0.23, 0.42), Vector3(0.0, 0.1, 0.01), armor)
		add_box(head, Vector3(0.38, 0.1, 0.06), Vector3(0.0, 0.1, -0.2), visor)
		add_box(head, Vector3(0.4, 0.04, 0.07), Vector3(0.0, -0.05, -0.2), armor_trim)

		arm_l = add_box(root, Vector3(0.17, 0.17, 0.56), Vector3(-0.38, 1.16, -0.26), cloth)
		arm_r = add_box(root, Vector3(0.17, 0.17, 0.56), Vector3(0.38, 1.16, -0.26), cloth)

		# Heavy front riot shield on left arm w/ metallic frame, viewport & caution bar
		shield = add_box(root, Vector3(0.48, 0.96, 0.085), Vector3(-0.28, 0.95, -0.44), armor)
		add_box(shield, Vector3(0.52, 0.06, 0.1), Vector3(0.0, 0.46, 0.0), armor_trim)
		add_box(shield, Vector3(0.52, 0.06, 0.1), Vector3(0.0, -0.46, 0.0), armor_trim)
		add_box(shield, Vector3(0.06, 0.94, 0.1), Vector3(-0.22, 0.0, 0.0), armor_trim)
		add_box(shield, Vector3(0.06, 0.94, 0.1), Vector3(0.22, 0.0, 0.0), armor_trim)
		add_box(shield, Vector3(0.32, 0.14, 0.095), Vector3(0.0, 0.24, 0.0), visor)
		add_box(shield, Vector3(0.36, 0.09, 0.095), Vector3(0.0, -0.08, 0.0), caution)

		# Floating world-space HP bar for armored elite
		var hp_dict: Dictionary = build_world_hp_bar(1.02, Color(0.98, 0.74, 0.2))
		hp_bar_root = hp_dict["root"] as Node3D
		hp_bar_fill = hp_dict["fill"] as Node3D
		hp_bar_root.position = Vector3(0.0, 2.08, 0.0)
		root.add_child(hp_bar_root)

	else:
		# "shambler": varied civilian silhouettes, torn hem flaps, crooked head tilt, uneven reach
		var tilt_z: float = rng.randf_range(-0.18, 0.18)
		var l_reach: float = rng.randf_range(0.54, 0.64)
		var r_reach: float = rng.randf_range(0.48, 0.62)
		leg_l = add_box(root, Vector3(0.19, 0.72, 0.2), Vector3(-0.14, 0.36, 0.0), pants)
		leg_r = add_box(root, Vector3(0.19, 0.72, 0.2), Vector3(0.14, 0.36, 0.0), pants)
		torso = add_box(root, Vector3(0.5, 0.64, 0.33), Vector3(0.0, 1.02, 0.0), cloth, Vector3(rng.randf_range(0.06, 0.2), 0.0, tilt_z * 0.4))
		# Torn shirt hem & dried stain patch
		add_box(torso, Vector3(0.22, 0.14, 0.35), Vector3(-0.14, -0.34, 0.0), cloth, Vector3(0.0, 0.0, -0.14))
		add_box(torso, Vector3(0.2, 0.18, 0.04), Vector3(0.09, 0.06, -0.17), blood_mat)
		head = add_box(root, Vector3(0.34, 0.34, 0.34), Vector3(0.0, 1.54, -0.08), skin, Vector3(rng.randf_range(-0.08, 0.16), rng.randf_range(-0.2, 0.2), tilt_z))
		add_box(head, Vector3(0.065, 0.05, 0.04), Vector3(-0.08, 0.04, -0.175), eye_mat)
		add_box(head, Vector3(0.065, 0.05, 0.04), Vector3(0.08, 0.04, -0.175), eye_mat)
		jaw = add_box(head, Vector3(0.2, 0.06, 0.12), Vector3(0.0, -0.13, -0.13), blood_mat)
		# Random jacket collar or hair clump
		if rng.randf() < 0.5:
			var hair_mat := make_cel_material(Color(0.18, 0.14, 0.12), 0.88, Color.BLACK, 0.0, 0.014)
			add_box(head, Vector3(0.36, 0.12, 0.34), Vector3(0.0, 0.14, 0.03), hair_mat)
		arm_l = add_box(root, Vector3(0.15, 0.15, l_reach), Vector3(-0.36, 1.18, -l_reach * 0.44), skin, Vector3(rng.randf_range(-0.1, 0.15), 0.0, 0.0))
		arm_r = add_box(root, Vector3(0.15, 0.15, r_reach), Vector3(0.36, 1.14, -r_reach * 0.42), skin, Vector3(rng.randf_range(0.05, 0.28), 0.0, 0.0))
		# Optional tattered sleeve cuff on one arm
		add_box(arm_l, Vector3(0.17, 0.17, 0.22), Vector3(0.0, 0.0, l_reach * 0.25), cloth)

	root.scale = Vector3.ONE * scale_val

	var flash_meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, flash_meshes, hp_bar_root)

	return {
		"root": root,
		"leg_l": leg_l,
		"leg_r": leg_r,
		"arm_l": arm_l,
		"arm_r": arm_r,
		"torso": torso,
		"head": head,
		"shield": shield,
		"jaw": jaw,
		"hp_bar_root": hp_bar_root,
		"hp_bar_fill": hp_bar_fill,
		"vein_mats": vein_mats,
		"flash_meshes": flash_meshes,
		"scale_base": scale_val
	}


# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------

static func build_pickup_truck(is_drivable: bool = true) -> Node3D:
	var root := Node3D.new()
	var wrecked_colors: Array[Color] = [
		Color(0.38, 0.34, 0.32),
		Color(0.3, 0.36, 0.38),
		Color(0.42, 0.28, 0.26),
	]
	var body_col: Color = Color(0.58, 0.46, 0.31) if is_drivable else wrecked_colors[absi(int(Time.get_ticks_usec())) % wrecked_colors.size()]
	var body_mat := make_cel_material(body_col, 0.72, Color.BLACK, 0.0, 0.028)
	var trim_mat := make_cel_material(Color(0.15, 0.16, 0.18), 0.56, Color.BLACK, 0.0, 0.02, Color(0.55, 0.62, 0.72), 0.26, 0.5)
	var rim_mat := make_cel_material(Color(0.58, 0.6, 0.64), 0.35, Color.BLACK, 0.0, 0.012, Color(0.8, 0.85, 0.92), 0.3, 0.75)
	var cab_glass := make_cel_material(Color(0.16, 0.24, 0.32), 0.18, Color.BLACK, 0.0, 0.014)
	var tire_mat := make_cel_material(Color(0.1, 0.1, 0.12), 0.92, Color.BLACK, 0.0, 0.02)
	var headlight_mat := make_cel_material(Color(1.0, 0.95, 0.75), 0.1, Color(1.0, 0.9, 0.55), 3.0 if is_drivable else 0.0, 0.0)
	var taillight_mat := make_cel_material(Color(1.0, 0.2, 0.15), 0.1, Color(1.0, 0.15, 0.1), 1.8 if is_drivable else 0.0, 0.0)
	var rack_light_mat := make_cel_material(Color(1.0, 0.84, 0.42), 0.1, Color(1.0, 0.78, 0.35), 2.4 if is_drivable else 0.0, 0.0)

	# Lower chassis & bed
	add_box(root, Vector3(2.12, 0.64, 4.6), Vector3(0.0, 0.82, 0.0), body_mat)
	# Hood + grille + front skid plate
	add_box(root, Vector3(2.04, 0.3, 1.56), Vector3(0.0, 1.24, -1.45), body_mat)
	add_box(root, Vector3(1.56, 0.34, 0.08), Vector3(0.0, 0.96, -2.31), trim_mat)
	add_box(root, Vector3(1.4, 0.16, 0.45), Vector3(0.0, 0.52, -2.25), rim_mat, Vector3(0.42, 0.0, 0.0))

	# Heavy steel front bullbar & bumper
	add_box(root, Vector3(2.26, 0.24, 0.26), Vector3(0.0, 0.68, -2.36), trim_mat)
	add_box(root, Vector3(2.22, 0.22, 0.24), Vector3(0.0, 0.68, 2.34), trim_mat)
	for bx: float in [-0.72, -0.32, 0.32, 0.72]:
		add_box(root, Vector3(0.08, 0.62, 0.1), Vector3(bx, 1.02, -2.44), trim_mat)
	add_box(root, Vector3(1.54, 0.09, 0.1), Vector3(0.0, 1.28, -2.44), trim_mat)
	add_box(root, Vector3(1.54, 0.08, 0.1), Vector3(0.0, 1.02, -2.44), trim_mat)

	# Cab + glass + side mirrors
	add_box(root, Vector3(1.98, 0.92, 1.56), Vector3(0.0, 1.58, -0.05), body_mat)
	add_box(root, Vector3(1.84, 0.46, 1.62), Vector3(0.0, 1.62, -0.05), cab_glass)
	add_box(root, Vector3(0.18, 0.22, 0.1), Vector3(-1.12, 1.46, -0.58), trim_mat)
	add_box(root, Vector3(0.18, 0.22, 0.1), Vector3(1.12, 1.46, -0.58), trim_mat)

	# Bed rails + rollbar/light rack
	add_box(root, Vector3(0.18, 0.34, 1.9), Vector3(-0.96, 1.28, 1.32), body_mat)
	add_box(root, Vector3(0.18, 0.34, 1.9), Vector3(0.96, 1.28, 1.32), body_mat)
	add_box(root, Vector3(2.12, 0.34, 0.18), Vector3(0.0, 1.28, 2.2), body_mat)
	add_box(root, Vector3(1.88, 0.09, 0.1), Vector3(0.0, 2.1, 0.68), trim_mat)
	add_box(root, Vector3(0.09, 0.72, 0.1), Vector3(-0.88, 1.76, 0.68), trim_mat)
	add_box(root, Vector3(0.09, 0.72, 0.1), Vector3(0.88, 1.76, 0.68), trim_mat)
	# Diagonal rollbar braces into bed
	add_box(root, Vector3(0.07, 0.07, 1.15), Vector3(-0.88, 1.72, 1.16), trim_mat, Vector3(-0.62, 0.0, 0.0))
	add_box(root, Vector3(0.07, 0.07, 1.15), Vector3(0.88, 1.72, 1.16), trim_mat, Vector3(-0.62, 0.0, 0.0))
	# Overhead rack lights
	for lx: float in [-0.52, 0.0, 0.52]:
		add_box(root, Vector3(0.24, 0.14, 0.14), Vector3(lx, 2.18, 0.6), rack_light_mat)

	# Spare tire strapped inside bed
	add_cyl(root, 0.38, 0.38, 0.28, Vector3(0.0, 1.32, 1.48), tire_mat, 10, Vector3(0.28, 0.0, 0.0))
	add_cyl(root, 0.18, 0.18, 0.3, Vector3(0.0, 1.32, 1.48), rim_mat, 8, Vector3(0.28, 0.0, 0.0))

	# Wheel fender flares + wheels with rims
	for wx: float in [-1.06, 1.06]:
		var sgn: float = signf(wx)
		for wz: float in [-1.42, 1.35]:
			add_box(root, Vector3(0.18, 0.14, 1.02), Vector3(wx + sgn * 0.02, 0.96, wz), trim_mat)
			add_cyl(root, 0.42, 0.42, 0.34, Vector3(wx, 0.42, wz), tire_mat, 10, Vector3(0.0, 0.0, PI * 0.5))
			add_cyl(root, 0.21, 0.21, 0.36, Vector3(wx, 0.42, wz), rim_mat, 8, Vector3(0.0, 0.0, PI * 0.5))

	# Exhaust pipe
	add_cyl(root, 0.06, 0.06, 0.45, Vector3(0.72, 0.48, 2.28), rim_mat, 6, Vector3(PI * 0.5, 0.0, 0.0))

	# Lights
	add_box(root, Vector3(0.34, 0.18, 0.08), Vector3(-0.76, 0.95, -2.31), headlight_mat)
	add_box(root, Vector3(0.34, 0.18, 0.08), Vector3(0.76, 0.95, -2.31), headlight_mat)
	add_box(root, Vector3(0.28, 0.22, 0.08), Vector3(-0.82, 0.95, 2.31), taillight_mat)
	add_box(root, Vector3(0.28, 0.22, 0.08), Vector3(0.82, 0.95, 2.31), taillight_mat)
	return root


static func build_ambulance() -> Node3D:
	var root := Node3D.new()
	var white_mat := make_cel_material(Color(0.85, 0.86, 0.88), 0.65, Color.BLACK, 0.0, 0.028)
	var red_mat := make_cel_material(Color(0.82, 0.16, 0.16), 0.48, Color(0.92, 0.12, 0.1), 0.75, 0.018)
	var blue_mat := make_cel_material(Color(0.18, 0.52, 1.0), 0.2, Color(0.16, 0.5, 1.0), 2.8, 0.0)
	var yellow_mat := make_cel_material(Color(0.95, 0.76, 0.18), 0.55, Color(0.9, 0.68, 0.12), 0.35, 0.0)
	var trim_mat := make_cel_material(Color(0.16, 0.17, 0.2), 0.65, Color.BLACK, 0.0, 0.02)
	var rim_mat := make_cel_material(Color(0.62, 0.65, 0.68), 0.35, Color.BLACK, 0.0, 0.012, Color(0.8, 0.85, 0.92), 0.3, 0.75)
	var glass_mat := make_cel_material(Color(0.14, 0.2, 0.28), 0.18, Color.BLACK, 0.0, 0.014)
	var tire_mat := make_cel_material(Color(0.1, 0.1, 0.12), 0.9, Color.BLACK, 0.0, 0.02)

	# Patient box + side/rear red stripes + hazard trim
	add_box(root, Vector3(2.34, 1.92, 3.24), Vector3(0.0, 1.48, 0.9), white_mat, Vector3.ZERO, true)
	add_box(root, Vector3(2.38, 0.26, 3.28), Vector3(0.0, 1.15, 0.9), red_mat)
	add_box(root, Vector3(2.38, 0.12, 3.28), Vector3(0.0, 0.96, 0.9), yellow_mat)
	add_box(root, Vector3(2.42, 0.14, 3.3), Vector3(0.0, 2.46, 0.9), trim_mat)

	# Medical red cross on both sides, roof & rear doors
	for sx: float in [-1.185, 1.185]:
		add_box(root, Vector3(0.04, 0.76, 0.24), Vector3(sx, 1.72, 0.92), red_mat)
		add_box(root, Vector3(0.04, 0.24, 0.76), Vector3(sx, 1.72, 0.92), red_mat)
	add_box(root, Vector3(0.9, 0.04, 0.3), Vector3(0.0, 2.48, 0.92), red_mat)
	add_box(root, Vector3(0.3, 0.04, 0.9), Vector3(0.0, 2.48, 0.92), red_mat)

	# Rear double doors (slightly recessed seam + windows + handles + rear bumper)
	add_box(root, Vector3(0.05, 1.78, 0.06), Vector3(0.0, 1.46, 2.53), trim_mat)
	add_box(root, Vector3(0.68, 0.48, 0.06), Vector3(-0.52, 1.88, 2.53), glass_mat)
	add_box(root, Vector3(0.68, 0.48, 0.06), Vector3(0.52, 1.88, 2.53), glass_mat)
	add_box(root, Vector3(0.08, 0.24, 0.09), Vector3(-0.14, 1.24, 2.56), rim_mat)
	add_box(root, Vector3(0.08, 0.24, 0.09), Vector3(0.14, 1.24, 2.56), rim_mat)
	add_box(root, Vector3(0.18, 0.56, 0.06), Vector3(-0.52, 1.15, 2.54), red_mat)
	add_box(root, Vector3(0.56, 0.18, 0.06), Vector3(-0.52, 1.15, 2.54), red_mat)
	add_box(root, Vector3(2.38, 0.24, 0.26), Vector3(0.0, 0.54, 2.58), trim_mat)

	# Cab + windshield + grille + bumper + mirrors
	add_box(root, Vector3(2.12, 1.28, 1.82), Vector3(0.0, 1.15, -1.55), white_mat, Vector3.ZERO, true)
	add_box(root, Vector3(1.9, 0.54, 0.1), Vector3(0.0, 1.5, -2.42), glass_mat)
	add_box(root, Vector3(1.4, 0.38, 0.08), Vector3(0.0, 0.9, -2.47), trim_mat)
	add_box(root, Vector3(2.24, 0.24, 0.26), Vector3(0.0, 0.56, -2.48), trim_mat)
	add_box(root, Vector3(0.18, 0.28, 0.1), Vector3(-1.18, 1.44, -2.05), trim_mat)
	add_box(root, Vector3(0.18, 0.28, 0.1), Vector3(1.18, 1.44, -2.05), trim_mat)
	var head_mat := make_cel_material(Color(1.0, 0.94, 0.72), 0.1, Color(1.0, 0.88, 0.5), 1.8, 0.0)
	add_box(root, Vector3(0.32, 0.18, 0.08), Vector3(-0.82, 0.92, -2.47), head_mat)
	add_box(root, Vector3(0.32, 0.18, 0.08), Vector3(0.82, 0.92, -2.47), head_mat)

	# Wheels + rims
	for wx: float in [-1.14, 1.14]:
		for wz: float in [-1.5, 1.55]:
			add_cyl(root, 0.45, 0.45, 0.34, Vector3(wx, 0.45, wz), tire_mat, 10, Vector3(0.0, 0.0, PI * 0.5))
			add_cyl(root, 0.22, 0.22, 0.36, Vector3(wx, 0.45, wz), rim_mat, 8, Vector3(0.0, 0.0, PI * 0.5))

	# Flashing red/blue roof lightbar + EmergencyBeacon light
	var bar_red := make_cel_material(Color(1.0, 0.2, 0.12), 0.1, Color(1.0, 0.15, 0.1), 4.0, 0.0)
	add_box(root, Vector3(1.48, 0.14, 0.36), Vector3(0.0, 2.54, -0.35), trim_mat)
	add_box(root, Vector3(0.56, 0.2, 0.32), Vector3(-0.42, 2.6, -0.35), bar_red)
	add_box(root, Vector3(0.56, 0.2, 0.32), Vector3(0.42, 2.6, -0.35), blue_mat)
	add_box(root, Vector3(0.24, 0.18, 0.3), Vector3(0.0, 2.59, -0.35), yellow_mat)

	var beacon := OmniLight3D.new()
	beacon.name = "EmergencyBeacon"
	beacon.light_color = Color(1.0, 0.18, 0.12)
	beacon.light_energy = 4.6
	beacon.omni_range = 15.0
	beacon.position = Vector3(0.0, 2.85, -0.35)
	root.add_child(beacon)
	return root


# ---------------------------------------------------------------------------
# Street Furniture & Environmental Props (Helpers for @world)
# ---------------------------------------------------------------------------

static func build_streetlamp() -> Node3D:
	var root := Node3D.new()
	var base := make_cel_material(Color(0.36, 0.37, 0.39), 0.88, Color.BLACK, 0.0, 0.022)
	var pole := make_cel_material(Color(0.18, 0.2, 0.24), 0.62, Color.BLACK, 0.0, 0.02)
	var bulb := make_cel_material(Color(1.0, 0.85, 0.55), 0.1, Color(1.0, 0.82, 0.45), 3.6, 0.0)
	add_cyl(root, 0.22, 0.28, 0.55, Vector3(0.0, 0.28, 0.0), base, 8)
	add_cyl(root, 0.09, 0.14, 6.0, Vector3(0.0, 3.25, 0.0), pole, 8)
	add_box(root, Vector3(0.12, 0.12, 1.75), Vector3(0.0, 6.16, -0.78), pole)
	# Diagonal gusset brace
	add_box(root, Vector3(0.07, 0.07, 0.85), Vector3(0.0, 5.88, -0.36), pole, Vector3(-0.62, 0.0, 0.0))
	# Cobrahead housing
	add_box(root, Vector3(0.56, 0.18, 0.42), Vector3(0.0, 6.12, -1.55), pole)
	add_box(root, Vector3(0.46, 0.09, 0.3), Vector3(0.0, 6.02, -1.55), bulb)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.82, 0.52)
	light.light_energy = 2.6
	light.omni_range = 14.0
	light.position = Vector3(0.0, 5.7, -1.55)
	light.add_to_group("streetlamps")
	root.add_child(light)
	return root


static func build_barricade(width: float = 3.2, with_warning_stripe: bool = true) -> Node3D:
	var root := Node3D.new()
	var wood := make_cel_material(Color(0.48, 0.34, 0.21), 0.9, Color.BLACK, 0.0, 0.022)
	var dark_wood := make_cel_material(Color(0.32, 0.23, 0.15), 0.92, Color.BLACK, 0.0, 0.02)
	var orange := make_cel_material(Color(0.92, 0.42, 0.14), 0.68, Color.BLACK, 0.0, 0.015)

	# A-frame sawhorse legs
	var post_x: float = width * 0.38
	for sx: float in [-post_x, post_x]:
		add_box(root, Vector3(0.14, 1.28, 0.14), Vector3(sx, 0.6, -0.22), dark_wood, Vector3(0.28, 0.0, 0.0))
		add_box(root, Vector3(0.14, 1.28, 0.14), Vector3(sx, 0.6, 0.22), dark_wood, Vector3(-0.28, 0.0, 0.0))
	# Crossboards
	add_box(root, Vector3(width, 0.28, 0.1), Vector3(0.0, 0.92, 0.0), orange if with_warning_stripe else wood, Vector3.ZERO, true)
	add_box(root, Vector3(width * 0.96, 0.24, 0.1), Vector3(0.0, 0.46, 0.0), wood, Vector3(0.0, 0.0, 0.03))
	if with_warning_stripe:
		var white := make_cel_material(Color(0.88, 0.88, 0.84), 0.72, Color.BLACK, 0.0, 0.0)
		for i: int in range(-1, 2):
			add_box(root, Vector3(0.32, 0.29, 0.12), Vector3(float(i) * (width * 0.28), 0.92, 0.0), white, Vector3(0.0, 0.0, -0.35))
	return root


static func build_jersey_barrier(length: float = 3.2, weathered: bool = true) -> Node3D:
	var root := Node3D.new()
	var conc_col: Color = Color(0.5, 0.49, 0.46) if weathered else Color(0.58, 0.57, 0.55)
	var conc := make_cel_material(conc_col, 0.92, Color.BLACK, 0.0, 0.025)
	var stripe := make_cel_material(Color(0.88, 0.68, 0.16), 0.72, Color.BLACK, 0.0, 0.0)
	# Flared concrete base + tapered upper wall
	add_box(root, Vector3(length, 0.36, 0.78), Vector3(0.0, 0.18, 0.0), conc, Vector3.ZERO, true)
	add_box(root, Vector3(length, 0.68, 0.42), Vector3(0.0, 0.68, 0.0), conc, Vector3.ZERO, true)
	add_box(root, Vector3(length * 0.98, 0.12, 0.44), Vector3(0.0, 0.92, 0.0), stripe)
	return root


static func build_dumpster(color: Color = Color(0.18, 0.34, 0.24)) -> Node3D:
	var root := Node3D.new()
	var body := make_cel_material(color, 0.78, Color.BLACK, 0.0, 0.024)
	var lid := make_cel_material(Color(0.12, 0.13, 0.15), 0.85, Color.BLACK, 0.0, 0.018)
	var metal := make_cel_material(Color(0.32, 0.34, 0.36), 0.55, Color.BLACK, 0.0, 0.014, Color(0.6, 0.65, 0.75), 0.2, 0.6)
	add_box(root, Vector3(2.4, 1.38, 1.5), Vector3(0.0, 0.76, 0.0), body, Vector3.ZERO, true)
	# Flared rim & angled side lift sleeves
	add_box(root, Vector3(2.5, 0.12, 1.58), Vector3(0.0, 1.44, 0.0), metal)
	add_box(root, Vector3(0.14, 0.16, 1.1), Vector3(-1.26, 0.98, 0.0), metal)
	add_box(root, Vector3(0.14, 0.16, 1.1), Vector3(1.26, 0.98, 0.0), metal)
	# Split plastic lids (one slightly propped open!)
	add_box(root, Vector3(1.16, 0.1, 1.54), Vector3(-0.6, 1.52, 0.0), lid)
	add_box(root, Vector3(1.16, 0.1, 1.54), Vector3(0.6, 1.62, -0.14), lid, Vector3(-0.34, 0.0, 0.0))
	# Caster blocks
	for cx: float in [-0.95, 0.95]:
		for cz: float in [-0.55, 0.55]:
			add_box(root, Vector3(0.16, 0.14, 0.16), Vector3(cx, 0.07, cz), lid)
	return root


static func build_dead_tree(seed_val: int = 0) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 7919 + 1337
	var root := Node3D.new()
	var bark := make_cel_material(Color(0.26, 0.2, 0.16), 0.95, Color.BLACK, 0.0, 0.022)
	var moss := make_cel_material(Color(0.28, 0.34, 0.22), 0.92, Color.BLACK, 0.0, 0.02)

	var h: float = rng.randf_range(4.2, 6.2)
	var lean_x: float = rng.randf_range(-0.1, 0.1)
	var lean_z: float = rng.randf_range(-0.1, 0.1)
	add_cyl(root, 0.18, 0.36, h, Vector3(0.0, h * 0.5, 0.0), bark, 6, Vector3(lean_x, 0.0, lean_z))

	# Twisted bare branches
	var branch_count: int = rng.randi_range(3, 5)
	for i: int in range(branch_count):
		var angle: float = (TAU / float(branch_count)) * float(i) + rng.randf_range(-0.35, 0.35)
		var by: float = h * rng.randf_range(0.54, 0.88)
		var blen: float = rng.randf_range(1.4, 2.5)
		var tilt: float = rng.randf_range(0.68, 1.05)
		var b_off := Vector3(sin(angle) * blen * 0.38, by + cos(tilt) * blen * 0.38, cos(angle) * blen * 0.38)
		add_cyl(root, 0.04, 0.11, blen, b_off, bark, 5, Vector3(tilt * cos(angle), 0.0, -tilt * sin(angle)))

	# Occasional sparse overgrown leaf cluster for post-apocalyptic flavor
	if rng.randf() < 0.45:
		add_box(root, Vector3(1.5, 0.95, 1.3), Vector3(rng.randf_range(-0.6, 0.6), h + 0.25, rng.randf_range(-0.6, 0.6)), moss, Vector3(0.12, rng.randf() * PI, 0.08))
	return root


static func build_rubble_pile(scale_val: float = 1.0) -> Node3D:
	var root := Node3D.new()
	var conc := make_cel_material(Color(0.46, 0.45, 0.42), 0.94, Color.BLACK, 0.0, 0.022)
	var dark_conc := make_cel_material(Color(0.32, 0.31, 0.3), 0.95, Color.BLACK, 0.0, 0.02)
	var rebar := make_cel_material(Color(0.52, 0.28, 0.18), 0.72, Color.BLACK, 0.0, 0.01)

	add_box(root, Vector3(1.8, 0.55, 1.4), Vector3(0.0, 0.24, 0.0), conc, Vector3(0.12, 0.4, -0.08))
	add_box(root, Vector3(1.1, 0.45, 0.95), Vector3(0.65, 0.32, 0.35), dark_conc, Vector3(-0.22, 1.1, 0.16))
	add_box(root, Vector3(0.9, 0.38, 0.8), Vector3(-0.55, 0.19, -0.45), dark_conc, Vector3(0.15, 0.6, 0.24))
	add_box(root, Vector3(0.75, 0.32, 0.65), Vector3(0.15, 0.58, -0.1), conc, Vector3(-0.18, 0.2, 0.2))
	# Exposed rusty rebar rods poking out
	add_cyl(root, 0.025, 0.025, 1.35, Vector3(0.4, 0.75, 0.05), rebar, 5, Vector3(0.45, 0.0, -0.68))
	add_cyl(root, 0.025, 0.025, 1.05, Vector3(-0.28, 0.62, 0.22), rebar, 5, Vector3(-0.5, 0.0, 0.55))
	root.scale = Vector3.ONE * scale_val
	return root


static func build_water_tower() -> Node3D:
	var root := Node3D.new()
	var steel := make_cel_material(Color(0.26, 0.28, 0.3), 0.7, Color.BLACK, 0.0, 0.022)
	var tank := make_cel_material(Color(0.48, 0.38, 0.31), 0.84, Color.BLACK, 0.0, 0.026)
	var roof := make_cel_material(Color(0.32, 0.3, 0.28), 0.8, Color.BLACK, 0.0, 0.022)
	# 4 steel legs + cross braces
	for lx: float in [-1.05, 1.05]:
		for lz: float in [-1.05, 1.05]:
			add_box(root, Vector3(0.2, 3.6, 0.2), Vector3(lx, 1.8, lz), steel)
	add_box(root, Vector3(2.3, 0.14, 0.14), Vector3(0.0, 1.6, 1.05), steel)
	add_box(root, Vector3(2.3, 0.14, 0.14), Vector3(0.0, 1.6, -1.05), steel)
	add_box(root, Vector3(0.14, 0.14, 2.3), Vector3(1.05, 1.6, 0.0), steel)
	add_box(root, Vector3(0.14, 0.14, 2.3), Vector3(-1.05, 1.6, 0.0), steel)
	# Deck & wooden barrel tank + conical roof + iron hoop bands
	add_box(root, Vector3(3.0, 0.22, 3.0), Vector3(0.0, 3.65, 0.0), steel)
	add_cyl(root, 1.4, 1.48, 2.9, Vector3(0.0, 5.2, 0.0), tank, 10)
	add_cyl(root, 1.48, 1.48, 0.12, Vector3(0.0, 4.4, 0.0), steel, 10)
	add_cyl(root, 1.46, 1.46, 0.12, Vector3(0.0, 5.2, 0.0), steel, 10)
	add_cyl(root, 1.44, 1.44, 0.12, Vector3(0.0, 6.0, 0.0), steel, 10)
	add_cyl(root, 0.18, 1.72, 1.25, Vector3(0.0, 7.25, 0.0), roof, 10)
	return root


static func build_billboard(variant: int = 0) -> Node3D:
	var root := Node3D.new()
	var steel := make_cel_material(Color(0.22, 0.24, 0.27), 0.65, Color.BLACK, 0.0, 0.025)
	var board_palettes: Array[Color] = [
		Color(0.82, 0.36, 0.2),
		Color(0.22, 0.44, 0.56),
		Color(0.76, 0.62, 0.22),
	]
	var face_col: Color = board_palettes[absi(variant) % board_palettes.size()]
	var face := make_cel_material(face_col, 0.82, Color.BLACK, 0.0, 0.024)
	var accent := make_cel_material(Color(0.92, 0.9, 0.84), 0.78, Color.BLACK, 0.0, 0.01)
	var lamp := make_cel_material(Color(1.0, 0.86, 0.55), 0.1, Color(1.0, 0.82, 0.45), 2.4, 0.0)

	# Support legs + catwalk
	add_cyl(root, 0.22, 0.26, 6.2, Vector3(-2.4, 3.1, 0.0), steel, 6)
	add_cyl(root, 0.22, 0.26, 6.2, Vector3(2.4, 3.1, 0.0), steel, 6)
	add_box(root, Vector3(8.0, 0.2, 1.1), Vector3(0.0, 5.15, 0.55), steel)
	# Frame & faded stylized graphic slabs
	add_box(root, Vector3(8.4, 3.6, 0.32), Vector3(0.0, 7.05, 0.0), steel)
	add_box(root, Vector3(7.9, 3.1, 0.38), Vector3(0.0, 7.05, 0.04), face)
	add_box(root, Vector3(5.0, 0.72, 0.42), Vector3(-0.8, 7.45, 0.06), accent)
	add_box(root, Vector3(3.4, 0.38, 0.42), Vector3(-1.6, 6.55, 0.06), accent)
	# Small overhead light fixtures
	for lx: float in [-2.6, 0.0, 2.6]:
		add_box(root, Vector3(0.28, 0.14, 0.55), Vector3(lx, 5.2, 0.92), lamp)
	return root


static func build_ac_unit() -> Node3D:
	var root := Node3D.new()
	var body := make_cel_material(Color(0.58, 0.6, 0.62), 0.76, Color.BLACK, 0.0, 0.02)
	var vent := make_cel_material(Color(0.16, 0.18, 0.2), 0.85, Color.BLACK, 0.0, 0.01)
	add_box(root, Vector3(1.5, 0.92, 1.2), Vector3(0.0, 0.46, 0.0), body)
	add_cyl(root, 0.42, 0.42, 0.08, Vector3(-0.22, 0.94, 0.0), vent, 8)
	add_box(root, Vector3(0.42, 0.58, 0.08), Vector3(0.48, 0.46, -0.61), vent)
	return root


static func build_traffic_cone() -> Node3D:
	var root := Node3D.new()
	var orange := make_cel_material(Color(0.96, 0.4, 0.12), 0.62, Color.BLACK, 0.0, 0.015)
	var white := make_cel_material(Color(0.92, 0.92, 0.92), 0.45, Color(0.85, 0.85, 0.85), 0.25, 0.0)
	var base := make_cel_material(Color(0.12, 0.12, 0.14), 0.9, Color.BLACK, 0.0, 0.015)
	add_box(root, Vector3(0.48, 0.06, 0.48), Vector3(0.0, 0.03, 0.0), base)
	add_cyl(root, 0.05, 0.18, 0.62, Vector3(0.0, 0.36, 0.0), orange, 8)
	add_cyl(root, 0.115, 0.138, 0.11, Vector3(0.0, 0.4, 0.0), white, 8)
	return root


static func build_shop_awning(width: float = 5.0, color: Color = Color(0.72, 0.22, 0.18)) -> Node3D:
	var root := Node3D.new()
	var main_mat := make_cel_material(color, 0.82, Color.BLACK, 0.0, 0.02)
	var stripe_mat := make_cel_material(Color(0.9, 0.86, 0.78), 0.85, Color.BLACK, 0.0, 0.012)
	add_box(root, Vector3(width, 0.16, 1.55), Vector3(0.0, 0.0, 0.75), main_mat, Vector3(0.32, 0.0, 0.0))
	var stripe_count: int = maxi(2, int(width / 1.1))
	for i: int in range(stripe_count):
		if i % 2 == 0:
			var sx: float = -width * 0.5 + (float(i) + 0.5) * (width / float(stripe_count))
			add_box(root, Vector3(width / float(stripe_count) * 0.85, 0.18, 1.56), Vector3(sx, 0.0, 0.75), stripe_mat, Vector3(0.32, 0.0, 0.0))
	return root


static func build_oil_drum(color: Color = Color(0.68, 0.22, 0.18), tipped: bool = false) -> Node3D:
	var root := Node3D.new()
	var drum_mat := make_cel_material(color, 0.62, Color.BLACK, 0.0, 0.02, Color(0.55, 0.5, 0.45), 0.2, 0.35)
	var rib_mat := make_cel_material(color.darkened(0.28), 0.68, Color.BLACK, 0.0, 0.012, Color.BLACK, 0.0, 0.4)
	var pivot := Node3D.new()
	root.add_child(pivot)
	add_cyl(pivot, 0.36, 0.36, 1.08, Vector3(0.0, 0.54, 0.0), drum_mat, 10)
	add_cyl(pivot, 0.385, 0.385, 0.07, Vector3(0.0, 0.28, 0.0), rib_mat, 10)
	add_cyl(pivot, 0.385, 0.385, 0.07, Vector3(0.0, 0.8, 0.0), rib_mat, 10)
	if tipped:
		pivot.position = Vector3(0.0, 0.36, 0.0)
		pivot.rotation = Vector3(PI * 0.5, 0.4, 0.0)
	return root


# ---------------------------------------------------------------------------
# Buildings & Landmarks
# ---------------------------------------------------------------------------

static func build_gas_station() -> Node3D:
	var root := Node3D.new()
	var wall := make_cel_material(Color(0.64, 0.6, 0.53), 0.88, Color.BLACK, 0.0, 0.03)
	var trim := make_cel_material(Color(0.78, 0.32, 0.18), 0.72, Color.BLACK, 0.0, 0.025)
	var wood := make_cel_material(Color(0.48, 0.34, 0.21), 0.9, Color.BLACK, 0.0, 0.022)
	var metal := make_cel_material(Color(0.26, 0.28, 0.32), 0.62, Color.BLACK, 0.0, 0.022)
	var glass := make_cel_material(Color(0.18, 0.26, 0.32), 0.2, Color(0.95, 0.72, 0.34), 0.35, 0.015)
	var neon := make_cel_material(Color(1.0, 0.46, 0.2), 0.1, Color(1.0, 0.42, 0.18), 3.8, 0.0)
	var screen_glow := make_cel_material(Color(0.32, 0.92, 0.55), 0.1, Color(0.25, 0.9, 0.48), 2.2, 0.0)
	var bollard := make_cel_material(Color(0.92, 0.7, 0.16), 0.65, Color.BLACK, 0.0, 0.016)
	var curb := make_cel_material(Color(0.46, 0.46, 0.48), 0.9, Color.BLACK, 0.0, 0.02)

	# Main shop building + cornice trim + storefront windows + recessed door frame
	add_box(root, Vector3(11.0, 4.2, 7.5), Vector3(-6.0, 2.1, -7.5), wall, Vector3.ZERO, true)
	add_box(root, Vector3(11.4, 0.6, 7.9), Vector3(-6.0, 4.35, -7.5), trim)
	add_box(root, Vector3(3.6, 1.8, 0.14), Vector3(-8.4, 2.1, -3.72), glass)
	add_box(root, Vector3(2.2, 2.6, 0.16), Vector3(-4.2, 1.3, -3.72), metal)
	# Striped storefront awning
	var awning := build_shop_awning(9.6, Color(0.76, 0.28, 0.16))
	awning.position = Vector3(-6.0, 3.45, -3.7)
	root.add_child(awning)
	# Rooftop AC unit & vent pipe
	var ac := build_ac_unit()
	ac.position = Vector3(-8.4, 4.65, -7.8)
	root.add_child(ac)
	add_cyl(root, 0.24, 0.24, 1.1, Vector3(-3.2, 5.1, -8.5), metal, 8)

	# Canopy w/ fascia trim + underside soffit lamp slabs
	add_box(root, Vector3(12.6, 0.56, 8.4), Vector3(-6.0, 4.4, 1.2), metal, Vector3.ZERO, true)
	add_box(root, Vector3(12.8, 0.34, 8.6), Vector3(-6.0, 4.72, 1.2), trim)
	for lx: float in [-8.4, -3.6]:
		add_box(root, Vector3(2.2, 0.08, 0.7), Vector3(lx, 4.1, 1.2), make_cel_material(Color(1.0, 0.88, 0.62), 0.1, Color(1.0, 0.82, 0.45), 2.8, 0.0))
	for px: float in [-10.8, -1.2]:
		for pz: float in [-1.8, 4.2]:
			add_box(root, Vector3(0.46, 4.4, 0.46), Vector3(px, 2.2, pz), metal, Vector3.ZERO, true)
			add_cyl(root, 0.12, 0.12, 0.9, Vector3(px + (0.65 if px < -6.0 else -0.65), 0.45, pz + (0.65 if pz < 1.2 else -0.65)), bollard, 6)

	# Fuel island curb & detailed pumps (display glow, canopy cap, hose stub)
	add_box(root, Vector3(7.4, 0.18, 2.1), Vector3(-6.0, 0.09, 1.2), curb)
	for fx: float in [-8.0, -4.0]:
		add_box(root, Vector3(0.95, 1.75, 0.64), Vector3(fx, 0.96, 1.2), trim, Vector3.ZERO, true)
		add_box(root, Vector3(1.05, 0.16, 0.72), Vector3(fx, 1.88, 1.2), metal)
		add_box(root, Vector3(0.62, 0.36, 0.68), Vector3(fx, 1.38, 1.2), screen_glow)
		add_box(root, Vector3(0.14, 0.65, 0.14), Vector3(fx + 0.56, 1.02, 1.2), metal)

	# Barricades (iconic concept art look)
	for i: int in range(4):
		add_box(root, Vector3(2.8, 0.22, 0.14), Vector3(-1.4, 0.5 + float(i) * 0.42, -3.55), wood, Vector3(0.0, 0.0, 0.08 * (float(i) - 1.5)), true)

	# Glowing "GAS" canopy sign + tall roadside pylon sign moved cleanly to far-left edge
	add_box(root, Vector3(3.6, 1.4, 0.35), Vector3(-6.0, 5.68, 4.9), metal)
	add_box(root, Vector3(3.15, 1.04, 0.42), Vector3(-6.0, 5.68, 4.92), make_cel_material(Color(0.88, 0.28, 0.14), 0.2, Color(0.95, 0.36, 0.14), 1.05, 0.0))
	add_cyl(root, 0.2, 0.24, 7.6, Vector3(-13.2, 3.8, 4.8), metal, 8)
	add_box(root, Vector3(2.8, 1.9, 0.38), Vector3(-13.2, 6.8, 4.8), metal)
	add_box(root, Vector3(2.4, 1.5, 0.44), Vector3(-13.2, 6.8, 4.8), make_cel_material(Color(0.92, 0.32, 0.16), 0.2, Color(0.96, 0.4, 0.16), 1.0, 0.0))

	# Safehouse storytelling debris (oil drums + crate)
	var drum1 := build_oil_drum(Color(0.68, 0.22, 0.18), false)
	drum1.position = Vector3(-10.8, 0.0, -3.1)
	root.add_child(drum1)
	var drum2 := build_oil_drum(Color(0.24, 0.42, 0.56), true)
	drum2.position = Vector3(-9.7, 0.0, -2.5)
	root.add_child(drum2)
	add_box(root, Vector3(1.1, 0.85, 1.1), Vector3(-10.8, 0.42, -1.7), wood, Vector3(0.0, 0.28, 0.0), true)

	# Warm safehouse beacon light
	var safe_light := OmniLight3D.new()
	safe_light.light_color = Color(1.0, 0.72, 0.36)
	safe_light.light_energy = 4.2
	safe_light.omni_range = 22.0
	safe_light.position = Vector3(-6.0, 4.0, 1.2)
	root.add_child(safe_light)
	return root


static func build_landmark_building(kind: String) -> Node3D:
	var root := Node3D.new()
	match kind:
		"hospital":
			var wall := make_cel_material(Color(0.76, 0.78, 0.8), 0.84, Color.BLACK, 0.0, 0.035)
			var accent := make_cel_material(Color(0.54, 0.58, 0.62), 0.8, Color.BLACK, 0.0, 0.025)
			var glass := make_cel_material(Color(0.18, 0.26, 0.34), 0.2, Color(0.95, 0.82, 0.48), 0.4, 0.01)
			var red := make_cel_material(Color(0.88, 0.18, 0.18), 0.32, Color(0.94, 0.15, 0.15), 2.4, 0.0)
			# Multi-tier hospital block + parapet trim
			add_box(root, Vector3(18.0, 14.0, 14.0), Vector3(0.0, 7.0, 0.0), wall, Vector3.ZERO, true)
			add_box(root, Vector3(18.6, 0.7, 14.6), Vector3(0.0, 14.1, 0.0), accent)
			# Window bands
			for floor_i: int in range(3):
				var wy: float = 4.5 + float(floor_i) * 3.2
				add_box(root, Vector3(14.8, 1.2, 0.16), Vector3(0.0, wy, 7.05), glass)
				add_box(root, Vector3(14.8, 1.2, 0.16), Vector3(0.0, wy, -7.05), glass)
			# Emergency entrance portico + red triage awning
			add_box(root, Vector3(10.0, 4.2, 5.2), Vector3(0.0, 2.1, 9.2), wall, Vector3.ZERO, true)
			var h_awn := build_shop_awning(8.4, Color(0.82, 0.2, 0.18))
			h_awn.position = Vector3(0.0, 3.85, 11.7)
			root.add_child(h_awn)
			for px: float in [-3.8, 3.8]:
				add_box(root, Vector3(0.45, 3.8, 0.45), Vector3(px, 1.9, 13.0), accent, Vector3.ZERO, true)
			# Glowing red cross sign
			add_box(root, Vector3(1.15, 3.8, 0.32), Vector3(0.0, 11.2, 7.18), red)
			add_box(root, Vector3(3.8, 1.15, 0.32), Vector3(0.0, 11.2, 7.18), red)
			# Rooftop AC units & water tower
			var ac1 := build_ac_unit()
			ac1.position = Vector3(-5.2, 14.45, -2.5)
			root.add_child(ac1)
			var ac2 := build_ac_unit()
			ac2.position = Vector3(-2.8, 14.45, -2.5)
			root.add_child(ac2)
			var wt := build_water_tower()
			wt.scale = Vector3.ONE * 0.72
			wt.position = Vector3(5.6, 14.45, -3.2)
			root.add_child(wt)

		"police":
			var wall := make_cel_material(Color(0.35, 0.4, 0.48), 0.84, Color.BLACK, 0.0, 0.035)
			var dark := make_cel_material(Color(0.2, 0.24, 0.3), 0.78, Color.BLACK, 0.0, 0.025)
			var blue := make_cel_material(Color(0.2, 0.56, 1.0), 0.18, Color(0.18, 0.55, 1.0), 2.8, 0.0)
			var red := make_cel_material(Color(1.0, 0.22, 0.18), 0.18, Color(1.0, 0.2, 0.14), 2.6, 0.0)
			var glass := make_cel_material(Color(0.15, 0.22, 0.3), 0.22, Color(0.45, 0.65, 0.92), 0.4, 0.01)
			add_box(root, Vector3(16.0, 10.0, 13.0), Vector3(0.0, 5.0, 0.0), wall, Vector3.ZERO, true)
			add_box(root, Vector3(16.6, 0.7, 13.6), Vector3(0.0, 10.2, 0.0), blue)
			# Armored entrance portico + bollards
			add_box(root, Vector3(7.4, 3.6, 3.2), Vector3(0.0, 1.8, 7.8), dark, Vector3.ZERO, true)
			add_box(root, Vector3(7.8, 0.35, 3.6), Vector3(0.0, 3.7, 7.8), blue)
			for bx: float in [-3.2, -1.6, 1.6, 3.2]:
				add_cyl(root, 0.16, 0.16, 1.0, Vector3(bx, 0.5, 10.2), dark, 6)
			# Recessed window strips
			add_box(root, Vector3(12.2, 1.15, 0.16), Vector3(0.0, 6.8, 6.56), glass)
			add_box(root, Vector3(12.2, 1.15, 0.16), Vector3(0.0, 6.8, -6.56), glass)
			# Rooftop AC + subtle red/blue precinct beacons
			var ac := build_ac_unit()
			ac.position = Vector3(-4.2, 10.55, -2.0)
			root.add_child(ac)
			add_box(root, Vector3(1.1, 0.5, 0.5), Vector3(-2.4, 10.8, 5.8), red)
			add_box(root, Vector3(1.1, 0.5, 0.5), Vector3(2.4, 10.8, 5.8), blue)

		"overpass":
			var conc := make_cel_material(Color(0.45, 0.44, 0.42), 0.9, Color.BLACK, 0.0, 0.035)
			var rail := make_cel_material(Color(0.54, 0.52, 0.49), 0.88, Color.BLACK, 0.0, 0.022)
			var rebar := make_cel_material(Color(0.56, 0.28, 0.18), 0.72, Color.BLACK, 0.0, 0.01)
			# Broken highway deck segments with side railings
			add_box(root, Vector3(12.0, 1.4, 24.0), Vector3(0.0, 7.2, -16.0), conc, Vector3(0.08, 0.0, 0.0), true)
			add_box(root, Vector3(0.65, 1.1, 24.0), Vector3(-5.65, 8.2, -16.0), rail, Vector3(0.08, 0.0, 0.0))
			add_box(root, Vector3(0.65, 1.1, 24.0), Vector3(5.65, 8.2, -16.0), rail, Vector3(0.08, 0.0, 0.0))
			add_box(root, Vector3(12.0, 1.4, 22.0), Vector3(0.0, 7.0, 16.0), conc, Vector3(-0.1, 0.0, 0.0), true)
			add_box(root, Vector3(0.65, 1.1, 22.0), Vector3(-5.65, 8.0, 16.0), rail, Vector3(-0.1, 0.0, 0.0))
			add_box(root, Vector3(0.65, 1.1, 22.0), Vector3(5.65, 8.0, 16.0), rail, Vector3(-0.1, 0.0, 0.0))
			# Exposed rebar rods sticking out at snapped edges
			for rx: float in [-3.5, -1.2, 1.2, 3.5]:
				add_cyl(root, 0.05, 0.05, 1.8, Vector3(rx, 6.2, -4.1), rebar, 5, Vector3(PI * 0.45, 0.0, 0.0))
				add_cyl(root, 0.05, 0.05, 1.6, Vector3(rx, 5.9, 5.1), rebar, 5, Vector3(PI * 0.55, 0.0, 0.0))
			# Concrete pillars w/ flared caps
			for pz: float in [-22.0, -8.0, 8.0, 22.0]:
				add_box(root, Vector3(2.2, 7.2, 2.2), Vector3(-3.8, 3.6, pz), conc, Vector3.ZERO, true)
				add_box(root, Vector3(2.2, 7.2, 2.2), Vector3(3.8, 3.6, pz), conc, Vector3.ZERO, true)
				add_box(root, Vector3(10.6, 0.85, 2.5), Vector3(0.0, 6.5, pz), rail)
			# Fallen ramp + flanking rubble piles
			add_box(root, Vector3(10.0, 1.0, 12.0), Vector3(0.0, 3.0, 0.0), conc, Vector3(0.36, 0.0, 0.0), true)
			var rp1 := build_rubble_pile(1.4)
			rp1.position = Vector3(-4.6, 0.0, 0.5)
			root.add_child(rp1)
			var rp2 := build_rubble_pile(1.25)
			rp2.position = Vector3(4.8, 0.0, -1.2)
			root.add_child(rp2)

		"radio_tower":
			var steel := make_cel_material(Color(0.72, 0.28, 0.22), 0.62, Color.BLACK, 0.0, 0.024)
			var fence := make_cel_material(Color(0.28, 0.3, 0.34), 0.65, Color.BLACK, 0.0, 0.015)
			var base := make_cel_material(Color(0.38, 0.39, 0.42), 0.85, Color.BLACK, 0.0, 0.03)
			var beacon := make_cel_material(Color(1.0, 0.16, 0.12), 0.1, Color(1.0, 0.15, 0.1), 4.5, 0.0)
			# Equipment shack + door + AC unit
			add_box(root, Vector3(8.0, 4.0, 8.0), Vector3(0.0, 2.0, 0.0), base, Vector3.ZERO, true)
			add_box(root, Vector3(1.5, 2.5, 0.16), Vector3(0.0, 1.25, 4.05), fence)
			var ac := build_ac_unit()
			ac.position = Vector3(-2.6, 4.0, -2.2)
			root.add_child(ac)
			# Perimeter fence posts & top rails
			for fx: float in [-7.5, 7.5]:
				for fz: float in [-7.5, 7.5]:
					add_cyl(root, 0.12, 0.12, 2.8, Vector3(fx, 1.4, fz), fence, 6)
			add_box(root, Vector3(15.0, 0.12, 0.12), Vector3(0.0, 2.65, -7.5), fence)
			add_box(root, Vector3(0.12, 0.12, 15.0), Vector3(-7.5, 2.65, 0.0), fence)
			add_box(root, Vector3(0.12, 0.12, 15.0), Vector3(7.5, 2.65, 0.0), fence)
			# Lattice-style cross-braced steel mast
			add_cyl(root, 0.35, 1.85, 28.0, Vector3(0.0, 18.0, 0.0), steel, 4)
			for tier: int in range(4):
				var ty: float = 9.0 + float(tier) * 5.8
				var tw: float = 3.2 - float(tier) * 0.52
				add_box(root, Vector3(tw, 0.22, tw), Vector3(0.0, ty, 0.0), fence)
			# Dish antenna arms
			add_cyl(root, 0.9, 0.2, 0.45, Vector3(1.3, 22.0, 0.0), base, 10, Vector3(0.0, 0.0, -PI * 0.5))
			add_cyl(root, 0.75, 0.18, 0.4, Vector3(-1.1, 25.0, 0.0), base, 10, Vector3(0.0, 0.0, PI * 0.5))
			add_box(root, Vector3(1.2, 1.2, 1.2), Vector3(0.0, 32.5, 0.0), beacon)
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.18, 0.12)
			l.light_energy = 5.2
			l.omni_range = 30.0
			l.position = Vector3(0.0, 32.5, 0.0)
			root.add_child(l)

		"extraction":
			var pad := make_cel_material(Color(0.24, 0.26, 0.3), 0.88, Color.BLACK, 0.0, 0.02)
			var ring := make_cel_material(Color(0.22, 0.95, 0.48), 0.18, Color(0.2, 1.0, 0.45), 3.0, 0.0)
			var yellow := make_cel_material(Color(0.95, 0.78, 0.2), 0.65, Color.BLACK, 0.0, 0.0)
			var wood := make_cel_material(Color(0.46, 0.34, 0.22), 0.86, Color.BLACK, 0.0, 0.02)
			add_cyl(root, 10.2, 10.6, 0.38, Vector3(0.0, 0.19, 0.0), pad, 20)
			# Glowing emerald H + corner stanchion flares
			add_box(root, Vector3(1.15, 0.16, 5.6), Vector3(-1.85, 0.39, 0.0), ring)
			add_box(root, Vector3(1.15, 0.16, 5.6), Vector3(1.85, 0.39, 0.0), ring)
			add_box(root, Vector3(4.3, 0.16, 1.15), Vector3(0.0, 0.39, 0.0), ring)
			# Outer hazard ring markers
			for i: int in range(8):
				var a: float = (TAU / 8.0) * float(i)
				var pos := Vector3(cos(a) * 8.6, 0.4, sin(a) * 8.6)
				add_box(root, Vector3(1.4, 0.08, 0.45), pos, yellow, Vector3(0.0, -a, 0.0))
			for i: int in range(4):
				var a: float = (TAU / 4.0) * float(i) + PI * 0.25
				var spos := Vector3(cos(a) * 9.2, 0.0, sin(a) * 9.2)
				add_cyl(root, 0.14, 0.2, 1.25, spos + Vector3(0.0, 0.62, 0.0), pad, 6)
				add_box(root, Vector3(0.42, 0.32, 0.42), spos + Vector3(0.0, 1.32, 0.0), ring)
			# Supply crate stack off pad edge
			add_box(root, Vector3(1.4, 1.0, 1.4), Vector3(-9.4, 0.5, -5.2), wood, Vector3(0.0, 0.2, 0.0), true)
			add_box(root, Vector3(1.1, 0.85, 1.1), Vector3(-9.2, 1.42, -5.1), wood, Vector3(0.0, -0.3, 0.0))
			# Windsock mast
			add_cyl(root, 0.08, 0.12, 5.2, Vector3(9.6, 2.6, -5.2), pad, 6)
			add_cyl(root, 0.12, 0.36, 1.5, Vector3(10.35, 4.95, -5.2), ring, 6, Vector3(0.0, 0.0, -PI * 0.46))

			var beacon := OmniLight3D.new()
			beacon.light_color = Color(0.25, 1.0, 0.5)
			beacon.light_energy = 5.2
			beacon.omni_range = 26.0
			beacon.position = Vector3(0.0, 4.2, 0.0)
			root.add_child(beacon)
	return root
