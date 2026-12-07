extends Node2D

const TILE_SIZE := 32.0
const WIDTH := 42
const HEIGHT := 26

enum Tile {
	FLOOR = 0,
	WALL = 1,
	REINFORCED_WALL = 2,
	GLASS = 3,
	DOOR_CLOSED = 4,
	DOOR_OPEN = 5,
	GENERATOR = 6,
	RUBBLE = 7,
}

var tiles := PackedInt32Array()
var hp := PackedFloat32Array()
var max_hp := PackedFloat32Array()
var smoke := PackedFloat32Array()
var smoke_next := PackedFloat32Array()
var light_level := PackedFloat32Array()
var blast_flash := PackedFloat32Array()

var lights: Array = []
var noise_events: Array = []
var main_power_on := true
var generators_alive := 0

var vfx = null
var _light_dirty := true
var _smoke_timer := 0.0
var _light_timer := 0.0


func _init() -> void:
	var total := WIDTH * HEIGHT
	tiles.resize(total)
	hp.resize(total)
	max_hp.resize(total)
	smoke.resize(total)
	smoke_next.resize(total)
	light_level.resize(total)
	blast_flash.resize(total)


func build_facility() -> void:
	main_power_on = true
	lights.clear()
	noise_events.clear()

	for i in range(WIDTH * HEIGHT):
		tiles[i] = Tile.FLOOR
		hp[i] = 0.0
		max_hp[i] = 0.0
		smoke[i] = 0.0
		smoke_next[i] = 0.0
		light_level[i] = 0.0
		blast_flash[i] = 0.0

	# 外周（破壊不可の補強壁）
	for x in range(WIDTH):
		_set_tile(x, 0, Tile.REINFORCED_WALL)
		_set_tile(x, HEIGHT - 1, Tile.REINFORCED_WALL)
	for y in range(HEIGHT):
		_set_tile(0, y, Tile.REINFORCED_WALL)
		_set_tile(WIDTH - 1, y, Tile.REINFORCED_WALL)

	# --- 左上: 暗闇活性型 (Dark Stalker) 収容室 (x: 1..14, y: 1..10) ---
	_fill_rect_border(1, 1, 14, 10, Tile.WALL)
	# 中央廊下側を強化ガラス張りにする（流れ弾で割れやすい設計）
	for x in range(3, 12):
		_set_tile(x, 10, Tile.GLASS)
	_set_tile(14, 5, Tile.GLASS)
	_set_tile(14, 6, Tile.GLASS)
	_set_tile(12, 10, Tile.DOOR_CLOSED)
	_add_light(5, 5, 240.0)
	_add_light(10, 5, 240.0)

	# --- 右上: 認知汚染型 (Cognito Hazard) 収容室 (x: 27..40, y: 1..10) ---
	# 不透明なコンクリート壁＋鋼鉄ドアで視線を完全遮断
	_fill_rect_border(27, 1, 40, 10, Tile.WALL)
	_set_tile(27, 5, Tile.DOOR_CLOSED)
	_set_tile(33, 10, Tile.DOOR_CLOSED)
	_add_light(33, 5, 230.0)

	# --- 中央上: 警備監視室 (x: 15..26, y: 1..9) ---
	_fill_rect_border(15, 1, 26, 9, Tile.WALL)
	_set_tile(18, 9, Tile.GLASS)
	_set_tile(19, 9, Tile.GLASS)
	_set_tile(22, 9, Tile.GLASS)
	_set_tile(23, 9, Tile.GLASS)
	_set_tile(20, 9, Tile.DOOR_OPEN)
	_set_tile(21, 9, Tile.DOOR_OPEN)
	_add_light(20, 5, 260.0)

	# --- 左下: 主電源室 (x: 1..14, y: 16..24) ---
	_fill_rect_border(1, 16, 14, 24, Tile.WALL)
	for x in range(4, 11):
		_set_tile(x, 16, Tile.GLASS)
	_set_tile(12, 16, Tile.DOOR_CLOSED)
	_set_tile(5, 20, Tile.GENERATOR)
	_set_tile(9, 20, Tile.GENERATOR)
	_add_light(7, 20, 230.0)

	# --- 右下: 重装・物理突破型 (Juggernaut) 収容区画 (x: 27..40, y: 15..24) ---
	_fill_rect_border(27, 15, 40, 24, Tile.REINFORCED_WALL)
	_set_tile(27, 19, Tile.DOOR_CLOSED)
	_set_tile(33, 15, Tile.DOOR_CLOSED)
	_add_light(33, 19, 250.0)

	# --- 中央下: 武器庫・待機所 (x: 16..25, y: 17..24) ---
	_fill_rect_border(16, 17, 25, 24, Tile.WALL)
	_set_tile(20, 17, Tile.DOOR_OPEN)
	_set_tile(21, 17, Tile.DOOR_OPEN)
	_set_tile(18, 17, Tile.GLASS)
	_set_tile(23, 17, Tile.GLASS)
	_add_light(20, 20, 230.0)

	# --- 中央大廊下の照明＆遮蔽柱 ---
	_set_tile(15, 13, Tile.WALL)
	_set_tile(26, 13, Tile.WALL)
	_add_light(8, 13, 250.0)
	_add_light(20, 13, 270.0)
	_add_light(33, 13, 250.0)

	_recount_generators()
	_light_dirty = true
	recompute_lighting()
	queue_redraw()


