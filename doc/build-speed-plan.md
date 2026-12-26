# venera-lean 构建速度优化深度分析

> **口径与读法**
> - 本报告基于对 worktree `F:/projects/venera-next/.claude/worktrees/goofy-joliot-89ce14` 的只读分析，**未运行任何 flutter/gradle/cargo/build/test/analyze**。路径均相对该 worktree 根；外部 SDK/pub cache/主检出日志会写明绝对路径。
> - 标「实测」的数字来自 GitHub Actions API/CI 日志、主检出 `F:/projects/venera-next` 已有 `.dart_tool`/`build` 产物与 daemon 日志、以及历史提交说明；其余为静态计数或推断，均标「推断」「估计」。
> - `windows-cpp` 维度的独立核验 agent 因限流失败（verify=null），该维度结论保持「初审未独立核验」标注；其中 inappwebview 编译选项、NuGet PreBuild、Inno 流程等关键条目已在事实复核中抽检校正。
> - 核验已纠正原始初步结论中的若干数字、行号与归因；被 `partially_confirmed` 的条目以下方核验后的结论为准。

---

## 一、构建链路总览

### 1.1 本地与 CI 链路

**本地 Windows（默认 release，`fvm flutter build windows --release`）**

```
fvm flutter build windows --release
  ├─ flutter pub get（隐式，除非 --no-pub；每次还可能起 dart pub check-resolution-up-to-date）
  ├─ native assets hooks（.dart_tool/hooks_runner）
  │    ├─ cnativeapi 0.6.3：111 个 Windows C++ 源文件，单次 cl.exe 串行，实测 99–123s/次（未缓存时）
  │    └─ avif_native / jxl_native / sqlite3：预编译库复制或下载（热缓存 0.3–0.5s；Windows avif 首次下载约 10.3s）
  ├─ flutter_assemble：kernel + AOT（PHONY，每次 cmake --build 都会进入；Dart 改动 Release 增量实测约 107s）
  ├─ CMake configure（温热约 13s）+ NuGet/cppwinrt PreBuild（约 7s+）
  ├─ MSVC 编译链接 runner + 插件：本地串行；C++ 约 340s，其中 flutter_inappwebview_windows 71 源约 234–238s
  │    （`windows/CMakeLists.txt` 无 /MP；本地未设 CMAKE_BUILD_PARALLEL_LEVEL；CI 已有 4）
  ├─ cargokit（Cargo target 在 build/windows/x64/plugins/rhttp/cargokit_build）：未改 Rust 约 2.3s，首次约 45s
  ├─ install 拷贝（约 2.5–4s，无 Dart 改动的固定开销）
  └─ release 打包：Inno Setup（windows/build.iss，Compression=lzma、SolidCompression=yes）+ PowerShell Compress-Archive
```

**本地 Android（`fvm flutter build apk --release|--debug` / `flutter run`）**

```
fvm flutter build apk --release / --debug / flutter run
  ├─ dart hooks：cnativeapi 0.6.3（每 ABI 108 个 C++ 源，实测 x64 168s / arm64 183s / arm 215s）
  │    + avif_native/jxl_native（仓库内预编译 .so）+ sqlite3（GitHub 下载）
  ├─ Gradle 9.5.0 / AGP 9.3.1 / Kotlin 2.4.20 / compileSdk 36 / minSdk 24 / NDK 28.2.13676358 / CMake 3.22.1
  ├─ 6 个 CMake 插件模块（flutter_qjs、flutter_7zip、zip_flutter、lodepng_flutter、flutter_saf、jni）：
  │    默认按 4 个 ABI 编译（含从不打包的 x86）；实际 .o 在 pub-cache/模块源码的 android/.cxx
  ├─ cargokit Gradle 插件（packages/rhttp）：cargo target 在 build/rhttp/build
  │    - debug 强制追加 android-x86、android-x64（x86 在 Flutter 3.50.1 已完全不支持）
  │    - [profile.dev] opt-level=3；release [profile.release] thin LTO + codegen-units=4 + strip
  ├─ flutter_assemble kernel/AOT（3 ABI）
  └─ 4 个签名 APK：3 个 ABI split + universal（文件名/versionCode 受 doc/release-policy.md 约束）
```

**CI**
- `ci.yml`：Analyze（最新实测 49s，其中 analyze 22s）与 Test（461s，其中 Test 步骤 421s）并行，总 7m48s。Test 跑 `flutter test --exclude-tags environment`，默认并发 `max(1, CPUs~/2)`；受 `doc/release-policy.md:37` 约束不得直接提高并发。
- `release.yml`：checks、android、windows 三个 job 并行，publish 收尾。最新 tag `v2026.12.12`（run 51845032101）总 14m17s：Windows job 13m40s（Build Windows app 628s）、Android job 9m49s（Build signed APKs 463s）、checks 25s（复用 ci.yml 结论）、publish 25s。
- 缓存现状：Gradle（2.44GiB）、NDK+CMake（672MiB）、Android Rust target（367MiB）、Windows Rust target（131MiB）由 workflow 显式缓存；Flutter SDK/pub cache 由 `subosito/flutter-action@v2` 隐式缓存；**未缓存** `.dart_tool/hooks_runner`、`~/.cargo/registry`、`.dart_tool/flutter_build`、工程 `build/`。仓库 Actions cache 已用约 **9.56GiB / 10GB** 配额（doc/release-policy.md:39，22 项）。

### 1.2 最关键的耗时来源（有证据或明确标注为待测）

| # | 来源 | 证据与数值 | 影响场景 | 核验状态 |
|---|---|---|---|---|
| 1 | **Android cnativeapi hook**（window_manager→nativeapi→cnativeapi 0.6.3） | 本地单 ABI 实测 168/183/215s（另有 386s 离群）：`.dart_tool/hooks_runner/cnativeapi/{28500e7cb1,76ef1b2476,fd4ec6316f}/input.json→output.json`；`cnativeapi-0.6.3/hook/build.dart:21-62`。3 ABI 合计约 9.4 分钟（566s，三样本 168+183+215s 相加，推断）。Android 运行时不使用 window_manager/nativeapi。 | Android 冷构建、CI、debug↔profile 切换 | 已核验（confirmed） |
| 2 | **Windows cnativeapi hook** | 实测 99.5–123s/次（Windows x64 四个 config hash），CI 未缓存 hooks_runner，普通日志不单独显示耗时 | Windows 冷构建、CI windows job | 已核验 |
| 3 | **Windows C++ 插件**（初审未独立核验） | 本地 Windows Profile 总 493.7s（`performance-audit/win-run.20261222-235626/build.log:485`），其中 C++ 约 340s、flutter_inappwebview_windows 71 源 234–238s；无 `/MP`，本地无 `CMAKE_BUILD_PARALLEL_LEVEL`；CI Windows Build 628s 内部构成未拆分 | Windows 冷构建、CI | 初审未独立核验（verify=null）；CI 628s 已核验 |
| 4 | **Android 6 个 CMake 模块 4 ABI 编译** | 每模块 `obj/x86` 都生成且从不打包（app/build.gradle:49-56,96-107）；ninja 实测 flutter_qjs 单 ABI span 27–60s（as UART 日志 3z121n4z arm64 quickjs.c 58.7s 等），x86 占比约 16–25% | Android 冷构建、CI | 已核验；本地 clean 不删 .cxx 已纠正 |
| 5 | **CI 缓存浪费** | tag 作用域 pub cache 每标签 miss（Dependencies 42s + 保存 14.65s/172MiB；9 个 tag 约 1.5GiB 死重；cache 9.56GiB/10GB）；未缓存 `~/.cargo/registry`（243 registry 包）；Gradle 恢复 28–90s；Windows Flutter SDK 恢复 61–70s；checks 复用前仍先恢复 SDK 18s；rustup 每 job 15–19s 安装 5 个非 host target | CI 墙钟 + 配额 | 已核验 |
| 6 | **CI Test 421s** | 208 个测试文件中 7 个 `@Tags(['environment'])` 被排除，201 个套件；默认并发 2；`test/reader_chapter_direction_test.dart` 首条 testWidgets ≥514 次 settle（含连续模式额外 30ms 轮询），基础等待 6×30ms ≈ **≥92.5s**；固定等待/load-sensitive 竞态导致 9256588 的 `-j4` 被回退 | CI 墙钟、日常测试 | 已核验 |
| 7 | **Rust 构建** | 历史 e029087：同一新 target fat LTO/1CGU 111s、thin/1CGU 92s、thin/4CGU 54s；Android 3 ABI cargo 240s（753s 构建）；e875679 Windows Rust 占 10m14s 构建大部分。当前依赖 185（Win）/193（Android）节点，`Cargo.lock` 245 包（243 registry、0 git）。本地 Android debug 冷 cargo 实测 x64+i686 约 4m47s（12-26 20:33:36→20:38:23）；`[profile.dev] opt-level=3` | 冷构建、clean 后、CI 缓存 miss | 已核验（数字来自历史提交；本轮未构建） |
| 8 | **Dart 编译/测试体量** | 仓库 528 .dart/149,279 行；material_ui 1.13.0 lib 277 文件/270,623 行 + cupertino_ui 1.1.8 lib 56 文件/67,659 行（132 个锁定包 lib 共约 130 万行）；本地 clear 后全量测试 3m25s，analyze 11.2s；每次测试/构建冷启动前端编译与 201 次 flutter_tester | 日常测试、CI Test | 已核验（规模数字实测；耗时来自主检出） |

---

## 二、测量基线（动手前必做）

当前 worktree 自身**没有** `.dart_tool`/`build`；上述本地数字来自主检出 `F:/projects/venera-next`，可能混有历史会话/并发构建，**不是受控基线**。动手前按以下方式采集：

### 2.1 统一口径与记录字段

- 每条样本用外部计时：PowerShell `Measure-Command { ... }`，bash `time`；记录 `commit`、dirty 状态、Flutter 版本（3.50.1）、OS/CPU/RAM、JDK、`PUB_CACHE`、`GRADLE_USER_HOME`、`CMAKE_BUILD_PARALLEL_LEVEL`、目标 ABI、冷/热状态、改动范围（Dart-only / C++ / Rust / 配置）。
- 场景定义：
  - **冷构建**：新 worktree，或显式仅删除 `build/` 与 `.dart_tool/`（只在专门基线日做，日常不要 `flutter clean`）。
  - **热增量**：保留 `build/.dart_tool`，只改 1 行 Dart。
  - **原生热**：保留 target，只改 C++/Rust。
  - **CI 墙钟**：按 step 记录 startedAt/completedAt，同时标明 cache hit/miss；不带 hit 状态的历史数据不要直接平均。
- 每类至少 1 次冷 + 3 次热取中位数与 p90；Windows、Android、Profile、Release、Debug 不混比。记录到 `.dart_tool/performance-audit/build-baseline.<时间>/summary.json`（已被 gitignore）。

### 2.2 各维度采集命令/观测点

