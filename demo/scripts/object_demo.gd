extends RefCounted

const AudioSetup := preload("res://scripts/kokoro_audio_setup.gd")

const SPEED_STEPS := [0.2, 0.45, 0.75, 1.0]
const ACTOR_A_START_SPEED_INDEX := 2
const ACTOR_A_START_SPEED := 0.75
const ACTOR_A_START_BIAS := 40
const ACTOR_A_START_SURFACE := "Metal"
const ACTOR_B_SPEED := 0.35
const ACTOR_B_BIAS := -20
const ACTOR_B_SURFACE := "Wood"

var manager: KokoroAudioManager
var actor_a_emitter: KokoroAudioEmitter3D
var actor_b_emitter: KokoroAudioEmitter3D
var actor_a := 0
var actor_b := 0
var actor_a_surface := ACTOR_A_START_SURFACE
var actor_a_speed_index := ACTOR_A_START_SPEED_INDEX
var actor_a_speed := ACTOR_A_START_SPEED
var actor_a_bias := ACTOR_A_START_BIAS
var actor_a_loop := 0
var instance_override := false
var last_instance := 0

func setup(
	audio_manager: KokoroAudioManager,
	emitter_a: KokoroAudioEmitter3D,
	emitter_b: KokoroAudioEmitter3D
) -> void:
	manager = audio_manager
	actor_a_emitter = emitter_a
	actor_b_emitter = emitter_b
	actor_a = manager.create_audio_object()
	actor_b = manager.create_audio_object()
	if actor_a > 0:
		manager.set_object_switch(actor_a, "Surface", actor_a_surface)
		manager.set_object_rtpc(actor_a, "Speed", actor_a_speed)
		manager.set_object_importance(actor_a, actor_a_bias)
	if actor_b > 0:
		manager.set_object_switch(actor_b, "Surface", ACTOR_B_SURFACE)
		manager.set_object_rtpc(actor_b, "Speed", ACTOR_B_SPEED)
		manager.set_object_importance(actor_b, ACTOR_B_BIAS)

func post_footstep_a() -> void:
	_post_footstep(actor_a, actor_a_emitter)

func post_footstep_b() -> void:
	_post_footstep(actor_b, actor_b_emitter)

# Both are scheduled for the same absolute frame. Selection captures the
# object's switch at submission, so restoring B immediately is safe.
func schedule_missing_step() -> Dictionary:
	if actor_a <= 0 or actor_b <= 0:
		return {}
	var stats := manager.stats()
	var frame := int(stats.sample_position) + int(stats.sample_rate * 0.12)
	if not manager.set_object_switch(actor_b, "Surface", "Sand"):
		return {}
	var a := manager.schedule_instance("SFX.Footstep", actor_a, actor_a_emitter.get_emitter_id(), frame, 0, 0)
	var b := manager.schedule_instance("SFX.Footstep", actor_b, actor_b_emitter.get_emitter_id(), frame, 0, 0)
	if not manager.set_object_switch(actor_b, "Surface", ACTOR_B_SURFACE) or a <= 0 or b <= 0:
		return {}
	last_instance = b
	return {"a": a, "b": b, "frame": frame}

func toggle_actor_a_surface() -> void:
	if actor_a <= 0:
		return
	var next_surface := "Wood" if actor_a_surface == "Metal" else "Metal"
	if manager.set_object_switch(actor_a, "Surface", next_surface):
		actor_a_surface = next_surface

func cycle_actor_a_speed() -> void:
	if actor_a <= 0:
		return
	var next_index := (actor_a_speed_index + 1) % SPEED_STEPS.size()
	var next_speed := float(SPEED_STEPS[next_index])
	if manager.set_object_rtpc(actor_a, "Speed", next_speed):
		actor_a_speed_index = next_index
		actor_a_speed = next_speed

func toggle_actor_a_loop() -> void:
	if actor_a <= 0:
		return
	if actor_a_loop > 0:
		last_instance = actor_a_loop
		manager.stop_instance(actor_a_loop)
		actor_a_loop = 0
		return
	var instance := manager.post_event("SFX.ActorLoop", actor_a, actor_a_emitter.get_emitter_id())
	actor_a_loop = instance
	last_instance = instance
	if instance > 0 and instance_override:
		manager.set_instance_parameter(instance, "Speed", 1.0)

func toggle_instance_override() -> void:
	instance_override = not instance_override
	if actor_a <= 0 or actor_a_loop <= 0:
		return
	if instance_override:
		manager.set_instance_parameter(actor_a_loop, "Speed", 1.0)
	else:
		manager.clear_instance_parameter(actor_a_loop, "Speed")

func clear_actor_a_overrides() -> void:
	if actor_a <= 0:
		return
	manager.clear_object_switch(actor_a, "Surface")
	manager.clear_object_rtpc(actor_a, "Speed")
	actor_a_surface = AudioSetup.GLOBAL_SURFACE
	actor_a_speed_index = 0
	actor_a_speed = AudioSetup.GLOBAL_SPEED
	if actor_a_loop > 0 and instance_override:
		manager.clear_instance_parameter(actor_a_loop, "Speed")
	instance_override = false

func cycle_actor_a_importance() -> void:
	if actor_a <= 0:
		return
	var next_bias := 0
	if actor_a_bias == 40:
		next_bias = 0
	elif actor_a_bias == 0:
		next_bias = -40
	else:
		next_bias = 40
	if manager.set_object_importance(actor_a, next_bias):
		actor_a_bias = next_bias

func toggle_actor_a_object() -> void:
	if actor_a > 0:
		if actor_a_loop > 0:
			last_instance = actor_a_loop
			actor_a_loop = 0
		manager.destroy_audio_object(actor_a)
		actor_a = 0
		return
	actor_a = manager.create_audio_object()
	if actor_a <= 0:
		return
	manager.set_object_switch(actor_a, "Surface", actor_a_surface)
	manager.set_object_rtpc(actor_a, "Speed", actor_a_speed)
	manager.set_object_importance(actor_a, actor_a_bias)

func stop_all() -> void:
	if actor_a_loop > 0:
		last_instance = actor_a_loop
		actor_a_loop = 0
	manager.stop_all()

func has_actor_a() -> bool:
	return actor_a > 0

func get_hud_state() -> Dictionary:
	return {
		"actor_a_alive": actor_a > 0,
		"actor_a_surface": actor_a_surface,
		"actor_a_speed": actor_a_speed,
		"actor_a_bias": actor_a_bias,
		"actor_a_loop": actor_a_loop > 0,
		"actor_a_override": instance_override,
		"actor_b_surface": ACTOR_B_SURFACE,
		"actor_b_speed": ACTOR_B_SPEED,
		"actor_b_bias": ACTOR_B_BIAS,
	}

func get_instance_status_text() -> String:
	if last_instance <= 0:
		return "-"
	var instance_state: Dictionary = manager.instance_status(last_instance)
	var text := str(instance_state.get("state", "unknown"))
	if instance_state.has("reason"):
		text += " (" + str(instance_state.get("reason")) + ")"
	return text

func _post_footstep(object_id: int, emitter_node: KokoroAudioEmitter3D) -> void:
	if object_id <= 0:
		return
	last_instance = manager.post_event("SFX.Footstep", object_id, emitter_node.get_emitter_id())
