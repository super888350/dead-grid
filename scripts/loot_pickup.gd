class_name LootPickup
extends Area3D
## Floating stylized world pickup with distinct low-poly silhouettes per loot type.

@export var loot_type: String = "ammo_556"
@export var amount: int = 24
@export var label_text: String = ""
@export var quest_item_id: String = ""

var _bob_time: float = 0.0
var _visual: Node3D
var _base_y: float = 0.65
var _ring_mesh: MeshInstance3D = null
var _beacon_mesh: MeshInstance3D = null
var _omni_light: OmniLight3D = null
var _base_light_energy: float = 3.2


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2 # Player layer
	add_to_group("pickups")

	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 2.15 if loot_type in ["quest_item", "dropped_bag", "supply_crate"] else 1.45
	cs.shape = sphere
	add_child(cs)

	_visual = Node3D.new()
	_visual.position = Vector3(0.0, _base_y, 0.0)
	add_child(_visual)

	var col: Color = _get_color()
	_build_silhouette(col)

	# Subtle colored ground halo for readability without blinding white blowout
	var ring_r: float = 0.96 if loot_type in ["quest_item", "dropped_bag", "supply_crate"] else 0.72
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(col.r, col.g, col.b, 0.42)
	_ring_mesh = MeshFactory.add_cyl(self, ring_r, ring_r + 0.05, 0.03, Vector3(0.0, 0.03, 0.0), ring_mat, 18)

	if loot_type in ["quest_item", "dropped_bag", "supply_crate"]:
		_omni_light = OmniLight3D.new()
		_omni_light.light_color = col
		_base_light_energy = 2.0 if loot_type == "quest_item" else 2.8
		_omni_light.light_energy = _base_light_energy
		_omni_light.omni_range = 10.0
		_omni_light.position = Vector3(0.0, 1.5, 0.0)
		add_child(_omni_light)

	# Tall beacon beam on dropped death bag so players locate their gear easily
	if loot_type == "dropped_bag":
		_beacon_mesh = _create_beacon_beam(Color(1.0, 0.28, 0.85, 0.20), 28.0, 0.24)
		add_child(_beacon_mesh)

	body_entered.connect(_on_body_entered)


