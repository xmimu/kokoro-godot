extends "res://spaces/sound_space.gd"

var buoys: Array[Node3D] = []
var wake: Node3D
var cooldown := 0.0
var submerged := false

func _build() -> void:
	for i in 11:
		world.box(world.scenery,Vector3(0,-0.15,2.35+i*0.5),Vector3(4,0.3,0.48),"bf7444" if i%2 else "cb9053")
	for side in [-1,1]:
		for z in [2.52,4.89,7.25]:
			var p := Vector3(1.86*side,0,z)
			world.disc(world.scenery,p,0.34,1.52,IRON)
			world.disc(world.scenery,p+Vector3.UP*0.69,0.38,0.17,SUN)
		for j in 17:
			var a := 0.42 + j*0.145
			var edge := Vector3(side*11*sin(a),0,8*cos(a))
			world.rock(edge,world.rng.randf_range(0.7,2.3))
			if j%4 == 1: world.palm(edge,2.5)
	for p in [Vector3(-6,0,1.1),Vector3(0,0,-4.8),Vector3(6,0,-0.5)]:
		var buoy := world.root(world,p)
		buoys.append(buoy)
		world.ring(buoy,Vector3.ZERO,1.17,"c2f0d7")
		world.disc(buoy,Vector3.ZERO,0.88,0.55,RED)
		world.disc(buoy,Vector3.UP*0.22,0.69,0.25,SNOW)
		world.disc(buoy,Vector3.UP*0.52,0.43,0.45,RED)
		world.ball(buoy,Vector3.UP*0.87,Vector3.ONE*0.33,"+"+SUN)
	wake = world.ring(pilot,Vector3.UP*0.72,1.53,"cefffc")

func _start() -> void:
	if not host.voice: host._handle(KEY_R)

func _update(delta: float) -> void:
	cooldown -= delta
	var wet := absf(pilot.position.x)>2 or pilot.position.z<2.1
	if submerged != wet:
		submerged = wet
		notify("水下  ·  音效低通降至 650 Hz" if wet else "岸上  ·  音效低通恢复至 7 kHz")
	if wet != host.underwater: host._handle(KEY_U)
	pilot.position.y = -0.95+0.05*sin(elapsed*4) if wet else 0
	wake.visible = wet
	wake.scale = Vector3.ONE*(1.5+0.17*sin(elapsed*5))
	for b in buoys: b.position.y = -0.12 + 0.08*sin(elapsed*3+b.position.x)

func _readout(_stats: Dictionary) -> void:
	show_state("水下    ·    低通 650 Hz" if host.underwater else "岸上    ·    低通 7 kHz",
		"SFX → Music     "+host.MODES[host.mode])

func _action(key: Key) -> void:
	if key == KEY_E: host._handle(KEY_D)
	if key == KEY_SPACE and cooldown<=0:
		cooldown = 0.22
		host._handle(KEY_SPACE)
		ping(Vector3(pilot.position.x,0.15,pilot.position.z))