| 维度 | 采集方式 |
|---|---|
| Windows 本地 C++/CMake | 关闭运行中的 venera-lean 后：`Measure-Command { fvm flutter build windows --release }`；A/B：不设 vs `$env:CMAKE_BUILD_PARALLEL_LEVEL='8'`；同时检查 `build/windows/x64/**/*.vcxproj` 是否出现 `<MultiProcessorCompilation>true`、解码 `CL.command.1.tlog` 看实际 `/MP /GL /Gy /Zi` 参数、解析 `build.log` 末尾秒数（如 485 行）、按 `.obj` 的 mtime 统计 `flutter_inappwebview_windows`/runner 首尾与各插件耗时。 |
| Windows native hook | 对比 `.dart_tool/hooks_runner/<pkg>/<hash>/{input,output}.json` 的 mtime；`fvm flutter build windows --release -v` 过滤 `Skipping build for|Rerunning build for|Recompiling`；`du -sh .dart_tool/hooks_runner build/native_assets`。 |
| Windows Rust/cargokit | `Measure-Command { cmake --build build/windows/x64 --config Release --target <cargokit target> }` 或观察 `rhttp.dll` mtime 间隔；冷/热分别测；检查 `CARGO_LOG=cargo::core::compiler::fingerprint=info` 的 Fresh/Dirty。 |
| Windows Profile / 性能基线 | `pwsh tool/test_performance_windows.ps1 -Runs 1`（注意脚本每次把含时间戳的 PERF_OUT 塞进 dart-define，见 P0-7）；读 `build.log` 的 assemble/AOT、configure、NuGet、install 时间戳。 |
| Android hooks/Gradle | `fvm flutter build apk --release --no-pub -v`、`--debug -v`；对照 `.dart_tool/hooks_runner/<pkg>/<hash>/input.json→output.json` 与 `build_hooks_result.json`（记录 3 个 ABI）；`du -sh build/rhttp/build build/<module>/intermediates/cxx`；`gh`/本机 Gradle daemon 日志记 `BUILD SUCCESSFUL in`。 |
| Android 单 ABI 与 APK 内容 | `adb -s <id> shell getprop ro.product.cpu.abi`；对比 `--target-platform` 前后 `build/unit_test_assets`、`build_hooks_result.json`、AOT stamp；用 python zipfile 列出每个 APK 的 `lib/<abi>/*.so`（注意区分预编译 AAR 库与 libapp.so/项目原生库）；核对 4 个 release APK 文件名与 versionCode。 |
| Android C++ 模块 | 解析各插件 `android/.cxx/**/.ninja_log` 的 start/end（compile_sum、link_sum、span），统计 `obj/` 下 ABI 目录；确认 x86 是否仍生成。 |
| CI | `gh run view <run> --json jobs` 记每个 step 的 startedAt/completedAt；`gh run view <run> --job <id> --log` 看 `Cache hit/Cache not found/Cache saved/not saving cache`；缓存用 `gh api repos/Arteiimis/venera-lean/actions/caches`；记录 run id 与 tag/分支。由于 Windows Build 历史在 373–650s 波动、Android 有时长于 Windows，至少取多 run 中位数。 |
| CI Test | `fvm flutter test --exclude-tags environment --reporter=json --file-reporter=json:test-timings.json --no-pub`；注意 JSON reporter 只给 testStart→testDone，不给 suite 加载/编译前耗时，加载耗时用 `-v` 或分阶段日志。 |
| 依赖/缓存体积 | 冷/热 `Measure-Command { fvm flutter pub get }`；`fvm flutter pub get -v` 看 8 个 git 仓库 clone/fetch；空 `PUB_CACHE` 与 `--offline` 对照。 |
| 打包环节 | `Measure-Command { pwsh windows/build_installer.ps1 }`（`windows/build.iss` 含 `{{version}}`/`{{root_path}}` 等占位符，须由脚本替换后写 `build/windows/installer.iss` 再调 ISCC；脚本优先取 PATH 里的 `iscc`）与 `Measure-Command { Compress-Archive ... }`；对比多线程 zip/不同压缩档的耗时与体积（当前本机无 ISCC，未测）。 |

### 2.3 当前可用的“既有数据”及其限制

- 最新 CI：`v2026.12.12` run 51845032101 总 14m17s（Windows 820s/628s Build；Android 589s/463s Build；checks 25s；publish 25s）；master CI run 51844070648 总 7m48s（Analyze 49s；Test 461s/421s）。这是目前最可信的 CI 基线，取代旧 e875679 的 18m30s/12m35s 等历史数字（旧数字来自 Dec 6，早于 native asset hooks 迁移）。
- 历史 tag 波动：Build Windows app v12.4–v12.12 为 650/624/517/373/599/630/426/498/628s；Build signed APKs 577/478/585/576/612/374/595/400/463s；v12.7 Android 691s > Windows 508s、v12.10 Android 614s > Windows 574s。**单次 A/B 不可靠**。
- 本地数据：主检出 Profile 493.7s（无 metadata，是否完全冷未知）、Release Dart 增量 assemble 107s、全量测试 3m25s、analyze 11.2s、cnativeapi 单 ABI 168–215s、rhttp debug 冷 ~4m47s。均需在新 worktree 用统一口径复测。

### 2.4 仍属推测、必须实测确认的关键假设

1. **Cargo 因 `~/.cargo/registry` 未缓存 + 新解压源码 mtime 新于 target 产物，导致依赖重编**：机制与缓存保存顺序自洽，但未做 A/B；加入 registry 后实际省多少（下载/解压 vs 重编）未证。`Cargo.lock` 243 个 registry 条目不等于单 target 实际下载数。
2. **CI 缓存 `.dart_tool/hooks_runner` 的命中率与收益**：CI worker 工作区路径稳定（Windows 日志 `D:/a/venera-lean/venera-lean`）理论上可跨 run 复用，但缓存 key 中的 PATH/TEMP/APPDATA、runner 镜像、MSVC/GTK 版本必须纳入；命中失败会安全 miss。Linux cnativeapi 编译耗时未测。
3. **`/MP` 与本地 `CMAKE_BUILD_PARALLEL_LEVEL` 的真实收益与内存峰值**：CI 已设 4 时 Windows 构建仍 623.8s（4 vCPU）；16 核本机不设 vs 8 的 A/B 未做；本机物理内存约 32GB（`TotalPhysicalMemory=34,204,610,560`，不是 17GB；16969748480 是可用内存记录）。
4. **Windows Build 628s 的内部构成**：当前非 `-v` 日志只能看到 20:45:06–20:51:02 的 MSVC 警告与 20:53:47 结束，20:51:02 后还有约 165s 静默段，无法判断 cargo / Dart AOT / cnativeapi hook / MSVC 插件各占多少；`/MP` 可能打不中真正大头。
5. **Android 单 ABI 的收益**：Flutter hooks/AOT 已跟随 `--target-platform`（主检出 `build_hooks_result` 9b028… 仅 arm64；AOT stamp 仅 arm64），真正不跟随的是 6 个 CMake 库模块和 app 的 splits/abiFilters；收益应按“hooks + AOT + 库模块 CMake”的冷/热 A/B 计，不能沿用旧 240s。
6. **CI 是否从 Gradle build cache 恢复 AGP externalNativeBuild 任务**：CI 缓存 `~/.gradle/caches` 含 `build-cache-1`（本地 1.4G），本地 daemon 见 207 tasks FROM-CACHE，但 CI 日志未确认 CMake 任务命中。
7. **JDK 不一致 / 跨盘 PUB_CACHE 的当前影响**：历史提交 5c73ec3、e096f0b 记录 KGP 跨盘与 JDK25 问题；但 12-26 两次 JDK25 daemon 构建均成功（4m30s/4m28s），说明当前并非必然阻断，需受控对比。
8. **Gradle configuration cache 的阻断**：从源码可见 FlutterTask/BaseFlutterTaskHelper/cargokit 在执行期访问 `project`，本机未实跑 `--configuration-cache` 验证失败形态。
9. **打包（Inno/zip）耗时**：本机未装 ISCC，完全未测。
10. **Defender 扫描/磁盘速度**：纯假设，无测量。

---

## 三、分级建议

### P0 — 立即做（低风险、小改动）

#### P0-1 Android 跳过 cnativeapi 原生资产 hook（最大 Android 单项收益）

**做什么**：在根 `pubspec.yaml` 新增（当前 `pubspec.yaml:104-113` 无 `hooks` 段）：
```yaml
hooks:
  user_defines:
    cnativeapi:
      skip_platforms: [android]
```
**为什么**：cnativeapi 0.6.3 README 明确支持 `skip_platforms`（`D:/pub-cache/hosted/pub.dev/cnativeapi-0.6.3/README.md:25`、`hook/build.dart:444-461`）；window_manager 0.7.2 → nativeapi 0.6.3 → cnativeapi 0.6.3（`pubspec.yaml:16`、`pubspec.lock:115-122`）在 Android 仅提供桌面窗口能力，仓库所有 `currentWindow`/`WindowPlacement` 调用均在 `App.isDesktop`/`App.isMobile` 守卫内（`lib/main.dart:34,51-59`、`lib/pages/reader/reader.dart:1273,1280,1301`、`lib/utils/data_sync.dart:102`、`lib/components/window_frame.dart`），Android 运行时不使用该库。实测 Android 单 ABI hook 耗时 168/183/215s（`cnativeapi/{28500e7cb1,76ef1b2476,fd4ec6316f}`）。
**预期收益与成本**：成本低（3 行 YAML）；预计消除 Android 3 个 ABI 的 cnativeapi 编译（本地样本相加约 9.4 分钟（566s）；CI 亦省对应时间，历史单 ABI 构建中 cnativeapi 占约 62%–69%；另消除 debug↔profile 因 `linking_enabled` 不同产生的两套重编，并少打包 1.1–1.5MB/ABI 的 `libcnativeapi.so`）。对 Windows 无效，且 **不能** 跳过 Windows/Linux（宿主测试会真实调用 WindowFrame → `currentWindow`，ci.yml:48-51 安装 GTK/X11 正是运行/编译需要）。
**风险/前置验证**：仅 skip `android`，务必保留 Windows/Linux。上线前用 Android release APK 做冷启动 + 进入阅读器 smoke test，并跑现有 Android 集成/性能脚本确认无间接 nativeapi 调用。
**影响场景**：Android 冷构建、CI Android/Test、本地 Android；不改善热增量（热缓存本来命中）。核验状态：verified。

#### P0-2 修正 Cargokit Android debug 的 ABI 列表（去重并停止无条件追加 x86/x64）

