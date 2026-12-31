extends KokoroAudioManager
## Demo autoload: enables the 0.4 Voice-management demo defaults before
## native initialization while keeping the addon default opt-in.

var closing := false

func _enter_tree() -> void:
	get_tree().auto_accept_quit = false
	voice_management_enabled = true
	if max_logical_voices <= 0:
		max_logical_voices = 256
	if voice_group_ids.is_empty():
		voice_group_ids = PackedInt32Array([7])
		voice_group_max_real = PackedInt32Array([2])
		voice_group_radii = PackedFloat32Array([8.0])
		voice_group_max_within_radius = PackedInt32Array([2])

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST or closing:
		return
	closing = true
	# AudioServer releases stopped playbacks on a later mix. Keep the tree alive
	# briefly with its scene paused so it cannot submit more audio commands.
	shutdown()
	get_tree().paused = true
	await get_tree().create_timer(0.1).timeout
	get_tree().quit()
