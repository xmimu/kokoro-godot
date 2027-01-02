extends "res://spaces/sound_space.gd"

func _start() -> void:
	if not host.loop: host._handle(KEY_R)

func _readout(_stats: Dictionary) -> void:
	var z: float = host.player.position.z
	var area := "庭院" if z>3 else ("大厅" if z>-3 else ("走廊" if z>-9 else "电台室"))
	if host.motor:
		show_state("%s    ·    汽车经过" % area,
			"多普勒 ×%.3f    遮挡 %d/5    中频 %d%%" % [
				AudioManager.motion_sample().get("pitch",1.0),host.car_hits,roundi(host.car_probe.gain.y*100)])
	else:
		show_state("%s    ·    门%s    ·    %s" % [area,"关闭" if host.closed else "打开",host.MATERIALS[host.material]],
			"遮挡  %d / 5     ·     绕行延时  %.1f ms" % [host.hits,host.bend*1000])

func _action(key: Key) -> void:
	if key in [KEY_E,KEY_M,KEY_SPACE,KEY_V,KEY_B,KEY_R]: host._handle(key)
