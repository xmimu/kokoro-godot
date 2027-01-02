extends RefCounted

func run(
	scene: Node,
	manager: KokoroAudioManager,
	emitter: KokoroAudioEmitter3D,
	music_event: AudioEvent,
	music_voice: int
) -> bool:
	var tree := scene.get_tree()
	var driver := AudioServer.get_driver_name()
	print("[SMOKE] audio_driver=", driver, " mix_rate=", AudioServer.get_mix_rate())
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--expect-audio-driver=") and driver != arg.trim_prefix("--expect-audio-driver="):
			print("[SMOKE] FAIL: unexpected audio driver: ", driver, " (", arg, ")")
			return false
	print("[SMOKE] AudioManager children including internal output: ", manager.get_child_count(true))
	if not _check_bank(manager) or not _check_logs(manager) or not manager.set_playback_diagnostics(true):
		print("[SMOKE] FAIL: bank diagnostics or diagnostic switch")
		return false
	manager.set_parameter("MusicEnergy", 0.75)
	manager.set_selector("Surface", "Metal")
	manager.save_snapshot("Smoke")
	manager.apply_snapshot("Smoke")
	manager.remove_snapshot("Smoke")
	var voice_fx_ok: bool = manager.add_voice_lowpass_effect(music_voice, 8000.0, 0.7)
	var seek_ok: bool = manager.seek_voice(music_voice, 0.0)
	await tree.create_timer(0.4).timeout
	var stats_music: Dictionary = manager.stats()
	print("[SMOKE] after music: ", stats_music)
	if stats_music.binaural_voice_limit != 0:
		print("[SMOKE] Expected stereo panning on startup")
		return false

	var shoot_voice: int = manager.play_event("SFX.Shoot")
	var spatial_voice: int = emitter.play_event("SFX.Spatial", AudioEvent.PROFILE_HRTF_HIGH)
	print("[SMOKE] shoot_voice=", shoot_voice, " spatial_voice=", spatial_voice)
	await tree.create_timer(0.4).timeout
	var stats_sfx: Dictionary = manager.stats()
	print("[SMOKE] after sfx: ", stats_sfx)

	var ok := true
	var vm_config: Dictionary = manager.voice_management_config()
	print("[SMOKE] voice management config: ", vm_config)
	if not bool(vm_config.get("enabled", false)):
		print("[SMOKE] FAIL: voice management not enabled")
		ok = false
	for key in [
		"real_voices", "virtual_voices", "peak_real_voices", "peak_virtual_voices",
		"virtualizations", "realizations", "radius_checks", "radius_deferred",
		"radius_bucket_overflows", "source_frames_read", "rendered_voice_blocks", "dsp_calls",
	]:
		if not stats_sfx.has(key):
			print("[SMOKE] FAIL: missing voice diagnostics key ", key)
			ok = false
	# The music voice has a per-voice effect, so use a plain Garden loop for
	# explicit virtualization control.
	var garden_a: int = manager.play_event_at("SFX.Garden", Vector3(0.0, 0.0, -2.0))
	await tree.create_timer(0.15).timeout
	if garden_a <= 0 or not manager.virtualize_voice(garden_a):
		print("[SMOKE] FAIL: virtualize_voice command failed")
		ok = false
	await tree.create_timer(0.25).timeout
	var vm_after_virtual: Dictionary = manager.stats()
	print("[SMOKE] after virtualize: ", vm_after_virtual)
	if int(vm_after_virtual.get("virtual_voices", 0)) < 1 or int(vm_after_virtual.get("virtualizations", 0)) < 1:
		print("[SMOKE] FAIL: garden loop did not virtualize")
		ok = false
	if not manager.realize_voice(garden_a):
		print("[SMOKE] FAIL: realize_voice command failed")
		ok = false
	await tree.create_timer(0.3).timeout
	var vm_after_realize: Dictionary = manager.stats()
	print("[SMOKE] after realize: ", vm_after_realize)
	if int(vm_after_realize.get("realizations", 0)) < 1 or int(vm_after_realize.get("real_voices", 0)) < 1:
		print("[SMOKE] FAIL: garden loop did not realize again")
		ok = false
	var garden_b: int = manager.play_event_at("SFX.Garden", Vector3(1.0, 0.0, -2.0))
	var garden_c: int = manager.play_event_at("SFX.Garden", Vector3(1.5, 0.0, -2.5))
	await tree.create_timer(0.25).timeout
	var vm_after_radius: Dictionary = manager.stats()
	print("[SMOKE] after radius cluster: ", vm_after_radius)
	if garden_b <= 0 or garden_c <= 0 or int(vm_after_radius.get("radius_checks", 0)) <= 0 or int(vm_after_radius.get("virtual_voices", 0)) < 1:
		print("[SMOKE] FAIL: radius group demo did not run")
		ok = false
	manager.stop(garden_a)
	manager.stop(garden_b)
	manager.stop(garden_c)
	await tree.create_timer(0.25).timeout
	music_event.volume = 0.4
	manager.events.append(music_event)
	if not manager.reload_events():
		ok = false
	var duplicate_voice := manager.play_event("Music.Loop")
	await tree.create_timer(0.15).timeout
	var rejected := false
	var host_virtual := false
	var recovered := false
	var stream_wait := false
	var stream_ready := false
	var voice_event: Dictionary = manager.poll_voice_event()
	while not voice_event.is_empty():
		if voice_event.get("voice") == garden_a:
			if voice_event.kind == "Virtualized" and voice_event.get("transition") == "HostControl":
				host_virtual = true
			if voice_event.kind == "Realized" and voice_event.get("transition") == "Recovered":
				recovered = true
		if voice_event.get("voice") == music_voice:
			if voice_event.kind == "StreamWaiting":
				stream_wait = true
			if voice_event.kind == "StreamReady":
				stream_ready = true
		if voice_event.get("voice") == duplicate_voice and voice_event.get("reason") == "Concurrency":
			rejected = true
		voice_event = manager.poll_voice_event()
	if not (host_virtual and recovered and stream_wait and stream_ready):
		print("[SMOKE] FAIL: missing transitions ", [host_virtual, recovered, stream_wait, stream_ready])
		ok = false
	if not rejected or manager.stats().get("total_plays") != vm_after_radius.get("total_plays"):
		print("[SMOKE] FAIL: reload bypassed Music.Loop concurrency")
		ok = false
	music_event.steal_oldest = true
	if not manager.reload_events():
		ok = false
	var replacement := manager.play_event("Music.Loop")
	await tree.create_timer(0.15).timeout
	var after_reload: Dictionary = manager.stats()
	print("[SMOKE] after reload: ", after_reload)
	if replacement <= 0 or int(after_reload.get("stolen_voices", 0)) != 1 or int(after_reload.get("active_voices", 0)) != 1:
		print("[SMOKE] FAIL: updated concurrency policy did not replace the loop")
		ok = false
	if int(stats_music.get("active_voices", 0)) < 1:
		print("[SMOKE] FAIL: music voice not active")
		ok = false
	if int(stats_music.get("sample_position", 0)) <= 0:
		print("[SMOKE] FAIL: audio clock did not advance")
		ok = false
	if int(stats_sfx.get("total_plays", 0)) < 3:
		print("[SMOKE] FAIL: expected at least 3 plays")
		ok = false
	if shoot_voice <= 0 or spatial_voice <= 0:
		print("[SMOKE] FAIL: play_event returned invalid handle")
		ok = false
	if int(stats_sfx.get("dropped_commands", 0)) != 0:
		print("[SMOKE] FAIL: dropped commands > 0")
		ok = false
	if not voice_fx_ok or not seek_ok:
		print("[SMOKE] FAIL: voice effect or seek failed")
		ok = false
	var layer := manager.push_mix_layer("SFX", -6.0, 5.0)
	var actor := manager.create_audio_object()
	var other_actor := manager.create_audio_object()
	if layer == 0 or actor == 0 or other_actor == 0:
		print("[SMOKE] FAIL: object or mix layer creation failed")
		ok = false
	if not manager.set_object_selector(actor, "Surface", "Metal") or not manager.set_object_selector(other_actor, "Surface", "Wood"):
		ok = false
	if not manager.set_object_parameter(actor, "Speed", 0.75) or not manager.set_object_parameter(other_actor, "Speed", 0.35):
		ok = false
	if not manager.set_object_importance(actor, 40) or not manager.set_object_importance(other_actor, -20):
		ok = false
	var instance := manager.post_event("SFX.Footstep", actor, emitter.get_emitter_id(), AudioEvent.PROFILE_HRTF_MEDIUM)
	if instance == 0 or not manager.set_instance_parameter(instance, "Speed", 1.0) or not manager.clear_instance_parameter(instance, "Speed"):
		ok = false
	await tree.create_timer(0.15).timeout
	var scoped_voice := 0
	voice_event = manager.poll_voice_event()
	while not voice_event.is_empty():
		if voice_event.get("instance") == instance and voice_event.get("kind") == "Started":
			scoped_voice = voice_event.get("voice", 0)
		voice_event = manager.poll_voice_event()
	if scoped_voice <= 0:
		print("[SMOKE] FAIL: missing scoped voice notification")
		ok = false
	if not manager.clear_object_selector(other_actor, "Surface") or not manager.clear_object_parameter(other_actor, "Speed"):
		ok = false
	if manager.instance_status(instance).get("state", "") == "":
		print("[SMOKE] FAIL: missing instance status")
		ok = false

	var loop_instance := manager.post_event("SFX.ActorLoop", actor, emitter.get_emitter_id())
	var duplicate_loop := manager.post_event("SFX.ActorLoop", actor, emitter.get_emitter_id())
	await tree.create_timer(0.2).timeout
	var loop_status: Dictionary = manager.instance_status(loop_instance)
	var duplicate_status: Dictionary = manager.instance_status(duplicate_loop)
	print("[SMOKE] object loop status: ", loop_status, " duplicate: ", duplicate_status)
	if loop_instance == 0 or loop_status.get("state") != "Playing":
		print("[SMOKE] FAIL: object loop did not reach Playing")
		ok = false
	if duplicate_loop == 0 or duplicate_status.get("state") != "Rejected" or duplicate_status.get("reason") != "Concurrency":
		print("[SMOKE] FAIL: duplicate object loop not rejected")
		ok = false
	if not manager.set_instance_parameter(loop_instance, "Speed", 0.9) or not manager.clear_instance_parameter(loop_instance, "Speed"):
		ok = false
	if manager.set_parameters(2, loop_instance, {"Speed": 0.9, "missing": 1.0}):
		ok = false
	if not manager.set_parameters(2, loop_instance, {"Speed": null}):
		ok = false
	if not manager.set_parameters(0, "SFX.ActorLoop", {"Speed": null}):
		ok = false
	if manager.set_sidechain("SFX", "Music", -22, 4, true, 8, Vector3.ZERO):
		ok = false
	if not manager.stop_instance(loop_instance):
		ok = false
	await tree.create_timer(0.25).timeout
	if manager.instance_status(loop_instance).get("state") != "Finished":
		print("[SMOKE] FAIL: stopped instance did not reach Finished")
		ok = false
	var destroy_instance := manager.post_event("SFX.ActorLoop", other_actor, emitter.get_emitter_id())
	await tree.create_timer(0.15).timeout
	if not manager.destroy_audio_object(other_actor):
		ok = false
	await tree.create_timer(0.12).timeout
	if destroy_instance == 0 or manager.instance_status(destroy_instance).get("state") != "Finished":
		print("[SMOKE] FAIL: destroying object did not finish its instances")
		ok = false
	if not manager.destroy_audio_object(actor) or not manager.pop_mix_layer(layer, 5.0):
		ok = false
	if not await _check_selectors(tree, manager):
		print("[SMOKE] FAIL: selector resolution and submission inputs")
		ok = false
	if not await _check_trace(scene, manager):
		print("[SMOKE] FAIL: footstep trace or JSONL export")
		ok = false
	if not await _check_music(tree, manager):
		print("[SMOKE] FAIL: synchronized stems, beat, bar or parent cancellation")
		ok = false
	manager.set_playback_diagnostics(false)
	if not await _check_profiles_and_fader(tree, manager):
		print("[SMOKE] FAIL: spatial profiles or fader automation")
		ok = false
	if not await _check_spatial_mix(scene, manager):
		print("[SMOKE] FAIL: split listeners, zone return or bus automation")
		ok = false
	if manager.bus_meter("Master").get("rms", 0.0) <= 0.0:
		ok = false
	var final_stats := manager.stats()
	print("[SMOKE] before shutdown: ", final_stats)
	for counter in ["dropped_commands", "dropped_notifications", "stream_underruns"]:
		if int(final_stats.get(counter, -1)) != 0:
			print("[SMOKE] FAIL: ", counter, " was nonzero or missing")
			ok = false
	return ok

