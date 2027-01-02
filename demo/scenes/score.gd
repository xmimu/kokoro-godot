extends "res://scripts/test_scene.gd"

const BPM := 120
var display := preload("res://scripts/score_display.gd").new()
var actor := 0
var parent := 0
var next_segment := {}
var hit := {}
var segment_start := -1
var chime_start := -1
var last_drums := 100.0
var rate := 0
var message := ""

func _begin() -> void:
	hud.configure("拖动推子单听旋律或鼓组。按 Q 在小节线上换段，按 J 在拍点加入铃音。", {
		KEY_G: "播放 / 停止", KEY_E: "鼓组开关", KEY_Q: "切换段落", KEY_J: "加入铃音",
	})
	rate = int(AudioManager.stats().sample_rate)
	hud.add_child(display)
	display.build(setup.SCORE_FILES)
	if not setup.add_score(AudioManager):
		message = "音乐素材加载失败"
		return
	actor = AudioManager.create_audio_object()
	AudioManager.add_limiter_effect("Master", 0.95)
	display.faders[0].value_changed.connect(_gain.bind("Synth"))
	display.faders[1].value_changed.connect(_gain.bind("Drums"))
	_start()

func _gain(percent: float, parameter: String) -> void:
	if not AudioManager.set_parameter(parameter, percent / 100.0):
		message = "音量调整失败"

func _lead() -> int:
	return int(AudioManager.stats().sample_position) + roundi(rate * 0.12)

func _start() -> void:
	var start := _lead()
	var clock := [{"beat": 0, "bpm": BPM, "beats_per_bar": 4}]
	next_segment = AudioManager.post_music(actor, start, clock, {
		"role": "segment", "grid": "bar", "at": start, "tracks": setup.score_tracks()})
	parent = next_segment.get("parent_id", 0)
	message = "" if parent else "无法启动双轨，请按 G 重试"

func _clear() -> void:
	parent = 0
	next_segment = {}
	hit = {}
	segment_start = -1
	chime_start = -1
	display.section = 0
	message = ""

func _handle(key: Key) -> void:
	if not actor:
		return
	match key:
		KEY_L:
			_clear()
		KEY_G:
			if not parent:
				_start()
			elif AudioManager.stop_instance(parent):
				_clear()
		KEY_E:
			var drums := display.faders[1]
			if drums.value > 0:
				last_drums = drums.value
				drums.value = 0
			else:
				drums.value = last_drums
		KEY_Q:
			if segment_start >= 0 and next_segment.is_empty():
				next_segment = AudioManager.schedule_music(parent, {
					"role": "segment", "grid": "bar", "at": _lead(), "retries": 1,
					"crossfade_frames": roundi(rate * 0.125), "tracks": setup.score_tracks(display.section == 0)})
				message = "段落预约失败" if next_segment.is_empty() else ""
		KEY_J:
			if segment_start >= 0 and hit.is_empty():
				hit = AudioManager.schedule_music(parent, {
					"role": "stinger", "grid": "beat", "at": _lead(), "tracks": [{"event": "Score.Chime"}]})
				message = "铃音预约失败" if hit.is_empty() else ""

func _notice(row: Dictionary) -> void:
	if not parent or row.get("parent_id") != parent:
		return
	var segment: bool = row.sync_group == next_segment.get("sync_group")
	if not segment and row.sync_group != hit.get("sync_group"):
		return
	if row.kind == "Deferred":
		next_segment.target_sample = row.target_sample
		return
	if row.kind == "Started":
		if segment:
			if segment_start >= 0:
				display.section = 1 - display.section
			segment_start = row.sample_position
		else:
			chime_start = row.sample_position
	elif row.kind in ["Rejected", "Cancelled"]:
		if segment and segment_start < 0:
			_clear()
		message = "未起播 · " + str(row.get("reason", row.kind))
	else:
		return
	if segment:
		next_segment = {}
	else:
		hit = {}

func _tick(_delta: float) -> void:
	var row := AudioManager.poll_voice_event()
	while not row.is_empty():
		_notice(row)
		row = AudioManager.poll_voice_event()
	var now := int(AudioManager.stats().sample_position)
	var frames := rate * 60.0 / BPM
	display.beat = fposmod((now - segment_start) / frames, display.BEATS) if segment_start >= 0 else -1.0
	display.pending_beat = -1.0
	if not next_segment.is_empty() and segment_start >= 0:
		display.pending_beat = fposmod((next_segment.target_sample - segment_start) / frames, display.BEATS)
		if display.pending_beat == 0:
			display.pending_beat = display.BEATS
	display.chime = chime_start >= 0 and now - chime_start < frames
	display.queue_redraw()

func _summary(stats: Dictionary) -> String:
	if not message.is_empty():
		return message
	if not parent:
		return "已停止    按 G 从第一小节重新播放"
	if segment_start < 0:
		return "双轨就绪后同步播放"
	var info := "第 %d 小节  /  第 %d 拍" % [1 + int(display.beat) / 4, 1 + int(display.beat) % 4]
	if not next_segment.is_empty():
		info += "      %.1f 秒后切换到 %s" % [maxf(0, (next_segment.target_sample - stats.sample_position) / float(rate)),
			display.LABELS[1 - display.section]]
	if not hit.is_empty():
		info += "      铃音已预约"
	elif display.chime:
		info += "      ♪  铃音"
	return info
