extends "res://scripts/test_scene.gd"

const ANGLES := [0, 45, 90, 135, 180]
const DISTANCES := [5, 10, 20]
# Exaggerate the losses to make the comparison audible at short distances.
const AIR := Vector3(0.02, 0.25, 1.0)
var angle := 0
var distance := 0
var cone := true
var air := false
var voice := 0

func _begin() -> void:
	var probe := AudioEvent.new()
	probe.event_name = "SFX.Direction"
	probe.bus = "SFX"
	probe.clips = PackedStringArray(["res://audio/current.wav"])
	probe.looping = true
	probe.spatial = true
	probe.attenuation_model = 3
	probe.volume = 0.35
	probe.fade_in_ms = 10.0
	probe.fade_out_ms = 30.0
	if not AudioManager.add_event(probe) or not _direct(true, 0):
		push_error("Could not prepare the emission test")
	hud.draw.connect(_draw_map)
	hud.configure("按 R 试听，按 T 旋转声源。用 D 对比全向发声，再打开空气吸收并改变距离。", {
		KEY_R: "循环试听", KEY_T: "旋转声源", KEY_D: "指向开关", KEY_A: "空气吸收", KEY_M: "改变距离",
	})

func _direct(enabled: bool, index: int) -> bool:
	var id: int = $Source.get_emitter_id()
	if not enabled:
		return AudioManager.clear_emitter_directivity(id)
	var axis := Vector3.BACK.rotated(Vector3.UP, deg_to_rad(ANGLES[index]))
	return AudioManager.set_emitter_directivity(id, axis, 30.0, 120.0, 0.15)

func _handle(key: Key) -> void:
	match key:
		KEY_R:
			if voice == 0:
				voice = $Source.play_event("SFX.Direction")
			else:
				AudioManager.stop(voice)
				voice = 0
		KEY_T:
			var next := (angle + 1) % ANGLES.size()
			if _direct(cone, next):
				angle = next
		KEY_D:
			if _direct(not cone, angle):
				cone = not cone
		KEY_A:
			if AudioManager.set_emitter_air_absorption($Source.get_emitter_id(), Vector3.ZERO if air else AIR):
				air = not air
		KEY_M:
			distance = (distance + 1) % DISTANCES.size()
			$Source.position = Vector3.FORWARD * DISTANCES[distance]
		KEY_L: voice = 0
	hud.queue_redraw()

func _summary(_stats: Dictionary) -> String:
	return "声源   %s       朝向   %d°       距离   %d m       空气吸收   %s       循环   %s\n已关闭普通距离衰减。空气损耗示例   低 / 中 / 高频    0.02 / 0.25 / 1.0 dB 每米" % [
		"定向" if cone else "全向", ANGLES[angle], DISTANCES[distance], "开" if air else "关", "开" if voice else "关"]

func _draw_map() -> void:
	var font := hud.get_theme_default_font()
	var ear := Vector2(824, 210)
	var source := ear - Vector2(32 * DISTANCES[distance], 0)
	hud.draw_rect(Rect2(0, 114, 960, 200), Color("101724"))
	for x in range(56, 925, 32):
		hud.draw_line(Vector2(x, 124), Vector2(x, 304), hud.PANEL)
	hud.draw_dashed_line(source, ear, Color("f4cd77") if air else hud.SUB, 2, 7)
	if cone:
		var heading := -deg_to_rad(ANGLES[angle])
		var fan := PackedVector2Array([source])
		for i in range(-30, 31, 2):
			fan.append(source + Vector2.RIGHT.rotated(heading + deg_to_rad(i)) * 69.0)
		hud.draw_colored_polygon(fan, Color(hud.accent, 0.25))
		hud.draw_arc(source, 69, heading - PI/6, heading + PI/6, 32, hud.accent, 2, true)
		hud.draw_line(source, source + Vector2.RIGHT.rotated(heading) * 88, hud.accent, 3, true)
	else:
		hud.draw_circle(source, 62, Color(hud.accent, 0.16))
		hud.draw_circle(source, 62, hud.accent, false, 2, true)
	hud.draw_circle(source, 10, hud.accent)
	hud.draw_arc(ear, 19, PI, TAU, 30, hud.WHITE, 3, true)
	for dx in [-19, 19]:
		hud.draw_rect(Rect2(ear.x + dx - 4, ear.y - 1, 8, 14), hud.WHITE)
	hud.draw_string(font, source + Vector2(-18, 43), "声源", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, hud.WHITE)
	hud.draw_string(font, ear + Vector2(-23, 43), "监听者", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, hud.WHITE)
	hud.draw_string(font, (ear + source) / 2 + Vector2(-14, -15), "%d m" % DISTANCES[distance], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, hud.SUB)
