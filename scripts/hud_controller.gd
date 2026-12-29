class_name HUDController
extends CanvasLayer
## Sleek PUBG/CoD-Mobile style multitouch landscape HUD with rotating road-grid mini-radar,
## dynamic spreading crosshair + hitmarker, damage vignette + directional arc, kill feed,
## contextual vehicle HUD, and upgraded Workbench/Settings modals.


static func _set_anchored(ctrl: Control, ax: float, ay: float, ox: float, oy: float, w: float, h: float) -> void:
	ctrl.anchor_left = ax
	ctrl.anchor_right = ax
	ctrl.anchor_top = ay
	ctrl.anchor_bottom = ay
	ctrl.offset_left = ox
	ctrl.offset_right = ox + w
	ctrl.offset_top = oy
	ctrl.offset_bottom = oy + h


class RadarView:
	extends Control
	var player: Node3D
	var world_mgr: WorldManager
	var mission_mgr: MissionManager

	const RADAR_RANGE_M := 88.0
	const LANDMARK_BADGES := {
		"gas_station": {"code": "G", "col": Color(1.0, 0.78, 0.25)},
		"hospital": {"code": "H", "col": Color(1.0, 0.34, 0.34)},
		"police": {"code": "P", "col": Color(0.32, 0.72, 1.0)},
		"overpass": {"code": "O", "col": Color(1.0, 0.56, 0.2)},
		"radio_tower": {"code": "R", "col": Color(0.86, 0.48, 1.0)},
		"extraction": {"code": "E", "col": Color(0.32, 1.0, 0.55)}
	}

	func _process(_delta: float) -> void:
		queue_redraw()

	func _world_to_local(world_pt: Vector3, yaw: float, scale_m: float) -> Vector2:
		var dx: float = world_pt.x - player.global_position.x
		var dz: float = world_pt.z - player.global_position.z
		var ca: float = cos(yaw)
		var sa: float = sin(yaw)
		return Vector2((dx * ca - dz * sa) * scale_m, (dx * sa + dz * ca) * scale_m)

	func _draw_clipped_line(c: Vector2, a: Vector2, b: Vector2, rad: float, col: Color, width: float) -> void:
		var d: Vector2 = b - a
		var aa: float = d.dot(d)
		if aa < 0.0001:
			return
		var bb: float = 2.0 * a.dot(d)
		var cc: float = a.dot(a) - rad * rad
		var disc: float = bb * bb - 4.0 * aa * cc
		if disc < 0.0:
			return
		var sq: float = sqrt(disc)
		var inv: float = 0.5 / aa
		var t0: float = maxf(0.0, (-bb - sq) * inv)
		var t1: float = minf(1.0, (-bb + sq) * inv)
		if t1 > t0:
			draw_line(c + a + d * t0, c + a + d * t1, col, width, true)

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.46
		var now_s: float = float(Time.get_ticks_msec()) * 0.001

		# Translucent tactical radar plate
		draw_circle(c, r + 2.0, Color(0.02, 0.04, 0.08, 0.65))
		draw_circle(c, r, Color(0.05, 0.08, 0.13, 0.68))

		if player != null:
			var scale_m: float = r / RADAR_RANGE_M
			var yaw: float = player.rotation.y
			var chunk_sz: float = WorldManager.CHUNK_SIZE
			var road_w_px: float = maxf(3.0, WorldManager.ROAD_WIDTH * scale_m)
			var road_col := Color(0.28, 0.36, 0.46, 0.36)
			var lane_col := Color(0.75, 0.82, 0.92, 0.14)

			var base_cx: int = int(floor((player.global_position.x + chunk_sz * 0.5) / chunk_sz))
			var base_cz: int = int(floor((player.global_position.z + chunk_sz * 0.5) / chunk_sz))

			# Aligned city road grid lines (every chunk boundary/center line at CHUNK_SIZE = 56m)
			for i in range(-2, 3):
				var wx: float = float(base_cx + i) * chunk_sz
				var p0 := _world_to_local(Vector3(wx, 0.0, player.global_position.z - RADAR_RANGE_M * 1.6), yaw, scale_m)
				var p1 := _world_to_local(Vector3(wx, 0.0, player.global_position.z + RADAR_RANGE_M * 1.6), yaw, scale_m)
				_draw_clipped_line(c, p0, p1, r - 2.0, road_col, road_w_px)
				_draw_clipped_line(c, p0, p1, r - 2.0, lane_col, 1.0)

				var wz: float = float(base_cz + i) * chunk_sz
				var q0 := _world_to_local(Vector3(player.global_position.x - RADAR_RANGE_M * 1.6, 0.0, wz), yaw, scale_m)
				var q1 := _world_to_local(Vector3(player.global_position.x + RADAR_RANGE_M * 1.6, 0.0, wz), yaw, scale_m)
				_draw_clipped_line(c, q0, q1, r - 2.0, road_col, road_w_px)
				_draw_clipped_line(c, q0, q1, r - 2.0, lane_col, 1.0)

			# Range ring & subtle forward FOV wedge
			draw_arc(c, r * 0.5, 0.0, TAU, 36, Color(0.45, 0.62, 0.78, 0.22), 1.0)
			var fov_pts := PackedVector2Array([c])
			for s in range(9):
				var ang: float = -PI * 0.5 + lerpf(-0.55, 0.55, float(s) / 8.0)
				fov_pts.append(c + Vector2(cos(ang), sin(ang)) * (r * 0.42))
			draw_colored_polygon(fov_pts, Color(0.32, 0.88, 1.0, 0.09))

			# Landmark icons
			var font: Font = ThemeDB.fallback_font
			for coord_v in WorldManager.LANDMARKS.keys():
				var coord: Vector2i = coord_v
				var kind: String = str(WorldManager.LANDMARKS[coord])
				var info: Dictionary = LANDMARK_BADGES.get(kind, {"code": "?", "col": Color.WHITE})
				var world_lm := Vector3(float(coord.x) * chunk_sz, 0.0, float(coord.y) * chunk_sz)
				var loc: Vector2 = _world_to_local(world_lm, yaw, scale_m)
				if loc.length() <= r - 9.0:
					var lp: Vector2 = c + loc
					var lcol: Color = info["col"]
					draw_rect(Rect2(lp - Vector2(6, 6), Vector2(12, 12)), Color(0.05, 0.07, 0.11, 0.88))
					draw_rect(Rect2(lp - Vector2(6, 6), Vector2(12, 12)), lcol, false, 1.4)
					if font:
						draw_string(font, lp + Vector2(-3.5, 3.5), str(info["code"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 9, lcol)

			# Flares (pulsing orange)
			for fl in get_tree().get_nodes_in_group("flares"):
				if fl is Node3D:
					var floc: Vector2 = _world_to_local(fl.global_position, yaw, scale_m)
					if floc.length() <= r - 5.0:
						var fp: Vector2 = c + floc
						var fr: float = 3.5 + sin(now_s * 10.0) * 1.2
						draw_circle(fp, fr + 2.5, Color(1.0, 0.45, 0.12, 0.32))
						draw_circle(fp, fr, Color(1.0, 0.58, 0.15, 0.95))

			# Vehicles (cyan-amber squares)
			for v in get_tree().get_nodes_in_group("vehicles"):
				if v is Node3D:
					var vloc: Vector2 = _world_to_local(v.global_position, yaw, scale_m)
					if vloc.length() > r - 6.0:
						vloc = vloc.normalized() * (r - 6.0)
					var vp: Vector2 = c + vloc
					draw_rect(Rect2(vp - Vector2(4, 4), Vector2(8, 8)), Color(0.06, 0.1, 0.14, 0.9))
					draw_rect(Rect2(vp - Vector2(3, 3), Vector2(6, 6)), Color(0.32, 0.92, 1.0, 0.95))

			# Zombies (archetype-coded blips)
			for z in get_tree().get_nodes_in_group("zombies"):
				if z is Node3D:
					var zloc: Vector2 = _world_to_local(z.global_position, yaw, scale_m)
					if zloc.length() > r - 4.0:
						continue
					var zp: Vector2 = c + zloc
					var arch: String = str(z.archetype) if "archetype" in z else "shambler"
					match arch:
						"brute":
							var br: float = 4.6 + sin(now_s * 7.5) * 0.9
							draw_circle(zp, br + 2.4, Color(1.0, 0.08, 0.14, 0.34))
							draw_circle(zp, br, Color(1.0, 0.14, 0.18, 0.98))
							draw_arc(zp, br, 0.0, TAU, 16, Color(1.0, 0.85, 0.35, 0.85), 1.0)
						"riot":
							draw_circle(zp, 3.6, Color(0.95, 0.25, 0.22, 0.95))
							draw_arc(zp, 4.4, 0.0, TAU, 12, Color(0.55, 0.78, 1.0, 0.9), 1.2)
						"runner":
							draw_circle(zp, 2.8, Color(1.0, 0.48, 0.16, 0.95))
						"crawler":
							draw_circle(zp, 2.2, Color(0.82, 0.22, 0.32, 0.88))
						_:
							draw_circle(zp, 2.4, Color(0.95, 0.26, 0.24, 0.86))

			# Dropped backpack (magenta pulsing diamond)
			if GameState.has_dropped_bag:
				var bloc: Vector2 = _world_to_local(GameState.dropped_bag_pos, yaw, scale_m)
				var edge_bag: bool = bloc.length() > r - 7.0
				if edge_bag:
					bloc = bloc.normalized() * (r - 7.0)
				var bp: Vector2 = c + bloc
				var bs: float = 4.5 + sin(now_s * 6.5) * 1.0
				draw_colored_polygon(PackedVector2Array([
					bp + Vector2(0, -bs), bp + Vector2(bs, 0),
					bp + Vector2(0, bs), bp + Vector2(-bs, 0)
				]), Color(1.0, 0.3, 0.92, 0.96))

			# Active objective beacon (gold dot inside OR pulsing edge arrow outside!)
			if mission_mgr:
				var q: Dictionary = mission_mgr.get_current_quest()
				if q.has("target") and str(q.get("id", "done")) != "done":
					var tloc: Vector2 = _world_to_local(q["target"], yaw, scale_m)
					var pulse: float = 0.7 + 0.3 * sin(now_s * 8.0)
					if tloc.length() <= r - 8.0:
						var qp: Vector2 = c + tloc
						draw_circle(qp, 6.8 * pulse + 2.0, Color(1.0, 0.86, 0.2, 0.28))
						draw_colored_polygon(PackedVector2Array([
							qp + Vector2(0, -5.5), qp + Vector2(5.5, 0),
							qp + Vector2(0, 5.5), qp + Vector2(-5.5, 0)
						]), Color(1.0, 0.9, 0.24, 0.98))
					else:
						var dir: Vector2 = tloc.normalized()
						var perp := Vector2(-dir.y, dir.x)
						var tip: Vector2 = c + dir * (r + 1.0 + 2.5 * pulse)
						var b1: Vector2 = c + dir * (r - 9.0) + perp * 6.5
						var b2: Vector2 = c + dir * (r - 9.0) - perp * 6.5
						draw_colored_polygon(PackedVector2Array([tip, b1, b2]), Color(1.0, 0.88, 0.22, 0.96))
						draw_polyline(PackedVector2Array([tip, b1, b2, tip]), Color(0.1, 0.08, 0.02, 0.85), 1.4, true)

			# Cardinal North 'N' marker rotating along rim
			var north_dir := Vector2(sin(yaw), -cos(yaw))
			var np: Vector2 = c + north_dir * (r - 1.0)
			draw_circle(np, 8.5, Color(0.08, 0.11, 0.18, 0.92))
			draw_arc(np, 8.5, 0.0, TAU, 16, Color(1.0, 0.38, 0.32, 0.9), 1.2)
			if font:
				draw_string(font, np + Vector2(-4.0, 4.0), "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(1.0, 0.42, 0.36))

		# Outer ring & player chevron
		draw_arc(c, r, 0.0, TAU, 56, Color(0.56, 0.72, 0.88, 0.72), 2.0)
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -6.5), c + Vector2(-4.8, 5.0), c + Vector2(0, 2.5), c + Vector2(4.8, 5.0)
		]), Color(0.28, 0.96, 1.0))


