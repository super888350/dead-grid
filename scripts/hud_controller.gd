class_name HUDController
extends CanvasLayer
## Style 4 Modern Anime Cel-Shaded Open-World HUD (Genshin Impact x Persona 5 x Highschool of the Dead).
## Features slanted plum-charcoal plates with cream/sakura-coral accents, live 3D sunset Title Screen,
## floating world-to-screen damage/crit popups, comic speedlines, COMBO xN badge, DASH button,
## zero-overlap top-center stack (RadioSubtitleCard -> Objective Compass -> Toast),
## rotating road-grid radar, dynamic crosshair/hitmarker, red damage vignette,
## 2-column Workbench, full Pause/Settings menu, and Death/Victory summaries.

signal game_started
signal title_state_changed(in_title: bool)

const ANIME_BG := Color(0.09, 0.06, 0.14, 0.68)
const ANIME_MODAL_BG := Color(0.08, 0.05, 0.13, 0.94)
const ANIME_CORAL := Color(1.0, 0.36, 0.48, 0.95)
const ANIME_SAKURA := Color(1.0, 0.68, 0.80, 0.90)
const ANIME_GOLD := Color(1.0, 0.84, 0.40, 0.96)
const ANIME_CREAM := Color(1.0, 0.96, 0.92, 0.94)
const ANIME_CYAN := Color(0.40, 0.92, 1.0, 0.94)
const ANIME_MINT := Color(0.30, 0.94, 0.58, 0.95)


static func _set_anchored(ctrl: Control, ax: float, ay: float, ox: float, oy: float, w: float, h: float) -> void:
	ctrl.anchor_left = ax
	ctrl.anchor_right = ax
	ctrl.anchor_top = ay
	ctrl.anchor_bottom = ay
	ctrl.offset_left = ox
	ctrl.offset_right = ox + w
	ctrl.offset_top = oy
	ctrl.offset_bottom = oy + h


class SlantedPlate:
	extends Control
	var skew_px: float = 10.0
	var fill_col: Color = Color(0.09, 0.06, 0.14, 0.68)
	var border_col: Color = Color(1.0, 0.94, 0.88, 0.36)
	var accent_col: Color = Color(1.0, 0.36, 0.48, 0.95)
	var accent_width: float = 4.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var sk: float = clampf(skew_px, 0.0, w * 0.25)
		var shadow_pts := PackedVector2Array([
			Vector2(sk + 3.0, 3.0), Vector2(w + 2.0, 3.0),
			Vector2(w - sk + 2.0, h + 3.0), Vector2(3.0, h + 3.0)
		])
		draw_colored_polygon(shadow_pts, Color(0.02, 0.01, 0.04, 0.42))
		var pts := PackedVector2Array([
			Vector2(sk, 0.0), Vector2(w, 0.0),
			Vector2(w - sk, h), Vector2(0.0, h)
		])
		draw_colored_polygon(pts, fill_col)
		if accent_width > 0.5:
			var a_pts := PackedVector2Array([
				Vector2(sk, 0.0), Vector2(sk + accent_width, 0.0),
				Vector2(accent_width, h), Vector2(0.0, h)
			])
			draw_colored_polygon(a_pts, accent_col)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), border_col, 1.3, true)


class SpeedlinesOverlay:
	extends Control
	var intensity: float = 0.0
	var _phase: float = 0.0

	func burst(amount: float = 1.0) -> void:
		intensity = maxf(intensity, clampf(amount, 0.15, 1.0))
		_phase += 0.37
		queue_redraw()

	func _process(delta: float) -> void:
		if intensity > 0.005:
			intensity = maxf(0.0, intensity - delta * 2.8)
			_phase += delta * 18.0
			queue_redraw()

	func _draw() -> void:
		if intensity <= 0.01:
			return
		var c: Vector2 = size * 0.5
		var outer_r: float = size.length() * 0.56
		var inner_base: float = minf(size.x, size.y) * 0.42
		var count: int = 30
		for i in range(count):
			var fi: float = float(i)
			var ang: float = (fi / float(count)) * TAU + sin(_phase + fi * 1.7) * 0.045
			var jitter: float = 0.72 + 0.28 * absf(sin(_phase * 1.3 + fi * 2.3))
			var dir := Vector2(cos(ang), sin(ang))
			var perp := Vector2(-dir.y, dir.x)
			var r_in: float = lerpf(outer_r * 0.88, inner_base * jitter, intensity)
			var half_w: float = (3.0 + (i % 3) * 2.2) * (0.65 + 0.5 * intensity)
			var tip: Vector2 = c + dir * r_in
			var b1: Vector2 = c + dir * outer_r + perp * half_w
			var b2: Vector2 = c + dir * outer_r - perp * half_w
			var col: Color
			if i % 4 == 0:
				col = Color(1.0, 0.62, 0.76, intensity * 0.46)
			else:
				col = Color(1.0, 0.96, 0.92, intensity * 0.38)
			draw_colored_polygon(PackedVector2Array([tip, b1, b2]), col)