func _fill_rect_border(x0: int, y0: int, x1: int, y1: int, t: int) -> void:
	for x in range(x0, x1 + 1):
		if not is_border(x, y0):
			_set_tile(x, y0, t)
		if not is_border(x, y1):
			_set_tile(x, y1, t)
	for y in range(y0, y1 + 1):
		if not is_border(x0, y):
			_set_tile(x0, y, t)
		if not is_border(x1, y):
			_set_tile(x1, y, t)


func _set_tile(cx: int, cy: int, t: int) -> void:
	if not in_bounds(cx, cy):
		return
	var i := idx(cx, cy)
	tiles[i] = t
	match t:
		Tile.WALL:
			hp[i] = 150.0
			max_hp[i] = 150.0
		Tile.REINFORCED_WALL:
			hp[i] = 360.0
			max_hp[i] = 360.0
		Tile.GLASS:
			hp[i] = 28.0
			max_hp[i] = 28.0
		Tile.DOOR_CLOSED, Tile.DOOR_OPEN:
			hp[i] = 85.0
			max_hp[i] = 85.0
		Tile.GENERATOR:
			hp[i] = 110.0
			max_hp[i] = 110.0
		_:
			hp[i] = 0.0
			max_hp[i] = 0.0


func _add_light(cx: int, cy: int, radius: float) -> void:
	lights.append({
		"cell": Vector2i(cx, cy),
		"pos": cell_to_world(Vector2i(cx, cy)),
		"hp": 25.0,
		"alive": true,
		"radius": radius,
		"flicker": 0.0,
	})


func _recount_generators() -> void:
	var count := 0
	for i in range(tiles.size()):
		if tiles[i] == Tile.GENERATOR:
			count += 1
	generators_alive = count
	if generators_alive <= 0:
		main_power_on = false


func is_border(cx: int, cy: int) -> bool:
	return cx <= 0 or cx >= WIDTH - 1 or cy <= 0 or cy >= HEIGHT - 1


func in_bounds(cx: int, cy: int) -> bool:
	return cx >= 0 and cx < WIDTH and cy >= 0 and cy < HEIGHT


func idx(cx: int, cy: int) -> int:
	return cy * WIDTH + cx


func world_to_cell(pos: Vector2) -> Vector2i:
	return Vector2i(
		clampi(int(floor(pos.x / TILE_SIZE)), 0, WIDTH - 1),
		clampi(int(floor(pos.y / TILE_SIZE)), 0, HEIGHT - 1)
	)


func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2((cell.x + 0.5) * TILE_SIZE, (cell.y + 0.5) * TILE_SIZE)


func get_tile(cx: int, cy: int) -> int:
	if not in_bounds(cx, cy):
		return Tile.REINFORCED_WALL
	return tiles[idx(cx, cy)]