class CrosshairView:
	extends Control
	var gap: float = 8.0
	var reload_progress: float = -1.0 # < 0 means not reloading
	var is_ads: bool = false
	var _hit_timer: float = 0.0
	var _hit_duration: float = 0.18
	var _hit_headshot: bool = false
	var _hit_kill: bool = false

	func trigger_hit(is_headshot: bool, is_kill: bool) -> void:
		_hit_headshot = is_headshot
		_hit_kill = is_kill
		_hit_duration = 0.34 if is_kill else (0.26 if is_headshot else 0.17)
		_hit_timer = _hit_duration
		queue_redraw()

	func _process(delta: float) -> void:
		if _hit_timer > 0.0:
			_hit_timer = maxf(0.0, _hit_timer - delta)
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var g: float = clampf(gap, 3.0, 38.0)
		var tick_len: float = 6.5 if is_ads else 8.5
		var fg := Color(0.95, 0.98, 1.0, 0.92) if not is_ads else Color(0.45, 0.96, 1.0, 0.95)
		var bg := Color(0.02, 0.04, 0.06, 0.68)

		# Center dot
		draw_circle(c, 2.4, bg)
		draw_circle(c, 1.5, fg)

		# 4 dynamic spreading ticks with crisp shadow outline
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var p0: Vector2 = c + dir * g
			var p1: Vector2 = c + dir * (g + tick_len)
			draw_line(p0, p1, bg, 4.0)
			draw_line(p0, p1, fg, 2.0)

		# Reload sweep arc around center
		if reload_progress >= 0.0 and reload_progress <= 1.0:
			draw_arc(c, 18.0, -PI * 0.5, -PI * 0.5 + TAU, 32, Color(0.05, 0.08, 0.12, 0.55), 3.0)
			draw_arc(c, 18.0, -PI * 0.5, -PI * 0.5 + TAU * reload_progress, 32, Color(1.0, 0.85, 0.25, 0.95), 2.8)

		# Animated hitmarker X (white hit tick vs crimson/gold headshot/kill X)
		if _hit_timer > 0.0:
			var t: float = _hit_timer / _hit_duration
			var pop: float = 1.0 + (1.0 - t) * (0.45 if _hit_kill else 0.22)
			var hcol: Color
			if _hit_kill:
				hcol = Color(1.0, 0.16, 0.22, clampf(t * 1.4, 0.0, 1.0))
			elif _hit_headshot:
				hcol = Color(1.0, 0.72, 0.18, clampf(t * 1.4, 0.0, 1.0))
			else:
				hcol = Color(1.0, 1.0, 1.0, clampf(t * 1.5, 0.0, 1.0))
			var inner: float = (6.0 if not _hit_kill else 7.0) * pop
			var outer: float = (13.0 if not _hit_kill else 19.0) * pop
			var lw: float = 3.2 if (_hit_kill or _hit_headshot) else 2.2
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var dn: Vector2 = d.normalized()
				draw_line(c + dn * inner, c + dn * outer, Color(0.05, 0.02, 0.02, hcol.a * 0.75), lw + 2.0)
				draw_line(c + dn * inner, c + dn * outer, hcol, lw)
			if _hit_kill:
				var ring_r: float = (10.0 + (1.0 - t) * 14.0)
				draw_arc(c, ring_r, 0.0, TAU, 24, Color(1.0, 0.22, 0.24, hcol.a * 0.55), 1.6)


class DamageVignette:
	extends Control
	var hit_flash: float = 0.0
	var low_hp_alpha: float = 0.0
	var dir_angle: float = 0.0
	var dir_timer: float = 0.0

	func trigger_damage(intensity: float, rel_angle: float = NAN) -> void:
		hit_flash = maxf(hit_flash, clampf(intensity, 0.28, 0.95))
		if not is_nan(rel_angle):
			dir_angle = rel_angle
			dir_timer = 0.72
		queue_redraw()

	func _process(delta: float) -> void:
		var dirty: bool = false
		if hit_flash > 0.0:
			hit_flash = maxf(0.0, hit_flash - delta * 2.1)
			dirty = true
		if dir_timer > 0.0:
			dir_timer = maxf(0.0, dir_timer - delta)
			dirty = true
		if low_hp_alpha > 0.01:
			dirty = true
		if dirty:
			queue_redraw()

	func _draw() -> void:
		var a: float = clampf(hit_flash * 0.58 + low_hp_alpha, 0.0, 0.78)
		if a > 0.005:
			var w: float = size.x
			var h: float = size.y
			var bands: int = 4
			for i in range(bands):
				var frac: float = float(bands - i) / float(bands)
				var bw: float = (22.0 + float(i) * 28.0)
				var col := Color(0.88, 0.08, 0.1, a * frac * 0.34)
				draw_rect(Rect2(0, 0, w, bw), col)
				draw_rect(Rect2(0, h - bw, w, bw), col)
				draw_rect(Rect2(0, bw, bw, maxf(0.0, h - bw * 2.0)), col)
				draw_rect(Rect2(w - bw, bw, bw, maxf(0.0, h - bw * 2.0)), col)

		# Directional red arc around screen center pointing toward damage source
		if dir_timer > 0.0:
			var c: Vector2 = size * 0.5
			var da: float = clampf(dir_timer / 0.72, 0.0, 1.0)
			var arc_r: float = minf(size.x, size.y) * 0.21
			draw_arc(c, arc_r, dir_angle - 0.38, dir_angle + 0.38, 16, Color(1.0, 0.14, 0.16, da * 0.9), 6.5)
			draw_arc(c, arc_r + 3.0, dir_angle - 0.32, dir_angle + 0.32, 16, Color(1.0, 0.55, 0.48, da * 0.55), 2.0)


class JoystickView:
	extends Control
	var output: Vector2 = Vector2.ZERO
	var _touch_idx: int = -1
	var _knob: Vector2 = Vector2.ZERO
	var _max_r: float = 56.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_knob = size * 0.5

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and _touch_idx == -1:
			_max_r = maxf(36.0, minf(size.x, size.y) * 0.34)
			_knob = size * 0.5

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _touch_idx == -1:
				_touch_idx = event.index
				_update_knob(event.position)
			elif not event.pressed and event.index == _touch_idx:
				_release()
		elif event is InputEventScreenDrag and event.index == _touch_idx:
			_update_knob(event.position)
		elif event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed:
					_touch_idx = 99
					_update_knob(event.position)
				else:
					_release()
		elif event is InputEventMouseMotion and _touch_idx == 99:
			_update_knob(event.position)

	func _release() -> void:
		_touch_idx = -1
		_knob = size * 0.5
		output = Vector2.ZERO
		queue_redraw()

	func _update_knob(pos: Vector2) -> void:
		var c: Vector2 = size * 0.5
		var delta: Vector2 = pos - c
		if delta.length() > _max_r:
			delta = delta.normalized() * _max_r
		_knob = c + delta
		output = Vector2(delta.x / _max_r, -delta.y / _max_r)
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var active: bool = (_touch_idx != -1)
		var k: Vector2 = _knob if active else c
		var outer_r: float = _max_r + 12.0
		draw_circle(c, outer_r, Color(0.05, 0.08, 0.13, 0.42 if active else 0.30))
		draw_arc(c, outer_r, 0.0, TAU, 40, Color(0.42, 0.85, 1.0, 0.72) if active else Color(0.82, 0.88, 0.96, 0.38), 2.0)
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + dir * (outer_r - 9.0), c + dir * (outer_r - 2.0), Color(0.88, 0.94, 1.0, 0.32), 2.0)
		draw_circle(k, 25.0, Color(0.86, 0.94, 1.0, 0.56 if active else 0.36))
		draw_arc(k, 25.0, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.82 if active else 0.55), 1.8)


