extends RefCounted

const GLOBAL_SURFACE := "Metal"
const GLOBAL_SPEED := 0.2

func setup(manager: KokoroAudioManager) -> AudioEvent:
	var music_event := add_music(manager)
	add_shoot(manager)
	add_actors(manager)
	add_spatial(manager)
	add_garden(manager)
	configure_mix(manager)
	return music_event

func add_music(manager: KokoroAudioManager) -> AudioEvent:
	var music_event := _make_event(
		"Music.Loop",
		["res://audio/music_loop.wav"],
		"Music", true, false, 0, PackedFloat32Array(), 0.44, 1.0, 1, false)
	music_event.streaming = true
	music_event.volume_randomization = 0.0
	music_event.pitch_randomization = 0.0
	_add_rtpc(music_event, "MusicEnergy", 0, 0.0, 1.0, 0.35, 1.0)
	manager.add_event(music_event)
	return music_event

func add_shoot(manager: KokoroAudioManager) -> void:
	manager.add_event(_make_event(
		"SFX.Shoot",
		["res://audio/shoot_01.wav", "res://audio/shoot_02.wav"],
		"SFX", false, false, 1, PackedFloat32Array([0.5, 0.5]), 0.9, 1.0, 4, true))

func add_actors(manager: KokoroAudioManager) -> void:
	var footstep_event := _make_event(
		"SFX.Footstep",
		["res://audio/footstep.wav", "res://audio/wood.wav"],
		"SFX", false, true, 0, PackedFloat32Array(), 0.8, 1.0, 0, false)
	footstep_event.clip_switch_groups = PackedStringArray(["Surface", "Surface"])
	footstep_event.clip_switch_values = PackedStringArray(["Metal", "Wood"])
	_add_rtpc(footstep_event, "Speed", 0, 0.0, 1.0, 0.2, 1.0)
	manager.add_event(footstep_event)
	var actor_loop_event := _make_event(
		"SFX.ActorLoop",
		["res://audio/fire.wav"],
		"SFX", true, true, 0, PackedFloat32Array(), 0.35, 1.0, 1, false)
	actor_loop_event.fade_in_ms = 60.0
	actor_loop_event.fade_out_ms = 120.0
	actor_loop_event.volume_randomization = 0.0
	actor_loop_event.pitch_randomization = 0.0
	_add_rtpc(actor_loop_event, "Speed", 1, 0.0, 1.0, 0.75, 1.25)
	actor_loop_event.rtpc_options = [{"curve": 2, "smoothing_ms": 30.0}]
	manager.add_event(actor_loop_event)
	manager.set_switch("Surface", GLOBAL_SURFACE)
	manager.set_rtpc("Speed", GLOBAL_SPEED)
	manager.set_parameters(0, "SFX.ActorLoop", {"Speed": GLOBAL_SPEED})

func add_spatial(manager: KokoroAudioManager) -> void:
	manager.add_event(_make_event(
		"SFX.Spatial",
		["res://audio/pickup.wav"],
		"SFX", false, true, 0, PackedFloat32Array(), 0.30, 1.0, 1, true))

func add_orbit(manager: KokoroAudioManager) -> void:
	add_spatial(manager)
	var orbit := _make_event("SFX.Orbit", ["res://audio/orbit.wav"], "SFX",
		true,true,0,PackedFloat32Array(),0.23,1.0,1,true)
	orbit.pitch_randomization = 0
	orbit.volume_randomization = 0
	orbit.fade_in_ms = 45
	orbit.fade_out_ms = 45
	manager.add_event(orbit)

func add_walk(manager: KokoroAudioManager) -> void:
	add_garden(manager, "res://audio/radio.wav", 0.36)
	var motor := _make_event("Walk.engine", ["res://audio/engine.wav"], "SFX",
		true,true,0,PackedFloat32Array(),0.92,1.0,1,true)
	motor.pitch_randomization = 0
	motor.volume_randomization = 0
	motor.min_distance = 3
	motor.max_distance = 40
	motor.fade_in_ms = 90
	motor.fade_out_ms = 90
	manager.add_event(motor)
	for clip in ["footstep", "shoot_01"]:
		var event := _make_event("Walk." + clip, ["res://audio/" + clip + ".wav"],
			"SFX", false, true, 0, PackedFloat32Array(), 0.22 if clip == "footstep" else 0.6, 1.0, 4, true)
		manager.add_event(event)

