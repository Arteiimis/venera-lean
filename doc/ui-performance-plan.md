# UI 流畅度与交互性能优化方案

状态：调研与三批实施（Wave 1–3，覆盖方案 §3 的全部工作包或安全子集）已完成并通过 `fvm flutter analyze`、`fvm flutter test --exclude-tags environment`（809 通过 / 21 跳过）与格式检查；Windows profile 合成场景基线已采集。初始基线为 `94d2ae4`（`ui/motion-consistency` 合并之后）。真机 Android / 视觉 A/B / W5.3 源 worker 池等剩余项见文末实施记录与限制。

范围：`lib/` 的页面、组件、状态、图片管线、阅读器与启动路径；`tool/` 与 `integration_test/` 的测量体系；目标平台为 Windows 桌面与 Android 真机。本文只处理用户可感知的流畅度与交互响应，不改功能、不改视觉规范、不动数据格式。

调研方式：8 个领域并行通读热点文件，产出 127 条发现；其中 87 条经过独立对抗核查，74 条确认、12 条部分确认、1 条推翻。本文只把确认的代码事实写成结论，需要真机/profile 才能定量的部分统一标为“待实测”，并归入 Phase 0。

## 0. 结论

按“先做什么”排序，而不是按严重度排序：

1. **先立尺子。** 当前唯一能采帧的套件是合成 widget（`integration_test/performance_frames_test.dart` 的 3 个用例），Android 脚本跑的只是 SQLite/HTTP 逻辑审计，没有任何真实页面、滚动、转场、翻页或启动数据，`.dart_tool/performance-audit/` 也没有基线。现有采集还会静默丢弃 >500ms 的帧（`performance_frames_test.dart:42-47`），没有 jank 判定，也没有输入延迟与内存指标。Phase 0 补测量之后再锁阈值。
2. **收益最大且最确定的一类是“重建范围失控”**，不是渲染太慢。主导航切 tab 用 `AnimatedSwitcher` + `ValueKey(页码)` 把整页卸载（`lib/components/navigation_bar.dart:860`）；`context.padding` 等扩展用 `MediaQuery.of` 订阅整份 `MediaQueryData`（`lib/foundation/context.dart:35-41`）；Windows 缩放时断点判断每像素重跑并重建 shell/首页/详情子树；`App.forceRebuild()` 遍历整棵 Element 树；详情章节区把 `SliverLayoutBuilder` 当宽度布局用，滚动每帧重算；设置写入是全键共享的单一通知（`HomePage` 监听整个 `appdata.settings`）；滑块每个 tick 都落盘。这些是 S/M 工作量的边界修正，风险低。
3. **图片解码预算只做了一半。** `tileCoverPixelBudget` 只在本地/历史封面启用（`history_image_provider.dart:23-30`、`local_comic_image.dart:16-28`）；在线封面走的 `CachedImageProvider` 与图片收藏的 `ImageFavoritesProvider` 都未覆写 `enableResize`，显示 96×128 或 200px 却按原图解码。同时离开阅读器会把 `ImageCache` 上限从 100–500MB 降回 100MB，立即逐出刚看过的封面（`lib/pages/reader/reader.dart:490-524`）。
4. **阅读器最直接的手感缺陷是单击固定延迟 200ms。** `_kDoubleTapMaxTime = 200ms`（`lib/pages/reader/gesture.dart:26`）让边缘翻页和中间呼出工具栏都要先等双击窗口（`gesture.dart:196-214`），再叠 200ms 翻页动画；默认所有用户都走这条路径（`enableDoubleTapToZoom` 默认 true）。
5. **启动把首帧不需要的工作都挡在 `runApp` 前。** 5 个 SQLite 库串行同步打开与迁移、favorites 全表 hashed-id 扫描（`favorites.dart:360`）、1.37MB `tags.json`（45,134 条）解析、19 张 tag 图标解码、OpenCC 全表、缓存目录递归对账都在 `init()` 里，而 `main.dart:34` 要 await 完才 `runApp`；Windows 还在整个 init 期间隐藏窗口。
6. **列表卡顿主要来自数据流，不是绘制。** 历史写入通知驱动所有挂载网格全量重查/重滤；屏蔽词每次列表变更全表重扫；过滤/排序后 `SliverGrid` 没有 `findChildIndexCallback`，幸存卡片全部重挂载；图片收藏一次更新查两次库并同步解码全部 JSON；搜索输入无防抖；首页收藏预览在 build 里同步全表查询。
7. **UI isolate 的长尾来自同步计算与 IO。** QuickJS `evaluate` 与 HTML 解析同步跑在主 isolate 且没有执行超时（`js_engine.dart:91,289,585`）；`appdata.saveData` 每次同步 encode→decode→encode 整份 JSON；本地库、图片收藏 provider、缓存对账有同步 SQLite/文件 IO；JXL/AVIF 解码存在全分辨率多份整帧拷贝。这些是 L 级工作，排在结构类修复之后按实测排序。
8. **光栅层先测后改。** BackdropFilter（`Appbar` 在 `blur=0` 时仍挂、宽屏 `SliverAppbar` 常驻 blur 15、阅读器全宽模糊）、路由转场的 `PhysicalModel(elevation 6)`、网格封面的 `FilterQuality.medium` 与 PhotoView 缩放，目前都只有代码推断，没有 raster 归因数据。已确认且便宜的是循环动画缺 `RepaintBoundary`：后台任务旋转图标（启动就在转）、Shimmer 骨架、FiveDot 分页动画。
9. **六个用户可见入口完全没进过性能视野**：源管理页（所有源的设置/账号/检查 Sliver 一次性构建）、CodeEditor（逐键整篇正则高亮）、SearchPage（含中文 IME 预编辑）、评论列表（逐字符解析 HTML + 每行 `SelectableText`）、详情页 `LoadingState`（内容出现前还 await `loadFolders`）和加载对话框/Toast。先补计数测试，再决定进不进排期。
10. **不动刚上线的视觉与响应式决策。** 三档宽度、统一 52px 头部、`AppMotion` token、reduce-motion、Windows 禁用 Impeller（`windows/runner/main.cpp:20-30`）都保留。本方案改的是“什么时候重建、解码、落盘”，不改“长什么样、动画多快”。

## 1. 目标、口径与护栏

### 1.1 判定口径

先固定口径，阈值等 Phase 0 基线跑出来再写死。帧预算 `B = 1e6 / refresh_hz` µs（60Hz ≈ 16.7ms，90Hz ≈ 11.1ms，120Hz ≈ 8.3ms），以实际设备刷新率为准，不用固定 16.7ms。

| 指标 | 定义 | 用途 |
| --- | --- | --- |
| `build` / `raster` / `totalSpan` | 直接取 `FrameTiming` 字段，输出 p50/p90/p95/p99/max | 区分 UI 线程与光栅线程瓶颈 |
| `jank_frame` | `build > B \|\| raster > B` | 单帧是否超预算 |
| `severe_jank` | `totalSpan > 2B \|\| missed_vsync ≥ 1` | 用户能感知的卡顿 |
| `missed_vsync[i]` | `max(0, round(frame_interval_i / B) - 1)`，`dropped_vsync = sum(missed_vsync)` | 漏帧数，不依赖 `totalSpan` 的估计 |
| `jank_ratio` / `severe_ratio` | jank 帧（或 severe 帧）占全部采样帧比例 | 单值看流畅度回归 |
| 输入延迟 | `PointerUp`/`KeyDown` 到包含响应结果的首帧 present 的时间 | 点击、翻页、输入框、快捷键 |
| TTI | `main()` → 首帧 raster → 首个真实内容帧（首页模块渲染完成）→ 可交互 | 启动分段打点 |
| 内存 | RSS、Dart heap 峰值、GC pause 次数与时长、`ImageCache` 命中/淘汰字节 | 长会话与图片优化 |
| 解码 | 单张图的解码耗时与输出像素字节数 | 解码预算与长图策略 |
| 确定性计数 | build 次数、`setState` 次数、SQL 查询次数、`saveData` 次数、`ChapterVisibility` 调用次数、`itemBuilder` 次数 | CI 可断言、无墙钟抖动 |

目标值在 Phase 0 基线后确定。拟定方向：常规滚动与转场 `jank_ratio ≤ 1%` 且无连续 `severe_jank`；点击翻页在 pointer-up 后 1 个 vsync 内出现响应；冷启动从“main→首帧”与“首帧→内容”两段分别设回归预算；长会话（20–30 分钟阅读+浏览+返回）RSS 不单调上升、图片缓存淘汰率低于基线。

### 1.2 护栏

- 保留 `doc/ui-responsive-plan.md` 的三档宽度、统一头部、`AppMotion` 三类时长与曲线、reduce-motion 行为；性能优化不得靠砍动画时长或改变视觉层级达成。
- 不用 `ResizeImage`/`cacheWidth` 绕过 provider 的解码预算：`lib/utils/image_codec.dart` 对 AVIF/JXL 的自定义解码分支会走 PNG 编解码往返（`image_codec.dart:30`）。预算必须通过 `getTargetSize`/provider 参数传入，且把预算维度写进 provider 的 key/`==`/`hashCode`。
- 不引入新的状态管理框架或代码生成；沿用 `ChangeNotifier`/`ValueNotifier`/`InheritedWidget`。
- 不改 `windows/runner/Runner.rc` 的 CompanyName/ProductName、备份 manifest、WebDAV 远端规则、数据库格式与数据版本迁移方向。
- 视觉类改动（blur、阴影、裁剪、FilterQuality、Impeller 后端）必须先拿到 Windows 与 Android 的 raster A/B 数据再动；任何 A/B 都保持开关可回退。
- 本方案每个工作包独立可合入、可回退，不依赖一次性大改。

## 2. 测量体系（W0，Phase 0）

### 2.1 现状与缺口

| 现有资产 | 实际覆盖 | 缺口 |
| --- | --- | --- |
| `integration_test/performance_frames_test.dart` | 3 个合成用例：空 `MaterialApp` + `ListView`、400 行列表滚动、8 张生成大图滚动；记录 build/raster p50/p95 | 不启动 App、不使用真实页面与主题；无 jank 比例、无漏帧、无 p99/max；>500ms 的帧被丢弃；单次运行、无热机与重复 |
| `test/list_performance_test.dart` | 确定性计数断言：历史批量删除只刷新一次、All 筛选不逐项查历史（随 CI 运行） | 覆盖太少，未成为通用模式 |
| `integration_test/performance_lists_test.dart` / `performance_audit_test.dart` | 临时 SQLite 的批量操作与 HTTP 连接池逻辑；Android 脚本默认跑这个 | `runAsync` 刻意绕开帧管线，与流畅度无关；Android 没有任何帧采样 |
| `tool/test_performance_windows.ps1` | profile 构建、运行、收集 `WIN_PERF` JSONL | 硬编码期望 3 行、无设备/构建/提交元数据、无对比脚本 |
| `tool/test_performance_android.sh` | 隔离包名、副本 APK、正式应用保护 | 目标固定为逻辑审计；不收集帧数据 |

### 2.2 三层测量

**L1 · CI 计数门禁（确定性、无墙钟）。** 沿用 `test/list_performance_test.dart` 的写法在 `test/performance/` 下扩展，随现有 `flutter test --exclude-tags environment` 运行。用 spy manager、build 计数 Widget、测试内临时目录与固定 fixture；只断言次数与状态保持，不断言毫秒。每个 Phase 1 工作包至少带一条：

- 切 tab：页面 State 实例保持、`FavoritesController` 实例不变、Home 滚动 offset 保持、切回 Explore 不重新加载。
- 依赖粒度：改变 `MediaQueryData` 的 padding/viewInsets/textScaler 时，`SmoothCustomScrollView`/`Appbar` 的 build 计数不增加；改变尺寸在同一断点内时，`ContentLayout.builder` 不重跑。
- 章节区：滚动详情页一屏，`ChapterVisibility.flat` 调用次数与章节 tile build 次数不随 `scrollOffset` 增长。
- 图片预算：`CachedImageProvider`/`ImageFavoritesProvider` 的 tile 变体给出期望的目标尺寸；provider key 因预算不同而不同；全屏变体仍为原图。
- 阅读器单击：模拟 pointer-up 后只 `pump` 一帧就触发翻页（无需 `pump(200ms)`）。
- 设置写入：连续 50 次设置变更合并为 1–2 次文件写；滑块拖动过程中不落盘、不全局通知，`onChangeEnd` 才提交。
- 列表身份：过滤/排序后幸存 tile 的 State 不变；历史通知在角标关闭时不触发网格重建。
- 图片收藏：一次更新只查一次库；每个搜索键只在防抖后查询一次。

**L2 · Profile 真实场景采样。** 在临时数据目录、固定图片 fixture、本地 loopback 漫画源上启动真实 `MainPage`（含 `NaviPane`、主题、网格），绝不触碰用户数据。Windows 由 `tool/test_performance_windows.ps1` 扩展；Android 新增一个用 `addTimingsCallback` 的集成测试目标，`tool/test_performance_android.sh` 支持传入 `INTEGRATION_TEST_TARGET` 并通过 `--dart-define=PERF_OUT=<设备路径>` + `adb pull` 或 drive response 收集，同时采 `adb shell dumpsys gfxinfo <pkg> framestats` 交叉验证。场景矩阵：

| 优先级 | 场景 | 起点/终点 | 关注 |
| --- | --- | --- | --- |
| P0 | 冷启动到首页可交互 | `main()` → 首帧 raster → 首页首个真实内容帧（模块数据渲染完） | TTI、启动阶段耗时、首帧是否二次布局 |
| P0 | 主导航切 tab 连续往返 | Home ↔ Favorites ↔ Explore，10 次 | 重建/重新请求次数、过渡帧、状态保持 |
| P0 | 封面网格滚动 | 首页/收藏/搜索 200 项，连续 fling + 慢速滚 | 解码突发、ImageCache 淘汰、jank |
| P0 | 打开详情 → 返回 | 点击卡片 → 路由首帧 → 骨架屏 → 内容首帧 → pop 完成 | 内容出现延迟、转场帧、`loadFolders` 占比 |
| P0 | 阅读器翻页与切章 | 画廊翻页 10 次；连续滚 20 屏；切章 | 单击响应、预取/解码、占位跳变 |
| P0 | Windows 窗口连续缩放跨断点 | 500→1500→500，慢/快速拖动 | resize 每帧重建范围、转场/重排 |
| P1 | 搜索输入（含中文 IME 预编辑） | 逐字输入、快速连打、删除 | 键到建议可见延迟、sliver 结构切换 |
| P1 | 图片收藏浏览/搜索/多选 | 300 条 fixture | 查询/解码耗时、行 key、选中重建范围 |
| P1 | 设置分类切换、改动主题/语言 | 进设置 → 切换分类 → 切主题 → 返回 | 整树 rebuild、ThemeData 重算、落盘 |
| P1 | 收藏搜索/多选/批量删除、侧栏开合、弹窗/菜单 | 各 10 次 | 局部重建、blur 合成 |
| P2 | 源管理页 10/30/50 源、CodeEditor 1000 行输入、连续快翻、长历史 3000 条 | 见 W7 | 覆盖缺口 |

**L3 · 专项诊断。** 只在需要归因时跑：Raster timeline/DevTools 看 saveLayer、overdraw、shader 首次编译、图层数（用于 blur、`PhysicalModel`、PhotoView）；VM service 采 20–30 分钟会话的 GC pause、Dart 堆、RSS 与 ImageCache 命中/淘汰；`Timeline`/Stopwatch 打点单次 `JsEngine.runCode`、启动各阶段、`saveData` 编码、`HistoryManager` 通知级联、解码耗时。

### 2.3 采集格式与流程

- 统一采集器：把 `_emit`/`report` 抽成共享 collector，Windows 与 Android 输出同一 schema：`case, platform, device, refresh_hz, build_mode, commit, flutter, started_at, frames, warmup_frames, build_p50/90/95/99/max_us, raster_p50/90/95/99/max_us, total_p50/90/95/99/max_us, jank_frames, severe_jank_frames, jank_ratio, missed_vsync, long_frames>2B, extra`。去掉 500ms 截尾，改为单独统计并保留 max。
- 每次采样：预热一轮丢弃，至少 `-Runs 5`；每轮清空定时器数组并断言只统计场景区间；记录设备、刷新率、构建模式、提交号与 Flutter 版本。Windows 脚本不再硬编码 `expected = 3`，改为等待测试进程退出或完成的 JSONL 哨兵行。
- 对比：新增 `tool/perf_compare.dart`（或 Dart CLI）读两份 JSONL，按 case 输出中位数差的表格与“是否显著回归”的提示；只做同机同构建模式的前后对比，不跨设备比绝对值。运行产物继续放 `.dart_tool/performance-audit/<run>/`（不入库）；仓库里只保留 L1 计数断言作为永久门禁。
- 启动打点：在 `init()` 每个阶段前后加 `Timeline.timeSync` 与 Stopwatch（profile 可见、release 零成本），事件名固定为 `startup.<stage>`，并在 L2 启动场景中把它作为 `extra.startup_stages_ms` 输出。

## 3. 优化工作包

工作包按根因归类，与调研维度不是一一对应；同一个缺陷在多个维度被报出时在这里合并一次。

### W1 重建边界与导航生命周期

#### W1.1 主 tab 常驻、懒挂载，保留 200ms 淡入淡出（Phase 1，M）