var _player: PlayerController
var _world_mgr: WorldManager
var _mission_mgr: MissionManager

var _hp_bar: ProgressBar
var _hp_val_lbl: Label
var _stam_bar: ProgressBar
var _hunger_bar: ProgressBar
var _thirst_bar: ProgressBar
var _noise_bar: ProgressBar
var _clock_lbl: Label
var _quest_lbl: Label
var _stats_chip_lbl: Label
var _ammo_lbl: Label
var _weapon_slots_box: HBoxContainer
var _cam_lbl: Label
var _throw_lbl: Label
var _notif_lbl: Label
var _notif_timer: float = 0.0
var _kill_feed_box: VBoxContainer
var _kill_feed_entries: Array[Dictionary] = []

var _vignette: DamageVignette
var _crosshair: CrosshairView
var _radar: RadarView
var _joystick: JoystickView
var _interact_btn: Button
var _flash_btn: Button
var _ads_btn: Button
var _on_foot_group: Control
var _vehicle_group: Control
var _veh_speed_lbl: Label
var _veh_fuel_bar: ProgressBar
var _veh_light_btn: Button

var _bag_panel: PanelContainer
var _bag_scrap_lbl: Label
var _bag_weapon_btns: Dictionary = {}
var _bag_stat_bars: Dictionary = {}
var _bag_stat_vals: Dictionary = {}
var _bag_weapon_title: Label
var _bag_throw_lbl: Label
var _bag_ammo_lbl: Label
var _bag_cons_btns: Dictionary = {}
var _bag_att_btns: Dictionary = {}
var _bag_info_lbl: Label

var _menu_panel: PanelContainer
var _gfx_btns: Dictionary = {}
var _audio_btn: Button
var _sens_lbl: Label
var _victory_panel: PanelContainer
var _victory_stats_lbl: Label
var _death_banner: Label
var _death_timer: float = 0.0

var _look_touch_idx: int = -1
var _last_look_pos: Vector2 = Vector2.ZERO
var _veh_steer: float = 0.0
var _veh_throttle: float = 0.0
var _active_vehicle: VehicleController = null

var _smoothed_gap: float = 8.0
var _prev_hp: float = 100.0
var _prev_kills: int = 0
var _safe_pad := Vector4(18.0, 14.0, 18.0, 14.0) # left, top, right, bottom


func _ready() -> void:
	add_to_group("hud")
	_compute_safe_padding()
	_prev_hp = GameState.hp
	_prev_kills = GameState.kills
	_build_ui()

	GameState.stats_changed.connect(_refresh_stats)
	GameState.inventory_changed.connect(_refresh_inventory)
	GameState.weapon_changed.connect(func(_w: String) -> void: _refresh_inventory())
	GameState.quest_updated.connect(func(_q: Dictionary) -> void: _refresh_quest())
	GameState.time_changed.connect(func(_d: int, _h: float, _n: bool) -> void: _refresh_clock())
	GameState.notification_pushed.connect(_show_notification)
	GameState.graphics_changed.connect(func(_p: String) -> void: _refresh_menu_state())
	GameState.game_won.connect(_on_game_won)

	# Connect optional combat-feel signals from @guns safely
	if GameState.has_signal("hit_confirmed"):
		GameState.connect("hit_confirmed", Callable(self, "_on_hit_confirmed"))
	if GameState.has_signal("damage_taken"):
		GameState.connect("damage_taken", Callable(self, "_on_damage_taken"))
	if GameState.has_signal("kill_feed_event"):
		GameState.connect("kill_feed_event", Callable(self, "_on_kill_feed_event"))


func _compute_safe_padding() -> void:
	_safe_pad = Vector4(18.0, 14.0, 18.0, 14.0)
	var win_sz: Vector2i = DisplayServer.window_get_size()
	if win_sz.x <= 0 or win_sz.y <= 0:
		return
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return
	var vr: Vector2 = get_viewport().get_visible_rect().size
	if vr.x <= 0.0 or vr.y <= 0.0:
		return
	var sx: float = vr.x / float(win_sz.x)
	var sy: float = vr.y / float(win_sz.y)
	_safe_pad.x = maxf(18.0, float(safe.position.x) * sx + 8.0)
	_safe_pad.y = maxf(14.0, float(safe.position.y) * sy + 6.0)
	_safe_pad.z = maxf(18.0, float(maxi(0, win_sz.x - (safe.position.x + safe.size.x))) * sx + 8.0)
	_safe_pad.w = maxf(14.0, float(maxi(0, win_sz.y - (safe.position.y + safe.size.y))) * sy + 6.0)


func bind(player: PlayerController, world_mgr: WorldManager, mission_mgr: MissionManager) -> void:
	_player = player
	_world_mgr = world_mgr
	_mission_mgr = mission_mgr
	_radar.player = player
	_radar.world_mgr = world_mgr
	_radar.mission_mgr = mission_mgr
	player.interact_context_changed.connect(_on_interact_context)
	player.vehicle_mode_changed.connect(_on_vehicle_mode)
	player.camera_mode_changed.connect(_on_camera_mode)
	_prev_hp = GameState.hp
	_prev_kills = GameState.kills
	_refresh_stats()
	_refresh_inventory()
	_refresh_quest()
	_refresh_clock()
	_refresh_menu_state()


func _process(delta: float) -> void:
	if _player:
		if _active_vehicle == null:
			_player.move_input = _joystick.output
		else:
			_player.move_input = Vector2(_veh_steer, _veh_throttle)
			_veh_speed_lbl.text = "%d KM/H" % _active_vehicle.get_speed_kmh()
			_veh_fuel_bar.value = _active_vehicle.fuel
			if _veh_light_btn:
				var l_on: bool = _active_vehicle.headlights_on
				_veh_light_btn.text = "LTS*" if l_on else "LTS"
		_update_crosshair(delta)
		if _flash_btn and "_flashlight" in _player and _player._flashlight != null:
			_flash_btn.modulate = Color(1.0, 0.94, 0.62, 1.0) if _player._flashlight.visible else Color(0.85, 0.9, 0.98, 0.85)
	_refresh_stats()
	_refresh_quest()

	# Low-HP pulsing edge border
	if GameState.hp < 32.0:
		var sev: float = clampf((32.0 - GameState.hp) / 32.0, 0.0, 1.0)
		var pulse: float = 0.55 + 0.45 * sin(float(Time.get_ticks_msec()) * 0.0085)
		_vignette.low_hp_alpha = sev * 0.36 * pulse
	else:
		_vignette.low_hp_alpha = 0.0

	if _notif_timer > 0.0:
		_notif_timer -= delta
		if _notif_timer <= 0.0:
			_notif_lbl.text = ""
	if _death_timer > 0.0:
		_death_timer -= delta
		if _death_timer <= 0.0:
			_death_banner.visible = false

	# Update fading kill feed popups
	if not _kill_feed_entries.is_empty():
		var expired: bool = false
		for entry in _kill_feed_entries:
			entry["ttl"] = float(entry["ttl"]) - delta
			var lbl: Label = entry["label"]
			if is_instance_valid(lbl):
				lbl.modulate.a = clampf(float(entry["ttl"]) / 0.8, 0.0, 1.0)
			if float(entry["ttl"]) <= 0.0:
				expired = true
		if expired:
			var kept: Array[Dictionary] = []
			for entry in _kill_feed_entries:
				if float(entry["ttl"]) <= 0.0:
					var dead_lbl: Label = entry["label"]
					if is_instance_valid(dead_lbl):
						dead_lbl.queue_free()
				else:
					kept.append(entry)
			_kill_feed_entries = kept


func _update_crosshair(delta: float) -> void:
	var spread_rad: float = 0.025
	if _player.has_method("get_crosshair_spread"):
		spread_rad = float(_player.call("get_crosshair_spread"))
	elif "current_spread" in _player:
		spread_rad = float(_player.get("current_spread"))
	else:
		var stats: Dictionary = GameState.get_weapon_stats(GameState.current_weapon)
		spread_rad = float(stats.get("spread", 0.025))
		var hspd: float = Vector2(_player.velocity.x, _player.velocity.z).length()
		spread_rad += hspd * 0.004
		if _player.is_firing:
			spread_rad += 0.028
		if _player.is_ads:
			spread_rad *= 0.44
	var target_gap: float = clampf(4.0 + spread_rad * 220.0, 4.0, 34.0)
	_smoothed_gap = lerpf(_smoothed_gap, target_gap, minf(1.0, delta * 18.0))
	_crosshair.gap = _smoothed_gap
	_crosshair.is_ads = _player.is_ads

	if "is_reloading" in _player and bool(_player.get("is_reloading")) and _player.has_method("get_reload_progress"):
		_crosshair.reload_progress = float(_player.call("get_reload_progress"))
	else:
		_crosshair.reload_progress = -1.0


func _input(event: InputEvent) -> void:
	if _bag_panel.visible or _menu_panel.visible or _victory_panel.visible:
		return
	var vw: float = get_viewport().get_visible_rect().size.x
	if event is InputEventScreenTouch:
		if event.pressed and _look_touch_idx == -1 and event.position.x > vw * 0.42:
			_look_touch_idx = event.index
			_last_look_pos = event.position
		elif not event.pressed and event.index == _look_touch_idx:
			_look_touch_idx = -1
	elif event is InputEventScreenDrag and event.index == _look_touch_idx:
		var delta_px: Vector2 = event.position - _last_look_pos
		_last_look_pos = event.position
		if _player:
			_player.add_look_delta(delta_px)


