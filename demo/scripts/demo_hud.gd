extends Control
## Navigation is common to the launcher and to scenes run directly from the editor.

signal action(key: Key)
signal space_input(key: Key)

const MENU := "res://main.tscn"
const SCENES := [
	{"id": "playback", "title": "流式播放", "detail": "靠近海岸，听流式海浪渐强", "color": Color("6ce5c5"), "tab": "播放",
		"hint": "走向岸边听海浪渐强，开火对比随机选片", "keys": "空格 开火     M 静音海浪     R 重播"},
	{"id": "spatial", "title": "空间定位", "detail": "移动听者，听飞行器绕行", "color": Color("82c9ff"), "tab": "空间",
		"hint": "机器人是听者，始终朝上。戴耳机听方位", "keys": "空格 定位音     B 双耳切换     P 悬停"},
	{"id": "objects", "title": "对象与实例", "detail": "穿过木栈道和金属桥", "color": Color("ffa983"), "tab": "对象",
		"hint": "走过钢桥听脚步换材质，B 始终踩在木板上", "keys": "Shift 跑步     空格 单步换声     B 同伴走停"},
	{"id": "mix", "title": "动态混音", "detail": "下水前后对比开火声", "color": Color("bdabff"), "tab": "混音",
		"hint": "离开码头潜入水中，对比开火声和背景闪避", "keys": "空格 开火     E 切换侧链模式"},
	{"id": "propagation", "title": "回声站", "detail": "开关门，听遮挡与混响", "color": Color("f4cd77"), "tab": "回声",
		"hint": "穿过大厅和走廊，对比门两侧的电台与回声", "keys": "E 门   M 材质   空格 开火   V 汽车   点击转向 / Tab 释放"},
	{"id": "voices", "title": "声部管理", "detail": "在篝火间对比实声和虚拟声", "color": Color("ee99ca"), "tab": "声部",
		"hint": "三个火堆最多两个出声，熄灭一堆听变化", "keys": "空格 切换最近火堆     V 虚拟化海浪"},
	{"id": "emission", "title": "指向与空气吸收", "detail": "绕灯塔听声束与空气吸收", "color": Color("84d6e4"), "tab": "指向",
		"hint": "走进灯塔声束听方向变化，走远对比高频损耗", "keys": "空格 停转     E 指向开关     T 空气吸收"},
	{"id": "snapshots", "title": "战斗与暂停", "detail": "进出警戒区，听混音切换", "color": Color("f8b792"), "tab": "战斗",
		"hint": "靠近巡逻机进入战斗混音，暂停后再听恢复", "keys": "空格 开火     P 暂停 / 继续     V 背景音量"},
	{"id": "score", "title": "交互音乐", "detail": "飞行控制《夜航》的编曲", "color": Color("94e6ff"), "tab": "音乐",
		"hint": "左右飞行切换段落，速度控制鼓组强度", "keys": "Shift 加速     空格 拍点铃音     E 鼓组开关"},
]
const BG := Color("0c111c")
const PANEL := Color("172132")
const LINE := Color("2b394e")
const WHITE := Color("f1f6ff")
const SUB := Color("a7b8cf")
const MINT := Color("6ce5c5")
var scene_index := -1
var status: Label
var stats: Label
var volume: HSlider
var volume_value: Label
var credits: ColorRect
var accent := MINT
var buttons := {}
var switching := false
var compact := false

static func path(index: int) -> String:
	return "res://scenes/%s.tscn" % SCENES[index].id if index >= 0 else MENU