class DamagePopupLayer:
	extends Control
	var camera: Camera3D = null
	var _popups: Array[Dictionary] = []

	func spawn_popup(world_pos: Vector3, amount: int, is_headshot: bool, is_kill: bool) -> void:
		var txt: String
		var col: Color
		var base_sz: int
		if is_kill and is_headshot:
			txt = "CRIT %d! KO" % amount
			col = Color(1.0, 0.34, 0.42)
			base_sz = 20
		elif is_kill:
			txt = "%d KO!" % amount
			col = Color(1.0, 0.42, 0.36)
			base_sz = 18
		elif is_headshot:
			txt = "CRIT %d!" % amount
			col = Color(1.0, 0.84, 0.28)
			base_sz = 18
		else:
			txt = "%d" % amount
			col = Color(1.0, 0.97, 0.94)
			base_sz = 14
		_popups.append({
			"world_pos": world_pos + Vector3(randf_range(-0.22, 0.22), 0.15, randf_range(-0.22, 0.22)),
			"text": txt,
			"color": col,
			"size": base_sz,
			"age": 0.0,
			"max_age": 0.92 if (is_kill or is_headshot) else 0.70,
			"drift_x": randf_range(-26.0, 26.0),
			"is_big": is_kill or is_headshot
		})
		while _popups.size() > 16:
			_popups.pop_front()
		queue_redraw()

	func _process(delta: float) -> void:
		if _popups.is_empty():
			return
		var kept: Array[Dictionary] = []
		for p in _popups:
			p["age"] = float(p["age"]) + delta
			if float(p["age"]) < float(p["max_age"]):
				kept.append(p)
		_popups = kept
		queue_redraw()

	func _draw() -> void:
		if camera == null or _popups.is_empty():
			return
		var font: Font = ThemeDB.fallback_font
		if font == null:
			return
		for p in _popups:
			var wp: Vector3 = p["world_pos"]
			if camera.is_position_behind(wp):
				continue
			var age: float = float(p["age"])
			var max_age: float = float(p["max_age"])
			var t: float = clampf(age / max_age, 0.0, 1.0)
			var screen_pt: Vector2 = camera.unproject_position(wp)
			screen_pt.y -= (1.0 - pow(1.0 - t, 2.4)) * (56.0 if bool(p["is_big"]) else 38.0)
			screen_pt.x += float(p["drift_x"]) * t
			var pop: float = 1.0 + maxf(0.0, 1.0 - age * 8.5) * 0.42
			var fsz: int = maxi(12, int(round(float(p["size"]) * pop)))
			var alpha: float = clampf(1.0 - maxf(0.0, t - 0.52) / 0.48, 0.0, 1.0)
			var col: Color = p["color"]
			col.a = alpha
			var sh := Color(0.10, 0.04, 0.14, alpha * 0.92)
			var txt: String = str(p["text"])
			var pos := screen_pt + Vector2(-90.0, 0.0)
			draw_string(font, pos + Vector2(2.0, 2.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 180.0, fsz, sh)
			draw_string(font, pos + Vector2(-1.0, -1.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 180.0, fsz, sh)
			draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_CENTER, 180.0, fsz, col)


class RadarView:
	extends Control
	var player: Node3D
	var world_mgr: WorldManager
	var mission_mgr: MissionManager

	const RADAR_RANGE_M := 88.0
	const LANDMARK_BADGES := {
		"gas_station": {"code": "G", "col": Color(1.0, 0.80, 0.30)},
		"hospital": {"code": "H", "col": Color(1.0, 0.38, 0.48)},
		"police": {"code": "P", "col": Color(0.40, 0.80, 1.0)},
		"overpass": {"code": "O", "col": Color(1.0, 0.60, 0.26)},
		"radio_tower": {"code": "R", "col": Color(0.92, 0.52, 1.0)},
		"extraction": {"code": "E", "col": Color(0.36, 1.0, 0.62)}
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

		# Deep plum-indigo anime radar frame
		draw_circle(c, r + 2.5, Color(0.05, 0.03, 0.09, 0.72))
		draw_circle(c, r, Color(0.10, 0.07, 0.16, 0.70))

		if player != null:
			var scale_m: float = r / RADAR_RANGE_M
			var yaw: float = player.rotation.y
			var chunk_sz: float = WorldManager.CHUNK_SIZE
			var road_w_px: float = maxf(3.0, WorldManager.ROAD_WIDTH * scale_m)
			var road_col := Color(0.42, 0.36, 0.52, 0.40)
			var lane_col := Color(1.0, 0.90, 0.86, 0.18)

			var base_cx: int = int(floor((player.global_position.x + chunk_sz * 0.5) / chunk_sz))
			var base_cz: int = int(floor((player.global_position.z + chunk_sz * 0.5) / chunk_sz))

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

			draw_arc(c, r * 0.5, 0.0, TAU, 36, Color(1.0, 0.72, 0.84, 0.22), 1.0)
			var fov_pts := PackedVector2Array([c])
			for s in range(9):
				var ang: float = -PI * 0.5 + lerpf(-0.55, 0.55, float(s) / 8.0)
				fov_pts.append(c + Vector2(cos(ang), sin(ang)) * (r * 0.42))
			draw_colored_polygon(fov_pts, Color(1.0, 0.72, 0.82, 0.12))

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
					draw_rect(Rect2(lp - Vector2(6, 6), Vector2(12, 12)), Color(0.08, 0.05, 0.12, 0.92))
					draw_rect(Rect2(lp - Vector2(6, 6), Vector2(12, 12)), lcol, false, 1.4)
					if font:
						draw_string(font, lp + Vector2(-3.5, 3.5), str(info["code"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 9, lcol)

			for fl in get_tree().get_nodes_in_group("flares"):
				if fl is Node3D:
					var floc: Vector2 = _world_to_local(fl.global_position, yaw, scale_m)
					if floc.length() <= r - 5.0:
						var fp: Vector2 = c + floc
						var fr: float = 3.5 + sin(now_s * 10.0) * 1.2
						draw_circle(fp, fr + 2.5, Color(1.0, 0.56, 0.24, 0.34))
						draw_circle(fp, fr, Color(1.0, 0.72, 0.24, 0.96))

			for v in get_tree().get_nodes_in_group("vehicles"):
				if v is Node3D:
					var vloc: Vector2 = _world_to_local(v.global_position, yaw, scale_m)
					if vloc.length() > r - 6.0:
						vloc = vloc.normalized() * (r - 6.0)
					var vp: Vector2 = c + vloc
					draw_rect(Rect2(vp - Vector2(4, 4), Vector2(8, 8)), Color(0.08, 0.05, 0.12, 0.9))
					draw_rect(Rect2(vp - Vector2(3, 3), Vector2(6, 6)), Color(0.42, 0.94, 1.0, 0.95))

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
							draw_circle(zp, br + 2.4, Color(0.88, 0.14, 0.42, 0.36))
							draw_circle(zp, br, Color(1.0, 0.20, 0.36, 0.98))
							draw_arc(zp, br, 0.0, TAU, 16, Color(1.0, 0.86, 0.42, 0.9), 1.0)
						"riot":
							draw_circle(zp, 3.6, Color(1.0, 0.28, 0.40, 0.95))
							draw_arc(zp, 4.4, 0.0, TAU, 12, Color(0.58, 0.84, 1.0, 0.92), 1.2)
						"runner":
							draw_circle(zp, 2.8, Color(1.0, 0.50, 0.24, 0.96))
						"crawler":
							draw_circle(zp, 2.2, Color(0.84, 0.28, 0.56, 0.90))
						_:
							draw_circle(zp, 2.4, Color(1.0, 0.34, 0.44, 0.88))

			if GameState.has_dropped_bag:
				var bloc: Vector2 = _world_to_local(GameState.dropped_bag_pos, yaw, scale_m)
				if bloc.length() > r - 7.0:
					bloc = bloc.normalized() * (r - 7.0)
				var bp: Vector2 = c + bloc
				var bs: float = 4.5 + sin(now_s * 6.5) * 1.0
				draw_colored_polygon(PackedVector2Array([
					bp + Vector2(0, -bs), bp + Vector2(bs, 0),
					bp + Vector2(0, bs), bp + Vector2(-bs, 0)
				]), Color(1.0, 0.46, 0.88, 0.96))

			if mission_mgr:
				var q: Dictionary = mission_mgr.get_current_quest()
				if q.has("target") and str(q.get("id", "done")) != "done":
					var tloc: Vector2 = _world_to_local(q["target"], yaw, scale_m)
					var pulse: float = 0.7 + 0.3 * sin(now_s * 8.0)
					if tloc.length() <= r - 8.0:
						var qp: Vector2 = c + tloc
						draw_circle(qp, 6.8 * pulse + 2.0, Color(1.0, 0.84, 0.36, 0.32))
						draw_colored_polygon(PackedVector2Array([
							qp + Vector2(0, -5.5), qp + Vector2(5.5, 0),
							qp + Vector2(0, 5.5), qp + Vector2(-5.5, 0)
						]), Color(1.0, 0.90, 0.34, 0.98))
					else:
						var dir: Vector2 = tloc.normalized()
						var perp := Vector2(-dir.y, dir.x)
						var tip: Vector2 = c + dir * (r + 1.0 + 2.5 * pulse)
						var b1: Vector2 = c + dir * (r - 9.0) + perp * 6.5
						var b2: Vector2 = c + dir * (r - 9.0) - perp * 6.5
						draw_colored_polygon(PackedVector2Array([tip, b1, b2]), Color(1.0, 0.86, 0.34, 0.96))
						draw_polyline(PackedVector2Array([tip, b1, b2, tip]), Color(0.14, 0.06, 0.12, 0.85), 1.4, true)

			var north_dir := Vector2(sin(yaw), -cos(yaw))
			var np: Vector2 = c + north_dir * (r - 1.0)
			draw_circle(np, 8.5, Color(0.12, 0.06, 0.14, 0.94))
			draw_arc(np, 8.5, 0.0, TAU, 16, Color(1.0, 0.38, 0.50, 0.95), 1.3)
			if font:
				draw_string(font, np + Vector2(-4.0, 4.0), "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(1.0, 0.62, 0.72))

		draw_arc(c, r, 0.0, TAU, 56, Color(1.0, 0.90, 0.86, 0.66), 2.0)
		draw_arc(c, r + 2.0, 0.0, TAU, 56, Color(1.0, 0.42, 0.58, 0.35), 1.2)
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -6.5), c + Vector2(-4.8, 5.0), c + Vector2(0, 2.5), c + Vector2(4.8, 5.0)
		]), Color(1.0, 0.94, 0.88))


class CrosshairView:
	extends Control
	var gap: float = 8.0
	var reload_progress: float = -1.0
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
		var fg := Color(1.0, 0.96, 0.92, 0.95) if not is_ads else Color(1.0, 0.48, 0.62, 0.98)
		var bg := Color(0.08, 0.04, 0.12, 0.72)

		draw_circle(c, 2.5, bg)
		draw_circle(c, 1.5, fg)
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var p0: Vector2 = c + dir * g
			var p1: Vector2 = c + dir * (g + tick_len)
			draw_line(p0, p1, bg, 4.0)
			draw_line(p0, p1, fg, 2.0)

		if reload_progress >= 0.0 and reload_progress <= 1.0:
			draw_arc(c, 18.0, -PI * 0.5, -PI * 0.5 + TAU, 32, Color(0.09, 0.05, 0.14, 0.58), 3.0)
			draw_arc(c, 18.0, -PI * 0.5, -PI * 0.5 + TAU * reload_progress, 32, Color(1.0, 0.84, 0.36, 0.96), 2.8)

		if _hit_timer > 0.0:
			var t: float = _hit_timer / _hit_duration
			var pop: float = 1.0 + (1.0 - t) * (0.48 if _hit_kill else 0.24)
			var hcol: Color
			if _hit_kill:
				hcol = Color(1.0, 0.22, 0.36, clampf(t * 1.4, 0.0, 1.0))
			elif _hit_headshot:
				hcol = Color(1.0, 0.78, 0.26, clampf(t * 1.4, 0.0, 1.0))
			else:
				hcol = Color(1.0, 0.96, 0.92, clampf(t * 1.5, 0.0, 1.0))
			var inner: float = (6.0 if not _hit_kill else 7.0) * pop
			var outer: float = (13.0 if not _hit_kill else 19.0) * pop
			var lw: float = 3.2 if (_hit_kill or _hit_headshot) else 2.2
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var dn: Vector2 = d.normalized()
				draw_line(c + dn * inner, c + dn * outer, Color(0.10, 0.03, 0.08, hcol.a * 0.78), lw + 2.0)
				draw_line(c + dn * inner, c + dn * outer, hcol, lw)
			if _hit_kill:
				draw_arc(c, 10.0 + (1.0 - t) * 15.0, 0.0, TAU, 24, Color(1.0, 0.34, 0.52, hcol.a * 0.62), 1.8)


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
		var a: float = clampf(hit_flash * 0.56 + low_hp_alpha, 0.0, 0.78)
		if a > 0.005:
			var w: float = size.x
			var h: float = size.y
			var bands: int = 4
			for i in range(bands):
				var frac: float = float(bands - i) / float(bands)
				var bw: float = 22.0 + float(i) * 28.0
				var col := Color(0.95, 0.14, 0.30, a * frac * 0.34)
				draw_rect(Rect2(0, 0, w, bw), col)
				draw_rect(Rect2(0, h - bw, w, bw), col)
				draw_rect(Rect2(0, bw, bw, maxf(0.0, h - bw * 2.0)), col)
				draw_rect(Rect2(w - bw, bw, bw, maxf(0.0, h - bw * 2.0)), col)

		if dir_timer > 0.0:
			var c: Vector2 = size * 0.5
			var da: float = clampf(dir_timer / 0.72, 0.0, 1.0)
			var arc_r: float = minf(size.x, size.y) * 0.21
			draw_arc(c, arc_r, dir_angle - 0.38, dir_angle + 0.38, 16, Color(1.0, 0.22, 0.36, da * 0.92), 6.5)
			draw_arc(c, arc_r + 3.0, dir_angle - 0.32, dir_angle + 0.32, 16, Color(1.0, 0.74, 0.80, da * 0.62), 2.0)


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
		draw_circle(c, outer_r, Color(0.09, 0.06, 0.14, 0.44 if active else 0.32))
		draw_arc(c, outer_r, 0.0, TAU, 40, Color(1.0, 0.46, 0.60, 0.85) if active else Color(1.0, 0.94, 0.88, 0.42), 2.0)
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + dir * (outer_r - 9.0), c + dir * (outer_r - 2.0), Color(1.0, 0.82, 0.86, 0.36), 2.0)
		draw_circle(k, 25.0, Color(1.0, 0.94, 0.90, 0.58 if active else 0.36))
		draw_arc(k, 25.0, 0.0, TAU, 24, Color(1.0, 0.46, 0.60, 0.90) if active else Color(1.0, 0.96, 0.92, 0.62), 1.8)


var _player: PlayerController
var _world_mgr: WorldManager
var _mission_mgr: MissionManager

# Top-level UI containers
var _gameplay_root: Control
var _title_overlay: Control
var _title_continue_btn: Button
var _title_new_btn: Button

# Action FX overlays
var _speedlines: SpeedlinesOverlay
var _damage_popups: DamagePopupLayer
var _combo_plate: SlantedPlate
var _combo_lbl: Label
var _combo_bar: ProgressBar
var _combo_pop_t: float = 0.0

# Gameplay widgets
var _hp_bar: ProgressBar
var _hp_fill: StyleBoxFlat
var _hp_val_lbl: Label
var _stam_bar: ProgressBar
var _hunger_bar: ProgressBar
var _thirst_bar: ProgressBar
var _noise_bar: ProgressBar
var _clock_lbl: Label
var _quest_lbl: Label
var _stats_chip_lbl: Label
var _fps_chip: PanelContainer
var _fps_lbl: Label
var _compass_panel: SlantedPlate
var _compass_lbl: Label
var _onboard_panel: SlantedPlate
var _onboard_timer: float = 0.0
var _onboard_done: bool = false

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
var _dash_btn: Button
var _on_foot_group: Control
var _vehicle_group: Control
var _veh_speed_lbl: Label
var _veh_fuel_bar: ProgressBar
var _veh_light_btn: Button

# Workbench modal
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

# Pause / Settings modal
var _menu_panel: PanelContainer
var _gfx_btns: Dictionary = {}
var _audio_btn: Button
var _aim_assist_btn: Button
var _fps_toggle_btn: Button
var _vol_sliders: Dictionary = {}
var _vol_val_lbls: Dictionary = {}
var _sens_lbl: Label
var _reset_confirm_btn: Button
var _reset_confirm_timer: float = 0.0
var _local_show_fps: bool = false
var _local_aim_assist: bool = true

# Victory & Death overlays
var _victory_panel: PanelContainer
var _victory_stats_lbl: Label
var _death_panel: PanelContainer
var _death_stats_lbl: Label
var _death_timer: float = 0.0