func is_solid_for_move(cx: int, cy: int) -> bool:
	var t := get_tile(cx, cy)
	return t == Tile.WALL or t == Tile.REINFORCED_WALL or t == Tile.GLASS or t == Tile.DOOR_CLOSED or t == Tile.GENERATOR


func is_solid_for_bullet(cx: int, cy: int) -> bool:
	var t := get_tile(cx, cy)
	return t == Tile.WALL or t == Tile.REINFORCED_WALL or t == Tile.GLASS or t == Tile.DOOR_CLOSED or t == Tile.GENERATOR


func blocks_sight(cx: int, cy: int) -> bool:
	var t := get_tile(cx, cy)
	return t == Tile.WALL or t == Tile.REINFORCED_WALL or t == Tile.DOOR_CLOSED


func blocks_light(cx: int, cy: int) -> bool:
	var t := get_tile(cx, cy)
	return t == Tile.WALL or t == Tile.REINFORCED_WALL or t == Tile.DOOR_CLOSED


func get_tile_armor(cx: int, cy: int) -> float:
	match get_tile(cx, cy):
		Tile.WALL:
			return 16.0
		Tile.REINFORCED_WALL:
			return 36.0
		Tile.GLASS:
			return 2.0
		Tile.DOOR_CLOSED:
			return 10.0
		Tile.GENERATOR:
			return 6.0
		_:
			return 0.0


func get_light_at(pos: Vector2) -> float:
	var c := world_to_cell(pos)
	var base := light_level[idx(c.x, c.y)]
	# 煙が濃いと実質的な明るさも落ちる
	var sm := smoke[idx(c.x, c.y)]
	return clampf(base - sm * 0.35, 0.0, 1.0)


func get_smoke_at(pos: Vector2) -> float:
	var c := world_to_cell(pos)
	return smoke[idx(c.x, c.y)]


func add_smoke(pos: Vector2, amount: float, radius_tiles: int = 1) -> void:
	var center := world_to_cell(pos)
	for dy in range(-radius_tiles, radius_tiles + 1):
		for dx in range(-radius_tiles, radius_tiles + 1):
			var nx := center.x + dx
			var ny := center.y + dy
			if not in_bounds(nx, ny):
				continue
			if is_solid_for_move(nx, ny):
				continue
			var d := Vector2(dx, dy).length()
			if d <= float(radius_tiles) + 0.3:
				var falloff := 1.0 - (d / (float(radius_tiles) + 0.8))
				var i := idx(nx, ny)
				smoke[i] = clampf(smoke[i] + amount * falloff, 0.0, 1.0)


func emit_noise(pos: Vector2, radius: float, strength: float) -> void:
	noise_events.append({
		"pos": pos,
		"radius": radius,
		"strength": strength,
		"ttl": 1.2,
	})


func toggle_main_power() -> void:
	if generators_alive <= 0:
		main_power_on = false
	else:
		main_power_on = not main_power_on
	_light_dirty = true
	recompute_lighting()


func toggle_door_at(pos: Vector2) -> bool:
	var c := world_to_cell(pos)
	var best := Vector2i(-1, -1)
	var best_d := 56.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := c.x + dx
			var ny := c.y + dy
			if not in_bounds(nx, ny):
				continue
			var t := get_tile(nx, ny)
			if t == Tile.DOOR_CLOSED or t == Tile.DOOR_OPEN:
				var d := pos.distance_to(cell_to_world(Vector2i(nx, ny)))
				if d < best_d:
					best_d = d
					best = Vector2i(nx, ny)
	if best.x >= 0:
		var i := idx(best.x, best.y)
		if tiles[i] == Tile.DOOR_CLOSED:
			tiles[i] = Tile.DOOR_OPEN
		else:
			tiles[i] = Tile.DOOR_CLOSED
		_light_dirty = true
		recompute_lighting()
		emit_noise(cell_to_world(best), 140.0, 0.3)
		queue_redraw()
		return true
	return false


func open_door_cell(cx: int, cy: int) -> void:
	if not in_bounds(cx, cy):
		return
	var i := idx(cx, cy)
	if tiles[i] == Tile.DOOR_CLOSED:
		tiles[i] = Tile.DOOR_OPEN
		_light_dirty = true
		queue_redraw()


