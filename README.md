# Kokoro Godot

[Kokoro](https://github.com/xmimu/kokoro) 的 Godot 4 GDExtension 适配层与演示工程。

- `src/`：GDExtension Rust 适配层（`KokoroAudioManager`、`AudioEvent`、`KokoroAudioEmitter3D` 等）
- `addons/kokoro/`：可分发的 Godot 插件目录（GDExtension、Autoload 与平台动态库）
- `demo/`：Godot 4 演示工程，含场景选择菜单、九个独立功能场景和自动化测试
- `tools/`：构建脚本，将动态库输出到 `addons/kokoro/bin/` 并把根 `addons/kokoro/` 同步到 `demo/addons/kokoro/`（生成目录，不提交）
- `docs/GODOT.md`：集成指南、资源属性、Demo 说明与故障排查
- `docs/MIGRATION.md`：从核心仓库内嵌适配层迁移到本仓库的说明
- `docs/RELEASING.md`：版本兼容、构建产物与发布流程

## 当前开发版

0.7 前置 A 已更新 [Parameter、Selector 与 Mix Layer](docs/GODOT.md#对象预约与混音接口)。前置 B 增加[结构化日志](docs/GODOT.md#结构化日志)和[独立追踪订阅](docs/GODOT.md#播放诊断和导出)。[音乐与容器](docs/GODOT.md#音乐与容器)支持多轨、参数混合、节拍量化、段落和 Stinger。运行本仓库的 Demo 时请用当前源码构建插件。下面的发布包与 0.6.1 对应。

## 安装插件

从 [v0.6.1 发布页](https://github.com/xmimu/kokoro-godot/releases/tag/v0.6.1) 下载 `kokoro-godot-0.6.1.zip`，将其中的 `addons/kokoro/` 解压到 Godot 4.5+ 项目根目录。按[接入指南](docs/GODOT.md#3-设置-autoload)添加 `AudioManager`。插件包包含 Windows 和 Linux x86_64 动态库，以及 macOS 通用动态库。

要直接试玩，请从同一发布页下载 `kokoro-godot-demo-0.6.1.zip`，解压后用 Godot 打开 `demo/project.godot`。用 F1–F8 切换场景，Esc 返回菜单。两份 ZIP 都可以用 `SHA256SUMS` 校验。

## 从源码构建

```bash
./tools/build.sh
# Windows PowerShell:
# ./tools/build.ps1
```

然后用 Godot 4.5+ 打开 `demo/project.godot`。

开发版依赖的核心提交见 [Cargo.toml](Cargo.toml)。详见[变更记录](CHANGELOG.md)。本地联调见 [迁移说明](docs/MIGRATION.md#依赖变化)。

## 测试场景

运行 `godot --path demo` 进入静音菜单。点击卡片或按 **F1–F9** 进入播放、空间、对象、混音、回声站、声部、指向、战斗与暂停或交互音乐测试。场景内可点击顶部标签或按 **F1–F9** 直接切换，**Esc** 返回菜单，**L** 停止全部声音。切换时清空本轮播放状态，保留总音量。每个场景也能在编辑器中单独运行。详见[各场景按键和验收步骤](docs/GODOT.md#6-demo-说明与实机验收)。

**F3** [脚步对照](docs/GODOT.md#f3-脚步对照)用两台机器人演示对象和播放实例。先按空格听左右两步。按 **3** 改变 A 之后每一步的地面，按 **6** 只换一步，再听它自动恢复。

开发版新增 **F9** [交互音乐《夜航》](docs/GODOT.md#音乐与容器)。进入后合成器和鼓组同步播放。拖动两条推子分别调整音量，按 **E** 关闭或恢复鼓组，**Q** 在小节线上切换「巡航」和「追光」，**J** 在拍点加一段铃音，**G** 停止或从头播放。可用 `godot --path demo res://scenes/score.tscn` 直接进入。

底部 **总音量** 在菜单和九个场景间共享。拖动滑条或按 **− / +**，0% 静音。首次启动为 60%，下次打开会记住选择。F8 的 V 只改背景声。按 R 播放后，按 B 可旁路和恢复 [5 ms 真峰值限幅](docs/GODOT.md#快照前瞻与主输出)。

《夜航》使用为 Demo 生成的原创器乐素材。其余场景使用 Freesound 的 CC0 音效和环境录音。按 **C** 查看[素材来源](demo/audio/SOURCES.txt)。F1、F4、F6、F8 的 Music 总线播放海浪和鸟鸣，F2 的 R 播放溪流，F 播放拾取声。源码包内已包含素材，无需联网。

## 动态混音与空间音频

**F5 回声站**可以在庭院听汽车驶过。出生后按 S 退到庭院，点击画面转身面向公路，按 V 发车。下一次从反方向驶来。HUD 显示实际多普勒倍速。

**F2 空间定位**默认使用普通声像。按 **B** 启用内置 Viking v2 T（44.1 / 48 kHz，其他采样率使用参数化双耳），按 **F** 单次试听或 **R** 连续试听，按 **T** 切换水平、纵向和随机球面，按 **P** 固定方向，按 **H** 关闭双耳或重新启用参数化模型。在 **F4 动态混音** 按 **U** 切换[水下低通、混响发送和音量](docs/GODOT.md#总线参数自动化)，三条曲线可在 Inspector 中单独编辑。

**F7 指向与空气吸收** 按 **R** 启动循环，**T** 改变朝向，**A** 切换空气吸收，**M** 改变距离。详见[接口与示例](docs/GODOT.md#多段均衡与发声方向)。

可按[事件和声部](docs/GODOT.md#事件与声部的空间档位)选择普通声像、参数化双耳、三档 HRTF 或自动模式。多声源场景可调用 `AudioManager.enable_adaptive_hrtf(8, 128, 60)`，详见[负载控制与复测](docs/GODOT.md#按负载调整双耳声部)。

默认插件内含 [Viking v2 数据](https://zenodo.org/records/4160401)，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 分发。Demo 按 **C** 查看署名。发行产品时请保留[完整声明](addons/kokoro/THIRD_PARTY_NOTICES.txt)，可用 `AudioManager.builtin_hrtf_notice()` 在第三方声明页展示。[接入和导出说明](docs/GODOT.md#内置-viking-v2-t)

## 内容预检与播放追踪

- `AudioManager.validate_bank(bank)` 一次返回多条带资源、事件、Clip 索引和修复建议的诊断，保留当前注册内容。
- 在 **F3 对象与实例** 按 **T** 预约两个角色同帧踩地。B 临时使用没有匹配素材的 `Sand`，HUD 显示 `Rejected (Conditions)`。控制台打印 `user://steps-*.jsonl` 的实际路径。按 `2` 可确认 B 的材质未被这次预约改写。
- `set_playback_diagnostics(true)` 打开流和路由通知。`poll_voice_event()` 与 `export_voice_trace()` 消费同一队列。[接口和限制](docs/GODOT.md#播放诊断和导出)。

## 冒烟测试

```bash
godot --headless --path demo --import
godot --headless --path demo --max-fps 60 --quit-after 2400 -- --scene-test
godot --headless --path demo -- --smoke-test
godot --display-driver headless --audio-driver CoreAudio --path demo -- --smoke-test
```

更多说明见 [docs/GODOT.md](docs/GODOT.md)。