**现状。** `navigation_bar.dart:860-868` 的 `AnimatedSwitcher` 包 `KeyedSubtree(key: ValueKey(state.currentPage))`，页码变化就替换 key：旧页在过渡后销毁，新页全新挂载；过渡期间新旧两棵树同时布局与绘制。`FavoritesPage.initState` 每次重建 `FavoritesController` 并重新注册三个全局监听（`favorites_page.dart:59-66`）；`ExplorePage.initState` 重读 `explore_pages` 并新建 `TabController`（`explore_page.dart:82-93`），其混合页数据随 State 销毁；`HomePage` 根滚动没有 `PageStorageKey` 或 controller（`home_page.dart:121`），切回即回顶部。一次切页还会分别触发 `NaviPane.setState`、`_NaviMainViewState.setState` 与 `MainPage.onPageChanged` 的 `setState`。

**做法。**
- 用常驻的页面宿主替换按 key 替换：首次访问某 tab 时才构建（懒挂载），之后保留 Element；非当前页用 `Offstage` + `TickerMode(enabled: false)` + `IgnorePointer` 保持状态但不参与布局、绘制和动画。过渡期间只让当前页与离场页可见，用 `AnimatedOpacity`/`FadeTransition` 承载 `AppMotion.standard` 的 200ms 与既有曲线，不动 `AppMotion` token。
- 注意 `Offstage` 子树若仍响应 `MediaQuery`/全局通知会产生无谓重建：常驻后必须配合 W1.2、W1.7、W1.8、W2.2，让后台页的监听只在可见时工作（`TickerMode`/当前 tab 判断）。
- 首页根滚动挂 `PageStorageKey`（或自己持有 controller 并在切回时恢复）。合并重复的重建触发：`NaviPaneState.updatePage`、`_NaviMainViewState` 与 `MainPage` 的 `index` 更新目前各触发一次 setState（`MainPage.onPageChanged` 还被 `paneActions` 的 `index == 0` 判断使用，不能直接删除）；目标是一次切页只重建 chrome（顶/底栏、pane actions、指示器），页面内容由常驻宿主按可见性切换，不再随 `index` 重建。
- 验证：L1 测试切 tab 后 `FavoritesController`、Explore 数据与 Home 滚动 offset 不变；切页首帧不触发 SQLite 查询；`test/responsive_shell_test.dart` 等现有结构测试保持通过。

#### W1.2 MediaQuery 按 aspect 订阅（Phase 1，S）

**现状。** `context.dart:35-41` 的 `width/height/padding/viewInsets` 全部是 `MediaQuery.of(this)`，订阅整个 `MediaQueryData`；Flutter 3.50.1 的 `MediaQuery.of` 传 `aspect: null`，任意字段变化（键盘 `viewInsets` 动画、窗口 `size` 每像素变化、textScaler、padding）都会重建依赖者。使用点包括 `navigation_bar.dart:242,420,852,873`、`appbar.dart:164,168,217,901,1029`、`scroll.dart:31`（所有 `SmoothCustomScrollView` 的 `SliverPadding`）、`home_page.dart:123,134`、收藏侧栏与设置页，以及阅读器手势里的 `context.width/height`。

**做法。** 把扩展改为 aspect 查询：`padding → MediaQuery.paddingOf(this)`、`viewInsets → MediaQuery.viewInsetsOf(this)`、`width/height → MediaQuery.sizeOf(this)`；只在需要方向的地方用 `MediaQuery.orientationOf`。`navigation_bar.dart` 同时读 `orientation/viewPadding/systemGestureInsets` 的，改成分别调用各 `*Of` 并用局部变量；`Appbar` 的 padding 与 blur 判断不在同一次读取里耦合多个 aspect。全仓扫一遍剩余 `MediaQuery.of(`，只允许确实要“任意变化都响应”的地方保留，并在测试或简单脚本里防止新增 `MediaQuery.of(context).padding`。验收：L1 测试修改 `viewInsets` 时滚动视图/头部 build 次数为 0；修改 `padding` 只重建真正读取它的少数头部。

#### W1.3 断点门控、稳定回调与 observer 列表（Phase 1，M）

**现状。**
- `NaviPaneState.build` 顶层 `LayoutBuilder`（`navigation_bar.dart:237`）每变 1px 重跑，重造 `PopScope`/`NotificationListener`/`ContentLayout`/`Navigator`，并在 326 行新建 `observers: [widget.observer]` 列表，`Navigator.didUpdateWidget` 会因列表身份变化重新注册 observer。
- `ContentLayout`（`layout.dart:213-228`）与 `AdaptiveWidthBuilder`（`adaptive_split_view.dart:398-407`）都在 `LayoutBuilder` 里直接调用 `builder`；`HomePage` 在 `ContentLayout.builder` 中重建全部模块（`home_page.dart:106-120`），收藏详情与设置详情同样在各自 `ContentLayout` 中重建整个页面。
- `DetailPaneScope.onBack` 是每次父级 build 新建的闭包（`favorites_page.dart:173`、`settings_page.dart:195`），`updateShouldNotify` 只比身份，父级任何重建都会让详情页下跌。

**做法。**
- `ContentLayout` / `AdaptiveWidthBuilder` 改为按离散结果缓存：把上次的 class 与已构建的 child widget 存在 State 里；`LayoutBuilder` 每次照常收到新约束，但若 class 未变就返回同一个 widget 实例（Flutter 的 `Element.update` 遇到同一实例会短路，子树不重建；子级依赖约束的 `LayoutBuilder`/sliver 仍按新约束重新 layout）。只有 class 变化才通过 `setState` 更新 `ContentSizeScope` 与 child。
- `NaviPane` 同样按 `(ShellMode, sideInsets, 需要的少量尺寸)` 缓存布局子树；侧栏宽度在三档内是固定值，不需要随连续宽度重建。Navigator 的 `observers` 列表在 State 字段中建一次或使用常量列表。
- `DetailPaneScope` 的回调改成稳定身份：State 上缓存 `onBack`（或方法 tear-off + 从 State 读 inline 状态）；或 scope 携带稳定 owner 对象。`updateShouldNotify` 只比真正影响详情的字段。
- 验证：L2 Windows 持续缩放对比 `build` p95；L1 断言同断点内 resize 不调用 builder、跨断点只重建一次；详情页在 controller 通知下不重建（除非当前文件夹/选中项变化）。

#### W1.4 详情章节区缓存与索引预计算（Phase 1，M）

**现状。** `_NormalComicChapters` 与 `_GroupedComicChapters` 用 `SliverLayoutBuilder`，其 builder 依赖 `SliverConstraints`；Flutter 3.50.1 的 `SliverConstraints.operator==` 包含 `scrollOffset` 与 `userScrollDirection`，所以即使章节区已滚出视口，继续滚评论区/预览区仍每帧重跑 builder：重算 `ChapterVisibility.flat/grouped`（每次分配集合与列表，`chapter_visibility.dart:20,33`）、`ChapterOrder.apply`（标题排序会为全部章节构造排序键，`chapter_order.dart:34`）、重建 `SliverChildBuilderDelegate`（默认 `shouldRebuild: true`），已挂载 tile 全部重建。章节 tile 用 `chapters.ids.elementAt(...)` / `titles.elementAt(...)`，而 `ComicChapters.ids/titles` 是 `sync*`，线性定位成本随章节序号放大（`chapters.dart:114,307`、`models.dart:372`）；`_normalize` 每次新建 `RegExp(r'\s+')`。

**做法。**
- 把可见章节模型提升为可缓存数据：按 `(chapters 身份或 revision, chapterOrder, hideDuplicateChapters, history revision, showAll, crossAxisExtent)` 计算一次 `List<ChapterTileData>`（含 id、显示标题、已读判断所需字段）与分组前缀偏移表；tile builder 用索引数组 `O(1)` 取项，不再 `elementAt`。去重/排序结果与读者端章节抽屉共用（见 W7.8）。
- `SliverLayoutBuilder` 只负责取 `crossAxisExtent` 计算列数/上限行数；命中缓存时返回缓存的同一个 sliver widget 子树（同一 list、同一 delegate、同一 gridDelegate），避免随 `scrollOffset` 重建。或者把宽度来源换成页面的 `ContentSize`/布局宽度，彻底去掉对滚动指标的依赖。
- 正则改为 `static final`；历史变化只在真正影响可见/已读状态时更新缓存。
- 验证：L1 滚动一屏，`ChapterVisibility.flat` 调用次数为 1 或与 setState 次数一致，章节 tile build 次数不随滚动增加；L2 profile 详情页从章节区滑到评论区对比前后 `build` p95。

#### W1.5 滚动条改为自绘与仅在内容变化时更新（Phase 1，S）

**现状。** `AppScrollBar` 把滚动位置放进 State，每个滚动 tick `setState`（`scroll.dart:376,413`）；桌面拖动滚动条时历史页还会在每帧算两次 `_dragDate`（`history_page.dart:308`）。普通滚动也会重建整条滚动条子树。

**做法。** 滑块位置、可见性由 `ValueNotifier<ScrollMetrics>`（由滚动监听更新，不在 build 里 setState）驱动；`CustomPainter` 在 `RepaintBoundary` 内直接 `paint` 位置；拖拽标签改用 `ValueListenable<String?>`，只在日期字符串变化时更新。滚动时不再重建 `AppScrollBar` 的 widget 子树。

**验收。** L1：滚动 100 个通知，`AppScrollBar` build 次数不增长；L2：历史页拖滚动条对比帧时间。

#### W1.6 滑块预览与设置落盘解耦（Phase 1，S/M）

**现状。** 设置滑块每个 `onChanged` 都直接写 `appdata.settings`、`saveData`（`setting_components.dart:399`、`appdata.dart:168`），`saveData` 在 UI isolate 同步做 `toJson` → `jsonEncode` → `jsonDecode` → 再 `jsonEncode`（裁剪同步字段）→ 两次原子写（`appdata.dart` `_writeData`），并 `DataSync().uploadData()`；阅读器底部进度条每个指针移动事件都调 `toPage(i, animate:false)` → `update()` 重建整个阅读器（`scaffold.dart:754-767`、`reader.dart:1070-1112`）。

**做法。**
- 滑块改为本地 draft 状态：拖动只更新本地值与预览（阅读器页码/进度条由局部组件显示），`onChangeEnd` 才写设置与 `saveData`。阅读器 `CustomSlider` 的拖动在落手时提交一次 `jumpToPage`，拖动中不改阅读器根状态。
- `saveData` 做合并与去抖：短时间多次调用合并成一次写（最后一次状态覆盖）；构建 `syncdata` 时不要再 encode→decode，而是对内存 map 做不可变快照，用 `jsonDecode` 结果或直接裁剪副本（只复制 settings 顶层，避开整树深拷贝）；大对象编码可放 `Isolate.run` 后再写文件；`DataSync().uploadData()` 同样按内容变化与防抖触发（保留现有同步规则）。
- 阅读器的临时字段（`readerSpreadOverrides`、`detectedChapterReadingOrder`、阅读器设置）改为独立 notifier，攒到退出阅读器/节流时机再写入全局设置，避免每翻几页触发全局 settings 通知与全量落盘。
- 验证：L1 连续拖动滑块 30 步，`saveData` 文件写 0 次（拖动中）与 1 次（松手后）；L2 阅读器拖进度条的输入延迟与帧。

#### W1.7 去掉整树 `forceRebuild`，缓存主题，精确传播语言（Phase 2，M/L）

**现状。** `App.forceRebuild()`（`app.dart:114-118`）由 `MyApp._MyAppState.forceRebuild`（`main.dart:200-208`）递归 `visitChildren` 标记整棵树，主题、语言、繁体转换、源增删、导入完成都走它；`MyApp.build` 每次重算 `getTheme` 两套 `SeedColorScheme.fromSeeds`（`main.dart:215-295`），没有缓存。`HomePage`/`ExplorePage` 等以 `appdata.settings` 整体为监听源（`home_page.dart:103`、`explore_page.dart:88`）。

**做法。**
- 主题/外观：只让 `MyApp` 重建（`setState` 或把 `Theme` 依赖收敛到 `ValueListenableBuilder` 包住 `MaterialApp`），由 `Theme`/`ThemeData` 的 Inherited 机制精确传播；`getTheme` 按 `(primary, secondary, tertiary, brightness)` 做 memo（小 Map 即可），并在设置真正变化时失效。`DynamicColorBuilder` 到达的首次颜色解析与主题动画见 W5.1。
- 语言：`.tl` 直接读全局 `App.locale`，不建立依赖，这正是当初需要整树重建的原因。新增一个 locale 的 `InheritedWidget`/`InheritedModel`（例如 `AppLocaleScope`），把 `.tl` 的调用迁移到 `context` 可订阅的翻译入口，或至少在语言变化时只触发带该 scope 依赖的 widget 重建；过渡期可保留“仅语言变化时整树重建”，但不再与主题、源、导入共享。
- 源增删/导入：由 `ComicSourceManager`/数据管理器的通知驱动具体页面/列表刷新，删掉这些路径上的 `forceRebuild`。
- 自定义主题色对话框拖动时 `ColorScheme.fromSeed` 每步重算（`state-rebuild-10`）：改为节流/松手重算，应用时只写一次设置。
- 验证：L1 在包含 Home 与隐藏路由时切换主题，断言无关页面 build 次数为 0、`getTheme` 只调用被缓存命中；L2 记录主题切换耗时。

#### W1.8 设置按 key 通知（Phase 2，L）

**现状。** `appdata.settings` 是单键无关的 `ChangeNotifier`；任意设置写入通知整个 `HomePage`（其 `ListenableBuilder` 重建全部模块与 ContentLayout，并在有收藏夹预览时再查库）、`ExplorePage`（`onSettingsChanged`）等；阅读器内开关也走它。`LocalFavoritesManager`、`HistoryManager`、`ComicSourceManager` 也都是无粒度的全局通知（对应 W2.2、W2.6）。

**做法。** 在 `Settings` 上增加按 key 的订阅：内部维护 `Map<String, ValueNotifier<dynamic>>`（或按分区 `ChangeNotifier`），提供 `ValueListenable<T> listen<T>(String key)` 与分区级 `InheritedModel`；`settings[key] = v` 只在值变化时通知该 key 的监听者，同时保留 `notifyListeners()` 作为兼容路径供尚未迁移的调用方。逐步迁移首页、探索、分类、搜索页到只订阅自己用到的 key（例如首页布局/外观 key），阅读器的临时字段按 W1.6 移出。注意 key 的写入点很多，先加一个 `listen` API 和 2–3 个页面，避免一次性大改。验证：写一个无关 key，HomePage build 次数为 0。

#### W1.9 图片收藏页与行级状态（Phase 1/2，M）

**现状。** （并入 W2.5 的数据层）页面级 `_FavoritesPageState`/`_ImageFavoritesPageState` 的 setState 重建全部可见行；`_ImageFavoritesItem` 无稳定 key 且在字段里 `late final` 缓存图片列表（`image_favorites_item.dart:31,113`），排序/筛选后标题变了缩略图还是旧的；多选每次点选都重建整页与每行可见缩略图。修法见 W2.5/W2.1；这里先记录 UI 侧要求：行 key 用 `sourceKey+id`，缩略图选择状态用行内 `ValueListenable`，不要从页级 setState 下传。

### W2 列表与数据派生

#### W2.1 子项身份：`findChildIndexCallback` 与稳定 key（Phase 1，M）

**现状。** 历史、本地收藏、本地漫画的搜索/过滤/排序会改变列表顺序；`SliverChildBuilderDelegate` 默认按 index 匹配 Element，`strategy` 没变时 Flutter 会在同一 slot 复用但内容换了，幸存项无法保留 State（`comic.dart:1432`、`history_page.dart:86`、`local_favorites_page.dart:114`）。大图列表还会重解码、重播淡入。图片收藏行列表同理（无 key + `late final` 缓存）。

**做法。** 给这些 delegate 提供 `findChildIndexCallback`，用复合 key（历史用 `id@type`——同一 id 可能对应不同类型，收藏用 `id+type/sourceKey`）；过滤/排序时复用同一批 `Comic`/`FavoriteItem` 实例而不是重建；对 `_ImageFavoritesItem` 使用稳定 key 并把 `imageFavorites` 改为从 `widget` 派生或在 `didUpdateWidget` 更新；`DateFormat` 与行级衍生文本缓存为静态或条目级。验证：L1 过滤一个字符后断言幸存 `AnimatedImage` 的 State 与 `ImageProvider` 未重建；排序后行内容与标题一致。

#### W2.2 历史通知增量化、可见性门控（Phase 2，M）

**现状。** 阅读器翻页后 1 秒 debounce 调 `addHistory`（`reader.dart:709-713`），`HistoryManager.addHistoryAsync` 实际同步写 SQLite 并 `notifyListeners`（`history.dart:341-374`）；每个挂载的 `_SliverGridComicsState` 都无条件监听并在通知时清空重过滤整列表（`comic.dart:1348-1373`，含 `isBlocked`）；`HistoryPage` 每次通知同步 `getAll` 全表 + `searchableText` 预处理（`history_page.dart:27,39-50`）。阅读器打开时下方仍挂载的页面也会被波及。

**做法。** 历史角标改用按 `(id,type)` 的 `ValueListenable`/版本号（或集中式 `Map<ComicID, ValueListenable<int>>`），`SliverGridComics` 不再订阅 `HistoryManager`；默认 `showHistoryStatusOnTile == false` 时根本不注册监听。`HistoryManager` 增加带变更 id 的事件（新增/更新/删除/清空）供列表增量应用；`HistoryPage` 与 Home 的最近历史在不可见时合并到重新可见时刷新（可用 `TickerMode`/路由可见性，或简单地在 W1.1 常驻页上按当前 tab 判断）；`addHistory` 的 SQLite 写入可走异步/isolate。验证：L1 翻页写历史不会重建网格（角标关闭）或只重建单个角标（开启）；历史页不在前台时不重读表。