**做什么**：修改 `packages/rhttp/cargokit/gradle/plugin.gradle:141-147`：删除 debug 分支中 `platforms.add("android-x86")` 与 `platforms.add("android-x64")`，并对 platforms 去重（例如 `def platforms = com.flutter.gradle.FlutterPluginUtils.getTargetPlatforms(project).collect().unique()`，注意 `getTargetPlatforms` 可能返回不可变列表）。
**为什么**：Flutter 3.50.1 默认平台为 `[android-arm, android-arm64, android-x64]`（`D:/scoop/persist/fvm/versions/3.50.1/packages/flutter_tools/gradle/src/main/kotlin/FlutterPluginConstants.kt:48-53`）；`flutter run` 按设备传单架构（`android_device.dart:563-565`）；`app/build.gradle` 的 ABI 过滤为 3 个、不含 x86。x86 在 Flutter 3.50.1 已**完全移除支持**（`FlutterPluginConstants.kt:43` 注记 #169884；`android_device.dart:534-540` 直接拒绝 `CpuArch.x86`），且 `-Ptarget-platform=android-x86` 会被 `FlutterPluginUtils.kt:559-571` 直接抛 `Invalid platform`，**不存在保留旧 x86 模拟器的 opt-in 路径**。实测 BuildGradle 与 ArtifactProvider 不去重、逐项调用 `rustup run cargo build`（`build_gradle.dart:23-31`、`artifacts_provider.dart:50-91`）；rust-toolchain.toml 未列 i686，首次还会触发 `rustup target add`（本地 i686 std 约 120MiB）。
**预期收益与成本**：低改动成本；预计 arm64 真机 `flutter run` 的 Rust 目标数 3→1，`flutter build apk --debug` 的 cargo 调用 5 次/4 个唯一 ABI → 3 次/3 个 ABI，并去掉 i686 下载/产物体积；release 3 ABI 不受影响。
**风险/前置验证**：风险很低（x86 本就无法在 Flutter 3.50.1 运行/打包）；确认无自定义脚本依赖 `android-x64` 重复项；debug 单目标构建后核对 APK `lib/` 清单。
**影响场景**：debug 冷构建、本地 `flutter run`；不影响 release/CI release。

#### P0-3 修复 Cargokit 每次构建误调用 `rustup toolchain install 1.85.1`

**做什么**：修改 `packages/rhttp/cargokit/build_tool/lib/src/rustup.dart:48-70`：`_getInstalledToolchains` 目前只保留 `^(stable|beta|nightly)` 前缀，导致固定版本 `1.85.1-x86_64-pc-windows-msvc` 被过滤掉；改为匹配 manifest 里的实际 toolchain（如 `1.85.1` 前缀）或不再按 stable/beta/nightly 过滤。
**为什么**：实测本机 `rustup toolchain list` 输出 `stable-x86_64-pc-windows-msvc (default)`、`1.85.1-x86_64-pc-windows-msvc (active)`、`1.99.1-x86_64-pc-windows-msvc`；`_installedTargets('1.85.1')` 永远为 null，`Rustup.prepare` 每次 build_tool 运行都会再次执行 `rustup toolchain install 1.85.1`（`builder.dart:111-127`），并先在构造函数跑一次 `rustup target list --toolchain stable --installed`。每次 Android Gradle 或 Windows CMake 构建都多出这些子进程；rustup（本机 1.29.4；CI 日志亦可见）会打印 auto-install 弃用告警。
**预期收益与成本**：低改动；每次原生构建省若干 rustup 子进程（估计亚秒到数秒），避免离线/慢网环境恶化；不改变 1.85.1 工具链版本约束。
**风险/前置验证**：修复后必须验证“工具链确实缺失时仍会安装”；用 `rustup toolchain list`、`-v` 日志确认不再出现 `rustup toolchain install`。
**影响场景**：Android/Windows 增量构建、日常开发循环。

#### P0-4 Windows 本地构建启用 CMake 并行（与 CI 对齐）

**做什么**：在 `tool/test_performance_windows.ps1`（149 行调用 Flutter 前）增加 `-Jobs` 参数，仅在环境变量未设置时设置 `$env:CMAKE_BUILD_PARALLEL_LEVEL = "$Jobs"`（默认如 `[Math]::Min(8,[Environment]::ProcessorCount)`，可覆盖）；本地直接构建时也在 shell 设置同一变量，并在 AGENTS/README 说明。CI 保持 `release.yml:161-164` 的 4。
**为什么**：`release.yml:161-164` 已写明 Flutter 调用 `cmake --build` 不带 `--parallel`，MSBuild 会单节点；`flutter_tools/lib/src/windows/build_windows.dart:244-253` 确未传 `--parallel`；CI 设置了该变量而本地脚本没有。CMake 手册确认该变量等价 `--parallel`。
**预期收益与成本**：低改动；冷 Profile/Debug 的 C++ 阶段应缩短（收益未实测，必须 A/B），热增量影响小；CI 不变。
**风险/前置验证**：内存压力（本地 32GB 物理内存；同时有 Gradle `-Xmx6G` 等时降低 Jobs）；只影响并行度，不改变编译选项/产物。做“未设置 vs 8”冷/热 A/B。
**影响场景**：本地 Windows 冷构建、切换 Debug/Profile/Release 配置、日常 `flutter run` 首次原生编译。

#### P0-5 顶层 Windows CMake 为 MSVC 启用 `/MP`

> 该建议依赖 `windows-cpp` 维度的初审（该维度无独立核验），请以 A/B 结果为准。

**做什么**：在 `windows/CMakeLists.txt` 第 6 行 `cmake_policy(...)` 之后、`add_subdirectory`/`include(flutter/generated_plugins.cmake)` 之前加入：
```cmake
if(MSVC)
  add_compile_options(/MP)
endif()
```
可先用 `/MP4` 或 `/MP8`（与 `CMAKE_BUILD_PARALLEL_LEVEL` 相乘时控制订阅数）。CI 保留 `CMAKE_BUILD_PARALLEL_LEVEL=4` 起步。
**为什么**：`windows/CMakeLists.txt:32-38` 的 `apply_standard_settings` 只有 `/W4 /WX`、`/EHsc` 等，无 `/MP`；生成的 vcxproj 无 `<MultiProcessorCompilation>`，CL tlog 无 `/MP`；`flutter_inappwebview_windows` 的 `windows/CMakeLists.txt:239-246` 自定义设置只有 `/W4 /wd"4100" /EHsc /bigobj`（233-237 行注释说明刻意不加 `/WX`），无 `/MP`（225-228 行 `/arch:AVX2` 仅属 fallback 分支），71 个源文件在单个 `cl.exe` 中编译，实测 234–238s（初审）。
**预期收益与成本**：小改动；若 C++ 编译确为主导，预计本地 C++ 340s → 80–140s、inappwebview 234–238s → 40–70s（估计，未测）；CI 4 vCPU 上 inappwebview 约 60–90s（估计）。**注意**：对 cnativeapi 的 native_toolchain_c 单次 cl.exe 调用无效（它不走 CMake），需靠缓存 hooks_runner 或上游给 cnativeapi 加 `/MP`；`windows/CMakeLists.txt` 的全局 `/MP` 也不能用 `CL` 环境变量注入到 hooks（hooks_runner allowlist 不含 CL）。
**风险/前置验证**：内存峰值上升；`/MP` 与 `/Gm`、`#import`、某些 PDB 选项冲突，`/WX` 会放大警告；先做 A/B，检查 vcxproj 出现 `<MultiProcessorCompilation>true</MultiProcessorCompilation>`、tlog 出现 `/MP`，跑 `pwsh tool/test_performance_windows.ps1` 帧基线确认无回归。不要同时改 `/O2`、`/GL` 或 `/WX`。
**影响场景**：Windows 冷构建、CI windows job、本地 Profile/Debug 首次原生编译。

#### P0-6 显式 `pub get` 之后给所有 flutter 命令加 `--no-pub`

**做什么**：
- `.github/workflows/ci.yml:31` → `flutter analyze --no-pub`；`:55` → `flutter test --exclude-tags environment --no-pub`；
- `.github/workflows/release.yml:54,64,146,186` 对应命令末尾追加 `--no-pub`；
- `tool/test_performance_windows.ps1:149` 加 `--no-pub`；
- 本地约定：首次或改 `pubspec*` 后执行一次 `fvm flutter pub get`，随后 `--no-pub`。
**为什么**：`flutter_command.dart:306,1645-1651` 的 `shouldRunPub` 默认 true 且 `cachePubGet=true`，`dart/pub.dart:348-390` 在 checkUpToDate 时仍启动 `dart pub check-resolution-up-to-date` 子进程；analyze/test/build_apk 都暴露 `--no-pub`（`analyze.dart:90`、`test.dart:82`、`build_apk.dart:30-35`、`common_options.dart:45-49,388-405,509-522`）。
**预期收益与成本**：低改动；每次命令省一个 Dart 子进程。核验纠正：隐式第二次 pub get 在 resolution 已最新时多走快路径（`Skipping pub get: resolution up-to-date.`），收益为亚秒到数秒，不是分钟级；本地高频调用可累积。
**风险/前置验证**：若 `pubspec/lock` 已变而未重跑 pub get，`--no-pub` 会使用旧 package_config；CI 保留紧邻的 `flutter pub get` 步骤即可。注意 `release_workflow_test.dart:133-145` 的子串断言，追加参数仍满足。例外：Android release 构建不能加 `--no-pub`；Flutter 3.50 只在命令自身的 pub 阶段按 releaseMode 过滤 `dev_dependency`，跳过 pub 会沿用 `flutter pub get` 生成的含 `integration_test` 的 `GeneratedPluginRegistrant`，导致 release javac 失败（`release.yml` 保持 `flutter build apk --release`）。
**影响场景**：CI（每步骤一次）、日常 analyze/test/build。

#### P0-7 性能脚本把 `PERF_OUT` 从编译期 dart-define 改为运行期环境变量

**做什么**：
- `integration_test/performance_frames_runner.dart:11` 与 `integration_test/performance_frames_test.dart:9` 改为优先读取 `Platform.environment['PERF_OUT']`，保留 `const String.fromEnvironment('PERF_OUT')` 作为回退；
- `tool/test_performance_windows.ps1:143-149` 不再把含时间戳的 `$jsonlPath` 传入 `--dart-define=PERF_OUT=...`，改为在 `Start-Process` 时注入 `$env:PERF_OUT`；可选加 `-SkipBuild`（配合 commit/dirty/defines 的 sidecar 校验）。
**为什么**：`--dart-define` 计入 `assemble.dart:267-330` 的 Environment defines，进而进入 `build_system.dart:356-373` 的 build 目录 hash；主检出实测 12-26 Release 构建（C++ 未重编）`flutter_assemble` 仍耗时 107s（kernel 61s + AOT 36s），12-22 Profile 约 37s，原因就是 `PERF_OUT` 含运行时间戳目录。`integration_test/perf_metrics.dart:296,317` 已有从 `Platform.environment` 读运行期元数据的先例。
**预期收益与成本**：小改动；同一构建重复采样不再触发 kernel+AOT 重建，每次省约 40–100s（实测依据）；首次构建仍完整编译。
**风险/前置验证**：确保 `flutter run`/`flutter drive`/直接启动 exe 都能拿到环境变量；Profile 上复跑一次基准确认输出 JSONL 写入正常；启用 `-SkipBuild` 必须有 sidecar 防呆。
**影响场景**：本地 Windows 性能基线循环、日常 Profile 重跑。