func _check_bank(manager: KokoroAudioManager) -> bool:
	var bank := AudioBank.new()
	var step := AudioEvent.new()
	step.event_name = "SFX.Footstep"
	step.clips = PackedStringArray(["res://audio/missing.wav", "res://audio/footstep.wav"])
	step.bus = "PreflightOnly"
	step.max_instances = 1
	step.spatial_profile = 256
	step.clip_loop_end_frames = PackedInt32Array([0, 999999])
	step.clip_weights = PackedFloat32Array([1.0])
	for value in ["Wood", "Metal"]:
		var condition := KokoroSelectorRequirement.new()
		condition.clip_index = 1
		condition.name = "Surface"
		condition.value = value
		step.selector_requirements.append(condition)
	bank.events.append(step)
	bank.events.append(null)
	var issues := manager.validate_bank(bank)
	var fields := {}
	for row in issues:
		if row.reason.is_empty() or row.suggestion.is_empty():
			return false
		fields[row.field] = row
	print("[SMOKE] bank fields: ", fields.keys())
	for field in ["events", "clip_weights", "clips", "selector_requirements", "clip_loop_end_frames", "max_instances", "spatial_profile"]:
		if not fields.has(field):
			return false
	if fields.events.event_index != 1 or fields.max_instances.severity != "warning":
		return false
	var conflict: Dictionary = fields.selector_requirements
	if conflict.clip != 1 or conflict.asset != step.clips[1] or not conflict.reason.contains("selector_requirements[1]"):
		return false
	var region: Dictionary = fields.clip_loop_end_frames
	if region.clip != 1 or region.asset != step.clips[1] or region.event != step.event_name:
		return false
	if fields.clips.clip != 0 or not manager.bus_meter(step.bus).is_empty():
		return false
	var stream := AudioEvent.new()
	stream.event_name = "Preflight.Stream"
	stream.clips = PackedStringArray(["res://audio/music_loop.wav"])
	stream.streaming = true
	stream.looping = true
	stream.clip_loop_start_frames = PackedInt32Array([128])
	stream.clip_loop_end_frames = PackedInt32Array([2048])
	bank.events.clear()
	bank.events.append(stream)
	if not manager.validate_bank(bank).is_empty():
		return false
	stream.clip_loop_end_frames = PackedInt32Array([2147483647])
	var invalid := manager.validate_bank(bank)
	return invalid.size() == 1 and invalid[0].field == "clip_loop_end_frames"

