class_name MeshFactory
extends RefCounted
## Procedural sculpted low-poly 3D mesh & material factory with comic ink outlines.
## Uses tapered limbs, capsules, spheres, and wedges for expressive stylized silhouettes.
## Models can be swapped cleanly with imported .glb packs later.

const CEL_SHADER := preload("res://shaders/cel_toon.gdshader")
const OUTLINE_SHADER := preload("res://shaders/ink_outline.gdshader")
const WET_ROAD_SHADER := preload("res://shaders/wet_road.gdshader")

static var _outline_mat_cache: Dictionary = {}
static var _flash_mat_cache: Dictionary = {}
static var _facade_mat_cache: Dictionary = {}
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
	for y: int in range(h):
		var vy: float = float(y) / float(h)
		var grime: float = 0.78 + vy * 0.22
		for x: int in range(w):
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
	for ry: int in range(rows):
		for cx: int in range(cols):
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

			for yy: int in range(wy0 - 2, wy1 + 2):
				for xx: int in range(wx0 - 2, wx1 + 2):
					if xx < wx0 or xx >= wx1 or yy < wy0 or yy >= wy1:
						var fc: Color = base_col.lightened(0.14) if yy >= wy1 else base_col.darkened(0.45)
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


# ---------------------------------------------------------------------------
# Sculpted Primitive Helpers (Box, Cylinder, Sphere, Capsule, Tapered Limb, Wedge, Torus)
# ---------------------------------------------------------------------------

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


