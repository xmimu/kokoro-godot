extends SceneTree
## Dummy regression test. The missing clip and two rejected memory allocations
## deliberately emit diagnostics. All other errors should fail the test.

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		push_error("Use --audio-driver Dummy")
		quit(1)
		return
	var manager := root.get_node("AudioManager") as KokoroAudioManager
	manager.shutdown()
	await process_frame

	var valid := AudioEvent.new()
	valid.event_name = "RuntimeProbe"
	valid.clips = PackedStringArray(["res://audio/footstep.wav"])
	valid.spatial = true
	var broken := AudioEvent.new()
	broken.event_name = "MissingProbe"
	broken.clips = PackedStringArray(["res://audio/runtime-missing.wav"])
	manager.events = [valid, broken]
	var ok := not manager.start() and manager.stats().is_empty() and manager.get_child_count(true) == 0
	manager.events = [valid]
	for managed in [false, true]:
		manager.voice_management_enabled = managed
		manager.max_effect_memory_bytes = 1024
		ok = ok and manager.start() and manager.start() and manager.get_child_count(true) == 1
		var current := manager.voice_management_config()
		ok = ok and current.enabled == managed and current.resident_effect_bytes_max == 1024
		manager.max_effect_memory_bytes = 0
		ok = ok and manager.voice_management_config().resident_effect_bytes_max == 1024
		ok = ok and not manager.set_binaural(true, 32768)
		manager.shutdown()
		await process_frame

	ok = ok and manager.start() and manager.voice_management_config().resident_effect_bytes_max == 16777216
	ok = ok and manager.set_binaural(true, 32768)
	var emitter := KokoroAudioEmitter3D.new()
	for i in 3:
		emitter.position = Vector3(i + 1, 0, 0)
		root.add_child(emitter)
		var id := emitter.get_emitter_id()
		ok = ok and id > 0 and manager.play_event_from_emitter(valid.event_name, id) > 0
		root.remove_child(emitter)
		ok = ok and emitter.get_emitter_id() == 0
	emitter.free()

	for opening in [1, 1.0]:
		var portals := [{"a": 0, "b": 1, "center": Vector3.UP, "extent": Vector3(1, 1, 0), "open": opening}]
		var path := manager.portal_path(portals, 0, Vector3(0, 1, -2), 1, Vector3(0, 1, 2))
		ok = ok and path.get("hops", 0) == 1 and is_equal_approx(path.distance, 4.0)
	manager.shutdown()
	await create_timer(0.2).timeout
	print("[RUNTIME] ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