#### W2.3 屏蔽词过滤缓存（Phase 1，S）

**现状。** `SliverGridComics` 在每次列表变更与每帧拖拽（`_dragDate` 为了索引又重算整表过滤）都重新执行 `isBlocked` 全量过滤并分配列表（`comic.dart:1335,1364,1489`），即使配置为空也遍历。历史页拖滚动条时同样走 `_dragDate`。

**做法。** 在数据源/页面层计算一次过滤结果，按 `(源列表 identity 或 revision, blockedWords 版本)` 缓存；网格接收已过滤列表或自己缓存结果，只在该 key 变化时重扫；`_dragDate` 使用同一次过滤结果或预计算的 `lastReadTime` 数组。空屏蔽词走快速路径（直接返回原列表）。验证：L1 屏蔽词为空时过滤调用次数为 0；有屏蔽词时设置不变的情况下滚动/拖拽不增加调用次数。

#### W2.4 本地漫画页缓存与批量测量（Phase 2，M）

**现状。** 本地页每次过滤/排序/通知/测量结果都同步全量查 `local_placement`、解码全部漫画、重排（`local_comics_page.dart:229,451,328`）；按大小排序时每测完一本就触发一次过滤+排序+重建（`list-scroll-local-size-sort`）；`comics` 表无 `title/created_at` 索引，排序全表扫描（`table` 定义在 `local.dart`）。另外本地页显式 `cacheExtent: 0`（`local-cache-extent`，待实测是否造成封面晚加载）。

**做法。** `placements`/`folders` 缓存为内存 Map，随本地库写操作失效；尺寸测量结果按时间片合批（例如每 100ms 或每 N 本 `setState` 一次），先合并排序再重建；搜索只对内存快照过滤，避免重复查库；多选清理用 Set 差集。给 `comics` 表常用排序/过滤列补索引需要数据库迁移，先量出查询耗时再决定（遵循数据版本迁移规则）。`cacheExtent: 0` 做一次 A/B 再决定。验证：L1 测量 10 本只触发 1 次重建；L2 大库打开/搜索帧时间。

#### W2.5 图片收藏数据层：一次查询、防抖、内存过滤（Phase 1/2，S/M）

**现状。** `updateImageFavorites` 与 `sortImageFavorites` 各自取数，一次更新/每个搜索字符执行两次全表查询与 JSON 解码（`image_favorites_page.dart:62,70,276`、`image_favorites.dart:342`）；搜索无防抖；大库在 UI isolate 同步解析 JSON。首页图片收藏在 <=100 条时同步走 `computeImageFavorites`，>100 时才起 isolate；每次切回 Home 重算（W1.1 修复前反复发生）。

**做法。** 合并为 `query -> 内存 filter -> sort` 单管线：`updateImageFavorites` 只查询一次并把结果交给排序/过滤；`sortImageFavorites` 只操作内存列表；搜索输入加 150–250ms debounce，过滤在已解码列表上进行；按 revision 缓存解码后的 `ImageFavoritesComic`；>100 条解耦到 `Isolate.run`（复用 `image_favorites.dart` 现有 isolate 模式），并让 isolate 不重复 `App.init`/History 初始化（`startup-platform-15` 提到切回首页会再起 isolate）；首页统计由收藏写入增量维护。验证：L1 一次更新 1 次查询、一次按键防抖后 1 次查询；L2 图片收藏 300 条搜索/排序。

#### W2.6 首页数据预取与收藏夹预览（Phase 2，M）

**现状。** 首页首次展示时多个模块在 `initState`/build 中同步查 SQLite 并解码 JSON（`home_page.dart:572,644,293`、`state-rebuild-13`）；`_FavoriteFolderPreview` 在 build 里全量查询收藏（`home_page.dart:1249`、`favorites.dart:514`，`display_order` 无索引），并监听整个 `LocalFavoritesManager`；首页是 `ListenableBuilder` 监听整个 `appdata.settings`，任何设置写入都重算。

**做法。** 首页近期数据（历史、本地、稍后读、收藏预览、图片收藏统计）统一通过一个轻量预取层缓存，首次渲染先显示模块骨架/占位、数据到达后局部刷新；`_FavoriteFolderPreview` 改用 `LIMIT N` + 索引/内存快照，移出 build，改监听按文件夹粒度的通知（`LocalFavoritesManager` 增加 folder revision）；合并同一次启动里相邻的 `getRecent` 与 `count` 查询；配合 W1.7/W1.8 去掉整页 settings 依赖。`_FavoriteFolderPreview` 在切换收藏增删后做增量刷新。验证：L1 首次 build 不直接触发 >N 次 SQL 查询；L2 冷启动到内容帧耗时分行记录。

#### W2.7 小项批量（Phase 2，S）

- 聚合搜索横向结果用 `ListView(children:)` 一次性构建且每源常驻 KeepAlive（`list-scroll-aggregated-search-eager`）→ 改 `SliverList`/`ListView.builder` + 受控保活。
- 分类页每个分区一次性构建全部标签（`list-scroll-categories-eager`）→ 大分区懒加载，先量标签数量分布。
- 标签建议每次按键线性扫描全量 tag 翻译字典（`list-scroll-tag-suggestions-scan`）→ 建一次索引/过滤，配合 W7.3 的防抖。
- `ScrollController`/`TabController` 未释放（`list-scroll-controller-leaks`）逐一修复，在 Settings 变化与重复进入页面时验证不累积。
- `list_scroll_continuous_pages`：连续滚动列表每帧重复过滤/扫描所有页网格——按 W1.4/W2.1 的缓存与身份方案一并处理。

### W3 图片解码、缓存与预取

#### W3.1 统一解码像素预算（Phase 1，M）

**现状。** `BaseImageProvider` 已有 `tileCoverPixelBudget = 400*600` 与说明（800×1200 时 36 张封面 = 118MiB，超过 100MiB ImageCache；400×600 约 35MiB），但 `enableResize` 默认 false，只有 `HistoryImageProvider` 与 `LocalComicImageProvider` 启用。`CachedImageProvider`（所有在线源封面、详情页 144px 封面、36px 评论头像、200px 缩略图、`thumbnails.dart:154`）与 `ImageFavoritesProvider`（96×128 缩略图与全屏 PhotoView 共用）都按原图解码（`base_image_provider.dart:133,184`、`cached_image.dart:11-82`、`image_favorites_provider.dart:15`、`image_favorites_item.dart:205`）。`ImageFavoritesProvider` 的 key 不含 page，`imageKey` 为空时同章各页冲突（`image_favorites_provider.dart:162`）。

**做法。**
- 把“用途”显式化：定义预算档（tile 封面、brief 封面、详情封面、头像、缩略图、全屏），由 provider 构造参数携带并进入 `key`/`==`/`hashCode`。tile/brief 预算按实际显示尺寸 × DPR 计算（brief 最大 192×300，DPR 3 需要约 576×900，现有 400×600 在 DPR≥2.5 的 brief 模式会偏小，需把预算与 DPR 对齐或分档）。
- `CachedImageProvider` 增加缩略图变体（或 `maxDecodedPixel` 参数），网格/头像/缩略图使用预算档；详情大封面查看器与“保存封面”保留原图档。`ImageFavoritesProvider` 拆成列表缩略图档与全屏原图档，并在 key 中加入 page 与档案。
- 预算必须经 `getTargetSize`/`maxDecodedPixel` 传入（`base_image_provider.dart:133` 已支持），不要用 `ResizeImage` 包裹（AVIF/JXL 的 custom decode 会走 PNG 往返，`image_codec.dart:30`）。`resizeExtremeRatios` 对封面设为 true，避免超宽/超长封面绕过预算。
- 验证：L1 断言各档 provider 的 `key` 不同且目标尺寸正确；L2 用真实 JPEG/WebP/AVIF/JXL 量 ImageCache 命中/淘汰、内存峰值与首屏解码时间；先在首页/收藏/图片收藏各测一次再上线。

#### W3.2 极端长宽比与阅读模式解码上限（Phase 2，M）

**现状。** `_getTargetSize` 对 `imageRatio > 2 || < 0.5` 直接短路（`base_image_provider.dart:45`），长条页（如 1080×20000 约 86MB RGBA）与宽跨页按原图解码，超长纹理在 Android 上还可能超过最大纹理尺寸。画廊模式 `enableResize: false`（`network/images.dart` 侧的 ReaderImageProvider 在 gallery 下不启用，`reader_image.dart:19`、`images.dart:1681`），高分辨率页（3000×4000）两页即可挤爆 100MiB 缓存。

**做法。** 对启用预算的 provider 增加最大边长/总像素兜底（如最长边 ≤ 8192 或像素 ≤ 12–16MP，同时保宽度），长条图评估按垂直 tile 的分片渲染；画廊模式按“视口尺寸 × 最大缩放倍率（如 2–3×）”给出目标尺寸，超出时在缩放到位后再按需高清重解码（需 PhotoView 配合）；Android 按内存档位调整 `imageCache.maximumSizeBytes`。阈值以真机采样（webtoon 页尺寸、decode 耗时、RSS、纹理上限）为准，不作硬编码拍脑袋。

#### W3.3 退出阅读器不降缓存上限、按 key 淘汰阅读页（Phase 1，S）

**现状。** 阅读器按可用内存把 `imageCache.maximumSizeBytes` 调到 100–500MB（`reader.dart:490-507`），退出时无条件重置回 100MB（`reader.dart:524`）；降容立即触发 LRU 逐出，刚看的封面也被清掉，返回书库重新解码。Android 没有按内存调整。另有解码失败时删除的 `diskCacheKey` 与图片下载写入的缓存 key 不一致，坏图无法清除（`image-pipeline-decode-failure-wrong-cache-key`，S）。

**做法。** 退出时不再强制降回 100MB：至少保留本次上调值，或只逐出本次阅读页相关的大图（以 `ReaderImageProvider` 的 key 前缀/集合逐出），保留封面/缩略图；定义一份按平台与可用内存的策略（Windows/Android），避免“进一次阅读器就把书库缓存洗掉”。同时修正解码失败时的磁盘缓存 key，使坏图能被清除。验证：L1 返回书库后 `ImageCache` 仍含封面 key；L2 阅读器进出后封面命中率与重解码耗时。

#### W3.4 预取调度：下载与解码分离、可取消、尺寸先行（Phase 2，M）

**现状。** 连续模式预取窗口只增不减：`cacheImages` 对后 `preloadImageCount`（默认 4，用户可设 16）页调用 `_preDownloadImage`（`images.dart:1164`、`appdata.dart:561`），快速滚动时累积大量下载/解码，缓存 IO 串行排队，当前页读取排在预写之后。本地页走 `precacheImage` 并发全分辨率解码（`images.dart:295-321,1710`）；网络页只落盘不预解码，翻页时才解码。未知尺寸页占位固定 300px（`comic_image.dart:203-222`），图片到达后高度跳变推动视口；`_cache` 只对已解码页有效。

**做法。**
- 维护“当前页 ±N”预取集合，滚动/跳页后取消超窗任务（复用 `_StreamWrapper.cancel`/`isCurrent` 并把“仍接近当前页”纳入判断）；限制下载并发 2–3、解码并发 1–2；当前页优先于预取；`CacheManager` 区分前台读与后台预取写（或读取绕过写队列）。
- 拆分“下载预取”和“解码预取”两个队列：本地只对下一页做低优先级预热（受并发与预算约束）；网络在字节落盘后利用空闲预热下一页；翻页/跳页取消未开始的预热。
- 尺寸先行：在预取窗口内用 `ui.ImageDescriptor`/头部解析拿宽高（不整帧解码），按 `(imageKey, sourceKey, cid, eid, page)` 写进轻量尺寸表（内存 LRU + 可选轻量持久化）；占位使用真实宽高比或同章相邻页比例统计；若必须动态更新高度，在预取窗口内提前解码或锚定当前可见项。优先用本地大章节与限速源实测跳变量。
- 验证：L1 预取窗口变化时超窗任务全部取消；L2 快速滚动 20 页的并发任务数、内存峰值、翻回已看页的重解码次数、占位跳变像素。

#### W3.5 JXL / AVIF / 自动转码的 worker 复用与拷贝削减（Phase 3，L）

**现状。** `utils/image_codec.dart`：JXL 有常驻 worker 但解码完才计算目标尺寸，worker 内全分辨率产出 RGBA，再 premultiply、可选 PNG 编码、`TransferableTypedData` 传输、`ImmutableBuffer` 多份整帧拷贝；空闲 10 秒即退出，慢读时会重新起 isolate（`image_codec.dart:72,227` 与 `packages/jxl_native`）。AVIF 每张图新起一个 isolate，原生到 Dart 之间多份整帧 RGBA 拷贝，动画帧每帧走 raw decode（`image_codec.dart:36-40`、`packages/avif_native`）。自动 JXL 压缩在主 isolate 逐页 `decode/toByteData` 全帧回读，再交 worker 编码（`jxl_transcode.dart:340-368`），后台任务其实就是主 isolate 上的异步循环（`background_tasks.dart:387`）。

**做法。** 把目标尺寸/最大像素预算传进 worker，在 worker 内用 libjxl/AVIF 侧缩放后再传输；AVIF 改常驻 worker 或小池共享 FFI 绑定；消除 `Uint8List.fromList` 等不必要拷贝；阅读器会话内保活 JXL worker 或延长 idle 超时；自动转码把整页 decode→像素切片→编码都放进长期 worker isolate，主 isolate 只收进度与结果，用户活跃时暂停/节流。验证：L2 单页解码消息耗时、RSS 峰值、JXL/AVIF 页翻页帧；转码期间前台滚动帧不劣化。

#### W3.6 CachedImageProvider 并发槽改为只限下载的信号量（Phase 1，S）

**现状。** `CachedImageProvider.load` 用 `static int loadingCount` + `while (loadingCount > _kMaxLoadingCount) await Future.delayed(100ms)` 限流（`cached_image.dart:31-56`），条件写成 `>` 实际最多 9 个并发；磁盘缓存命中也要排队，每 100ms 才放行一波，36 个封面的最后一行晚 300–400ms 出现；字节返回后 9 张大图又同时解码，真正昂贵的解码阶段没有限流。

**做法。** 改成基于 `Completer` 的 FIFO 信号量：只在真正需要网络下载（非磁盘命中）时获取许可，磁盘命中直接放行；等待者被信号释放立刻唤醒；解码单独排队（若无法控制引擎解码，可在 Dart 侧按预算排队 `decodeImageBytes`，或先给 JXL/AVIF worker 限并发）。统一封面/头像/缩略图的并发入口。验证：L1 全磁盘命中时 36 个请求不被 100ms 分批；L2 首屏末行封面出现的延迟。

#### W3.7 `modifyImage` 与自定义图片处理移出主 isolate（Phase 3，L）

**现状。** `ImageDownloader`/`NetworkImages` 的缩略图配置、`onResponse`、`modifyImage` 都在主 isolate 调 QuickJS（`network/images.dart:35,200,278`）；自定义处理与 `modifyImage` 每图重新编译脚本、decode 整帧并 `toByteData` 拷贝、每图新建 QuickJS isolate、并发 1 且用 200ms 轮询（`reader_image.dart:74`、`utils/image.dart:32,344-350`、`image_codec.dart` 之外的 `network/images.dart:292`）。验证层面需要先统计常用源中启用这些钩子的比例。

**做法。** 按 `sourceKey+imageKey` 缓存图片/缩略图配置与编译后的 JS 函数；把 decode、脚本执行、PNG 编码整链放进常驻 worker isolate（复用按 source 缓存的执行器与已 init 的 QuickJS runtime），用 `TransferableTypedData` 传像素；用 Future 队列替代 200ms 轮询；对滚动中的封面限制脚本并发，预取限流；下一张可提前处理以隐藏延迟。验证：启用 `modifyImage` 的源在滚动与翻页时的帧与单图耗时。

#### W3.8 本地图片列表与 provider 同步 IO（Phase 2，M）

**现状。** `ImageFavoritesProvider.getImageFromLocal` 每张图都 `LocalManager().getImages(cid,type,eid)`，后者每次完整 `directory.list()` 扫描并排序；`load/readFromCache/writeToCache` 路径中存在同步 SQLite/文件检查（`image_favorites_provider.dart:30,102`、`local.dart:1080`）；本地漫画每张重复列目录。`LocalManager.find` 在同 provider 里对网络收藏也同步查库。

**做法。** 按 `(comicId, sourceKey, eid, ep)` 缓存解析后的本地文件路径列表与 `LocalManager.find` 结果（进入图片收藏页/章节时一次预解析）；`readFromCache/writeToCache` 改异步文件 API 或放 isolate；`getImages` 结果按章节缓存（与阅读器共用，注意目录变化失效）；列表缩略图用 W3.1 的预算档。验证：L1 同一 chapter 10 张缩略图只列目录 1 次；L2 滚动帧与 IO 次数。

### W4 阅读器交互与渲染

#### W4.1 单击即时响应（Phase 1，S）

**现状。** `_ReaderGestureDetector` 用 `Listener` + 手写 `TapGestureRecognizer` 与 `Timer` 模拟双击（`gesture.dart:175-214`）：第一次抬手只存 `_previousEvent`，必须等 `_kDoubleTapMaxTime = 200ms` 超时才调 `onTap`；`onTap` 里才判断边缘翻页或调用 `openOrClose`（`gesture.dart:217-291`）；翻页动画再用 `AppMotion.standard` 200ms（`images.dart:638-648`）。双击窗口比平台常见 300ms 还短，慢一点的双击会变成连翻两页；默认 `enableDoubleTapToZoom` 与 `enableTapToTurnPages` 均为 true，所有用户都命中延迟。

