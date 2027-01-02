extends Node3D
## Small dioramas in metres. Static decoration is batched by mesh and paint.

const IRON := "263650"
const SNOW := "fff1cf"
const SUN := "ffbf3f"
const MINT := "4efadc"
const RED := "ef5540"
const SEA := preload("res://spaces/sea.gdshader")
var camera: Camera3D
var paint := {}
var meshes := {}
var rng := RandomNumberGenerator.new()
var dusk := false
var scenery := Node3D.new()
var obstacles: Array[Vector3] = []

func root(parent: Node3D, pos: Vector3) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	node.position = pos
	return node

func _piece(parent: Node3D, pos: Vector3, size: Vector3, color: String, kind: String) -> MeshInstance3D:
	if not meshes.has(kind):
		var geo: PrimitiveMesh
		match kind:
			"box": geo = BoxMesh.new()
			"rock", "orb":
				var ball := SphereMesh.new()
				ball.radial_segments = 10 if kind == "rock" else 24
				ball.rings = 5 if kind == "rock" else 12
				ball.radius = 0.5
				ball.height = 1
				geo = ball
			"ring":
				var ring := TorusMesh.new()
				ring.inner_radius = 0.43
				ring.outer_radius = 0.5
				ring.rings = 40
				ring.ring_segments = 8
				geo = ring
			_:
				var tube := CylinderMesh.new()
				tube.bottom_radius = 0.5
				tube.top_radius = 0.04 if kind == "cone" else 0.5
				tube.height = 1
				tube.radial_segments = 8 if kind == "cone" else 24
				geo = tube
		meshes[kind] = geo
	if not paint.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color.trim_prefix("+"))
		if color.begins_with("+"):
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.roughness = 0.82
		paint[color] = mat
	var part := MeshInstance3D.new()
	part.mesh = meshes[kind]
	part.material_override = paint[color]
	parent.add_child(part)
	part.position = pos
	part.scale = size
	return part

func box(parent: Node3D, pos: Vector3, size: Vector3, color: String) -> MeshInstance3D:
	return _piece(parent, pos, size, color, "box")

func ball(parent: Node3D, pos: Vector3, size: Vector3, color: String) -> MeshInstance3D:
	return _piece(parent, pos, size, color, "orb")

func disc(parent: Node3D, pos: Vector3, width: float, height: float, color: String, kind := "tube") -> MeshInstance3D:
	return _piece(parent, pos, Vector3(width, height, width), color, kind)

func ring(parent: Node3D, pos: Vector3, width: float, color: String) -> MeshInstance3D:
	return disc(parent, pos, width, width, "+" + color, "ring")

