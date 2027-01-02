extends "res://scripts/test_scene.gd"

const Rays := preload("res://scripts/propagation.gd")
const MATERIALS := ["木板", "厚墙", "薄帘"]
const BANDS := [Vector3(0.85,0.35,0.10), Vector3(0.25,0.07,0.01), Vector3(0.96,0.80,0.55)]
const COLORS := [Color("c6773c"), Color("455264"), Color("65a99c")]
var material := 0
var closed := false
var radio_probe := Rays.new()
var hits := 0
var loop := 0
var motor := 0
var travel := 1.0
var car_probe := Rays.new()
var car_hits := 0
const SPEED := 27.78
const START := 42.0
var wet := true
var zones := []
var portals := []
var panel_portals := []
var bend := 0.0
var last_rays := -1.0
@onready var player: CharacterBody3D = $Player
@onready var camera: Camera3D = $Player/Camera

func _begin() -> void:
	setup.add_walk(AudioManager)
	$Station.build_road($Car)
	if "--scene-test" in OS.get_cmdline_user_args():
		# Enable timing while keeping the full voice count.
		if not AudioManager.enable_adaptive_hrtf(128,128,60):
			push_error("Unable to start render timing")
	else:
		AudioManager.enable_hrtf(true)
	for i in 3:
		portals.append({"a":i,"b":i+1,"center":Vector3(0,1.25,3-6*i),
			"extent":Vector3(1.15,1.25,0),"open":1.0})
	panel_portals = portals.duplicate(true)
	# Bake the booth's image reflections once. Align the other returns to the FFT partition.
	var rate := int(AudioServer.get_mix_rate())
	var ir := AudioManager.bake_room(Vector3(6.2,3.3,6), Vector3(3.1,1.38,3.1), Vector3(3.1,1.55,4.0),
		PackedFloat32Array([0.54,0.6,0.43,0.38,0.5,0.48]), 4, rate)
	if ir.is_empty() or not AudioManager.set_bus_latency_compensation("Master",256):
		push_error("Room bake or compensation failed")
	for row in [["Hall",0.0,6.0,16.0,2.1],["Gallery",-6.0,1.55,6.0,0.85],["Booth",-12.0,3.1,4.0,0.36]]:
		var bus: String = row[0]
		if not AudioManager.create_bus(bus,"Master"):
			push_error("Cannot create " + bus)
		var ready_room := AudioManager.add_convolution_reverb(bus,ir,2,rate)>=0 if bus=="Booth" else AudioManager.add_room_reverb(bus,row[3],row[4],0.48,0.45,0.6)
		if not ready_room:
			push_error("Room return rejected: " + bus)
		zones.append({"bus":bus,"center":Vector3(0,1.55,row[1]),"extent":Vector3(row[2],2,2.8),
			"blend":1.0,"send":0.5,"priority":0})
	if not AudioManager.set_environments(zones):
		push_error("Environment plan rejected")
	AudioManager.add_limiter_effect("Master",0.92)
	hud.configure("WASD 行走    点击画面转动视角 · Tab 释放鼠标    转身到庭院，按 V 听汽车驶过。", {
		KEY_R:"电台", KEY_E:"开关门", KEY_M:"门材质", KEY_SPACE:"开枪", KEY_B:"环境声", KEY_V:"汽车"})
	_set_material(0)

