# Godot 构建、验收与发布

本轮验收基线为适配器 `e974869`、核心 `a7d6da9572f748592da0c2186f58d379d41bfbf1`。适配器版本仍为 `0.3.0`。核心 0.5 / 0.6 的集成结果按提交记录，包版本独立演进。

## 依赖锁定与本地联调

Rust 最低版本 1.94。`Cargo.lock` 锁定 `godot` 0.5.6，启用 `api-4-5`。扩展最低版本为 Godot 4.5。Demo 的项目设置标记 4.7，Linux CI 用 4.5.1，本机导出验收用 4.7.2，记录结果时保留实际版本。

`Cargo.toml` 直接依赖 `kokoro` 和 `kokoro-hrtf`。前者关闭默认特性，由 Godot 驱动输出。适配器默认启用 `builtin-hrtf`。更新核心时同时修改两处 `rev` 并刷新锁文件，核对锁内全部核心包使用相同的 Git 来源与完整提交。本轮共 10 个。构建和验收都使用 `--locked`。

命令在适配器仓库根目录执行。导入、清理缓存和导出会写入工程，验收在独立副本中进行。锁定提交仅在相邻核心仓库可用时，可对取依赖的单个进程映射 Git 地址。映射读取已提交的对象，不包含核心工作区的未提交修改。

```sh
GIT_CONFIG_COUNT=1 \
GIT_CONFIG_KEY_0="url.file://$(cd ../kokoro && pwd).insteadOf" \
GIT_CONFIG_VALUE_0="https://github.com/xmimu/kokoro.git" \
CARGO_NET_GIT_FETCH_WITH_CLI=true \
cargo fetch --locked --target "$(rustc -vV | sed -n 's/^host: //p')"
```

远端可用时直接执行 `cargo fetch --locked`。本地缓存命中不能证明远程 CI 能取到提交。`.github/workflows/ci.yml` 在 Linux、macOS、Windows 取锁定依赖、运行 Release 单测并构建插件，私有源按需使用 `KOKORO_READ_TOKEN`。仅 Linux 另跑无界面导入、八场景、节目、运动、卷积、冒烟与压力测试。真实驱动、导出、签名和组装制品仍需单独验收。

## 构建与扩展发现

以下 Unix 命令以 `GODOT` 指定可执行文件，默认从 PATH 查找。各步骤失败即保留日志并中止该轮。

```sh
GODOT="${GODOT:-godot}"
"$GODOT" --version
cargo fmt --all -- --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --release --locked
cargo check --locked --no-default-features
bash tools/build.sh
"$GODOT" --headless --path demo --import
```

`tools/build.sh` 与 Windows 的 `tools/build.ps1 -Release` 检查 Viking v2 T 声明，向 `addons/kokoro/bin/` 写入动态库，再同步插件到 `demo/addons/kokoro/`。单独运行 Cargo 不会同步。`addons/kokoro/kokoro.gdextension` 映射 macOS 的 `libkokoro_godot.dylib`、Linux x86_64 的 `libkokoro_godot.so` 和 Windows x86_64 的 `kokoro_godot.dll`。调试和发布配置共用各平台文件名，需核对实际库的构建类型、架构与校验值。

首次导入前，工程的 `.godot/extension_list.cfg` 必须能找到 `res://addons/kokoro/kokoro.gdextension`，避免扩展延迟到扫描阶段才加载。构建脚本在 Demo 的清单缺项时会重写该文件。多插件工程要保留其他行，只追加缺项。清理缓存后重新准备清单。清单和生成的动态库均不提交。

macOS Godot 4.7.2 空白工程缺清单时，两次首次 `--headless --import` 遇到 signal 11，包括未设置主场景的工程。预置清单后导入与播放探针通过。Windows Godot 4.8 也曾出现首次扫描异常。复测须使用新的空缓存副本，第二次启动成功不能代表首次扫描正常。

