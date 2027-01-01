extends "res://scripts/music_scene.gd"

var muted := false
var energy := 0.75
var automatic := false
var phase := 0.0

func _begin() -> void:
	super()
	setup.add_shoot(AudioManager)
	AudioManager.add_limiter_effect("Master", 0.95)
	hud.configure("按 R 开始流式循环，连续按空格试听随机音效。第 5 个并发音效会抢占最早的一声。", {
		KEY_R: "播放海浪", KEY_SPACE: "随机音效", KEY_M: "背景声静音", KEY_E: "自动增益",
	})

func _tick(delta: float) -> void:
	if automatic:
		phase += delta
		energy = 0.5 + 0.5 * sin(phase)
		AudioManager.set_parameter("MusicEnergy", energy)

func _handle(key: Key) -> void:
	super(key)
	match key:
		KEY_SPACE:
			AudioManager.play_event("SFX.Shoot")
		KEY_M:
			muted = not muted
			AudioManager.set_bus_mute("Music", muted)
		KEY_E:
			automatic = not automatic

func _summary(stats: Dictionary) -> String:
	return "Music.Loop    %s      总线    %s      MusicEnergy    %.2f  ·  %s\nSFX.Shoot    两个随机片段      历史最高并发    %d" % [
		"循环播放" if voice else "已停止", "静音" if muted else "正常", energy,
		"自动" if automatic else "固定", stats.peak_voices]
