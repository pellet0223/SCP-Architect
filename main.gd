extends Node2D

# =============================================================================
# SCP Facility Sandbox - Phase 1 (Single-File Unified Edition)
# この main.gd 1ファイルに全ロジックを統合しています。
# =============================================================================

const TOOLS := [
	{"id": "door", "name": "1:ドア開閉", "desc": "収容室のドアを強制開閉", "color": Color(0.9, 0.72, 0.2)},
	{"id": "short", "name": "2:照明/電源破壊", "desc": "狙った照明や発電機をショート破壊", "color": Color(0.35, 0.85, 1.0)},
	{"id": "grenade", "name": "3:破片手榴弾", "desc": "爆風過圧＋跳弾破片＋煙", "color": Color(0.4, 0.85, 0.35)},
	{"id": "c4", "name": "4:C4爆薬", "desc": "左で設置 / 右クリック(B/F)で一斉起爆", "color": Color(1.0, 0.35, 0.2)},
	{"id": "mtf", "name": "5:MTF投下", "desc": "重装機動部隊をその場に増援", "color": Color(0.2, 0.82, 0.75)},
	{"id": "alarm", "name": "6:騒音挑発", "desc": "大音量で重装型を起こし警備員を誘導", "color": Color(1.0, 0.28, 0.45)},
]

var grid: FacilityGrid
var vfx: CombatVFX
var entities: EntitiesManager
var cam: Camera2D
var cursor_layer: _DrawProxy

var cam_pos := Vector2(672.0, 416.0)
var cam_zoom := 0.85
var sim_speed := 1.0
var selected_tool := 0
var mouse_world := Vector2(640.0, 400.0)

# HUD要素
var status_label: Label
var hint_label: Label
var speed_btn: Button
var power_btn: Button
var detonate_btn: Button
var tool_buttons: Array = []


func _ready() -> void:
	_setup_inputs()

	grid = FacilityGrid.new()
	grid.z_index = 0
	grid.z_as_relative = false
	add_child(grid)

	entities = EntitiesManager.new()
	entities.z_index = 2
	entities.z_as_relative = false
	add_child(entities)

	vfx = CombatVFX.new()
	vfx.z_index = 3
	vfx.z_as_relative = false
	add_child(vfx)

	grid.vfx = vfx
	vfx.setup(grid, entities)
	entities.setup(grid, vfx)

	cam = Camera2D.new()
	cam.position = cam_pos
	cam.zoom = Vector2(cam_zoom, cam_zoom)
	cam.enabled = true
	add_child(cam)

	cursor_layer = _DrawProxy.new()
	cursor_layer.z_index = 6
	cursor_layer.z_as_relative = false
	cursor_layer.draw_callback = _draw_cursor
	add_child(cursor_layer)

	_build_hud()
	_reset_facility()


func _setup_inputs() -> void:
	_bind_action("cam_left", [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT])
	_bind_action("cam_right", [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT])
	_bind_action("cam_up", [KEY_W, KEY_UP], [JOY_BUTTON_DPAD_UP])
	_bind_action("cam_down", [KEY_S, KEY_DOWN], [JOY_BUTTON_DPAD_DOWN])
	_bind_action("toggle_slow", [KEY_SPACE], [JOY_BUTTON_A])
	_bind_action("reset_sim", [KEY_R], [JOY_BUTTON_X])
	_bind_action("toggle_power", [KEY_TAB], [JOY_BUTTON_Y])
	_bind_action("tool_prev", [KEY_Q], [JOY_BUTTON_LEFT_SHOULDER])
	_bind_action("tool_next", [KEY_E], [JOY_BUTTON_RIGHT_SHOULDER])
	_bind_action("zoom_in", [KEY_EQUAL, KEY_KP_ADD], [])
	_bind_action("zoom_out", [KEY_MINUS, KEY_KP_SUBTRACT], [])
	_bind_action("detonate_c4", [KEY_F], [JOY_BUTTON_B])


func _bind_action(action_name: String, keys: Array, joy_buttons: Array) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action_name, ev)
	for jb in joy_buttons:
		var jev := InputEventJoypadButton.new()
		jev.button_index = jb
		InputMap.action_add_event(action_name, jev)


