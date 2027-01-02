extends Node3D
## Movement and listening controls. Subclasses use the running scene's existing Kokoro session.

const Island := preload("res://spaces/island.gd")
const SUN := Island.SUN
const SNOW := Island.SNOW
const MINT := Island.MINT
const RED := Island.RED
const IRON := Island.IRON
var host
var world: Island
var info := preload("res://spaces/readout.gd").new()
var pilot: Node3D
var body: Node3D
var listener: KokoroAudioListener3D
var exploring := false
var silent := false
var elapsed := 0.0
var notice_time := 0.0
var stride_phase := 0.0
var movement := Vector3.ZERO
var sprint := false
var paused := false

func setup(scene, layer: CanvasLayer) -> void:
	host = scene
	var entry: Dictionary = host.hud.SCENES[host.hud.scene_index]
	layer.add_child(info)
	info.build(host.hud, entry)
	# The first-person station already owns its camera, listener and physics.
	if entry.id != "propagation":
		world = Island.new()
		add_child(world)
		world.build(entry.id)
		pilot = world.root(world,Vector3(0,0,3.5))
		if entry.id != "score": body = world.robot(pilot,"ff932e")
		listener = host.get_node_or_null("Listener")
		if entry.id == "voices":
			listener = KokoroAudioListener3D.new()
			add_child(listener)
	_build()
	if world: world.batch()
	set_exploring("--scene-test" not in OS.get_cmdline_user_args())

func set_exploring(value: bool) -> void:
	exploring = value
	visible = value
	info.visible = value
	host.hud.visible = not value
	if world and value:
		world.camera.current = true
		if listener: listener.position = pilot.position+Vector3.UP*0.8
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_mode_changed(value)
	if value:
		movement = Vector3.ZERO
		_update(0)
		_resume()

func _resume() -> void:
	silent = false
	info.note.text = ""
	_start()

func control(key: Key) -> void:
	if key == KEY_L:
		if silent:
			_resume()
		else:
			host._on_action(KEY_L)
			silent = true
			info.note.text = "已停止播放    ·    L 恢复"
	elif not silent:
		_action(key)

func update(delta: float) -> void:
	if not exploring or host.hud.switching or paused or silent: return
	if is_instance_valid(host.hud.credits) and host.hud.credits.visible: return
	elapsed += delta
	notice_time -= delta
	if notice_time <= 0: info.note.text = ""
	if world:
		sprint = Input.is_key_pressed(KEY_SHIFT)
		_move(movement_input(),minf(delta,0.08))
		if listener: listener.position = pilot.position+Vector3.UP*0.8
	_update(minf(delta,0.08))

func refresh(stats: Dictionary) -> void:
	_readout(stats)
	if silent: show_state("已停止播放","按 L 恢复")

func show_state(top: String, bottom: String) -> void:
	info.state.text = top
	info.detail.text = bottom

func notify(text: String, duration := 1.5) -> void:
	info.note.text = text
	notice_time = duration

func movement_input() -> Vector3:
	var right := Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var left := Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var down := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var up := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	return Vector3(float(right)-float(left),0,float(down)-float(up)).normalized()

func _move(input: Vector3, delta: float) -> void:
	var old := pilot.position
	if input != Vector3.ZERO:
		pilot.rotation.y = lerp_angle(pilot.rotation.y, atan2(input.x,input.z),minf(1,delta*16))
	var point := old + input * (6.8 if sprint else 4.0) * delta
	for obstacle in world.obstacles:
		var offset := Vector3(point.x-obstacle.x,0,point.z-obstacle.z)
		if offset.length() < obstacle.y:
			point += offset.normalized()*(obstacle.y-offset.length())
	pilot.position = _bounds(point)
	movement = pilot.position - old
	movement.y = 0
	stride_phase += movement.length() * PI / 1.03
	world.stride(body,stride_phase,1.0 if movement.length_squared() > 0.000001 else 0.0)

func _bounds(point: Vector3) -> Vector3:
	var flat := Vector2(point.x/9.7,point.z/6.15).limit_length()
	return Vector3(flat.x*9.7,0,flat.y*6.15)

func ping(pos: Vector3, color := MINT) -> void:
	var wave := world.ring(world,pos,0.36,color)
	var tween := create_tween().set_parallel()
	tween.tween_property(wave,"scale",Vector3(2.3,0.1,2.3),0.34)
	tween.tween_property(wave,"position:y",pos.y - 0.11,0.34)
	tween.chain().tween_callback(wave.queue_free)

func _build() -> void: pass
func _mode_changed(_explore: bool) -> void: pass
func _start() -> void: pass
func _update(_delta: float) -> void: pass
func _readout(_stats: Dictionary) -> void: pass
func _action(_key: Key) -> void: pass
