# 发布说明

## 版本兼容

| 本仓库版本 | 核心 `kokoro` 版本 | Godot |
| --- | --- | --- |
| `0.3.x` | `v0.3.0`（`kokoro` 门面 crate，`default-features = false`） | 4.5+（`godot` crate `api-4-5`，4.7.2 实测） |
| 当前 `main`（0.4 适配，未发布） | 核心 commit `e100d4931febe8c3240f746bbace4c5f62dea022`（Voice management 配置/诊断/控制 APIs） | 4.5+；需在真实 Godot 4.8 环境复跑 Dummy/WASAPI/CoreAudio smoke |

- 本仓库版本与核心 `kokoro` tag 独立维护；每次升级核心 tag 都要更新 `Cargo.toml`、`Cargo.lock` 与本表。
- GDExtension 动态库兼容性取决于 Godot 版本与平台/架构；目前验证平台为 macOS（Godot 4.7.2）、Windows x86_64（Godot 4.8 历史验证）。

## 发布前检查

```bash
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo build --release --locked
./tools/build.sh
godot --headless --path demo --import
godot --headless --path demo -- --smoke-test
godot --display-driver headless --audio-driver CoreAudio --path demo -- --smoke-test
```

（Windows 使用 `./tools/build.ps1 -Release` 与 `--audio-driver WASAPI`。）

## 产物

仓库不提交动态库二进制（`addons/kokoro/bin/*.dll|so|dylib` 已忽略）。发布包应至少包含：

```text
addons/kokoro/
├── kokoro.gdextension
├── audio_manager.gd
├── audio_manager.gd.uid
└── bin/
    ├── libkokoro_godot.dylib   # macOS
    ├── libkokoro_godot.so      # Linux
    └── kokoro_godot.dll        # Windows
```

- 动态库由目标平台分别构建；macOS 分发建议合并为 universal 二进制并按需签名/公证。
- 打 tag（如 `v0.3.0`）时附上 checksums，并在干净临时工程里用发布包执行一次 `--import` 与 `--smoke-test`。
- 面向 Godot Asset Library 发布时，将 `addons/kokoro/` 作为 zip 的根目录结构打包。

## 当前自动化状态

- 本仓库尚未接入 `.github/workflows/` 自动 CI / Release 工作流；上述检查目前需手动执行。后续接入 CI 时建议覆盖：
  - Rust：fmt、clippy、build、Cargo.lock 检查；
  - Godot：Linux/Windows/macOS 上的 `--import` 与 Dummy 冒烟测试；
  - 发布：按平台构建动态库并组装 `addons/kokoro/` 发布包。
