extends Node
## Exercise 3D input through the real viewport and Input singleton, without moving nodes by hand.

const Hud := preload("res://scripts/demo_hud.gd")
var ok := true
var scene
var space

func _ready() -> void:
	await get_tree().process_frame
	for i in Hud.SCENES.size():
		_press(KEY_F1+i)
		await get_tree().scene_changed
		scene = get_tree().current_scene
		space = scene.space
		await _wait(0.38)
		_check(space.exploring and space.info.visible and not scene.hud.visible,"3D is the default")
		_check(AudioManager.stats().total_plays > 0,"scene sources started")
		match i:
			0: await _surf()
			1: await _orbit()
			2: await _bridge()
			3: await _water()
			4: await _station()
			5: await _fires()
			6: await _light()
			7: await _layers()
			8: await _music()
		print("[SPACES] F",i+1," ",space.info.state.text," / ",space.info.detail.text)
		_press(KEY_F10)
		await _wait(0.08)
		_check(scene.hud.visible and not space.visible,"panel opened")
		_press(KEY_F10)
		await _wait(0.09)
		_check(space.visible and space.info.visible,"3D restored")
		_press(KEY_L)
		await _wait(0.24)
		_check(AudioManager.stats().active_voices == 0,"stop all")
		var before := int(AudioManager.stats().total_plays)
		_press(KEY_L)
		if i==2: _press(KEY_SPACE)
		await _wait(0.34)
		_check(AudioManager.stats().total_plays>before,"restart")
	_press(KEY_ESCAPE)
	await get_tree().scene_changed
	await _wait(0.21)
	_check(AudioManager.stats().is_empty(),"released runtime")
	print("[SPACES] RESULT: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

func _check(result: bool, what: String) -> void:
	if not result:
		print("[SPACES] FAIL: ", get_tree().current_scene.scene_file_path, " ", what)
		ok = false

func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	get_viewport().push_input(event,true)

func _hold(key: Key, value: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = value
	Input.parse_input_event(event)

func _walk(key: Key, duration: float) -> void:
	_hold(key,true)
	await _wait(duration)
	_hold(key,false)
	await get_tree().process_frame
	await get_tree().process_frame

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _surf() -> void:
	var start: float = scene.energy
	await _walk(KEY_DOWN,0.55)
	_press(KEY_SPACE)
	await _wait(0.18)
	var stats := AudioManager.stats()
	_check(scene.energy>start+0.19 and stats.stream_sessions==1 and stats.total_plays>=2 and space.clip>0,"stream and shot")
	_press(KEY_M)
	_check(scene.muted,"mute surf")
	_press(KEY_C)
	_press(KEY_F2)
	_check(space.exploring and scene.hud.credits.is_visible_in_tree(),"credits over 3D")
	_press(KEY_ESCAPE)
	_check(space.exploring and not scene.hud.credits.visible,"return from credits")

func _orbit() -> void:
	_press(KEY_P)
	var source: Vector3 = space.drone.position
	await _walk(KEY_A,0.4)
	_check(space.listener.position.x < -0.85 and scene.get_node("Source").position==source,"independent source and listener")
	_check(scene.model!="普通声像","binaural on entry")
	_press(KEY_B)
	_check(scene.model=="普通声像","stereo comparison")
	_press(KEY_SPACE)

func _bridge() -> void:
	_check(scene.actors.actor_a_surface=="Wood" and scene.right.last_id>0,"two wooden piers")
	_press(KEY_B)
	await _walk(KEY_D,1.1)
	await _wait(0.17)
	_check(scene.actors.actor_a_surface=="Metal" and scene.left.last_step=="Metal","steel bridge")
	var step: int = scene.left.last_id
	_press(KEY_SPACE)
	await _wait(0.21)
	_check(scene.left.last_id>step and scene.left.last_step=="Wood" and scene.actors.actor_a_surface=="Metal","one-step override")
	await _walk(KEY_D,0.42)
	await _wait(0.17)
	_check(scene.left.last_step=="Metal","object selector retained")
	_hold(KEY_SHIFT,true)
	await _walk(KEY_D,0.92)
	_hold(KEY_SHIFT,false)
	await _wait(0.16)
	_check(scene.left.last_step=="Wood" and scene.actors.actor_a_speed==1.0 and scene.right.last_step=="Wood","running on wood")

func _water() -> void:
	await _walk(KEY_UP,0.65)
	_check(scene.underwater and space.pilot.position.y < -0.7,"swimming changes Depth")
	_press(KEY_E)
	_press(KEY_SPACE)
	await _walk(KEY_DOWN,0.7)
	_check(not scene.underwater and scene.mode==2 and AudioManager.stats().total_plays>=2,"surface and compressor")

func _station() -> void:
	_press(KEY_R) # Isolate the engine on SFX at the hall spawn.
	_press(KEY_V)
	var approach := 0.0
	var direct := 0.0
	var recede := 0.0
	var timeout := get_tree().create_timer(3.5)
	while scene.motor and timeout.time_left > 0:
		await get_tree().physics_frame
		var motion := AudioManager.motion_sample()
		if motion.get("voice",0) != scene.motor or not scene.motor:
			continue
		var rms: float = AudioManager.bus_meter("SFX").rms
		if scene.car_hits == 0:
			direct = maxf(direct,rms)
		# The jamb is at ~18 m acoustic distance. Sample beyond it on both
		# sides, where all five rays hit the wall but the door still carries sound.
		elif scene.car_hits == 5 and motion.distance >= 20 and motion.distance <= 26:
			if motion.pitch > 1:
				approach = maxf(approach,rms)
			else:
				recede = maxf(recede,rms)
	print("[SPACES] hall engine rms=",approach," / ",direct," / ",recede)
	_check(not scene.motor and direct > 0 and minf(approach,recede) > direct*0.3,
		"doorway diffraction on both sides of the hall drive-by")
	_press(KEY_R)
	_press(KEY_E)
	await _walk(KEY_W,0.85)
	_check(scene.closed and scene.hits==5,"door blocks the radio")
	_press(KEY_E)
	await _wait(0.65)
	var plays: int = AudioManager.stats().total_plays
	await _walk(KEY_W,0.8)
	_check(scene.player.position.z < -3 and scene.loop>0,"walk into gallery")
	_check(AudioManager.stats().total_plays == plays,"silent footsteps in the station")
	_press(KEY_R)
	_press(KEY_E)
	_press(KEY_M)
	_press(KEY_M)
	await _wait(0.75)
	_check(scene.closed and scene.portals[1].panel_offset == Vector3.ZERO and scene.material == 2,"closed curtain")
	await _curtain_pass()

func _curtain_pass() -> void:
	_press(KEY_V)
	var first := -1.0
	var previous := -1.0
	var peak := 0.0
	var largest_step := 0.0
	var full_cover := true
	var pass_timer := get_tree().create_timer(3.5)
	while scene.motor and pass_timer.time_left > 0:
		await get_tree().physics_frame
		if not scene.motor or (scene.car_hits == 0 and first < 0):
			continue
		full_cover = full_cover and scene.car_hits == 5
		var mid: float = scene.car_probe.gain.y
		if first < 0:
			first = mid
		else:
			largest_step = maxf(largest_step,absf(mid-previous))
		previous = mid
		peak = maxf(peak,mid)
	print("[SPACES] gallery curtain peak=",peak," largest_step=",largest_step)
	_check(not scene.motor and full_cover and is_equal_approx(peak,scene.BANDS[2].y),
		"all rays remain blocked and the curtain sets the peak")
	_check(maxf(first,previous) < peak*0.5 and largest_step < 0.15,
		"continuous rise and fall through the closed curtain")

func _fires() -> void:
	var stats := AudioManager.stats()
	_check(stats.virtual_voices==1 and stats.real_voices==3 and _tags("虚拟")==1,"one virtual campfire")
	_press(KEY_SPACE)
	await _wait(0.45)
	_check(scene.cluster.size()==2 and _tags("实声")==2 and AudioManager.stats().virtual_voices==0,"realize remaining fire")
	_press(KEY_SPACE)
	_press(KEY_V)
	await _wait(0.40)
	_check(scene.forced and scene.cluster.size()==3 and AudioManager.stats().virtual_voices==2,"virtual surf plus group")

func _tags(value: String) -> int:
	var count := 0
	for tag in space.tags:
		if tag.text==value: count += 1
	return count

func _light() -> void:
	_press(KEY_SPACE)
	var angle: float = space.angle
	await _walk(KEY_D,0.62)
	_check(space.angle==angle and scene.air and scene.cone and space.listener.position.x>1,"stationary beam")
	_press(KEY_E)
	_press(KEY_T)
	await _wait(0.14)
	_check(not scene.air and not scene.cone and not space.sweep.visible,"omnidirectional")

func _layers() -> void:
	_check(not scene.combat,"outside patrol")
	await _walk(KEY_W,1.0)
	var layer: int = scene.combat
	_press(KEY_P)
	var point: Vector3 = space.pilot.position
	await _walk(KEY_S,0.19)
	_check(layer>0 and scene.pause_mix>0 and point==space.pilot.position,"pause overlays combat")
	_press(KEY_P)
	_check(scene.combat==layer and not scene.pause_mix,"restore layer")
	await _walk(KEY_S,1.15)
	_check(not scene.combat,"leave patrol")

func _music() -> void:
	var start: int = scene.segment_start
	_press(KEY_SPACE)
	_hold(KEY_D,true)
	_hold(KEY_SHIFT,true)
	await _wait(1.07)
	_check(scene.display.faders[1].value>95 and space.zone==1,"boost drums and request B")
	_hold(KEY_SHIFT,false)
	_hold(KEY_D,false)
	for i in 150:
		if scene.display.section==1: break
		await get_tree().process_frame
	_check(scene.chime_start>start and (scene.chime_start-start)%(scene.rate/2)==0,"beat stinger")
	_check(scene.display.section==1 and (scene.segment_start-start)%(2*scene.rate)==0,"bar transition")
	_press(KEY_E)
	# The stinger runs for two seconds alongside both stems, including across the bar.
	var after_chime: int = scene.chime_start + scene.rate*2
	for i in 180:
		if AudioManager.stats().sample_position > after_chime+scene.rate/10: break
		await get_tree().process_frame
	print("[SPACES] chime=",scene.chime_start," section=",scene.segment_start," stems=",AudioManager.stats().real_voices)
	_check(scene.display.faders[1].value==0 and AudioManager.stats().real_voices==2,"silent drum track stays in sync")
