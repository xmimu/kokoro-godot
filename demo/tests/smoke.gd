extends Node3D
## Integration fixture. Interactive scenes register only their own audio events.

@onready var camera_listener: KokoroAudioListener3D = $Stage/Camera3D/Listener
var object_demo := preload("res://scripts/object_demo.gd").new()
var orbit_time := 0.0

func _ready() -> void:
	AudioServer.set_bus_volume_db(0, -60.0)
	var music := preload("res://scripts/kokoro_audio_setup.gd").new().setup(AudioManager)
	object_demo.setup(AudioManager, $Actors/ActorA, $Actors/ActorB)
	var voice := AudioManager.play_event("Music.Loop")
	var smoke := preload("res://scripts/smoke_test.gd").new()
	var ok: bool = await smoke.run(self, AudioManager, $Source, music, voice)
	set_process(false)
	print("[SMOKE] RESULT: ", "PASS" if ok else "FAIL")
	AudioManager.shutdown()
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if ok else 1)

func _process(delta: float) -> void:
	orbit_time += delta
	$Source.position = Vector3(cos(orbit_time) * 4.0, 0.9, sin(orbit_time) * 4.0)
	AudioManager.set_parameter("MusicEnergy", 0.5 + 0.5 * sin(orbit_time))
