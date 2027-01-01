# Godot 适配器拆分记录

Kokoro 的 Godot 4 GDExtension 从核心仓库迁到 `kokoro-godot` 后，核心保留引擎运行时和 C ABI。Godot 插件、Demo、平台构建脚本和 CI 改由独立仓库维护。

## 路径变化

| 旧位置（核心仓库） | 拆分时的位置（本仓库） |
| --- | --- |
| `crates/kokoro-godot/src/` | `src/` |
| `examples/godot-demo/` | `demo/` |
| `docs/GODOT.md` | `docs/GODOT.md` |
| `examples/godot-demo/build.sh` | `tools/build.sh` |
| `examples/godot-demo/build.ps1` | `tools/build.ps1` |
| `examples/godot-demo/addons/kokoro/` | `addons/kokoro/` |
| `examples/godot-demo/bin/`（动态库） | `addons/kokoro/bin/`（动态库，Demo 构建时同步到 `demo/addons/kokoro/bin/`） |

## 拆分时的接口

GDExtension 类名 `KokoroAudioManager`、`AudioEvent`、`AudioBank`、`KokoroAudioEmitter3D`、`KokoroAudioListener3D` 和 Autoload 名 `AudioManager` 在拆分时保留。GDScript 使用 `Array[AudioEvent]` 与 `Array[AudioBank]`。直接操作 Rust 类型时，用 `Some(resource)` 包装元素，空项用 `None`。预检会报告空项索引。

## 构建和工程路径

拆分时，工程根目录的扩展清单移至 `addons/kokoro/kokoro.gdextension`，动态库路径统一为 `res://addons/kokoro/bin/`。构建脚本从 `examples/godot-demo/build.sh` 改为 `tools/build.sh`，Windows 使用 `tools/build.ps1`。CI 的工程路径由 `--path examples/godot-demo` 改为 `--path demo`。

[历次版本与验证](releases.md) · [现行发布要求](../RELEASING.md)
