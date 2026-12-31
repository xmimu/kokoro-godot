extends Node3D

## Minimal Kokoro demo:
##   Space  - shoot (randomized clips on the SFX bus)
##   F      - play a spatial sound at the moving emitter
##   M      - mute/unmute the Music bus
##   L      - stop all voices
##   R      - restart the looping music
##   1 / 2  - play object-scoped footsteps for Actor A / Actor B
##   3      - toggle Actor A Surface switch (Metal / Wood)
##   4      - cycle Actor A object RTPC Speed
##   5      - start/stop Actor A looping object instance
##   6      - toggle Actor A loop instance Speed override
##   7      - clear Actor A object overrides (falls back to globals)
##   8      - cycle Actor A importance bias
##   X      - destroy/recreate Actor A audio object
##   V      - toggle forced virtualization of the music loop
##   G      - play 3 overlapping SFX.Garden loops to show max-within-radius
##   T      - schedule two footsteps, then export the trace to user://
##   U      - toggle underwater SFX filtering and reverb send
##   B      - enable Viking v2 T or the parametric fallback
##   C      - show the HRTF credits and license
##   H      - toggle the synthetic headphone model

const AudioSetup := preload("res://scripts/kokoro_audio_setup.gd")
const ObjectDemo := preload("res://scripts/object_demo.gd")
const DemoHud := preload("res://scripts/demo_hud.gd")
const SmokeTest := preload("res://scripts/smoke_test.gd")

var manager: KokoroAudioManager
var emitter: KokoroAudioEmitter3D
var moving_emitter: Node3D
var actor_a_emitter: KokoroAudioEmitter3D
var actor_b_emitter: KokoroAudioEmitter3D
var actor_a_anchor: Node3D
var camera: Camera3D
var camera_listener: KokoroAudioListener3D
var object_demo: ObjectDemo
var demo_hud: DemoHud
var orbit_time := 0.0
var hud_timer := 0.0
var music_voice := 0
var music_muted := false
var music_virtual := false
var tracing := false
var underwater := false
var headphones := false

func _ready() -> void:
	manager = get_node("/root/AudioManager")
	if "--hrtf-pressure" in OS.get_cmdline_user_args():
		set_process(false)
		set_process_unhandled_input(false)
		AudioServer.set_bus_volume_db(0, -80.0)
		var probe := preload("res://scripts/hrtf_pressure.gd").new()
		var ok: bool = await probe.run(get_tree(), manager)
		print("[HRTF] RESULT: ", "PASS" if ok else "FAIL")
		manager.shutdown()
		await get_tree().create_timer(0.1).timeout
		get_tree().quit(0 if ok else 1)
		return
	var audio_setup := AudioSetup.new()
	var music_event: AudioEvent = audio_setup.setup(manager)

	camera = get_node("Camera3D") as Camera3D
	camera.position = Vector3(0.0, 2.2, 7.0)
	camera.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	camera_listener = KokoroAudioListener3D.new()
	camera.add_child(camera_listener)
	var sun := get_node("Sun") as DirectionalLight3D
	sun.rotation_degrees = Vector3(-52.0, -32.0, 0.0)

	moving_emitter = get_node("MovingEmitter") as Node3D
	emitter = KokoroAudioEmitter3D.new()
	moving_emitter.add_child(emitter)

	actor_a_anchor = get_node("ActorA") as Node3D
	var actor_b_anchor := get_node("ActorB") as Node3D
	actor_a_emitter = KokoroAudioEmitter3D.new()
	actor_a_anchor.add_child(actor_a_emitter)
	actor_b_emitter = KokoroAudioEmitter3D.new()
	actor_b_anchor.add_child(actor_b_emitter)

	object_demo = ObjectDemo.new()
	object_demo.setup(manager, actor_a_emitter, actor_b_emitter)

	demo_hud = DemoHud.new()
	demo_hud.build(self)

	var smoke_test := "--smoke-test" in OS.get_cmdline_user_args()
	if smoke_test:
		# Attenuate the test process after Kokoro's meters, before device output.
		AudioServer.set_bus_volume_db(0, -60.0)
	music_voice = manager.play_event("Music.Loop")

	if smoke_test:
		_run_smoke_test(music_event)