func short_circuit_near(pos: Vector2) -> bool:
	# まず最寄りの照明をチェック
	var best_idx := -1
	var best_d := 72.0
	for i in range(lights.size()):
		if not lights[i]["alive"]:
			continue
		var d := pos.distance_to(lights[i]["pos"])
		if d < best_d:
			best_d = d
			best_idx = i
	if best_idx >= 0:
		destroy_light(best_idx)
		return true

	# 次に最寄りの発電機をチェック
	var c := world_to_cell(pos)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := c.x + dx
			var ny := c.y + dy
			if in_bounds(nx, ny) and get_tile(nx, ny) == Tile.GENERATOR:
				damage_tile(nx, ny, 200.0, cell_to_world(Vector2i(nx, ny)), true)
				return true
	return false


func destroy_light(light_idx: int) -> void:
	if light_idx < 0 or light_idx >= lights.size():
		return
	var l = lights[light_idx]
	if not l["alive"]:
		return
	l["alive"] = false
	l["hp"] = 0.0
	_light_dirty = true
	recompute_lighting()
	if vfx != null:
		vfx.spawn_sparks(l["pos"], Vector2.DOWN, 14, Color(0.6, 0.9, 1.0))
		vfx.spawn_glass_shatter(l["pos"])
	emit_noise(l["pos"], 220.0, 0.55)
	add_smoke(l["pos"], 0.25, 1)
	queue_redraw()


func damage_lights_near(pos: Vector2, radius: float, dmg: float) -> void:
	for i in range(lights.size()):
		if not lights[i]["alive"]:
			continue
		if pos.distance_to(lights[i]["pos"]) <= radius:
			lights[i]["hp"] -= dmg
			lights[i]["flicker"] = 0.35
			if lights[i]["hp"] <= 0.0:
				destroy_light(i)


func damage_tile(cx: int, cy: int, dmg: float, hit_pos: Vector2, is_explosive: bool = false) -> bool:
	if not in_bounds(cx, cy) or is_border(cx, cy):
		return false
	var i := idx(cx, cy)
	var t := tiles[i]
	if t == Tile.FLOOR or t == Tile.RUBBLE or t == Tile.DOOR_OPEN:
		return false

	hp[i] -= dmg
	queue_redraw()

	if hp[i] <= 0.0:
		var center := cell_to_world(Vector2i(cx, cy))
		if t == Tile.GLASS:
			tiles[i] = Tile.FLOOR
			if vfx != null:
				vfx.spawn_glass_shatter(center)
			emit_noise(center, 240.0, 0.5)
		elif t == Tile.GENERATOR:
			tiles[i] = Tile.RUBBLE
			_recount_generators()
			if vfx != null:
				vfx.spawn_sparks(center, Vector2.UP, 24, Color(0.5, 0.85, 1.0))
				if not is_explosive:
					vfx.explode(center, 95.0, 4, 14, false)
		elif t == Tile.DOOR_CLOSED:
			tiles[i] = Tile.RUBBLE
			if vfx != null:
				vfx.spawn_wall_debris(center, Color(0.35, 0.42, 0.48))
				vfx.spawn_sparks(center, Vector2.UP, 10, Color(1.0, 0.75, 0.25))
		else:
			tiles[i] = Tile.RUBBLE
			if vfx != null:
				vfx.spawn_wall_debris(center, Color(0.45, 0.45, 0.48))
			add_smoke(center, 0.45, 1)
			emit_noise(center, 320.0, 0.75)

		hp[i] = 0.0
		_light_dirty = true
		recompute_lighting()
		return true

	# 未破壊の被弾表現
	if vfx != null and not is_explosive:
		if t == Tile.GLASS:
			vfx.spawn_sparks(hit_pos, Vector2.UP, 3, Color(0.75, 0.95, 1.0))
		elif t == Tile.GENERATOR:
			vfx.spawn_sparks(hit_pos, Vector2.UP, 6, Color(0.4, 0.85, 1.0))
	return false