func _build_silhouette(col: Color) -> void:
	var white_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.86, 0.88, 0.90), 0.58, Color.BLACK, 0.0, 0.02)
	var dark_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.16, 0.18, 0.22), 0.65, Color.BLACK, 0.0, 0.02)
	var metal_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.62, 0.68, 0.74), 0.35, Color.BLACK, 0.0, 0.018)
	var glow_mat: ShaderMaterial = MeshFactory.make_cel_material(col, 0.32, col, 0.78 if loot_type == "quest_item" else (0.95 if _is_high_value() else 0.58), 0.013)

	match loot_type:
		"medkit":
			_base_y = 0.62
			MeshFactory.add_box(_visual, Vector3(0.66, 0.44, 0.26), Vector3.ZERO, white_mat)
			# Handle arch on top
			MeshFactory.add_box(_visual, Vector3(0.24, 0.05, 0.08), Vector3(0.0, 0.28, 0.0), dark_mat)
			MeshFactory.add_box(_visual, Vector3(0.05, 0.09, 0.08), Vector3(-0.1, 0.24, 0.0), dark_mat)
			MeshFactory.add_box(_visual, Vector3(0.05, 0.09, 0.08), Vector3(0.1, 0.24, 0.0), dark_mat)
			# Crimson cross front & back
			var cross_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.95, 0.16, 0.16), 0.28, Color(0.95, 0.18, 0.16), 0.95, 0.0)
			for sz in [-0.14, 0.14]:
				MeshFactory.add_box(_visual, Vector3(0.1, 0.26, 0.03), Vector3(0.0, 0.0, sz), cross_mat)
				MeshFactory.add_box(_visual, Vector3(0.26, 0.1, 0.03), Vector3(0.0, 0.0, sz), cross_mat)

		"fuel":
			_base_y = 0.68
			var red_can: ShaderMaterial = MeshFactory.make_cel_material(Color(0.88, 0.18, 0.14), 0.48, Color(0.6, 0.12, 0.08), 0.35, 0.022)
			var spout_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.98, 0.78, 0.18), 0.35, Color(0.8, 0.6, 0.1), 0.5, 0.015)
			MeshFactory.add_box(_visual, Vector3(0.42, 0.58, 0.24), Vector3.ZERO, red_can)
			# Recessed X crossbars for classic jerrycan silhouette
			MeshFactory.add_box(_visual, Vector3(0.32, 0.05, 0.27), Vector3(0.0, 0.02, 0.0), dark_mat, Vector3(0.0, 0.0, 0.62))
			MeshFactory.add_box(_visual, Vector3(0.32, 0.05, 0.27), Vector3(0.0, 0.02, 0.0), dark_mat, Vector3(0.0, 0.0, -0.62))
			# Top carry handle & angled spout
			MeshFactory.add_box(_visual, Vector3(0.26, 0.08, 0.08), Vector3(-0.04, 0.33, 0.0), red_can)
			MeshFactory.add_cyl(_visual, 0.045, 0.055, 0.18, Vector3(0.14, 0.34, 0.0), spout_mat, 8, Vector3(0.0, 0.0, -0.55))

		"ammo_9mm", "ammo_shells", "ammo_556":
			_base_y = 0.56
			var crate_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.24, 0.3, 0.22), 0.72, Color.BLACK, 0.0, 0.022)
			MeshFactory.add_box(_visual, Vector3(0.62, 0.32, 0.36), Vector3.ZERO, crate_mat)
			MeshFactory.add_box(_visual, Vector3(0.66, 0.08, 0.4), Vector3(0.0, 0.17, 0.0), crate_mat)
			# Colored caliber stripe
			MeshFactory.add_box(_visual, Vector3(0.65, 0.09, 0.38), Vector3(0.0, -0.02, 0.0), glow_mat)
			# Mini rounds/shells on top for instant readability
			var round_count: int = 3 if loot_type == "ammo_shells" else 4
			for i in range(round_count):
				var ox: float = (float(i) - float(round_count - 1) * 0.5) * 0.12
				MeshFactory.add_cyl(_visual, 0.032, 0.032, 0.12, Vector3(ox, 0.26, 0.0), glow_mat, 8)

		"scrap":
			_base_y = 0.62
			var rust_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.55, 0.38, 0.26), 0.78, Color.BLACK, 0.0, 0.02)
			# Metal plate stack
			MeshFactory.add_box(_visual, Vector3(0.56, 0.12, 0.36), Vector3(0.0, -0.1, 0.0), metal_mat, Vector3(0.0, 0.22, 0.06))
			MeshFactory.add_box(_visual, Vector3(0.46, 0.1, 0.3), Vector3(0.0, 0.02, 0.0), rust_mat, Vector3(0.0, -0.18, -0.04))
			# Gear disc + teeth
			var gear_center := Vector3(0.0, 0.18, 0.0)
			MeshFactory.add_cyl(_visual, 0.2, 0.2, 0.08, gear_center, metal_mat, 10, Vector3(PI * 0.5, 0.0, 0.2))
			MeshFactory.add_cyl(_visual, 0.07, 0.07, 0.11, gear_center, dark_mat, 8, Vector3(PI * 0.5, 0.0, 0.2))
			for t in range(6):
				var ang: float = float(t) * TAU / 6.0
				var tooth_pos: Vector3 = gear_center + Vector3(cos(ang) * 0.22, sin(ang) * 0.22, 0.0)
				MeshFactory.add_box(_visual, Vector3(0.08, 0.08, 0.08), tooth_pos, glow_mat, Vector3(0.0, 0.0, ang))

		"food":
			_base_y = 0.58
			var label_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.96, 0.68, 0.18), 0.45, Color(0.85, 0.52, 0.1), 0.55, 0.018)
			var red_band: ShaderMaterial = MeshFactory.make_cel_material(Color(0.86, 0.24, 0.16), 0.45, Color.BLACK, 0.0, 0.0)
			MeshFactory.add_cyl(_visual, 0.21, 0.21, 0.44, Vector3.ZERO, metal_mat, 12)
			MeshFactory.add_cyl(_visual, 0.22, 0.22, 0.28, Vector3.ZERO, label_mat, 12)
			MeshFactory.add_cyl(_visual, 0.225, 0.225, 0.06, Vector3(0.0, 0.1, 0.0), red_band, 12)
			MeshFactory.add_cyl(_visual, 0.23, 0.23, 0.04, Vector3(0.0, 0.22, 0.0), metal_mat, 12)
			MeshFactory.add_cyl(_visual, 0.23, 0.23, 0.04, Vector3(0.0, -0.22, 0.0), metal_mat, 12)

		"water":
			_base_y = 0.64
			var bottle_mat := StandardMaterial3D.new()
			bottle_mat.albedo_color = Color(0.22, 0.72, 1.0, 0.82)
			bottle_mat.emission_enabled = true
			bottle_mat.emission = Color(0.18, 0.68, 1.0)
			bottle_mat.emission_energy_multiplier = 0.9
			bottle_mat.roughness = 0.12
			bottle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			MeshFactory.add_cyl(_visual, 0.16, 0.17, 0.42, Vector3(0.0, -0.05, 0.0), bottle_mat, 12)
			MeshFactory.add_cyl(_visual, 0.065, 0.16, 0.14, Vector3(0.0, 0.23, 0.0), bottle_mat, 12)
			MeshFactory.add_cyl(_visual, 0.072, 0.072, 0.08, Vector3(0.0, 0.34, 0.0), white_mat, 10)
			MeshFactory.add_cyl(_visual, 0.175, 0.175, 0.11, Vector3(0.0, -0.03, 0.0), white_mat, 12)

		"throwable":
			_base_y = 0.6
			var olive_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.28, 0.38, 0.24), 0.6, Color(0.9, 0.45, 0.12), 0.35, 0.02)
			MeshFactory.add_cyl(_visual, 0.16, 0.14, 0.28, Vector3.ZERO, olive_mat, 10)
			MeshFactory.add_cyl(_visual, 0.12, 0.15, 0.1, Vector3(0.0, 0.16, 0.0), olive_mat, 10)
			MeshFactory.add_box(_visual, Vector3(0.1, 0.1, 0.1), Vector3(0.0, 0.24, 0.0), dark_mat)
			MeshFactory.add_box(_visual, Vector3(0.04, 0.2, 0.06), Vector3(0.14, 0.14, 0.0), dark_mat, Vector3(0.0, 0.0, -0.35))
			MeshFactory.add_cyl(_visual, 0.07, 0.07, 0.03, Vector3(-0.12, 0.24, 0.0), glow_mat, 10, Vector3(PI * 0.5, 0.0, 0.0))

		"supply_crate":
			_base_y = 0.72
			var crate_body: ShaderMaterial = MeshFactory.make_cel_material(Color(0.18, 0.28, 0.34), 0.55, Color(0.08, 0.35, 0.42), 0.45, 0.026)
			MeshFactory.add_box(_visual, Vector3(0.92, 0.62, 0.72), Vector3.ZERO, crate_body)
			MeshFactory.add_box(_visual, Vector3(0.98, 0.12, 0.78), Vector3(0.0, 0.28, 0.0), glow_mat)
			MeshFactory.add_box(_visual, Vector3(0.14, 0.66, 0.76), Vector3(-0.26, 0.0, 0.0), glow_mat)
			MeshFactory.add_box(_visual, Vector3(0.14, 0.66, 0.76), Vector3(0.26, 0.0, 0.0), glow_mat)
			# Beacon pod on top
			MeshFactory.add_cyl(_visual, 0.1, 0.14, 0.22, Vector3(0.0, 0.44, 0.0), glow_mat, 8)

		"dropped_bag":
			_base_y = 0.74
			var bag_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.24, 0.22, 0.28), 0.75, Color(0.45, 0.12, 0.4), 0.5, 0.025)
			MeshFactory.add_box(_visual, Vector3(0.58, 0.68, 0.34), Vector3.ZERO, bag_mat)
			# Side pouches
			MeshFactory.add_box(_visual, Vector3(0.14, 0.34, 0.24), Vector3(-0.34, -0.06, 0.0), bag_mat)
			MeshFactory.add_box(_visual, Vector3(0.14, 0.34, 0.24), Vector3(0.34, -0.06, 0.0), bag_mat)
			# Glowing magenta straps & bedroll
			MeshFactory.add_box(_visual, Vector3(0.08, 0.58, 0.38), Vector3(-0.16, 0.0, 0.0), glow_mat)
			MeshFactory.add_box(_visual, Vector3(0.08, 0.58, 0.38), Vector3(0.16, 0.0, 0.0), glow_mat)
			MeshFactory.add_cyl(_visual, 0.11, 0.11, 0.52, Vector3(0.0, 0.42, 0.0), glow_mat, 10, Vector3(0.0, 0.0, PI * 0.5))

		"quest_item":
			_base_y = 0.85
			var case_mat: ShaderMaterial = MeshFactory.make_cel_material(Color(0.22, 0.2, 0.14), 0.38, Color(0.65, 0.48, 0.08), 0.55, 0.028)
			MeshFactory.add_box(_visual, Vector3(0.76, 0.48, 0.52), Vector3.ZERO, case_mat)
			MeshFactory.add_box(_visual, Vector3(0.82, 0.1, 0.58), Vector3(0.0, 0.2, 0.0), glow_mat)
			MeshFactory.add_box(_visual, Vector3(0.82, 0.1, 0.58), Vector3(0.0, -0.2, 0.0), glow_mat)
			# Floating golden diamond crest
			MeshFactory.add_box(_visual, Vector3(0.28, 0.28, 0.28), Vector3(0.0, 0.62, 0.0), glow_mat, Vector3(0.78, 0.0, 0.78))

		_:
			if loot_type.begins_with("weapon_"):
				_base_y = 0.68
				var wcase: ShaderMaterial = MeshFactory.make_cel_material(Color(0.16, 0.2, 0.26), 0.4, Color(0.12, 0.55, 0.7), 0.45, 0.024)
				MeshFactory.add_box(_visual, Vector3(1.06, 0.24, 0.42), Vector3.ZERO, wcase, Vector3(0.0, 0.0, 0.14))
				MeshFactory.add_box(_visual, Vector3(1.08, 0.06, 0.44), Vector3(0.0, 0.04, 0.0), glow_mat, Vector3(0.0, 0.0, 0.14))
				MeshFactory.add_box(_visual, Vector3(0.2, 0.08, 0.1), Vector3(0.0, 0.18, 0.0), dark_mat, Vector3(0.0, 0.0, 0.14))
				# Mini latches
				MeshFactory.add_box(_visual, Vector3(0.08, 0.1, 0.45), Vector3(-0.34, 0.0, 0.0), glow_mat, Vector3(0.0, 0.0, 0.14))
				MeshFactory.add_box(_visual, Vector3(0.08, 0.1, 0.45), Vector3(0.34, 0.0, 0.0), glow_mat, Vector3(0.0, 0.0, 0.14))
			else:
				MeshFactory.add_box(_visual, Vector3(0.56, 0.42, 0.48), Vector3.ZERO, glow_mat)


