extends Node3D
## Root bootstrap scene script for Dead Grid.

var world_mgr: WorldManager
var weather: DayNightWeather
var mission_mgr: MissionManager
var player: PlayerController
var hud: HUDController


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
