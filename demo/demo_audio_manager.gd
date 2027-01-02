extends KokoroAudioManager
## Demo autoload: enables the 0.4 Voice-management demo defaults before
## native initialization while keeping the addon default opt-in.

var closing := false

# The demo keeps its listening level outside the Kokoro session. Scene changes
# reset the DSP graph, and the Music fader stays independent of this control.
const LEVEL_PATH := "user://demo-volume.cfg"
const DEFAULT_LEVEL := 60
var output_level := DEFAULT_LEVEL
var _test_run := false
var _save_timer: SceneTreeTimer

func set_output_level(percent: int) -> void:
	output_level = clampi(percent, 0, 100)
	_apply_output()
	if not _test_run:
		if _save_timer == null:
			_save_timer = get_tree().create_timer(0.3)
			_save_timer.timeout.connect(_save_output)
		else:
			_save_timer.time_left = 0.3

func _apply_output() -> void:
	var gain := pow(output_level / 100.0, 2.0)
	# Keep automated scene checks attenuated even while exercising the slider.
	var trim := -60.0 if _test_run else 0.0
	AudioServer.set_bus_volume_db(0, trim + linear_to_db(maxf(gain, 0.0001)))
	AudioServer.set_bus_mute(0, output_level == 0)

func _save_output() -> void:
	if _save_timer == null:
		return
	_save_timer = null
	var config := ConfigFile.new()
	config.set_value("demo", "volume", output_level)
	if config.save(LEVEL_PATH) != OK:
		push_warning("Cannot save demo volume")

func _exit_tree() -> void:
	_save_output()


func _enter_tree() -> void:
	var args := OS.get_cmdline_user_args()
	_test_run = "--space-test" in args or "--scene-test" in args or "--smoke-test" in args or "--hrtf-pressure" in args
	var config := ConfigFile.new()
	if not _test_run and config.load(LEVEL_PATH) == OK:
		var saved: Variant = config.get_value("demo", "volume", DEFAULT_LEVEL)
		if saved is int and saved >= 0 and saved <= 100:
			output_level = saved
	_apply_output()
	get_tree().auto_accept_quit = false
	voice_management_enabled = true
	if max_logical_voices <= 0:
		max_logical_voices = 256
	if voice_group_ids.is_empty():
		voice_group_ids = PackedInt32Array([7])
		voice_group_max_real = PackedInt32Array([2])
		voice_group_radii = PackedFloat32Array([8.0])
		voice_group_max_within_radius = PackedInt32Array([2])

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST or closing:
		return
	closing = true
	# AudioServer releases stopped playbacks on a later mix. Keep the tree alive
	# briefly with its scene paused so it cannot submit more audio commands.
	shutdown()
	get_tree().paused = true
	await get_tree().create_timer(0.1).timeout
	get_tree().quit()