func _create_beacon_beam(col: Color, height: float, radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius * 0.45
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 10
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = col
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cyl.material = mat
	mi.mesh = cyl
	mi.position = Vector3(0.0, height * 0.5, 0.0)
	return mi


func _is_high_value() -> bool:
	return loot_type in ["quest_item", "dropped_bag", "supply_crate"] or loot_type.begins_with("weapon_")


func _process(delta: float) -> void:
	_bob_time += delta
	if _visual:
		_visual.position.y = _base_y + sin(_bob_time * 3.0) * 0.12
		_visual.rotation.y += delta * (1.8 if loot_type == "quest_item" else 1.35)
	if _ring_mesh:
		var pulse: float = 1.0 + sin(_bob_time * 4.2) * (0.12 if _is_high_value() else 0.05)
		_ring_mesh.scale = Vector3(pulse, 1.0, pulse)
	if _beacon_mesh:
		var bp: float = 0.85 + sin(_bob_time * 3.8) * 0.25
		_beacon_mesh.scale = Vector3(bp, 1.0, bp)
	if _omni_light:
		_omni_light.light_energy = _base_light_energy * (0.85 + sin(_bob_time * 4.0) * 0.25)


func _get_color() -> Color:
	match loot_type:
		"medkit": return Color(0.28, 0.95, 0.42)
		"food": return Color(0.96, 0.76, 0.25)
		"water": return Color(0.25, 0.72, 1.0)
		"fuel": return Color(0.95, 0.34, 0.18)
		"scrap": return Color(0.7, 0.75, 0.82)
		"ammo_9mm": return Color(0.95, 0.85, 0.38)
		"ammo_shells": return Color(0.9, 0.38, 0.22)
		"ammo_556": return Color(0.72, 0.86, 0.36)
		"throwable": return Color(0.95, 0.52, 0.22)
		"weapon_smg", "weapon_revolver", "weapon_sniper": return Color(0.35, 0.92, 1.0)
		"quest_item": return Color(1.0, 0.78, 0.36)
		"dropped_bag": return Color(1.0, 0.38, 0.74)
		"supply_crate": return Color(0.32, 0.88, 1.0)
		_: return Color(0.88, 0.84, 0.92)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		collect()


func collect() -> void:
	match loot_type:
		"medkit":
			GameState.medkits += amount
			GameState.push_notification("+%d MEDKIT" % amount, Color(0.38, 1.0, 0.5))
		"food":
			GameState.food_cans += amount
			GameState.push_notification("+%d FOOD" % amount, Color(1.0, 0.82, 0.35))
		"water":
			GameState.water_bottles += amount
			GameState.push_notification("+%d WATER" % amount, Color(0.38, 0.82, 1.0))
		"fuel":
			GameState.fuel_cans += amount
			GameState.push_notification("+%d FUEL CAN" % amount, Color(1.0, 0.48, 0.25))
		"scrap":
			GameState.scrap_parts += amount
			GameState.push_notification("+%d SCRAP PARTS" % amount, Color(0.85, 0.9, 0.98))
		"ammo_9mm":
			GameState.reserve_ammo["9mm"] += amount
			GameState.push_notification("+%d 9MM AMMO" % amount, Color(1.0, 0.9, 0.45))
		"ammo_shells":
			GameState.reserve_ammo["shells"] += amount
			GameState.push_notification("+%d SHELLS" % amount, Color(1.0, 0.5, 0.3))
		"ammo_556":
			GameState.reserve_ammo["556"] += amount
			GameState.push_notification("+%d 5.56 AMMO" % amount, Color(0.82, 0.95, 0.45))
		"throwable":
			var kind: String = GameState.THROWABLE_ORDER[randi() % GameState.THROWABLE_ORDER.size()]
			GameState.throwables[kind] += 1
			GameState.push_notification("+1 %s" % kind.to_upper(), Color(1.0, 0.65, 0.3))
		"weapon_smg":
			GameState.unlocked_weapons["smg"] = true
			GameState.reserve_ammo["9mm"] += 30
			GameState.push_notification("UNLOCKED: MP5 SMG!", Color(0.35, 0.96, 1.0))
		"weapon_revolver":
			GameState.unlocked_weapons["revolver"] = true
			GameState.reserve_ammo["9mm"] += 18
			GameState.push_notification("UNLOCKED: .44 MAGNUM!", Color(0.35, 0.96, 1.0))
		"weapon_sniper":
			GameState.unlocked_weapons["sniper"] = true
			GameState.reserve_ammo["556"] += 15
			GameState.push_notification("UNLOCKED: MARKSMAN DMR!", Color(0.35, 0.96, 1.0))
		"supply_crate":
			GameState.reserve_ammo["556"] += 36
			GameState.reserve_ammo["shells"] += 8
			GameState.medkits += 1
			GameState.scrap_parts += 18
			GameState.throwables["grenade"] += 1
			GameState.side_mission = {}
			GameState.push_notification("SUPPLY DROP LOOTED! (+18 SCRAP)", Color(0.35, 1.0, 0.95))
		"dropped_bag":
			GameState.recover_dropped_bag()
		"quest_item":
			if quest_item_id != "":
				var mission_mgr: Node = get_tree().get_first_node_in_group("mission_manager")
				if mission_mgr and mission_mgr.has_method("complete_quest_item"):
					mission_mgr.complete_quest_item(quest_item_id, label_text)

	AudioSynth.play("pickup" if loot_type != "quest_item" else "quest", -3.0)
	GameState.inventory_changed.emit()
	GameState.save_game()
	queue_free()