# 爆風過圧シミュレーション（BFS伝播＋壁反射による密室威力ブースト）
func trigger_blast_wave(origin: Vector2, power: float, max_range_tiles: int) -> Array:
	var start := world_to_cell(origin)
	var visited := {}
	var queue: Array = []
	var result: Array = []

	var start_key := idx(start.x, start.y)
	visited[start_key] = power
	queue.append({"cell": start, "pressure": power, "dist": 0})

	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	while queue.size() > 0:
		var cur = queue.pop_front()
		var c: Vector2i = cur["cell"]
		var p: float = cur["pressure"]
		var d: int = cur["dist"]

		var blocked_neighbors := 0
		for dir in dirs:
			var nx := c.x + dir.x
			var ny := c.y + dir.y
			if not in_bounds(nx, ny):
				blocked_neighbors += 1
				continue
			if is_solid_for_move(nx, ny):
				blocked_neighbors += 1
				# 壁・ドア・ガラス・発電機に爆風ダメージ
				var wall_dmg := p * 1.15
				var destroyed := damage_tile(nx, ny, wall_dmg, cell_to_world(Vector2i(nx, ny)), true)
				if destroyed and d + 1 <= max_range_tiles:
					var nkey := idx(nx, ny)
					var next_p := p * 0.55
					if next_p > 12.0 and (not visited.has(nkey) or visited[nkey] < next_p):
						visited[nkey] = next_p
						queue.append({"cell": Vector2i(nx, ny), "pressure": next_p, "dist": d + 1})
			else:
				if d + 1 <= max_range_tiles:
					var nkey := idx(nx, ny)
					var next_p := p * 0.72
					if next_p > 10.0 and (not visited.has(nkey) or visited[nkey] < next_p):
						visited[nkey] = next_p
						queue.append({"cell": Vector2i(nx, ny), "pressure": next_p, "dist": d + 1})

		# 密室効果：周囲の壁が多いほど過圧が跳ね上がる
		var confined_mult := 1.0 + float(blocked_neighbors) * 0.16
		var effective_p := p * confined_mult
		var ci := idx(c.x, c.y)
		blast_flash[ci] = clampf(maxf(blast_flash[ci], effective_p / power), 0.0, 1.0)
		add_smoke(cell_to_world(c), clampf((effective_p / power) * 0.85, 0.15, 0.9), 0)
		damage_lights_near(cell_to_world(c), TILE_SIZE * 0.9, effective_p * 0.6)
		result.append({
			"cell": c,
			"pos": cell_to_world(c),
			"pressure": effective_p,
		})

	emit_noise(origin, 540.0, 1.0)
	queue_redraw()
	return result


# 弾丸用グリッドレイキャスト（正確な法線つき）
func raycast_grid(from: Vector2, to: Vector2, stop_at_glass: bool = true) -> Dictionary:
	var delta := to - from
	var dist := delta.length()
	if dist < 0.001:
		return {"hit": false, "pos": to}

	var dir := delta / dist
	var step_size := 3.0
	var steps := int(ceil(dist / step_size))
	var prev_cell := world_to_cell(from)

	for s in range(1, steps + 1):
		var t := minf(float(s) * step_size, dist)
		var p := from + dir * t
		var c := world_to_cell(p)
		if not in_bounds(c.x, c.y):
			return {"hit": true, "pos": p, "cell": c, "normal": -dir, "tile": Tile.REINFORCED_WALL}

		var tile := get_tile(c.x, c.y)
		var blocked := false
		if stop_at_glass:
			blocked = is_solid_for_bullet(c.x, c.y)
		else:
			blocked = blocks_sight(c.x, c.y)

		if blocked:
			var normal := Vector2.ZERO
			if c.x != prev_cell.x:
				normal.x = float(prev_cell.x - c.x)
			if c.y != prev_cell.y:
				normal.y = float(prev_cell.y - c.y)
			if normal == Vector2.ZERO:
				normal = -dir
			else:
				normal = normal.normalized()
			return {"hit": true, "pos": p, "cell": c, "normal": normal, "tile": tile}
		prev_cell = c

	return {"hit": false, "pos": to}