func _check_selectors(tree: SceneTree, manager: KokoroAudioManager) -> bool:
	var step := AudioEvent.new()
	step.event_name = "SFX.SelectorProbe"
	step.clips = PackedStringArray(["res://audio/footstep.wav"])
	step.bus = "SelectorProbe"
	step.looping = true
	step.clip_loop_end_frames = PackedInt32Array([512])
	var surface := KokoroSelectorRequirement.new()
	surface.name = "Surface"
	surface.value = "Wood"
	var gameplay := KokoroSelectorRequirement.new()
	gameplay.name = "Gameplay"
	gameplay.value = "Combat"
	gameplay.scope = KokoroSelectorRequirement.GLOBAL_ONLY
	step.selector_requirements = [surface, gameplay]
	var gain := KokoroParameterMapping.new()
	gain.parameter = "ProbeGain"
	step.parameter_mappings = [gain]
	if not manager.add_event(step) or not manager.set_selector("Gameplay", "Combat"):
		return false
	var actor := manager.create_audio_object()
	if not manager.set_object_selector(actor, "Surface", "Stone") or not manager.set_object_selector(actor, "Gameplay", "Idle"):
		return false
	var local := {"Surface": "Wood", "Gameplay": "Idle"}
	var frame := int(manager.stats().sample_position) + 4096
	var scheduled := manager.schedule_instance_with_inputs(step.event_name, actor, 0, frame, 0, 0, local, {"ProbeGain": 0})
	var mismatch := manager.post_event(step.event_name, actor, 0)
	var immediate := manager.post_event_with_inputs(step.event_name, actor, 0, local, {"ProbeGain": 0.0})
	if not manager.clear_selector("Gameplay"):
		return false
	local.Gameplay = "Combat"
	var missing := manager.post_event_with_inputs(step.event_name, actor, 0, local, {})
	await tree.create_timer(0.3).timeout
	var ok: bool = manager.instance_status(mismatch).get("reason") == "Conditions" and manager.instance_status(missing).get("reason") == "Conditions"
	for id in [immediate, scheduled]:
		ok = ok and manager.instance_status(id).get("state") == "Playing"
	ok = ok and manager.bus_meter(step.bus).get("peak", -1.0) == 0.0
	ok = ok and manager.clear_instance_parameter(scheduled, "ProbeGain")
	var restored := await peak_over_window(tree, manager, step.bus)
	print("[SMOKE] selector scopes and local inputs: ", ok, " restored peak=", restored)
	return manager.destroy_audio_object(actor) and ok and restored > 0.0

