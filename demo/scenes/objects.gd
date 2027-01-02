extends "res://scripts/test_scene.gd"

signal footfall(is_a: bool, id: int, surface: String)

const Pad := preload("res://scripts/footstep_pad.gd")
const WALK_RATES := [75, 110, 160]
var actors := preload("res://scripts/object_demo.gd").new()
var left := Pad.new()
var right := Pad.new()
var rate := 0
var walking := false
var next_step := 0
var pending := {}
var recording := 0
var show_trace := false
var submit_error := ""
var explanation := "A 和 B 是两个对象。每踩一步，都会创建一个新的播放实例。"
var hint := "按 3 给 A 换地面，再按 6 只换一步。注意听第二步落在哪里。"

func _begin() -> void:
	setup.add_actors(AudioManager)
	actors.setup(AudioManager, $Actors/ActorA, $Actors/ActorB)
	rate = int(AudioManager.stats().sample_rate)
	hud.configure("两台机器人共用同一个脚步事件。按空格听左右对比，或直接点机器人试听。", {
		KEY_SPACE: "左右对比", KEY_3: "换 A 地面", KEY_4: "A 变速", KEY_5: "A 连走", KEY_6: "只换一步",
		KEY_7: "恢复默认", KEY_8: "A 优先级", KEY_X: "移除 A", KEY_T: "缺音追踪",
	})
	for pad in [left, right]:
		var key := KEY_1 if pad == left else KEY_2
		pad.build(pad == left)
		pad.pressed.connect(_on_action.bind(key))
		hud.add_child(pad)
		hud.buttons[key] = pad
	right.configure(actors.ACTOR_B_SURFACE, "常速  ·  单步试听")
	_update_controls()

func _update_controls() -> void:
	var present := actors.has_actor_a()
	var pace := actors.SPEED_STEPS.find(actors.actor_a_speed)
	left.configure(actors.actor_a_surface if present else "", "%s  ·  %d 步/分" % [
		["慢走", "常速", "快跑"][pace], WALK_RATES[pace]])
	hud.buttons[KEY_5].text = "5   停下 A" if walking else "5   A 连走"
	hud.buttons[KEY_X].text = "X   移除 A" if present else "X   重建 A"
	for key in [KEY_SPACE, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_T]:
		hud.buttons[key].disabled = not present or (key == KEY_T and recording != 0)

func _interval() -> int:
	return roundi(rate * 60.0 / WALK_RATES[actors.SPEED_STEPS.find(actors.actor_a_speed)])

func _queue(is_a: bool, frame: int, override_surface := "") -> void:
	var id := actors.step(is_a, frame, override_surface)
	if not id:
		submit_error = "脚步提交失败。"
		return
	var surface := actors.actor_a_surface if is_a else actors.ACTOR_B_SURFACE
	pending[id] = {"left": is_a, "surface": surface if override_surface.is_empty() else override_surface}

func _cancel_pending(both: bool) -> void:
	# Changing or removing A must not cancel B's second step in the comparison.
	for id in pending.keys():
		if both or pending[id].left:
			if AudioManager.stop_instance(id):
				pending.erase(id)

func _tick(_delta: float) -> void:
	var row := AudioManager.poll_voice_event()
	while not row.is_empty():
		var id: int = row.get("instance", 0)
		if pending.has(id) and row.kind in ["Started", "Rejected", "Cancelled"]:
			if row.kind != "Cancelled":
				var pad := left if pending[id].left else right
				pad.step(id, pending[id].surface, row.kind == "Rejected")
				if row.kind == "Started":
					footfall.emit(pending[id].left, id, pending[id].surface)
			pending.erase(id)
		row = AudioManager.poll_voice_event()
	if walking:
		var now := int(AudioManager.stats().sample_position)
		if now + roundi(rate * 0.07) >= next_step:
			next_step = maxi(next_step, now + roundi(rate * 0.025))
			_queue(true, next_step)
			next_step += _interval()

