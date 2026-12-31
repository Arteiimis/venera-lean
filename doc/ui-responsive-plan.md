# 三档宽度与二级侧栏的统一布局 / 动效方案

状态：已按本方案实施（`ui/motion-consistency` 工作区，尚未提交）。基线为 `567ee15`。

本方案解决四件事：窗口三档宽度（窄屏 / 宽屏 / 大屏）与二级侧栏互相打架、宽度变化时动画混乱、设置与收藏在跨阈值时丢失页面状态、以及散落在各页面的宽度判断。核心不是换皮，而是把“怎么量宽度、谁来决定布局、什么时候该动”定死。

## 0. 结论

1. **两把尺子。** 外层 shell 只看窗口宽度（600 / 1300）；页面和二级侧栏只看自己拿到的内容宽度（600 / 720）。布局判断在自己的容器里做，不再用 `context.width` 去猜。
2. **宽度变化直接落位，不做补间。** 窗口拖拽、分屏、旋转属于直接操作：跨过阈值时结构立即切换；只有用户点按、返回、打开详情才播放动画。宽度类切换不再改写页面状态。
3. **二级侧栏统一成一套 master–detail。** 自己宽度 ≥ 720 时并排（“跨页”），否则列表 → 详情（“单页”）。跨阈值时详情组件和它的状态原样保留，只换摆放方式。
4. **任何一帧只有一个 52px 头部。** 把现在 48 / 52 / 56 三种栏高和 shell 顶栏 + 页面顶栏叠在一起的情况收成一个组件、一条归属规则。
5. **动效 token 只服务用户动作。** `micro / standard / page` 三档保留，去掉硬编码的 160ms；resize 不启动任何 `AnimationController`。

## 1. 设计方向：单页 / 跨页

漫画阅读器里，屏幕是画格，导航是装订线。装订线变宽变窄，不应该让读者找不到刚才看的那一格。

- **内容是第一页，导航是装订线。** 侧栏、分隔线、头部都退到后面；唯一的强调色落在主题色和当前选中项上，封面本身提供颜色。
- **跨页不是另一种页面，是同一页的另一种摆法。** 宽屏把目录和内容并排，窄屏翻到内容页；切换宽度等于把书摊开或合上，读者停留的页不变。
- **移动只回答动作。** 点按、返回、翻页有方向、有因果；拖窗口是连续手势，界面跟着手走，不追加 300ms 的追赶动画。

视觉上不引入新字体、新配色或装饰性卡片。所有颜色角色来自现有 `SeedColorScheme` 动态主题；本方案只统一结构、层级和状态语法。

## 2. 现状：乱在哪里

### 2.1 四套宽度来源，互不相认

| 位置 | 量的对象 | 阈值 | 结果 |
| --- | --- | --- | --- |
| `NaviPane`（shell） | 窗口 `MediaQuery` | 600 / 1300 | 窄屏顶栏 + 底栏 / 72px 折叠侧栏 / 224px 带标签侧栏 |
| `FavoritesPage` | 自身 `LayoutBuilder` 内容宽 | 720 | 256px 二级侧栏并排，否则推入详情 |
| `SettingsPage` | 自身窗口宽（根路由，覆盖 shell） | 720 | 280px 分类栏并排，否则列表 → 推入详情 |
| 页面与设置控件 | 多数用 `context.width`，少数用 `LayoutBuilder` | 600 / 450 / 360 / 500 / 400 | 顶栏样式、手机动作集、网格、内边距各切各的 |

`context.width` 只是 `MediaQuery.size.width`（`lib/foundation/context.dart:29`）。shell 把主视图右移 72 / 224 像素后，并没有把变窄后的宽度告诉子树；于是窗口 601px、实际内容 529px 时，首页和收藏页仍按“宽屏”分支渲染（`lib/pages/home_page.dart:147`，`lib/pages/favorites/local_favorites_page.dart:336` 等）。

`SettingsPage` 由 `MainPage.to` 推到根 Navigator（`lib/pages/main_page.dart:29-35`，`lib/utils/app_links.dart:73-77`），打开时覆盖整个窗口，所以它量窗口宽度本身没错；错在它和收藏页使用两套状态模型，并且 280px 的左栏在 721px 窗口只给右侧留 441px。收藏页在 792px 窗口才因为内容达到 720 而并排，两个入口在同尺寸下呈现不同结构。

### 2.2 Shell：把动画值当成了布局状态

`NaviPane` 只有一个 0..3 的 `AnimationController`（`lib/components/navigation_bar.dart:131-181`）：

- 目标只有 0 / 2 / 3，值的 0..1 区间是视觉死区；冷启动在宽屏上从 0 开始，应用会自己播放一段 300ms 开场动画。
- 顶栏、底栏在 `value < 2` 时存在，跨过 2 的那一帧整块插入或移除，内容高度瞬间变化 106px 加安全区（`navigation_bar.dart:738-767`）。
- 侧栏文字用 `value == 3` 精确判断（`navigation_bar.dart:374,386`）：展开动画跑到最后一帧文字才出现，收起时第一帧就消失。
- 动画每一帧都重建 `buildMainView()`，其中重新创建 `HeroController` 和 `Navigator`（`navigation_bar.dart:232-266`），触发路由失效与整棵页面子树重排；所有 `LayoutBuilder`、`SliverGrid` 每帧重新计算列数。
- `onRebuild` 在 `build` 里启动动画（`navigation_bar.dart:164-185`）；连续拖拽跨阈值时每次 `stop()` 再重新 `animateTo` 满 300ms，没有迟滞，也没有方向感。
- 窄屏时被移到 `left: -72` 的侧栏仍参与焦点与语义树，没有 `IgnorePointer` / `ExcludeSemantics`。

