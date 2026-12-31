extends Node
## Runs beside the current scene so the same probe can navigate through real reloads.

const Hud := preload("res://scripts/demo_hud.gd")
const Probe := preload("res://scripts/smoke_test.gd")
var ok := true

func _ready() -> void:
	AudioServer.set_bus_volume_db(0, -60.0)
	await get_tree().process_frame
	print("[SCENES] driver=", AudioServer.get_driver_name(), " rate=", AudioServer.get_mix_rate())
	_check(AudioManager.stats().is_empty(), "menu is silent")
	_key(KEY_C)
	_key(KEY_2)
	_key(KEY_ESCAPE)
	_check(await _at(-1), "credits consume shortcuts and Esc")
	# Exercise a mouse click on a menu card and a control, then keyboard navigation.
	_click(Vector2(150, 224))
	if await _at(0):
		_click(Vector2(85, 425))
		await get_tree().create_timer(0.2).timeout
		_check(AudioManager.stats().active_voices == 1, "click starts streaming music")
		_key(KEY_M)
		_key(KEY_E)
		_key(KEY_SPACE)
		_check(get_tree().current_scene.muted and get_tree().current_scene.automatic, "playback controls")
	if await _go(KEY_F2, 1):
		_key(KEY_B)
		_key(KEY_R)
		await get_tree().create_timer(0.15).timeout
		var state := AudioManager.stats()
		_check(state.binaural_voice_limit > 0 and state.total_plays > 0, "moving headphone source")
		_key(KEY_C)
		_key(KEY_ESCAPE)
		_check(get_tree().current_scene.scene_file_path == Hud.path(1), "close credits in place")
	if await _go(KEY_F3, 2):
		for key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]:
			_key(key)
		var actors = get_tree().current_scene.actors
		_check(actors.actor_a_loop > 0 and actors.instance_override and actors.actor_a_surface == "Wood", "object keys stay local")
		_key(KEY_7)
		_check(not actors.instance_override and actors.actor_a_speed == 0.2, "clear object overrides")
		_key(KEY_X)
		_check(not actors.has_actor_a(), "destroy object")
		_key(KEY_X)
		_check(actors.has_actor_a(), "recreate object")
		_key(KEY_T) # Leave while the scheduled pair and trace timer are pending.
	if await _go(KEY_F4, 3):
		_key(KEY_U)
		_key(KEY_D)
		_key(KEY_P)
		_key(KEY_R)
		_key(KEY_SPACE)
		await get_tree().create_timer(0.5).timeout
		var mix = get_tree().current_scene
		_check(mix.underwater and mix.mode == 2 and not mix.rms, "mix controls")
		_check(AudioManager.stats().total_plays == 2, "no scheduled sounds from the last scene")
	if await _go(KEY_F5, 4):
		_key(KEY_R)
		_key(KEY_W)
		_key(KEY_M)
		await get_tree().create_timer(1.05).timeout
		_check(get_tree().current_scene.hits == 5 and AudioManager.stats().real_voices == 1, "wall blocks all rays")
		_key(KEY_W)
		await get_tree().create_timer(1.05).timeout
		_check(get_tree().current_scene.hits == 0, "wall clears all rays")
	if await _go(KEY_F6, 5):
		_key(KEY_R)
		await get_tree().create_timer(0.15).timeout
		_key(KEY_V)
		await get_tree().create_timer(0.2).timeout
		_check(AudioManager.stats().virtual_voices == 1, "virtualize music")
		_key(KEY_V)
		_key(KEY_G)
		await get_tree().create_timer(0.3).timeout
		var voices := AudioManager.stats()
		_check(voices.radius_checks > 0 and voices.virtual_voices >= 1 and voices.real_voices == 3, "radius limit")
		_key(KEY_L)
		await get_tree().create_timer(0.25).timeout
		_check(AudioManager.stats().active_voices == 0, "stop all")
	if await _go(KEY_F7, 6):
		var eq = get_tree().current_scene
		_check(eq.slot == 0, "one master EQ slot")
		_check(AudioManager.add_eq_effect("Master", [eq.bands[0], {"kind": "bad"}]) == -1, "reject partial EQ chain")
		var invalid: Dictionary = eq.bands[1].duplicate()
		invalid.q = 0.0
		_check(AudioManager.add_eq_effect("Master", [invalid]) == -1, "reject invalid Q")
		for key in [KEY_R, KEY_SPACE, KEY_1, KEY_Q, KEY_F, KEY_W]:
			_key(key)
		var low: Dictionary = eq.bands[0]
		_check(low.gain_db == 9 and low.frequency == 320 and low.q == 1, "edit shelf")
		_check(await Probe.peak_over_window(get_tree(), AudioManager, "Master") > 0, "EQ passes audio")
		_key(KEY_B)
		_check(eq.bypassed, "bypass EQ")
		_key(KEY_X)
		for band in eq.bands:
			_check(band.gain_db == 0, "reset EQ")
	if await _go(KEY_F8, 7):
		var emission = get_tree().current_scene
		var id: int = emission.get_node("Source").get_emitter_id()
		_check(not AudioManager.set_emitter_directivity(id, Vector3.ZERO, 30, 110, 0.1), "reject invalid axis")
		_check(not AudioManager.set_emitter_air_absorption(id, Vector3(-1, 0, 0)), "reject negative loss")
		_key(KEY_R)
		var front := await Probe.peak_over_window(get_tree(), AudioManager, "SFX", 0.45)
		for i in 4:
			_key(KEY_T)
		var rear := await Probe.peak_over_window(get_tree(), AudioManager, "SFX", 0.45)
		_key(KEY_D)
		var omni := await Probe.peak_over_window(get_tree(), AudioManager, "SFX", 0.45)
		_key(KEY_A)
		_key(KEY_M)
		_key(KEY_M)
		var far := await Probe.peak_over_window(get_tree(), AudioManager, "SFX", 0.45)
		print("[SCENES] front=", front, " rear=", rear, " omni=", omni, " air20m=", far)
		_check(rear > 0 and rear < front * 0.35 and omni > rear * 3, "cone and omni output")
		_check(emission.air and emission.distance == 2 and far > 0 and far < omni, "air loss at 20 m")
	if await _go(KEY_F9, 8):
		_key(KEY_R)
		await get_tree().create_timer(0.35).timeout
		var limited := await Probe.peak_over_window(get_tree(), AudioManager, "Master", 0.35)
		_key(KEY_B)
		var dry := await Probe.peak_over_window(get_tree(), AudioManager, "Master", 0.45)
		print("[SCENES] limited=", limited, " dry=", dry)
		_check(limited > 0 and limited <= 0.0401 and dry > limited, "lookahead bypass")
		_key(KEY_A)
		_key(KEY_P)
		_key(KEY_W)
		_key(KEY_V)
		_key(KEY_SPACE)
		await get_tree().create_timer(0.55).timeout
		var mix = get_tree().current_scene
		var quiet := float(AudioManager.bus_meter("Music").peak)
		_check(mix.combat > 0 and mix.pause_mix > 0 and quiet > 0, "paused battle")
		_key(KEY_P)
		await get_tree().create_timer(0.55).timeout
		var restored := float(AudioManager.bus_meter("Music").peak)
		print("[SCENES] paused=", quiet, " restored=", restored)
		_check(mix.pause_mix == 0 and restored > quiet * 2 and restored < dry * 0.4, "restore battle with player gain")
		var levels := AudioManager.stats()
		print("[SCENES] LUFS=", levels.momentary_lufs, " TP=", levels.true_peak)
		_check(levels.momentary_lufs > -90 and levels.true_peak > 0, "live levels")
	_click(Vector2(370, 36))
	if await _at(0):
		_check(not get_tree().current_scene.muted and not get_tree().current_scene.automatic, "re-entry resets state")
		_key(KEY_R)
		await get_tree().create_timer(0.2).timeout
		_check(AudioManager.bus_meter("Music").get("peak", 0.0) > 0, "music bus unmuted after re-entry")
		_click(Vector2(90, 36))
		await _at(-1)
	for i in Hud.SCENES.size():
		await _go(KEY_F1 + i, i)
		await _go(KEY_ESCAPE, -1)
	await get_tree().create_timer(0.2).timeout
	_check(AudioManager.get_child_count() == 0, "players retired")
	print("[SCENES] RESULT: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

func _key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	get_viewport().push_input(event, true)

func _click(point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = point
		event.global_position = point
		get_viewport().push_input(event, true)

func _go(key: Key, index: int) -> bool:
	_key(key)
	return await _at(index)

func _at(index: int) -> bool:
	for i in 5:
		await get_tree().process_frame
	var path := Hud.path(index)
	var scene := get_tree().current_scene
	if not _check(scene != null and scene.scene_file_path == path, "navigate to " + path):
		return false
	var state := AudioManager.stats()
	if index < 0:
		return _check(state.is_empty(), "menu released runtime")
	return _check(not state.is_empty() and state.active_voices == 0 and state.total_plays == 0
		and state.binaural_voice_limit == 0 and AudioManager.get_child_count() == 1, "fresh runtime for " + path)

func _check(result: bool, description: String) -> bool:
	if not result:
		print("[SCENES] FAIL: ", description)
		ok = false
	return result
