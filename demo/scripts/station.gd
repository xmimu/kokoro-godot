extends Node3D
## The visible partitions and acoustic barriers share their collision geometry.

# Keep the courtyard curb below the car's sound path, including the lower probe ray.
const CURB_HEIGHT := 0.36
const STEEL := Color("273644")
const STONE := Color("587383")
const BRASS := Color("cb7e43")
const ICE := Color("71f1df")
const GOLD := Color("ffbf62")
var door: StaticBody3D
var face: MeshInstance3D
var paints := {}

func _box(pos: Vector3, size: Vector3, color: Color, solid := false, glow := false) -> MeshInstance3D:
	var parent: Node3D = self
	if solid:
		var wall := StaticBody3D.new()
		wall.collision_layer = 2
		wall.collision_mask = 0
		wall.set_meta("transmission", Vector3(0.18, 0.04, 0.01))
		add_child(wall)
		wall.position = pos
		parent = wall
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		wall.add_child(shape)
	var mesh := BoxMesh.new()
	mesh.size = size
	var key := Vector4(color.r, color.g, color.b, float(glow))
	if not paints.has(key):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = color
		paint.emission_enabled = glow
		paint.emission = color
		paints[key] = paint
	mesh.material = paints[key]
	var part := MeshInstance3D.new()
	part.mesh = mesh
	parent.add_child(part)
	if not solid:
		part.position = pos
	return part

func _sign(title: String, pos: Vector3, color: Color, reverse := false) -> void:
	var sign := Label3D.new()
	sign.text = title
	sign.font_size = 66
	sign.pixel_size = 0.0038
	sign.position = pos
	sign.modulate = color
	sign.outline_size = 5
	sign.rotation.y = PI if reverse else 0.0
	add_child(sign)

func _light(pos: Vector3, tint: Color, radius: float) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = tint
	light.omni_range = radius
	light.light_energy = 2.1
	add_child(light)

func _ready() -> void:
	var sky := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("92bed8")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c3d3f0")
	env.ambient_light_energy = 0.46
	sky.environment = env
	add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-54, -28, 0)
	sun.shadow_enabled = true
	add_child(sun)
	# Courtyard and perimeter.
	_box(Vector3(0,-0.1,7.5), Vector3(30,0.18,9), Color("638278"))
	for side in [-1,1]:
		_box(Vector3(6*side,CURB_HEIGHT/2,7.5), Vector3(0.25,CURB_HEIGHT,9), STONE, true)
		for z in [5,8,10]:
			var x: float = (6.7 + (z % 3) * 0.6) * side
			_box(Vector3(x,1,z), Vector3(0.35,2,0.35), STEEL)
			_box(Vector3(x,2.9,z), Vector3(1.8,2.7,1.8), Color("316459")).rotation.y = z
	_box(Vector3(0,CURB_HEIGHT/2,12), Vector3(12,CURB_HEIGHT,0.25), STONE, true)
	_box(Vector3(0,0,7.5),Vector3(2.8,0.04,9),STONE)
	# Hall, narrow gallery and listening booth.
	for row in [[0.0,6.0,4.6,ICE],[-6.0,1.55,2.9,GOLD],[-12.0,3.1,3.3,ICE]]:
		var z: float = row[0]
		var w: float = row[1]
		var h: float = row[2]
		var tint: Color = row[3]
		_box(Vector3(0,-0.1,z),Vector3(w*2,0.2,6),Color("344957"))
		_box(Vector3(0,h,z),Vector3(w*2,0.2,6),STEEL)
		_light(Vector3(0,h-0.7,z),tint,h+2)
		for side in [-1,1]:
			_box(Vector3(w*side,h/2,z),Vector3(0.22,h,6),STONE,true)
			_box(Vector3(0.94*side,0.008,z),Vector3(0.036,0.012,6),tint,false,true)
			_box(Vector3((w-0.12)*side,0.28,z),Vector3(0.04,0.06,6),tint,false,true)
			for dz in [-2,0,2]:
				_box(Vector3((w-0.15)*side,h/2,z+dz),Vector3(0.15,h,0.23),STEEL)
		for dz in [-2,0,2]:
			_box(Vector3(0,h-0.16,z+dz),Vector3(w*1.6,0.13,0.25), Color("efffff"),false,true)
			_box(Vector3(0,0.002,z+dz),Vector3(w*2,0.003,0.024),STEEL)
	for z in [3,-3,-9]:
		var w := 3.1 if z == -9 else 6.0
		var h := 3.3 if z == -9 else 4.6
		for side in [-1,1]:
			_box(Vector3((w+1.15)*0.5*side,h/2,z),Vector3(w-1.15,h,0.22),STONE,true)
			_box(Vector3(1.24*side,1.26,z),Vector3(0.18,2.52,0.36),STEEL)
			_box(Vector3(1.18*side,1.26,z),Vector3(0.04,2.52,0.38),GOLD,false,true)
		_box(Vector3(0,(h+2.5)/2,z),Vector3(2.3,h-2.5,0.22),STEEL,true)
		_box(Vector3(0,2.48,z),Vector3(2.66,0.07,0.38),GOLD,false,true)
	_sign("01   /   ATRIUM",Vector3(0,2.95,3.13),ICE)
	_sign("EXIT   /   00",Vector3(0,2.95,2.87),ICE,true)
	_sign("02   /   GALLERY",Vector3(0,2.89,-2.87),GOLD)
	_sign("03   /   RADIO",Vector3(0,2.69,-8.87),ICE)
	_box(Vector3(0,1.65,-15),Vector3(6.2,3.3,0.25),STONE,true)
	_box(Vector3(0,0.45,-11.9),Vector3(1.2,0.9,0.9),STEEL,true)
	_box(Vector3(0,0.91,-11.9),Vector3(1.18,0.05,0.88),ICE,false,true)
	for side in [-1,1]:
		for i in 8:
			_box(Vector3((1.7+i*0.49)*side,1.8,-2.81),Vector3(0.27,3.6,0.18),STEEL)
		_box(Vector3(3.75*side,0.32,-2.35),Vector3(3.3,0.64,0.65),BRASS,true)
		_box(Vector3(3.75*side,0.68,-2.35),Vector3(3.32,0.08,0.67),GOLD,false,true)
		_light(Vector3(3.5*side,2,-1.8),GOLD,4.0)
	face = _box(Vector3(2.55,1.23,-3),Vector3(2.3,2.46,0.13),BRASS,true)
	door = face.get_parent()
	face.material_override = face.mesh.material.duplicate()
	# The panels slide with the same body that blocks the sound.
	for side in [-1,1]:
		for i in 3:
			var rib := _box(Vector3(0,0,0), Vector3(1.84,0.055,0.025),STEEL)
			rib.reparent(door,false)
			rib.position = Vector3(0,0.42+i*0.16,side*0.075)
		var rail := _box(Vector3.ZERO,Vector3(0.075,1.58,0.045),GOLD,false,true)
		rail.reparent(door,false)
		rail.position = Vector3(-0.92,1.21,side*0.085)
		# Acoustic slats and a pair of indicator banks in the radio booth.
		for i in 7:
			_box(Vector3((0.3+0.4*i)*side,1.58,-14.78), Vector3(0.29,2.95,0.17),STEEL)
		_box(Vector3(1.98*side,1.06,-14.23),Vector3(1.34,2.12,0.82),BRASS,true)
		for i in 6:
			_box(Vector3(1.98*side,0.29+i*0.31,-13.81),Vector3(1.21,0.24,0.05),STEEL)
			_box(Vector3(1.65*side,0.29+i*0.31,-13.77),Vector3(0.35,0.046,0.03),ICE if i%3 else GOLD,false,true)
		# Courtyard running lights and a distant stepped skyline.
		for i in 5:
			_box(Vector3(1.32*side,0.026,4+i*1.8),Vector3(0.045,0.012,1.58),ICE,false,true)
		for i in 8:
			var height := 2.0 + (i*7%5)*1.25
			_box(Vector3((2+i*4)*side,height/2,19+i%3*3),Vector3(3.8,height,4),Color("567580"))
		_box(Vector3(3.9*side,0.38,9),Vector3(2.85,0.76,1.1),STEEL,true)
		_box(Vector3(3.9*side,0.98,9),Vector3(2.54,0.57,0.92),Color("44826e"))
	_sign("ON  AIR",Vector3(0,2.47,-14.64),GOLD)
	_sign("K O K O R O    /    0 3",Vector3(0,3.87,3.14),GOLD)

