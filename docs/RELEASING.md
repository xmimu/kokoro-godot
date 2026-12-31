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
| 0.6.2 自适应双耳 | 核心 commit `4d3b9ebd9a332374df8daf29b004fca4a655154a` | macOS arm64 Godot 4.7.2 导出包通过 Dummy 44.1 kHz、CoreAudio 48 kHz 的冒烟与 128 路运动压力测试。覆盖固定、自适应、非法替换、署名和关闭回收，见[本机复测](#自适应双耳本机复测) |
| 0.6.2 内置 Viking T | 核心 commit `51fd6b92975a0583f95ebe46edb13541d9979607` | macOS arm64 Godot 4.7.2。插件 ZIP 解包、两种驱动导出冒烟和两档预算下的 128 路运动测试通过，见[Viking T 本机复测](#viking-t-本机复测) |
| 0.5.1 总线自动化与 0.6.3 声部选档 | 核心 commit `31b88edda10d7c844b1478569392234ad408483f` | Godot 4.7.2 macOS arm64 实测，见[混音自动化与空间档位复测](#混音自动化与空间档位复测) |
| 0.5 / 0.6 分场景 Demo | 核心 commit `2f3310036270cb1c8f025a930f79f7d8df24284e` | macOS arm64 Godot 4.7.2 导出包在 Dummy 44.1 kHz 和 CoreAudio 48 kHz 通过[六场景切换与综合冒烟](GODOT.md#场景切换回归)。Dummy 完成 80 轮并发关闭测试 |
| 0.5.2 多段均衡与 0.6.4 指向、空气吸收 | 核心 commit `138a346a42c56aacf1c07c34530a1e1991e53746` | Godot 4.7.2 macOS arm64 导出包通过[八场景与冒烟回归](GODOT.md#场景切换回归)，详见[实测](#均衡与指向复测) |

- 适配器包版本仍为 `0.3.0`，与核心发布独立。以 `Cargo.toml` 的 `rev` 和 `Cargo.lock` 为准，升级时同步更新本表。当前 10 个核心依赖均指向同一提交。
- `7e55d82` 集成时的 Windows Release DLL SHA-256 为 `960abe2535630f5a8d8ff9ad25725755ceeead057e7bc36c45b9209e84665a41`。当时已对本地 ZIP 解包复测。
- `cefaeec` 本地联调的 Windows Release DLL SHA-256 为 `b2f92563a6914c647a3c23e6f12fb89861e92af777b5514f8cdb116cddd88aaa`。
- `5ea9c45` 本地联调的 Windows Release DLL SHA-256 为 `fc6382bfd1e76209e7ea5045128b07c9afec1abc931695f59dda05dfda99d17f`。构建、插件和 Demo 三处一致。Debug / Release 各 3 项单测通过，严格 Clippy、rustdoc、fmt 和 Rust 1.94.1 检查通过。四次冒烟均为 44100 Hz，丢命令、丢通知和流欠载为 0。本轮未生成发布包，未跑远程 CI、macOS CoreAudio、设备长测或实测 HRIR 听评。Windows 首次导入需注意[扩展清单](GODOT.md#方式-a使用-demo-工程)。

### 分场景 Demo 本机复测

Godot 4.7.2、macOS arm64，核心 `2f33100`。两个驱动均从导出的应用运行 `--scene-test` 和 `--smoke-test`，检查退出码、PASS 标记及脚本错误、panic 和对象泄漏。五项 Rust 测试、格式、Clippy 和无默认特性检查通过。PCK 保留 Viking v2 T 完整署名。

另以 `--hrtf-pressure` 在 CoreAudio 48 kHz 上复测 128 路运动。60% 目标在运动和恢复运动阶段均保持 128 路双耳，抽样负载 p95 均为 34.5%。25% 目标的这两段 p95 为 26.0% 和 23.0%，分别有 10/166 和 2/153 次抽样超标。该探针检查连续播放和回收，PASS 不保证每帧都能满足预算。

### 均衡与指向复测

Apple M5 Pro、Godot 4.7.2、核心 `138a346`。两种驱动都用导出应用跑 `--scene-test` 和 `--smoke-test`。F7 检查整组拒绝、调节、旁路、归零和 Master 输出。F8 的 SFX 峰值如下，背面与正面之比均为 0.15。全向与空气吸收对照关闭了常规距离衰减。

| 驱动 | 正面 | 背面 | 全向 | 全向加空气吸收，20 米 |
| --- | ---: | ---: | ---: | ---: |
| Dummy 44.1 kHz | 0.074243 | 0.011136 | 0.074243 | 0.057435 |
| CoreAudio 48 kHz | 0.074238 | 0.011136 | 0.074238 | 0.057412 |

五项 Rust 测试、格式、Clippy、无默认特性构建、Dummy 80 轮 × 64 路关闭回收和导出包签名校验均通过。PCK 保留完整 Viking v2 T 署名。

加入逐次记录前，用同一导出包运行 `--hrtf-pressure`，目标由 `--hrtf-target=25` 或 `--hrtf-target=60` 指定。按运动和恢复运动的顺序列出两阶段，每段 128 路播放 3 秒。两段之间暂停到 8 路。最后一行加 `--hrtf-floor-only`，使 128 路中最多 8 路双耳，余下走普通声像。主线程抽样最近完整渲染窗口，p95 单位为百分比。

| 驱动与目标 | 抽样 p95 | 超目标次数/抽样次数 | 期末双耳上限 |
| --- | ---: | ---: | ---: |
| Dummy 60% | 35.6 / 36.2 | 0/172、0/175 | 128 / 128 |
| Dummy 25% | 20.7 / 17.1 | 2/163、0/169 | 26 / 36 |
| CoreAudio 60% | 32.2 / 31.2 | 0/167、0/172 | 128 / 128 |
| CoreAudio 25% 第一轮 | 25.7 / 23.0 | 12/162、3/164 | 26 / 23 |
| CoreAudio 25% 第二轮 | 25.4 / 24.5 | 11/166、2/168 | 26 / 27 |
| CoreAudio 25% 第三轮 | 25.1 / 23.4 | 10/170、2/166 | 22 / 23 |
| CoreAudio 25% 固定 8 路双耳 | 12.3 / 12.7 | 0/160、0/149 | 8 / 8 |

CoreAudio 自适应 25% 三轮运动 p95 全部超过目标，共 33/498 次抽样超标。恢复运动为 7/498 次。固定 8 路时仍有 128 个运动声部，两个阶段共 309 次抽样都在预算内。对照说明低档位有余量，动态上限较高时仍有超标风险。只看阶段汇总无法判断超标时点，也不能推算设备欠载次数。两种驱动的 60% 目标均保持 128 路双耳。所有轮次通过播放与回收检查，停止后无残留声部、效果、待处理命令或丢弃记录。

### 运动阶段的超标时点

加入 [`--hrtf-trace` 和汇总工具](GODOT.md#按负载调整双耳声部)后重新导出。两次导出使用的原生插件逐字节相同。新版两种驱动的场景、冒烟、压力和关闭回收均通过。未开轨迹时 CoreAudio 60% 目标的运动与恢复运动 p95 为 34.5% / 34.2%，双耳上限始终 128。25% 目标的 p95 为 25.3% / 25.8%，超标 11/165 和 9/163 次。Dummy 在 60% 下为 35.4% / 33.1%，在 25% 下为 23.3% / 17.4%。

另用新版导出应用在 CoreAudio 48 kHz 上开启轨迹，25% 目标连续三轮。全阶段保留每次抽样，以下分段只用于定位超标。每行 p95 依次列出三轮，单位为百分比。

| 阶段 | 完整 3 秒 | 前 500 ms | 从 500 ms 起 | 全部超标次数/样本数 |
| --- | --- | --- | --- | --- |
| 运动 | 25.7、25.7、26.0 | 27.4、27.4、27.0 | 25.5、25.0、25.8 | 38/481 |
| 恢复运动 | 25.1、25.1、24.8 | 28.9、30.4、26.4 | 24.7、24.8、23.6 | 26/489 |

运动前 500 ms 有 15/80 次超标，此时观察到的双耳上限范围为 36–96。之后有 23/401 次超标，上限为 26–54。按整秒划分，首秒超标 29/156 次，随后两秒 9/325 次。起步阶段超标最密集，之后仍有尖峰，25% 目标尚未稳定达标。采样时的上限可能已根据上一窗口调整，不宜把一次高负载直接归因于同一行的名额。

## 发布前检查

```bash
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --release --locked
cargo build --release --locked
./tools/build.sh
godot --headless --path demo --import
godot --headless --path demo --max-fps 60 --quit-after 900 -- --scene-test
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

- 动态库由目标平台分别构建。macOS 分发建议合并为 universal 二进制并按需签名和公证。
- 默认动态库包含 [Viking v2 T](GODOT.md#内置-viking-v2-t)。构建脚本在同步前检查数据集 DOI 和许可链接。保留 `THIRD_PARTY_NOTICES.txt`，将其内容加入产品第三方声明，或通过 `AudioManager.builtin_hrtf_notice()` 展示相同内容。导出 Demo 后运行 `-- --scene-test` 检查八个场景能否切换，再运行 `-- --smoke-test` 核对 PCK 中的文件。按 `C` 可查看全文。
- 打 tag（如 `v0.3.0`）时附上 checksums，并在干净临时工程里用发布包执行一次 `--import` 与 `--smoke-test`。
- 面向 Godot Asset Library 发布时，将 `addons/kokoro/` 作为 zip 的根目录结构打包。

## 混音自动化与空间档位复测

Apple M5 Pro，macOS arm64，Godot 4.7.2，Rust 1.98.0，核心 `31b88ed`。本机构建 Release，5 项适配器测试和严格 Clippy、格式检查、无默认特性检查通过。未构建通用二进制、未公证。未运行 Windows PowerShell 或远程 CI。

- Demo 通过三份 `KokoroBusAutomation` 资源把水深绑定到低通、发送增益和音量。导出包两种驱动均验证非法批次不生效、乘法静音、清除回落，以及从单次低档覆盖恢复事件普通声像、显式切到 Auto。独立探针中，CoreAudio 的实测脉冲峰值为 0.001624，恢复普通声像为 0.22968，切回 Auto 为 0.001624。音量自动化使峰值变为 0，清除后恢复到 0.28710。
- 导出包保留完整 Viking T 声明。插件动态库 SHA-256 为 `00efca6d70cfb375b11288941c3a684ecac537b5a34c69330fe4b16a502c6092`。
- 首次使用旧的逐声部位置命令跑压力测试时，Dummy 在最后一次关闭双耳时报告队列满。改用[整批发声点更新](GODOT.md#大量运动发声点)，每次提交 128 个位置最多占一个命令。测试也覆盖重复、销毁、越界 ID、无效坐标和长度不匹配。停止后要求命令队列、真实声部、效果内存和双耳名额全归零，丢命令和丢通知均为零。

导出包每段运行 3 秒，表格按 128 路运动、暂停至 8 路、恢复 128 路的顺序记录。待处理命令列为各阶段主线程抽样的最大值，不能代表命令队列的瞬时峰值。

| 驱动与采样率 | 目标 | 各阶段末名额 | 抽样负载 p95 | 待处理命令 |
|---|---:|---:|---:|---:|
| Dummy 44.1 kHz | 60% | 128 / 128 / 128 | 35.0% / 7.1% / 38.3% | 2 / 2 / 2 |
| CoreAudio 48 kHz | 60% | 128 / 128 / 128 | 33.8% / 8.3% / 33.9% | 0 / 0 / 0 |
| Dummy 44.1 kHz | 25% | 8 / 17 / 8 | 19.8% / 7.1% / 15.8% | 2 / 2 / 1 |
| CoreAudio 48 kHz | 25% | 8 / 20 / 8 | 34.2% / 8.2% / 34.2% | 0 / 0 / 0 |

四组均通过，位置随发声点更新。25% 是主动施压目标，CoreAudio 运动阶段降到下限后仍会超出。双耳之外的声音仍需混音。这里的采样场景与上一版按单声部位置提交的场景不同，不能用两张表推算纯卷积开销变化。

关闭回归让 64 路声音同时进入渲染再关闭，循环 80 次。修复前 Dummy 96 kHz 的一次复测在 `player.stop()` 观察到 40 条并发借用 panic。修复只在控制侧停止播放器时与驱动同步，先解锁再移除流和释放资源。复测见[关闭检查脚本](../tools/check_shutdown.sh)。

锁定提交重建后，Dummy 44.1 kHz 和 96 kHz 的 80 轮关闭检查均通过，日志无 panic、借用冲突或对象泄漏。解压插件到新 Demo 后，两种采样率的冒烟均通过。96 kHz 的参数化回退不增加实测库内存。

## Viking T 本机复测

本节保留核心 `51fd6b9` 的测量。

Apple M5 Pro，macOS arm64，Godot 4.7.2，Rust 1.98.0。使用本机核心 Git 提交构建。适配器 Release 四项测试、严格 Clippy、格式检查及关闭默认特性的编译检查通过。使用 Bash 打包，未运行 Windows PowerShell 脚本。本次 ZIP 仅含 macOS arm64 动态库，未公证。

- 动态库 SHA-256 为 `1adbcc9b8ba218a19151f2f1f4ac7dbbbd234058388fd5d47f29c4f3656a987c`。插件与 Demo 副本一致。
- 已将 ZIP 解包到新 Demo，预写扩展清单，导入和 Dummy 冒烟通过。无窗口模式下以 960×540 视口核验署名面板可见，正文区域为 766×390，内容与内置声明相同。导出 PCK 内有完整的 `THIRD_PARTY_NOTICES.txt`。
- 导出包两种驱动均通过启动普通声像、实测库切换、固定名额、自适应、外部最近邻与插值、非法替换保留原库、关闭回收。相对同槽数参数模型，实测库新增常驻内存为 2,300,480 / 1,840,528 字节。清除发送后按渲染帧等待至少 100 ms，要求两次不同音频块的返回峰值均为零。

[压力探针](GODOT.md#按负载调整双耳声部)使用 8–128 个双耳名额，分别测自适应接口默认的 60% 和主动施压的 25%。按 128 路运动、暂停至 8 路、恢复至 128 路排列，每阶段 3 秒。以下名额表示下一块的上限。

| 驱动与采样率 | 目标 | 各阶段末名额 | 主线程抽样的窗口负载 p95 |
|---|---:|---:|---:|
| Dummy 44.1 kHz | 60% | 128 / 128 / 128 | 34.2% / 6.6% / 34.0% |
| CoreAudio 48 kHz | 60% | 128 / 128 / 128 | 35.1% / 8.6% / 34.8% |
| Dummy 44.1 kHz | 25% | 40 / 75 / 31 | 21.0% / 4.2% / 21.0% |
| CoreAudio 48 kHz | 25% | 8 / 20 / 8 | 29.0% / 8.5% / 28.5% |

四次实测每阶段都有信号，活动与暂停声部数正确，未丢命令和通知，关闭后回收。CoreAudio 设为 25% 时已降到下限，运动阶段 p95 仍超过目标。声部上限只控制双耳卷积数量，其余声部仍以普通声像混音。抽样值不覆盖所有回调，不能用来判断最坏实时耗时。

## 自适应双耳本机复测

本节保留核心 `4d3b9eb` 的 MIT KEMAR 历史数据。

在 Apple M5 Pro、macOS 27.2.1、Rust 1.98.0 上使用本地 Git 核心提交构建 Release。三项适配器测试、严格 Clippy、格式检查、裁剪内置数据的构建均通过。将包含 MIT KEMAR 及署名的 arm64 插件 ZIP 解压到新的 Demo 副本，预写扩展清单，导入及 Dummy 冒烟通过。动态库 SHA-256 为 `3c1150dfa9e60d750ffefcc633a59b3fa3e35640f6ef4906dcb17f2509f9a756`。这是本地验证包，未构建通用二进制或公证。

导出包的 `--hrtf-pressure` 使用 8–128 个双耳名额和 25% 目标，三个阶段各 3 秒。下表按 128 路运动、暂停至 8 路、恢复 128 路的顺序列出。名额表示下一块的上限，在轻载阶段可高于正在播放的声源数。

| 驱动与采样率 | 各阶段末名额 | 主线程抽样的窗口负载 p95 |
|---|---:|---:|
| Dummy 44.1 kHz | 22 / 43 / 24 | 22.2% / 6.4% / 22.8% |
| CoreAudio 48 kHz | 16 / 35 / 14 | 26.7% / 10.8% / 26.1% |

两种驱动均验证主总线每段有信号、声部和暂停数正确、无丢命令或通知、停止并关闭双耳后回收。主线程抽样不能代表所有音频块的最坏耗时。核心的 30 分钟静音长测是独立设备探针结果，Godot 导出包本轮仅短测。

## 当前自动化状态

- [CI](../.github/workflows/ci.yml) 在 Linux、macOS、Windows 使用锁定依赖运行适配器单测并构建插件，Linux 另跑 Godot 4.5.1 的导入、Dummy 冒烟和 128 路压力测试。Windows WASAPI、macOS CoreAudio、跨平台制品组装和发布仍需单独执行。
