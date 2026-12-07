extends Node2D

var grid = null
var vfx = null

var units: Array = []
var corpses: Array = []
var psychic_tethers: Array = []
var order_marker_pos := Vector2.ZERO
var order_marker_ttl := 0.0

var _next_id := 1


func setup(p_grid, p_vfx) -> void:
	grid = p_grid
	vfx = p_vfx


func reset_and_spawn() -> void:
	units.clear()
	corpses.clear()
	psychic_tethers.clear()
	order_marker_ttl = 0.0
	_next_id = 1

	# 初期警備員（中央廊下・監視室・待機所に配置）
	var guard_cells := [
		Vector2i(10, 12), Vector2i(13, 13), Vector2i(18, 12),
		Vector2i(23, 12), Vector2i(28, 13), Vector2i(20, 6),
		Vector2i(20, 20),
	]
	for c in guard_cells:
		spawn_unit("guard", grid.cell_to_world(c))

	# アノマリー3種をそれぞれの収容室に配置
	spawn_unit("dark_stalker", grid.cell_to_world(Vector2i(7, 5)))
	spawn_unit("cognito", grid.cell_to_world(Vector2i(34, 5)))
	spawn_unit("juggernaut", grid.cell_to_world(Vector2i(34, 20)))
	queue_redraw()


func spawn_unit(utype: String, pos: Vector2) -> Dictionary:
	var u := {
		"id": _next_id,
		"type": utype,
		"team": "human" if (utype == "guard" or utype == "mtf") else "anomaly",
		"pos": pos,
		"vel": Vector2.ZERO,
		"facing": randf_range(0.0, TAU),
		"radius": 10.0,
		"hp": 100.0,
		"max_hp": 100.0,
		"armor": 0.0,
		"speed": 95.0,
		"sanity": 100.0,
		"panic_mode": "none", # none / flee / spray
		"panic_timer": 0.0,
		"fire_cd": 0.0,
		"grenade_cd": 4.0,
		"attack_cd": 0.0,
		"active": false,
		"path": [],
		"path_timer": randf_range(0.0, 0.4),
		"order_pos": Vector2.ZERO,
		"has_order": false,
		"target_pos": pos,
		"pulse": randf_range(0.0, TAU),
	}
	_next_id += 1

	match utype:
		"guard":
			u["hp"] = 85.0
			u["max_hp"] = 85.0
			u["speed"] = 96.0
			u["radius"] = 9.5
		"mtf":
			u["hp"] = 165.0
			u["max_hp"] = 165.0
			u["armor"] = 8.0
			u["speed"] = 108.0
			u["radius"] = 11.0
		"dark_stalker":
			u["hp"] = 240.0
			u["max_hp"] = 240.0
			u["speed"] = 195.0
			u["radius"] = 11.5
		"cognito":
			u["hp"] = 210.0
			u["max_hp"] = 210.0
			u["speed"] = 58.0
			u["radius"] = 13.0
			u["active"] = true
		"juggernaut":
			u["hp"] = 680.0
			u["max_hp"] = 680.0
			u["armor"] = 26.0
			u["speed"] = 92.0
			u["radius"] = 15.0

	units.append(u)
	return u


func order_guards_to(pos: Vector2) -> void:
	order_marker_pos = pos
	order_marker_ttl = 1.4
	for u in units:
		if u["team"] == "human" and u["panic_mode"] == "none":
			u["order_pos"] = pos + Vector2(randf_range(-28, 28), randf_range(-28, 28))
			u["has_order"] = true
			u["path"] = grid.find_path(u["pos"], u["order_pos"], true, false)
			u["path_timer"] = 0.5


func apply_blast_damage(blast_cells: Array, origin: Vector2, base_power: float) -> void:
	for u in units:
		var c: Vector2i = grid.world_to_cell(u["pos"])
		var hit_p := 0.0
		for bc in blast_cells:
			if bc["cell"] == c:
				hit_p = bc["pressure"]
				break
		if hit_p <= 0.0:
			continue

		var dmg := hit_p * 0.95
		# 爆発は重装アノマリーの装甲を剥がす
		if u["type"] == "juggernaut":
			u["active"] = true
			u["armor"] = maxf(2.0, u["armor"] - 9.0)
			dmg *= 1.35

		var push_dir: Vector2 = (u["pos"] - origin).normalized()
		if push_dir == Vector2.ZERO:
			push_dir = Vector2.RIGHT
		u["vel"] += push_dir * clampf(hit_p * 2.4, 60.0, 340.0)
		_damage_unit(u, dmg, push_dir)
		if u["team"] == "human":
			u["sanity"] = maxf(0.0, u["sanity"] - 14.0)
	_cleanup_dead()


