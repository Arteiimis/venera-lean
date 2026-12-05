# venera-lean 项目约定

本仓库是 Windows 与 Android 上的本地漫画阅读器，`master` 即产品线，只维护 `android/` 与 `windows/`。

## 代码风格

- 注释只写代码里读不出来的东西：外部约束、平台/驱动/版本怪癖、实测数字、顺序与生命周期前提、以及“为什么必须这样”。描述“这段代码做了什么”的注释一律不写——命名、类型和结构负责那部分。
- 只保留工具指令类注释（`// ignore_for_file:`、`// ignore:`、`// dart format off`、`# shellcheck`、`# noqa`、`#Requires`、`yaml-language-server:`）：它们是分析器、格式化器和 CI 的输入，删掉会改变行为。
- 故意吞异常的空 `catch` 标上 `// ignore: empty_catches`，不写解释文字。
- 留下来的注释跟着代码一起维护：改了行为就同步改，过时就删，不留半真的说明。

## 工具链与测试

- 一律 `fvm flutter` / `fvm dart`（`.fvmrc` 固定 3.50.1，与 CI 一致）。系统 Flutter 会改写 `pubspec.lock` 和 `analysis_options.yaml`。
- Windows 帧基线：`pwsh tool/test_performance_windows.ps1`（profile 构建，采样写入 `.dart_tool/performance-audit/`），升级 Flutter 或改渲染相关代码前后各跑一次对比。
- 跑数据库相关测试前把 `D:\tools\sqlite3` 加进 `PATH`（提供 `sqlite3.dll`），否则全部 DB 测试报 `Failed to load dynamic library`。
- `fvm dart format` 只格式化本次改到的文件：全量会重排约 60 个无关文件。
- 用 rg 挑测试文件时排除 `test/support/`（那是 fixture 不是测试），否则 `flutter test` 报 loading 失败。
- 本机 Windows 有一批既有的环境失败。判定某个失败为“既有”之前，必须 `git stash` 后在 HEAD 上复跑对比——此前有过把真实回归误判为既有失败的先例。
- CI 只跑 `flutter test --exclude-tags environment`；`@Tags(['environment'])` 的文件需要在能构建原生库的机器上手工跑，范围见发布规范。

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

先预构建独立测试包，用 `aapt dump badging build/app/outputs/flutter-apk/app-debug.apk` 核实包名为 `io.github.arteiimis.venera.integrationtest`，之后才执行 `flutter test integration_test/... -d ...`。只在 Gradle 里设置独立 applicationId 不够：Flutter 可能读到旧 APK 的正式包名，测试结束会误卸载正式应用。测试前后核对正式应用是否还在。