**做法（按风险从低到高）。**
1. 边缘翻页热区（左右/上下 30%）即时响应：只在中间区域参与双击缩放判定，边缘本身不需要双击等待；`onTap` 中的翻页/切换判断留在同一函数，不需要改视觉。
2. 中间区域改用标准手势组合：`DoubleTapGestureRecognizer` + 单击，或显式区分“单击已发生、随后双击到达时撤销/校正”（第一次点按立即执行 `openOrClose`，若在窗口内判定为双击缩放，再恢复工具栏状态并执行缩放）。至少让 `openOrClose` 关工具栏、翻页动画启动等主反馈不等待 200ms。
3. 双击超时对齐平台（Android `kDoubleTapTimeout` 300ms）会拉长单击延迟，只有在保留“中间等待双击”方案时才采用；推荐走 1/2。
4. 尽量在 pointer-up 即启动翻页动画（不必等动画回调），并减少同一帧内 `update()` 重建整树（W4.2）。
- 验证：L1 模拟 pointer-up 后 `pump` 一帧即看到翻页/工具栏状态变化；L2 Android/Windows 双击缩放仍可用；设置里关闭双击缩放时首帧响应更快。

#### W4.2 阅读器根状态与 `Overlay(initialEntries)` 重建（Phase 2，M）

**现状。** `_ReaderState.update()` 通过重建 `Overlay` 的 entries 触发整棵阅读器重建（`reader.dart:555,121`），键盘方向键、滚轮、自动翻页、白闪/工具栏、设置回调都会走这里；`toPage` 动画开始/结束各调一次。`update()` 覆盖顶部/底部栏、滑块、画廊 PageView 与可见 PhotoView、连续模式的 `ScrollablePositionedList` 与可见 item。`_ReaderScaffold` 的工具栏显隐、白闪遮罩、悬浮翻章按钮、页码文本都挂在同一个 rebuild 根上。

**做法。** `OverlayEntry` 固定在 State 字段（或改用普通 `Stack` + 常驻子树），不再用重建 Overlay 触发刷新；把白闪遮罩、自动翻页指示器、页码/进度文本、悬浮按钮拆为监听各自 `ValueNotifier` 的 `ValueListenableBuilder`/`AnimatedBuilder`；`toPage` 只在页码变化时通知页面状态，工具栏显隐走各自的 `AnimationController`；`_ReaderScaffold` 不再依赖整棵 `MediaQuery`（复用 W1.2，`_ReaderScaffold` 与 `Reader` 用具体 `*Of`）。连续模式下页面 item 的收藏状态进页时查库也移到异步/缓存（`reader-scaffold-query`）。验证：L1 键盘翻页时 gallery 的 PhotoView build 次数不增加（只有 PageController 与页码更新）；L2 连续滚与自动翻页帧。

#### W4.3 画廊布局状态稳定：不要用 State key 承载异步尺寸（Phase 2，M）

**现状。** `_GalleryMode` 的 key 含 `spreadLayoutRevision`（`images.dart:152-164`）；异步解析到新的宽图/跨页后 revision 变化 → 整个 `_GalleryModeState`（`PageController`、PhotoView 控制器、进行中的手势）销毁重建；预解析相邻页时也会触发。单页模式无条件运行尺寸解析并在每次解析后 `_flushSpreadSizes` → `setState` 整画廊（`images.dart:307,415,199`），`reader.isPageAnimating` 时还 50ms 重试。`reader-gallery-loading-chunk-rebuild` 每收到一个网络分块都会重建加载态 PhotoView。

**做法。** 把 `spreadLayoutRevision` 从 key 移除，保持 `_GalleryModeState`/`PageController` 稳定；宽图集合作为 `Listenable`/数据变化驱动受影响页的局部 `setState`；只在 `imagesPerPage > 1 || twoPageSpread` 时解析尺寸与更新 revision；让 `_flushSpreadSizes` 在用户拖动/惯性期间延后；去掉 `applySpreadImageSizes` 里的 `_navigationId++`/`_animationCount=0` 副作用。加载态的分块进度用局部进度条/`ValueNotifier`，不要重建 PhotoView。验证：L1 预解析到宽图后 `PageController` 实例与手势状态保持；单页模式翻页不触发 `_GalleryModeState.setState`；L2 翻页时无闪动与额外帧。

#### W4.4 连续/瀑布流占位与预取（Phase 2，M）

与 W3.4 同一工作：尺寸先行 + 真实宽高占位 + 预取取消/并发限制。阅读器侧额外要求：`ComicImage` 不再固定 300px 占位（`comic_image.dart:203-222`），从共享尺寸表取宽高比；`_ComicImageState._cache` 与 `ReaderImageProvider` 尺寸表共用 key；高度变化时尽量在预取窗口内提前确定，减少滚动锚点漂移。验证：L2 首次浏览章节的最大视口位移像素。

#### W4.5 工具栏显隐、模糊与 Android 系统栏（Phase 2，M）

**现状。** 顶部/底部栏使用全宽 `BackdropFilter`，显隐过程中模糊区域随动画每帧移动/重采样（`scaffold.dart:227,262`、`effects.dart:3-24`）；底色 0.92 接近不透明，视觉收益低但 GPU 成本在 Android 中低端机可能明显；动画同帧切换 `SystemUiMode`，安全区变化与动画叠加可能让高度在首帧跳动。`reader-toolbar-blur-and-systemui`、`startup-platform-10`（待实测）。

**做法。** 先做 A/B：用 profiler 对比开/关模糊与 sigma 降级的 raster p95（Windows Skia 与 Android Impeller 各自测）；若收益低，底色 0.92 改纯色/更低成本合成；动画改由 `AnimatedSlide`/`SlideTransition` 移动已经合成的图层（只改 transform，不每帧重采样）；`SystemUiMode` 切换延后到动画结束，或统一 edge-to-edge 避免 padding 变化。保留 `AppMotion` 时长与曲线。验证：L2 开关工具栏的 raster 序列；L1 工具栏显隐不触发页面 body 重建。

#### W4.6 阅读器杂项（Phase 2，S）

- 进入阅读器 200ms 后执行的 `onRead` 先查 `isExist` 判断是否在收藏中，只有命中并实际变化才逐文件夹查询并 notify（`favorites.dart:1216`、`reader.dart:466`、`reader-startup-delayed-db-onread`）。
- 图片收藏查看器无邻页预取、切页整页 setState，provider 在 UI isolate 做同步文件检查（`reader-image-favorites-no-prefetch`，S）：接入 W3.4/W3.8。
- 阅读器状态信息每秒轮询电池平台通道与两个 1s 定时器（`reader-status-timers`，S）：改事件驱动或仅在相关 UI 可见时轮询。
- 控制器/订阅释放不完整、退出时仍写历史且全局取消所有图片下载（`reader-dispose-gaps`，S）：在释放链中清理 timer/stream/listener，区分“取消本页预取”和“全局取消下载”。
- 阅读器设置滑块与章节滑动保存的每 tick 重建/落盘（`reader-settings-slider-save`，S）：并入 W1.6。

### W5 启动与 UI isolate 阻塞

#### W5.1 `init()` 拆分：首帧只做必需项，其余延后（Phase 2，M/L）

**现状。** `main.dart:32-35`：`await init()` 之后才 `runApp`。`init()` 依次 await `App.init`（3 个 path_provider 调用）→ `SingleInstanceCookieJar.createInstance()`（构造即同步 open SQLite 并建表，`cookie_jar.dart:15-42`）→ `App.initComponents`（`app.dart:95-106`：data→history→favorites→local→readLater 串行，最后同步 `NetworkFavoriteStatusManager().init`）→ `Future.wait`（翻译、`tags.json` 1.37MB/45,134 条、19 张图标解码、OpenCC 全表，`init.dart:85`）→ `CacheManager()` 构造时同步建库、迁移与启动整个缓存目录递归对账（`cache_manager.dart:57,98`）。`FavoritesManager.initCounts` 还 await `_initHashedIds` 的 Isolate 全表扫描（`favorites.dart:320,360`）。`local.dart:480` 启动路径有 `existsSync/readAsStringSync/createSync/deleteSync`。数据库 stamp 变化时首帧前同步 `PRAGMA quick_check`（`db.dart:75,89`）。

**做法（分两步做）。**
1. 打点：给上述每个阶段加 `Timeline.timeSync` + Stopwatch，先在 Windows 和 Android profile 上量出各阶段占比，避免盲拆。
2. 拆分：
   - critical（首帧前保留）：path_provider 一次调用（复用 `getApplicationSupportDirectory` 结果，别让 App.init、appdata、cookie 各查一次）、appdata 设置读取、首页必须的 history/local/read_later 打开（去掉迁移的同步全表扫描，迁移放首帧后或 isolate）。
   - deferred（`addPostFrameCallback`/首帧 raster 后按空闲与无交互调度）：favorites 及 `_initHashedIds`、网络收藏状态 JSON、cookie jar、`CacheManager` 构造与 reconcile、`tags.json` 解析、tag 图标解码、OpenCC（只在繁简转换开启时加载）、`AppTranslation` 若首屏不立即用也可延后；源初始化（W5.5）。
   - `tags.json` 解析与索引构建用 `Isolate.run` 返回后合并，或按命名空间懒加载；`TagIcons` 首次用到才解码；CacheManager 的目录遍历 + stat 放 isolate，只回传汇总/删除清单批量写库。
3. Windows 窗口：`show()` 等待首帧 raster（`WidgetsBinding.instance.waitUntilFirstFrameRasterized`），或与 runner 的 `SetNextFrameCallback` 协调，避免先闪空白窗；启动期间如果白屏明显，先给轻量启动内容。Android 启动主题跟随 app 的 `theme_mode`（`startup-platform-13`，低），避免系统亮+app 深色时白闪。
4. 验证：L1 启动打点测试可注入阶段并断言 critical 段不触发 favorites/tags/CacheManager（用 spy）；L2 `extra.startup_stages_ms` 与 TTI 前后对比；启动期间无丢帧（首帧后 2 秒帧序列）。

#### W5.2 `appdata` 落盘与阅读器设置写入（Phase 2，M）

除 W1.6 的滑块与去抖外：
- `saveData` 的同步 encode→decode→encode（`appdata.dart` `_writeData`）改为一次快照裁剪，必要时 `Isolate.run` 编码/写入；`comicSpecificSettings`、`readerSpreadOverrides`、`detectedChapterReadingOrder`、`comicSourceProvenance` 这些随使用累积的字段会让整份文件变大，按来源拆分或只在内容变化时写（与 `syncdata` 一致）。
- 阅读器进度/拼版覆盖等高频写入改为节流/合并；`updateHistory` 已 debounce 1s，但后续通知级联见 W2.2。
- 验证：L1 模拟 100 次写入合并次数与 syncdata 内容一致；L2 测量 `appdata.json` 大小与 `_writeData` 耗时（点击进入阅读器、调章节顺序时）。

#### W5.3 漫画源 JS/HTML 解析离开 UI isolate（Phase 3，L）

**现状。** `FlutterQjs` 未传 timeout（`js_engine.dart:91`；该 fork 只有在 `timeout` 非 0 时才装中断回调，说明目前死循环脚本能冻结整个应用）。`JsEngine.runCode` 是同步 FFI `evaluate`（`js_engine.dart:289`）；`DocumentWrapper.parse` 在回调里同步 `html.parse`（`js_engine.dart:585`），`handleHtmlCallback` 里的 `querySelector/getText` 同步执行（`306-373`）；`comic_source/parser.dart:109` 把整份源脚本同步求值，随后几十次同步 `runCode`；`ComicSourceManager.doInit` 遍历目录逐个 parse（`comic_source.dart:64`）；所有源请求经 `parser.dart:265` 的 `_runJs` 在调用 isolate 上跑同步段。已有 `IsolateJsEngine`/`JSPool` 先例（`js_pool.dart:67`），仅在 JS 侧显式 compute 时使用。

**做法（分三步，风险递减收益递增）。**
1. 立刻给 `FlutterQjs` 传合理 timeout（解析/普通请求分档），并在 `runCode`、`parse`、`_runJs` 加 `Timeline` 打点；先量出单源 eval 与搜索/详情请求的同步段耗时。
2. 启动源解析与数据映射移出首帧窗口：按首帧完成后的空闲分帧（每个源让出一帧），或直接进 worker 池；不再固定 500ms 后整批主 isolate 解析。
3. 为源请求建带超时的 worker 池（复用 `IsolateJsEngine` 模式），处理 `sendMessage` 到 UI/clipboard/cookie/HTTP 的桥接；把 `Comic.fromJson` 等纯数据映射一并放 worker。先迁列表/搜索等高频只读调用，再迁带副作用的调用。需要明确禁止在主 isolate 的长同步段，并加“单次源调用预算”告警。

验证：L2 搜索、详情、章节加载的 JS 同步段耗时与帧；一个含 1e7 次循环的测试源脚本在超时后不冻结 UI；启动后 0.5–2 秒窗口帧序列无长任务。注意 worker 中的 cookie/存储桥接与现有源兼容性，需有脚本回归测试集。

#### W5.4 其余同步 IO 与解析清理（Phase 2–3，按实测）

- 图片收藏/本地页的同步 SQLite/文件 IO：见 W3.8、W2.4。
- `CacheManager` 构造、迁移、启动对账：并入 W5.1。
- APK 更新校验（纯 Dart SHA-256）与启动恢复校验（`main-isolate-io-apk-hash`，S）：移到 `Isolate.run`，仅在下载完成与恢复需要时做。
- CBZ/备份的 ZIP 解压与条目写库（`main-isolate-io-archive-extract`，M）：移入 isolate，逐条回报进度；与加载对话框（W7.6）脱钩。
- `LocalManager` 的 `existsSync/listSync/readAsStringSync`（`main-isolate-io-local-sync-io`，M）：批量刷新与删除改异步/isolate。
- 数据库 stamp 变化触发的 `PRAGMA quick_check`（`main-isolate-io-db-verify`，待实测）：量出触发频率与耗时；显著则放只读 isolate，或仅在版本升级/崩溃恢复后校验。

#### W5.5 首帧后的 500ms 突发（Phase 2，M）

**现状。** `init.dart:146` 的 `_ensureComicSourcesInitialized` 通过 `BackgroundTasks.instance.run` 启动，但 `background_tasks.dart:389` 只是 `Future<void>(() async {...})`，仍在主 isolate；`init.dart:150` 固定延迟 500ms，恰与首页首帧/初始滚动重叠。此时 `js_engine` 初始化/`init.js` 执行、逐个源 `runCode` 解析、rhttp 原生初始化、SAF isolate 同时抢资源。

**做法。** 用首帧完成/首屏空闲（`SchedulerBinding.instance.scheduleTask` 低优先级，或 `Timer` + 交互静默 300ms 门控）安排源初始化；每解析完一个源让出一帧/一批；与 W5.3 的 worker 方案合并后整批移出主 isolate；rhttp/SAF 视初始化成本延后或并行，不与首屏滚动争抢。验证：L2 启动后 0–3 秒的帧序列，长任务（>1 帧）数量对比；首页“源卡片”出现时间不显著变差。

#### W5.6 启动后主题二次刷新（Phase 2，M）

**现状。** `DynamicColorBuilder` 异步返回系统/壁纸颜色，首帧先用默认种子色，回调到达后整树二次主题并播放 200ms 主题动画（`main.dart:284-304`）；`getTheme` 每次重算两套 `SeedColorScheme`。Android/Windows 默认设置下可见“先蓝后变”的启动闪烁。

**做法。** 在 `init()` 提前解析并缓存最近的 `(primary, secondary, tertiary)`（带短超时，拿不到就走默认）；`getTheme` 按颜色参数 memo；首帧前拿不到而回调后到达时用 `themeAnimationDuration: Duration.zero` 直接切换，只有用户主动改主题才播放 200ms；`MaterialApp` 的 `locale` 从预读设置取，避免在 build 里重新判断。验证：L2 冷启动首 500ms 的颜色/主题帧与重建次数，二次主题不产生整树 build。

### W6 光栅与视觉（实测驱动）

#### W6.1 循环动画加 `RepaintBoundary`（Phase 1，S）

**现状。** 后台任务旋转图标（启动即在转，`background_tasks.dart:18`，指到 `main_page.dart:107`）、Shimmer 骨架（`comic_page.dart:1119` 等多处）、`FiveDotLoadingAnimation` 都直接参与所在层绘制，没有独立图层；任务运行时持续满帧重绘，骨架动画在大面积内容上每帧重绘。Shimmer 仍是每帧 setState 的实现。

**做法。** 在 `RotationTransition`、`Shimmer`、`FiveDotLoadingAnimation` 外层加 `RepaintBoundary`（或把旋转图标换成自带边界的 `AnimatedBuilder`），把重绘限制在自身区域；Shimmer 改为只在自身边界内重绘，或对低端设备/大面积骨架使用固定占位/低频 shimmer（不改加载语义）。验证：L1 加载态下只重绘动画子树（可用 repaint 测试/帧 raster 对比）；L2 后台任务存在时的空闲帧与低端 Android。

#### W6.2 BackdropFilter 条件化（Phase 2，需 A/B，M）