func _make_modal_style(border_col: Color = Color(0.36, 0.72, 0.92, 0.72)) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.05, 0.08, 0.13, 0.93)
	st.border_color = border_col
	st.border_width_left = 2
	st.border_width_right = 2
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.corner_radius_top_left = 10
	st.corner_radius_top_right = 10
	st.corner_radius_bottom_left = 10
	st.corner_radius_bottom_right = 10
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	return st


func _make_card_style(bg_col: Color = Color(0.04, 0.07, 0.12, 0.54), radius: int = 8) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = Color(0.6, 0.74, 0.9, 0.28)
	st.border_width_left = 1
	st.border_width_right = 1
	st.border_width_top = 1
	st.border_width_bottom = 1
	st.corner_radius_top_left = radius
	st.corner_radius_top_right = radius
	st.corner_radius_bottom_left = radius
	st.corner_radius_bottom_right = radius
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	return st


func _make_bar(col: Color, max_v: float = 100.0, sz: Vector2 = Vector2(142, 9)) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = max_v
	bar.value = max_v
	bar.show_percentage = false
	bar.custom_minimum_size = sz
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.06, 0.08, 0.13, 0.82)
	bg.corner_radius_top_left = 3
	bg.corner_radius_top_right = 3
	bg.corner_radius_bottom_left = 3
	bg.corner_radius_bottom_right = 3
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.corner_radius_top_left = 3
	fill.corner_radius_top_right = 3
	fill.corner_radius_bottom_left = 3
	fill.corner_radius_bottom_right = 3
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _make_stat_row(tag: String, tag_col: Color, bar_col: Color, max_v: float, bar_h: float = 9.0) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	var lbl := Label.new()
	lbl.text = tag
	lbl.custom_minimum_size = Vector2(22, 0)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", tag_col)
	row.add_child(lbl)
	var bar := _make_bar(bar_col, max_v, Vector2(140, bar_h))
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	return {"row": row, "bar": bar}