func build(id: String) -> void:
	rng.seed = 127 + id.hash()
	dusk = id in ["spatial", "score", "voices", "emission"]
	add_child(scenery)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("92acf5" if dusk else "c2d6ff")
	env.ambient_light_energy = 0.50
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("145272")
	camera = Camera3D.new()
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 14.5
	add_child(camera)
	camera.position = Vector3(0, 23, 21)
	camera.look_at(Vector3(0, 0.32, 0))
	camera.current = true
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-53, -38, 0)
	sun.light_energy = 0.59 if dusk else 0.70
	sun.light_color = Color("9cbbff" if dusk else "ffedc2")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 54
	sun.shadow_opacity = 0.75
	sun.shadow_blur = 0.35
	add_child(sun)
	var radius := Vector2(10.9, 7.25)
	var colors := ["006b99","27cdbf","d0fff3"] if not dusk else ["12234a","23647e","55eff0"]
	if id == "mix":
		colors = ["1680b0","16beca","8bfff6"]
		radius = Vector2(8.1, 5.5)
	elif id == "score":
		colors = ["160f3e","253876","b499fc"]
	elif id == "objects":
		colors = ["20465d","359497","b4ecda"]
	var water := MeshInstance3D.new()
	water.mesh = PlaneMesh.new()
	water.scale = Vector3(30,1,30)
	var material := ShaderMaterial.new()
	material.shader = SEA
	for i in 3:
		material.set_shader_parameter(["deep", "shelf", "foam"][i], Color(colors[i]))
	material.set_shader_parameter("coast", radius)
	water.material_override = material
	water.position.y = -0.32
	add_child(water)
	if id in ["objects", "mix", "score"]:
		return
	var sand := id in ["playback", "snapshots"]
	var soil := "dcae71" if sand else ("759c93" if id == "emission" else "559f79")
	var base := disc(scenery, Vector3(0,-0.35,0), 1, 0.7, soil)
	base.scale = Vector3(radius.x * 2.0, 0.7, radius.y * 2.0)
	if not sand:
		disc(scenery, Vector3(0,-0.28,0), 1, 0.28, "c2a374").scale = Vector3(22.6, 0.28, 15.2)
	for i in 72:
		var a := TAU * i / 72.0
		var edge := Vector3(cos(a)*10.56,0,sin(a)*7.0)
		var r := rng.randf_range(0.35,0.96)
		if i % 3 != 0:
			rock(edge, r, sand)
		if edge.z < -4.9 or absf(edge.x) > 9.6:
			if i % 4 == 0:
				if sand:
					palm(edge, rng.randf_range(1.55, 2.45))
				else:
					pine(edge, rng.randf_range(1.5, 3.6))
			else:
				bush(edge * 0.96)
	for i in 120:
		var p := Vector3(rng.randf_range(-10,10),0.014,rng.randf_range(-6.9,6.9))
		if Vector2(p.x / 10.5, p.z / 6.8).length() > 1: continue
		var width := rng.randf_range(0.06,0.23)
		disc(scenery,p,width,0.015, ("d6a965" if sand else "508975")).scale.z = width * 0.55
		if i % 6 == 0:
			for j in 3:
				var stem := p + Vector3(j*0.11,0.10,0.07 * (j%2))
				box(scenery,stem,Vector3(0.05,0.20,0.05),"72a75d").rotation.z = (j-1)*-0.36
			ball(scenery,p+Vector3(0.1,0.24,0),Vector3.ONE*0.13,"+" + (SUN if i%4 else SNOW))

func rock(pos: Vector3, size: float, warm := false) -> void:
	var stone := _piece(scenery, pos-Vector3.UP*0.14, Vector3(size*1.5,size,size*1.22),
		"bb8056" if warm else "52687a","rock")
	stone.rotation.y = rng.randf_range(0, PI)
	stone.rotation.z = rng.randf_range(-0.34,0.34)

func bush(pos: Vector3) -> void:
	for i in 3:
		var p := pos + Vector3((i-1)*0.27,0.17,0.08*(i%2))
		_piece(scenery, p, Vector3(0.67,0.5+0.23*(i%2),0.67), ["197965","4ba65a","86bd62"][i],"rock")

func pine(pos: Vector3, h: float) -> void:
	disc(scenery,pos + Vector3.UP*h*0.23,h*0.1,h*0.46,"704848")
	for i in 3:
		var p := pos + Vector3.UP*h*(0.43+i*0.21)
		disc(scenery,p,h*(0.57-i*0.1),h*0.55,["12595a","1b7862","4ba873"][i],"cone")

func palm(pos: Vector3, h: float) -> void:
	for i in 5:
		var y := (i + 0.5)*h/5
		disc(scenery,pos+Vector3(0.09*i,y,0),0.26-i*0.02,h/4.7,"98623e").rotation.z = -0.19
	for i in 8:
		var angle := i * TAU/8
		var p := pos + Vector3(0.41,h,0) + Vector3(sin(angle),0,cos(angle))*0.60
		var leaf := _piece(scenery, p, Vector3(0.48,0.24,1.75), ["29914b","74c345","46aa60"][i%3],"rock")
		leaf.rotation = Vector3(0.32 if i%2 else -0.14,angle,0)

func tower(pos: Vector3) -> void:
	for i in 5:
		disc(scenery,pos+Vector3.UP*(0.34+i*0.59),1.38-i*0.095,0.61,RED if i%2 else SNOW)
	disc(scenery,pos+Vector3.UP*3.08,1.58,0.19,IRON)
	disc(scenery,pos+Vector3.UP*3.57,0.76,0.82,"+ffe795")
	disc(scenery,pos+Vector3.UP*4.15,1.35,0.55,RED,"cone")
	for side in [-1,1]:
		box(scenery,pos+Vector3(0.38*side,3.56,0.26),Vector3(0.06,0.90,0.06),IRON)
	box(scenery,pos+Vector3(0,0.53,0.68),Vector3(0.5,1.05,0.1),IRON)

