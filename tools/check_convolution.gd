extends SceneTree
## Standalone Dummy probe. Every full mixer block sees the same peak,
## even when the main thread samples fewer meters than there are blocks.

func _initialize() -> void:
	call_deferred("_exercise")

func _load_tone(a: KokoroAudioManager, rate: int) -> bool:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = rate
	var pcm := PackedByteArray()
	pcm.resize(4096 * 2)
	for i in 4096:
		pcm.encode_s16(i * 2, roundi(8192 * sin(TAU * i / 64.0)))
	clip.data = pcm
	var path := "user://convolution-%d-%d.wav" % [OS.get_process_id(), Time.get_ticks_usec()]
	if FileAccess.file_exists(path) or clip.save_to_wav(path) != OK:
		return false
	var event := AudioEvent.new()
	event.event_name = "ConvolutionProbe"
	event.clips = PackedStringArray([path])
	event.bus = "Wet"
	event.looping = true
	var loaded := a.add_event(event)
	var removed := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return loaded and removed == OK and a.play_event(event.event_name) > 0

func _peak(a: KokoroAudioManager) -> float:
	# Measure settled levels after the bypass ramp and the IR latency.
	await create_timer(0.1).timeout
	var deadline := Time.get_ticks_msec() + 350
	var peak := 0.0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		peak = maxf(peak, float(a.bus_meter("Wet").get("peak", 0.0)))
	return peak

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
	var rate := int(AudioServer.get_mix_rate())
	var ok := a.start() and a.create_bus("Wet", "Master")
	ok = ok and a.set_bus_latency_compensation("Master", 256)
	var ir := PackedFloat32Array([0.25, 0.25])
	ok = ok and a.add_convolution_reverb("Wet", ir, 2, rate + 1) == -1
	ok = ok and a.add_convolution_reverb("Wet", ir, 3, rate) == -1
	var index := a.add_convolution_reverb("Wet", ir, 2, rate)
	ir.fill(NAN)
	ok = ok and index == 0 and a.add_convolution_reverb("Wet", ir, 2, rate) == -1
	ok = ok and _load_tone(a, rate)
	var wet := await _peak(a)
	ok = ok and a.set_bus_effect_bypass("Wet", index, true, 5.0)
	var dry := await _peak(a)
	ok = ok and a.set_bus_effect_bypass("Wet", index, false, 5.0)
	var restored := await _peak(a)
	ok = ok and dry > 0.0 and a.stats().sample_position > 0
	ok = ok and absf(wet / dry - 0.25) < 0.001 and absf(restored / dry - 0.25) < 0.001
	a.shutdown()
	a.queue_free()
	await create_timer(0.2).timeout
	print("[CONVOLUTION] ", "PASS" if ok else "FAIL", " rate=", rate, " wet=", wet, " dry=", dry, " restored=", restored)
	quit(0 if ok else 1)