### 2.3 二级侧栏：跨阈值等于重建

**收藏。** `FavoritesPage` 用内容宽 `> 720` 决定并排（`lib/pages/favorites/favorites_page.dart:180-185`），并排时由 `_panel` 驱动 200ms 侧栏滑入/滑出，窄屏时用 `(width - 360) / 256` 限制位移。真正的问题是跨阈值时：

- `_FavoritesStackView` 的 key 在 `favorites-stack-wide` / `favorites-stack-compact` 之间切换（`favorites_page.dart:249-256`），整个栈连同页码、搜索词、多选、网络列表、滚动位置一起销毁重建。
- `FavoritesController.setWide` 会直接改写位置栈（移除或插入 `FavoritesRoot`，恢复或写入 `favoritesWideSelection`，`lib/pages/favorites/favorites_controller.dart:157-185`）。
- shell 跨 600 / 1300 的 300ms 动画会改变内容宽度：窗口 750 时首帧内容 750 判为并排，动画收窄到 678 又判为单页，一次缩放翻转两次并重建两次；从 1400 缩到 800 时反向再演一遍。
- 详情页始终自带 `SliverAppbar`，窄屏时 shell 顶栏也在，出现两条堆叠的头部。

**设置。** `enableTwoViews` 读窗口宽度（`lib/pages/settings/settings_page.dart:66`），窄屏点分类推到根 Navigator 的 `_SettingsDetailPage`，且不写回 `currentPage`（`settings_page.dart:223-232`）。于是窄屏打开详情后拉宽，详情仍盖在上面，返回后右侧是空白的两栏；并排时缩窄，右侧 Navigator 和详情状态直接销毁；再次拉宽只会回到旧的 `currentPage`。右侧的自定义滑动 `AnimatedSwitcher` 依赖 `child` 类型变化，第二次选择分类起不再播放。

### 2.4 页面与头部

- 大量页面在 shell 内容区里读窗口宽度：`home_page.dart:147`、`comic_page.dart:393,1121`、`thumbnails.dart:128`、`favorites_overview.dart:79`、`local_favorites_page.dart:336,548,663`、`network_favorites_page.dart:121,160,274,296,645`、`network_favorites_search.dart:214`、`image_favorites_page.dart:302`、`tag_suggestions.dart:492`。
- 头部高度三种：shell 顶栏 48（`navigation_bar.dart:106`）、`Appbar` 56（`lib/components/appbar.dart:27`）、`SliverAppbar` 52（`appbar.dart:159`）。收藏子页在窄屏叠两条头部。
- 收藏页顶栏的 shadow / blur 用窗口 `< 600` 判断；其他页面一律 blur，没有共享规则。
- 设置里 `SelectSetting` 用控件宽 450 单双行切换（`lib/pages/settings/setting_components.dart:133`），本身合理，但数字散落。
- 浮层（`pop_up_widget.dart` 500、`message.dart` 400、`flyout` / `menu`、`side_bar.dart` 的 500）按窗口判断是对的，但常量和页面阈值混在一起，看不出谁该跟内容走。

### 2.5 动效与测试

- `AppMotion` 已有 150 / 200 / 300ms 三档（`lib/foundation/motion.dart`），但 shell 切页写死 160ms 且无曲线（`navigation_bar.dart:758-761`），收藏面板用另一套 200ms 动画。
- 减少动效有两个来源：`AppMotion.reduceMotion` 读平台全局（`motion.dart:13-17`），组件里用 `MediaQuery.disableAnimationsOf`（`motion.dart:29-31`）。测试在祖先覆盖 `MediaQuery` 时，路由、菜单、侧栏的时长不受影响。
- 现有测试把旧几何钉死了：收藏面板在 16 / 100ms 的位移、700px 窗口夹取后的裁切宽度、500px 起始偏移（`test/favorites_navigation_test.dart` 的 “collapsing…” 两组）。这些断言需要在方案落地时主动改写，而不是当回归保护。
- 没有覆盖 600 / 720 / 1300 边界、没有启动首帧、没有“拖拽跨阈值时状态保持”的测试。

## 3. 目标模型

### 3.1 两把尺子

**窗口类（给 shell 用）**，由 shell 自身的 `LayoutBuilder` 约束得出：

| 类 | 宽度 | 形态 |
| --- | --- | --- |
| `ShellMode.compact`（窄屏） | `< 600` | 无侧栏，顶部 52px 栏 + 底部 58px 导航 |
| `ShellMode.rail`（宽屏） | `600 ≤ W < 1300` | 72px 图标侧栏，无 shell 顶/底栏 |
| `ShellMode.expanded`（大屏） | `≥ 1300` | 224px 带标签侧栏，可收起为 72px 图标栏；无 shell 顶/底栏 |

**内容类（给页面与二级侧栏用）**，由所在盒子实际拿到约束得出：