func check_bullet_hit(from: Vector2, to: Vector2, bullet: Dictionary) -> Dictionary:
	var seg := to - from
	var seg_len_sq := seg.length_squared()
	if seg_len_sq < 0.0001:
		return {"hit": false}

	var best_u = null
	var best_t := 2.0
	var best_pt := to

	for u in units:
		if u["hp"] <= 0.0:
			continue
		if u["id"] == bullet["owner_id"] and bullet["age"] < 0.045:
			continue
		var diff: Vector2 = u["pos"] - from
		var t := clampf(diff.dot(seg) / seg_len_sq, 0.0, 1.0)
		var closest := from + seg * t
		var r: float = u["radius"]
		if closest.distance_squared_to(u["pos"]) <= r * r and t < best_t:
			best_t = t
			best_u = u
			best_pt = closest

	if best_u == null:
		return {"hit": false}

	var hit_dir: Vector2 = bullet["vel"].normalized()
	var normal: Vector2 = (best_pt - best_u["pos"]).normalized()
	if normal == Vector2.ZERO:
		normal = -hit_dir

	# 重装型は通常弾を高確率で跳弾する
	if best_u["type"] == "juggernaut":
		best_u["active"] = true
		best_u["target_pos"] = from
		if bullet["penetration"] < best_u["armor"] and randf() < 0.78:
			best_u["hp"] -= bullet["damage"] * 0.12
			return {"hit": true, "ricochet": true, "pos": best_pt, "normal": normal}

	var effective := maxf(3.0, bullet["damage"] - best_u["armor"] * 0.45)
	_damage_unit(best_u, effective, hit_dir)
	_cleanup_dead()
	return {"hit": true, "ricochet": false, "pos": best_pt, "normal": normal}


func _damage_unit(u: Dictionary, dmg: float, dir: Vector2) -> void:
	u["hp"] -= dmg
	var blood_col := Color(0.58, 0.05, 0.06)
	if u["type"] == "dark_stalker":
		blood_col = Color(0.1, 0.05, 0.12)
	elif u["type"] == "cognito":
		blood_col = Color(0.42, 0.1, 0.58)
	elif u["type"] == "juggernaut":
		blood_col = Color(0.45, 0.16, 0.08)
	if vfx != null:
		vfx.spawn_blood(u["pos"], dir, blood_col, 4)


func _cleanup_dead() -> void:
	for i in range(units.size() - 1, -1, -1):
		var u = units[i]
		if u["hp"] <= 0.0:
			corpses.append({
				"pos": u["pos"],
				"type": u["type"],
				"team": u["team"],
				"radius": u["radius"],
			})
			if vfx != null:
				vfx.spawn_blood(u["pos"], Vector2.from_angle(randf_range(0, TAU)), Color(0.52, 0.04, 0.05), 10)
			units.remove_at(i)


func get_flashlights() -> Array:
	var res: Array = []
	for u in units:
		if u["team"] == "human":
			res.append({
				"pos": u["pos"],
				"angle": u["facing"],
				"range": 250.0 if u["type"] == "mtf" else 210.0,
				"fov": 0.92,
			})
	return res


