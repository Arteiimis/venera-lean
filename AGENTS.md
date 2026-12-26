# venera-lean 项目约定

本仓库是 Windows 与 Android 上的本地漫画阅读器，`master` 即产品线，应用代码在 `lib/`，内置原生包在 `packages/`（`rhttp` 需 Rust 1.85.1）。平台目录只有 `android/` 与 `windows/`；`linux/`、`macos/`、`ios/` 是刻意移除的，不要用 `flutter create --platforms` 重新生成。

## 代码风格

- 注释只写代码里读不出来的东西：外部约束、平台/驱动/版本怪癖、实测数字、顺序与生命周期前提、以及“为什么必须这样”。描述“这段代码做了什么”的注释一律不写——命名、类型和结构负责那部分。
- 只保留工具指令类注释（`// ignore_for_file:`、`// ignore:`、`// dart format off`、`# shellcheck`、`# noqa`、`#Requires`、`yaml-language-server:`）：它们是分析器、格式化器和 CI 的输入，删掉会改变行为。
- 故意吞异常的空 `catch` 标上 `// ignore: empty_catches`，不写解释文字。
- 留下来的注释跟着代码一起维护：改了行为就同步改，过时就删，不留半真的说明。
- `windows/` 下手写 C++ 用 `pwsh tool/format_windows_cpp.ps1` 格式化（`-Check` 只检查），需要 clang-format >= 23；脚本只处理 git 跟踪的文件。
- 界面文案写在 `assets/translation.json`，以英文原文为 key；`zh_CN` 要求完整，`zh_TW` 缺条时回落到英文而不是简体。

## 界面与动效

- 通用动效统一走 `AppMotion`（`lib/foundation/motion.dart`）：时长取 token，减少动效经 `AppMotion.resolve` 归零；对话框用 `showAppDialog`；手势与循环动画保持线性/周期。
- 转场按导航层级与覆盖关系判断，不按窗口宽度：同级替换、主标签与宽屏侧栏切换淡入淡出，覆盖式下钻/返回才侧滑；转场闪烁或卡顿只修参数与重绘，不得删动画、降时长或自创参数。
- 窗口 resize 直接落位不播补间；主标签切换保留页面与滚动状态，只在再次点击当前标签时复位。
- 新滚动列表接入 `SmoothScrollProvider`（`SmoothCustomScrollView` 已自带）；外层平滑滚动中的嵌套纵向列表各自再包一层，`ContentDialog` 只包内部列表。
- 转场中仍可见的退场/被覆盖页不要用 `TickerMode.enabled` 驱动头部、布局或重建，否则封面、返回按钮会被清空。

## 工具链与测试

- 一律 `fvm flutter` / `fvm dart`（`.fvmrc` 固定 3.50.1，与 CI 一致）。系统 Flutter 会改写 `pubspec.lock` 和 `analysis_options.yaml`。
- 先执行一次 `fvm flutter pub get`，随后的 analyze、test、build 命令加 `--no-pub`（CI 同样），避免每次隐式再跑 pub get；Android release 构建例外，必须保留 `flutter build apk --release` 的 pub 阶段，否则 `GeneratedPluginRegistrant` 会包含 `integration_test` 导致 release 编译失败。
- 提交前跑 `fvm flutter analyze`；CI 同样跑 `flutter analyze` 与 `git diff --check`。
- Windows 帧基线：`pwsh tool/test_performance_windows.ps1`（profile 构建，采样写入 `.dart_tool/performance-audit/`），升级 Flutter 或改渲染相关代码前后各跑一次对比。
- 日常清理用 `pwsh tool/clean_build.ps1` 或 `bash tool/clean_build.sh`：只删 `build/`，保留 `.dart_tool/` 的 hooks_runner、Rust target 与 AOT 温缓存；不要用 `flutter clean`，仅工具链、生成文件或 CMake 损坏时才整清。新 worktree 首次 Windows 测试/构建会先编 host native hooks（cnativeapi 约 99–123s），日常迭代优先复用已预热的 worktree。
- Windows 本地构建按 `CMAKE_BUILD_PARALLEL_LEVEL` 并行（`tool/test_performance_windows.ps1` 的 `-Jobs`，默认 `min(8, 核数)`）；`windows/CMakeLists.txt` 已为 MSVC 启用 `/MP`，CI 保持 4。
- `fvm dart format` 只格式化本次改到的文件；只检查不改动用 `fvm dart format --output=none --set-exit-if-changed <文件>`。
- 只把 `*_test.dart` 交给 `flutter test`：`test/support/` 与 `integration_test/` 里的 `manual_app.dart`、`*_probe.dart` 是 fixture 或手工入口，传进去会报加载失败。
- Windows 上被 `skip` 的用例（如 symlink 权限）只在 ubuntu CI 跑：改到这类用例时先临时去掉 skip 在本机实跑。
- 判定某个测试失败为“既有”之前，必须 `git stash` 后在 HEAD 上复跑对比——此前有过把真实回归误判为既有失败的先例。
- CI 只跑 `flutter test --exclude-tags environment`；`@Tags(['environment'])` 的文件需要在能构建原生库的机器上手工跑，范围见发布规范。
- 脚本 API、headless 模式和漫画导入的说明在 `doc/`：`comic_source.md`、`js_api.md`、`headless_doc.md`、`import_comic.md`；改 UI、响应式、动效或性能前先读 `ui-responsive-plan.md` 与 `ui-performance-plan.md`。
- 本地构建 release 默认只构建 Windows：`fvm flutter build windows --release`，产物在 `build/windows/x64/runner/Release/venera-lean.exe`；不构建 Android，除非用户明确要求。
- Windows 构建前请用户关闭运行中的 Venera Lean：它锁住输出文件（如 `WebView2Loader.dll`），不要替用户结束进程。

