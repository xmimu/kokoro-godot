extends "res://scripts/test_scene.gd"

var actors := preload("res://scripts/object_demo.gd").new()
var tracing := false
var trace_result := ""
var recording := 0

func _begin() -> void:
	setup.add_actors(AudioManager)
	actors.setup(AudioManager, $Actors/ActorA, $Actors/ActorB)
	hud.configure("左侧为 A，右侧为 B。按 5 启动 A 的循环，按 4 改变速度，按 6 对比实例覆盖。", {
		KEY_1: "A 脚步", KEY_2: "B 脚步", KEY_3: "A 材质", KEY_4: "A 速度",
		KEY_5: "A 循环", KEY_6: "实例覆盖", KEY_7: "清除覆盖", KEY_8: "重要性",
		KEY_X: "销毁 / 重建", KEY_T: "同帧追踪",
	})

func _handle(key: Key) -> void:
	match key:
		KEY_1: actors.post_footstep_a()
		KEY_2: actors.post_footstep_b()
		KEY_3: actors.toggle_actor_a_surface()
		KEY_4: actors.cycle_actor_a_speed()
		KEY_5: actors.toggle_actor_a_loop()
		KEY_6: actors.toggle_instance_override()
		KEY_7: actors.clear_actor_a_overrides()
		KEY_8: actors.cycle_actor_a_importance()
		KEY_X:
			actors.toggle_actor_a_object()
			$Actors/ActorA.visible = actors.has_actor_a()
		KEY_T: _trace_steps()
		KEY_L: actors.on_stopped()

func _summary(_stats: Dictionary) -> String:
	var a := "A   已销毁"
	if actors.has_actor_a():
		a = "A    %s    速度 %.2f    重要性 %+d    循环 %s    实例覆盖 %s" % [
			actors.actor_a_surface, actors.actor_a_speed, actors.actor_a_bias,
			"开" if actors.actor_a_loop else "关", "开" if actors.instance_override else "关"]
	return "%s\nB    %s    速度 %.2f    重要性 %d        最近实例    %s     %s" % [
		a, actors.ACTOR_B_SURFACE, actors.ACTOR_B_SPEED, actors.ACTOR_B_BIAS,
		actors.get_instance_status_text(), trace_result]

func _trace_steps() -> void:
	if tracing or not actors.has_actor_a():
		return
	recording = AudioManager.subscribe_trace(512)
	if recording == 0:
		trace_result = "无法开始录制"
		return
	tracing = true
	trace_result = "正在追踪…"
	AudioManager.set_playback_diagnostics(true)
	var pair := actors.schedule_missing_step()
	# A scene change disconnects this callback even if the trace is pending.
	get_tree().create_timer(0.4).timeout.connect(_finish_trace.bind(pair), CONNECT_ONE_SHOT)

func _finish_trace(pair: Dictionary) -> void:
	if not is_inside_tree():
		return
	AudioManager.set_playback_diagnostics(false)
	tracing = false
	if pair.is_empty():
		AudioManager.unsubscribe_trace(recording)
		trace_result = "预约失败"
		return
	var path := "user://steps-%d-%d.jsonl" % [OS.get_process_id(), Time.get_ticks_usec()]
	var count := AudioManager.export_voice_trace(path, recording)
	AudioManager.unsubscribe_trace(recording)
	recording = 0
	trace_result = "已导出 %d 行，路径见控制台" % count if count >= 0 else "导出失败"
	print("[TRACE] ", pair, " B=", AudioManager.instance_status(pair.b), " rows=", count, " path=", ProjectSettings.globalize_path(path))