func _set_material(index: int) -> void:
	material = index
	$Station.door.set_meta("transmission", BANDS[index])
	$Station.face.material_override.albedo_color = COLORS[index]

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	super()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode in [KEY_TAB, KEY_C, KEY_ESCAPE]:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotate_y(-event.relative.x * 0.0025)
		camera.rotation.x = clampf(camera.rotation.x-event.relative.y*0.0025,-1.25,1.25)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not (is_instance_valid(hud.credits) and hud.credits.visible):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if not is_node_ready() or hud.switching:
		return
	var dir := Vector3.ZERO
	if not (space.exploring and space.silent) and not (is_instance_valid(hud.credits) and hud.credits.visible):
		dir = space.movement_input()
	player.velocity = player.basis * dir * 4.5
	player.move_and_slide()
	$Player/Camera/Listener.velocity = player.get_real_velocity()
	var door: StaticBody3D = $Station.door
	if closed and absf(player.position.z+3.0) < 0.52 and absf(player.position.x)<1.55:
		closed = false
	var moving := not is_equal_approx(door.position.x,0.0 if closed else 2.55)
	door.position.x = move_toward(door.position.x,0.0 if closed else 2.55,4.2*delta)
	var z := camera.global_position.z
	var room := 0 if z>3 else (1 if z>-3 else (2 if z>-9 else 3))
	last_rays -= delta
	if moving or last_rays<=0:
		last_rays = 0.035 if player.velocity.length_squared()>0 else 0.08
		var aperture := clampf(door.position.x / 2.3,0.0,1.0)
		portals[1].open = aperture
		portals[1].center.x = -1.15*(1.0-aperture)
		portals[1].extent.x = maxf(0.001,1.15*aperture)
		panel_portals[1].open = 1.0-aperture
		panel_portals[1].center.x = 1.15*aperture
		panel_portals[1].extent.x = maxf(0.001,1.15*(1.0-aperture))
		var path := AudioManager.portal_path(portals,room,camera.global_position,3,$Source.global_position)
		bend = path.get("excess_seconds",0.0)
		var bands: Vector3 = path.get("bands",Vector3.ZERO) if bend > 0.000001 else Vector3.ZERO
		hits = radio_probe.update(AudioManager,get_world_3d().direct_space_state,$Feed.get_emitter_id(),
			0,camera.global_position,$Source.global_position,2,0.22,bands)
		# Keep material transmission at the true source when the opening closes.
		var apparent: Vector3 = path.get("apparent",$Source.global_position)
		$Feed.global_position = $Source.global_position.lerp(apparent,clampf(hits/5.0,0,1)*bands.y**0.25)
	if motor:
		$Car.position.x += travel*SPEED*delta
		if absf($Car.position.x) >= START:
			_stop_car()
		else:
			_car_occlusion(room)

func _car_occlusion(room: int) -> void:
	var bands := Vector3.ZERO
	if room == 1 or (room >= 2 and portals[1].open > 0):
		# At the jamb the path approaches unity even while the thick wall still
		# blocks all five rays. Keep the moving emitter at its true Doppler position.
		var path := AudioManager.portal_path(portals,room,camera.global_position,0,$Car.global_position)
		bands = path.get("bands",Vector3.ZERO)
	if room >= 2 and panel_portals[1].open > 0:
		# The covered part still transmits via the outer doorway. Each path
		# includes its area fraction in power, so combine the two in power.
		var panel := AudioManager.portal_path(panel_portals,room,camera.global_position,0,$Car.global_position)
		var through: Vector3 = panel.get("bands",Vector3.ZERO) * BANDS[material]
		var power := bands*bands + through*through
		bands = Vector3(sqrt(power.x),sqrt(power.y),sqrt(power.z))
	car_hits = car_probe.update(AudioManager,get_world_3d().direct_space_state,$Car.get_emitter_id(),
		0,camera.global_position,$Car.global_position,2,0.22,bands)

func _stop_car() -> void:
	if motor:
		AudioManager.stop(motor)
		AudioManager.probe_motion(0)
	motor = 0
	car_hits = 0
	$Car.velocity = Vector3.ZERO
	$Car.hide()

func _drive() -> void:
	travel = -travel
	$Car.position.x = -START*travel
	$Car.rotation.y = PI if travel<0 else 0
	$Car.velocity = Vector3.RIGHT*SPEED*travel
	motor = $Car.play_event("Walk.engine")
	if motor:
		$Car.show()
		AudioManager.probe_motion(motor)
	else:
		_stop_car()

func _handle(key: Key) -> void:
	match key:
		KEY_V:
			if not motor:
				_drive()
		KEY_E: closed = not closed
		KEY_M: _set_material((material+1)%MATERIALS.size())
		KEY_SPACE: AudioManager.play_event_at("Walk.shoot_01",camera.global_position-camera.global_basis.z*0.45)
		KEY_R:
			if loop == 0:
				loop = $Feed.play_event("SFX.Garden")
			else:
				AudioManager.stop(loop)
				loop = 0
		KEY_B:
			if AudioManager.set_environments([] if wet else zones):
				wet = not wet
		KEY_L:
			loop = 0
			_stop_car()

func _summary(_stats: Dictionary) -> String:
	var z := player.position.z
	var area := "庭院" if z>3 else ("大厅" if z>-3 else ("走廊" if z>-9 else "电台室"))
	if motor:
		var motion := AudioManager.motion_sample()
		var pitch: float = motion.get("pitch",1.0)
		return "%s      汽车 100 km/h      %s      多普勒 ×%.3f      遮挡 %d/5      中频透射 %d%%" % [
			area,"接近" if ($Car.position.x-player.position.x)*travel<0 else "远离",pitch,car_hits,roundi(car_probe.gain.y*100)]
	return "%s      电台 %s   ·   %.1f m      %s门 %s      遮挡 %d/5      环境反射 %s" % [
		area,"开" if loop else "关",camera.global_position.distance_to($Source.global_position),
		MATERIALS[material],"关" if closed else "开",hits,"开" if wet else "关"]
