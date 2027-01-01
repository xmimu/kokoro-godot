# 监听者与声源的运动

自动节点在 `KokoroAudioListener3D.velocity` 和声源的 `velocity` 上接收世界坐标系速度（米/秒）。有独立衰减参考点时，请给监听者填写参考点速度。使用手动接口时可在物理帧内更新。

```gdscript
AudioManager.set_motion_config(343.0, 0.5, false)
AudioManager.set_listener_motion(camera.global_position, -camera.global_basis.z,
    camera.global_basis.y, player.velocity)
AudioManager.set_emitter_motion(emitter_id, enemy.global_position, enemy.velocity)
```

配置按声速（1–20000 m/s）、近场半径（0–100 m）、是否只用主导视角计算音高排列。默认 343、0.5、false。多个视角使用 `set_listeners` 的 `velocity`，默认按可听功率加权共享一个播放速率。瞬移时传零速度，引擎不会从坐标差推算速度。近场内多普勒逐渐回到 1，半径为零时关闭软化。任一端超过四倍声速会放弃该次多普勒。

```gdscript
AudioManager.probe_motion(voice)
# 后续帧读取，退出调试时调用 AudioManager.probe_motion(0)
var sample := AudioManager.motion_sample()
if not sample.is_empty() and sample.voice == voice:
    print(sample.frame, " ", sample.listener, " ", sample.pitch, " ", sample.render_ns)
```

每次只选一个空间声部，读取最近片段。虚拟、暂停或尚无样本时可能得到空字典。`frame` 为起始帧，`frames` 为帧数，`render_ns` 仅计该声部耗时。`listener` 为主导视角（无则 −1），`distance` 为参考距离，`pitch` 为多普勒目标倍速。`flags` 的 1、2、4 表示近场、限幅、异常值。`requested` 和 `selected` 分别为请求和选中目标，0–5 依次是自动、声像、参数双耳、HRTF 低中高档。`reason` 的 0–5 依次是按请求、未启用、名额不足、抽头预算不足、自适应降档和参数模型库。

### 独立验证

在已安装本地扩展的仓库根目录运行，使用现有脚步素材，不增加演示场景。

```sh
godot --headless --audio-driver Dummy --path "$PWD/demo" --script "$PWD/tools/check_motion.gd"
```

Godot 4.7.2、Dummy、44.1 kHz 下，监听者朝声源移动 10 m/s，声源迎面移动 12 m/s，实测目标倍速 1.0664653。将声源从右侧 1 m 传送到左侧 3 m 并清空双方速度后，倍速恢复至 1，关闭探针后得到空字典。
