extends Node2D

const FacilityGridScript = preload("res://facility_grid.gd")
const CombatVFXScript = preload("res://combat_vfx.gd")
const EntitiesScript = preload("res://entities.gd")

const TOOLS := [
	{"id": "door", "name": "1:ドア開閉", "desc": "収容室のドアを強制開閉", "color": Color(0.9, 0.72, 0.2)},
	{"id": "short", "name": "2:照明/電源破壊", "desc": "狙った照明や発電機をショート破壊", "color": Color(0.35, 0.85, 1.0)},
	{"id": "grenade", "name": "3:破片手榴弾", "desc": "爆風過圧＋跳弾破片＋煙", "color": Color(0.4, 0.85, 0.35)},
	{"id": "c4", "name": "4:C4爆薬", "desc": "左で設置 / 右クリック(L2)で一斉起爆", "color": Color(1.0, 0.35, 0.2)},
	{"id": "mtf", "name": "5:MTF投下", "desc": "重装機動部隊をその場に増援", "color": Color(0.2, 0.82, 0.75)},
	{"id": "alarm", "name": "6:騒音挑発", "desc": "大音量で重装型を起こし警備員を誘導", "color": Color(1.0, 0.28, 0.45)},
]

var grid
var vfx
var entities
var cam: Camera2D
var cursor_layer: Node2D

var cam_pos := Vector2(672.0, 416.0)
var cam_zoom := 0.96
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

	grid = FacilityGridScript.new()
	grid.z_index = 0
	add_child(grid)

	entities = EntitiesScript.new()
	entities.z_index = 2
	add_child(entities)

	vfx = CombatVFXScript.new()
	vfx.z_index = 3
	add_child(vfx)

	grid.vfx = vfx
	vfx.setup(grid, entities)
	entities.setup(grid, vfx)

	cam = Camera2D.new()
	cam.position = cam_pos
	cam.zoom = Vector2(cam_zoom, cam_zoom)
	cam.enabled = true
	add_child(cam)

	cursor_layer = _CursorDraw.new()
	cursor_layer.z_index = 6
	cursor_layer.draw_cb = _draw_cursor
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


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	hud.layer = 10
	add_child(hud)

	# 上部ステータスバー
	var top_bar := PanelContainer.new()
	top_bar.position = Vector2(12, 10)
	top_bar.size = Vector2(1256, 48)
	hud.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	top_bar.add_child(top_h)

	status_label = Label.new()
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.add_theme_font_size_override("font_size", 17)
	top_h.add_child(status_label)

	speed_btn = _make_hud_btn("速度: 1.0x [A/Space]", _cycle_speed)
	top_h.add_child(speed_btn)

	power_btn = _make_hud_btn("主電源: ON [Y/Tab]", _toggle_power)
	top_h.add_child(power_btn)

	top_h.add_child(_make_hud_btn("ズーム+", func(): _adjust_zoom(0.18)))
	top_h.add_child(_make_hud_btn("ズーム-", func(): _adjust_zoom(-0.18)))
	top_h.add_child(_make_hud_btn("リセット [X/R]", _reset_facility))
	top_h.add_child(_make_hud_btn("終了", func(): get_tree().quit()))

	# 下部ツールバー（嫌がらせツール選択）
	var bot_bar := PanelContainer.new()
	bot_bar.position = Vector2(12, 712)
	bot_bar.size = Vector2(1256, 78)
	hud.add_child(bot_bar)

	var bot_v := VBoxContainer.new()
	bot_bar.add_child(bot_v)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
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
	hint_label.modulate = Color(0.82, 0.86, 0.92)
	bot_v.add_child(hint_label)

	_select_tool(0)


func _make_hud_btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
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
	cam_zoom = clampf(cam_zoom + delta_z, 0.65, 2.2)
	cam.zoom = Vector2(cam_zoom, cam_zoom)


func _select_tool(index: int) -> void:
	selected_tool = posmod(index, TOOLS.size())
	for i in range(tool_buttons.size()):
		var b: Button = tool_buttons[i]
		b.modulate = Color(1.15, 1.15, 0.75) if i == selected_tool else Color(0.75, 0.78, 0.82)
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
			# 少し手前から転がり込む演出
			var drop_from := pos + Vector2(randf_range(-26, 26), randf_range(-26, 26))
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
	# カメラ操作（ポーズ・スロー中でも滑らかに動く）
	var move_dir := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	var joy_x := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var joy_y := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	if absf(joy_x) > 0.2 or absf(joy_y) > 0.2:
		move_dir += Vector2(joy_x, joy_y)
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	var pan_speed := 520.0 / cam_zoom
	cam_pos += move_dir * pan_speed * delta
	cam_pos.x = clampf(cam_pos.x, 120.0, float(grid.WIDTH) * grid.TILE_SIZE - 120.0)
	cam_pos.y = clampf(cam_pos.y, 80.0, float(grid.HEIGHT) * grid.TILE_SIZE - 80.0)

	var shake_off := Vector2.ZERO
	if vfx.screen_shake > 0.1:
		shake_off = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * vfx.screen_shake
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

	# シミュレーション更新（スローモーション対応）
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
	status_label.text = "警備/MTF: %d (パニック:%d) | 死亡:%d | 活性アノマリー: %d/%d | 電源: %s" % [
		st["guards"], st["panicked"], st["dead"], st["active_anoms"], st["total_anoms"], pwr_txt
	]

	if sim_speed > 0.5:
		speed_btn.text = "速度: 1.0x [A/Space]"
	elif sim_speed > 0.05:
		speed_btn.text = "速度: 0.2x スロー [A]"
	else:
		speed_btn.text = "速度: 一時停止 [A]"

	power_btn.text = "主電源: ON [Y]" if grid.main_power_on else "主電源: OFF [Y]"
	detonate_btn.text = "C4起爆(%d) [B/F]" % vfx.c4_list.size()

	var t = TOOLS[selected_tool]
	hint_label.text = "選択中: %s（%s） | L1/R1: ツール切替 | 右クリック: 警備員へ移動指示（C4選択時は起爆） | スティック/WASD: カメラ" % [t["name"], t["desc"]]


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


class _CursorDraw extends Node2D:
	var draw_cb: Callable
	func _draw() -> void:
		if draw_cb.is_valid():
			draw_cb.call(self)