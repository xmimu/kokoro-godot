extends Node
## Runs beside the current scene so the same probe can navigate through real reloads.

const Hud := preload("res://scripts/demo_hud.gd")
const Probe := preload("res://scripts/smoke_test.gd")
var ok := true

func _ready() -> void:
	await get_tree().process_frame
	print("[SCENES] driver=", AudioServer.get_driver_name(), " rate=", AudioServer.get_mix_rate())
	_check(AudioManager.stats().is_empty(), "menu is silent")
	_click(Vector2(486, 515))
	_check(AudioManager.output_level == 0 and AudioServer.is_bus_mute(0), "global zero mutes")
	_click(Vector2(659, 515))
	_check(AudioManager.output_level == 100 and not AudioServer.is_bus_mute(0), "full level")
	_click(Vector2(573, 515))
	_check(AudioManager.output_level == 50, "slider midpoint")
	_key(KEY_MINUS)
	_check(AudioManager.output_level == 45, "quieter hotkey")
	_key(KEY_EQUAL)
	_check(absf(AudioServer.get_bus_volume_db(0) - (-60.0 + linear_to_db(0.25))) < 0.01, "output trim")
	_key(KEY_C)
	_key(KEY_2)
	_key(KEY_ESCAPE)
	_check(await _at(-1), "credits consume shortcuts and Esc")
	# Exercise a mouse click on a menu card and a control, then keyboard navigation.
	_click(Vector2(150, 178))
	if await _at(0):
		_click(Vector2(85, 425))
		await get_tree().create_timer(0.2).timeout
		_check(AudioManager.stats().active_voices == 1, "click starts streaming surf")
		_click(Vector2(486,515))
		_check(AudioServer.is_bus_mute(0) and AudioManager.stats().active_voices==1, "mute keeps stream alive")
		_click(Vector2(573,515))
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
		var orbit = get_tree().current_scene
		_check(orbit.get_node("Listener").global_position.is_zero_approx(),"listener at orbit center")
		_key(KEY_T)
		await get_tree().create_timer(0.45).timeout
		_check(orbit.track==1 and orbit.get_node("Source").position.y>0.8,"vertical arc")
		_key(KEY_T)
		await get_tree().create_timer(0.3).timeout
		var point: Vector3 = orbit.get_node("Source").position
		_check(orbit.track==2 and is_equal_approx(point.length(),3.2) and point.z > -3.15,"random sphere")
		_key(KEY_P)
		await get_tree().create_timer(0.1).timeout
		_check(AudioManager.stats().active_voices==1 and AudioManager.stats().master_peak>0,"continuous spherical HRTF")
		_check(point==orbit.get_node("Source").position,"freeze sphere")
		_key(KEY_T)
		_check(orbit.track==0,"restore horizontal")
		_key(KEY_C)
		_key(KEY_ESCAPE)
		_check(get_tree().current_scene.scene_file_path == Hud.path(1), "close credits in place")
	var old_session := 0
	var old_recording := 0
	if await _go(KEY_F3, 2):
		_check(await _footsteps() == true, "F3 object and instance comparison")
		_key(KEY_T) # Leave while the scheduled pair and trace timer are pending.
		old_session = AudioManager.diagnostic_stats().session_id
		old_recording = get_tree().current_scene.recording
		_check(old_recording > 0 and old_session > 0, "trace subscription created")
	if await _go(KEY_F4, 3):
		_check(AudioManager.diagnostic_stats().session_id != old_session, "new diagnostic session")
		_check(AudioManager.trace_stats(old_recording).is_empty() and AudioManager.poll_log().is_empty(), "no stale subscriptions or logs")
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
		var station = get_tree().current_scene
		if DisplayServer.get_name() != "headless":
			_click(Vector2(480,250))
			var turn := InputEventMouseMotion.new()
			turn.relative = Vector2(100, 20)
			get_viewport().push_input(turn,true)
			_check(absf(station.player.rotation.y)>0.1,"mouse turn")
			_key(KEY_TAB)
			_check(Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"release mouse")
			station.player.rotation = Vector3.ZERO
			station.camera.rotation = Vector3.ZERO
		var bent := AudioManager.portal_path(station.portals,1,Vector3(4.5,1.55,1.9),3,station.get_node("Source").global_position)
		_check(not bent.is_empty() and bent.hops==2 and bent.excess_seconds>0 and bent.bands.z<bent.bands.x,"portal diffraction")
		_key(KEY_R)
		await get_tree().create_timer(0.35).timeout
		_check(AudioManager.probe_motion(station.loop), "start motion diagnostics")
		var open := await Probe.peak_over_window(get_tree(), AudioManager, "SFX", 0.25)
		_key(KEY_E)
		_key(KEY_M)
		await get_tree().create_timer(0.85).timeout
		var shut := await Probe.peak_over_window(get_tree(), AudioManager, "SFX", 0.25)
		var reflected := await Probe.peak_over_window(get_tree(), AudioManager, "Hall", 0.25)
		print("[SCENES] open=",open," closed=",shut," room=",reflected)
		_check(station.hits == 5 and open > shut and reflected > 0, "door occludes direct sound only")
		_key(KEY_B)
		await get_tree().create_timer(0.16).timeout
		var tail := await Probe.peak_over_window(get_tree(), AudioManager, "Hall", 0.1)
		_check(tail>0 and not station.wet,"FDN continues after send fades")
		_key(KEY_B)
		_key(KEY_E)
		await get_tree().create_timer(0.8).timeout
		_check(station.hits == 0, "door clears all rays")
		station.player.position.x = 4.5
		await get_tree().create_timer(0.22).timeout
		var apparent: Vector3 = station.get_node("Feed").position
		print("[SCENES] lateral bend_ms=",station.bend*1000," rays=",station.hits," apparent=",apparent)
		_check(station.bend>0 and station.hits>0 and apparent.x<0,"side wall steers radio toward opening")
		station.player.position.x = 0
		await get_tree().create_timer(0.22).timeout
		_key(KEY_SPACE)
		await _walk(KEY_W, 1.7)
		_check(station.player.position.z < -4 and station.player.position.z > -9, "walk into gallery")
		var passage := await Probe.peak_over_window(get_tree(),AudioManager,"Gallery",0.3)
		await _walk(KEY_W, 1.2)
		var booth := await Probe.peak_over_window(get_tree(),AudioManager,"Booth",0.3)
		_check(station.player.position.z < -9 and booth>0 and passage>0, "booth return")
		var motion := AudioManager.motion_sample()
		print("[SCENES] motion=",motion)
		_check(motion.get("voice",0)==station.loop and motion.listener==0 and motion.frames>0,"listener diagnostics")
		AudioManager.probe_motion(0)
		_key(KEY_B)
		await _walk(KEY_S, 4.2)
		_check(station.player.position.z > 4 and not station.wet, "return outdoors")
		_key(KEY_R)
		station.player.position.z = 8.4
		station.player.rotation.y = PI
		var drive_trace := AudioManager.subscribe_trace(64)
		_key(KEY_V)
		var engine_voice: int = station.motor
		await get_tree().create_timer(0.85).timeout
		var approach := AudioManager.motion_sample()
		var motor_peak := await Probe.peak_over_window(get_tree(),AudioManager,"SFX",0.25)
		_key(KEY_V) # Ignore a second request while the same car is passing.
		var worst_hits := 0
		var pass_timer := get_tree().create_timer(1.0)
		while pass_timer.time_left > 0:
			await get_tree().physics_frame
			worst_hits = maxi(worst_hits, absi(station.car_hits))
		_check(worst_hits == 0, "unobstructed engine from the middle of the courtyard")
		var recede := AudioManager.motion_sample()
		# At 2.1 s we have crossed the 1.86 s loop seam, with only the car on SFX.
		var loop_peak := await Probe.peak_over_window(get_tree(),AudioManager,"SFX",0.18)
		# The last footstep can start in the same audio block. Count only Walk.engine.
		var engine_event := 0
		var starts := {}
		for row in AudioManager.read_trace(drive_trace):
			if row.kind == "Started":
				starts[row.event_id] = starts.get(row.event_id, 0) + 1
				if row.voice == engine_voice:
					engine_event = row.event_id
		AudioManager.unsubscribe_trace(drive_trace)
		_check(engine_voice > 0 and approach.get("voice") == engine_voice and recede.get("voice") == engine_voice
			and engine_event > 0 and starts[engine_event] == 1 and loop_peak > 0,
			"one continuous engine voice across the loop seam")
		print("[SCENES] car pitch=", approach.get("pitch",0), " -> ", recede.get("pitch",0),
			" peak=", motor_peak, " loop_peak=", loop_peak, " blocked_rays=", worst_hits,
			" engine_starts=", starts.get(engine_event,0))
		_check(approach.get("pitch",0)>1.04 and recede.get("pitch",2)<0.96 and motor_peak>0,"real Doppler pass")
		await get_tree().create_timer(1.07).timeout
		_check(station.motor==0 and not station.get_node("Car").visible,"car cleared")
		_key(KEY_V)
		_check(station.travel>0 and station.motor>0,"reverse traffic")
		_key(KEY_L)
		_check(station.motor==0,"stop traffic")
		var state := AudioManager.stats()
		print("[SCENES] gallery=",passage," booth=",booth," walk_z=",station.player.position.z," dropped=",state.dropped_commands)
		_check(state.dropped_commands==0 and state.dropped_notifications==0,"walk queue")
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
	if await _go(KEY_F8, 7):
		var fx = get_tree().current_scene
		_check(fx.slot >= 0, "true peak slot")
		_check(AudioManager.add_true_peak_limiter("Master", 0.8, 69) == -1, "reject short prediction")
		_check(AudioManager.add_true_peak_limiter("Master", 1.2, 240) == -1, "reject invalid ceiling")
		_key(KEY_R)
		await get_tree().create_timer(0.35).timeout
		var limited := 0.0
		var peak_tp := 0.0
		for i in 24:
			await get_tree().process_frame
			limited = maxf(limited, AudioManager.bus_meter("Master").peak)
			peak_tp = maxf(peak_tp, AudioManager.stats().true_peak)
		_check(peak_tp > 0 and peak_tp <= fx.CEILING + 0.000001, "intersample ceiling")
		_key(KEY_B)
		var dry := await Probe.peak_over_window(get_tree(), AudioManager, "Master", 0.45)
		print("[SCENES] limited=", limited, " tp=", peak_tp, " dry=", dry)
		_check(limited > 0 and limited <= fx.CEILING + 0.000001 and dry > fx.CEILING, "true peak bypass")
		_key(KEY_B)
		await get_tree().create_timer(0.12).timeout
		_check(not fx.bypassed and AudioManager.stats().true_peak <= fx.CEILING + 0.000001, "restore true peak")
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
	if await _go(KEY_F9, 8):
		_check(await _score() == true, "complete the F9 controls and restart test")
	_click(Vector2(382, 36))
	if await _at(0):
		_check(not get_tree().current_scene.muted and not get_tree().current_scene.automatic, "re-entry resets state")
		_key(KEY_R)
		await get_tree().create_timer(0.2).timeout
		_check(AudioManager.bus_meter("Music").get("peak", 0.0) > 0, "music bus unmuted after re-entry")
		# Exercise the developer API without exposing an EQ editor in the demo.
		var band := {"kind": "peak", "frequency": 1200, "q": 1.0, "gain_db": -6.0}
		_check(AudioManager.add_eq_effect("Master", [band, {"kind": "bad"}]) == -1, "reject partial EQ chain")
		var invalid := band.duplicate()
		invalid.q = 0.0
		_check(AudioManager.add_eq_effect("Master", [invalid]) == -1, "reject invalid Q")
		var slot := AudioManager.add_eq_effect("Master", [band, band])
		_check(slot >= 0 and AudioManager.set_bus_effect_param_at("Master", slot, "b2.gain_db", -3.0), "update EQ band")
		_check(await Probe.peak_over_window(get_tree(), AudioManager, "Master") > 0, "EQ passes audio")
		_check(AudioManager.set_bus_effect_bypass("Master", slot, true, 5.0), "bypass EQ")
		_click(Vector2(90, 36))
		await _at(-1)
	for i in Hud.SCENES.size():
		await _go(KEY_F1 + i, i)
		await _go(KEY_ESCAPE, -1)
	await get_tree().create_timer(0.2).timeout
	_check(AudioManager.get_child_count(true) == 0, "players retired")
	print("[SCENES] RESULT: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

func _footsteps() -> bool:
	var scene = get_tree().current_scene
	var actors = scene.actors
	var recorder := AudioManager.subscribe_trace(128)
	_click(Vector2(134, 202))
	_click(Vector2(590, 202))
	await get_tree().create_timer(0.18).timeout
	_check(scene.left.last_id > 0 and scene.right.last_id > 0, "click both actors without dropping a step")
	_key(KEY_SPACE)
	await get_tree().create_timer(0.8).timeout
	var metal: int = scene.left.last_id
	var wood: int = scene.right.last_id
	_key(KEY_6)
	await get_tree().create_timer(0.22).timeout
	var once: int = scene.left.last_id
	_check(scene.left.last_step == "Wood" and actors.actor_a_surface == "Metal", "temporary wood on metal")
	await get_tree().create_timer(0.58).timeout
	var restored: int = scene.left.last_id
	_key(KEY_3)
	await get_tree().create_timer(0.18).timeout
	var changed: int = scene.left.last_id
	_check(actors.actor_a_surface == "Wood" and scene.right.last_id == wood, "only change A")
	var played := {}
	for row in AudioManager.read_trace(recorder):
		if row.kind == "Started":
			played[row.instance] = row
	AudioManager.unsubscribe_trace(recorder)
	for id in [metal, wood, once, restored, changed]:
		if not _check(played.has(id), "footfall reached the renderer"):
			return false
	_check(played[metal].asset_id != played[wood].asset_id and played[once].asset_id == played[wood].asset_id
		and played[restored].asset_id == played[metal].asset_id and played[changed].asset_id == played[wood].asset_id,
		"selector chooses the right recordings for object and instance")
	_check(played[once].object_id == actors.actor_a and played[wood].object_id == actors.actor_b
		and played[wood].sample_position - played[metal].sample_position == roundi(scene.rate * 0.62), "compare A then B")
	print("[SCENES] steps A=", metal, " B=", wood, " once=", once, " restored=", restored, " changed=", changed)
	_key(KEY_5)
	_key(KEY_4)
	await get_tree().create_timer(0.56).timeout
	_check(scene.walking and actors.actor_a_speed == 1.0 and scene.left.last_id > changed + 1, "fast steps")
	_key(KEY_7)
	_check(actors.actor_a_speed == 0.2 and actors.actor_a_surface == "Metal", "global defaults")
	_key(KEY_6)
	_key(KEY_L)
	await get_tree().create_timer(0.72).timeout
	_check(not scene.walking and scene.pending.is_empty() and AudioManager.stats().active_voices == 0, "cancel preview")
	_key(KEY_SPACE)
	_key(KEY_X)
	_key(KEY_5)
	await get_tree().create_timer(0.8).timeout
	_check(not actors.has_actor_a() and not scene.walking and scene.right.last_id > wood, "B still plays its scheduled step after removing A")
	_key(KEY_X)
	_check(actors.has_actor_a(), "recreate object")
	_key(KEY_T)
	await get_tree().create_timer(0.50).timeout
	_check(scene.right.rejected and scene.right.last_step == "Sand" and scene.recording == 0
		and scene.hint.contains("Conditions"), "explain missing sand in the scene")
	_key(KEY_2)
	await get_tree().create_timer(0.18).timeout
	return not scene.right.rejected and scene.right.last_step == "Wood"

func _score() -> bool:
	var score = get_tree().current_scene
	var rate := int(AudioManager.stats().sample_rate)
	var start: int = score.segment_start
	_check(start >= 0 and score.display.section == 0 and AudioManager.bus_meter("Music").peak > 0,
		"F9 starts the two stems of Night Flight")
	for wave in score.display.waves:
		_check(Array(wave).max() > 0.05, "nonempty waveform in exported project")
	_key(KEY_E)
	_click(Vector2(51, 244))
	await get_tree().create_timer(0.18).timeout
	_check(AudioManager.bus_meter("Music").peak < 0.0001 and AudioManager.stats().real_voices == 2,
		"zero faders keep both stems on the clock")
	_click(Vector2(222, 244))
	_check(await Probe.peak_over_window(get_tree(), AudioManager, "Music", 0.15) > 0.01, "solo synth")
	_key(KEY_E)
	_check(score.display.faders[1].value == 100, "restore drums")
	_key(KEY_J)
	_key(KEY_Q)
	if not _check(not score.hit.is_empty() and not score.next_segment.is_empty(), "queue chime and section B"):
		return false
	var bell: int = score.hit.target_sample
	var target: int = score.next_segment.target_sample
	_check((bell - start) % (rate / 2) == 0 and (target - start) % (rate * 2) == 0, "120 BPM grid")
	await get_tree().create_timer(2.5).timeout
	print("[SCENES] Night Flight A=", start, " chime=", score.chime_start, " B=", score.segment_start)
	_check(score.chime_start == bell and score.segment_start == target and score.display.section == 1,
		"chime on beat and B on bar")
	_key(KEY_Q)
	if _check(not score.next_segment.is_empty(), "schedule A before stop"):
		var children: Array = score.next_segment.children
		_key(KEY_G)
		await get_tree().create_timer(0.2).timeout
		for track in children:
			_check(AudioManager.instance_status(track.instance).get("state") == "Cancelled", "stop cancels both tracks")
		_check(AudioManager.stats().active_voices == 0, "score stopped")
		_key(KEY_G)
		await get_tree().create_timer(0.35).timeout
		_check(score.display.section == 0 and score.segment_start > target, "restart from A")
		_key(KEY_Q)
		_key(KEY_J)
		return not score.next_segment.is_empty() and not score.hit.is_empty()
	return false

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
	var slider := scene.find_child("MasterVolume", true, false) as HSlider
	_check(slider != null and slider.value == 50 and AudioManager.output_level == 50, "shared level in " + path)
	var state := AudioManager.stats()
	if index < 0:
		return _check(state.is_empty(), "menu released runtime")
	if Hud.SCENES[index].id == "score":
		await get_tree().create_timer(0.35).timeout
		state = AudioManager.stats()
		return _check(state.real_voices == 2 and state.total_plays == 2 and state.stream_underruns == 0
			and AudioManager.get_child_count(true) == 1, "fresh music session")
	if index == 4:
		for retry in 30:
			if state.binaural_voice_limit > 0:
				break
			await get_tree().process_frame
			state = AudioManager.stats()
	return _check(not state.is_empty() and state.active_voices == 0 and state.total_plays == 0
		and (state.binaural_voice_limit > 0 if index == 4 else state.binaural_voice_limit == 0)
		and AudioManager.get_child_count() == 0 and AudioManager.get_child_count(true) == 1,
		"fresh runtime for " + path)

func _check(result: bool, description: String) -> bool:
	if not result:
		print("[SCENES] FAIL: ", description)
		ok = false
	return result

func _walk(key: Key, seconds: float) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	Input.parse_input_event(event)
	var deadline := Time.get_ticks_usec()+roundi(seconds*1e6)
	var costs := PackedFloat32Array()
	while Time.get_ticks_usec()<deadline:
		await get_tree().process_frame
		costs.append(AudioManager.stats().binaural_render_percent)
	costs.sort()
	var n := costs.size()
	if _check(n>0 and costs[-1]>0,"walk render measurements"):
		print("[SCENES] walk frames=",n," render_pct p95=",costs[ceili(n*0.95)-1],
			" p99=",costs[ceili(n*0.99)-1]," max=",costs[-1])
	var release := InputEventKey.new()
	release.keycode = key
	Input.parse_input_event(release)
	await get_tree().physics_frame