func get_glowing_eyes() -> Array:
	var res: Array = []
	for u in units:
		if u["type"] == "dark_stalker" and u["active"]:
			var fwd := Vector2.from_angle(u["facing"])
			var side := Vector2(-fwd.y, fwd.x)
			res.append({"pos": u["pos"] + fwd * 5.0 + side * 3.5, "r": 3.5, "color": Color(1.0, 0.12, 0.1, 0.95)})
			res.append({"pos": u["pos"] + fwd * 5.0 - side * 3.5, "r": 3.5, "color": Color(1.0, 0.12, 0.1, 0.95)})
		elif u["type"] == "cognito":
			var glow := 0.55 + 0.3 * sin(u["pulse"] * 3.0)
			res.append({"pos": u["pos"], "r": 22.0, "color": Color(0.65, 0.15, 0.95, glow * 0.5)})
		elif u["type"] == "juggernaut" and u["active"]:
			res.append({"pos": u["pos"], "r": 12.0, "color": Color(1.0, 0.35, 0.1, 0.55)})
	return res


func get_stats() -> Dictionary:
	var guards := 0
	var panicked := 0
	var active_anoms := 0
	var total_anoms := 0
	for u in units:
		if u["team"] == "human":
			guards += 1
			if u["panic_mode"] != "none":
				panicked += 1
		else:
			total_anoms += 1
			if u["active"]:
				active_anoms += 1
	return {
		"guards": guards,
		"panicked": panicked,
		"active_anoms": active_anoms,
		"total_anoms": total_anoms,
		"dead": corpses.size(),
	}


func step(dt: float) -> void:
	if dt <= 0.0:
		return

	psychic_tethers.clear()
	if order_marker_ttl > 0.0:
		order_marker_ttl = maxf(0.0, order_marker_ttl - dt)

	for u in units:
		u["pulse"] += dt
		u["fire_cd"] = maxf(0.0, u["fire_cd"] - dt)
		u["attack_cd"] = maxf(0.0, u["attack_cd"] - dt)
		u["grenade_cd"] = maxf(0.0, u["grenade_cd"] - dt)
		u["path_timer"] -= dt

		if u["team"] == "human":
			_step_human(u, dt)
		elif u["type"] == "dark_stalker":
			_step_dark_stalker(u, dt)
		elif u["type"] == "cognito":
			_step_cognito(u, dt)
		elif u["type"] == "juggernaut":
			_step_juggernaut(u, dt)

		_apply_velocity_and_collide(u, dt)

	_cleanup_dead()
	queue_redraw()