func add_garden(manager: KokoroAudioManager, clip := "res://audio/fire.wav", gain := 0.29) -> void:
	var garden_event := _make_event(
		"SFX.Garden",
		[clip],
		"SFX", true, true, 0, PackedFloat32Array(), gain, 1.0, 0, false)
	garden_event.voice_group = 7
	garden_event.spatial_profile = AudioEvent.PROFILE_HRTF_LOW
	garden_event.volume_randomization = 0.0
	garden_event.pitch_randomization = 0.0
	garden_event.fade_in_ms = 10.0
	garden_event.fade_out_ms = 80.0
	manager.add_event(garden_event)

func configure_mix(manager: KokoroAudioManager) -> void:
	if not manager.set_sidechain("Music", "SFX", -22.0, 4.0, true, 8.0, Vector3(8, 45, 120)):
		push_error("Could not install music ducking")
	manager.add_limiter_effect("Master", 0.95)
	manager.add_compressor_effect("Master", -14.0, 3.0, 8.0, 150.0)
	manager.add_reverb_effect("Reverb", 0.45, 0.6, 0.18, 1.0, 1.0)
	manager.set_bus_send("SFX", "Reverb", 0.25)
	manager.add_lowpass_effect("SFX", 7000.0, 0.7)
	var underwater: Array[KokoroBusAutomation] = [
		preload("res://automation/water_cutoff.tres"),
		preload("res://automation/water_send.tres"),
		preload("res://automation/water_volume.tres"),
	]
	if not manager.bind_bus_rtpcs(underwater):
		push_error("Could not bind the underwater bus automation")
	manager.add_delay_effect("Music", 160.0, 0.2, 0.12)
	manager.add_chorus_effect("Music", 0.4, 3.0, 14.0, 0.2)
	manager.set_bus_effect_param("Music", "delay", "mix", 0.15)

func _make_event(
	event_name: String,
	clips: Array,
	bus: String,
	looping: bool,
	spatial: bool,
	selection_mode: int,
	weights: PackedFloat32Array,
	volume: float,
	pitch: float,
	max_instances: int,
	steal_oldest: bool
) -> AudioEvent:
	var event := AudioEvent.new()
	event.event_name = event_name
	event.clips = PackedStringArray(clips)
	event.bus = bus
	event.volume = volume
	event.pitch = pitch
	event.looping = looping
	event.selection_mode = selection_mode
	event.clip_weights = weights
	event.spatial = spatial
	event.min_distance = 1.0
	event.max_distance = 24.0
	event.rolloff = 1.0
	event.attenuation_model = 1
	event.priority = 128
	event.max_instances = max_instances
	event.steal_oldest = steal_oldest
	event.fade_in_ms = 5.0
	event.fade_out_ms = 40.0
	event.volume_randomization = 0.15
	event.pitch_randomization = 1.5
	return event

func _add_rtpc(
	event: AudioEvent,
	parameter: String,
	target: int,
	input_min: float,
	input_max: float,
	output_min: float,
	output_max: float
) -> void:
	var parameters := event.rtpc_parameters
	parameters.append(parameter)
	event.rtpc_parameters = parameters
	var targets := event.rtpc_targets
	targets.append(target)
	event.rtpc_targets = targets
	var input_mins := event.rtpc_input_min
	input_mins.append(input_min)
	event.rtpc_input_min = input_mins
	var input_maxs := event.rtpc_input_max
	input_maxs.append(input_max)
	event.rtpc_input_max = input_maxs
	var output_mins := event.rtpc_output_min
	output_mins.append(output_min)
	event.rtpc_output_min = output_mins
	var output_maxs := event.rtpc_output_max
	output_maxs.append(output_max)
	event.rtpc_output_max = output_maxs