# State
var _in_title: bool = true
var _look_touch_idx: int = -1
var _last_look_pos: Vector2 = Vector2.ZERO
var _veh_steer: float = 0.0
var _veh_throttle: float = 0.0
var _active_vehicle: VehicleController = null
var _smoothed_gap: float = 8.0
var _prev_hp: float = 100.0
var _prev_kills: int = 0
var _safe_pad := Vector4(18.0, 14.0, 18.0, 14.0)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("hud")
	_compute_safe_padding()
	_prev_hp = GameState.hp
	_prev_kills = GameState.kills
	if "show_fps" in GameState:
		_local_show_fps = bool(GameState.get("show_fps"))
	if "aim_assist_enabled" in GameState:
		_local_aim_assist = bool(GameState.get("aim_assist_enabled"))
	_build_ui()
	_sync_volume_bus_defaults()

	GameState.stats_changed.connect(_refresh_stats)
	GameState.inventory_changed.connect(_refresh_inventory)
	GameState.weapon_changed.connect(func(_w: String) -> void: _refresh_inventory())
	GameState.quest_updated.connect(func(_q: Dictionary) -> void: _refresh_quest())
	GameState.time_changed.connect(func(_d: int, _h: float, _n: bool) -> void: _refresh_clock())
	GameState.notification_pushed.connect(_show_notification)
	GameState.graphics_changed.connect(func(_p: String) -> void: _refresh_menu_state())
	GameState.game_won.connect(_on_game_won)

	if GameState.has_signal("hit_confirmed"):
		GameState.connect("hit_confirmed", Callable(self, "_on_hit_confirmed"))
	if GameState.has_signal("damage_taken"):
		GameState.connect("damage_taken", Callable(self, "_on_damage_taken"))
	if GameState.has_signal("kill_feed_event"):
		GameState.connect("kill_feed_event", Callable(self, "_on_kill_feed_event"))
	if GameState.has_signal("settings_changed"):
		GameState.connect("settings_changed", Callable(self, "_refresh_menu_state"))
	if GameState.has_signal("damage_popup"):
		GameState.connect("damage_popup", Callable(self, "_on_damage_popup"))
	if GameState.has_signal("combo_changed"):
		GameState.connect("combo_changed", Callable(self, "_on_combo_changed"))
	if GameState.has_signal("dash_triggered"):
		GameState.connect("dash_triggered", Callable(self, "_on_dash_triggered"))

	_apply_title_visibility()


func _exit_tree() -> void:
	if get_tree() and get_tree().paused:
		get_tree().paused = false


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
	if _damage_popups:
		_damage_popups.camera = player.camera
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
	_refresh_title_buttons()


func is_in_title() -> bool:
	return _in_title


func is_modal_open() -> bool:
	return (_menu_panel != null and _menu_panel.visible) or (_bag_panel != null and _bag_panel.visible) or (_victory_panel != null and _victory_panel.visible)


func start_game() -> void:
	if not _in_title and not _menu_panel.visible:
		return
	_in_title = false
	_menu_panel.visible = false
	_bag_panel.visible = false
	_victory_panel.visible = false
	if get_tree().paused:
		get_tree().paused = false
	_apply_title_visibility()
	_play_ui_sfx("ui_click")

	if GameState.kills == 0 and GameState.quest_index == 0 and not _onboard_done:
		_onboard_panel.visible = true
		_onboard_panel.modulate.a = 1.0
		_onboard_timer = 18.0
	else:
		_onboard_panel.visible = false

	title_state_changed.emit(false)
	game_started.emit()


func show_title_screen() -> void:
	_in_title = true
	_menu_panel.visible = false
	_bag_panel.visible = false
	_victory_panel.visible = false
	_death_panel.visible = false
	_onboard_panel.visible = false
	_reset_confirm_timer = 0.0
	if get_tree().paused:
		get_tree().paused = false
	if _player:
		_player.is_firing = false
		_player.move_input = Vector2.ZERO
	_veh_steer = 0.0
	_veh_throttle = 0.0
	_refresh_title_buttons()
	_apply_title_visibility()
	title_state_changed.emit(true)


func trigger_speedlines(amount: float = 0.85) -> void:
	if _speedlines:
		_speedlines.burst(amount)


func _apply_title_visibility() -> void:
	if _title_overlay:
		_title_overlay.visible = _in_title
	if _gameplay_root:
		_gameplay_root.visible = not _in_title


func _refresh_title_buttons() -> void:
	var has_save: bool = FileAccess.file_exists(GameState.SAVE_PATH)
	if _title_continue_btn:
		_title_continue_btn.text = "CONTINUE  •  DAY %02d" % GameState.day if has_save else "PLAY"
	if _title_new_btn:
		_title_new_btn.visible = has_save


func _process(delta: float) -> void:
	if _reset_confirm_timer > 0.0:
		_reset_confirm_timer -= delta
		if _reset_confirm_timer <= 0.0 and _reset_confirm_btn:
			_reset_confirm_btn.text = "NEW GAME (RESET SAVE)"
			_reset_confirm_btn.modulate = Color.WHITE

	var fps_on: bool = bool(GameState.get("show_fps")) if "show_fps" in GameState else _local_show_fps
	if _fps_chip:
		_fps_chip.visible = fps_on and not _in_title
		if _fps_chip.visible and _fps_lbl:
			_fps_lbl.text = "FPS: %d" % Engine.get_frames_per_second()

	if _in_title:
		return

	if _player and not get_tree().paused:
		if _damage_popups and _damage_popups.camera != _player.camera:
			_damage_popups.camera = _player.camera
		if _active_vehicle == null:
			_player.move_input = _joystick.output
		else:
			_player.move_input = Vector2(_veh_steer, _veh_throttle)
			_veh_speed_lbl.text = "%d KM/H" % _active_vehicle.get_speed_kmh()
			_veh_fuel_bar.value = _active_vehicle.fuel
			if _veh_light_btn:
				_veh_light_btn.text = "LTS*" if _active_vehicle.headlights_on else "LTS"
		_update_crosshair(delta)
		if _flash_btn and "_flashlight" in _player and _player._flashlight != null:
			_flash_btn.modulate = Color(1.0, 0.90, 0.56, 1.0) if _player._flashlight.visible else Color(0.92, 0.88, 0.96, 0.86)

		# Subtle speedlines when sprinting & firing simultaneously
		if _player.is_sprinting and _player.is_firing and _speedlines:
			_speedlines.intensity = maxf(_speedlines.intensity, 0.24)

		# DASH button cooldown feedback (0.0 = ready .. 1.0 = cooling per #58)
		if _dash_btn:
			var cd_ratio: float = 0.0
			if _player.has_method("get_dash_cooldown_ratio"):
				cd_ratio = clampf(float(_player.call("get_dash_cooldown_ratio")), 0.0, 1.0)
			if cd_ratio <= 0.01:
				_dash_btn.text = "DASH"
				_dash_btn.modulate = Color(1.0, 0.96, 0.94, 1.0)
			else:
				_dash_btn.text = "%d%%" % int(round((1.0 - cd_ratio) * 100.0))
				_dash_btn.modulate = Color(0.75, 0.72, 0.85, 0.78)

		# Hide onboarding hint during modals/interact prompt; fade after first move/aim/fire
		if _onboard_panel:
			if is_modal_open() or (_interact_btn and _interact_btn.visible):
				_onboard_panel.visible = false
			elif _onboard_timer > 0.0:
				_onboard_panel.visible = true
				var moved: bool = _joystick.output.length() > 0.16 or Vector2(_player.velocity.x, _player.velocity.z).length() > 0.6
				if moved or _look_touch_idx != -1 or _player.is_firing:
					_onboard_done = true
					_onboard_timer = minf(_onboard_timer, 0.9)
				_onboard_timer -= delta
				if _onboard_timer <= 0.0:
					_onboard_panel.visible = false
				elif _onboard_timer < 0.9:
					_onboard_panel.modulate.a = clampf(_onboard_timer / 0.9, 0.0, 1.0)

	# Combo pop scale recovery
	if _combo_plate and _combo_pop_t > 0.0:
		_combo_pop_t = maxf(0.0, _combo_pop_t - delta * 5.0)
		var sc: float = 1.0 + _combo_pop_t * 0.18
		_combo_plate.scale = Vector2(sc, sc)

	_refresh_stats()
	_refresh_quest()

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
			_death_panel.visible = false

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
	if _in_title or _bag_panel.visible or _menu_panel.visible or _victory_panel.visible:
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


func _play_ui_sfx(key: String = "ui_click") -> void:
	if not GameState.audio_enabled:
		return
	if "_sfx" in AudioSynth and (AudioSynth.get("_sfx") as Dictionary).has(key):
		AudioSynth.play(key, -6.0)
	else:
		AudioSynth.play("pickup", -14.0)


func _sync_volume_bus_defaults() -> void:
	for pair in [
		["master_vol", "set_master_volume", 0.85],
		["sfx_vol", "set_sfx_volume", 0.9],
		["music_vol", "set_music_volume", 0.55],
		["voice_vol", "set_voice_volume", 1.0]
	]:
		var prop: String = pair[0]
		var meth: String = pair[1]
		var v: float = float(GameState.get(prop)) if prop in GameState else float(pair[2])
		if AudioSynth.has_method(meth):
			AudioSynth.call(meth, v)


func _apply_volume(kind: String, val: float) -> void:
	var cval: float = clampf(val, 0.0, 1.0)
	match kind:
		"master":
			if "master_vol" in GameState:
				GameState.set("master_vol", cval)
			if AudioSynth.has_method("set_master_volume"):
				AudioSynth.call("set_master_volume", cval)
		"sfx":
			if "sfx_vol" in GameState:
				GameState.set("sfx_vol", cval)
			if AudioSynth.has_method("set_sfx_volume"):
				AudioSynth.call("set_sfx_volume", cval)
		"music":
			if "music_vol" in GameState:
				GameState.set("music_vol", cval)
			if AudioSynth.has_method("set_music_volume"):
				AudioSynth.call("set_music_volume", cval)
		"voice":
			if "voice_vol" in GameState:
				GameState.set("voice_vol", cval)
			if AudioSynth.has_method("set_voice_volume"):
				AudioSynth.call("set_voice_volume", cval)
	if _vol_val_lbls.has(kind):
		(_vol_val_lbls[kind] as Label).text = "%d%%" % int(round(cval * 100.0))


func _make_modal_style(border_col: Color = ANIME_CORAL) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = ANIME_MODAL_BG
	st.border_color = border_col
	st.border_width_left = 4
	st.border_width_right = 1
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.corner_radius_top_left = 4
	st.corner_radius_top_right = 10
	st.corner_radius_bottom_left = 10
	st.corner_radius_bottom_right = 4
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	return st


func _make_card_style(bg_col: Color = ANIME_BG, border_col: Color = Color(1.0, 0.92, 0.88, 0.34)) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = border_col
	st.border_width_left = 3
	st.border_width_right = 1
	st.border_width_top = 1
	st.border_width_bottom = 1
	st.corner_radius_top_left = 3
	st.corner_radius_top_right = 8
	st.corner_radius_bottom_left = 8
	st.corner_radius_bottom_right = 3
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	return st