func _make_round_btn(text: String, sz: Vector2, bg_col: Color = Color(0.06, 0.09, 0.15, 0.56), border_col: Color = Color(0.84, 0.9, 0.98, 0.5)) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = sz
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = border_col
	st.border_width_left = 2
	st.border_width_right = 2
	st.border_width_top = 2
	st.border_width_bottom = 2
	var r: int = int(minf(sz.x, sz.y) * 0.5)
	st.corner_radius_top_left = r
	st.corner_radius_top_right = r
	st.corner_radius_bottom_left = r
	st.corner_radius_bottom_right = r
	btn.add_theme_stylebox_override("normal", st)
	var hover := st.duplicate() as StyleBoxFlat
	hover.bg_color = bg_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)
	var pressed := st.duplicate() as StyleBoxFlat
	pressed.bg_color = bg_col.lightened(0.32)
	pressed.border_color = Color(0.45, 0.95, 1.0, 0.95)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_font_size_override("font_size", 12)
	btn.focus_mode = Control.FOCUS_NONE
	return btn


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Full-screen red damage vignette + directional arc (behind buttons & modals)
	_vignette = DamageVignette.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_vignette)

	# --- TOP-LEFT: Stylized Survival Panel, Clock, Stats Chip & Objective ---
	var tl_panel := PanelContainer.new()
	tl_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.04, 0.07, 0.12, 0.58), 8))
	tl_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(tl_panel, 0.0, 0.0, _safe_pad.x, _safe_pad.y, 240, 140)
	root.add_child(tl_panel)

	var tl := VBoxContainer.new()
	tl.add_theme_constant_override("separation", 3)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_panel.add_child(tl)

	var hp_d := _make_stat_row("HP", Color(1.0, 0.45, 0.42), Color(0.92, 0.22, 0.22), 100.0, 10.0)
	_hp_bar = hp_d["bar"]
	_hp_val_lbl = Label.new()
	_hp_val_lbl.text = "100"
	_hp_val_lbl.custom_minimum_size = Vector2(28, 0)
	_hp_val_lbl.add_theme_font_size_override("font_size", 10)
	_hp_val_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.85))
	(hp_d["row"] as HBoxContainer).add_child(_hp_val_lbl)
	tl.add_child(hp_d["row"])

	var st_d := _make_stat_row("ST", Color(0.45, 0.96, 0.5), Color(0.28, 0.86, 0.36), 100.0, 7.0)
	_stam_bar = st_d["bar"]
	tl.add_child(st_d["row"])

	var fd_d := _make_stat_row("FD", Color(1.0, 0.82, 0.35), Color(0.96, 0.72, 0.22), 100.0, 6.0)
	_hunger_bar = fd_d["bar"]
	tl.add_child(fd_d["row"])

	var wt_d := _make_stat_row("H2", Color(0.42, 0.85, 1.0), Color(0.22, 0.72, 0.96), 100.0, 6.0)
	_thirst_bar = wt_d["bar"]
	tl.add_child(wt_d["row"])

	var ns_d := _make_stat_row("NS", Color(0.94, 0.52, 0.98), Color(0.9, 0.38, 0.95), 80.0, 5.0)
	_noise_bar = ns_d["bar"]
	tl.add_child(ns_d["row"])

	_clock_lbl = Label.new()
	_clock_lbl.text = "DEAD GRID | DAY 01 | 16:30"
	_clock_lbl.add_theme_font_size_override("font_size", 11)
	_clock_lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.58))
	tl.add_child(_clock_lbl)

	_stats_chip_lbl = Label.new()
	_stats_chip_lbl.text = "K:0  HS:0  SCRAP:15"
	_stats_chip_lbl.add_theme_font_size_override("font_size", 11)
	_stats_chip_lbl.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
	tl.add_child(_stats_chip_lbl)

	# Separate compact objective strip below top-left card
	_quest_lbl = Label.new()
	_quest_lbl.add_theme_font_size_override("font_size", 12)
	_quest_lbl.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	_quest_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_quest_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_quest_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_set_anchored(_quest_lbl, 0.0, 0.0, _safe_pad.x + 2.0, _safe_pad.y + 146.0, 340, 24)
	root.add_child(_quest_lbl)

	# --- TOP-RIGHT: Rotating Road-Grid Radar + Bag/Menu Buttons + Kill Feed ---
	_radar = RadarView.new()
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(_radar, 1.0, 0.0, -(_safe_pad.z + 144.0), _safe_pad.y, 144, 144)
	root.add_child(_radar)

	var tr_btns := HBoxContainer.new()
	tr_btns.add_theme_constant_override("separation", 8)
	_set_anchored(tr_btns, 1.0, 0.0, -(_safe_pad.z + 140.0), _safe_pad.y + 150.0, 140, 34)
	root.add_child(tr_btns)

	var bag_btn := _make_round_btn("BAG", Vector2(64, 34), Color(0.08, 0.14, 0.22, 0.68))
	bag_btn.pressed.connect(open_workbench)
	tr_btns.add_child(bag_btn)
	var menu_btn := _make_round_btn("MENU", Vector2(64, 34), Color(0.08, 0.12, 0.2, 0.68))
	menu_btn.pressed.connect(func() -> void:
		_refresh_menu_state()
		_menu_panel.visible = not _menu_panel.visible
	)
	tr_btns.add_child(menu_btn)

	_kill_feed_box = VBoxContainer.new()
	_kill_feed_box.add_theme_constant_override("separation", 3)
	_kill_feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kill_feed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_set_anchored(_kill_feed_box, 1.0, 0.0, -(_safe_pad.z + 204.0), _safe_pad.y + 192.0, 200, 100)
	root.add_child(_kill_feed_box)

	# --- CENTER: Dynamic Crosshair/Hitmarker, Toast & Respawn Banner ---
	_crosshair = CrosshairView.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(_crosshair, 0.5, 0.5, -48.0, -48.0, 96, 96)
	root.add_child(_crosshair)

	_notif_lbl = Label.new()
	_notif_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notif_lbl.add_theme_font_size_override("font_size", 15)
	_notif_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	_notif_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_notif_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_set_anchored(_notif_lbl, 0.5, 0.0, -260.0, _safe_pad.y + 62.0, 520, 32)
	root.add_child(_notif_lbl)

	_death_banner = Label.new()
	_death_banner.text = "RESPAWNED AT SAFEHOUSE — RECOVER YOUR BACKPACK!"
	_death_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_banner.add_theme_font_size_override("font_size", 19)
	_death_banner.add_theme_color_override("font_color", Color(1.0, 0.35, 0.72))
	_death_banner.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	_death_banner.visible = false
	_set_anchored(_death_banner, 0.5, 0.5, -280.0, -108.0, 560, 44)
	root.add_child(_death_banner)

	# --- ON-FOOT CONTROLS ---
	_on_foot_group = Control.new()
	_on_foot_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_on_foot_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_on_foot_group)

	_joystick = JoystickView.new()
	_set_anchored(_joystick, 0.0, 1.0, _safe_pad.x + 8.0, -(_safe_pad.w + 174.0), 164, 164)
	_on_foot_group.add_child(_joystick)

	# Bottom-center Weapon / Ammo / Quick-Slot Strip
	var wpanel := PanelContainer.new()
	wpanel.add_theme_stylebox_override("panel", _make_card_style(Color(0.04, 0.07, 0.12, 0.62), 10))
	_set_anchored(wpanel, 0.5, 1.0, -118.0, -(_safe_pad.w + 80.0), 236, 76)
	_on_foot_group.add_child(wpanel)

	var wbox := VBoxContainer.new()
	wbox.alignment = BoxContainer.ALIGNMENT_CENTER
	wbox.add_theme_constant_override("separation", 3)
	wpanel.add_child(wbox)

	var wbtn := _make_round_btn("WEAPON", Vector2(210, 30), Color(0.09, 0.14, 0.22, 0.8), Color(0.42, 0.82, 1.0, 0.6))
	wbtn.pressed.connect(func() -> void: GameState.cycle_weapon(1))
	wbox.add_child(wbtn)

	_ammo_lbl = Label.new()
	_ammo_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ammo_lbl.add_theme_font_size_override("font_size", 15)
	_ammo_lbl.set_meta("wbtn", wbtn)
	wbox.add_child(_ammo_lbl)

	_weapon_slots_box = HBoxContainer.new()
	_weapon_slots_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_weapon_slots_box.add_theme_constant_override("separation", 5)
	wbox.add_child(_weapon_slots_box)

	# Bottom-right Action Cluster (safe-area inset, zero overlap)
	var br := Control.new()
	br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(br, 1.0, 1.0, -(_safe_pad.z + 278.0), -(_safe_pad.w + 250.0), 278, 250)
	_on_foot_group.add_child(br)

	var fire_btn := _make_round_btn("FIRE", Vector2(94, 94), Color(0.86, 0.2, 0.18, 0.72), Color(1.0, 0.68, 0.62, 0.82))
	fire_btn.position = Vector2(146, 92)
	fire_btn.add_theme_font_size_override("font_size", 15)
	fire_btn.button_down.connect(func() -> void: if _player: _player.is_firing = true)
	fire_btn.button_up.connect(func() -> void: if _player: _player.is_firing = false)
	br.add_child(fire_btn)

	var melee_btn := _make_round_btn("BAT", Vector2(58, 58), Color(0.14, 0.16, 0.22, 0.62))
	melee_btn.position = Vector2(74, 128)
	melee_btn.pressed.connect(func() -> void: if _player: _player.perform_melee())
	br.add_child(melee_btn)

	var rld_btn := _make_round_btn("RLD", Vector2(54, 54), Color(0.12, 0.18, 0.24, 0.64))
	rld_btn.position = Vector2(98, 188)
	rld_btn.pressed.connect(func() -> void: if _player: _player.start_reload())
	br.add_child(rld_btn)

	var throw_btn := _make_round_btn("GRN", Vector2(54, 54), Color(0.76, 0.36, 0.12, 0.68), Color(1.0, 0.72, 0.42, 0.75))
	throw_btn.position = Vector2(166, 190)
	throw_btn.pressed.connect(func() -> void: if _player: _player.throw_current())
	br.add_child(throw_btn)
	_throw_lbl = Label.new()
	_throw_lbl.position = Vector2(164, 174)
	_throw_lbl.add_theme_font_size_override("font_size", 10)
	_throw_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.65))
	br.add_child(_throw_lbl)

	var th_cycle := _make_round_btn("<>", Vector2(38, 30), Color(0.12, 0.14, 0.2, 0.66))
	th_cycle.position = Vector2(226, 202)
	th_cycle.pressed.connect(func() -> void: GameState.cycle_throwable())
	br.add_child(th_cycle)

	_ads_btn = _make_round_btn("ADS", Vector2(58, 58), Color(0.1, 0.2, 0.3, 0.62), Color(0.45, 0.88, 1.0, 0.68))
	_ads_btn.position = Vector2(204, 24)
	_ads_btn.toggle_mode = true
	_ads_btn.toggled.connect(func(on: bool) -> void:
		if _player:
			_player.is_ads = on
		_ads_btn.modulate = Color(0.55, 1.0, 0.95, 1.0) if on else Color.WHITE
	)
	br.add_child(_ads_btn)

	_flash_btn = _make_round_btn("LITE", Vector2(52, 52), Color(0.16, 0.16, 0.2, 0.62))
	_flash_btn.position = Vector2(142, 24)
	_flash_btn.pressed.connect(func() -> void: if _player: _player.toggle_flashlight())
	br.add_child(_flash_btn)

	var cam_btn := _make_round_btn("CAM", Vector2(54, 54), Color(0.16, 0.38, 0.62, 0.68))
	cam_btn.position = Vector2(78, 52)
	cam_btn.pressed.connect(func() -> void: if _player: _player.cycle_camera_mode())
	br.add_child(cam_btn)

	_cam_lbl = Label.new()
	_cam_lbl.position = Vector2(72, 34)
	_cam_lbl.custom_minimum_size = Vector2(66, 16)
	_cam_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cam_lbl.add_theme_font_size_override("font_size", 10)
	_cam_lbl.add_theme_color_override("font_color", Color(0.72, 0.92, 1.0))
	br.add_child(_cam_lbl)

	var spr_btn := _make_round_btn("RUN", Vector2(50, 50), Color(0.1, 0.16, 0.22, 0.58))
	spr_btn.position = Vector2(12, 138)
	spr_btn.toggle_mode = true
	spr_btn.toggled.connect(func(on: bool) -> void:
		if _player:
			_player.is_sprinting = on
		spr_btn.modulate = Color(0.5, 1.0, 0.62, 1.0) if on else Color.WHITE
	)
	br.add_child(spr_btn)

	var crch_btn := _make_round_btn("LOW", Vector2(50, 50), Color(0.1, 0.16, 0.22, 0.58))
	crch_btn.position = Vector2(12, 76)
	crch_btn.toggle_mode = true
	crch_btn.toggled.connect(func(on: bool) -> void:
		GameState.is_crouching = on
		crch_btn.modulate = Color(1.0, 0.85, 0.42, 1.0) if on else Color.WHITE
	)
	br.add_child(crch_btn)

	# Context Interact Button (Drive Pickup / Workbench)
	_interact_btn = _make_round_btn("USE", Vector2(170, 42), Color(0.12, 0.62, 0.48, 0.84), Color(0.55, 1.0, 0.84, 0.9))
	_interact_btn.visible = false
	_interact_btn.pressed.connect(func() -> void: if _player: _player.trigger_interact())
	_set_anchored(_interact_btn, 0.5, 1.0, -85.0, -(_safe_pad.w + 132.0), 170, 42)
	root.add_child(_interact_btn)

	# --- VEHICLE HUD ---
	_vehicle_group = Control.new()
	_vehicle_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vehicle_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vehicle_group.visible = false
	root.add_child(_vehicle_group)

	var left_v := HBoxContainer.new()
	left_v.add_theme_constant_override("separation", 18)
	_set_anchored(left_v, 0.0, 1.0, _safe_pad.x + 12.0, -(_safe_pad.w + 96.0), 184, 80)
	_vehicle_group.add_child(left_v)

	var steer_l := _make_round_btn("<", Vector2(80, 80), Color(0.08, 0.14, 0.22, 0.64))
	steer_l.button_down.connect(func() -> void: _veh_steer = -1.0)
	steer_l.button_up.connect(func() -> void: if _veh_steer < 0.0: _veh_steer = 0.0)
	left_v.add_child(steer_l)
	var steer_r := _make_round_btn(">", Vector2(80, 80), Color(0.08, 0.14, 0.22, 0.64))
	steer_r.button_down.connect(func() -> void: _veh_steer = 1.0)
	steer_r.button_up.connect(func() -> void: if _veh_steer > 0.0: _veh_steer = 0.0)
	left_v.add_child(steer_r)

	var right_v := HBoxContainer.new()
	right_v.add_theme_constant_override("separation", 14)
	_set_anchored(right_v, 1.0, 1.0, -(_safe_pad.z + 206.0), -(_safe_pad.w + 108.0), 192, 96)
	_vehicle_group.add_child(right_v)
	var brk := _make_round_btn("REV", Vector2(74, 74), Color(0.75, 0.24, 0.2, 0.72))
	brk.button_down.connect(func() -> void: _veh_throttle = -1.0)
	brk.button_up.connect(func() -> void: if _veh_throttle < 0.0: _veh_throttle = 0.0)
	right_v.add_child(brk)
	var gas := _make_round_btn("GAS", Vector2(94, 94), Color(0.2, 0.76, 0.34, 0.78))
	gas.button_down.connect(func() -> void: _veh_throttle = 1.0)
	gas.button_up.connect(func() -> void: if _veh_throttle > 0.0: _veh_throttle = 0.0)
	right_v.add_child(gas)

	var v_dash := PanelContainer.new()
	v_dash.add_theme_stylebox_override("panel", _make_card_style(Color(0.04, 0.07, 0.12, 0.72), 10))
	_set_anchored(v_dash, 0.5, 1.0, -238.0, -(_safe_pad.w + 54.0), 476, 48)
	_vehicle_group.add_child(v_dash)

	var v_top := HBoxContainer.new()
	v_top.alignment = BoxContainer.ALIGNMENT_CENTER
	v_top.add_theme_constant_override("separation", 8)
	v_dash.add_child(v_top)
	_veh_speed_lbl = Label.new()
	_veh_speed_lbl.text = "0 KM/H"
	_veh_speed_lbl.custom_minimum_size = Vector2(76, 0)
	_veh_speed_lbl.add_theme_font_size_override("font_size", 14)
	_veh_speed_lbl.add_theme_color_override("font_color", Color(0.48, 0.96, 1.0))
	v_top.add_child(_veh_speed_lbl)
	_veh_fuel_bar = _make_bar(Color(0.95, 0.62, 0.2), 100.0, Vector2(88, 12))
	_veh_fuel_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v_top.add_child(_veh_fuel_bar)

	_veh_light_btn = _make_round_btn("LTS*", Vector2(54, 32), Color(0.2, 0.2, 0.1, 0.72))
	_veh_light_btn.pressed.connect(func() -> void:
		if _active_vehicle:
			if _active_vehicle.has_method("toggle_headlights"):
				_active_vehicle.call("toggle_headlights")
			else:
				_active_vehicle.headlights_on = not _active_vehicle.headlights_on
			AudioSynth.play("pickup", -12.0)
	)
	v_top.add_child(_veh_light_btn)

	var horn_btn := _make_round_btn("HORN", Vector2(56, 32), Color(0.24, 0.2, 0.12, 0.72))
	horn_btn.pressed.connect(func() -> void:
		if _active_vehicle and _active_vehicle.has_method("honk_horn"):
			_active_vehicle.call("honk_horn")
		else:
			AudioSynth.play("horn", -2.0)
			GameState.noise_level = maxf(GameState.noise_level, 65.0)
	)
	v_top.add_child(horn_btn)

	var refuel_btn := _make_round_btn("FUEL", Vector2(54, 32))
	refuel_btn.pressed.connect(func() -> void: if _active_vehicle: _active_vehicle.refuel())
	v_top.add_child(refuel_btn)

	var exit_btn := _make_round_btn("EXIT", Vector2(54, 32), Color(0.8, 0.26, 0.22, 0.85))
	exit_btn.pressed.connect(func() -> void: if _player: _player.exit_vehicle())
	v_top.add_child(exit_btn)

	# --- MODALS ---
	_build_bag_modal(root)
	_build_menu_modal(root)
	_build_victory_modal(root)


