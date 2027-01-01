extends RefCounted
## Exercise the plugin through real AudioServer callbacks. Keep the device
## settings untouched and attenuate the test bus after the Kokoro meters.
const COUNT := 128
const FLOOR := 8
const DEFAULT_TARGET := 25
const PHASE_MS := 3000
const SAMPLE_INTERVAL_MS := 15

func run(tree: SceneTree, manager: KokoroAudioManager) -> bool:
	var target := DEFAULT_TARGET
	var trace := "--hrtf-trace" in OS.get_cmdline_user_args()
	var samples: Array[Vector3] = []
	# Reserve one extra observation for a frame that returns past the deadline.
	if trace:
		samples.resize(ceili(float(PHASE_MS) / SAMPLE_INTERVAL_MS) + 1)
	var fixed := "--hrtf-floor-only" in OS.get_cmdline_user_args()
	var ceiling := FLOOR if fixed else COUNT
	print("[HRTF] ceiling=", ceiling)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hrtf-target="):
			var value := arg.trim_prefix("--hrtf-target=")
			if not value.is_valid_int() or int(value) < 10 or int(value) > 90:
				return false
			target = int(value)
	print("[HRTF] target=", target)
	var event := AudioEvent.new()
	event.event_name = "HRTF.Pressure"
	event.clips = PackedStringArray(["res://audio/current.wav"])
	event.looping = true
	event.spatial = true
	event.volume = 0.005
	event.min_distance = 1.0
	event.max_distance = 24.0
	event.max_instances = 0
	if not manager.add_event(event) or not manager.enable_adaptive_hrtf(FLOOR, ceiling, target):
		return false
	var emitters := PackedInt64Array()
	var positions := PackedVector3Array()
	for i in COUNT:
		var id := manager.create_emitter()
		if id <= 0:
			return false
		emitters.append(id)
		positions.append(Vector3.FORWARD)
	if not manager.set_emitter_positions(emitters, positions):
		return false
	var handles: Array[int] = []
	for i in COUNT:
		var handle := manager.play_event_from_emitter(event.event_name, emitters[i])
		if handle <= 0:
			return false
		handles.append(handle)
	var still := "--hrtf-still" in OS.get_cmdline_user_args()
	await tree.create_timer(6.0 if still else 0.2).timeout
	if still:
		print("[HRTF] before movement=",manager.stats().binaural_voice_limit)
	print("[HRTF] driver=", AudioServer.get_driver_name(), " rate=", manager.stats().sample_rate)
	for phase in ["move", "recover", "resume"]:
		var playing := FLOOR if phase == "recover" else COUNT
		var group := emitters.slice(0, playing)
		positions.resize(playing)
		var max_pending := 0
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
		var silent := 0
		var min_peak := INF
		var poses := 0
		var above_target := 0
		var costs: Array[float] = []
		var initial := int(manager.stats().sample_position)
		while Time.get_ticks_msec() - start < PHASE_MS:
			await tree.process_frame
			var now := Time.get_ticks_msec()
			if now < next:
				continue
			next = now + SAMPLE_INTERVAL_MS
			var stats := manager.stats()
			if stats.real_voices != COUNT or stats.paused_voices != COUNT - playing:
				return false
			if stats.binaural_target_percent != target or stats.dropped_commands != 0:
				return false
			max_pending = maxi(max_pending, stats.pending_commands)
			min_limit = mini(min_limit, stats.binaural_voice_limit)
			max_limit = maxi(max_limit, stats.binaural_voice_limit)
			var current_peak := float(manager.bus_meter("Master").get("peak", 0.0))
			if not is_finite(current_peak) or not is_finite(stats.binaural_render_percent):
				return false
			peak = maxf(peak, current_peak)
			min_peak = minf(min_peak, current_peak)
			if current_peak == 0.0:
				silent += 1
			costs.append(stats.binaural_render_percent)
			if stats.binaural_render_percent > target:
				above_target += 1
			if trace:
				samples[poses] = Vector3(now - start, stats.binaural_voice_limit, stats.binaural_render_percent)
			poses += 1
			var t := float(stats.sample_position) / float(stats.sample_rate)
			for i in playing:
				var angle := TAU * (float(i) / COUNT + 2.0 * t)
				var el := 1.2 * sin(angle - TAU * t)
				positions[i] = Vector3(sin(angle) * cos(el), sin(el), -cos(angle) * cos(el))
			if not manager.set_emitter_positions(group, positions):
				return false
		var end := manager.stats()
		if end.sample_position <= initial or poses == 0 or peak <= 0.0:
			return false
		if trace:
			for i in poses:
				var sample := samples[i]
				print("[HRTF] trace,%s,%d,%d,%.1f" % [phase, sample.x, sample.y, sample.z])
		costs.sort()
		var p95 := costs[ceili(poses * 0.95) - 1]
		print("[HRTF] ", phase, " playing=", playing, " min=", min_limit, " max=", max_limit,
			" end=", end.binaural_voice_limit, " poses=", poses, " max_pending=", max_pending, " peak=", peak, " min_peak=", min_peak, " silent=", silent, " above_target=", above_target, " sampled_render_p95_pct=", p95)
		if end.dropped_commands != 0 or p95 <= 0.0:
			return false
		if min_limit < FLOOR or max_limit > ceiling or end.dropped_notifications != 0:
			return false
	for h in handles:
		if not manager.try_stop(h):
			return false
	if not manager.enable_hrtf(false):
		return false
	for id in emitters:
		manager.destroy_emitter(id)
	var deadline := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		var stopped := manager.stats()
		if stopped.dropped_commands != 0 or stopped.dropped_notifications != 0:
			return false
		if stopped.real_voices == 0 and stopped.resident_effect_bytes == 0 and stopped.binaural_voice_limit == 0 and stopped.pending_commands == 0:
			print("[HRTF] stopped voices=0 effects=0 pending=0 drops=0")
			return true
	return false
