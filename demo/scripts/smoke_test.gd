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
	print("[SMOKE] AudioManager children: ", manager.get_child_count())
	manager.set_rtpc("MusicEnergy", 0.75)
	manager.set_switch("Surface", "Metal")
	manager.set_state("Combat", "Idle")
	manager.save_snapshot("Smoke")
	manager.apply_snapshot("Smoke")
	manager.remove_snapshot("Smoke")
	var voice_fx_ok: bool = manager.add_voice_lowpass_effect(music_voice, 8000.0, 0.7)
	var seek_ok: bool = manager.seek_voice(music_voice, 0.0)
	await tree.create_timer(0.4).timeout
	var stats_music: Dictionary = manager.stats()
	print("[SMOKE] after music: ", stats_music)

	var shoot_voice: int = manager.play_event("SFX.Shoot")
	var spatial_voice: int = emitter.play_event("SFX.Spatial")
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
	var voice_event: Dictionary = manager.poll_voice_event()
	while not voice_event.is_empty():
		if voice_event.get("voice") == duplicate_voice and voice_event.get("reason") == "Concurrency":
			rejected = true
		voice_event = manager.poll_voice_event()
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
	var layer := manager.push_mix_state("SFX", -6.0, 5.0)
	var actor := manager.create_audio_object()
	var other_actor := manager.create_audio_object()
	if layer == 0 or actor == 0 or other_actor == 0:
		print("[SMOKE] FAIL: object or mix state creation failed")
		ok = false
	if not manager.set_object_switch(actor, "Surface", "Metal") or not manager.set_object_switch(other_actor, "Surface", "Wood"):
		ok = false
	if not manager.set_object_rtpc(actor, "Speed", 0.75) or not manager.set_object_rtpc(other_actor, "Speed", 0.35):
		ok = false
	if not manager.set_object_importance(actor, 40) or not manager.set_object_importance(other_actor, -20):
		ok = false
	var instance := manager.post_event("SFX.Footstep", actor, emitter.get_emitter_id())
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
	if instance == 0 or not manager.set_instance_parameter(instance, "Speed", 1.0) or not manager.clear_instance_parameter(instance, "Speed"):
		ok = false
	if not manager.clear_object_switch(other_actor, "Surface") or not manager.clear_object_rtpc(other_actor, "Speed"):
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
	if not manager.destroy_audio_object(actor) or not manager.pop_mix_state(layer, 5.0):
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
