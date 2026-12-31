extends "res://scripts/test_scene.gd"

const Rays := preload("res://scripts/propagation.gd")
const MATERIALS := ["木板", "厚墙", "薄帘"]
const BANDS := [Vector3(0.85, 0.35, 0.10), Vector3(0.25, 0.07, 0.01), Vector3(0.96, 0.80, 0.55)]
const COLORS := [Color("dd934dcc"), Color("8190a6e6"), Color("7dbab390")]
var material := 0
var closed := false
var hits := 0
var loop := 0

func _begin() -> void:
	setup.add_spatial(AudioManager)
	setup.add_garden(AudioManager)
	hud.configure("按 R 循环播放，按 W 移动挡板。观察射线命中数，切换材质对比低、中、高频透射。", {
		KEY_R: "循环试听", KEY_F: "单次播放", KEY_W: "开合挡板", KEY_M: "切换材质",
	})
	_set_material(0)

func _set_material(index: int) -> void:
	material = index
	$Wall.set_meta("transmission", BANDS[index])
	$Wall/Panel.mesh.material.albedo_color = COLORS[index]

func _physics_process(delta: float) -> void:
	$Wall.position.x = move_toward($Wall.position.x, 0.0 if closed else 2.55, 3.0 * delta)
	hits = Rays.update(AudioManager, get_world_3d().direct_space_state, $Source.get_emitter_id(),
		0, $Stage/Camera3D.global_position, $Source.global_position, $Wall.collision_layer, 0.36)

func _handle(key: Key) -> void:
	match key:
		KEY_W: closed = not closed
		KEY_M: _set_material((material + 1) % MATERIALS.size())
		KEY_F: $Source.play_event("SFX.Spatial")
		KEY_R:
			if loop == 0:
				loop = $Source.play_event("SFX.Garden")
			else:
				AudioManager.stop(loop)
				loop = 0
		KEY_L: loop = 0

func _summary(_stats: Dictionary) -> String:
	var t: Vector3 = BANDS[material]
	return "射线命中    %s      挡板    %s      循环    %s\n材质透射率（示例）      低频 %.2f      中频 %.2f      高频 %.2f" % [
		"%d / 5" % hits if hits >= 0 else "提交失败", MATERIALS[material], "开" if loop else "关", t.x, t.y, t.z]