func _make_bar(col: Color, max_v: float = 100.0, sz: Vector2 = Vector2(142, 8)) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = max_v
	bar.value = max_v
	bar.show_percentage = false
	bar.custom_minimum_size = sz
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.03, 0.09, 0.82)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.corner_radius_top_left = 2
	fill.corner_radius_top_right = 2
	fill.corner_radius_bottom_left = 2
	fill.corner_radius_bottom_right = 2
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _make_stat_row(tag: String, tag_col: Color, bar_col: Color, max_v: float, bar_h: float = 7.0) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	var lbl := Label.new()
	lbl.text = tag
	lbl.custom_minimum_size = Vector2(22, 0)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", tag_col)
	row.add_child(lbl)
	var bar := _make_bar(bar_col, max_v, Vector2(144, bar_h))
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	return {"row": row, "bar": bar}


func _make_round_btn(text: String, sz: Vector2, bg_col: Color = Color(0.09, 0.06, 0.14, 0.64), border_col: Color = Color(1.0, 0.94, 0.88, 0.56)) -> Button:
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
	hover.bg_color = bg_col.lightened(0.14)
	hover.border_color = ANIME_SAKURA
	btn.add_theme_stylebox_override("hover", hover)
	var pressed := st.duplicate() as StyleBoxFlat
	pressed.bg_color = bg_col.lightened(0.32)
	pressed.border_color = ANIME_GOLD
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", ANIME_CREAM)
	btn.focus_mode = Control.FOCUS_NONE
	return btn


