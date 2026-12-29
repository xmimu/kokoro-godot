# 发布说明

## 版本兼容

| 本仓库版本 | 核心 `kokoro` 版本 | Godot |
| --- | --- | --- |
| 拆分时的 0.3 基线 | `v0.3.0`（`kokoro` 门面 crate，`default-features = false`） | 4.5+（`godot` crate `api-4-5`，4.7.2 实测） |
| 0.4 核心集成候选（适配器未单独发版） | 核心 commit `7e55d8229e6109036a9cc03b681cecc22c9a2423` | 2026-12-29，Windows x64 Godot 4.8 导入、Dummy 和 WASAPI 均通过，见[集成指南](GODOT.md) |
| 0.4.x 诊断接入（本地工作树） | 核心 commit `cefaeecea4abec353be42c0be32ac0d1f1ae6751` | 2026-12-29，Windows x64 Godot 4.8；Demo 与预写扩展清单的干净副本均通过 Dummy 和 WASAPI。核心提交需先在远端可用 |

- 适配器包版本仍为 `0.3.0`，与核心发布独立。以 `Cargo.toml` 的 `rev` 和 `Cargo.lock` 为准，升级时同步更新本表。当前 9 个核心依赖均指向同一提交。
- `7e55d82` 集成时的 Windows Release DLL SHA-256 为 `960abe2535630f5a8d8ff9ad25725755ceeead057e7bc36c45b9209e84665a41`。当时已对本地 ZIP 解包复测。
- `cefaeec` 本地联调的 Windows Release DLL SHA-256 为 `b2f92563a6914c647a3c23e6f12fb89861e92af777b5514f8cdb116cddd88aaa`。构建、插件和 Demo 三处一致。本轮未生成发布包，未跑远程三平台 CI 或 macOS CoreAudio。Windows 首次导入需注意[扩展清单](GODOT.md#方式-a使用-demo-工程)。

## 发布前检查

```bash
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --release --locked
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

- [CI](../.github/workflows/ci.yml) 在 Linux、macOS、Windows 使用锁定依赖运行适配器单测并构建插件，Linux 另跑 Godot 4.5.1 的导入和 Dummy 冒烟测试。Windows WASAPI、macOS CoreAudio、跨平台制品组装和发布仍需单独执行。