func _build_bag_modal(root: Control) -> void:
	_bag_panel = PanelContainer.new()
	_bag_panel.add_theme_stylebox_override("panel", _make_modal_style(Color(0.36, 0.78, 0.96, 0.78)))
	_bag_panel.visible = false
	_set_anchored(_bag_panel, 0.5, 0.5, -360.0, -230.0, 720, 460)
	root.add_child(_bag_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_bag_panel.add_child(vb)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	vb.add_child(hdr)
	var title := Label.new()
	title.text = "WORKBENCH & BACKPACK"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	hdr.add_child(title)
	_bag_scrap_lbl = Label.new()
	_bag_scrap_lbl.text = "SCRAP: 15"
	_bag_scrap_lbl.add_theme_font_size_override("font_size", 15)
	_bag_scrap_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
	hdr.add_child(_bag_scrap_lbl)

	# Main 2-column body
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(body)

	# LEFT COLUMN: Weapon quick-select + stat comparison + ammo/throwables
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 8)
	body.add_child(left_col)

	var w_hdr := Label.new()
	w_hdr.text = "ARSENAL (QUICK SELECT)"
	w_hdr.add_theme_font_size_override("font_size", 12)
	w_hdr.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	left_col.add_child(w_hdr)

	var wgrid := GridContainer.new()
	wgrid.columns = 2
	wgrid.add_theme_constant_override("h_separation", 6)
	wgrid.add_theme_constant_override("v_separation", 6)
	left_col.add_child(wgrid)

	_bag_weapon_btns.clear()
	for wid in GameState.weapon_order:
		var wb := Button.new()
		wb.custom_minimum_size = Vector2(148, 30)
		wb.focus_mode = Control.FOCUS_NONE
		wb.add_theme_font_size_override("font_size", 12)
		var wid_cap: String = wid
		wb.pressed.connect(func() -> void: GameState.select_weapon(wid_cap))
		wgrid.add_child(wb)
		_bag_weapon_btns[wid] = wb

	var stat_card := PanelContainer.new()
	stat_card.add_theme_stylebox_override("panel", _make_card_style(Color(0.03, 0.05, 0.09, 0.72), 6))
	left_col.add_child(stat_card)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 4)
	stat_card.add_child(svb)

	_bag_weapon_title = Label.new()
	_bag_weapon_title.text = "M4 Rifle"
	_bag_weapon_title.add_theme_font_size_override("font_size", 14)
	_bag_weapon_title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62))
	svb.add_child(_bag_weapon_title)

	for spec in [
		["dmg", "DMG", Color(0.95, 0.34, 0.28)],
		["rof", "ROF", Color(1.0, 0.74, 0.22)],
		["rng", "RNG", Color(0.38, 0.85, 1.0)],
		["mag", "MAG", Color(0.45, 0.94, 0.56)],
		["acc", "ACC", Color(0.76, 0.58, 1.0)],
		["stl", "STL", Color(0.55, 0.96, 0.88)]
	]:
		var skey: String = spec[0]
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 6)
		var slbl := Label.new()
		slbl.text = str(spec[1])
		slbl.custom_minimum_size = Vector2(32, 0)
		slbl.add_theme_font_size_override("font_size", 11)
		slbl.add_theme_color_override("font_color", Color(0.75, 0.84, 0.94))
		srow.add_child(slbl)
		var sbar := _make_bar(spec[2], 100.0, Vector2(150, 9))
		sbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		srow.add_child(sbar)
		var sval := Label.new()
		sval.custom_minimum_size = Vector2(68, 0)
		sval.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		sval.add_theme_font_size_override("font_size", 10)
		srow.add_child(sval)
		svb.add_child(srow)
		_bag_stat_bars[skey] = sbar
		_bag_stat_vals[skey] = sval

	_bag_throw_lbl = Label.new()
	_bag_throw_lbl.add_theme_font_size_override("font_size", 11)
	_bag_throw_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.48))
	left_col.add_child(_bag_throw_lbl)

	_bag_ammo_lbl = Label.new()
	_bag_ammo_lbl.add_theme_font_size_override("font_size", 11)
	_bag_ammo_lbl.add_theme_color_override("font_color", Color(0.78, 0.88, 0.96))
	left_col.add_child(_bag_ammo_lbl)

	# RIGHT COLUMN: Supplies & Attachments
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	body.add_child(right_col)

	var sup_hdr := Label.new()
	sup_hdr.text = "CONSUMABLES & FIELD SUPPLIES"
	sup_hdr.add_theme_font_size_override("font_size", 12)
	sup_hdr.add_theme_color_override("font_color", Color(0.48, 0.96, 0.62))
	right_col.add_child(sup_hdr)

	var cons_grid := GridContainer.new()
	cons_grid.columns = 2
	cons_grid.add_theme_constant_override("h_separation", 8)
	cons_grid.add_theme_constant_override("v_separation", 6)
	right_col.add_child(cons_grid)

	var mk := Button.new()
	mk.custom_minimum_size = Vector2(148, 34)
	mk.focus_mode = Control.FOCUS_NONE
	mk.pressed.connect(func() -> void: GameState.use_medkit())
	cons_grid.add_child(mk)
	_bag_cons_btns["med"] = mk

	var fd := Button.new()
	fd.custom_minimum_size = Vector2(148, 34)
	fd.focus_mode = Control.FOCUS_NONE
	fd.pressed.connect(func() -> void: GameState.use_food())
	cons_grid.add_child(fd)
	_bag_cons_btns["food"] = fd

	var wt := Button.new()
	wt.custom_minimum_size = Vector2(148, 34)
	wt.focus_mode = Control.FOCUS_NONE
	wt.pressed.connect(func() -> void: GameState.use_water())
	cons_grid.add_child(wt)
	_bag_cons_btns["water"] = wt

	var fl := Button.new()
	fl.custom_minimum_size = Vector2(148, 34)
	fl.focus_mode = Control.FOCUS_NONE
	fl.disabled = true
	cons_grid.add_child(fl)
	_bag_cons_btns["fuel"] = fl

	var up_hdr := Label.new()
	up_hdr.text = "WEAPON ATTACHMENTS"
	up_hdr.add_theme_font_size_override("font_size", 12)
	up_hdr.add_theme_color_override("font_color", Color(1.0, 0.84, 0.35))
	right_col.add_child(up_hdr)

	var att_desc := {
		"silencer": "-62% noise  -6% dmg",
		"extended_mag": "+45% magazine size",
		"red_dot": "-35% spread  -28% recoil",
		"heavy_barrel": "+28% dmg  +18% range"
	}
	var att_grid := GridContainer.new()
	att_grid.columns = 2
	att_grid.add_theme_constant_override("h_separation", 8)
	att_grid.add_theme_constant_override("v_separation", 8)
	right_col.add_child(att_grid)

	_bag_att_btns.clear()
	for att in ["silencer", "extended_mag", "red_dot", "heavy_barrel"]:
		var b := Button.new()
		b.custom_minimum_size = Vector2(150, 56)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 11)
		b.set_meta("desc", str(att_desc.get(att, "")))
		var att_cap: String = att
		b.pressed.connect(func() -> void: GameState.buy_attachment(att_cap))
		att_grid.add_child(b)
		_bag_att_btns[att] = b

	_bag_info_lbl = Label.new()
	_bag_info_lbl.name = "BagInfo"
	_bag_info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag_info_lbl.add_theme_font_size_override("font_size", 11)
	_bag_info_lbl.add_theme_color_override("font_color", Color(0.75, 0.84, 0.94))
	vb.add_child(_bag_info_lbl)

	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(0, 34)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: _bag_panel.visible = false)
	vb.add_child(close)


