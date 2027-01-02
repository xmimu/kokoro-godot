extends "res://spaces/sound_space.gd"

var drone: Node3D
var halo: Node3D
var angle := -1.0
var frozen := false
var source: Node3D

func _build() -> void:
	for x in [-7.2,7.2]:
		world.pine(Vector3(x,0,-2.6),2.7)
		world.bush(Vector3(x-0.6,0,-2))
		world.pine(Vector3(x,0,2.2),1.7)
		for z in [-2.6,2.2]:
			world.obstacles.append(Vector3(x,0.83,z))
	drone = world.drone(MINT)
	halo = world.ring(world,Vector3.ZERO,1.6,MINT)
	source = host.get_node("Source")
	pilot.position = Vector3.ZERO
	pilot.rotation.y = PI
	for side in [-1,1]:
		world.box(pilot,Vector3(side*0.19,0.06,1.8),Vector3(0.12,0.08,0.63),"+"+SUN).rotation.y = -side*0.77
	world.tag(drone,Vector3.UP*0.93,"SFX.Orbit",MINT)
	for i in 36:
		var a := i*TAU/36
		world.disc(world.scenery,Vector3(sin(a)*5.5,0.025,cos(a)*3.65),0.095,0.026,"+8dc6bd")

func _mode_changed(play: bool) -> void:
	host.get_node("Stage").visible = not play
	host.get_node("Source").visible = not play
	for node in host.get_children():
		if node is Label3D or (node is MeshInstance3D and node in host.rings):
			node.visible = not play
	if not play:
		host.get_node("Stage/Camera3D").current = true
		listener.position = Vector3.ZERO
		host._set_track(host.track)

func _start() -> void:
	if elapsed == 0 and host.model == "普通声像": host._handle(KEY_B)
	if not host.orbit_voice: host._handle(KEY_R)

func _move(input: Vector3, delta: float) -> void:
	super(input,delta)
	# The listener looks toward -Z even when strafing.
	pilot.rotation.y = PI

func _update(delta: float) -> void:
	if not frozen: angle += delta*0.7
	drone.position = Vector3(sin(angle)*5.5,2.0+sin(angle*2)*1.15,cos(angle)*3.65)
	drone.rotation.y = angle+PI/2
	drone.get_child(0).rotation.y += delta*13.0
	source.position = drone.position
	halo.position = Vector3(drone.position.x,0.09,drone.position.z)

func _readout(_stats: Dictionary) -> void:
	var offset := drone.position-listener.position
	show_state("%s    ·    %.1f 米" % [host.model,offset.length()],
		"方位  %+.0f°     仰角  %+.0f°" % [rad_to_deg(atan2(offset.x,-offset.z)),rad_to_deg(asin(offset.normalized().y))])

func _action(key: Key) -> void:
	match key:
		KEY_B: host._handle(KEY_B if host.model == "普通声像" else KEY_H)
		KEY_P: frozen = not frozen
		KEY_SPACE:
			host._handle(KEY_F)
			ping(halo.position)
