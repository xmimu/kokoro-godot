extends "res://scripts/music_scene.gd"

const CEILING := 0.039810717 # −28 dBTP, intentionally low to make bypass audible

var combat := 0
var pause_mix := 0
var weight := 1.0
var player := 1.0
var slot := -1
var bypassed := false

func _begin() -> void:
	super()
	setup.add_shoot(AudioManager)
	var frames := roundi(AudioServer.get_mix_rate() * 0.005)
	AudioManager.set_bus_latency_compensation("Master", frames)
	slot = AudioManager.add_true_peak_limiter("Master", CEILING, frames)
	AudioManager.set_bus_volume("Music", 0.35)
	AudioManager.save_snapshot("combat")
	AudioManager.set_bus_volume("Music", 0.12)
	AudioManager.set_bus_volume("SFX", 0.08)
	AudioManager.save_snapshot("pause")
	AudioManager.set_bus_volume("Music", 1.0)
	AudioManager.set_bus_volume("SFX", 1.0)
	hud.configure("按 R 播放，空格开火。进入战斗后背景声让位，暂停时两轨变轻，继续后回到战斗混音。", {
		KEY_R:"播放海浪", KEY_SPACE:"开火", KEY_A:"进出战斗", KEY_P:"暂停 / 继续",
		KEY_W:"战斗强度", KEY_V:"背景音量", KEY_B:"限幅旁路"})

func _handle(key: Key) -> void:
	super(key)
	match key:
		KEY_SPACE: AudioManager.play_event("SFX.Shoot")
		KEY_A:
			if combat:
				AudioManager.pop_mix_layer(combat, 800.0)
				combat = 0
			else:
				combat = AudioManager.push_snapshot("combat", 1, weight, 500.0)
		KEY_P:
			if pause_mix:
				AudioManager.pop_mix_layer(pause_mix, 300.0)
				pause_mix = 0
			else:
				pause_mix = AudioManager.push_snapshot("pause", 2, 1.0, 200.0)
		KEY_W:
			weight = 0.5 if weight == 1.0 else 1.0
			if combat:
				AudioManager.set_mix_layer_weight(combat, weight, 250.0)
		KEY_V:
			player = 0.35 if player == 1.0 else 1.0
			AudioManager.set_user_volume("Music", player)
		KEY_B:
			if AudioManager.set_bus_effect_bypass("Master", slot, not bypassed, 10.0):
				bypassed = not bypassed

func _summary(stats: Dictionary) -> String:
	return "战斗   %s       强度   %.0f%%       暂停   %s       背景音量   %.0f%%\n混音输出   %.1f LUFS  /  400 ms       %.1f dBTP       5 ms 真峰值限幅   %s" % [
		"开" if combat else "关", weight * 100, "开" if pause_mix else "关", player * 100,
		stats.momentary_lufs, linear_to_db(maxf(stats.true_peak, 0.000001)), "旁路" if bypassed else "−28 dBTP"]
