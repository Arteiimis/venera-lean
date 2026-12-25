# 发现子 Tab 滑动、覆盖层暗化与宽屏主侧栏收起方案

状态：已实施（2026-12-25）。基线：`398b9ce`。

三项需求分别对应一份可独立提交的改动。前两项只动转场与动效，第三项只动 shell 布局与一个持久化偏好；三者共享 `doc/ui-responsive-plan.md` 的约束：动效只用 `AppMotion` token、减少动效按 `MediaQuery.disableAnimationsOf` 归零、宽度变化不播补间、动效不驱动布局。

## 0. 结论

1. **发现页子 tab 改为按相对位置定向滑动。** 新增 `SlideTabBarView` 紧挨现有 `FadeTabBarView`；发现页改用前者，分类页保持淡入淡出。目标 tab 在当前 tab 右侧时，旧页向左滑出、新页从右滑入；在左侧时镜像。滑动时长沿用 `AppMotion.standard`（200ms，easeOutCubic），跨多个 tab 只滑一屏、不挂载中间 tab。
2. **滑入滑出时暗化被覆盖层。** 新增共享的 `CoveredScrim`（浅色 0.28 / 深色 0.42 黑色遮罩），只加在被覆盖的旧层上：路由转场的 `_SecondarySlideTransition`（同时覆盖 `SlidePageTransitionBuilder` 与 shell 内层 `StaticPageTransitionBuilder`）和 `AdaptiveDetailStack` 的 compact master / inline 下层详情。已有 barrier 的 `SideBarRoute`、`Flyout` 保持不变；淡入淡出、toast、阅读器工具栏、发现页 FAB 与并行滑动的子 tab 没有“被覆盖的层”，不暗化。
3. **宽屏主侧栏可收起。** 只在 `ShellMode.expanded`（窗口 ≥ 1300）生效：224px 带标签侧栏 ↔ 72px 图标栏，收起后省 152px。侧栏顶部提供折叠/展开按钮，`Appearance > Sidebar` 提供同一个持久化偏好 `mainSidebarCollapsed`（默认 `false`）。`ShellMode`、迟滞和内容宽度分类不变（1300 宽下 224 与 72 都让内容 ≥ 1076，始终 `ContentSize.wide`）；用户点按导致的切换瞬时落位，不做宽度补间。

## 1. 发现页子 tab 滑动

### 1.1 现状

发现页 `lib/pages/explore_page.dart:194` 和分类页 `lib/pages/categories_page.dart:102` 都用 `FadeTabBarView`（`lib/components/appbar.dart:695-878`）：点击 tab 后，旧页留在底层，新页 200ms 淡入。`AppTabBar` 的指示条与横向滚动已经跟随 `TabController.animation`（`appbar.dart:458-489, 580-649`），但内容页没有方向感。

### 1.2 组件形态

在 `lib/components/appbar.dart` 的 `FadeTabBarView` 之后新增公开的 `SlideTabBarView`（`appbar.dart` 是 `components.dart` 的 part，不需新 export）：

- 构造参数与 `FadeTabBarView` 相同：`controller`、`children`。
- 保留 `FadeTabBarView` 原样，供分类页与现有 `test/fade_tab_view_test.dart` 使用；两套算法（透明度与位移重定向）不共用一个模式开关。
- 复用同一套页面宿主约定：已访问页保存在 `_built` 中，非活动页 `Offstage + TickerMode(false) + IgnorePointer + ExcludeSemantics + ExcludeFocus`，页面外包不透明 `ColoredBox(colorScheme.surface)`，状态与滚动位置不重建。

### 1.3 方向与动效

