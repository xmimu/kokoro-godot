extends "res://spaces/sound_space.gd"

const BASE := Vector3(0,0,-1.85)
const HALF_ARC := PI/6
var sweep: Node3D
var angle := -1.3
var frozen := false
var next_update := 0.0

func _build() -> void:
	world.tower(BASE)
	world.obstacles.append(Vector3(BASE.x,1.12,BASE.z))
	sweep = world.root(world,BASE+Vector3.UP*0.052)
	var rays := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color("ffde644f")
	rays.surface_begin(Mesh.PRIMITIVE_TRIANGLES,material)
	for i in range(-12,12):
		rays.surface_add_vertex(Vector3.ZERO)
		for j in [i,i+1]:
			rays.surface_add_vertex(Vector3.BACK.rotated(Vector3.UP,j*HALF_ARC/12)*8.2)
	rays.surface_end()
	var fan := MeshInstance3D.new()
	fan.mesh = rays
	sweep.add_child(fan)
	for a in [-HALF_ARC,HALF_ARC]:
		var p := Vector3.BACK.rotated(Vector3.UP,a)*4.1
		world.box(sweep,p,Vector3(0.038,0.026,8.2),"+ffe49b").rotation.y = a
	for radius in [3,6]:
		for i in 54:
			var p: Vector3 = BASE + Vector3.BACK.rotated(Vector3.UP,i*TAU/54)*radius
			if p.z > -5.6: world.disc(world.scenery,p,0.10,0.025,"+a7cbe5")

func _mode_changed(play: bool) -> void:
	if play:
		host.get_node("Source").position = BASE+Vector3.UP*0.8
		next_update = 0
	else:
		listener.position = Vector3.ZERO
		host.get_node("Source").position = Vector3.FORWARD * host.DISTANCES[host.distance]
		host._direct(host.cone,host.angle)

func _start() -> void:
	if elapsed == 0 and not host.air: host._handle(KEY_A)
	if not host.voice: host._handle(KEY_R)

func _update(delta: float) -> void:
	if not frozen: angle = wrapf(angle+delta*0.72,-PI,PI)
	sweep.rotation.y = angle
	sweep.visible = host.cone
	if elapsed >= next_update and host.cone:
		next_update = elapsed+0.035
		var axis := Vector3.BACK.rotated(Vector3.UP,angle)
		AudioManager.set_emitter_directivity(host.get_node("Source").get_emitter_id(),axis,30,120,0.15)

func _readout(_stats: Dictionary) -> void:
	var offset := pilot.position-BASE
	var degrees := rad_to_deg(offset.angle_to(Vector3.BACK.rotated(Vector3.UP,angle)))
	var cone := "离轴  %.0f°" % degrees if host.cone else "全向"
	show_state("%.1f 米    ·    %s" % [offset.length(),cone],
		"空气吸收%s    ·    %s" % ["开" if host.air else "关","停转" if frozen else "旋转"])

func _action(key: Key) -> void:
	match key:
		KEY_SPACE: frozen = not frozen
		KEY_T: host._handle(KEY_A)
		KEY_E:
			host._handle(KEY_D)
			next_update = 0