| 类 | 宽度 | 含义 |
| --- | --- | --- |
| `ContentSize.compact` | `< 600` | 手机式单列布局 |
| `ContentSize.regular` | `600 ≤ w < 720` | 桌面布局，但放不下二级栏 |
| `ContentSize.wide` | `≥ 720` | 可并排 256px 二级栏 + ≥ 464px 内容 |

阈值依据：600 沿用现有手机切换点；720 = 256 二级栏 + 464 最小阅读宽度；1300 沿用现有大屏切换点。数值先保持不变，避免一次改动同时重划产品分档；全部收进 `AppLayout` token 后，日后只改一处。

**迟滞。** 只给离散的形态切换加 24px 迟滞，避免窗口在边界抖动时来回翻：

- shell：`≥ 600` 进 rail，`< 576` 回 compact；`≥ 1300` 进 expanded，`< 1276` 回 rail。
- 二级栏：`≥ 720` 并排，`< 696` 退回单页（从并排收起时）。
- 内容 compact / regular 直接按当前宽度判定，不加迟滞：shell 在 600 / 1300 切换不会让内容宽度落在 600 附近（见下表）。

**谁量什么。**

- Shell：量自己的约束（不是全局 `MediaQuery`），并把安全区、桌面标题栏、移动端横屏侧边 insets 扣掉。
- 页面：用 `ContentLayout` 包一层，`context.contentSize` 读所在盒子的宽度；不再用 `context.width` 做布局判断。
- 浮层、对话框、菜单、`SideBarRoute`、阅读器：本来就是整窗层，继续用窗口宽度，但常量改从 `AppLayout` 取，并在代码里标注为 overlay 例外。

### 3.2 目标宽度矩阵

桌面、无额外 insets 时（Windows 最小窗口 500×600，所以桌面窄屏实际是 500–599）：

| 窗口宽 W | Shell | 内容区宽 | 内容类 | 二级面板 | 头部归属 |
| --- | --- | --- | --- | --- | --- |
| 500–599 | compact | W | compact | 单页：列表 → 详情 | shell 给 tab 根提供 |
| 600–671 | rail 72 | W − 72 = 528–599 | compact | 单页 | 页面 / 详情提供 |
| 672–791 | rail 72 | W − 72 = 600–719 | regular | 单页 | 页面 / 详情提供 |
| 792–1299 | rail 72 | W − 72 = 720–1227 | wide | 跨页：256 + ≥464 | 页面 / 详情提供 |
| ≥ 1300 | expanded 224 | W − 224 ≥ 1076 | wide | 跨页 | 页面 / 详情提供 |

关键性质：**shell 的两个阈值不会改变内容类**。跨 600 时内容从 599 变 528（都是 compact），跨 1300 时从 1227 变 1076（都是 wide），所以不会出现“侧栏一出现，页面内部布局跟着翻一次”的连锁反应。二级栏只在自己达到 720 时并排，与 shell 的解耦。

移动端横屏、手势区 insets 会继续扣减内容区宽度；因为页面量的是实际约束，不需要额外分支。

### 3.3 三个宽度的样子

```text
窄屏 (compact)                       宽屏 (rail)                         大屏 (expanded)
┌──────────────────────────┐         ┌────┬─────────────────────┐        ┌──────────┬────────────────┐
│ 收藏              [⋯]    │ 52      │ ▣  │ 收藏          [⋯]   │ 52     │ ▣ 首页    │ 收藏      [⋯] │ 52
├──────────────────────────┤         │ ▢  │                     │        │ ▢ 收藏    │                │
│                          │         │ ▢  │   content           │        │ ▢ 探索    │   content      │
│  content                 │         │ ▢  │   (W − 72)          │        │ ▢ 分类    │   (W − 224)    │
│                          │         │    │                     │        │          │                │
├──────────────────────────┤         │ ⚙  │                     │        │ ⚙ 设置    │                │
│  ⌂    ♡    ◎    ▦        │ 58      │    │                     │        │          │                │
└──────────────────────────┘         └────┴─────────────────────┘        └──────────┴────────────────┘
                                      72                                   224
```

```text
跨页（内容宽 ≥ 720）                              单页（内容宽 < 720）
┌────┬──────────────┬───────────────────┐        ┌──────────────────────────┐
│rail│ 收藏    [+ ⋯] │ Album       [⋯]   │        │ ← Favorite        [⋯]    │ 52 详情自己的头部
│    │ 本地          │ ┌───┐ ┌───┐ ┌───┐ │        ├──────────────────────────┤
│    │  All    120  │ │   │ │   │ │   │ │        │ Album                    │
│    │  Album   12  │ └───┘ └───┘ └───┘ │        │ ┌───┐ ┌───┐ ┌───┐         │
│    │ 网络          │                   │        │ └───┘ └───┘ └───┘         │
└────┴──────────────┴───────────────────┘        └──────────────────────────┘
       256            内容                          detail 占满，master 保持存活
```

## 4. Shell 规范

### 4.1 用离散模式取代 0..3 控制器

- `ShellMode` 由宽度 + 迟滞算出，只可能是 compact / rail / expanded 三个值；不存在中间值。
- 删除宽度变化时启动的 `AnimationController`、`onRebuild` 里的 `animateTo`、以及基于 `value` 的几何公式。窗口变化时直接按新模式布局。
- `NaviPane` 不再在 `build` 里做副作用。内层 `Navigator` 和 `HeroController` 各创建一次并缓存，不随每帧动画或宽度变化重建；主视图不再包在逐帧 `AnimatedBuilder` 里。
- 窄屏不构建侧栏，或至少 `Offstage` + `IgnorePointer` + `ExcludeSemantics` 三件套，避免看不见的按钮还能被 Tab 聚焦、被读屏读出。
- 折叠侧栏里所有动作项补 `Tooltip`（现在只有顶栏动作项有）。

