extends Node2D

var player_pos := Vector2(640, 400)
var speed := 320.0
var blasts: Array = []

func _ready() -> void:
	var label := Label.new()
	label.text = "PIPELINE TEST v1\n左スティック / 十字キー: 移動 | Aボタン / クリック: 爆発テスト | B / ESC: 終了"
	label.position = Vector2(24, 24)
	label.add_theme_font_size_override("font_size", 24)
	add_child(label)

func _process(delta: float) -> void:
	var dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	player_pos += dir * speed * delta
	player_pos.x = clampf(player_pos.x, 20.0, 1260.0)
	player_pos.y = clampf(player_pos.y, 20.0, 780.0)

	if Input.is_action_just_pressed("ui_accept"):
		_spawn_blast(player_pos)

	if Input.is_action_just_pressed("ui_cancel"):
		get_tree().quit()

	for i in range(blasts.size() - 1, -1, -1):
		blasts[i]["r"] += 260.0 * delta
		blasts[i]["a"] -= 2.2 * delta
		if blasts[i]["a"] <= 0.0:
			blasts.remove_at(i)

	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_spawn_blast(event.position)

func _spawn_blast(pos: Vector2) -> void:
	blasts.append({"pos": pos, "r": 12.0, "a": 1.0})

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(1280, 800)), Color(0.08, 0.09, 0.11))
	draw_rect(Rect2(player_pos - Vector2(16, 16), Vector2(32, 32)), Color(0.9, 0.25, 0.25))
	for b in blasts:
		var c := Color(1.0, 0.65, 0.15, b["a"])
		draw_arc(b["pos"], b["r"], 0.0, TAU, 32, c, 4.0)