- **方向只按相对位置决定。** 目标索引大于当前索引：内容向左走，旧页 `0 → -1`（视口宽），新页 `+1 → 0`；目标索引更小则镜像。RTL 下按 `Directionality` 翻转符号，使索引顺序仍跟随视觉方向。
- **跨多个 tab 不扫过中间页。** 0 → 2 只朝右侧方向滑一屏，200ms 同一速度；中间 tab 不挂载、不触发探索源加载，也不按索引差缩放时长。
- **使用私有 `AnimationController`，不直接跟 `TabController.animation.value`。** 后者在 0 → 2 时会连续扫过索引 0..2，强迫挂载未访问的中间页。只在 `controller.indexIsChanging == true`（用户点按 → `animateTo`）时创建位移；初始挂载、`PageStorage` 恢复、发现页重建 `TabController`、直接赋值 `controller.index` 都瞬时落位。
- **曲线与时长只用现有 token：** `AppMotion.standard(context)` + `AppMotion.standardCurve`，与 `AppTabBar` 指示条和滚动同步。减少动效时时长为 0，直接切换。
- **快速连续点击保持位置连续。** 每页保存 `(index, start, end)` 位移；重定向时先按当前进度算出所有可见页的即时偏移：新目标若已可见，就从当前偏移回到 0；其余仍可见的页从当前偏移继续向新的退出方向移动；已完全离开（|offset| ≥ 1）的页移出可见集合。没有位置跳变，最多同时存在当前可见页加新目标。
- **裁切与分层。** `Stack` 外包 `ClipRect`（`FractionalTranslation` 是绘制期变换，`Stack` 不会把它算进溢出，不裁切会画到 tab 栏上）。绘制顺序：隐藏页 → 退场页 → 当前目标页；每页位移外包 `RepaintBoundary`，`AnimatedBuilder` 传 `child`，页面子树不随每帧重建；隐藏页不订阅滑动控制器。
- **与 `AppTabBar` 的关系。** 不需要改 `AppTabBar`：点击已经用同一 token 调 `animateTo`，指示条与滚动条跟随 `TabController.animation`，与内容滑动在同一通知上启动。

### 1.4 测试与文档

- 新增 `test/slide_tab_view_test.dart`：向右/向左方向、0→2 不挂载中间页、快速同向/反向重定向连续性、状态保留、减少动效、直接设 index / controller 替换不播动画、不透明表面与 `ClipRect`、完成后的清理。
- `test/explore_scroll_test.dart:74,94,98,104` 与 `test/explore_initialization_test.dart:117,131,162` 的控件类型从 `FadeTabBarView` 改为 `SlideTabBarView`，断言意图不变。
- `test/fade_tab_view_test.dart` 保持通过（分类页仍用 fade）。
- `doc/ui-responsive-plan.md` §7.2 的表格补充“发现页子 tab 切换：按相对位置的 200ms 横向滑动”。

## 2. 滑入滑出动画的覆盖层暗化

### 2.1 现有滑入滑出动效清单

| 位置 | 被覆盖的层 | 处理 |
| --- | --- | --- |
| `AppPageRoute` 默认 `SlidePageTransitionBuilder`（`lib/foundation/app_page_route.dart:538-643`） | 下层路由页面（secondaryAnimation 驱动其 `-0.4` 视差） | **加暗化**：随 `secondaryAnimation` 0→1 变暗，pop 时 1→0 恢复 |
| shell 内层根路由 `StaticPageTransitionBuilder`（`app_page_route.dart:493-511`） | 当前 tab 根页（推入详情时作为 secondary 页退让） | **加暗化**：复用 `_SecondarySlideTransition`，一并生效 |
| `AdaptiveDetailStack` compact 模式（`lib/components/adaptive_split_view.dart:427-437`） | 底层 master（`_backgroundController` 驱动其 `-0.4` 视差） | **加暗化**：随 `_backgroundController` 0→1 变暗，返回时反向 |
| `AdaptiveDetailStack` inline 嵌套推入（`adaptive_split_view.dart:452-488, 516-558`） | 下层详情（由下一层 `controller` 的 `parallax` 驱动其 `-0.4` 视差） | **加暗化**：随 `parallax` 0→1 变暗；同级 fade 替换不加 |
| `SideBarRoute`（`lib/components/side_bar.dart:50, 65-97, 183-197`） | 整个下层界面 | 已有随动画渐变的 `black54` `ModalBarrier`，保持 |
| `Flyout`（`lib/components/flyout.dart:132-161`） | 下层界面 | 已有 0.3 遮罩，保持 |
| `PopUpWidget` / 菜单 | 下层界面 | fade/浮层，不是滑入滑出；已有 barrier 或无需暗化，保持 |
| `message.dart:99` toast 滑入 | 无（提示浮层） | 不加 |
| `reader/scaffold.dart:341,361` 顶/底工具栏滑入 | 阅读内容 | 不加：工具栏是 chrome，暗化阅读页会改变阅读观感 |
| `explore_page.dart:220` 刷新 FAB 滑入 | 无 | 不加 |
| 新增 `SlideTabBarView` | 无（新旧页并行滑过相邻区域，不重叠） | 不加 |
| `FadePageTransitionBuilder` / 主导航 tab 淡入淡出 | 不是滑动转场 | 保持原样 |

