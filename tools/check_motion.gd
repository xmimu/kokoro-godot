extends SceneTree
## Standalone Dummy check. Uses an existing clip and does not start a demo scene.

func _initialize() -> void:
	call_deferred("_exercise")

func _exercise() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		push_error("Use --audio-driver Dummy")
		quit(1)
		return
	var autoload := root.get_node_or_null("AudioManager") as KokoroAudioManager
	if autoload:
		autoload.shutdown()
	var a := KokoroAudioManager.new()
	root.add_child(a)
	var ok := a.start() and a.set_motion_config(343.0, 0.5, false)
	var event := AudioEvent.new()
	event.event_name = "MotionProbe"
	event.clips = PackedStringArray(["res://audio/footstep.wav"])
	event.spatial = true
	event.looping = true
	var id := a.create_emitter()
	ok = ok and id > 0 and a.add_event(event) and a.set_binaural(true, 32768)
	ok = ok and a.set_listener_motion(Vector3.ZERO, Vector3.FORWARD, Vector3.UP, Vector3.RIGHT * 10)
	ok = ok and a.set_emitter_motion(id, Vector3.RIGHT, Vector3.LEFT * 12)
	var voice := a.play_event_from_emitter(event.event_name, id)
	ok = ok and voice > 0 and a.probe_motion(voice)
	await create_timer(0.25).timeout
	var first := a.motion_sample()
	ok = ok and first.get("voice", 0) == voice and first.get("listener", -1) == 0
	ok = ok and first.get("selected", -1) == 2 and first.get("render_ns", 0) > 0
	ok = ok and is_equal_approx(first.get("pitch", 0.0), 353.0 / 331.0)
	ok = ok and a.set_listener_motion(Vector3.ZERO, Vector3.FORWARD, Vector3.UP, Vector3.ZERO)
	a.set_emitter_position(id, Vector3.LEFT * 3)
	await create_timer(0.25).timeout
	var after := a.motion_sample()
	ok = ok and after.get("pitch", 0.0) == 1.0 and after.get("distance", 0.0) == 3.0
	ok = ok and a.probe_motion(0)
	await create_timer(0.2).timeout
	ok = ok and a.motion_sample().is_empty()
	a.destroy_emitter(id)
	a.shutdown()
	a.queue_free()
	await create_timer(0.2).timeout
	print("[MOTION] ", "PASS" if ok else "FAIL", " approach=", first, " teleport=", after)
	quit(0 if ok else 1)