func _make_ui_theme() -> Theme:
	var theme := Theme.new()
	var sys_font := SystemFont.new()
	sys_font.font_names = PackedStringArray([
		"Noto Sans CJK JP",
		"Noto Sans JP",
		"IPAGothic",
		"VL Gothic",
		"DejaVu Sans",
		"sans-serif",
	])
	theme.default_font = sys_font
	return theme


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	hud.layer = 10
	add_child(hud)

	var ui_theme := _make_ui_theme()

	# 上部ステータス＆操作バー（1280x800でもはみ出さない2段構成）
	var top_bar := PanelContainer.new()
	top_bar.theme = ui_theme
	top_bar.position = Vector2(12, 8)
	top_bar.size = Vector2(1256, 76)
	hud.add_child(top_bar)

	var top_v := VBoxContainer.new()
	top_v.add_theme_constant_override("separation", 4)
	top_bar.add_child(top_v)

	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 16)
	top_v.add_child(status_label)

	var top_btns := HBoxContainer.new()
	top_btns.add_theme_constant_override("separation", 8)
	top_v.add_child(top_btns)

	speed_btn = _make_hud_btn("速度: 1.0x [A/Space]", _cycle_speed)
	speed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_btns.add_child(speed_btn)

	power_btn = _make_hud_btn("主電源: ON [Y/Tab]", _toggle_power)
	power_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_btns.add_child(power_btn)

	var zin_btn := _make_hud_btn("ズーム+", func(): _adjust_zoom(0.18))
	top_btns.add_child(zin_btn)

	var zout_btn := _make_hud_btn("ズーム-", func(): _adjust_zoom(-0.18))
	top_btns.add_child(zout_btn)

	var rst_btn := _make_hud_btn("リセット [X/R]", _reset_facility)
	rst_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_btns.add_child(rst_btn)

	var quit_btn := _make_hud_btn("終了", func(): get_tree().quit())
	top_btns.add_child(quit_btn)

	# 下部ツールバー（嫌がらせツール選択）
	var bot_bar := PanelContainer.new()
	bot_bar.theme = ui_theme
	bot_bar.position = Vector2(12, 710)
	bot_bar.size = Vector2(1256, 80)
	hud.add_child(bot_bar)

	var bot_v := VBoxContainer.new()
	bot_v.add_theme_constant_override("separation", 4)
	bot_bar.add_child(bot_v)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	bot_v.add_child(btn_row)

	tool_buttons.clear()
	for i in range(TOOLS.size()):
		var idx_copy := i
		var b := _make_hud_btn(TOOLS[i]["name"], func(): _select_tool(idx_copy))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn_row.add_child(b)
		tool_buttons.append(b)

	detonate_btn = _make_hud_btn("C4起爆(0) [B/F]", _detonate_c4)
	btn_row.add_child(detonate_btn)

	hint_label = Label.new()
	hint_label.add_theme_font_size_override("font_size", 14)
	hint_label.modulate = Color(0.84, 0.88, 0.94)
	bot_v.add_child(hint_label)

	_select_tool(0)


func _make_hud_btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(cb)
	return b


func _reset_facility() -> void:
	vfx.clear_all()
	grid.build_facility()
	entities.reset_and_spawn()
	sim_speed = 1.0
	_refresh_hud_labels()


func _cycle_speed() -> void:
	if sim_speed > 0.5:
		sim_speed = 0.2
	elif sim_speed > 0.05:
		sim_speed = 0.0
	else:
		sim_speed = 1.0
	_refresh_hud_labels()


func _toggle_power() -> void:
	grid.toggle_main_power()
	_refresh_hud_labels()


func _detonate_c4() -> void:
	vfx.detonate_all_c4()
	_refresh_hud_labels()


func _adjust_zoom(delta_z: float) -> void:
	cam_zoom = clampf(cam_zoom + delta_z, 0.60, 2.2)
	cam.zoom = Vector2(cam_zoom, cam_zoom)


