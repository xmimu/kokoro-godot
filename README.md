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

## 冒烟测试

```bash
godot --headless --path demo --import
godot --headless --path demo -- --smoke-test
godot --display-driver headless --audio-driver CoreAudio --path demo -- --smoke-test
```

更多说明见 [docs/GODOT.md](docs/GODOT.md)。

## CI

[GitHub Actions](.github/workflows/ci.yml) 在 Linux、macOS 和 Windows 构建 Release 插件，并在 Linux 用 Godot 4.5.1 无头导入 Demo、运行冒烟测试。测试使用 `Cargo.lock` 锁定的核心版本，不自动跟踪核心仓库的分支。

核心仓库为私有时，需在本仓库配置 Actions secret `KOKORO_READ_TOKEN`，仅授予对 `xmimu/kokoro` 的 Contents 只读权限。工作流仅在下载依赖时使用该凭据。来自 fork 的 PR 无法读取此 secret，需由维护者审查后在受信分支验证。