func _check_logs(manager: KokoroAudioManager) -> bool:
	# Exercise a deliberate resource failure without failing the console smoke check.
	manager.log_to_console = false
	manager.flush_logs()
	var ok := manager.set_log_capture(16) and not manager.set_log_filter(9)
	var bad := AudioEvent.new()
	bad.event_name = "Broken.Selector"
	bad.clips = PackedStringArray(["res://audio/footstep.wav"])
	var condition := KokoroSelectorRequirement.new()
	condition.name = "Surface"
	bad.selector_requirements = [condition]
	var before: Dictionary = manager.diagnostic_stats()
	ok = ok and manager.set_log_filter(KokoroAudioManager.LOG_WARN, KokoroAudioManager.LOG_ASSET) and not manager.add_event(bad)
	ok = ok and manager.set_log_filter(KokoroAudioManager.LOG_WARN, KokoroAudioManager.LOG_BANK)
	for i in 3:
		ok = not manager.add_event(bad) and ok
	manager.flush_logs()
	var first: Dictionary = manager.poll_log()
	var repeats: Dictionary = manager.poll_log()
	var after: Dictionary = manager.diagnostic_stats()
	ok = ok and first.get("code") == 4001 and first.get("category") == "Bank" and first.get("level") == "Error"
	ok = ok and first.get("resource") == bad.event_name and first.get("clip") == 0 and first.get("field") == "selector_requirements"
	ok = ok and first.message.contains("selector_requirements[0]") and first.message.contains("footstep.wav")
	ok = ok and first.get("count") == 1 and repeats.get("summary") and repeats.get("count") == 2
	ok = ok and after.merged_logs - before.merged_logs == 2 and after.filtered_logs > before.filtered_logs
	ok = ok and manager.poll_log().is_empty() and manager.set_log_capture(0)
	manager.set_log_filter(KokoroAudioManager.LOG_WARN)
	manager.log_to_console = true
	print("[SMOKE] structured logs: ", ok, " code=", first.get("code"), " repeats=", repeats.get("count"))
	return ok

