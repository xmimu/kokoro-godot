extends "res://scripts/test_scene.gd"

const TRACKS := ["水平环绕", "纵向环绕", "随机球面"]
const RADIUS := 3.2
var track := 0
var direction := Vector3.RIGHT
var axis := Vector3.DOWN
var remaining := 0.0
var rings: Array[MeshInstance3D] = []
var rng := RandomNumberGenerator.new()
var moving := true
var orbit_voice := 0
var model := "普通声像"

func _begin() -> void:
	setup.add_orbit(AudioManager)
	# A fixed ear at the origin, with a separate overview camera.
	var camera: Camera3D = $Stage/Camera3D
	camera.get_node("Listener").reparent(self, false)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 15.8
	camera.position = Vector3(6,5,10)
	camera.look_at(Vector3(0,-0.29,0))
	$Stage/Ground.hide()
	$Stage/Props.hide()
	for normal in [Vector3.UP,Vector3.RIGHT,Vector3.BACK]:
		var ring := MeshInstance3D.new()
		var mesh := TorusMesh.new()
		mesh.inner_radius = RADIUS - 0.034
		mesh.outer_radius = RADIUS + 0.034
		ring.mesh = mesh
		ring.material_override = StandardMaterial3D.new()
		ring.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		add_child(ring)
		ring.quaternion = Quaternion(Vector3.UP, normal)
		rings.append(ring)
	for pair in [[Vector3.UP,"上"],[Vector3.DOWN,"下"],[Vector3.FORWARD,"前"],[Vector3.BACK,"后"],[Vector3.LEFT,"左"],[Vector3.RIGHT,"右"],[Vector3.ZERO,"听者"]]:
		var label := Label3D.new()
		label.text = pair[1]
		label.position = pair[0] * 3.77
		label.no_depth_test = true
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 46
		label.pixel_size = 0.011
		label.modulate = Color("ffcf80") if pair[0]==Vector3.ZERO else Color("b9d3ed")
		add_child(label)
	_set_track(0)
	hud.configure("按 B 开启双耳，R 听流水，T 切换水平、纵向和随机球面。听者面向「前」。", {
		KEY_F: "单次播放", KEY_R: "连续试听", KEY_P: "暂停移动", KEY_T: "切换轨迹", KEY_B: "实测 HRTF", KEY_H: "双耳开关",
	})

func _set_track(index: int) -> void:
	track = index
	direction = Vector3.FORWARD
	axis = Vector3.DOWN if track == 0 else Vector3.RIGHT
	remaining = 0.0
	for i in rings.size():
		rings[i].material_override.albedo_color = Color("41cfc3") if i == track or track == 2 else Color("405571")
	$Source.position = direction * RADIUS

func _tick(delta: float) -> void:
	if moving and not space.exploring:
		if track == 2 and remaining <= 0:
			# Pick a random tangent. Rotate on the sphere without crossing the listener.
			axis = direction.cross(Vector3.UP if absf(direction.y)<0.95 else Vector3.RIGHT).normalized()
			axis = axis.rotated(direction,rng.randf_range(0,TAU))
			remaining = rng.randf_range(1.1,2.8)
		direction = direction.rotated(axis,delta).normalized()
		remaining -= delta
		$Source.position = direction * RADIUS

func _handle(key: Key) -> void:
	match key:
		KEY_F:
			$Source.play_event("SFX.Spatial")
		KEY_R:
			if orbit_voice:
				AudioManager.stop(orbit_voice)
				orbit_voice = 0
			else:
				orbit_voice = $Source.play_event("SFX.Orbit")
		KEY_T:
			_set_track((track+1)%TRACKS.size())
		KEY_P:
			moving = not moving
		KEY_B:
			if AudioManager.enable_hrtf(true):
				model = "Viking v2 T" if int(AudioServer.get_mix_rate()) in [44100, 48000] else "参数模型"
			else:
				push_warning("Could not load HRTF. Keeping current mode.")
		KEY_H:
			var enable := model == "普通声像"
			if AudioManager.set_binaural(enable, 32768):
				model = "参数模型" if enable else "普通声像"
		KEY_L:
			orbit_voice = 0

func _summary(_stats: Dictionary) -> String:
	return "%s      %s  %s      方位 %+.0f°     仰角 %+.0f°      连续试听 %s" % [
		model,TRACKS[track],"" if moving else "暂停",rad_to_deg(atan2(direction.x,-direction.z)),
		rad_to_deg(asin(clampf(direction.y,-1,1))),"开" if orbit_voice else "关"]
