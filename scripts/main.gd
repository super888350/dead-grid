extends Node3D
## Root bootstrap scene script for Dead Grid (Style 4: Modern Anime Cel-Shaded Tokyo Sunset).
## Hosts the live 3D Title Screen cinematic camera, gentle red-scarf breeze animation on title,
## and pauses combat safely while on the title overlay.

var world_mgr: WorldManager
var weather: DayNightWeather
var mission_mgr: MissionManager
var player: PlayerController
var hud: HUDController

var _title_cam: Camera3D
var _title_time: float = 0.0
var _title_paused_zombies: Array[Node] = []
var _intro_toast_shown: bool = false


func _ready() -> void:
	weather = DayNightWeather.new()
	weather.name = "DayNightWeather"
	add_child(weather)

	world_mgr = WorldManager.new()
	world_mgr.name = "WorldManager"
	add_child(world_mgr)

	player = PlayerController.new()
	player.name = "Player"
	player.position = Vector3(0.0, 0.25, 5.5)
	add_child(player)

	mission_mgr = MissionManager.new()
	mission_mgr.name = "MissionManager"
	add_child(mission_mgr)

	hud = HUDController.new()
	hud.name = "HUD"
	add_child(hud)

	weather.set_follow_target(player)
	world_mgr.set_player(player)
	mission_mgr.setup(self)
	hud.bind(player, world_mgr, mission_mgr)

	# Frame a dramatic starter horde down the sunlit Tokyo avenue with clear poster sightlines.
	_spawn_intro_horde()

	# Dedicated cinematic camera for the live 3D anime Title Screen:
	# Hero + flowing red scarf on rule-of-thirds right, Gas Station left-mid, Konbini + sakura + sunset sky ahead!
	_title_cam = Camera3D.new()
	_title_cam.name = "TitleCamera"
	_title_cam.fov = 58.0
	_title_cam.near = 0.15
	_title_cam.far = 300.0
	add_child(_title_cam)
	_update_title_camera(0.0)

	hud.title_state_changed.connect(_on_title_state_changed)
	hud.game_started.connect(_on_game_started)
	_on_title_state_changed(hud.is_in_title())


func _process(delta: float) -> void:
	if hud == null or not hud.is_in_title():
		return
	if _title_cam and not _title_cam.current:
		_title_cam.current = true
	_update_title_camera(delta)
	_animate_title_scarf()
	_freeze_title_combat()


func _update_title_camera(delta: float) -> void:
	_title_time += delta
	if _title_cam == null:
		return
	var sway_x: float = sin(_title_time * 0.26) * 0.68
	var sway_y: float = sin(_title_time * 0.50) * 0.10
	_title_cam.global_position = Vector3(-2.55 + sway_x, 2.35 + sway_y, 11.4)
	_title_cam.look_at(Vector3(-1.2, 2.25, -16.0), Vector3.UP)


func _animate_title_scarf() -> void:
	if not is_instance_valid(player) or not ("_rig" in player):
		return
	var rig: Variant = player.get("_rig")
	if typeof(rig) != TYPE_DICTIONARY or not (rig as Dictionary).has("scarf_segments"):
		return
	var segs: Variant = (rig as Dictionary)["scarf_segments"]
	if typeof(segs) != TYPE_ARRAY:
		return
	var arr: Array = segs
	for i in range(arr.size()):
		var seg := arr[i] as Node3D
		if seg == null:
			continue
		var fi: float = float(i)
		seg.rotation.x = 0.24 + sin(_title_time * 4.2 - fi * 0.85) * (0.09 + fi * 0.03)
		seg.rotation.y = sin(_title_time * 2.8 - fi * 0.65) * (0.14 + fi * 0.05)


func _freeze_title_combat() -> void:
	if is_instance_valid(player):
		player.set_physics_process(false)
		player.is_firing = false
	for z in get_tree().get_nodes_in_group("zombies"):
		if is_instance_valid(z) and z.is_physics_processing():
			z.set_physics_process(false)
			if not _title_paused_zombies.has(z):
				_title_paused_zombies.append(z)


func _resume_combat() -> void:
	if is_instance_valid(player):
		player.set_physics_process(true)
	for z in _title_paused_zombies:
		if is_instance_valid(z):
			z.set_physics_process(true)
	_title_paused_zombies.clear()
	for z in get_tree().get_nodes_in_group("zombies"):
		if is_instance_valid(z):
			z.set_physics_process(true)


func _on_title_state_changed(in_title: bool) -> void:
	if in_title:
		_freeze_title_combat()
		if _title_cam:
			_title_cam.current = true
		if is_instance_valid(player) and player.camera:
			player.camera.current = false
	else:
		_resume_combat()
		if _title_cam:
			_title_cam.current = false
		if is_instance_valid(player) and player.camera:
			player.camera.current = true


func _on_game_started() -> void:
	if _intro_toast_shown:
		return
	_intro_toast_shown = true
	var q: Dictionary = mission_mgr.get_current_quest()
	if GameState.quest_index == 0:
		GameState.push_notification("DEAD GRID — GRAB FUEL VALVE BEHIND FUEL STOP", Color(1.0, 0.84, 0.42))
	elif str(q.get("id", "done")) != "done":
		GameState.push_notification("DEAD GRID — %s" % str(q.get("objective", "")).to_upper(), Color(1.0, 0.84, 0.42))
	else:
		GameState.push_notification("DEAD GRID — FREE ROAM", Color(0.36, 0.96, 0.62))


func _spawn_intro_horde() -> void:
	var roster: Array[Dictionary] = [
		{"arch": "shambler", "pos": Vector3(-3.8, 0.0, -25.5)},
		{"arch": "shambler", "pos": Vector3(3.6, 0.0, -29.0)},
		{"arch": "runner", "pos": Vector3(-0.8, 0.0, -37.0)},
		{"arch": "crawler", "pos": Vector3(5.6, 0.0, -27.0)},
		{"arch": "riot", "pos": Vector3(-4.8, 0.0, -39.5)},
		{"arch": "brute", "pos": Vector3(2.2, 0.0, -49.0)}
	]
	for item in roster:
		var z := ZombieAI.new()
		z.archetype = str(item["arch"])
		z.position = item["pos"]
		add_child(z)