func _check_trace(scene: Node, manager: KokoroAudioManager) -> bool:
	var demo = scene.object_demo
	var recorder := manager.subscribe_trace(256)
	var profiler := manager.subscribe_trace(256)
	var stalled := manager.subscribe_trace(1)
	if recorder == 0 or profiler == 0 or stalled == 0:
		return false
	var pair: Dictionary = demo.schedule_missing_step()
	if pair.is_empty():
		return false
	await scene.get_tree().create_timer(0.4).timeout
	var started := false
	var rejected := false
	var game := {}
	var row := manager.poll_voice_event()
	while not row.is_empty():
		if row.get("instance") in [pair.a, pair.b]:
			game[row.sequence] = row
		if row.get("instance") == pair.a and row.kind == "Started":
			started = row.object_id == demo.actor_a and row.requested_sample == pair.frame and row.sample_position == pair.frame and row.asset_id > 0 and row.asset_revision == 1 and row.bus_id > 0
		if row.get("instance") == pair.b and row.kind == "Rejected":
			rejected = row.object_id == demo.actor_b and row.requested_sample == pair.frame and row.reason == "Conditions" and not row.has("asset_id")
		row = manager.poll_voice_event()
	if not started or not rejected or manager.instance_status(pair.b).get("reason") != "Conditions":
		return false
	manager.set_bus_mute("SFX", true)
	var muted := manager.post_event("SFX.Footstep", demo.actor_b, 0)
	await scene.get_tree().create_timer(0.1).timeout
	manager.set_bus_mute("SFX", false)
	if muted <= 0 or manager.export_voice_trace("res://forbidden.jsonl", recorder) != -1:
		return false
	var path := "user://smoke-%d-%d.jsonl" % [OS.get_process_id(), Time.get_ticks_usec()]
	var count := manager.export_voice_trace(path, recorder)
	if count < 1:
		return false
	# create_new must reject this path and leave the profiler cursor untouched.
	manager.log_to_console = false
	manager.set_log_capture(4)
	var pending: int = manager.trace_stats(profiler).pending
	var failed := manager.export_voice_trace(path, profiler) == -1
	manager.flush_logs()
	var error: Dictionary = manager.poll_log()
	manager.set_log_capture(0)
	manager.log_to_console = true
	if not failed or error.get("code") != 1004 or manager.trace_stats(profiler).pending != pending:
		return false
	var copy := {}
	for item in manager.read_trace(profiler, 256):
		copy[item.sequence] = item
	var loss: Dictionary = manager.trace_stats(stalled)
	var isolated: bool = loss.dropped > 0 and manager.trace_stats(profiler).dropped == 0 and manager.trace_stats().dropped == 0
	if not isolated or manager.diagnostic_stats().dropped_notifications != 0:
		return false
	for id in [stalled, profiler, recorder]:
		if not manager.unsubscribe_trace(id) or not manager.trace_stats(id).is_empty():
			return false
	var lines := FileAccess.get_file_as_string(path).split("\n", false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var found := false
	for line in lines:
		var record = JSON.parse_string(line)
		if not record is Dictionary:
			return false
		var seq := int(record.sequence)
		if not copy.has(seq) or copy[seq].session_id != record.session_id or copy[seq].kind != record.kind:
			return false
		if game.has(seq):
			var observed: Dictionary = game[seq]
			if observed.instance != record.instance_id or observed.object_id != record.object_id or observed.voice != record.handle:
				return false
			if observed.kind != record.kind or observed.get("reason") != record.reason or observed.session_id != record.session_id:
				return false
			if observed.requested_sample != record.requested_sample or observed.sample_position != record.sample_position:
				return false
			game.erase(seq)
		if record.instance_id == muted and record.kind == "RouteMuted":
			found = record.object_id == demo.actor_b and record.handle > 0 and record.asset_id > 0
	print("[SMOKE] footsteps: ", pair, " started=", started, " conditions=", rejected, " route_muted=", found, " exported=", count)
	print("[SMOKE] trace fanout: ", game.is_empty(), " stalled loss=", loss.dropped, " failed export retained=", pending)
	return game.is_empty() and found and count == lines.size()

func _check_profiles_and_fader(tree: SceneTree, manager: KokoroAudioManager) -> bool:
	var emitter := manager.create_emitter()
	var ids := PackedInt64Array([emitter, emitter])
	var positions := PackedVector3Array([Vector3.FORWARD, Vector3.RIGHT])
	if emitter <= 0 or not manager.set_emitter_positions(ids, positions):
		return false
	if manager.set_emitter_positions(ids, PackedVector3Array()):
		return false
	if manager.set_emitter_positions(PackedInt64Array([emitter, 4294967297]), positions):
		return false
	if manager.set_emitter_positions(ids, PackedVector3Array([Vector3.UP, Vector3(NAN, 0, 0)])):
		return false
	manager.destroy_emitter(emitter)
	if manager.set_emitter_positions(ids, positions):
		return false
	# Give the measured path a deliberately quiet impulse so the bus meter
	# distinguishes it from the event's normal stereo pan on the same voice.
	var event := AudioEvent.new()
	event.event_name = "SFX.ProfileProbe"
	event.clips = PackedStringArray(["res://audio/footstep.wav"])
	event.bus = "ProfileProbe"
	event.spatial = true
	event.spatial_profile = AudioEvent.PROFILE_PAN
	event.attenuation_model = 3
	event.looping = true
	# A short repeat avoids sampling the quiet tail in one mode only.
	event.clip_loop_end_frames = PackedInt32Array([128])
	var quiet := PackedFloat32Array([0.005])
	var points := [{"direction":Vector3.FORWARD, "left":quiet, "right":quiet}]
	if not manager.add_event(event) or not manager.set_hrir(manager.stats().sample_rate, points, 32768):
		return false
	if manager.play_event_at(event.event_name, Vector3.FORWARD, 256) != 0:
		return false
	if manager.play_event(event.event_name, -2) != 0 or manager.schedule_event(event.event_name, 0, 6) != 0:
		return false
	if manager.schedule_event_with_policy(event.event_name, 0, 0, 0, 256) != 0:
		return false
	var voice := manager.play_event_at(event.event_name, Vector3.FORWARD, AudioEvent.PROFILE_HRTF_LOW)
	if voice <= 0 or manager.set_voice_spatial_profile(voice, -2) or manager.set_voice_spatial_profile(0, 1):
		return false
	var measured := await peak_over_window(tree, manager, event.bus)
	if not manager.set_voice_spatial_profile(voice):
		return false
	var pan := await peak_over_window(tree, manager, event.bus)
	if measured <= 0 or pan < 20.0 * measured:
		print("[SMOKE] profile contrast measured=", measured, " pan=", pan)
		return false
	if not manager.set_voice_spatial_profile(voice, AudioEvent.PROFILE_AUTO):
		return false
	var automatic := await peak_over_window(tree, manager, event.bus)
	if automatic <= 0 or pan < 20.0 * automatic or not manager.set_voice_spatial_profile(voice, -1):
		print("[SMOKE] profile override pan=", pan, " auto=", automatic)
		return false
	var gate := KokoroBusAutomation.new()
	gate.bus = event.bus
	gate.parameter = "Gate"
	gate.target = KokoroBusAutomation.VOLUME
	gate.curve = KokoroBusAutomation.STEPPED
	gate.steps = 65538
	gate.mode = KokoroBusAutomation.MULTIPLY
	gate.smoothing_ms = 0
	if manager.bind_bus_parameter(gate):
		return false
	gate.steps = 2
	var offset := KokoroBusAutomation.new()
	offset.bus = event.bus
	offset.parameter = "Offset"
	offset.target = KokoroBusAutomation.VOLUME
	offset.curve = KokoroBusAutomation.POWER
	offset.mode = KokoroBusAutomation.ADD
	offset.exponent = 0
	var mappings: Array[KokoroBusAutomation] = [gate, offset]
	if not manager.set_parameter("Gate", 0.25) or not manager.set_parameter("Offset", 0.5):
		return false
	# Invalid second curve must leave the first mapping unapplied.
	if manager.bind_bus_parameters(mappings):
		return false
	var unchanged := await peak_over_window(tree, manager, event.bus)
	if not is_equal_approx(unchanged, pan):
		print("[SMOKE] failed batch pan=", pan, " after=", unchanged)
		return false
	offset.exponent = 2
	if not manager.bind_bus_parameters(mappings):
		return false
	var muted := await peak_over_window(tree, manager, event.bus)
	if muted != 0 or not manager.clear_parameter("Gate"):
		print("[SMOKE] fader gate peak=", muted)
		return false
	var restored := await peak_over_window(tree, manager, event.bus)
	print("[SMOKE] profiles measured=", measured, " pan=", pan, " auto=", automatic,
		" fader=", muted, " restored=", restored)
	# Clearing the zero multiplier leaves the 0.5² additive term.
	if not is_equal_approx(restored, pan * 1.25) or not manager.clear_parameter("Offset"):
		return false
	if not manager.unbind_bus_parameter(gate) or not manager.unbind_bus_parameter(offset):
		return false
	return manager.try_stop(voice) and manager.enable_hrtf(false)

func _check_propagation(manager: KokoroAudioManager, id: int) -> bool:
	var panel := {"a":0, "b":1, "center":Vector3(0,0,-1), "extent":Vector3(1,2,0), "open":1,
		"panel_offset":Vector3.RIGHT, "panel_transmission":Vector3(0.96,0.8,0.55)}
	var rays := [PackedVector3Array([Vector3.ZERO]),PackedVector3Array()]
	var frame := manager.audio_sample_position()
	var target := Vector3(0,0,-2)
	var s := manager.update_emitter_propagation(id,0,frame,9600,[panel],rays,0,Vector3.ZERO,1,target)
	# Half-open curtain, one obstructed ray and one clear ray.
	if s.is_empty() or s.hits!=1 or s.blocked!=0.5 or not is_equal_approx(s.gain.y,0.95276926):
		return false
	if not manager.portal_path([panel],0,Vector3.ZERO,1,target).is_empty():
		return false
	var invalid := panel.duplicate()
	invalid.erase("panel_transmission")
	if not manager.update_emitter_propagation(id,0,frame,9600,[invalid],rays,0,Vector3.ZERO,1,target).is_empty():
		return false
	for bad in [[],[Vector3.ZERO],[PackedVector3Array([Vector3(-1,0,0)])]]:
		if not manager.update_emitter_propagation(id,0,frame,9600,[panel],bad,0,Vector3.ZERO,1,target).is_empty():
			return false
	return true

func _check_spatial_mix(scene: Node, manager: KokoroAudioManager) -> bool:
	var step := AudioEvent.new()
	step.event_name = "SFX.RoomProbe"
	step.bus = "ProbeDry"
	step.clips = PackedStringArray(["res://audio/footstep.wav"])
	step.spatial = true
	step.looping = true
	step.attenuation_model = 4
	var bank := AudioBank.new()
	bank.events.append(step)
	step.attenuation_curve = PackedVector2Array([Vector2(1.2, 0.5)])
	var issues := manager.validate_bank(bank)
	if issues.is_empty() or issues[0].field != "attenuation_curve":
		return false
	step.attenuation_curve = PackedVector2Array([Vector2(0.5, 0.7)])
	if not manager.validate_bank(bank).is_empty() or not manager.add_event(step):
		return false
	if not manager.create_bus("ProbeGroup", "Master") or not manager.create_bus("Room", "ProbeGroup") or not manager.create_bus("ProbeOut", "ProbeGroup"):
		return false
	if not manager.set_bus_latency_compensation("ProbeGroup", 1024):
		return false
	if not manager.set_resampling_quality(2) or manager.set_resampling_quality(3):
		return false
	if not manager.set_binaural(true, 32768):
		return false
	manager.set_bus_mute("ProbeDry", true)
	manager.add_lowpass_effect("Room", 7000, 0.7)
	var routes := [{"source":"SFX", "target":"Reverb", "gain":0.25}]
	if not manager.replace_bus_sends(routes + [{"source":"Room", "target":"ProbeOut", "gain":0}]):
		return false
	if manager.replace_bus_sends([{"source":"Room", "target":"Missing", "gain":1}]):
		return false
	var send := KokoroBusAutomation.new()
	send.bus = "Room"
	send.parameter = "Depth"
	send.target = KokoroBusAutomation.SEND_GAIN
	send.send_to = "ProbeOut"
	send.priority = 1
	var q := KokoroBusAutomation.new()
	q.bus = "Room"
	q.parameter = "Depth"
	q.target = KokoroBusAutomation.FILTER_Q
	q.output_range = Vector2(0.7, 1.1)
	if not manager.bind_bus_parameter(send) or not manager.bind_bus_parameter(q):
		return false
	manager.set_parameter("Depth", 1.0)
	var zone := {"center":Vector3.ZERO, "inner_radius":3, "outer_radius":5, "send":0.5}
	if not manager.set_reverb_zones("Room", [zone]):
		return false
	var id := manager.create_emitter()
	scene.camera_listener.set_active(false)
	var camera := Transform3D.IDENTITY
	var ok := manager.set_listeners([{"camera":camera, "anchor":Vector3.ZERO}, {"camera":camera, "velocity":Vector3.ZERO, "weight":1}])
	ok = manager.set_emitter_motion(id, Vector3(0, 0, -2), Vector3(0, 0, 2)) and ok
	ok = _check_propagation(manager,id) and ok
	var barrier := StaticBody3D.new()
	barrier.collision_layer = 1 << 30
	barrier.position = Vector3(0, 0, -0.6)
	barrier.set_meta("transmission", Vector3(0.85, 0.35, 0.1))
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1,1,0.15)
	barrier.add_child(shape)
	scene.add_child(barrier)
	var wall := barrier.duplicate() as StaticBody3D
	wall.position.z = -1.4
	wall.set_meta("transmission",Vector3(0.18,0.04,0.01))
	scene.add_child(wall)
	var rays := preload("res://scripts/propagation.gd").new()
	await scene.get_tree().physics_frame
	var closed := rays.update(manager, barrier.get_world_3d().direct_space_state, id, 0, Vector3.ZERO, Vector3(0,0,-2), 1 << 30)
	var through := rays.gain
	barrier.position.x = 4
	wall.position.x = 4
	await scene.get_tree().physics_frame
	var opened := rays.update(manager, barrier.get_world_3d().direct_space_state, id, 0, Vector3.ZERO, Vector3(0,0,-2), 1 << 30)
	print("[SMOKE] wall rays=", closed, " through both=", through, " open=", opened)
	ok = closed == 5 and through.is_equal_approx(Vector3(0.153,0.014,0.001)) and ok
	ok = opened == 0 and rays.gain == Vector3.ONE and ok
	barrier.queue_free()
	wall.queue_free()
	ok = manager.set_emitter_occlusion(id, 1, manager.stats().sample_position, 1.0) and ok
	ok = manager.set_emitter_occlusion_filtered(id, 0, manager.stats().sample_position, 0.2, 1200.0) and ok
	var instance := manager.post_event(step.event_name, scene.object_demo.actor_a, id)
	var wet := await peak_over_window(scene.get_tree(), manager)
	var parametric_bytes := int(manager.stats().resident_effect_bytes)
	ok = instance > 0 and wet > 0.0 and ok
	var points := [{"direction":Vector3.FORWARD, "left":PackedFloat32Array([1.0, 0.0]), "right":PackedFloat32Array([0.0, 0.5])}]
	ok = not manager.set_hrir(0, points, 32768) and ok
	ok = manager.set_hrir(manager.stats().sample_rate, points, 32768) and ok
	var after_switch := await peak_over_window(scene.get_tree(), manager)
	ok = after_switch > 0.0 and ok
	ok = await _check_hrtf_bank(scene.get_tree(), manager, parametric_bytes) and ok
	ok = manager.set_bus_effect_bypass("Room", 0, true, 5.0) and ok
	ok = manager.clear_parameter("Depth") and ok
	var cleared := await _check_silent_return(scene.get_tree(), manager)
	ok = cleared == 0.0 and ok
	ok = manager.stop_instance(instance) and ok
	manager.destroy_emitter(id)
	scene.camera_listener.set_active(true)
	ok = manager.unbind_bus_parameter(send) and ok
	ok = manager.unbind_bus_parameter(q) and ok
	ok = manager.replace_bus_sends(routes) and ok
	ok = manager.set_reverb_zones("Room", []) and ok
	ok = manager.set_bus_latency_compensation("ProbeGroup", 0) and ok
	ok = manager.set_resampling_quality(1) and ok
	ok = manager.enable_hrtf(false) and ok
	await scene.get_tree().create_timer(0.15).timeout
	ok = manager.instance_status(instance).get("state") == "Finished" and ok
	ok = manager.stats().resident_effect_bytes == 0 and ok
	print("[SMOKE] spatial return peak=", wet, " HRIR=", after_switch, " cleared=", cleared)
	return ok