func _handle(key: Key) -> void:
	var frame := int(AudioManager.stats().sample_position) + roundi(rate * 0.05)
	var gap := roundi(rate * 0.62)
	submit_error = ""
	show_trace = key == KEY_T
	if key not in [KEY_1, KEY_2, KEY_8, KEY_L]:
		_cancel_pending(key in [KEY_SPACE, KEY_T])
		next_step = frame + _interval()
	match key:
		KEY_SPACE:
			_queue(true, frame)
			_queue(false, frame + gap)
			next_step = frame + gap + _interval()
			explanation = "先听左侧 A 的%s，再听右侧 B 的木地板。" % Pad.MATERIAL[actors.actor_a_surface]
			hint = "两边现在都是木地板。按 3 让 A 换回金属板。" if actors.actor_a_surface == "Wood" else "两边触发同一个事件。地面决定选用哪段录音。"
		KEY_1, KEY_2:
			_queue(key == KEY_1, frame)
			explanation = "A 按自己的地面播放脚步。" if key == KEY_1 else "B 始终站在木地板上。修改 A 不会改变 B。"
			hint = "连续点击，每次播放会获得新的实例编号。"
		KEY_3:
			actors.toggle_actor_a_surface()
			_queue(true, frame)
			explanation = "A 换到了%s。之后的每一步都用新地面，B 不受影响。" % Pad.MATERIAL[actors.actor_a_surface]
			hint = "这是对象设置。按 6 试听仅一次生效的覆盖。"
		KEY_6:
			var once := actors.other_surface()
			_queue(true, frame, once)
			_queue(true, frame + gap)
			next_step = frame + gap + _interval()
			explanation = "A 的第一步临时用%s，第二步自动回到%s。" % [Pad.MATERIAL[once], Pad.MATERIAL[actors.actor_a_surface]]
			hint = "临时地面只用于第一个实例，A 的地面设置保持不变。"
		KEY_4, KEY_5:
			if key == KEY_4:
				actors.cycle_actor_a_speed()
				walking = true
			else:
				walking = not walking
			if walking:
				_queue(true, frame)
				next_step = frame + _interval()
			explanation = "A 正在连续走路。步速越快，落脚越密、声音越响。" if walking else "A 已停下，地面和步速保留。"
			hint = "按 4 调整 A 的步速，按 5 启停连走。"
		KEY_7:
			actors.clear_actor_a_overrides()
			next_step = frame + _interval()
			_queue(true, frame)
			explanation = "清除了 A 的地面和步速设置。现在使用全局默认值，金属板、慢走。"
			hint = "B 仍按自己的设置踩木地板。"
		KEY_8:
			actors.cycle_actor_a_importance()
			explanation = "优先级偏移    A  %+d     B  %+d" % [actors.actor_a_bias, actors.ACTOR_B_BIAS]
			hint = "声部不足时优先保留重要的声音。优先级不改变音量。"
		KEY_X:
			walking = false
			if actors.has_actor_a():
				actors.destroy_actor_a()
				explanation = "已移除 A，同时停止它的脚步和预约。"
				hint = "按 2 仍可听到 B。按 X 重建 A。"
			else:
				actors.create_actor_a()
				explanation = "已按之前的地面和步速重新创建 A。"
				hint = "按空格再次对比左右脚步。"
		KEY_T:
			walking = false
			_trace_steps()
		KEY_L:
			walking = false
			pending.clear()
			explanation = "已停止播放并取消预约。"
			hint = "按空格重新试听。"
	_update_controls()

func _summary(_stats: Dictionary) -> String:
	return explanation + "\n" + (submit_error if submit_error else hint)

func _trace_steps() -> void:
	recording = AudioManager.subscribe_trace(512)
	if not recording:
		submit_error = "无法开始录制。"
		return
	AudioManager.set_playback_diagnostics(true)
	var pair := actors.schedule_missing_step()
	if not pair.is_empty():
		pending[pair.a] = {"left": true, "surface": actors.actor_a_surface}
		pending[pair.b] = {"left": false, "surface": "Sand"}
	explanation = "让 A、B 同时踩一步。这次单独给 B 指定沙地。"
	hint = "正在追踪两个实例…"
	# A scene change disconnects this callback even if the trace is pending.
	get_tree().create_timer(0.4).timeout.connect(_finish_trace.bind(pair), CONNECT_ONE_SHOT)

func _finish_trace(pair: Dictionary) -> void:
	if not is_inside_tree():
		return
	AudioManager.set_playback_diagnostics(false)
	var path := "user://steps-%d-%d.jsonl" % [OS.get_process_id(), Time.get_ticks_usec()]
	var count := AudioManager.export_voice_trace(path, recording) if not pair.is_empty() else -1
	AudioManager.unsubscribe_trace(recording)
	recording = 0
	_update_controls()
	if pair.is_empty():
		if show_trace:
			submit_error = "预约失败。"
		return
	var status := AudioManager.instance_status(pair.b)
	print("[TRACE] ", pair, " B=", status, " rows=", count, " path=", ProjectSettings.globalize_path(path))
	if not show_trace:
		return
	if status.get("reason") == "Conditions":
		explanation = "B 的沙地没有匹配的录音，这一步没响。按 2 确认 B 仍在木地板上。"
		hint = "Rejected (Conditions)    " + ("已导出 %d 行，路径见控制台" % count if count >= 0 else "导出失败")
	else:
		hint = "B 的播放状态为 " + str(status.get("state", "未知"))
