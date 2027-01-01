extends SceneTree
## Run from the command line with --headless --audio-driver Dummy.
## This fixture is outside demo/ so it is never included in the game.

const ITERATIONS := 80
const VOICES := 64

func _initialize() -> void:
	call_deferred("_exercise")

func _exercise() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		push_error("Shutdown test requires Dummy")
		quit(1)
		return
	var autoload := root.get_node_or_null("AudioManager") as KokoroAudioManager
	if autoload:
		autoload.shutdown()
	var event := AudioEvent.new()
	event.event_name = "ShutdownProbe"
	event.spatial = true
	event.clips = PackedStringArray(["res://audio/footstep.wav"])
	event.looping = true
	event.volume = 0.00001
	for i in ITERATIONS:
		var manager := KokoroAudioManager.new()
		root.add_child(manager)
		var ready := manager.add_event(event) and manager.set_binaural(true, 32768)
		for n in VOICES:
			ready = ready and manager.play_event_at(event.event_name, Vector3.FORWARD) > 0
		var deadline := Time.get_ticks_msec() + 1500
		while ready and manager.stats().real_voices != VOICES:
			await process_frame
			ready = Time.get_ticks_msec() < deadline
		# Deliberately inspect the internal player while the driver mixes.
		# A godot-rust borrow failure can leave the exit code at zero.
		if ready and i == 0:
			var player := manager.get_child(0, true) as AudioStreamPlayer
			var initial := manager.audio_time_seconds()
			var previous := initial
			ready = manager.get_child_count() == 0 and player != null
			for frame in 240:
				await process_frame
				var clock := manager.audio_time_seconds()
				ready = ready and is_finite(player.get_playback_position()) and clock >= previous
				previous = clock
			ready = ready and previous > initial
		# Stop with active voices during playback.
		manager.shutdown()
		manager.queue_free()
		await process_frame
		if not ready:
			push_error("Playback or shutdown probe failed on iteration %d" % i)
			quit(1)
			return
	# Allow the last playback to retire from the AudioServer.
	await create_timer(0.2).timeout
	print("[SHUTDOWN] PASS iterations=", ITERATIONS, " voices=", VOICES,
		" rate=", AudioServer.get_mix_rate())
	quit()