func _check_hrtf_bank(tree: SceneTree, manager: KokoroAudioManager, parametric_bytes: int) -> bool:
	var rate := int(manager.stats().sample_rate)
	var notice := FileAccess.get_file_as_string("res://addons/kokoro/THIRD_PARTY_NOTICES.txt")
	if notice.replace("\r\n", "\n") != manager.builtin_hrtf_notice().replace("\r\n", "\n"):
		print("[SMOKE] Packaged HRTF notice differs from embedded credits")
		return false
	for required in ["subj_T.sofa", "10.5281/zenodo.4160401", "10.5281/zenodo.3249252",
			"https://creativecommons.org/licenses/by/4.0/", "resampled"]:
		if not notice.contains(required):
			print("[SMOKE] Missing HRTF credit ", required)
			return false
	if not manager.enable_hrtf(true):
		return false
	var measured_peak := await peak_over_window(tree, manager)
	var measured_bytes := int(manager.stats().resident_effect_bytes)
	var bank_bytes := measured_bytes - parametric_bytes
	print("[SMOKE] Built-in ", rate, " peak=", measured_peak, " resident=", measured_bytes, " bank=", bank_bytes)
	if rate in [44100, 48000]:
		var taps := 166 if rate == 44100 else 128
		# Compare against the same voice pool without measurements. The bank
		# must add at least the stereo float samples and the ring index.
		if bank_bytes <= 1513 * taps * 8:
			return false
	elif bank_bytes != 0:
		return false
	if manager.enable_hrtf(true, 0) or manager.enable_hrtf(true, 129):
		return false
	if not manager.enable_hrtf(true, 32) or await peak_over_window(tree, manager) <= 0:
		return false
	if manager.stats().binaural_voice_limit != 32 or manager.stats().binaural_target_percent != 0:
		return false
	if manager.stats().resident_effect_bytes != measured_bytes:
		return false
	if not manager.enable_adaptive_hrtf() or await peak_over_window(tree, manager) <= 0:
		return false
	if manager.enable_adaptive_hrtf(9, 8, 50) or manager.enable_adaptive_hrtf(1, 8, 316):
		return false
	var adaptive := manager.stats()
	if adaptive.resident_effect_bytes != measured_bytes:
		return false
	if adaptive.binaural_target_percent != 60 or adaptive.binaural_voice_limit not in range(8, 129):
		return false
	print("[SMOKE] Adaptive limit=", adaptive.binaural_voice_limit, " render=", adaptive.binaural_render_percent)
	if measured_peak <= 0 or not manager.enable_hrtf(false):
		return false
	await tree.create_timer(0.15).timeout
	if manager.stats().resident_effect_bytes != 0 or manager.stats().binaural_voice_limit != 0:
		return false
	var path := "res://audio/axes_%d.khrtf" % rate
	var mismatch := "res://audio/axes_%d.khrtf" % (44100 if rate == 48000 else 48000)
	if not FileAccess.file_exists(mismatch) or manager.load_hrtf_bank(mismatch, 32768):
		return false
	if rate != 44100 and rate != 48000:
		print("[SMOKE] No matching synthetic bank for ", rate)
		return true
	if not manager.load_hrtf_bank(path, 32768):
		return false
	var peak := await peak_over_window(tree, manager)
	var nearest_bytes := int(manager.stats().resident_effect_bytes)
	var bytes := FileAccess.get_file_as_bytes(path)
	if peak <= 0 or not manager.set_hrtf_bank(bytes, 32768, true):
		return false
	bytes[bytes.size() - 1] ^= 1
	var before := await peak_over_window(tree, manager)
	var resident := int(manager.stats().resident_effect_bytes)
	if manager.set_hrtf_bank(bytes, 32768) or manager.load_hrtf_bank(path + ".missing", 32768):
		return false
	var after := await peak_over_window(tree, manager)
	var retained := resident > nearest_bytes and resident == int(manager.stats().resident_effect_bytes)
	print("[SMOKE] HRTF ", rate, " nearest=", peak, " bilinear=", before, " rollback=", after, " retained=", retained)
	return before > 0 and after > 0 and retained