## 原始素材和署名

Kokoro 通过 FileAccess 读取原始字节。Demo 的 WAV 必须使用 `Keep File (exported as is)`，对应 `.import` 的 `importer="keep"`。仅设置 `*.wav` 过滤器时，PCK 仍可能只包含 Godot 导入后的资源。`demo/export_presets.cfg` 的 macOS 预设同时保留 `*.khrtf`、`audio/SOURCES.txt` 和 `addons/kokoro/THIRD_PARTY_NOTICES.txt`。4.7.2 导出 arm64 或通用应用时还需启用 `rendering/textures/vram_compression/import_etc2_astc`。

默认动态库包含 Viking v2 T，采用 CC BY 4.0。即使没有开启双耳模式，分发含数据的插件或游戏也应保留 `addons/kokoro/THIRD_PARTY_NOTICES.txt` 中的作者、两项引用、来源、许可链接及变更记录。两项 DOI 是 `10.5281/zenodo.4160401` 和 `10.5281/zenodo.3249252`。进一步加工须补充记录，不得额外限制许可授予的用途。`builtin_hrtf_notice()` 返回动态库内的完整声明。冒烟测试忽略 CRLF 与 LF 的差异后核对 PCK 和动态库文本。裁剪内置数据的构建返回空声明，外部库另核授权。

Demo 使用 11 个 Freesound CC0 来源制作 48 kHz、16 位 WAV。环境录音为立体声，定位素材为单声道。`demo/audio/SOURCES.txt` 保留作者、条目和处理说明。`tools/prepare_demo_audio.py` 使用本地按条目 ID 命名的 HQ MP3 预览，依赖 NumPy 和 FFmpeg。原始预览不入库。六方向合成测试库由 `tools/make_demo_hrtf.py` 调用核心的 `tools/hrtf/compile_sofa.py` 生成，按 44.1 和 48 kHz 分开打包。

## 回归与判据

无界面冒烟默认使用 Dummy。启动日志应同时记录驱动和混音率，实际设备验收显式指定驱动。检查退出码、通过标记和完整标准输出及错误日志。任一脚本错误、Rust panic、借用冲突或 ObjectDB 泄漏都需要单列。Godot 可能捕获 panic 后继续执行。`--quit-after` 只限制失控任务的时长，超时退出缺少通过标记时仍判失败。

```sh
"$GODOT" --headless --path demo --max-fps 60 --quit-after 2400 -- --scene-test
"$GODOT" --headless --path demo --max-fps 60 --quit-after 900 -- --smoke-test --expect-audio-driver=Dummy
for probe in programme motion convolution; do
    "$GODOT" --headless --path demo --max-fps 120 --quit-after 800 --script "$PWD/tools/check_${probe}.gd"
done
GODOT="$GODOT" bash tools/check_shutdown.sh
```

### 场景回归

`demo/tests/scene_test.gd` 通过视口发送输入，预期 `[SCENES] RESULT: PASS`。静音菜单、跨场景热键、署名弹窗、共享音量和退出回收均属公共检查项。下表包括自动检查与需另行确认的声画表现。真实听感不能由 Dummy 验证。

| 场景 | 验收重点 |
| --- | --- |
| F1 流式播放 | 海浪循环、随机音效、静音与自动增益。切换后没有前一会话残音 |
| F2 空间定位 | 水平、纵向、随机大圆弧运动及暂停，区分普通声像、参数模型与实测库 |
| F3 对象与实例 | 两侧脚步各自选材质，覆盖和销毁相互隔离，同帧预约可区分接纳和条件拒绝 |
| F4 动态混音 | 闪避、压缩、旁路和检测模式，水下参数撤销后恢复基础推子、发送与低通 |
| F5 回声站 | 五射线遮挡、门和材质、三个室内区域、庭院尾音，车辆以 27.78 m/s 行驶时接近与远离的倍速方向 |
| F6 声部管理 | 虚拟化与恢复，组 7 三路相邻声源最多两路真实声部，停止后无残留 |
| F7 指向与空气吸收 | 稳定后对比正面、背面、全向与 20 米吸收的 SFX 峰值，采样窗 450 ms |
| F8 战斗与暂停 | 多层撤销顺序、玩家音量独立、主输出 −28 dBTP 真峰值限幅与旁路对照 |