func _make_slanted_btn(text: String, sz: Vector2, bg_col: Color, accent_col: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = sz
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = accent_col
	st.border_width_left = 5
	st.border_width_right = 1
	st.border_width_top = 1
	st.border_width_bottom = 2
	st.corner_radius_top_left = 2
	st.corner_radius_top_right = 10
	st.corner_radius_bottom_left = 10
	st.corner_radius_bottom_right = 2
	st.skew = Vector2(-0.18, 0.0)
	btn.add_theme_stylebox_override("normal", st)
	var hover := st.duplicate() as StyleBoxFlat
	hover.bg_color = bg_col.lightened(0.16)
	hover.border_color = ANIME_CREAM
	btn.add_theme_stylebox_override("hover", hover)
	var pressed := st.duplicate() as StyleBoxFlat
	pressed.bg_color = bg_col.lightened(0.32)
	pressed.border_color = ANIME_GOLD
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", ANIME_CREAM)
	btn.focus_mode = Control.FOCUS_NONE
	return btn


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- GAMEPLAY HUD ROOT (hidden on Title Screen) ---
	_gameplay_root = Control.new()
	_gameplay_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameplay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_gameplay_root)

	_vignette = DamageVignette.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay_root.add_child(_vignette)

	_speedlines = SpeedlinesOverlay.new()
	_speedlines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_speedlines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay_root.add_child(_speedlines)

	_damage_popups = DamagePopupLayer.new()
	_damage_popups.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_popups.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay_root.add_child(_damage_popups)

	# --- TOP-LEFT: Minimalist Slanted Anime Survival Plate ---
	var tl_plate := SlantedPlate.new()
	tl_plate.skew_px = 11.0
	tl_plate.fill_col = ANIME_BG
	tl_plate.border_col = Color(1.0, 0.94, 0.88, 0.34)
	tl_plate.accent_col = ANIME_CORAL
	tl_plate.accent_width = 4.5
	_set_anchored(tl_plate, 0.0, 0.0, _safe_pad.x, _safe_pad.y, 246, 134)
	_gameplay_root.add_child(tl_plate)

	var tl := VBoxContainer.new()
	tl.add_theme_constant_override("separation", 3)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.position = Vector2(18, 8)
	tl.size = Vector2(216, 120)
	tl_plate.add_child(tl)

	var hp_d := _make_stat_row("HP", ANIME_MINT, ANIME_MINT, 100.0, 9.0)
	_hp_bar = hp_d["bar"]
	_hp_fill = _hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
	_hp_val_lbl = Label.new()
	_hp_val_lbl.text = "100"
	_hp_val_lbl.custom_minimum_size = Vector2(28, 0)
	_hp_val_lbl.add_theme_font_size_override("font_size", 10)
	_hp_val_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	(hp_d["row"] as HBoxContainer).add_child(_hp_val_lbl)
	tl.add_child(hp_d["row"])

	var st_d := _make_stat_row("ST", ANIME_CYAN, ANIME_CYAN, 100.0, 6.0)
	_stam_bar = st_d["bar"]
	tl.add_child(st_d["row"])

	var fd_d := _make_stat_row("FD", ANIME_GOLD, ANIME_GOLD, 100.0, 5.0)
	_hunger_bar = fd_d["bar"]
	tl.add_child(fd_d["row"])

	var wt_d := _make_stat_row("H2", Color(0.52, 0.84, 1.0), Color(0.46, 0.80, 1.0), 100.0, 5.0)
	_thirst_bar = wt_d["bar"]
	tl.add_child(wt_d["row"])

	var ns_d := _make_stat_row("NS", ANIME_SAKURA, Color(1.0, 0.44, 0.78), 80.0, 4.0)
	_noise_bar = ns_d["bar"]
	tl.add_child(ns_d["row"])

	_clock_lbl = Label.new()
	_clock_lbl.text = "DEAD GRID | DAY 01 | 16:48"
	_clock_lbl.add_theme_font_size_override("font_size", 10)
	_clock_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	tl.add_child(_clock_lbl)

	_stats_chip_lbl = Label.new()
	_stats_chip_lbl.text = "K:0  HS:0  SCRAP:15"
	_stats_chip_lbl.add_theme_font_size_override("font_size", 10)
	_stats_chip_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	tl.add_child(_stats_chip_lbl)

	_quest_lbl = Label.new()
	_quest_lbl.add_theme_font_size_override("font_size", 11)
	_quest_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	_quest_lbl.add_theme_color_override("font_outline_color", Color(0.08, 0.03, 0.14, 0.94))
	_quest_lbl.add_theme_constant_override("outline_size", 3)
	_quest_lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.03, 0.12, 0.92))
	_quest_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_quest_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_set_anchored(_quest_lbl, 0.0, 0.0, _safe_pad.x + 4.0, _safe_pad.y + 142.0, 340, 22)
	_gameplay_root.add_child(_quest_lbl)

	_fps_chip = PanelContainer.new()
	_fps_chip.add_theme_stylebox_override("panel", _make_card_style(Color(0.06, 0.04, 0.10, 0.68), ANIME_MINT))
	_fps_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_chip.visible = false
	_set_anchored(_fps_chip, 0.0, 0.0, _safe_pad.x + 2.0, _safe_pad.y + 168.0, 82, 24)
	_gameplay_root.add_child(_fps_chip)
	_fps_lbl = Label.new()
	_fps_lbl.text = "FPS: 60"
	_fps_lbl.add_theme_font_size_override("font_size", 10)
	_fps_lbl.add_theme_color_override("font_color", ANIME_MINT)
	_fps_chip.add_child(_fps_lbl)

	# --- TOP-RIGHT: Radar + Bag/Menu + COMBO xN Badge + Kill Feed ---
	_radar = RadarView.new()
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(_radar, 1.0, 0.0, -(_safe_pad.z + 144.0), _safe_pad.y, 144, 144)
	_gameplay_root.add_child(_radar)

	var tr_btns := HBoxContainer.new()
	tr_btns.add_theme_constant_override("separation", 8)
	_set_anchored(tr_btns, 1.0, 0.0, -(_safe_pad.z + 140.0), _safe_pad.y + 150.0, 140, 34)
	_gameplay_root.add_child(tr_btns)

	var bag_btn := _make_round_btn("BAG", Vector2(64, 32), Color(0.11, 0.07, 0.18, 0.72), ANIME_SAKURA)
	bag_btn.pressed.connect(open_workbench)
	tr_btns.add_child(bag_btn)
	var menu_btn := _make_round_btn("MENU", Vector2(64, 32), Color(0.11, 0.07, 0.18, 0.72), ANIME_CREAM)
	menu_btn.pressed.connect(func() -> void: open_pause_menu())
	tr_btns.add_child(menu_btn)

	# Slanted Anime COMBO xN Action Badge (below BAG/MENU)
	_combo_plate = SlantedPlate.new()
	_combo_plate.skew_px = 9.0
	_combo_plate.fill_col = Color(0.14, 0.05, 0.16, 0.84)
	_combo_plate.border_col = ANIME_GOLD
	_combo_plate.accent_col = ANIME_CORAL
	_combo_plate.accent_width = 5.0
	_combo_plate.visible = false
	_set_anchored(_combo_plate, 1.0, 0.0, -(_safe_pad.z + 152.0), _safe_pad.y + 190.0, 150, 44)
	_combo_plate.pivot_offset = Vector2(75.0, 22.0)
	_gameplay_root.add_child(_combo_plate)

	_combo_lbl = Label.new()
	_combo_lbl.text = "COMBO x2"
	_combo_lbl.position = Vector2(12, 4)
	_combo_lbl.size = Vector2(128, 26)
	_combo_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_lbl.add_theme_font_size_override("font_size", 17)
	_combo_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	_combo_lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.02, 0.10, 0.95))
	_combo_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_combo_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_combo_plate.add_child(_combo_lbl)

	_combo_bar = _make_bar(ANIME_CORAL, 1.0, Vector2(118, 5))
	_combo_bar.position = Vector2(14, 33)
	_combo_bar.size = Vector2(118, 5)
	_combo_plate.add_child(_combo_bar)

	_kill_feed_box = VBoxContainer.new()
	_kill_feed_box.add_theme_constant_override("separation", 3)
	_kill_feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kill_feed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_set_anchored(_kill_feed_box, 1.0, 0.0, -(_safe_pad.z + 206.0), _safe_pad.y + 242.0, 202, 88)
	_gameplay_root.add_child(_kill_feed_box)

	# --- TOP-CENTER STACK (zero overlap with RadioSubtitleCard at y=12..64!) ---
	_compass_panel = SlantedPlate.new()
	_compass_panel.skew_px = 10.0
	_compass_panel.fill_col = Color(0.09, 0.06, 0.14, 0.72)
	_compass_panel.border_col = Color(1.0, 0.88, 0.82, 0.42)
	_compass_panel.accent_col = ANIME_GOLD
	_compass_panel.accent_width = 4.0
	_set_anchored(_compass_panel, 0.5, 0.0, -190.0, _safe_pad.y + 58.0, 380, 22)
	_gameplay_root.add_child(_compass_panel)
	_compass_lbl = Label.new()
	_compass_lbl.position = Vector2(10, 0)
	_compass_lbl.size = Vector2(360, 22)
	_compass_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_compass_lbl.add_theme_font_size_override("font_size", 11)
	_compass_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	_compass_panel.add_child(_compass_lbl)

	_notif_lbl = Label.new()
	_notif_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notif_lbl.add_theme_font_size_override("font_size", 14)
	_notif_lbl.add_theme_color_override("font_outline_color", Color(0.08, 0.03, 0.14, 0.94))
	_notif_lbl.add_theme_constant_override("outline_size", 3)
	_notif_lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.02, 0.12, 0.94))
	_notif_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_notif_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_set_anchored(_notif_lbl, 0.5, 0.0, -260.0, _safe_pad.y + 84.0, 520, 28)
	_gameplay_root.add_child(_notif_lbl)

	# --- CENTER: Crosshair & Hitmarker ---
	_crosshair = CrosshairView.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(_crosshair, 0.5, 0.5, -48.0, -48.0, 96, 96)
	_gameplay_root.add_child(_crosshair)

	# Respawn / Death Alert Banner
	_death_panel = PanelContainer.new()
	_death_panel.add_theme_stylebox_override("panel", _make_modal_style(ANIME_CORAL))
	_death_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_panel.visible = false
	_set_anchored(_death_panel, 0.5, 0.5, -240.0, -148.0, 480, 74)
	_gameplay_root.add_child(_death_panel)
	var dvb := VBoxContainer.new()
	dvb.alignment = BoxContainer.ALIGNMENT_CENTER
	dvb.add_theme_constant_override("separation", 2)
	_death_panel.add_child(dvb)
	var dt := Label.new()
	dt.text = "DOWNED — RESPAWNED AT SAFEHOUSE"
	dt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dt.add_theme_font_size_override("font_size", 17)
	dt.add_theme_color_override("font_color", ANIME_CORAL)
	dvb.add_child(dt)
	_death_stats_lbl = Label.new()
	_death_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_stats_lbl.add_theme_font_size_override("font_size", 12)
	_death_stats_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	dvb.add_child(_death_stats_lbl)

	# Minimal Onboarding Hint (positioned cleanly above weapon pill; hidden during modals/interact!)
	_onboard_panel = SlantedPlate.new()
	_onboard_panel.skew_px = 8.0
	_onboard_panel.fill_col = Color(0.08, 0.05, 0.13, 0.74)
	_onboard_panel.border_col = Color(1.0, 0.80, 0.86, 0.42)
	_onboard_panel.accent_col = ANIME_SAKURA
	_onboard_panel.accent_width = 3.5
	_onboard_panel.visible = false
	_set_anchored(_onboard_panel, 0.5, 1.0, -245.0, -(_safe_pad.w + 114.0), 490, 26)
	_gameplay_root.add_child(_onboard_panel)
	var ob_lbl := Label.new()
	ob_lbl.text = "MOVE STICK  •  DRAG AIM  •  FIRE  •  DASH  •  BAG UPGRADE"
	ob_lbl.position = Vector2(8, 0)
	ob_lbl.size = Vector2(474, 26)
	ob_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ob_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ob_lbl.add_theme_font_size_override("font_size", 11)
	ob_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	_onboard_panel.add_child(ob_lbl)

	# --- ON-FOOT CONTROLS ---
	_on_foot_group = Control.new()
	_on_foot_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_on_foot_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay_root.add_child(_on_foot_group)

	_joystick = JoystickView.new()
	_set_anchored(_joystick, 0.0, 1.0, _safe_pad.x + 8.0, -(_safe_pad.w + 174.0), 164, 164)
	_on_foot_group.add_child(_joystick)

	var wpanel := PanelContainer.new()
	wpanel.add_theme_stylebox_override("panel", _make_card_style(ANIME_BG, ANIME_SAKURA))
	_set_anchored(wpanel, 0.5, 1.0, -118.0, -(_safe_pad.w + 80.0), 236, 76)
	_on_foot_group.add_child(wpanel)

	var wbox := VBoxContainer.new()
	wbox.alignment = BoxContainer.ALIGNMENT_CENTER
	wbox.add_theme_constant_override("separation", 3)
	wpanel.add_child(wbox)

	var wbtn := _make_round_btn("WEAPON", Vector2(210, 30), Color(0.14, 0.08, 0.22, 0.85), ANIME_CORAL)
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

	# Bottom-right Action Cluster (288x258 — verified zero overlaps incl. DASH!)
	var br := Control.new()
	br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchored(br, 1.0, 1.0, -(_safe_pad.z + 288.0), -(_safe_pad.w + 258.0), 288, 258)
	_on_foot_group.add_child(br)

	var fire_btn := _make_round_btn("FIRE", Vector2(92, 92), Color(0.92, 0.22, 0.34, 0.80), ANIME_CREAM)
	fire_btn.position = Vector2(150, 82)
	fire_btn.add_theme_font_size_override("font_size", 15)
	fire_btn.button_down.connect(func() -> void: if _player: _player.is_firing = true)
	fire_btn.button_up.connect(func() -> void: if _player: _player.is_firing = false)
	br.add_child(fire_btn)

	var melee_btn := _make_round_btn("BAT", Vector2(58, 58), Color(0.14, 0.09, 0.20, 0.68), ANIME_SAKURA)
	melee_btn.position = Vector2(78, 126)
	melee_btn.pressed.connect(func() -> void: if _player: _player.perform_melee())
	br.add_child(melee_btn)

	_dash_btn = _make_round_btn("DASH", Vector2(58, 58), Color(0.18, 0.42, 0.62, 0.78), ANIME_CYAN)
	_dash_btn.position = Vector2(22, 190)
	_dash_btn.pressed.connect(func() -> void:
		if _player and _player.has_method("perform_dash"):
			_player.call("perform_dash")
		else:
			trigger_speedlines(0.85)
	)
	br.add_child(_dash_btn)

	var rld_btn := _make_round_btn("RLD", Vector2(54, 54), Color(0.12, 0.09, 0.20, 0.68), ANIME_GOLD)
	rld_btn.position = Vector2(102, 196)
	rld_btn.pressed.connect(func() -> void: if _player: _player.start_reload())
	br.add_child(rld_btn)

	var throw_btn := _make_round_btn("GRN", Vector2(54, 54), Color(0.82, 0.36, 0.20, 0.74), ANIME_GOLD)
	throw_btn.position = Vector2(170, 198)
	throw_btn.pressed.connect(func() -> void: if _player: _player.throw_current())
	br.add_child(throw_btn)
	_throw_lbl = Label.new()
	_throw_lbl.position = Vector2(164, 178)
	_throw_lbl.custom_minimum_size = Vector2(66, 16)
	_throw_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_throw_lbl.add_theme_font_size_override("font_size", 10)
	_throw_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	_throw_lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.02, 0.10, 0.92))
	_throw_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_throw_lbl.add_theme_constant_override("shadow_offset_y", 1)
	br.add_child(_throw_lbl)

	var th_cycle := _make_round_btn("<>", Vector2(38, 30), Color(0.14, 0.09, 0.22, 0.72), ANIME_CREAM)
	th_cycle.position = Vector2(232, 210)
	th_cycle.pressed.connect(func() -> void: GameState.cycle_throwable())
	br.add_child(th_cycle)

	_ads_btn = _make_round_btn("ADS", Vector2(58, 58), Color(0.14, 0.08, 0.22, 0.68), ANIME_CYAN)
	_ads_btn.position = Vector2(212, 14)
	_ads_btn.toggle_mode = true
	_ads_btn.toggled.connect(func(on: bool) -> void:
		if _player:
			_player.is_ads = on
		_ads_btn.modulate = Color(0.55, 1.0, 0.95, 1.0) if on else Color.WHITE
	)
	br.add_child(_ads_btn)

	_flash_btn = _make_round_btn("LITE", Vector2(52, 52), Color(0.16, 0.10, 0.22, 0.68), ANIME_GOLD)
	_flash_btn.position = Vector2(150, 14)
	_flash_btn.pressed.connect(func() -> void: if _player: _player.toggle_flashlight())
	br.add_child(_flash_btn)

	var cam_btn := _make_round_btn("CAM", Vector2(54, 54), Color(0.20, 0.14, 0.34, 0.74), ANIME_SAKURA)
	cam_btn.position = Vector2(84, 48)
	cam_btn.pressed.connect(func() -> void: if _player: _player.cycle_camera_mode())
	br.add_child(cam_btn)

	_cam_lbl = Label.new()
	_cam_lbl.position = Vector2(78, 30)
	_cam_lbl.custom_minimum_size = Vector2(66, 16)
	_cam_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cam_lbl.add_theme_font_size_override("font_size", 10)
	_cam_lbl.add_theme_color_override("font_color", ANIME_SAKURA)
	br.add_child(_cam_lbl)

	var spr_btn := _make_round_btn("RUN", Vector2(50, 50), Color(0.11, 0.08, 0.18, 0.64), ANIME_MINT)
	spr_btn.position = Vector2(18, 126)
	spr_btn.toggle_mode = true
	spr_btn.toggled.connect(func(on: bool) -> void:
		if _player:
			_player.is_sprinting = on
		spr_btn.modulate = Color(0.5, 1.0, 0.68, 1.0) if on else Color.WHITE
	)
	br.add_child(spr_btn)

	var crch_btn := _make_round_btn("LOW", Vector2(50, 50), Color(0.11, 0.08, 0.18, 0.64), ANIME_GOLD)
	crch_btn.position = Vector2(18, 66)
	crch_btn.toggle_mode = true
	crch_btn.toggled.connect(func(on: bool) -> void:
		GameState.is_crouching = on
		crch_btn.modulate = Color(1.0, 0.85, 0.42, 1.0) if on else Color.WHITE
	)
	br.add_child(crch_btn)

	_interact_btn = _make_slanted_btn("USE", Vector2(176, 40), Color(0.12, 0.48, 0.40, 0.88), ANIME_MINT)
	_interact_btn.visible = false
	_interact_btn.pressed.connect(func() -> void: if _player: _player.trigger_interact())
	_set_anchored(_interact_btn, 0.5, 1.0, -88.0, -(_safe_pad.w + 132.0), 176, 40)
	_gameplay_root.add_child(_interact_btn)

	# --- VEHICLE HUD ---
	_vehicle_group = Control.new()
	_vehicle_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vehicle_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vehicle_group.visible = false
	_gameplay_root.add_child(_vehicle_group)

	var left_v := HBoxContainer.new()
	left_v.add_theme_constant_override("separation", 18)
	_set_anchored(left_v, 0.0, 1.0, _safe_pad.x + 12.0, -(_safe_pad.w + 96.0), 184, 80)
	_vehicle_group.add_child(left_v)

	var steer_l := _make_round_btn("<", Vector2(80, 80), ANIME_BG, ANIME_CREAM)
	steer_l.button_down.connect(func() -> void: _veh_steer = -1.0)
	steer_l.button_up.connect(func() -> void: if _veh_steer < 0.0: _veh_steer = 0.0)
	left_v.add_child(steer_l)
	var steer_r := _make_round_btn(">", Vector2(80, 80), ANIME_BG, ANIME_CREAM)
	steer_r.button_down.connect(func() -> void: _veh_steer = 1.0)
	steer_r.button_up.connect(func() -> void: if _veh_steer > 0.0: _veh_steer = 0.0)
	left_v.add_child(steer_r)

	var right_v := HBoxContainer.new()
	right_v.add_theme_constant_override("separation", 14)
	_set_anchored(right_v, 1.0, 1.0, -(_safe_pad.z + 206.0), -(_safe_pad.w + 108.0), 192, 96)
	_vehicle_group.add_child(right_v)
	var brk := _make_round_btn("REV", Vector2(74, 74), Color(0.86, 0.24, 0.34, 0.78), ANIME_CREAM)
	brk.button_down.connect(func() -> void: _veh_throttle = -1.0)
	brk.button_up.connect(func() -> void: if _veh_throttle < 0.0: _veh_throttle = 0.0)
	right_v.add_child(brk)
	var gas := _make_round_btn("GAS", Vector2(94, 94), Color(0.22, 0.76, 0.48, 0.82), ANIME_CREAM)
	gas.button_down.connect(func() -> void: _veh_throttle = 1.0)
	gas.button_up.connect(func() -> void: if _veh_throttle > 0.0: _veh_throttle = 0.0)
	right_v.add_child(gas)

	var v_dash := PanelContainer.new()
	v_dash.add_theme_stylebox_override("panel", _make_card_style(ANIME_BG, ANIME_GOLD))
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
	_veh_speed_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	v_top.add_child(_veh_speed_lbl)
	_veh_fuel_bar = _make_bar(ANIME_GOLD, 100.0, Vector2(88, 12))
	_veh_fuel_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v_top.add_child(_veh_fuel_bar)

	_veh_light_btn = _make_round_btn("LTS*", Vector2(54, 32), Color(0.20, 0.14, 0.24, 0.78), ANIME_GOLD)
	_veh_light_btn.pressed.connect(func() -> void:
		if _active_vehicle:
			if _active_vehicle.has_method("toggle_headlights"):
				_active_vehicle.call("toggle_headlights")
			else:
				_active_vehicle.headlights_on = not _active_vehicle.headlights_on
			_play_ui_sfx("ui_click")
	)
	v_top.add_child(_veh_light_btn)

	var horn_btn := _make_round_btn("HORN", Vector2(56, 32), Color(0.24, 0.14, 0.22, 0.78), ANIME_SAKURA)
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

	var exit_btn := _make_round_btn("EXIT", Vector2(54, 32), Color(0.88, 0.22, 0.34, 0.88), ANIME_CREAM)
	exit_btn.pressed.connect(func() -> void: if _player: _player.exit_vehicle())
	v_top.add_child(exit_btn)

	_build_title_overlay(root)
	_build_bag_modal(root)
	_build_menu_modal(root)
	_build_victory_modal(root)


