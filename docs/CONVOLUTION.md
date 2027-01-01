# 为环境返回加载自有脉冲响应

`AudioManager.add_convolution_reverb(bus, ir, channels, sample_rate)` 接受已解码的 `PackedFloat32Array`。使用具有授权且已重采样到设备频率的单声道或立体声响应。传入的是交错 PCM，1–131072 帧，所有值有限、在 ±16 以内，不可整段全零。不要把 WAV 文件头或压缩字节直接转成浮点数。

```gdscript
func install_room(ir: PackedFloat32Array, channels: int, rate: int) -> int:
    if rate != int(AudioServer.get_mix_rate()) or not AudioManager.create_bus("Wet", "Master"):
        return -1
    if not AudioManager.set_bus_latency_compensation("Master", 256):
        return -1
    return AudioManager.add_convolution_reverb("Wet", ir, channels, rate)
```

在加载阶段调用。成功返回效果索引，失败返回 −1。返回后可释放原数组。输入左右取均值，返回为纯湿声。用 `set_environments` 的返回总线或 `set_bus_send` 接入声音。要停止新输入并保留尾声，淡出发送。用 `set_bus_effect_bypass("Wet", index, true, 5.0)` 切到直通会在返回总线上听到原声。

分区算法在 48 kHz 下延迟 256 帧（5.33 ms）。补偿预算需覆盖组内最长串联处理延迟，IR 自身的前导静音保留。满长双声道实例约 3.03 MiB，短回调建议先验证峰值耗时。

构建插件并导入 Demo 后，在仓库根目录执行以下命令。脚本在 `user://` 临时写入一段循环正弦波，加载后立即删除。每周期 64 帧，每个完整混音块都有相同的峰值。测试使用左右声道各 0.25 的单帧脉冲，检查非法输入、效果索引、湿声、旁路和恢复。

```sh
godot --headless --audio-driver Dummy --path demo --max-fps 120 --quit-after 800 --script "$PWD/tools/check_convolution.gd"
```

检查日志含 `[CONVOLUTION] PASS`。Godot 4.7.2、Dummy 44.1 kHz，主线程上限设为 30、60、120 帧时均测得湿声峰值 0.0625、旁路 0.25、恢复 0.0625。两次湿声与旁路的比值都必须与 0.25 相差小于 0.001。原脚步声测试在低帧率下会漏采瞬态，30 和 60 帧时曾测到旁路峰值 0.0601，120 帧时为 0.1087。逐样本时延、声道和尾音由核心自动测试核对。