---

### P1 — 短期做（需改配置/脚本/CI）

#### P1-1 修复 `reader_chapter_direction_test` ≥90s 固定等待 + 处理 load-sensitive 测试与 CI 并发

**做什么**：
1. `test/reader_chapter_direction_test.dart:22-52,122-130,132-490,593-611`：嵌套循环（6 ReaderMode × 2 reversed × 4 displayOrder 等）首条 testWidgets 至少 514 次 `settle()`，基础等待 6×30ms（连续模式还会追加 30ms 轮询）；第二条 testWidgets 为 3×20ms、6 个用例各 ≥15 次。改用条件等待（如沿用 `_waitForContinuousImages` 思路等待具体状态/图片解码完成），拆分/精简重复断言。
2. `test/home_layout_test.dart:154-161`：当前 finally 只有 `pumpWidget(SizedBox())`、favorites.close、restoreMemorySnapshot、reset view、deleteTempDirectory；改为按 `test/support/appdata_scope.restore`（`test/support/appdata_scope.dart:42-52`）的顺序：`pump(600ms)` → `pumpWidget(SizedBox())` → `await tester.runAsync(appdata.flushPendingWrites)` → 恢复 debugWriteExecutor/dataPath → `deleteTempDirectory` → 最后 `restoreMemorySnapshot`。
3. `test/project_notice_test.dart:90-99`：用 `tester.runAsync` 等待 `ProjectNoticeReceipt.isAcknowledged()` 或确认流程 future，再 pumpAndSettle；tearDown 不要在异步写回执完成前删 root。
4. 保持 `package:test` 默认并发（`doc/release-policy.md:37`；不加 `--concurrency`/`-j`），先修固定等待与收尾竞态；若后续要试验 `--concurrency 4`，需维护者另行批准 policy 变更，并在修复后的实验分支连续多轮 CI 验证无新竞态后才能改 `doc/release-policy.md:37`，不作为直接落地方案。可选：新增 `dart_test.yaml` 给相关文件声明 `load-sensitive` 标签，配合 P2-9 按文件拆 job 缩短墙钟。
**为什么**：`reader_chapter_direction_test.dart` 原始结构在 commit 9256588 时已存在（765 行/54 settle）；按源码静态计数首条用例 ≥514 次 settle、基础等待 ≥92.5s（另有连续模式 30ms 轮询），很可能是单套件最大耗时与负载敏感 flaky 主因。`home_layout_test` 的收尾写盘竞态正是 9256588 中 `-j4` 崩溃（442 passed 仍 exit 1）的原因；`doc/release-policy.md:37` 与 `ci.yml:53-55` 规定默认并发。`9256588` 实测 `-j4` 在 4 vCPU runner 将 test 步骤减半但失败；当前 201 套件需重新测量。
**预期收益与成本**：中等改动；`reader_chapter_direction_test` 修复可省 ≥92.5s/次 CI/本地全量，并可能移除默认并发下的 flaky 诱因。提高并发或按文件拆 job（P2-9）均需先有修复后的多轮稳定数据再评估；拆 job 的每个 job 会重复承担资产构建、原生 hook 与依赖编译，需计入净收益。
**风险/前置验证**：改条件等待不能削弱断言或引入假异步死锁；仅隔离 3 个文件不能证明其余 198 个套件在提高并发后无新竞态，任何并发调整都需连续多轮 CI；不得删减 `@Tags(['environment'])` 测试范围。
**影响场景**：CI Test 421s、本地全量测试 3m25s、日常测试循环。

#### P1-2 CI 缓存改为「master 落地、tag 只读复用」，阻止 tag 写 pub cache 副本

**做什么**：
1. 文档与流程（`doc/release-policy.md:23,37,39`）：写明锁文件/Flutter 版本变更后，打 tag 前先 `gh workflow run release.yml --ref master -f build_only=true` 预热缓存；把现在的 `--ref master` 命令补上 `-f build_only=true`（`build_only` 默认 false，release.yml:8-11、24）。
2. `release.yml:167-171` Windows job：把 flutter-action 的 pub-cache 隐式缓存关闭（`pub-cache: false` 或固定 `PUB_CACHE` 后显式管理），改用 `actions/cache/restore@v5`（key 含 `pubspec.lock` 哈希 + Flutter 版本 + runner OS，不带 restore-keys 或只按同 OS）恢复；`actions/cache/save@v5` 仅在 `github.ref == 'refs/heads/master'` 且 miss 时执行。
3. 同样审计 `ci.yml:23-27,41-45` 的 flutter-action 隐式 pub 缓存（非默认分支/PR 也会写 ref 隔离副本）。
**为什么**：`release.yml:167-171` 使用 `subosito/flutter-action@v2`；action.yaml 在 `cache=true` 且 pub-cache 为空时用 actions/cache 缓存 PUB_CACHE，key 末尾 `hashFiles('**/pubspec.lock')` 且无 restore-keys。实测最新 tag Windows 日志 20:42:11 `Cache not found`，Dependencies 42s，20:54:10–23 保存 14.65s/Sent 180,703,160 bytes；Actions API 显示 22 项 9.56GiB/10GiB，flutter-pub 2.68GiB，9 个 tag 同 key 各 172MiB（约 1.5GiB 死重）；master 的 Linux pub cache 可被 tag 命中，说明默认分支缓存可跨 ref 读取而 tag 之间不可见。
**预期收益与成本**：中改动；最新 Windows tag 预计省 Dependencies 42s→约 3s + 保存 14.7s ≈ 57s/标签（实测对照 master dispatch 的 Dependencies 3s）；同时止住约 1.5GiB 配额消耗，避免挤出 Gradle/Flutter SDK 缓存。
**风险/前置验证**：预热必须发生在打 tag 之前，否则 tag 仍冷缓存并可能写到标签 ref；缓存 key 要含 Flutter 版本与 runner 镜像（否则镜像升级导致环境哈希失效且旧 key 不可更新）；保留 `pub get` 步骤；不改变任何检查、签名与产物。
**影响场景**：CI 发布墙钟、Actions 配额。

#### P1-3 CI Rust 缓存纳入 `~/.cargo/registry` 并轮换 key

**做什么**：在 `release.yml:106-113` 与 `175-181` 的 Cache Rust 步骤的 path 追加 `~/.cargo/registry`（**不要**加 `~/.cargo/git`：Cargo.lock 中 git 来源为 0）；同时把主 key 前缀改为 v2/日期（如 `rust-android-ndk-28.2-api-24-v2-...`、`rust-windows-v2-...`），因为旧 key 命中时 actions/cache 会 `not saving cache`，不会保存新增路径。
**为什么**：两处 Rust 缓存只含 `build/rhttp/build` 和 `build/windows/x64/plugins/rhttp/cargokit_build`；Cargo.lock 共 245 包、243 个 registry、0 git。最新日志 Android Rust cache 367MiB 恢复 6s 后：20:44:13→20:45:01（47.9s）、→20:45:39（37.7s），前两个 ABI 共 85.6s；20:50:35 明确 `Cache hit ... not saving cache`；Windows 同样 not saving。合理推断：未缓存的 registry 每次下载/解压 243 个 crate；若 Cargo 因解压源码 mtime 新于 target 产物而判 Dirty，还会触发依赖重编（**待 A/B 验证**）。
**预期收益与成本**：低-中改动；下载/解压节省确定但秒数未知；若 mtime 假设成立，可能省 Windows 1–3 分钟、Android 30–90 秒（推断）。新增约 100–300MiB 配额压力，必须与 P1-2 释放的配额一起做。
**风险/前置验证**：先做带 `-v`/时间戳的 A/B（同 job 对比加入前后 `Compiling` 行数与 ABI 间隔）；确认 Windows `~` 展开为 `C:/Users/runneradmin/.cargo`；若 registry 用其他新鲜度判定，则只赚下载/解压；不得改动 release LTO/profile。
**影响场景**：CI Android/Windows 墙钟、配额。

#### P1-4 CI 缓存 `.dart_tool/hooks_runner`（CI 自产、稳定 worker 路径）

**做什么**：在 `ci.yml` 的 test job 与 `release.yml` 的 windows job（以及未采用 P0-1 时的 Android）增加 `actions/cache@v4`，path 至少：
```
.dart_tool/hooks_runner/cnativeapi
.dart_tool/hooks_runner/sqlite3
.dart_tool/hooks_runner/avif_native
.dart_tool/hooks_runner/jxl_native
.dart_tool/hooks_runner/shared
```
key 含 `runner.os`、`runner.arch`、Flutter 3.50.1、`hashFiles('pubspec.lock','pubspec.yaml','rust-toolchain.toml')`、runner 镜像版本（`ImageOS`/`ImageVersion` 或 MSVC/GTK 包版本）以及 NDK/CMake 版本；不要缓存 `objective_c`（本地多配置累计 117MB，单配置约 11–12MB）。同时审计 `run_build_tool.cmd:44-81`/`.sh:59-77` 的 mtime 目录哈希（新 checkout 会让 build_tool 的 `.dill` 失效，重跑 `dart pub get --no-precompile` + compile kernel），可评估改为内容哈希。
**为什么**：两个 workflow 的缓存均不含 `.dart_tool`（release.yml:90-113,175-181）；`cnativeapi` hook 每次从源码编译 108 个 Android / 111 个 Windows C++ 文件，本地单目标 99–214s；Windows 日志 20:45:06–20:51:02 之外的静默段也无法排除其耗时。CI 自产缓存路径稳定（Windows 日志工作目录 `D:/a/venera-lean/venera-lean`），本地 `F:/projects/...` 的绝对路径不影响 CI 自身缓存（核验纠正了“绝对路径必然不可缓存”的过宽结论）。`shared` 还保存 avif/sqlite3 下载（avif Windows gz 829,690B；sqlite3 首次 1.48–2.00s）。
**预期收益与成本**：中改动；若命中，Windows/Linux test 的 cnativeapi 编译基本消失；Android 采用 P0-1 后不需要；单配置缓存体积需实测（本地多配置 845MB，单配置按 42MB~ 估算），须控制在 10GB 内。
**风险/前置验证**：hooks_runner 的失效判定包含 PATH/TEMP/APPDATA 等 allowlist 环境变量与 runner 镜像，key 必须覆盖；镜像升级导致哈希变化时旧 cache 不可被新 key 覆盖，需在 key 中加入镜像/版本；`build_hooks_result.json` 含绝对路径（本地 `F:/...`）但 CI 自有路径固定；需用 `-v` 日志确认 `Skipping build for` 且产物正确；不要跨 OS/架构复用。
**影响场景**：CI（尤其 Test job 421s 与 Windows Build 628s）、配额。

#### P1-5 精简 CI Rust 工具链安装与 targets

