extends "res://spaces/sound_space.gd"

var direction := Vector3.LEFT
var jet: Node3D
var engine: Node3D
var lights: Array[Node3D] = []
var throttle := 0.0
var drums := true
var last_ring := -1
var last_section := 0
var zone := 0

func _build() -> void:
	pilot.rotation.y = -PI/2
	jet = world.root(pilot,Vector3.UP*0.88)
	world.ball(jet,Vector3.ZERO,Vector3(0.52,0.52,1.97),SNOW)
	world.ball(jet,Vector3(0,0.21,0.16),Vector3(0.4,0.34,0.91),"+71cbea")
	world.box(jet,Vector3(0,0.20,-0.81),Vector3(0.07,0.53,0.4),RED).rotation.x = -0.36
	for side in [-1,1]:
		world.box(jet,Vector3(side*0.65,0,-0.13),Vector3(1.17,0.1,0.48),SNOW).rotation.y = side*0.39
		world.box(jet,Vector3(side*0.32,0,-0.78),Vector3(0.56,0.07,0.25),RED).rotation.y = side*0.22
		world.ball(jet,Vector3(side*1.14,0,-0.34),Vector3.ONE*0.16,"+"+MINT)
	engine = world.ball(jet,Vector3(0,0,-1.09),Vector3(0.21,0.21,0.75),"+ff9c42")
	pilot.position = Vector3(-4,0,0)
	for side in [-1,1]:
		var p := Vector3(side*6.6,0,-3.5)
		world.tag(world,p,"A   巡航" if side<0 else "B   追光",MINT if side<0 else SUN)
		for i in 21:
			world.box(world.scenery,Vector3(side*1.75,-0.24,(i-10)*0.64),Vector3(0.04,0.03,0.32),
				"+67c6cb" if side<0 else "+feaa61")
	for i in 51:
		var a := i*TAU/51
		var p := Vector3(cos(a)*11.6,0,sin(a)*7.5)
		var h := world.rng.randf_range(0.36,1.67)
		world.disc(world.scenery,p,1.19,h*1.9,"28375a")
		var light := world.disc(world,p+Vector3.UP*h,0.56,0.09,"+9fafff" if i%2 else "+38dee6")
		lights.append(light)

func _start() -> void:
	if not host.parent: host._handle(KEY_G)

func _move(input: Vector3, delta: float) -> void:
	throttle = move_toward(throttle, (1.0 if sprint else 0.51) if input != Vector3.ZERO else 0.0,delta*2.8)
	var prior := pilot.rotation.y
	if input != Vector3.ZERO:
		direction = input
		pilot.rotation.y = lerp_angle(prior,atan2(input.x,input.z),minf(1.0,delta*10))
	jet.rotation.z = lerp(jet.rotation.z,clampf((pilot.rotation.y-prior)*3.5,-0.7,0.7),minf(1.0,delta*9))
	jet.position.y = 0.84+0.08*sin(elapsed*3.6)
	engine.scale.z = 0.45+1.45*throttle
	engine.position.z = -0.93-engine.scale.z*0.38
	pilot.position = _bounds(pilot.position+direction*throttle*8.15*delta)

func _update(_delta: float) -> void:
	var pulse := 1.0-fposmod(maxf(0,host.display.beat),1.0)
	for light in lights: light.scale.y = 0.08+pulse*pulse*0.45
	host.display.faders[1].value = roundf(18+82*throttle) if drums else 0
	if host.chime_start != last_ring:
		last_ring = host.chime_start
		if last_ring>=0: ping(pilot.position+Vector3.UP*0.48,SUN)
	if host.display.section != last_section:
		last_section = host.display.section
		notify("已在小节线上切换到 "+host.display.LABELS[last_section])
	# Leave a neutral strip between the two regions to avoid oscillating on the boundary.
	if absf(pilot.position.x)>1.75: zone = 1 if pilot.position.x>0 else 0
	if host.segment_start>=0 and zone!=last_section and host.next_segment.is_empty():
		host._handle(KEY_Q)

func _readout(_stats: Dictionary) -> void:
	if not host.message.is_empty():
		show_state("夜航",host.message)
		return
	var beat := int(maxf(0,host.display.beat))
	var line := "鼓组 %d%%" % int(host.display.faders[1].value)
	if not host.next_segment.is_empty(): line += "    ·    等待小节线"
	if not host.hit.is_empty(): line += "    ·    等待拍点"
	elif host.display.chime: line += "    ·    铃音"
	show_state("%s     %d 小节  %d 拍" % [host.display.LABELS[last_section],1+beat/4,1+beat%4],line)

func _action(key: Key) -> void:
	match key:
		KEY_SPACE: host._handle(KEY_J)
		KEY_E: drums = not drums
