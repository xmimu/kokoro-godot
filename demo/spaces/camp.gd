extends "res://spaces/sound_space.gd"

const SITES := [Vector3(-3.7,0,1.6),Vector3(0,0,-3.3),Vector3(3.7,0,1.6)]
var fires: Array[Node3D] = []
var markers: Array[Node3D] = []
var tags: Array[Label3D] = []
var handles: Array[int] = [0,0,0]
var nearest := 0

func _build() -> void:
	for p in SITES:
		for j in 9:
			var a := j*TAU/9
			world.rock(p+Vector3(cos(a),0.12,sin(a))*0.75,0.46)
		for i in 3:
			world.disc(world.scenery,p+Vector3.UP*0.22,0.27,1.19,"784636").rotation = Vector3(PI/2,i*PI/3,0)
		markers.append(world.ring(world,p+Vector3.UP*0.09,2.46,SUN))
		var fire := world.root(world,p)
		for i in 3:
			world.disc(fire,Vector3((i-1)*0.24,0.65,0),0.63,1.56 if i==1 else 0.97,"+ff7532","cone")
		world.disc(fire,Vector3(0,0.58,0.21),0.57,0.91,"+ffdf62","cone")
		var light := OmniLight3D.new()
		light.position.y = 1.6
		light.light_color = Color("ff8333")
		light.light_energy = 3
		light.omni_range = 4.8
		fire.add_child(light)
		fires.append(fire)
		fire.hide()
		tags.append(world.tag(world,p+Vector3.UP*2.4,"…"))
	for x in [-6.6,6.6]:
		world.pine(Vector3(x,0,-2.8),3.2)
		world.pine(Vector3(x-0.8,0,-1.1),2)
		world.crate(Vector3(x,0,2))
	for side in [-1,1]:
		world.box(world.scenery,Vector3(-6.3+side*0.64,0.8,-0.2),Vector3(2.22,0.13,2.34),SUN).rotation.z = -side*0.89

func _start() -> void:
	if not host.voice: host._handle(KEY_R)
	if host.cluster.is_empty() or host.cluster.any(func(id): return id not in handles):
		if not host.cluster.is_empty(): host._handle(KEY_G)
		for i in fires.size(): _light(i)

func _light(i: int) -> void:
	var id := AudioManager.play_event_at("SFX.Garden",SITES[i])
	if id:
		host.cluster.append(id)
		handles[i] = id
		fires[i].show()
		tags[i].text = "…"

func _update(_delta: float) -> void:
	# Show what the renderer actually did, including group and radius decisions.
	var row := AudioManager.poll_voice_event()
	while not row.is_empty():
		var index := handles.find(row.voice)
		if index >= 0 and row.voice != 0:
			match row.kind:
				"Started","Realized":
					tags[index].text = "实声"
					tags[index].modulate = Color(MINT)
				"Virtualized":
					tags[index].text = "虚拟"
					tags[index].modulate = Color(SUN)
				"Rejected","Finished","Stolen":
					tags[index].text = "停止"
					host.cluster.erase(row.voice)
					handles[index] = 0
					fires[index].hide()
		row = AudioManager.poll_voice_event()
	for i in fires.size():
		fires[i].scale.y = 1.0+0.14*sin(13*elapsed+4*i)
		if pilot.position.distance_squared_to(SITES[i]) < pilot.position.distance_squared_to(SITES[nearest]):
			nearest = i
	for i in markers.size(): markers[i].visible = i==nearest

func _action(key: Key) -> void:
	if key == KEY_V: host._handle(KEY_V)
	if key != KEY_SPACE: return
	var id := handles[nearest]
	if id:
		AudioManager.stop(id)
		host.cluster.erase(id)
		handles[nearest] = 0
		fires[nearest].hide()
		tags[nearest].text = "已熄灭"
	else:
		_light(nearest)

func _readout(stats: Dictionary) -> void:
	show_state("全部   实声 %d    ·    虚拟 %d" % [stats.real_voices,stats.virtual_voices],
		"火堆 %d 个    ·    海浪%s" % [host.cluster.size(),"虚拟" if host.forced else "播放中"])
