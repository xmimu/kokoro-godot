extends "res://spaces/sound_space.gd"

var drone: Node3D
var radius: Node3D
var cooldown := 0.0

func _build() -> void:
	world.crate(Vector3(-5.4,0,2.7))
	world.crate(Vector3(4.2,0,-2.1))
	world.crate(Vector3(-5.8,0,-2.1))
	drone = world.drone(RED)
	radius = world.ring(world,Vector3.ZERO,7.8,RED)
	radius.scale.y = 0.08
	world.tag(drone,Vector3.UP*0.95,"战斗混音","ffb9a3")

func _start() -> void:
	if not host.voice: host._handle(KEY_R)
	paused = host.pause_mix != 0

func _update(delta: float) -> void:
	cooldown -= delta
	drone.position = Vector3(sin(0.48*elapsed)*3.85,1.48+0.16*sin(3*elapsed),-1.48)
	drone.get_child(0).rotation.y += delta*13
	radius.position = Vector3(drone.position.x,0.06,drone.position.z)
	var distance := pilot.position.distance_to(radius.position)
	var combat := distance < (4.0 if host.combat else 3.8)
	if combat != bool(host.combat): host._handle(KEY_A)
	if combat:
		var weight := snappedf(clampf((4.0-distance)/2.5,0.10,1.0),0.05)
		if absf(host.weight-weight)>0.01 and AudioManager.set_mix_layer_weight(host.combat,weight,140.0):
			host.weight = weight

func _readout(_stats: Dictionary) -> void:
	var layer := "战斗  %d%%" % roundi(host.weight*100) if host.combat else "常态"
	show_state("暂停  ›  "+layer if paused else layer,
		"背景音量 %d%%    ·    限幅%s" % [roundi(host.player*100),"旁路" if host.bypassed else "开启"])

func _action(key: Key) -> void:
	match key:
		KEY_P:
			host._handle(KEY_P)
			paused = host.pause_mix != 0
			info.note.text = "暂停混音    ·    P 继续" if paused else ""
		KEY_V,KEY_B: host._handle(key)
		KEY_SPACE:
			if paused or cooldown>0: return
			cooldown = 0.20
			host._handle(KEY_SPACE)
			var p := pilot.position+Vector3.UP
			var shot := world.box(world,(p+drone.position)*0.5,Vector3(0.08,0.08,p.distance_to(drone.position)),"+a4ffef")
			shot.look_at(drone.position,Vector3.RIGHT)
			get_tree().create_timer(0.10).timeout.connect(shot.queue_free)
			ping(drone.position)
