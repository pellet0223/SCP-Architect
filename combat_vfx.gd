extends Node2D

var grid = null
var entities = null

# 動的オブジェクト
var bullets: Array = []
var grenades: Array = []
var c4_list: Array = []
var particles: Array = []
var shockwaves: Array = []
var moving_casings: Array = []
var flash_lights: Array = []
var alarm_pings: Array = []

# 永続デカール（FIFO上限付き）
var scorch_decals: Array = []
var blood_decals: Array = []
var glass_decals: Array = []
var rubble_decals: Array = []
var settled_casings: Array = []

var screen_shake := 0.0

var decal_layer: Node2D
var darkness_layer: Node2D
var light_layer: Node2D


func setup(p_grid, p_entities) -> void:
	grid = p_grid
	entities = p_entities

	decal_layer = _create_sublayer(1, false, _draw_decals)
	darkness_layer = _create_sublayer(4, false, _draw_darkness)
	light_layer = _create_sublayer(5, true, _draw_lights)


func _create_sublayer(z_ord: int, additive: bool, draw_cb: Callable) -> Node2D:
	var n := _DrawProxy.new()
	n.z_index = z_ord
	n.draw_callback = draw_cb
	if additive:
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		n.material = mat
	add_child(n)
	return n


func clear_all() -> void:
	bullets.clear()
	grenades.clear()
	c4_list.clear()
	particles.clear()
	shockwaves.clear()
	moving_casings.clear()
	flash_lights.clear()
	alarm_pings.clear()
	scorch_decals.clear()
	blood_decals.clear()
	glass_decals.clear()
	rubble_decals.clear()
	settled_casings.clear()
	screen_shake = 0.0
	_redraw_all()


func add_screen_shake(amount: float) -> void:
	screen_shake = clampf(screen_shake + amount, 0.0, 26.0)


func spawn_bullet(pos: Vector2, dir: Vector2, speed: float, damage: float, penetration: float, ricochets: int, color: Color, owner_id: int, is_shrapnel: bool = false) -> void:
	var n_dir := dir.normalized()
	bullets.append({
		"pos": pos,
		"prev": pos,
		"vel": n_dir * speed,
		"damage": damage,
		"penetration": penetration,
		"ricochets": ricochets,
		"color": color,
		"owner_id": owner_id,
		"age": 0.0,
		"ttl": 0.9 if is_shrapnel else 1.4,
		"is_shrapnel": is_shrapnel,
	})


func spawn_muzzle_flash(pos: Vector2, dir: Vector2, radius: float = 165.0) -> void:
	flash_lights.append({
		"pos": pos,
		"radius": radius,
		"color": Color(1.0, 0.78, 0.35, 0.85),
		"ttl": 0.065,
		"max_ttl": 0.065,
	})
	for _i in range(4):
		var a := dir.angle() + randf_range(-0.45, 0.45)
		particles.append({
			"pos": pos,
			"vel": Vector2.from_angle(a) * randf_range(90.0, 220.0),
			"size": randf_range(2.0, 4.0),
			"color": Color(1.0, 0.85, 0.35),
			"ttl": randf_range(0.05, 0.12),
			"max_ttl": 0.12,
			"drag": 6.0,
		})
	spawn_casing(pos, dir)
	add_screen_shake(0.9)


func spawn_casing(pos: Vector2, fire_dir: Vector2) -> void:
	var eject := Vector2(-fire_dir.y, fire_dir.x).normalized()
	var a := eject.angle() + randf_range(-0.5, 0.5)
	moving_casings.append({
		"pos": pos,
		"vel": Vector2.from_angle(a) * randf_range(45.0, 95.0),
		"rot": randf_range(0.0, TAU),
		"spin": randf_range(-14.0, 14.0),
		"ttl": randf_range(0.25, 0.45),
	})


func spawn_sparks(pos: Vector2, normal: Vector2, count: int = 7, color: Color = Color(1.0, 0.82, 0.3)) -> void:
	var base_a := normal.angle()
	for _i in range(count):
		var a := base_a + randf_range(-1.1, 1.1)
		particles.append({
			"pos": pos,
			"vel": Vector2.from_angle(a) * randf_range(80.0, 260.0),
			"size": randf_range(1.8, 3.2),
			"color": color,
			"ttl": randf_range(0.12, 0.28),
			"max_ttl": 0.28,
			"drag": 4.5,
		})