### 4.2 头部契约

所有头部使用同一个 `AppHeader`（`Appbar` / `SliverAppbar` 收编为它的盒式与 sliver 包装）：

| 属性 | 值 |
| --- | --- |
| 高度 | 52（含顶部安全区 / 36px 桌面标题栏外由 padding 承担） |
| 标题 | 20px / w600 / 单行省略；与 `Appbar` 现有字号一致，shell 顶栏从 18 bold 对齐到 20 w600 |
| leading | 48 宽，默认返回按钮只在确实有路可退时出现 |
| actions | 右侧 48 命中区，保持现有全局动作顺序：后台任务 → 当前页动作 → 设置 |
| 样式 | 内容 compact：`shadow`；regular / wide：`blur`。由 `AppHeader` 按 `ContentSize` 决定，页面不再自己写 `context.width < 600` |

桌面 36px 标题栏左上角不再绘制 “Venera Lean” 文字，整段留作 `DragToMoveArea`。

归属规则，始终只有一个头部：

1. **窄屏 tab 根页**：shell 顶栏显示当前 tab 标题 + 全局动作；页面不画自己的头部（首页、探索、分类照旧，由 shell 提供标题区）。
2. **rail / expanded 的 tab 根页**：shell 不出顶栏；有自己头部的页面（如收藏概览）显示自己的头部；没有的页面直接以内容开场（首页）。
3. **任何二级详情**（收藏文件夹、搜索、多选、设置详情）：详情自己提供头部和返回按钮；`ShellChrome` 作用域让 shell 顶栏隐藏。判断依据是导航深度，不是动画值。
4. **窗口跨 600 / 1300 时**，如果当前已经在详情里，详情继续持有头部，不会换主；只有 tab 根页会在 shell 头部与页面头部之间交接，而两者同高同字体，视觉上只是同一条栏替换了标题和右侧动作。

### 4.3 其他 shell 细节

- 顶栏 / 底栏是否显示只看 `mode == ShellMode.compact`；内容区的 `removeTop` padding 也只看 mode，不再在动画中翻转。
- 页面切换：给当前页 `ValueKey(pageIndex)`，使用 `AppMotion.standard`（200ms）的 fade-through；不再用写死的 160ms 无曲线淡入淡出。页面切换与宽度变化互不触发。
- 移动端横屏的 `sideInsets` 继续作用于主视图，但内容宽度测量包含它。
- iOS 侧滑返回的 `popGesture` 使用同一个 `ShellMode != compact` 判断（消除 `>= 600` 与 `> 600` 的不一致）。
- 保留现有动作顺序与 `PaneActionEntry` 接口，`test/navigation_bar_layout_test.dart` 里的顺序、点击区、短视口滚动三条不变量继续成立。

## 5. 二级侧栏：同一套 master–detail

### 5.1 组件契约

新建一个共享自适应面板（建议 `lib/components/adaptive_split_view.dart`，名称可随实现调整），收藏与设置都通过它渲染：

- 输入：master 构建器、详情栈、选中项、返回处理、是否允许并排（默认按自身宽度 720 / 迟滞 696）。
- 模式：`inline`（自身宽 ≥ 720）并排，`pushed`（否则）单页。判断只基于组件自己的 `LayoutBuilder` 约束，不读窗口、不读 shell 模式和动画值。
- 布局要求：**详情子树在两种模式下保持同一个 Element / State**。推荐把 master 与详情层都挂在同一个 `Stack` 下，通过 `Positioned` 在并排（左 256 / 右剩余）与单页（全宽）之间切换位置，而不是换父节点或换 key。跨阈值时只改约束与位置，不重建页面。
- 动画只来自用户动作：
  - 单页下从 master 进入详情：横向 shared-axis 300ms（`AppMotion.page`），返回反向。
  - 并排下在 master 切换同级项（同级替换）：200ms 淡入淡出（`AppMotion.standard`），不位移。
  - 详情内部继续下钻 / 返回：横向 shared-axis 300ms，与现有多层栈一致。
  - 宽度跨阈值：零动画，直接换摆放。
- 单页时详情占满，返回按钮出现；并排时只有存在嵌套层才有返回，回到最外层不显示返回。
- 单页时隐藏的 master 仍保留状态（滚动、输入），但退出命中测试、语义树与焦点；类似并排时隐藏详情的反向情况。
- 用 `PopScope` 统一返回：单页有详情时先退详情；并排时退嵌套层；最外层交还给路由 / 系统。

### 5.2 状态模型

把“展示方式”和“导航位置”拆开：

```text
PaneController
  selected      当前 master 选中项（用于高亮与记忆）
  detailStack   详情层栈；空 = 停在 master 根
  presentation  由宽度推导，不存储、不回调进 controller
```

