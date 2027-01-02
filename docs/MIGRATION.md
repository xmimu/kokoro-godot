# 迁移说明

Kokoro 的 Godot 4 GDExtension 适配层已从核心仓库拆分到本仓库（`kokoro-godot`）。核心仓库只保留引擎无关的 Runtime 与 C ABI。

## 路径变化

| 旧位置（核心仓库） | 新位置（本仓库） |
| --- | --- |
| `crates/kokoro-godot/src/` | `src/` |
| `examples/godot-demo/` | `demo/` |
| `docs/GODOT.md` | `docs/GODOT.md` |
| `examples/godot-demo/build.sh` | `tools/build.sh` |
| `examples/godot-demo/build.ps1` | `tools/build.ps1` |
| `examples/godot-demo/addons/kokoro/` | `addons/kokoro/` |
| `examples/godot-demo/bin/`（动态库） | `addons/kokoro/bin/`（动态库；Demo 构建时同步到 `demo/addons/kokoro/bin/`） |

## 依赖变化

0.7.0 通过 Git 将两个直接依赖固定到同一个核心提交。

```toml
[dependencies]
godot = { version = "0.5", features = ["api-4-5"] }
kokoro = { git = "https://github.com/xmimu/kokoro.git", rev = "82278287b849b4ae3d30154ee913fe4a0d737263", default-features = false }
kokoro-hrtf = { git = "https://github.com/xmimu/kokoro.git", rev = "82278287b849b4ae3d30154ee913fe4a0d737263" }
```

- 通过 `kokoro-hrtf` 解析离线编译的双耳 Bank，通过 `kokoro::engine`、`kokoro::dsp`、`kokoro::spatial`、`kokoro::types` 等公开模块访问核心 API。
- `default-features = false` 关闭默认的 `cpal` 特性；GDExtension 由 Godot 的 `AudioServer` 驱动渲染，不需要 CPAL 后端。
- 升级时同步修改 `rev`、`Cargo.lock` 和 [兼容矩阵](RELEASING.md)，重新构建插件。
- 正式版使用核心 [v0.7.0](https://github.com/xmimu/kokoro/releases/tag/v0.7.0)。若联调时需要使用尚未推送的核心提交，可在包含该提交的核心仓库旁运行以下命令，使用本地 Git 对象填充 Cargo 缓存。配置只在子进程中生效，不修改 Git 全局配置。远程 CI 需要先能获取核心提交。

在 macOS 或 Linux 上，从适配器仓库根目录按当前平台缓存本地核心提交。

```sh
GIT_CONFIG_COUNT=1 \
GIT_CONFIG_KEY_0="url.file://$(cd ../kokoro && pwd).insteadOf" \
GIT_CONFIG_VALUE_0="https://github.com/xmimu/kokoro.git" \
cargo fetch --locked --target "$(rustc -vV | sed -n 's/^host: //p')"
```

在 Windows 上可用以下 PowerShell 命令。

```powershell
pwsh -NoProfile -Command {
    $env:GIT_CONFIG_COUNT = '1'
    $env:GIT_CONFIG_KEY_0 = 'url.' + ([uri](Resolve-Path ../kokoro).Path).AbsoluteUri + '.insteadOf'
    $env:GIT_CONFIG_VALUE_0 = 'https://github.com/xmimu/kokoro.git'
    cargo check --release --locked
    exit $LASTEXITCODE
}
```

- GDScript 仍使用 `Array[AudioEvent]` 与 `Array[AudioBank]`。直接使用适配器 Rust 类型的调用方须将资源元素包装为 `Some(resource)`；空槽通过 `Option<Gd<_>>` 传递，预检会返回索引。

## 插件安装变化

- 可分发插件目录位于仓库根部 `addons/kokoro/`，包含 `kokoro.gdextension`、`audio_manager.gd` 与 `bin/`。
- `.gdextension` 平台库路径改为 `res://addons/kokoro/bin/...`。
- 运行 `./tools/build.sh` 或 `./tools/build.ps1` 会：
  1. 编译 `kokoro-godot`；
  2. 将动态库放入 `addons/kokoro/bin/`；
  3. 同步插件到 `demo/addons/kokoro/`（该生成目录不提交）；
  4. 确保 `demo/.godot/extension_list.cfg` 包含 `res://addons/kokoro/kokoro.gdextension`。
- `demo/project.godot` 使用 `*res://demo_audio_manager.gd` 启用演示用 Voice 管理配置。独立项目可使用插件的 `res://addons/kokoro/audio_manager.gd`。

## 保持不变

- GDExtension 类名：`KokoroAudioManager`、`AudioEvent`、`AudioBank`、`KokoroAudioEmitter3D`、`KokoroAudioListener3D`。
- Autoload 名：`AudioManager`。
- 0.7 前置 A 统一了 Parameter、Selector 和 Mix Layer 的方法名。事件用 `selector_requirements` 和 `parameter_mappings` 保存条件与曲线。请配套更新资源、脚本和插件，示例见[对象、预约与混音接口](GODOT.md#对象预约与混音接口)。
- 0.7 前置 B 要求录制前先调用 `subscribe_trace`，再将订阅 ID 传给 `export_voice_trace(path, id)`。脚本轮询和导出各自读取，参见[播放诊断和导出](GODOT.md#播放诊断和导出)。
- 0.7 音乐与容器增加了 [Manager 的音乐接口](GODOT.md#音乐与容器)。`LOG_ALL` 现在是 255，显式使用旧掩码 127 会过滤掉 Music。新脚本需配套构建当前扩展。
- 0.7 [传播接口](GODOT.md#材质与过期)使用 `audio_sample_position()` 和 `update_emitter_propagation`。把原始命中材质与完整门框传给核心，滑门额外传入位移和材质。移除脚本中的逐层相乘、开口裁剪、路径合并和声源方向插值。
- 自 0.6.1 起，事件注册失败时 `start()` 返回 `false`，修正资源后可重试。需要同步引擎时钟时请调用 `AudioManager.audio_time_seconds()`。

## 从核心仓库升级的步骤

1. 克隆本仓库，使用 `tools/build.sh` / `tools/build.ps1` 构建插件；
2. 将 `addons/kokoro/` 复制到项目（或直接引用本仓库的 `addons/kokoro` 结构）；
3. 若旧工程把 `.gdextension` 放在工程根目录，改为放到 `addons/kokoro/` 并更新库路径为 `res://addons/kokoro/bin/...`；
4. 更新构建与 CI 命令：`examples/godot-demo/build.sh` → `tools/build.sh`，`--path examples/godot-demo` → `--path demo`。