func spawn_glass_shatter(pos: Vector2) -> void:
	for _i in range(14):
		var a := randf_range(0.0, TAU)
		particles.append({
			"pos": pos + Vector2(randf_range(-8, 8), randf_range(-8, 8)),
			"vel": Vector2.from_angle(a) * randf_range(50.0, 190.0),
			"size": randf_range(2.0, 4.5),
			"color": Color(0.72, 0.94, 1.0),
			"ttl": randf_range(0.18, 0.42),
			"max_ttl": 0.42,
			"drag": 4.0,
		})
	for _i in range(10):
		_push_capped(glass_decals, {
			"pos": pos + Vector2(randf_range(-18, 18), randf_range(-18, 18)),
			"size": randf_range(2.0, 4.8),
			"rot": randf_range(0.0, TAU),
		}, 900)
	decal_layer.queue_redraw()


func spawn_wall_debris(pos: Vector2, color: Color = Color(0.45, 0.45, 0.48)) -> void:
	for _i in range(14):
		var a := randf_range(0.0, TAU)
		particles.append({
			"pos": pos + Vector2(randf_range(-10, 10), randf_range(-10, 10)),
			"vel": Vector2.from_angle(a) * randf_range(40.0, 180.0),
			"size": randf_range(3.0, 6.0),
			"color": color,
			"ttl": randf_range(0.22, 0.5),
			"max_ttl": 0.5,
			"drag": 4.2,
		})
	for _i in range(8):
		_push_capped(rubble_decals, {
			"pos": pos + Vector2(randf_range(-20, 20), randf_range(-20, 20)),
			"w": randf_range(3.0, 7.5),
			"h": randf_range(2.5, 6.0),
			"color": color.darkened(randf_range(0.0, 0.25)),
		}, 800)
	decal_layer.queue_redraw()


func spawn_blood(pos: Vector2, hit_dir: Vector2, color: Color = Color(0.58, 0.05, 0.06), count: int = 5) -> void:
	var base_a := hit_dir.angle()
	for _i in range(count):
		var a := base_a + randf_range(-0.8, 0.8)
		var dist := randf_range(4.0, 26.0)
		_push_capped(blood_decals, {
			"pos": pos + Vector2.from_angle(a) * dist,
			"r": randf_range(2.2, 6.5),
			"color": color,
		}, 1200)
		particles.append({
			"pos": pos,
			"vel": Vector2.from_angle(a) * randf_range(50.0, 150.0),
			"size": randf_range(2.0, 3.8),
			"color": color.lightened(0.15),
			"ttl": randf_range(0.12, 0.25),
			"max_ttl": 0.25,
			"drag": 6.0,
		})
	decal_layer.queue_redraw()


func spawn_grenade(from_pos: Vector2, target_pos: Vector2) -> void:
	var vel := (target_pos - from_pos) * 1.9
	if vel.length() > 360.0:
		vel = vel.normalized() * 360.0
	grenades.append({
		"pos": from_pos,
		"vel": vel,
		"fuse": 1.35,
	})


func plant_c4(pos: Vector2) -> void:
	if c4_list.size() >= 10:
		c4_list.remove_at(0)
	c4_list.append({
		"pos": pos,
		"blink": 0.0,
	})


func detonate_all_c4() -> int:
	var count := c4_list.size()
	if count == 0:
		return 0
	var copy := c4_list.duplicate()
	c4_list.clear()
	for item in copy:
		explode(item["pos"], 220.0, 7, 34, true)
	return count


func spawn_alarm_ping(pos: Vector2) -> void:
	alarm_pings.append({
		"pos": pos,
		"r": 8.0,
		"max_r": 360.0,
		"ttl": 0.9,
		"max_ttl": 0.9,
	})
	grid.emit_noise(pos, 640.0, 1.0)


