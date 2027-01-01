extends "res://scripts/music_scene.gd"

var forced := false
var cluster: Array[int] = []

func _begin() -> void:
	super()
	setup.add_garden(AudioManager)
	hud.configure("按 R 播放海浪，按 V 切换虚拟化。按 G 同时播放三个邻近声源，组内最多两个实声。", {
		KEY_R: "播放海浪", KEY_V: "虚拟 / 恢复", KEY_G: "声源组开关",
	})

func _handle(key: Key) -> void:
	super(key)
	match key:
		KEY_V:
			if voice != 0 and AudioManager.set_voice_virtual(voice, not forced):
				forced = not forced
		KEY_G:
			if cluster.is_empty():
				for p in [Vector3(0, 0, -2), Vector3(1, 0, -2), Vector3(1.5, 0, -2.5)]:
					var handle := AudioManager.play_event_at("SFX.Garden", p)
					if handle > 0:
						cluster.append(handle)
			else:
				for handle in cluster:
					AudioManager.stop(handle)
				cluster.clear()
		KEY_L:
			forced = false
			cluster.clear()

func _summary(stats: Dictionary) -> String:
	var music := "虚拟" if forced else "播放中"
	return "背景声    %s      组 7    %d 个声源      半径 8 m      实声上限 2\n虚拟化    %d 次      恢复    %d 次      半径检查    %d 次      延后    %d 次" % [
		music if voice else "已停止", cluster.size(), stats.virtualizations, stats.realizations,
		stats.radius_checks, stats.radius_deferred]