### 冒烟与专项检查

`[SMOKE] RESULT: PASS` 要求时钟推进、总线有信号、命令与通知丢弃及流式欠载均为零。检查资源预检不创建总线、重载后的并发拒绝和抢占、实例终态、流等待与恢复、条件拒绝和路由静音追踪。混音检查覆盖侧链冲突、补偿、变速、参数撤销及未接纳批次的回滚。多段均衡的整组校验、旁路和恢复由场景回归直接调用接口验证。

双耳检查覆盖内置库驻留与回收、外部库文件和字节加载、错采样率、坏校验和及无效替换。44.1 / 48 kHz 之外使用参数模型，跳过合成库成功路径。切档后按音频时钟等待当前块、5 ms 渐变和一个新电平块，至少等待 20 ms，再采集 220 ms 峰值。

- 节目脚本输出 `PROGRAMME` 和 `TAIL` 字典。48 kHz 三段正弦的总窗口、绝对门限和最终门限计数为 27、20、10，综合响度约 −23.7093 LUFS，真峰值 −20 dBTP。两帧短片约 +2.0368 dBTP。
- 运动脚本要求 `[MOTION] PASS`。迎面运动的目标倍速约 1.0664653，瞬移并清零双方速度后恢复至 1，关闭探针后为空字典。
- 卷积脚本要求 `[CONVOLUTION] PASS`。校准源每周期 64 帧，左右单帧脉冲均为 0.25。湿声、旁路、恢复峰值应为 0.0625、0.25、0.0625。两次湿干比与 0.25 的差均小于 0.001。低帧率复测另设 `--max-fps 30` 和 `60`。
- `tools/check_shutdown.sh` 仅使用 Dummy，要求 `[SHUTDOWN] PASS iterations=80 voices=64`。每轮确认 64 路定位声部进入混音后再关闭。单独检查应用退出路径，提前调用 `shutdown()` 并让 AudioServer 有时间释放 Playback。Demo 退出等待 0.1 秒。空白工程实测 120 fps 只留 5 帧仍有 ObjectDB 警告，留 45 帧或在 60 fps 留 25 帧时无警告。

### Windows 驱动

在独立 Windows 工程根目录运行 PowerShell，`GODOT` 指向控制台版程序。保留 `--verbose` 输出，核对 WASAPI 实际启用。

```powershell
./tools/build.ps1 -Release
& $env:GODOT --headless --path demo --import
if ($LASTEXITCODE -ne 0) { throw "Godot import failed" }
foreach ($driver in 'Dummy', 'WASAPI') {
    $log = & $env:GODOT --display-driver headless --audio-driver $driver --verbose --path demo --max-fps 60 --quit-after 900 -- --smoke-test "--expect-audio-driver=$driver" 2>&1
    $code = $LASTEXITCODE
    $log
    if ($code -ne 0 -or !($log -match '\[SMOKE\] RESULT: PASS')) { throw "Smoke failed on $driver" }
}
```

## macOS 导出验证

使用与 Godot 版本匹配的导出模板。单独 PCK 不含动态库。对完整应用复核 `Contents/Frameworks/libkokoro_godot.dylib`、签名、资源包和两个驱动。通用应用外壳不保证插件库也含两种架构。