- 宽度变化不改 `detailStack`，不写选中项到临时位置，不触发列表重建。
- 只有用户点选 / 返回 / 删除当前项才改栈。
- 并排模式的“上次选中”继续持久化；收藏已有 `favoritesWideSelection`，键名与格式保持不变，不需要数据迁移。
- 单页 → 并排且原来停在详情：详情直接靠右，左侧显示 master 并高亮对应项；如果详情是搜索或子目录，高亮其所属文件夹 / 来源。
- 并排 → 单页：宽屏侧栏选中或默认展示的详情不写入窄屏导航栈，窄屏显示概览；窄屏内已打开的详情跨宽度变化保留，回来时仍停在原详情并显示返回。
- 并排且 `selected` 为空：默认选第一个可用项（收藏用原来的恢复逻辑；设置选第一个分类），不再留空白右栏。

### 5.3 收藏

- 删除 `_panel` 控制器与 `(width - 360) / 256` 的夹取逻辑；删除 `_FavoritesStackView` 按 `wide` 切 key 和 `instantReplace: wide`。
- `FavoritesController` 去掉 `setWide` 对位置栈的改写；保留 `favoritesWideSelection` 的读写时机（仅在用户并排选择时保存）。
- 现有详情栈机器（push / back / 过渡、多层视差）保留，作为共享面板的详情层实现；用户点按的 300ms 动画和“重复 push/back 不重复”语义不变。
- 单页 master 仍用现有概览页（`_FavoritesOverview`：本地面板 + 网络面板 + 新建 / 搜索 / 排序 / 列数），并排 master 用现有侧栏列表；两边的快捷菜单 key 保留，现有菜单测试不受影响。是否把两种 master 统一成一张列表留到后续评估，不影响详情状态保持。
- 具体收益：窄屏里在文件夹输入搜索词、进入多选、滚动到一半，把窗口从 500 拉到 1100 再拖回 500（窄屏内打开的详情跨宽度保留），文件夹、搜索词、多选、滚动位置、网络列表都不丢；仅在宽屏打开过的详情/搜索在缩窄后回到概览，不进入窄屏栈。

### 5.4 设置

- 设置仍是覆盖整个窗口的根路由（不塞回 shell）；它的“自身宽度”就是窗口宽度，所以直接使用同一个自适应面板，阈值同为 720。
- 左栏从 280 改为 256，行高 48，选中样式与收藏侧栏共用。
- 详情从“窄屏推 `_SettingsDetailPage` 根路由”改为面板内的详情层：窄屏点分类只是把详情放入 `detailStack`，宽屏只是换右侧内容。返回由 `PopScope` 处理，不再靠 `currentPage` 与推入路由两套机制并存。
- 并排时无选中默认第一个分类；跨阈值时当前分类和详情不丢；窄屏返回后回到分类列表，不出现空白右栏。
- 分类切换属于同级替换，使用 200ms 淡入淡出（`AppMotion.standard`）；详情内下钻沿用 300ms 横向 shared-axis。
- `SelectSetting` 的 450 单/双行断点保留为控件级 token；详情内容区铺满右侧面板，不再限制 840 表单量度。

## 6. 页面适配规范

1. **所有壳内页面改用 `ContentLayout`。** 需要宽度分支的页面包一层，读 `context.contentSize`；网格继续由 `SliverGridDelegate` 按约束自己算列数。
2. **顶栏样式集中在 `AppHeader`**，删除收藏各页 8 处 `context.width < changePoint ? shadow : blur`。
3. **宽度常量全部走 `AppLayout`**，页面里不再出现裸的 600 / 720 / 1300。组件私有的量度断点（如 `SelectSetting` 的 450）也命名后放进 token。
4. **浮层明确豁免**：`PopUpWidget`、对话框、菜单、`Flyout`、`SideBarRoute`、阅读器按窗口尺寸；只在文件内注释一次，并在代码审查清单里标为允许读 `MediaQuery.size` 的位置。
5. **大屏内容量度**：设置详情铺满右侧详情面板；纯网格与阅读区不限宽；页面横向留白 compact 16、regular / wide 24。
6. **头部高度**：`Appbar`、`SliverAppbar`、shell 顶栏统一 52。

需要改到的具体位置（按审计清单）：

| 位置 | 现状 | 目标 |
| --- | --- | --- |
| `lib/pages/home_page.dart:147` 及 1211 / 1245 字面量 600 | 窗口宽决定 8px 留白和固定图表宽 | `ContentSize` + 留白 token |
| `lib/pages/comic_details_page/comic_page.dart:393,1121` | 窗口宽决定手机动作集 / 布局 | 内容类 |
| `lib/pages/comic_details_page/thumbnails.dart:128` | 窗口宽决定缩略图内边距 | 内容类 |
| `favorites_overview.dart:79`、`local_favorites_page.dart:336,548,663`、`network_favorites_page.dart:121,160,274,296,645`、`network_favorites_search.dart:214` | 窗口宽决定顶栏样式 | `AppHeader` 自动按内容类选择 |
| `lib/pages/image_favorites_page/image_favorites_page.dart:302` | 窗口宽决定留白 | 内容类 |
| `lib/components/tag_suggestions.dart:492` | 窗口宽决定副标题排法 | 内容类（若作为浮层则保留窗口并登记豁免） |
| `lib/pages/settings/setting_components.dart:133` | 450 控件宽 | 命名 token，逻辑不变 |
| `lib/components/side_bar.dart:102`、`pop_up_widget.dart:24`、`message.dart:444` 等 | 500 / 400 | 浮层 token，继续量窗口 |
| `lib/pages/favorites/favorites_page.dart:41-45` | 256 / 720 / 360 | 并入 `AppLayout`；360 夹取逻辑删除 |