### 2.2 共享实现

新增 `lib/foundation/covered_scrim.dart`：

- 常量与亮度取值集中在这一处：浅色 `0.28`、深色 `0.42`，颜色为不透明黑；在覆盖层上通过不透明度呈现被压暗的效果。
- `CoveredScrim` 组件接收 `Animation<double> progress`（0..1 的覆盖进度）与可选的包裹 `child`；内部用 `FadeTransition(opacity: progress, child: ColoredBox(color: Colors.black.withValues(alpha: maxOpacity)))`。用 `FadeTransition` 而非逐帧 `setState`/重建，页面子树作为 `child` 不重建；`IgnorePointer` 包裹，不拦截点击、不进入语义树。
- 调用方传入的进度必须是已经按既有曲线求值的动画：路由用 `AppMotion.directional(secondaryAnimation, curve: AppMotion.pageCurve)`（iOS 与现有位移一样用原始 `animation`）；`AdaptiveDetailStack` 的下层详情用 `AppMotion.directional(parallax, curve: AppMotion.pageCurve)`；compact master 用 `_backgroundController` 本身（与其现有线性位移一致）。

### 2.3 接入点

1. **路由转场。** `_SecondarySlideTransitionState` 缓存 `_curve`（与 `_position` 同一套 `identical(animation, _source)` 失效逻辑），返回 `SlideTransition(position: _position!, child: CoveredScrim(progress: _curve!, child: widget.child))`。遮罩作为 `SlideTransition` 的子节点，随旧页一起位移；它在 Navigator 中位于新路由之下，不会盖住新页。页面完全被覆盖后遮罩保持最深，pop 时新页滑出、旧页从变暗逐渐恢复。
2. **`AdaptiveDetailStack` 背景。** `_buildBackground` 的 `AnimatedBuilder` 保持把页面作为 `child`，把 `Stack(fit: StackFit.expand, children: [child, Positioned.fill(child: CoveredScrim(progress: _backgroundController))])` 用作 `FractionalTranslation` 的固定子节点；只随 `_backgroundController` 变化透明度，不重建 master。
3. **`AdaptiveDetailStack` 内层详情。** `_AdaptiveDetailEntryView` 在 `!fade && parallax != null` 时，为当前条目添加 `Positioned.fill(child: CoveredScrim(progress: parallaxCurved))`，放在 `FractionalTranslation` 内、页面 `child` 之上；顶层详情没有 `parallax`，不会暗化自己；同级 fade 替换（`entry.fade == true`）保持不暗化。

### 2.4 边界与性能