# 光線用高速DDAレイキャスト（2D動的影のポリゴン生成に使用）
func raycast_light(origin: Vector2, angle: float, max_dist: float) -> Vector2:
	var dir := Vector2.from_angle(angle)
	var cx := int(floor(origin.x / TILE_SIZE))
	var cy := int(floor(origin.y / TILE_SIZE))

	var step_x := 1 if dir.x >= 0.0 else -1
	var step_y := 1 if dir.y >= 0.0 else -1

	var t_delta_x := absf(TILE_SIZE / dir.x) if absf(dir.x) > 0.0001 else 1e9
	var t_delta_y := absf(TILE_SIZE / dir.y) if absf(dir.y) > 0.0001 else 1e9

	var next_x := float(cx + (1 if step_x > 0 else 0)) * TILE_SIZE
	var next_y := float(cy + (1 if step_y > 0 else 0)) * TILE_SIZE

	var t_max_x := (next_x - origin.x) / dir.x if absf(dir.x) > 0.0001 else 1e9
	var t_max_y := (next_y - origin.y) / dir.y if absf(dir.y) > 0.0001 else 1e9

	var traveled := 0.0
	for _iter in range(48):
		if t_max_x < t_max_y:
			traveled = t_max_x
			t_max_x += t_delta_x
			cx += step_x
		else:
			traveled = t_max_y
			t_max_y += t_delta_y
			cy += step_y

		if traveled >= max_dist:
			return origin + dir * max_dist
		if not in_bounds(cx, cy) or blocks_light(cx, cy):
			return origin + dir * traveled

	return origin + dir * max_dist


func has_line_of_sight(from: Vector2, to: Vector2, check_smoke: bool = true) -> bool:
	var delta := to - from
	var dist := delta.length()
	if dist < 4.0:
		return true
	var dir := delta / dist
	var step_size := 10.0
	var steps := int(ceil(dist / step_size))
	for s in range(1, steps):
		var p := from + dir * (float(s) * step_size)
		var c := world_to_cell(p)
		if blocks_sight(c.x, c.y):
			return false
		if check_smoke and smoke[idx(c.x, c.y)] >= 0.42:
			return false
	return true


func recompute_lighting() -> void:
	var ambient := 0.14 if main_power_on else 0.04
	for i in range(light_level.size()):
		light_level[i] = ambient

	if not main_power_on:
		_light_dirty = false
		return

	for l in lights:
		if not l["alive"]:
			continue
		var lpos: Vector2 = l["pos"]
		var rad: float = l["radius"]
		var flicker_mult := 0.35 if l["flicker"] > 0.0 else 1.0
		var r_tiles := int(ceil(rad / TILE_SIZE))
		var lc: Vector2i = l["cell"]
		for dy in range(-r_tiles, r_tiles + 1):
			for dx in range(-r_tiles, r_tiles + 1):
				var nx := lc.x + dx
				var ny := lc.y + dy
				if not in_bounds(nx, ny):
					continue
				var wp := cell_to_world(Vector2i(nx, ny))
				var d := lpos.distance_to(wp)
				if d > rad:
					continue
				if not blocks_light(nx, ny) and not has_line_of_sight(lpos, wp, false):
					continue
				var contrib := (1.0 - (d / rad)) * 0.82 * flicker_mult
				var i := idx(nx, ny)
				light_level[i] = clampf(maxf(light_level[i], ambient + contrib), 0.0, 1.0)

	_light_dirty = false