**做什么**：
1. `rust-toolchain.toml:3` 删除两个 Apple target（`aarch64-apple-darwin`、`x86_64-apple-darwin`；AGENTS 明确只维护 Windows/Android）。若要 Windows job 不装 Android target，可把 targets 从文件移除，改由 Android job 显式 `rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`（本地 Android 开发者由 `builder.dart:119-121` 自动 add 缺失 target）。
2. `release.yml:88-89` 与 `172-174` 的 `rustup show` 改为显式 `rustup toolchain install 1.85.1 --profile minimal --no-self-update` + 平台所需 targets；注意仍存在 `rust-toolchain.toml` 时 `rustup toolchain install` 是否自动带入文件 targets 需实测确认（必要时用 `RUSTUP_TOOLCHAIN` 或在不含工具链文件的目录安装）。
**为什么**：实测日志 Android rustup 15s、Windows 19s，均打印 `info: downloading 8 components` 并安装 host + 5 个非 host target（含 2 个 Apple、Windows 还含 3 个 Android）；runner 预装 Rust 1.100.1/rustup（本机 1.29.4），无 1.85.1，故每 job 重新下载；本机 1.85.1 工具链 1864MiB、share/doc 661MiB，两 Apple target 243MiB（116+127）、三 Android target 365MiB（123+110+132），各 target 110–132MB。
**预期收益与成本**：低改动；按组件数线性估算每 job 省约 5–10s（未实测）；本机减少约 243MiB 无用 std 与 docs；消除 rustup 1.29 auto-install 弃用告警；不缓存 `~/.rustup`（约 1GB+/OS，配额不划算）。
**风险/前置验证**：改 `rust-toolchain.toml` 会改变 `release.yml:111,179` 的 hashFiles primary key，但两处 Cache Rust 都带 restore-keys 前缀（`release.yml:112-113,180-181`），会恢复旧 target 缓存，不会触发一次全冷 cargo；master 上 primary miss 后会保存新 primary key，先按 P1-2 在 master 预热可让 tag 直接命中新 key；确认 runner 不依赖 rustfmt/clippy/docs；不改变 1.85.1 版本约束与产物。
**影响场景**：CI Android/Windows 固定开销、本地工具链磁盘。

#### P1-6 checks job 复用 CI 前移并覆盖 workflow_dispatch

**做什么**：`release.yml:34-48` 的 `Look for a CI run` 移到 checkout 之后、`flutter-action`（29-33）之前；只给 `subosito/flutter-action`（29-33 行）加 `if: steps.ci.outputs.skip != 'true'`（`Validate version metadata` 与 `Whitespace check` 不依赖 Flutter，须保持始终执行）；把复用条件从 `startsWith(github.ref, 'refs/tags/')` 扩到 `workflow_dispatch`（仍限定同一 HEAD SHA 的 ci.yml status=success，查不到/失败则回落全量 analyze+test）；同步更新 `doc/release-policy.md:37`。
**为什么**：最新 tag checks 25s，其中 flutter-action 18s（SDK 恢复 14s + pub 3.2s），复用命中后这些全被跳过；`v12.5` 首版 checks 44s 中 flutter-action 32s。复用查询只做 checkout+git+gh，不需要 Flutter。`doc/release-policy.md:23` 的 `gh workflow run release.yml --ref master` 默认 `build_only=false`，会重复约 4m11s 的 analyze+test（run 47647798417：checks 4m11s，其中 Test 3m26s、Analyze 14s，总 12m26s）。
**预期收益与成本**：低改动；最新 tag checks 25s→约 3s（省 18–32s runner 分钟，非发布墙钟）；master 预验证 dispatch 省约 4m11s 重复测试；只省 runner 分钟。
**风险/前置验证**：确保查询的是同一 commit 的 ci.yml 成功结论；`actions:read` 权限已有；未命中时仍必须完整检查；需要 policy 认可 workflow_dispatch 复用 CI 结论并更新文档。
**影响场景**：CI 发布 checks、维护者预验证流程。

#### P1-7 Android 6 个 CMake 模块收窄到 3 个发布 ABI（并跟随 target-platform）

**做什么**：在 `android/build.gradle` 现有 `subprojects { sub -> sub.afterEvaluate { ... } }` 块中，对非 `:app` 且含 `externalNativeBuild.cmake` 的库模块设置：
```groovy
def androidExt = sub.extensions.findByName('android')
if (androidExt?.externalNativeBuild?.cmake != null && sub.path != ':app') {
  androidExt.defaultConfig.ndk.abiFilters.clear()
  androidExt.defaultConfig.ndk.abiFilters.addAll(['armeabi-v7a', 'arm64-v8a', 'x86_64'])
}
```
若存在 `target-platform` 属性（Flutter CLI 会传 `-Ptarget-platform=...`），映射为对应 ABI 子集。排除 `:rhttp`（cargokit 无 `externalNativeBuild.cmake`，由自身 `getTargetPlatforms` 控制）。可选清理 `packages/flutter_saf/android/build.gradle:21-29` 的 splits（其对库模块的效果未证实，不作依赖）。
**为什么**：6 个模块的 `.cxx` 与 `intermediates/cxx` 均生成 4 个 ABI（含从未出现在 APK 的 `obj/x86`）；app 只打包 `armeabi-v7a/arm64-v8a/x86_64`（`android/app/build.gradle:49-56,96-107`）；ninja 样本中 x86 占各模块约 16–25%。Flutter 3.50.1 的 `FlutterPlugin.kt:386-440` 只对 ApplicationExtension 设置默认 ABI，库模块不受 app split 控制。注意实际 `.o` 在 pub-cache/模块源码的 `android/.cxx`（被 gitignore），本地 `flutter clean` 不会删它们；CI 全新 runner 才会真冷编。
**预期收益与成本**：中改动；预计减少这些 CMake 模块约 15–25% 冷编量（单次 local 快照 flutter_qjs x86 span 26.9s、flutter_7zip 17.4s、zip_flutter 7.6s、flutter_saf 4.5s、jni 3–8s；以 ninja 为准）；若同时做 P1-8，单 target 本地 4→1 ABI 可省约 4.5–6 分钟（估算）。CI 若能从 Gradle build cache 命中则收益有限（当前未确认）。
**风险/前置验证**：AGP 9.3.1 对 library `externalNativeBuild` + `defaultConfig.ndk.abiFilters` 的行为需实测；核对 AAR 内 `.so` 集合与 4 个 release APK 内容不变；不要影响 app 自身的 splits/universal 与 rhttp。
**影响场景**：Android 冷构建、CI（冷缓存时）、本地单 ABI 构建。

#### P1-8 Android 本地单 ABI 链路：splits/abiFilters 跟随 target-platform + 脚本按设备 ABI 构建

**做什么**：
1. `android/app/build.gradle:49-56,96-107`：用 `findProperty('target-platform')` 映射 ABI，动态设置 `defaultConfig`/各 `buildTypes` 的 `ndk.abiFilters` 与 `splits.abi.include`；仅在请求子集时关闭/调整 universal；**默认 release 无属性时必须仍产出 3 个 ABI split + universal、名称与 versionCode 完全按 `doc/release-policy.md:42-48,58` 与 `lib/foundation/app_update.dart:107-129`**。注意只移除 `reset()` 不够：`FlutterPlugin.configureAbiWithoutSplits`（FlutterPlugin.kt:430-439）在非 split-per-abi 下会设置全部 3 个 ABI。
2. `tool/test_performance_android.sh:85-89`：读 `adb getprop ro.product.cpu.abi` 映射 `arm64-v8a→android-arm64`、`armeabi-v7a→android-arm`、`x86_64→android-x64`，给 `build apk --profile` 加 `--target-platform`（允许 `TARGET_PLATFORM` 覆盖；无 `android-x86` 可选值），并把读取路径改为对应 split APK 或保留 universal；同步 `tool/android_debug.sh:7`、`tool/batch_comic_source_test.sh:6` 的 `app-debug.apk` 依赖。
3. 性能脚本记录 target_platform、APK sha256、commit、是否复用；`INTEGRATION_TEST_APK` 复用时用 sidecar 校验 commit/target/defines。
**为什么**：`tool/test_performance_android.sh` 当前无 `--target-platform`，默认走 3 ABI（`build_apk.dart:93-101`）；`build_hooks_result` 9b028… 仅 arm64、AOT stamp 仅 arm64 说明 Dart hooks/AOT 已会跟随 target，但 app 的 splits/abiFilters 与 6 个 CMake 库模块不跟随，导致单 ABI 构建仍产出 4 个且部分残缺的 APK（如 v7a/x64 split 缺 libapp.so）。修正后本地单 ABI 能产出完整可安装 APK，并让 hooks+AOT 只编 1 个 ABI。
**预期收益与成本**：中改动；与 P0-1、P1-7 叠加后单 ABI 本地构建可从 4m30s 量级降到约 1 分钟级（估算，需 A/B；本地 12-26 单 target 构建中 cnativeapi 占 62%–69%）；发布默认三 ABI 行为/耗时不变。
**风险/前置验证**：发布产物文件名/versionCode/universal 回退是硬约束，必须用默认无属性构建核对 4 个签名 APK；`aapt` 不能校验 ABI 匹配，需 `unzip -l` 人工核对；`flutter-apk/app-profile.apk` 路径被现有脚本依赖；不改变签名、applicationId、数据目录。
**影响场景**：本地 Android 迭代/性能测试；CI 发布默认不变。

#### P1-9 将 avif_native 的 Windows x64 DLL 入库

**做什么**：把 `windows-x64-decode-dav1d` 对应产物（2,042,880B，`librarySha256=50d174fe1afb5a66cc97e7ed36eee7f5bc892e9d2a8b3e346adb83ad8b0465ac`）放入 `packages/avif_native/native/windows-x64/avif_native.dll`，将 `packages/avif_native/native/manifest.json:61-66` 从 `url/archiveSha256` 改为：
```json
"path": "windows-x64/avif_native.dll",
"librarySha256": "50d174fe1afb5a66cc97e7ed36eee7f5bc892e9d2a8b3e346adb83ad8b0465ac"
```
注意 `path` 相对 `native/`（`manifestUri` 解析），不要写 `native/` 前缀；同步 README/LICENSES 说明来源。可选为 CI Linux x64 同样入库 linux `.so`。
**为什么**：`manifest.json:61-66` Windows 条目仅有 GitHub release URL；`hook/build.dart:133-139` 已支持本地 path 并校验 `librarySha256`；本地实测首次下载 10.31s，后续 0.32–0.37s；移除后离线/慢网也可构建。
**预期收益与成本**：低改动；Windows 首次冷构建省约 10.3s（实测），并消除网络依赖；仓库增加约 2MB 受信二进制（与现有 Android `.so` 同类，哈希固定）。
**风险/前置验证**：核对字节哈希与 LICENSES 覆盖（已有 libavif/dav1d）；不改变签名/包名/数据目录；Linux 仍会下载除非同步入库。
**影响场景**：Windows 本地/CI 首次冷构建。