func _build_menu_modal(root: Control) -> void:
	_menu_panel = PanelContainer.new()
	_menu_panel.add_theme_stylebox_override("panel", _make_modal_style(Color(0.55, 0.72, 0.95, 0.72)))
	_menu_panel.visible = false
	_set_anchored(_menu_panel, 0.5, 0.5, -225.0, -195.0, 450, 390)
	root.add_child(_menu_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 9)
	_menu_panel.add_child(vb)

	var title := Label.new()
	title.text = "DEAD GRID — SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.52))
	vb.add_child(title)

	var gfx_lbl := Label.new()
	gfx_lbl.text = "GRAPHICS QUALITY"
	gfx_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gfx_lbl.add_theme_font_size_override("font_size", 11)
	gfx_lbl.add_theme_color_override("font_color", Color(0.68, 0.84, 0.98))
	vb.add_child(gfx_lbl)

	var gbox := HBoxContainer.new()
	gbox.alignment = BoxContainer.ALIGNMENT_CENTER
	gbox.add_theme_constant_override("separation", 8)
	vb.add_child(gbox)
	_gfx_btns.clear()
	for p in ["low", "medium", "high"]:
		var pb := Button.new()
		pb.text = p.to_upper()
		pb.custom_minimum_size = Vector2(106, 32)
		pb.focus_mode = Control.FOCUS_NONE
		var p_cap: String = p
		pb.pressed.connect(func() -> void:
			GameState.set_graphics_preset(p_cap)
			GameState.push_notification("GRAPHICS: %s" % p_cap.to_upper(), Color(0.5, 0.95, 1.0))
			_refresh_menu_state()
		)
		gbox.add_child(pb)
		_gfx_btns[p] = pb

	_audio_btn = Button.new()
	_audio_btn.text = "AUDIO: ON"
	_audio_btn.custom_minimum_size = Vector2(0, 34)
	_audio_btn.focus_mode = Control.FOCUS_NONE
	_audio_btn.pressed.connect(func() -> void:
		GameState.audio_enabled = not GameState.audio_enabled
		if not GameState.audio_enabled:
			AudioSynth.set_rain_intensity(0.0)
			AudioSynth.set_engine_active(false)
			AudioSynth.set_low_hp_heartbeat(1.0)
		GameState.save_game()
		_refresh_menu_state()
	)
	vb.add_child(_audio_btn)

	_sens_lbl = Label.new()
	_sens_lbl.text = "LOOK SENSITIVITY: %.4f" % GameState.look_sensitivity
	_sens_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sens_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(_sens_lbl)

	var sl := HSlider.new()
	sl.min_value = 0.002
	sl.max_value = 0.01
	sl.step = 0.0005
	sl.value = GameState.look_sensitivity
	sl.value_changed.connect(func(v: float) -> void:
		GameState.look_sensitivity = v
		_sens_lbl.text = "LOOK SENSITIVITY: %.4f" % v
	)
	vb.add_child(sl)

	var hint := Label.new()
	hint.text = "Desktop: WASD Move | Q Weapon | R Reload | V Bat | G Throw | F Light | C Cam | E Use"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.65, 0.74, 0.86))
	vb.add_child(hint)

	var save_btn := Button.new()
	save_btn.text = "SAVE GAME"
	save_btn.custom_minimum_size = Vector2(0, 32)
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.pressed.connect(func() -> void:
		GameState.save_game()
		GameState.push_notification("GAME SAVED", Color(0.4, 1.0, 0.55))
	)
	vb.add_child(save_btn)

	var reset_btn := Button.new()
	reset_btn.text = "NEW GAME (RESET SAVE)"
	reset_btn.custom_minimum_size = Vector2(0, 32)
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.pressed.connect(func() -> void:
		GameState.reset_new_game()
		get_tree().reload_current_scene()
	)
	vb.add_child(reset_btn)

	var close := Button.new()
	close.text = "RESUME"
	close.custom_minimum_size = Vector2(0, 36)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: _menu_panel.visible = false)
	vb.add_child(close)


func _build_victory_modal(root: Control) -> void:
	_victory_panel = PanelContainer.new()
	_victory_panel.add_theme_stylebox_override("panel", _make_modal_style(Color(0.35, 1.0, 0.58, 0.88)))
	_victory_panel.visible = false
	_set_anchored(_victory_panel, 0.5, 0.5, -230.0, -145.0, 460, 290)
	root.add_child(_victory_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_victory_panel.add_child(vb)

	var t := Label.new()
	t.text = "EXTRACTION BEACON ACTIVE!"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 22)
	t.add_theme_color_override("font_color", Color(0.35, 1.0, 0.55))
	vb.add_child(t)

	var sub := Label.new()
	sub.text = "You survived Dead Grid and reached the Helipad."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)

	_victory_stats_lbl = Label.new()
	_victory_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_stats_lbl.add_theme_color_override("font_color", Color(0.95, 0.88, 0.58))
	vb.add_child(_victory_stats_lbl)

	var cont := Button.new()
	cont.text = "CONTINUE FREE ROAM"
	cont.custom_minimum_size = Vector2(0, 36)
	cont.focus_mode = Control.FOCUS_NONE
	cont.pressed.connect(func() -> void: _victory_panel.visible = false)
	vb.add_child(cont)

	var restart := Button.new()
	restart.text = "NEW GAME"
	restart.custom_minimum_size = Vector2(0, 36)
	restart.focus_mode = Control.FOCUS_NONE
	restart.pressed.connect(func() -> void:
		GameState.reset_new_game()
		get_tree().reload_current_scene()
	)
	vb.add_child(restart)


func open_workbench() -> void:
	_refresh_inventory()
	_bag_panel.visible = not _bag_panel.visible


func show_death_banner() -> void:
	_death_banner.visible = true
	_death_timer = 4.2


func _refresh_stats() -> void:
	# Fallback damage flash if HP dropped without damage_taken signal
	if GameState.hp < _prev_hp - 0.5:
		var drop: float = _prev_hp - GameState.hp
		_vignette.trigger_damage(clampf(drop / 26.0, 0.3, 0.9))
	_prev_hp = GameState.hp

	# Fallback kill feed push if kills increased without kill_feed_event signal
	if GameState.kills < _prev_kills:
		_prev_kills = GameState.kills
	elif GameState.kills > _prev_kills and not GameState.has_signal("kill_feed_event"):
		_push_kill_feed("ZOMBIE ELIMINATED", false, false)
		_prev_kills = GameState.kills
	else:
		_prev_kills = GameState.kills

	_hp_bar.value = GameState.hp
	_hp_val_lbl.text = "%d" % int(round(GameState.hp))
	_hp_val_lbl.add_theme_color_override("font_color", Color(1.0, 0.28, 0.28) if GameState.hp < 32.0 else Color(1.0, 0.88, 0.88))
	_stam_bar.value = GameState.stamina
	_hunger_bar.value = GameState.hunger
	_thirst_bar.value = GameState.thirst
	_noise_bar.value = GameState.noise_level
	_stats_chip_lbl.text = "K:%d  HS:%d  SCRAP:%d" % [GameState.kills, GameState.headshots, GameState.scrap_parts]


func _refresh_clock() -> void:
	var night_tag: String = " NIGHT" if GameState.is_night() else ""
	_clock_lbl.text = "DEAD GRID | %s%s" % [GameState.get_formatted_clock(), night_tag]
	_clock_lbl.add_theme_color_override("font_color", Color(0.65, 0.82, 1.0) if GameState.is_night() else Color(1.0, 0.9, 0.58))


func _refresh_quest() -> void:
	if _mission_mgr == null or _player == null:
		return
	var q: Dictionary = _mission_mgr.get_current_quest()
	var dist_str: String = ""
	if q.has("target") and str(q.get("id", "done")) != "done":
		var target: Vector3 = q["target"]
		dist_str = " (%dm)" % int(_player.global_position.distance_to(target))
	_quest_lbl.text = "OBJ: %s%s" % [str(q.get("objective", "")), dist_str]


