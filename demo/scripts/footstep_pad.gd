extends BaseButton
## One emitter per pad. Footfalls are animated from Started, never from button presses.

const MATERIAL := {"Metal": "金属板", "Wood": "木地板", "Sand": "沙地"}
const INK := Color("0e1929")
const WHITE := Color("f0f6ff")
const SUB := Color("aec0d6")
const ERROR := Color("ff9184")
var tint: Color
var side: String
var key_label: String
var surface: String
var pace := ""
var last_step := ""
var last_id := 0
var rejected := false
var age := 1.0
var foot := 1
var box := StyleBoxFlat.new()

func build(left: bool) -> void:
	position = Vector2(32 if left else 486, 122)
	size = Vector2(442, 184)
	tint = Color("ffac70") if left else Color("71e1cd")
	side = "A   左侧" if left else "B   右侧"
	key_label = "1" if left else "2"
	focus_mode = FOCUS_NONE
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	clip_contents = true
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	set_process(false)

func configure(material: String, speed: String) -> void:
	surface = material
	pace = speed
	disabled = material.is_empty()
	if disabled:
		last_id = 0
		age = 1
		set_process(false)
	mouse_default_cursor_shape = CURSOR_ARROW if disabled else CURSOR_POINTING_HAND
	queue_redraw()

func step(id: int, material: String, failed: bool) -> void:
	last_id = id
	last_step = material
	rejected = failed
	age = 0
	if not failed:
		foot = -foot
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	age += delta
	queue_redraw()
	if age >= 0.50:
		set_process(false)

func _text(x: int, y: int, text: String, pixels: int, color: Color) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)

func _box(x: float, y: float, w: float, h: float, radius: int, color: Color) -> void:
	box.set_corner_radius_all(radius)
	box.bg_color = color
	draw_style_box(box, Rect2(x, y, w, h))

func _draw() -> void:
	var pulse := maxf(0, 1.0 - age * 2.0)
	var light := ERROR if rejected else tint
	var hover := is_hovered() and not disabled
	_box(0, 0, 442, 184, 13, Color("34445c").lerp(light, maxf(pulse, 0.8 if hover else 0.0)))
	_box(2, 2, 438, 180, 12, Color("162235").lerp(tint, 0.055 if hover else 0.0))
	if disabled:
		_text(38, 84, "A 已移除", 24, SUB)
		_text(38, 119, "按 X 重建角色。右侧的 B 仍可单独试听。", 16, SUB)
		return
	# The material under the boot follows just this instance, then returns to the object's floor.
	var floor_type := last_step if pulse > 0 and not rejected else surface
	_platform(floor_type == "Wood")
	_robot(pulse if not rejected else 0.0)
	_text(212, 38, side, 20, tint)
	_box(329, 15, 96, 32, 7, tint if hover else tint.darkened(0.72))
	_text(340, 37, key_label + "   踩一步", 15, INK if hover else tint)
	_text(212, 79, "地面", 15, SUB)
	_text(270, 80, MATERIAL[surface], 19, WHITE)
	_text(212, 111, "步速", 15, SUB)
	_text(270, 111, pace, 16, WHITE)
	draw_line(Vector2(212, 130), Vector2(421, 130), Color("36475e"), 1)
	if not last_id:
		_text(212, 161, "点击角色试听", 15, SUB)
	elif rejected:
		_text(212, 161, "这一步没响  ·  " + MATERIAL[last_step], 15, ERROR)
	else:
		_text(212, 161, "实例 #%d  ·  %s" % [last_id, MATERIAL[last_step]], 15, tint)

func _platform(wood: bool) -> void:
	var top := Color("bd8053") if wood else Color("7593ae")
	_box(16, 131, 176, 33, 9, top.darkened(0.53))
	_box(16, 122, 176, 32, 9, top)
	draw_line(Vector2(24, 123), Vector2(184, 123), top.lightened(0.42), 2)
	for i in (5 if wood else 3):
		var x := 34 + i * (33 if wood else 69)
		if wood:
			draw_line(Vector2(x + 9, 123), Vector2(x - 5, 154), top.darkened(0.43), 2, true)
			draw_line(Vector2(x - 5, 154), Vector2(x - 5, 163), top.darkened(0.65), 2)
			draw_line(Vector2(x + 14, 130), Vector2(x + 8, 144), top.lightened(0.27), 1, true)
		else:
			for y in [130, 146]:
				draw_circle(Vector2(x, y), 3, top.darkened(0.6))
				draw_circle(Vector2(x, y - 1), 2, top.lightened(0.5))
			if i < 2:
				draw_line(Vector2(x + 39, 122), Vector2(x + 30, 154), top.darkened(0.5), 2, true)
	for i in 5:
		_box(22 + 8 * i, 156, 5, 4, 1, top if wood else INK)

func _robot(pulse: float) -> void:
	var lift := sin(pulse * PI) * 12.0
	var bounce := 5.0 * pulse - lift * 0.4
	_box(62, 133, 88, 10, 5, Color("0c142977"))
	for direction: int in [-1, 1]:
		var x := 104 + direction * 19
		var y := 120 - (lift if direction != foot else 0.0)
		_box(x - 8, 102 + bounce, 16, y - 94 - bounce, 5, INK)
		_box(x - 14, y + 2, 29, 16, 5, INK)
		_box(x - 14, y, 29, 13, 5, tint)
		_box(x - 10, y + 2, 18, 3, 1, tint.lightened(0.55))
		var arm := 82 + bounce + direction * foot * lift * 0.65
		_box(94 + direction * 34, arm, 20, 28, 9, INK)
		_box(95 + direction * 34, arm, 18, 19, 7, tint)
	if pulse > 0:
		var center := Vector2(104 + foot * 19, 137)
		draw_set_transform(center, 0, Vector2(1, 0.30))
		draw_arc(Vector2.ZERO, 18 + (1 - pulse) * 42, 0, TAU, 48, Color(WHITE, pulse), 3, true)
		draw_set_transform(Vector2.ZERO)
	_box(76, 71 + bounce, 56, 42, 13, tint.darkened(0.43))
	_box(78, 72 + bounce, 52, 36, 11, tint)
	_box(90, 90 + bounce, 28, 10, 3, INK)
	for i in 3:
		_box(94 + 7 * i, 93 + bounce, 5, 4, 1, WHITE if pulse > i / 3.0 else tint.darkened(0.44))
	var top := 30.0 + bounce
	_box(101, top - 14, 6, 18, 3, SUB)
	draw_circle(Vector2(104, top - 13), 6, WHITE if pulse > 0 else tint)
	_box(53, top + 15, 102, 30, 8, tint.darkened(0.28))
	_box(60, top, 88, 56, 19, tint.darkened(0.35))
	_box(60, top - 2, 88, 53, 19, tint)
	_box(73, top + 1, 54, 4, 2, tint.lightened(0.52))
	_box(66, top + 9, 76, 36, 14, INK)
	for x in [89, 119]:
		_box(x - 4, top + 19, 8, 15, 4, WHITE if pulse > 0 else tint)
