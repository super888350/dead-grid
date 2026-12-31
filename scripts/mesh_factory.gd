class_name MeshFactory
extends RefCounted
## Procedural sculpted low-poly 3D mesh & material factory with comic ink outlines.
## Uses tapered limbs, capsules, spheres, and wedges for expressive stylized silhouettes.
## Models can be swapped cleanly with imported .glb packs later.

const CEL_SHADER := preload("res://shaders/cel_toon.gdshader")
const OUTLINE_SHADER := preload("res://shaders/ink_outline.gdshader")
const WET_ROAD_SHADER := preload("res://shaders/wet_road.gdshader")
const SAKURA_SHADER_PATH: String = "res://shaders/sakura_foliage.gdshader"

const TEX_FACADE_A: String = "res://assets/textures/anime/facade_tokyo_a.png"
const TEX_FACADE_B: String = "res://assets/textures/anime/facade_tokyo_b.png"
const TEX_KONBINI: String = "res://assets/textures/anime/facade_konbini.png"
const TEX_VENDING_RED: String = "res://assets/textures/anime/vending_red.png"
const TEX_VENDING_BLUE: String = "res://assets/textures/anime/vending_blue.png"
const TEX_SAKURA_BARK: String = "res://assets/textures/anime/sakura_bark.png"
const TEX_SAKURA_CANOPY: String = "res://assets/textures/anime/sakura_canopy.png"
const TEX_GRASS_TUFT: String = "res://assets/textures/anime/grass_tuft.png"
const TEX_BILLBOARD_TOKYO: String = "res://assets/textures/anime/billboard_tokyo.png"
const TEX_BUS_SIDE: String = "res://assets/textures/anime/bus_side.png"

static var _outline_mat_cache: Dictionary = {}
static var _flash_mat_cache: Dictionary = {}
static var _facade_mat_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _sakura_shader_cache: Shader = null
static var _road_mat: ShaderMaterial = null
static var outlines_enabled: bool = true

# Shared low-poly particle mesh cache (avoids allocating new BoxMesh per puff)
static var _particle_box_sm: BoxMesh = null
static var _particle_box_md: BoxMesh = null


static func _load_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Texture2D:
			var tex := res as Texture2D
			_tex_cache[path] = tex
			return tex
	_tex_cache[path] = null
	return null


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
		# Dark plum-espresso anime ink (softer & richer than harsh pure black)
		mat.set_shader_parameter("outline_color", Color(0.11, 0.08, 0.14, 1.0))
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
	roughness: float = 0.72,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0,
	outline_thickness: float = 0.024,
	rim_color: Color = Color(1.0, 0.82, 0.7),
	rim_strength: float = 0.26,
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
		# Subtle clean outline so low-poly forms read hand-inked without jagged cracks
		mat.next_pass = get_outline_material(minf(outline_thickness * 0.45, 0.013))
	return mat


static func make_textured_cel_material(
	tex_path: String,
	fallback_col: Color,
	roughness: float = 0.72,
	outline_thickness: float = 0.016,
	uv_scale: Vector2 = Vector2.ONE,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0
) -> ShaderMaterial:
	var tex: Texture2D = _load_tex(tex_path)
	var mat := make_cel_material(Color.WHITE if tex != null else fallback_col, roughness, emission, emission_energy, outline_thickness)
	if tex != null:
		mat.set_shader_parameter("albedo_tex", tex)
		mat.set_shader_parameter("use_texture", 1.0)
		mat.set_shader_parameter("uv_scale", uv_scale)
	return mat


static func make_sakura_foliage_material(use_cutout: bool = false, light_tint: bool = false) -> Material:
	if _sakura_shader_cache == null and ResourceLoader.exists(SAKURA_SHADER_PATH):
		var sr: Resource = load(SAKURA_SHADER_PATH)
		if sr is Shader:
			_sakura_shader_cache = sr as Shader
	if _sakura_shader_cache != null:
		var mat := ShaderMaterial.new()
		mat.shader = _sakura_shader_cache
		var tex: Texture2D = _load_tex(TEX_SAKURA_CANOPY) if use_cutout else null
		mat.set_shader_parameter("use_texture", 1.0 if tex != null else 0.0)
		if tex != null:
			mat.set_shader_parameter("albedo_tex", tex)
		mat.set_shader_parameter("alpha_scissor", 0.36)
		mat.set_shader_parameter("color_tip", Color(0.99, 0.55, 0.72) if light_tint else Color(0.94, 0.46, 0.66))
		mat.set_shader_parameter("color_base", Color(0.75, 0.27, 0.46) if light_tint else Color(0.68, 0.22, 0.42))
		mat.set_shader_parameter("shadow_tint", Color(0.48, 0.28, 0.56))
		mat.set_shader_parameter("sss_color", Color(0.96, 0.54, 0.64))
		mat.set_shader_parameter("sss_strength", 0.18)
		mat.set_shader_parameter("sway_strength", 0.14 if use_cutout else 0.08)
		mat.set_shader_parameter("emission_energy", 0.08 if light_tint else 0.05)
		return mat
	return make_cel_material(Color(0.95, 0.52, 0.68) if light_tint else Color(0.84, 0.38, 0.56), 0.8, Color(0.85, 0.38, 0.56), 0.06, 0.0)


static func make_facade_material(base_col: Color, lit_chance: float = 0.28, warm_tint: bool = true, seed_val: int = 1) -> StandardMaterial3D:
	var key: String = "anime_%d_%d_%d_%d_%d" % [int(base_col.r * 20.0), int(base_col.g * 20.0), int(base_col.b * 20.0), 1 if warm_tint else 0, seed_val % 4]
	if _facade_mat_cache.has(key):
		return _facade_mat_cache[key] as StandardMaterial3D

	# Prefer painterly Style 4 anime Tokyo facades when imported!
	var tex_path: String = TEX_FACADE_A if warm_tint else TEX_FACADE_B
	var anime_tex: Texture2D = _load_tex(tex_path)
	if anime_tex != null:
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = anime_tex
		mat.albedo_color = Color(
			clampf(0.84 + base_col.r * 0.28, 0.74, 1.08),
			clampf(0.84 + base_col.g * 0.24, 0.74, 1.05),
			clampf(0.86 + base_col.b * 0.24, 0.76, 1.06),
			1.0
		)
		mat.roughness = 0.78
		mat.metallic = 0.04
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = false
		mat.uv1_scale = Vector3(0.085, 0.085, 0.085)
		_facade_mat_cache[key] = mat
		return mat

	# Procedural fallback if texture missing
	var w: int = 128
	var h: int = 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var em_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 9973 + 17
	for y: int in range(h):
		var vy: float = float(y) / float(h)
		var grime: float = 0.78 + vy * 0.22
		for x: int in range(w):
			var n: float = rng.randf_range(-0.04, 0.04)
			var panel: float = -0.05 if (y % 32 == 0 or x % 32 == 0) else 0.0
			img.set_pixel(x, y, Color(clampf(base_col.r * grime + n + panel, 0.04, 1.0), clampf(base_col.g * grime + n + panel, 0.04, 1.0), clampf(base_col.b * grime + n + panel, 0.04, 1.0), 1.0))
			em_img.set_pixel(x, y, Color.BLACK)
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
			var win_col: Color = (Color(0.95, 0.76, 0.42) if warm_tint else Color(0.55, 0.82, 0.96)) if is_lit else Color(0.18, 0.22, 0.34)
			var em_col: Color = win_col * 0.55 if is_lit else Color.BLACK
			for yy: int in range(wy0 - 2, wy1 + 2):
				for xx: int in range(wx0 - 2, wx1 + 2):
					if xx < wx0 or xx >= wx1 or yy < wy0 or yy >= wy1:
						img.set_pixel(clampi(xx, 0, w - 1), clampi(yy, 0, h - 1), base_col.darkened(0.38))
					else:
						img.set_pixel(xx, yy, win_col)
						em_img.set_pixel(xx, yy, em_col)
	var fb_mat := StandardMaterial3D.new()
	fb_mat.albedo_texture = ImageTexture.create_from_image(img)
	fb_mat.roughness = 0.82
	fb_mat.emission_enabled = true
	fb_mat.emission_texture = ImageTexture.create_from_image(em_img)
	fb_mat.emission_energy_multiplier = 0.75
	fb_mat.uv1_triplanar = true
	fb_mat.uv1_scale = Vector3(0.09, 0.09, 0.09)
	_facade_mat_cache[key] = fb_mat
	return fb_mat


static func get_road_material() -> ShaderMaterial:
	if _road_mat == null:
		_road_mat = ShaderMaterial.new()
		_road_mat.shader = WET_ROAD_SHADER
	return _road_mat


static func add_textured_quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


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

static func _add_dark_aura_wisps(parent: Node3D, amount: int = 8, height_span: float = 1.6, radius: float = 0.42) -> CPUParticles3D:
	## Subtle dark-violet/magenta aura wisps for elite anime-infected zombies (low count for Android FPS).
	var p := CPUParticles3D.new()
	p.name = "DarkAuraWisps"
	p.amount = amount
	p.lifetime = 0.95
	p.preprocess = 0.4
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(radius, height_span * 0.35, radius)
	p.position = Vector3(0.0, height_span * 0.55, 0.0)
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 32.0
	p.initial_velocity_min = 0.35
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0.0, 0.8, 0.0)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.45
	p.mesh = get_particle_box_mesh(false)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.58, 0.18, 0.85, 0.52)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.material_override = mat
	p.emitting = true
	parent.add_child(p)
	return p


