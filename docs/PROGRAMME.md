# 离线检查完整节目的响度与真峰值

`AudioManager.analyze_programme(pcm, sample_rate, channels)` 接受完整的交错浮点 PCM。传入 `PackedFloat32Array`，单声道或左右立体声，采样率 8000–384000 Hz。无需启动播放。该方法在调用线程一次处理整个数组，适合离线工具，请勿在每帧更新或音频回调中调用。空输入、非有限样本、声道不齐或无效参数返回空字典。

```gdscript
func inspect(stereo: PackedFloat32Array) -> void:
    var m := AudioManager.analyze_programme(stereo, 48000, 2)
    if m.is_empty():
        push_error("无效 PCM")
        return
    print("真峰值 %.2f dBTP" % m.true_peak_dbtp)
    if m.gated_windows > 0:
        print("综合响度 %.2f LUFS" % m.integrated_lufs)
```

`windows` 为完整的 400 ms 窗数量，步长 100 ms。`absolute_windows` 统计 K 加权响度高于 −70 LUFS 的窗口。`gated_windows` 再剔除低于或等于首轮平均功率 1/10 的窗口。零个窗口通过时 `integrated_lufs` 为 −120，跳过响度归一化。`true_peak` 是原采样与插值之间的最大绝对幅度，`true_peak_dbtp` 是其分贝值，下限 −120。四倍插值峰值估计包括结尾，短于 400 ms 的片段也能读取峰值。

在已构建扩展的适配器仓库根目录执行，无需添加演示场景。

```sh
godot --headless --audio-driver Dummy --path demo --script "$PWD/tools/check_programme.gd"
```

48 kHz 三段正弦，窗口数依次为 27、20、10，实测 −23.7093 LUFS、−20 dBTP。两帧短片 `[1.0, 1.0]` 的真峰值为 +2.0368 dBTP。
