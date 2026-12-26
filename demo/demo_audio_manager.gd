extends KokoroAudioManager
## Demo autoload: enables the 0.4 Voice-management demo defaults before
## native initialization while keeping the addon default opt-in.

func _enter_tree() -> void:
	voice_management_enabled = true
	if max_logical_voices <= 0:
		max_logical_voices = 256
	if voice_group_ids.is_empty():
		voice_group_ids = PackedInt32Array([7])
		voice_group_max_real = PackedInt32Array([2])
		voice_group_radii = PackedFloat32Array([8.0])
		voice_group_max_within_radius = PackedInt32Array([2])