func _select_tool(index: int) -> void:
	selected_tool = posmod(index, TOOLS.size())
	for i in range(tool_buttons.size()):
		var b: Button = tool_buttons[i]
		b.modulate = Color(1.2, 1.18, 0.72) if i == selected_tool else Color(0.75, 0.78, 0.82)
	_refresh_hud_labels()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_use_selected_tool(get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if TOOLS[selected_tool]["id"] == "c4" and vfx.c4_list.size() > 0:
				_detonate_c4()
			else:
				entities.order_guards_to(get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_adjust_zoom(0.14)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_adjust_zoom(-0.14)

	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode <= KEY_6:
			_select_tool(event.keycode - KEY_1)


func _use_selected_tool(pos: Vector2) -> void:
	var tid: String = TOOLS[selected_tool]["id"]
	match tid:
		"door":
			grid.toggle_door_at(pos)
		"short":
			grid.short_circuit_near(pos)
		"grenade":
			var drop_from := pos + Vector2(randf_range(-26.0, 26.0), randf_range(-26.0, 26.0))
			vfx.spawn_grenade(drop_from, pos)
		"c4":
			vfx.plant_c4(pos)
		"mtf":
			var c: Vector2i = grid.world_to_cell(pos)
			if not grid.is_solid_for_move(c.x, c.y):
				entities.spawn_unit("mtf", pos)
				vfx.spawn_sparks(pos, Vector2.UP, 6, Color(0.3, 0.9, 0.85))
		"alarm":
			vfx.spawn_alarm_ping(pos)
	_refresh_hud_labels()


func _process(delta: float) -> void:
	var move_dir := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	var joy_x := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var joy_y := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	if absf(joy_x) > 0.2 or absf(joy_y) > 0.2:
		move_dir += Vector2(joy_x, joy_y)
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	var pan_speed := 520.0 / cam_zoom
	cam_pos += move_dir * pan_speed * delta
	cam_pos.x = clampf(cam_pos.x, 120.0, float(FacilityGrid.WIDTH) * FacilityGrid.TILE_SIZE - 120.0)
	cam_pos.y = clampf(cam_pos.y, 80.0, float(FacilityGrid.HEIGHT) * FacilityGrid.TILE_SIZE - 80.0)

	var shake_off := Vector2.ZERO
	if vfx.screen_shake > 0.1:
		shake_off = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * vfx.screen_shake
	cam.position = cam_pos + shake_off

	if Input.is_action_just_pressed("toggle_slow"):
		_cycle_speed()
	if Input.is_action_just_pressed("reset_sim"):
		_reset_facility()
	if Input.is_action_just_pressed("toggle_power"):
		_toggle_power()
	if Input.is_action_just_pressed("tool_prev"):
		_select_tool(selected_tool - 1)
	if Input.is_action_just_pressed("tool_next"):
		_select_tool(selected_tool + 1)
	if Input.is_action_just_pressed("detonate_c4"):
		_detonate_c4()
	if Input.is_action_pressed("zoom_in"):
		_adjust_zoom(delta * 1.1)
	if Input.is_action_pressed("zoom_out"):
		_adjust_zoom(-delta * 1.1)

	var sim_dt := delta * sim_speed
	grid.step(sim_dt)
	entities.step(sim_dt)
	vfx.step(sim_dt)

	mouse_world = get_global_mouse_position()
	cursor_layer.queue_redraw()
	_refresh_hud_labels()


func _refresh_hud_labels() -> void:
	var st: Dictionary = entities.get_stats()
	var pwr_txt := "ON (%d基)" % grid.generators_alive if grid.main_power_on else ("停電(発電機破壊)" if grid.generators_alive <= 0 else "OFF")
	status_label.text = "警備/MTF: %d (パニック:%d) | 死亡:%d | 活性アノマリー: %d/%d | 主電源: %s" % [
		st["guards"], st["panicked"], st["dead"], st["active_anoms"], st["total_anoms"], pwr_txt
	]

	if sim_speed > 0.5:
		speed_btn.text = "速度: 1.0x [A/Space]"
	elif sim_speed > 0.05:
		speed_btn.text = "速度: 0.2x スロー [A]"
	else:
		speed_btn.text = "速度: 一時停止 [A]"

	power_btn.text = "主電源: ON [Y/Tab]" if grid.main_power_on else "主電源: OFF [Y/Tab]"
	detonate_btn.text = "C4起爆(%d) [B/F]" % vfx.c4_list.size()

	var t = TOOLS[selected_tool]
	hint_label.text = "選択中: %s（%s） | L1/R1(Q/E): ツール切替 | 右クリック: 警備移動指示（C4選択時は起爆） | スティック/WASD: カメラ" % [t["name"], t["desc"]]


func _draw_cursor(canvas: Node2D) -> void:
	var t = TOOLS[selected_tool]
	var col: Color = t["color"]
	var r := 18.0
	if t["id"] == "grenade":
		r = 42.0
	elif t["id"] == "c4":
		r = 56.0
	elif t["id"] == "alarm":
		r = 32.0
	canvas.draw_arc(mouse_world, r, 0.0, TAU, 28, Color(col.r, col.g, col.b, 0.8), 2.0)
	canvas.draw_line(mouse_world - Vector2(6, 0), mouse_world + Vector2(6, 0), col, 1.5)
	canvas.draw_line(mouse_world - Vector2(0, 6), mouse_world + Vector2(0, 6), col, 1.5)


# =============================================================================
# 汎用描画プロキシ（レイヤー分離用）
# =============================================================================
class _DrawProxy extends Node2D:
	var draw_callback: Callable

	func _draw() -> void:
		if draw_callback.is_valid():
			draw_callback.call(self)


# =============================================================================
# 施設グリッド・環境シミュレーション（破壊・煙・照度・爆風過圧・A*経路）
# =============================================================================
class FacilityGrid extends Node2D:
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

		# 左上: 暗闇活性型 (Dark Stalker) 収容室
		_fill_rect_border(1, 1, 14, 10, Tile.WALL)
		for x in range(3, 12):
			_set_tile(x, 10, Tile.GLASS)
		_set_tile(14, 5, Tile.GLASS)
		_set_tile(14, 6, Tile.GLASS)
		_set_tile(12, 10, Tile.DOOR_CLOSED)
		_add_light(5, 5, 240.0)
		_add_light(10, 5, 240.0)

		# 右上: 認知汚染型 (Cognito Hazard) 収容室
		_fill_rect_border(27, 1, 40, 10, Tile.WALL)
		_set_tile(27, 5, Tile.DOOR_CLOSED)
		_set_tile(33, 10, Tile.DOOR_CLOSED)
		_add_light(33, 5, 230.0)

		# 中央上: 警備監視室
		_fill_rect_border(15, 1, 26, 9, Tile.WALL)
		_set_tile(18, 9, Tile.GLASS)
		_set_tile(19, 9, Tile.GLASS)
		_set_tile(22, 9, Tile.GLASS)
		_set_tile(23, 9, Tile.GLASS)
		_set_tile(20, 9, Tile.DOOR_OPEN)
		_set_tile(21, 9, Tile.DOOR_OPEN)
		_add_light(20, 5, 260.0)

		# 左下: 主電源室
		_fill_rect_border(1, 16, 14, 24, Tile.WALL)
		for x in range(4, 11):
			_set_tile(x, 16, Tile.GLASS)
		_set_tile(12, 16, Tile.DOOR_CLOSED)
		_set_tile(5, 20, Tile.GENERATOR)
		_set_tile(9, 20, Tile.GENERATOR)
		_add_light(7, 20, 230.0)

		# 右下: 重装・物理突破型 (Juggernaut) 収容区画
		_fill_rect_border(27, 15, 40, 24, Tile.REINFORCED_WALL)
		_set_tile(27, 19, Tile.DOOR_CLOSED)
		_set_tile(33, 15, Tile.DOOR_CLOSED)
		_add_light(33, 19, 250.0)

		# 中央下: 武器庫・待機所
		_fill_rect_border(16, 17, 25, 24, Tile.WALL)
		_set_tile(20, 17, Tile.DOOR_OPEN)
		_set_tile(21, 17, Tile.DOOR_OPEN)
		_set_tile(18, 17, Tile.GLASS)
		_set_tile(23, 17, Tile.GLASS)
		_add_light(20, 20, 230.0)

		# 中央大廊下の遮蔽柱と照明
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
		var sm := smoke[idx(c.x, c.y)]
		return clampf(base - sm * 0.35, 0.0, 1.0)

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

		if vfx != null and not is_explosive:
			if t == Tile.GLASS:
				vfx.spawn_sparks(hit_pos, Vector2.UP, 3, Color(0.75, 0.95, 1.0))
			elif t == Tile.GENERATOR:
				vfx.spawn_sparks(hit_pos, Vector2.UP, 6, Color(0.4, 0.85, 1.0))
		return false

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
			var blocked := is_solid_for_bullet(c.x, c.y) if stop_at_glass else blocks_sight(c.x, c.y)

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

	func find_path(from_pos: Vector2, to_pos: Vector2, can_open_doors: bool = true, can_smash_walls: bool = false) -> Array:
		var start := world_to_cell(from_pos)
		var goal := world_to_cell(to_pos)
		if start == goal:
			return []

		var open: Array = [start]
		var came_from := {}
		var g_score := {start: 0.0}
		var f_score := {start: float(absi(goal.x - start.x) + absi(goal.y - start.y))}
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
					f_score[nxt] = tentative_g + float(absi(goal.x - nxt.x) + absi(goal.y - nxt.y))
					if not open.has(nxt):
						open.append(nxt)

		return []

	func step(dt: float) -> void:
		if dt <= 0.0:
			return

		var needs_redraw := false

		for i in range(blast_flash.size()):
			if blast_flash[i] > 0.0:
				blast_flash[i] = maxf(0.0, blast_flash[i] - dt * 3.8)
				needs_redraw = true

		for l in lights:
			if l["flicker"] > 0.0:
				l["flicker"] = maxf(0.0, l["flicker"] - dt)
				_light_dirty = true

		for i in range(noise_events.size() - 1, -1, -1):
			noise_events[i]["ttl"] -= dt
			if noise_events[i]["ttl"] <= 0.0:
				noise_events.remove_at(i)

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

				if blast_flash[i] > 0.01:
					draw_rect(r, Color(1.0, 0.52, 0.12, blast_flash[i] * 0.65))

				if smoke[i] > 0.02:
					draw_rect(r, Color(0.38, 0.40, 0.44, clampf(smoke[i] * 0.82, 0.0, 0.85)))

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


# =============================================================================
# 戦闘物理・爆発・2Dレイキャストライティング・永続デカール
# =============================================================================
class CombatVFX extends Node2D:
	var grid = null
	var entities = null

	var bullets: Array = []
	var grenades: Array = []
	var c4_list: Array = []
	var particles: Array = []
	var shockwaves: Array = []
	var moving_casings: Array = []
	var flash_lights: Array = []
	var alarm_pings: Array = []

	var scorch_decals: Array = []
	var blood_decals: Array = []
	var glass_decals: Array = []
	var rubble_decals: Array = []
	var settled_casings: Array = []

	var screen_shake := 0.0

	var decal_layer: _DrawProxy
	var darkness_layer: _DrawProxy
	var light_layer: _DrawProxy

	func setup(p_grid, p_entities) -> void:
		grid = p_grid
		entities = p_entities

		decal_layer = _create_sublayer(1, false, _draw_decals)
		darkness_layer = _create_sublayer(4, false, _draw_darkness)
		light_layer = _create_sublayer(5, true, _draw_lights)

	func _create_sublayer(z_ord: int, additive: bool, draw_cb: Callable) -> _DrawProxy:
		var n := _DrawProxy.new()
		n.z_index = z_ord
		n.z_as_relative = false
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
		if decal_layer != null:
			decal_layer.queue_redraw()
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
				"pos": pos + Vector2(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0)),
				"vel": Vector2.from_angle(a) * randf_range(50.0, 190.0),
				"size": randf_range(2.0, 4.5),
				"color": Color(0.72, 0.94, 1.0),
				"ttl": randf_range(0.18, 0.42),
				"max_ttl": 0.42,
				"drag": 4.0,
			})
		for _i in range(10):
			_push_capped(glass_decals, {
				"pos": pos + Vector2(randf_range(-18.0, 18.0), randf_range(-18.0, 18.0)),
				"size": randf_range(2.0, 4.8),
				"rot": randf_range(0.0, TAU),
			}, 900)
		if decal_layer != null:
			decal_layer.queue_redraw()

	func spawn_wall_debris(pos: Vector2, color: Color = Color(0.45, 0.45, 0.48)) -> void:
		for _i in range(14):
			var a := randf_range(0.0, TAU)
			particles.append({
				"pos": pos + Vector2(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0)),
				"vel": Vector2.from_angle(a) * randf_range(40.0, 180.0),
				"size": randf_range(3.0, 6.0),
				"color": color,
				"ttl": randf_range(0.22, 0.5),
				"max_ttl": 0.5,
				"drag": 4.2,
			})
		for _i in range(8):
			_push_capped(rubble_decals, {
				"pos": pos + Vector2(randf_range(-20.0, 20.0), randf_range(-20.0, 20.0)),
				"w": randf_range(3.0, 7.5),
				"h": randf_range(2.5, 6.0),
				"color": color.darkened(randf_range(0.0, 0.25)),
			}, 800)
		if decal_layer != null:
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
		if decal_layer != null:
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
		var blast_cells: Array = grid.trigger_blast_wave(pos, power, blast_tiles)

		if entities != null:
			entities.apply_blast_damage(blast_cells, pos, power)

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

		flash_lights.append({
			"pos": pos,
			"radius": 420.0 if is_c4 else 330.0,
			"color": Color(1.0, 0.62, 0.18, 1.0),
			"ttl": 0.24,
			"max_ttl": 0.24,
		})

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
				"pos": pos + Vector2(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0)),
				"vel": Vector2.from_angle(a) * spd,
				"size": randf_range(6.0, 15.0) if is_smoke else randf_range(4.0, 11.0),
				"color": Color(0.22, 0.22, 0.24, 0.8) if is_smoke else Color(1.0, randf_range(0.35, 0.78), 0.12),
				"ttl": randf_range(0.45, 0.95) if is_smoke else randf_range(0.16, 0.38),
				"max_ttl": 0.95 if is_smoke else 0.38,
				"drag": 2.8 if is_smoke else 3.8,
			})

		_push_capped(scorch_decals, {
			"pos": pos,
			"r": randf_range(34.0, 48.0) if is_c4 else randf_range(24.0, 34.0),
		}, 260)
		if decal_layer != null:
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
			_redraw_all()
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

			var tile_hit: Dictionary = grid.raycast_grid(old_pos, new_pos, true)
			var seg_end: Vector2 = tile_hit["pos"] if tile_hit["hit"] else new_pos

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
						b["owner_id"] = -1
						spawn_sparks(ent_hit["pos"], normal, 7, Color(1.0, 0.85, 0.35))
						continue
					else:
						bullets.remove_at(i)
						continue

			if tile_hit["hit"]:
				var c: Vector2i = tile_hit["cell"]
				var normal: Vector2 = tile_hit["normal"]
				var armor: float = grid.get_tile_armor(c.x, c.y)
				grid.damage_tile(c.x, c.y, b["damage"], tile_hit["pos"], false)

				var dir: Vector2 = b["vel"].normalized()
				var grazing: float = absf(dir.dot(normal))

				if b["penetration"] > armor and not grid.is_border(c.x, c.y):
					b["pos"] = tile_hit["pos"] + dir * 8.0
					b["damage"] *= 0.68
					b["penetration"] -= armor * 0.8
					b["vel"] *= 0.82
					spawn_sparks(tile_hit["pos"], normal, 4, Color(0.85, 0.9, 1.0))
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
		if added_decal and decal_layer != null:
			decal_layer.queue_redraw()

	func _draw() -> void:
		for item in c4_list:
			var p: Vector2 = item["pos"]
			draw_rect(Rect2(p - Vector2(6, 4), Vector2(12, 8)), Color(0.25, 0.28, 0.22))
			var blink_on := sin(item["blink"]) > 0.0
			draw_circle(p, 2.5, Color(1.0, 0.15, 0.15) if blink_on else Color(0.4, 0.05, 0.05))

		for g in grenades:
			var p: Vector2 = g["pos"]
			draw_circle(p, 5.0, Color(0.22, 0.35, 0.2))
			var blink := fmod(g["fuse"] * 12.0, 1.0) < 0.5
			if blink:
				draw_circle(p, 2.5, Color(1.0, 0.2, 0.15))

		for c in moving_casings:
			var d := Vector2.from_angle(c["rot"]) * 2.5
			draw_line(c["pos"] - d, c["pos"] + d, Color(0.95, 0.8, 0.3), 1.8)

		for b in bullets:
			var tail: Vector2 = b["pos"] - b["vel"].normalized() * (14.0 if not b["is_shrapnel"] else 9.0)
			draw_line(tail, b["pos"], Color(b["color"].r, b["color"].g, b["color"].b, 0.45), 3.0)
			draw_line(b["prev"], b["pos"], b["color"], 2.0)

		for p in particles:
			var a := clampf(p["ttl"] / p["max_ttl"], 0.0, 1.0)
			var col: Color = p["color"]
			draw_circle(p["pos"], p["size"] * (0.5 + 0.5 * a), Color(col.r, col.g, col.b, col.a * a))

		for s in shockwaves:
			var a := clampf(s["ttl"] / s["max_ttl"], 0.0, 1.0)
			var col: Color = s["color"]
			draw_arc(s["pos"], s["r"], 0.0, TAU, 36, Color(col.r, col.g, col.b, a * 0.85), 3.5 * a + 1.0)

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
		var ts: float = FacilityGrid.TILE_SIZE
		for y in range(FacilityGrid.HEIGHT):
			for x in range(FacilityGrid.WIDTH):
				var l: float = grid.light_level[grid.idx(x, y)]
				var dark := clampf(0.86 - l * 0.86, 0.0, 0.86)
				if dark > 0.02:
					canvas.draw_rect(Rect2(x * ts, y * ts, ts, ts), Color(0.02, 0.025, 0.045, dark))

	func _draw_lights(canvas: Node2D) -> void:
		if grid == null:
			return

		if grid.main_power_on:
			for l in grid.lights:
				if not l["alive"]:
					continue
				var mult := 0.35 if l["flicker"] > 0.0 else 1.0
				_draw_raycast_fan(canvas, l["pos"], 0.0, TAU, l["radius"] * 0.88, 36, Color(0.32, 0.30, 0.24, 0.55 * mult))

		if entities != null:
			for fl in entities.get_flashlights():
				_draw_raycast_fan(canvas, fl["pos"], fl["angle"] - fl["fov"] * 0.5, fl["fov"], fl["range"], 22, Color(0.68, 0.74, 0.82, 0.72))

		for f in flash_lights:
			var ratio := clampf(f["ttl"] / f["max_ttl"], 0.0, 1.0)
			var col: Color = f["color"]
			_draw_raycast_fan(canvas, f["pos"], 0.0, TAU, f["radius"], 44, Color(col.r, col.g, col.b, col.a * ratio))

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