# Dummy can deliver several audio blocks in one batch. Let the send fade
# and latency buffer drain in audio time, then sample two distinct meters.
func _check_silent_return(tree: SceneTree, manager: KokoroAudioManager) -> float:
	var initial := manager.stats()
	var after := int(initial.sample_position) + ceili(0.1 * float(initial.sample_rate))
	var deadline := Time.get_ticks_msec() + 1500
	var samples := 0
	var last := -1
	var peak := 0.0
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		var stats := manager.stats()
		if stats.sample_position < after or stats.block_number == last:
			continue
		last = stats.block_number
		var value := float(manager.bus_meter("ProbeOut").get("peak", -1.0))
		if not is_finite(value) or value < 0.0:
			return -1.0
		peak = maxf(peak, value)
		samples += 1
		if samples == 2:
			return peak
	print("[SMOKE] Timed out waiting for fresh ProbeOut meters")
	return -1.0

# Submission may miss a block already in flight. Allow for that block,
# the 5 ms crossfade and one full peak meter block (at most 512 frames
# each in KokoroAudioManager). At 48 kHz, 20 ms alone can sample the fade.
static func peak_over_window(tree: SceneTree, manager: KokoroAudioManager, bus: String = "ProbeOut", seconds := 0.22) -> float:
	var initial := manager.stats()
	var rate := float(initial.sample_rate)
	var settle := maxi(ceili(0.02 * rate), 2 * 512 + ceili(0.005 * rate))
	var first := int(initial.sample_position) + settle
	var end := first + ceili(seconds * rate)
	var deadline := Time.get_ticks_msec() + 1500
	var peak := 0.0
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		var frame := int(manager.stats().sample_position)
		if frame < first:
			continue
		var value := float(manager.bus_meter(bus).get("peak", -1.0))
		if not is_finite(value) or value < 0:
			return -1.0
		peak = maxf(peak, value)
		if frame >= end:
			return peak
	print("[SMOKE] Timed out waiting for ", bus)
	return -1.0

