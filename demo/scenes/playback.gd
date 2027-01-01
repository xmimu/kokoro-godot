extends "res://scripts/music_scene.gd"

var muted := false
var energy := 0.75
var automatic := false
var phase := 0.0
var music_object := 0
var parent := 0
var next_segment := {}
var fire := false

func _begin() -> void:
	super()
	setup.add_shoot(AudioManager)
	setup.add_music_layers(AudioManager)
	music_object = AudioManager.create_audio_object()
	AudioManager.add_limiter_effect("Master", 0.95)
	hud.configure("按 G 同步播放海浪和溪流，按 E 自动混合。Q 在下一小节切换篝火，J 在下一拍加入提示音。", {
		KEY_R: "播放海浪", KEY_SPACE: "随机音效", KEY_M: "背景声静音", KEY_E: "自动增益",
		KEY_G: "双轨开关", KEY_Q: "切换段落", KEY_J: "单次提示",
	})

func _tick(delta: float) -> void:
	if not next_segment.is_empty():
		var state := str(AudioManager.instance_status(next_segment.children[0].instance).get("state"))
		if state == "Playing":
			fire = not fire
			next_segment = {}
		elif state in ["Rejected", "Cancelled", "Finished"]:
			next_segment = {}
	if parent and AudioManager.instance_status(parent).get("state") in ["Rejected", "Cancelled", "Finished"]:
		parent = 0
	if automatic:
		phase += delta
		energy = 0.5 + 0.5 * sin(phase)
		AudioManager.set_parameter("MusicEnergy", energy)

func _handle(key: Key) -> void:
	super(key)
	match key:
		KEY_L:
			parent = 0
			next_segment = {}
		KEY_G:
			if parent:
				if AudioManager.stop_instance(parent):
					parent = 0
					next_segment = {}
			else:
				var start := _lead()
				var clock := [{"beat": 0, "bpm": 123, "beats_per_bar": 4}, {"beat": 7, "bpm": 137, "beats_per_bar": 4}]
				var group := AudioManager.post_music(music_object, start, clock, {
					"role": "segment", "grid": "beat", "at": start, "retries": 1, "tracks": setup.music_tracks()})
				parent = group.get("parent_id", 0)
				fire = false
		KEY_Q:
			if parent and next_segment.is_empty():
				next_segment = AudioManager.schedule_music(parent, {
					"role": "segment", "grid": "bar", "at": _lead(), "retries": 1,
					"crossfade_frames": roundi(AudioServer.get_mix_rate() * 0.35),
					"tracks": setup.music_tracks() if fire else [{"event": "Layer.Fire"}]})
		KEY_J:
			if parent:
				AudioManager.schedule_music(parent, {
					"role": "stinger", "grid": "beat", "at": _lead(), "tracks": [{"event": "Layer.Chime"}]})
		KEY_SPACE:
			AudioManager.play_event("SFX.Shoot")
		KEY_M:
			muted = not muted
			AudioManager.set_bus_mute("Music", muted)
		KEY_E:
			automatic = not automatic

func _lead() -> int:
	return int(AudioManager.stats().sample_position) + roundi(AudioServer.get_mix_rate() * 0.15)

func _summary(_stats: Dictionary) -> String:
	var section := "篝火" if fire else "海浪 + 溪流"
	if not parent:
		section = "已停止"
	var target := "切换帧   %d" % next_segment.target_sample if not next_segment.is_empty() else ""
	return "单轨    %s      总线    %s      MusicEnergy    %.2f  ·  %s\n段落    %s      父实例    %d      %s" % [
		"循环播放" if voice else "已停止", "静音" if muted else "正常", energy,
		"自动" if automatic else "固定", section, parent, target]