补充两条页面规则：

- **收藏概览的用户列数**（1–4 列）在窄内容区可能把格子挤到不可读；按最小格子宽度限制有效列数，而不改变用户保存的偏好。
- **头部动作**在 compact 下把次要动作收进菜单，主操作不超过两个；regular / wide 可以展开为图标。收藏文件夹的搜索、多选、排序、重命名等菜单入口保持现有 key。

## 7. 动效规范

### 7.1 Token 与分工

沿用现有三档（`lib/foundation/motion.dart`）：

| Token | 时长 | 曲线（进入 / 退出） | 用途 |
| --- | --- | --- | --- |
| `micro` | 150ms | easeOutCubic | 选中底色、悬停、焦点、开关状态 |
| `standard` | 200ms | easeOutCubic / easeInCubic | 同级切换 fade-through、菜单、对话框、抽屉 |
| `page` | 300ms | fastOutSlowIn / easeInCubic | 层级进入 / 返回 shared-axis，带 0.4 视差 |

### 7.2 什么动，什么不动

| 场景 | 触发 | 动效 |
| --- | --- | --- |
| 窗口拖拽、分屏、旋转导致 shell / 内容类 / 二级栏形态变化 | 尺寸变化 | **无补间**；结构当帧落位；最多允许标签或分隔线的 ≤120ms 透明度淡入，不动位置和尺寸 |
| 顶栏 / 底栏显隐、头部归属、内容 padding | 尺寸变化 | 无动画，单帧完成 |
| 主导航 tab 切换 | 用户点按 | 200ms fade-through（`standard`） |
| 发现页、分类页子 tab 切换 | 用户点按 | 200ms 按相对位置定向滑动（`standard`），跨多个 tab 只滑一屏 |
| 宽屏从主界面顶栏 / 侧栏进入设置、搜索、首页定制等页面 | 用户点按 | 200ms fade-through（`standard`），不位移 |
| compact 进入 / 返回二级页（含从 tab 根页推入与根级全屏页） | 用户点按 / 系统返回 | 300ms 横向 shared-axis（`page`）：新页从右滑入，旧页（直接承载页）左移 0.4 视差 |
| 单页进入 / 返回详情（自适应面板） | 用户点按 / 系统返回 | 300ms 横向 shared-axis（`page`），master 作为旧页左移 0.4 视差 |
| 并排切换同级详情 / 设置分类 | 用户点选 | 200ms fade-through（`standard`） |
| 详情内继续下钻 | 用户点按 | 300ms 横向 shared-axis |
| 收藏侧栏选择高亮 | 用户点选 | 150ms 底色 |
| 主题切换、菜单、对话框、现有抽屉 | 用户动作 | 保持 `standard` |

### 7.3 规则

- **动画不参与布局判断。** 可见性、指针命中、语义、头部归属、顶栏显隐都读目标状态（`ShellMode` / `ContentSize` / 栈深），不读动画值。
- **按导航层级与覆盖关系决定转场。** 下钻 / 返回使用 shared-axis（旧页参与 0.4 视差）；同级替换、主 tab 切换与宽屏侧栏进入的整页淡入淡出，发现页、分类页子 tab 按相对位置定向滑动。滑入 / 滑出时被覆盖的旧层叠一层 `CoveredScrim`（浅色 0.28 / 深色 0.42）。覆盖层（`SideBarRoute`、菜单、对话框、`Flyout`、toast、阅读器工具栏）只播自己的动效，不驱动下层页面。
- **同一属性只有一个驱动。** 宽度变化不驱动任何 `AnimationController`；用户动作结束后再改尺寸，不会出现两个补间追同一个位置。
- **可打断。** 用户动作的页面过渡从当前值重定向；连续快速点击不会叠加多层动画。
- **减少动效。** 组件内统一读 `MediaQuery.disableAnimationsOf(context)`；路由在推入时由调用方上下文传入 `AppMotion.page(context)`（`PageRoute`、`SideBarRoute`、`showAppDialog`、菜单样式同理），不再混用平台全局值。`MaterialApp` 的主题动画时长继续在启动时读取平台设置，并补一个无障碍变化监听以重建。所有新动画必须走 `AppMotion.resolve`。
- **性能。** `Navigator` / `HeroController` 保持稳定；`AnimatedBuilder` 必须传 `child`，只重绘 chrome，不重建页面；过渡中的子树加 `RepaintBoundary`。resize 时允许网格按窗口连续重排（这是直接操作的一部分），但不叠加 300ms 补间，也不重建页面组件。

## 8. 视觉与可访问性规范

### 8.1 颜色角色

中性表面、描边与危险色集中定义在 `PaperPalette`（`lib/foundation/app_style.dart`），强调色由当前主题种子生成；页面内不写固定色值：

| 角色 | 取值 |
| --- | --- |
| 主导航与二级行选中 | `SidebarNavItem`：`primaryContainer` / `onPrimaryContainer`，整行圆角胶囊，无左侧指示条；未选中前景 `onSurface` |
| 悬停 | `onSurface` 6% |
| 焦点环 | `primary` 2px，位于行外侧，圆角与行一致 |
| 分隔线 | `outlineVariant`；面板边界 `AppStroke.hairline` 0.6px，列表内分隔 `AppStroke.rule` 1px |
| 侧栏底色 | `surfaceContainerLow`；内容区保持页面自身底色 |
| 计数徽标 | `surfaceContainerHigh` 底 + `textSecondary` 文字 |

