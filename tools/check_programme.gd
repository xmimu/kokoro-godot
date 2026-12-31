extends SceneTree
## Offline only. No project scenes, playback, or file imports required.

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var autoload := root.get_node_or_null("AudioManager") as KokoroAudioManager
	if autoload:
		autoload.shutdown()
	var m := KokoroAudioManager.new()
	var pcm := PackedFloat32Array()
	for amplitude in [0.1, 0.001, 0.00001]:
		for i in 48000:
			pcm.append(amplitude * sin(TAU * i / 48.0))
	var levels := m.analyze_programme(pcm, 48000, 1)
	var tail := m.analyze_programme(PackedFloat32Array([1.0, 1.0]), 48000, 1)
	print("PROGRAMME ", levels, " TAIL ", tail)
	var ok: bool = (
		levels.size() == 6
		and absf(levels.integrated_lufs + 23.70928) < 0.001
		and levels.windows == 27
		and levels.gated_windows == 10
		and levels.absolute_windows == 20
		and tail.true_peak_dbtp > 2.0
		and tail.gated_windows == 0
		and m.analyze_programme(pcm, -1, 1).is_empty()
	)
	m.free()
	await create_timer(0.2).timeout
	quit(0 if ok else 1)