#### P1-10 消除 inappwebview 每次构建的 4×NuGet PreBuild

**做什么**：该插件源码不在本仓库，是 git 依赖（`pubspec.yaml:47-51`，`pubspec.lock:375-383` 锁在 `49a0c88...`）：先在 `Arteiimis/flutter_inappwebview` fork 的 `flutter_inappwebview_windows/windows/CMakeLists.txt:30-39` 把 `_DEPS` 的 `ALL` + `PRE_BUILD` 四次 `nuget install` 改为带完整版本目录/文件存在性检查或 `add_custom_command(OUTPUT stamp ...)`，已存在则跳过；再推新 commit、更新 `pubspec.yaml` 的 ref 与 `pubspec.lock` 的 ref/resolved-ref 后重新 `flutter pub get`，改动才会进入构建；参考 `local_auth_windows-2.0.2/windows/CMakeLists.txt:7-46` 的 configure 期 cppwinrt（无上游修复则保持现状）。
**为什么**：MSBuild 时间戳显示即使包已存在，DEPS 阶段仍执行 6.95–7.13s（12-22 / 12-26）；`build/windows/x64/packages` 63MB（WebView2 52MB）。
**预期收益与成本**：中改动 + fork 维护成本；本地与 CI 每次构建稳定省约 7s；首次冷构建若 runner 无缓存还省下载/解压。
**风险/前置验证**：包目录不完整时误判会留坏 DLL，需版本目录+文件存在双重判断，并至少做一次干净构建验证；不改变 WebView2 运行时或插件版本行为。
**影响场景**：Windows 增量构建、CI windows job、日常开发。

#### P1-11 本地 Android 构建环境对齐 CI（JDK 21、PUB_CACHE 同盘）

**做什么**：安装 Temurin 21（本机当前只有 temurin25-jdk、openjdk、用户 JDK 22；CI release.yml:79-82 为 Temurin 21）并把本地 Android 构建 `JAVA_HOME` 指向它；把 Android 工程与 `PUB_CACHE` 放在同一盘（工程在 F: 则复制/新建 F: 的 pub cache，或把 Android worktree 放 D: 与现有 `D:/pub-cache`、`D:/gradle-home` 同盘）；保持 `android/gradle.properties:1-3` 的 Xmx6G/parallel/caching，不把 `kotlin.incremental=false` 写进仓库，不传 `--no-daemon`。
**为什么**：当前 `JAVA_HOME` 为 Temurin 25，工程 F:、`PUB_CACHE=D:/pub-cache`；历史提交 5c73ec3 记录 KGP 2.4 跨盘 `different roots`、e096f0b 记录 JDK25 需 `kotlin.incremental=false`、7f6dd98 记录 AGP 9.3 lint 需 JDK21。主检出多次出现 9 模块同时 `Could not close incremental caches`（JDK22 daemon：7m12s、1m27s、7m56s 失败），而 12-26 的 JDK25 构建已成功（4m30s/4m28s，但日志为 `-Xmx3G` single-use daemon，且与仓库 6G 不一致）。因此历史问题真实，但当前是否必然阻断需受控复现。
**预期收益与成本**：中改动（安装 JDK/迁移缓存一次性成本高）；若对齐后避免 Kotlin 增量失败，可消除单次 1–8 分钟白跑并让增量真正命中；收益需 JDK21 vs 25、同盘 vs 跨盘 A/B。
**风险/前置验证**：切换 JDK 会改变 Gradle/Kotlin 缓存命中，需重跑热/冷基线；新 PUB_CACHE 需重新获取依赖；CI 不用改；不改变签名/applicationId/数据目录。
**影响场景**：本地 Android 增量构建、日常开发循环。

#### P1-12 本地清理/基线脚本：只清 `build/`、保留 hook/cargo 缓存，并补结构化计时

**做什么**：
1. 新增 `tool/clean_build.ps1`（及 `.sh`）只删除 `build/`，保留 `.dart_tool/`；文档约定日常不用 `flutter clean`，仅工具链/生成文件/CMake 损坏时使用。
2. 扩展 `tool/test_performance_windows.ps1` 与 `tool/test_performance_android.sh` 的 metadata：记录开始/结束、总耗时、目标 ABI、缓存状态、是否复用 APK、commit/dirty、JDK、PUB_CACHE、CMake 并行变量；不要依赖日志末行人工抄数。
3. 文档说明新 worktree 首次测试会先编 host native hooks（cnativeapi hook 约 99–123s Windows），日常迭代固定使用已预热 worktree。
**为什么**：`clean.dart:64,108-113` 会删 `build/` 与整个 `.dart_tool/`；本地 `hooks_runner` 845MB、`build/rhttp/build` 4.0G、`build/windows/.../cargokit_build` 489MB 都在其中，但本地 CMake 的 `.o` 在 pub-cache/模块 `.cxx` 不会被 clean 删（核验纠正）。脚本 `test_performance_windows.ps1:117-130` 无耗时/缓存字段；Android 脚本 `:43-56` 同样缺失。
**预期收益与成本**：低改动；避免一次 clean 后重付数分钟（hook/Rust/Windows C++）；让后续每项优化可对照。新 worktree 首次 targeted test 仍会付 host hooks，需计入日常策略。
**风险/前置验证**：只删 `build/` 不删 `.dart_tool/` 可能保留旧的 ephemeral/生成物，工具链/插件升级后要手动补清对应目录；结构化计时不设 CI 墙钟硬阈值。
**影响场景**：本地开发循环、后续所有优化的 A/B 测量。

#### P1-13 本地 debug Rust profile 降级并可选跳过 PDB 复制

**做什么**：先不改文件，用 `CARGO_PROFILE_DEV_OPT_LEVEL` / `CARGO_PROFILE_DEV_DEBUG` 测对照；再改 `packages/rhttp/rust/Cargo.toml:44-46` 的 `[profile.dev]`：`opt-level = 0`（或 1）、`debug = "line-tables-only"`（或 1），保留 `panic = "abort"`；在 `artifacts_provider.dart:254-263` 默认不把 `.pdb` 列入 remote=false 的 Windows artifact 名称（实际复制发生在 `build_cmake.dart:35-40`，也可在此跳过 `.pdb`），需要原生调试时用环境变量/选项开启。`[profile.release]` 保持不变。
**为什么**：`[profile.dev]` 只覆盖 `opt-level=3`、`panic=abort`，未设 `debug`/`strip`，沿用 Cargo dev 默认 `debug=2`；`builder.dart:20-29,145` 在 debug 不加 `--release`；`build_cmake.dart:35-40` 会把 `.pdb` 当 dylib 复制。核验纠正：Cargo 指纹会在源码/配置未变时跳过 rhttp，成本发生在首次、clean 后、改 Rust/Cargo 后，而非每次增量。
**预期收益与成本**：低改动（需 A/B）；debug 冷编与改 Rust 后重编应明显变快，PDB/.so 更小、复制更省；release/CI release 不受影响。
**风险/前置验证**：debug 下 HTTP 吞吐/启动可能变慢，原生崩溃/性能分析可读性下降；用 `CARGO_PROFILE_DEV_*` 先测再改；跑 rhttp 回调/超时/TLS 真机回归；不得改 `panic=abort`（UPSTREAM.md:24-25 的约束是不得用 unwind 替代错误处理修复，O2 等方案也应保留 abort）。
**影响场景**：本地 debug 构建、Android debug/`flutter run`、改 Rust 后重编。

---

### P2 — 结构性/需实测决策

#### P2-1 Release Rust profile 与移除未使用的 staticlib

**做什么**：用环境变量在独立 target-dir 对照 `CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16`、`CARGO_PROFILE_RELEASE_LTO=false`、`CARGO_PROFILE_RELEASE_OPT_LEVEL=2`；再在分支测试 `packages/rhttp/rust/Cargo.toml:6-7` 改 `crate-type=["cdylib"]`（移除 staticlib，因 `build_gradle.dart:45-48`/`build_cmake.dart:35-40` 只复制 dylib，`librhttp.a`/`rhttp.lib` 未被消费）。保留 `strip=true`、`panic=abort`。任何 profile/crate-type 变更都要同步轮换 CI 缓存 key。
**为什么/证据**：`packages/rhttp/rust/Cargo.toml:37-42`；历史 e029087：fat LTO/1CGU 111s、thin/1CGU 92s、thin/4CGU 54s（同一新 target 目录）；当前配置 54s/单 target。实际收益与运行时影响未测。
**预期收益与成本**：中改动；可能降低单 target 冷编/链接时间与静态库额外归档。
**风险**：降低 LTO/opt-level 可能影响 HTTP 吞吐或增大二进制（thin/4 已比 fat 大 0.81MB）；移除 staticlib 会破坏 `packages/rhttp/pubspec.yaml:58-69` 仍声明的 iOS/macOS/Linux 上游构建，需确认无人使用；不改 `panic=abort`。
**影响场景**：release 冷构建、CI（缓存 miss 时）。
**落地**：2026-12-27 确认 iOS/macOS/Linux 不再使用；`crate-type` 仅保留 `cdylib`，release profile 经 A/B 后保持现状，CI Rust 缓存前缀升至 v3。

#### P2-2 裁剪 reqwest/tokio 未使用特性（-36 节点）

**做什么**：`packages/rhttp/rust/Cargo.toml:9-32` 删除 reqwest 的 `http3`、`cookies`、`charset`、`multipart`（保留 `http2`、`rustls-tls-webpki-roots`、`stream`、`gzip`、`brotli`；`socks` 可删但 reqwest 0.12.25 中为空特性、无收益）；`tokio` 从 `features = ["full"]` 改为 `fs`、`macros`、`sync` 等必要项。Rust 侧 `client.rs:151-153,249-254`、`http.rs:417-447` 保留 FRB 枚举/结构，把相关分支改为 `cfg` 或返回错误；去掉 http3 后 `builder.dart:187-191,200-203` 的 `reqwest_unstable` 也可移除；更新 Cargo.lock 并触发 CI cache key 变化。
**为什么**：当前 `cargo tree` 去重后 Windows 185 / Android 193 节点；app 不传 `httpVersionPref`/`cookieSettings`、固定 stream、无 FormData、代理只接受 http/https（`app_dio.dart:373-390,483`、`settings.dart:57`、`proxy.dart:71-84`）。剪枝模拟：-36 节点（Windows 185→149、Android 193→157）；tokio full 再省 4（Win）/5（Android）节点；socks 0。
**风险**：改变 rhttp 公开 API 语义（非 UTF-8 text、multipart、cookie store、HTTP/3）；需维护者确认下游兼容；补真机 rhttp 回调/超时/TLS 测试。
**影响场景**：仅 cache 未命中/clean/切分支的冷构建（节点数不等比时间）。
**落地**：2026-12-27 删除 reqwest 的 `http3`、`cookies`、`charset`、`multipart`、`socks`，`tokio` 仅直接启用 `macros`；HTTP/3、cookie store、multipart 分支返回 `RhttpError`，移除 `reqwest_unstable` cfg；`Cargo.lock` 删除 24 个包，CI Rust 缓存前缀升至 v3。

