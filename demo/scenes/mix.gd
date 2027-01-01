extends "res://scripts/music_scene.gd"

const MODES := ["旁路", "闪避 4 dB", "压缩 4:1"]
var mode := 1
var rms := true
var underwater := false

func _begin() -> void:
	super()
	setup.add_shoot(AudioManager)
	setup.configure_mix(AudioManager)
	hud.configure("播放海浪后按空格触发侧链。切换闪避、压缩或旁路，对比背景声电平。按 U 试听水下音效。", {
		KEY_R: "播放海浪", KEY_SPACE: "触发音效", KEY_U: "水下效果", KEY_D: "侧链模式", KEY_P: "峰值 / RMS",
	})

func _handle(key: Key) -> void:
	super(key)
	match key:
		KEY_SPACE:
			AudioManager.play_event("SFX.Shoot")
		KEY_U:
			if underwater and AudioManager.clear_parameter("Depth"):
				underwater = false
			elif not underwater and AudioManager.set_parameter("Depth", 1.0):
				underwater = true
		KEY_D: _change_mode((mode + 1) % MODES.size(), rms)
		KEY_P: _change_mode(mode, not rms)

func _change_mode(next: int, use_rms: bool) -> void:
	if AudioManager.set_sidechain("Music", "SFX" if next else "", -22.0, 4.0, next == 1,
			8.0 if use_rms else 0.0, Vector3(8, 45, 120)):
		mode = next
		rms = use_rms

func _summary(_stats: Dictionary) -> String:
	return "SFX → Music     %s      检测    %s      水下效果    %s\n背景声    %s      阈值   -22 dB      启动 / 保持 / 释放    8 / 45 / 120 ms" % [
		MODES[mode], "RMS 8 ms" if rms else "峰值", "开" if underwater else "关", "播放中" if voice else "已停止"]