func _step_human(u: Dictionary, dt: float) -> void:
	var is_mtf: bool = (u["type"] == "mtf")

	# 死体や認知汚染による正気度減少
	for c in corpses:
		if c["team"] == "human" and u["pos"].distance_to(c["pos"]) < 150.0:
			if grid.has_line_of_sight(u["pos"], c["pos"], true):
				u["sanity"] = maxf(0.0, u["sanity"] - (3.5 if is_mtf else 6.5) * dt)

	var nearest_enemy = null
	var nearest_d := 9999.0
	var vis_range := 340.0 if is_mtf else 280.0

	for other in units:
		if other["team"] != "anomaly":
			continue
		var d: float = u["pos"].distance_to(other["pos"])
		var eff_range := vis_range
		# 暗闇の敵は懐中電灯の正面以外では見えにくい
		if grid.get_light_at(other["pos"]) < 0.25:
			var ang_diff := absf(angle_difference(u["facing"], (other["pos"] - u["pos"]).angle()))
			if ang_diff > 0.55:
				eff_range = 85.0
		if d < eff_range and grid.has_line_of_sight(u["pos"], other["pos"], true):
			if other["type"] == "cognito":
				var drain := (16.0 if is_mtf else 34.0) * dt
				u["sanity"] = maxf(0.0, u["sanity"] - drain)
				psychic_tethers.append({"from": other["pos"], "to": u["pos"]})
			if d < nearest_d:
				nearest_d = d
				nearest_enemy = other

	# パニック移行チェック
	if u["sanity"] <= 0.0 and u["panic_mode"] == "none":
		u["panic_mode"] = "spray" if randf() < 0.62 else "flee"
		u["panic_timer"] = randf_range(4.5, 7.5)
	elif u["panic_mode"] != "none":
		u["panic_timer"] -= dt
		if u["panic_timer"] <= 0.0:
			u["panic_mode"] = "none"
			u["sanity"] = 35.0

	# パニック状態: 乱射（ガラス・電源・味方へ平気で誤射する）
	if u["panic_mode"] == "spray":
		u["facing"] += sin(u["pulse"] * 9.0) * 6.5 * dt
		if u["fire_cd"] <= 0.0:
			_fire_weapon(u, u["facing"] + randf_range(-0.35, 0.35), is_mtf)
			u["fire_cd"] = 0.11
		var jitter_dir := Vector2.from_angle(u["facing"] + PI)
		u["vel"] = u["vel"].lerp(jitter_dir * u["speed"] * 0.55, clampf(dt * 4.0, 0.0, 1.0))
		return

	# パニック状態: 逃走（ドアを開けっ放しにして逃げ回る）
	if u["panic_mode"] == "flee":
		if u["path"].is_empty() or u["path_timer"] <= 0.0:
			var rnd := Vector2(randf_range(80, 1240), randf_range(80, 740))
			u["path"] = grid.find_path(u["pos"], rnd, true, false)
			u["path_timer"] = 0.7
		_follow_path(u, u["speed"] * 1.2, dt, true)
		return

	# 通常状態: 視認したアノマリーと交戦
	if nearest_enemy != null:
		var aim_dir: Vector2 = (nearest_enemy["pos"] - u["pos"]).normalized()
		u["facing"] = lerp_angle(u["facing"], aim_dir.angle(), clampf(dt * 10.0, 0.0, 1.0))

		# MTFは重装型を見ると手榴弾を投げる
		if is_mtf and nearest_enemy["type"] == "juggernaut" and u["grenade_cd"] <= 0.0 and nearest_d > 95.0 and nearest_d < 290.0:
			vfx.spawn_grenade(u["pos"] + aim_dir * 12.0, nearest_enemy["pos"])
			u["grenade_cd"] = 6.5
		elif u["fire_cd"] <= 0.0:
			var spread := 0.08 if is_mtf else 0.14
			_fire_weapon(u, aim_dir.angle() + randf_range(-spread, spread), is_mtf)
			u["fire_cd"] = 0.13 if is_mtf else 0.22

		# 近すぎたら後退
		if nearest_d < 115.0:
			u["vel"] = u["vel"].lerp(-aim_dir * u["speed"] * 0.75, clampf(dt * 5.0, 0.0, 1.0))
			return

	# 移動指示があれば向かう
	if u["has_order"]:
		if u["pos"].distance_to(u["order_pos"]) < 24.0:
			u["has_order"] = false
		else:
			if u["path"].is_empty() and u["path_timer"] <= 0.0:
				u["path"] = grid.find_path(u["pos"], u["order_pos"], true, false)
				u["path_timer"] = 0.55
			_follow_path(u, u["speed"], dt, true)
			return

	# 大きな騒音が聞こえたらそちらを警戒
	for ne in grid.noise_events:
		if ne["strength"] >= 0.55 and u["pos"].distance_to(ne["pos"]) < ne["radius"]:
			var look_a: float = (ne["pos"] - u["pos"]).angle()
			u["facing"] = lerp_angle(u["facing"], look_a, clampf(dt * 4.0, 0.0, 1.0))
			break

	u["vel"] = u["vel"].lerp(Vector2.ZERO, clampf(dt * 6.0, 0.0, 1.0))


func _fire_weapon(u: Dictionary, angle: float, is_mtf: bool) -> void:
	var dir := Vector2.from_angle(angle)
	var muzzle: Vector2 = u["pos"] + dir * 13.0
	var dmg := 24.0 if is_mtf else 15.0
	var pen := 15.0 if is_mtf else 9.0
	var col := Color(0.55, 0.92, 1.0) if is_mtf else Color(1.0, 0.92, 0.45)
	vfx.spawn_bullet(muzzle, dir, 780.0, dmg, pen, 2, col, u["id"], false)
	vfx.spawn_muzzle_flash(muzzle, dir, 185.0 if is_mtf else 155.0)
	grid.emit_noise(muzzle, 340.0, 0.68)