#### P2-3 Android Gradle CMake 接入 ccache

**做什么**：在 Android release job 安装 ccache（现代 4.x 默认 `~/.cache/ccache`，不是 `~/.ccache`；需显式 `CCACHE_DIR` 并纳入缓存，key 含 NDK 28.2.13676358、CMake 3.22.1、AGP、编译器参数），在 6 个 CMake 模块的 `CMAKE_C_COMPILER_LAUNCHER`/`CMAKE_CXX_COMPILER_LAUNCHER` 注入。**不适用于** native_toolchain_c 的 cnativeapi hook；Windows MSVC 应评估 sccache 而非 ccache。
**为什么**：ninja 实测 flutter_qjs arm64 单 ABI span 27–60s（quickjs.c 单文件 58.7s）、flutter_7zip 4–17s/ABI、zip_flutter 5–17s、flutter_saf 4.5–12s；CI 未缓存 cxx 产物。命中时可跨 CI run 复用未变 C++ 目标文件。
**风险**：需预装 ccache；哈希对参数/NDK 敏感；缓存体积与 10GB 配额；先小范围验证。
**影响场景**：CI Android 冷构建；本地跨 clean 的 CMake 模块（.cxx 本地本就保留）。

#### P2-4 Android 多 ABI 并行构建（先测尾延迟）

**做什么**：`build_gradle.dart:23-31` / `artifacts_provider.dart:50-91` 目前顺序逐 target 调用 cargo；若要并行，每 ABI 需独立 target-dir（共享 target 会被 Cargo 全局锁串行）并限制各自 `-j`，先采样单 ABI 并行度、CPU 利用率与 3 ABI 尾延迟。或拆 Gradle 任务并行链接/复制。
**为什么/风险**：`e875679` 记录 Android 3 ABI cargo 约 240s；但独立 target-dir 会重复 host 构建并成倍放大缓存/配额；Android 历史上也多次是关键路径（v12.7 691s > Windows 508s）。收益不确定，需实测后再定。
**影响场景**：CI Android（假设成为关键路径时）、本地冷构建。

#### P2-5 sccache 试点（rustc + ring/dart-sys 的 C 编译）

**做什么**：本地/CI 安装 sccache，设置 `RUSTC_WRAPPER=sccache`；`cc` 1.2.49 检测到 RUSTC_WRAPPER 为 sccache/cachepot/buildcache 时会自动把它作为 C 编译器 wrapper（`cc-1.2.49/src/lib.rs:3113-3124`），可覆盖 ring 与 dart-sys 的 cc 调用；同时修 `builder.dart:200-203` 的 `--remap-path-prefix=$HOME/...`（Windows 上是字面量，util.dart:112-121 不展开 shell 变量），Android 需同时改 `builder.dart:187-191` 的 `CARGO_ENCODED_RUSTFLAGS`（优先级高于 RUSTFLAGS）。CI 用 sccache 的 GitHub 缓存后端需评估 10GB 配额。
**风险**：与 Rust 1.85.1、MSVC cl.exe、NDK clang 的兼容性/命中率未测；缓存 key 对环境变化敏感；CI 是否预装未知。
**影响场景**：clean/切分支/缓存过期后的冷构建；热增量无收益。

#### P2-6 Gradle configuration cache / legacy DSL 迁移（现状不做）

**做什么**：保持 `android/gradle.properties` 不开启 configuration cache；可在一次性实验分支用 `--configuration-cache-problems=warn` 收集完整的阻断清单（FlutterTask.kt:49-50、BaseFlutterTaskHelper.kt:35-39,155-160、cargokit plugin.gradle:47/51-64、app/build.gradle:111 的 `applicationVariants.all`、android/build.gradle:44-46 的 `evaluationDependsOn(":app")`）。未来上游修复后再评估；`built-in Kotlin`/新 DSL 迁移是较大工程（20+ 子模块 legacy KGP 警告）。
**为什么**：本地 Gradle 启动→首个 hook 约 39–46s（含 assemble 启动/hooks 哈希等，需 `--profile` 拆分）；configuration cache 若启用会在执行期访问 project 而失败。
**风险**：强行启用会构建失败；迁移需全量回归与插件兼容性。
**影响场景**：未来 CI/本地配置阶段。

#### P2-7 Cargokit 任务 up-to-date / 缓存化与 CMake phony 去除（先量后改）

**做什么**：先测 warm 状态下 build_tool + 每 ABI `cargo build` 空转总耗时；若显著，再给 `CargoKitBuildTask` 补 `@OutputDirectory`、`@InputDirectory/@InputFiles`、`@CacheableTask`（覆盖 rust/src、vendor/flutter_rust_bridge、Cargo.toml/lock、rust-toolchain、NDK/CC/AR/linker、RUSTFLAGS/CARGO_ENCODED_RUSTFLAGS），并去掉 `merge<Variant>NativeLibs` 的 `upToDateWhen { false }`（plugin.gradle:173-179）；`cargokit.cmake:69-94` 的 `_phony_`/`SYMBOLIC` 需改为完整依赖的普通 OUTPUT，不能简单删除（否则漏依赖）。同时计算 `run_build_tool.cmd:44-81` 的 mtime 哈希是否导致 clean/checkout 后重复编译 build_tool kernel（本地 23596 日志约 5s）。
**风险**：任何输入漏项会产出旧库；建议只在空转成本被证明可观后做。
**影响场景**：warm 增量构建（Windows/Android）。

#### P2-8 cargokit 预编译 release 二进制（当前不优先；若采用需先修两处 bug）

**做什么**：仅在无 Rust 环境开发者/大量重复拉取有强需求时考虑。启用前必须同时修：
1. `crate_hash.dart:98-117` 的 `CrateHash` 漏 `vendor/flutter_rust_bridge/**`、`rust-toolchain.toml`、rustc/NDK/RUSTFLAGS 等输入；
2. `artifacts_provider.dart:50-61` 算出 `pendingTargets` 后仍循环 `targets`，部分命中会把已下载目标也全部本地重建；必须改为遍历 `pendingTargets` 并去重。
另需按 `doc/release-policy.md` 审查新增密钥/发布资产/签名流程，勿干扰 updater 对 `-<abi>.apk` 的选择，不放进主 release assets 干扰选择。
**预期收益**：当前单 app 双平台收益低（Android 仍需 Android/NDK 环境编 3 ABI、Windows 仍需 MSVC 编；两阶段可能串行）。MIT 许可允许二进制分发但需附许可声明。
**影响场景**：外部/无 Rust 环境构建；当前不建议优先投入。

#### P2-9 CI Test 按文件子集拆 job（在修完测试与并发后评估）

**做什么**：若 P1-1 后 Test 仍是 CI 主线，将 `test/*_test.dart` 稳定分片给 2–3 个独立 job，每 job 仍用默认并发（不要提高 `-j`），缩短总 CI 墙钟。
**为什么**：Test 421s 是 master CI 最大头；`--total-shards` **不是**按文件分片——`test_core-0.6.20/lib/src/runner.dart:294,485-507` 对已加载 suite 的测试序号切片，每个 shard 仍会加载/编译全部 201 套件（loader.dart:151-198 只静态跳过 exclude-tags 的 suite），重复付 setup/编译/hook。必须显式按文件子集调用。
**成本/风险**：每 job 重复 checkout、Flutter 恢复、GTK 安装、依赖与原生 hook；runner 分钟数增加；需多轮验证无跨文件依赖。`release_workflow_test.dart` 还约束 workflow 结构。
**影响场景**：CI 墙钟（仅在 Test 仍是瓶颈时）。

#### P2-10 Gradle 缓存瘦身（先量再裁）

**做什么**：在诊断 run 输出 `du -sh ~/.gradle/caches/* ~/.gradle/wrapper/*`；确认 `build-cache-1`/旧 wrapper/transforms 等各占比后，仅裁剪确认 CI 不复用的目录，或改用 `gradle/actions/setup-gradle` 的缓存策略；保留 `modules-2`/`transforms` 与 wrapper 必需内容；修改 path/key 时轮换 key。
**为什么**：Gradle 缓存 2.44GiB，恢复 28–90s 波动（v12.4 28s、v12.5 90s、v12.11 42s、v12.2 32s），占配额约四分之一。
**风险**：裁错会导致 Gradle 重新下载/transform/R8 重算，反而变慢；先用 `--profile`/日志量清。
**影响场景**：CI Android 预构建、配额。

#### P2-11 Windows 打包与压缩（先实测，默认不动）

**做什么**：测 ISCC 与 `Compress-Archive` 耗时；可 A/B `7z a -tzip` 或 `tar.exe -a -c -f` 替代/补充 PowerShell `Compress-Archive`（release.yml:188-193）；Inno 保留 `Compression=lzma`/`SolidCompression=yes`，除非实测后决定调整；若试 `lzma2`/`LZMANumBlockThreads` 需确认 CI choco 的 ISCC 版本支持。
**风险**：降低压缩率会增大便携包/安装器；不改变必需包含的文件列表与签名流程。当前完全未测。
**影响场景**：CI release 打包墙钟（占比未知）。

#### P2-12 其他低优先测量项

- **PCH**：`windows/runner/CMakeLists.txt`（6 源约 7.7s）与 inappwebview（3–9MB obj）在 `/MP` 之后再评估 `target_precompile_headers`；有 `_HAS_EXCEPTIONS=0`/`/WX`/C++/WinRT 宏一致性风险。
- **Cargo target 移出 `build/` 长期保留**：需先改 `builder.dart:209-236` 优先从 `CARGOKIT_ROOT_PROJECT_DIR` 读 `rust-toolchain.toml`（否则 `_getToolchainVersion` 找不到 `/build/` 会回退 `stable`，破坏 1.85.1 固定）；同时处理 `build_tool`/`libgcc_workaround` 与 CI 缓存路径；多 worktree 并发共享会造成 Cargo 锁竞争。
- **把 `cargo build` 加 `--locked`**（`builder.dart:130-158`）：当前 Cargo.lock 与 Cargo.toml 不同步时本地会静默重写 lock，导致下一次 CI cache key 变化与计划外冷编；改动需验证 cargokit 预编译/其他平台共用命令。
- **analyze 范围**：先 `fvm flutter analyze -v --no-pub` 确认 `packages/rhttp/cargokit/build_tool` 是否被根 analyze 作为嵌套 context 纳入；若纳入需改其自身 `analysis_options.yaml`（根排除可能无效）；可评估排除 `packages/rhttp/lib/src/rust/frb_generated*.dart` 与 `api/*.freezed.dart`（6 文件 9,956 行）。
- **本地热重载**：日常 UI 迭代用 `flutter run --no-pub` + 目标 `flutter test test/xxx_test.dart --no-pub`，仅在验收/发布时做 release/profile 构建；新 worktree 首次会先付 host hooks。