static func build_survivor_rig() -> Dictionary:
	var root := Node3D.new()
	root.name = "SurvivorVisual"

	# Style 4 Anime Hero palette (Genshin Impact x Highschool of the Dead)
	var skin := make_cel_material(Color(0.95, 0.78, 0.66), 0.62, Color.BLACK, 0.0, 0.018, Color(1.0, 0.84, 0.72), 0.32)
	var undershirt := make_cel_material(Color(0.9, 0.87, 0.83), 0.78, Color.BLACK, 0.0, 0.016)
	var jacket := make_cel_material(Color(0.28, 0.38, 0.32), 0.74, Color.BLACK, 0.0, 0.02, Color(1.0, 0.84, 0.68), 0.34)
	var jacket_dark := make_cel_material(Color(0.18, 0.25, 0.22), 0.78, Color.BLACK, 0.0, 0.016)
	var leather := make_cel_material(Color(0.24, 0.15, 0.12), 0.62, Color.BLACK, 0.0, 0.014)
	var pants := make_cel_material(Color(0.2, 0.22, 0.28), 0.82, Color.BLACK, 0.0, 0.018)
	var boot_mat := make_cel_material(Color(0.15, 0.12, 0.13), 0.68, Color.BLACK, 0.0, 0.016)
	var pack_mat := make_cel_material(Color(0.32, 0.36, 0.26), 0.78, Color.BLACK, 0.0, 0.018)
	var bedroll_mat := make_cel_material(Color(0.68, 0.44, 0.28), 0.82, Color.BLACK, 0.0, 0.016)
	var scarf_mat := make_cel_material(Color(0.86, 0.14, 0.2), 0.68, Color(0.75, 0.08, 0.12), 0.22, 0.016, Color(1.0, 0.62, 0.56), 0.36)
	var scarf_tip_mat := make_cel_material(Color(0.96, 0.22, 0.26), 0.65, Color(0.85, 0.12, 0.16), 0.28, 0.014, Color(1.0, 0.68, 0.62), 0.38)
	var hair_mat := make_cel_material(Color(0.18, 0.12, 0.1), 0.52, Color.BLACK, 0.0, 0.016, Color(0.95, 0.72, 0.58), 0.34)
	var hair_hi_mat := make_cel_material(Color(0.38, 0.25, 0.19), 0.38, Color.BLACK, 0.0, 0.0, Color(1.0, 0.8, 0.66), 0.32)
	var eye_dark := make_cel_material(Color(0.1, 0.08, 0.12), 0.2, Color.BLACK, 0.0, 0.0)
	var eye_iris := make_cel_material(Color(0.62, 0.34, 0.16), 0.15, Color(0.45, 0.24, 0.1), 0.35, 0.0)
	var eye_white := make_cel_material(Color(0.98, 0.96, 0.96), 0.2, Color.BLACK, 0.0, 0.0)
	var brass := make_cel_material(Color(0.86, 0.68, 0.28), 0.3, Color.BLACK, 0.0, 0.01, Color(1.0, 0.88, 0.56), 0.35, 0.82)
	var cyan_led := make_cel_material(Color(0.24, 0.94, 1.0), 0.12, Color(0.18, 0.9, 1.0), 1.15, 0.0)
	var metal := make_cel_material(Color(0.62, 0.66, 0.72), 0.3, Color.BLACK, 0.0, 0.01, Color(0.86, 0.9, 1.0), 0.32, 0.82)

	# Hip-pivoted tapered anime legs w/ laced combat boots (sole cleanly at y=0.0!)
	var leg_l := add_sphere(root, 0.09, Vector3(-0.13, 0.74, 0.0), pants, Vector3(0.98, 1.0, 1.02), 5, 8)
	add_tapered_limb(leg_l, 0.092, 0.072, 0.36, Vector3(0.0, -0.18, 0.0), pants, 8, Vector3.ZERO, false, true)
	add_tapered_limb(leg_l, 0.07, 0.056, 0.3, Vector3(0.0, -0.49, 0.0), pants, 8, Vector3.ZERO, false, false)
	add_sphere(leg_l, 0.068, Vector3(0.0, -0.35, -0.048), jacket_dark, Vector3(0.9, 1.0, 0.62), 4, 8)
	add_capsule(leg_l, 0.064, 0.16, Vector3(0.0, -0.63, 0.0), boot_mat, 8, 2)
	add_capsule(leg_l, 0.058, 0.21, Vector3(0.0, -0.68, -0.06), boot_mat, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

	var leg_r := add_sphere(root, 0.09, Vector3(0.13, 0.74, 0.0), pants, Vector3(0.98, 1.0, 1.02), 5, 8)
	add_tapered_limb(leg_r, 0.092, 0.072, 0.36, Vector3(0.0, -0.18, 0.0), pants, 8, Vector3.ZERO, false, true)
	add_tapered_limb(leg_r, 0.07, 0.056, 0.3, Vector3(0.0, -0.49, 0.0), pants, 8, Vector3.ZERO, false, false)
	add_sphere(leg_r, 0.068, Vector3(0.0, -0.35, -0.048), jacket_dark, Vector3(0.9, 1.0, 0.62), 4, 8)
	# Thigh leather holster strap & sidearm sheath
	add_torus(leg_r, 0.068, 0.088, Vector3(0.0, -0.16, 0.0), leather, 8, 4)
	add_capsule(leg_r, 0.036, 0.15, Vector3(0.09, -0.18, -0.01), leather, 6, 2)
	add_capsule(leg_r, 0.064, 0.16, Vector3(0.0, -0.63, 0.0), boot_mat, 8, 2)
	add_capsule(leg_r, 0.058, 0.21, Vector3(0.0, -0.68, -0.06), boot_mat, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

	# Athletic slim anime pelvis + V-taper cropped olive-slate field jacket over cream tee
	add_sphere(root, 0.185, Vector3(0.0, 0.76, 0.0), pants, Vector3(1.12, 0.65, 0.76), 5, 10)
	var torso := add_tapered_limb(root, 0.24, 0.165, 0.56, Vector3(0.0, 1.06, 0.0), jacket, 10, Vector3.ZERO, true, false)
	torso.scale = Vector3(1.12, 1.0, 0.72)

	# Cream shirt V-panel peek + leather chest strap + brass belt buckle
	add_wedge(torso, Vector3(0.16, 0.34, 0.1), Vector3(0.0, 0.08, -0.22), undershirt, Vector3(PI, 0.0, 0.0), 0.5)
	add_capsule(torso, 0.025, 0.52, Vector3(-0.08, 0.02, -0.2), leather, 6, 2, Vector3(0.0, 0.0, 0.55))
	add_capsule(torso, 0.035, 0.1, Vector3(-0.14, 0.14, -0.18), jacket_dark, 6, 2)
	add_sphere(torso, 0.015, Vector3(-0.14, 0.19, -0.2), cyan_led, Vector3.ONE, 4, 6)
	# Popped anime jacket collar
	add_torus(torso, 0.11, 0.19, Vector3(0.0, 0.25, 0.0), jacket_dark, 10, 4)

	var belt_root := Node3D.new()
	belt_root.position = Vector3(0.0, 0.81, 0.0)
	root.add_child(belt_root)
	add_torus(belt_root, 0.145, 0.215, Vector3.ZERO, leather, 10, 5)
	add_box(belt_root, Vector3(0.09, 0.075, 0.045), Vector3(0.0, 0.0, -0.175), brass)
	add_capsule(belt_root, 0.038, 0.11, Vector3(-0.17, -0.02, -0.06), leather, 6, 2)

	# Iconic Crimson Anime Scarf Collar + 5 Chained Animated Flowing Ribbon Segments!
	var scarf_collar := add_torus(root, 0.11, 0.205, Vector3(0.0, 1.32, 0.0), scarf_mat, 12, 6, Vector3(0.14, 0.0, 0.0))
	scarf_collar.scale = Vector3(1.06, 0.85, 1.06)

	var scarf_segments: Array[Node3D] = []
	var seg_parent: Node3D = root
	var seg_widths: Array[float] = [0.16, 0.18, 0.16, 0.13, 0.09]
	var seg_lens: Array[float] = [0.22, 0.24, 0.24, 0.22, 0.2]
	for si: int in range(5):
		var pivot := Node3D.new()
		pivot.name = "ScarfSeg_%d" % si
		if si == 0:
			pivot.position = Vector3(0.07, 1.32, 0.16)
			pivot.rotation = Vector3(-0.42, 0.14, 0.06)
		else:
			pivot.position = Vector3(0.0, -seg_lens[si - 1] * 0.82, seg_lens[si - 1] * 0.35)
		seg_parent.add_child(pivot)
		var smat: Material = scarf_tip_mat if si >= 3 else scarf_mat
		var sw: float = seg_widths[si]
		var sl: float = seg_lens[si]
		add_box(pivot, Vector3(sw, sl, 0.028), Vector3(0.0, -sl * 0.42, sl * 0.18), smat, Vector3(-0.42, 0.0, 0.0))
		if si == 4:
			add_wedge(pivot, Vector3(sw * 0.9, 0.14, 0.028), Vector3(0.0, -sl * 0.88, sl * 0.36), smat, Vector3(PI - 0.42, 0.0, 0.0), 0.5)
		scarf_segments.append(pivot)
		seg_parent = pivot

	# Detailed Olive Survival Backpack w/ bedroll, canteen & brass straps
	var backpack := add_capsule(root, 0.16, 0.44, Vector3(0.0, 1.07, 0.22), pack_mat, 10, 3)
	backpack.scale = Vector3(1.16, 1.0, 0.66)
	add_capsule(root, 0.075, 0.16, Vector3(0.0, 0.96, 0.33), jacket_dark, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_box(root, Vector3(0.04, 0.04, 0.03), Vector3(-0.08, 1.12, 0.35), brass)
	add_box(root, Vector3(0.04, 0.04, 0.03), Vector3(0.08, 1.12, 0.35), brass)
	# Rounded bedroll on top w/ leather straps
	add_cyl(root, 0.076, 0.076, 0.4, Vector3(0.0, 1.31, 0.23), bedroll_mat, 10, Vector3(0.0, 0.0, PI * 0.5))
	add_torus(root, 0.064, 0.084, Vector3(-0.11, 1.31, 0.23), leather, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
	add_torus(root, 0.064, 0.084, Vector3(0.11, 1.31, 0.23), leather, 8, 4, Vector3(0.0, 0.0, PI * 0.5))
	# Side canteen
	add_capsule(root, 0.05, 0.16, Vector3(-0.22, 1.0, 0.22), metal, 8, 2)

	# Stylized Anime Head (~1:6.5 heroic ratio): NO bulky helmet! Expressive eyes + spiky dark-brown hair!
	var head := add_sphere(root, 0.188, Vector3(0.0, 1.56, -0.01), skin, Vector3(0.96, 1.06, 0.98), 7, 12)
	add_wedge(head, Vector3(0.04, 0.05, 0.05), Vector3(0.0, -0.018, -0.178), skin, Vector3(PI * 0.5, 0.0, 0.0), 0.5)
	# Anime expressive almond eyes + amber iris + white highlight + determined brows facing -Z
	for sx: float in [-1.0, 1.0]:
		add_box(head, Vector3(0.062, 0.048, 0.018), Vector3(sx * 0.064, 0.004, -0.174), eye_white)
		add_sphere(head, 0.025, Vector3(sx * 0.064, 0.002, -0.18), eye_iris, Vector3(0.9, 1.15, 0.45), 4, 8)
		add_sphere(head, 0.014, Vector3(sx * 0.064, 0.004, -0.186), eye_dark, Vector3(0.9, 1.1, 0.4), 4, 6)
		add_sphere(head, 0.007, Vector3(sx * 0.054, 0.016, -0.19), eye_white, Vector3.ONE, 3, 6)
		add_box(head, Vector3(0.072, 0.016, 0.022), Vector3(sx * 0.066, 0.046, -0.176), hair_mat, Vector3(0.0, 0.0, sx * -0.16))

	# Spiky messy dark-brown anime hair crown + highlight ring + sweeping multi-lock wedges
	add_sphere(head, 0.2, Vector3(0.0, 0.055, 0.025), hair_mat, Vector3(1.03, 0.88, 1.04), 6, 12)
	add_torus(head, 0.145, 0.196, Vector3(0.0, 0.095, 0.018), hair_hi_mat, 12, 4, Vector3(0.18, 0.0, 0.0))
	# Front bangs swept dynamically over brow
	add_wedge(head, Vector3(0.09, 0.16, 0.08), Vector3(-0.08, 0.11, -0.18), hair_mat, Vector3(PI + 0.3, -0.25, 0.22), 0.35)
	add_wedge(head, Vector3(0.08, 0.15, 0.08), Vector3(0.02, 0.12, -0.195), hair_mat, Vector3(PI + 0.25, 0.08, -0.18), 0.55)
	add_wedge(head, Vector3(0.085, 0.15, 0.08), Vector3(0.1, 0.1, -0.17), hair_mat, Vector3(PI + 0.32, 0.28, -0.3), 0.6)
	# Swept spiky side & back hair locks (distinct anime silhouette!)
	add_wedge(head, Vector3(0.09, 0.22, 0.12), Vector3(-0.19, 0.08, -0.02), hair_mat, Vector3(0.2, 0.0, 0.85), 0.4)
	add_wedge(head, Vector3(0.09, 0.22, 0.12), Vector3(0.19, 0.08, -0.02), hair_mat, Vector3(0.2, 0.0, -0.85), 0.6)
	add_wedge(head, Vector3(0.11, 0.19, 0.14), Vector3(0.0, 0.17, 0.1), hair_hi_mat, Vector3(-1.18, 0.0, 0.1), 0.5)
	add_wedge(head, Vector3(0.1, 0.26, 0.13), Vector3(-0.11, 0.13, 0.19), hair_mat, Vector3(-1.12, -0.32, 0.25), 0.5)
	add_wedge(head, Vector3(0.1, 0.26, 0.13), Vector3(0.11, 0.13, 0.19), hair_mat, Vector3(-1.1, 0.32, -0.25), 0.5)
	add_wedge(head, Vector3(0.12, 0.24, 0.14), Vector3(0.0, 0.02, 0.22), hair_mat, Vector3(-1.28, 0.0, 0.0), 0.5)

	# Shoulder-pivoted arms: rolled jacket sleeves + exposed forearms + dark leather gloves
	var arm_l := add_sphere(root, 0.072, Vector3(-0.3, 1.29, -0.02), jacket, Vector3.ONE, 5, 8)
	add_tapered_limb(arm_l, 0.072, 0.062, 0.24, Vector3(0.0, -0.1, -0.07), jacket, 8, Vector3(0.65, 0.0, 0.0), false, true)
	add_torus(arm_l, 0.05, 0.068, Vector3(0.0, -0.18, -0.14), jacket_dark, 8, 4, Vector3(0.65, 0.0, 0.0))
	add_tapered_limb(arm_l, 0.054, 0.044, 0.27, Vector3(0.08, -0.2, -0.29), skin, 8, Vector3(1.42, 0.45, 0.0), false, false)
	add_sphere(arm_l, 0.054, Vector3(0.14, -0.18, -0.42), boot_mat, Vector3(0.95, 0.9, 1.15), 4, 8)
	add_cyl(arm_l, 0.024, 0.024, 0.02, Vector3(0.07, -0.16, -0.37), cyan_led, 8, Vector3(0.0, 0.0, 0.4))

	var arm_r := add_sphere(root, 0.072, Vector3(0.3, 1.29, -0.02), jacket, Vector3.ONE, 5, 8)
	add_tapered_limb(arm_r, 0.072, 0.062, 0.24, Vector3(0.0, -0.1, -0.09), jacket, 8, Vector3(0.85, 0.0, 0.0), false, true)
	add_torus(arm_r, 0.05, 0.068, Vector3(0.0, -0.17, -0.18), jacket_dark, 8, 4, Vector3(0.85, 0.0, 0.0))
	add_tapered_limb(arm_r, 0.054, 0.044, 0.25, Vector3(-0.04, -0.16, -0.32), skin, 8, Vector3(1.38, -0.2, 0.0), false, false)
	add_sphere(arm_r, 0.054, Vector3(-0.06, -0.14, -0.43), boot_mat, Vector3(0.95, 0.9, 1.15), 4, 8)

	# Weapon pivot & default gun silhouette
	var weapon_pivot := Node3D.new()
	weapon_pivot.position = Vector3(0.26, 1.15, -0.45)
	root.add_child(weapon_pivot)

	var gun_body: Node3D = build_weapon_mesh("pistol")
	gun_body.name = "GunBody"
	weapon_pivot.add_child(gun_body)

	# Sleek anime baseball bat / blade proxy w/ crimson tape grip & steel bands
	var bat_mat := make_cel_material(Color(0.72, 0.5, 0.3), 0.62, Color.BLACK, 0.0, 0.015)
	var bat := add_tapered_limb(weapon_pivot, 0.054, 0.024, 0.9, Vector3(0.1, 0.05, -0.25), bat_mat, 10, Vector3(1.3, 0.0, 0.0), true, true)
	add_cyl(bat, 0.031, 0.029, 0.26, Vector3(0.0, -0.28, 0.0), scarf_mat, 10)
	add_torus(bat, 0.044, 0.058, Vector3(0.0, 0.27, 0.0), metal, 10, 4)
	add_torus(bat, 0.04, 0.053, Vector3(0.0, 0.15, 0.0), metal, 10, 4)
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
		"bat": bat,
		"scarf_segments": scarf_segments
	}


static func build_world_hp_bar(width: float = 1.18, fill_color: Color = Color(0.96, 0.22, 0.32)) -> Dictionary:
	var bar_root := Node3D.new()
	bar_root.name = "WorldHPBar"
	var bg_mat := make_cel_material(Color(0.08, 0.05, 0.12), 0.9, Color.BLACK, 0.0, 0.008)
	var border_mat := make_cel_material(Color(0.88, 0.84, 0.88), 0.5, Color.BLACK, 0.0, 0.0)
	var fill_mat := make_cel_material(fill_color, 0.15, fill_color, 1.15, 0.0)

	add_box(bar_root, Vector3(width + 0.08, 0.15, 0.04), Vector3.ZERO, border_mat)
	add_box(bar_root, Vector3(width + 0.02, 0.1, 0.05), Vector3.ZERO, bg_mat)

	var fill_pivot := Node3D.new()
	fill_pivot.position = Vector3(-width * 0.5, 0.0, 0.025)
	bar_root.add_child(fill_pivot)

	var fill_mesh := add_box(fill_pivot, Vector3(width, 0.085, 0.03), Vector3(width * 0.5, 0.0, 0.0), fill_mat)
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

	# Style 4 Dark-Aura Anime Infected: pale lavender-violet-grey skin & vivid magenta/crimson eyes!
	var scale_val := 1.0
	var skin_col := Color(0.64, 0.62, 0.72)
	var cloth_col := Color(0.22, 0.24, 0.34)
	var pants_col := Color(0.16, 0.16, 0.24)
	var eye_col := Color(1.0, 0.18, 0.45)
	var rim_col := Color(0.72, 0.34, 0.92)
	var z_hair_col := Color(0.16, 0.13, 0.22)

	var shambler_styles: Array[Color] = [
		Color(0.82, 0.82, 0.86), # torn white school shirt
		Color(0.18, 0.22, 0.36), # navy sailor/blazer jacket
		Color(0.56, 0.58, 0.64), # Japanese office shirt
		Color(0.28, 0.24, 0.34), # muted plum hoodie
		Color(0.32, 0.38, 0.4),  # faded slate jacket
	]

	match archetype:
		"runner":
			scale_val = rng.randf_range(0.92, 1.03)
			skin_col = _jitter_color(rng, Color(0.68, 0.6, 0.7), 0.03, 0.06, 0.06)
			cloth_col = _jitter_color(rng, Color(0.62, 0.16, 0.26), 0.04, 0.08, 0.08)
			pants_col = Color(0.14, 0.14, 0.2)
			eye_col = Color(1.0, 0.38, 0.18)
			rim_col = Color(0.95, 0.28, 0.56)
		"brute":
			scale_val = rng.randf_range(1.9, 2.08)
			skin_col = _jitter_color(rng, Color(0.46, 0.44, 0.58), 0.02, 0.05, 0.04)
			cloth_col = Color(0.18, 0.16, 0.26)
			pants_col = Color(0.14, 0.13, 0.2)
			eye_col = Color(1.0, 0.16, 0.32)
			rim_col = Color(0.88, 0.2, 0.62)
		"crawler":
			scale_val = rng.randf_range(0.78, 0.9)
			skin_col = _jitter_color(rng, Color(0.6, 0.58, 0.68), 0.03, 0.05, 0.06)
			cloth_col = _jitter_color(rng, Color(0.32, 0.28, 0.38), 0.03, 0.06, 0.06)
			pants_col = Color(0.18, 0.16, 0.22)
			eye_col = Color(1.0, 0.32, 0.68)
		"riot":
			scale_val = rng.randf_range(1.08, 1.16)
			skin_col = _jitter_color(rng, Color(0.58, 0.58, 0.7), 0.02, 0.05, 0.05)
			cloth_col = Color(0.13, 0.16, 0.26)
			pants_col = Color(0.1, 0.12, 0.2)
			eye_col = Color(1.0, 0.72, 0.22)
			rim_col = Color(0.52, 0.46, 0.96)
		_:
			scale_val = rng.randf_range(0.93, 1.07)
			skin_col = _jitter_color(rng, Color(0.64, 0.62, 0.72), 0.04, 0.06, 0.06)
			cloth_col = _jitter_color(rng, shambler_styles[rng.randi() % shambler_styles.size()], 0.03, 0.06, 0.06)
			pants_col = _jitter_color(rng, Color(0.16, 0.17, 0.25), 0.03, 0.06, 0.05)

	var skin := make_cel_material(skin_col, 0.78, Color.BLACK, 0.0, 0.02, rim_col, 0.32)
	var cloth := make_cel_material(cloth_col, 0.84, Color.BLACK, 0.0, 0.02, rim_col, 0.26)
	var pants := make_cel_material(pants_col, 0.88, Color.BLACK, 0.0, 0.018, rim_col, 0.22)
	var eye_mat := make_cel_material(eye_col, 0.1, eye_col, 1.35, 0.0)
	var z_hair_mat := make_cel_material(z_hair_col, 0.68, Color.BLACK, 0.0, 0.014, rim_col, 0.26)
	var blood_mat := make_cel_material(Color(0.52, 0.08, 0.16), 0.52, Color.BLACK, 0.0, 0.0)
	var bone_mat := make_cel_material(Color(0.88, 0.82, 0.82), 0.7, Color.BLACK, 0.0, 0.012)
	var tie_mat := make_cel_material(Color(0.76, 0.16, 0.22), 0.75, Color.BLACK, 0.0, 0.01)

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
		torso = add_capsule(root, 0.185, 0.72, Vector3(0.0, 0.22, 0.0), cloth, 10, 3, Vector3(PI * 0.46, 0.0, 0.0))
		torso.scale = Vector3(1.15, 1.0, 0.78)
		for i: int in range(3):
			add_wedge(torso, Vector3(0.07, 0.14, 0.12), Vector3(0.0, -0.18 + float(i) * 0.19, -0.16), bone_mat, Vector3(-PI * 0.55, 0.0, 0.0), 0.35)
		leg_l = add_tapered_limb(root, 0.082, 0.045, 0.46, Vector3(-0.17, 0.09, 0.46), pants, 7, Vector3(PI * 0.48, 0.2, 0.0), true, true)
		leg_r = add_tapered_limb(root, 0.078, 0.04, 0.36, Vector3(0.16, 0.09, 0.4), blood_mat, 7, Vector3(PI * 0.48, -0.28, 0.0), true, true)
		head = add_sphere(root, 0.162, Vector3(0.0, 0.3, -0.45), skin, Vector3(0.95, 0.92, 1.05), 5, 10)
		head.rotation = Vector3(-0.24, rng.randf_range(-0.18, 0.18), 0.0)
		add_sphere(head, 0.036, Vector3(-0.072, 0.03, -0.14), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.072, 0.03, -0.14), eye_mat, Vector3.ONE, 4, 6)
		add_wedge(head, Vector3(0.12, 0.18, 0.1), Vector3(0.0, 0.14, 0.08), z_hair_mat, Vector3(-0.9, 0.0, 0.1), 0.5)
		jaw = add_wedge(head, Vector3(0.18, 0.08, 0.14), Vector3(0.0, -0.11, -0.11), bone_mat, Vector3(0.45, 0.0, 0.0), 0.5)
		arm_l = add_sphere(root, 0.068, Vector3(-0.24, 0.2, -0.22), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.066, 0.048, 0.52, Vector3(-0.1, -0.02, -0.24), skin, 7, Vector3(PI * 0.46, 0.34, 0.0), false, true)
		add_wedge(arm_l, Vector3(0.14, 0.06, 0.14), Vector3(-0.18, -0.06, -0.5), blood_mat, Vector3(PI * 0.5, 0.34, 0.0), 0.5)
		arm_r = add_sphere(root, 0.068, Vector3(0.24, 0.2, -0.22), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.066, 0.048, 0.52, Vector3(0.1, -0.02, -0.24), skin, 7, Vector3(PI * 0.46, -0.34, 0.0), false, true)
		add_wedge(arm_r, Vector3(0.14, 0.06, 0.14), Vector3(0.18, -0.06, -0.5), blood_mat, Vector3(PI * 0.5, -0.34, 0.0), 0.5)

	elif archetype == "brute":
		var vein_mat := make_cel_material(Color(1.0, 0.18, 0.42), 0.16, Color(1.0, 0.16, 0.45), 1.15, 0.0)
		vein_mats.append(vein_mat)
		var metal_chain := make_cel_material(Color(0.28, 0.28, 0.36), 0.42, Color.BLACK, 0.0, 0.014, rim_col, 0.28, 0.8)

		leg_l = add_sphere(root, 0.15, Vector3(-0.22, 0.72, 0.0), pants, Vector3.ONE, 5, 8)
		add_tapered_limb(leg_l, 0.155, 0.12, 0.62, Vector3(0.0, -0.31, 0.0), pants, 8, Vector3.ZERO, false, false)
		add_torus(leg_l, 0.095, 0.15, Vector3(0.0, -0.48, 0.0), metal_chain, 8, 4)
		add_capsule(leg_l, 0.115, 0.28, Vector3(0.0, -0.63, -0.04), metal_chain, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

		leg_r = add_sphere(root, 0.15, Vector3(0.22, 0.72, 0.0), pants, Vector3.ONE, 5, 8)
		add_tapered_limb(leg_r, 0.155, 0.12, 0.62, Vector3(0.0, -0.31, 0.0), pants, 8, Vector3.ZERO, false, false)
		add_torus(leg_r, 0.095, 0.15, Vector3(0.0, -0.48, 0.0), metal_chain, 8, 4)
		add_capsule(leg_r, 0.115, 0.28, Vector3(0.0, -0.63, -0.04), metal_chain, 8, 2, Vector3(PI * 0.5, 0.0, 0.0))

		torso = add_tapered_limb(root, 0.44, 0.27, 0.78, Vector3(0.0, 1.1, 0.02), cloth, 10, Vector3(0.18, 0.0, 0.0), true, true)
		torso.scale = Vector3(1.16, 1.0, 0.74)
		add_sphere(torso, 0.36, Vector3(0.0, 0.24, 0.14), skin, Vector3(1.15, 0.85, 0.9), 6, 10)
		add_sphere(torso, 0.2, Vector3(0.0, 0.04, -0.27), blood_mat, Vector3(1.0, 0.95, 0.45), 5, 8)
		for i: int in range(3):
			add_torus(torso, 0.12, 0.2, Vector3(0.0, 0.16 - float(i) * 0.11, -0.24), bone_mat, 10, 4, Vector3(0.12, 0.0, 0.0))
		add_torus(torso, 0.18, 0.32, Vector3(0.0, -0.28, 0.0), metal_chain, 10, 5)
		var sh_l := add_sphere(torso, 0.28, Vector3(-0.46, 0.28, -0.02), skin, Vector3(1.15, 1.05, 1.05), 6, 10)
		add_tapered_limb(sh_l, 0.02, 0.075, 0.36, Vector3(-0.14, 0.26, -0.04), bone_mat, 6, Vector3(-0.22, 0.0, 0.48), true, false)
		add_tapered_limb(sh_l, 0.018, 0.06, 0.28, Vector3(0.04, 0.26, 0.08), bone_mat, 6, Vector3(0.26, 0.0, 0.2), true, false)
		add_torus(sh_l, 0.18, 0.24, Vector3(0.0, 0.02, 0.0), vein_mat, 10, 4, Vector3(0.3, 0.0, 0.45))
		add_wedge(torso, Vector3(0.36, 0.26, 0.4), Vector3(0.42, 0.26, 0.0), metal_chain, Vector3(0.0, 0.0, -0.25), 0.35)
		for i: int in range(3):
			add_wedge(torso, Vector3(0.12, 0.28, 0.2), Vector3(0.0, 0.32 - float(i) * 0.18, 0.38 - float(i) * 0.04), bone_mat, Vector3(0.65, 0.0, 0.0), 0.5)
			add_capsule(torso, 0.028, 0.42 - float(i) * 0.07, Vector3(0.0, 0.24 - float(i) * 0.18, 0.36 - float(i) * 0.04), vein_mat, 6, 2, Vector3(0.0, 0.0, PI * 0.5))

		head = add_sphere(root, 0.2, Vector3(0.0, 1.56, -0.18), skin, Vector3(1.04, 0.96, 1.04), 6, 10)
		add_sphere(head, 0.044, Vector3(-0.085, 0.04, -0.175), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.044, Vector3(0.085, 0.04, -0.175), eye_mat, Vector3.ONE, 4, 6)
		add_wedge(head, Vector3(0.34, 0.08, 0.12), Vector3(0.0, 0.095, -0.14), skin, Vector3(PI * 0.5, 0.0, 0.0), 0.5)
		add_tapered_limb(head, 0.016, 0.055, 0.26, Vector3(-0.14, 0.18, 0.02), bone_mat, 6, Vector3(-0.32, 0.0, 0.45), true, false)
		add_tapered_limb(head, 0.016, 0.05, 0.22, Vector3(0.14, 0.16, 0.02), bone_mat, 6, Vector3(-0.32, 0.0, -0.4), true, false)
		jaw = add_capsule(head, 0.095, 0.26, Vector3(0.0, -0.12, -0.1), bone_mat, 8, 2, Vector3(0.15, 0.0, PI * 0.5))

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

		var hp_dict: Dictionary = build_world_hp_bar(1.38, Color(1.0, 0.2, 0.36))
		hp_bar_root = hp_dict["root"] as Node3D
		hp_bar_fill = hp_dict["fill"] as Node3D
		hp_bar_root.position = Vector3(0.0, 2.08, 0.0)
		root.add_child(hp_bar_root)
		_add_dark_aura_wisps(root, 10, 1.9, 0.58)

	elif archetype == "runner":
		var stripe_mat := make_cel_material(Color(0.92, 0.88, 0.92), 0.78, Color.BLACK, 0.0, 0.008)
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

		head = add_sphere(root, 0.158, Vector3(0.0, 1.46, -0.28), skin, Vector3(0.92, 1.06, 1.04), 5, 10)
		head.rotation = Vector3(-0.22, rng.randf_range(-0.12, 0.12), 0.0)
		add_sphere(head, 0.036, Vector3(-0.068, 0.03, -0.135), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.068, 0.03, -0.135), eye_mat, Vector3.ONE, 4, 6)
		jaw = add_wedge(head, Vector3(0.17, 0.08, 0.12), Vector3(0.0, -0.11, -0.1), blood_mat, Vector3(0.32, 0.0, 0.0), 0.5)
		# Jagged swept-back anime hair spikes + frayed headband
		add_torus(head, 0.115, 0.165, Vector3(0.0, 0.085, 0.0), cloth, 10, 4)
		add_wedge(head, Vector3(0.12, 0.24, 0.12), Vector3(0.0, 0.14, 0.15), z_hair_mat, Vector3(-1.0, 0.0, 0.0), 0.5)
		add_wedge(head, Vector3(0.09, 0.2, 0.1), Vector3(-0.1, 0.12, 0.13), z_hair_mat, Vector3(-1.0, -0.35, 0.2), 0.4)
		add_wedge(head, Vector3(0.09, 0.2, 0.1), Vector3(0.1, 0.12, 0.13), z_hair_mat, Vector3(-1.0, 0.35, -0.2), 0.6)

		arm_l = add_sphere(root, 0.066, Vector3(-0.24, 1.24, -0.18), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.062, 0.044, 0.6, Vector3(-0.02, -0.08, -0.28), skin, 7, Vector3(1.36, -0.12, 0.0), false, true)
		add_wedge(arm_l, Vector3(0.11, 0.06, 0.14), Vector3(-0.06, -0.16, -0.58), blood_mat, Vector3(1.36, -0.12, 0.0), 0.5)

		arm_r = add_sphere(root, 0.066, Vector3(0.24, 1.24, -0.18), skin, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.062, 0.044, 0.6, Vector3(0.02, -0.08, -0.28), skin, 7, Vector3(1.36, 0.12, 0.0), false, true)
		add_wedge(arm_r, Vector3(0.11, 0.06, 0.14), Vector3(0.06, -0.16, -0.58), blood_mat, Vector3(1.36, 0.12, 0.0), 0.5)
		_add_dark_aura_wisps(root, 6, 1.45, 0.36)

	elif archetype == "riot":
		var armor := make_cel_material(Color(0.11, 0.14, 0.22), 0.36, Color.BLACK, 0.0, 0.02, rim_col, 0.38, 0.65)
		var armor_trim := make_cel_material(Color(0.58, 0.62, 0.72), 0.32, Color.BLACK, 0.0, 0.014, Color(0.84, 0.88, 1.0), 0.35, 0.82)
		var visor := make_cel_material(Color(0.32, 0.66, 0.92), 0.14, Color(0.18, 0.48, 0.72), 0.55, 0.01)
		var caution := make_cel_material(Color(0.95, 0.76, 0.2), 0.55, Color.BLACK, 0.0, 0.008)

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
		add_capsule(torso, 0.25, 0.46, Vector3.ZERO, armor, 10, 2).scale = Vector3(1.06, 1.0, 0.94)
		add_box(torso, Vector3(0.4, 0.07, 0.045), Vector3(0.0, 0.1, -0.23), caution)
		add_wedge(torso, Vector3(0.24, 0.17, 0.34), Vector3(-0.32, 0.22, 0.0), armor, Vector3(0.0, 0.0, 0.22), 0.35)
		add_wedge(torso, Vector3(0.24, 0.17, 0.34), Vector3(0.32, 0.22, 0.0), armor, Vector3(0.0, 0.0, -0.22), 0.65)
		add_torus(torso, 0.18, 0.26, Vector3(0.0, -0.24, 0.0), armor_trim, 10, 4)

		head = add_sphere(root, 0.165, Vector3(0.0, 1.54, -0.04), skin, Vector3(0.98, 1.04, 1.02), 5, 10)
		add_sphere(head, 0.036, Vector3(-0.07, 0.025, -0.148), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.036, Vector3(0.07, 0.025, -0.148), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.215, Vector3(0.0, 0.075, 0.01), armor, Vector3(1.04, 0.85, 1.08), 6, 12)
		add_cyl(head, 0.195, 0.195, 0.11, Vector3(0.0, 0.085, -0.03), visor, 12)
		add_torus(head, 0.16, 0.21, Vector3(0.0, -0.04, -0.01), armor_trim, 10, 4)

		arm_l = add_sphere(root, 0.088, Vector3(-0.34, 1.24, -0.04), cloth, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_l, 0.082, 0.068, 0.52, Vector3(0.02, -0.08, -0.24), cloth, 8, Vector3(1.22, -0.1, 0.0), false, true)
		arm_r = add_sphere(root, 0.088, Vector3(0.34, 1.24, -0.04), cloth, Vector3.ONE, 4, 8)
		add_tapered_limb(arm_r, 0.082, 0.068, 0.52, Vector3(-0.02, -0.08, -0.24), cloth, 8, Vector3(1.22, 0.1, 0.0), false, true)

		shield = add_box(root, Vector3(0.48, 0.86, 0.085), Vector3(-0.28, 0.92, -0.46), armor)
		add_cyl(shield, 0.24, 0.24, 0.088, Vector3(0.0, 0.43, 0.0), armor, 12, Vector3(PI * 0.5, 0.0, 0.0))
		add_box(shield, Vector3(0.52, 0.06, 0.1), Vector3(0.0, -0.43, 0.0), armor_trim)
		add_box(shield, Vector3(0.06, 0.88, 0.1), Vector3(-0.22, 0.0, 0.0), armor_trim)
		add_box(shield, Vector3(0.06, 0.88, 0.1), Vector3(0.22, 0.0, 0.0), armor_trim)
		add_capsule(shield, 0.072, 0.34, Vector3(0.0, 0.25, 0.0), visor, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
		add_box(shield, Vector3(0.36, 0.09, 0.095), Vector3(0.0, -0.08, 0.0), caution)

		var hp_dict: Dictionary = build_world_hp_bar(1.02, Color(0.98, 0.74, 0.22))
		hp_bar_root = hp_dict["root"] as Node3D
		hp_bar_fill = hp_dict["fill"] as Node3D
		hp_bar_root.position = Vector3(0.0, 2.08, 0.0)
		root.add_child(hp_bar_root)
		_add_dark_aura_wisps(root, 6, 1.7, 0.44)

	else:
		# "shambler": Japanese school/office/civilian silhouettes, jagged anime hair, lavender skin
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
		add_wedge(torso, Vector3(0.24, 0.22, 0.18), Vector3(-0.1, -0.34, 0.04), cloth, Vector3(PI, 0.0, -0.18), 0.35)
		add_sphere(torso, 0.11, Vector3(0.08, 0.08, -0.16), blood_mat, Vector3(1.0, 0.9, 0.4), 4, 6)
		# School/office tie or scarf accent on half of shamblers
		if rng.randf() < 0.55:
			add_wedge(torso, Vector3(0.08, 0.26, 0.04), Vector3(0.0, 0.08, -0.22), tie_mat, Vector3(PI, 0.0, 0.12), 0.5)

		head = add_sphere(root, 0.17, Vector3(0.0, 1.52, -0.09), skin, Vector3(0.95, 1.06, 1.02), 5, 10)
		head.rotation = Vector3(rng.randf_range(-0.08, 0.16), rng.randf_range(-0.2, 0.2), tilt_z)
		add_sphere(head, 0.038, Vector3(-0.072, 0.03, -0.148), eye_mat, Vector3.ONE, 4, 6)
		add_sphere(head, 0.038, Vector3(0.072, 0.03, -0.148), eye_mat, Vector3.ONE, 4, 6)
		jaw = add_capsule(head, 0.055, 0.15, Vector3(0.0, -0.11, -0.1), blood_mat, 6, 2, Vector3(0.18, 0.0, PI * 0.5))
		# Messy jagged anime hair on shamblers
		add_sphere(head, 0.176, Vector3(0.0, 0.06, 0.03), z_hair_mat, Vector3(1.02, 0.76, 1.02), 4, 8)
		add_wedge(head, Vector3(0.09, 0.18, 0.08), Vector3(-0.06, 0.12, -0.14), z_hair_mat, Vector3(PI + 0.3, -0.2, 0.25), 0.4)
		add_wedge(head, Vector3(0.1, 0.19, 0.1), Vector3(0.08, 0.1, 0.16), z_hair_mat, Vector3(-1.05, 0.25, -0.2), 0.5)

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
	var steel := make_cel_material(Color(0.22, 0.22, 0.28), 0.65, Color.BLACK, 0.0, 0.02)
	var lamp := make_cel_material(Color(1.0, 0.86, 0.58), 0.1, Color(1.0, 0.82, 0.45), 1.05, 0.0)
	var tex: Texture2D = _load_tex(TEX_BILLBOARD_TOKYO)

	add_tapered_limb(root, 0.2, 0.26, 6.2, Vector3(-2.4, 3.1, 0.0), steel, 8, Vector3.ZERO, false, false)
	add_tapered_limb(root, 0.2, 0.26, 6.2, Vector3(2.4, 3.1, 0.0), steel, 8, Vector3.ZERO, false, false)
	add_box(root, Vector3(8.0, 0.2, 1.1), Vector3(0.0, 5.15, 0.55), steel)
	add_box(root, Vector3(8.4, 3.6, 0.32), Vector3(0.0, 7.05, 0.0), steel)
	if tex != null:
		var face_mat := StandardMaterial3D.new()
		face_mat.albedo_texture = tex
		face_mat.roughness = 0.72
		add_textured_quad(root, Vector2(7.9, 3.2), Vector3(0.0, 7.05, 0.18), face_mat)
		add_textured_quad(root, Vector2(7.9, 3.2), Vector3(0.0, 7.05, -0.18), face_mat, Vector3(0.0, PI, 0.0))
	else:
		var board_palettes: Array[Color] = [Color(0.86, 0.36, 0.24), Color(0.24, 0.48, 0.62), Color(0.82, 0.66, 0.26)]
		var face := make_cel_material(board_palettes[absi(variant) % board_palettes.size()], 0.8, Color.BLACK, 0.0, 0.02)
		add_box(root, Vector3(7.9, 3.1, 0.38), Vector3(0.0, 7.05, 0.04), face)
	for lx: float in [-2.6, 0.0, 2.6]:
		add_sphere(root, 0.16, Vector3(lx, 5.2, 0.92), lamp, Vector3(1.1, 0.5, 1.4), 4, 6)
	return root


static func build_ac_unit() -> Node3D:
	var root := Node3D.new()
	var body := make_cel_material(Color(0.62, 0.63, 0.66), 0.74, Color.BLACK, 0.0, 0.018)
	var vent := make_cel_material(Color(0.18, 0.18, 0.24), 0.85, Color.BLACK, 0.0, 0.01)
	add_box(root, Vector3(1.48, 0.88, 1.18), Vector3(0.0, 0.46, 0.0), body)
	add_torus(root, 0.32, 0.44, Vector3(-0.22, 0.92, 0.0), vent, 10, 4)
	add_cyl(root, 0.34, 0.34, 0.05, Vector3(-0.22, 0.9, 0.0), vent, 10)
	add_box(root, Vector3(0.42, 0.58, 0.08), Vector3(0.48, 0.46, -0.6), vent)
	add_cyl(root, 0.05, 0.05, 0.48, Vector3(0.76, 0.28, 0.22), vent, 6, Vector3(0.0, 0.0, PI * 0.5))
	return root


static func build_traffic_cone() -> Node3D:
	var root := Node3D.new()
	var orange := make_cel_material(Color(0.96, 0.4, 0.14), 0.62, Color.BLACK, 0.0, 0.014)
	var white := make_cel_material(Color(0.94, 0.92, 0.9), 0.45, Color(0.85, 0.85, 0.85), 0.22, 0.0)
	var base := make_cel_material(Color(0.14, 0.12, 0.16), 0.9, Color.BLACK, 0.0, 0.012)
	add_box(root, Vector3(0.48, 0.06, 0.48), Vector3(0.0, 0.03, 0.0), base)
	add_tapered_limb(root, 0.045, 0.18, 0.62, Vector3(0.0, 0.36, 0.0), orange, 10, Vector3.ZERO, true, false)
	add_cyl(root, 0.112, 0.138, 0.11, Vector3(0.0, 0.4, 0.0), white, 10)
	return root


static func build_shop_awning(width: float = 5.0, color: Color = Color(0.72, 0.22, 0.18)) -> Node3D:
	var root := Node3D.new()
	var main_mat := make_cel_material(color, 0.82, Color.BLACK, 0.0, 0.018)
	var stripe_mat := make_cel_material(Color(0.94, 0.9, 0.84), 0.84, Color.BLACK, 0.0, 0.01)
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
# Style 4 Overgrown Sunset Tokyo Props (new static helpers for @world!)
# ---------------------------------------------------------------------------

static func build_recycling_bins() -> Node3D:
	## Iconic Japanese triple street recycling bins (burnable, PET bottles, cans).
	var root := Node3D.new()
	var frame := make_cel_material(Color(0.84, 0.84, 0.86), 0.72, Color.BLACK, 0.0, 0.016)
	var dark := make_cel_material(Color(0.18, 0.16, 0.22), 0.8, Color.BLACK, 0.0, 0.01)
	var accents: Array[Color] = [Color(0.86, 0.28, 0.24), Color(0.22, 0.56, 0.88), Color(0.24, 0.72, 0.46)]
	for i: int in range(3):
		var bx: float = (float(i) - 1.0) * 0.56
		var ac := make_cel_material(accents[i], 0.65, Color.BLACK, 0.0, 0.012)
		add_box(root, Vector3(0.48, 0.94, 0.44), Vector3(bx, 0.47, 0.0), frame, Vector3.ZERO, i == 1)
		add_box(root, Vector3(0.5, 0.14, 0.46), Vector3(bx, 0.96, 0.0), ac)
		add_box(root, Vector3(0.32, 0.1, 0.06), Vector3(bx, 0.78, 0.22), dark)
		add_box(root, Vector3(0.3, 0.22, 0.03), Vector3(bx, 0.46, 0.225), ac)
	return root


static func build_vending_machine(variant: int = 0) -> Node3D:
	## Illuminated Japanese drink vending machine (variant 0=red, 1=blue).
	var root := Node3D.new()
	var is_blue: bool = (absi(variant) % 2) == 1
	var body_col: Color = Color(0.2, 0.48, 0.82) if is_blue else Color(0.82, 0.22, 0.24)
	var body_mat := make_cel_material(body_col, 0.52, Color.BLACK, 0.0, 0.018, Color(1.0, 0.86, 0.8), 0.28)
	var trim_mat := make_cel_material(Color(0.18, 0.17, 0.22), 0.72, Color.BLACK, 0.0, 0.012)
	var front_tex: Texture2D = _load_tex(TEX_VENDING_BLUE if is_blue else TEX_VENDING_RED)

	add_box(root, Vector3(1.12, 2.02, 0.78), Vector3(0.0, 1.01, 0.0), body_mat, Vector3.ZERO, true)
	add_box(root, Vector3(1.18, 0.12, 0.84), Vector3(0.0, 2.06, 0.02), trim_mat)
	add_box(root, Vector3(0.96, 0.22, 0.1), Vector3(0.0, 0.34, 0.39), trim_mat)
	if front_tex != null:
		var front_mat := StandardMaterial3D.new()
		front_mat.albedo_texture = front_tex
		front_mat.roughness = 0.28
		front_mat.emission_enabled = true
		front_mat.emission_texture = front_tex
		front_mat.emission_energy_multiplier = 0.62
		add_textured_quad(root, Vector2(1.06, 1.94), Vector3(0.0, 1.02, 0.405), front_mat)
	else:
		var glow := make_cel_material(Color(0.96, 0.94, 0.88), 0.2, Color(0.96, 0.9, 0.8), 0.85, 0.0)
		add_box(root, Vector3(0.92, 0.96, 0.05), Vector3(0.0, 1.32, 0.39), glow)
	return root


static func build_konbini() -> Node3D:
	## Iconic Japanese convenience store facing +Z with striped canopy, painted storefront & bins.
	var root := Node3D.new()
	var wall := make_cel_material(Color(0.75, 0.73, 0.72), 0.82, Color.BLACK, 0.0, 0.022)
	var green := make_cel_material(Color(0.12, 0.58, 0.36), 0.58, Color(0.1, 0.5, 0.3), 0.24, 0.016)
	var orange := make_cel_material(Color(0.9, 0.44, 0.16), 0.58, Color(0.86, 0.4, 0.12), 0.28, 0.012)
	var roof_mat := make_cel_material(Color(0.3, 0.29, 0.36), 0.84, Color.BLACK, 0.0, 0.018)
	var metal := make_cel_material(Color(0.26, 0.26, 0.33), 0.65, Color.BLACK, 0.0, 0.016)
	var k_tex: Texture2D = _load_tex(TEX_KONBINI)

	# Main shop block + side trim bands so flank walls stay richly readable
	add_box(root, Vector3(11.6, 4.4, 8.2), Vector3(0.0, 2.2, 0.0), wall, Vector3.ZERO, true)
	add_box(root, Vector3(12.0, 0.36, 8.6), Vector3(0.0, 4.5, 0.0), roof_mat)
	add_box(root, Vector3(11.72, 0.22, 8.32), Vector3(0.0, 3.48, 0.0), green)
	add_box(root, Vector3(11.72, 0.14, 8.32), Vector3(0.0, 3.74, 0.0), orange)
	add_box(root, Vector3(11.72, 0.32, 8.32), Vector3(0.0, 0.18, 0.0), roof_mat)
	# Iconic Konbini striped overhanging canopy fascia
	add_box(root, Vector3(12.4, 0.95, 1.9), Vector3(0.0, 3.85, 4.65), wall)
	add_box(root, Vector3(12.5, 0.3, 1.96), Vector3(0.0, 4.2, 4.65), green)
	add_box(root, Vector3(12.5, 0.22, 1.96), Vector3(0.0, 3.92, 4.65), orange)
	add_box(root, Vector3(12.5, 0.22, 1.96), Vector3(0.0, 3.48, 4.65), green)

	# Crisp painted Konbini storefront quad facing +Z
	if k_tex != null:
		var k_mat := StandardMaterial3D.new()
		k_mat.albedo_texture = k_tex
		k_mat.roughness = 0.44
		k_mat.emission_enabled = true
		k_mat.emission_texture = k_tex
		k_mat.emission_energy_multiplier = 0.42
		add_textured_quad(root, Vector2(11.2, 3.4), Vector3(0.0, 1.72, 4.13), k_mat)
	else:
		var win_glow := make_cel_material(Color(1.0, 0.92, 0.72), 0.2, Color(1.0, 0.86, 0.56), 0.75, 0.0)
		add_box(root, Vector3(9.6, 2.4, 0.14), Vector3(0.0, 1.55, 4.12), win_glow)

	# Side shutter windows & rooftop AC units
	var ac1 := build_ac_unit()
	ac1.position = Vector3(-3.2, 4.68, -1.5)
	root.add_child(ac1)
	var ac2 := build_ac_unit()
	ac2.position = Vector3(2.4, 4.68, -2.1)
	root.add_child(ac2)
	add_box(root, Vector3(0.18, 2.1, 3.2), Vector3(-5.82, 1.85, 1.0), metal)
	add_box(root, Vector3(0.18, 2.0, 2.8), Vector3(5.82, 1.9, 0.6), metal)
	add_cyl(root, 0.07, 0.07, 4.3, Vector3(5.86, 2.15, -3.4), roof_mat, 6)

	# Sidewalk recycling bins + warm entrance light
	var bins := build_recycling_bins()
	bins.position = Vector3(4.3, 0.0, 4.65)
	root.add_child(bins)
	var vm := build_vending_machine(0)
	vm.position = Vector3(-4.5, 0.0, 4.65)
	root.add_child(vm)

	var kl := OmniLight3D.new()
	kl.light_color = Color(1.0, 0.9, 0.72)
	kl.light_energy = 2.8
	kl.omni_range = 15.0
	kl.position = Vector3(0.0, 3.2, 6.2)
	root.add_child(kl)
	return root


static func build_sakura_tree(seed_val: int = 0) -> Node3D:
	## Lush blooming Japanese cherry-blossom tree using sakura_foliage.gdshader + sakura_canopy.png!
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 6173 + 2917
	var root := Node3D.new()

	var bark_mat := make_textured_cel_material(TEX_SAKURA_BARK, Color(0.28, 0.19, 0.22), 0.92, 0.018, Vector2(1.0, 2.0))
	var core_pink := make_sakura_foliage_material(false, false)
	var core_blush := make_sakura_foliage_material(false, true)
	var card_mat := make_sakura_foliage_material(true, true)

	var h: float = rng.randf_range(4.6, 6.2)
	var lean_x: float = rng.randf_range(-0.22, 0.22)
	var lean_z: float = rng.randf_range(-0.18, 0.18)

	# Curved gnarled plum trunk + root flares
	add_tapered_limb(root, 0.26, 0.44, h * 0.56, Vector3(lean_x * 0.3, h * 0.28, lean_z * 0.3), bark_mat, 8, Vector3(lean_z * 0.25, 0.0, -lean_x * 0.25), true, false)
	add_tapered_limb(root, 0.16, 0.26, h * 0.48, Vector3(lean_x * 0.72, h * 0.68, lean_z * 0.72), bark_mat, 8, Vector3(lean_z * 0.42, 0.0, -lean_x * 0.42), true, false)
	for ri: int in range(3):
		var ra: float = (TAU / 3.0) * float(ri) + rng.randf_range(-0.3, 0.3)
		add_wedge(root, Vector3(0.26, 0.68, 0.56), Vector3(sin(ra) * 0.38, 0.3, cos(ra) * 0.38), bark_mat, Vector3(0.0, ra, 0.0), 0.14)

	# Organic forked branches cradling layered cloud-pink blossom clusters
	var b_count: int = 4
	for i: int in range(b_count):
		var a: float = (TAU / float(b_count)) * float(i) + rng.randf_range(-0.38, 0.38)
		var blen: float = rng.randf_range(2.2, 3.2)
		var tilt: float = rng.randf_range(0.75, 1.08)
		var base_y: float = h * rng.randf_range(0.62, 0.84)
		var bx: float = lean_x * 0.65 + sin(a) * blen * 0.36
		var by: float = base_y + cos(tilt) * blen * 0.36
		var bz: float = lean_z * 0.65 + cos(a) * blen * 0.36
		add_tapered_limb(root, 0.055, 0.14, blen, Vector3(bx, by, bz), bark_mat, 6, Vector3(tilt * cos(a), 0.0, -tilt * sin(a)), true, false)

		var tip := Vector3(lean_x * 0.65 + sin(a) * blen * 0.74, base_y + cos(tilt) * blen * 0.74 + 0.35, lean_z * 0.65 + cos(a) * blen * 0.74)
		var pm: Material = core_blush if (i % 2 == 0) else core_pink
		var cr: float = rng.randf_range(1.65, 2.35)
		add_sphere(root, cr, tip, pm, Vector3(1.22, 0.62, 1.15), 5, 8)
		# Overlapping feathery alpha-cutout blossom cards around canopy edge
		add_textured_quad(root, Vector2(cr * 2.1, cr * 1.55), tip + Vector3(0.0, 0.35, 0.0), card_mat, Vector3(-0.22, a, rng.randf_range(-0.18, 0.18)))
		add_textured_quad(root, Vector2(cr * 1.85, cr * 1.45), tip + Vector3(sin(a) * 0.6, 0.1, cos(a) * 0.6), card_mat, Vector3(0.18, a + PI * 0.45, 0.0))

	# Lush crown cap
	var crown := Vector3(lean_x * 0.8, h + 0.45, lean_z * 0.8)
	add_sphere(root, rng.randf_range(2.2, 2.75), crown, core_blush, Vector3(1.32, 0.66, 1.24), 5, 10)
	add_textured_quad(root, Vector2(4.8, 3.6), crown + Vector3(0.0, 0.55, 0.0), card_mat, Vector3(-0.28, rng.randf() * PI, 0.0))
	add_textured_quad(root, Vector2(4.4, 3.2), crown + Vector3(0.0, 0.35, 0.0), card_mat, Vector3(0.24, rng.randf() * PI + 1.2, 0.0))
	return root


static func build_city_bus() -> Node3D:
	## Abandoned weathered cream-teal Japanese city bus (length along Z) for iconic street cover!
	var root := Node3D.new()
	var cream := make_cel_material(Color(0.84, 0.81, 0.72), 0.74, Color.BLACK, 0.0, 0.02)
	var teal := make_cel_material(Color(0.2, 0.48, 0.48), 0.7, Color.BLACK, 0.0, 0.018)
	var trim := make_cel_material(Color(0.18, 0.18, 0.24), 0.68, Color.BLACK, 0.0, 0.014)
	var rim := make_cel_material(Color(0.62, 0.64, 0.68), 0.36, Color.BLACK, 0.0, 0.01, Color(0.85, 0.88, 0.95), 0.3, 0.7)
	var glass := make_cel_material(Color(0.16, 0.24, 0.34), 0.16, Color(0.92, 0.66, 0.42), 0.2, 0.01)
	var tire := make_cel_material(Color(0.11, 0.1, 0.13), 0.92, Color.BLACK, 0.0, 0.014)
	var dest_glow := make_cel_material(Color(1.0, 0.72, 0.26), 0.2, Color(1.0, 0.65, 0.22), 0.75, 0.0)
	var side_tex: Texture2D = _load_tex(TEX_BUS_SIDE)

	# Main hull + teal lower band + collision
	add_box(root, Vector3(2.48, 2.55, 8.6), Vector3(0.0, 1.72, 0.0), cream, Vector3.ZERO, true)
	add_box(root, Vector3(2.52, 0.76, 8.64), Vector3(0.0, 0.92, 0.0), teal)
	add_capsule(root, 0.14, 8.5, Vector3(-1.14, 2.98, 0.0), cream, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))
	add_capsule(root, 0.14, 8.5, Vector3(1.14, 2.98, 0.0), cream, 6, 2, Vector3(PI * 0.5, 0.0, 0.0))

	# Crisp painted side window row textures (facing +/-X)
	if side_tex != null:
		var smat := StandardMaterial3D.new()
		smat.albedo_texture = side_tex
		smat.roughness = 0.56
		add_textured_quad(root, Vector2(8.4, 2.38), Vector3(1.27, 1.72, 0.0), smat, Vector3(0.0, PI * 0.5, 0.0))
		add_textured_quad(root, Vector2(8.4, 2.38), Vector3(-1.27, 1.72, 0.0), smat, Vector3(0.0, -PI * 0.5, 0.0))
	else:
		add_box(root, Vector3(2.54, 0.88, 7.6), Vector3(0.0, 2.15, 0.0), glass)

	# Sloped front windshield, LED destination sign & rear window
	add_box(root, Vector3(2.26, 1.15, 0.12), Vector3(0.0, 1.98, -4.32), glass)
	add_box(root, Vector3(1.6, 0.24, 0.08), Vector3(0.0, 2.74, -4.32), dest_glow)
	add_box(root, Vector3(2.1, 0.88, 0.12), Vector3(0.0, 2.1, 4.32), glass)
	add_capsule(root, 0.14, 2.54, Vector3(0.0, 0.56, -4.36), trim, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	add_capsule(root, 0.14, 2.54, Vector3(0.0, 0.56, 4.36), trim, 8, 2, Vector3(0.0, 0.0, PI * 0.5))
	# Rooftop AC pods
	var ac1 := build_ac_unit()
	ac1.scale = Vector3(0.95, 0.65, 1.3)
	ac1.position = Vector3(0.0, 3.0, -1.6)
	root.add_child(ac1)
	var ac2 := build_ac_unit()
	ac2.scale = Vector3(0.95, 0.65, 1.3)
	ac2.position = Vector3(0.0, 3.0, 1.9)
	root.add_child(ac2)
	# 4 heavy wheels w/ hubs
	for wx: float in [-1.24, 1.24]:
		for wz: float in [-2.65, 2.55]:
			add_cyl(root, 0.48, 0.48, 0.36, Vector3(wx, 0.48, wz), tire, 12, Vector3(0.0, 0.0, PI * 0.5))
			add_cyl(root, 0.24, 0.24, 0.38, Vector3(wx, 0.48, wz), rim, 8, Vector3(0.0, 0.0, PI * 0.5))
	return root


static func build_utility_pole() -> Node3D:
	## Iconic Japanese concrete utility pole (~9.4m) with twin cross-arms (y=8.2, 8.9), transformer & insulators.
	var root := Node3D.new()
	var conc := make_cel_material(Color(0.56, 0.55, 0.58), 0.9, Color.BLACK, 0.0, 0.018)
	var steel := make_cel_material(Color(0.24, 0.24, 0.3), 0.65, Color.BLACK, 0.0, 0.012)
	var ceramic := make_cel_material(Color(0.88, 0.88, 0.92), 0.45, Color.BLACK, 0.0, 0.0)
	var hazard := make_cel_material(Color(0.92, 0.72, 0.16), 0.65, Color.BLACK, 0.0, 0.0)

	add_tapered_limb(root, 0.14, 0.24, 9.4, Vector3(0.0, 4.7, 0.0), conc, 8, Vector3.ZERO, true, false)
	add_cyl(root, 0.228, 0.236, 0.55, Vector3(0.0, 1.35, 0.0), hazard, 8)
	# Twin steel cross-arms & white ceramic insulators (y=8.2 & 8.9 for drooping power wires)
	for ay: float in [8.2, 8.9]:
		add_box(root, Vector3(2.8, 0.12, 0.12), Vector3(0.0, ay, 0.0), steel)
		for ix: float in [-1.18, 0.0, 1.18]:
			add_cyl(root, 0.055, 0.075, 0.16, Vector3(ix, ay + 0.13, 0.0), ceramic, 6)
	# Diagonal brace struts
	add_box(root, Vector3(0.06, 0.06, 0.95), Vector3(-0.5, 7.86, 0.0), steel, Vector3(0.0, PI * 0.5, 0.62))
	add_box(root, Vector3(0.06, 0.06, 0.95), Vector3(0.5, 7.86, 0.0), steel, Vector3(0.0, PI * 0.5, -0.62))
	# Grey transformer drum
	add_cyl(root, 0.26, 0.26, 0.86, Vector3(0.38, 6.85, 0.0), steel, 10)
	add_cyl(root, 0.28, 0.28, 0.08, Vector3(0.38, 7.3, 0.0), ceramic, 10)
	# Side climbing step pegs
	for pi_idx: int in range(6):
		var py: float = 2.6 + float(pi_idx) * 0.72
		var sx: float = -0.22 if (pi_idx % 2 == 0) else 0.22
		add_box(root, Vector3(0.18, 0.04, 0.04), Vector3(sx, py, 0.0), steel)
	return root


static func build_grass_tuft(seed_val: int = 0) -> Node3D:
	## Crossed alpha-cutout painterly grass & wildflower quads using grass_tuft.png!
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 3517 + 911
	var root := Node3D.new()
	var tex: Texture2D = _load_tex(TEX_GRASS_TUFT)
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.88
	if tex != null:
		mat.albedo_texture = tex
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.35
		mat.albedo_color = Color(1.0, 0.96, 0.88, 1.0)
	else:
		mat.albedo_color = Color(0.38, 0.56, 0.32, 1.0)
	var h: float = rng.randf_range(0.55, 0.95)
	var w: float = h * rng.randf_range(1.15, 1.45)
	var base_rot: float = rng.randf() * PI
	add_textured_quad(root, Vector2(w, h), Vector3(0.0, h * 0.45, 0.0), mat, Vector3(0.0, base_rot, 0.0))
	add_textured_quad(root, Vector2(w, h), Vector3(0.0, h * 0.45, 0.0), mat, Vector3(0.0, base_rot + PI * 0.38, 0.0))
	add_textured_quad(root, Vector2(w * 0.88, h * 0.85), Vector3(0.0, h * 0.38, 0.0), mat, Vector3(0.0, base_rot - PI * 0.34, 0.0))
	return root


# ---------------------------------------------------------------------------
# Buildings & Landmarks (preserving facade textures & pylon at x=-13.2!)
# ---------------------------------------------------------------------------

static func build_gas_station() -> Node3D:
	var root := Node3D.new()
	var wall := make_facade_material(Color(0.84, 0.8, 0.72), 0.25, true, 1)
	var trim := make_cel_material(Color(0.82, 0.32, 0.2), 0.68, Color.BLACK, 0.0, 0.02)
	var wood := make_cel_material(Color(0.5, 0.35, 0.22), 0.9, Color.BLACK, 0.0, 0.02)
	var metal := make_cel_material(Color(0.28, 0.28, 0.34), 0.62, Color.BLACK, 0.0, 0.02)
	var glass := make_cel_material(Color(0.2, 0.28, 0.38), 0.2, Color(0.96, 0.76, 0.4), 0.35, 0.012)
	var screen_glow := make_cel_material(Color(0.32, 0.92, 0.55), 0.1, Color(0.25, 0.9, 0.48), 1.0, 0.0)
	var bollard := make_cel_material(Color(0.94, 0.72, 0.18), 0.65, Color.BLACK, 0.0, 0.014)
	var curb := make_cel_material(Color(0.56, 0.55, 0.58), 0.88, Color.BLACK, 0.0, 0.018)

	add_box(root, Vector3(11.0, 4.2, 7.5), Vector3(-6.0, 2.1, -7.5), wall, Vector3.ZERO, true)
	add_box(root, Vector3(11.4, 0.6, 7.9), Vector3(-6.0, 4.35, -7.5), trim)
	add_box(root, Vector3(3.6, 1.8, 0.14), Vector3(-8.4, 2.1, -3.72), glass)
	add_box(root, Vector3(2.2, 2.6, 0.16), Vector3(-4.2, 1.3, -3.72), metal)
	var awning := build_shop_awning(9.6, Color(0.78, 0.28, 0.18))
	awning.position = Vector3(-6.0, 3.45, -3.7)
	root.add_child(awning)
	var ac := build_ac_unit()
	ac.position = Vector3(-8.4, 4.65, -7.8)
	root.add_child(ac)
	add_cyl(root, 0.24, 0.24, 1.1, Vector3(-3.2, 5.1, -8.5), metal, 8)

	add_box(root, Vector3(12.6, 0.56, 8.4), Vector3(-6.0, 4.4, 1.2), metal, Vector3.ZERO, true)
	add_box(root, Vector3(12.8, 0.34, 8.6), Vector3(-6.0, 4.72, 1.2), trim)
	for lx: float in [-8.4, -3.6]:
		add_box(root, Vector3(2.2, 0.08, 0.7), Vector3(lx, 4.1, 1.2), make_cel_material(Color(1.0, 0.88, 0.62), 0.1, Color(1.0, 0.82, 0.45), 1.1, 0.0))
	for px: float in [-10.8, -1.2]:
		for pz: float in [-1.8, 4.2]:
			add_box(root, Vector3(0.46, 4.4, 0.46), Vector3(px, 2.2, pz), metal, Vector3.ZERO, true)
			var bx: float = px + (0.65 if px < -6.0 else -0.65)
			var bz: float = pz + (0.65 if pz < 1.2 else -0.65)
			add_tapered_limb(root, 0.11, 0.13, 0.9, Vector3(bx, 0.45, bz), bollard, 8, Vector3.ZERO, true, false)

	add_box(root, Vector3(7.4, 0.18, 2.1), Vector3(-6.0, 0.09, 1.2), curb)
	for fx: float in [-8.0, -4.0]:
		add_box(root, Vector3(0.95, 1.75, 0.64), Vector3(fx, 0.96, 1.2), trim, Vector3.ZERO, true)
		add_capsule(root, 0.12, 0.98, Vector3(fx, 1.88, 1.2), metal, 8, 2, Vector3(0.0, 0.0, PI * 0.5)).scale = Vector3(1.0, 1.0, 3.0)
		add_box(root, Vector3(0.62, 0.36, 0.68), Vector3(fx, 1.38, 1.2), screen_glow)
		add_capsule(root, 0.06, 0.56, Vector3(fx + 0.56, 1.02, 1.2), metal, 6, 2)

	for i: int in range(4):
		add_box(root, Vector3(2.8, 0.22, 0.14), Vector3(-1.4, 0.5 + float(i) * 0.42, -3.55), wood, Vector3(0.0, 0.0, 0.08 * (float(i) - 1.5)), true)

	# Glowing "GAS" canopy sign + tall roadside pylon sign preserved cleanly at far-left x = -13.2!
	add_box(root, Vector3(3.6, 1.4, 0.35), Vector3(-6.0, 5.68, 4.9), metal)
	add_box(root, Vector3(3.15, 1.04, 0.42), Vector3(-6.0, 5.68, 4.92), make_cel_material(Color(0.88, 0.28, 0.14), 0.2, Color(0.95, 0.36, 0.14), 1.05, 0.0))
	add_cyl(root, 0.2, 0.24, 7.6, Vector3(-13.2, 3.8, 4.8), metal, 8)
	add_box(root, Vector3(2.8, 1.9, 0.38), Vector3(-13.2, 6.8, 4.8), metal)
	add_box(root, Vector3(2.4, 1.5, 0.44), Vector3(-13.2, 6.8, 4.8), make_cel_material(Color(0.92, 0.32, 0.16), 0.2, Color(0.96, 0.4, 0.16), 1.0, 0.0))

	var drum1 := build_oil_drum(Color(0.68, 0.22, 0.18), false)
	drum1.position = Vector3(-10.8, 0.0, -3.1)
	root.add_child(drum1)
	var drum2 := build_oil_drum(Color(0.24, 0.42, 0.56), true)
	drum2.position = Vector3(-9.7, 0.0, -2.5)
	root.add_child(drum2)
	var vm := build_vending_machine(1)
	vm.position = Vector3(-10.8, 0.0, -4.6)
	root.add_child(vm)
	add_box(root, Vector3(1.1, 0.85, 1.1), Vector3(-10.8, 0.42, -1.7), wood, Vector3(0.0, 0.28, 0.0), true)

	var safe_light := OmniLight3D.new()
	safe_light.light_color = Color(1.0, 0.78, 0.46)
	safe_light.light_energy = 3.8
	safe_light.omni_range = 22.0
	safe_light.position = Vector3(-6.0, 4.0, 1.2)
	root.add_child(safe_light)
	return root


static func build_landmark_building(kind: String) -> Node3D:
	var root := Node3D.new()
	match kind:
		"hospital":
			var wall := make_facade_material(Color(0.86, 0.84, 0.82), 0.3, true, 2)
			var accent := make_cel_material(Color(0.46, 0.5, 0.58), 0.82, Color.BLACK, 0.0, 0.02)
			var red := make_cel_material(Color(0.78, 0.16, 0.2), 0.4, Color(0.86, 0.16, 0.18), 0.82, 0.0)
			add_box(root, Vector3(18.0, 14.0, 14.0), Vector3(0.0, 7.0, 0.0), wall, Vector3.ZERO, true)
			add_box(root, Vector3(18.6, 0.7, 14.6), Vector3(0.0, 14.1, 0.0), accent)
			add_box(root, Vector3(10.0, 4.2, 5.2), Vector3(0.0, 2.1, 9.2), accent, Vector3.ZERO, true)
			var h_awn := build_shop_awning(8.4, Color(0.72, 0.18, 0.22))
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
			var wall := make_facade_material(Color(0.72, 0.78, 0.88), 0.26, false, 3)
			var dark := make_cel_material(Color(0.18, 0.22, 0.3), 0.8, Color.BLACK, 0.0, 0.02)
			var blue_trim := make_cel_material(Color(0.16, 0.38, 0.68), 0.52, Color(0.14, 0.38, 0.72), 0.42, 0.016)
			var blue := make_cel_material(Color(0.18, 0.48, 0.86), 0.28, Color(0.16, 0.46, 0.88), 0.85, 0.0)
			var red := make_cel_material(Color(0.86, 0.18, 0.2), 0.28, Color(0.88, 0.16, 0.16), 0.82, 0.0)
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
			var conc := make_cel_material(Color(0.54, 0.51, 0.52), 0.88, Color.BLACK, 0.0, 0.024)
			var rail := make_cel_material(Color(0.64, 0.6, 0.6), 0.86, Color.BLACK, 0.0, 0.018)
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
			var steel := make_cel_material(Color(0.76, 0.26, 0.24), 0.62, Color.BLACK, 0.0, 0.02)
			var fence := make_cel_material(Color(0.28, 0.3, 0.38), 0.65, Color.BLACK, 0.0, 0.014)
			var base := make_cel_material(Color(0.46, 0.45, 0.5), 0.85, Color.BLACK, 0.0, 0.024)
			var beacon := make_cel_material(Color(1.0, 0.16, 0.2), 0.1, Color(1.0, 0.15, 0.18), 1.3, 0.0)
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
			l.light_color = Color(1.0, 0.2, 0.22)
			l.light_energy = 4.6
			l.omni_range = 30.0
			l.position = Vector3(0.0, 32.5, 0.0)
			root.add_child(l)

		"extraction":
			var pad := make_cel_material(Color(0.28, 0.27, 0.34), 0.86, Color.BLACK, 0.0, 0.018)
			var ring := make_cel_material(Color(0.26, 0.94, 0.58), 0.18, Color(0.22, 0.98, 0.54), 1.2, 0.0)
			var yellow := make_cel_material(Color(0.96, 0.78, 0.24), 0.65, Color.BLACK, 0.0, 0.0)
			var wood := make_cel_material(Color(0.5, 0.36, 0.24), 0.86, Color.BLACK, 0.0, 0.018)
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
			beacon.light_color = Color(0.28, 1.0, 0.58)
			beacon.light_energy = 4.5
			beacon.omni_range = 26.0
			beacon.position = Vector3(0.0, 4.2, 0.0)
			root.add_child(beacon)
	return root