func _build_title_overlay(root: Control) -> void:
	_title_overlay = Control.new()
	_title_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_title_overlay)

	# Smooth plum-sunset feathered left gradient scrim (zero sharp seam!)
	var grad_l := Gradient.new()
	grad_l.colors = PackedColorArray([
		Color(0.08, 0.04, 0.14, 0.76),
		Color(0.09, 0.05, 0.14, 0.54),
		Color(0.10, 0.05, 0.14, 0.20),
		Color(0.10, 0.05, 0.14, 0.0)
	])
	grad_l.offsets = PackedFloat32Array([0.0, 0.36, 0.70, 1.0])
	var gtex_l := GradientTexture2D.new()
	gtex_l.gradient = grad_l
	gtex_l.width = 256
	gtex_l.height = 4
	gtex_l.fill = GradientTexture2D.FILL_LINEAR
	gtex_l.fill_from = Vector2(0.0, 0.5)
	gtex_l.fill_to = Vector2(1.0, 0.5)
	var scrim_l := TextureRect.new()
	scrim_l.texture = gtex_l
	scrim_l.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim_l.stretch_mode = TextureRect.STRETCH_SCALE
	scrim_l.anchor_left = 0.0
	scrim_l.anchor_right = 0.52
	scrim_l.anchor_top = 0.0
	scrim_l.anchor_bottom = 1.0
	scrim_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_overlay.add_child(scrim_l)

	var grad_b := Gradient.new()
	grad_b.colors = PackedColorArray([
		Color(0.06, 0.03, 0.10, 0.0),
		Color(0.06, 0.03, 0.10, 0.62)
	])
	grad_b.offsets = PackedFloat32Array([0.0, 1.0])
	var gtex_b := GradientTexture2D.new()
	gtex_b.gradient = grad_b
	gtex_b.width = 4
	gtex_b.height = 64
	gtex_b.fill = GradientTexture2D.FILL_LINEAR
	gtex_b.fill_from = Vector2(0.5, 0.0)
	gtex_b.fill_to = Vector2(0.5, 1.0)
	var scrim_b := TextureRect.new()
	scrim_b.texture = gtex_b
	scrim_b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim_b.stretch_mode = TextureRect.STRETCH_SCALE
	scrim_b.anchor_left = 0.0
	scrim_b.anchor_right = 1.0
	scrim_b.anchor_top = 0.80
	scrim_b.anchor_bottom = 1.0
	scrim_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_overlay.add_child(scrim_b)

	# Stylized slanted crimson-sakura slash bar accent behind title
	var slash := SlantedPlate.new()
	slash.skew_px = 24.0
	slash.fill_col = Color(1.0, 0.24, 0.38, 0.85)
	slash.border_col = ANIME_GOLD
	slash.accent_col = ANIME_SAKURA
	slash.accent_width = 8.0
	_set_anchored(slash, 0.0, 0.5, _safe_pad.x + 28.0, -104.0, 310, 14)
	_title_overlay.add_child(slash)

	var hero := VBoxContainer.new()
	hero.add_theme_constant_override("separation", 12)
	_set_anchored(hero, 0.0, 0.5, _safe_pad.x + 34.0, -184.0, 410, 368)
	_title_overlay.add_child(hero)

	var eyebrow := Label.new()
	eyebrow.text = "TOKYO SUNSET  •  OUTBREAK EDITION"
	eyebrow.add_theme_font_size_override("font_size", 12)
	eyebrow.add_theme_color_override("font_color", ANIME_SAKURA)
	hero.add_child(eyebrow)

	var logo := Label.new()
	logo.text = "DEAD GRID"
	logo.add_theme_font_size_override("font_size", 58)
	logo.add_theme_color_override("font_color", ANIME_CREAM)
	logo.add_theme_color_override("font_shadow_color", Color(0.86, 0.16, 0.32, 0.95))
	logo.add_theme_constant_override("shadow_offset_x", 4)
	logo.add_theme_constant_override("shadow_offset_y", 4)
	hero.add_child(logo)

	var tagline := Label.new()
	tagline.text = "Cross the sakura-strewn ruins. Dash through the horde. Light the Extraction Beacon."
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tagline.add_theme_font_size_override("font_size", 13)
	tagline.add_theme_color_override("font_color", Color(1.0, 0.92, 0.88))
	hero.add_child(tagline)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	hero.add_child(spacer)

	_title_continue_btn = _make_slanted_btn("PLAY", Vector2(272, 48), Color(0.92, 0.22, 0.36, 0.94), ANIME_GOLD)
	_title_continue_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title_continue_btn.add_theme_font_size_override("font_size", 17)
	_title_continue_btn.pressed.connect(start_game)
	hero.add_child(_title_continue_btn)

	_title_new_btn = _make_slanted_btn("NEW GAME", Vector2(226, 38), Color(0.11, 0.07, 0.18, 0.84), ANIME_SAKURA)
	_title_new_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title_new_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		GameState.reset_new_game()
		get_tree().reload_current_scene()
	)
	hero.add_child(_title_new_btn)

	var set_btn := _make_slanted_btn("SETTINGS", Vector2(226, 38), Color(0.10, 0.07, 0.16, 0.78), ANIME_CREAM)
	set_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	set_btn.pressed.connect(func() -> void:
		_play_ui_sfx("ui_click")
		_refresh_menu_state()
		_menu_panel.visible = true
	)
	hero.add_child(set_btn)

	var foot := Label.new()
	foot.text = "v0.4.0  •  ANIME CEL EDITION  •  6 WEAPONS  •  5 INFECTED  •  6 TOKYO ARENAS  •  FULL VOICE RADIO"
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_theme_font_size_override("font_size", 11)
	foot.add_theme_color_override("font_color", Color(1.0, 0.88, 0.86, 0.88))
	_set_anchored(foot, 0.5, 1.0, -370.0, -34.0, 740, 22)
	_title_overlay.add_child(foot)


func _build_bag_modal(root: Control) -> void:
	_bag_panel = PanelContainer.new()
	_bag_panel.add_theme_stylebox_override("panel", _make_modal_style(ANIME_SAKURA))
	_bag_panel.visible = false
	_set_anchored(_bag_panel, 0.5, 0.5, -360.0, -230.0, 720, 460)
	root.add_child(_bag_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_bag_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	vb.add_child(hdr)
	var title := Label.new()
	title.text = "WORKBENCH & BACKPACK"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", ANIME_CREAM)
	hdr.add_child(title)
	_bag_scrap_lbl = Label.new()
	_bag_scrap_lbl.text = "SCRAP: 15"
	_bag_scrap_lbl.add_theme_font_size_override("font_size", 15)
	_bag_scrap_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	hdr.add_child(_bag_scrap_lbl)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(body)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 8)
	body.add_child(left_col)

	var w_hdr := Label.new()
	w_hdr.text = "ARSENAL (QUICK SELECT)"
	w_hdr.add_theme_font_size_override("font_size", 12)
	w_hdr.add_theme_color_override("font_color", ANIME_SAKURA)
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
		wb.pressed.connect(func() -> void:
			_play_ui_sfx("ui_click")
			GameState.select_weapon(wid_cap)
		)
		wgrid.add_child(wb)
		_bag_weapon_btns[wid] = wb

	var stat_card := PanelContainer.new()
	stat_card.add_theme_stylebox_override("panel", _make_card_style(Color(0.05, 0.03, 0.09, 0.78), ANIME_CORAL))
	left_col.add_child(stat_card)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 4)
	stat_card.add_child(svb)

	_bag_weapon_title = Label.new()
	_bag_weapon_title.text = "M4 Rifle"
	_bag_weapon_title.add_theme_font_size_override("font_size", 14)
	_bag_weapon_title.add_theme_color_override("font_color", ANIME_GOLD)
	svb.add_child(_bag_weapon_title)

	for spec in [
		["dmg", "DMG", ANIME_CORAL],
		["rof", "ROF", ANIME_GOLD],
		["rng", "RNG", ANIME_CYAN],
		["mag", "MAG", ANIME_MINT],
		["acc", "ACC", ANIME_SAKURA],
		["stl", "STL", Color(0.68, 0.94, 0.88)]
	]:
		var skey: String = spec[0]
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 6)
		var slbl := Label.new()
		slbl.text = str(spec[1])
		slbl.custom_minimum_size = Vector2(32, 0)
		slbl.add_theme_font_size_override("font_size", 11)
		slbl.add_theme_color_override("font_color", ANIME_CREAM)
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
	_bag_throw_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	left_col.add_child(_bag_throw_lbl)

	_bag_ammo_lbl = Label.new()
	_bag_ammo_lbl.add_theme_font_size_override("font_size", 11)
	_bag_ammo_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	left_col.add_child(_bag_ammo_lbl)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	body.add_child(right_col)

	var sup_hdr := Label.new()
	sup_hdr.text = "CONSUMABLES & FIELD SUPPLIES"
	sup_hdr.add_theme_font_size_override("font_size", 12)
	sup_hdr.add_theme_color_override("font_color", ANIME_MINT)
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
	up_hdr.add_theme_color_override("font_color", ANIME_GOLD)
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
		b.pressed.connect(func() -> void:
			if GameState.buy_attachment(att_cap):
				_play_ui_sfx("ui_upgrade")
		)
		att_grid.add_child(b)
		_bag_att_btns[att] = b

	_bag_info_lbl = Label.new()
	_bag_info_lbl.name = "BagInfo"
	_bag_info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag_info_lbl.add_theme_font_size_override("font_size", 11)
	_bag_info_lbl.add_theme_color_override("font_color", ANIME_CREAM)
	vb.add_child(_bag_info_lbl)

	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(0, 34)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: _bag_panel.visible = false)
	vb.add_child(close)