func _check_music(tree: SceneTree, manager: KokoroAudioManager) -> bool:
	var setup := preload("res://scripts/kokoro_audio_setup.gd").new()
	if not setup.add_score(manager):
		return false
	var owner := manager.create_audio_object()
	var recorder := manager.subscribe_trace(128)
	var rate := int(manager.stats().sample_rate)
	var start := int(manager.stats().sample_position) + roundi(rate * 0.2)
	var tempo := [{"beat": 0, "bpm": 600, "beats_per_bar": 4}, {"beat": 3, "bpm": 480, "beats_per_bar": 4}]
	var stems := manager.post_music(owner, start, tempo, {
		"role": "segment", "grid": "beat", "at": start, "tracks": setup.score_tracks()})
	if stems.is_empty() or stems.children.size() != 2 or stems.target_sample != start:
		return false
	var parent: int = stems.parent_id
	if not manager.set_instance_parameter(parent, "Drums", 0.5):
		return false
	var hit := manager.schedule_music(parent, {
		"role": "stinger", "grid": "beat", "at": start + 1, "tracks": [{"event": "Score.Chime"}]})
	var next := manager.schedule_music(parent, {
		"role": "segment", "grid": "bar", "at": start + 1, "crossfade_frames": 256,
		"tracks": [{"event": "Score.Chase"}]})
	var pending := manager.schedule_music(parent, {
		"role": "layer", "grid": "exact", "at": start + 5 * rate, "tracks": setup.score_tracks()})
	if hit.is_empty() or next.is_empty() or pending.is_empty():
		return false
	if hit.target_sample != start + roundi(rate * 0.1) or next.target_sample != start + roundi(rate * 0.425):
		return false
	# Hold just one stem past both deadlines. Neither stem may replace the playing melody.
	var blocked := manager.schedule_music(parent, {
		"role": "segment", "grid": "beat", "at": next.target_sample + 1, "retries": 1,
		"tracks": [{"event": "Score.Drums"}, {"event": "Score.Chase"}]})
	if blocked.is_empty():
		return false
	manager.pause(blocked.children[1].voice)
	# A 4096-frame Dummy mix can outlast the old wall-clock margin. Wait until
	# the renderer has actually processed the retry, with a bound for stalls.
	var retry_frame := start + roundi(rate * 0.675)
	var deadline := Time.get_ticks_msec() + 2000
	while int(manager.stats().sample_position) <= retry_frame:
		if Time.get_ticks_msec() >= deadline:
			print("[SMOKE] music clock stalled before retry ", retry_frame)
			return false
		await tree.process_frame
	for child in blocked.children:
		if manager.instance_status(child.instance).get("reason") != "NotReady":
			print("[SMOKE] retry ", retry_frame, " frame=", manager.stats().sample_position,
				" child=", manager.instance_status(child.instance))
			return false
	if manager.instance_status(next.children[0].instance).get("state") != "Playing":
		return false
	if manager.instance_status(stems.children[0].instance).get("state") != "Finished" or not manager.stop_instance(parent):
		return false
	deadline = Time.get_ticks_msec() + 1000
	while manager.instance_status(parent).get("state") != "Finished":
		if Time.get_ticks_msec() >= deadline:
			print("[SMOKE] music stop incomplete ", manager.instance_status(parent))
			return false
		await tree.process_frame
	# process_frame resumes before AudioManager._process dispatches the
	# renderer's terminal notifications to the independent trace reader.
	await tree.process_frame
	var starts := {}
	var cancelled := 0
	var deferred := {}
	for row in manager.read_trace(recorder, 128):
		if row.get("parent_id") != parent:
			continue
		if row.kind == "Started":
			if row.target_sample != row.sample_position or row.requested_sample != row.sample_position:
				return false
			starts[row.instance] = [row.sync_group, row.sample_position, row.voice]
		elif row.kind == "Deferred" and row.sync_group == blocked.sync_group:
			if row.requested_sample != blocked.target_sample or row.sample_position != blocked.target_sample or row.reason != "NotReady":
				return false
			deferred[row.instance] = row.target_sample
		elif row.kind == "Cancelled" and row.sync_group == pending.sync_group and row.reason == "Stopped":
			cancelled += 1
	for group in [stems, hit, next]:
		for child in group.children:
			if starts.get(child.instance) != [group.sync_group, group.target_sample, child.voice]:
				return false
	for child in blocked.children:
		if deferred.get(child.instance) != retry_frame:
			return false
	for child in pending.children:
		if manager.instance_status(child.instance).get("state") != "Cancelled":
			return false
	print("[SMOKE] music parent=", parent, " stems=", start, " beat=", hit.target_sample, " bar=", next.target_sample, " deferred=", deferred.size(), " cancelled=", cancelled)
	return starts.size() == 4 and cancelled == 2 and manager.instance_status(parent).get("state") == "Finished" and manager.unsubscribe_trace(recorder) and manager.destroy_audio_object(owner)