func explode(pos: Vector2, power: float = 145.0, blast_tiles: int = 6, shrapnel_count: int = 26, is_c4: bool = false) -> void:
	# 1. 爆風過圧伝播（壁破壊・密室ブースト・煙生成）
	var blast_cells: Array = grid.trigger_blast_wave(pos, power, blast_tiles)

	# 2. ユニットへ爆風ダメージ＆吹き飛ばし
	if entities != null:
		entities.apply_blast_damage(blast_cells, pos, power)

	# 3. 物理破片（跳弾・ガラス貫通あり）
	for i in range(shrapnel_count):
		var a := (TAU * float(i) / float(shrapnel_count)) + randf_range(-0.12, 0.12)
		spawn_bullet(
			pos,
			Vector2.from_angle(a),
			randf_range(560.0, 820.0),
			randf_range(16.0, 28.0) * (1.35 if is_c4 else 1.0),
			20.0 if is_c4 else 12.0,
			2,
			Color(1.0, 0.72, 0.25),
			-1,
			true
		)

	# 4. 爆発閃光ライト（2D壁影つき）
	flash_lights.append({
		"pos": pos,
		"radius": 420.0 if is_c4 else 330.0,
		"color": Color(1.0, 0.62, 0.18, 1.0),
		"ttl": 0.24,
		"max_ttl": 0.24,
	})

	# 5. 衝撃波リングと炎パーティクル
	shockwaves.append({
		"pos": pos,
		"r": 10.0,
		"max_r": 210.0 if is_c4 else 155.0,
		"ttl": 0.28,
		"max_ttl": 0.28,
		"color": Color(1.0, 0.85, 0.55),
	})
	for _i in range(36 if is_c4 else 24):
		var a := randf_range(0.0, TAU)
		var spd := randf_range(60.0, 290.0 if is_c4 else 220.0)
		var is_smoke := randf() < 0.35
		particles.append({
			"pos": pos + Vector2(randf_range(-8, 8), randf_range(-8, 8)),
			"vel": Vector2.from_angle(a) * spd,
			"size": randf_range(6.0, 15.0) if is_smoke else randf_range(4.0, 11.0),
			"color": Color(0.22, 0.22, 0.24, 0.8) if is_smoke else Color(1.0, randf_range(0.35, 0.78), 0.12),
			"ttl": randf_range(0.45, 0.95) if is_smoke else randf_range(0.16, 0.38),
			"max_ttl": 0.95 if is_smoke else 0.38,
			"drag": 2.8 if is_smoke else 3.8,
		})

	# 6. 永続焦げ跡デカール
	_push_capped(scorch_decals, {
		"pos": pos,
		"r": randf_range(34.0, 48.0) if is_c4 else randf_range(24.0, 34.0),
	}, 260)
	decal_layer.queue_redraw()
	add_screen_shake(18.0 if is_c4 else 12.0)


func _push_capped(arr: Array, item: Dictionary, cap: int) -> void:
	if arr.size() >= cap:
		arr.remove_at(0)
	arr.append(item)


func step(dt: float) -> void:
	if screen_shake > 0.0:
		screen_shake = maxf(0.0, screen_shake - dt * 36.0)

	if dt <= 0.0:
		light_layer.queue_redraw()
		darkness_layer.queue_redraw()
		return

	_step_bullets(dt)
	_step_grenades(dt)
	_step_particles(dt)
	_step_casings(dt)

	for item in c4_list:
		item["blink"] += dt * 7.0

	for i in range(flash_lights.size() - 1, -1, -1):
		flash_lights[i]["ttl"] -= dt
		if flash_lights[i]["ttl"] <= 0.0:
			flash_lights.remove_at(i)

	for i in range(shockwaves.size() - 1, -1, -1):
		shockwaves[i]["ttl"] -= dt
		var t := 1.0 - (shockwaves[i]["ttl"] / shockwaves[i]["max_ttl"])
		shockwaves[i]["r"] = lerpf(10.0, shockwaves[i]["max_r"], clampf(t, 0.0, 1.0))
		if shockwaves[i]["ttl"] <= 0.0:
			shockwaves.remove_at(i)

	for i in range(alarm_pings.size() - 1, -1, -1):
		alarm_pings[i]["ttl"] -= dt
		var t := 1.0 - (alarm_pings[i]["ttl"] / alarm_pings[i]["max_ttl"])
		alarm_pings[i]["r"] = lerpf(8.0, alarm_pings[i]["max_r"], clampf(t, 0.0, 1.0))
		if alarm_pings[i]["ttl"] <= 0.0:
			alarm_pings.remove_at(i)

	_redraw_all()