func _build_menu_modal(root: Control) -> void:
	_menu_panel = PanelContainer.new()
	_menu_panel.add_theme_stylebox_override("panel", _make_modal_style(ANIME_CORAL))
	_menu_panel.visible = false
	_set_anchored(_menu_panel, 0.5, 0.5, -310.0, -222.0, 620, 444)
	root.add_child(_menu_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_menu_panel.add_child(vb)

	var title := Label.new()
	title.text = "DEAD GRID — PAUSE & SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", ANIME_GOLD)
	vb.add_child(title)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(cols)

	var lc := VBoxContainer.new()
	lc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lc.add_theme_constant_override("separation", 7)
	cols.add_child(lc)

	var gfx_lbl := Label.new()
	gfx_lbl.text = "GRAPHICS PRESET"
	gfx_lbl.add_theme_font_size_override("font_size", 11)
	gfx_lbl.add_theme_color_override("font_color", ANIME_SAKURA)
	lc.add_child(gfx_lbl)

	var gbox := HBoxContainer.new()
	gbox.add_theme_constant_override("separation", 6)
	lc.add_child(gbox)
	_gfx_btns.clear()
	for p in ["low", "medium", "high"]:
		var pb := Button.new()
		pb.text = p.to_upper()
		pb.custom_minimum_size = Vector2(88, 30)
		pb.focus_mode = Control.FOCUS_NONE
		pb.add_theme_font_size_override("font_size", 11)
		var p_cap: String = p
		pb.pressed.connect(func() -> void:
			_play_ui_sfx("ui_click")
			GameState.set_graphics_preset(p_cap)
			GameState.push_notification("GRAPHICS: %s" % p_cap.to_upper(), ANIME_CYAN)
			_refresh_menu_state()
		)
		gbox.add_child(pb)
		_gfx_btns[p] = pb

	_audio_btn = Button.new()
	_audio_btn.text = "AUDIO: ON"
	_audio_btn.custom_minimum_size = Vector2(0, 30)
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
	lc.add_child(_audio_btn)

	var mix_lbl := Label.new()
	mix_lbl.text = "AUDIO MIXER"
	mix_lbl.add_theme_font_size_override("font_size", 11)
	mix_lbl.add_theme_color_override("font_color", ANIME_SAKURA)
	lc.add_child(mix_lbl)

	_vol_sliders.clear()
	_vol_val_lbls.clear()
	for spec in [
		["master", "MASTER", "master_vol", 0.85],
		["sfx", "SFX", "sfx_vol", 0.9],
		["music", "MUSIC", "music_vol", 0.55],
		["voice", "VOICE", "voice_vol", 1.0]
	]:
		var key: String = spec[0]
		var prop: String = spec[2]
		var init_v: float = float(GameState.get(prop)) if prop in GameState else float(spec[3])
		var vr := HBoxContainer.new()
		vr.add_theme_constant_override("separation", 6)
		var vname := Label.new()
		vname.text = str(spec[1])
		vname.custom_minimum_size = Vector2(54, 0)
		vname.add_theme_font_size_override("font_size", 10)
		vr.add_child(vname)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = init_v
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key_cap: String = key
		sl.value_changed.connect(func(v: float) -> void: _apply_volume(key_cap, v))
		sl.drag_ended.connect(func(_changed: bool) -> void: GameState.save_game())
		vr.add_child(sl)
		var vl := Label.new()
		vl.text = "%d%%" % int(round(init_v * 100.0))
		vl.custom_minimum_size = Vector2(36, 0)
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		vl.add_theme_font_size_override("font_size", 10)
		vr.add_child(vl)
		lc.add_child(vr)
		_vol_sliders[key] = sl
		_vol_val_lbls[key] = vl

	var rc := VBoxContainer.new()
	rc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rc.add_theme_constant_override("separation", 7)
	cols.add_child(rc)

	var ctl_lbl := Label.new()
	ctl_lbl.text = "CONTROLS & HUD"
	ctl_lbl.add_theme_font_size_override("font_size", 11)
	ctl_lbl.add_theme_color_override("font_color", ANIME_SAKURA)
	rc.add_child(ctl_lbl)

	_aim_assist_btn = Button.new()
	_aim_assist_btn.custom_minimum_size = Vector2(0, 30)
	_aim_assist_btn.focus_mode = Control.FOCUS_NONE
	_aim_assist_btn.pressed.connect(func() -> void:
		var next_v: bool = not (bool(GameState.get("aim_assist_enabled")) if "aim_assist_enabled" in GameState else _local_aim_assist)
		_local_aim_assist = next_v
		if "aim_assist_enabled" in GameState:
			GameState.set("aim_assist_enabled", next_v)
		if GameState.has_signal("settings_changed"):
			GameState.emit_signal("settings_changed")
		GameState.save_game()
		_refresh_menu_state()
	)
	rc.add_child(_aim_assist_btn)

	_fps_toggle_btn = Button.new()
	_fps_toggle_btn.custom_minimum_size = Vector2(0, 30)
	_fps_toggle_btn.focus_mode = Control.FOCUS_NONE
	_fps_toggle_btn.pressed.connect(func() -> void:
		var next_v: bool = not (bool(GameState.get("show_fps")) if "show_fps" in GameState else _local_show_fps)
		_local_show_fps = next_v
		if "show_fps" in GameState:
			GameState.set("show_fps", next_v)
		if GameState.has_signal("settings_changed"):
			GameState.emit_signal("settings_changed")
		GameState.save_game()
		_refresh_menu_state()
	)
	rc.add_child(_fps_toggle_btn)

	_sens_lbl = Label.new()
	_sens_lbl.text = "LOOK SENSITIVITY: %.4f" % GameState.look_sensitivity
	_sens_lbl.add_theme_font_size_override("font_size", 10)
	rc.add_child(_sens_lbl)

	var sens_sl := HSlider.new()
	sens_sl.min_value = 0.002
	sens_sl.max_value = 0.01
	sens_sl.step = 0.0005
	sens_sl.value = GameState.look_sensitivity
	sens_sl.value_changed.connect(func(v: float) -> void:
		GameState.look_sensitivity = v
		_sens_lbl.text = "LOOK SENSITIVITY: %.4f" % v
	)
	sens_sl.drag_ended.connect(func(_c: bool) -> void: GameState.save_game())
	rc.add_child(sens_sl)

	var cam_quick := Button.new()
	cam_quick.text = "CYCLE CAMERA (3RD / 1ST / ISO)"
	cam_quick.custom_minimum_size = Vector2(0, 30)
	cam_quick.focus_mode = Control.FOCUS_NONE
	cam_quick.add_theme_font_size_override("font_size", 11)
	cam_quick.pressed.connect(func() -> void:
		if _player:
			_player.cycle_camera_mode()
	)
	rc.add_child(cam_quick)

	var save_btn := Button.new()
	save_btn.text = "SAVE GAME"
	save_btn.custom_minimum_size = Vector2(0, 30)
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.pressed.connect(func() -> void:
		GameState.save_game()
		GameState.push_notification("GAME SAVED", ANIME_MINT)
		_play_ui_sfx("ui_click")
	)
	rc.add_child(save_btn)

	var title_btn := Button.new()
	title_btn.text = "RETURN TO TITLE"
	title_btn.custom_minimum_size = Vector2(0, 30)
	title_btn.focus_mode = Control.FOCUS_NONE
	title_btn.pressed.connect(func() -> void:
		GameState.save_game()
		show_title_screen()
	)
	rc.add_child(title_btn)

	_reset_confirm_btn = Button.new()
	_reset_confirm_btn.text = "NEW GAME (RESET SAVE)"
	_reset_confirm_btn.custom_minimum_size = Vector2(0, 30)
	_reset_confirm_btn.focus_mode = Control.FOCUS_NONE
	_reset_confirm_btn.pressed.connect(func() -> void:
		if _reset_confirm_timer <= 0.0:
			_reset_confirm_timer = 3.5
			_reset_confirm_btn.text = "TAP AGAIN TO WIPE SAVE!"
			_reset_confirm_btn.modulate = ANIME_CORAL
		else:
			_reset_confirm_timer = 0.0
			get_tree().paused = false
			GameState.reset_new_game()
			get_tree().reload_current_scene()
	)
	rc.add_child(_reset_confirm_btn)

	var hint := Label.new()
	hint.text = "Desktop: WASD Move • Space/Shift Dash • Q Weapon • R Reload • V Bat • G Throw • F Light • C Cam • E Use"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.88, 0.80, 0.86))
	vb.add_child(hint)

	var close := Button.new()
	close.text = "RESUME"
	close.custom_minimum_size = Vector2(0, 36)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(close_pause_menu)
	vb.add_child(close)


func _build_victory_modal(root: Control) -> void:
	_victory_panel = PanelContainer.new()
	_victory_panel.add_theme_stylebox_override("panel", _make_modal_style(ANIME_MINT))
	_victory_panel.visible = false
	_set_anchored(_victory_panel, 0.5, 0.5, -245.0, -172.0, 490, 344)
	root.add_child(_victory_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_victory_panel.add_child(vb)

	var t := Label.new()
	t.text = "EXTRACTION BEACON ACTIVE!"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 22)
	t.add_theme_color_override("font_color", ANIME_MINT)
	vb.add_child(t)

	var sub := Label.new()
	sub.text = "You fought across Dead Grid Tokyo and reached the Helipad."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", ANIME_CREAM)
	vb.add_child(sub)

	_victory_stats_lbl = Label.new()
	_victory_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_stats_lbl.add_theme_font_size_override("font_size", 14)
	_victory_stats_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	vb.add_child(_victory_stats_lbl)

	var cont := Button.new()
	cont.text = "CONTINUE FREE ROAM"
	cont.custom_minimum_size = Vector2(0, 36)
	cont.focus_mode = Control.FOCUS_NONE
	cont.pressed.connect(func() -> void: _victory_panel.visible = false)
	vb.add_child(cont)

	var title_b := Button.new()
	title_b.text = "RETURN TO TITLE"
	title_b.custom_minimum_size = Vector2(0, 34)
	title_b.focus_mode = Control.FOCUS_NONE
	title_b.pressed.connect(show_title_screen)
	vb.add_child(title_b)

	var restart := Button.new()
	restart.text = "NEW GAME"
	restart.custom_minimum_size = Vector2(0, 34)
	restart.focus_mode = Control.FOCUS_NONE
	restart.pressed.connect(func() -> void:
		get_tree().paused = false
		GameState.reset_new_game()
		get_tree().reload_current_scene()
	)
	vb.add_child(restart)


func open_pause_menu() -> void:
	_refresh_menu_state()
	_menu_panel.visible = true
	if _onboard_panel:
		_onboard_panel.visible = false
	if not _in_title:
		get_tree().paused = true
	_play_ui_sfx("ui_click")


