extends RefCounted
## Exercise the plugin through real AudioServer callbacks. Keep the device
## settings untouched and attenuate the test bus after the Kokoro meters.
const COUNT := 128
const FLOOR := 8
const DEFAULT_TARGET := 25
const PHASE_MS := 3000
const SAMPLE_INTERVAL_MS := 15
const FADE_LEAD_MS := 80
const CALLBACK_TIMEOUT_MS := 1500
const REASON_PARAMETRIC_BANK := 5

func _submit_poses(manager: KokoroAudioManager, group: PackedInt64Array, positions: PackedVector3Array, stats: Dictionary) -> bool:
	var t := float(stats.sample_position) / float(stats.sample_rate)
	for i in group.size():
		var angle := TAU * (float(i) / COUNT + 2.0 * t)
		var el := 1.2 * sin(angle - TAU * t)
		positions[i] = Vector3(sin(angle) * cos(el), sin(el), -cos(angle) * cos(el))
	return manager.set_emitter_positions(group, positions)

func _failed(manager: KokoroAudioManager, stage: String, reason: String) -> bool:
	print("[HRTF] failed stage=", stage, " reason=", reason, " stats=", manager.stats(), " probe=", manager.motion_sample())
	return false

# Dummy can batch callbacks across the phase boundary. Wait outside the
# measured windows so the trace keeps every sample and its original length.
func _wait_for_fade(tree: SceneTree, manager: KokoroAudioManager, fade_frame: int) -> bool:
	var start := Time.get_ticks_msec()
	var frames := 0
	var peak := -1.0
	while Time.get_ticks_msec() - start < CALLBACK_TIMEOUT_MS:
		frames = int(manager.stats().sample_position) - fade_frame
		peak = float(manager.bus_meter("Background").get("peak", -1.0))
		if not is_finite(peak) or peak < 0.0:
			return _failed(manager, "recover", "invalid background meter")
		if frames > 0 and peak == 0.0:
			print("[HRTF] fade frames=", frames, " extra_wait_ms=", Time.get_ticks_msec() - start)
			return true
		await tree.process_frame
	return _failed(manager, "recover", "background fade timeout frames=%d peak=%s" % [frames, peak])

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
				return _failed(manager, "setup", "invalid target")
			target = int(value)
	print("[HRTF] target=", target)
	var four := "--hrtf-four-listeners" in OS.get_cmdline_user_args()
	print("[HRTF] listeners=", 4 if four else 1)
	if four:
		var views := []
		for direction: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]:
			views.append({"camera": Transform3D(Basis.looking_at(direction), direction * 0.25)})
		if not manager.set_listeners(views):
			return _failed(manager, "setup", "set listeners")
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
		return _failed(manager, "setup", "configure pressure event")
	var smooth := "--hrtf-smooth-pause" in OS.get_cmdline_user_args()
	print("[HRTF] smooth_pause=", smooth)
	var background_name := event.event_name
	if smooth:
		var background := event.duplicate() as AudioEvent
		background.event_name = "HRTF.Background"
		background.bus = "Background"
		# Keep all 128 physical slots. A silent bus would otherwise
		# virtualize the group before the pause command reaches the mixer.
		background.below_threshold_policy = 0 # Continue
		if not manager.create_bus(background.bus, "Master") or not manager.add_event(background):
			return _failed(manager, "setup", "configure background bus")
		background_name = background.event_name
	var emitters := PackedInt64Array()
	var positions := PackedVector3Array()
	for i in COUNT:
		var id := manager.create_emitter()
		if id <= 0:
			return _failed(manager, "setup", "create emitter")
		emitters.append(id)
		positions.append(Vector3.FORWARD)
	if not manager.set_emitter_positions(emitters, positions):
		return _failed(manager, "setup", "set positions")
	var handles: Array[int] = []
	for i in COUNT:
		var handle := manager.play_event_from_emitter(event.event_name if i < FLOOR else background_name, emitters[i])
		if handle <= 0:
			return _failed(manager, "setup", "start voice")
		handles.append(handle)
	if not manager.probe_motion(handles[0]):
		return _failed(manager, "setup", "enable probe")
	var still := "--hrtf-still" in OS.get_cmdline_user_args()
	# Engine time can advance before the Dummy driver consumes the play batch.
	# Keep the warm-up outside all measured phases and bound it in wall time.
	var warmup := Time.get_ticks_msec()
	var minimum_ms := 6000 if still else 200
	while true:
		await tree.process_frame
		var elapsed := Time.get_ticks_msec() - warmup
		if elapsed < minimum_ms:
			continue
		var ready := manager.stats()
		if ready.real_voices == COUNT and ready.binaural_target_percent == target and manager.motion_sample().get("voice", 0) == handles[0]:
			break
		if elapsed >= minimum_ms + CALLBACK_TIMEOUT_MS:
			return _failed(manager, "setup", "audio callback warm-up timeout")
	if still:
		print("[HRTF] before movement=",manager.stats().binaural_voice_limit)
	var rate := int(manager.stats().sample_rate)
	var fallback := rate not in [44100, 48000]
	print("[HRTF] driver=", AudioServer.get_driver_name(), " rate=", rate,
		" bank=", "parametric" if fallback else "measured")
	var previous_profile := -1
	var fade_frame := -1
	var settle_frames := ceili(rate * 0.1)
	for phase in ["move", "recover", "resume"]:
		var playing := FLOOR if phase == "recover" else COUNT
		var group := emitters.slice(0, playing)
		positions.resize(playing)
		var max_pending := 0
		if smooth and phase == "recover":
			if fade_frame < 0:
				return _failed(manager, phase, "background fade not started")
			if not await _wait_for_fade(tree, manager, fade_frame):
				return false
		for i in range(FLOOR, COUNT):
			if phase == "recover":
				manager.pause(handles[i])
			elif phase == "resume":
				manager.resume(handles[i])
		if smooth and phase == "resume":
			manager.set_bus_volume("Background", 1.0)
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
		var profile_counts := [0, 0, 0, 0]
		var changes := 0
		var retries := 0
		# Start the pose batch immediately. Sample from the first frame,
		# including the first audio window after resuming paused voices.
		var first := manager.stats()
		var initial := int(first.sample_position)
		if not _submit_poses(manager, group, positions, first):
			return _failed(manager, phase, "initial pose batch")
		while Time.get_ticks_msec() - start < PHASE_MS:
			await tree.process_frame
			var now := Time.get_ticks_msec()
			if now < next:
				continue
			next = now + SAMPLE_INTERVAL_MS
			# Keep rendering and counting the full group through the fade.
			# Leave room for the host to submit and observe the 5 ms fader.
			if smooth and phase == "move" and fade_frame < 0 and now - start >= PHASE_MS - FADE_LEAD_MS:
				if manager.bus_meter("Background").get("peak", 0.0) <= 0.0:
					return _failed(manager, phase, "background was silent before fade")
				fade_frame = int(manager.stats().sample_position)
				manager.set_bus_volume("Background", 0.0)
			var stats := manager.stats()
			# Pause/resume commands only take effect as audio blocks render.
			var settled: bool = stats.sample_position - initial >= settle_frames
			if stats.real_voices != COUNT or (settled and stats.paused_voices != COUNT - playing):
				return _failed(manager, phase, "unexpected voice counts " + str(stats))
			if stats.binaural_target_percent != target or stats.dropped_commands != 0:
				return _failed(manager, phase, "budget or command loss " + str(stats))
			max_pending = maxi(max_pending, stats.pending_commands)
			var probe := manager.motion_sample()
			# A concurrent audio-thread publication can make a read empty.
			# Retry on the main thread without skipping this observation.
			for attempt in 2:
				if not probe.is_empty():
					break
				probe = manager.motion_sample()
				retries += 1
			var profile := int(probe.get("selected", -1))
			if probe.get("voice", 0) != handles[0]:
				return _failed(manager, phase, "invalid motion probe " + str(probe))
			if fallback:
				if profile != AudioEvent.PROFILE_PARAMETRIC or probe.get("reason", -1) != REASON_PARAMETRIC_BANK:
					return _failed(manager, phase, "expected parametric fallback " + str(probe))
			elif profile < AudioEvent.PROFILE_HRTF_LOW or profile > AudioEvent.PROFILE_HRTF_HIGH:
				return _failed(manager, phase, "expected measured HRTF " + str(probe))
			profile_counts[profile - AudioEvent.PROFILE_PARAMETRIC] += 1
			if previous_profile >= 0 and profile != previous_profile:
				changes += 1
			previous_profile = profile
			min_limit = mini(min_limit, stats.binaural_voice_limit)
			max_limit = maxi(max_limit, stats.binaural_voice_limit)
			var current_peak := float(manager.bus_meter("Master").get("peak", 0.0))
			if not is_finite(current_peak) or not is_finite(stats.binaural_render_percent):
				return _failed(manager, phase, "nonfinite meter or cost")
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
			if not _submit_poses(manager, group, positions, stats):
				return _failed(manager, phase, "pose batch")
		var end := manager.stats()
		if smooth and phase == "resume" and manager.bus_meter("Background").get("peak", 0.0) <= 0.0:
			return _failed(manager, phase, "background silent after resume")
		if end.sample_position <= initial or end.paused_voices != COUNT - playing or poses == 0 or peak <= 0.0:
			return _failed(manager, phase, "incomplete phase or silent master " + str(end))
		if trace:
			for i in poses:
				var sample := samples[i]
				print("[HRTF] trace,%s,%d,%d,%.1f" % [phase, sample.x, sample.y, sample.z])
		costs.sort()
		var p95 := costs[ceili(poses * 0.95) - 1]
		print("[HRTF] ", phase, " playing=", playing, " min=", min_limit, " max=", max_limit,
			" parametric=", profile_counts[0], " low=", profile_counts[1], " medium=", profile_counts[2], " high=", profile_counts[3], " changes=", changes,
			" end=", end.binaural_voice_limit, " poses=", poses, " retries=", retries, " max_pending=", max_pending, " peak=", peak, " min_peak=", min_peak, " silent=", silent, " above_target=", above_target, " sampled_render_p95_pct=", p95)
		if end.dropped_commands != 0 or p95 <= 0.0:
			return _failed(manager, phase, "command loss or zero p95 " + str(end))
		if min_limit < FLOOR or max_limit > ceiling or end.dropped_notifications != 0:
			return _failed(manager, phase, "invalid limit or notification loss " + str(end))
	if not manager.probe_motion(0):
		return _failed(manager, "cleanup", "disable probe")
	if four and not manager.set_listeners([{"camera": Transform3D.IDENTITY}]):
		return _failed(manager, "cleanup", "reset listeners")
	for h in handles:
		if not manager.try_stop(h):
			return _failed(manager, "cleanup", "stop voice")
	if not manager.enable_hrtf(false):
		return _failed(manager, "cleanup", "disable HRTF")
	for id in emitters:
		manager.destroy_emitter(id)
	var deadline := Time.get_ticks_msec() + CALLBACK_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		var stopped := manager.stats()
		if stopped.dropped_commands != 0 or stopped.dropped_notifications != 0:
			return _failed(manager, "cleanup", "loss during teardown")
		if stopped.real_voices == 0 and stopped.resident_effect_bytes == 0 and stopped.binaural_voice_limit == 0 and stopped.pending_commands == 0:
			print("[HRTF] stopped voices=0 effects=0 pending=0 drops=0")
			return true
	return _failed(manager, "cleanup", "teardown timeout")