func build(scene_path: String) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	if DisplayServer.get_name() != "headless":
		var font := SystemFont.new()
		font.font_names = PackedStringArray(["PingFang SC", "Microsoft YaHei", "Noto Sans CJK SC", "WenQuanYi Micro Hei", "sans-serif"])
		theme = Theme.new()
		theme.default_font = font
	for i in SCENES.size():
		if scene_path == path(i):
			scene_index = i
			compact = SCENES[i].id in ["propagation", "spatial", "score"]
			accent = SCENES[i].color
	if scene_index < 0:
		_build_menu()
	else:
		_build_header()
	_block(self, Rect2(0, 492, 960, 48), BG)
	_block(self, Rect2(0, 492, 960, 1), LINE)
	if scene_index < 0:
		_label(self, "WASD 移动     F10 参数面板     Esc 返回菜单", Rect2(32, 493, 390, 46), 14, SUB)
	else:
		stats = _label(self, "", Rect2(32, 493, 390, 46), 14, SUB)
	_label(self, "总音量", Rect2(427, 492, 56, 48), 15)
	volume = HSlider.new()
	volume.name = "MasterVolume"
	volume.position = Vector2(485, 497)
	volume.size = Vector2(176, 38)
	volume.min_value = 0
	volume.max_value = 100
	volume.step = 1
	volume.value = AudioManager.output_level
	volume.focus_mode = FOCUS_NONE
	volume.tooltip_text = "全部场景共用    − / + 调节    0 静音"
	volume.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	volume.add_theme_stylebox_override("slider", _style(LINE, LINE))
	volume.add_theme_stylebox_override("grabber_area", _style(MINT, MINT))
	volume.add_theme_stylebox_override("grabber_area_highlight", _style(WHITE, WHITE))
	add_child(volume)
	volume_value = _label(self, "", Rect2(665, 492, 51, 48), 15, MINT)
	volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	volume_value.text = _volume_text()
	volume.value_changed.connect(_volume_changed)
	_button(self, "C    音乐与音效署名", Rect2(735, 500, 193, 32), _show_credits, 14)

func _volume_text() -> String:
	return "静音" if volume.value == 0 else "%d%%" % int(volume.value)

func _volume_changed(value: float) -> void:
	AudioManager.set_output_level(int(value))
	volume_value.text = _volume_text()

func _build_menu() -> void:
	_block(self, Rect2(0, 0, 960, 540), BG)
	var output := "%s    /    %d Hz" % [AudioServer.get_driver_name(), AudioServer.get_mix_rate()]
	_label(self, output, Rect2(620, 15, 308, 42), 14, SUB).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var mark := preload("res://scripts/scene_icon.gd").new()
	mark.position = Vector2(32, 22)
	add_child(mark)
	_label(self, "KOKORO     /     AUDIO LAB", Rect2(78, 23, 424, 32), 16, MINT)
	_label(self, "3D 声音实验室", Rect2(32, 62, 480, 52), 32)
	_label(self, "数字键 1 – 9 或 F1 – F9 进入场景", Rect2(620, 73, 308, 38), 16, SUB).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for i in SCENES.size():
		var entry: Dictionary = SCENES[i]
		var color: Color = entry.color
		var rect := Rect2(32 + (i % 3) * 303, 128 + (i / 3) * 119, 290, 106)
		var card := _button(self, "", rect, _switch.bind(i), 16, color)
		card.name = entry.id
		var icon := preload("res://scripts/scene_icon.gd").new()
		icon.kind = i
		icon.tint = color
		icon.position = Vector2(17, 34)
		card.add_child(icon)
		_label(card, "F%d" % (i + 1), Rect2(245, 18, 40, 32), 16, color)
		_label(card, entry.title, Rect2(68, 14, 174, 40), 21)
		_label(card, entry.detail, Rect2(68, 55, 214, 30), 15, SUB)

func _build_header() -> void:
	_block(self, Rect2(0, 0, 960, 74), BG)
	_button(self, "Esc    返回菜单", Rect2(32, 18, 144, 38), _switch.bind(-1))
	_label(self, SCENES[scene_index].title, Rect2(190, 13, 162, 48), 22, accent)
	for i in SCENES.size():
		var title := "F%d %s" % [i + 1, SCENES[i].tab]
		var tab := _button(self, title, Rect2(356 + i * 64, 18, 60, 38), _switch.bind(i), 13, SCENES[i].color)
		tab.tooltip_text = SCENES[i].title
		if i == scene_index:
			tab.add_theme_stylebox_override("normal", _style(accent.darkened(0.74), accent))
			tab.add_theme_color_override("font_color", accent)
	if compact:
		_block(self, Rect2(0, 406, 960, 86), Color("0c111ce8"))
		status = _label(self, "", Rect2(32, 406, 896, 36), 15)
		return
	_block(self, Rect2(0, 314, 960, 178), BG)
	status = _label(self, "", Rect2(32, 317, 896, 62), 16)

