# venera-lean 项目约定

本仓库是 Windows 与 Android 上的本地漫画阅读器，`master` 即产品线，应用代码在 `lib/`，内置原生包在 `packages/`（`rhttp` 需 Rust 1.85.1）。平台目录只有 `android/` 与 `windows/`；`linux/`、`macos/`、`ios/` 是刻意移除的，不要用 `flutter create --platforms` 重新生成。

## 代码风格

- 注释只写代码里读不出来的东西：外部约束、平台/驱动/版本怪癖、实测数字、顺序与生命周期前提、以及“为什么必须这样”。描述“这段代码做了什么”的注释一律不写——命名、类型和结构负责那部分。
- 只保留工具指令类注释（`// ignore_for_file:`、`// ignore:`、`// dart format off`、`# shellcheck`、`# noqa`、`#Requires`、`yaml-language-server:`）：它们是分析器、格式化器和 CI 的输入，删掉会改变行为。
- 故意吞异常的空 `catch` 标上 `// ignore: empty_catches`，不写解释文字。
- 留下来的注释跟着代码一起维护：改了行为就同步改，过时就删，不留半真的说明。
- `windows/` 下手写 C++ 用 `pwsh tool/format_windows_cpp.ps1` 格式化（`-Check` 只检查），需要 clang-format >= 23；脚本只处理 git 跟踪的文件。
- 界面文案写在 `assets/translation.json`，以英文原文为 key；`zh_CN` 要求完整，`zh_TW` 缺条时回落到英文而不是简体。

## 工具链与测试

- 一律 `fvm flutter` / `fvm dart`（`.fvmrc` 固定 3.50.1，与 CI 一致）。系统 Flutter 会改写 `pubspec.lock` 和 `analysis_options.yaml`。
- 提交前跑 `fvm flutter analyze`；CI 还跑 `git diff --check`。
- Windows 帧基线：`pwsh tool/test_performance_windows.ps1`（profile 构建，采样写入 `.dart_tool/performance-audit/`），升级 Flutter 或改渲染相关代码前后各跑一次对比。
- `fvm dart format` 只格式化本次改到的文件。
- 只把 `*_test.dart` 交给 `flutter test`：`test/support/` 与 `integration_test/` 里的 `manual_app.dart`、`*_probe.dart` 是 fixture 或手工入口，传进去会报加载失败。
- 判定某个测试失败为“既有”之前，必须 `git stash` 后在 HEAD 上复跑对比——此前有过把真实回归误判为既有失败的先例。
- CI 只跑 `flutter test --exclude-tags environment`；`@Tags(['environment'])` 的文件需要在能构建原生库的机器上手工跑，范围见发布规范。
- 脚本 API、headless 模式和漫画导入的说明在 `doc/`：`comic_source.md`、`js_api.md`、`headless_doc.md`、`import_comic.md`。

## 身份与数据

- Android：`applicationId`/`namespace` = `io.github.arteiimis.venera`，集成测试变体 `io.github.arteiimis.venera.integrationtest`。
- Windows 数据目录 = `%APPDATA%\Arteiimis\Venera Lean`，由 `windows/runner/Runner.rc` 的 CompanyName/ProductName 决定。改动这两个值等于让老用户的数据目录凭空消失。
- 备份 manifest 为 `{format: 2, product: "venera-lean"}`；WebDAV 只认 `lean-` 前缀，且必须用自己的远端目录——Venera Prime 会把目录里所有 `.venera` 计入 10 个保留配额，共用目录会让 Prime 提前删掉自己的旧备份。
- 备份与同步的数据版本迁移是单向的：不要假设降级后还能读新数据。

## 发布

- 准备版本、写 Release 说明或执行发布前，先读并遵守[发布规范](doc/release-policy.md)（版本一致性核验、签名、CI 测试范围、产物清单都在那里）。
- 用户明确指定的版本和发布范围优先；不得擅自升版、关闭 issue 或更改已发布的 Release。
- Release 说明里的待确认问题只列当前仍开放且需要复查的 issue，发布前重新核对，不要照抄历史名单。

## Android 真机集成测试

用 `tool/test_performance_android.sh <device-id>` 跑真机测试：它预构建 profile 独立包、校验包名为 `io.github.arteiimis.venera.integrationtest`、用私有 APK 副本以 `--use-application-binary` 运行，并在前后核对正式应用还在；`FLUTTER`、`ADB`、`AAPT` 环境变量可覆盖工具路径。手工执行时至少要照做这几点：先在 Gradle 里设置独立 applicationId 不够，Flutter 可能读到旧 APK 的正式包名，测试结束会误卸载正式应用；先预构建测试包，用 `aapt dump badging` 核实包名后再执行 `flutter test integration_test/... -d ...`，测试前后核对正式应用是否还在。
