# Kokoro Godot

[Kokoro](https://github.com/xmimu/kokoro) 的 Godot 4 GDExtension 适配层与演示工程。

- `src/`：GDExtension Rust 适配层（`KokoroAudioManager`、`AudioEvent`、`KokoroAudioEmitter3D` 等）
- `addons/kokoro/`：可分发的 Godot 插件目录（GDExtension、Autoload 与平台动态库）
- `demo/`：Godot 4 演示工程，包含 3D 场景、对象/实例、调度、混音与冒烟测试
- `tools/`：构建脚本，将动态库输出到 `addons/kokoro/bin/` 并把根 `addons/kokoro/` 同步到 `demo/addons/kokoro/`（生成目录，不提交）
- `docs/GODOT.md`：集成指南、资源属性、Demo 说明与故障排查
- `docs/MIGRATION.md`：从核心仓库内嵌适配层迁移到本仓库的说明
- `docs/RELEASING.md`：版本兼容、构建产物与发布流程

## 构建

```bash
./tools/build.sh
# Windows PowerShell:
# ./tools/build.ps1
```

然后用 Godot 4.5+ 打开 `demo/project.godot`。

当前集成分支依赖核心 `31b88ed`，远端可获取该提交后才能直接从新环境构建。本地联调见 [迁移说明](docs/MIGRATION.md#依赖变化)。

## 动态混音与空间音频

Demo 启动时使用普通声像。按 **B** 启用内置 Viking v2 T（44.1 / 48 kHz，其他采样率使用参数化双耳），按 **F** 试听移动声源，按 **H** 关闭双耳或重新启用参数化模型。按 **U** 切换[水下低通、混响发送和音量](docs/GODOT.md#总线参数自动化)，三条曲线可在 Inspector 中单独编辑。

可按[事件和声部](docs/GODOT.md#事件与声部的空间档位)选择普通声像、参数化双耳、三档 HRTF 或自动模式。多声源场景可调用 `AudioManager.enable_adaptive_hrtf(8, 128, 60)`，详见[负载控制与复测](docs/GODOT.md#按负载调整双耳声部)。

默认插件内含 [Viking v2 数据](https://zenodo.org/records/4160401)，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 分发。Demo 按 **C** 查看署名。发行产品时请保留[完整声明](addons/kokoro/THIRD_PARTY_NOTICES.txt)，可用 `AudioManager.builtin_hrtf_notice()` 在第三方声明页展示。[接入和导出说明](docs/GODOT.md#内置-viking-v2-t)

## 内容预检与播放追踪

- `AudioManager.validate_bank(bank)` 一次返回多条带资源、事件、Clip 索引和修复建议的诊断，保留当前注册内容。
- Demo 按 **T** 预约两个角色同帧踩地。B 临时使用没有匹配素材的 `Sand`，HUD 显示 `Rejected (Conditions)`。控制台打印 `user://steps-*.jsonl` 的实际路径。按 `2` 可确认 B 已恢复原地面材质。
- `set_playback_diagnostics(true)` 打开流和路由通知。`poll_voice_event()` 与 `export_voice_trace()` 消费同一队列。[接口和限制](docs/GODOT.md#播放诊断和导出)。

## 冒烟测试

```bash
godot --headless --path demo --import
godot --headless --path demo -- --smoke-test
godot --display-driver headless --audio-driver CoreAudio --path demo -- --smoke-test
```

更多说明见 [docs/GODOT.md](docs/GODOT.md)。
