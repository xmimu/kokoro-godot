extends "res://scripts/test_scene.gd"
## Shared player and meter display for scenes that use the Music bus.

var voice := 0

func _begin() -> void:
	setup.add_music(AudioManager)
	hud.add_child(preload("res://scripts/meters.gd").new())
	AudioManager.set_rtpc("MusicEnergy", 0.75)

func _handle(key: Key) -> void:
	match key:
		KEY_R:
			if voice == 0:
				voice = AudioManager.play_event("Music.Loop")
			else:
				AudioManager.seek_voice(voice, 0.0)
		KEY_L:
			voice = 0
