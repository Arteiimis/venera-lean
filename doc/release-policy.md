# Release 发布规范（venera-lean）

本仓库独立发行。发布由 `.github/workflows/release.yml` 完成，只构建两个平台：Android（4 个签名 APK）与 Windows（便携 ZIP + Inno Setup 安装包）。

## 版本与标签

- 版本线为 CalVer：`年.月.序号`，构建号单独递增（`pubspec.yaml` 的 `+<build>`）。
- 版本一律 `v<CalVer>`，用轻量标签（`git tag v<ver>`，不加 `-a`）。
- 四处必须一致：`pubspec.yaml` 的 `version`、`lib/foundation/app.dart` 的 `final version`、`CHANGELOG.md` 里 `## [<ver>] - YYYY-MM-DD` 一节、git tag `v<ver>`；核验：`RELEASE_TAG=v<ver> python3 tool/check_version.py`。

## CHANGELOG

- 唯一变更记录是仓库根目录的 `CHANGELOG.md`，英文书写，遵循 [Keep a Changelog 2.0.0](https://keepachangelog.com/en/2.0.0/)。
- 结构：一个 `# Changelog` 标题、一段固定前言、按版本倒序的小节；不设 `Unreleased` 节，每个版本的条目在发版提交里一次写成（取自上一个 tag 到 HEAD 的提交）。
- 每节 `## [<ver>] - YYYY-MM-DD`，节内按 `### Added`、`### Changed`、`### Deprecated`、`### Removed`、`### Fixed`、`### Security` 分类，空分类省略。
- 一条一个可观察变化，用平实的短句写清入口与差异；不合成带分号的复合长句，不写内部重构与测试，也不写「其它行为不变」这类说明。破坏性变化按所属类型加 `**Breaking:**` 前缀，并写明破坏的是安装身份、数据格式还是会话里哪一层。依赖升级只在影响用户时写，写影响本身。
- 文件末尾维护链接引用：各版本指向 `compare/v<上一个>...v<本版本>`，最早的版本指向 `releases/tag/v<ver>`。
- 不建 `doc/release-<ver>.md` 之类的单版本文档。GitHub Release 正文由 `tool/changelog_notes.py <ver>` 抽取该版本小节（末尾附 compare 链接），标题仍是 `Venera Lean <ver>`。
- 验证记录（本机跑了什么、CI run 号、哪些没跑）写进发布提交的 `Verified:` 段。

## 发布流程

1. 提交并推送 `master`，确认 `ci.yml` 的 analyze 与 test 任务通过。推送 `master` 只跑 `ci.yml`（不构建）；预验证构建用 `gh workflow run release.yml --ref master -f build_only=true`（只构建、不发布），它同时以默认分支作用域写回发布缓存。改动 `pubspec.lock`、`Cargo.lock`、`rust-toolchain.toml`、Gradle 脚本或 Flutter/NDK 版本后，打 tag 前必须先在 `master` 上完成这次预热，否则 tag 只能冷启动（tag 自身不写入共享缓存）。
2. 按上一个 tag 到 HEAD 的提交写新的一节 `## [<ver>] - <date>`（英文，一条一个可观察变化），同步 `pubspec.yaml` 的版本与构建号、`lib/foundation/app.dart` 的 `final version`。
3. 打标签并推送：`git tag v<ver> && git push origin v<ver>`。工作流会自动构建、生成 `SHA256SUMS`、用抽取出的 CHANGELOG 小节创建 GitHub Release，然后向 `Arteiimis/scoop-venera` 发 `repository_dispatch`（`event_type=venera-release`），Scoop 清单立即改写。
4. 发布后修正正文时先改 `CHANGELOG.md`，再 `python3 tool/changelog_notes.py <ver> > notes.md && gh release edit <tag> --notes-file notes.md`，保持仓库与 Release 页一致。

## 签名与凭据

- Android 使用本仓库自己的 keystore：GitHub Secrets `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。
- 本地构建在 `android/key.properties` 填同样四项；`key.properties` 与 `*.jks` 由 `android/.gitignore` 忽略，绝不入库。
- 证书指纹（SHA-256）：`D6:32:95:48:5F:EE:A3:76:34:36:FA:C0:76:51:35:07:69:E2:BF:5B:F6:0A:9A:02:42:71:8D:4E:68:AA:99:ED`。
- 签名一旦对外发布便不可更换：已安装设备只能同签名升级，换签名等于要求用户卸载重装并丢失应用内数据。

## CI 测试范围

- `ci.yml`（push 到 `master`、PR、手动触发）只做 analyze + test 作为快速反馈：`flutter analyze --no-pub` 之后，test job 用显式文件清单 matrix 分 3 片，每片执行 `flutter test --exclude-tags environment --no-pub -j 4 <files>`。清单在 `ci.yml` 的 `jobs.test.strategy.matrix.include` 里，必须覆盖 `test/` 下每个 `*_test.dart` 恰好一次（`test/release_workflow_test.dart` 会校验）；新增或删除测试文件时要同步改这份清单。
- test job 缓存 pub cache 与 native hooks：pub cache 按 runner OS/架构、Flutter 版本与 `pubspec.lock` 哈希分键，只在 `master` 保存（首个 shard），PR 与 tag 只恢复；native hooks 缓存 `.dart_tool/hooks_runner/{cnativeapi,sqlite3,avif_native,jxl_native,shared}` 与 `build/native_assets`（`objective_c` 不缓存），键含 runner 镜像版本、Flutter 版本、`pubspec.lock`/`pubspec.yaml`/`rust-toolchain.toml`、`packages/*/pubspec.yaml`、`packages/*/hook/**`，同样只在 `master` 保存；缓存未命中时才安装 `libgtk-3-dev libx11-dev libxi-dev`，因为只有 cnativeapi 的 hook 在编译期通过 pkg-config 查询它们。改 `packages/*/hook` 或升级依赖会让缓存失效，那一次回到全量编译是预期行为。
- `release.yml`（tag、手动触发）的 checks job 先在 tag 与 `workflow_dispatch` 上按同一 HEAD SHA 查 `ci.yml` 是否已有成功 run（命中则跳过 analyze/test），没有时再执行 `flutter analyze --no-pub` 与 `flutter test --exclude-tags environment --no-pub -j 4`，并只恢复（不写入）pub cache。
- 标了 `environment` tag 的用例依赖原生库（zip_flutter、rhttp、flutter_qjs、图像解码）或真实网络，在托管 runner 上不跑，需要在能加载原生库的机器上手工执行：`flutter test --tags environment`。Windows 本机先把 `build/windows/x64/runner/Release`（或 `Profile`）加入 `PATH` 让 `zip_flutter.dll`、`rhttp.dll`、`flutter_qjs_plugin.dll` 可加载。覆盖文件：`app_update_transport_test.dart`（首条另需 `PRIME_UPDATE_FEED` 指向 release JSON）、`comic_source_image_config_test.dart`、`data_backup_test.dart`（两条原生导出用例）、`data_sync_transport_test.dart`（WebDAV 用例）、`epub_export_test.dart`、`http_connection_pool_test.dart`、`image_cache_rewrite_test.dart`、`image_downloader_test.dart`、`image_processing_safety_test.dart`、`image_processing_worker_native_test.dart`、`js_engine_native_test.dart`、`js_engine_timeout_test.dart`、`legacy_zip_test.dart`、`rhttp_callback_lifecycle_test.dart`、`rhttp_transport_timeout_test.dart`、`tls_probe_test.dart`（需 `PRIME_TLS_URL`，未设时该条仍显示 skipped）。
- 构建 job 依赖这些缓存：Flutter SDK（`flutter-action`）、pub cache（键含 runner OS/架构、Flutter 版本与 `pubspec.lock` 哈希，只在 `master` 上保存，tag 与 PR 只恢复）、Windows native hooks（同上路径与键，同样只在 `master` 保存）、Gradle（`~/.gradle/caches` 与 wrapper）、Android NDK 与 CMake、Rust 的 cargo target 目录与 `~/.cargo/registry`（`build/rhttp/build`、`build/windows/x64/plugins/rhttp/cargokit_build`，不缓存 `~/.cargo/git`）。它们共享仓库 10 GB 缓存配额且 7 天未访问即失效，所以改 `Cargo.lock`、`rust-toolchain.toml` 或 Gradle 脚本会让对应缓存整体失效，那一次回到全量编译是预期行为。Rust 缓存键以 `rust-android-ndk-28.2-api-24-v3-` 与 `rust-windows-v3-` 开头，增删缓存路径时须同时轮换前缀，否则命中旧键的 run 不会保存新路径；NDK 版本与 API 级别以常量写进 Rust 缓存键，升级 `flutter.ndkVersion` 时要同步改键，否则会复用旧 NDK 编译出的库。
- 发版前若改到了这些文件涉及的代码路径（EPUB 导出、图片处理、下载缓存、阅读器图片重载），必须在能构建原生库的机器上单独跑一遍 `flutter test --tags environment`。

## 产物

| 平台 | 附件 |
| --- | --- |
| Android | `venera-lean-<ver>-arm64-v8a.apk`、`venera-lean-<ver>-armeabi-v7a.apk`、`venera-lean-<ver>-x86_64.apk`、`venera-lean-<ver>.apk`（universal） |
| Windows | `venera-lean-<ver>-windows-x64.zip`（便携）、`venera-lean-<ver>-windows-x64-setup.exe`（安装包，含开始菜单/桌面快捷方式与卸载项） |
| 其他 | `SHA256SUMS` |

## Scoop 清单

- `Arteiimis/scoop-venera` 的 `update.yml` 靠 `release.yml` 发布成功后发来的 `repository_dispatch` 立即刷新，凭据是 secret `SCOOP_DISPATCH_TOKEN`：fine-grained PAT，只授 `Arteiimis/scoop-venera` 一个仓库、只给 Contents: read and write（`POST /repos/{owner}/{repo}/dispatches` 要的就是 contents write）。
- secret 缺失时这一步在 `$GITHUB_STEP_SUMMARY` 写一行然后跳过，清单回落到 `update.yml` 自带的 `17 */6 * * *` cron；cron 会被 GitHub 延迟甚至丢跑，别指望它当发布后的兜底。
- PAT 过期或权限不足会让 publish 任务变红，此时 release 已经建好，只需重建 PAT 后 `gh workflow run update.yml --repo Arteiimis/scoop-venera` 补一次。

## 应用内更新

更新检查（`lib/foundation/app_update.dart`）只接受本仓库 `releases/download/` 下的资产，按文件名后缀 `-<abi>.apk` 选择架构，universal 包作为回退。发布时不要修改这条文件名规则。