---

### 不建议做 / 有陷阱（含核验纠正）

| 事项 | 结论与证据 |
|---|---|
| 用 `-Ptarget-platform=android-x86` 保留老式 x86 模拟器支持 | **不可行**：`FlutterPluginUtils.kt:559-571` 用 `PLATFORM_ARCH_MAP`（不含 android-x86）校验并抛 `Invalid platform`；Flutter 3.50.1 已移除 x86 engine（`FlutterPluginConstants.kt:43`、`android_device.dart:534-540`）。x86 构建是纯死工作量。 |
| 现在强行启用 Gradle configuration cache | FlutterTask/BaseFlutterTaskHelper（`FlutterTask.kt:49-50`、`BaseFlutterTaskHelper.kt:35-39,155-160`）、cargokit `plugin.gradle:47/51-64`、`app/build.gradle:111` 的 legacy variant API 与 `android/build.gradle:44-46` 的 `evaluationDependsOn` 在执行期访问 `project`/动态 API，预计任务失败或缓存不可复用；不要修改 Flutter SDK 绕过。 |
| CI 直接调高 `-j`/`--concurrency`，或换更大 runner（因默认并发随核数上升） | `doc/release-policy.md:37`、`ci.yml:53-55` 明确默认并发是为避开收尾竞态；commit 9256588 实测 `-j4` 减半但 home_layout_test 收尾崩溃（442 passed 仍 exit 1）。先按 P1-1 修测试。 |
| 用 `--total-shards` 实现“按文件分片” | package:test 对已加载 suite 的测试序号切片（`test_core-0.6.20/lib/src/runner.dart:294,485-507`），每个 shard 仍加载/编译全部 201 套件；需要按文件显式拆 job。 |
| 日常 `flutter clean` | `clean.dart:64,108-113` 会删除 `build/` 与整个 `.dart_tool/`：丢 hooks_runner（845MB）、cargo target（4.0G）、flutter_build（884MB）；本地还会丢 Kotlin 增量与 AOT。改用只清 `build/` 的脚本。 |
| 给 `--no-pub` 期待分钟级收益 / 或忘记先 pub get | 隐式第二次 pub get 在已最新时走快路径，实际收益亚秒到数秒；若 pubspec 变更未先 pub get，`--no-pub` 会使用旧 package_config。 |
| 只追加 Rust cache path 而不轮换 key | 主 key 精确命中时 actions/cache 打印 `not saving cache`，新 path 不会写入；必须改 key 前缀触发保存（并接受一次冷缓存）。 |
| 缓存 `~/.cargo/git` | 当前 Cargo.lock 中 git 来源为 0，无收益。 |
| 缓存整个 `build/` 或跨路径复制 `build/.dart_tool` | 1.2GB+、含绝对路径、MSBuild mtime 与 runner 路径相关、10GB/7 天配额；CI 不做。 |
| 为 cnativeapi 通过 `CL=/MP` 或 `hooks.user_defines.cnativeapi.winui3=true` 注入 | hooks_runner 只放行白名单环境变量（不含 CL）；winui3 会拉入 WindowsAppSDK 并改变 backend，不能为并行改后端。 |
| 在 `windows/CMakeLists.txt` 加 `/GL`、关闭 `/WX`、降低 `/O2`、切 Ninja | `/GL` 拖慢链接；`/WX` 是质量门槛；现有 VS 多配置生成器与插件 `.targets`/WinRT 依赖深；收益与风险不匹配。 |
| 用 ccache 配到 MSVC 或 native_toolchain_c hook | ccache 主要覆盖 GCC/Clang；native_toolchain_c 直接调用 cl/clang 不走 launcher；Windows MSVC 应评估 sccache（P2-5）。 |
| 关闭 R8/fullMode/shrinkResources 以提速 | 实测 R8 每 release 变体只跑一次（单 classes.dex 3.7MB）、资源后处理约 0.1–0.4s、4 个 APK 写出约亚秒；关闭只会增大包体，不会换来可观时间。 |
| 全局 `--no-test-assets` | 测试实际通过 rootBundle 读取 translations/tags/opencc（`lib/utils/translations.dart:32`、`tags_translation.dart:13`、`opencc.dart:11`），会破坏测试；仅可对逐文件确认不读资产的纯单元套件尝试（低优先）。 |
| 继续裁剪 avif/jxl 的编解码器 | Android 的 avif/jxl `.so` 已预编译入库；`decodeJxl` 与 `encodeJxl` 均在产品路径使用；jxl.dll 导入 brotli/cms/threads。无构建收益、只增加功能风险。 |
| 把 `panic=abort` 改成 unwind | UPSTREAM.md:24-25 明确不得以此替代错误处理修复；推荐方案均保留 abort。 |
| 把“每次本地构建都从源码重编 rhttp”当事实 | 核验纠正：Cargo 指纹会跳过未变的 rhttp；成本发生在首次/clean/改 Rust 或 Cargo 配置后。 |
| “单 ABI 构建因 app splits 硬编码又慢又不完整”的外推 | 核验纠正：Dart hooks/AOT 已跟随 `--target-platform`；不跟随的是 6 个 CMake 库模块与 app splits/abiFilters；4 APK 打包本身亚秒。 |
| “并发 Gradle 构建导致 Kotlin 增量缓存失败” | 核验纠正：daemon-4436 的三次失败是连续单构建（20:40/41/42），与 daemon-23696 无时间重叠；更像 JDK 22/25 不一致或多 Kotlin daemon 会话（daemon 日志见 `Detected multiple Kotlin daemon sessions`）。不要把互斥锁当根因修复。 |
| “hooks_runner 含本地绝对路径所以 CI 不可缓存” | 核验纠正：本地 `F:/projects/...` 路径不适用于跨机上传统计，但 CI 自有工作区路径稳定（Windows `D:/a/venera-lean/venera-lean`），CI 自产自用可测；关键是 key 覆盖环境与镜像版本。 |
| “本地 clean 后 CMake 要重编数分钟” | 核验纠正：CMake 的 `.o`/build.ninja 在 pub-cache/模块源码的 `android/.cxx`（及 `packages/flutter_saf/android/.cxx`），本地 clean 只删 `build/`；下次多只重新 configure（单模块单 ABI 约 6s）与链接。CI 全新 runner 才真冷编。 |
| 用 `dart analyze <单文件>` 加速 | Dart 3.14 `dart analyze` 只接受目录；用 `flutter analyze --watch`（需本地验证嵌套包）或 IDE 语言服务。 |
| 为提速改 applicationId/数据目录/签名/产物命名/删 ABI/universal/跳过必需检查 | 违反 AGENTS.md 与 doc/release-policy.md（详见第四节）。 |
| `--experimental-faster-testing` 直接进 CI | 隐藏实验参数，忽略 `-j`，单文件禁用，与 Isolate.run/FFI/插件 mock/原生资产兼容性未知；未经多轮全量验证不可替换默认。 |
| 收紧 timeout 以“提速” | 只影响失败反馈，不影响正常构建；且当前 timeout 与实测差距大，设太短会误杀冷缓存/波动构建。 |
| 把构建机迁移到更大 runner 提速测试 | package:test 默认并发随核数增加，等于变相加 `-j`，与 release-policy 约束冲突；Windows runner 更大可选但需确认可用性与成本。 |

---

## 四、与 AGENTS.md / doc/release-policy.md 约束冲突而被排除的方案

1. **放弃任一平台 / 重新生成 linux、macos、ios 目录** —— AGENTS：仓库只维护 `android/`、`windows/`，不得用 `flutter create --platforms` 重新生成。
2. **修改 applicationId / namespace / 数据目录**（`Runner.rc` 的 CompanyName/ProductName 等）—— 会让 Android 包名不匹配或老用户数据目录消失。
3. **跳过发布必需产物、签名或检查**；改动 `-<abi>.apk` 与 universal 命名、versionCode 规则、`app_update` 回退；改动 doc/release-policy.md 的产物清单/签名/版本一致性 —— 会破坏发布与升级。
4. **删减 `@Tags(['environment'])` 测试或弱化断言/降低 `/WX` 门禁** —— 违反测试范围与质量约定。
5. **在 CI 提高测试并发或换更大 runner 从而变相提高并发** —— `doc/release-policy.md:37` 明确默认并发用于避开收尾竞态；应通过修测试与文件分片实现。
6. **修改 Flutter SDK 或 `fvm` 固定版本（3.50.1）** 来启用 configuration cache / 改工具行为 —— AGENTS：一律 `fvm flutter`/`fvm dart`，`.fvmrc` 固定 3.50.1，与 CI 一致。
7. **修改 Rust 工具链版本（1.85.1）或把 `panic=abort` 改成 unwind** —— AGENTS 与 UPSTREAM.md:24-25。
8. **改动 release 签名 keystore / CI JDK 21 / Gradle/AGP 大版本以“追新”** —— 不属于构建提速范围且会改变发布流程；JDK 对齐只建议本地，不提议改 CI 的 21。
9. **为提速去掉工程构建前的依赖获取或跳过 pub get** —— P0-6 的 `--no-pub` 仅在有紧邻 `flutter pub get` 之后使用。
10. **为减少编译改 `windows/build.iss` 必需文件清单、WebView2/runtime、插件版本** —— 改变安装器内容与用户运行时。
11. **为提速修改 `packages/rhttp` 上游 iOS/macOS/Linux 支持性内容（如直接删 staticlib）而不确认** —— 本仓库不构建这些平台，但 `pubspec.yaml` 仍声明上游清单；P2-1 要求先确认无人使用（2026-12-27 已确认，staticlib 已移除）。
12. **把 `Cargo.toml` 的 release 优化改成影响运行时的 `opt-level=0` 等** —— 仅 debug profile（P1-13）可调；release 保持质量，且任何调整必须实测产物与吞吐。

---

## 五、一句话行动顺序（供排期）

1. **今天可做**：P0-1（Android skip cnativeapi）→ P0-2/P0-3（cargokit ABI/rustup bug）→ P0-4/P0-5（Windows 并行/`/MP`，先 A/B）→ P0-6/P0-7（`--no-pub`、PERF_OUT）。
2. **紧接着**：P1-1（测试 90s 等待 + 敏感串行）、P1-2/P1-3/P1-4（CI 缓存 master 化、cargo registry、hooks_runner）、P1-6（checks 复用）、P1-5（Rust targets）。
3. **然后按实测**：P1-7/P1-8（Android 单 ABI 完整链路）、P1-9/P1-10（avif 入库、NuGet 7s）、P1-11（JDK21/同盘）、P1-12（清理与基线脚本）。
4. **不要先做**：configuration cache、提高测试并发、R8 改动、预编译 release 二进制、缓存整个 build/。

所有 P0/P1 的预计收益（除标“实测”外）都是基于静态证据或历史日志的推断，必须按第二节的统一口径做同机前后 A/B 后，再决定是否合入与推广到 CI。