static func add_sphere(
	parent: Node3D,
	radius: float,
	pos: Vector3,
	mat: Material,
	scale_v: Vector3 = Vector3.ONE,
	rings: int = 6,
	segs: int = 10
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.rings = rings
	sph.radial_segments = segs
	mi.mesh = sph
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	parent.add_child(mi)
	return mi


static func add_capsule(
	parent: Node3D,
	radius: float,
	height: float,
	pos: Vector3,
	mat: Material,
	segs: int = 10,
	rings: int = 4,
	rot: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = maxf(height, radius * 2.0 + 0.01)
	cap.radial_segments = segs
	cap.rings = rings
	mi.mesh = cap
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func add_tapered_limb(
	parent: Node3D,
	r_top: float,
	r_bot: float,
	length: float,
	pos: Vector3,
	mat: Material,
	segs: int = 8,
	rot: Vector3 = Vector3.ZERO,
	cap_top: bool = true,
	cap_bot: bool = true
) -> MeshInstance3D:
	var mi := add_cyl(parent, r_top, r_bot, length, pos, mat, segs, rot)
	if cap_top and r_top > 0.01:
		add_sphere(mi, r_top * 1.02, Vector3(0.0, length * 0.5, 0.0), mat, Vector3.ONE, 4, segs)
	if cap_bot and r_bot > 0.01:
		add_sphere(mi, r_bot * 1.02, Vector3(0.0, -length * 0.5, 0.0), mat, Vector3.ONE, 4, segs)
	return mi


static func add_wedge(
	parent: Node3D,
	size: Vector3,
	pos: Vector3,
	mat: Material,
	rot: Vector3 = Vector3.ZERO,
	left_to_right: float = 0.5
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = size
	prism.left_to_right = left_to_right
	mi.mesh = prism
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func add_torus(
	parent: Node3D,
	inner_r: float,
	outer_r: float,
	pos: Vector3,
	mat: Material,
	rings: int = 10,
	ring_segs: int = 6,
	rot: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = inner_r
	torus.outer_radius = outer_r
	torus.rings = rings
	torus.ring_segments = ring_segs
	mi.mesh = torus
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
# Weapons (sculpted 1st-person & 3rd-person silhouettes along -Z)
# ---------------------------------------------------------------------------

static func build_weapon_mesh(weapon_id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Weapon_%s" % weapon_id

	var dark_steel := make_cel_material(Color(0.14, 0.15, 0.19), 0.38, Color.BLACK, 0.0, 0.014, Color(0.55, 0.66, 0.84), 0.3, 0.7)
	var mid_steel := make_cel_material(Color(0.32, 0.36, 0.41), 0.32, Color.BLACK, 0.0, 0.013, Color(0.68, 0.76, 0.9), 0.36, 0.78)
	var chrome := make_cel_material(Color(0.7, 0.74, 0.79), 0.22, Color.BLACK, 0.0, 0.012, Color(0.88, 0.92, 1.0), 0.44, 0.92)
	var polymer := make_cel_material(Color(0.18, 0.19, 0.22), 0.7, Color.BLACK, 0.0, 0.014)
	var olive := make_cel_material(Color(0.28, 0.33, 0.24), 0.76, Color.BLACK, 0.0, 0.014)
	var wood := make_cel_material(Color(0.48, 0.29, 0.16), 0.72, Color.BLACK, 0.0, 0.014)
	var lens := make_cel_material(Color(0.22, 0.84, 1.0), 0.08, Color(0.18, 0.8, 1.0), 1.2, 0.0)
	var brass := make_cel_material(Color(0.84, 0.66, 0.24), 0.3, Color.BLACK, 0.0, 0.0, Color(1.0, 0.86, 0.52), 0.32, 0.82)

	match weapon_id:
		"smg":
			# Compact rounded receiver + perforated shroud + curved 2-segment mag + folded wire stock
			add_capsule(root, 0.044, 0.34, Vector3(0.0, 0.025, -0.09), dark_steel, 8, 3, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.072, 0.055, 0.26), Vector3(0.0, 0.052, -0.09), mid_steel)
			add_box(root, Vector3(0.048, 0.022, 0.24), Vector3(0.0, 0.088, -0.09), dark_steel)
			# Perforated barrel shroud & rounded muzzle tip
			add_cyl(root, 0.032, 0.032, 0.19, Vector3(0.0, 0.03, -0.32), dark_steel, 10, Vector3(PI * 0.5, 0.0, 0.0))
			add_torus(root, 0.022, 0.036, Vector3(0.0, 0.03, -0.38), mid_steel, 10, 5, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.017, 0.017, 0.13, Vector3(0.0, 0.03, -0.45), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Ringed iron sights
			add_torus(root, 0.012, 0.022, Vector3(0.0, 0.105, -0.24), polymer, 8, 5, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.038, 0.028, 0.036), Vector3(0.0, 0.104, 0.03), polymer)
			# Sculpted angled grip & trigger guard
			add_capsule(root, 0.028, 0.16, Vector3(0.0, -0.085, 0.02), polymer, 6, 2, Vector3(-0.26, 0.0, 0.0))
			add_torus(root, 0.016, 0.025, Vector3(0.0, -0.042, -0.048), mid_steel, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
			# Curved MP5-style magazine
			add_box(root, Vector3(0.042, 0.13, 0.064), Vector3(0.0, -0.065, -0.17), mid_steel, Vector3(0.14, 0.0, 0.0))
			add_box(root, Vector3(0.04, 0.125, 0.062), Vector3(0.0, -0.165, -0.205), dark_steel, Vector3(0.38, 0.0, 0.0))
			# Folded wire stock
			add_cyl(root, 0.009, 0.009, 0.28, Vector3(0.046, 0.036, 0.14), mid_steel, 6, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.009, 0.009, 0.28, Vector3(0.046, 0.0, 0.14), mid_steel, 6, Vector3(PI * 0.5, 0.0, 0.0))
			add_capsule(root, 0.02, 0.11, Vector3(0.046, 0.016, 0.28), polymer, 6, 2)

		"shotgun":
			# Classic pump-action: rounded receiver, twin cylindrical tubes, ribbed pump, angled stock & red shells
			add_capsule(root, 0.048, 0.3, Vector3(0.0, 0.025, -0.06), mid_steel, 8, 3, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.082, 0.095, 0.24), Vector3(0.0, 0.028, -0.06), mid_steel)
			# Heavy cylindrical barrel + magazine tube + clamp ring
			add_cyl(root, 0.028, 0.03, 0.64, Vector3(0.0, 0.056, -0.47), dark_steel, 10, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.023, 0.023, 0.5, Vector3(0.0, 0.0, -0.42), mid_steel, 10, Vector3(PI * 0.5, 0.0, 0.0))
			add_torus(root, 0.019, 0.032, Vector3(0.0, 0.026, -0.62), dark_steel, 8, 5, Vector3(PI * 0.5, 0.0, 0.0))
			# Ribbed rounded wooden pump forend
			add_capsule(root, 0.044, 0.24, Vector3(0.0, -0.002, -0.37), wood, 10, 3, Vector3(PI * 0.5, 0.0, 0.0))
			for i: int in range(3):
				add_torus(root, 0.035, 0.048, Vector3(0.0, -0.002, -0.31 - float(i) * 0.06), dark_steel, 10, 4, Vector3(PI * 0.5, 0.0, 0.0))
			# Side shell saddle w/ 4 rounded red 12ga shells & brass bases
			var shell_red := make_cel_material(Color(0.84, 0.18, 0.16), 0.45, Color.BLACK, 0.0, 0.008)
			add_box(root, Vector3(0.022, 0.058, 0.16), Vector3(-0.054, 0.024, -0.06), polymer)
			for i: int in range(4):
				var sz: float = -0.005 - float(i) * 0.036
				add_cyl(root, 0.011, 0.011, 0.048, Vector3(-0.062, 0.028, sz), shell_red, 8)
				add_cyl(root, 0.0115, 0.0115, 0.015, Vector3(-0.062, 0.0, sz), brass, 8)
			# Sculpted angled wood stock + curved recoil buttpad
			add_wedge(root, Vector3(0.064, 0.125, 0.36), Vector3(0.0, -0.055, 0.22), wood, Vector3(-0.18, 0.0, 0.0), 0.85)
			add_capsule(root, 0.036, 0.16, Vector3(0.0, -0.09, 0.39), polymer, 8, 2, Vector3(-0.08, 0.0, 0.0))
			add_sphere(root, 0.012, Vector3(0.0, 0.092, -0.77), brass, Vector3.ONE, 4, 6)

		"rifle":
			# Tactical assault rifle: chamfered receiver, rail, holo optic, vented handguard, curved mag
			add_box(root, Vector3(0.082, 0.11, 0.38), Vector3(0.0, 0.026, -0.1), dark_steel)
			add_box(root, Vector3(0.05, 0.024, 0.56), Vector3(0.0, 0.092, -0.19), mid_steel)
			# Holo sight hood w/ glowing cyan lens
			add_capsule(root, 0.032, 0.11, Vector3(0.0, 0.132, -0.04), polymer, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.024, 0.024, 0.02, Vector3(0.0, 0.132, -0.075), lens, 10, Vector3(PI * 0.5, 0.0, 0.0))
			# Octagonal vented handguard + barrel + muzzle brake
			add_cyl(root, 0.044, 0.046, 0.3, Vector3(0.0, 0.028, -0.4), olive, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_wedge(root, Vector3(0.038, 0.075, 0.1), Vector3(0.0, -0.048, -0.41), polymer, Vector3(PI, 0.0, 0.0), 0.72)
			add_cyl(root, 0.017, 0.02, 0.25, Vector3(0.0, 0.036, -0.64), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.026, 0.024, 0.08, Vector3(0.0, 0.036, -0.77), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Angled grip, trigger guard & curved mag
			add_capsule(root, 0.027, 0.16, Vector3(0.0, -0.088, 0.03), polymer, 6, 2, Vector3(-0.28, 0.0, 0.0))
			add_torus(root, 0.016, 0.026, Vector3(0.0, -0.04, -0.045), mid_steel, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
			add_box(root, Vector3(0.046, 0.13, 0.074), Vector3(0.0, -0.07, -0.175), olive, Vector3(0.18, 0.0, 0.0))
			add_box(root, Vector3(0.044, 0.11, 0.07), Vector3(0.0, -0.175, -0.215), dark_steel, Vector3(0.38, 0.0, 0.0))
			# Buffer tube + angled wedge stock
			add_cyl(root, 0.022, 0.022, 0.24, Vector3(0.0, 0.036, 0.2), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_wedge(root, Vector3(0.06, 0.14, 0.15), Vector3(0.0, 0.0, 0.29), polymer, Vector3(-PI * 0.5, 0.0, 0.0), 0.7)

		"revolver":
			# .44 Magnum: round fluted cylinder, ribbed chrome barrel, swept hammer, curved wood grip
			add_box(root, Vector3(0.068, 0.11, 0.19), Vector3(0.0, 0.026, -0.07), chrome)
			# Chunky round revolver cylinder w/ chamber flutes
			add_cyl(root, 0.052, 0.052, 0.1, Vector3(0.0, 0.026, -0.075), mid_steel, 12, Vector3(PI * 0.5, 0.0, 0.0))
			for i: int in range(6):
				var a: float = (TAU / 6.0) * float(i)
				add_cyl(root, 0.011, 0.011, 0.104, Vector3(cos(a) * 0.034, 0.026 + sin(a) * 0.034, -0.075), dark_steel, 6, Vector3(PI * 0.5, 0.0, 0.0))
			# Long ribbed chrome barrel + tapered underlug
			add_cyl(root, 0.022, 0.026, 0.37, Vector3(0.0, 0.054, -0.32), chrome, 8, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.032, 0.03, 0.36), Vector3(0.0, 0.078, -0.315), chrome)
			add_cyl(root, 0.018, 0.02, 0.32, Vector3(0.0, 0.012, -0.295), mid_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Ramp wedge sight & swept hammer spur
			add_wedge(root, Vector3(0.016, 0.038, 0.055), Vector3(0.0, 0.102, -0.475), dark_steel, Vector3(0.0, 0.0, 0.0), 0.15)
			add_wedge(root, Vector3(0.024, 0.052, 0.038), Vector3(0.0, 0.09, 0.03), dark_steel, Vector3(-0.62, 0.0, 0.0), 0.2)
			# Rounded trigger guard ring
			add_torus(root, 0.022, 0.033, Vector3(0.0, -0.044, -0.062), mid_steel, 10, 5, Vector3(0.0, 0.0, PI * 0.5))
			# Sculpted curved wood grip
			add_capsule(root, 0.032, 0.18, Vector3(0.0, -0.088, 0.055), wood, 8, 3, Vector3(-0.4, 0.0, 0.0))

		"sniper":
			# Marksman DMR: sleek chassis, long fluted barrel + suppressor, high-power scope w/ cyan glass, bipod
			add_capsule(root, 0.046, 0.4, Vector3(0.0, 0.025, -0.14), olive, 8, 3, Vector3(PI * 0.5, 0.0, 0.0))
			add_box(root, Vector3(0.05, 0.022, 0.44), Vector3(0.0, 0.088, -0.14), dark_steel)
			# Fluted heavy barrel + suppressor can
			add_cyl(root, 0.018, 0.024, 0.62, Vector3(0.0, 0.038, -0.62), dark_steel, 10, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.032, 0.032, 0.24, Vector3(0.0, 0.038, -0.92), mid_steel, 12, Vector3(PI * 0.5, 0.0, 0.0))
			add_torus(root, 0.022, 0.035, Vector3(0.0, 0.038, -0.82), dark_steel, 10, 4, Vector3(PI * 0.5, 0.0, 0.0))
			# High-power scope w/ twin mounting rings & glowing objective lens
			for rz: float in [-0.04, -0.2]:
				add_torus(root, 0.032, 0.042, Vector3(0.0, 0.16, rz), mid_steel, 10, 4, Vector3(PI * 0.5, 0.0, 0.0))
				add_box(root, Vector3(0.032, 0.046, 0.032), Vector3(0.0, 0.118, rz), mid_steel)
			add_cyl(root, 0.034, 0.032, 0.34, Vector3(0.0, 0.16, -0.12), dark_steel, 12, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.048, 0.036, 0.12, Vector3(0.0, 0.16, -0.32), dark_steel, 12, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.042, 0.042, 0.018, Vector3(0.0, 0.16, -0.382), lens, 12, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.038, 0.032, 0.08, Vector3(0.0, 0.16, 0.06), dark_steel, 12, Vector3(PI * 0.5, 0.0, 0.0))
			# Folded bipod legs w/ rubber feet
			for bx: float in [-0.048, 0.048]:
				add_tapered_limb(root, 0.013, 0.015, 0.24, Vector3(bx, -0.034, -0.46), mid_steel, 6, Vector3(PI * 0.5, 0.0, 0.0), false, true)
			# Mag, angled grip & cheek-rest precision stock
			add_box(root, Vector3(0.048, 0.14, 0.084), Vector3(0.0, -0.088, -0.18), dark_steel)
			add_capsule(root, 0.027, 0.15, Vector3(0.0, -0.088, 0.03), polymer, 6, 2, Vector3(-0.24, 0.0, 0.0))
			add_wedge(root, Vector3(0.066, 0.135, 0.34), Vector3(0.0, -0.008, 0.22), olive, Vector3(-0.1, 0.0, 0.0), 0.78)
			add_capsule(root, 0.028, 0.16, Vector3(0.0, 0.065, 0.22), polymer, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))
			add_capsule(root, 0.035, 0.16, Vector3(0.0, -0.02, 0.39), dark_steel, 6, 2)

		_:
			# "pistol": sleek rounded tactical sidearm w/ slide, rail light & trigger ring
			add_box(root, Vector3(0.058, 0.072, 0.29), Vector3(0.0, 0.04, -0.11), mid_steel)
			add_wedge(root, Vector3(0.054, 0.02, 0.28), Vector3(0.0, 0.084, -0.11), mid_steel, Vector3.ZERO, 0.5)
			add_box(root, Vector3(0.052, 0.042, 0.25), Vector3(0.0, -0.01, -0.095), dark_steel)
			add_cyl(root, 0.014, 0.014, 0.075, Vector3(0.0, 0.042, -0.275), dark_steel, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Compact rail light
			add_capsule(root, 0.02, 0.09, Vector3(0.0, -0.044, -0.18), polymer, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.015, 0.015, 0.014, Vector3(0.0, -0.044, -0.226), lens, 8, Vector3(PI * 0.5, 0.0, 0.0))
			# Iron sights
			add_box(root, Vector3(0.03, 0.016, 0.018), Vector3(0.0, 0.094, 0.02), polymer)
			add_sphere(root, 0.008, Vector3(0.0, 0.095, -0.24), lens, Vector3.ONE, 4, 6)
			# Rounded trigger guard & angled grip
			add_torus(root, 0.016, 0.025, Vector3(0.0, -0.04, -0.055), mid_steel, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
			add_capsule(root, 0.028, 0.16, Vector3(0.0, -0.088, 0.02), polymer, 8, 2, Vector3(-0.24, 0.0, 0.0))

	return root


# ---------------------------------------------------------------------------
# Characters (Sculpted V-taper anatomy, hip/shoulder pivots, rounded joints!)
# ---------------------------------------------------------------------------

static func build_survivor_rig() -> Dictionary:
	var root := Node3D.new()
	root.name = "SurvivorVisual"

	# Warm high-contrast survivor palette vs cool desaturated zombies (L4D2 rule)
	var skin := make_cel_material(Color(0.84, 0.65, 0.51), 0.72, Color.BLACK, 0.0, 0.02, Color(0.55, 0.65, 0.8), 0.22)
	var shirt := make_cel_material(Color(0.24, 0.37, 0.46), 0.84, Color.BLACK, 0.0, 0.022)
	var vest := make_cel_material(Color(0.32, 0.29, 0.23), 0.78, Color.BLACK, 0.0, 0.02)
	var pouch_mat := make_cel_material(Color(0.4, 0.34, 0.25), 0.82, Color.BLACK, 0.0, 0.014)
	var pants := make_cel_material(Color(0.26, 0.25, 0.2), 0.88, Color.BLACK, 0.0, 0.02)
	var boot_mat := make_cel_material(Color(0.14, 0.13, 0.12), 0.85, Color.BLACK, 0.0, 0.018)
	var pad_mat := make_cel_material(Color(0.18, 0.2, 0.23), 0.58, Color.BLACK, 0.0, 0.016, Color(0.5, 0.58, 0.72), 0.22, 0.25)
	var pack_mat := make_cel_material(Color(0.22, 0.28, 0.33), 0.78, Color.BLACK, 0.0, 0.02)
	var bedroll_mat := make_cel_material(Color(0.58, 0.35, 0.22), 0.86, Color.BLACK, 0.0, 0.018)
	var scarf_mat := make_cel_material(Color(0.86, 0.44, 0.18), 0.82, Color.BLACK, 0.0, 0.018, Color(1.0, 0.68, 0.35), 0.28)
	var helmet_mat := make_cel_material(Color(0.24, 0.29, 0.25), 0.65, Color.BLACK, 0.0, 0.02)
	var cyan_trim := make_cel_material(Color(0.18, 0.92, 1.0), 0.18, Color(0.1, 0.9, 1.0), 1.15, 0.0)
	var led_green := make_cel_material(Color(0.25, 1.0, 0.45), 0.1, Color(0.2, 1.0, 0.4), 1.2, 0.0)
	var metal := make_cel_material(Color(0.55, 0.59, 0.64), 0.32, Color.BLACK, 0.0, 0.012, Color(0.8, 0.85, 0.95), 0.3, 0.78)
	var hair := make_cel_material(Color(0.22, 0.14, 0.1), 0.85, Color.BLACK, 0.0, 0.016)
	var visor_glass := make_cel_material(Color(0.24, 0.56, 0.72), 0.14, Color(0.15, 0.42, 0.58), 0.45, 0.01)

	# Hip-pivoted tapered legs with rounded knees, cargo pouches & sculpted boots (sole sits at y=0.0!)
	var leg_l := add_sphere(root, 0.095, Vector3(-0.135, 0.72, 0.0), pants, Vector3(1.0, 1.0, 1.05), 5, 8)
	add_tapered_limb(leg_l, 0.098, 0.076, 0.34, Vector3(0.0, -0.17, 0.0), pants, 8, Vector3.ZERO, false, true)
	add_tapered_limb(leg_l, 0.074, 0.06, 0.29, Vector3(0.0, -0.47, 0.0), pants, 8, Vector3.ZERO, false, false)
	# Knee pad dome
	add_sphere(leg_l, 0.076, Vector3(0.0, -0.33, -0.055), pad_mat, Vector3(0.95, 1.05, 0.65), 4, 8)
	# Cargo thigh pouch
	add_capsule(leg_l, 0.045, 0.15, Vector3(-0.095, -0.16, 0.0), pouch_mat, 6, 2)
	# Sculpted boot w/ rounded toe & tread sole
	add_capsule(leg_l, 0.068, 0.16, Vector3(0.0, -0.61, 0.0), boot_mat, 8, 2)
	add_capsule(leg_l, 0.062, 0.22, Vector3(0.0, -0.66, -0.065), boot_mat, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

	var leg_r := add_sphere(root, 0.095, Vector3(0.135, 0.72, 0.0), pants, Vector3(1.0, 1.0, 1.05), 5, 8)
	add_tapered_limb(leg_r, 0.098, 0.076, 0.34, Vector3(0.0, -0.17, 0.0), pants, 8, Vector3.ZERO, false, true)
	add_tapered_limb(leg_r, 0.074, 0.06, 0.29, Vector3(0.0, -0.47, 0.0), pants, 8, Vector3.ZERO, false, false)
	add_sphere(leg_r, 0.076, Vector3(0.0, -0.33, -0.055), pad_mat, Vector3(0.95, 1.05, 0.65), 4, 8)
	# Drop-leg tactical holster
	add_capsule(leg_r, 0.042, 0.16, Vector3(0.095, -0.18, -0.01), pad_mat, 6, 2)
	add_capsule(leg_r, 0.068, 0.16, Vector3(0.0, -0.61, 0.0), boot_mat, 8, 2)
	add_capsule(leg_r, 0.062, 0.22, Vector3(0.0, -0.66, -0.065), boot_mat, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

	# Sculpted pelvis + V-taper athletic torso & layered plate carrier
	add_sphere(root, 0.21, Vector3(0.0, 0.74, 0.0), pants, Vector3(1.12, 0.65, 0.78), 5, 10)
	var torso := add_tapered_limb(root, 0.255, 0.185, 0.58, Vector3(0.0, 1.05, 0.0), shirt, 10, Vector3.ZERO, true, false)
	torso.scale = Vector3(1.1, 1.0, 0.72)

	# Utility belt & buckle
	var belt_root := Node3D.new()
	belt_root.position = Vector3(0.0, 0.79, 0.0)
	root.add_child(belt_root)
	add_torus(belt_root, 0.16, 0.24, Vector3.ZERO, boot_mat, 10, 5)
	add_box(belt_root, Vector3(0.11, 0.09, 0.05), Vector3(0.0, 0.0, -0.19), metal)

	# Plate carrier armor shell + angled shoulder pauldrons
	var rig_root := Node3D.new()
	rig_root.position = Vector3(0.0, 1.06, 0.0)
	root.add_child(rig_root)
	add_tapered_limb(rig_root, 0.265, 0.215, 0.42, Vector3.ZERO, vest, 10, Vector3.ZERO, false, false).scale = Vector3(1.08, 1.0, 0.8)
	add_wedge(rig_root, Vector3(0.19, 0.11, 0.28), Vector3(-0.27, 0.24, 0.0), pad_mat, Vector3(0.0, 0.0, 0.22), 0.5)
	add_wedge(rig_root, Vector3(0.19, 0.11, 0.28), Vector3(0.27, 0.24, 0.0), pad_mat, Vector3(0.0, 0.0, -0.22), 0.5)
	# Front tactical mag pouches
	for px: float in [-0.125, 0.0, 0.125]:
		add_capsule(rig_root, 0.044, 0.14, Vector3(px, -0.05, -0.19), pouch_mat, 6, 2)
	# Walkie radio + glowing green LED
	add_capsule(rig_root, 0.032, 0.12, Vector3(-0.17, 0.13, -0.17), pad_mat, 6, 2)
	add_sphere(rig_root, 0.015, Vector3(-0.17, 0.185, -0.19), led_green, Vector3.ONE, 4, 6)
	# Warm sculpted scarf/collar ring + draped tail wedge
	add_torus(rig_root, 0.11, 0.21, Vector3(0.0, 0.265, -0.01), scarf_mat, 10, 6)
	add_wedge(rig_root, Vector3(0.18, 0.22, 0.07), Vector3(0.06, 0.18, 0.17), scarf_mat, Vector3(-0.35, 0.15, 0.18), 0.5)

	# Sculpted survival backpack w/ rounded bedroll, cyan trim, canteen & whip antenna
	var backpack := add_capsule(root, 0.175, 0.48, Vector3(0.0, 1.07, 0.24), pack_mat, 10, 3)
	backpack.scale = Vector3(1.16, 1.0, 0.68)
	# Trim bars & rear pouch
	add_capsule(root, 0.025, 0.34, Vector3(-0.12, 1.07, 0.36), cyan_trim, 6, 2)
	add_capsule(root, 0.025, 0.34, Vector3(0.12, 1.07, 0.36), cyan_trim, 6, 2)
	add_capsule(root, 0.08, 0.16, Vector3(0.0, 0.96, 0.36), pouch_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	# Rounded bedroll on top w/ straps
	add_cyl(root, 0.085, 0.085, 0.44, Vector3(0.0, 1.33, 0.24), bedroll_mat, 10, Vector3(0.0, 0.0, PI * 0.5))
	add_torus(root, 0.072, 0.095, Vector3(-0.12, 1.33, 0.24), boot_mat, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
	add_torus(root, 0.072, 0.095, Vector3(0.12, 1.33, 0.24), boot_mat, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
	# Side canteen + whip antenna
	add_capsule(root, 0.056, 0.18, Vector3(-0.25, 1.0, 0.24), metal, 8, 2)
	add_tapered_limb(root, 0.008, 0.015, 0.56, Vector3(0.18, 1.54, 0.28), pad_mat, 6, Vector3(-0.08, 0.0, -0.05), false, false)
	add_sphere(root, 0.02, Vector3(0.195, 1.82, 0.258), cyan_trim, Vector3.ONE, 4, 6)

	# Sculpted head, rounded dome helmet, curved goggles, headset & boom mic
	var head := add_sphere(root, 0.168, Vector3(0.0, 1.53, 0.0), skin, Vector3(0.95, 1.08, 1.0), 6, 12)
	# Subtle nose ridge + hair cap
	add_wedge(head, Vector3(0.05, 0.06, 0.06), Vector3(0.0, -0.01, -0.165), skin, Vector3(PI * 0.5, 0.0, 0.0), 0.5)
	add_sphere(head, 0.17, Vector3(0.0, 0.04, 0.03), hair, Vector3(0.98, 0.72, 1.0), 5, 10)
	# Rounded tactical helmet dome + angled rear skirt + brim
	add_sphere(head, 0.198, Vector3(0.0, 0.075, 0.01), helmet_mat, Vector3(1.04, 0.74, 1.08), 6, 12)
	add_wedge(head, Vector3(0.32, 0.09, 0.1), Vector3(0.0, 0.055, -0.18), helmet_mat, Vector3(0.25, 0.0, 0.0), 0.5)
	# NVG bracket + rounded dual goggles pushed up on forehead
	add_box(head, Vector3(0.08, 0.07, 0.06), Vector3(0.0, 0.145, -0.2), pad_mat)
	for gx: float in [-0.075, 0.075]:
		add_cyl(head, 0.052, 0.052, 0.06, Vector3(gx, 0.095, -0.19), pad_mat, 10, Vector3(PI * 0.5, 0.0, 0.0))
		add_cyl(head, 0.04, 0.04, 0.066, Vector3(gx, 0.095, -0.192), visor_glass, 10, Vector3(PI * 0.5, 0.0, 0.0))
	# Headset earcups + curved boom mic
	add_sphere(head, 0.062, Vector3(-0.178, 0.01, 0.01), pad_mat, Vector3(0.65, 1.1, 0.95), 4, 8)
	add_sphere(head, 0.062, Vector3(0.178, 0.01, 0.01), pad_mat, Vector3(0.65, 1.1, 0.95), 4, 8)
	add_tapered_limb(head, 0.01, 0.012, 0.18, Vector3(-0.145, -0.055, -0.1), pad_mat, 5, Vector3(1.25, -0.45, 0.0), true, false)

	# Shoulder-pivoted tapered arms with elbow pads, gloved hands & cyan watch
	var arm_l := add_sphere(root, 0.078, Vector3(-0.31, 1.29, -0.02), shirt, Vector3.ONE, 5, 8)
	add_tapered_limb(arm_l, 0.074, 0.058, 0.28, Vector3(0.0, -0.12, -0.08), shirt, 8, Vector3(0.65, 0.0, 0.0), false, true)
	add_sphere(arm_l, 0.068, Vector3(0.0, -0.22, -0.19), pad_mat, Vector3.ONE, 4, 8)
	add_tapered_limb(arm_l, 0.058, 0.048, 0.26, Vector3(0.08, -0.2, -0.31), shirt, 8, Vector3(1.42, 0.45, 0.0), false, false)
	add_sphere(arm_l, 0.058, Vector3(0.14, -0.18, -0.43), boot_mat, Vector3(0.95, 0.9, 1.15), 4, 8)
	add_cyl(arm_l, 0.026, 0.026, 0.02, Vector3(0.07, -0.16, -0.38), cyan_trim, 8, Vector3(0.0, 0.0, 0.4))

	var arm_r := add_sphere(root, 0.078, Vector3(0.31, 1.29, -0.02), shirt, Vector3.ONE, 5, 8)
	add_tapered_limb(arm_r, 0.074, 0.058, 0.28, Vector3(0.0, -0.11, -0.1), shirt, 8, Vector3(0.85, 0.0, 0.0), false, true)
	add_sphere(arm_r, 0.068, Vector3(0.0, -0.2, -0.22), pad_mat, Vector3.ONE, 4, 8)
	add_tapered_limb(arm_r, 0.058, 0.048, 0.24, Vector3(-0.04, -0.16, -0.34), shirt, 8, Vector3(1.38, -0.2, 0.0), false, false)
	add_sphere(arm_r, 0.058, Vector3(-0.06, -0.14, -0.44), boot_mat, Vector3(0.95, 0.9, 1.15), 4, 8)

	# Weapon pivot & default gun silhouette
	var weapon_pivot := Node3D.new()
	weapon_pivot.position = Vector3(0.26, 1.15, -0.45)
	root.add_child(weapon_pivot)

	var gun_body: Node3D = build_weapon_mesh("pistol")
	gun_body.name = "GunBody"
	weapon_pivot.add_child(gun_body)

	# Sculpted baseball bat w/ rounded barrel cap, tape grip & steel collar bands
	var bat_mat := make_cel_material(Color(0.6, 0.39, 0.22), 0.7, Color.BLACK, 0.0, 0.016)
	var bat := add_tapered_limb(weapon_pivot, 0.056, 0.024, 0.88, Vector3(0.1, 0.05, -0.25), bat_mat, 10, Vector3(1.3, 0.0, 0.0), true, true)
	add_cyl(bat, 0.031, 0.029, 0.25, Vector3(0.0, -0.28, 0.0), boot_mat, 10)
	add_torus(bat, 0.046, 0.059, Vector3(0.0, 0.27, 0.0), metal, 10, 4)
	add_torus(bat, 0.042, 0.054, Vector3(0.0, 0.15, 0.0), metal, 10, 4)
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
	var bar_root := Node3D.new()
	bar_root.name = "WorldHPBar"
	var bg_mat := make_cel_material(Color(0.06, 0.07, 0.1), 0.9, Color.BLACK, 0.0, 0.01)
	var border_mat := make_cel_material(Color(0.24, 0.26, 0.32), 0.6, Color.BLACK, 0.0, 0.0)
	var fill_mat := make_cel_material(fill_color, 0.15, fill_color, 1.25, 0.0)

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
			cloth_col = _jitter_color(rng, Color(0.56, 0.19, 0.17), 0.04, 0.1, 0.08)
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

	var skin := make_cel_material(skin_col, 0.8, Color.BLACK, 0.0, 0.022, rim_col, 0.24)
	var cloth := make_cel_material(cloth_col, 0.86, Color.BLACK, 0.0, 0.022, rim_col, 0.22)
	var pants := make_cel_material(pants_col, 0.9, Color.BLACK, 0.0, 0.02, rim_col, 0.18)
	var eye_mat := make_cel_material(eye_col, 0.1, eye_col, 1.35, 0.0)
	var blood_mat := make_cel_material(Color(0.44, 0.08, 0.08), 0.55, Color.BLACK, 0.0, 0.0)
	var bone_mat := make_cel_material(Color(0.84, 0.8, 0.68), 0.72, Color.BLACK, 0.0, 0.012)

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
		# Arched low predatory spine + curved ribs + splayed claws + trailing tapered legs
		torso = add_capsule(root, 0.19, 0.72, Vector3(0.0, 0.22, 0.0), cloth, 10, 3, Vector3(PI * 0.46, 0.0, 0.0))
		torso.scale = Vector3(1.15, 1.0, 0.78)
		for i: int in range(3):
			add_wedge(torso, Vector3(0.07, 0.14, 0.12), Vector3(0.0, -0.18 + float(i) * 0.19, -0.16), bone_mat, Vector3(-PI * 0.55, 0.0, 0.0), 0.35)
		# Trailing torn tapered legs dragged behind
		leg_l = add_tapered_limb(root, 0.082, 0.045, 0.46, Vector3(-0.17, 0.09, 0.46), pants, 7, Vector3(PI * 0.48, 0.2, 0.0), true, true)
		leg_r = add_tapered_limb(root, 0.078, 0.04, 0.36, Vector3(0.16, 0.09, 0.4), blood_mat, 7, Vector3(PI * 0.48, -0.28, 0.0), true, true)
		# Low rounded skull + snarling wedge jaw
		head = add_sphere(root, 0.16, Vector3(0.0, 0.3, -0.45), skin, Vector3(0.95, 0.9, 1.05), 5, 10)
		head.rotation = Vector3(-0.24, rng.randf_range(-0.18, 0.18), 0.0)
		add_sphere(head, 0.036, Vector3(-0.072, 0.03, -0.14), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.072, 0.03, -0.14), eye_mat, Vector3.ONE, 4, 6)
		jaw = add_wedge(head, Vector3(0.18, 0.08, 0.14), Vector3(0.0, -0.11, -0.11), bone_mat, Vector3(0.45, 0.0, 0.0), 0.5)
		# Elongated splayed clawing forearms
		arm_l = add_sphere(root, 0.068, Vector3(-0.24, 0.2, -0.22), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.066, 0.048, 0.52, Vector3(-0.1, -0.02, -0.24), skin, 7, Vector3(PI * 0.46, 0.34, 0.0), false, true)
		add_wedge(arm_l, Vector3(0.14, 0.06, 0.14), Vector3(-0.18, -0.06, -0.5), blood_mat, Vector3(PI * 0.5, 0.34, 0.0), 0.5)
		arm_r = add_sphere(root, 0.068, Vector3(0.24, 0.2, -0.22), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.066, 0.048, 0.52, Vector3(0.1, -0.02, -0.24), skin, 7, Vector3(PI * 0.46, -0.34, 0.0), false, true)
		add_wedge(arm_r, Vector3(0.14, 0.06, 0.14), Vector3(0.18, -0.06, -0.5), blood_mat, Vector3(PI * 0.5, -0.34, 0.0), 0.5)

	elif archetype == "brute":
		# Towering sculpted juggernaut: massive traps/hump, bone spurs, rib arcs, glowing veins, huge fists!
		var vein_mat := make_cel_material(Color(1.0, 0.28, 0.12), 0.18, Color(1.0, 0.22, 0.08), 1.0, 0.0)
		vein_mats.append(vein_mat)
		var metal_chain := make_cel_material(Color(0.28, 0.3, 0.34), 0.45, Color.BLACK, 0.0, 0.014, Color(0.65, 0.7, 0.8), 0.25, 0.8)

		# Heavy hip-pivoted pillar legs w/ chained boots
		leg_l = add_sphere(root, 0.15, Vector3(-0.22, 0.72, 0.0), pants, Vector3.ONE, 5, 8)
		add_tapered_limb(leg_l, 0.155, 0.12, 0.62, Vector3(0.0, -0.31, 0.0), pants, 8, Vector3.ZERO, false, false)
		add_torus(leg_l, 0.095, 0.15, Vector3(0.0, -0.48, 0.0), metal_chain, 8, 4)
		add_capsule(leg_l, 0.115, 0.28, Vector3(0.0, -0.63, -0.04), metal_chain, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

		leg_r = add_sphere(root, 0.15, Vector3(0.22, 0.72, 0.0), pants, Vector3.ONE, 5, 8)
		add_tapered_limb(leg_r, 0.155, 0.12, 0.62, Vector3(0.0, -0.31, 0.0), pants, 8, Vector3.ZERO, false, false)
		add_torus(leg_r, 0.095, 0.15, Vector3(0.0, -0.48, 0.0), metal_chain, 8, 4)
		add_capsule(leg_r, 0.115, 0.28, Vector3(0.0, -0.63, -0.04), metal_chain, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

		# Massive sculpted trapezoid torso & hunched back
		torso = add_tapered_limb(root, 0.44, 0.27, 0.78, Vector3(0.0, 1.1, 0.02), cloth, 10, Vector3(0.18, 0.0, 0.0), true, true)
		torso.scale = Vector3(1.16, 1.0, 0.74)
		add_sphere(torso, 0.36, Vector3(0.0, 0.24, 0.14), skin, Vector3(1.15, 0.85, 0.9), 6, 10)
		# Exposed chest cavity & curved rib arcs
		add_sphere(torso, 0.2, Vector3(0.0, 0.04, -0.27), blood_mat, Vector3(1.0, 0.95, 0.45), 5, 8)
		for i: int in range(3):
			add_torus(torso, 0.12, 0.2, Vector3(0.0, 0.16 - float(i) * 0.11, -0.24), bone_mat, 10, 4, Vector3(0.12, 0.0, 0.0))
		# Heavy chain belt ring
		add_torus(torso, 0.18, 0.32, Vector3(0.0, -0.28, 0.0), metal_chain, 10, 5)
		# Giant asymmetric mutated left shoulder deltoid + curved bone spurs
		var sh_l := add_sphere(torso, 0.28, Vector3(-0.46, 0.28, -0.02), skin, Vector3(1.15, 1.05, 1.05), 6, 10)
		add_tapered_limb(sh_l, 0.02, 0.075, 0.34, Vector3(-0.14, 0.26, -0.04), bone_mat, 6, Vector3(-0.22, 0.0, 0.48), true, false)
		add_tapered_limb(sh_l, 0.018, 0.06, 0.26, Vector3(0.04, 0.26, 0.08), bone_mat, 6, Vector3(0.26, 0.0, 0.2), true, false)
		add_torus(sh_l, 0.18, 0.24, Vector3(0.0, 0.02, 0.0), vein_mat, 10, 4, Vector3(0.3, 0.0, 0.45))
		# Armored wedge right pauldron
		add_wedge(torso, Vector3(0.36, 0.26, 0.4), Vector3(0.42, 0.26, 0.0), metal_chain, Vector3(0.0, 0.0, -0.25), 0.35)
		# Dorsal bone crest spines & glowing fissure veins
		for i: int in range(3):
			add_wedge(torso, Vector3(0.12, 0.28, 0.2), Vector3(0.0, 0.32 - float(i) * 0.18, 0.38 - float(i) * 0.04), bone_mat, Vector3(0.65, 0.0, 0.0), 0.5)
			add_capsule(torso, 0.028, 0.42 - float(i) * 0.07, Vector3(0.0, 0.24 - float(i) * 0.18, 0.36 - float(i) * 0.04), vein_mat, 6, 2, Vector3(0.0, 0.0, PI * 0.5))

		# Sunken brutish head w/ brow wedge, horn crest & lower tusks
		head = add_sphere(root, 0.2, Vector3(0.0, 1.56, -0.18), skin, Vector3(1.04, 0.96, 1.04), 6, 10)
		add_sphere(head, 0.044, Vector3(-0.085, 0.04, -0.175), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.044, Vector3(0.085, 0.04, -0.175), eye_mat, Vector3.ONE, 4, 6)
		add_wedge(head, Vector3(0.34, 0.08, 0.12), Vector3(0.0, 0.095, -0.14), skin, Vector3(PI * 0.5, 0.0, 0.0), 0.5)
		add_tapered_limb(head, 0.016, 0.055, 0.24, Vector3(-0.14, 0.18, 0.02), bone_mat, 6, Vector3(-0.32, 0.0, 0.45), true, false)
		add_tapered_limb(head, 0.016, 0.05, 0.2, Vector3(0.14, 0.16, 0.02), bone_mat, 6, Vector3(-0.32, 0.0, -0.4), true, false)
		jaw = add_capsule(head, 0.095, 0.26, Vector3(0.0, -0.12, -0.1), bone_mat, 8, 2, Vector3(0.15, 0.0, PI * 0.5))

		# Shoulder-pivoted massive club arms & balled fists
		arm_l = add_sphere(root, 0.17, Vector3(-0.56, 1.32, -0.02), skin, Vector3.ONE, 5, 8)
		add_tapered_limb(arm_l, 0.13, 0.105, 0.42, Vector3(-0.04, -0.18, -0.14), skin, 8, Vector3(0.55, 0.0, 0.0), false, true)
		add_tapered_limb(arm_l, 0.145, 0.11, 0.46, Vector3(-0.06, -0.34, -0.38), skin, 8, Vector3(1.15, 0.0, 0.0), false, false)
		add_sphere(arm_l, 0.16, Vector3(-0.06, -0.42, -0.58), blood_mat, Vector3(1.08, 1.0, 1.12), 5, 8)
		add_capsule(arm_l, 0.032, 0.38, Vector3(-0.06, -0.25, -0.38), vein_mat, 6, 2, Vector3(1.15, 0.0, 0.0))

		arm_r = add_sphere(root, 0.15, Vector3(0.54, 1.3, -0.02), skin, Vector3.ONE, 5, 8)
		add_tapered_limb(arm_r, 0.115, 0.095, 0.4, Vector3(0.04, -0.18, -0.13), skin, 8, Vector3(0.55, 0.0, 0.0), false, true)
		add_tapered_limb(arm_r, 0.125, 0.1, 0.42, Vector3(0.05, -0.32, -0.36), skin, 8, Vector3(1.15, 0.0, 0.0), false, false)
		add_sphere(arm_r, 0.14, Vector3(0.05, -0.4, -0.54), blood_mat, Vector3(1.08, 1.0, 1.1), 5, 8)
		add_capsule(arm_r, 0.028, 0.34, Vector3(0.05, -0.23, -0.36), vein_mat, 6, 2, Vector3(1.15, 0.0, 0.0))

		var hp_dict: Dictionary = build_world_hp_bar(1.38, Color(0.98, 0.2, 0.14))
		hp_bar_root = hp_dict["root"] as Node3D
		hp_bar_fill = hp_dict["fill"] as Node3D
		hp_bar_root.position = Vector3(0.0, 2.08, 0.0)
		root.add_child(hp_bar_root)

	elif archetype == "runner":
		# Lean hunched sprinter anatomy, hip/shoulder pivots, forward head & frayed stripes
		var stripe_mat := make_cel_material(Color(0.86, 0.8, 0.72), 0.82, Color.BLACK, 0.0, 0.01)
		leg_l = add_sphere(root, 0.082, Vector3(-0.125, 0.72, 0.0), pants, Vector3.ONE, 4, 8)
		add_tapered_limb(leg_l, 0.086, 0.062, 0.36, Vector3(0.0, -0.18, 0.0), pants, 7, Vector3.ZERO, false, true)
		add_tapered_limb(leg_l, 0.06, 0.046, 0.32, Vector3(0.0, -0.5, 0.0), pants, 7, Vector3.ZERO, false, false)
		add_capsule(leg_l, 0.055, 0.18, Vector3(0.0, -0.66, -0.05), cloth, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))

		leg_r = add_sphere(root, 0.082, Vector3(0.125, 0.72, 0.0), pants, Vector3.ONE, 4, 8)
		add_tapered_limb(leg_r, 0.086, 0.062, 0.36, Vector3(0.0, -0.18, 0.0), pants, 7, Vector3.ZERO, false, true)
		add_tapered_limb(leg_r, 0.06, 0.046, 0.32, Vector3(0.0, -0.5, 0.0), pants, 7, Vector3.ZERO, false, false)
		add_capsule(leg_r, 0.055, 0.18, Vector3(0.0, -0.66, -0.05), cloth, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))

		torso = add_tapered_limb(root, 0.22, 0.145, 0.6, Vector3(0.0, 1.0, -0.1), cloth, 8, Vector3(0.42, 0.0, 0.0), true, true)
		torso.scale = Vector3(1.06, 1.0, 0.7)
		add_capsule(torso, 0.032, 0.5, Vector3(-0.18, 0.0, 0.0), stripe_mat, 6, 2)
		add_capsule(torso, 0.032, 0.5, Vector3(0.18, 0.0, 0.0), stripe_mat, 6, 2)
		add_sphere(torso, 0.13, Vector3(0.0, 0.1, -0.14), blood_mat, Vector3(1.0, 0.9, 0.45), 4, 6)

		head = add_sphere(root, 0.155, Vector3(0.0, 1.46, -0.28), skin, Vector3(0.92, 1.04, 1.06), 5, 10)
		head.rotation = Vector3(-0.22, rng.randf_range(-0.12, 0.12), 0.0)
		add_sphere(head, 0.036, Vector3(-0.068, 0.03, -0.135), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.068, 0.03, -0.135), eye_mat, Vector3.ONE, 4, 6)
		jaw = add_wedge(head, Vector3(0.17, 0.08, 0.12), Vector3(0.0, -0.11, -0.1), blood_mat, Vector3(0.32, 0.0, 0.0), 0.5)
		add_torus(head, 0.115, 0.165, Vector3(0.0, 0.085, 0.0), cloth, 10, 4)

		arm_l = add_sphere(root, 0.066, Vector3(-0.24, 1.24, -0.18), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.062, 0.044, 0.6, Vector3(-0.02, -0.08, -0.28), skin, 7, Vector3(1.36, -0.12, 0.0), false, true)
		add_wedge(arm_l, Vector3(0.11, 0.06, 0.14), Vector3(-0.06, -0.16, -0.58), blood_mat, Vector3(1.36, -0.12, 0.0), 0.5)

		arm_r = add_sphere(root, 0.066, Vector3(0.24, 1.24, -0.18), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.062, 0.044, 0.6, Vector3(0.02, -0.08, -0.28), skin, 7, Vector3(1.36, 0.12, 0.0), false, true)
		add_wedge(arm_r, Vector3(0.11, 0.06, 0.14), Vector3(0.06, -0.16, -0.58), blood_mat, Vector3(1.36, 0.12, 0.0), 0.5)

	elif archetype == "riot":
		var armor := make_cel_material(Color(0.11, 0.14, 0.19), 0.36, Color.BLACK, 0.0, 0.02, Color(0.45, 0.65, 0.9), 0.35, 0.65)
		var armor_trim := make_cel_material(Color(0.56, 0.62, 0.68), 0.32, Color.BLACK, 0.0, 0.014, Color(0.8, 0.88, 1.0), 0.35, 0.82)
		var visor := make_cel_material(Color(0.34, 0.64, 0.84), 0.14, Color(0.18, 0.45, 0.65), 0.55, 0.01)
		var caution := make_cel_material(Color(0.92, 0.72, 0.18), 0.58, Color.BLACK, 0.0, 0.008)

		# Hip-pivoted armored legs w/ dome knee guards & shin shells
		leg_l = add_sphere(root, 0.1, Vector3(-0.145, 0.72, 0.0), pants, Vector3.ONE, 4, 8)
		add_tapered_limb(leg_l, 0.105, 0.084, 0.35, Vector3(0.0, -0.175, 0.0), pants, 8, Vector3.ZERO, false, true)
		add_tapered_limb(leg_l, 0.082, 0.072, 0.3, Vector3(0.0, -0.49, 0.0), pants, 8, Vector3.ZERO, false, false)
		add_sphere(leg_l, 0.09, Vector3(0.0, -0.34, -0.065), armor, Vector3(0.95, 1.1, 0.7), 4, 8)
		add_capsule(leg_l, 0.076, 0.24, Vector3(0.0, -0.5, -0.055), armor, 8, 2)
		add_capsule(leg_l, 0.076, 0.22, Vector3(0.0, -0.66, -0.055), armor, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

		leg_r = add_sphere(root, 0.1, Vector3(0.145, 0.72, 0.0), pants, Vector3.ONE, 4, 8)
		add_tapered_limb(leg_r, 0.105, 0.084, 0.35, Vector3(0.0, -0.175, 0.0), pants, 8, Vector3.ZERO, false, true)
		add_tapered_limb(leg_r, 0.082, 0.072, 0.3, Vector3(0.0, -0.49, 0.0), pants, 8, Vector3.ZERO, false, false)
		add_sphere(leg_r, 0.09, Vector3(0.0, -0.34, -0.065), armor, Vector3(0.95, 1.1, 0.7), 4, 8)
		add_capsule(leg_r, 0.076, 0.24, Vector3(0.0, -0.5, -0.055), armor, 8, 2)
		add_capsule(leg_r, 0.076, 0.22, Vector3(0.0, -0.66, -0.055), armor, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

		torso = add_tapered_limb(root, 0.29, 0.22, 0.62, Vector3(0.0, 1.04, 0.0), cloth, 10, Vector3.ZERO, true, true)
		torso.scale = Vector3(1.12, 1.0, 0.82)
		# Heavy sculpted armor plate + caution band + angled wedge pauldrons
		add_capsule(torso, 0.25, 0.46, Vector3.ZERO, armor, 10, 2).scale = Vector3(1.06, 1.0, 0.94)
		add_box(torso, Vector3(0.4, 0.07, 0.045), Vector3(0.0, 0.1, -0.23), caution)
		add_wedge(torso, Vector3(0.24, 0.17, 0.34), Vector3(-0.32, 0.22, 0.0), armor, Vector3(0.0, 0.0, 0.22), 0.35)
		add_wedge(torso, Vector3(0.24, 0.17, 0.34), Vector3(0.32, 0.22, 0.0), armor, Vector3(0.0, 0.0, -0.22), 0.65)
		add_torus(torso, 0.18, 0.26, Vector3(0.0, -0.24, 0.0), armor_trim, 10, 4)

		# Head + rounded ballistic dome helmet + curved visor leaving glowing eye gap
		head = add_sphere(root, 0.165, Vector3(0.0, 1.54, -0.04), skin, Vector3(0.98, 1.04, 1.02), 5, 10)
		add_sphere(head, 0.036, Vector3(-0.07, 0.025, -0.148), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.07, 0.025, -0.148), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.215, Vector3(0.0, 0.075, 0.01), armor, Vector3(1.04, 0.85, 1.08), 6, 12)
		add_cyl(head, 0.195, 0.195, 0.11, Vector3(0.0, 0.085, -0.03), visor, 12)
		add_torus(head, 0.16, 0.21, Vector3(0.0, -0.04, -0.01), armor_trim, 10, 4)

		# Shoulder-pivoted arms
		arm_l = add_sphere(root, 0.088, Vector3(-0.34, 1.24, -0.04), cloth, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.082, 0.068, 0.52, Vector3(0.02, -0.08, -0.24), cloth, 8, Vector3(1.22, -0.1, 0.0), false, true)
		arm_r = add_sphere(root, 0.088, Vector3(0.34, 1.24, -0.04), cloth, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.082, 0.068, 0.52, Vector3(-0.02, -0.08, -0.24), cloth, 8, Vector3(1.22, 0.1, 0.0), false, true)

		# Curved-top ballistic riot shield on left arm w/ metallic frame, viewport & caution bar
		shield = add_box(root, Vector3(0.48, 0.86, 0.085), Vector3(-0.28, 0.92, -0.46), armor)
		add_cyl(shield, 0.24, 0.24, 0.088, Vector3(0.0, 0.43, 0.0), armor, 12, Vector3(PI * 0.5, 0.0, 0.0))
		add_box(shield, Vector3(0.52, 0.06, 0.1), Vector3(0.0, -0.43, 0.0), armor_trim)
		add_box(shield, Vector3(0.06, 0.88, 0.1), Vector3(-0.22, 0.0, 0.0), armor_trim)
		add_box(shield, Vector3(0.06, 0.88, 0.1), Vector3(0.22, 0.0, 0.0), armor_trim)
		add_capsule(shield, 0.072, 0.34, Vector3(0.0, 0.25, 0.0), visor, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
		add_box(shield, Vector3(0.36, 0.09, 0.095), Vector3(0.0, -0.08, 0.0), caution)

		var hp_dict: Dictionary = build_world_hp_bar(1.02, Color(0.98, 0.74, 0.2))
		hp_bar_root = hp_dict["root"] as Node3D
		hp_bar_fill = hp_dict["fill"] as Node3D
		hp_bar_root.position = Vector3(0.0, 2.08, 0.0)
		root.add_child(hp_bar_root)

	else:
		# "shambler": hunched organic civilian silhouettes, hip/shoulder pivots, tattered hem wedges
		var tilt_z: float = rng.randf_range(-0.18, 0.18)
		var l_reach: float = rng.randf_range(0.52, 0.62)
		var r_reach: float = rng.randf_range(0.46, 0.58)
		leg_l = add_sphere(root, 0.09, Vector3(-0.13, 0.72, 0.0), pants, Vector3.ONE, 4, 8)
		add_tapered_limb(leg_l, 0.092, 0.07, 0.35, Vector3(0.0, -0.175, 0.0), pants, 7, Vector3.ZERO, false, true)
		add_tapered_limb(leg_l, 0.068, 0.056, 0.31, Vector3(0.0, -0.49, 0.0), pants, 7, Vector3.ZERO, false, false)
		add_capsule(leg_l, 0.062, 0.19, Vector3(0.0, -0.66, -0.045), pants, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))

		leg_r = add_sphere(root, 0.09, Vector3(0.13, 0.72, 0.0), pants, Vector3.ONE, 4, 8)
		add_tapered_limb(leg_r, 0.092, 0.07, 0.35, Vector3(0.0, -0.175, 0.0), pants, 7, Vector3.ZERO, false, true)
		add_tapered_limb(leg_r, 0.068, 0.056, 0.31, Vector3(0.0, -0.49, 0.0), pants, 7, Vector3.ZERO, false, false)
		add_capsule(leg_r, 0.062, 0.19, Vector3(0.0, -0.66, -0.045), pants, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))

		torso = add_tapered_limb(root, 0.24, 0.18, 0.62, Vector3(0.0, 1.03, 0.0), cloth, 8, Vector3(rng.randf_range(0.08, 0.24), 0.0, tilt_z * 0.4), true, true)
		torso.scale = Vector3(1.1, 1.0, 0.74)
		# Torn coat/shirt hem wedges + bloodied patch
		add_wedge(torso, Vector3(0.24, 0.22, 0.18), Vector3(-0.1, -0.34, 0.04), cloth, Vector3(PI, 0.0, -0.18), 0.35)
		add_sphere(torso, 0.11, Vector3(0.08, 0.08, -0.16), blood_mat, Vector3(1.0, 0.9, 0.4), 4, 6)

		head = add_sphere(root, 0.165, Vector3(0.0, 1.52, -0.09), skin, Vector3(0.95, 1.06, 1.02), 5, 10)
		head.rotation = Vector3(rng.randf_range(-0.08, 0.16), rng.randf_range(-0.2, 0.2), tilt_z)
		add_sphere(head, 0.036, Vector3(-0.072, 0.03, -0.145), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.072, 0.03, -0.145), eye_mat, Vector3.ONE, 4, 6)
		jaw = add_capsule(head, 0.055, 0.15, Vector3(0.0, -0.11, -0.1), blood_mat, 6, 2, Vector3(0.18, 0.0, PI * 0.5))
		if rng.randf() < 0.58:
			var hair_mat := make_cel_material(Color(0.18, 0.14, 0.12), 0.88, Color.BLACK, 0.0, 0.012)
			add_sphere(head, 0.168, Vector3(0.0, 0.06, 0.035), hair_mat, Vector3(1.0, 0.65, 1.0), 4, 8)

		arm_l = add_sphere(root, 0.074, Vector3(-0.28, 1.25, -0.02), cloth, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.07, 0.048, l_reach, Vector3(-0.02, -0.08, -l_reach * 0.44), skin, 7, Vector3(rng.randf_range(1.22, 1.48), 0.0, 0.0), false, true)
		add_cyl(arm_l, 0.074, 0.066, 0.22, Vector3(-0.02, -0.04, -0.13), cloth, 7, Vector3(1.35, 0.0, 0.0))

		arm_r = add_sphere(root, 0.074, Vector3(0.28, 1.23, -0.02), cloth, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.07, 0.048, r_reach, Vector3(0.02, -0.1, -r_reach * 0.42), skin, 7, Vector3(rng.randf_range(1.28, 1.56), 0.0, 0.0), false, true)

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
# Vehicles (sloped wedge windshields/hoods, rounded fenders, tubular bullbars!)
# ---------------------------------------------------------------------------

static func build_pickup_truck(is_drivable: bool = true) -> Node3D:
	var root := Node3D.new()
	var wrecked_colors: Array[Color] = [
		Color(0.38, 0.34, 0.32),
		Color(0.3, 0.36, 0.38),
		Color(0.42, 0.28, 0.26),
	]
	var body_col: Color = Color(0.58, 0.46, 0.31) if is_drivable else wrecked_colors[absi(int(Time.get_ticks_usec())) % wrecked_colors.size()]
	var body_mat := make_cel_material(body_col, 0.72, Color.BLACK, 0.0, 0.022)
	var trim_mat := make_cel_material(Color(0.15, 0.16, 0.18), 0.56, Color.BLACK, 0.0, 0.018, Color(0.55, 0.62, 0.72), 0.26, 0.5)
	var rim_mat := make_cel_material(Color(0.58, 0.6, 0.64), 0.35, Color.BLACK, 0.0, 0.01, Color(0.8, 0.85, 0.92), 0.3, 0.75)
	var cab_glass := make_cel_material(Color(0.16, 0.24, 0.32), 0.16, Color.BLACK, 0.0, 0.01)
	var tire_mat := make_cel_material(Color(0.1, 0.1, 0.12), 0.92, Color.BLACK, 0.0, 0.016)
	var headlight_mat := make_cel_material(Color(1.0, 0.95, 0.75), 0.1, Color(1.0, 0.9, 0.55), 1.3 if is_drivable else 0.0, 0.0)
	var taillight_mat := make_cel_material(Color(1.0, 0.2, 0.15), 0.1, Color(1.0, 0.15, 0.1), 1.2 if is_drivable else 0.0, 0.0)
	var rack_light_mat := make_cel_material(Color(1.0, 0.84, 0.42), 0.1, Color(1.0, 0.78, 0.35), 1.2 if is_drivable else 0.0, 0.0)

	# Lower chassis & bed
	add_box(root, Vector3(2.1, 0.62, 4.56), Vector3(0.0, 0.82, 0.0), body_mat)
	# Sloped sculpted hood wedge + grille + front skid plate
	add_box(root, Vector3(2.0, 0.24, 1.36), Vector3(0.0, 1.2, -1.4), body_mat)
	add_wedge(root, Vector3(2.0, 0.22, 0.42), Vector3(0.0, 1.21, -2.22), body_mat, Vector3(0.0, PI, 0.0), 0.08)
	add_box(root, Vector3(1.56, 0.34, 0.08), Vector3(0.0, 0.96, -2.31), trim_mat)
	add_wedge(root, Vector3(1.4, 0.18, 0.48), Vector3(0.0, 0.52, -2.22), rim_mat, Vector3(PI * 0.5, 0.0, 0.0), 0.5)

	# Tubular steel front bullbar & bumpers
	add_capsule(root, 0.11, 2.28, Vector3(0.0, 0.68, -2.36), trim_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_capsule(root, 0.1, 2.24, Vector3(0.0, 0.68, 2.34), trim_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	for bx: float in [-0.72, -0.32, 0.32, 0.72]:
		add_cyl(root, 0.045, 0.045, 0.62, Vector3(bx, 1.02, -2.44), trim_mat, 6)
	add_cyl(root, 0.045, 0.045, 1.56, Vector3(0.0, 1.28, -2.44), trim_mat, 6, Vector3(0.0, 0.0, PI * 0.5))
	add_cyl(root, 0.042, 0.042, 1.56, Vector3(0.0, 1.02, -2.44), trim_mat, 6, Vector3(0.0, 0.0, PI * 0.5))

	# Cab w/ sloped windshield wedge + rounded roof bevel + side mirrors
	add_box(root, Vector3(1.94, 0.86, 1.28), Vector3(0.0, 1.56, 0.08), body_mat)
	add_wedge(root, Vector3(1.9, 0.84, 0.44), Vector3(0.0, 1.55, -0.78), body_mat, Vector3(0.0, -PI * 0.5, 0.0), 0.12)
	add_box(root, Vector3(1.86, 0.42, 1.2), Vector3(0.0, 1.62, 0.05), cab_glass)
	add_wedge(root, Vector3(1.76, 0.46, 0.28), Vector3(0.0, 1.62, -0.72), cab_glass, Vector3(0.0, -PI * 0.5, 0.0), 0.12)
	add_capsule(root, 0.06, 1.9, Vector3(0.0, 2.0, 0.08), body_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	for mx: float in [-1.1, 1.1]:
		add_capsule(root, 0.06, 0.2, Vector3(mx, 1.46, -0.58), trim_mat, 6, 2)

	# Bed rails + tubular rollbar/light rack
	add_box(root, Vector3(0.18, 0.34, 1.9), Vector3(-0.96, 1.28, 1.32), body_mat)
	add_box(root, Vector3(0.18, 0.34, 1.9), Vector3(0.96, 1.28, 1.32), body_mat)
	add_box(root, Vector3(2.1, 0.34, 0.18), Vector3(0.0, 1.28, 2.2), body_mat)
	add_cyl(root, 0.045, 0.045, 1.88, Vector3(0.0, 2.1, 0.68), trim_mat, 8, Vector3(0.0, 0.0, PI * 0.5))
	add_cyl(root, 0.045, 0.045, 0.76, Vector3(-0.88, 1.76, 0.68), trim_mat, 8)
	add_cyl(root, 0.045, 0.045, 0.76, Vector3(0.88, 1.76, 0.68), trim_mat, 8)
	add_cyl(root, 0.036, 0.036, 1.16, Vector3(-0.88, 1.72, 1.16), trim_mat, 6, Vector3(-0.62, 0.0, 0.0))
	add_cyl(root, 0.036, 0.036, 1.16, Vector3(0.88, 1.72, 1.16), trim_mat, 6, Vector3(-0.62, 0.0, 0.0))
	for lx: float in [-0.52, 0.0, 0.52]:
		add_cyl(root, 0.09, 0.09, 0.12, Vector3(lx, 2.18, 0.6), rack_light_mat, 8, Vector3(PI * 0.5, 0.0, 0.0))

	# Spare tire strapped inside bed
	add_torus(root, 0.2, 0.39, Vector3(0.0, 1.32, 1.48), tire_mat, 12, 6, Vector3(0.28, 0.0, 0.0))
	add_cyl(root, 0.2, 0.2, 0.24, Vector3(0.0, 1.32, 1.48), rim_mat, 8, Vector3(0.28, 0.0, 0.0))

	# Curved fender arches + rounded tires & spoked-feel hubs
	for wx: float in [-1.06, 1.06]:
		var sgn: float = signf(wx)
		for wz: float in [-1.42, 1.35]:
			add_capsule(root, 0.12, 1.02, Vector3(wx + sgn * 0.02, 0.94, wz), trim_mat, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))
			add_cyl(root, 0.42, 0.42, 0.34, Vector3(wx, 0.42, wz), tire_mat, 12, Vector3(0.0, 0.0, PI * 0.5))
			add_cyl(root, 0.22, 0.22, 0.36, Vector3(wx, 0.42, wz), rim_mat, 8, Vector3(0.0, 0.0, PI * 0.5))

	# Exhaust pipe
	add_cyl(root, 0.06, 0.06, 0.45, Vector3(0.72, 0.48, 2.28), rim_mat, 8, Vector3(PI * 0.5, 0.0, 0.0))

	# Lights
	for lx: float in [-0.76, 0.76]:
		add_cyl(root, 0.12, 0.12, 0.1, Vector3(lx, 0.96, -2.31), headlight_mat, 8, Vector3(PI * 0.5, 0.0, 0.0))
	add_capsule(root, 0.08, 0.24, Vector3(-0.82, 0.95, 2.31), taillight_mat, 6, 2)
	add_capsule(root, 0.08, 0.24, Vector3(0.82, 0.95, 2.31), taillight_mat, 6, 2)
	return root


static func build_ambulance() -> Node3D:
	var root := Node3D.new()
	var white_mat := make_cel_material(Color(0.85, 0.86, 0.88), 0.65, Color.BLACK, 0.0, 0.022)
	var red_mat := make_cel_material(Color(0.82, 0.16, 0.16), 0.48, Color(0.92, 0.12, 0.1), 0.7, 0.014)
	var blue_mat := make_cel_material(Color(0.18, 0.52, 1.0), 0.2, Color(0.16, 0.5, 1.0), 1.3, 0.0)
	var yellow_mat := make_cel_material(Color(0.95, 0.76, 0.18), 0.55, Color(0.9, 0.68, 0.12), 0.35, 0.0)
	var trim_mat := make_cel_material(Color(0.16, 0.17, 0.2), 0.65, Color.BLACK, 0.0, 0.016)
	var rim_mat := make_cel_material(Color(0.62, 0.65, 0.68), 0.35, Color.BLACK, 0.0, 0.01, Color(0.8, 0.85, 0.92), 0.3, 0.75)
	var glass_mat := make_cel_material(Color(0.14, 0.2, 0.28), 0.16, Color.BLACK, 0.0, 0.01)
	var tire_mat := make_cel_material(Color(0.1, 0.1, 0.12), 0.9, Color.BLACK, 0.0, 0.016)

	# Patient box + rounded roof trim + side/rear red stripes + hazard trim
	add_box(root, Vector3(2.34, 1.88, 3.24), Vector3(0.0, 1.46, 0.9), white_mat, Vector3.ZERO, true)
	add_box(root, Vector3(2.38, 0.26, 3.28), Vector3(0.0, 1.15, 0.9), red_mat)
	add_box(root, Vector3(2.38, 0.12, 3.28), Vector3(0.0, 0.96, 0.9), yellow_mat)
	add_capsule(root, 0.14, 3.3, Vector3(-1.12, 2.42, 0.9), trim_mat, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))
	add_capsule(root, 0.14, 3.3, Vector3(1.12, 2.42, 0.9), trim_mat, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))
	add_box(root, Vector3(2.26, 0.16, 3.26), Vector3(0.0, 2.44, 0.9), white_mat)

	# Medical red cross on sides, roof & rear doors
	for sx: float in [-1.185, 1.185]:
		add_box(root, Vector3(0.04, 0.76, 0.24), Vector3(sx, 1.72, 0.92), red_mat)
		add_box(root, Vector3(0.04, 0.24, 0.76), Vector3(sx, 1.72, 0.92), red_mat)
	add_box(root, Vector3(0.9, 0.04, 0.3), Vector3(0.0, 2.53, 0.92), red_mat)
	add_box(root, Vector3(0.3, 0.04, 0.9), Vector3(0.0, 2.53, 0.92), red_mat)

	# Rear double doors + rounded handles + bumper
	add_box(root, Vector3(0.05, 1.76, 0.06), Vector3(0.0, 1.44, 2.53), trim_mat)
	add_box(root, Vector3(0.68, 0.48, 0.06), Vector3(-0.52, 1.88, 2.53), glass_mat)
	add_box(root, Vector3(0.68, 0.48, 0.06), Vector3(0.52, 1.88, 2.53), glass_mat)
	add_capsule(root, 0.035, 0.24, Vector3(-0.14, 1.24, 2.56), rim_mat, 6, 2)
	add_capsule(root, 0.035, 0.24, Vector3(0.14, 1.24, 2.56), rim_mat, 6, 2)
	add_box(root, Vector3(0.18, 0.56, 0.06), Vector3(-0.52, 1.15, 2.54), red_mat)
	add_box(root, Vector3(0.56, 0.18, 0.06), Vector3(-0.52, 1.15, 2.54), red_mat)
	add_capsule(root, 0.12, 2.38, Vector3(0.0, 0.54, 2.58), trim_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))

	# Sloped cab + angled windshield + bumper + mirrors
	add_box(root, Vector3(2.1, 1.22, 1.56), Vector3(0.0, 1.14, -1.42), white_mat, Vector3.ZERO, true)
	add_wedge(root, Vector3(2.06, 1.05, 0.58), Vector3(0.0, 1.28, -2.35), white_mat, Vector3(0.0, -PI * 0.5, 0.0), 0.15)
	add_wedge(root, Vector3(1.88, 0.56, 0.34), Vector3(0.0, 1.5, -2.36), glass_mat, Vector3(0.0, -PI * 0.5, 0.0), 0.15)
	add_box(root, Vector3(1.4, 0.36, 0.08), Vector3(0.0, 0.88, -2.5), trim_mat)
	add_capsule(root, 0.12, 2.26, Vector3(0.0, 0.56, -2.5), trim_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	for mx: float in [-1.18, 1.18]:
		add_capsule(root, 0.07, 0.26, Vector3(mx, 1.44, -2.02), trim_mat, 6, 2)
	var head_mat := make_cel_material(Color(1.0, 0.94, 0.72), 0.1, Color(1.0, 0.88, 0.5), 1.2, 0.0)
	for lx: float in [-0.82, 0.82]:
		add_cyl(root, 0.12, 0.12, 0.1, Vector3(lx, 0.92, -2.5), head_mat, 8, Vector3(PI * 0.5, 0.0, 0.0))

	# Wheels + rims
	for wx: float in [-1.14, 1.14]:
		for wz: float in [-1.5, 1.55]:
			add_cyl(root, 0.45, 0.45, 0.34, Vector3(wx, 0.45, wz), tire_mat, 12, Vector3(0.0, 0.0, PI * 0.5))
			add_cyl(root, 0.23, 0.23, 0.36, Vector3(wx, 0.45, wz), rim_mat, 8, Vector3(0.0, 0.0, PI * 0.5))

	# Rounded red/blue/amber roof lightbar + EmergencyBeacon light
	var bar_red := make_cel_material(Color(1.0, 0.2, 0.12), 0.1, Color(1.0, 0.15, 0.1), 1.3, 0.0)
	add_capsule(root, 0.09, 1.56, Vector3(0.0, 2.58, -0.35), trim_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_capsule(root, 0.11, 0.54, Vector3(-0.42, 2.66, -0.35), bar_red, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_capsule(root, 0.11, 0.54, Vector3(0.42, 2.66, -0.35), blue_mat, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_sphere(root, 0.11, Vector3(0.0, 2.66, -0.35), yellow_mat, Vector3(1.1, 0.9, 1.1), 4, 8)

	var beacon := OmniLight3D.new()
	beacon.name = "EmergencyBeacon"
	beacon.light_color = Color(1.0, 0.18, 0.12)
	beacon.light_energy = 4.2
	beacon.omni_range = 15.0
	beacon.position = Vector3(0.0, 2.9, -0.35)
	root.add_child(beacon)
	return root


# ---------------------------------------------------------------------------
# Street Furniture & Environmental Props (Sculpted Helpers for @world)
# ---------------------------------------------------------------------------

static func build_streetlamp() -> Node3D:
	var root := Node3D.new()
	var base := make_cel_material(Color(0.36, 0.37, 0.39), 0.88, Color.BLACK, 0.0, 0.02)
	var pole := make_cel_material(Color(0.18, 0.2, 0.24), 0.62, Color.BLACK, 0.0, 0.018)
	var bulb := make_cel_material(Color(1.0, 0.85, 0.55), 0.1, Color(1.0, 0.82, 0.45), 1.3, 0.0)
	add_cyl(root, 0.2, 0.3, 0.58, Vector3(0.0, 0.29, 0.0), base, 8)
	add_tapered_limb(root, 0.085, 0.135, 6.0, Vector3(0.0, 3.25, 0.0), pole, 8, Vector3.ZERO, true, false)
	add_cyl(root, 0.055, 0.068, 1.75, Vector3(0.0, 6.16, -0.78), pole, 8, Vector3(PI * 0.5, 0.0, 0.0))
	add_cyl(root, 0.036, 0.036, 0.9, Vector3(0.0, 5.88, -0.36), pole, 6, Vector3(-0.62, 0.0, 0.0))
	# Rounded cobrahead housing + warm lens dome
	add_capsule(root, 0.18, 0.56, Vector3(0.0, 6.14, -1.55), pole, 8, 3, Vector3(PI * 0.5, 0.0, 0.0)).scale = Vector3(1.25, 1.0, 0.62)
	add_sphere(root, 0.14, Vector3(0.0, 6.03, -1.55), bulb, Vector3(1.3, 0.45, 0.95), 4, 8)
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
	var wood := make_cel_material(Color(0.48, 0.34, 0.21), 0.9, Color.BLACK, 0.0, 0.02)
	var dark_wood := make_cel_material(Color(0.32, 0.23, 0.15), 0.92, Color.BLACK, 0.0, 0.018)
	var orange := make_cel_material(Color(0.92, 0.42, 0.14), 0.68, Color.BLACK, 0.0, 0.014)
	var amber := make_cel_material(Color(1.0, 0.72, 0.18), 0.2, Color(1.0, 0.66, 0.12), 1.15, 0.0)

	var post_x: float = width * 0.38
	for sx: float in [-post_x, post_x]:
		add_box(root, Vector3(0.14, 1.28, 0.14), Vector3(sx, 0.6, -0.22), dark_wood, Vector3(0.28, 0.0, 0.0))
		add_box(root, Vector3(0.14, 1.28, 0.14), Vector3(sx, 0.6, 0.22), dark_wood, Vector3(-0.28, 0.0, 0.0))
	add_box(root, Vector3(width, 0.28, 0.1), Vector3(0.0, 0.92, 0.0), orange if with_warning_stripe else wood, Vector3.ZERO, true)
	add_box(root, Vector3(width * 0.96, 0.24, 0.1), Vector3(0.0, 0.46, 0.0), wood, Vector3(0.0, 0.0, 0.03))
	if with_warning_stripe:
		var white := make_cel_material(Color(0.88, 0.88, 0.84), 0.72, Color.BLACK, 0.0, 0.0)
		for i: int in range(-1, 2):
			add_box(root, Vector3(0.32, 0.29, 0.12), Vector3(float(i) * (width * 0.28), 0.92, 0.0), white, Vector3(0.0, 0.0, -0.35))
		add_sphere(root, 0.09, Vector3(post_x, 1.22, 0.0), amber, Vector3.ONE, 4, 8)
	return root


static func build_jersey_barrier(length: float = 3.2, weathered: bool = true) -> Node3D:
	var root := Node3D.new()
	var conc_col: Color = Color(0.5, 0.49, 0.46) if weathered else Color(0.58, 0.57, 0.55)
	var conc := make_cel_material(conc_col, 0.92, Color.BLACK, 0.0, 0.022)
	var stripe := make_cel_material(Color(0.88, 0.68, 0.16), 0.72, Color.BLACK, 0.0, 0.0)
	# Authentic sloped trapezoid concrete profile!
	add_box(root, Vector3(length, 0.28, 0.78), Vector3(0.0, 0.14, 0.0), conc, Vector3.ZERO, true)
	add_wedge(root, Vector3(0.3, 0.36, length), Vector3(0.0, 0.44, -0.26), conc, Vector3(0.0, -PI * 0.5, 0.0), 0.08)
	add_wedge(root, Vector3(0.3, 0.36, length), Vector3(0.0, 0.44, 0.26), conc, Vector3(0.0, PI * 0.5, 0.0), 0.08)
	add_box(root, Vector3(length, 0.64, 0.34), Vector3(0.0, 0.72, 0.0), conc, Vector3.ZERO, true)
	add_capsule(root, 0.16, length, Vector3(0.0, 1.0, 0.0), conc, 6, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_box(root, Vector3(length * 0.98, 0.1, 0.37), Vector3(0.0, 0.86, 0.0), stripe)
	return root


static func build_dumpster(color: Color = Color(0.18, 0.34, 0.24)) -> Node3D:
	var root := Node3D.new()
	var body := make_cel_material(color, 0.78, Color.BLACK, 0.0, 0.02)
	var lid := make_cel_material(Color(0.12, 0.13, 0.15), 0.85, Color.BLACK, 0.0, 0.016)
	var metal := make_cel_material(Color(0.32, 0.34, 0.36), 0.55, Color.BLACK, 0.0, 0.012, Color(0.6, 0.65, 0.75), 0.2, 0.6)
	add_box(root, Vector3(2.4, 1.24, 1.48), Vector3(0.0, 0.72, 0.0), body, Vector3.ZERO, true)
	# Ribbed side braces & flared steel lip
	for rx: float in [-0.75, 0.0, 0.75]:
		add_box(root, Vector3(0.08, 1.15, 1.54), Vector3(rx, 0.72, 0.0), metal)
	add_capsule(root, 0.08, 2.52, Vector3(0.0, 1.36, -0.76), metal, 6, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_capsule(root, 0.08, 2.52, Vector3(0.0, 1.36, 0.76), metal, 6, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_box(root, Vector3(0.14, 0.16, 1.1), Vector3(-1.26, 0.96, 0.0), metal)
	add_box(root, Vector3(0.14, 0.16, 1.1), Vector3(1.26, 0.96, 0.0), metal)
	# Rounded plastic lids (one propped open!)
	add_capsule(root, 0.12, 1.18, Vector3(-0.6, 1.44, 0.0), lid, 6, 2, Vector3(0.0, 0.0, PI * 0.5)).scale = Vector3(1.0, 1.0, 6.2)
	var open_lid := add_capsule(root, 0.12, 1.18, Vector3(0.6, 1.58, -0.18), lid, 6, 2, Vector3(-0.36, 0.0, PI * 0.5))
	open_lid.scale = Vector3(1.0, 1.0, 6.2)
	# Round caster wheels
	for cx: float in [-0.95, 0.95]:
		for cz: float in [-0.55, 0.55]:
			add_cyl(root, 0.09, 0.09, 0.1, Vector3(cx, 0.09, cz), lid, 8, Vector3(0.0, 0.0, PI * 0.5))
	return root


static func build_dead_tree(seed_val: int = 0) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 7919 + 1337
	var root := Node3D.new()
	var bark := make_cel_material(Color(0.26, 0.2, 0.16), 0.95, Color.BLACK, 0.0, 0.02)
	var moss := make_cel_material(Color(0.28, 0.36, 0.22), 0.92, Color.BLACK, 0.0, 0.018)

	var h: float = rng.randf_range(4.4, 6.4)
	var lean_x: float = rng.randf_range(-0.1, 0.1)
	var lean_z: float = rng.randf_range(-0.1, 0.1)
	# Tapered trunk + flared root wedges
	add_tapered_limb(root, 0.16, 0.36, h, Vector3(0.0, h * 0.5, 0.0), bark, 8, Vector3(lean_x, 0.0, lean_z), true, false)
	for r_i: int in range(3):
		var ra: float = (TAU / 3.0) * float(r_i) + rng.randf_range(-0.3, 0.3)
		add_wedge(root, Vector3(0.22, 0.72, 0.48), Vector3(sin(ra) * 0.32, 0.32, cos(ra) * 0.32), bark, Vector3(0.0, ra, 0.0), 0.12)

	# Forked tapered bare branches
	var branch_count: int = rng.randi_range(3, 5)
	for i: int in range(branch_count):
		var angle: float = (TAU / float(branch_count)) * float(i) + rng.randf_range(-0.35, 0.35)
		var by: float = h * rng.randf_range(0.54, 0.88)
		var blen: float = rng.randf_range(1.5, 2.5)
		var tilt: float = rng.randf_range(0.68, 1.05)
		var b_off := Vector3(sin(angle) * blen * 0.38, by + cos(tilt) * blen * 0.38, cos(angle) * blen * 0.38)
		var br := add_tapered_limb(root, 0.036, 0.11, blen, b_off, bark, 6, Vector3(tilt * cos(angle), 0.0, -tilt * sin(angle)), true, false)
		# Sub-twig fork!
		add_tapered_limb(br, 0.018, 0.042, blen * 0.45, Vector3(0.22, blen * 0.2, 0.0), bark, 5, Vector3(0.2, 0.0, -0.65), true, false)

	# Low-poly faceted foliage clusters (spheres instead of Minecraft cubes!)
	if rng.randf() < 0.52:
		var fc := Vector3(rng.randf_range(-0.5, 0.5), h + 0.18, rng.randf_range(-0.5, 0.5))
		add_sphere(root, rng.randf_range(0.95, 1.35), fc, moss, Vector3(1.15, 0.72, 1.05), 4, 7)
		add_sphere(root, rng.randf_range(0.65, 0.9), fc + Vector3(0.85, -0.35, 0.3), moss, Vector3(1.0, 0.75, 1.0), 4, 7)
	return root


static func build_rubble_pile(scale_val: float = 1.0) -> Node3D:
	var root := Node3D.new()
	var conc := make_cel_material(Color(0.46, 0.45, 0.42), 0.94, Color.BLACK, 0.0, 0.02)
	var dark_conc := make_cel_material(Color(0.32, 0.31, 0.3), 0.95, Color.BLACK, 0.0, 0.018)
	var rebar := make_cel_material(Color(0.52, 0.28, 0.18), 0.72, Color.BLACK, 0.0, 0.008)

	# Irregular angled concrete chunks & boulders
	add_sphere(root, 0.85, Vector3(0.0, 0.18, 0.0), conc, Vector3(1.25, 0.48, 0.95), 3, 6)
	add_wedge(root, Vector3(1.1, 0.52, 0.95), Vector3(0.65, 0.28, 0.35), dark_conc, Vector3(-0.18, 1.1, 0.16), 0.3)
	add_sphere(root, 0.56, Vector3(-0.55, 0.2, -0.45), dark_conc, Vector3(1.1, 0.55, 0.9), 3, 6)
	add_wedge(root, Vector3(0.75, 0.36, 0.65), Vector3(0.15, 0.48, -0.1), conc, Vector3(-0.18, 0.2, 0.2), 0.65)
	# Exposed rusty rebar rods poking out
	add_cyl(root, 0.025, 0.025, 1.35, Vector3(0.4, 0.75, 0.05), rebar, 5, Vector3(0.45, 0.0, -0.68))
	add_cyl(root, 0.025, 0.025, 1.05, Vector3(-0.28, 0.62, 0.22), rebar, 5, Vector3(-0.5, 0.0, 0.55))
	root.scale = Vector3.ONE * scale_val
	return root


static func build_water_tower() -> Node3D:
	var root := Node3D.new()
	var steel := make_cel_material(Color(0.26, 0.28, 0.3), 0.7, Color.BLACK, 0.0, 0.02)
	var tank := make_cel_material(Color(0.48, 0.38, 0.31), 0.84, Color.BLACK, 0.0, 0.024)
	var roof := make_cel_material(Color(0.32, 0.3, 0.28), 0.8, Color.BLACK, 0.0, 0.02)
	# Slanted legs + cross braces
	for lx: float in [-1.05, 1.05]:
		for lz: float in [-1.05, 1.05]:
			add_cyl(root, 0.09, 0.12, 3.7, Vector3(lx, 1.8, lz), steel, 6, Vector3(-lz * 0.06, 0.0, lx * 0.06))
	add_box(root, Vector3(2.3, 0.14, 0.14), Vector3(0.0, 1.6, 1.05), steel)
	add_box(root, Vector3(2.3, 0.14, 0.14), Vector3(0.0, 1.6, -1.05), steel)
	add_box(root, Vector3(0.14, 0.14, 2.3), Vector3(1.05, 1.6, 0.0), steel)
	add_box(root, Vector3(0.14, 0.14, 2.3), Vector3(-1.05, 1.6, 0.0), steel)
	# Rounded catwalk deck + barrel tank + hoop bands + conical roof
	add_cyl(root, 1.85, 1.85, 0.22, Vector3(0.0, 3.65, 0.0), steel, 12)
	add_cyl(root, 1.4, 1.48, 2.9, Vector3(0.0, 5.2, 0.0), tank, 12)
	for hy: float in [4.4, 5.2, 6.0]:
		add_torus(root, 1.38, 1.5, Vector3(0.0, hy, 0.0), steel, 12, 4)
	add_cyl(root, 0.16, 1.72, 1.3, Vector3(0.0, 7.25, 0.0), roof, 12)
	add_sphere(root, 0.18, Vector3(0.0, 7.9, 0.0), steel, Vector3.ONE, 4, 6)
	return root


static func build_billboard(variant: int = 0) -> Node3D:
	var root := Node3D.new()
	var steel := make_cel_material(Color(0.22, 0.24, 0.27), 0.65, Color.BLACK, 0.0, 0.022)
	var board_palettes: Array[Color] = [
		Color(0.82, 0.36, 0.2),
		Color(0.22, 0.44, 0.56),
		Color(0.76, 0.62, 0.22),
	]
	var face_col: Color = board_palettes[absi(variant) % board_palettes.size()]
	var face := make_cel_material(face_col, 0.82, Color.BLACK, 0.0, 0.02)
	var accent := make_cel_material(Color(0.92, 0.9, 0.84), 0.78, Color.BLACK, 0.0, 0.01)
	var lamp := make_cel_material(Color(1.0, 0.86, 0.55), 0.1, Color(1.0, 0.82, 0.45), 1.2, 0.0)

	add_tapered_limb(root, 0.2, 0.26, 6.2, Vector3(-2.4, 3.1, 0.0), steel, 8, Vector3.ZERO, false, false)
	add_tapered_limb(root, 0.2, 0.26, 6.2, Vector3(2.4, 3.1, 0.0), steel, 8, Vector3.ZERO, false, false)
	add_box(root, Vector3(8.0, 0.2, 1.1), Vector3(0.0, 5.15, 0.55), steel)
	add_box(root, Vector3(8.4, 3.6, 0.32), Vector3(0.0, 7.05, 0.0), steel)
	add_box(root, Vector3(7.9, 3.1, 0.38), Vector3(0.0, 7.05, 0.04), face)
	add_box(root, Vector3(5.0, 0.72, 0.42), Vector3(-0.8, 7.45, 0.06), accent)
	add_box(root, Vector3(3.4, 0.38, 0.42), Vector3(-1.6, 6.55, 0.06), accent)
	for lx: float in [-2.6, 0.0, 2.6]:
		add_sphere(root, 0.16, Vector3(lx, 5.2, 0.92), lamp, Vector3(1.1, 0.5, 1.4), 4, 6)
	return root


static func build_ac_unit() -> Node3D:
	var root := Node3D.new()
	var body := make_cel_material(Color(0.58, 0.6, 0.62), 0.76, Color.BLACK, 0.0, 0.018)
	var vent := make_cel_material(Color(0.16, 0.18, 0.2), 0.85, Color.BLACK, 0.0, 0.01)
	add_box(root, Vector3(1.48, 0.88, 1.18), Vector3(0.0, 0.46, 0.0), body)
	add_torus(root, 0.32, 0.44, Vector3(-0.22, 0.92, 0.0), vent, 10, 4)
	add_cyl(root, 0.34, 0.34, 0.05, Vector3(-0.22, 0.9, 0.0), vent, 10)
	add_box(root, Vector3(0.42, 0.58, 0.08), Vector3(0.48, 0.46, -0.6), vent)
	add_cyl(root, 0.05, 0.05, 0.48, Vector3(0.76, 0.28, 0.22), vent, 6, Vector3(0.0, 0.0, PI * 0.5))
	return root


static func build_traffic_cone() -> Node3D:
	var root := Node3D.new()
	var orange := make_cel_material(Color(0.96, 0.4, 0.12), 0.62, Color.BLACK, 0.0, 0.014)
	var white := make_cel_material(Color(0.92, 0.92, 0.92), 0.45, Color(0.85, 0.85, 0.85), 0.25, 0.0)
	var base := make_cel_material(Color(0.12, 0.12, 0.14), 0.9, Color.BLACK, 0.0, 0.012)
	add_box(root, Vector3(0.48, 0.06, 0.48), Vector3(0.0, 0.03, 0.0), base)
	add_tapered_limb(root, 0.045, 0.18, 0.62, Vector3(0.0, 0.36, 0.0), orange, 10, Vector3.ZERO, true, false)
	add_cyl(root, 0.112, 0.138, 0.11, Vector3(0.0, 0.4, 0.0), white, 10)
	return root


static func build_shop_awning(width: float = 5.0, color: Color = Color(0.72, 0.22, 0.18)) -> Node3D:
	var root := Node3D.new()
	var main_mat := make_cel_material(color, 0.82, Color.BLACK, 0.0, 0.018)
	var stripe_mat := make_cel_material(Color(0.9, 0.86, 0.78), 0.85, Color.BLACK, 0.0, 0.01)
	add_box(root, Vector3(width, 0.16, 1.55), Vector3(0.0, 0.0, 0.75), main_mat, Vector3(0.32, 0.0, 0.0))
	add_capsule(root, 0.085, width, Vector3(0.0, -0.24, 1.48), main_mat, 6, 2, Vector3(0.0, 0.0, PI * 0.5))
	var stripe_count: int = maxi(2, int(width / 1.1))
	for i: int in range(stripe_count):
		if i % 2 == 0:
			var sx: float = -width * 0.5 + (float(i) + 0.5) * (width / float(stripe_count))
			add_box(root, Vector3(width / float(stripe_count) * 0.85, 0.18, 1.56), Vector3(sx, 0.0, 0.75), stripe_mat, Vector3(0.32, 0.0, 0.0))
	return root


static func build_oil_drum(color: Color = Color(0.68, 0.22, 0.18), tipped: bool = false) -> Node3D:
	var root := Node3D.new()
	var drum_mat := make_cel_material(color, 0.62, Color.BLACK, 0.0, 0.018, Color(0.55, 0.5, 0.45), 0.2, 0.35)
	var rib_mat := make_cel_material(color.darkened(0.28), 0.68, Color.BLACK, 0.0, 0.01, Color.BLACK, 0.0, 0.4)
	var pivot := Node3D.new()
	root.add_child(pivot)
	add_cyl(pivot, 0.36, 0.36, 1.08, Vector3(0.0, 0.54, 0.0), drum_mat, 12)
	add_torus(pivot, 0.32, 0.39, Vector3(0.0, 0.04, 0.0), rib_mat, 12, 4)
	add_torus(pivot, 0.32, 0.39, Vector3(0.0, 0.3, 0.0), rib_mat, 12, 4)
	add_torus(pivot, 0.32, 0.39, Vector3(0.0, 0.78, 0.0), rib_mat, 12, 4)
	add_torus(pivot, 0.32, 0.39, Vector3(0.0, 1.05, 0.0), rib_mat, 12, 4)
	add_cyl(pivot, 0.05, 0.05, 0.05, Vector3(0.14, 1.09, 0.06), rib_mat, 6)
	if tipped:
		pivot.position = Vector3(0.0, 0.36, 0.0)
		pivot.rotation = Vector3(PI * 0.5, 0.4, 0.0)
	return root


# ---------------------------------------------------------------------------
# Buildings & Landmarks (preserving v0.2.0 facade textures & pylon at x=-13.2!)
# ---------------------------------------------------------------------------

static func build_gas_station() -> Node3D:
	var root := Node3D.new()
	var wall := make_cel_material(Color(0.64, 0.6, 0.53), 0.88, Color.BLACK, 0.0, 0.025)
	var trim := make_cel_material(Color(0.78, 0.32, 0.18), 0.72, Color.BLACK, 0.0, 0.02)
	var wood := make_cel_material(Color(0.48, 0.34, 0.21), 0.9, Color.BLACK, 0.0, 0.02)
	var metal := make_cel_material(Color(0.26, 0.28, 0.32), 0.62, Color.BLACK, 0.0, 0.02)
	var glass := make_cel_material(Color(0.18, 0.26, 0.32), 0.2, Color(0.95, 0.72, 0.34), 0.35, 0.012)
	var screen_glow := make_cel_material(Color(0.32, 0.92, 0.55), 0.1, Color(0.25, 0.9, 0.48), 1.15, 0.0)
	var bollard := make_cel_material(Color(0.92, 0.7, 0.16), 0.65, Color.BLACK, 0.0, 0.014)
	var curb := make_cel_material(Color(0.46, 0.46, 0.48), 0.9, Color.BLACK, 0.0, 0.018)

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
		add_box(root, Vector3(2.2, 0.08, 0.7), Vector3(lx, 4.1, 1.2), make_cel_material(Color(1.0, 0.88, 0.62), 0.1, Color(1.0, 0.82, 0.45), 1.25, 0.0))
	for px: float in [-10.8, -1.2]:
		for pz: float in [-1.8, 4.2]:
			add_box(root, Vector3(0.46, 4.4, 0.46), Vector3(px, 2.2, pz), metal, Vector3.ZERO, true)
			var bx: float = px + (0.65 if px < -6.0 else -0.65)
			var bz: float = pz + (0.65 if pz < 1.2 else -0.65)
			add_tapered_limb(root, 0.11, 0.13, 0.9, Vector3(bx, 0.45, bz), bollard, 8, Vector3.ZERO, true, false)

	# Fuel island curb & sculpted pumps (display glow, canopy cap, hose nozzle)
	add_box(root, Vector3(7.4, 0.18, 2.1), Vector3(-6.0, 0.09, 1.2), curb)
	for fx: float in [-8.0, -4.0]:
		add_box(root, Vector3(0.95, 1.75, 0.64), Vector3(fx, 0.96, 1.2), trim, Vector3.ZERO, true)
		add_capsule(root, 0.12, 0.98, Vector3(fx, 1.88, 1.2), metal, 8, 2, Vector3(0.0, 0.0, PI * 0.5)).scale = Vector3(1.0, 1.0, 3.0)
		add_box(root, Vector3(0.62, 0.36, 0.68), Vector3(fx, 1.38, 1.2), screen_glow)
		add_capsule(root, 0.06, 0.56, Vector3(fx + 0.56, 1.02, 1.2), metal, 6, 2)

	# Barricades (iconic concept art look)
	for i: int in range(4):
		add_box(root, Vector3(2.8, 0.22, 0.14), Vector3(-1.4, 0.5 + float(i) * 0.42, -3.55), wood, Vector3(0.0, 0.0, 0.08 * (float(i) - 1.5)), true)

	# Glowing "GAS" canopy sign + tall roadside pylon sign preserved cleanly at far-left x = -13.2!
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
			var wall := make_facade_material(Color(0.64, 0.67, 0.7), 0.3, true, 2)
			var accent := make_cel_material(Color(0.46, 0.5, 0.54), 0.84, Color.BLACK, 0.0, 0.022)
			var red := make_cel_material(Color(0.76, 0.16, 0.16), 0.42, Color(0.84, 0.14, 0.14), 0.82, 0.0)
			add_box(root, Vector3(18.0, 14.0, 14.0), Vector3(0.0, 7.0, 0.0), wall, Vector3.ZERO, true)
			add_box(root, Vector3(18.6, 0.7, 14.6), Vector3(0.0, 14.1, 0.0), accent)
			add_box(root, Vector3(10.0, 4.2, 5.2), Vector3(0.0, 2.1, 9.2), accent, Vector3.ZERO, true)
			var h_awn := build_shop_awning(8.4, Color(0.68, 0.18, 0.16))
			h_awn.position = Vector3(0.0, 3.85, 11.7)
			root.add_child(h_awn)
			for px: float in [-3.8, 3.8]:
				add_cyl(root, 0.22, 0.26, 3.8, Vector3(px, 1.9, 13.0), accent, 8)
			add_box(root, Vector3(1.15, 3.8, 0.32), Vector3(0.0, 11.2, 7.18), red)
			add_box(root, Vector3(3.8, 1.15, 0.32), Vector3(0.0, 11.2, 7.18), red)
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
			var wall := make_facade_material(Color(0.32, 0.37, 0.45), 0.26, false, 3)
			var dark := make_cel_material(Color(0.18, 0.22, 0.28), 0.8, Color.BLACK, 0.0, 0.022)
			var blue_trim := make_cel_material(Color(0.16, 0.38, 0.68), 0.52, Color(0.14, 0.38, 0.72), 0.42, 0.016)
			var blue := make_cel_material(Color(0.18, 0.48, 0.86), 0.28, Color(0.16, 0.46, 0.88), 0.85, 0.0)
			var red := make_cel_material(Color(0.86, 0.18, 0.16), 0.28, Color(0.88, 0.16, 0.12), 0.82, 0.0)
			add_box(root, Vector3(16.0, 10.0, 13.0), Vector3(0.0, 5.0, 0.0), wall, Vector3.ZERO, true)
			add_box(root, Vector3(16.6, 0.7, 13.6), Vector3(0.0, 10.2, 0.0), blue_trim)
			add_box(root, Vector3(7.4, 3.6, 3.2), Vector3(0.0, 1.8, 7.8), dark, Vector3.ZERO, true)
			add_box(root, Vector3(7.8, 0.35, 3.6), Vector3(0.0, 3.7, 7.8), blue_trim)
			for bx: float in [-3.2, -1.6, 1.6, 3.2]:
				add_tapered_limb(root, 0.14, 0.18, 1.0, Vector3(bx, 0.5, 10.2), dark, 8, Vector3.ZERO, true, false)
			var ac := build_ac_unit()
			ac.position = Vector3(-4.2, 10.55, -2.0)
			root.add_child(ac)
			add_capsule(root, 0.22, 1.0, Vector3(-2.4, 10.8, 5.8), red, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
			add_capsule(root, 0.22, 1.0, Vector3(2.4, 10.8, 5.8), blue, 8, 2, Vector3(0.0, 0.0, PI * 0.5))

		"overpass":
			var conc := make_cel_material(Color(0.45, 0.44, 0.42), 0.9, Color.BLACK, 0.0, 0.028)
			var rail := make_cel_material(Color(0.54, 0.52, 0.49), 0.88, Color.BLACK, 0.0, 0.02)
			var rebar := make_cel_material(Color(0.56, 0.28, 0.18), 0.72, Color.BLACK, 0.0, 0.008)
			add_box(root, Vector3(12.0, 1.4, 24.0), Vector3(0.0, 7.2, -16.0), conc, Vector3(0.08, 0.0, 0.0), true)
			add_box(root, Vector3(0.65, 1.1, 24.0), Vector3(-5.65, 8.2, -16.0), rail, Vector3(0.08, 0.0, 0.0))
			add_box(root, Vector3(0.65, 1.1, 24.0), Vector3(5.65, 8.2, -16.0), rail, Vector3(0.08, 0.0, 0.0))
			add_box(root, Vector3(12.0, 1.4, 22.0), Vector3(0.0, 7.0, 16.0), conc, Vector3(-0.1, 0.0, 0.0), true)
			add_box(root, Vector3(0.65, 1.1, 22.0), Vector3(-5.65, 8.0, 16.0), rail, Vector3(-0.1, 0.0, 0.0))
			add_box(root, Vector3(0.65, 1.1, 22.0), Vector3(5.65, 8.0, 16.0), rail, Vector3(-0.1, 0.0, 0.0))
			for rx: float in [-3.5, -1.2, 1.2, 3.5]:
				add_cyl(root, 0.05, 0.05, 1.8, Vector3(rx, 6.2, -4.1), rebar, 5, Vector3(PI * 0.45, 0.0, 0.0))
				add_cyl(root, 0.05, 0.05, 1.6, Vector3(rx, 5.9, 5.1), rebar, 5, Vector3(PI * 0.55, 0.0, 0.0))
			for pz: float in [-22.0, -8.0, 8.0, 22.0]:
				add_cyl(root, 1.1, 1.25, 7.2, Vector3(-3.8, 3.6, pz), conc, 8)
				add_cyl(root, 1.1, 1.25, 7.2, Vector3(3.8, 3.6, pz), conc, 8)
				add_box(root, Vector3(10.6, 0.85, 2.5), Vector3(0.0, 6.5, pz), rail)
			add_box(root, Vector3(10.0, 1.0, 12.0), Vector3(0.0, 3.0, 0.0), conc, Vector3(0.36, 0.0, 0.0), true)
			var rp1 := build_rubble_pile(1.4)
			rp1.position = Vector3(-4.6, 0.0, 0.5)
			root.add_child(rp1)
			var rp2 := build_rubble_pile(1.25)
			rp2.position = Vector3(4.8, 0.0, -1.2)
			root.add_child(rp2)

		"radio_tower":
			var steel := make_cel_material(Color(0.72, 0.28, 0.22), 0.62, Color.BLACK, 0.0, 0.02)
			var fence := make_cel_material(Color(0.28, 0.3, 0.34), 0.65, Color.BLACK, 0.0, 0.014)
			var base := make_cel_material(Color(0.38, 0.39, 0.42), 0.85, Color.BLACK, 0.0, 0.024)
			var beacon := make_cel_material(Color(1.0, 0.16, 0.12), 0.1, Color(1.0, 0.15, 0.1), 1.35, 0.0)
			add_box(root, Vector3(8.0, 4.0, 8.0), Vector3(0.0, 2.0, 0.0), base, Vector3.ZERO, true)
			add_box(root, Vector3(1.5, 2.5, 0.16), Vector3(0.0, 1.25, 4.05), fence)
			var ac := build_ac_unit()
			ac.position = Vector3(-2.6, 4.0, -2.2)
			root.add_child(ac)
			for fx: float in [-7.5, 7.5]:
				for fz: float in [-7.5, 7.5]:
					add_cyl(root, 0.12, 0.12, 2.8, Vector3(fx, 1.4, fz), fence, 6)
			add_box(root, Vector3(15.0, 0.12, 0.12), Vector3(0.0, 2.65, -7.5), fence)
			add_box(root, Vector3(0.12, 0.12, 15.0), Vector3(-7.5, 2.65, 0.0), fence)
			add_box(root, Vector3(0.12, 0.12, 15.0), Vector3(7.5, 2.65, 0.0), fence)
			add_cyl(root, 0.35, 1.85, 28.0, Vector3(0.0, 18.0, 0.0), steel, 4)
			for tier: int in range(4):
				var ty: float = 9.0 + float(tier) * 5.8
				var tw: float = 3.2 - float(tier) * 0.52
				add_box(root, Vector3(tw, 0.22, tw), Vector3(0.0, ty, 0.0), fence)
			add_cyl(root, 0.9, 0.2, 0.45, Vector3(1.3, 22.0, 0.0), base, 10, Vector3(0.0, 0.0, -PI * 0.5))
			add_cyl(root, 0.75, 0.18, 0.4, Vector3(-1.1, 25.0, 0.0), base, 10, Vector3(0.0, 0.0, PI * 0.5))
			add_sphere(root, 0.72, Vector3(0.0, 32.5, 0.0), beacon, Vector3.ONE, 5, 10)
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.18, 0.12)
			l.light_energy = 5.0
			l.omni_range = 30.0
			l.position = Vector3(0.0, 32.5, 0.0)
			root.add_child(l)

		"extraction":
			var pad := make_cel_material(Color(0.24, 0.26, 0.3), 0.88, Color.BLACK, 0.0, 0.018)
			var ring := make_cel_material(Color(0.22, 0.95, 0.48), 0.18, Color(0.2, 1.0, 0.45), 1.3, 0.0)
			var yellow := make_cel_material(Color(0.95, 0.78, 0.2), 0.65, Color.BLACK, 0.0, 0.0)
			var wood := make_cel_material(Color(0.46, 0.34, 0.22), 0.86, Color.BLACK, 0.0, 0.018)
			add_cyl(root, 10.2, 10.6, 0.38, Vector3(0.0, 0.19, 0.0), pad, 24)
			add_box(root, Vector3(1.15, 0.16, 5.6), Vector3(-1.85, 0.39, 0.0), ring)
			add_box(root, Vector3(1.15, 0.16, 5.6), Vector3(1.85, 0.39, 0.0), ring)
			add_box(root, Vector3(4.3, 0.16, 1.15), Vector3(0.0, 0.39, 0.0), ring)
			for i: int in range(8):
				var a: float = (TAU / 8.0) * float(i)
				var pos := Vector3(cos(a) * 8.6, 0.4, sin(a) * 8.6)
				add_box(root, Vector3(1.4, 0.08, 0.45), pos, yellow, Vector3(0.0, -a, 0.0))
			for i: int in range(4):
				var a: float = (TAU / 4.0) * float(i) + PI * 0.25
				var spos := Vector3(cos(a) * 9.2, 0.0, sin(a) * 9.2)
				add_tapered_limb(root, 0.14, 0.2, 1.25, spos + Vector3(0.0, 0.62, 0.0), pad, 8, Vector3.ZERO, false, false)
				add_sphere(root, 0.26, spos + Vector3(0.0, 1.32, 0.0), ring, Vector3.ONE, 4, 8)
			add_box(root, Vector3(1.4, 1.0, 1.4), Vector3(-9.4, 0.5, -5.2), wood, Vector3(0.0, 0.2, 0.0), true)
			add_box(root, Vector3(1.1, 0.85, 1.1), Vector3(-9.2, 1.42, -5.1), wood, Vector3(0.0, -0.3, 0.0))
			add_cyl(root, 0.08, 0.12, 5.2, Vector3(9.6, 2.6, -5.2), pad, 8)
			add_tapered_limb(root, 0.12, 0.36, 1.5, Vector3(10.35, 4.95, -5.2), ring, 8, Vector3(0.0, 0.0, -PI * 0.46), false, false)

			var beacon := OmniLight3D.new()
			beacon.light_color = Color(0.25, 1.0, 0.5)
			beacon.light_energy = 5.0
			beacon.omni_range = 26.0
			beacon.position = Vector3(0.0, 4.2, 0.0)
			root.add_child(beacon)
	return root
