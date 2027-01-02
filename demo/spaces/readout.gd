extends Control
## This overlay never takes input. F10 exposes the complete calibration panel.

var state: Label
var detail: Label
var note: Label

func _panel(rect: Rect2) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("091a31e6")
	style.set_corner_radius_all(12)
	panel.add_theme_stylebox_override("panel",style)
	add_child(panel)
	return panel

func build(hud: Control, entry: Dictionary) -> void:
	theme = hud.theme
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var top := _panel(Rect2(18,15,412,71))
	hud._label(top, "F%d    /    %s" % [hud.scene_index+1, entry.title], Rect2(16,5,378,29),18,hud.accent)
	hud._label(top,entry.hint,Rect2(16,32,378,30),15)
	var live := _panel(Rect2(632,15,310,71))
	state = hud._label(live,"",Rect2(15,6,280,29),17)
	detail = hud._label(live,"",Rect2(15,32,280,30),15,hud.accent)
	var bar := _panel(Rect2(18,482,924,42))
	hud._label(bar,"WASD / 方向键    "+entry.keys,Rect2(16,0,650,42),15)
	hud._label(bar,"L 停止    F10 参数    Esc 菜单",Rect2(701,0,216,42),14,hud.SUB)
	note = hud._label(self,"",Rect2(130,420,700,44),19,Color("fff0b3"))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_constant_override("outline_size",6)
	note.add_theme_color_override("font_outline_color",Color("071e36"))
