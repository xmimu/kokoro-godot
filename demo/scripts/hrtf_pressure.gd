extends RefCounted
## Exercise the plugin through real AudioServer callbacks. Keep the device
## settings untouched and attenuate the test bus after the Kokoro meters.
const COUNT := 128
const FLOOR := 8
const DEFAULT_TARGET := 25

func run(tree: SceneTree, manager: KokoroAudioManager) -> bool:
	var target := DEFAULT_TARGET
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hrtf-target="):
			var value := arg.trim_prefix("--hrtf-target=")
			if not value.is_valid_int() or int(value) < 10 or int(value) > 90:
				return false
			target = int(value)
	print("[HRTF] target=", target)
	var event := AudioEvent.new()
	event.event_name = "HRTF.Pressure"
	event.clips = PackedStringArray(["res://audio/pickup.wav"])
	event.looping = true
	event.spatial = true
	event.volume = 0.005
	event.min_distance = 1.0
	event.max_distance = 24.0
	event.max_instances = 0
	if not manager.add_event(event) or not manager.enable_adaptive_hrtf(FLOOR, COUNT, target):
		return false
	var handles: Array[int] = []
	for i in COUNT:
		var handle := manager.play_event_at(event.event_name, Vector3.FORWARD)
		if handle <= 0:
			return false
		handles.append(handle)
	await tree.create_timer(0.2).timeout
	print("[HRTF] driver=", AudioServer.get_driver_name(), " rate=", manager.stats().sample_rate)
	for phase in ["move", "recover", "resume"]:
		var playing := FLOOR if phase == "recover" else COUNT
		for i in range(FLOOR, COUNT):
			if phase == "recover":
				manager.pause(handles[i])
			elif phase == "resume":
				manager.resume(handles[i])
		await tree.create_timer(0.1).timeout
		var start := Time.get_ticks_msec()
		var next := start
		var min_limit := COUNT
		var max_limit := 0
		var peak := 0.0
		var poses := 0
		var costs: Array[float] = []
		var initial := int(manager.stats().sample_position)
		while Time.get_ticks_msec() - start < 3000:
			await tree.process_frame
			var now := Time.get_ticks_msec()
			if now < next:
				continue
			next = now + 15
			var stats := manager.stats()
			if stats.real_voices != COUNT or stats.paused_voices != COUNT - playing:
				return false
			if stats.binaural_target_percent != target or stats.dropped_commands != 0:
				return false
			min_limit = mini(min_limit, stats.binaural_voice_limit)
			max_limit = maxi(max_limit, stats.binaural_voice_limit)
			var current_peak := float(manager.bus_meter("Master").get("peak", 0.0))
			if not is_finite(current_peak) or not is_finite(stats.binaural_render_percent):
				return false
			peak = maxf(peak, current_peak)
			costs.append(stats.binaural_render_percent)
			poses += 1
			var t := float(stats.sample_position) / float(stats.sample_rate)
			for i in playing:
				var angle := TAU * (float(i) / COUNT + 2.0 * t)
				var el := 1.2 * sin(angle - TAU * t)
				manager.set_voice_position(handles[i], Vector3(sin(angle) * cos(el), sin(el), -cos(angle) * cos(el)))
		var end := manager.stats()
		if end.sample_position <= initial or poses == 0 or peak <= 0.0:
			return false
		costs.sort()
		var p95 := costs[ceili(poses * 0.95) - 1]
		print("[HRTF] ", phase, " playing=", playing, " min=", min_limit, " max=", max_limit,
			" end=", end.binaural_voice_limit, " poses=", poses, " peak=", peak, " sampled_render_p95_pct=", p95)
		if end.dropped_commands != 0 or p95 <= 0.0:
			return false
		if min_limit < FLOOR or max_limit > COUNT or end.dropped_notifications != 0:
			return false
	for h in handles:
		manager.stop(h)
	if not manager.enable_hrtf(false):
		return false
	await tree.create_timer(0.3).timeout
	var stopped := manager.stats()
	return stopped.real_voices == 0 and stopped.resident_effect_bytes == 0 and stopped.binaural_voice_limit == 0
