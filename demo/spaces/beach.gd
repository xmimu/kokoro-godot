extends "res://spaces/sound_space.gd"

var targets: Array[Node3D] = []
var mark: Node3D
var nearest: Node3D
var cooldown := 0.0
var clip := 0

func _build() -> void:
	world.tower(Vector3(0,0,-5.4))
	world.obstacles.append(Vector3(0,1.08,-5.4))
	world.crate(Vector3(-3.5,0,2))
	world.crate(Vector3(4.6,0,1))
	for p in [Vector3(-7.5,0,1),Vector3(-3,0,-3.2),Vector3(2.5,0,-4),Vector3(7,0,-1),Vector3(6,0,3.2)]:
		var stand := world.root(world,p)
		targets.append(stand)
		world.obstacles.append(Vector3(p.x,0.86,p.z))
		world.box(stand,Vector3.UP*0.7,Vector3(0.16,1.4,0.16),IRON)
		world.disc(stand,Vector3.UP*0.12,0.82,0.23,IRON)
		for i in 4:
			var board := world.disc(stand,Vector3(0,1.33+i*0.06,i*0.046),1.31-i*0.34,0.09,RED if i%2==0 else SNOW)
			board.rotation.x = 0.69
	mark = world.ring(world,Vector3.ZERO,1.95,SUN)

func _start() -> void:
	if not host.voice: host._handle(KEY_R)

func _update(delta: float) -> void:
	cooldown -= delta
	var row := AudioManager.poll_voice_event()
	while not row.is_empty():
		if row.kind=="Started" and row.voice!=host.voice and row.has("asset_id"):
			clip = row.asset_id
		row = AudioManager.poll_voice_event()
	nearest = null
	var distance := 100.0
	for target in targets:
		var d := target.position.distance_to(pilot.position)
		if d < distance:
			nearest = target
			distance = d
	mark.visible = nearest != null
	if nearest:
		mark.position = nearest.position + Vector3.UP*0.09
		mark.scale = Vector3.ONE*(1.9+0.12*sin(6*elapsed))
	# The breakers are loudest at the water's edge.
	var energy := clampf(Vector2(pilot.position.x/9.0,pilot.position.z/6.0).length(),0,1)
	if absf(energy-host.energy) > 0.015:
		host.energy = energy
		AudioManager.set_parameter("MusicEnergy",energy)

func _readout(stats: Dictionary) -> void:
	show_state("海浪静音" if host.muted else "海浪强度   %d%%" % roundi(host.energy*100),
		"活动流  %d    ·    %s" % [stats.stream_sessions,"随机枪声 #%d" % clip if clip else "等待开火"])

func _action(key: Key) -> void:
	if key in [KEY_R,KEY_M]: host._handle(key)
	if key != KEY_SPACE or cooldown>0: return
	cooldown = 0.14
	host._handle(KEY_SPACE)
	var p := pilot.position+Vector3.UP
	var end := nearest.position+Vector3.UP*1.25
	pilot.rotation.y = atan2(end.x-p.x,end.z-p.z)
	var shot := world.box(world,(p+end)*0.5,Vector3(0.055,0.055,p.distance_to(end)),"+ffe887")
	shot.look_at(end,Vector3.UP if absf(end.x-p.x)+absf(end.z-p.z)>0.01 else Vector3.FORWARD)
	get_tree().create_timer(0.08).timeout.connect(shot.queue_free)
	ping(nearest.position+Vector3.UP*0.18,SUN)