不使用新阴影。头部 blur 只保留在 regular / wide，compact 用现有 shadow 样式。

### 8.2 文字与尺寸

- 字体沿用现有 Noto Sans CJK / 系统回退，不换字体。
- 标题 20 / w600；分区标题 18 / w600；导航与列表行 14 / w500（选中 w600）；辅助说明 12 / w500，取 `textSecondary`；不再增加全大写或字距标签。
- 关键尺寸：shell 侧栏 72 / 224（大屏可收起为 72 图标栏）；二级栏 256；头部 52；底部导航 58；导航行 48；页面留白 16 / 24；桌面最小窗口 500×600（已存在）。
- 命中区不小于 48×48；折叠侧栏动作项必须有 `Tooltip`；选中项带 `selected` 语义；窄屏隐藏的侧栏移出语义与焦点；2 倍文字缩放下侧栏可滚动（已有测试）。

## 9. 实施路线

按依赖顺序拆成可独立提交的五步：

| 阶段 | 内容 | 主要文件 | 完成标志 |
| --- | --- | --- | --- |
| 1. 基础 | 新增 `AppLayout` token、`ShellMode` / `ContentSize`、迟滞解析、`ContentLayout`、`AppMotion` 补充；测试边界 | 新建 `lib/foundation/app_layout.dart`、改 `consts.dart`、`motion.dart`、`context.dart` | 纯单元测试通过；页面尚未改，旧行为不变 |
| 2. Shell | 离散模式取代 0..3 控制器；删除启动动画与逐帧重建；统一 52px 头部与 `ShellChrome`；修正侧栏语义和 tooltip | `lib/components/navigation_bar.dart`、`appbar.dart`、`lib/pages/main_page.dart`、`lib/foundation/motion.dart` | 启动无动画；跨 600 / 1300 无中间帧翻转；头部始终只有一个 |
| 3. 共享面板 + 设置 | 新建自适应 master–detail；设置迁入，280 → 256，详情不再推根路由，默认选中与铺满详情面板 | 新建 `lib/components/adaptive_split_view.dart`；改 `settings/settings_page.dart`、`setting_components.dart` | 设置跨 720 保留详情；不再出现空白右栏 |
| 4. 收藏迁移 | 删除面板动画和按宽切 key；`FavoritesController` 去掉 `setWide` 对栈的改写；详情状态跨阈值保留 | `favorites_page.dart`、`favorites_controller.dart`、`side_bar.dart`、`favorites_overview.dart`、`local_favorites_page.dart`、`network_favorites_page.dart` | 文件夹搜索 / 多选 / 滚动跨阈值不丢；旧几何测试改写 |
| 5. 页面清理 | 各页改用 `ContentSize`；顶栏样式集中；浮层 token；概览列数限宽；大屏量度 | 第 6 节表格中的文件 | 布局代码内不再有裸阈值；视觉回归检查通过 |

建议每步单独提交，阶段 2 与 3 之间不要交叉改文件；阶段 4 会改写现有收藏测试，放在共享面板稳定之后。

## 10. 验收与测试

**宽度矩阵（新增测试至少覆盖）：** 360、575、576、599、600、671、672、695、696、719、720、791、792、1100、1276、1299、1300、1452、1920；文本缩放 2.0；移动端横屏 2340×1080@3；Windows 500×600 与默认 1280×720。

**场景清单：**

- 宽屏冷启动（1200、1440）首帧即正确布局，无任何控制器启动。
- 在 600 / 1300 / 720 附近来回拖 10 次，不超过阈值 + 迟滞区不翻转；没有重复动画。
- 在 575↔577、599↔601、695↔697、719↔721、791↔793、1275↔1277、1299↔1301 之间快速切换，页面状态不重建、不丢滚动位置。
- 收藏文件夹内：输入搜索词、进入多选、滚动、打开网络多级目录，执行 1100→500→1100 与 500→1100→500，搜索结果 / 选中项 / 网络层 / 滚动位置保持。
- 设置：窄屏打开详情后拉宽，详情靠右且分类高亮；并排缩窄，详情占满且可返回；返回后左侧列表不空。
- 任意尺寸下每屏只有一个头部；收藏子页不再叠两条；三条头部高度都是 52。
- 减少动效：所有用户过渡时长为 0；resize 本来无动画。
- 键盘：窄屏隐藏侧栏不能被 Tab 命中；rail 动作项有 tooltip 与焦点环；跨宽度后焦点不落到不存在元素。
- Android 返回：单页详情 → 列表；并排嵌套 → 返回上一级；根页退出。

**必须改写的既有测试：**

- `test/adaptive_transition_test.dart` 断言窄屏详情推入为横向位移（master 带 0.4 视差），同级替换为淡入淡出。
- `test/favorites_navigation_test.dart` 中两条面板折叠几何断言（“collapsing the wide sidebar clips the folder content”“collapsing into a narrower window starts at clamped offset”）钉的是被删除的 200ms 夹取动画；改为断言“跨阈值无动画、详情状态保持、命中区正确”。
- `test/favorites_menu_test.dart` 的 360 / 1100 分支保留；若单页 master 仍是概览页，菜单 key 不变。
- `test/navigation_bar_layout_test.dart` 保留动作顺序、命中区和短视口滚动；补 600 / 1300 边界与启动首帧断言。