# =============================================================================
# ユニットAI（警備員・MTF・アノマリー3種）
# =============================================================================
class EntitiesManager extends Node2D:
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

		var guard_cells := [
			Vector2i(10, 12), Vector2i(13, 13), Vector2i(18, 12),
			Vector2i(23, 12), Vector2i(28, 13), Vector2i(20, 6),
			Vector2i(20, 20),
		]
		for c in guard_cells:
			spawn_unit("guard", grid.cell_to_world(c))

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
			"panic_mode": "none",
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
				u["order_pos"] = pos + Vector2(randf_range(-28.0, 28.0), randf_range(-28.0, 28.0))
				u["has_order"] = true
				u["path"] = grid.find_path(u["pos"], u["order_pos"], true, false)
				u["path_timer"] = 0.5

	func apply_blast_damage(blast_cells: Array, origin: Vector2, _base_power: float) -> void:
		for u in units:
			if u["hp"] <= 0.0:
				continue
			var c: Vector2i = grid.world_to_cell(u["pos"])
			var hit_p := 0.0
			for bc in blast_cells:
				if bc["cell"] == c:
					hit_p = bc["pressure"]
					break
			if hit_p <= 0.0:
				continue

			var dmg := hit_p * 0.95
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
					vfx.spawn_blood(u["pos"], Vector2.from_angle(randf_range(0.0, TAU)), Color(0.52, 0.04, 0.05), 10)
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
			if u["hp"] <= 0.0:
				continue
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

		for c in corpses:
			if c["team"] == "human" and u["pos"].distance_to(c["pos"]) < 150.0:
				if grid.has_line_of_sight(u["pos"], c["pos"], true):
					u["sanity"] = maxf(0.0, u["sanity"] - (3.5 if is_mtf else 6.5) * dt)

		var nearest_enemy = null
		var nearest_d := 9999.0
		var vis_range := 340.0 if is_mtf else 280.0

		for other in units:
			if other["hp"] <= 0.0 or other["team"] != "anomaly":
				continue
			var d: float = u["pos"].distance_to(other["pos"])
			var eff_range := vis_range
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

		if u["sanity"] <= 0.0 and u["panic_mode"] == "none":
			u["panic_mode"] = "spray" if randf() < 0.62 else "flee"
			u["panic_timer"] = randf_range(4.5, 7.5)
		elif u["panic_mode"] != "none":
			u["panic_timer"] -= dt
			if u["panic_timer"] <= 0.0:
				u["panic_mode"] = "none"
				u["sanity"] = 35.0

		if u["panic_mode"] == "spray":
			u["facing"] += sin(u["pulse"] * 9.0) * 6.5 * dt
			if u["fire_cd"] <= 0.0:
				_fire_weapon(u, u["facing"] + randf_range(-0.35, 0.35), is_mtf)
				u["fire_cd"] = 0.11
			var jitter_dir := Vector2.from_angle(u["facing"] + PI)
			u["vel"] = u["vel"].lerp(jitter_dir * u["speed"] * 0.55, clampf(dt * 4.0, 0.0, 1.0))
			return

		if u["panic_mode"] == "flee":
			if u["path"].is_empty() or u["path_timer"] <= 0.0:
				var rnd := Vector2(randf_range(80.0, 1240.0), randf_range(80.0, 740.0))
				u["path"] = grid.find_path(u["pos"], rnd, true, false)
				u["path_timer"] = 0.7
			_follow_path(u, u["speed"] * 1.2, dt, true)
			return

		if nearest_enemy != null:
			var aim_dir: Vector2 = (nearest_enemy["pos"] - u["pos"]).normalized()
			u["facing"] = lerp_angle(u["facing"], aim_dir.angle(), clampf(dt * 10.0, 0.0, 1.0))

			if is_mtf and nearest_enemy["type"] == "juggernaut" and u["grenade_cd"] <= 0.0 and nearest_d > 95.0 and nearest_d < 290.0:
				vfx.spawn_grenade(u["pos"] + aim_dir * 12.0, nearest_enemy["pos"])
				u["grenade_cd"] = 6.5
			elif u["fire_cd"] <= 0.0:
				var spread := 0.08 if is_mtf else 0.14
				_fire_weapon(u, aim_dir.angle() + randf_range(-spread, spread), is_mtf)
				u["fire_cd"] = 0.13 if is_mtf else 0.22

			if nearest_d < 115.0:
				u["vel"] = u["vel"].lerp(-aim_dir * u["speed"] * 0.75, clampf(dt * 5.0, 0.0, 1.0))
				return

		if u["has_order"]:
			if u["pos"].distance_to(u["order_pos"]) < 24.0:
				u["has_order"] = false
			else:
				if u["path"].is_empty() and u["path_timer"] <= 0.0:
					u["path"] = grid.find_path(u["pos"], u["order_pos"], true, false)
					u["path_timer"] = 0.55
				_follow_path(u, u["speed"], dt, true)
				return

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

		var target_pos := Vector2.ZERO
		var target_unit = null
		var best_d := 9999.0
		for other in units:
			if other["hp"] <= 0.0 or other["team"] != "human":
				continue
			var d: float = u["pos"].distance_to(other["pos"])
			if d < best_d:
				best_d = d
				target_unit = other
				target_pos = other["pos"]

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

		if target_unit != null and best_d < 26.0 and u["attack_cd"] <= 0.0:
			_damage_unit(target_unit, 38.0, (target_unit["pos"] - u["pos"]).normalized())
			target_unit["sanity"] = maxf(0.0, target_unit["sanity"] - 25.0)
			u["attack_cd"] = 0.48
			return

		var dir_to := (target_pos - u["pos"]).normalized()
		var ahead_cell: Vector2i = grid.world_to_cell(u["pos"] + dir_to * 20.0)
		var ahead_t: int = grid.get_tile(ahead_cell.x, ahead_cell.y)
		if (ahead_t == FacilityGrid.Tile.GLASS or ahead_t == FacilityGrid.Tile.DOOR_CLOSED) and u["attack_cd"] <= 0.0:
			grid.damage_tile(ahead_cell.x, ahead_cell.y, 45.0, grid.cell_to_world(ahead_cell), false)
			u["attack_cd"] = 0.35

		if u["path"].is_empty() or u["path_timer"] <= 0.0:
			u["path"] = grid.find_path(u["pos"], target_pos, false, true)
			u["path_timer"] = 0.45
		_follow_path(u, u["speed"], dt, false)

	func _step_cognito(u: Dictionary, dt: float) -> void:
		if randf() < dt * 1.4:
			for l in grid.lights:
				if l["alive"] and u["pos"].distance_to(l["pos"]) < 180.0:
					l["flicker"] = 0.18

		var target = null
		var best_d := 9999.0
		for other in units:
			if other["hp"] <= 0.0 or other["team"] != "human":
				continue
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

		var target_unit = null
		var best_d := 9999.0
		for other in units:
			if other["hp"] <= 0.0 or other["team"] != "human":
				continue
			var d: float = u["pos"].distance_to(other["pos"])
			if d < best_d:
				best_d = d
				target_unit = other

		if target_unit != null and (best_d < 360.0 or u["pos"].distance_to(u["target_pos"]) < 36.0):
			u["target_pos"] = target_unit["pos"]

		if target_unit != null and best_d < 30.0 and u["attack_cd"] <= 0.0:
			var push: Vector2 = (target_unit["pos"] - u["pos"]).normalized()
			_damage_unit(target_unit, 52.0, push)
			target_unit["vel"] += push * 260.0
			vfx.add_screen_shake(4.5)
			u["attack_cd"] = 0.72
			return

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
			if grid.get_tile(ahead.x, ahead.y) == FacilityGrid.Tile.DOOR_CLOSED:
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
		if order_marker_ttl > 0.0:
			var a := clampf(order_marker_ttl / 1.4, 0.0, 1.0)
			draw_arc(order_marker_pos, 18.0 * (1.2 - a * 0.4), 0.0, TAU, 24, Color(0.3, 0.85, 1.0, a), 2.5)

		for c in corpses:
			var col := Color(0.22, 0.28, 0.36, 0.7) if c["team"] == "human" else Color(0.25, 0.16, 0.2, 0.7)
			draw_circle(c["pos"], c["radius"] * 0.85, col)
			draw_line(c["pos"] - Vector2(5, 5), c["pos"] + Vector2(5, 5), Color(0.65, 0.1, 0.1), 2.0)
			draw_line(c["pos"] + Vector2(-5, 5), c["pos"] + Vector2(5, -5), Color(0.65, 0.1, 0.1), 2.0)

		for t in psychic_tethers:
			draw_line(t["from"], t["to"], Color(0.75, 0.25, 1.0, 0.45), 2.0)

		for u in units:
			var p: Vector2 = u["pos"]
			var r: float = u["radius"]
			var fwd := Vector2.from_angle(u["facing"])

			match u["type"]:
				"guard":
					var body := Color(0.25, 0.55, 0.92) if u["panic_mode"] == "none" else Color(0.95, 0.78, 0.18)
					draw_circle(p, r, body)
					draw_arc(p, r, 0.0, TAU, 20, Color(0.1, 0.15, 0.25), 1.8)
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

			if u["hp"] < u["max_hp"]:
				var bw := r * 2.2
				var bp := p + Vector2(-bw * 0.5, -r - 8.0)
				draw_rect(Rect2(bp, Vector2(bw, 3.5)), Color(0.1, 0.1, 0.1, 0.85))
				draw_rect(Rect2(bp, Vector2(bw * clampf(u["hp"] / u["max_hp"], 0.0, 1.0), 3.5)), Color(0.9, 0.2, 0.2))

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