**现状。** `Appbar`（`appbar.dart:156-187`）在 `_scrolledUnder` 为 false 时仍构建 `BackdropFilter`（`blur: 0`，见 `effects.dart:21`）；`SliverAppbar` 在 `AppbarStyle.blur` 时宽屏常驻 `blur: 15`（`appbar.dart:268-270`）；菜单/侧栏/Flyout 也有模糊；阅读器顶/底栏底色 0.92 接近不透明仍全宽模糊（W4.5）。Windows 用 Skia（`windows/runner/main.cpp:20-30` 禁用 Impeller 的实测注释），Android 默认 Impeller，成本未知。

**做法。** 未滚动/未用到时不要挂 `BackdropFilter`（条件包裹而不是 sigma=0，因为 sigma=0 仍走 saveLayer）；`SliverAppbar` 在滚动偏移为 0 或未重叠时退化为纯色 surface；菜单/浮层按同样原则按需创建；阅读器按 W4.5 A/B。对“blur 开/关、sigma 15/降级、Windows Skia / Android Impeller vs Skia”各采一组 raster p95 与 saveLayer 数，再决定保留与阈值。验证以 L2/L3 数据为准，不凭经验改视觉。

#### W6.3 路由转场与裁剪开销（Phase 2/3，需 A/B，M）

**现状。** `AppPageRoute` 每个动画帧重建 transition widget/Tween；转场给整页套 `PhysicalModel(elevation 6)` + 硬裁剪 + 双层 `SlideTransition`（`shell-navigation-09-route-transition-churn`，部分确认）。`MaterialApp` 的页面转场本身无可避免会重建路由，但 lift/parallax/elevation 的 snapshot 与裁剪叠加大页面的 raster 成本未测。

**做法。** 先在 L2 的“打开详情→返回”和“设置→详情”场景采 raster；若超出预算，尝试 `PhysicalModel` 降级/去掉视差层、只保留 `AppMotion.pageDuration` 与统一曲线，以及用 `Aware` 减少转场期间整页重绘（例如给正在离场的页面加 `RepaintBoundary` 缓存/`TickerMode` 停掉离场页动画）。不得改变转场时长与方向语义。验证：同机 A/B 的转场帧序列与视觉回归测试（现有 `test/adaptive_transition_test.dart`、`responsive_shell_test.dart` 需保持）。

#### W6.4 缩放与过滤质量（Phase 3，需 A/B，M）

**现状。** 画廊 PhotoView 缩放按布局尺寸重绘图片并每指针事件 rebuild（`reader-photoview-zoom-relayout`，未验证）；网格封面默认 `FilterQuality.medium`（`image-pipeline-animated-switcher-and-filter`，未验证）；每个 `AnimatedImage` 外包 `AnimatedSwitcher` 做淡入。

**做法。** A/B：网格封面 `FilterQuality.low` 与 `medium` 的 raster 与肉眼观感；PhotoView 双手缩放时用 `Transform.scale`（GPU 合成，手势结束收敛到目标尺寸重绘）并加 `RepaintBoundary`，在 `photo_view` fork 里做或先在阅读器侧包一层；只有实测有收益才改。`AnimatedImage` 的淡入不要叠加多余的 `AnimatedSwitcher`，用单个 `FadeTransition` 或图片本身的 `gaplessPlayback`。

### W7 覆盖缺口（补测试后再排期）

这些入口不在前六个领域的核心代码里，但都是用户可见路径。每一项先按 W0 的 L1/L2 补场景与计数，再决定是否进优化排期。

1. **源管理页（Phase 2，M）。** `_BodyState.build` 用 `for (source in ComicSource.all())` 直接生成 `_SliverComicSource`，每个源又用 `SliverToBoxAdapter(Column(children: buildSourceSettings().toList()))`、`_buildAccount().toList()`、`_SourceCheckTile` 一次性构建全部设置/账号/检查项（`comic_source_page.dart:556-586,1637-1790`）；`ComicSourceManager` 更新/排序/增删时多次 `notifyListeners` 触发整页重建。改：`SliverList.builder` + 展开时按需构建设置/账号/检查项；版本化列表；批量检查办更新只刷新受影响的源。
2. **CodeEditor（Phase 2/3，M）。** 每次按键新建 `Highlighter` 对整篇脚本做正则高亮（含 IME 预编辑），行号用非懒加载 `Column` 全量构建，进入/退出同步 `readAsStringSync`/`writeAsStringSync`（`code.dart:14-140,160-200`、`comic_source_page.dart:1436-1468`、`settings/reader.dart:660-680`）。改：只高亮可视区域/增量行；行号改懒加载；文件 IO 异步化；用 1000–2000 行 fixture 测 key→frame。
3. **SearchPage 输入（Phase 2，M）。** 每次 `onChanged`（含中文 IME 预编辑）同步执行 `findSuggestions()` 与 `suggestions.setAll`，整页 `setState` 并依据 `suggestions.isNotEmpty` 切换整棵 sliver 结构（`search_page.dart:127-152,280-306,406-470`、`tag_suggestions.dart:170-205,280-321`）。改：建议未变化不 setState、输入防抖（与 W2.7 的 tag 索引配合）、稳定 sliver 结构、列表内局部更新；测 IME composing→commit 的按键延迟。
4. **评论列表（Phase 2，M）。** `RichCommentContent` 在 `didChangeDependencies` 对每条含 HTML/URL 的评论逐字符解析，`isValidUrlChar` 每次新建正则，解析结果无缓存；普通文本用 `SelectableText`；头像走未预算的 `CachedImageProvider`；`shouldBlockComment` 每条遍历屏蔽词（`comment_widgets.dart:11-22,67-236,435-465,679-691`、`rich_comment_content.dart:103-290`）。改：解析结果按评论 id/文本缓存、正则静态、`Text.rich` 替代逐行 `SelectableText`（保留长按复制行为）、头像走 W3.1 预算档、屏蔽词用集合/索引；200 条 fixture 测首屏与滚动。
5. **详情页进入与滚动（Phase 2，M）。** `LoadingState` 在 `onDataLoaded`（内部还会调 `favoriteData.loadFolders` 的 JS/网络）完成后才退出骨架屏（`loading.dart:190-213`、`comic_page.dart:221-290`）；滚动监听在 `showFAB`/`showAppbarTitle` 阈值变化时整页 `setState` 重建所有 sliver（`comic_page.dart:102-106,159-190`）。改：`loadFolders` 等非首屏必需数据延后到内容首帧后并局部刷新；FAB 与标题用独立 notifier/局部组件；测点击卡片→路由首帧→内容首帧的延迟拆分。
6. **加载对话框与 Toast（Phase 1/2，M）。** `showLoadingDialog` 的 `AnimatedBuilder` 在每个 `setProgress`/`setMessage` 重建整个 `ContentDialog`，而 `ContentDialog` 每次 build 读完整 `MediaQuery.of` 并套 `AnimatedSize` + `IntrinsicWidth` + `ConstrainedBox` + `SingleChildScrollView`（`message.dart:3-22,25-150,224-292,323-392,411-512`）；导出/导入/清缓存等长任务用默认对话框。改：进度与文案用局部 `ValueListenableBuilder`，去掉对话框根部的 `AnimatedSize`/`IntrinsicWidth`（改固定宽度策略或测量一次）；Toast 合并去重与有上限的队列；长任务本身与 W5.4 的 isolate 化一起处理。
7. **WebView 登录/Cloudflare（Phase 3，低-中）。** `_AppWebviewState` 构造时创建 WebView environment，就绪前 build 空 `SizedBox` 只有外圈转圈；`onProgressChanged` 每次 `setState` 重建 Scaffold/Appbar/菜单；`onTitleChanged` 也 setState 并同步做 cookie/localStorage 读取与 `checkLoginStatus` JS（`webview.dart:72-122,138-181,198-233`、`comic_source_page.dart:2065-2185`）。改：进度放 `ValueNotifier` 局部更新、复用/预热 environment、title 回调里的 JS 延后；测点击到页面首帧可见的拆分。
8. **阅读器章节抽屉与分组（Phase 2，M）。** `_ChaptersView.build` 每次重算 `ChapterVisibility.flat`，tile 用 `titles/ids.elementAt`（`sync*` 线性）；`_GroupedChaptersView` 的 `chapters.groups.map(buildGroup)` 立即构建所有分组，且每组再跑一次 `ChapterVisibility.grouped` 并新建 `RegExp(r'\s+')`（`reader/chapters.dart:34-78,96-205,220-244`）。与 W1.4 共用预计算模型（分组前缀偏移、缓存后的 group 列表）；分组 tab 懒构建。用 1000 章/20 组 fixture 测打开面板与切最后一组。
9. **Windows 全屏/最大化与排序拖拽（Phase 3，低-中）。** 阅读器 `fullscreen()` 同步设窗口全屏并 `WindowFrame.setWindowFrame`（`window_frame.dart:57-63,82-165`）生成新 `MediaQuery`，所有依赖 MediaQuery 的页面重建；`_WindowButtons` 在最大化/还原时 setState，hover 用 setState 换图标。W1.2 的 aspect 查询会减少波及面，再按测出的重建范围决定；拖拽排序（首页布局、源排序）每次 drop 同步 `saveData` 整份编码（`home_layout_page.dart:21-27,72-181`），改松手后一次合并写入。`WindowPlacement` 每 100ms 轮询窗口 bounds 并在变化时每 100ms 写盘（`shell-navigation-12`，S）：改事件驱动 + 去抖。
10. **文本、字体回退与语义树（Phase 3，待测，低）。** Windows 主题以 `Noto Sans CJK` 为首选并带多级 fallback（`main.dart:219-240`），中文长文本的 TextPainter/layout 与 `textScaler` 影响未测；隐藏侧栏/主从面板仍参与语义树。用中文字符为主的页面与 TalkBack/UIA 开启状态各测一次，再决定是否精简 fallback、给隐藏面板加 `ExcludeSemantics`/`IgnorePointer`。

## 4. 实施顺序与验收

### 并行条纹（lane）划分

Phase 0 与 Phase 1 可以并行，前提是守住两条规则：**基线采样在未修改的 HEAD 上做**（独立 worktree 或合并任何 Phase 1 改动之前），**同文件的任务不并行**。按写入域分成以下车道，各车道在独立 worktree 完成实现与测试后合并，合并后统一跑 `fvm flutter analyze`、相关测试与 `git diff --check`：

| 车道 | 内容 | 主要文件域 | 并行约束 |
| --- | --- | --- | --- |
| A · 测量基线 | W0、W5.1 打点 | `integration_test/`、`tool/test_performance_*`、`lib/init.dart`、`lib/foundation/app.dart`（仅打点） | 独立；基线在 HEAD 的单独 worktree 采样 |
| B · 外壳与重建边界 | W1.1–W1.3、W1.5、W1.7–W1.9 | `navigation_bar.dart`、`main_page.dart`、`home_page.dart`、`context.dart`、`layout.dart`、`adaptive_split_view.dart`、`appbar.dart`、`scroll.dart`、收藏/设置页壳层、`appdata.dart`（W1.8） | B 内同文件串行；W1.7–W1.9 依赖 W1.1 的常驻宿主先落地 |
| C · 详情与阅读器 | W1.4、W4.1–W4.6、W7.8 | `comic_details_page/chapters.dart`、`reader/gesture.dart`、`reader/*.dart`、`utils/chapter_*.dart` | 与 D 在 `reader.dart` / `comic_page.dart` 上分 hunk；与 F 在 `reader/scaffold.dart` 上不并行 |
| D · 图片管线 | W3.1–W3.8 | `foundation/image_provider/`、`components/comic.dart`（provider 工厂）、`utils/image_codec.dart`、`network/images.dart`、缩略图/头像调用点 | 与 E 共享 `comic.dart`、`image_favorites_item.dart`，只改各自 hunk；合并后按 E→D 顺序跑测试 |
| E · 列表数据流 | W2.1–W2.7 | `components/comic.dart`（网格/过滤）、`history_page.dart`、`local_favorites_page.dart`、`image_favorites_page.dart`、`foundation/image_favorites.dart` | 与 D 共享文件见上；与 C 在 `history_page.dart`/`comic_page.dart` 不并行 |
| F · 写入路径与光栅小项 | W1.6、W2.5、W6.1、W7.6 | `setting_components.dart`、`custom_slider.dart`、`appdata.dart`、`reader/scaffold.dart`、`background_tasks.dart`、`loading.dart`、`message.dart` | 与 B 共享 `appdata.dart` 时串行；与 C 在 `reader/scaffold.dart` 不并行 |
| G · 主 isolate 与架构级 | W5.2–W5.6、W3.5、W3.7、W7 大项 | JS worker、编解码 worker、启动拆分涉及的库 | Phase 2/3；按模块独立 worktree 并行，互不共享热点文件 |

每个车道随实现交付：计数/行为测试、`fvm dart format` 仅改到的文件、`fvm flutter analyze` 结果、已知风险。合并顺序按“冲突少 → 冲突多”推进，每合一条运行相关测试，最后跑全量 `fvm flutter test --exclude-tags environment`。

### Wave 1 实施记录（已完成，提交 834e554）

按上面的车道并行实施，各流在独立 worktree 完成并自带测试后合入当前工作区；合并后 `fvm flutter analyze` 无问题，`fvm flutter test --exclude-tags environment` 668 通过 / 21 跳过，`git diff --check` 干净。

| 工作包 | 落点 | 新增/更新测试 | 备注 |
| --- | --- | --- | --- |
| W0（测量体系） | `integration_test/perf_metrics.dart`、`perf_scenarios.dart`、`performance_frames_test.dart`、`performance_frames_runner.dart`；`tool/test_performance_windows.ps1`、`test_performance_android.sh`；`lib/foundation/startup_trace.dart` 并打点 `init.dart`/`app.dart` | `test/performance_metrics_test.dart`、`test/startup_trace_test.dart` | 原 Windows 脚本构建独立 App 跑 `testWidgets` 实际无法产出样本，已改为独立 runner；跑 profile 时需先关闭已运行的 Venera Lean（同名窗口会被单实例逻辑拦截）。Android 帧目标未上真机验证。 |
| W1.1 主 tab 常驻 | `navigation_bar.dart` 的 `_NaviPageHost`，`home_page.dart` PageStorageKey | `test/shell_perf_test.dart` | 非当前页用 `Offstage` + `TickerMode(false)` + `IgnorePointer`；Flutter 3.50.1 的 `Offstage` 仍会布局子树，仅省绘制/命中/语义/动画。后台页仍会响应当前全局通知（待 W1.7/W1.8/W2.2）。 |
| W1.2 MediaQuery aspect | `context.dart` 与 shell/appbar/scroll 等按需替换 | `shell_perf_test.dart` | reader 等其余调用点留待后续统一扫尾。 |
| W1.3 断点门控 | `layout.dart`、`adaptive_split_view.dart`、`navigation_bar.dart`、详情页 onBack 稳定回调 | `shell_perf_test.dart` | 同断点 resize 返回同一子树；`ContentLayout` 在 builder 闭包变化时失效。 |
| W1.4 章节区缓存 | `chapters.dart`、`chapter_visibility.dart` | `test/chapter_section_perf_test.dart` | 只统计/缓存；`SliverLayoutBuilder` 仍会轻量执行 builder，但命中缓存后返回同一 sliver 子树。 |
| W1.6 滑块与落盘 | `setting_components.dart`、`custom_slider.dart`、`reader/scaffold.dart`、`appdata.dart` | `appdata_save_coalescing_test.dart`、`custom_slider_commit_test.dart`、`settings_slider_commit_test.dart`、`reader_scrubbing_test.dart` | `saveData` 50ms 合并 + 去掉 encode→decode→encode；编码仍在 UI isolate。 |
| W2.1/W2.3 列表身份与屏蔽词 | `comic.dart`（`findChildIndexCallback`、`BlockedComicFilter`、统一 tile wrapper）、`history_page.dart`、`image_favorites_page.dart`、`image_favorites_item.dart` | `test/list_perf_test.dart` | 屏蔽词变更不在设置监听内即时失效（与旧行为一致）；图片收藏多选仍为页级 setState。 |
| W2.5 图片收藏数据层 | `image_favorites.dart`、`image_favorites_page.dart`、`image_favorites_item.dart` | `test/list_perf_test.dart` | 搜索由 SQLite LIKE 改为已解码列表上的大小写不敏感子串匹配（`%`/`_` 变字面量）；>100 条 isolate 不再调用 `App.init`。 |
| W3.1 解码预算 | `base_image_provider.dart` 的 `ImageDecodeBudget` 档位，`cached_image.dart`、`image_favorites_provider.dart`、`history_*`、`local_comic_image.dart`、`comic.dart` 封面工厂、评论头像/图片、缩略图网格 | `test/image_decode_budget_test.dart` | 预算常量按 DPR 3 与 tile scale 1.5 估算；全屏/封面查看器/保存保持 original；`comic_page.dart` 144px 详情封面未改。 |
| W3.3 缓存策略 | `image_cache_policy.dart`、`reader.dart` 去掉退出时降回 100MB；修正解码失败清理的磁盘缓存 key | `test/image_cache_policy_test.dart` | 改为会话高水位（Windows 最高 500MB）；旧版无 page 的图片收藏缓存文件会遗留到清缓存。 |
| W3.6 并发信号量 | `future_semaphore.dart`、`cached_image.dart` | `test/future_semaphore_test.dart` | 磁盘命中绕过许可前先预检一次 `readCache`，未命中时 `loadThumbnail` 会再读一次。 |
| W4.1 单击即时响应 | `reader/gesture.dart` | `test/reader_tap_response_test.dart` | 边缘 30% 区域不再参与双击缩放（双击边缘＝翻两页）；中间双击会先乐观切换工具栏再恢复，可能有短暂闪动。 |
| W6.1 循环动画图层 | `background_tasks.dart`、`loading.dart`、`comic_page.dart` | `test/loop_animation_isolation_test.dart`、`comic_page_loading_isolation_test.dart` | 只给三个已确认的动画加 `RepaintBoundary`；其他 Shimmer 调用点（聚合搜索、详情收藏）待后续处理。 |