func configure(hint: String, keys: Dictionary) -> void:
	_block(self, Rect2(0, 74, 960, 40), Color("111a29"))
	_label(self, hint, Rect2(32, 74, 766, 40), 15, SUB)
	_button(self, "F10 返回 3D", Rect2(803, 78, 125, 32), space_input.emit.bind(KEY_F10), 14)
	keys[KEY_L] = "全部停止"
	var columns := keys.size() if compact or keys.size() <= 5 else ceili(keys.size() / 2.0)
	var width := 906.0 / columns
	var i := 0
	for key: Key in keys:
		var label := "Space" if key == KEY_SPACE else OS.get_keycode_string(key)
		var y := 407 if columns == keys.size() else 384 + 49 * (i / columns)
		if compact:
			y = 444
		var rect := Rect2(32 + (i % columns) * width, y, width - 10, 40)
		var button := _button(self, label + "   " + keys[key], rect, action.emit.bind(key), 15, accent)
		buttons[key] = button
		i += 1

func refresh(summary: String, values: Dictionary) -> void:
	status.text = summary
	stats.text = "%d Hz  实声 %d  虚拟 %d  播放 %d  抢占 %d  峰值 %.2f" % [
		values.get("sample_rate", 0), values.get("real_voices", 0), values.get("virtual_voices", 0),
		values.get("total_plays", 0), values.get("stolen_voices", 0),
		values.get("master_peak", 0.0)]

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.is_command_or_control_pressed() or event.alt_pressed:
		return
	var key: Key = event.keycode
	if is_instance_valid(credits) and credits.visible:
		if key in [KEY_C, KEY_ESCAPE]:
			credits.hide()
		else:
			return
	elif key in [KEY_MINUS, KEY_KP_SUBTRACT, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]:
		volume.value += -5 if key in [KEY_MINUS, KEY_KP_SUBTRACT] else 5
	elif key == KEY_C:
		_show_credits()
	elif key >= KEY_F1 and key < KEY_F1 + SCENES.size():
		_switch(key - KEY_F1)
	elif scene_index < 0 and key >= KEY_1 and key < KEY_1 + SCENES.size():
		_switch(key - KEY_1)
	elif scene_index >= 0 and key == KEY_ESCAPE:
		_switch(-1)
	elif scene_index >= 0 and (key == KEY_F10 or not visible):
		space_input.emit(key)
	elif buttons.has(key) and not buttons[key].disabled:
		action.emit(key)
	else:
		return
	get_viewport().set_input_as_handled()

func _switch(index: int) -> void:
	if switching or index == scene_index:
		return
	switching = true
	# Let Godot finish dispatching this input before removing its recipient.
	_open_scene.call_deferred(index)

func _open_scene(index: int) -> void:
	if get_tree().change_scene_to_file(path(index)) != OK:
		switching = false
		push_error("Failed to open " + path(index))

func _show_credits() -> void:
	if not is_instance_valid(credits):
		# Mount above both views so the credits never move the listener or restart playback.
		credits = _block(get_parent(), Rect2(0, 0, 960, 540), Color("0c111cfb"))
		credits.theme = theme
		credits.mouse_filter = MOUSE_FILTER_STOP
		var notice := RichTextLabel.new()
		notice.position = Vector2(48, 32)
		notice.size = Vector2(864, 410)
		notice.selection_enabled = true
		var text := AudioManager.builtin_hrtf_notice()
		notice.text = text if not text.is_empty() else "本构建未包含 HRTF 数据。"
		notice.text += "\n\n" + FileAccess.get_file_as_string("res://audio/SOURCES.txt")
		credits.add_child(notice)
		_button(credits, "C  /  Esc      关闭署名", Rect2(361, 464, 238, 44), credits.hide)
	credits.show()
	get_parent().move_child(credits, -1)

func _label(parent: Control, text: String, rect: Rect2, pixels: int, color := WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.position = rect.position
	label.size = rect.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _block(parent: Node, rect: Rect2, color: Color) -> ColorRect:
	var block := ColorRect.new()
	block.position = rect.position
	block.size = rect.size
	block.color = color
	block.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(block)
	return block

func _style(color: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(9)
	style.set_border_width_all(1)
	style.border_color = border
	return style

func _button(parent: Control, title: String, rect: Rect2, callback: Callable, pixels := 16, color := MINT) -> Button:
	var button := Button.new()
	button.text = title
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", pixels)
	button.add_theme_color_override("font_color", WHITE)
	button.add_theme_stylebox_override("normal", _style(PANEL, LINE))
	button.add_theme_stylebox_override("hover", _style(PANEL.lightened(0.06), color))
	button.add_theme_stylebox_override("pressed", _style(color.darkened(0.65), color))
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