func _step_dark_stalker(u: Dictionary, dt: float) -> void:
	var light_here: float = grid.get_light_at(u["pos"])
	u["active"] = light_here < 0.42
	if not u["active"]:
		u["vel"] = u["vel"].lerp(Vector2.ZERO, clampf(dt * 8.0, 0.0, 1.0))
		return

	# 1. 最寄りの人間、または照明器具を狙う
	var target_pos := Vector2.ZERO
	var target_unit = null
	var best_d := 9999.0
	for other in units:
		if other["team"] == "human":
			var d: float = u["pos"].distance_to(other["pos"])
			if d < best_d:
				best_d = d
				target_unit = other
				target_pos = other["pos"]

	# 近くに点灯中の照明があれば壊して暗闇を広げる
	if grid.main_power_on:
		for i in range(grid.lights.size()):
			var l = grid.lights[i]
			if not l["alive"]:
				continue
			var ld: float = u["pos"].distance_to(l["pos"])
			if ld < 120.0 and ld < best_d * 0.75:
				if ld < 28.0 and u["attack_cd"] <= 0.0:
					grid.destroy_light(i)
					u["attack_cd"] = 0.55
				else:
					target_pos = l["pos"]
					target_unit = null
				break

	if target_pos == Vector2.ZERO:
		return

	# 近接攻撃
	if target_unit != null and best_d < 26.0 and u["attack_cd"] <= 0.0:
		_damage_unit(target_unit, 38.0, (target_unit["pos"] - u["pos"]).normalized())
		target_unit["sanity"] = maxf(0.0, target_unit["sanity"] - 25.0)
		u["attack_cd"] = 0.48
		return

	# 目の前の強化ガラス・ドアを高速で叩き割る
	var dir_to := (target_pos - u["pos"]).normalized()
	var ahead_cell: Vector2i = grid.world_to_cell(u["pos"] + dir_to * 20.0)
	var ahead_t: int = grid.get_tile(ahead_cell.x, ahead_cell.y)
	if (ahead_t == grid.Tile.GLASS or ahead_t == grid.Tile.DOOR_CLOSED) and u["attack_cd"] <= 0.0:
		grid.damage_tile(ahead_cell.x, ahead_cell.y, 45.0, grid.cell_to_world(ahead_cell), false)
		u["attack_cd"] = 0.35

	if u["path"].is_empty() or u["path_timer"] <= 0.0:
		u["path"] = grid.find_path(u["pos"], target_pos, false, true)
		u["path_timer"] = 0.45
	_follow_path(u, u["speed"], dt, false)


func _step_cognito(u: Dictionary, dt: float) -> void:
	# 周囲の照明を微弱にちらつかせる
	if randf() < dt * 1.4:
		for l in grid.lights:
			if l["alive"] and u["pos"].distance_to(l["pos"]) < 180.0:
				l["flicker"] = 0.18

	# 最も近い人間へゆっくりと漂いながら接近（ドアが開いたり壁が壊れたら外へ出る）
	var target = null
	var best_d := 9999.0
	for other in units:
		if other["team"] == "human":
			var d: float = u["pos"].distance_to(other["pos"])
			if d < best_d:
				best_d = d
				target = other

	if target != null and best_d > 75.0:
		if u["path"].is_empty() or u["path_timer"] <= 0.0:
			u["path"] = grid.find_path(u["pos"], target["pos"], false, false)
			u["path_timer"] = 0.8
		_follow_path(u, u["speed"], dt, false)
	else:
		u["vel"] = u["vel"].lerp(Vector2.ZERO, clampf(dt * 4.0, 0.0, 1.0))


