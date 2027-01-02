# Godot 4 集成指南

Kokoro 将 Godot 作为第一个官方宿主，但核心运行时完全独立。Godot 侧只负责场景、输入、节点生命周期与 `AudioServer` 输出回调；音频事件、Voice、Mixer、DSP 与空间化都在 Rust Runtime 内完成。

本指南使用 0.7.0 接口。请配套更新[插件和 Demo](https://github.com/xmimu/kokoro-godot/releases/tag/v0.7.0)、脚本与资源。已发布的 0.6.1 对应[当时的接入指南](https://github.com/xmimu/kokoro-godot/blob/v0.6.1/docs/GODOT.md)。

---

## 1. 环境要求

- **Godot 4.5 或更高**（扩展按 `api-4-5` 生成，`.gdextension` 中 `compatibility_minimum = 4.5`）
- **Rust 1.94+**（Windows 使用 1.96.0 构建，1.94.1 全目标检查）
- 平台：macOS / Linux / Windows（Rust 侧生成 cdylib/so/dll）

> 历史验证：**Godot 4.7.2**（macOS）实测 `--import` 加载扩展成功，Dummy 和 CoreAudio（192000 Hz）下的 `--smoke-test` 均为 `[SMOKE] RESULT: PASS`。详见第 6 节。

> 2026-12-29，核心 `7e55d82`，**Windows x86_64 / Godot 4.8.stable.official.6b1d9928d / Rust 1.96.0 Release**。仓库 Demo 和本地插件包解压后的干净工程均通过导入，Dummy 与 WASAPI 各两次 PASS、退出码 0。四次均为 44100 Hz，`dropped_commands`、`dropped_notifications`、`stream_underruns` 均为 0，未出现退出泄漏警告。WASAPI 实际启用 `IAudioClient3`，双声道、441 帧周期。故意让 Dummy 期望 WASAPI 时，测试按预期报错并退出 1。

> 2026-12-29，核心 `cefaeec`（本地联调），Windows x64 / Godot 4.8 / Rust 1.96.0 Release。仓库 Demo 和预写扩展清单的无缓存副本各通过导入、Dummy 和 WASAPI，四次冒烟均为 44100 Hz，丢命令、丢通知和流欠载均为 0。实测 WASAPI 使用 IAudioClient3、441 帧周期。另在 Dummy 下模拟 T 键，读回四条 JSONL，A 在目标帧 17580 起播，B 在帧 12288 已因 `Conditions` 被拒绝，仍保留目标帧 17580。

Windows PowerShell 复现命令（仓库根目录；本机 Godot 位于 `D:/Godot/`；核心仍仅在本地时先按[迁移说明](MIGRATION.md#依赖变化)准备依赖）：

```powershell
./tools/build.ps1 -Release
$godot = 'D:/Godot/Godot_v4.8-stable_win64_console.exe'
& $godot --headless --path demo --import
if ($LASTEXITCODE -ne 0) { throw "Godot import failed: $LASTEXITCODE" }
foreach ($driver in 'Dummy', 'WASAPI') {
    $log = & $godot --display-driver headless --audio-driver $driver --verbose --path demo --max-fps 60 --quit-after 900 -- --smoke-test "--expect-audio-driver=$driver" 2>&1
    $exitCode = $LASTEXITCODE
    $log
    if ($exitCode -ne 0 -or !($log -match '\[SMOKE\] RESULT: PASS')) { throw "Godot $driver failed: $exitCode" }
}
```

验收同时检查日志中存在 `[SMOKE] RESULT: PASS` 和退出码 0；`--quit-after` 仅用于限制异常运行时长。可选参数 `--expect-audio-driver=` 与 `AudioServer.get_driver_name()` 比对，避免驱动回退造成误判。`--smoke-test`、`--space-test` 和 `--scene-test` 将 Godot 输出总线设为 −60 dB，Kokoro 的 Master 电平在该衰减之前读取。正常 Demo 和系统音量不受影响。

---

## 2. 构建与安装 GDExtension

### 方式 A：使用 Demo 工程

```bash
# 仓库根目录执行
./tools/build.sh

# 然后用 Godot 4.5+ 打开：
# demo/project.godot
```

Windows PowerShell 使用 `./tools/build.ps1`（默认 Debug，指定 `-Release` 可构建 Release）。`build.sh` 默认构建 Release。两种脚本都会把动态库输出到可分发目录 `addons/kokoro/bin/`，并同步到 `demo/addons/kokoro/`：

> Godot 只能访问项目根 `demo/` 下的 `res://` 资源，不能直接引用仓库根部的 `addons/kokoro/`。因此构建脚本会把根 `addons/kokoro/` 复制同步到 `demo/addons/kokoro/`；该目录是生成目录，不提交 Git。修改插件时请修改根 `addons/kokoro/`，然后重新运行构建脚本同步。

| 平台 | 输出文件 |
| --- | --- |
| macOS | `libkokoro_godot.dylib` |
| Linux | `libkokoro_godot.so` |
| Windows | `kokoro_godot.dll` |

**首次无界面导入**：Godot 4.8 在 Windows 上首次扫描 Demo 时才发现 GDExtension，立即退出的 `--import` 可能返回 1。上述脚本在 `demo/.godot/extension_list.cfg` 缺失、为空或不包含 `res://addons/kokoro/kokoro.gdextension` 时追加该路径，保留清单中的其他插件。重复构建不会再次添加同一行。清理 `.godot/` 后请重新运行构建脚本，再执行导入。该清单由 Godot 管理，无需提交到版本库。

本轮额外测试中，未预写清单的干净副本首次 `--import` 返回 `0xC0000005`，自动生成清单后再次导入成功。另一份全新副本按脚本预写清单后首次导入即成功。未确定该异常的底层原因。

### 方式 B：手动构建

```bash
cargo build --release -p kokoro-godot
```

把以下文件放入你的 Godot 工程：

1. 动态库放入 `res://addons/kokoro/bin/`（或在 `.gdextension` 中改成实际路径）
2. 复制 `addons/kokoro/kokoro.gdextension` 到工程的 `addons/kokoro/` 目录（按需修改平台路径）
3. 创建 Autoload 脚本（见下）
4. 默认构建含 [Viking v2 T](#内置-viking-v2-t) 数据。保留 `addons/kokoro/THIRD_PARTY_NOTICES.txt`，并在产品中显示完整署名

`kokoro.gdextension` 内容：

```ini
[configuration]
entry_symbol = "gdext_rust_init"
compatibility_minimum = 4.5
reloadable = true

[libraries]
macos.debug = "res://addons/kokoro/bin/libkokoro_godot.dylib"
macos.release = "res://addons/kokoro/bin/libkokoro_godot.dylib"
windows.debug.x86_64 = "res://addons/kokoro/bin/kokoro_godot.dll"
windows.release.x86_64 = "res://addons/kokoro/bin/kokoro_godot.dll"
linux.debug.x86_64 = "res://addons/kokoro/bin/libkokoro_godot.so"
linux.release.x86_64 = "res://addons/kokoro/bin/libkokoro_godot.so"
```

---

## 3. 设置 Autoload

`KokoroAudioManager` 是一个 `Node` 类；Godot 的 Autoload 需要一个脚本或场景，因此创建或复制 `res://addons/kokoro/audio_manager.gd`（仓库根目录 `addons/kokoro/` 已提供）：

```gdscript
extends KokoroAudioManager
```

在 **Project → Project Settings → Globals → Autoload** 中添加：

```ini
[autoload]
AudioManager="*res://addons/kokoro/audio_manager.gd"
```

Autoload 名称必须是 `AudioManager`（`KokoroAudioEmitter3D` / `KokoroAudioListener3D` 通过 `/root/AudioManager` 查找管理器）。

`KokoroAudioManager._ready()` 自动调用 `start()`。

1. 读取 `AudioServer.get_mix_rate()`，无效时回退到 48 kHz。输出为立体声，内部块最多 512 帧。
2. 创建 Kokoro 引擎，默认提供 128 个真实声部、64 条总线、256 个发声器和 1,024 个命令槽。
3. 一次性注册导出的 `events` 和 `banks`。资源缺失或校验失败时，`start()` 返回 `false`，`stats()` 返回空字典。修正资源后可以直接重试。
4. 创建内部播放器并接入全局输出流。

需要在同一进程中隔离测试时，可在旧场景的发声节点全部退出后调用 `AudioManager.shutdown()`。在下一批发声节点进入树之前调用 `AudioManager.start() -> bool`。管理器必须已在树中，运行中重复调用会保持当前状态。新引擎只重新加载导出的资源，运行时注册的事件、效果、对象和调度需要重新建立。请丢弃旧句柄，新引擎可能复用相同的数值。普通游戏若需跨场景续播，保持 Autoload 运行即可。

---

## 4. 事件配置

### 4.1 在 GDScript 中创建（Demo 方式）

```gdscript
func _ready() -> void:
    var manager: KokoroAudioManager = get_node("/root/AudioManager")
    var event := AudioEvent.new()
    event.event_name = "SFX.Shoot"
    event.clips = PackedStringArray(["res://audio/shoot_01.wav", "res://audio/shoot_02.wav"])
    event.bus = "SFX"
    event.volume = 0.9
    event.pitch = 1.0
    event.selection_mode = 1          # 0 Single / 1 Random / 2 WeightedRandom / 3 Sequential / 4 Shuffle
    event.clip_weights = PackedFloat32Array([0.5, 0.5])
    event.max_instances = 4
    event.steal_oldest = true
    event.volume_randomization = 0.15
    event.pitch_randomization = 1.5
    event.fade_in_ms = 5.0
    event.fade_out_ms = 40.0
    manager.add_event(event)
```

`add_event(event)` 立即注册一个事件，返回 `bool`，同路径同模式复用缓存。若已缓存路径的 `streaming` 模式不同，注册返回 `false` 并保留原缓存。需要换模式时请显式重载或换用其他路径。它不会自动把资源追加到导出的 `events` 数组。

### 4.2 在编辑器中配置资源

- `AudioEvent` 与 `AudioBank` 是导出 `Resource` 类型；在 Godot 中创建对应资源并填充属性。
- 把事件资源加入 `KokoroAudioManager` 节点的导出属性：
  - `events: Array[AudioEvent]`
  - `banks: Array[AudioBank]`
- 场景加载时 `KokoroAudioManager._ready()` 会自动加载它们。
- `AudioManager.reload_events()` 重读导出的 `events` 和 `banks`，包括相同路径的新字节。**检查返回值**：`false` 表示素材与事件整批未发布。已按需创建的 Bus 会保留，未列出的旧事件仍已注册。读取和解码在调用侧执行，大批量重载建议安排在加载场景中。
- 同名替换保留事件 ID、并发组与已有冷却记录，重新开始选片序列。存量 Voice 继续使用旧定义和旧素材。重复事件名、损坏 Clip、同键模式冲突或并行数组长度不匹配都会阻止整批提交。每 Clip 的可选数组留空或与 `clips` 对齐；选择器条件按原始 Clip 索引关联，参数映射按名称驱动属性。
- Emitter 节点退出时释放 ID；队列满时 Manager 在后续帧重试。Bus 创建失败会终止当前操作，不会回退修改 Master。

> 提示：GDExtension 自定义 Resource 在编辑器中可能没有自定义 Inspector 和类型下拉；若无法直接创建，可先用 GDScript `AudioEvent.new()` 创建并通过 `ResourceSaver.save()` 保存，或等待[路线图](https://github.com/xmimu/kokoro/blob/main/docs/ROADMAP.md)中的 Editor 插件。

#### Bank 预检

```gdscript
var bank := AudioBank.new()
bank.events.append(step_event)  # 已构造的 AudioEvent
var issues := AudioManager.validate_bank(bank)
for row in issues:
    print(row.severity, " ", row.get("event", ""), " clip=", row.get("clip", -1),
        " ", row.field, ": ", row.reason, " — ", row.suggestion)
```

`validate_bank(bank)` 在 Manager 就绪后同步执行，返回 `Array[Dictionary]`，空数组表示未发现问题。每条有 `severity`、`field`、`reason`、`suggestion`，适用时包含 `event_index`、`event`、`resource`（动态资源可为空）、`clip`、`asset`。索引从 0 开始，前一片读取失败仍保留后一片的原始位置。并发上限收紧为 `warning`；其他错误为 `error`。空资源槽、缺文件、并行数组错位、非法模式、同名事件和核心定义错误可在一次调用中定位。

预检按重载方式读取传入 Bank 的文件，以当前引擎采样率检查 `[start,end)`，支持流式循环。预检不创建 Bus、不发布事件或素材；新 Bus 只按不同名称核对容量。`reload_events()` 仍会重新读取导出的全部资源并检查最终批次，可能遇到其他 Bank 的冲突。流式素材只探测元数据，完整解码和预计流负载请在核心仓库运行 `audio_check --batch`。大批量预检建议安排在加载界面。

### 4.3 `AudioEvent` 属性表

| 属性 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `event_name` | `String` | `""` | 唯一事件名，例如 `SFX.Gun.Fire`；为空时注册失败 |
| `clips` | `PackedStringArray` | 空 | 音频文件路径（`res://` / `user://`），支持 WAV / OGG / FLAC |
| `bus` | `String` | `"Master"` | 目标 Bus 名称；空或 `"Master"` 使用主总线；不存在的 Bus 会按需创建 |
| `volume` | `float` | `1.0` | 事件线性音量 |
| `pitch` | `float` | `1.0` | 事件音高 |
| `looping` | `bool` | `false` | 循环播放 |
| `selection_mode` | `int` | `1` | `0=Single`，`1=Random`，`2=WeightedRandom`，`3=Sequential`，`4=Shuffle` |
| `clip_weights` | `PackedFloat32Array` | 空 | WeightedRandom 权重；缺省为 1.0 |
| `priority` | `int` | `128` | 0–255，越高越不容易被抢占 |
| `max_instances` | `int` | `0` | 最大并发实例；`0` 不限 |
| `steal_oldest` | `bool` | `false` | 到达并发上限时抢占最老实例（否则拒绝） |
| `spatial` | `bool` | `false` | 启用 3D 空间化（需要播放时提供位置或 Emitter） |
| `spatial_profile` | `int` | `0` | [事件与声部的空间档位](#事件与声部的空间档位)，在 Inspector 下拉菜单选择 |
| `min_distance` | `float` | `1.0` | 衰减起始距离 |
| `max_distance` | `float` | `100.0` | 最大距离（超过后静音） |
| `rolloff` | `float` | `1.0` | Inverse/Exponential 的衰减系数 |
| `attenuation_model` | `int` | `0` | `0=InverseDistance`，`1=Linear`，`2=Exponential`，`3=None`，`4=Curve` |
| `attenuation_curve` | `PackedVector2Array` | 空 | 模型 4 的归一化距离、增益对。最多 6 个内部节点，距离严格递增且在 (0,1)，增益 0..1。隐含两端 (0,1) 和 (1,0) |
| `fade_in_ms` | `float` | `0.0` | 淡入时间 |
| `fade_out_ms` | `float` | `5.0` | 停止时的默认淡出时间 |
| `volume_randomization` | `float` | `0.0` | 音量随机化 `[0,1]`，因子 ∈ `[1-r, 1+r]` |
| `pitch_randomization` | `float` | `0.0` | 音高随机化半音范围 ±r |
| `selector_requirements` | `Array[KokoroSelectorRequirement]` | 空 | 每项包含 `clip_index`（从 0 起）、`name`、`value`、`scope`，同一 Clip 可有多条条件 |
| `parameter_mappings` | `Array[KokoroParameterMapping]` | 空 | 通过 `parameter`、`target`、`input_range`、`output_range` 和曲线控制声部属性 |
| `streaming` | `bool` | `false` | 为 `true` 时通过 `load_asset_bytes_streaming` 加载 Clip（后台解码 + 环形缓冲；适合音乐/长音频）。支持 `seek_voice` 与 Clip 循环区域。 |
| `cooldown_ms` | `float` | `0.0` | 同一 Event 两次成功播放之间的最小间隔（ms） |
| `clip_loop_start_frames` | `PackedInt32Array` | 空 | 按 Clip 对齐的循环起点（帧，0 表示素材开头）；解码与 Streaming 资产均生效 |
| `clip_loop_end_frames` | `PackedInt32Array` | 空 | 按 Clip 对齐的循环终点（帧，`<=0` 表示素材结尾）；解码与 Streaming 资产均生效 |
| `voice_group` | `int` | `-1` | 可选 Voice Management 组 ID（`-1` 表示不分组），与 Manager 的组预算对应 |
| `below_threshold_policy` | `int` | `3` | 阈值不足策略：0 ContinueToPlay，1 Kill，2 Virtualize，3 KillIfFiniteElseVirtual |
| `over_limit_policy` | `int` | `3` | 超预算策略：1 Kill，2 Virtualize，3 KillIfFiniteElseVirtual |
| `on_realize_policy` | `int` | `-1` | 恢复位置：-1 自动（循环 Restart/流式 Resume/有限 PlayFromElapsedTime），0 Restart，1 Resume，2 PlayFromElapsedTime |
| `max_virtual_ms` | `float` | `0.0` | 有限音虚拟超时（毫秒，`<=0` 表示无超时；Restart/Resume 有限虚拟化必须为正） |

### 4.4 音频文件与导出

- 文件通过 `FileAccess::file_exists` / `FileAccess::get_file_as_bytes` 读取，因此 `res://` 与 `user://` 都可用。
- **关键**：Godot 默认会把 `.wav/.ogg/.flac` 作为 Resource 导入；导出时 PCK 中只有导入后的 `.sample`，不会有原始音频文件，仅配置 `include_filter="*.wav"` 不足以把原文件打进 PCK。
- 解决方法：在 Godot 中选中每个音频文件 → **Import 面板 → Import As → `Keep File (exported as is)`** → 点击 **Reimport**（对应 `.import` 文件中 `importer="keep"`）。这样导出时会原样打包原始音频，`FileAccess` 才能读取。Demo 的 `demo/audio/*.wav.import` 已设置为 `importer="keep"`。
- macOS 预设导出原始 WAV、合成测试 Bank 和插件第三方声明，bundle id 为 `com.kokoro.demo`。
- `project.godot` 已启用 `rendering/textures/vram_compression/import_etc2_astc=true`；Godot 4.7.2 对 universal / arm64 macOS 导出要求该设置，否则导出会报配置错误。
- 若使用普通 Import（不是 Keep File）并且仍想让 Kokoro 读取原始文件，需要改用导出插件把原始文件加入 PCK，或把音频放到不参与导入的扩展名/目录中；0.1 Demo 直接采用 Keep File 方案。

---

## 5. GDScript API

### `AudioManager`（`/root/AudioManager`）

#### Voice 管理（0.4 opt-in）

`max_effect_memory_bytes` 控制声部效果与双耳处理的常驻内存上限，无论是否启用声部管理都生效。0 使用默认的 16 MiB，负值会让启动失败。运行时通过 `voice_management_config().resident_effect_bytes_max` 查询本次启动实际应用的字节数。修改属性需在 `shutdown()` 后重新 `start()` 才会生效。

Manager 导出属性 `voice_management_enabled`（默认 `false`）、`max_logical_voices`、`virtualize_below_db`、`realize_above_db`、`virtualize_fade_ms`、`realize_fade_ms`、`evaluation_interval_ms`，以及用于组预算的并行数组 `voice_group_ids`、`voice_group_max_real`、`voice_group_reserved_real`、`voice_group_radii`、`voice_group_max_within_radius`。启用后创建引擎使用 `create_engine_with_voice_management`；`AudioEvent.voice_group` 把事件加入对应组，半径规则按同组声源世界坐标计算并在每条声源的半径边界内限制真实槽数量。

```gdscript
manager.voice_management_enabled = true
manager.max_logical_voices = 256
manager.voice_group_ids = PackedInt32Array([7])
manager.voice_group_max_real = PackedInt32Array([2])
manager.voice_group_radii = PackedFloat32Array([8.0])
manager.voice_group_max_within_radius = PackedInt32Array([2])

var handle := manager.play_event_at("SFX.Garden", Vector3(1, 0, -2))
manager.virtualize_voice(handle)   # 显式降级，仍强制真实/组/半径硬上限
manager.realize_voice(handle)      # 恢复正常恢复策略
manager.set_voice_virtual(handle, true)

var config: Dictionary = manager.voice_management_config()
var stats: Dictionary = manager.stats()
# stats 额外包含 real_voices / virtual_voices / peak_real_voices / peak_virtual_voices /
# virtualizations / realizations / radius_checks / radius_deferred /
# radius_bucket_overflows / source_frames_read / rendered_voice_blocks / dsp_calls /
# resident_effect_bytes / paused_voices / draining_voices / preparing_streams
```

Demo 通过 `demo/demo_audio_manager.gd` 在 Autoload `_enter_tree()` 中启用 Voice 管理（`max_logical_voices=256`，组 7 `max_real=2 / radius=8 / max_within_radius=2`），插件本身的默认仍为关闭。Demo 的 `F6` 声部管理场景中，`V` 切换背景声循环的强制虚拟化/恢复，F10 面板的 `G` 在半径邻域内播放 3 条 `SFX.Garden` 观察组与半径限制；HUD 与 `smoke_test.gd` 覆盖配置查询、诊断字段、虚拟/恢复与半径组。


#### 播放控制

```gdscript
var voice: int = AudioManager.play_event("SFX.Shoot")
var voice2: int = AudioManager.play_event_at("SFX.Shoot", Vector3(3, 0, 0))
var voice3: int = AudioManager.play_event_from_emitter("SFX.Spatial", emitter_id)

AudioManager.set_voice_volume(voice, 0.8)
AudioManager.set_voice_pitch(voice, 1.2)
AudioManager.set_voice_position(voice, Vector3(1, 0, 0))
AudioManager.pause(voice)

# Sample-accurate scheduling / streaming seek
var beat_voice: int = AudioManager.schedule_event("SFX.Shoot", 48000)
AudioManager.seek_voice(music_voice, 12.5)

# Per-voice effects
AudioManager.add_voice_gain_effect(music_voice, 0.8)
AudioManager.add_voice_lowpass_effect(music_voice, 6000.0, 0.7)
AudioManager.add_voice_reverb_effect(music_voice, 0.4, 0.5, 0.15, 1.0, 1.0)
AudioManager.resume(voice)
AudioManager.stop(voice)                     # 事件默认淡出
AudioManager.stop_with_fade(voice, 150.0)    # 自定义淡出 ms
AudioManager.stop_all()
```

返回 `0` 表示失败（事件不存在、队列满、Emitter 无效等），错误会通过 `godot_error` 打印。

#### Bus 与效果器

```gdscript
AudioManager.set_bus_volume("Music", 0.6)
AudioManager.set_bus_mute("Music", true)
AudioManager.set_bus_solo("SFX", true)

# Parameter / Selector (global parameter systems)
AudioManager.set_parameter("MusicEnergy", 0.75)
AudioManager.set_selector("Surface", "Metal")
AudioManager.set_selector("Gameplay", "Combat")

AudioManager.add_limiter_effect("Master", 0.95)
AudioManager.add_compressor_effect("Master", -14.0, 3.0, 8.0, 150.0)
AudioManager.add_lowpass_effect("SFX", 6000.0, 0.7)
AudioManager.add_highpass_effect("Voice", 120.0, 0.7)
AudioManager.add_reverb_effect("Reverb", 0.45, 0.6, 0.18, 1.0, 1.0)
AudioManager.set_bus_send("SFX", "Reverb", 0.25)
AudioManager.add_delay_effect("Music", 160.0, 0.2, 0.12)
AudioManager.add_chorus_effect("Music", 0.4, 3.0, 14.0, 0.2)
AudioManager.add_gain_effect("UI", 0.8)

# Runtime parameter automation (for example, change delay mix while playing)
AudioManager.set_bus_effect_param("Music", "delay", "mix", 0.15)

# Snapshots (bus volumes/mute/solo and send gains)
AudioManager.save_snapshot("Gameplay")
AudioManager.apply_snapshot("Gameplay")
AudioManager.remove_snapshot("Gameplay")
```

Bus 名称未注册时会自动创建（以 Master 为父 Bus）。`set_bus_effect_param` 的效果名与参数名对应 `AudioEffect::name` / `set_param`（见[核心 API 文档](https://github.com/xmimu/kokoro/blob/7e55d8229e6109036a9cc03b681cecc22c9a2423/docs/API.md)的 DSP 表）。

#### 3D 空间

```gdscript
# 手动控制 Listener
AudioManager.set_listener(
    camera.global_position,
    -camera.global_transform.basis.z,
    camera.global_transform.basis.y
)

# Emitter
var emitter_id: int = AudioManager.create_emitter()
AudioManager.set_emitter_position(emitter_id, Vector3(5, 0, -2))
AudioManager.play_event_from_emitter("SFX.Spatial", emitter_id)
```

推荐直接使用 `KokoroAudioListener3D` 与 `KokoroAudioEmitter3D` 节点，自动完成上述更新。

#### 调试与统计

```gdscript
var stats: Dictionary = AudioManager.stats()
print(stats["active_voices"], stats["peak_voices"], stats["master_peak"])
print(AudioManager.audio_time_seconds())
```

`stats()` 字典字段：`active_voices`、`peak_voices`、`total_plays`、`completed_voices`、`stolen_voices`、`rejected_plays`、`dropped_commands`、`commands_processed`、`sample_position`、`audio_time_seconds`、`master_peak`。

#### 资源与事件管理

```gdscript
AudioManager.add_event(event_resource)   # 立即注册
AudioManager.reload_events()             # 重新加载导出的 events / banks
AudioManager.shutdown()                  # 停止全局流并释放引擎（退出前可选）
```

导出属性：`events`、`banks`。

### `KokoroAudioEmitter3D`（Node3D）

- 每次 `_enter_tree()` 都向 `AudioManager` 申请发声器 ID 并同步当前位置。节点出树时释放 ID。对象池复用后请重新读取 `get_emitter_id()`。
- `_process` 每帧同步位置和 `velocity`，尚未取得 ID 时会重试。
- `play_event(name: String) -> int`：在该 Emitter 位置播放事件。
- `get_emitter_id() -> int`。

```gdscript
# 场景中挂载 KokoroAudioEmitter3D 后
func _on_shoot() -> void:
    $KokoroAudioEmitter3D.play_event("SFX.Spatial")
```

### `KokoroAudioListener3D`（Node3D）

- `_ready()` 激活并在 `_process` 更新 Listener。
- 自动读取 `global_transform`：
  - `position = origin`
  - `forward = -basis.col_c()`（Godot `-Z` 前向）
  - `up = basis.col_b()`
- `set_active(active: bool)` 可开关。
- 0.1 只有一个 Listener；多个 Listener 节点时最后更新者生效，请只启用一个。

---

## 6. Demo 说明与实机验收

工程位置：`demo/`

```bash
./tools/build.sh
# Godot 4.5+ 打开 demo/project.godot
```

### 共享总音量

菜单和九个场景共用一份音量设置。在菜单和 F10 面板拖动滑条，或随时按减号 / 加号调节，每次 5 个百分点。F5 捕获鼠标时按 Tab 释放，也可以直接用键盘。首次为 60%，0% 时只静音输出，声部、时钟和电平表继续运行。停止调整约 300 ms 后写入 `user://demo-volume.cfg`，关闭时也会保存未写入的值。自动场景、压力和冒烟测试跳过用户偏好并保留独立的输出衰减。

滑条控制当前 Demo 的 Godot Master 输出，线性增益为百分比的小数值平方，60% 对应约 −8.87 dB。Kokoro 的总线表、LUFS、真峰值、侧链和限幅器均位于这一控制之前。F8 的 V 只控制 Music 总线，快照和切换场景不会重置全局滑条。

### 选择测试场景

运行 `godot --path demo` 进入静音[主菜单](../demo/main.tscn)。点击卡片或按数字键 `1–9` 进入 [3D 场景](../demo/spaces/)。场景内用 WASD / 方向键自由移动，按 `F1–F9` 切换，`Esc` 返回菜单。媒体键键盘可能需要同时按 Fn。每个场景可反复试听，左上说明声音变化，右上显示参数、声部或起播信息。

| 场景 | 在 3D 空间里试听 | 对应的 Kokoro 功能 |
| --- | --- | --- |
| [F1 海岸](../demo/spaces/beach.gd) | 靠近岸边听海浪渐强，空格朝最近的靶子开火。M 静音海浪，R 重播 | 流式循环、`MusicEnergy`、随机选片。枪声编号取自实际起播的 `asset_id` |
| [F2 林地](../demo/spaces/orbit.gd) | 戴耳机听飞行器绕行。P 悬停，移动听者，空格听单次定位音，B 切换双耳 | 独立的听者和发声器。前方固定为屏幕上方，显示相对方位角和仰角 |
| [F3 栈桥](../demo/spaces/bridge.gd) | D 从左岸过桥，Shift 跑步，空格只换一步，B 启停同伴 | 对象 Selector、Speed 参数和实例覆盖。观察 A、B 各自的起播编号 |
| [F4 码头](../demo/spaces/lagoon.gd) | 离开码头下水，空格开火，回岸上再试。E 切换侧链 | `Depth` 驱动低通、混响发送和增益。对比闪避、压缩与旁路 |
| [F5 回声站](../demo/spaces/station.gd) | 第一人称。点击捕获鼠标，Tab 释放。E 门，M 材质，空格开枪，R 电台，B 环境反射，V 汽车 | 门户、射线遮挡、混响和多普勒。电台进入时自动播放 |
| [F6 营地](../demo/spaces/camp.gd) | 空格熄灭或重燃黄圈中的火堆，V 切换海浪虚拟化 | 三个火堆共用两个实声名额。每个标签由声部通知更新，总数包含海浪 |
| [F7 灯塔](../demo/spaces/lighthouse.gd) | 在扇形声束内外走动。空格停转，E 切指向，T 切空气吸收 | 观察离轴角度和距离。关闭普通距离衰减，单独听高频损耗 |
| [F8 海滩](../demo/spaces/patrol.gd) | 靠近巡逻机，空格开火。P 暂停和继续，V 调背景音量，B 切限幅 | 红圈内距离决定战斗快照权重，暂停快照暂时覆盖战斗层 |
| [F9 夜航](../demo/spaces/flight.gd) | 左右飞行，Shift 加速，E 切鼓组，空格加铃音 | 位置预约小节换段，速度控制分轨混合，铃音对齐拍点，灯光跟随实际音乐时钟 |

3D 中按 `L` 停止全部声音，再按恢复。按 `F10` 切换到参数面板，保留当前 Kokoro 会话。面板提供独立的固定听音位置、手动控制和诊断。F2、F3、F7 切换到各自的对照位置，返回后继续跟随角色。回到 3D 后，地面、水深、战斗混音和鼓组等重新由角色状态驱动。

### F10 参数面板

以下按键在面板中生效。进入面板时可能已有循环在播放，按 `L` 可先停止。F10 或右上角按钮回到 3D。

| 菜单键 / 快捷键 | 独立场景 | 操作 |
| --- | --- | --- |
| 1 / F1 | [流式播放](../demo/scenes/playback.tscn) | `R` 播放或从头重播流式循环，`Space` 播放随机音效，`M` 静音或恢复背景总线，`E` 切换自动增益 |
| 2 / F2 | [空间定位](../demo/scenes/spatial.tscn) | `F` 单次、`R` 连续试听流水，`T` 切换水平、纵向和随机球面，`P` 暂停或恢复移动。`B` 启用 Viking v2 T（44.1 / 48 kHz，其他采样率回退到参数模型），`H` 关闭双耳或开启参数模型 |
| 3 / F3 | [对象与实例](../demo/scenes/objects.tscn) | 点机器人或按 1 / 2 单听。空格依次播放左右脚步，3 改 A 的地面，6 临时换一步，4 变速，5 启停连走。其余操作见[脚步对照](#f3-脚步对照) |
| 4 / F4 | [动态混音](../demo/scenes/mix.tscn) | `R` 播放海浪，`Space` 触发音效，`D` 切换闪避、压缩、旁路，`P` 切换峰值或 RMS 检测，`U` 设置或清除水下参数 `Depth` |
| 5 / F5 | [回声站](../demo/scenes/propagation.tscn) | WASD 行走，点击捕获鼠标，Tab 释放。R 启停电台、E 开关门、M 换材质、空格开枪、B 切换环境反射，V 让汽车驶过。 |
| 6 / F6 | [声部管理](../demo/scenes/voices.tscn) | `R` 播放海浪，`V` 强制虚拟化或恢复，`G` 开关三个相邻的 Garden 循环，观察半径限制和实声数 |
| 7 / F7 | [指向与空气吸收](../demo/scenes/emission.tscn) | `R` 循环，`T` 在 0–180° 间按 45° 旋转，`D` 在定向和全向间切换，`A` 开关空气吸收，`M` 在 5、10、20 米间切换 |
| 8 / F8 | [战斗与暂停](../demo/scenes/snapshots.tscn) | R 播放，空格开火，A 切战斗混音，P 叠加或撤销暂停混音，W 调战斗权重，V 调玩家背景音量，B 旁路或恢复主输出真峰值限幅器。观察分轨和主输出响度、真峰值 |
| 9 / F9 | [交互音乐](../demo/scenes/score.tscn) | 自动播放《夜航》。推子调节合成器和鼓组，E 开关鼓组，Q 按小节换段，J 按拍插入铃音，G 启停整组。详见[音乐与容器](#音乐与容器) |

各场景按 `L` 停止全部声音。菜单和测试场景都能按 `C` 查看完整 HRTF 署名、音乐及音效来源，弹窗可滚动、复制。弹窗打开时按 `C` 或 `Esc` 先关闭弹窗。播放、混音和声部场景中的两排柱形图采样自 Music、SFX 总线的峰值表，数值为当前峰值。

可以在编辑器中单独运行表中任意场景，也可从命令行直达，例如 `godot --path demo res://scenes/propagation.tscn`。[场景基类](../demo/scripts/test_scene.gd) 在发声节点就绪前启动引擎，退出场景时关闭。重新进入时场景内的推子、参数、追踪、声部、效果和统计都回到初始状态。[音频配置脚本](../demo/scripts/kokoro_audio_setup.gd) 按功能注册事件。只有混音场景和综合冒烟测试配置完整的效果链。

### F3 脚步对照

在 [F3](../demo/scenes/objects.gd) 的左侧栈道按住 D，A 从木板走上钢桥再到对岸。按空格只覆盖当前一步。想在固定位置对比，先让 A 站在桥上，再按 F10 和空格，依次听左侧 A 的金属板和右侧 B 的木地板。两台机器人各自持有一个音频对象，共用 `SFX.Footstep` 事件。每次落脚都产生一个新的播放实例。3D 脚下光圈、单步材质和实例编号在收到 `Started` 后更新。下表列出面板操作。

| 操作 | 留意什么 |
| --- | --- |
| 3 换 A 地面 | 在 A 上设置 `Surface`，立即踩一步。再按 1 仍然使用新地面。B 保持木地板 |
| 6 只换一步 | 连续听 A 踩两步。第一步用 `schedule_instance_with_inputs` 临时指定另一种地面。620 ms 后第二步读取 A 的地面。两个实例的录音不同，A 的设置保持不变 |
| 4 变速、5 连走 | 4 在慢走、常速、快跑之间切换并开始连走。脚本按引擎采样时钟预约每分钟 75、110 或 160 步，事件用 `Speed` 调节增益。5 开始或停止连走 |
| 7 恢复默认、8 优先级 | 7 清除 A 的地面和步速覆盖，回到全局金属板和慢走。8 调整 A 的重要性偏移，影响声部紧张时的取舍，不改变音量 |
| X 移除或重建 A | A 的脚步停止，B 自己的预约仍有效。再按 X 按原设置创建新的对象 |
| T 缺音追踪 | 两边同帧预约。B 单次使用没有录音的沙地，显示 `Rejected (Conditions)`。按 2 可以听到 B 仍然踩在木地板上。控制台给出 JSONL 路径 |

按 L 可停止全部播放并取消预约。自动回归同时核对独立追踪中的对象、素材 ID、两次起播的帧差和缺音原因。

### 场景切换回归

[3D 输入回归](../demo/tests/space_test.gd)使用真实的键盘按下及释放事件移动听者，核对九个场景、面板切换、停止和恢复。F5 在大厅出生点关闭电台，比较汽车在门前直达和两侧受遮挡时的 SFX 总线电平。随后走进走廊，检查行走不触发声音，关上薄帘后检查汽车经过时的中频透射峰值和相邻物理帧变化。F9 按音频帧验证小节、拍点和铃音结束后的双轨同步。日志应包含 `[SPACES] RESULT: PASS`。原有 `--scene-test` 直接打开参数面板，保留独立的静音起始条件。

```bash
godot --headless --path demo --max-fps 60 --quit-after 2400 -- --space-test
godot --headless --path demo --max-fps 60 --quit-after 2400 -- --scene-test
godot --display-driver headless --audio-driver CoreAudio --path demo --max-fps 60 --quit-after 2400 -- --scene-test
```

[测试脚本](../demo/tests/scene_test.gd) 通过视口发送鼠标和键盘输入，覆盖菜单、功能键、弹窗、场景内数字键、带活动声音和待执行追踪的切换、静音后重新进入、开关门、穿越三个室内区域和返回庭院、声部回收、EQ 参数与旁路、指向和空气吸收。F7 每次等待切换稳定后再取 450 ms 内的 SFX 总线峰值，对比正面、背面、全向和开启空气吸收后的 20 米输出。F9 检查双轨播放、静音时的声部保留、节拍与小节起播帧、段落预约取消及重播。检查进程正常退出且日志含 `[SCENES] RESULT: PASS`，没有脚本错误、panic 或对象泄漏。`--quit-after` 用于限制运行时长，直接强制退出活跃的播放场景会跳过正常的关闭等待。

综合验收由 [独立测试场景](../demo/tests/smoke.tscn) 运行，压力测试通过 `--hrtf-pressure` 直接调用探针。两者均不需要在菜单里选场景。

### 自动化冒烟测试

切换空间档位时，控制线程可能错过本块的命令处理。测试按音频时钟等待当前块、5 ms 交叉淡化以及一个完整的新电平块，最少等待 20 ms，再取 220 ms 内的峰值。在 CoreAudio 48 kHz、每块 512 帧时，最早从第三个完整块读数，避免用跨越切换的峰值判断新档位。

0.5 / 0.6 联动测试在独立的总线组上启用延迟补偿和 High 变速，静音干声，检查双视角、运动、低通遮挡、曲线校验、区域返回和 `Depth` 自动化。双耳模式从内置模型切换到自制合成 HRIR 后，返回路径应持续出声；清除 Parameter 后探测 Bus 峰值归零。停止后还检查实例终态及双耳池回收。

0.4.x 还检查坏 Bank 的 Clip 原始索引、空槽、并发警告、预检不创建 Bus、流式循环范围，以及 Seek 的 `StreamWaiting` / `StreamReady`、强制虚拟化和恢复原因。双角色预约用例断言 A 的 `Started` 帧等于目标帧、B 收到 `Rejected(Conditions)` 且没有素材 ID。随后静音 SFX，向 `user://` 导出并读回 `RouteMuted`，测试结束删除该临时文件。五类原因的独立 PCM 对比在核心仓库 `footstep_trace` 示例中执行。

Demo 内置 `--smoke-test` 模式，会检查引擎启动、事件注册、音频时钟推进、事件播放与统计。测试还会在 `Music.Loop` 播放期间两次重载定义：第一次应收到 `Concurrency` 拒绝通知，第二次改用 `StealOldest` 后应抢占一次且最终只保留一个 Voice。对象用例会验证两个对象各自设置 Selector/Parameter/importance、`post_event` 实例通知与 `instance_status`、实例参数覆盖与清除、清除对象覆盖后回退到全局参数、同对象重复循环实例按并发被拒绝、`stop_instance` 使实例进入 `Finished`，以及 `destroy_audio_object` 终止该对象的所有实例；同时检查 mix layer 压混/恢复与 Master 电平。命令丢失、通知溢出和流式欠载均要求为零。

```bash
# 无界面 + Dummy 音频驱动
godot --headless --path demo -- --smoke-test

# 无界面 + 真实 CoreAudio 输出（自动匹配 AudioServer 混音率）
godot --display-driver headless --audio-driver CoreAudio --path demo -- --smoke-test
```

期望输出包含：

```text
Kokoro: engine started at 44100 Hz, 2 ch
[SMOKE] RESULT: PASS
```

说明：

- 历史 Godot 4.7.2 环境实测：Dummy 44100 Hz 与 CoreAudio 192000 Hz 均 PASS；时钟推进、`total_plays`、`dropped_commands=0` 均符合预期。
- 退出前测试会调用 `AudioManager.shutdown()` 并等待 0.1s，避免 Godot 4.7 在全局 Playback 仍活跃时产生 ObjectDB 泄漏警告。
- 冒烟测试只能验证 PCM/时钟/统计；最终听感与音量平衡请人工试听确认。

### 并发关闭回归

插件构建并导入 Demo 后，在仓库根目录执行 `bash tools/check_shutdown.sh`。可用 `GODOT=/path/to/Godot` 指定程序。[独立脚本](../tools/check_shutdown.gd)只接受 Dummy 驱动，不进入发布 PCK。每次创建新的管理器，确认 64 个定位声部已在混音，再调用 `shutdown()`，共 80 次。第一轮还连续 240 帧读取内部播放器进度，并检查引擎时钟单调推进。

成功需要进程正常退出、日志含 `[SHUTDOWN] PASS iterations=80 voices=64`，并且没有 panic、借用冲突、脚本错误或对象泄漏。[检查脚本](../tools/check_shutdown.sh)会打印日志路径。Godot 可能捕获 Rust panic 后继续执行，因此只看退出码或 PASS 会漏报。

运行 `godot --headless --audio-driver Dummy --path demo --script "$PWD/tools/check_runtime.gd"` 检查资源注册失败后的重试、两种声部模式的内存上限、发声器重复进出树和门户数值类型。此脚本会故意提交一次缺失的 `MissingProbe` 资源和两次超预算的双耳申请。日志应出现对应的三条错误并以 `[RUNTIME] PASS` 结束。

### 手动验收步骤

1. 检查菜单静音。F1 在海边和岛心往返，对比海浪强度。多按几次空格，确认枪声的素材编号会变化。
2. F2 按 P 固定声源，移动到两侧并按 B 对比双耳。F10 用 T 切换球面轨迹，按 C 再按 Esc 关闭署名。
3. F3 从木板走上桥，在桥上用空格换一步，再走一步确认恢复金属声。F10 按 T 查看[缺音追踪](#f3-脚步对照)。
4. F4 在码头和水中分别开火。按 E 切换侧链模式，用 F10 观察总线电平。
5. F5 在大厅中线按 E 关门，五条射线应全命中。M 换材质，B 对比反射。开门后走进电台室，再退到庭院听尾音。转身面向公路，按 V 听车辆接近和远离。
6. F6 熄灭标有“实声”的火堆，等待“虚拟”的火堆恢复。按 V 虚拟化海浪，再按一次恢复。
7. F7 固定声束，在扇形内外走动，切换 E 和 T。F10 用 M 扩大到 20 米对比高频。
8. F8 进入红圈后按 P 暂停并恢复，听背景声回到战斗混音。离开红圈后应恢复常态。
9. F9 飞过橙线，观察小节切换，再按空格听铃音。F10 用推子单听旋律或鼓组，按 Q 预约换段，在切换前按 G 停止，确认没有延迟起播。

### 导出验证（已完成）

已在 Godot 4.7.2 + macOS 导出模板 4.7.2.stable 验证：

```bash
# 仅导出 PCK
godot --headless --path demo --export-pack "macOS" /tmp/kokoro_demo.pck

# 导出完整 macOS .app（预设名 "macOS"）
godot --headless --path demo --export-release "macOS" /tmp/kokoro_export/KokoroDemo.app

# 运行导出后的应用（无界面）做冒烟测试
"/tmp/kokoro_export/KokoroDemo.app/Contents/MacOS/Kokoro Audio Demo" --headless -- --smoke-test
"/tmp/kokoro_export/KokoroDemo.app/Contents/MacOS/Kokoro Audio Demo" --display-driver headless --audio-driver CoreAudio -- --smoke-test
```

验证结果：

- PCK 中包含原始 `audio/*.wav` 文件；完整 `.app` 大小约 166 MB，包含 `Contents/Resources/Kokoro Audio Demo.pck` 与 `Contents/Frameworks/libkokoro_godot.dylib`。
- 导出应用 `--headless -- --smoke-test`：`[SMOKE] RESULT: PASS`（44100 Hz，事件注册与播放正常）。
- 导出应用 `--display-driver headless --audio-driver CoreAudio -- --smoke-test`：`[SMOKE] RESULT: PASS`（48000 Hz，真实 CoreAudio 输出）。
- 导出日志提示 ad-hoc 签名需要 `Disable Library Validation` 授权；Godot 导出流程已自动处理，本地可直接运行。正式分发需要开发者签名与 notarization。
- 若扩展未加载：检查 `.gdextension` 中平台路径是否与动态库文件名/架构一致，以及导出后 `Contents/Frameworks/` 是否存在动态库。

---

## 7. 架构说明（Godot 视角）

### 全局播放流

```text
AudioManager (Rust Node, autoload)
   └─ AudioStreamPlayer (内部子节点)
        └─ AudioStreamPlaybackPolyphonic (Godot 原生，1 个槽)
             └─ MiddlewareAudioPlayback (Kokoro 混音)
                  │ _mix(buffer, rate_scale, frames)
                  ▼
             EngineRenderer.render_interleaved(...)
```

- Godot 原生播放对象负责主线程的位置查询和停止操作。这样读取播放状态时就不会与 Rust 的 `_mix` 独占借用冲突。控制端无需显式锁住音频驱动。
- 游戏逻辑使用 `AudioManager.audio_time_seconds()` 或 `stats().sample_position` 读取全局时钟。播放器是内部节点，普通 `get_children()` 不会返回它。
- 所有声部共用一个 Rust 混音实例。Godot 可以把一次驱动回调拆成更小的片段，不能从回调次数推算时间。
- `MiddlewareAudioPlayback` 在 Drop 时把 `EngineRenderer` 归还给 `MiddlewareAudioStream` 的槽位，支持重新实例化。
- Autoload 实例（`KokoroAudioManager`）持有 `EngineControl`（`Clone + Send + Sync`），通过无锁命令队列控制音频线程。
- `_mix` 中不做任何分配/加锁/日志；`scratch` 在 Playback 创建时按 `max_block_size * channels` 预分配。

### 版本与 API

- 使用 `godot` crate 0.5.6，features `api-4-5`。
- 入口：`#[gdextension] unsafe impl ExtensionLibrary for KokoroExtension {}`，符号 `gdext_rust_init`。
- 类名：`KokoroAudioManager`（Autoload 名 `AudioManager`）、`AudioEvent`、`AudioBank`、`KokoroAudioEmitter3D`、`KokoroAudioListener3D`、`MiddlewareAudioStream`、`MiddlewareAudioPlayback`。
- 注意：Godot 4.5+ 内置了 `AudioListener3D`，因此 Kokoro 的自定义节点类统一加 `Kokoro` 前缀以避免类名冲突（`KokoroAudioListener3D`、`KokoroAudioEmitter3D`）。

---

## 8. 已知限制与故障排查

| 现象 | 原因 / 处理 |
| --- | --- |
| `Parse Error: ... AudioManager`（GDScript 加载失败） | GDExtension 未加载或动态库架构/平台不匹配；确认 `bin/` 中库文件与 `.gdextension` 一致，先单独编译 `kokoro-godot` 查看错误 |
| 日志 `Kokoro: event '...' clip '...' not found` | `res://` 路径有误，或导出时未包含非资源音频文件（见 4.4） |
| `Kokoro: failed to decode clip '...'` | 文件不是有效的 WAV/OGG/FLAC，或使用了未启用的编码（0.1 未启用 MP3） |
| `play_event` 返回 0 | 事件名未注册（先 `add_event` / `reload_events`）、命令队列满或 GDExtension 未初始化 |
| 没有声音但统计在增长 | 检查 Godot 主音量、AudioStreamPlayer 是否在播放、Master Bus 是否被 Mute/Solo 影响；`get_length()` 为 0 属正常（无限流） |
| 空间音频没有方向变化 | 事件 `spatial` 未开启且播放时未提供位置/Emitter；或场景中没有 `KokoroAudioListener3D`（默认 Listener 在原点朝向 -Z） |
| 输出失真/削波 | 降低事件或总线增益，按需在 Master 末端使用 [真峰值限幅](#快照前瞻与主输出) |
| 音乐/音效在导出后消失 / 日志提示 clip not found | 音频 `.wav` 导入方式不是 `Keep File (exported as is)`，PCK 中没有原始文件；按 4.4 设置 `importer="keep"` 并重新导出 |
| `rate_scale` 无效 | 0.1 的 `_mix` 忽略 `rate_scale`，请用 `set_voice_pitch` 或事件 pitch 控制音高 |
| 多个 Listener 行为异常 | 0.1 仅支持单 Listener；只激活一个 `KokoroAudioListener3D` |
| 退出时警告 `1 ObjectDB instance was leaked` 且提到 Playback | Godot 4.7 在全局 Playback 仍活跃时立即退出会出现释放竞态；退出前调用 `AudioManager.shutdown()` 并等待一帧/0.1s（Demo 冒烟测试已这样做） |
| 注册类报错 `AudioListener3D` 已存在 | Godot 4.5+ 内置了 `AudioListener3D`；请使用 `KokoroAudioListener3D` / `KokoroAudioEmitter3D`，不要与内置类混用 |
| `get_playback_position` 不反映事件进度 | Godot 原生单槽播放器的查询可能始终返回 0。同步全局时间请调用 `AudioManager.audio_time_seconds()` |

### 当前 Godot 适配层限制

- 所有声部共用一个内部 `AudioStreamPlayer`。
- 仅立体声输出（`AudioServer` 混音率自动匹配；双声道）。
- 无 Editor 插件/自定义 Inspector/Preview。
- 无 AudioBank 二进制编译；资源以 `.tres` 或 GDScript 配置。
- Streaming 使用最多两条共享工作线程，每路独立环形缓冲。`play_event` 和 `seek_voice` 等待预填充；`post_event` 异步预读。
- 循环区域（`clip_loop_start_frames` / `clip_loop_end_frames`）同时作用于解码资产与 Streaming Voice；Streaming 在循环终点（或 EOF）回到循环起点。
- 已提供每 Voice 效果便捷方法（gain/lowpass/highpass/delay/limiter/compressor/reverb/chorus）；效果尾音会延长 Voice 生命周期，但跨 Block 的精确尾音长度仍是近似值。
- Event 已支持 Sequential/Shuffle、Cooldown、Loop Region 与 Sample-Accurate `schedule_event`；Layered/Multi-track Container 与交互式音乐尚未实现。
- 已支持 Parameter / Selector、Snapshot、混音层和运行时 Bus 效果器改参。单个实例目前只驱动一个音源。
- `set_listener` 只应影响一个 Listener 节点；`KokoroAudioListener3D` 每帧覆盖。
- 热重载（`reloadable = true`）未做深度验证；生产构建建议关闭热重载或固定库版本。

## 对象、预约与混音接口

每个 Clip 可以同时要求多个选择器值。以下示例给第一条素材指定木板材质和全局战斗条件，并按速度调整增益。可在 Inspector 创建同样的资源。名称和值限 1–32 字节 UTF-8。默认 `INHERITED` 依次查本次触发、对象和全局，找到第一个值后直接比较。`GLOBAL_ONLY` 忽略所有局部覆盖。

```gdscript
var step := AudioEvent.new()
step.event_name = "Step.Combat"
step.clips = PackedStringArray(["res://audio/wood.wav"])
var floor_type := KokoroSelectorRequirement.new()
floor_type.name = "Surface"
floor_type.value = "Wood"
var phase := KokoroSelectorRequirement.new()
phase.name = "Gameplay"
phase.value = "Combat"
phase.scope = KokoroSelectorRequirement.GLOBAL_ONLY
step.selector_requirements = [floor_type, phase] # clip_index 默认是 0
var gain := KokoroParameterMapping.new()
gain.parameter = "Speed"
gain.target = KokoroParameterMapping.GAIN
gain.output_range = Vector2(0.2, 1.0)
step.parameter_mappings = [gain]
if AudioManager.add_event(step):
    AudioManager.set_selector("Gameplay", "Combat")
    var actor := AudioManager.create_audio_object()
    var id := AudioManager.post_event_with_inputs(step.event_name, actor, 0,
        {"Surface": "Wood"}, {"Speed": 0.8})
```

单次提交可用 `post_event_with_inputs(name, object, emitter, selectors, parameters, profile = -1)`，预约可用 `schedule_instance_with_inputs(name, object, emitter, at_sample, policy, grid, selectors, parameters, profile = -1)`。两个字典分别传字符串选项和有限数值，无覆盖传 `{}`。提交时选片，之后清除全局选择器不会改变预约。实例数值仍可更新和清除。返回 0 表示提交失败，非零 ID 可用 `instance_status` 查询最终结果。

普通播放和预约可直接使用 `post_event` 和 `schedule_instance`。下面继续使用 Demo 已注册的脚步事件。

```gdscript
# 已注册 SFX.Footstep，事件按 Surface 选片并用 Speed 驱动增益。
var actor := AudioManager.create_audio_object()
if actor > 0:
    AudioManager.set_object_selector(actor, "Surface", "Metal")
    AudioManager.set_object_parameter(actor, "Speed", 0.6)
    AudioManager.set_object_importance(actor, 20)
    var instance := AudioManager.post_event("SFX.Footstep", actor, 0)
    if instance > 0:
        AudioManager.set_instance_parameter(instance, "Speed", 0.8)
```

`post_event` 第三个参数是 Emitter ID，0 表示不绑定。返回值为实例 ID，用 `stop_instance(instance)` 停止；旧 `play_event` 返回 Voice ID，用 `try_stop(voice)`。两类数字不能混用。角色离场时调用 `destroy_audio_object(actor)`，同时停止其所有实例，发声点自行管理。布尔返回值表示提交结果；`try_stop` / `try_stop_all` 返回 false 时检查引擎状态，在后续帧重试。旧 `stop` 等入口失败会打印错误。

- `clear_selector(name)`、`clear_object_selector(actor, name)`、`clear_object_parameter(actor, name)` 和 `clear_instance_parameter(instance, name)` 清除覆盖。Selector 在下一次选片时生效，Parameter 同时影响当前实例。
- `schedule_event_with_policy(name, at_sample, policy, grid)`：绝对帧；策略 0 立即、1 跳过、2 内存音频追赶、3 移到下一网格（`grid > 0`）。`poll_voice_event()` 可观察 `Scheduled`、`Started`、`Rejected`、`Cancelled` 等结果。
- `instance_status(instance)` 返回字典：已知实例含 `state`，取值为 `Submitted`、`Scheduled`、`Playing`、`Finished`、`Stolen`、`Rejected`、`Cancelled` 之一；`Rejected` 时另含 `reason`（拒绝原因名）。这些状态名与 `poll_voice_event` 的通知名不同（例如状态 `Playing` 对应通知 `Started`，`Submitted` 没有通知）。未知或已淘汰实例返回空字典。通知队列溢出不影响该查询。`instance` 是 `post_event` 返回的实例 ID；`schedule_event_with_policy` 返回的是 Voice ID，不能用它查询实例状态。
- `post_event` 的播放通知同时包含 `instance` 与 `voice`。用 `notification.get("instance")` 匹配返回的实例 ID，旧播放接口的通知没有这个键。Emitter ID 有效范围为 1 到 4294967295，`post_event` 另允许 0 表示不绑定；超出范围的 ID 会被拒绝。
- `set_user_volume("Music", 0.4)` 设置玩家偏好。`var layer := AudioManager.push_mix_layer("Music", -6.0, 80.0)` 在 80ms 内压低音乐，`set_mix_layer_weight(layer, 0.5, 50.0)` 调整权重，`pop_mix_layer(layer, 120.0)` 移除此层。返回 0 表示创建失败。快照不覆盖这两类设置。
- `set_attenuation_position(player.global_position)` 使用玩家位置计算距离，摄像机仍控制方向。`follow_listener_for_attenuation()` 恢复默认。
- `bus_meter("Master")` 返回最近内部块的 `peak` / `rms`，未知 Bus 返回空字典。`stats()` 补充 `block_number`、`scheduled_voices`、`late_plays`、`stream_sessions` 和 `stream_buffer_bytes`。Manager 每帧自动维护回收队列。

### 动态混音与空间音频

这些接口在游戏线程调用，控制方法返回 `bool` 表示提交成功。请检查返回值。使用普通 `Array` 传递字典列表；列表在提交前整批解析。新方法中的 Bus 名必须已经存在，空字符串表示 Master。

```gdscript
AudioManager.create_bus("MusicGroup", "Master")
AudioManager.create_bus("Score", "MusicGroup")
AudioManager.create_bus("Hall", "MusicGroup")
AudioManager.add_lowpass_effect("Score", 16000.0, 0.7)
AudioManager.set_bus_send("Score", "Hall", 0.0)
AudioManager.set_bus_latency_compensation("MusicGroup", 1024)
```

- `create_bus(name, parent)` 指定父级。先建组再注册路由到该组的事件，已有 Bus 不能改父级。可通过[总线参数自动化](#总线参数自动化)同时控制多条路由。
- `replace_bus_sends([{"source":"Score", "target":"Hall", "gain":0.5}])` 替换**整个引擎**的普通 Send 图；`[]` 清空。`set_bus_effect_bypass("Score", 0, true, 5.0)` 用 5 ms 淡到干声，旁路时效果仍运行。
- `set_bus_latency_compensation(bus, max_frames)` 默认关闭，1–65536 指定组内最大处理延迟，传 0 撤销。只对齐 Bus 效果声明的固定处理延迟，保留回声、混响预延迟和耳间时差。前瞻限幅器声明配置的帧数，普通限幅器为 0。延迟线每份计划最多 8 MiB，每引擎累计最多 32 MiB；超预算保留原图。变更长度时新延迟线从静音开始。
- `set_resampling_quality(quality)` 选择实时变速：0 线性、1 均衡（默认）、2 高质量。作用于新旧 PCM 和流式声音，保留游标。首次选择高质量时在控制线程建立约 2.25 MiB 系数表，建议在加载时配置。每个渲染器预留 10 KiB 工作区，复用高倍率 PCM 的插值系数。高质量档在原速附近平滑切入抗混叠滤波。

```gdscript
# 使用自定义分屏时先停用自动同步单视角的监听节点。
camera_listener.set_active(false)
AudioManager.set_listeners([
    {"camera": camera_a.global_transform, "anchor": player_a.global_position, "weight": 1.0},
    {"camera": camera_b.global_transform, "velocity": Vector3.ZERO, "weight": 0.5}
])
var id := emitter.get_emitter_id()
emitter.velocity = Vector3(0, 0, 2)
var frame := int(AudioManager.stats().sample_position) # 发起检测时记录
AudioManager.set_emitter_occlusion_filtered(id, 0, frame, 0.3, 1200.0)
AudioManager.set_reverb_zones("Hall", [
    {"center":Vector3.ZERO, "inner_radius":3, "outer_radius":5, "send":0.5}
])
AudioManager.set_binaural(true, 32768)
```

- [监听者与声源的运动](MOTION.md)介绍近场、多普勒、瞬移与单声部计时。
- `set_listeners` 取 1–4 个 `camera: Transform3D`，`anchor: Vector3` 默认跟随相机，`velocity: Vector3` 默认零，`weight` 默认 1。按功率混成一份立体声输出。恢复自动监听前可调用 `follow_listener_for_attenuation()` 清除槽 0 的独立参考点。手动创建的 Emitter 用 `set_emitter_motion(id, position, velocity)`；节点每帧发送 `velocity`（米/秒）。瞬移时设零，单独提交位置也清零速度。
- 遮挡以测量帧排序。`set_emitter_occlusion(id, slot, frame, amount)` 只设 0..1 遮挡量并清除低通；`set_emitter_occlusion_filtered` 另传 20 Hz 到半采样率的截止频率。宿主负责射线检测和清除旧结果。最多八个球形区域共享一个非 Master 返回 Bus，传空数组淡出。区域发送在 Voice 效果后、干声 Bus 前分出，需要宿主在返回 Bus 添加纯湿效果。
- `set_binaural(true, 32768)` 为定位声音启用内置参数模型；`set_binaural(false, 0)` 关闭任一双耳模式。定位声音先混成单声道，反相立体声可能抵消。外部 HRIR 使用 `set_hrir(sample_rate, points, tap_budget)`，例如下列**合成测试脉冲**。宿主负责授权、文件解析与采样率转换。

```gdscript
var points := [{"direction": Vector3.FORWARD,
    "left": PackedFloat32Array([1.0, 0.0]), "right": PackedFloat32Array([0.0, 0.5])}]
AudioManager.set_hrir(AudioManager.stats().sample_rate, points, 32768)
```

方向为监听局部坐标（+X 右、+Y 上、−Z 前）。1–2048 个不同方向，每耳 1–256 个抽头，左右等长，系数绝对值之和每耳最多 16。预算按真实槽上限 × 最长响应计，替换期间保留旧核上限。新旧卷积池暂时共用 Voice 效果内存预算，关闭后暂停中的声音可能推迟回收。`stats().resident_effect_bytes` 可观察变化。

### 总线参数自动化

在 Inspector 新建 `KokoroBusAutomation` 资源，每份描述一个全局参数到一个总线目标的映射。示例可直接打开 Demo 的[低通](../demo/automation/water_cutoff.tres)、[发送](../demo/automation/water_send.tres)和[音量](../demo/automation/water_volume.tres)资源。在 F4 离开码头或在参数面板按 `U` 时，`Depth` 在 70 ms 内把低通从 7 kHz 降至 650 Hz，在 100 ms 内将混响发送从 0.25 提至 0.7，并在 80 ms 内将 SFX 总线衰减 3 dB。回到码头或在面板再按一次 U 清除该参数，回到当前基础值。

先建立总线、效果及路由。下面的代码接续上文的 `Score` 和 `Hall` 示例。

```gdscript
var cutoff := KokoroBusAutomation.new()
cutoff.parameter = "Water"
cutoff.bus = "Score"
cutoff.target = KokoroBusAutomation.FILTER_FREQUENCY
cutoff.effect_index = 0
cutoff.output_range = Vector2(16000, 800)
cutoff.curve = KokoroBusAutomation.LOGARITHMIC
cutoff.smoothing_ms = 70

var send := KokoroBusAutomation.new()
send.parameter = "Water"
send.bus = "Score"
send.target = KokoroBusAutomation.SEND_GAIN
send.send_to = "Hall"
send.output_range = Vector2(0, 0.6)
send.curve = KokoroBusAutomation.HERMITE
send.slopes = Vector2.ZERO
var mappings: Array[KokoroBusAutomation] = [cutoff, send]
if AudioManager.bind_bus_parameters(mappings):
    AudioManager.set_parameter("Water", 0.75)
```

- `bind_bus_parameter(mapping)` 绑定一条。`bind_bus_parameters(mappings)` 以一个命令整批提交，任意空元素、无效目标、非法曲线或容量不足都返回 `false` 并保留已有绑定。同一参数和目标重复时，以最后一条为准。绑定时会复制设置，编辑资源后需重新绑定。
- `set_parameter(name, value)` 返回提交结果。`clear_parameter("Water")` 清除全局值并保留映射。`unbind_bus_parameter(cutoff)` 按资源里的参数名和目标移除映射。对象和实例的参数覆盖只作用于声部，事件的 `parameter_mappings` 用于增益、音高和声像。
- `parameter` 占 1–32 个 UTF-8 字节。`input_range` 默认为 `Vector2(0, 1)`，端点有限且递增。输入先限幅再归一化到 0–1。`output_range` 允许递减。滤波器按 `effect_index` 从 0 计数，发送必须已存在。

| `target` | 目标和覆盖范围 |
|---|---|
| 0 `FILTER_FREQUENCY` | 低通或高通截止频率 20–20000 Hz |
| 1 `FILTER_Q` | 滤波器 Q 值 0.1–20 |
| 2 `SEND_GAIN` | 从 `bus` 到 `send_to` 的发送增益 0–16 |
| 3 `VOLUME`（默认） | 总线推子 0–16，独立于玩家音量 |

| `curve` | 映射 |
|---|---|
| 0 `LINEAR`（默认） | 线性 |
| 1 `DECIBELS` | 在 −120 至 24 dB 之间插值后转线性增益，仅限推子和发送的覆盖或乘法 |
| 2 `LOGARITHMIC` | 正数端点之间按比例变化 |
| 3 `STEPPED` | 分成 `steps` 个区间，按区间向下取整，允许 1–65535 |
| 4 `POWER` | 归一化输入取 `exponent` 次幂，指数必须有限且为正 |
| 5 `HERMITE` | 三次曲线，`slopes` 的起止切线各为 0–3，默认两端水平 |

同一目标先选 `mode = OVERRIDE`（0，默认）中 `priority` 最高的有效映射，没有覆盖时使用基础值。再累加所有 `ADD`（1）并乘以所有 `MULTIPLY`（2），最终限制到目标范围。加法允许正负目标上限以内的偏移量，乘法允许 0–16 的倍率。优先级范围 −32768 至 32767，同级以最后绑定者优先。所有生效映射中优先级最高的一条决定该目标的平滑时间 `smoothing_ms`，默认为 5，范围 0–60000，0 表示立即改变。最后一条映射失效时按其时间回到当前基础值。

### 大量运动发声点

每次模拟更新可将最多 256 个发声点的位置一起交给 `AudioManager.set_emitter_positions(ids, positions)`。两个数组长度一致，使用 `create_emitter()` 返回的正整数 ID，位置分量必须有限。重复 ID 保留最后一项。已销毁或非法 ID、无效位置、数组长度错误或命令队列容量不足时返回 `false`，整批不生效。控制线程剔除未变化的项，所有变化占一条队列命令。位置更新会清除这些发声点的速度。需要显式 Doppler 速度时使用 `set_emitter_motion`。

```gdscript
# 创建一次，后续更新时复用两个数组
var ids := PackedInt64Array()
var positions := PackedVector3Array()

func add_source(position: Vector3) -> void:
    var id := AudioManager.create_emitter()
    if id <= 0:
        return
    ids.append(id)
    positions.append(position)
    AudioManager.set_emitter_position(id, position)
    AudioManager.play_event_from_emitter("SFX.Garden", id)

func update_scene() -> void:
    # 调用前已按 ids 顺序刷新 positions
    if not AudioManager.set_emitter_positions(ids, positions):
        push_warning("Could not update source positions")
```

退出场景时调用 `destroy_emitter(id)` 释放自建发声点。不要再用场景节点对同一批 ID 逐个提交位置。[压力探针](../demo/scripts/hrtf_pressure.gd)包含创建、移动、暂停、恢复、停止及回收的完整示例。

### 事件与声部的空间档位

`AudioEvent.spatial_profile` 设置事件默认档位。全局双耳关闭或声部没有空间位置时，单独选择 HRTF 不会打开卷积。先用 `enable_hrtf`、`enable_adaptive_hrtf` 或自定义双耳库启用全局模式。

| `AudioEvent` 常量 | 行为 |
|---|---|
| 0 `PROFILE_AUTO` | 固定声部上限时走高档。自适应模式根据可用名额降至中、低档，随负载恢复 |
| 1 `PROFILE_PAN` | 普通立体声声像，不占双耳名额 |
| 2 `PROFILE_PARAMETRIC` | 参数化头部模型。自定义抽头预算太小时退回普通声像 |
| 3 `PROFILE_HRTF_LOW` | 方向变化时约每 20 ms 更新一次卷积核 |
| 4 `PROFILE_HRTF_MEDIUM` | 方向变化时约每 10 ms 更新一次卷积核 |
| 5 `PROFILE_HRTF_HIGH` | 每次渲染段发现方向变化就更新卷积核 |

三档 HRTF 共用所选库的插值方式和完整抽头。中低档遇到超过 30° 的方向跳变、监听权重显著变化或新视角开始可听时会提前更新。普通声像和未获得名额的声部在双耳池工作期间保留输入历史，恢复时可平滑接入延迟较长的响应。使用全局参数化模型时，三档都采用参数化响应。双耳声部受优先级和全局名额约束，超额时过渡到普通声像，切换有 5 ms 渐变。

```gdscript
# Demo 的 SFX.Garden 事件默认低档。仅这次播放使用高档。
var voice := AudioManager.play_event_at("SFX.Garden", Vector3.FORWARD, AudioEvent.PROFILE_HRTF_HIGH)
if voice > 0:
    AudioManager.set_voice_spatial_profile(voice, AudioEvent.PROFILE_PAN)
    # 在需要恢复事件设置时调用
    AudioManager.set_voice_spatial_profile(voice)
```

`play_event`、`play_event_at`、`play_event_from_emitter`、发声点的 `play_event`、`schedule_event`、`schedule_event_with_policy`、`post_event` 和 `schedule_instance` 均接受可选末参数 `profile`。普通播放后调用 `set_voice_position` 提供位置，同样会使用该档位。省略或传 −1 表示继承事件。显式传 0 选择自动档。播放请求传入非法档位会返回 0。运行中的 `set_voice_spatial_profile(voice, profile)` 用声部句柄，省略档位或传 −1 恢复事件默认值，返回值表示是否成功提交。对象实例请从 `Started` 通知读取 `voice`，避免把实例 ID 当作声部句柄。冒烟测试用低增益脉冲和独立总线电平验证选档、恢复、非法批次回滚、阶梯静音及清除恢复。

### 内置 Viking v2 T

默认插件嵌入 [The Viking HRTF dataset v2](https://zenodo.org/records/4160401) 的 T 号测量，采用 KEMAR 假人和大号标准耳廓复制品。1,513 个方向覆盖 −45° 到 +90°，仰角间隔 5°。引擎启动时仍为普通声像。主线程在需要切换时调用一次，避免逐帧重复建库。

| 实际混音采样率 | 启用后使用的模型 | 每耳抽头 | 重采样额外公共延迟 |
|---|---|---:|---:|
| 44.1 kHz | Viking v2 T，时间对齐双线性插值 | 166 | 24 帧 |
| 48 kHz | Viking v2 T，时间对齐双线性插值 | 128 | 0 帧 |
| 其他 | 参数化双耳 | — | — |

```gdscript
if not AudioManager.enable_hrtf(true):
    push_warning("Cannot enable headphone rendering")
# 关闭任意双耳模式时调用 AudioManager.enable_hrtf(false)
```

44.1 / 48 kHz 使用时间对齐双线性插值，其他采样率用参数化双耳。默认预算 32768 抽头对，支持最多 128 个真实声部。可选第二个参数限制同时使用双耳的定位声部，例如 `AudioManager.enable_hrtf(true, 32)`。范围为 1–128，默认 128。超出上限时，优先级高出至少两级可立即抢占，仅高一级需持续领先 50 ms。同级优先保留已获选声部，仍同分按物理槽顺序分配。其余声部继续以普通立体声播放。名额释放后自动恢复，切换时有 5 ms 渐变。尾音和渐变期间的瞬时工作量可能超过该上限。上限不改变池内存或抽头预算。命令提交失败返回 false，保留原设置。使用 `cargo build --locked --release --no-default-features` 可裁剪两份内置数据，此时启用返回 false，外部 Bank 与参数化接口仍可用。

游戏无需安装 Python 或另外加载 SOFA、`.khrtf`。Viking 数据适用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，允许商业分发和改编。分发含数据的插件或游戏时，即使未打开双耳开关，也要保留[作者、两项引用、许可链接和变更说明](../addons/kokoro/THIRD_PARTY_NOTICES.txt)。后续加工请补充变更记录。不要附加限制许可所授权用途的条款或技术措施。详见[许可正文](https://creativecommons.org/licenses/by/4.0/legalcode.en)。

可以在产品的第三方声明页显示 `AudioManager.builtin_hrtf_notice()` 返回的完整文本。它直接来自动态库，无需先启用 HRTF。裁剪内置数据时返回空字符串。Demo 按 `C` 可查看和复制。若直接从 PCK 读取署名文件，将 `addons/kokoro/THIRD_PARTY_NOTICES.txt` 加入非资源导出过滤器。Demo 已配置这项过滤器，冒烟测试会逐字核对 PCK 与动态库中的署名，忽略 CRLF 和 LF 差异。

运行 `cargo test --release --locked` 会验证两档内置测量的方向数、全部核长、插值索引、96 kHz 参数化回退和插件目录的署名。Demo 的 `--smoke-test` 还会核对启动时双耳关闭，开启实测库后相对参数化模式增加的驻留内存足以容纳全部双耳脉冲，切到 32 路和自适应模式时占用不变，关闭后回收。其他采样率检查参数化模式的内存占用不变。

### 按负载调整双耳声部

在主线程启用一次，调用成功后从后续渲染块读取统计值。启动时仍使用普通声像。`enable_hrtf(true, 32)` 保持固定上限，不采集渲染耗时。

```gdscript
if not AudioManager.enable_adaptive_hrtf(8, 128, 60):
    push_warning("Adaptive HRTF unavailable")

# 在稍后的 UI 刷新中读取
var s := AudioManager.stats()
print(s.binaural_voice_limit, s.binaural_target_percent, s.binaural_render_percent)
```

三个默认参数依次为最少名额 8、最多名额 128、目标耗时百分比 60。要求 `1 ≤ 最少 ≤ 最多 ≤ 128`，目标 10–90。内置数据、采样率选择、控制侧预算和署名与固定模式一致。可以用 `enable_hrtf(false)` 关闭。未编入内置数据或参数非法时返回 `false`，不改变当前模式。

按约 10 ms 的音频窗口测量 Kokoro 混音器耗时。连续两个窗口超出目标后，按当前上限和活跃需求的较小值保留约四分之三名额。最近 32 窗累计三次非连续超标时保留约八分之七。连续 0.5 秒不高于目标的 70% 后，增加当前名额的八分之一，向上取整。两种调整都受上下限约束。保留高优先级声源，其他声音在 5 ms 内过渡到普通声像。应用的帧时间、Godot 其他音效和设备调度不在计时内。目标值不能保证每块准时返回。

| `stats()` 字段 | 含义 |
|---|---|
| `binaural_voice_limit` | 下一渲染块可用名额，关闭时为 0，不代表当前卷积总数 |
| `binaural_target_percent` | 配置的百分比，固定上限与关闭时为 0 |
| `binaural_render_percent` | 最近完整测量窗的渲染耗时占比，100 表示占满音频周期。未完成窗口、固定上限或关闭时为 0 |

运行以下命令可在 Demo 中检查 128 路运动、暂停至 8 路、再恢复 128 路，每段 3 秒。压力探针默认设 25% 目标，用 `--hrtf-target=60` 复测自适应接口的默认预算。目标范围 10–90。探针只调整 Demo 进程内 Godot 总线的音量。检查活动与暂停声部、丢命令、丢通知、每段主总线信号和关闭回收。位置按模拟帧整批提交，`max_pending` 表示主线程抽样时观察到的最大待处理命令数。`sampled_render_p95_pct` 是主线程抽样的窗口负载 p95。不同机器的上限轨迹可能不同，测试不要求特定降档次数。

44.1 和 48 kHz 使用内置实测库，压力测试要求第一条声部始终选择 HRTF 低、中或高档。其他采样率检查参数模型及其回退原因（`selected=2`、`reason=5`），采样次数单列在 `parametric`。日志的 `bank=measured` 和 `bank=parametric` 区分这两种路径。

加 `--hrtf-four-listeners` 使用前、右、后、左四个等权视角，相机沿各自朝向偏移 0.25 米。共用一份立体声输出。结束前恢复单监听者、解除探针并检查回收。省略时仍为单监听者。切换阶段后立即提交位置，从第一帧开始抽样。暂停和恢复命令异步生效，探针保留全部过渡样本，按 `sample_position` 确认音频已推进 100 ms 后逐次校验暂停声部数。每个阶段结束时也会校验一次。

默认批量暂停立即冻结游标。可追加 `--hrtf-smooth-pause`，让待暂停的 120 路经过独立 Background 总线。运动阶段最后 80 ms 内，探针确认背景有声，提交 5 ms 淡出并继续抽样。暂停前必须看到音频帧推进且背景峰值归零。若音频回调较晚，探针会在两个阶段之间逐帧等候，最多 1.5 秒。日志 `[HRTF] fade frames=… extra_wait_ms=…` 记录从提交淡出起推进的采样帧数和阶段间额外等待的毫秒数。等待时间不计入三段负载统计。

恢复声部后将这条专用总线淡入到初始电平 1，并确认重新发声。该组静音策略设为 Continue，避免自动虚拟化减少测试中的物理槽位。其余 8 路、共享音量和系统音量均不随该总线变化。

加 `--hrtf-trace` 时，主线程在每个阶段结束后输出 `[HRTF] trace,阶段,经过毫秒,双耳上限,负载百分比`。默认关闭。下列命令在 macOS 上记录单轮，再按全阶段、前 500 ms 和首秒分别与剩余时段对照。其他平台请替换音频驱动。每个日志只含一轮。汇总工具用全阶段数据核对采样次数、超标次数、p95 和第一路探针各档抽样次数。CSV 的 parametric、low、medium、high 和 profile_changes 只在整段统计，包含跨阶段切档。音频线程发布探针时，主线程可能暂时读到空值。遇到空值在同一帧最多重读两次，按阶段记录为日志 retries 和 CSV probe_retries。仍为空、声部不符或档位不符均会报错，不剔除样本。失败日志附阶段、原因、引擎统计和探针。实测见[四监听者与批量暂停复测](RELEASING.md#四监听者与批量暂停复测)。

```sh
godot --path demo --display-driver headless --audio-driver CoreAudio --max-fps 60 --quit-after 1800 -- --hrtf-pressure --hrtf-four-listeners --hrtf-target=25 --hrtf-trace > pressure.log 2>&1
python3 tools/summarize_hrtf_trace.py pressure.log
```

```sh
godot --headless --path demo --quit-after 2800 -- --hrtf-pressure
godot --headless --audio-driver Dummy --path demo --max-fps 10 --quit-after 300 -- --hrtf-pressure --hrtf-four-listeners --hrtf-smooth-pause --hrtf-trace
godot --display-driver headless --audio-driver CoreAudio --path demo --quit-after 2800 -- --hrtf-pressure --hrtf-target=60
```

[本机导出包复测](RELEASING.md#混音自动化与空间档位复测)记录两档预算、两种驱动下的名额变化和抽样耗时。

### 加载编译后的双耳 Bank

用核心仓库的 `tools/hrtf/compile_sofa.py` 在离线阶段为各目标混音采样率分别编译，确认数据许可。把 `*.khrtf` 加入导出预设的非资源文件过滤器。主线程的 `load_hrtf_bank` 通过 Godot FileAccess 限长读取项目文件和已打包的 PCK 资源。已有 PackedByteArray 时直接调用 `set_hrtf_bank(bytes, 32768)`。两种调用都会复制校验后的脉冲，返回后可释放原始字节。切换失败时保留已有设置。

```gdscript
var rate := int(AudioManager.stats().sample_rate)
var path := "res://audio/axes_%d.khrtf" % rate
if not AudioManager.load_hrtf_bank(path, 32768, true):
    push_warning("Cannot load %s, keeping previous mode" % path)
```

第三个参数 `bilinear` 默认为 `false`，按最近方向选取脉冲。设为 `true` 会在主线程预建仰角圈索引，按逐耳到达时间对齐相邻方位，再做双线性插值。字节接口也可调用 `set_hrtf_bank(bytes, 32768, true)`。每个非极点仰角圈至少需要三个方向，最大方位间隔 180°。不满足条件时返回 `false` 并保留当前设置。核心仓库 `docs/HRTF.md` 记录了水平与垂直留出结果，稀疏仰角仍有误差。

Demo 另用六方向合成脉冲测试外部加载接口。安装核心的 `tools/hrtf/requirements.txt` 后可用 `python tools/make_demo_hrtf.py ../kokoro/tools/hrtf/compile_sofa.py` 重建。冒烟测试会尝试错采样率、文件及字节加载，再破坏校验和并请求不存在的文件，核对返回信号、驻留内存和关闭后的回收。其他采样率检查参数化降级及错采样率拒绝，跳过合成库成功路径。

### 音乐与容器

[F9 交互音乐](../demo/scenes/score.gd)播放原创器乐曲《夜航》。音乐为 120 BPM、4/4 拍，A 段「巡航」采用疏朗的合成器旋律，B 段「追光」换成快速琶音。每段的合成器与贝斯合录成一条流式轨，鼓组为独立常驻轨，三份循环都长 8 秒。两条轨道用同一个同步组起播，分别用 `Synth` 和 `Drums` 控制 Blend。推子调到零后，轨道仍跟随节拍推进。3D 中按 E 关闭或恢复跟随速度的鼓组。在 F10 参数面板中按 E 关闭鼓组或恢复此前的推子位置。

向右越过橙线预约 B，向左越过青线预约 A。两线之间维持此前的选择。也可以在 F10 参数面板按 Q 预约另一段。引擎调用预留 120 ms 准备时间，在第一个可用的小节线做 125 ms 交叉淡化。预读没赶上时允许整组推迟一个小节。按空格（面板按 J）在第一个可用拍点加入短铃音。面板按 G 停止父实例和所有预约，再次按 G 从 A 段开始。[波形与拍位](../demo/scripts/score_display.gd)使用素材的双声道电平、实际起播帧和引擎采样时钟。白线为播放位置，橙色虚线为预约换段位置。

```gdscript
# 在已启动的 Demo 会话中注册《夜航》并预约一段铃音。
var setup := preload("res://scripts/kokoro_audio_setup.gd").new()
if not setup.add_score(AudioManager):
    return
var actor := AudioManager.create_audio_object()
var start := int(AudioManager.stats().sample_position) + roundi(AudioServer.get_mix_rate() * 0.12)
var tempo := [{"beat": 0, "bpm": 120, "beats_per_bar": 4}]
var group := AudioManager.post_music(actor, start, tempo, {
    "at": start, "grid": "bar", "role": "segment", "tracks": setup.score_tracks(),
})
if not group.is_empty():
    AudioManager.set_instance_parameter(group.parent_id, "Drums", 0.4)
    var hit := AudioManager.schedule_music(group.parent_id, {
        "at": start + 1, "grid": "beat", "role": "stinger",
        "tracks": [{"event": "Score.Chime"}],
    })
    print(group.children, hit)
    # 离开时调用 AudioManager.stop_instance(group.parent_id) 或销毁 actor。
```

- `post_music(object, origin, tempo, cue)` 创建父实例，`schedule_music(parent_id, cue)` 复用时钟。两者失败时返回空字典。入队成功时返回 `parent_id`、`sync_group`、初始目标 `target_sample` 和按轨道顺序排列的 `children`，每项含 `instance` 和 `voice`。用 `instance_status` 分别查看父实例及子轨是否获准起播。
- `origin` 和 `at` 都是绝对引擎帧。速度表从第 0 拍开始，拍索引严格递增。变速保留小节进度，每小节拍数变化时重开小节。`grid` 可取 `exact`、`beat`、`bar`。后两者取不早于 `at` 的第一个边界。已在边界时允许命中本帧。给实时渲染和预读留出提前量。
- `role` 可取 `layer`、`segment`、`stinger`。Layer 并行叠加内容。Segment 在全组就绪时替换在播段落，可传 `crossfade_frames`。Stinger 只接受非循环事件。叠层和提示音不随段落切换停止。每条轨道的增益默认 1，范围 0–16。Blend 必须同时给出参数名和两个不同端点。Parameter 依次读取子实例、父实例、对象、事件映射、全局，缺省为 0。Selector 在提交时选片，Mix Layer 与 Snapshot 继续作用于混音。
- 提交时申请流许可，渲染端为整组预留真实槽和预约预算，静音层也占用。切换时需要容纳新旧两组。预读未完成或已迟到时可按 `retries` 整组延到后续拍点或小节，默认 0，最多 16，`exact` 只能为 0。重试耗尽、源失败或预算不足时保留旧段落。起播后不自动拉伸素材或纠正单独变调造成的相位偏移。
- 音乐追踪增加 `parent_id`、`sync_group` 和 `target_sample`。`requested_sample` 恒为原量化帧。`Deferred` 携带新目标以及 `NotReady` 或 `MissedStart`，`Started.sample_position` 表示实际帧。停止父实例或任一预约子轨会取消相应整组，`Cancelled` 原因为 `Stopped`。被更新段落取代的延期组原因为 `Superseded`。父实例停止后不能追加。见[冒烟用例](../demo/scripts/smoke_test.gd)。

### 结构化日志

`KokoroAudioManager` 在主线程每帧最多取 32 条日志、分发 256 条追踪。默认在 Godot 控制台输出错误和警告。引擎创建前的配置失败直接使用 Godot 原生报错。引擎启动后，日志过滤与播放追踪可分别调整。

```gdscript
# 只观察素材和 Bank。脚本保留 64 条副本，控制台照常输出。
var categories := KokoroAudioManager.LOG_ASSET | KokoroAudioManager.LOG_BANK
AudioManager.set_log_filter(KokoroAudioManager.LOG_WARN, categories)
AudioManager.set_log_capture(64)
# 等待主线程处理日志后读取。
await get_tree().process_frame
var row := AudioManager.poll_log()
while not row.is_empty():
    print(row.code, " ", row.resource, " ", row.field, " ", row.message)
    row = AudioManager.poll_log()
AudioManager.set_log_capture(0)
AudioManager.set_log_filter(KokoroAudioManager.LOG_WARN)
```

- Inspector 的 `initial_log_level`、`initial_log_categories` 决定启动时的过滤条件。运行中调用 `set_log_filter(level, categories = 255)`，非法值返回 `false`。级别从 0 到 5 依次为 Off、Error、Warn、Info、Debug、Trace。分类位值依次为 Engine 1、Device 2、Asset 4、Bank 8、Streaming 16、Mixing 32、Spatial 64、Music 128。可用 `KokoroAudioManager.LOG_*` 常量组合。
- `log_to_console` 默认开启。脚本副本默认关闭。`set_log_capture(1..1024)` 开始新的有界捕获，传 0 释放缓冲。会话结束时丢弃副本。脚本停读不影响控制台、游戏通知或追踪录制。
- `poll_log()` 为空时返回空字典。记录含 `session_id`、`elapsed_ms`、`level`、`category`、`code`、`name`、`resource`、`field`、可选 `clip`、`message`、`count` 和 `summary`。错误码 1003 表示命令队列满，1004 表示导出失败，3001 表示素材加载失败，4001 表示定义无效，4002 表示提交失败，5001 表示流欠载，8001 表示音乐描述或提交失败。Trace 级别下，Engine 的 1006、1007 分别记录条件来源与结果和参数写入作用域，Mixing 的 6001 记录混音层变化。用返回值和 `instance_status` 判断操作结果。
- 一秒内的同类重复错误或警告会汇总。通过 `flush_logs()` 立即结束当前窗口并处理待取日志。`validate_bank()` 将问题作为数组直接返回，包含 `diagnostic_code` 和原始索引，方便制作工具展示。
- `diagnostic_stats()` 分别提供源环丢失、日志过滤与合并、队列溢出、聚合键满、写入竞争和 `dropped_script_logs`。日志接收端不运行时仍可查询实例终态，维护工作独立执行。

### 播放诊断和导出

在播放前给录制和分析器各建一个订阅。游戏照常用 `poll_voice_event()`。用 `session_id` 和 `sequence` 比较不同订阅收到的同一条记录。

```gdscript
var recording := AudioManager.subscribe_trace(512)
var profiler := AudioManager.subscribe_trace(256)
AudioManager.set_playback_diagnostics(true)
var target := int(AudioManager.stats().sample_position) + 4096
var id := AudioManager.schedule_instance("SFX.Footstep", actor, 0, target, 0, 0)
await get_tree().create_timer(0.4).timeout
var rows := AudioManager.read_trace(profiler, 64)
var path := "user://steps-%d.jsonl" % Time.get_ticks_usec()
var count := AudioManager.export_voice_trace(path, recording)
if count >= 0:
    AudioManager.unsubscribe_trace(recording)
# 失败时保留 recording，换一个新路径重试。
AudioManager.unsubscribe_trace(profiler)
AudioManager.set_playback_diagnostics(false)
print(id, " ", AudioManager.instance_status(id), " rows=", count, " profiler=", rows.size())
```

- `schedule_instance(name, object, emitter, at_sample, policy, grid)` 返回实例 ID，失败为 0。`emitter=0` 不绑定，`at_sample` 为非负绝对引擎帧，策略与 `schedule_event_with_policy` 相同。`stats()` 增加 `sample_rate` 与 `pending_commands`。
- `poll_voice_event()` 保留 `voice`、`instance`、`kind`、`reason`，增加 `sample_position` 和可选的 `object_id`、`event_id`、`bus_id`、`asset_id`、`asset_revision`、`requested_sample`、`transition`。按实例或 Voice 关联，条件未命中可能早于目标帧被拒绝。`Started` 只表示接纳，`Virtualized` / `Realized` 的原因看 `transition`。
- `set_playback_diagnostics(true)` 于下个内部块启用额外状态变化通知，默认关闭。`StreamWaiting` 表示到期或恢复时仍在等待流，`StreamStarved` 为播放中欠载，`StreamReady` 和 `StreamWaitCancelled` 分别表示就绪和撤回等待。`RouteMuted` / `RouteRestored` 跟踪经父级和 Send 的估算总增益是否为零。路由可达不保证设备实际发声。
- `subscribe_trace(capacity = 1024)` 从订阅时开始记录，失败返回 0。每引擎最多 8 个订阅，每个有 1–65536 条基础通知容量和独立的最多 256 条详细记录。`read_trace(id, limit = 64)` 每次最多取走 1024 条已分发记录，字典字段与游戏轮询相同。`unsubscribe_trace(id)` 释放缓冲，切换会话后旧 ID 无效。
- `export_voice_trace(path, id)` 只导出指定订阅中已分发的记录，返回写入行数，失败返回 −1。路径须为父目录已存在的 `user://*.jsonl` 新文件。写入和刷新都成功后才取走数据。失败时换新路径重试，原文件可能只有部分内容。写文件在调用线程完成，建议小批录制。JSONL 的 `handle`、`instance_id` 分别对应字典的 `voice`、`instance`，可选字段缺失时为 `null`，帧 0 保留为 0。
- `trace_stats(id)` 返回 `pending`、`capacity`、`detail_capacity`、`dropped`、`dropped_details`。省略 ID 查询游戏游标。源环丢失看 `diagnostic_stats().dropped_notifications` 和 `dropped_details`。音频回调无需等待读者。

**性能抽测**：本机 Release 核心，48 kHz、立体声、256 帧、128 路常驻 PCM 循环、256 逻辑槽。20 轮交替开关，每轮预热 100 块后测 1000 块。关闭和开启各 10000 块，渲染 p50 分别为 36.90 / 37.20 µs，p99 为 73.00 / 69.80 µs。单次稳态抽测未包含通知突发、Godot 字典转换或文件 I/O，尾部差异可能来自调度噪声。

## 多段均衡与发声方向

开发者可以用以下接口调整总线音色。实际扫频验证见核心仓库的 `kokoro-dsp/examples/eq_sweep.rs`。

```gdscript
var slot := AudioManager.add_eq_effect("Master", [
    {"kind": "low_shelf", "frequency": 160, "q": 0.7071, "gain_db": 6},
    {"kind": "peak", "frequency": 1200, "q": 2, "gain_db": -9},
    {"kind": "high_shelf", "frequency": 6500, "q": 0.7071, "gain_db": 4},
])
if slot >= 0:
    AudioManager.set_bus_effect_param_at("Master", slot, "b2.gain_db", -3.0)
    AudioManager.set_bus_effect_bypass("Master", slot, true, 5.0)
```

`add_eq_effect` 接受 1–8 个完整字典，整组占一个从 0 编号的效果槽，任一项无效时返回 −1。段号从 1 开始，`frequency` 20–20000 Hz（实际最高为采样率的 45%），`q` 0.1–12，`gain_db` −24 至 +24 dB。每段实时更新时交叉淡化 5 ms，0 dB 稳态直通。

[指向场景](../demo/scenes/emission.gd) 关闭常规距离衰减，保持声像居中，只改变发声轴和三频段损耗。一个世界单位按一米计。采用夸大的试听值，实际项目需按环境调节。

```gdscript
var id := $Source.get_emitter_id()
AudioManager.set_emitter_directivity(id, Vector3.BACK, 30.0, 120.0, 0.15)
AudioManager.set_emitter_air_absorption(id, Vector3(0.02, 0.25, 1.0))
```

发声轴是非零世界向量，声源转动时由宿主更新。内外半角满足 0° ≤ 内角 < 外角 ≤ 180°，锥外线性增益为 0–1。空气损耗按低中高顺序，每带 0–12 dB/m，与材质透射相乘。各监听者按衰减原点单独计算，两项配置在遮挡过期后继续有效。使用 `clear_emitter_directivity(id)` 和 `set_emitter_air_absorption(id, Vector3.ZERO)` 分别关闭。设置失败返回 `false` 并保留上次配置。

## 作用域参数、动态与性能对照

在 `AudioEvent.parameter_mappings` 新建 `KokoroParameterMapping`。用 `target` 选择 Gain、Pitch 或 Pan，`input_range` 和 `output_range` 是两个 `Vector2`。曲线 `curve` 支持线性、dB、对数、阶梯、幂和 Hermite，形状参数分别用 `steps`、`exponent`、`slopes`。合成方式 `mode` 支持覆盖、加、乘。默认优先级为 0，平滑时间为 5 ms。按实例、对象、事件和全局顺序查找，缺失时退出合成。事件替换从空值开始。

```gdscript
manager.set_parameters(0, "SFX.ActorLoop", {"Speed": 0.6})
manager.set_parameters(1, actor, {"Speed": 0.8})
manager.set_parameters(2, instance, {"Speed": null})
manager.set_sidechain("Music", "SFX", -22, 4, true, 8, Vector3(8, 45, 120))
```

批量传 null 清除。事件和实例必须有对应绑定。侧链依次传目标、源、阈值 dB、压缩比或闪避深度 dB、是否闪避、RMS 毫秒（零选峰值）、启动保持释放毫秒。源为空字符串断开。源静音或被 Solo 排除后按零检测。压测加 `--hrtf-floor-only` 固定 8 路双耳上限，保留负载测量与 128 路播放。

### 材质与过期

[回声站](../demo/scenes/propagation.gd)给电台和汽车各建一个[检测器](../demo/scripts/propagation.gd)。Godot 在物理帧确定声源和监听者所在房间，提供门框几何、门扇相对关闭位置的位移、材质和五条射线的碰撞结果。掩码只包含声学障碍，同一条射线对每个碰撞体只记录一次。没有 `transmission` 元数据时按零透射处理。Kokoro 在控制端计算多层透射、门缝和门扇的面积、绕射、功率合并和表观位置。音频回调只消费带时间戳的三频段目标。

```gdscript
var frame := AudioManager.audio_sample_position()
var panels := [{"a":0, "b":1, "center":Vector3(0,0,-1), "extent":Vector3(1,2,0),
    "open":1.0, "panel_offset":Vector3.RIGHT, "panel_transmission":Vector3(0.96,0.8,0.55)}]
var rays := [PackedVector3Array([Vector3.ZERO]), PackedVector3Array()]
var result := AudioManager.update_emitter_propagation(id,0,frame,9600,
    panels,rays,0,Vector3.ZERO,1,Vector3(0,0,-2))
if not result.is_empty():
    print(result.gain, result.apparent)
```

- `update_emitter_propagation(id, slot, frame, lifetime, entries, rays, ear_room, ear, source_room, source)` 求解并提交一次。传入 1–32 条等权射线，每条为一个 `PackedVector3Array`。每次碰撞提供一个 Vector3，依次表示低、中、高频线性振幅，范围 0–1。空数组代表无遮挡，单条最多 `KokoroAudioManager.MAX_PROPAGATION_LAYERS` 层，当前为 4。
- `entries` 使用下文的完整门框。滑门要同时提供 `panel_offset` 和 `panel_transmission`，基础透过功率 `open` 通常填 1。位移单位为米，沿门框平面内任一坐标轴，正负均可。零位移表示关门，达到门框宽度或高度时完全打开。核心沿主要房间路径对前四扇滑门分别求解开口和门扇几何，其余滑门按面积和材质近似。相同房间、没有门框或门户不连通时使用射线透射。
- 返回字典中的 `hits` 为受阻射线数，`blocked` 为命中比例，`transmission` 为受阻射线的平均三带振幅，`gain` 还计入了未受阻射线。电台采用核心返回的 `apparent` 位置。汽车保留真实位置和速度，以便计算多普勒。`excess_seconds` 为额外绕行时间估计，不给干声插入延迟。输入或提交失败返回空字典，保留上次目标直到过期。
- 在检测前用 `audio_sample_position()` 读取引擎采样帧。有效期也按采样帧计，Demo 设为 200 ms，过期后在 5 ms 内恢复无遮挡。已有最终结果的调用方可以直接使用 `set_emitter_propagation(id, slot, frame, lifetime, blocked, transmission)`。两种接口共享时间戳。

### 本机导出包复测

Apple M5 Pro，macOS arm64，Godot 4.7.2，核心 `2f33100`。两种驱动的导出包冒烟都测到墙面命中 5 条射线，移开后为 0。PCK 中的 Viking T 署名与核心文件逐字节一致。

以下均为 128 路运动和恢复运动两段各 3 秒，主线程抽样最近完整渲染窗口的负载 p95，单位为百分比。允许系统调度变化。首轮与其他验证有重叠，后两轮单独执行。压力脚本的 PASS 只判断功能与回收。查看 `above_target` 和 `poses` 可区分抽样超标次数与抽样总数，不能据此推算设备超周期次数。

| 驱动及配置 | 运动 p95 | 恢复运动 p95 | 两段结束时的双耳名额 |
| --- | ---: | ---: | --- |
| Dummy 44.1 kHz，目标 60% | 32.4 | 26.7 | 128 / 128 |
| Dummy 44.1 kHz，目标 25% | 19.3 | 15.9 | 42 / 32 |
| CoreAudio 48 kHz，目标 60% | 30.6 | 34.0 | 128 / 128 |
| CoreAudio 48 kHz，目标 25%，第 1 轮 | 23.5 | 22.2 | 98 / 96 |
| 同配置，第 2 轮 | 25.2 | 25.9 | 22 / 23 |
| 同配置，第 3 轮 | 25.5 | 24.6 | 26 / 23 |
| CoreAudio 48 kHz，目标 25%，固定 8 路 | 12.8 | 13.1 | 8 / 8 |

固定 8 路用 `--hrtf-pressure --hrtf-target=25 --hrtf-floor-only`。优化普通声像前后用 `ccb927b` 和 `893eafb` 连续对照，运动 / 恢复运动从 29.9 / 31.5 降至 12.6 / 12.6。自适应上限仍会增加双耳数。加入间歇超标判断前，三轮两阶段的 p95 中位数为 25.7 / 25.2，加入后为 25.2 / 24.6，六个满载阶段仍有三个 p95 超标。三轮合计，运动和恢复运动分别有 24/495 和 20/451 次满载抽样超过 25%。当前结果不足以保证每次都达标。

## 快照、前瞻与主输出

`AudioManager.push_snapshot("quiet", 1, 0.7, 500.0)` 对已保存的总线推子按权重淡入，返回非零句柄。高优先级后叠加，同级按加入顺序。用 `set_mix_layer_weight(id, 0.5, 250.0)` 和 `pop_mix_layer(id, 800.0)` 重设和撤销。玩家音量独立。静音、独奏、路由与效果参数由完整快照恢复。

先为 Master 打开 `set_bus_latency_compensation("Master", 240)`，再用 `add_lookahead_limiter("Music", 0.9, 240)` 添加 48 kHz 下 5 ms 的限幅器。返回效果索引或 −1，预算须覆盖串联延迟。限制对象为采样峰值。读取 `stats().momentary_lufs`（400 ms，静音 −120）和 `stats().true_peak`（最近块四倍插值线性估计，显示前用 linear_to_db）。界面轮询会漏掉未采到的块。

要约束采样点间的峰值，在 Master 最后一个插槽使用 16 倍检测。以下示例假设没有其他带处理延迟的效果。

```gdscript
var frames := maxi(70, roundi(AudioServer.get_mix_rate() * 0.005))
if AudioManager.set_bus_latency_compensation("Master", frames):
    var slot := AudioManager.add_true_peak_limiter("Master", db_to_linear(-1.0), frames)
    if slot < 0:
        push_error("无法添加真峰值限幅器")
```

`ceiling` 是线性振幅 0.01–1，`frames` 是总延迟 70–65535 帧。左右声道共用增益，固定 100 ms 释放。失败返回 −1，成功返回旁路用的效果索引。F8 演示采用较低的 −28 dBTP，按 B 比较旁路与恢复。旁路和淡变期间干声会越过上限。统计仍为 4 倍估计，后续 Godot 增益或重采样也会影响最终输出。

压力轨迹 CSV 的 peak_pct、limit_changes、mean_eligible_slots 分别表示窗口内最高抽样负载、相邻抽样名额变化次数和按播放数截断的平均名额。仅本探针所有播放声部都符合双耳条件。silent 统计抽样主总线峰值为零的次数，不代表设备欠载计数。

### 在同一张地图里配置房间

[F5 脚本](../demo/scenes/propagation.gd) 见 `_begin` 与 `_physics_process`。大厅和走廊各用一条纯湿 FDN，总线参数为首达毫秒、低频 RT60 秒、阻尼、早反射、晚混响。电台室使用四阶镜像生成的 [FFT 卷积](CONVOLUTION.md)，Master 补偿上限为 256 帧。庭院没有发送，出门后原来的房间保留尾音。电台点位固定，卷积响应取自一个参考听音点。监听者速度来自碰撞后实际位移，详见[运动诊断](MOTION.md)。

`set_environments(rows)` 原子替换至多八个区域。每项包含 bus、center、extent、blend、send、priority。extent 是盒形半尺寸或 Vector3(半径,0,0)。返回来自定位声源在直达路径遮挡前的单声道汇合。玩家静音应通过直达和返回共同的父总线控制。传空数组平滑撤销环境发送。

`portal_path(entries, ear_room, ear, source_room, source)` 只查询固定矩形开口的路径，最多 32 个。每项包含两侧整数房间号 a 和 b、中心 center、恰有一个分量为零的半尺寸 extent、0–1 透过功率 `open`。开度可使用整数或浮点数。返回 hops、distance、apparent、bands 和 excess_seconds。无通路、输入错误或带门扇字段时返回空字典。含滑门的场景应使用[材质与过期](#材质与过期)中的联合求解接口。

`bake_room(size, source, ear, surfaces, order, rate)` 在控制端返回纯湿立体声交错样本。位置相对房间最小角，面系数依次为 −X、+X、−Y、+Y、−Z、+Z，阶数 1–12。失败返回空数组。加载时调用一次即可。

用 `--hrtf-pressure --hrtf-target=25 --hrtf-trace --hrtf-still` 在首次运动前增加六秒静止期。常规三阶段基准省略最后一个选项。场景回归会固定双耳上限并报告行走过程的渲染窗口样本，不能从这些样本推算每次设备回调的最大值。

完整素材的双门限 LUFS 与真峰值可用 [analyze_programme](PROGRAMME.md) 离线检查。


### 球面定位与汽车多普勒

F2 在 3D 模式下允许移动监听者，默认开启双耳。F10 参数面板中的监听者固定在原点，前方为 −Z，右方为 +X，正上方为 +Y。观察相机独立。三种轨迹半径都为 3.2 m，角速度为每秒 1 弧度，切换时从正前方开始。纵向经过头顶、正后方、脚下，再回到前方。随机模式在球面上连续走大圆弧，每段结束后随机选择切线方向。P 只暂停运动，B 打开实测双耳，R 启停循环流水声，F 单次拾取音效。可先固定位置再对比 H 与 B。

F5 的 V 在公路两端交替发车。速度 27.78 m/s，约 100 km/h，每次约三秒，行驶中重复按 V 不会叠加。每次发车只启动一次 `Walk.engine`。引擎素材长约 1.86 秒，首尾按波形相位衔接，整段循环到车辆离场。素材本身保持恒转速，多普勒变调由实时相对速度驱动。车体和发声节点共用世界坐标，播放器在物理帧提交实际监听者速度。HUD 显示汽车遮挡射线数，并从 `motion_sample` 读取实际播放倍速，接近时通常大于 1，远离时小于 1。L 同时停止发声和车辆，切场景回收。

回声站内行走不播放脚步声。站在大厅按 R 关闭电台，再按 V 听汽车从门口经过。车接近门框时，绕行路程缩短，即使五条射线还被墙挡住，车声也会逐渐清晰。汽车每个物理帧更新传播增益，保留真实位置和速度。退到庭院再按 V，室外只做五射线遮挡检测。庭院三面矮墙统一为 0.36 米，避免车辆经过时左右两侧短暂挡住声路。

走到走廊中间按 E 关门，按 M 选择木板、厚墙或薄帘，再按 V 发车。即使遮挡始终为 5/5，也能看到中频透射随位置变化。大厅外门的绕射仍然生效，声音进入走廊时再经过门扇。门滑动时按开口和门扇各自占据的面积计算两条路径，穿过门扇的一路乘以材质的三频段振幅，再按功率合并。HUD 的中频百分比表示遮挡后的目标振幅比例，不含距离衰减、多普勒和混响。在走廊中线关门听车，木板、厚墙、薄帘的中频峰值分别为 35%、7%、80%。

### 音效与环境录音

[素材表](../demo/audio/SOURCES.txt)分别列出 OpenAI Sound 生成的钢桥脚步、恒转速引擎和《夜航》，以及 9 个 Freesound CC0 来源。所有 WAV 均为 48 kHz、16 位。海边环境为立体声，定位声音使用单声道。原始 MP3 预览未提交。Viking v2 T 的 CC BY 4.0 声明独立保留。

| 场景 | 素材 |
| --- | --- |
| F1、F4、F6、F8 | Music.Loop 流式播放海浪和鸟鸣，保留 Music、MusicEnergy 接口。F1、F4、F8 随机选择两种枪声 |
| F2 | 循环溪流与单次拾取声，单次试听只保留最新一声 |
| F3 | 金属和木地板两段脚步，关闭随机变调和随机音量以便对照 |
| F5 | 对讲机底噪叠加提示音、恒转速引擎循环、枪声。汽车的变调由实时相对速度驱动 |
| F6 | 三个火焰声源共享组 7 的实声上限 |
| F7 | 360 ms 溪流片段，保证每个 450 ms 比较窗口覆盖完整周期。128 路压力探针也用这一段 |
| F9 | 《夜航》使用 `night_cruise.wav`、`night_chase.wav`、`night_drums.wav`、`night_chime.wav`，均为 48 kHz 16 位立体声 |

重建 Freesound 音效时，按来源表将 HQ MP3 预览命名为对应数字 ID 加 `.mp3`，放到同一目录。在装有 NumPy 和 FFmpeg 的环境中运行 `python3 tools/prepare_demo_audio.py /path/to/previews`。脚本只处理本地的 Freesound 录音，保留 `footstep.wav`、`engine.wav` 和 `night_*.wav`。循环采用首尾交叉淡变，音量处理不会将两个耳朵分开归一化。菜单 C 显示来源，导出时保留 `audio/SOURCES.txt`、WAV 和 Viking v2 T 声明。

## 0.7 命名与诊断适配计划

核心仓库的 `docs/NAMING_PLAN.md` 和 `docs/DIAGNOSTICS_PLAN.md` 分别记录命名和诊断设计。

### A · 游戏输入与混音

- [x] [AudioManager](../src/audio_manager.rs) 和 [AudioEvent](../src/audio_event.rs) 已接入 Parameter、Selector、Mix Layer 以及单次覆盖。F3 的 T 键只给这一步传入 Sand，不改写角色的材质。
- [x] 在 Godot 4.7.2 的 Dummy 驱动下验证双条件选片、单次输入、预约后改值、零增益与清除回落、坏资源原始 Clip 和条件索引。Demo 和 macOS 导出应用都通过了冒烟和八场景切换。另将含两条条件与一条变调曲线的事件保存为 `.tres`，跳过缓存重新加载，确认 Clip 索引、作用域、名称、值、曲线、范围和平滑时间均保留。

### B · 日志与播放追踪

- [x] [主线程日志](#结构化日志)支持过滤、重复汇总、控制台和脚本捕获。音频线程只写固定大小的记录与计数。
- [x] [游戏、录制和分析器](#播放诊断和导出)可同时读取，源环和订阅者分别统计丢失。写入失败保留原订阅。
- [x] 在无界面冒烟和导出包中复现同帧双角色脚步。先同时轮询和录制，对照实例 ID、目标帧和拒播原因。再暂停录制消费、模拟文件写入失败，确认脚本仍能读到后续通知。重复退出和启动，验证旧记录不会进入新会话。0.9 再接入编辑器 Profiler。