```sh
out=$(mktemp -d)
"$GODOT" --headless --path demo --export-pack "macOS" "$out/Demo.pck"
"$GODOT" --headless --path demo --export-release "macOS" "$out/Kokoro.app"
codesign --verify --deep --strict "$out/Kokoro.app"
lipo -archs "$out/Kokoro.app/Contents/Frameworks/libkokoro_godot.dylib"
exe="$out/Kokoro.app/Contents/MacOS/Kokoro Audio Demo"
for driver in Dummy CoreAudio; do
    "$exe" --display-driver headless --audio-driver "$driver" --max-fps 60 --quit-after 2400 -- --scene-test
    "$exe" --display-driver headless --audio-driver "$driver" --max-fps 60 --quit-after 900 -- --smoke-test "--expect-audio-driver=$driver"
done
```

## 双耳压力测试

每轮只写一个日志。以下命令使用导出的 macOS 应用连续测三轮四视角。未导出的工程将 `"$exe"` 换成 `"$GODOT" --path demo`。保留错误日志和失败轮次，汇总工具只接受完整且通过的单轮日志。

```sh
for run in 1 2 3; do
    "$exe" --display-driver headless --audio-driver CoreAudio --max-fps 60 --quit-after 2400 \
        -- --hrtf-pressure --hrtf-target=25 --hrtf-four-listeners --hrtf-trace \
        > "$out/four-$run.log" 2>&1
done
python3 tools/summarize_hrtf_trace.py "$out"/four-*.log > "$out/four.csv"
```

`[HRTF] RESULT: PASS` 只说明播放、信号和回收检查通过。`move` 为 128 路运动，`recover` 为暂停到 8 路的轻载，`resume` 为恢复到 128 路。每段三秒，首帧即整批更新位置。前 100 ms 的过渡样本全部计入，之后校验暂停声部数。结束后核对活动声部、效果驻留和待处理命令归零，全程无丢命令和通知。

另测单视角、60% 目标和 `--hrtf-floor-only` 固定 8 路上限的对照组。`--hrtf-still` 在运动前增加 6 秒静止。`--hrtf-smooth-pause` 将待暂停的 120 路放在独立 Background 总线上，运动末尾留 80 ms 观察 5 ms 淡出及零峰值，恢复后确认重新发声。分别报告立即暂停和淡变结果。

主线程每隔至少 15 ms 读取最近完整渲染窗口。分全段、前 500 ms、首秒和各自余段统计超标次数、样本数、p95、最高值与名额变化。平均可用名额按播放路数截断。低中高档与跨阶段切换次数只跟踪第一路声部。空探针同帧最多重读两次，记录重读次数，仍空则失败。`silent` 表示采样时主总线峰值为零的次数。报告不得据主线程抽样推断每次设备回调的最坏耗时或欠载次数。

## 当前结论与交付边界

本轮在 macOS arm64、Godot 4.7.2 上通过 Dummy 44.1 kHz 与 CoreAudio 48 kHz 的八场景、冒烟和压力复测。CoreAudio 四视角 25% 三轮合计，运动超标 0/487，恢复超标 0/489。单视角长静止转运动仍有一次 26.0% 尖峰。四视角 60% 首轮中断，补充诊断后四轮通过，最初原因未确认。

切换到 44.1 kHz 的内置设备后，Godot 仍报告 48 kHz。核心直接使用设备的长测结果单列。Godot 真实 44.1 kHz、当前提交的 Windows 和 Linux 原生运行及耳机听评仍未完成。交叉检查或历史平台验收不能替代本轮实机结果。

交付插件 ZIP 时以 `addons/kokoro/` 为根，包含对应平台库、扩展清单、自动加载脚本、两份 UID 和完整署名。分发时保留 MIT 许可。记录插件及核心提交、编译器、Godot 版本、平台架构、库与压缩包校验值。在独立副本中复查解包、首次导入、实际驱动、关闭与资源读取。正式分发 macOS 应用另核签名和公证。

[本机数据与失败复测](reports/results.md) · [历次集成记录](archive/releases.md) · [仓库拆分记录](archive/migration.md)
