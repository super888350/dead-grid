extends Node3D
## Root bootstrap scene script for Dead Grid.
## Hosts the live 3D Title Screen cinematic camera and pauses combat safely while on the title overlay.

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

	# Frame a dramatic starter horde down the wet arterial street so the first frame reads instantly.
	_spawn_intro_horde()

	# Dedicated cinematic camera for the live 3D Title Screen (rule-of-thirds survivor + Gas Station + horde)
	_title_cam = Camera3D.new()
	_title_cam.name = "TitleCamera"
	_title_cam.fov = 56.0
	_title_cam.near = 0.15
	_title_cam.far = 280.0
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
	_freeze_title_combat()


func _update_title_camera(delta: float) -> void:
	_title_time += delta
	if _title_cam == null:
		return
	var sway_x: float = sin(_title_time * 0.28) * 0.78
	var sway_y: float = sin(_title_time * 0.52) * 0.11
	_title_cam.global_position = Vector3(-2.4 + sway_x, 2.65 + sway_y, 13.0)
	_title_cam.look_at(Vector3(-1.4, 1.55, -14.0), Vector3.UP)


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
		GameState.push_notification("DEAD GRID — GRAB FUEL VALVE BEHIND GAS STATION", Color(1.0, 0.88, 0.4))
	elif str(q.get("id", "done")) != "done":
		GameState.push_notification("DEAD GRID — %s" % str(q.get("objective", "")).to_upper(), Color(1.0, 0.88, 0.4))
	else:
		GameState.push_notification("DEAD GRID — FREE ROAM", Color(0.45, 1.0, 0.65))


func _spawn_intro_horde() -> void:
	var roster: Array[Dictionary] = [
		{"arch": "shambler", "pos": Vector3(-3.6, 0.0, -25.0)},
		{"arch": "shambler", "pos": Vector3(3.8, 0.0, -28.0)},
		{"arch": "runner", "pos": Vector3(-0.8, 0.0, -36.0)},
		{"arch": "crawler", "pos": Vector3(5.6, 0.0, -26.5)},
		{"arch": "riot", "pos": Vector3(-5.0, 0.0, -38.0)},
		{"arch": "brute", "pos": Vector3(2.0, 0.0, -48.0)}
	]
	for item in roster:
		var z := ZombieAI.new()
		z.archetype = str(item["arch"])
		z.position = item["pos"]
		add_child(z)