- 遮罩不接收指针、不产生语义节点；返回按钮、滚动与点击在转场完成后仍落在正确的层。
- 新页没有遮罩；旧页 `secondaryAnimation = 0` 时 `FadeTransition` 不绘制任何可见颜色，无闪烁。
- 每个转场层只多一个 `Stack` 与一个 `FadeTransition`；页面内容始终通过 `child` 复用，`RepaintBoundary` 沿用现有结构（`AppPageRoute` 的 `PhysicalModel`、`AdaptiveDetailStack` 的 `RepaintBoundary`）。
- 不新增 `AnimationController`；遮罩只读取已有转场进度，因此与位移严格同帧、可被中断，减少动效时随进度瞬间归零。
- `FadePageTransitionBuilder`、`FadeTabBarView`、`SlideTabBarView` 与主导航 `_NaviPageHost` 不接入遮罩。

### 2.5 测试

- 新增 `test/covered_scrim_test.dart`：亮度对应的最大不透明度、进度 0 时不绘制、进度变化与 `IgnorePointer`。
- 更新 `test/route_transition_cache_test.dart`：推入时旧页遮罩从 0 渐增、落定后保持最深，新页无遮罩；pop 时旧页遮罩渐退；`StaticPageTransitionBuilder` 根路由推入也带遮罩；`fade: true` 路由不出现遮罩。
- 更新 `test/adaptive_transition_test.dart`：compact 推入详情时 master 遮罩随背景位移同步渐深、返回渐退；inline 嵌套推入时下层详情遮罩渐深、顶层无遮罩；同级 fade 替换无遮罩。
- 现有 `test/route_transition_cache_test.dart` 对 `SlideTransition` 数量和动画实例缓存的断言保持成立；新增遮罩节点需注意不改变 `SlideTransition` 查找结果。

## 3. 宽屏主侧栏收起

### 3.1 状态与宽度模型

- `ShellMode` 仍只由窗口宽度与迟滞决定：`resolveShellMode`（`lib/foundation/app_layout.dart:52-66`）不改；`ShellScope.mode` 继续报告 `expanded`，不新增枚举值。页面通过 `ContentLayout` 读取实际约束，不需要感知折叠状态。
- 新增纯函数（`lib/foundation/app_layout.dart`，便于单测）：

  ```dart
  double shellSidebarWidth(ShellMode mode, {required bool collapsed}) =>
      switch (mode) {
        ShellMode.compact => 0,
        ShellMode.rail => AppLayout.railFoldedWidth,
        ShellMode.expanded =>
          collapsed ? AppLayout.railFoldedWidth : AppLayout.railExpandedWidth,
      };

  bool shellSidebarShowsTitles(ShellMode mode, {required bool collapsed}) =>
      mode == ShellMode.expanded && !collapsed;
  ```

- 折叠只在 `ShellMode.expanded` 有意义；`rail`（600–1299）固定 72、`compact` 无侧栏，二者忽略该偏好且不显示折叠按钮（否则窄屏没有替代导航入口）。
- 宽度矩阵：1300 时 224 → 内容 1076，72 → 内容 1228；1276 迟滞下界时 224 → 1052，72 → 1204。四个值都 ≥ 720，始终 `ContentSize.wide`，不会因收起翻转内容类或重建页面子树。
- 不新增宽度补间：收起/展开是用户点按，但改变的是 shell 宽度与内容重排；按响应式方案 §7.2–7.3 即时落位。仅切换按钮图标/标签，选中项颜色仍用现有 `AppMotion.micro`。

### 3.2 持久化与入口