# 簡易A*経路探索（ドア通過・壁破壊対応）
func find_path(from_pos: Vector2, to_pos: Vector2, can_open_doors: bool = true, can_smash_walls: bool = false) -> Array:
	var start := world_to_cell(from_pos)
	var goal := world_to_cell(to_pos)
	if start == goal:
		return []

	var open: Array = [start]
	var came_from := {}
	var g_score := {start: 0.0}
	var f_score := {start: float(abs(goal.x - start.x) + abs(goal.y - start.y))}
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var iters := 0

	while open.size() > 0 and iters < 360:
		iters += 1
		var best_i := 0
		var best_f := 1e9
		for i in range(open.size()):
			var f: float = f_score.get(open[i], 1e9)
			if f < best_f:
				best_f = f
				best_i = i
		var current: Vector2i = open[best_i]
		open.remove_at(best_i)

		if current == goal:
			var path: Array = []
			var cur := goal
			while cur != start:
				path.push_front(cell_to_world(cur))
				cur = came_from[cur]
			return path

		for d in dirs:
			var nxt: Vector2i = current + d
			if not in_bounds(nxt.x, nxt.y) or is_border(nxt.x, nxt.y):
				continue
			var t := get_tile(nxt.x, nxt.y)
			var move_cost := 1.0
			if t == Tile.FLOOR or t == Tile.DOOR_OPEN:
				move_cost = 1.0
			elif t == Tile.RUBBLE:
				move_cost = 1.35
			elif t == Tile.DOOR_CLOSED:
				if can_open_doors:
					move_cost = 1.4
				elif can_smash_walls:
					move_cost = 3.0
				else:
					continue
			elif t == Tile.GLASS:
				if can_smash_walls:
					move_cost = 2.0
				else:
					continue
			elif t == Tile.WALL or t == Tile.REINFORCED_WALL or t == Tile.GENERATOR:
				if can_smash_walls:
					move_cost = 5.5 if t == Tile.REINFORCED_WALL else 3.5
				else:
					continue

			var tentative_g: float = g_score.get(current, 1e9) + move_cost
			if tentative_g < g_score.get(nxt, 1e9):
				came_from[nxt] = current
				g_score[nxt] = tentative_g
				f_score[nxt] = tentative_g + float(abs(goal.x - nxt.x) + abs(goal.y - nxt.y))
				if not open.has(nxt):
					open.append(nxt)

	return []


func step(dt: float) -> void:
	if dt <= 0.0:
		return

	var needs_redraw := false

	# 爆風フラッシュ減衰
	for i in range(blast_flash.size()):
		if blast_flash[i] > 0.0:
			blast_flash[i] = maxf(0.0, blast_flash[i] - dt * 3.8)
			needs_redraw = true

	# 照明ちらつき更新
	for l in lights:
		if l["flicker"] > 0.0:
			l["flicker"] = maxf(0.0, l["flicker"] - dt)
			_light_dirty = true

	# 騒音イベント減衰
	for i in range(noise_events.size() - 1, -1, -1):
		noise_events[i]["ttl"] -= dt
		if noise_events[i]["ttl"] <= 0.0:
			noise_events.remove_at(i)

	# 煙の拡散・減衰（軽量化のため0.12秒ごと）
	_smoke_timer += dt
	if _smoke_timer >= 0.12:
		var sdt := _smoke_timer
		_smoke_timer = 0.0
		var active_smoke := false
		for y in range(1, HEIGHT - 1):
			for x in range(1, WIDTH - 1):
				var i := idx(x, y)
				if is_solid_for_move(x, y):
					smoke_next[i] = 0.0
					continue
				var s := smoke[i]
				var sum := s * 4.0
				var weight := 4.0
				var nbs := [idx(x + 1, y), idx(x - 1, y), idx(x, y + 1), idx(x, y - 1)]
				for ni in nbs:
					var nt := tiles[ni]
					if nt == Tile.FLOOR or nt == Tile.DOOR_OPEN or nt == Tile.RUBBLE:
						sum += smoke[ni] * 0.45
						weight += 0.45
				var diffused := (sum / weight) - sdt * 0.045
				if diffused < 0.01:
					diffused = 0.0
				else:
					active_smoke = true
				smoke_next[i] = diffused
		for i in range(smoke.size()):
			smoke[i] = smoke_next[i]
		if active_smoke:
			needs_redraw = true

	_light_timer += dt
	if _light_dirty and _light_timer >= 0.08:
		_light_timer = 0.0
		recompute_lighting()

	if needs_redraw:
		queue_redraw()


