extends Node3D
## Each scene owns a fresh audio session, including when started directly with F6.

var setup := preload("res://scripts/kokoro_audio_setup.gd").new()
var hud := preload("res://scripts/demo_hud.gd").new()
var refresh_time := 0.0

func _enter_tree() -> void:
	# Native emitters register in their _ready(), before the parent's _ready().
	if not AudioManager.start():
		push_error("Kokoro audio session failed to start")
		process_mode = PROCESS_MODE_DISABLED
		get_tree().change_scene_to_file.call_deferred("res://main.tscn")

func _ready() -> void:
	if process_mode == PROCESS_MODE_DISABLED:
		return
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.build(scene_file_path)
	hud.action.connect(_on_action)
	_begin()
	_refresh()

func _exit_tree() -> void:
	# Children have already released their emitters. Drop scheduled sounds,
	# DSP state and handles together, before the next scene enters the tree.
	AudioManager.shutdown()

func _process(delta: float) -> void:
	_tick(delta)
	refresh_time -= delta
	if refresh_time <= 0:
		_refresh()

func _on_action(key: Key) -> void:
	if key == KEY_L:
		AudioManager.stop_all()
	_handle(key)
	_refresh()

func _refresh() -> void:
	refresh_time = 0.1
	var values := AudioManager.stats()
	hud.refresh(_summary(values), values)

func _begin() -> void:
	pass

func _tick(_delta: float) -> void:
	pass

func _handle(_key: Key) -> void:
	pass

func _summary(_stats: Dictionary) -> String:
	return ""