- 新设置键 `mainSidebarCollapsed`（`Appdata.mainSidebarCollapsedSettingKey = 'mainSidebarCollapsed'`，`lib/foundation/appdata.dart` 顶部常量），默认 `false` 写入 `Settings._defaults`，缺失时自动回落，无需数据版本迁移。作为全局外观偏好参与 WebDAV/备份同步；不希望同步的用户可用现有 `disableSyncFields`。
- `NaviPaneState` 通过 `appdata.settings.listen<bool>(...)` 订阅，`ValueListenableBuilder` 重建侧栏宽度/标签；切换时写键并调用 `appdata.saveData()`，不调用 `App.forceRebuildTree`，也不重建页面。
- **侧栏顶部按钮**（位于 `buildLeft` 的安全区 padding 之后、导航项之前），仅 `mode == ShellMode.expanded` 显示：
  - 展开状态：48px 高的整行按钮，折叠图标 + `Collapse sidebar` 文案 + Tooltip；收起状态：48×48 图标按钮，展开图标 + `Expand sidebar` Tooltip；两种状态共用 `ValueKey('shell-sidebar-toggle')`，焦点在切换后仍停留在按钮上。
  - 图标用 `Icons.keyboard_double_arrow_left` / `Icons.keyboard_double_arrow_right`；语义为按钮，rails 的图标项保持现有 `Tooltip` + `selected` 语义。
  - 短视口/2 倍字体下切换按钮随侧栏一起滚动，`minHeight` 计算补上这一行（`navigation_bar.dart:512-517`）。
  - `NaviPane` 不直接调用 `.tl`（纯组件测试未初始化翻译），新增可选 `collapseSidebarLabel` / `expandSidebarLabel` 参数，默认英文；`MainPage` 传入 `.tl` 后的文案，沿用 `paneItems` 的本地化方式。
- **设置页入口**：`Appearance` 下新增 `Sidebar` 分区与 `Collapse main sidebar` 开关（副标题 `Use the icon rail on wide screens`），绑定同一个键。Windows 默认窗口 1280×720 处于 rail 模式，看不到侧栏按钮，设置项保证该偏好可发现、可通过“恢复默认设置”重置。
- 翻译（英文原文为 key，`zh_CN` 必须完整，`zh_TW` 同步补齐）：

  | 英文 key | zh_CN | zh_TW |
  | --- | --- | --- |
  | `Collapse sidebar` | `收起侧栏` | `收合側邊欄` |
  | `Expand sidebar` | `展开侧栏` | `展開側邊欄` |
  | `Sidebar` | `侧栏` | `側邊欄` |
  | `Collapse main sidebar` | `收起主侧栏` | `收合主側邊欄` |
  | `Use the icon rail on wide screens` | `宽屏下使用图标栏` | `寬螢幕下使用圖示列` |

### 3.3 Shell 实现要点

- `_buildShellContent` 保持按 `(mode, sideInsets)` 缓存；侧栏槽位与主视图槽位仍固定在 `Stack` 的 0/1 位置。`buildMainView()` 放进 `ValueListenableBuilder<bool>` 的 `child`，切换时只重建 `Stack`、两个 `Positioned` 与侧栏 chrome，内层 `Navigator`、`_NaviMainView`、`_NaviPageHost` 与所有页面 State 保持同一 Element。
- `NaviPane` 的 `buildLeft` 增加 `collapsed` 参数，用 `shellSidebarWidth` / `shellSidebarShowsTitles` 决定宽度与标签显示；`ShellMode` 不变。
- 1400 展开 → 700（rail）→ 1400 展开：未收起时 224 → 72 → 224（沿用现状）；已收起时 72 → 72 → 72，跨 1276 宽度连续，只切换标签/按钮。1290 从 rail 拖入仍是 rail（无按钮），从 expanded 拖入仍是 expanded（保留按钮），判定只看解析后的 `ShellMode`，不读原始宽度。

### 3.4 测试

