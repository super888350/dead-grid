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
		{"arch": "shambler", "pos": Vector3(-3.4, 0.0, -17.5)},
		{"arch": "shambler", "pos": Vector3(3.6, 0.0, -19.0)},
		{"arch": "runner", "pos": Vector3(-0.6, 0.0, -23.5)},
		{"arch": "crawler", "pos": Vector3(5.2, 0.0, -18.2)},
		{"arch": "riot", "pos": Vector3(-4.6, 0.0, -26.5)},
		{"arch": "brute", "pos": Vector3(2.4, 0.0, -35.0)}
	]
	for item in roster:
		var z := ZombieAI.new()
		z.archetype = str(item["arch"])
		z.position = item["pos"]
		add_child(z)
