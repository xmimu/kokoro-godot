extends "res://spaces/sound_space.gd"

var buddy: Node3D
var companion := true
var steps := 0.0
var buddy_phase := 0.0
var next_b := 0.0
var last_a := "A   等待脚步"
var last_b := "B   等待脚步"

func _build() -> void:
	# Two piers and a narrow steel bridge, with real gaps between decks.
	for side in [-1,1]:
		var center: float = 6.7*side
		for i in 16:
			var z := (i-7.5)*0.69
			world.box(world.scenery,Vector3(center,-0.12,z),Vector3(5.8,0.24,0.67),["b56b3d","d58a4e","c77a44"][i%3])
			for x in [-2.5,2.5]:
				world.disc(world.scenery,Vector3(center+x,0,z),0.085,0.027,IRON)
		for z in [-5.4,5.4]:
			for x in [-2.7,2.7]:
				var p := Vector3(center+x,0,z)
				world.disc(world.scenery,p,0.42,1.6,"74463e")
				world.disc(world.scenery,p+Vector3.UP*0.65,0.45,0.16,SNOW)
		world.crate(Vector3(center+side*1.6,0,-3.7))
		world.crate(Vector3(center+side*1.6,0,3.6))
		world.crate(Vector3(center+side*0.45,0,3.65))
		for i in 3:
			world.rock(Vector3(center+side*(3.9+i),0,-4+i),1.5)
	for i in 10:
		var x := (i-4.5)*0.76
		world.box(world.scenery,Vector3(x,-0.12,0),Vector3(0.736,0.24,3.5),"8298a8" if i%2 else "73899d")
		for side in [-1,1]:
			world.box(world.scenery,Vector3(x,0.03,side*1.55),Vector3(0.71,0.07,0.16),SUN if i%2 else IRON)
			world.box(world.scenery,Vector3(x,-0.16,side*1.76),Vector3(0.76,0.29,0.12),IRON)
			world.disc(world.scenery,Vector3(x,0,side*1.25),0.12,0.04,IRON)
	buddy = world.robot(world,MINT)
	buddy.position = Vector3(6,0,-1)
	pilot.position = Vector3(-6,0,0)
	world.tag(pilot,Vector3.UP*2.6,"A",SUN)
	world.tag(buddy,Vector3.UP*2.6,"B",MINT)
	host.footfall.connect(_footfall)

func _bounds(point: Vector3) -> Vector3:
	point.x = clampf(point.x,-9.18,9.18)
	if absf(point.x) < 4.12:
		if absf(pilot.position.z) > 1.36:
			point.x = signf(pilot.position.x)*4.12
		point.z = clampf(point.z,-1.36,1.36) if absf(point.x) < 4.12 else clampf(point.z,-5,5)
	else:
		point.z = clampf(point.z,-5,5)
	return point

func _mode_changed(play: bool) -> void:
	host.get_node("Background").visible = not play
	host.walking = false
	host._cancel_pending(true)
	if not play:
		host._update_controls()
		listener.position = Vector3(0,0,1.8)
		host.get_node("Actors/ActorA").position = Vector3(-3,0,0)
		host.get_node("Actors/ActorB").position = Vector3(3,0,0)
	else:
		if not host.actors.has_actor_a(): host.actors.create_actor_a()

func _footfall(is_a: bool, id: int, surface: String) -> void:
	var material := "木板" if surface=="Wood" else "金属"
	if is_a:
		last_a = "A    #%d  %s" % [id,material]
		if exploring: ping(pilot.position+Vector3.UP*0.18,SUN)
	else:
		last_b = "B    #%d  %s" % [id,material]
		if exploring: ping(buddy.position+Vector3.UP*0.18)

func _step(is_a: bool, surface := "") -> void:
	var frame := int(AudioManager.stats().sample_position)+roundi(host.rate*0.04)
	host._queue(is_a,frame,surface)

func _update(delta: float) -> void:
	var ground := "Metal" if absf(pilot.position.x)<3.8 else "Wood"
	if host.actors.actor_a_surface != ground:
		host.actors.toggle_actor_a_surface()
		steps = 1.03
	host.get_node("Actors/ActorA").position = pilot.position
	steps += movement.length()
	if movement.length_squared()>0 and steps>=1.03:
		var speed := 1.0 if sprint else 0.55
		if speed != host.actors.actor_a_speed and AudioManager.set_object_parameter(host.actors.actor_a,"Speed",speed):
			host.actors.actor_a_speed = speed
		_step(true)
		steps = 0
	if companion:
		buddy_phase += delta*1.05
		buddy.position.z = sin(buddy_phase)*1.85
		buddy.rotation.y = 0 if cos(buddy_phase)>0 else PI
		world.stride(buddy,buddy_phase*5.2,absf(cos(buddy_phase)))
		host.get_node("Actors/ActorB").position = buddy.position
		if elapsed >= next_b:
			_step(false)
			next_b = elapsed+0.60

func _readout(_stats: Dictionary) -> void:
	var ground := "木板" if host.actors.actor_a_surface=="Wood" else "金属"
	show_state("A  %s   ·   Speed %.2f" % [ground,host.actors.actor_a_speed],
		last_a+"     "+(last_b if companion else "B  停步"))

func _action(key: Key) -> void:
	if key == KEY_B:
		companion = not companion
	elif key == KEY_SPACE:
		var other: String = host.actors.other_surface()
		_step(true,other)
		steps = 0
		notify("只让 A 这一步踩在%s上，之后仍跟随地面" % ("木板" if other=="Wood" else "金属"))