func crate(pos: Vector3, color: String = "af6242") -> void:
	box(scenery,pos+Vector3.UP*0.50,Vector3(1.05,1,1.05),color)
	for side in [-1,1]:
		box(scenery,pos+Vector3(side*0.37,0.515,0),Vector3(0.12,1.04,1.08),"dbaf72")
	box(scenery,pos+Vector3.UP*1.02,Vector3(1.35,0.046,0.14),"dbaf72").rotation.y = PI/4
	obstacles.append(Vector3(pos.x, 1.0, pos.z))

func robot(parent: Node3D, color: String) -> Node3D:
	var bot := root(parent, Vector3.ZERO)
	for side in [-1,1]:
		var leg := root(bot, Vector3(0.215*side,0.40,0))
		ball(leg,Vector3(0,-0.15,0),Vector3(0.24,0.44,0.24),IRON)
		ball(leg,Vector3(0,-0.23,0.07),Vector3(0.38,0.31,0.5),color)
	for side in [-1,1]:
		var arm := root(bot,Vector3(0.435*side,0.85,0))
		ball(arm,Vector3(0,-0.15,0),Vector3(0.25,0.44,0.30),color)
		ball(arm,Vector3(0,-0.35,0),Vector3.ONE*0.25,IRON)
	ball(bot,Vector3.UP*0.69,Vector3(0.8,0.78,0.60),color)
	box(bot,Vector3(0,0.68,-0.36),Vector3(0.50,0.52,0.26),IRON)
	for i in 3:
		box(bot,Vector3(0,0.55+i*0.12,-0.50),Vector3(0.36,0.053,0.04),"+"+MINT)
	var head := root(bot,Vector3.UP*1.25)
	head.rotation.x = -0.23
	ball(head,Vector3.ZERO,Vector3(1.20,0.95,1.00),SNOW)
	ball(head,Vector3(0,0,0.23),Vector3(1.08,0.74,0.74),IRON)
	for side in [-1,1]:
		ball(head,Vector3(side*0.197,0.025,0.57),Vector3(0.115,0.26,0.08),"+"+MINT)
		disc(head,Vector3(side*0.56,0,0),0.46,0.17,color).rotation.z = PI/2
	disc(head,Vector3(0,0.52,-0.04),0.05,0.28,IRON)
	ball(head,Vector3(0,0.68,-0.04),Vector3.ONE*0.16,"+"+SUN)
	return bot

func stride(bot: Node3D, phase: float, amount: float) -> void:
	var swing := sin(phase) * amount
	bot.position.y = absf(swing) * 0.105
	for i in 4:
		bot.get_child(i).rotation.x = swing * (0.67 if i in [0,3] else -0.67)
	bot.rotation.z = swing * 0.064

func batch() -> void:
	# Only static, direct children of scenery are folded into MultiMeshes.
	var groups := {}
	for part: MeshInstance3D in scenery.get_children():
		var key := Vector2i(part.mesh.get_instance_id() & 0x7fffffff,part.material_override.get_instance_id() & 0x7fffffff)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(part)
	for parts in groups.values():
		if parts.size() < 2: continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = parts[0].mesh
		mm.instance_count = parts.size()
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = parts[0].material_override
		scenery.add_child(node)
		for i in parts.size():
			mm.set_instance_transform(i, parts[i].transform)
			parts[i].free()

func drone(color: String) -> Node3D:
	var unit := root(self,Vector3.ZERO)
	var rotor := root(unit,Vector3.UP*0.27)
	for side in [-1,1]:
		box(rotor,Vector3(0.45*side,0,0),Vector3(0.88,0.055,0.15),SNOW)
		ring(unit,Vector3(0.58*side,0,0),0.60,color)
	ball(unit,Vector3.ZERO,Vector3(1.14,0.72,0.91),IRON)
	ball(unit,Vector3(0,0,0.34),Vector3(0.7,0.36,0.31),"+"+color)
	disc(unit,Vector3.UP*0.24,0.32,0.21,"+"+color)
	return unit

func tag(parent: Node3D, pos: Vector3, text: String, tint := SNOW) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.modulate = Color(tint)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 50
	label.pixel_size = 0.009
	label.outline_size = 13
	label.outline_modulate = Color("0a1931")
	label.no_depth_test = true
	parent.add_child(label)
	return label