func close_pause_menu() -> void:
	_menu_panel.visible = false
	_reset_confirm_timer = 0.0
	if _reset_confirm_btn:
		_reset_confirm_btn.text = "NEW GAME (RESET SAVE)"
		_reset_confirm_btn.modulate = Color.WHITE
	if get_tree().paused:
		get_tree().paused = false
	GameState.save_game()
	_play_ui_sfx("ui_click")


func open_workbench() -> void:
	_refresh_inventory()
	_bag_panel.visible = not _bag_panel.visible
	if _bag_panel.visible and _onboard_panel:
		_onboard_panel.visible = false
	_play_ui_sfx("ui_click")


func show_death_banner() -> void:
	if _death_stats_lbl:
		_death_stats_lbl.text = "DAY %02d  •  KILLS: %d  •  RECOVER YOUR DROPPED BACKPACK!" % [GameState.day, GameState.kills]
	_death_panel.visible = true
	_death_timer = 4.6


func _refresh_stats() -> void:
	if GameState.hp < _prev_hp - 0.5 and not _in_title:
		var drop: float = _prev_hp - GameState.hp
		_vignette.trigger_damage(clampf(drop / 26.0, 0.3, 0.9))
	_prev_hp = GameState.hp

	if GameState.kills < _prev_kills:
		_prev_kills = GameState.kills
	elif GameState.kills > _prev_kills and not GameState.has_signal("kill_feed_event"):
		_push_kill_feed("ZOMBIE ELIMINATED", false, false)
		_prev_kills = GameState.kills
	else:
		_prev_kills = GameState.kills

	_hp_bar.value = GameState.hp
	if _hp_fill:
		_hp_fill.bg_color = ANIME_CORAL if GameState.hp < 38.0 else ANIME_MINT
	_hp_val_lbl.text = "%d" % int(round(GameState.hp))
	_hp_val_lbl.add_theme_color_override("font_color", ANIME_CORAL if GameState.hp < 32.0 else ANIME_CREAM)
	_stam_bar.value = GameState.stamina
	_hunger_bar.value = GameState.hunger
	_thirst_bar.value = GameState.thirst
	_noise_bar.value = GameState.noise_level
	_stats_chip_lbl.text = "K:%d  HS:%d  SCRAP:%d" % [GameState.kills, GameState.headshots, GameState.scrap_parts]


func _refresh_clock() -> void:
	var night_tag: String = " NIGHT" if GameState.is_night() else ""
	_clock_lbl.text = "DEAD GRID | %s%s" % [GameState.get_formatted_clock(), night_tag]
	_clock_lbl.add_theme_color_override("font_color", ANIME_SAKURA if GameState.is_night() else ANIME_GOLD)


func _cardinal_from_delta(dx: float, dz: float) -> String:
	var ang: float = atan2(dx, -dz)
	var idx: int = int(round(ang / (PI * 0.25))) % 8
	if idx < 0:
		idx += 8
	var dirs: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	return dirs[idx]


func _refresh_quest() -> void:
	if _mission_mgr == null or _player == null:
		return
	var q: Dictionary = _mission_mgr.get_current_quest()
	var qid: String = str(q.get("id", "done"))
	var dist_str: String = ""
	if _mission_mgr.has_method("is_holdout_active") and bool(_mission_mgr.call("is_holdout_active")):
		var rem: float = float(_mission_mgr.call("get_holdout_remaining")) if _mission_mgr.has_method("get_holdout_remaining") else 0.0
		_compass_lbl.text = "EXTRACTION HOLDOUT  •  %ds LEFT" % maxi(0, int(ceil(rem)))
		_compass_lbl.add_theme_color_override("font_color", ANIME_CORAL)
		_compass_panel.accent_col = ANIME_CORAL
		_compass_panel.visible = true
		_quest_lbl.text = "OBJ: DEFEND HELIPAD (%ds)" % maxi(0, int(ceil(rem)))
		return
	_compass_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	_compass_panel.accent_col = ANIME_GOLD
	if q.has("target") and qid != "done":
		var target: Vector3 = q["target"]
		var dist_m: int = int(_player.global_position.distance_to(target))
		var lm_name: String = str(q.get("landmark", "OBJECTIVE")).to_upper()
		var card: String = _cardinal_from_delta(target.x - _player.global_position.x, target.z - _player.global_position.z)
		if _mission_mgr.has_method("get_objective_compass_info"):
			var cinfo: Dictionary = _mission_mgr.call("get_objective_compass_info", _player.global_position)
			if not cinfo.is_empty():
				lm_name = str(cinfo.get("landmark", lm_name)).to_upper()
				card = str(cinfo.get("direction", card))
				dist_m = int(cinfo.get("distance_m", dist_m))
		dist_str = " (%dm)" % dist_m
		_compass_lbl.text = "▲ %s  •  %s  •  %dm" % [card, lm_name, dist_m]
		_compass_panel.visible = true
	else:
		_compass_lbl.text = "GRID SECURED  •  FREE ROAM"
		_compass_panel.visible = true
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
		_ammo_lbl.add_theme_color_override("font_color", ANIME_CORAL)
	elif float(cur_mag) <= float(max_mag) * 0.28:
		_ammo_lbl.add_theme_color_override("font_color", ANIME_GOLD)
	else:
		_ammo_lbl.add_theme_color_override("font_color", ANIME_CREAM)

	if _weapon_slots_box:
		for ch in _weapon_slots_box.get_children():
			ch.queue_free()
		for w_id in GameState.weapon_order:
			if not bool(GameState.unlocked_weapons.get(w_id, false)):
				continue
			var pip := ColorRect.new()
			var is_cur: bool = (w_id == wid)
			pip.custom_minimum_size = Vector2(20 if is_cur else 10, 4)
			pip.color = ANIME_CORAL if is_cur else Color(1.0, 0.86, 0.88, 0.36)
			_weapon_slots_box.add_child(pip)

	_throw_lbl.text = "%s x%d" % [GameState.current_throwable.substr(0, 3).to_upper(), int(GameState.throwables.get(GameState.current_throwable, 0))]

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
			wb.modulate = Color(0.6, 0.56, 0.68, 0.7)
		elif w_id == wid:
			wb.text = "> %s <" % wname
			wb.modulate = ANIME_GOLD
		else:
			wb.text = wname
			wb.modulate = ANIME_CREAM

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
			ab.modulate = ANIME_MINT
		else:
			ab.text = "%s\n%d SCRAP\n%s" % [title_s, cost, desc]
			ab.disabled = false
			ab.modulate = ANIME_CREAM if GameState.scrap_parts >= cost else Color(0.85, 0.62, 0.66, 0.80)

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
		lbl.add_theme_color_override("font_color", ANIME_MINT)
	elif cur_v < base_v - 0.5:
		txt += " -"
		lbl.add_theme_color_override("font_color", ANIME_CORAL)
	else:
		lbl.add_theme_color_override("font_color", ANIME_CREAM)
	lbl.text = txt


func _refresh_menu_state() -> void:
	for p in _gfx_btns.keys():
		var pb: Button = _gfx_btns[p]
		var is_active: bool = (GameState.graphics_preset == p)
		pb.text = ("[%s]" % p.to_upper()) if is_active else p.to_upper()
		pb.modulate = ANIME_GOLD if is_active else ANIME_CREAM
	if _audio_btn:
		_audio_btn.text = "AUDIO: ON" if GameState.audio_enabled else "AUDIO: OFF"
		_audio_btn.modulate = ANIME_MINT if GameState.audio_enabled else ANIME_CORAL
	if _aim_assist_btn:
		var aa: bool = bool(GameState.get("aim_assist_enabled")) if "aim_assist_enabled" in GameState else _local_aim_assist
		_aim_assist_btn.text = "AIM ASSIST: ON" if aa else "AIM ASSIST: OFF"
		_aim_assist_btn.modulate = ANIME_CYAN if aa else Color(0.82, 0.78, 0.86, 0.85)
	if _fps_toggle_btn:
		var fp: bool = bool(GameState.get("show_fps")) if "show_fps" in GameState else _local_show_fps
		_fps_toggle_btn.text = "FPS COUNTER: ON" if fp else "FPS COUNTER: OFF"
		_fps_toggle_btn.modulate = ANIME_MINT if fp else Color(0.82, 0.78, 0.86, 0.85)
	for pair in [["master", "master_vol"], ["sfx", "sfx_vol"], ["music", "music_vol"], ["voice", "voice_vol"]]:
		var k: String = pair[0]
		var prop: String = pair[1]
		if prop in GameState and _vol_sliders.has(k):
			var v: float = clampf(float(GameState.get(prop)), 0.0, 1.0)
			(_vol_sliders[k] as HSlider).set_value_no_signal(v)
			if _vol_val_lbls.has(k):
				(_vol_val_lbls[k] as Label).text = "%d%%" % int(round(v * 100.0))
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
		lbl.add_theme_color_override("font_color", ANIME_CORAL)
	elif is_headshot:
		lbl.add_theme_color_override("font_color", ANIME_GOLD)
	else:
		lbl.add_theme_color_override("font_color", ANIME_CREAM)
	lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.02, 0.12, 0.94))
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


func _on_damage_popup(world_pos: Vector3, amount: int, is_headshot: bool, is_kill: bool) -> void:
	if _damage_popups and not _in_title:
		if _player and _player.camera:
			_damage_popups.camera = _player.camera
		_damage_popups.spawn_popup(world_pos, amount, is_headshot, is_kill)


func _on_combo_changed(count: int, timer_ratio: float) -> void:
	if _combo_plate == null:
		return
	if count >= 2 and timer_ratio > 0.0:
		var prev_txt: String = _combo_lbl.text
		var new_txt: String = "COMBO x%d" % count
		_combo_lbl.text = new_txt
		_combo_bar.value = clampf(timer_ratio, 0.0, 1.0)
		if new_txt != prev_txt or not _combo_plate.visible:
			_combo_pop_t = 1.0
		_combo_plate.visible = true
	else:
		_combo_plate.visible = false


func _on_dash_triggered() -> void:
	trigger_speedlines(0.95)


func _on_damage_taken(amount: float, source_pos: Vector3) -> void:
	if _in_title:
		return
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
	if amount >= 18.0:
		trigger_speedlines(0.55)


func _on_kill_feed_event(label: String, is_headshot: bool, is_special: bool) -> void:
	_push_kill_feed(label, is_headshot, is_special)


func _on_game_won() -> void:
	if _onboard_panel:
		_onboard_panel.visible = false
	if _victory_stats_lbl:
		var up_count: int = 0
		for k in GameState.attachments.keys():
			if bool(GameState.attachments[k]):
				up_count += 1
		var q_done: int = mini(6, GameState.quest_items_collected.size())
		var best_c: int = int(GameState.get("best_combo")) if "best_combo" in GameState else 0
		_victory_stats_lbl.text = "DAYS SURVIVED: %d   •   KILLS: %d   •   HEADSHOTS: %d\nUPGRADES: %d / 4   •   LANDMARKS: %d / 6   •   BEST COMBO: x%d" % [
			GameState.day, GameState.kills, GameState.headshots, up_count, q_done, best_c
		]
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
