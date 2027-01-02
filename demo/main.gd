extends Control

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--hrtf-pressure" in args:
		AudioServer.set_bus_volume_db(0, -80.0)
		var probe := preload("res://scripts/hrtf_pressure.gd").new()
		var ok: bool = await probe.run(get_tree(), AudioManager)
		print("[HRTF] RESULT: ", "PASS" if ok else "FAIL")
		AudioManager.shutdown()
		await get_tree().create_timer(0.1).timeout
		get_tree().quit(0 if ok else 1)
		return
	if "--smoke-test" in args:
		get_tree().change_scene_to_file.call_deferred("res://tests/smoke.tscn")
		return
	AudioManager.shutdown()
	var hud := preload("res://scripts/demo_hud.gd").new()
	add_child(hud)
	hud.build(scene_file_path)
	if "--scene-test" in args and not get_tree().root.has_node("SceneTest"):
		var test := preload("res://tests/scene_test.gd").new()
		test.name = "SceneTest"
		get_tree().root.add_child.call_deferred(test)
	if "--space-test" in args and not get_tree().root.has_node("SpaceTest"):
		var spaces := preload("res://tests/space_test.gd").new()
		spaces.name = "SpaceTest"
		get_tree().root.add_child.call_deferred(spaces)
