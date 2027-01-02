extends RefCounted
## Shared by F3 and the trace probe. Every footfall is its own instance.

const AudioSetup := preload("res://scripts/kokoro_audio_setup.gd")
const SPEED_STEPS := [0.2, 0.55, 1.0]
const ACTOR_B_SURFACE := "Wood"
const ACTOR_B_BIAS := -20

var manager: KokoroAudioManager
var actor_a_emitter: KokoroAudioEmitter3D
var actor_b_emitter: KokoroAudioEmitter3D
var actor_a := 0
var actor_b := 0
var actor_a_surface := "Metal"
var actor_a_speed := 0.55
var actor_a_bias := 40

func setup(
	audio_manager: KokoroAudioManager,
	emitter_a: KokoroAudioEmitter3D,
	emitter_b: KokoroAudioEmitter3D
) -> void:
	manager = audio_manager
	actor_a_emitter = emitter_a
	actor_b_emitter = emitter_b
	create_actor_a()
	actor_b = manager.create_audio_object()
	if actor_b > 0:
		manager.set_object_selector(actor_b, "Surface", ACTOR_B_SURFACE)
		manager.set_object_parameter(actor_b, "Speed", 0.55)
		manager.set_object_importance(actor_b, ACTOR_B_BIAS)

func create_actor_a() -> void:
	actor_a = manager.create_audio_object()
	if actor_a > 0:
		manager.set_object_selector(actor_a, "Surface", actor_a_surface)
		manager.set_object_parameter(actor_a, "Speed", actor_a_speed)
		manager.set_object_importance(actor_a, actor_a_bias)

func destroy_actor_a() -> void:
	if actor_a > 0 and manager.destroy_audio_object(actor_a):
		actor_a = 0

func has_actor_a() -> bool:
	return actor_a > 0

func step(is_a: bool, frame: int, surface := "") -> int:
	var actor := actor_a if is_a else actor_b
	var emitter := actor_a_emitter if is_a else actor_b_emitter
	if actor <= 0:
		return 0
	if surface.is_empty():
		return manager.schedule_instance("SFX.Footstep", actor, emitter.get_emitter_id(), frame, 0, 0)
	return manager.schedule_instance_with_inputs("SFX.Footstep", actor, emitter.get_emitter_id(),
		frame, 0, 0, {"Surface": surface}, {})

# Only this step uses Sand. The next submission still uses B's own surface.
func schedule_missing_step() -> Dictionary:
	if actor_a <= 0 or actor_b <= 0:
		return {}
	var stats := manager.stats()
	var frame := int(stats.sample_position) + int(stats.sample_rate * 0.12)
	var a := step(true, frame)
	var b := step(false, frame, "Sand")
	if a <= 0 or b <= 0:
		if a > 0:
			manager.stop_instance(a)
		if b > 0:
			manager.stop_instance(b)
		return {}
	return {"a": a, "b": b, "frame": frame}

func other_surface() -> String:
	return "Wood" if actor_a_surface == "Metal" else "Metal"

func toggle_actor_a_surface() -> void:
	var next := other_surface()
	if manager.set_object_selector(actor_a, "Surface", next):
		actor_a_surface = next

func cycle_actor_a_speed() -> void:
	var index := (SPEED_STEPS.find(actor_a_speed) + 1) % SPEED_STEPS.size()
	var next := float(SPEED_STEPS[index])
	if manager.set_object_parameter(actor_a, "Speed", next):
		actor_a_speed = next

func clear_actor_a_overrides() -> void:
	if manager.clear_object_selector(actor_a, "Surface"):
		actor_a_surface = AudioSetup.GLOBAL_SURFACE
	if manager.clear_object_parameter(actor_a, "Speed"):
		actor_a_speed = AudioSetup.GLOBAL_SPEED

func cycle_actor_a_importance() -> void:
	var next := actor_a_bias - 40 if actor_a_bias > -40 else 40
	if manager.set_object_importance(actor_a, next):
		actor_a_bias = next