func _draw() -> void:
	for y in range(HEIGHT):
		for x in range(WIDTH):
			var i := idx(x, y)
			var t := tiles[i]
			var r := Rect2(x * TILE_SIZE, y * TILE_SIZE, TILE_SIZE, TILE_SIZE)

			# 床ベース
			var floor_col := Color(0.14, 0.15, 0.17) if ((x + y) % 2 == 0) else Color(0.155, 0.165, 0.185)
			draw_rect(r, floor_col)

			match t:
				Tile.WALL:
					draw_rect(r, Color(0.32, 0.34, 0.38))
					draw_rect(r, Color(0.22, 0.24, 0.27), false, 1.5)
					_draw_damage_cracks(r, hp[i], max_hp[i])
				Tile.REINFORCED_WALL:
					draw_rect(r, Color(0.22, 0.24, 0.29))
					draw_rect(r.grow(-3.0), Color(0.28, 0.31, 0.37))
					draw_rect(r, Color(0.12, 0.13, 0.16), false, 2.0)
					_draw_damage_cracks(r, hp[i], max_hp[i])
				Tile.GLASS:
					draw_rect(r.grow(-2.0), Color(0.28, 0.58, 0.72, 0.55))
					draw_line(r.position + Vector2(4, 26), r.position + Vector2(26, 4), Color(0.75, 0.95, 1.0, 0.65), 2.0)
					draw_rect(r, Color(0.45, 0.75, 0.88, 0.85), false, 1.5)
					_draw_damage_cracks(r, hp[i], max_hp[i])
				Tile.DOOR_CLOSED:
					draw_rect(r.grow(-2.0), Color(0.42, 0.46, 0.50))
					draw_line(r.position + Vector2(3, 16), r.position + Vector2(29, 16), Color(0.85, 0.65, 0.15), 3.0)
					draw_rect(r, Color(0.18, 0.20, 0.22), false, 1.5)
				Tile.DOOR_OPEN:
					draw_rect(Rect2(r.position, Vector2(5, TILE_SIZE)), Color(0.38, 0.42, 0.46))
					draw_rect(Rect2(r.position + Vector2(TILE_SIZE - 5, 0), Vector2(5, TILE_SIZE)), Color(0.38, 0.42, 0.46))
				Tile.GENERATOR:
					draw_rect(r.grow(-2.0), Color(0.22, 0.30, 0.25))
					draw_rect(r.grow(-6.0), Color(0.32, 0.42, 0.35))
					var led := Color(0.2, 1.0, 0.4) if main_power_on else Color(0.95, 0.2, 0.2)
					draw_circle(r.get_center(), 5.0, led)
				Tile.RUBBLE:
					draw_rect(r, Color(0.12, 0.12, 0.13))
					draw_rect(Rect2(r.position + Vector2(5, 7), Vector2(7, 5)), Color(0.28, 0.29, 0.31))
					draw_rect(Rect2(r.position + Vector2(18, 19), Vector2(8, 6)), Color(0.24, 0.25, 0.27))

			# 爆風過圧フラッシュ
			if blast_flash[i] > 0.01:
				draw_rect(r, Color(1.0, 0.52, 0.12, blast_flash[i] * 0.65))

			# 煙オーバーレイ
			if smoke[i] > 0.02:
				draw_rect(r, Color(0.38, 0.40, 0.44, clampf(smoke[i] * 0.82, 0.0, 0.85)))

	# 天井照明器具
	for l in lights:
		var pos: Vector2 = l["pos"]
		if l["alive"]:
			var c := Color(1.0, 0.96, 0.78) if main_power_on else Color(0.35, 0.35, 0.32)
			draw_circle(pos, 5.0, c)
			draw_arc(pos, 6.5, 0.0, TAU, 12, Color(0.2, 0.2, 0.22), 1.5)
		else:
			draw_circle(pos, 4.0, Color(0.1, 0.1, 0.12))
			draw_line(pos - Vector2(4, 4), pos + Vector2(4, 4), Color(0.5, 0.2, 0.2), 1.5)


func _draw_damage_cracks(r: Rect2, cur_hp: float, m_hp: float) -> void:
	if m_hp <= 0.0 or cur_hp >= m_hp * 0.85:
		return
	var ratio := 1.0 - (cur_hp / m_hp)
	var col := Color(0.08, 0.08, 0.1, clampf(ratio + 0.25, 0.0, 0.95))
	var c := r.get_center()
	draw_line(c - Vector2(9, 7), c + Vector2(2, 1), col, 1.8)
	draw_line(c + Vector2(2, 1), c + Vector2(10, -5), col, 1.5)
	if ratio > 0.45:
		draw_line(c + Vector2(2, 1), c - Vector2(4, -10), col, 1.8)