**命令（按仓库约定）：**

```text
fvm flutter analyze
fvm flutter test test/app_layout_test.dart test/navigation_bar_layout_test.dart test/responsive_shell_test.dart test/favorites_navigation_test.dart test/settings_layout_test.dart
git diff --check
pwsh tool/test_performance_windows.ps1
```

性能脚本在动手前和完成后各跑一次，记录 `.dart_tool/performance-audit/` 的帧基线；重点看启动首帧与连续拖拽，不预设数字，用前后对比说话。

## 11. 取舍与待确认

- **保留 600 / 1300 作为窗口阈值**，接受跨 1300 时内容区瞬时减少 152px（224 侧栏替代 72）。好处是不改动用户已熟悉的三档；若更在意内容宽度随窗口单调增加，可以把大屏阈值再往后推，只需改 token。
- **resize 不做补间**是本方案最鲜明的取舍。它消除的不是动效本身，而是“动画值同时充当布局状态”带来的连锁翻转。若将来希望旋转时有过渡，只允许动画侧栏自身的透明度 / 位移，内容仍按最终宽度一次性布局。
- **二级栏宽度统一 256**，设置从 280 收窄；**头部统一 52**，`Appbar` 从 56 收窄。两者都会带来少量像素变化，但换来同一套 rhythm。
- **收藏单页 master 保留现有概览页**，并排 master 保留侧栏列表；两者暂时不合并，先保证详情状态不丢。
- **设置作为全窗口根路由保持不变**；它和收藏都按“自己的可用宽度”套 720，而不是同一时刻套同一个窗口值。
- 页面留白 16 / 24 是视觉建议值，可单独调，不影响架构。

## 12. 实施备注

- 共享自适应面板落在 `lib/components/adaptive_split_view.dart`：`AdaptiveWidthBuilder` 负责 720 / 696 迟滞，`AdaptivePaneScaffold` 让单页 master、并排 master 与详情层同时挂载并复用缓存的详情 widget；设置与收藏都改用它。
- shell 的 rail 与主视图放在 `Stack` 的固定槽位，`_NaviMainView` 的顶栏 / 内容 / 底栏也保持固定槽位与控件类型，因此跨 600 / 1300 不会重建 `Navigator` 或页面状态。窄屏隐藏的侧栏不再挂载，rail 仍保留 Tooltip 与 `selected` 语义。
- `SliverAppbar` 在构建期解析 `DetailPaneScope` 与 `ContentSize`，样式切换通过背景层与内容层分离实现，避免跨越 720 时重挂载菜单等有状态操作项。
- 设置详情铺满右侧详情面板；左侧分类在窄屏被详情覆盖时隐藏顶栏，避免出现两条 `Back`。
- 自动化测试：新增 `test/app_layout_test.dart`、`test/responsive_shell_test.dart`、`test/settings_layout_test.dart`、`test/header_layout_test.dart`，并改写 `test/favorites_navigation_test.dart` 的旧面板几何断言。收藏侧覆盖搜索词与详情 element 跨阈值保持；多选与滚动位置的跨阈值保持尚未单独写测试。

## 13. 审核后的补充修复

- `Appbar` 显式 `backgroundColor` 在 blur / shadow 分支按原色处理，不再被二次套用 0.86 透明度。
- 并排默认选中详情（收藏的记忆文件夹、设置的首个分类）缩窄到单页时保留为栈内 / 当前详情，返回再回到列表，不再重建状态。
- shell 内层 `Navigator` 外包 `ContentLayout`，从首页等内页推入的漫画详情、图片收藏等路由按实际内容宽度响应断点。
- 设置分类列表跨 720 迟滞区同步滚动位置；分类标题行允许换行，避免窄屏溢出。
- 隐藏的 master / 非活动详情层加入 `ExcludeFocus`；`ShellChrome` 销毁后不再触发延迟通知。
- 全局 `TooltipThemeData.waitDuration` 设为 500ms（`AppMotion.tooltipWait`）；侧栏 / 菜单 / 弹出页过渡时长从调用方 `MediaQuery` 推导，减少动效下为 0。
- 额外回归测试：`test/adaptive_transition_test.dart`、`test/header_layout_test.dart`、`test/favorites_network_navigation_test.dart` 以及收藏 / 设置 / shell 测试中新增的断点、滚动、焦点和系统返回场景。
- 发现页与分类页子 tab 使用 `SlideTabBarView` 按目标相对位置定向滑动。
- 路由滑动转场与 `AdaptiveDetailStack` 的被覆盖层使用共享 `CoveredScrim` 暗化，淡入淡出与已有 barrier 的覆盖层不叠加。所有覆盖层 barrier（`SideBarRoute`、`PopUpWidget`、`Flyout`、`showAppDialog`、加载/选择对话框、底部任务面板）统一取 `AppScrim`（浅色 0.28 / 深色 0.42），上下文菜单保持透明不暗化。
- `ShellMode.expanded` 主侧栏可在 224px 与 72px 图标栏间切换，侧栏顶部按钮与 `Appearance > Sidebar` 共用持久化偏好 `mainSidebarCollapsed`（默认 `false`）；切换瞬时落位，页面与 `Navigator` 状态保留。侧栏与主视图在 `Stack` 中保持非重叠固定槽位，侧栏后绘制以保证读屏可达。
