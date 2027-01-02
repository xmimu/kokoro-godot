# Kokoro Godot

[Kokoro](https://github.com/xmimu/kokoro) 的 Godot 4 GDExtension 适配层与演示工程。

- `src/`：GDExtension Rust 适配层（`KokoroAudioManager`、`AudioEvent`、`KokoroAudioEmitter3D` 等）
- `addons/kokoro/`：可分发的 Godot 插件目录（GDExtension、Autoload 与平台动态库）
- `demo/`：Godot 4 演示工程，含场景选择菜单、九个独立功能场景和自动化测试
- `tools/`：构建脚本，将动态库输出到 `addons/kokoro/bin/` 并把根 `addons/kokoro/` 同步到 `demo/addons/kokoro/`（生成目录，不提交）
- `docs/GODOT.md`：集成指南、资源属性、Demo 说明与故障排查
- `docs/MIGRATION.md`：从核心仓库内嵌适配层迁移到本仓库的说明
- `docs/RELEASING.md`：版本兼容、构建产物与发布流程

## Kokoro Godot 0.7.0

[F9《夜航》](docs/GODOT.md#音乐与容器)随飞行速度改变鼓点，跨区时按小节切换段落，按空格可在下一拍加入铃音。[F5 回声站](docs/GODOT.md#材质与过期)演示门洞绕射、多层材质透射和行驶中的汽车声。

从 0.6.1 升级时，请整体替换 `addons/kokoro/`，并同步更新脚本与资源。本版调整了 [Parameter、Selector 与 Mix Layer](docs/GODOT.md#对象预约与混音接口)，新增[结构化日志](docs/GODOT.md#结构化日志)和[独立追踪订阅](docs/GODOT.md#播放诊断和导出)。

## 安装插件

从 [v0.7.0 发布页](https://github.com/xmimu/kokoro-godot/releases/tag/v0.7.0) 下载 `kokoro-godot-0.7.0.zip`，将其中的 `addons/kokoro/` 解压到 Godot 4.5+ 项目根目录。按[接入指南](docs/GODOT.md#3-设置-autoload)添加 `AudioManager`。插件包包含 Windows 和 Linux x86_64 动态库，以及 macOS 通用动态库。

## 试玩 Demo

在 [v0.7.0 发布页](https://github.com/xmimu/kokoro-godot/releases/tag/v0.7.0) 选择对应的 ZIP，完整解压后即可运行，无需安装 Godot。

| 平台 | 下载 | 启动文件 |
| --- | --- | --- |
| Windows x86_64 | [Windows 版](https://github.com/xmimu/kokoro-godot/releases/download/v0.7.0/kokoro-godot-demo-0.7.0-windows-x86_64.zip) | `Kokoro.exe` |
| Linux x86_64 | [Linux 版](https://github.com/xmimu/kokoro-godot/releases/download/v0.7.0/kokoro-godot-demo-0.7.0-linux-x86_64.zip) | `./Kokoro.x86_64` |
| macOS Apple 芯片和 Intel | [macOS 通用版](https://github.com/xmimu/kokoro-godot/releases/download/v0.7.0/kokoro-godot-demo-0.7.0-macos-universal.zip) | `Kokoro.app`（临时签名，未经 Apple 公证） |

用 F1–F9 切换场景，Esc 返回菜单，C 查看署名。要修改场景或自行导出，下载 [Demo 工程](https://github.com/xmimu/kokoro-godot/releases/download/v0.7.0/kokoro-godot-demo-0.7.0.zip)，用 Godot 打开 `demo/project.godot`。所有 ZIP 均可用发布页的 `SHA256SUMS` 校验。

## 从源码构建

```bash
./tools/build.sh
# Windows PowerShell:
# ./tools/build.ps1
```

然后用 Godot 4.5+ 打开 `demo/project.godot`。

开发版依赖的核心提交见 [Cargo.toml](Cargo.toml)。详见[变更记录](CHANGELOG.md)。本地联调见 [迁移说明](docs/MIGRATION.md#依赖变化)。

## 测试场景

运行 `godot --path demo` 进入静音菜单。用 **1–9** 或 **F1–F9** 打开一个 [3D 声音场景](docs/GODOT.md#选择测试场景)。用 **WASD / 方向键** 自由移动，左上提示听什么，右上显示实时状态。**F10** 在 3D 和参数面板之间切换，**L** 停止声音，再按恢复。**F1–F9** 换场景，**Esc** 返回菜单。切换时清空本轮播放状态，保留总音量。

- **F3 [对象与实例](docs/GODOT.md#f3-脚步对照)**  按住 **D** 从木栈道走到金属桥，再到对岸。**Shift** 跑步，**空格** 只换一步的脚步声。B 一直在木板上走，可按 **B** 暂停它作对照。
- **F6 声部管理**  三个火堆共享两个实声名额。走近标为“实声”的火堆，按 **空格** 熄灭，观察另一堆火从虚拟恢复到实声。
- **F9 [交互音乐《夜航》](docs/GODOT.md#音乐与容器)**  飞到右侧切换「追光」，飞回左侧切换「巡航」。旋律在小节线上交叉淡化。**Shift** 加速增强鼓组，**E** 开关鼓组，**空格** 按拍加铃音。**F10** 查看分轨波形和预约位置。

在菜单和参数面板可拖动 **总音量** 滑条，3D 场景内可按 **− / +**。首次为 60%，0% 静音，设置自动保存。F8 的 **V** 单独控制背景声，**B** 对比 [5 ms 真峰值限幅](docs/GODOT.md#快照前瞻与主输出)。

《夜航》、钢桥脚步和恒转速汽车引擎使用 OpenAI Sound 生成的素材。其他音效和环境录音来自 Freesound，采用 CC0。按 **C** 查看[素材来源](demo/audio/SOURCES.txt)。F1、F4、F6、F8 的 Music 总线播放海浪和鸟鸣。源码包内已包含素材，无需联网。

## 动态混音与空间音频

**F2 空间定位** 中，机器人是听者，飞行器携带循环流水声。按 **P** 固定声源，移动听者，用 **B** 对比普通声像和双耳定位，空格播放单次定位音。默认启用 Viking v2 T（44.1 / 48 kHz，其他采样率使用参数化双耳）。

**F4 动态混音** 中，离开码头自动切换[水下低通、混响发送和音量](docs/GODOT.md#总线参数自动化)。在岸上和水中按空格对比音效。三条曲线可在 Inspector 中单独编辑。

**F5 回声站** 中，Godot 采集射线命中和门扇位置，Kokoro 核心负责[多层透射和绕射](docs/GODOT.md#材质与过期)。移动时没有脚步声。按 **R** 关闭电台，走到走廊中间按 **E** 关门，按 **M** 换材质、**V** 发车。观察车辆经过时的中频透射和多普勒倍速。开门后按 **S** 退到庭院，转身面向公路，再按 **V** 听车从反方向驶来。

**F7 指向与空气吸收** 中，绕灯塔走动或按空格固定声束，**E** 切换全向和定向，**T** 对比空气吸收。详见[接口与示例](docs/GODOT.md#多段均衡与发声方向)。

可按[事件和声部](docs/GODOT.md#事件与声部的空间档位)选择普通声像、参数化双耳、三档 HRTF 或自动模式。多声源场景可调用 `AudioManager.enable_adaptive_hrtf(8, 128, 60)`，详见[负载控制与复测](docs/GODOT.md#按负载调整双耳声部)。

默认插件内含 [Viking v2 数据](https://zenodo.org/records/4160401)，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 分发。Demo 按 **C** 查看署名。发行产品时请保留[完整声明](addons/kokoro/THIRD_PARTY_NOTICES.txt)，可用 `AudioManager.builtin_hrtf_notice()` 在第三方声明页展示。[接入和导出说明](docs/GODOT.md#内置-viking-v2-t)

## 内容预检与播放追踪

- `AudioManager.validate_bank(bank)` 一次返回多条带资源、事件、Clip 索引和修复建议的诊断，保留当前注册内容。
- 在 **F3 对象与实例** 按 **F10** 打开参数面板，按 **T** 预约两个角色同帧踩地。B 临时使用没有匹配素材的 `Sand`，HUD 显示 `Rejected (Conditions)`。控制台打印 `user://steps-*.jsonl` 的实际路径。按 `2` 可确认 B 的材质未被这次预约改写。
- `set_playback_diagnostics(true)` 打开流和路由通知。`poll_voice_event()` 与 `export_voice_trace()` 消费同一队列。[接口和限制](docs/GODOT.md#播放诊断和导出)。

## 冒烟测试

```bash
godot --headless --path demo --import
godot --headless --path demo --max-fps 60 --quit-after 2400 -- --space-test
godot --headless --path demo --max-fps 60 --quit-after 2400 -- --scene-test
godot --headless --path demo -- --smoke-test
godot --display-driver headless --audio-driver CoreAudio --path demo -- --smoke-test
```

更多说明见 [docs/GODOT.md](docs/GODOT.md)。