后续工作包在 Wave 2/3 完成；仍需真机/视觉 A/B 的项目见 Wave 2/3 记录与末尾限制。

### Wave 2 实施记录（已完成，提交 eae6cc4）

7 条并行流在独立 worktree 实现，合并后 `fvm flutter analyze` 无问题、全量测试 731 通过 / 21 跳过、修改的 86 个 Dart 文件格式检查 0 变更；修复与补丁见提交 `eae6cc4`。

| 工作包 | 落点 | 新增/更新测试 | 备注 |
| --- | --- | --- | --- |
| W1.7/W1.8/W5.6 | `main.dart`、`foundation/app.dart`、`foundation/theme_colors.dart`、`foundation/appdata.dart`（`Settings.listen/listenKeys`）、`home_page.dart`、`explore_page.dart`、`settings/app.dart`、`appearance.dart`、`theme_color_dialog.dart`、`comic_source_page.dart` 调用点 | `test/shell_state_perf_test.dart` | `forceRebuild` 改为只重建根，语言/繁简切换保留 `forceRebuildTree`；动态色首帧前预取带 100ms 上限；窗口等待首帧栅格化后显示。路线页仍会因 `Theme.of` 依赖重建。 |
| W1.5/W1.9/W2.2/W2.4/W2.7 | `components/scroll.dart`、`components/comic.dart`、`foundation/history.dart`、`history_page.dart`、`local_comics_page.dart`、`image_favorites_page/*`、`aggregated_search_page.dart`、`categories_page.dart`、`search_results_list.dart` | `test/list_perf_test.dart`、`local_size_sort_test.dart`、`scroll_bar_test.dart` | 滚动条自绘不重建子树；历史增量/可见性门控；图片收藏多选行级 notifier；本地页测量合批；聚合搜索/分类懒构建。 |
| W3.2/W3.4/W4.2/W4.3/W4.4/W4.6/W7.8 | `reader/*`（除 `chapter_comments.dart`）、`base_image_provider.dart`、`reader_image.dart`、`image_favorites_photo_view.dart`、新增 `reader/image_dimensions.dart`、`image_prefetch.dart` | `reader_prefetch_test.dart`、`reader_state_isolation_test.dart`、`reader_chapter_visibility_test.dart`、`reader_lifecycle_test.dart`、更新 `image_decode_budget_test.dart` | 固定 OverlayEntry + 独立 notifier；画廊 key 移除 spread revision；尺寸先行与下载/解码分离预取（2 下载/1 解码，取消订阅不中止共享下载）；极端比例 8 MiB / 最大边 16384，画廊 12 MiB；章节抽屉缓存分组。 |
| W3.5 | `utils/image_codec.dart`、`foundation/jxl_transcode.dart`、`packages/jxl_native`、`packages/avif_native` Dart FFI 包装 | `test/image_codec_worker_test.dart`、更新原生 codec/transcode 测试 | JXL/AVIF worker 内预乘区域缩放与常驻 AVIF worker；JXL 自动转码整页解码/切片/编码移入长期 worker；原生库无缩放 API，原生解码仍全分辨率（减少拷贝与主 isolate 占用）；自定义编码器回退 PNG 全分辨率；环境受限格式（JPEG/WebP/GIF/16-bit 等）经协议主线程解码。 |
| W5.1/W5.5 | `init.dart`、`app.dart`（初始化）、`favorites.dart`、`local.dart`、`cache_manager.dart`、`comic_source/comic_source.dart`、`cookie_jar.dart` | `test/startup_scheduling_test.dart`、`startup_deferred_components_test.dart`、`cache_manager_deferred_test.dart` | cookie/网络收藏状态/tags 与图标/收藏维护/CacheManager 对账移首帧后；收藏哈希扫描延后；源初始化等首帧+300ms 交互静默并让帧；翻译/OpenCC 仍首帧前，quick_check 未在本流迁移（后由 W5.4 完成）。 |
| W7.3/W7.4/W7.2（组件）/W2.7 tag 索引 | `search_page.dart`、`tag_suggestions.dart`、`comment_widgets.dart`、`rich_comment_content.dart`、`comments_preview.dart`、`chapter_comments.dart`、`code.dart` | `tag_suggestion_index_test.dart`、`search_page_suggestions_test.dart`、`comment_rendering_perf_test.dart`、`code_editor_perf_test.dart` | 搜索 180ms 防抖与 IME composing 门控；标签倒排索引与原线性算法等价；评论解析 LRU 缓存（仍保留 `SelectableText.rich`）；CodeEditor 按 ~40 行 chunk 缓存 + 可视行号。 |
| W7.5/W7.6/W7.7/W7.9 | `comic_details_page/comic_page.dart`、`components/loading.dart`、`components/message.dart`、`pages/webview.dart`、`pages/comic_source_page.dart`（登录）、`components/window_frame.dart`、`settings/home_layout_page.dart` | `comic_page_detail_perf_test.dart`、`loading_dialog_rebuild_test.dart`、`toast_queue_test.dart`、`webview_rebuild_test.dart`、`window_placement_test.dart`、`home_layout_save_test.dart` | 详情收藏夹延迟到内容首帧；FAB/标题 notifier；对话框稳定宽度局部进度；Toast 去重上限 3；Windows WebView 环境预热；WindowPlacement 事件驱动+250ms 写盘去抖（异常强杀可能丢最后一次移动）。 |

### Wave 3 实施记录（已完成，提交 5491903 + 993e282）

8 条并行流（均显式检出 `eae6cc4`）实现；合并后 `fvm flutter analyze` 无问题、全量测试 809 通过 / 21 跳过、57 个修改 Dart 文件格式检查 0 变更。`@Tags(['environment'])` 在补上安装版原生 DLL 的 PATH 后 19 通过 / 2 失败（`image_downloader_test` 的两条仅在 Windows 临时目录清理阶段报 `PathAccessException`，基线 `eae6cc4` 复现，功能断言通过）。

| 工作包 | 落点 | 新增/更新测试 | 备注 |
| --- | --- | --- | --- |
| W2.6 | 新增 `foundation/home_prefetch.dart`，`home_page.dart`、`favorites.dart` | `test/home_prefetch_test.dart` | 首帧不做 SQLite 查询，按模块 ValueListenable 占位后刷新；收藏夹按文件夹 revision 通知/索引/预览缓存；未就绪安全。 |
| W3.8 + LocalManager IO | `foundation/local.dart`、`image_favorites_provider.dart` | `local_io_cache_test.dart`、`local_restore_async_test.dart`、更新 `local_storage_migration_test.dart` | `find`/`getImages` 缓存与失效、目录单飞列目录；provider 缓存读写改异步文件 API；refresh/删除/路径校验异步化（同步兼容入口保留给不可改调用方）。 |
| W3.7 | `network/images.dart`、`utils/image.dart`、`reader_image.dart`、新增 image processing worker/cache/queue | `image_processing_queue_cache_test.dart`、`image_processing_worker_protocol_test.dart`、`image_processing_worker_native_test.dart` | 配置 LRU + 脚本编译缓存 + 优先队列取代 200ms 轮询；不透明 PNG/JXL/AVIF 整链在常驻 worker，其余格式根 isolate 解码后传 RGBA；worker 内新 JsEngine 无源全局/设置/cookie，自定义脚本顶层状态会跨图保留（需审核）。 |
| W5.3（安全子集） | `foundation/js_engine.dart`、`js_pool.dart`、`comic_source/parser.dart`、新增 `js_trace.dart` 等 | `js_trace_test.dart`、`js_engine_timeout_test.dart` | 共享源运行时加 10s 原生中断超时（解析/请求共用固定上限）与 Timeline 预算告警；修复 parser 临时源注册返回值泄漏。源请求/解析 worker 池与 SendPort 桥接因同步 JSInvokable 回调（图片 onResponse、JS UI 校验、动态分类加载器、设置回调）和跨请求 JS 全局状态未落地，留待架构改造。 |
| W5.2 | `foundation/appdata.dart`、新增 `appdata_writer.dart` | `appdata_write_pipeline_test.dart`、更新 `appdata_save_coalescing_test.dart` | JSON 编码与原子写移入 isolate、SHA-256 比对跳过未变文件、高频阅读字段 200ms/500ms 合并、生命周期 flush 与失败保留脏状态；不拆文件以保备份/数据兼容；进程强杀在窗口内仍可能丢最后一次写入。 |
| W7.1/W7.2 调用点/W7.9 | `pages/comic_source_page.dart`、新增 `source_editor_page.dart` | `comic_source_page_perf_test.dart` | 源卡片 SliverList.builder + 版本快照、展开时惰性构建设置/账号/检查项、可折叠；排序相同不写盘、库排序 250ms 合并；编辑页异步读写，超大文件编解码仍在 UI isolate。 |
| W4.5/W6.2/W6.3/W6.4/W7.10 | `reader/scaffold.dart`、`components/appbar.dart`、`effects.dart`、`components/image.dart`、`foundation/app_page_route.dart`、`reader/images.dart`、语义排除 | `backdrop_filter_policy_test.dart`、`reader_toolbar_raster_test.dart`、`route_transition_cache_test.dart`、`animated_image_fade_test.dart`、`hidden_semantics_test.dart` | 工具栏 SlideTransition + 动画结束切 SystemUiMode、关闭后卸载 BackdropFilter；未滚动/零 sigma 不挂 BackdropFilter；路由 Tween 缓存；AnimatedImage 单层淡入；隐藏工具栏/离场页排除语义。视觉 A/B（保留 0.92 模糊、sigma 15、FilterQuality.medium、PhotoView fork、路由 elevation/视差、字体 fallback）未改，待真机测量。 |
| W5.4 其余 IO | `foundation/db.dart`、`app_update*.dart`、`utils/cbz.dart`、`utils/import_comic.dart`、`utils/archive_security.dart`、`network/download.dart` | `app_update_hash_isolate_test.dart`、`archive_isolate_test.dart`、`cbz_import_isolate_test.dart`、`cbz_export_isolate_test.dart` | APK/文件 SHA-256 流式 isolate；归档/CBZ 检查、解压、复制、压缩、导入扫描移入 worker 并逐条回报进度/协作取消；DB quick_check 只读连接 worker；CBZ 的 JXL→PNG 转换仍在 UI isolate。 |
| 收尾 `993e282` | `init.dart`、`utils/image.dart`、`network/download.dart` | 现有 download/startup/local 测试 | `restoreDownloadingTasksAsync` 接入启动；下载路径校验改 `isManagedPathAsync`；自定义图片脚本 QuickJS 补 10s 超时。 |

Windows profile 合成场景基线（`pwsh tool/test_performance_windows.ps1 -Runs 1`，profile，165Hz，逐帧 JSONL 存 `.dart_tool/performance-audit/`）：Wave 1 后基线 `startup_first_frame` 1 帧 total 126.2ms / startup 51ms，`list_scroll` 362 帧 build p95 240µs / raster p95 778µs / total p95 2.66ms、jank 1 帧，`large_image_scroll` 370 帧 total p95 2.59ms、jank 0。基线仍是合成场景，不代表真实首页/阅读器/Android 帧数据。Wave 3 合并后（`993e282`，同机 profile、同脚本）复测：`startup_first_frame` 1 帧 total 138.1ms / startup 54ms（单帧启动抖动内），`list_scroll` 366 帧 build p95 321µs / raster p95 777µs / total p95 2.65ms、jank 0（基线 1 帧，build p95 240µs、max 2.04ms 为单次运行波动），`large_image_scroll` 366 帧 raster p95 651µs / total p95 2.49ms、jank 0。三个合成场景未覆盖首页/阅读器/搜索的主要改动，因此不把该结果当作真实 App 收益；收益由各工作包的确定性计数测试与全量回归证明，真实 App L2 场景与 Android 真机仍需补测。

### Phase 0：测量与基线（先做，1 个批次）

产出：L1 计数测试脚手架与 3 条代表性门禁；L2 场景套件与统一 schema；`tool/perf_compare.dart`；启动阶段打点；Windows 与 Android 各一次基线记录（含 jank/漏帧/内存/解码）。

建议先跑的实测（用来校准后续优先级，而不是全量）：

1. 真实 App 基线：冷启动、首页滚动、切 tab、打开详情、阅读器翻页、Windows 连续缩放；记录 build/raster/jank/漏帧。
2. 逐项验证高影响待实测项：tab 切换是否重新查库/发请求、`forceRebuild` 与 `getTheme` 耗时、resize 帧的重建范围、章节区滚动每帧是否重跑 builder。
3. Blur/BackdropFilter 开/关 A/B（Windows Skia + Android Impeller）；Android Impeller vs Skia 帧时间对照。
4. 图片解码链路实测：真实 JPEG/WebP/AVIF/JXL 与 1080×20000 长图；封面网格“无预算 vs 分档预算”；退出阅读器后返回书库的缓存命中与重解码。
5. 主导航/tab 切换、详情页进入、阅读器切章、源初始化（500ms 后的突发）的 Timeline/Stopwatch 拆分；单次 `JsEngine.runCode` 与 `saveData` 编码耗时。
6. 20–30 分钟阅读+浏览会话的 GC/内存/ImageCache 淘汰时间线（确认长尾帧是否来自 GC）。

退出条件：以上数据落盘到 `.dart_tool/performance-audit/baseline-<date>/`；把“目标值”表补齐；把本方案中标为“待实测”的条目按数据改判为做/不做/降级。

### Phase 1：低风险高收益（无架构改动，建议一个发布周期内分批合入）

W1.1、W1.2、W1.3、W1.4、W1.5、W1.6、W2.1、W2.3、W2.5（数据层部分）、W3.1、W3.3、W3.6、W4.1、W6.1。

合入要求：每个工作包带至少一条 L1 计数测试；涉及视觉/交互的（W1.1 淡入、W4.1 单击手势）补 widget 行为测试；在 Windows 与 Android 各跑一次 L2 前后对比，除预期项外不回归。Phase 1 结束时给出一份 before/after 表（切 tab、滚动、页面 resize、阅读器点击、首屏图片内存）。

### Phase 2：结构性修复（跨文件但范围可控）

W1.7、W1.8、W1.9、W2.2、W2.4、W2.6、W2.7、W3.2、W3.4、W3.8、W4.2、W4.3、W4.4、W4.5、W4.6、W5.1、W5.2、W5.5、W5.6、W6.2、W6.3，以及 W7.1–W7.6、W7.8 中经 Phase 0 证实的高频项。

依赖关系：
- W1.1（常驻 tab）先做或与 W1.7/W1.8/W2.2 同步做，否则后台页会继续响应全局通知。
- W1.2 是 W4.2、W4.5、W7.9 的前置（减小 MediaQuery 波及面）。
- W1.7/W1.8 一起落地才有完整收益；`forceRebuild` 的移除要覆盖所有调用点（`git grep forceRebuild`）。
- W3.1 是 W3.2/W3.4/W3.8 的前置（统一预算与 key）；W3.3 独立可先合。
- W5.1 与 W5.5 共享“首帧后空闲调度”工具；W5.3 第 1 步（timeout + 打点）可提前到 Phase 1 合入，风险最低。
- W4.1 与 W4.2 独立；W4.1 优先，因为用户感知最直接。

### Phase 3：架构级与长尾

W3.5、W3.7、W5.3（worker 池主体）、W5.4、W6.4、W7.2、W7.7、W7.9、W7.10，以及 Phase 0 里发现但本方案未列的新热点。

先决条件：Phase 0 的 L2 场景套件已能稳定跑出前后对比；L1 已有对应计数断言，能证明迁移前后行为一致（JS 源兼容性测试、图片输出像素/格式测试、ZIP/备份格式测试）。

### 持续门禁与验收

- 每个合入的优化必须附一条计数测试或性能场景；CI 只断言确定性的计数与状态，不断言墙钟。
- Profile 场景在每次涉及 UI 的发布前与 Flutter 升级后各跑一次；对比只做同机同模式。Windows 抽样记录继续放 `.dart_tool/performance-audit/`，并在 PR 描述里贴 before/after 摘要。
- 验收不看“代码看起来更快”：L1 门禁全绿、L2 目标场景达到 Phase 0 锁定的目标、且无其他场景回归；视觉类改动附同机 raster 对比与截图/测试。

## 5. 待实测清单（Phase 0 必须回答）