func _run_smoke_test(music_event: AudioEvent) -> void:
	var smoke := SmokeTest.new()
	var ok: bool = await smoke.run(self, manager, emitter, music_event, music_voice)
	print("[SMOKE] RESULT: ", "PASS" if ok else "FAIL")
	manager.shutdown()
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if ok else 1)

func _process(delta: float) -> void:
	orbit_time += delta
	moving_emitter.position = Vector3(cos(orbit_time) * 4.0, 0.9, sin(orbit_time) * 4.0)
	manager.set_rtpc("MusicEnergy", 0.5 + 0.5 * sin(orbit_time))

	hud_timer += delta
	if hud_timer >= 0.2:
		hud_timer = 0.0
		demo_hud.update(
			manager.stats(),
			object_demo.get_hud_state(),
			object_demo.get_instance_status_text(),
			music_muted,
			music_virtual,
		)

func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if demo_hud.credits.visible:
		if key_event.keycode in [KEY_ESCAPE, KEY_C]:
			demo_hud.credits.hide()
		return
	match key_event.keycode:
		KEY_SPACE:
			manager.play_event("SFX.Shoot")
		KEY_F:
			emitter.play_event("SFX.Spatial")
		KEY_M:
			music_muted = not music_muted
			manager.set_bus_mute("Music", music_muted)
		KEY_L:
			object_demo.stop_all()
		KEY_R:
			music_virtual = false
			music_voice = manager.play_event("Music.Loop")
		KEY_1:
			object_demo.post_footstep_a()
		KEY_2:
			object_demo.post_footstep_b()
		KEY_3:
			object_demo.toggle_actor_a_surface()
		KEY_4:
			object_demo.cycle_actor_a_speed()
		KEY_5:
			object_demo.toggle_actor_a_loop()
		KEY_6:
			object_demo.toggle_instance_override()
		KEY_7:
			object_demo.clear_actor_a_overrides()
		KEY_8:
			object_demo.cycle_actor_a_importance()
		KEY_X:
			object_demo.toggle_actor_a_object()
			actor_a_anchor.visible = object_demo.has_actor_a()
		KEY_V:
			if music_voice != 0:
				music_virtual = not music_virtual
				manager.set_voice_virtual(music_voice, music_virtual)
		KEY_G:
			manager.play_event_at("SFX.Garden", Vector3(0.0, 0.0, -2.0))
			manager.play_event_at("SFX.Garden", Vector3(1.0, 0.0, -2.0))
			manager.play_event_at("SFX.Garden", Vector3(1.5, 0.0, -2.5))
		KEY_T:
			_trace_steps()
		KEY_H:
			if manager.set_binaural(not headphones, 32768):
				headphones = not headphones
				print("[SPATIAL] binaural=", headphones)
		KEY_B:
			if manager.enable_hrtf(true):
				headphones = true
				var rate := int(manager.stats().sample_rate)
				print("[SPATIAL] ", "Viking v2 T" if rate in [44100, 48000] else "Parametric", " ", rate)
			else:
				push_warning("Could not enable built-in HRTF, keeping previous mode")
		KEY_C:
			demo_hud.show_credits(manager.builtin_hrtf_notice())
		KEY_U:
			underwater = not underwater
			if underwater:
				manager.set_rtpc("Depth", 1.0)
			else:
				manager.clear_rtpc("Depth")
			print("[MIX] underwater=", underwater)

func _trace_steps() -> void:
	if tracing or not object_demo.has_actor_a() or "--smoke-test" in OS.get_cmdline_user_args():
		return
	tracing = true
	manager.set_playback_diagnostics(true)
	# Clear earlier demo notifications before starting the capture.
	while not manager.poll_voice_event().is_empty():
		pass
	var pair := object_demo.schedule_missing_step()
	await get_tree().create_timer(0.4).timeout
	manager.set_playback_diagnostics(false)
	tracing = false
	if pair.is_empty():
		push_warning("Could not schedule the two footsteps")
		return
	var path := "user://steps-%d-%d.jsonl" % [OS.get_process_id(), Time.get_ticks_usec()]
	var count := manager.export_voice_trace(path)
	print("[TRACE] ", pair, " B=", manager.instance_status(pair.b), " rows=", count, " path=", ProjectSettings.globalize_path(path))