func _step_juggernaut(u: Dictionary, dt: float) -> void:
	# 大きな騒音（銃声・爆発・挑発アラーム）で覚醒
	var loudest_pos := Vector2.ZERO
	var loudest_s := 0.0
	for ne in grid.noise_events:
		if ne["strength"] >= 0.62 and u["pos"].distance_to(ne["pos"]) < ne["radius"] * 1.15:
			if ne["strength"] > loudest_s:
				loudest_s = ne["strength"]
				loudest_pos = ne["pos"]

	if loudest_s >= 0.62:
		u["active"] = true
		u["target_pos"] = loudest_pos

	if not u["active"]:
		u["vel"] = u["vel"].lerp(Vector2.ZERO, clampf(dt * 6.0, 0.0, 1.0))
		return

	# 最も近い人間を優先目標にする
	var target_unit = null
	var best_d := 9999.0
	for other in units:
		if other["team"] == "human":
			var d: float = u["pos"].distance_to(other["pos"])
			if d < best_d:
				best_d = d
				target_unit = other

	if target_unit != null and (best_d < 360.0 or u["pos"].distance_to(u["target_pos"]) < 36.0):
		u["target_pos"] = target_unit["pos"]

	# 殴り飛ばし攻撃
	if target_unit != null and best_d < 30.0 and u["attack_cd"] <= 0.0:
		var push: Vector2 = (target_unit["pos"] - u["pos"]).normalized()
		_damage_unit(target_unit, 52.0, push)
		target_unit["vel"] += push * 260.0
		vfx.add_screen_shake(4.5)
		u["attack_cd"] = 0.72
		return

	# 直線突進＋立ち塞がる壁を豪快に粉砕
	var dir_to: Vector2 = (u["target_pos"] - u["pos"]).normalized()
	if dir_to.length() > 0.01:
		u["facing"] = lerp_angle(u["facing"], dir_to.angle(), clampf(dt * 5.0, 0.0, 1.0))
		var probe: Vector2 = u["pos"] + dir_to * (u["radius"] + 12.0)
		var pc: Vector2i = grid.world_to_cell(probe)
		if grid.is_solid_for_move(pc.x, pc.y) and not grid.is_border(pc.x, pc.y):
			if u["attack_cd"] <= 0.0:
				grid.damage_tile(pc.x, pc.y, 130.0, probe, false)
				vfx.add_screen_shake(5.5)
				vfx.spawn_sparks(probe, -dir_to, 8, Color(0.95, 0.75, 0.45))
				u["attack_cd"] = 0.55
			u["vel"] = u["vel"].lerp(Vector2.ZERO, clampf(dt * 8.0, 0.0, 1.0))
		else:
			u["vel"] = u["vel"].lerp(dir_to * u["speed"], clampf(dt * 5.0, 0.0, 1.0))


func _follow_path(u: Dictionary, move_speed: float, dt: float, open_doors: bool) -> void:
	if u["path"].is_empty():
		u["vel"] = u["vel"].lerp(Vector2.ZERO, clampf(dt * 6.0, 0.0, 1.0))
		return
	var next_pt: Vector2 = u["path"][0]
	var diff := next_pt - u["pos"]
	if diff.length() < 12.0:
		u["path"].remove_at(0)
		return
	var dir := diff.normalized()
	if open_doors:
		var ahead: Vector2i = grid.world_to_cell(u["pos"] + dir * 20.0)
		if grid.get_tile(ahead.x, ahead.y) == grid.Tile.DOOR_CLOSED:
			grid.open_door_cell(ahead.x, ahead.y)
	u["facing"] = lerp_angle(u["facing"], dir.angle(), clampf(dt * 8.0, 0.0, 1.0))
	u["vel"] = u["vel"].lerp(dir * move_speed, clampf(dt * 7.0, 0.0, 1.0))


func _apply_velocity_and_collide(u: Dictionary, dt: float) -> void:
	var r: float = u["radius"]
	var cur: Vector2 = u["pos"]

	var try_x := Vector2(cur.x + u["vel"].x * dt, cur.y)
	if not _collides_world(try_x, r):
		cur.x = try_x.x
	else:
		u["vel"].x = 0.0

	var try_y := Vector2(cur.x, cur.y + u["vel"].y * dt)
	if not _collides_world(try_y, r):
		cur.y = try_y.y
	else:
		u["vel"].y = 0.0

	u["pos"] = cur


func _collides_world(pos: Vector2, r: float) -> bool:
	var offsets := [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]
	for off in offsets:
		var c: Vector2i = grid.world_to_cell(pos + off)
		if grid.is_solid_for_move(c.x, c.y):
			return true
	return false