## 协作与提交

- 同一工作区可能同时有多个会话：提交前只暂存本会话改到的文件（`git add` 逐个指定），别带入其他会话未提交的改动；用户指定范围时严格按范围提交。
- 用户说“提交”只本地 `git commit`、不推送；合并、推送按后续指示再做。说“构建 release 我来审/看效果”时只改代码并本地构建，不提交、不写 CHANGELOG、不发版。
- 大范围 UI、响应式、动效或架构改动前先给分析或方案（可落盘 `doc/`），用户确认后再改代码。
- 修复 UI、动画或交互问题时全项目排查同类模式，清单与修复一并交付。

## 身份与数据

- Android：`applicationId`/`namespace` = `io.github.arteiimis.venera`，集成测试变体 `io.github.arteiimis.venera.integrationtest`。
- Windows 数据目录 = `%APPDATA%\Arteiimis\Venera Lean`，由 `windows/runner/Runner.rc` 的 CompanyName/ProductName 决定。改动这两个值等于让老用户的数据目录凭空消失。
- 备份 manifest 为 `{format: 2, product: "venera-lean"}`；WebDAV 只认 `lean-` 前缀，且必须用自己的远端目录——Venera Prime 会把目录里所有 `.venera` 计入 10 个保留配额，共用目录会让 Prime 提前删掉自己的旧备份。
- 备份与同步的数据版本迁移是单向的：不要假设降级后还能读新数据。

## 发布

- 准备版本、写 Release 说明或执行发布前，先读并遵守[发布规范](doc/release-policy.md)（版本一致性核验、签名、CI 测试范围、产物清单都在那里）。
- 用户明确指定的版本和发布范围优先；不得擅自升版、关闭 issue 或更改已发布的 Release。
- Release 说明里的待确认问题只列当前仍开放且需要复查的 issue，发布前重新核对，不要照抄历史名单。
- 用户说“更新本地 bucket”是指刷新 Scoop 实际读取的 `Arteiimis/scoop-venera` 远端清单（`origin/master` 的 `bucket/venera-lean.json`），只在本地 `scoop-venera` 提交不算；`SCOOP_DISPATCH_TOKEN` 未设时手动 `gh workflow run update.yml --repo Arteiimis/scoop-venera` 并核对远端版本与 ZIP 哈希。

## Android 真机集成测试

用 `tool/test_performance_android.sh <device-id>` 跑真机测试：它预构建 profile 独立包、校验包名为 `io.github.arteiimis.venera.integrationtest`、用私有 APK 副本以 `--use-application-binary` 运行，并在前后核对正式应用还在；`FLUTTER`、`ADB`、`AAPT` 环境变量可覆盖工具路径（脚本直接执行 `$FLUTTER`，默认是系统 `flutter`，需指向 fvm 的 3.50.1 可执行文件）。脚本按设备 `ro.product.cpu.abi` 映射 `--target-platform`（可用 `TARGET_PLATFORM` 覆盖），运行元数据写入运行目录的 `metadata.json`；设置 `INTEGRATION_TEST_APK` 复用已有包时需同时提供同名 `.sidecar`，脚本会校验 commit、目标平台、测试目标与 dart-defines。手工执行时至少要照做这几点：先在 Gradle 里设置独立 applicationId 不够，Flutter 可能读到旧 APK 的正式包名，测试结束会误卸载正式应用；先预构建测试包，用 `aapt dump badging` 核实包名后再执行 `flutter test integration_test/... -d ...`，测试前后核对正式应用是否还在。
