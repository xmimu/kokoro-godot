extends "res://scripts/test_scene.gd"

var angle := 0.0
var moving := true
var repeat := false
var wait := 0.0
var model := "普通声像"

func _begin() -> void:
	setup.add_spatial(AudioManager)
	hud.configure("戴上耳机，按 R 连续试听。按 B 开启实测双耳，按 H 关闭双耳或启用参数模型。", {
		KEY_F: "单次播放", KEY_R: "连续试听", KEY_P: "暂停移动", KEY_B: "实测 HRTF", KEY_H: "双耳开关",
	})

func _tick(delta: float) -> void:
	if moving:
		angle += delta
		$Source.position = Vector3(cos(angle) * 3.7, 0.9, sin(angle) * 2.8)
	if repeat:
		wait -= delta
		if wait <= 0:
			$Source.play_event("SFX.Spatial")
			wait = 0.65

func _handle(key: Key) -> void:
	match key:
		KEY_F:
			$Source.play_event("SFX.Spatial")
		KEY_R:
			repeat = not repeat
			wait = 0.0
		KEY_P:
			moving = not moving
		KEY_B:
			if AudioManager.enable_hrtf(true):
				model = "Viking v2 T" if int(AudioServer.get_mix_rate()) in [44100, 48000] else "参数模型"
			else:
				push_warning("Could not load HRTF. Keeping current mode.")
		KEY_H:
			var enable := model == "普通声像"
			if AudioManager.set_binaural(enable, 32768):
				model = "参数模型" if enable else "普通声像"
		KEY_L:
			repeat = false

func _summary(_stats: Dictionary) -> String:
	return "空间模型    %s      声源    %s      连续试听    %s\n位置    %s m" % [
		model, "绕行" if moving else "固定", "开" if repeat else "关", $Source.position.snapped(Vector3.ONE * 0.01)]