1. 冷启动分段：path_provider、appdata 读、5 个 DB 打开/迁移/quick_check、favorites hashed-id、tags.json、TagIcons、OpenCC、CacheManager reconcile、首次动态色各占多少毫秒？首帧后 0.5–2 秒的源解析突发影响多大？
2. 切 tab 是否真的重建 State 并重新查库/发请求？在常驻前，一次切页的 build/raster 是多少？
3. Windows 连续缩放跨断点与同断点内，各页面的 rebuild 次数与帧时间分别是多少？
4. BackdropFilter 在 Windows Skia 与 Android Impeller 上的 raster 成本：blur=0、blur=15、去掉 blur 三档，菜单/侧栏/头部/阅读器工具栏各自多少？
5. Android Impeller vs Skia 在封面滚动、详情转场、阅读器翻页上的帧时间差；Windows 保持 Skia 的现状是否符合预期？
6. 在线封面和图片收藏的真实尺寸分布与解码耗时；分档预算后 ImageCache 淘汰率、RSS 峰值与首屏/滚动时间的改善；离开阅读器降回 100MB 的实际逐出量。
7. 1080×20000 长条页与 3000×4000 画廊页的解码耗时、内存峰值、是否触发纹理上限；连续/瀑布流 300px 占位造成的实际滚动跳变量。
8. 单次 JS `runCode`（源解析、搜索、详情、章节、检查）与 `saveData` 编码（当前 appdata.json 大小）的耗时分布；`modifyImage`/自定义处理的启用比例。
9. 详情页从点击到内容首帧的拆分：`loadFolders`/JS/网络占多少？滚动阈值 setState 的整页重建耗时？
10. 20–30 分钟长会话的 GC 停顿、Dart 堆、RSS 与 ImageCache 命中/淘汰曲线；长尾帧是否由 GC 造成？
11. 覆盖缺口路径的首测：源管理页 10/30/50 源、CodeEditor 1000–2000 行输入、SearchPage 中文 IME 预编辑、评论 200 条滚动、加载对话框 60 次进度更新。
12. 全屏/最大化/还原与拖拽排序的 rebuild 范围与 `WindowPlacement` 轮询写盘频率；中文字体 fallback 与语义树成本。

## 6. 风险与不做的事

- **不**为“看起来更快”提前改视觉：blur、阴影、转场观感、图片过滤质量在 A/B 前保持原样。
- **不**通过砍动画时长、降低 `preloadImageCount` 默认值或减少预取来“优化”，除非实测证明默认值导致资源争用且 UI 提供可调值。
- **不**把 `ImageCache` 上限降得更低；正确方向是按预算解码与合理保留，而不是频繁驱逐。
- **不**在 Phase 1 大改 JS 引擎架构；先加 timeout 与打点，worker 池放 Phase 3。
- **不**在列表里引入新状态库或大重写；先用 key/身份、过滤缓存、通知粒度与隔离查询解决。
- **不**修改 `windows/runner/Runner.rc` 的 CompanyName/ProductName、`windows/runner/main.cpp` 的 Impeller 禁用、备份格式与数据版本迁移方向。
- 所有面向用户的持久化变更（索引、尺寸表、appdata 拆分）遵守单向迁移约定；先加版本/回退验证。

## 附录 A · 调研台账

127 条原始发现的压缩清单，按修正后的严重度与领域排序；同一根因在多个领域重复出现的条目一并保留，正文 W1–W7 已去重。`核查` 的“未核查”表示未进入对抗验证（低严重度或低置信度），正文未把它们当作结论使用。证据列只列前两处文件位置。

