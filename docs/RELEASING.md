# 发布说明

## 版本兼容

| 本仓库版本 | 核心 `kokoro` 版本 | Godot |
| --- | --- | --- |
| 拆分时的 0.3 基线 | `v0.3.0`（`kokoro` 门面 crate，`default-features = false`） | 4.5+（`godot` crate `api-4-5`，4.7.2 实测） |
| 0.4 核心集成候选（适配器未单独发版） | 核心 commit `7e55d8229e6109036a9cc03b681cecc22c9a2423` | 2026-12-29，Windows x64 Godot 4.8 导入、Dummy 和 WASAPI 均通过，见[集成指南](GODOT.md) |
| 0.4.x 诊断接入（不单独发布） | 核心 commit `cefaeecea4abec353be42c0be32ac0d1f1ae6751` | Windows Godot 4.8 Dummy / WASAPI 和[三平台 CI](https://github.com/xmimu/kokoro-godot/actions/runs/52461131618) 通过 |
| 0.5 / 0.6 本地集成 | 核心 commit `5ea9c4599c97dacbb04dfef6ec6efef01c921316` | 2026-12-29，Windows x64 Godot 4.8；Demo 与预写清单的新副本均通过 Dummy 和 WASAPI，见[集成指南](GODOT.md#动态混音与空间音频) |
| 0.6.1 双耳 Bank | 核心 commit `b60232e1ade112babd932de747d09e8b6d1664fe` | macOS arm64 Godot 4.7.2。Demo 以 Dummy 在 44.1 / 48 kHz 通过，导出包以 Dummy 44.1 kHz 及 CoreAudio 48 kHz 通过。合成数据覆盖文件、字节和无效替换，尚未做耳机听评或设备长测 |
| 0.6.2 仰角圈插值 | 核心 commit `f46100999c1bd863c3d206aca49ff8073be98fb8` | macOS arm64 Godot 4.7.2 导出包通过 Dummy 44.1 kHz、CoreAudio 48 kHz。测试从文件最近邻切到字节插值，确认索引计费、替换失败回滚与关闭回收 |
| 0.6.2 内置 KEMAR | 核心 commit `4a76cbcea1dac2eff5f2668b7a2dc986617cc669` | macOS arm64 Godot 4.7.2 导出包在 Dummy 44.1 kHz 和 CoreAudio 48 kHz 通过。PCK 可读取署名，启用后效果驻留 2,262,528 字节，关闭后回收。仅短时冒烟测试 |
| 0.6.2 双耳声部上限 | 核心 commit `b7fb5c48f479f5c34cc77af597b4742444cc954a` | macOS arm64 Godot 4.7.2 导出包在 Dummy 44.1 kHz、CoreAudio 48 kHz 通过。覆盖默认启用、32 路上限切换、非法值拒绝、署名和关闭回收。启用后效果驻留 2,263,552 字节。128 路负载数据来自核心离线测试 |

- 适配器包版本仍为 `0.3.0`，与核心发布独立。以 `Cargo.toml` 的 `rev` 和 `Cargo.lock` 为准，升级时同步更新本表。当前 10 个核心依赖均指向同一提交。
- `7e55d82` 集成时的 Windows Release DLL SHA-256 为 `960abe2535630f5a8d8ff9ad25725755ceeead057e7bc36c45b9209e84665a41`。当时已对本地 ZIP 解包复测。
- `cefaeec` 本地联调的 Windows Release DLL SHA-256 为 `b2f92563a6914c647a3c23e6f12fb89861e92af777b5514f8cdb116cddd88aaa`。
- `5ea9c45` 本地联调的 Windows Release DLL SHA-256 为 `fc6382bfd1e76209e7ea5045128b07c9afec1abc931695f59dda05dfda99d17f`。构建、插件和 Demo 三处一致。Debug / Release 各 3 项单测通过，严格 Clippy、rustdoc、fmt 和 Rust 1.94.1 检查通过。四次冒烟均为 44100 Hz，丢命令、丢通知和流欠载为 0。本轮未生成发布包，未跑远程 CI、macOS CoreAudio、设备长测或实测 HRIR 听评。Windows 首次导入需注意[扩展清单](GODOT.md#方式-a使用-demo-工程)。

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
├── THIRD_PARTY_NOTICES.txt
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
