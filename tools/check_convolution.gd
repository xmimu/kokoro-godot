extends SceneTree
## Standalone Dummy probe using the demo's footstep as excitation.
## No extra demo scene or third-party impulse response.

func _initialize() -> void:
	call_deferred("_exercise")

func _peak(a: KokoroAudioManager) -> float:
	var deadline := Time.get_ticks_msec() + 800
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
	var event := AudioEvent.new()
	event.event_name = "ConvolutionProbe"
	event.clips = PackedStringArray(["res://audio/footstep.wav"])
	event.bus = "Wet"
	event.looping = true
	ok = ok and a.add_event(event) and a.play_event(event.event_name) > 0
	var wet := await _peak(a)
	ok = ok and a.set_bus_effect_bypass("Wet", index, true, 5.0)
	var dry := await _peak(a)
	ok = ok and wet > 0 and dry > wet * 2 and a.stats().sample_position > 0
	a.shutdown()
	a.queue_free()
	await create_timer(0.2).timeout
	print("[CONVOLUTION] ", "PASS" if ok else "FAIL", " rate=", rate, " wet=", wet, " dry=", dry)
	quit(0 if ok else 1)