- `test/app_layout_test.dart`：`shellSidebarWidth` / `shellSidebarShowsTitles` 各模式组合；展开收起后内容类仍为 `wide`；`resolveShellMode` 不受折叠影响。
- `test/responsive_shell_test.dart`：1400 默认 224；点击 `shell-sidebar-toggle` 后 72、标签隐藏、Tooltip 变为展开、页面计数状态保留、再次点击恢复 224；默认值为 `true` 冷启动直接 72；1400 收起 → 1270 rail 无按钮 → 1300 expanded 仍收起 72；`rail`/`compact` 不显示按钮；测试前后快照并恢复 `appdata.settings`。
- `test/navigation_bar_layout_test.dart`：展开态按钮 48 高命中区、Tooltip/语义标签随状态变化、键盘 Tab + Enter/Space 切换后焦点保持；rail 宽度下不影响动作顺序和短视口滚动。
- `test/shell_perf_test.dart`：展开态切换侧栏后页面 State/count 不变，`Navigator` 不重建；现有同断点子树缓存断言保持。
- `test/settings_registry_test.dart`：新键在 defaults、`resettableSettingKeys`、搜索 `sidebar` 中命中；`zh_CN` 翻译完整性自动覆盖新增 key。
- 更新 `doc/ui-responsive-plan.md` §3.1 / §3.2 / §4.1，记录 expanded 下的收起态、宽度表与瞬时切换。

## 4. 实施顺序与验证

按依赖与冲突面拆成三次提交（方案确认后执行）：

| 顺序 | 内容 | 主要文件 |
| --- | --- | --- |
| 1 | 覆盖层暗化 | 新建 `lib/foundation/covered_scrim.dart`；改 `lib/foundation/app_page_route.dart`、`lib/components/adaptive_split_view.dart`、`lib/components/components.dart`；测试 |
| 2 | 发现页子 tab 滑动 | `lib/components/appbar.dart`、`lib/pages/explore_page.dart`；测试 |
| 3 | 宽屏主侧栏收起 | `lib/foundation/app_layout.dart`、`lib/foundation/appdata.dart`、`lib/components/navigation_bar.dart`、`lib/pages/main_page.dart`、`lib/pages/settings/settings_registry.dart`、`lib/pages/settings/appearance.dart`、`assets/translation.json`；测试与文档 |

验证命令（仓库约定）：

```text
fvm flutter analyze
fvm flutter test test/covered_scrim_test.dart test/route_transition_cache_test.dart test/adaptive_transition_test.dart test/slide_tab_view_test.dart test/fade_tab_view_test.dart test/explore_scroll_test.dart test/explore_initialization_test.dart test/app_layout_test.dart test/responsive_shell_test.dart test/navigation_bar_layout_test.dart test/shell_perf_test.dart test/settings_registry_test.dart
fvm flutter test --exclude-tags environment
git diff --check
pwsh tool/test_performance_windows.ps1
```

性能基线按 `doc/ui-performance-plan.md` 在改动前后各采一次；重点看路由转场与 shell 切换是否增加 `build`/`raster` 抖动。

## 5. 待确认

以下均已选推荐默认值，确认时如有不同意见再改：

1. **主侧栏收起目标：** 推荐 224 → 72 图标栏（保留导航可达性，沿用现有 rail 视觉）；不推荐收到 0（expanded 没有顶栏，隐藏后需要新的常驻入口和抽屉，且与“每屏一个头部”约束冲突）。
2. **主侧栏切换动效：** 推荐瞬时落位、不做宽度补间（符合响应式方案）；如希望轻微反馈，只允许侧栏自身的 ≤120ms 透明度淡入，内容不做宽度补间。
3. **子 tab 滑动形态：** 推荐新旧页并行整屏滑动（PageView 手感，200ms），旧页不做 0.4 视差；若希望与下钻转场一致，可改为新页整屏滑入 + 旧页 0.4 视差，并同步给旧页加暗化。
4. **分类页子 tab：** 需求只点名发现页，推荐分类页继续淡入淡出；若要一致，改一行换成 `SlideTabBarView`。
5. **暗化范围：** 推荐只对滑入滑出的“被覆盖层”生效（路由下钻、shell 内页、自适应详情），`AdaptiveDetailStack` 同级 fade 替换、工具栏与 FAB 不暗化；若希望 fade 替换也压暗旧层，可复用同一 `CoveredScrim` 加在替换项上。