func _redraw_all() -> void:
	queue_redraw()
	if darkness_layer != null:
		darkness_layer.queue_redraw()
	if light_layer != null:
		light_layer.queue_redraw()


func _step_bullets(dt: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b = bullets[i]
		b["age"] += dt
		b["ttl"] -= dt
		if b["ttl"] <= 0.0:
			bullets.remove_at(i)
			continue

		var old_pos: Vector2 = b["pos"]
		var new_pos: Vector2 = old_pos + b["vel"] * dt
		b["prev"] = old_pos

		# 1. 壁・ガラス・ドアとの衝突判定
		var tile_hit: Dictionary = grid.raycast_grid(old_pos, new_pos, true)
		var seg_end: Vector2 = tile_hit["pos"] if tile_hit["hit"] else new_pos

		# 2. ユニットとの衝突判定（手前側を優先）
		if entities != null:
			var ent_hit: Dictionary = entities.check_bullet_hit(old_pos, seg_end, b)
			if ent_hit["hit"]:
				if ent_hit["ricochet"] and b["ricochets"] > 0:
					b["ricochets"] -= 1
					var normal: Vector2 = ent_hit["normal"]
					var reflected: Vector2 = b["vel"].bounce(normal).rotated(randf_range(-0.22, 0.22)) * 0.78
					b["pos"] = ent_hit["pos"] + normal * 3.0
					b["vel"] = reflected
					b["damage"] *= 0.75
					b["owner_id"] = -1 # 跳弾は撃った本人にも当たる
					spawn_sparks(ent_hit["pos"], normal, 7, Color(1.0, 0.85, 0.35))
					continue
				else:
					bullets.remove_at(i)
					continue

		# 3. タイル命中処理（貫通・跳弾・破壊）
		if tile_hit["hit"]:
			var c: Vector2i = tile_hit["cell"]
			var normal: Vector2 = tile_hit["normal"]
			var armor: float = grid.get_tile_armor(c.x, c.y)
			grid.damage_tile(c.x, c.y, b["damage"], tile_hit["pos"], false)

			var dir: Vector2 = b["vel"].normalized()
			var grazing: float = absf(dir.dot(normal))

			# 貫通判定（ガラスや薄い壁を撃ち抜いて隣の収容室へ流れ弾が飛ぶ）
			if b["penetration"] > armor and not grid.is_border(c.x, c.y):
				b["pos"] = tile_hit["pos"] + dir * 8.0
				b["damage"] *= 0.68
				b["penetration"] -= armor * 0.8
				b["vel"] *= 0.82
				spawn_sparks(tile_hit["pos"], normal, 4, Color(0.85, 0.9, 1.0))
			# 斜め角度なら跳弾
			elif b["ricochets"] > 0 and grazing < 0.62:
				b["ricochets"] -= 1
				b["pos"] = tile_hit["pos"] + normal * 3.0
				b["vel"] = b["vel"].bounce(normal).rotated(randf_range(-0.15, 0.15)) * 0.72
				b["damage"] *= 0.7
				b["owner_id"] = -1
				spawn_sparks(tile_hit["pos"], normal, 6, Color(1.0, 0.78, 0.25))
			else:
				spawn_sparks(tile_hit["pos"], normal, 5, Color(0.95, 0.8, 0.45))
				bullets.remove_at(i)
			continue

		# 流れ弾が天井照明の近くを通ると低確率で割る
		if randf() < 0.08:
			grid.damage_lights_near(new_pos, 10.0, b["damage"] * 0.5)

		b["pos"] = new_pos


func _step_grenades(dt: float) -> void:
	for i in range(grenades.size() - 1, -1, -1):
		var g = grenades[i]
		g["fuse"] -= dt
		var old_pos: Vector2 = g["pos"]
		var next_pos: Vector2 = old_pos + g["vel"] * dt
		var hit: Dictionary = grid.raycast_grid(old_pos, next_pos, true)
		if hit["hit"]:
			g["vel"] = g["vel"].bounce(hit["normal"]) * 0.48
			g["pos"] = hit["pos"] + hit["normal"] * 3.0
		else:
			g["pos"] = next_pos
		g["vel"] = g["vel"].lerp(Vector2.ZERO, clampf(dt * 3.2, 0.0, 1.0))

		if g["fuse"] <= 0.0:
			var p: Vector2 = g["pos"]
			grenades.remove_at(i)
			explode(p, 150.0, 6, 26, false)


func _step_particles(dt: float) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var p = particles[i]
		p["ttl"] -= dt
		if p["ttl"] <= 0.0:
			particles.remove_at(i)
			continue
		p["pos"] += p["vel"] * dt
		p["vel"] = p["vel"].lerp(Vector2.ZERO, clampf(dt * p["drag"], 0.0, 1.0))


func _step_casings(dt: float) -> void:
	var added_decal := false
	for i in range(moving_casings.size() - 1, -1, -1):
		var c = moving_casings[i]
		c["ttl"] -= dt
		var next_p: Vector2 = c["pos"] + c["vel"] * dt
		var cell: Vector2i = grid.world_to_cell(next_p)
		if grid.is_solid_for_move(cell.x, cell.y):
			c["vel"] *= -0.4
		else:
			c["pos"] = next_p
		c["vel"] = c["vel"].lerp(Vector2.ZERO, clampf(dt * 5.0, 0.0, 1.0))
		c["rot"] += c["spin"] * dt
		if c["ttl"] <= 0.0:
			_push_capped(settled_casings, {"pos": c["pos"], "rot": c["rot"]}, 1400)
			moving_casings.remove_at(i)
			added_decal = true
	if added_decal:
		decal_layer.queue_redraw()


func _draw() -> void:
	# 設置済みC4
	for item in c4_list:
		var p: Vector2 = item["pos"]
		draw_rect(Rect2(p - Vector2(6, 4), Vector2(12, 8)), Color(0.25, 0.28, 0.22))
		var blink_on := sin(item["blink"]) > 0.0
		draw_circle(p, 2.5, Color(1.0, 0.15, 0.15) if blink_on else Color(0.4, 0.05, 0.05))

	# 投擲中の手榴弾
	for g in grenades:
		var p: Vector2 = g["pos"]
		draw_circle(p, 5.0, Color(0.22, 0.35, 0.2))
		var blink := fmod(g["fuse"] * 12.0, 1.0) < 0.5
		if blink:
			draw_circle(p, 2.5, Color(1.0, 0.2, 0.15))

	# 飛翔中の薬莢
	for c in moving_casings:
		var d := Vector2.from_angle(c["rot"]) * 2.5
		draw_line(c["pos"] - d, c["pos"] + d, Color(0.95, 0.8, 0.3), 1.8)

	# 弾丸＆トレーサー
	for b in bullets:
		var tail: Vector2 = b["pos"] - b["vel"].normalized() * (14.0 if not b["is_shrapnel"] else 9.0)
		draw_line(tail, b["pos"], Color(b["color"].r, b["color"].g, b["color"].b, 0.45), 3.0)
		draw_line(b["prev"], b["pos"], b["color"], 2.0)

	# パーティクル
	for p in particles:
		var a := clampf(p["ttl"] / p["max_ttl"], 0.0, 1.0)
		var col: Color = p["color"]
		draw_circle(p["pos"], p["size"] * (0.5 + 0.5 * a), Color(col.r, col.g, col.b, col.a * a))

	# 衝撃波
	for s in shockwaves:
		var a := clampf(s["ttl"] / s["max_ttl"], 0.0, 1.0)
		var col: Color = s["color"]
		draw_arc(s["pos"], s["r"], 0.0, TAU, 36, Color(col.r, col.g, col.b, a * 0.85), 3.5 * a + 1.0)

	# 挑発アラーム波紋
	for ap in alarm_pings:
		var a := clampf(ap["ttl"] / ap["max_ttl"], 0.0, 1.0)
		draw_arc(ap["pos"], ap["r"], 0.0, TAU, 40, Color(1.0, 0.25, 0.25, a * 0.9), 3.0)


func _draw_decals(canvas: Node2D) -> void:
	for s in scorch_decals:
		canvas.draw_circle(s["pos"], s["r"], Color(0.04, 0.04, 0.045, 0.65))
		canvas.draw_circle(s["pos"], s["r"] * 0.55, Color(0.02, 0.02, 0.02, 0.78))

	for b in blood_decals:
		canvas.draw_circle(b["pos"], b["r"], b["color"])

	for r in rubble_decals:
		canvas.draw_rect(Rect2(r["pos"], Vector2(r["w"], r["h"])), r["color"])

	for g in glass_decals:
		var d := Vector2.from_angle(g["rot"]) * g["size"]
		canvas.draw_line(g["pos"] - d, g["pos"] + d, Color(0.75, 0.95, 1.0, 0.75), 1.6)

	for c in settled_casings:
		var d := Vector2.from_angle(c["rot"]) * 2.2
		canvas.draw_line(c["pos"] - d, c["pos"] + d, Color(0.85, 0.72, 0.25, 0.9), 1.5)


func _draw_darkness(canvas: Node2D) -> void:
	if grid == null:
		return
	var ts: float = grid.TILE_SIZE
	for y in range(grid.HEIGHT):
		for x in range(grid.WIDTH):
			var l: float = grid.light_level[grid.idx(x, y)]
			var dark := clampf(0.86 - l * 0.86, 0.0, 0.86)
			if dark > 0.02:
				canvas.draw_rect(Rect2(x * ts, y * ts, ts, ts), Color(0.02, 0.025, 0.045, dark))


func _draw_lights(canvas: Node2D) -> void:
	if grid == null:
		return

	# 1. 天井照明の2Dレイキャスト光
	if grid.main_power_on:
		for l in grid.lights:
			if not l["alive"]:
				continue
			var mult := 0.35 if l["flicker"] > 0.0 else 1.0
			_draw_raycast_fan(canvas, l["pos"], 0.0, TAU, l["radius"] * 0.88, 36, Color(0.32, 0.30, 0.24, 0.55 * mult))

	# 2. 警備員・MTFのフラッシュライト（壁の影を落とす）
	if entities != null:
		for fl in entities.get_flashlights():
			_draw_raycast_fan(canvas, fl["pos"], fl["angle"] - fl["fov"] * 0.5, fl["fov"], fl["range"], 22, Color(0.68, 0.74, 0.82, 0.72))

	# 3. マズルフラッシュ・爆発閃光（壁の影を落とす）
	for f in flash_lights:
		var ratio := clampf(f["ttl"] / f["max_ttl"], 0.0, 1.0)
		var col: Color = f["color"]
		_draw_raycast_fan(canvas, f["pos"], 0.0, TAU, f["radius"], 44, Color(col.r, col.g, col.b, col.a * ratio))

	# 4. 暗闇で光るアノマリーの目・オーラ
	if entities != null:
		for g in entities.get_glowing_eyes():
			canvas.draw_circle(g["pos"], g["r"], g["color"])


func _draw_raycast_fan(canvas: Node2D, origin: Vector2, start_angle: float, arc_angle: float, radius: float, rays: int, center_col: Color) -> void:
	var edge_col := Color(center_col.r, center_col.g, center_col.b, 0.0)
	var uvs := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var prev_pt: Vector2 = grid.raycast_light(origin, start_angle, radius)
	var step_a := arc_angle / float(rays)

	for i in range(1, rays + 1):
		var a := start_angle + step_a * float(i)
		var cur_pt: Vector2 = grid.raycast_light(origin, a, radius)
		canvas.draw_primitive(
			PackedVector2Array([origin, prev_pt, cur_pt]),
			PackedColorArray([center_col, edge_col, edge_col]),
			uvs
		)
		prev_pt = cur_pt


class _DrawProxy extends Node2D:
	var draw_callback: Callable
	func _draw() -> void:
		if draw_callback.is_valid():
			draw_callback.call(self)