func _refresh_inventory() -> void:
	var wid: String = GameState.current_weapon
	var stats: Dictionary = GameState.get_weapon_stats(wid)
	var base_stats: Dictionary = GameState.WEAPON_DEFS.get(wid, GameState.WEAPON_DEFS["pistol"])
	var ammo_type: String = str(stats["ammo_type"])
	var cur_mag: int = int(GameState.mag_ammo.get(wid, 0))
	var max_mag: int = int(stats["mag_size"])
	var res_ammo: int = int(GameState.reserve_ammo.get(ammo_type, 0))

	var wbtn := _ammo_lbl.get_meta("wbtn") as Button
	if wbtn:
		wbtn.text = str(stats["name"]).to_upper()
	_ammo_lbl.text = "%d / %d  [%s]" % [cur_mag, res_ammo, ammo_type.to_upper()]
	if cur_mag <= 0:
		_ammo_lbl.add_theme_color_override("font_color", Color(1.0, 0.3, 0.28))
	elif float(cur_mag) <= float(max_mag) * 0.28:
		_ammo_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.28))
	else:
		_ammo_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))

	# Bottom quick-slot indicator chips
	if _weapon_slots_box:
		for ch in _weapon_slots_box.get_children():
			ch.queue_free()
		for w_id in GameState.weapon_order:
			if not bool(GameState.unlocked_weapons.get(w_id, false)):
				continue
			var pip := ColorRect.new()
			var is_cur: bool = (w_id == wid)
			pip.custom_minimum_size = Vector2(20 if is_cur else 10, 4)
			pip.color = Color(0.38, 0.95, 1.0, 0.98) if is_cur else Color(0.55, 0.66, 0.78, 0.42)
			_weapon_slots_box.add_child(pip)

	_throw_lbl.text = "%s x%d" % [GameState.current_throwable.substr(0, 3).to_upper(), int(GameState.throwables.get(GameState.current_throwable, 0))]

	# Refresh Workbench modal widgets
	if _bag_scrap_lbl:
		_bag_scrap_lbl.text = "SCRAP: %d" % GameState.scrap_parts
	for w_id in _bag_weapon_btns.keys():
		var wb: Button = _bag_weapon_btns[w_id]
		var unlocked: bool = bool(GameState.unlocked_weapons.get(w_id, false))
		var wdef: Dictionary = GameState.WEAPON_DEFS.get(w_id, {})
		var wname: String = str(wdef.get("name", w_id))
		wb.disabled = not unlocked
		if not unlocked:
			wb.text = "%s [LOCKED]" % wname
			wb.modulate = Color(0.6, 0.62, 0.68, 0.7)
		elif w_id == wid:
			wb.text = "> %s <" % wname
			wb.modulate = Color(0.52, 0.98, 1.0, 1.0)
		else:
			wb.text = wname
			wb.modulate = Color(0.92, 0.95, 1.0, 0.95)

	if _bag_weapon_title:
		_bag_weapon_title.text = "%s  (%s)" % [str(stats["name"]).to_upper(), ammo_type.to_upper()]
	_update_stat_compare("dmg", float(stats["damage"]) * float(stats["pellets"]), float(base_stats["damage"]) * float(base_stats["pellets"]), 120.0, "%d")
	_update_stat_compare("rof", 1.0 / maxf(0.05, float(stats["fire_rate"])), 1.0 / maxf(0.05, float(base_stats["fire_rate"])), 12.0, "%.1f/s")
	_update_stat_compare("rng", float(stats["range"]), float(base_stats["range"]), 130.0, "%dm")
	_update_stat_compare("mag", float(stats["mag_size"]), float(base_stats["mag_size"]), 45.0, "%d")
	var acc_cur: float = clampf((1.0 - float(stats["spread"]) / 0.14) * 100.0, 8.0, 100.0)
	var acc_base: float = clampf((1.0 - float(base_stats["spread"]) / 0.14) * 100.0, 8.0, 100.0)
	_update_stat_compare("acc", acc_cur, acc_base, 100.0, "%d%%")
	var stl_cur: float = clampf((1.0 - float(stats["noise"]) / 60.0) * 100.0, 5.0, 100.0)
	var stl_base: float = clampf((1.0 - float(base_stats["noise"]) / 60.0) * 100.0, 5.0, 100.0)
	_update_stat_compare("stl", stl_cur, stl_base, 100.0, "%d%%")

	if _bag_throw_lbl:
		_bag_throw_lbl.text = "THROWABLES:  GRN x%d  |  MOL x%d  |  FLR x%d" % [
			int(GameState.throwables.get("grenade", 0)),
			int(GameState.throwables.get("molotov", 0)),
			int(GameState.throwables.get("flare", 0))
		]
	if _bag_ammo_lbl:
		var ammo_parts: Array[String] = []
		for ak in GameState.reserve_ammo.keys():
			ammo_parts.append("%s:%d" % [str(ak).to_upper(), int(GameState.reserve_ammo[ak])])
		_bag_ammo_lbl.text = "RESERVE AMMO:  " + "   ".join(ammo_parts)

	if _bag_cons_btns.has("med"):
		(_bag_cons_btns["med"] as Button).text = "Medkit (+48 HP)  x%d" % GameState.medkits
		(_bag_cons_btns["med"] as Button).disabled = (GameState.medkits <= 0 or GameState.hp >= GameState.max_hp)
	if _bag_cons_btns.has("food"):
		(_bag_cons_btns["food"] as Button).text = "Food (+42 FD)  x%d" % GameState.food_cans
		(_bag_cons_btns["food"] as Button).disabled = (GameState.food_cans <= 0 or GameState.hunger >= 99.0)
	if _bag_cons_btns.has("water"):
		(_bag_cons_btns["water"] as Button).text = "Water (+48 H2)  x%d" % GameState.water_bottles
		(_bag_cons_btns["water"] as Button).disabled = (GameState.water_bottles <= 0 or GameState.thirst >= 99.0)
	if _bag_cons_btns.has("fuel"):
		(_bag_cons_btns["fuel"] as Button).text = "Fuel Cans: %d" % GameState.fuel_cans

	for att in _bag_att_btns.keys():
		var ab: Button = _bag_att_btns[att]
		var installed: bool = bool(GameState.attachments.get(att, false))
		var cost: int = int(GameState.UPGRADE_COSTS.get(att, 0))
		var desc: String = str(ab.get_meta("desc", ""))
		var title_s: String = str(att).replace("_", " ").to_upper()
		if installed:
			ab.text = "%s\n[INSTALLED]\n%s" % [title_s, desc]
			ab.disabled = true
			ab.modulate = Color(0.45, 1.0, 0.62, 1.0)
		else:
			ab.text = "%s\n%d SCRAP\n%s" % [title_s, cost, desc]
			ab.disabled = false
			ab.modulate = Color(1.0, 0.96, 0.85, 1.0) if GameState.scrap_parts >= cost else Color(0.85, 0.62, 0.58, 0.82)

	if _bag_info_lbl:
		_bag_info_lbl.text = "Day %02d   |   Kills: %d   |   Headshots: %d   |   Scrap: %d" % [
			GameState.day, GameState.kills, GameState.headshots, GameState.scrap_parts
		]


func _update_stat_compare(key: String, cur_v: float, base_v: float, max_v: float, fmt: String) -> void:
	if not _bag_stat_bars.has(key):
		return
	var bar: ProgressBar = _bag_stat_bars[key]
	var lbl: Label = _bag_stat_vals[key]
	bar.value = clampf((cur_v / max_v) * 100.0, 4.0, 100.0)
	var txt: String = fmt % cur_v
	if cur_v > base_v + 0.5:
		txt += " +"
		lbl.add_theme_color_override("font_color", Color(0.42, 1.0, 0.58))
	elif cur_v < base_v - 0.5:
		txt += " -"
		lbl.add_theme_color_override("font_color", Color(1.0, 0.62, 0.38))
	else:
		lbl.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
	lbl.text = txt


func _refresh_menu_state() -> void:
	for p in _gfx_btns.keys():
		var pb: Button = _gfx_btns[p]
		var is_active: bool = (GameState.graphics_preset == p)
		pb.text = ("[%s]" % p.to_upper()) if is_active else p.to_upper()
		pb.modulate = Color(0.45, 0.98, 1.0, 1.0) if is_active else Color(0.88, 0.92, 0.96, 0.85)
	if _audio_btn:
		_audio_btn.text = "AUDIO: ON" if GameState.audio_enabled else "AUDIO: OFF"
		_audio_btn.modulate = Color(0.55, 1.0, 0.68, 1.0) if GameState.audio_enabled else Color(1.0, 0.55, 0.5, 0.95)
	if _sens_lbl:
		_sens_lbl.text = "LOOK SENSITIVITY: %.4f" % GameState.look_sensitivity


func _push_kill_feed(label: String, is_headshot: bool, is_special: bool) -> void:
	if _kill_feed_box == null:
		return
	var lbl := Label.new()
	lbl.text = label
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.add_theme_font_size_override("font_size", 12)
	if is_special:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.34, 0.3))
	elif is_headshot:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.24))
	else:
		lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	_kill_feed_box.add_child(lbl)
	_kill_feed_entries.append({"label": lbl, "ttl": 2.8})
	while _kill_feed_entries.size() > 4:
		var old: Dictionary = _kill_feed_entries.pop_front()
		var old_lbl: Label = old["label"]
		if is_instance_valid(old_lbl):
			old_lbl.queue_free()


func _on_hit_confirmed(is_headshot: bool, is_kill: bool) -> void:
	_crosshair.trigger_hit(is_headshot, is_kill)


func _on_damage_taken(amount: float, source_pos: Vector3) -> void:
	var rel_ang: float = NAN
	if _player != null and source_pos != Vector3.ZERO:
		var dx: float = source_pos.x - _player.global_position.x
		var dz: float = source_pos.z - _player.global_position.z
		if dx * dx + dz * dz > 0.04:
			var yaw: float = _player.rotation.y
			var ca: float = cos(yaw)
			var sa: float = sin(yaw)
			var rx: float = dx * ca - dz * sa
			var ry: float = dx * sa + dz * ca
			rel_ang = atan2(ry, rx)
	_vignette.trigger_damage(clampf(amount / 24.0, 0.32, 0.95), rel_ang)


func _on_kill_feed_event(label: String, is_headshot: bool, is_special: bool) -> void:
	_push_kill_feed(label, is_headshot, is_special)


func _on_game_won() -> void:
	if _victory_stats_lbl:
		_victory_stats_lbl.text = "DAYS: %d   |   KILLS: %d   |   HEADSHOTS: %d" % [GameState.day, GameState.kills, GameState.headshots]
	_victory_panel.visible = true


func _show_notification(text: String, color: Color) -> void:
	_notif_lbl.text = text
	_notif_lbl.add_theme_color_override("font_color", color)
	_notif_timer = 2.8


func _on_interact_context(text: String) -> void:
	_interact_btn.visible = (text != "" and _active_vehicle == null)
	if text != "":
		_interact_btn.text = text


func _on_vehicle_mode(in_vehicle: bool, vehicle: VehicleController) -> void:
	_active_vehicle = vehicle if in_vehicle else null
	_on_foot_group.visible = not in_vehicle
	_vehicle_group.visible = in_vehicle
	_crosshair.visible = not in_vehicle and (_player != null and _player.camera_mode != PlayerController.CameraMode.ISOMETRIC)
	_veh_steer = 0.0
	_veh_throttle = 0.0
	if _player:
		_player.is_firing = false


func _on_camera_mode(mode_name: String) -> void:
	var short_name: String = mode_name.split(" ")[0]
	match short_name:
		"THIRD": _cam_lbl.text = "3RD"
		"FIRST": _cam_lbl.text = "1ST"
		"ISOMETRIC": _cam_lbl.text = "ISO"
		_: _cam_lbl.text = short_name
	_crosshair.visible = (_active_vehicle == null and short_name != "ISOMETRIC")