| 严重度 | 领域 | 工作量 | 结论 | 核查 | 证据 |
| --- | --- | --- | --- | --- | --- |
| 1 | image-pipeline | M | 图片收藏 96×128 缩略图解码整页原图，且每次加载扫描章节目录 | 确认 | lib/pages/image_favorites_page/image_favorites_item.dart:206<br>lib/foundation/image_provider/image_favorites_provider.dart:15 |
| 1 | image-pipeline | M | 在线源封面经 CachedImageProvider 解码时没有尺寸预算，网格封面按原图解码 | 确认 | lib/components/comic.dart:18<br>lib/foundation/image_provider/cached_image.dart:11 |
| 1 | list-scroll | M | 漫画详情章节区使用 SliverLayoutBuilder，滚动时每帧重算并重建章节网格 | 确认 | lib/pages/comic_details_page/chapters.dart:59<br>lib/pages/comic_details_page/chapters.dart:241 |
| 1 | list-scroll | M | 网络封面、缩略图与图片收藏未按显示尺寸解码，100MiB ImageCache 频繁淘汰重解码 | 确认 | lib/foundation/image_provider/base_image_provider.dart:19<br>lib/foundation/image_provider/cached_image.dart:11 |
| 1 | main-isolate-io | L | 漫画源 QuickJS 引擎与 HTML 解析全部在 UI isolate 上同步执行，且没有执行超时 | 确认 | lib/foundation/js_engine.dart:91<br>lib/foundation/js_engine.dart:289 |
| 1 | main-isolate-io | M | runApp 前 await init() 串行完成大量同步/IO 初始化，拉长冷启动到首帧（TTI） | 确认 | lib/main.dart:34<br>lib/init.dart:56 |
| 1 | reader | S | 单击翻页/呼出工具栏被手写双击识别固定延迟 200ms，构成直接输入延迟 | 确认 | lib/pages/reader/gesture.dart:26<br>lib/pages/reader/gesture.dart:196 |
| 1 | shell-navigation | M | 主导航切页用带 ValueKey 的 AnimatedSwitcher 整页替换，旧页被卸载、新页从零重建且双页同时存活 200ms | 确认 | lib/components/navigation_bar.dart:860<br>lib/components/navigation_bar.dart:864 |
| 1 | shell-navigation | S | 全局 `context.padding`/`MediaQuery.of` 订阅了完整 MediaQueryData，窗口缩放与 Android 键盘动画都会重建壳内大量组件 | 确认 | lib/foundation/context.dart:39<br>lib/components/navigation_bar.dart:242 |
| 1 | startup-platform | L | initComponents 在 runApp 前串行同步打开 5 个 sqlite 库并等待 favorites 全表 hashed-id 扫描和迁移 | 确认 | lib/foundation/app.dart:95<br>lib/foundation/appdata.dart:397 |
| 1 | startup-platform | M | 在线封面绕过 tile 像素预算：CachedImageProvider 不启用 resize，按原图分辨率解码 | 确认 | lib/foundation/image_provider/base_image_provider.dart:26<br>lib/foundation/image_provider/cached_image.dart:11 |
| 1 | state-rebuild | M | 主壳切换标签页会销毁并重建整个页面 State（AnimatedSwitcher + ValueKey(页码)） | 确认 | lib/components/navigation_bar.dart:860<br>lib/pages/main_page.dart:65 |
| 2 | image-pipeline | M | AVIF 每张图新建 isolate 且解码/传输链存在多份整帧 RGBA 拷贝 | 确认 | lib/utils/image_codec.dart:36<br>lib/utils/image_codec.dart:40 |
| 2 | image-pipeline | M | 极端长宽比图片跳过解码预算，长条页/宽跨页按原图全分辨率解码且无法缓存复用 | 确认 | lib/foundation/image_provider/base_image_provider.dart:45<br>lib/foundation/image_provider/base_image_provider.dart:33 |
| 2 | image-pipeline | M | JXL 在 worker 内全分辨率解码并多次整帧拷贝后才缩放 | 确认 | lib/utils/image_codec.dart:72<br>lib/utils/image_codec.dart:227 |
| 2 | image-pipeline | M | 自动 JXL 压缩在主 isolate 做每页 decode/toByteData 全帧回读 | 确认 | lib/foundation/jxl_transcode.dart:340<br>lib/foundation/jxl_transcode.dart:368 |
| 2 | image-pipeline | M | 本地漫画预取通过 precacheImage 并发全分辨率解码，网络页却只预热磁盘 | 部分 | lib/pages/reader/images.dart:295<br>lib/pages/reader/images.dart:317 |
| 2 | image-pipeline | M | 连续/瀑布模式未知宽高比时占位高度固定 300，图片加载后整项高度跳变引发布局/滚动跳动 | 确认 | lib/pages/reader/comic_image.dart:212<br>lib/pages/reader/comic_image.dart:203 |
| 2 | image-pipeline | L | modifyImage 源在主 isolate 解码/拷贝整帧并每图新建 JS isolate，且单并发 200ms 轮询 | 确认 | lib/network/images.dart:292<br>lib/utils/image.dart:344 |
| 2 | image-pipeline | S | 离开阅读器把 ImageCache 上限降回 100MB，立即逐出封面缓存导致返回书库重新解码 | 确认 | lib/pages/reader/reader.dart:490<br>lib/pages/reader/reader.dart:465 |
| 2 | image-pipeline | S | CachedImageProvider 用全局静态 9 槽 + 100ms 轮询限制 load，却放行并发解码 | 确认 | lib/foundation/image_provider/cached_image.dart:31<br>lib/foundation/image_provider/cached_image.dart:37 |
| 2 | list-scroll | S | 屏蔽词过滤在每次列表变更与每帧拖拽中重扫全表 | 确认 | lib/components/comic.dart:1335<br>lib/components/comic.dart:1364 |
| 2 | list-scroll | S | 章节 tile 用 sync* `chapters.ids.elementAt` 线性定位，长章节表开销随序号放大 | 确认 | lib/pages/comic_details_page/chapters.dart:114<br>lib/foundation/comic_source/models.dart:372 |
| 2 | list-scroll | M | 搜索/过滤/排序后 SliverGrid 按索引重建，幸存项无法复用状态 | 确认 | lib/components/comic.dart:1432<br>lib/pages/history_page.dart:86 |
| 2 | list-scroll | M | HistoryManager 全局通知触发所有挂载的 SliverGridComics 重建，历史页还会同步全表重读 | 部分 | lib/foundation/history.dart:341<br>lib/pages/reader/reader.dart:684 |
| 2 | list-scroll | S | 图片收藏每次更新/每个搜索字符执行两次全表查询与 JSON 解码 | 确认 | lib/pages/image_favorites_page/image_favorites_page.dart:62<br>lib/pages/image_favorites_page/image_favorites_page.dart:276 |
| 2 | list-scroll | M | 图片收藏 SliverList 子项无 key 且缓存 late final 图片列表，排序/筛选后显示旧图并整页重建 | 确认 | lib/pages/image_favorites_page/image_favorites_page.dart:281<br>lib/pages/image_favorites_page/image_favorites_item.dart:31 |
| 2 | list-scroll | M | 图片收藏缩略图加载在 UI isolate 做同步 SQLite/文件检查，本地漫画每张重复列目录 | 确认 | lib/foundation/image_provider/image_favorites_provider.dart:30<br>lib/foundation/image_provider/image_favorites_provider.dart:102 |
| 2 | list-scroll | S | AppScrollBar 每个滚动偏移 setState，历史页拖动滚动条每帧两次重算日期标签 | 确认 | lib/components/scroll.dart:376<br>lib/components/scroll.dart:413 |
| 2 | main-isolate-io | M | Appdata.saveData/writeImplicitData 在 UI isolate 同步做整份 JSON 编码-解码-编码 | 确认 | lib/foundation/appdata.dart:177<br>lib/foundation/appdata.dart:391 |
| 2 | main-isolate-io | L | 自定义图片处理与 modifyImage 每张图在主 isolate 重编译脚本、做全分辨率像素拷贝，且处理链串行 | 确认 | lib/foundation/image_provider/reader_image.dart:74<br>lib/utils/image.dart:32 |
| 2 | main-isolate-io | M | 数据库 stamp 变化时在首帧前同步执行 PRAGMA quick_check；6 个数据库在主 isolate 同步打开 | 未核查 | lib/foundation/db.dart:75<br>lib/foundation/db.dart:89 |
| 2 | main-isolate-io | M | 首页收藏文件夹预览在 build 里全量查询 SQLite 并监听整个 LocalFavoritesManager | 确认 | lib/pages/home_page.dart:1249<br>lib/foundation/favorites.dart:514 |
| 2 | main-isolate-io | M | 每次翻页 1 秒后的 HistoryManager.addHistory 通知，驱动监听页面同步全量查库/重算 | 确认 | lib/pages/reader/reader.dart:709<br>lib/foundation/history.dart:345 |
| 2 | main-isolate-io | S | 图片收藏页每次更新对全部记录解码两次，且大 JSON 列在 UI isolate 解析 | 确认 | lib/pages/image_favorites_page/image_favorites_page.dart:62<br>lib/pages/image_favorites_page/image_favorites_page.dart:70 |
| 2 | main-isolate-io | M | 每张图片的源配置读取、onResponse 与 modifyImage 都在主 isolate 触发 JS 调用 | 未核查 | lib/network/images.dart:35<br>lib/network/images.dart:200 |
| 2 | main-isolate-io | M | 本地漫画页每次过滤/排序都全量查询 local_placement、解码全部漫画并重排，且尺寸测量期间每本触发一次 | 确认 | lib/pages/local_comics_page.dart:229<br>lib/pages/local_comics_page.dart:451 |
| 2 | main-isolate-io | S | 1.36MB 标签表与翻译/图标/OpenCC 资源在首帧前同步解码并重建嵌套 Map | 确认 | assets/tags.json:1<br>lib/utils/tags_translation.dart:18 |
| 2 | measurement-harness | M | Android 侧没有帧耗时测量，现有“性能审计”只跑 SQLite/HTTP 逻辑用例 | 确认 | tool/test_performance_android.sh:16<br>integration_test/performance_audit_test.dart:9 |
| 2 | measurement-harness | M | 未定义 jank 判定，且超过 500ms 的最差帧被静默丢弃 | 确认 | integration_test/performance_frames_test.dart:42<br>integration_test/performance_frames_test.dart:47 |
| 2 | measurement-harness | L | 性能测量未接入 CI、无持久基线、无自动比较脚本 | 确认 | .github/workflows/ci.yml:55<br>.github/workflows/release.yml:64 |
| 2 | measurement-harness | L | 性能场景是孤立合成 widget，未覆盖真实 App 与任何交互路径 | 确认 | integration_test/performance_frames_test.dart:66<br>integration_test/performance_frames_test.dart:140 |
| 2 | reader | M | 连续/瀑布流模式未知尺寸图片先按 300px 占位，解码后高度跳变推移视口 | 确认 | lib/pages/reader/comic_image.dart:212<br>lib/pages/reader/images.dart:1274 |
| 2 | reader | S | 默认单页画廊也解析相邻页尺寸，并在每次解析后触发一次整画廊 setState | 确认 | lib/pages/reader/images.dart:307<br>lib/pages/reader/images.dart:415 |
| 2 | reader | M | 画廊模式不限制解码像素；连续模式对极端长条图也跳过缩放预算 | 确认 | lib/pages/reader/images.dart:1681<br>lib/foundation/image_provider/reader_image.dart:19 |
| 2 | reader | L | 画廊 pinch/双击缩放时 PhotoView 以布局+重绘方式按 scale 改图片尺寸并每指针事件 rebuild（待实测） | 未核查 | lib/pages/reader/images.dart:434<br>pubspec.yaml:29 |
| 2 | reader | M | 连续模式快速滚动会累积大量预下载/预解码，缓存 IO 串行排队，Android 缓存预算固定 | 确认 | lib/pages/reader/images.dart:1164<br>lib/foundation/appdata.dart:561 |
| 2 | reader | M | 拖动底部进度条每个指针事件都触发整棵阅读器重建 + 页面跳转 | 部分 | lib/pages/reader/scaffold.dart:754<br>lib/components/custom_slider.dart:149 |
| 2 | reader | M | 工具栏显隐动画每帧移动全宽 `BackdropFilter`，并同步切换 Android SystemUiMode 改变安全区 | 确认 | lib/pages/reader/scaffold.dart:227<br>lib/pages/reader/scaffold.dart:262 |
| 2 | reader | M | `_ReaderState.update()` 通过重建 `Overlay(initialEntries)` 触发整棵阅读器子树重建，键盘/滚轮/自动翻页与设置回调都会命中 | 确认 | lib/pages/reader/reader.dart:555<br>lib/pages/reader/reader.dart:121 |
| 2 | reader | M | 发现新的宽图/横图会销毁并整体重建 `_GalleryMode` 状态（含 PageController、PhotoView、进行中的手势） | 确认 | lib/pages/reader/images.dart:152<br>lib/pages/reader/images.dart:186 |
| 2 | shell-navigation | M | 窗口拖拽/缩放每帧触发 shell、Home 模块、Favorites/Settings 详情子树整体重建（LayoutBuilder/ContentLayout 未按断点门控） | 部分 | lib/components/navigation_bar.dart:237<br>lib/components/navigation_bar.dart:325 |
| 2 | shell-navigation | S | DetailPaneScope.onBack 每次父级构建都是新闭包，窗口缩放/controller 通知会连带重建收藏详情页与所有详情 SliverAppbar | 确认 | lib/components/adaptive_split_view.dart:31<br>lib/pages/favorites/favorites_page.dart:173 |
| 2 | shell-navigation | S | App.forceRebuild() 递归 markNeedsBuild 整棵 Element 树（含 offstage 路由与隐藏页） | 确认 | lib/main.dart:200<br>lib/foundation/app.dart:117 |
| 2 | startup-platform | M | 首帧前同步/串行解析首屏根本不需要的重资产：1.37MB tags.json（45,134 条）、19 张 tag 图标解码与 OpenCC 全表 | 确认 | lib/main.dart:34<br>lib/init.dart:85 |
| 2 | startup-platform | M | CacheManager 构造时同步建库并在首帧前启动整个缓存目录递归对账扫描（每文件 async stat + 同步 sqlite） | 确认 | lib/init.dart:104<br>lib/foundation/cache_manager.dart:57 |
| 2 | startup-platform | M | Windows 整个 init 期间窗口不可见且无启动反馈；show() 未等首帧栅格化，可能闪出空白窗格 | 确认 | lib/main.dart:33<br>lib/main.dart:36 |
| 2 | startup-platform | M | 首帧后 ~500ms 起 UI isolate 突发：JS 引擎初始化/init.js 执行 + 逐个源脚本 runCode 解析 + rhttp/SAF | 确认 | lib/init.dart:146<br>lib/foundation/js_engine.dart:76 |
| 2 | startup-platform | M | DynamicColorBuilder 异步到达 → 首帧后整树二次重主题 + 200ms 主题动画；getTheme 每次构建重算两套 SeedColorScheme | 确认 | lib/main.dart:284<br>lib/main.dart:300 |
| 2 | startup-platform | S | 循环/重绘动画缺少 RepaintBoundary：后台任务旋转图标（启动即在转）、Shimmer 骨架、FiveDot 分页动画持续触发整层重绘 | 确认 | lib/components/background_tasks.dart:18<br>lib/pages/main_page.dart:107 |
| 2 | startup-platform | M | BackdropFilter 模糊在滚动/动画中的栅格成本：SliverAppbar 宽屏常驻 blur 15、Appbar 在 blur=0 仍走 BackdropFilter、阅读器半透明全宽模糊 | 未核查 | lib/components/effects.dart:18<br>lib/components/appbar.dart:30 |
| 2 | startup-platform | M | 主 tab 切换用 AnimatedSwitcher + KeyedSubtree 销毁并重建整页：HomePage 每次重新查库/重算，>100 图像收藏还会再起 Isolate 并重复初始化 | 确认 | lib/components/navigation_bar.dart:860<br>lib/pages/main_page.dart:65 |
| 2 | state-rebuild | L | `appdata.settings` 是单键无关的全局 ChangeNotifier，任意设置写入触发首页与多页面整页重建 | 确认 | lib/foundation/appdata.dart:595<br>lib/pages/home_page.dart:103 |
| 2 | state-rebuild | S | 滑块拖动每一步都写完整 appdata（两次 atomic 写盘 + 全局通知 + reader.update） | 确认 | lib/pages/settings/setting_components.dart:399<br>lib/foundation/appdata.dart:168 |
| 2 | state-rebuild | M | HistoryManager 全局通知驱动每个挂载的 SliverGridComics 全量重建与 isBlocked 过滤；HistoryPage 每次通知重读整张表 | 确认 | lib/foundation/history.dart:345<br>lib/pages/reader/reader.dart:709 |
| 2 | state-rebuild | M | `App.forceRebuild()` 遍历整棵 Element 树并重新生成 light/dark 两套 ThemeData | 确认 | lib/main.dart:200<br>lib/main.dart:284 |
| 2 | state-rebuild | M | LocalFavoritesManager 粗粒度通知叠加主线程同步 SQLite；`onRead` 在进入阅读器时遍历全部收藏夹并无条件通知 | 确认 | lib/foundation/favorites.dart:1216<br>lib/pages/reader/reader.dart:466 |
| 2 | state-rebuild | S | 图片收藏页每次搜索按键执行两次相同同步 SQL 查询与全量 JSON 解码 | 确认 | lib/pages/image_favorites_page/image_favorites_page.dart:62<br>lib/pages/image_favorites_page/image_favorites_page.dart:70 |
| 2 | state-rebuild | M | HomePage 首次展示时多个模块在 initState/build 中同步执行 SQLite 查询与 JSON 解码 | 确认 | lib/pages/home_page.dart:103<br>lib/pages/home_page.dart:572 |
| 3 | image-pipeline | S | 每个 AnimatedImage 都包 AnimatedSwitcher 淡入，且网格封面默认 FilterQuality.medium | 未核查 | lib/components/image.dart:451<br>lib/components/image.dart:321 |
| 3 | image-pipeline | M | 缓存命中/写入与显示串在一条主 isolate 队列，含同步 SQLite 操作和 staging 写盘 | 确认 | lib/foundation/cache_manager.dart:101<br>lib/network/images.dart:104 |
| 3 | image-pipeline | S | 解码失败时删除的 diskCacheKey 与 ImageDownloader 写入的缓存 key 不一致，坏图无法清除 | 确认 | lib/foundation/image_provider/base_image_provider.dart:136<br>lib/foundation/image_provider/cached_image.dart:82 |
| 3 | image-pipeline | M | 默认画廊阅读模式对全部页面禁用解码预算，整页原图进入内存缓存 | 部分 | lib/pages/reader/images.dart:1693<br>lib/pages/reader/reader.dart:1227 |
| 3 | image-pipeline | S | 基本长条滚动偏移 | 未核查 | lib/pages/reader/images.dart:1265 |
| 3 | image-pipeline | M | 退出阅读器/刷新图片时取消操作未真正中断底层下载，且预取与当前页抢带宽 | 部分 | lib/network/images.dart:115<br>lib/network/images.dart:394 |
| 3 | image-pipeline | S | _AnimatedImageState 与 _ComicImageState 的静态 Size 缓存永不清理 | 未核查 | lib/components/image.dart:380<br>lib/pages/reader/comic_image.dart:85 |
| 3 | list-scroll | S | 聚合搜索横向结果用非懒加载 ListView(children) 且每个源常驻 KeepAlive | 未核查 | lib/pages/aggregated_search_page.dart:256<br>lib/pages/aggregated_search_page.dart:107 |
| 3 | list-scroll | M | 分类页每个分区一次性构建全部标签，标签多时首帧构建量大 | 未核查 | lib/pages/categories_page.dart:131<br>lib/pages/categories_page.dart:152 |
| 3 | list-scroll | M | 连续滚动列表随页数增长重复过滤/订阅，搜索结果每帧扫描所有页网格 | 部分 | lib/components/comic.dart:1871<br>lib/components/search_results_list.dart:316 |
| 3 | list-scroll | S | 部分 ScrollController/TabController 未释放，重复进入页面或设置变化会累积 | 未核查 | lib/pages/explore_page.dart:252<br>lib/pages/favorites/local_favorites_page.dart:1008 |
| 3 | list-scroll | S | 本地漫画页显式 cacheExtent: 0 关闭预取，快速滚动封面更晚加载（待实测假设） | 未核查 | lib/pages/local_comics_page.dart:877<br>lib/pages/local_comics_page.dart:640 |
| 3 | list-scroll | M | 本地漫画按大小排序时每测完一本就重新过滤、排序并重建整个网格 | 确认 | lib/pages/local_comics_page.dart:297<br>lib/pages/local_comics_page.dart:449 |
| 3 | list-scroll | M | 收藏 Reorder 页一次性构建全部 ComicTile 与 GridView 子项，排序写库在离开后集中执行 | 部分 | lib/pages/favorites/local_favorites_page.dart:1009<br>lib/pages/favorites/local_favorites_page.dart:1038 |
| 3 | list-scroll | M | 进入/退出多选时 Padding 与 AnimatedContainer 切换，导致所有可见卡片重挂载 | 确认 | lib/components/comic.dart:1460<br>lib/components/comic.dart:1432 |
| 3 | list-scroll | M | 搜索输入每个字符线性扫描全部标签翻译字典 | 未核查 | lib/pages/search_page.dart:132<br>lib/pages/search_result_page.dart:137 |
| 3 | list-scroll | S | ComicTile 每次 build 的固定开销：本地收藏同步查库、LayoutBuilder 与 OpenCC 逐字符转换 | 确认 | lib/components/comic.dart:3<br>lib/components/comic.dart:214 |
| 3 | main-isolate-io | S | 更新 APK 的纯 Dart SHA-256 校验在主 isolate 执行（下载后与 Android 启动恢复时） | 未核查 | lib/foundation/app_update_service.dart:394<br>lib/foundation/app_update.dart:197 |
| 3 | main-isolate-io | M | CBZ/备份的 ZIP 解压与条目写入在主 isolate 执行 | 未核查 | lib/utils/archive_security.dart:369<br>lib/utils/cbz.dart:159 |
| 3 | main-isolate-io | M | CacheManager 在启动时同步建库/迁移并启动全目录 reconcile，逐文件查库与 stat 在 UI isolate 排队执行 | 未核查 | lib/foundation/cache_manager.dart:70<br>lib/foundation/cache_manager.dart:114 |
| 3 | main-isolate-io | S | 章节列表每次 build 重新过滤/排序全部章节，且每章重复构造正则与排序键 | 未核查 | lib/pages/comic_details_page/chapters.dart:61<br>lib/utils/chapter_visibility.dart:4 |
| 3 | main-isolate-io | M | 本地库刷新、批量删除与下载队列在主 isolate 使用 existsSync/typeSync/listSync/readAsStringSync | 未核查 | lib/foundation/local.dart:132<br>lib/foundation/local.dart:775 |
| 3 | main-isolate-io | S | 开启读后移动收藏时，进入阅读器 200ms 后对每个收藏文件夹逐个同步查询 | 未核查 | lib/pages/reader/reader.dart:466<br>lib/foundation/favorites.dart:1216 |
| 3 | main-isolate-io | S | 阅读器连续滚动每进入一页就重建 Scaffold 并同步查询解码 image_favorites 判断收藏态 | 确认 | lib/pages/reader/images.dart:1082<br>lib/pages/reader/scaffold.dart:251 |
| 3 | main-isolate-io | S | 列表/卡片 build 路径存在同步 SQLite 读取，收藏徽章为每个可见 tile 注册全量通知监听 | 未核查 | lib/components/comic.dart:155<br>lib/components/comic.dart:11 |
| 3 | measurement-harness | M | 图片解码、内存峰值与图片缓存未纳入测量 | 确认 | integration_test/performance_frames_test.dart:86<br>integration_test/performance_frames_test.dart:104 |
| 3 | measurement-harness | M | 没有 FPS / 帧间隔指标，build-raster p50/p95 不能代表有效帧率 | 确认 | integration_test/performance_frames_test.dart:41<br>integration_test/performance_frames_test.dart:52 |
| 3 | measurement-harness | M | 没有输入延迟、转场帧预算或窗口 resize 性能测量 | 确认 | integration_test/performance_frames_test.dart:79<br>integration_test/performance_frames_test.dart:66 |
| 3 | measurement-harness | M | 单次运行、无预热/重复/最小样本量，全局 timings 与异步回调存在跨用例污染风险 | 确认 | integration_test/performance_frames_test.dart:33<br>integration_test/performance_frames_test.dart:35 |
| 3 | measurement-harness | M | startup_first_frame 测的是测试壳首帧且多含 100ms pump，不是真实启动或 TTI | 确认 | integration_test/performance_frames_test.dart:28<br>integration_test/performance_frames_test.dart:67 |
| 3 | measurement-harness | S | Windows 采样脚本硬编码样本数、缺环境元数据且读数后强杀进程 | 未核查 | tool/test_performance_windows.ps1:70<br>tool/test_performance_windows.ps1:71 |
| 3 | reader | S | 阅读器控制器/订阅释放不完整，退出时仍写历史且全局取消所有图片下载 | 未核查 | lib/pages/reader/images.dart:221<br>lib/pages/reader/images.dart:1065 |
| 3 | reader | S | 画廊加载态每收到一个网络分块就重建一次完整 PhotoView 与加载器 | 部分 | lib/pages/reader/images.dart:469<br>pubspec.yaml:29 |
| 3 | reader | S | 图片收藏查看器无邻页预取、切页整页 setState 重建，provider 在 UI isolate 做同步文件检查 | 未核查 | lib/pages/image_favorites_page/image_favorites_photo_view.dart:58<br>lib/pages/image_favorites_page/image_favorites_photo_view.dart:108 |
| 3 | reader | S | `Reader` 与 `_ReaderScaffold` 依赖整棵 MediaQuery，键盘/系统栏 insets 等变化会重建整棵阅读器 | 未核查 | lib/pages/reader/reader.dart:406<br>lib/foundation/context.dart:35 |
| 3 | reader | S | 阅读器设置滑块拖动每个 tick 重建阅读器并写两次 appdata JSON + 触发同步上传 | 未核查 | lib/pages/reader/scaffold.dart:831<br>lib/pages/settings/reader.dart:255 |
| 3 | reader | S | 阅读器打开 200ms 后同步扫描收藏夹表执行 `onRead` | 未核查 | lib/pages/reader/reader.dart:466<br>lib/foundation/favorites.dart:1216 |
| 3 | reader | S | 阅读器状态信息每秒轮询电池平台通道并运行两个 1s 定时器 | 未核查 | lib/pages/reader/scaffold.dart:1117<br>lib/pages/reader/scaffold.dart:1210 |
| 3 | shell-navigation | M | AdaptivePaneScaffold 隐藏的 master/detail 仍完整 build+layout，且 master widget 每次父级重建都重新创建 | 确认 | lib/components/adaptive_split_view.dart:67<br>lib/components/adaptive_split_view.dart:85 |
| 3 | shell-navigation | M | Settings 改值同步通知全局 `appdata.settings`，被覆盖的 shell 页面（Home/Favorites/Explore）仍逐键重建 | 部分 | lib/foundation/appdata.dart:595<br>lib/pages/home_page.dart:103 |
| 3 | shell-navigation | M | 头部/菜单/浮层的 BackdropFilter blur 滚动与过渡时逐帧重采样（Appbar 在 blur=0 时也保留 BackdropFilter） | 确认 | lib/components/effects.dart:18<br>lib/components/appbar.dart:173 |
| 3 | shell-navigation | S | 路由转场每动画帧重建 transition widget/Tween，并给整页套 PhysicalModel(elevation 6) + 硬裁剪 + 双层 SlideTransition | 部分 | lib/foundation/app_page_route.dart:489<br>lib/foundation/app_page_route.dart:495 |
| 3 | shell-navigation | S | 底部导航项 AnimatedBuilder 未传 child，150ms 动画每帧重建整项 widget；顶/底栏也随 MediaQuery 重建 | 未核查 | lib/components/navigation_bar.dart:660<br>lib/components/navigation_bar.dart:677 |
| 3 | shell-navigation | S | AppTabBar 在 tab 动画每帧重建整排 tab，listener 重复注册，Categories 更新时泄漏旧 TabController | 未核查 | lib/components/appbar.dart:361<br>lib/components/appbar.dart:398 |
| 3 | shell-navigation | S | WindowPlacement 用 100ms 定时轮询并在拖动/缩放时每 100ms 写盘，没有事件驱动或去抖 | 未核查 | lib/components/window_frame.dart:525<br>lib/components/window_frame.dart:504 |
| 3 | shell-navigation | S | SideBarRoute / Flyout 在滑入动画中逐帧重建遮罩层并叠加 antiAlias 裁剪/圆角阴影/BackdropFilter | 未核查 | lib/components/side_bar.dart:77<br>lib/components/side_bar.dart:183 |
| 3 | startup-platform | S | Android 在 runApp 前 await FlutterDisplayMode.setHighRefreshRate()（3 次平台通道 + setAttributes） | 部分 | lib/init.dart:114<br>pubspec.lock:212 |
| 3 | startup-platform | S | Windows 桌面常驻轮询：WindowPlacement 每 100ms 读 bounds 并在变化时写盘，heartBeat 每 1s 走 MethodChannel | 未核查 | lib/components/window_frame.dart:524<br>lib/components/window_frame.dart:209 |
| 3 | startup-platform | M | App.forceRebuild 逐元素 markNeedsBuild + MyApp setState：主题/外观改动重建整棵树并重算两套 ThemeData | 未核查 | lib/main.dart:200<br>lib/pages/settings/appearance.dart:22 |
| 3 | startup-platform | M | Android 启动主题只跟随系统亮暗而非 app 的 theme_mode：系统亮+app 深色时启动白闪，且无 values-v31 系统闪屏配置 | 未核查 | android/app/src/main/res/values/styles.xml:3<br>android/app/src/main/res/values-night/styles.xml:3 |
| 3 | startup-platform | S | 首页首帧后模块内容晚到导致布局跳动：Comic Source 卡片从空长成多行 chips + 更新徽标，Image Favorites 图表随后插入 | 未核查 | lib/pages/home_page.dart:883<br>lib/pages/home_page.dart:919 |
| 3 | state-rebuild | S | BackgroundTasks 用全局 ChangeNotifier 广播每次进度更新；任务面板与 TaskStatusText 随任意 tick 全量重建 | 未核查 | lib/foundation/background_tasks.dart:262<br>lib/foundation/background_tasks.dart:339 |
| 3 | state-rebuild | M | ComicSourceManager 粗粒度全局通知：单次源更新触发多次全应用监听者刷新与同步 DB 查询 | 未核查 | lib/foundation/comic_source/comic_source.dart:159<br>lib/pages/home_page.dart:637 |
| 3 | state-rebuild | S | 自定义主题色对话框拖动时每步 setState 并重算 `ColorScheme.fromSeed`；应用时写入分两次通知 | 未核查 | lib/pages/settings/theme_color_dialog.dart:25<br>lib/pages/settings/theme_color_dialog.dart:37 |
| 3 | state-rebuild | S | SourceCheckManager 全局通知让源列表所有检查项随任一源阶段变化重建 | 未核查 | lib/foundation/comic_source/availability.dart:282<br>lib/foundation/comic_source/availability.dart:247 |
| 3 | state-rebuild | S | 派生值在每次 build 重复计算/查询：HomeLayout 反复解析、App.locale 每个翻译字符串重建、tile 内同步查库 | 未核查 | lib/pages/home_page.dart:29<br>lib/foundation/app.dart:39 |
| 3 | state-rebuild | S | 桌面端 100ms 定时轮询窗口状态与其它周期性 Timer（低影响但持续存在） | 未核查 | lib/components/window_frame.dart:525<br>lib/init.dart:130 |
| 4 | list-scroll | S | _FavoriteFolder 在 StatelessWidget 字段创建 GlobalKey，父级重建即重置网络收藏子页列表 | 推翻 | lib/pages/favorites/network_favorites_page.dart:578<br>lib/pages/favorites/favorites_page.dart:122 |