func build_road(car: Node3D) -> void:
	_box(Vector3(0,-0.08,15.5),Vector3(90,0.15,7),Color("263245"))
	for i in range(-10,11):
		_box(Vector3(4*i,0.01,16.6),Vector3(2,0.02,0.1),GOLD)
	# Low roadside railing keeps the walking area clear of traffic.
	for x in [-5.8,-3,3,5.8]:
		_box(Vector3(x,0.23,12),Vector3(0.11,0.46,0.11),STEEL)
	_box(Vector3(0,0.46,12),Vector3(12,0.07,0.09),STEEL)
	_box(Vector3(0,0.40,12),Vector3(12,0.04,0.06),GOLD,false,true)
	var red := Color("ff5e24")
	_car_part(car,Vector3.ZERO,Vector3(4.55,0.55,1.89),red)
	_car_part(car,Vector3(-0.21,0.51,0),Vector3(2.52,0.59,1.65),Color("15324a"))
	_car_part(car,Vector3(-0.22,0.83,0),Vector3(2.42,0.09,1.68),red)
	_car_part(car,Vector3(-0.24,0.52,0),Vector3(0.11,0.57,1.67),STEEL)
	_car_part(car,Vector3(-1.97,0.37,0),Vector3(0.34,0.1,1.91),STEEL)
	for side in [-1,1]:
		_car_part(car,Vector3(2.28,0.08,0.65*side),Vector3(0.04,0.17,0.49),Color.WHITE,true)
		_car_part(car,Vector3(-2.28,0.08,0.65*side),Vector3(0.04,0.17,0.49),Color.RED,true)
		_car_part(car,Vector3(0,0.1,0.95*side),Vector3(4.5,0.1,0.02),GOLD)
		for axle in [-1.43,1.43]:
			for hub in [false,true]:
				var wheel := MeshInstance3D.new()
				var tire := CylinderMesh.new()
				tire.top_radius = 0.19 if hub else 0.37
				tire.bottom_radius = tire.top_radius
				tire.height = 0.32 if hub else 0.28
				wheel.mesh = tire
				wheel.rotation.x = PI/2
				wheel.position = Vector3(axle,-0.3,0.89*side)
				var paint := StandardMaterial3D.new()
				paint.albedo_color = Color("bac8d4") if hub else Color("121721")
				wheel.material_override = paint
				car.add_child(wheel)

func _car_part(car: Node3D,pos: Vector3,size: Vector3,color: Color,glow := false) -> void:
	_box(pos,size,color,false,glow).reparent(car,false)