func _draw() -> void:
	# 移動指示マーカー
	if order_marker_ttl > 0.0:
		var a := clampf(order_marker_ttl / 1.4, 0.0, 1.0)
		draw_arc(order_marker_pos, 18.0 * (1.2 - a * 0.4), 0.0, TAU, 24, Color(0.3, 0.85, 1.0, a), 2.5)

	# 死体
	for c in corpses:
		var col := Color(0.22, 0.28, 0.36, 0.7) if c["team"] == "human" else Color(0.25, 0.16, 0.2, 0.7)
		draw_circle(c["pos"], c["radius"] * 0.85, col)
		draw_line(c["pos"] - Vector2(5, 5), c["pos"] + Vector2(5, 5), Color(0.65, 0.1, 0.1), 2.0)
		draw_line(c["pos"] + Vector2(-5, 5), c["pos"] + Vector2(5, -5), Color(0.65, 0.1, 0.1), 2.0)

	# 認知汚染サイキック線
	for t in psychic_tethers:
		draw_line(t["from"], t["to"], Color(0.75, 0.25, 1.0, 0.45), 2.0)

	# 生存ユニット
	for u in units:
		var p: Vector2 = u["pos"]
		var r: float = u["radius"]
		var fwd := Vector2.from_angle(u["facing"])

		match u["type"]:
			"guard":
				var body := Color(0.25, 0.55, 0.92) if u["panic_mode"] == "none" else Color(0.95, 0.78, 0.18)
				draw_circle(p, r, body)
				draw_circle(p, r, Color(0.1, 0.15, 0.25), false, 1.8)
				draw_line(p, p + fwd * 15.0, Color(0.15, 0.16, 0.18), 3.0)
			"mtf":
				var body := Color(0.16, 0.72, 0.65) if u["panic_mode"] == "none" else Color(0.95, 0.78, 0.18)
				_draw_ngon(p, r, 8, u["facing"], body)
				draw_line(p, p + fwd * 17.0, Color(0.12, 0.14, 0.16), 3.8)
			"dark_stalker":
				var pts := PackedVector2Array([
					p + fwd * (r * 1.4),
					p + Vector2(-fwd.y, fwd.x) * (r * 0.85),
					p - fwd * (r * 1.1),
					p + Vector2(fwd.y, -fwd.x) * (r * 0.85),
				])
				var col := Color(0.08, 0.04, 0.08) if u["active"] else Color(0.22, 0.22, 0.26)
				draw_colored_polygon(pts, col)
				draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0.85, 0.15, 0.2), 1.8)
			"cognito":
				var s := 1.0 + 0.14 * sin(u["pulse"] * 5.0)
				_draw_ngon(p, r * s, 5, u["pulse"], Color(0.45, 0.1, 0.65))
				draw_arc(p, r * 1.35 * s, 0.0, TAU, 20, Color(0.85, 0.4, 1.0, 0.8), 2.0)
				draw_circle(p, 4.0, Color(1.0, 0.85, 1.0))
			"juggernaut":
				var col := Color(0.68, 0.22, 0.15) if u["active"] else Color(0.42, 0.24, 0.20)
				_draw_ngon(p, r, 6, u["facing"], col)
				draw_line(p + fwd * (r * 0.4), p + fwd * (r * 1.25), Color(0.95, 0.65, 0.2), 4.0)

		# HPバー（負傷時のみ表示）
		if u["hp"] < u["max_hp"]:
			var bw := r * 2.2
			var bp := p + Vector2(-bw * 0.5, -r - 8.0)
			draw_rect(Rect2(bp, Vector2(bw, 3.5)), Color(0.1, 0.1, 0.1, 0.85))
			draw_rect(Rect2(bp, Vector2(bw * clampf(u["hp"] / u["max_hp"], 0.0, 1.0), 3.5)), Color(0.9, 0.2, 0.2))

		# パニック・正気度低下バー（人間のみ）
		if u["team"] == "human" and u["sanity"] < 95.0:
			var bw := r * 2.0
			var bp := p + Vector2(-bw * 0.5, r + 5.0)
			var scol := Color(0.78, 0.3, 1.0) if u["panic_mode"] == "none" else Color(1.0, 0.85, 0.15)
			draw_rect(Rect2(bp, Vector2(bw * clampf(u["sanity"] / 100.0, 0.0, 1.0), 2.8)), scol)


func _draw_ngon(center: Vector2, rad: float, sides: int, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(sides):
		var a := rot + TAU * float(i) / float(sides)
		pts.append(center + Vector2.from_angle(a) * rad)
	draw_colored_polygon(pts, col)