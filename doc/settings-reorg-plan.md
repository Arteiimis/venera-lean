# 设置页信息架构与交互统一方案

状态：方案待审核（尚未改代码）。基线：当前 worktree 的 `107125e`。
范围：`lib/pages/settings/`、`lib/components/adaptive_split_view.dart` 的设置接入、`assets/translation.json` 中设置相关文案，以及设置页直接复用的阅读器侧栏设置入口。
不改：`appdata.settings` 的存储 key、备份 manifest、WebDAV 远端规则、数据库格式。纯 UI 与导航重组，零数据迁移。

调研方式：4 路代码审计（全部设置项与层级、导航与入口、UI 一致性、数据域与默认值）+ 4 路外部调研（Apple HIG / Material / Android / Windows / WinUI 平台规范，NN/g 与设置 UX 案例，Mihon / Kotatsu / Suwayomi / Legado / Kodi / Jellyfin / Calibre 等 13 个竞品，以及本仓库的 Flutter 实现模式）+ 1 轮完整性评审。共 9 个并行代理；调研来源见第 9 节。

## 0. 结论摘要

1. **换掉当前的 8 个分类，改成 9 个按用户目标命名的分类**：阅读、外观、浏览与搜索、收藏、本地与下载、备份与同步、网络与安全、高级、关于。`APP` 这个混合桶拆掉；`Local Favorites` 不再和主题/网络平级得莫名；`Debug` 改为“高级”；`About` 保留在最后。
2. **每个分类页内用 3–5 个带标题的分区**，单页目标 10–15 行，分组 4–9 行；阅读因为行数最多（约 33 行），用 5 个分区 + 一个“高级”折叠区，不再是一整条没有标题的长滚动。
3. **导航深度封顶 3 层**：设置首页（分类列表）→ 分类页（设置行）→ 仅限真正的管理/编辑器叶子页。现有 4–5 级路径全部消除：
   - `Appearance → Customize home → Home settings` 弹窗 → 合并进 Customize home 页内（去掉第 4 层）。
   - `APP → Data Sync → QR dialog / Scanner` → 二维码成对入口收进 WebDAV 子页内部，不再在主列表重复。
   - `Explore → Explore Pages → Add dialog` 保留为“叶子页 + 模态添加对话框”，对话框不算导航层级。
   - 设置内子页全部走现有 `AdaptiveDetailStack`，不再用根导航的 `showPopUpWidget` 盖一层 500px 浮层；宽屏在右侧详情区展开，窄屏推入并有统一返回。
4. **统一一套设置组件库和一套绑定逻辑**：公开的 `SettingsSection` + `SwitchTile / SelectTile / SliderTile / NumberTile / TextTile / NavigationTile / ActionTile / InfoTile`；一个选择器实现；一个帮助入口；一个保存/副作用路径；一个 disabled-with-reason 规则；破坏性操作统一确认。现在有 4 种布尔行、4 种枚举控件、4 种数值控件、6 种子页入口、3 种对话框壳、3 种分区标题。
5. **修复会直接影响设置正确性的逻辑问题**：7 个阅读器设置虽然 UI 按 comic/device 作用域写入，读取处却绕过作用域解析；comic/device 作用域开关和重置没有调用 `saveData()`；3 处 `dispose()` 时才落盘（退出丢改动）；依赖项的可见性读的是全局值；`_SwitchSetting` 整行不可点。
6. **补上三样缺失能力**：声明式设置注册表（分类、行、搜索、默认值、测试共用一份元数据）；设置内搜索（标题 + 描述 + 同义词、面包屑、跳转并高亮，解决 ~90 项设置的查找）；默认值与“恢复默认”（含确认与作用域规则）。
7. **存储 key 全部保持不变**。分类、分组、组件、导航都是表现层重组；`SettingsPage.initialPage` 从整数下标改为稳定分类 id（只影响测试）。

## 1. 调研结论

### 1.1 平台规范与 UX 研究

| 结论 | 对本应用的含义 | 来源 |
| --- | --- | --- |
| 设置只放“低频、全局、可默认”的偏好；高频动作留在功能现场 | 历史/搜索历史清理、收藏视图筛选、单个漫画的章节顺序/阅读覆盖留在各自页面；设置页提供入口与作用域说明，不复制 | Apple HIG · Settings；Android Settings patterns；Microsoft app settings guidelines |
| 顶层按用户目标分类，7–12 个；避免 `Other / Misc / General / APP` 这类混合桶 | 拆掉 `APP`；新增“本地与下载”“备份与同步”；`Debug` 改“高级” | Material Settings；AOSP settings guidelines；NN/g category names；TTC Labs |
| 分组最多两层（设置首页 → 分类页），第三层只给实体/编辑器叶子页；NN/g：超过两层可用性明显下降 | 所有现有 4–5 层路径压平；分类内用分区标题而不是再加一层页面 | NN/g Progressive Disclosure；Android Settings；Windows app settings |
| 单屏 10–15 行、分组 4–8 行较易扫读；一屏几十行会被认为压倒 | 阅读页拆 5 个分区，并把低频项收进“高级”折叠；其余分类 4–13 行 | Android Settings guidelines；UI Patterns；Harms et al. 2015 |
| 统一的行动线：标题 + 当前值/后果说明 + 一个尾随控件或箭头；分隔用分组而不是每行一条线 | 一套组件库；`SelectSetting`、`DropdownButton`、`RadioListTile` 三种枚举/选择实现归一；`Icons.arrow_right` / `chevron_right` 归一 | Material Settings；Android Settings；竞品 Mihon / Suwayomi / Kotatsu |
| 单值设置立即生效；显式 Save 只用于多字段表单 | 开关/选择/滑块/单值输入立即保存；WebDAV、手动代理、DNS 表、自定义图像处理改为显式 Save/Cancel 或逐操作保存；删掉 `dispose` 落盘 | Windows guidelines；仓库 `appdata.saveData()` 已做合并写入 |
| 破坏性动作必须确认：明确动词、安全默认、取消不可禁用、不用主色按钮 | 清缓存、删除失效收藏、导入/迁移、清空 comic/device 覆盖、恢复默认全部加确认与结果提示 | Apple HIG；Material；仓库已有 `showConfirmDialog` |
| 作用域必须可见：全局默认 / 本设备 / 本漫画 / 同步 vs 本地 | 阅读页显示作用域标识与重置入口；修复 7 处绕过作用域的读取；搜索结果显示作用域 | Android Settings；Suwayomi / Plex / Notion 的 scope 分层 |
| 100+ 设置时搜索是主要导航：索引标题 + 描述 + 同义词，显示位置与当前值，跳转后滚动并高亮 | 基于注册表做设置搜索；桌面 `Ctrl/Cmd+F` | Mihon / Kotatsu / Notion / VS Code；LINE settings search 案例 |
| 低频长尾放进有明确信息 scent 的“高级”，且至少 ≥3 项才折叠；不要用“其他/杂项” | 阅读页“高级”折叠只放 3 项（预加载、自定义图像处理、作用域）；全局“高级”只放诊断工具 | Android Settings；NN/g Progressive Disclosure；Mihon Advanced |
| About 放最后，不与管理/操作混排；开发者选项可挂在 About 下或保持独立 | 保留“关于”在最后；“高级”放 About 前一项；是否把“高级”收进 About 长按作为待确认项 | Android Settings；Mihon / Kotatsu / Suwayomi |

### 1.2 竞品基线

成熟漫画/阅读器类应用的顶层基本落在 7–12 个按目标命名的分区：Mihon 10（Appearance、Library、Reader、Downloads、Tracking、Browse、Data and storage、Security、Advanced、About）、Aniyomi 11、Kotatsu 9、Suwayomi-WebUI 12。共同点：

- Reader 是一等分类，且按“阅读模式 / 显示 / 手势 / 章节”再分组；Mihon Reader 约 50 项分 8 个可折叠组，按当前阅读模式只显示相关项。
- Appearance 只管应用级外观（主题、语言、首页/列表布局）；阅读器背景、夜间模式、E-Ink 刷新放在 Reader。
- Library / Sources / Downloads & storage / Backup & sync 是不同心智模型，分开。
- 搜索是常见能力（Mihon、Kotatsu、Notion、VS Code）；Mihon 限制约 10 条结果并显示 `分类 > 子项` 面包屑，点击跳转并高亮。
- “Advanced”是小型、有明确边界的技术项集合（Mihon 约 22 项），不是杂物桶；Legado 的“其他设置”是反例。

### 1.3 已经做对、必须保留的部分

- `AdaptivePaneScaffold` / `AdaptiveWidthBuilder`：720/696 迟滞的列表-详情、跨宽度保持详情元素与状态（`test/settings_layout_test.dart` 的 7 条结构不变量）。
- 立即生效 + `appdata.saveData()` 合并写入；`_SliderSetting` 拖动只改草稿、松手提交一次（`test/settings_slider_commit_test.dart`）。
- 阅读器全局/设备/漫画三层覆盖的解析思路（`appdata.dart` 的 `getReaderSetting` / `getDeviceReaderSetting`）与 `ReaderSettings` 在阅读器侧栏的复用。
- `SmoothScrollProvider`、`AppMotion` 三档 token、`AppLayout` 尺寸 token、`showAppDialog` / `ContentDialog`、`DetailPaneScope` + `SliverAppbar` 的返回自动化。
- 现有测试资产（`settings_layout_test`、`reader_settings_test`、`network_settings_test`、`about_settings_test`、`settings_slider_commit_test`、`comic_source_settings_test`、`search_settings_dialog_test`）。

## 2. 现状诊断

### 2.1 分类与规模

当前 8 个分类（`settings_page.dart:76-96`），按用户看到的内容计：

| 分类 | 直接设置行 | 主要子页 / 深层 | 问题 |
| --- | --- | --- | --- |
| Explore | 16 | 4 个页面列表编辑器、2 个屏蔽词编辑器、Add 对话框（最深 4 层） | 混了卡片外观、启动页、章节顺序、搜索、来源页管理；起点页 `initialPage` 与设置页 `SettingsPage.initialPage` 撞名 |
| Reading | 33 | 自定义图像处理页；阅读器侧栏另有 comic 作用域 | 单页 33 行无分区，历史顺序排列；依赖项用全局值判断 |
| Appearance | 4 | Customize home 页 → Home settings 弹窗（4 层） | 太薄；首页布局设置藏在弹窗里 |
| Local Favorites | 7 | 无 | 收藏行为单独占一个顶层分类，但网络收藏页列表却在 Explore |
| APP | 18 | WebDAV 子页 → QR 对话框/扫描页（4–5 层） | 典型混合桶：存储路径、本地库、缓存、解压限制、备份导入、WebDAV、语言、简繁转换、应用锁；页面标题叫 App |
| Network | 4 | Proxy、DNS 子页 | 下载线程数、JXL 压缩属于下载/存储，却放在网络 |
| About | 4 | 更新对话框、项目声明 | 基本合理 |
| Debug | 4 | 日志页 | `ignoreBadCertificate` 属安全；JS 求值器直接嵌在 200px 文本框里；`Debug` 没有 zh_CN 翻译 |

另有不在设置页、但属于同一偏好体系的项：`autoUpdateComicSources`（只在漫画源页，有开关无设置行）；历史/搜索历史清理（只在页面内）；`implicitData` 中的视图偏好（收藏列数、图片收藏排序/筛选、本地收藏筛选等）；每源设置（漫画源页）；每漫画章节顺序/阅读覆盖（阅读器/详情页）。

### 2.2 层级与导航

- 最深路径：设置 → APP → Data Sync → QR dialog / Scanner；设置 → Appearance → Customize home → Home settings 弹窗；设置 → Explore → Explore Pages → Add 对话框。
- 设置内子页用 `_PopupWindowSetting` → `showPopUpWidget(App.rootContext, ...)`：根导航的 500px 浮层（窄屏全屏），标题字号 22/w500，和设置详情的 `SliverAppbar`（20/w600，52px）不是同一套；宽屏上子页是模态盖层而不是右侧详情；返回不经过 `PopScope`，宽度变化不保留子页。
- 分类切换只传一个 `AdaptiveDetailItem`，非同前缀 key 走淡入淡出，旧分类状态全部销毁（滚动位置丢失）。
- 设置首页只有 8 行，可以接受；但分类页没有分区标题，长页难扫读。
- `_SettingPartTitle` 只在 APP 页出现（2 处）；其他分类没有分区；`Debug` 的分区标题是裸 `Text(fontSize: 16)`。

### 2.3 组件与视觉不一致

- **行实现**：4 种布尔行（`_SwitchSetting` 只有 Switch 可点；`SwitchListTile` 整行可点；raw `ListTile + Switch`；`HomeLayoutPage` 的 trailing Row）；4 种枚举（`SelectSetting` 在 450px 以上是 `Select` 胶囊、以下是 `showMenu` 无边框菜单；`DropdownButton` 用于缓存保留和解压限制；`RadioListTile` 用于代理；`RadioGroup` 用于 WebDAV 操作）；4 种数值（ListTile+Slider；输入对话框；下拉预设；`ThemeColorDialog` 里的 raw Slider）；6 种子页入口（`arrow_right`、`chevron_right`、`open_in_new`、`_CallbackSetting` 的按钮 + 整行双可点、纯 ListTile）；3 种对话框壳（`ContentDialog`、raw `AlertDialog`、`PopUpWidgetScaffold` 当对话框）。
- **选择菜单**：`showMenu` 使用硬编码 `0xFFF6F6F6` / `0xFF1E1E1E` 和 46/40 高度；`Select` 也有一份同样的硬编码颜色；两边锚点位置不同（整个 ListTile vs 胶囊），`useRootNavigator` 不同，箭头不同。
- **帮助说明**：`SelectSetting` 的 `help` 图标 + `ContentDialog("Help")`；`_SwitchSetting` 只有 subtitle；WebDAV 用 `AnimatedSize` 蓝色信息条 + raw `AlertDialog` 帮助；三种模式并存。
- **分区**：图标 24 + `ts.s18` + 底边 `onSurface 10%`；另有无图标 `Text` 16、`Divider()`、`Container(height:1)`、逐行边框 4 种分隔方式。
- **硬编码/未翻译**：`"None"`、`"Server Name Indication"`、`"JS Evaluator"`、`"Result"`、`"Run"`、WebDAV 标题 `"Webdav"`；`Reading` zh_CN = “阅读中”（应为“阅读”），`Debug` 无 zh_CN 条目，`Explore` zh_CN “发现”/zh_TW “探索”不一致。
- **可访问性与尺寸**：`_CallbackSetting` 的按钮 `fixHeight(28)`、更新按钮 `fixHeight(32)`，低于 48 命中区；设置区只有一处 `Semantics`（分类行）；`_MultiPagesFilter` 用固定 `mainAxisExtent: 48`，大字号会溢出；`arrow_right` 等方向图标与 RTL 未验证；只有 `Select` 菜单有减少动效适配，`showMenu` 没有传 `AppMotion.standardStyleFor(context)`。

### 2.4 逻辑与数据问题

按严重度：

- **作用域读取绕过（7 个 key）**：`quickCollectImage`、`enableLongPressToZoom`、`longPressZoomPosition`、`showPageNumberInReader`、`hideDuplicateChapters`、`preloadImageCount`、`showSystemStatusBar` 在 UI 上按 comic/device 作用域写入，但阅读器/scaffold/章节列表读取时用 `appdata.settings[...]` 原始值，comic/device 覆盖对这些设置无效。另有 `_isChapterCommentsAtEndSupported` 在非 comic 模式读全局、`readerMode` 变更只清理全局 `readerScreenPicNumber*`、夜间模式强度可见性用 `''/'global'` 伪 key。
- **未落盘**：`setEnabledComicSpecificSettings`、`resetComicReaderSettings` 只改内存，没调用 `saveData()`（`reader.dart:120-145`）。
- **dispose 落盘**：`_MultiPagesFilter`、`_DNSOverrides` 在 `dispose()` 写设置并保存；`_CustomImageProcessing` 也在 `dispose()` 保存。进程退出、崩溃或路由被替换会丢改动，且没改也会写。
- **依赖可见性读错**：`readerScrollSpeed` 用全局 `readerMode`，`longPressZoomPosition` 用全局 `enableLongPressToZoom`，而不是当前 effective 值。
- **选项常量/校验分散**：缓存上限、解压限制、代理、DNS、阅读模式选项等散在各页；没有默认值来源，无法计算“是否已修改”或通用重置。
- **无保存语义说明**：语言切换调用 `App.forceRebuildTree`，代理/DNS 需 `JsEngine().resetDio()`，读者模式/音量键/快捷收藏在 `onChanged` 里分别处理；没有统一的副作用清单或“何时生效”的提示。
- **平台残留**：`App.isLinux` / `App.isIOS` 分支仍在设置页（`app.dart:40,342,380,879`）；QR 扫描在 Windows 上仍显示入口，点击才 toast“不支持”。

## 3. 目标信息架构

### 3.1 顶层分类（9 个，按使用频率与目标排序）

| # | 中文名 | 英文 key | 图标 | 行数（约） | 为什么在这里 |
| --- | --- | --- | --- | --- | --- |
| 1 | 阅读 | `Reading` | `Icons.book` | 33 | 最高频；所有阅读器行为集中，按分区与作用域组织 |
| 2 | 外观 | `Appearance` | `Icons.color_lens` | 13 | 主题、语言、首页、卡片与列表呈现；应用级视觉 |
| 3 | 浏览与搜索 | `Browse & Search` | `Icons.explore` | 10 | 来源页配置、搜索默认值、内容过滤；“书源”心智独立 |
| 4 | 收藏 | `Favorites` | `Icons.collections_bookmark` | 7 | 本地收藏行为；网络收藏页配置归“浏览与搜索” |
| 5 | 本地与下载 | `Local & Downloads` | `Icons.download_rounded` | 10 | 本地漫画库、缓存/解压限制、下载线程与 JXL；一个存储心智 |
| 6 | 备份与同步 | `Backup & Sync` | `Icons.cloud_sync_outlined` | 4 + 子页 | 导出/导入/迁移、WebDAV；动作流程独立成类 |
| 7 | 网络与安全 | `Network & Security` | `Icons.public` | 4 | 代理、DNS、TLS、应用锁；连接与安全分开但不散落 |
| 8 | 高级 | `Advanced` | `Icons.tune` | 3 | 日志、重载配置、JS 求值器；显式技术入口，不做杂物桶 |
| 9 | 关于 | `About` | `Icons.info` | 4 | 版本、更新、项目声明、GitHub；放最后 |

说明：

- 去掉 `Local Favorites` 的独立顶层位置，改为“收藏”；去掉 `APP`，把它的内容按目标拆到 外观（语言）、外观（首页启动）、本地与下载（存储/缓存/下载）、备份与同步（数据）、网络与安全（应用锁）。没有新增“通用”桶。
- `Debug` 改名“高级”，`ignoreBadCertificate` 移到“网络与安全 › 安全”；JS 求值器移到“高级”叶子页，不再嵌在分类页里。
- “高级”是否默认展示、还是像 Mihon/Android 那样收进 About 的长按或构建开关，见第 8 节待确认项；本方案默认保持可见，避免又一次“藏起来”。
- “网络与安全”里应用锁与 TLS 证书放“安全”分区，代理/DNS 放“连接”分区，因此不是混合桶，也不单开只有 1 行的分类。

分类译名建议（`assets/translation.json`，英文原文为 key）：

| key | zh_CN | zh_TW |
| --- | --- | --- |
| `Reading` | 阅读（修正当前“阅读中”） | 閱讀 |
| `Appearance` | 外观 | 外觀 |
| `Browse & Search` | 浏览与搜索 | 瀏覽與搜尋 |
| `Favorites` | 收藏 | 收藏 |
| `Local & Downloads` | 本地与下载 | 本機與下載 |
| `Backup & Sync` | 备份与同步 | 備份與同步 |
| `Network & Security` | 网络与安全 | 網路與安全 |
| `Advanced` | 高级 | 進階 |
| `About` | 关于 | 關於 |

### 3.2 分类内分区与逐项归属

以下每项都标注当前所在位置 → 新位置；“作用域”列对阅读项有效。所有 `appdata.settings` key 保持不变。

#### 阅读（Reading）

作用域区（仅在有设备/漫画覆盖上下文时显示）：`Enable device specific settings` / `Clear specific reader settings for this device`（全局进入），`Enable comic specific settings` / `Clear specific reader settings for this comic`（阅读器侧栏进入）。增加醒目的作用域说明条（“正在编辑：本设备 / 本漫画 / 全局”），两处共用同一组件。

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 阅读模式与布局 | Reading mode、Two-page spread、The number of pic in screen for landscape / portrait、Show single image on first page、Waterfall reading、Limit image width、Mouse scroll speed、Auto page turning interval | Reading | Select / Switch / Slider；按阅读模式显示/禁用 |
| 翻页与手势 | Tap to turn Pages、Reverse tap to turn Pages、Double tap to zoom、Long press to zoom、Long press zoom position、Turn page by volume keys（Android）、Quick collect image、Reader screen orientation behavior（Android） | Reading | Switch / Select |
| 显示 | Reader background、Night mode、Night mode intensity、Page animation、Flash white screen on page turn、Sync white flash setting with WebDAV、Show Page Number、Display time & battery info、Show system status bar | Reading | Select / Switch / Slider |
| 章节与评论 | Show Chapter Comments、Show Comments at Chapter End、Hide Duplicate Chapters、Remove from Read Later when complete、Reverse default chapter order | Reading + Explore（`reverseChapterOrder`） | Switch |
| 高级（折叠，3 项） | Number of images preloaded、Custom Image Processing（子页） | Reading | Slider / Navigation 子页 |

“同步白屏刷新到 WebDAV”紧跟在 Flash white screen 下方，作为依赖行而非独立分区项。`reverseChapterOrder` 从 Explore 移入本章节区，与章节相关设置聚合。

#### 外观（Appearance）

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 主题与颜色 | Theme Mode、Theme Color、Custom theme color | Appearance | Select / 颜色选择对话框 |
| 首页与启动 | Customize home（子页；原 Home settings 弹窗改为页内开关行）、Initial Page | Appearance + Explore | Navigation 子页 / Select |
| 卡片与列表 | Display mode of comic tile、Size of comic tile、Display mode of comic list、Show favorite status on comic tile、Show online favorite status on comic tile、Show history on comic tile | Explore | Select / Slider / Switch |
| 语言与文字 | Language、Convert Traditional Chinese to Simplified | APP › User | Select / Switch |

#### 浏览与搜索（Browse & Search）

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 来源与页面 | 漫画源管理（Navigation → `ComicSourcePage`，新增）、Auto update comic sources（从漫画源页迁入，新增设置行）、Explore Pages、Category Pages、Network Favorite Pages、Search Sources | Explore（4 个页面编辑器）；`autoUpdateComicSources` 仅在漫画源页 | Navigation / Switch / 4 个列表编辑器子页 |
| 搜索 | Default Search Target、Auto Language Filters | Explore | Select |
| 内容过滤 | Keyword blocking、Comment keyword blocking | Explore | 列表编辑器子页 |

4 个页面编辑器的首要入口仍在 Explore / Categories / Favorites / Search 功能页（保留现有 `setExplorePagesWidget` 等入口），设置页保留同一编辑器入口；两边共用同一组件与保存逻辑，值只有一个 owner。

#### 收藏（Favorites）

| 分区 | 设置项 | 旧位置 |
| --- | --- | --- |
| 本地收藏 | Show local favorites before network favorites、Auto close favorite panel after operation、Add new favorite to、Move favorite after reading、Quick Favorite、Click favorite | Local Favorites |
| 维护 | Delete all unavailable local favorite items（破坏性，需确认） | Local Favorites |

#### 本地与下载（Local & Downloads）

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 本地漫画 | Storage Path for local comics（Info + 复制）、Set New Storage Path（Action，确认）、Refresh local library（Action） | APP › Data | Info / Action |
| 缓存与解压限制 | Cache Size（Info）、Keep unused cache（Select）、Cache Limit（统一数值行）、Extraction size limit（统一数值行）、Clear Cache（Action，确认，附带清理任务状态） | APP › Data（cacheRetention/ArchiveLimit 拆件） | Info / Select / Number / Action |
| 下载 | Download Threads、Compress downloaded comics to JPEG XL（平台支持时显示） | Network | Slider / Switch |

#### 备份与同步（Backup & Sync）

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 备份 | Export App Data、Import App Data（确认）、Migrate from Venera Prime（确认） | APP › Data | Action |
| WebDAV 同步 | WebDAV Sync（子页：URL / 用户名 / 密码 / Skip Setting Fields / Auto Sync / 保存与测试同步；QR 显示与扫描收进该子页，桌面隐藏扫描） | APP › Data（Data Sync + 顶层 QR 两行） | Navigation 子页 + 多字段表单 |

`webdavLastBackup` / `webdavAutoSync` 保持 `implicitData`；可在“WebDAV 同步”行副标题显示“已配置 / 未配置”，但不改变存储 key。顶层不再重复 QR 两行。

#### 网络与安全（Network & Security）

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 连接 | Proxy（子页：Direct / System / Manual；Manual 为多字段表单）、DNS Overrides（子页：启用、Sni、域名-IP 列表） | Network | Navigation 子页 |
| 安全 | Authorization Required（应用锁，平台支持时显示）、Ignore Certificate Errors（从 Debug 迁入；开启前确认风险） | APP › User、Debug | Switch |

#### 高级（Advanced）

| 分区 | 设置项 | 旧位置 | 控件/子页 |
| --- | --- | --- | --- |
| 诊断 | Reload Configs（Action）、Open Log（叶子页）、JS Evaluator（叶子页，从 Debug 内联面板迁出） | Debug | Action / Navigation 子页 |

可选（第 5 阶段）：`Restore all settings to defaults`（破坏性，需要 defaults 注册表与确认）。

#### 关于（About）

保留现有：版本头部、Check for updates、Check for updates on startup、Project notice、GitHub。可后续补 Licenses；不新增项。

### 3.3 明确留在功能现场、不进设置页的内容

| 内容 | 位置 | 理由 |
| --- | --- | --- |
| 历史清理、搜索历史清理 | History / Search 页 | 高频任务动作，放功能现场 |
| 收藏列数、图片收藏排序/筛选、本地收藏筛选、本地漫画自定义顺序、`keywordOnlySearchHistory`、`favoritesWideSelection` | 各自页面（`implicitData`） | 视图状态，不是全局偏好；若未来要做，作为独立候选 |
| 每源账号/参数/脚本设置 | 漫画源页 | 来源自身配置，设置页只给“漫画源管理”入口 |
| 每漫画章节顺序、阅读覆盖、阅读器方向记忆 | 详情页 / 阅读器 | 实体级覆盖，入口留在实体旁；“阅读”分类的作用域说明解释继承关系 |
| `comicSourceListUrl`、`comicSourceLibraries` 等源库管理 | 漫画源页 | 技术管理，留在源管理 |
| `homeLayout` 的编辑 | “外观 › Customize home”子页（首页壳动作仍可直达） | 已有双入口；设置页保留入口，不复制编辑 UI |

### 3.4 深度与子页清单

规则：**导航深度 ≤ 3 层**（设置首页 → 分类页 → 叶子页）。对话框/菜单是模态，不计层级。

| 叶子页 / 子页 | 来源目 | 控件 | 返回 / 呈现 |
| --- | --- | --- | --- |
| 漫画源管理 | 浏览与搜索 | 现有 `ComicSourcePage` | 现有整页；设置内以 navigation 行进入 |
| Explore Pages / Category Pages / Network Favorite Pages / Search Sources | 浏览与搜索 | `_MultiPagesFilter`（列表 + 添加对话框） | 改为详情栈子页；增删/重排逐操作保存 |
| Keyword blocking / Comment keyword blocking | 浏览与搜索 | `_ManageBlockingWordsView`（列表 + 添加对话框） | 改为详情栈子页；逐操作保存 |
| Customize home | 外观 | `HomeLayoutPage` + 紧凑首页开关行 | 改为详情栈子页；去掉“Home settings”弹窗（原第 4 层） |
| Custom Image Processing | 阅读 › 高级 | `CodeEditor` + 启用开关 + 保存/重置 | 详情栈子页；显式保存 |
| Proxy | 网络与安全 | 单选 Direct/System/Manual + 手动表单 | 详情栈子页；Direct/System 立即生效，Manual 用保存 |
| DNS Overrides | 网络与安全 | 启用 / Sni / 域名-IP 行 | 详情栈子页；显式保存或逐行提交（见 4.3） |
| WebDAV Sync | 备份与同步 | 多字段表单 + 自动同步 + QR 展示/扫描 | 详情栈子页；显式保存；QR 扫描是路径内模态页 |
| Logs | 高级 | 现有 `LogsPage` | 详情栈子页或叶子路由（与详情栈统一头部） |
| JS Evaluator | 高级 | 现有内联面板拆成独立页 | 详情栈子页 |
| Theme Color 对话框、添加关键词、添加页面、存储目录选择、二维码展示 | 各处 | 模态对话框 | 保持 `showAppDialog` / `ContentDialog`，不算层级 |

宽度变化时详情栈整体保留（沿用 `AdaptiveDetailStack` 的嵌套能力）；宽屏下子页在右侧详情区打开并有返回按钮，窄屏推入并由 `PopScope` 逐层返回。

## 4. 统一逻辑与组件规范

### 4.1 公开的设置组件库

把 `part of 'settings_page.dart'` 里的私有组件迁到公开库（建议 `lib/components/settings/` 或 `lib/pages/settings/setting_tiles.dart`），供设置页、阅读器侧栏、自定义图像处理等复用：

- 绑定无关：接收 `value` + `onChanged`，或接收 `SettingBinding`（key + `SettingScope`：global/device/comic）。保留现有 `_readSetting/_writeSetting` 的作用域优先级。
- 每个行组件通过 `appdata.settings.listen(key)` 订阅，外部/同步修改后自动刷新（现在多数行只在本地 `setState`）。
- 统一公开：`SettingsSection`、`SettingsSwitchTile`、`SettingsSelectTile`、`SettingsSliderTile`、`SettingsNumberTile`、`SettingsTextField`（表单用）、`SettingsNavigationTile`、`SettingsActionTile`、`SettingsInfoTile`。
- 统一选项模型：`SettingOption<T>(value, labelKey, optionalDescription)`，不再在调用点把 `Map<String, String>` 套 `.tl`；`labelKey` 保留原文供搜索和翻译。
- 支持：`subtitle`（当前值/后果，最多两行）、`help`（所有行类型都可用的统一帮助按钮）、`icon`（可选 leading）、`enabled` + `disabledReason`、`destructive`、`scope`、`keywords`（搜索同义词）、`isAdvanced`。

### 4.2 行模型与规则

| 行类型 | 交互 | 尾随 | 说明 |
| --- | --- | --- | --- |
| Switch | **整行可点** + Switch | Switch | 立即生效；同一时刻只做一件事 |
| Select | 整行点开统一选择面板 | 当前值 + `chevron_right` | 2–5 项用带单选标记的菜单/底部面板；更多项用可滚动面板；不再混用 `DropdownButton`/`Select`/`RadioListTile`/`showMenu` |
| Slider | 拖动改草稿，松手提交一次 | 数值（含单位） | 保留现有 draft 行为；min/max/interval 来自注册表 |
| Number | 点开预设 + 自定义输入 | 当前值 + 单位 | 统一 Cache Limit 与 Extraction size limit；校验范围在组件里做 |
| Navigation | 整行打开子页 | 可选当前值 + `chevron_right` | 行标题必须与子页标题完全一致（共用同一翻译 key） |
| Action | 整行或按钮单一命中点 | 按钮或箭头 | 破坏性动作使用 `destructive` 样式，并先确认；不再整行 + 按钮双命中 |
| Info | 只读 | 可选复制图标 | 存储路径、缓存大小、版本等 |

统一规则：

- **选择器**：只有一个 `SettingsSelectTile`；菜单/面板颜色走 `ColorScheme`，去掉 `0xFFF6F6F6 / 0xFF1E1E1E`；升/降序、方向、箭头按 `Directionality` 适配 RTL；动画用 `AppMotion.standardStyleFor(context)`；键盘可操作（Enter/Space 打开、方向键选择、Esc 关闭）。
- **可见性**：平台不支持（Windows 的 QR 扫描、Android 独有项在桌面）→ 隐藏；当前模式下无意义（如非画廊模式的双页/屏内页数、关闭夜间模式后的强度）→ 按现有 `SliverAnimatedVisibility` 隐藏，切换模式后自动出现；有前置开关但用户可能想先看到选项（如反向点击、长按缩放位置）→ 保留显示，父开关关闭时禁用并显示原因（“需先开启…”）。规则的判断写在注册表的 `visibility` / `disabledReason` 回调里。
- **帮助**：行副标题只陈述当前状态/后果，最多两行；较长解释放统一的 `help` 图标 + `ContentDialog("Help")`；不再用第三种信息条解释（除非是操作确认前的高风险提示，放确认对话框正文）。
- **破坏性动作**：`Clear Cache`、`Delete invalid favorites`、`Import App Data`、`Migrate from Venera Prime`、`Restore defaults`、清空 comic/device 覆盖、开启 Ignore Certificate Errors → 统一 `showConfirmDialog`（明确动词、取消可用、非主色确认按钮）；执行结果用现有 `showMessage` + 背景任务状态反馈。
- **可访问性**：所有行与操作按钮最小 48×48 命中区（去掉 `fixHeight(28/32)` 与 `shrinkWrap`，改为列表行标准高度）；Switch 用 `CompactSwitch` 提供 48×48 命中区与 `Semantics(toggled)`，Select/Number 提供 `Semantics(value, button)`，可点击行提供 `Semantics(button, enabled)`；图标按钮有 `Tooltip`；分类行保留 `Semantics(selected, button)`，长标题允许两行；固定高度布局改为可随文字缩放换行（`mainAxisExtent` 改 `minHeight` 或自适应）；焦点顺序与键盘操作覆盖全部分类与子页；减少动效遵循 `AppMotion`。
- **视觉**：`SettingsSection` 统一分区标题（18px w600 + 图标，无底边）；设置行放在 `SettingsGroupCard` 内，行与行之间画 1px 分隔线（末行不画），分组之间留白；分类主列表选中态与主导航、收藏二级侧栏共用 `SidebarNavItem`（`primaryContainer` 整行圆角胶囊，无左侧指示条）。

### 4.3 保存与副作用

| 场景 | 保存模型 | 说明 |
| --- | --- | --- |
| Switch / Select / Slider / Number / 单值对话框 | 立即写入 + `appdata.saveData()` | 保留现有合批写入；滑块 `onChangeEnd` 提交一次；事件在交互结束时写 |
| 列表管理（页面列表、屏蔽词、收藏文件夹布局） | 每次增/删/重排立即保存 | 去掉 `_MultiPagesFilter` 的 `dispose` 保存；改完立刻可见 |
| 多字段表单（手动代理、WebDAV、DNS 表、Custom Image Processing） | 显式保存/取消；离开未保存时确认 | 单一保存按钮；“保存并测试/继续”保留为表单内的主动作；不靠 `dispose` 落盘 |
| 副作用（重建主题/语言树、阅读器热更新、`JsEngine().resetDio()`、清理缓存上限） | 统一在行/注册表的 `onChanged` 里执行，和写入走同一路径 | 注册表声明 `requiresRestart` / `applyEffect`（如语言、代理、DNS、图像处理），需要时在保存后用 toast 说明“已应用 / 重启生效” |

写入统一走一个 `SettingBinding.write(value)`：写入 → 触发副作用 → `saveData()`；失败不静默吞掉（至少日志 + 可定位提示）。`appdata.saveData()` 已有 50ms 合并 / 500ms 上限与串行写盘，保留并复用。

### 4.4 作用域与同步

- 先修 7 个绕过作用域读取的 key（见 2.4），所有读取都必须走 `getReaderSetting` / `getDeviceReaderSetting`；`_isChapterCommentsAtEndSupported`、`readerMode` 变更清理 `readerScreenPicNumber*`、夜间模式可见性同理。
- 阅读器设置页顶部显示当前作用域（全局 / 本设备 / 本漫画）与“清除本作用域覆盖”入口；从阅读器侧栏进入时保留 comic 作用域；从设置页进入时保留 device 作用域。作用域值本身不改。
- 写入 comic/device 覆盖时同步持久化（修掉 `resetComicReaderSettings` 等未 `saveData` 的问题）；`deviceSpecificSettings`、`comicSpecificSettings` 的同步策略保持现状（`_disableSync` 与 `disableSyncFields` 不动），本方案不改变同步数据格式。
- 在搜索结果显示作用域（如“阅读 · 本设备”），便于确认改的是哪一层。

### 4.5 声明式设置注册表

新增一份只描述“有哪些设置、在哪、长什么样”的元数据（建议 `lib/pages/settings/settings_registry.dart`），字段：

```
SettingCategory(id, titleKey, icon, order)
SettingSection(id, titleKey, icon?)
SettingEntry(
  id,            // 稳定字符串 id，例如 reading.mode
  category, section, order,
  titleKey,      // translation key（英文原文）
  subtitleKey / helpKey / keywords,
  control,       // switch / select / slider / number / navigation / action / info
  settingKey,    // appdata.settings key，或 null（纯导航/动作）
  defaultValue,
  scope,         // global / device / comic
  visibility,    // 平台 / 依赖 / 作用域谓词
  disabledReason, destructive, isAdvanced,
  pageBuilder / onAction / onChanged 副作用
)
```

注册表驱动：分类主列表与图标、分类页渲染、搜索索引、默认值与“已修改”判断、批量重置、覆盖测试。`SettingsPage.initialPage` 改为 `initialCategory`（稳定字符串 id，例如 `about`），旧的整数下标只用于测试时更新；不再维护 `categories` / `icons` 平行列表和 `switch (pageIndex)`。

### 4.6 设置搜索

- 位置：设置主列表顶部常驻搜索框（复用现有 `SearchField` / `SliverSearchBar` 模式）；宽屏在左侧分类栏上方，窄屏在分类列表上方；桌面支持 `Ctrl/Cmd+F`。
- 索引来源：注册表。匹配标题、副标题、`help`、`keywords`（中英文同义词：如 翻页/阅读方向、缓存/清理/存储、代理/网络、书源/图源、日志/调试、备份/WebDAV、夜间/亮度、双页/跨页、屏蔽/过滤）。
- 结果显示：标题 + 当前值 + 面包屑（如“阅读 › 翻页与手势”）；按匹配度排序，限制结果数量（约 10–20 条）并可展开全部；没有结果时给出替代词提示。
- 选中结果：切到对应分类，展开折叠区，滚动到行并高亮（`AppMotion.micro` 底色淡出），可时聚焦控件；搜索本身不修改值。
- 隐藏/平台不支持的项不出现；已存在于子页的行也可被搜到并打开所属子页。

### 4.7 默认值与重置

- 在 `appdata.dart` 或注册表里建立单一默认值来源（`Settings.defaults`），现有 `_create` 的初始化 map 与注册表 `defaultValue` 对齐，测试保证一致。
- 支持每行“是否已修改”（与默认值比较）和“恢复默认”（行级入口可放行尾菜单或仅在已修改时出现的重置图标）；分类/全局恢复默认放在“高级”末尾，需确认，并明确哪些 key 是设备本地/同步禁用。
- 重置写默认值（而不是 `remove`），并触发同样的副作用，保证同步与旧版本兼容。
- 此能力可作为独立阶段；不与分类迁移耦合。

### 4.8 画面与宽度

- 保留现有 `AdaptivePaneScaffold`：分类栏 256、720/696 迟滞、单页/跨页同一详情元素。设置主列表行高 48、选中态与收藏侧栏共用；主列表头部与详情头部统一为 52px `AppHeader` 体系。
- 宽屏详情区当前铺满（1600 宽时内容宽 1344），研究建议限制可读宽度（约 800–1000px，居中）。建议新增 `AppLayout.settingsContentMaxWidth = 960`，详情滚动容器仍满宽、内部内容居中限宽；这会改 `test/settings_layout_test.dart` 的 `inline detail fills the wide detail pane`，需更新断言。列为待确认项。
- 不新增字体与阴影；中性表面、描边与危险色集中定义在 `PaperPalette`（`app_style.dart`），强调色按主题种子生成；页面内不再写固定色值（去掉硬编码菜单底色）；分区标题、留白、分隔线使用统一 token。
- 压缩/合并现有冗余：去掉顶层重复的 WebDAV QR 两行（移入子页）；把 `Home settings` 弹窗并入 Customize home 页；`_SettingPartTitle` 等私有壳替换为公共 `SettingsSection`。

### 4.9 文案与翻译

- 修正 `Reading` = “阅读中” → “阅读”；补 `Debug`/新分类的 zh_CN、zh_TW；统一 `Explore` 译法（建议“浏览”或“探索”，zh_CN 与 zh_TW 一致）；`Webdav` → `WebDAV`；补全 `Server Name Indication`、`None`、`JS Evaluator`、`Run`、`Result` 等未翻译 key。
- 规则：行标题与子页标题共用同一 key；英文原文为 key；`zh_CN` 完整；`zh_TW` 缺条目回落英文（遵守 AGENTS.md）。设置相关 key 可加一条覆盖测试（注册表里每个 titleKey/subtitleKey/helpKey 必须在 `translation.json` 存在且 zh_CN 非空）。

### 4.10 平台与清理

- 清理设置页内残留的 `App.isLinux` / `App.isIOS` 分支（平台目录已移除）；平台差异只保留 Android vs Windows。
- Windows：QR 扫描隐藏；应用锁只按实际支持平台显示；键盘焦点/回车/Esc/方向键覆盖分类列表、行操作、子页返回。
- Android：系统返回逐层退详情栈；预测性返回沿用现有 `PopScope` 语义；窄屏保留单页推入。

## 5. 分阶段实施计划

每阶段可独立提交、可回退；阶段 1 之前先跑一次 Windows 性能基线。

| 阶段 | 内容 | 主要文件 | 完成标志 |
| --- | --- | --- | --- |
| 0. 基线与护栏 | 跑 `pwsh tool/test_performance_windows.ps1` 记录基线；列出所有设置 key 与注册表覆盖清单；明确不迁移 key；补类别翻译修正 | `doc/`、`assets/translation.json` | 基线存档；翻译修正通过 analyze/test |
| 1. 统一组件与逻辑（分类不变） | 新建公开组件库与 `SettingBinding` / 作用域解析；替换所有 `_SwitchSetting`/`SelectSetting`/`_SliderSetting`/`_CallbackSetting`/`_PopupWindowSetting`/`_SettingPartTitle`；统一选择器、帮助、确认框、48px 命中区、主题色；修 7 个作用域读取、`saveData` 缺失、依赖可见性、dispose 落盘；去掉硬编码菜单色 | `lib/components/settings/*`、`lib/pages/settings/*`、`appdata.dart` 少量读取修正 | 现有设置测试通过；新增保存/确认/作用域测试；UI 一致性清单关闭 |
| 2. 注册表与信息架构迁移 | 建注册表与稳定 id；实现 9 个分类与分区；按 3.2 逐项搬移；`initialPage` → `initialCategory`；更新测试索引；修 `Reading`/`Debug`/`Explore` 等文案；`autoUpdateComicSources` 新增设置行；清理 `App.isLinux/isIOS` | `lib/pages/settings/settings_registry.dart`、各分类文件、`settings_page.dart`、`translation.json` | 所有 key 仍可读写；注册表覆盖测试通过；分类/行映射表逐项核对；旧分类入口不再存在 |
| 3. 子页与导航统一 | 设置详情栈支持嵌套 `AdaptiveDetailItem`；`_PopupWindowSetting` 等改为栈内子页；HomeLayout 去弹窗；WebDAV 去顶层重复 QR；Proxy/DNS/Custom Image Processing 叶子页；日志/JS 求值器叶子页；统一返回与宽度保持 | `settings_page.dart`、`setting_components.dart`、`network.dart`、`app.dart`、`reader.dart`、`home_layout_page.dart` | 4–5 层路径清零；窄屏返回 / 宽屏子页 / resize 保留状态测试通过 |
| 4. 搜索、重置与折叠 | 注册表驱动搜索（含同义词、面包屑、跳转高亮、Ctrl/Cmd+F）；默认值来源与行级/全局恢复默认；阅读页“高级”折叠；可选内容宽度上限 | 新建搜索组件、`settings_registry.dart`、`appdata.dart`、`setting_components` | 搜索/重置/折叠测试通过；性能与无障碍检查通过 |
| 5. 收尾与验证 | 翻译完整性测试；无障碍/键盘/RTL/文字缩放检查；全量 analyze/format/test；Windows 性能复测对比 | 全局 | 验收清单全部通过；性能无回归 |

建议提交粒度：阶段 1、2、3 各自独立；阶段 4 的搜索与重置可拆两条提交。

## 6. 验收与测试

### 6.1 需要更新/新增的测试

现有测试中会因分类索引或宽度断言变化而需调整：

- `test/settings_layout_test.dart`：`initialPage: 6` 改为稳定 id；分类名随新 IA 更新；若采纳内容宽度上限，`inline detail fills the wide detail pane` 改为断言限宽后的内容宽度与居中位置；其余“同一 detail element 跨 resize / 窄屏返回 / 分类滚动位置”保持不变。
- `test/reader_settings_test.dart`、`test/network_settings_test.dart`、`test/about_settings_test.dart`、`test/comic_source_settings_test.dart`、`test/search_settings_dialog_test.dart`：随行组件公开化/位置调整更新 import 与查找方式，行为断言保留。
- `test/settings_slider_commit_test.dart`：保持“拖动不改值、松手提交一次”。

新增测试：

- 注册表覆盖：每个持久化设置 key 至少且仅映射一次；默认值与 `Settings._data` 一致；分类/分区 id 唯一；行标题 key 都能翻译。
- 作用域：7 个 key 的 comic/device 覆盖读取生效；作用域切换/重置会 `saveData`；设备/漫画清理按钮有确认。
- 子页导航：窄屏进出子页与系统返回；宽屏子页在右侧打开且有返回；720/696 跨阈值保留子页栈；4 层路径不存在。
- 保存模型：列表编辑逐操作保存；多字段表单未保存不落盘；表单保存后副作用触发；不再依赖 dispose。
- 搜索：标题/同义词/面包屑/当前值匹配；隐藏项不出现；跳转分类并滚动高亮；无结果提示；Ctrl/Cmd+F。
- 确认与破坏性：每个破坏性动作先弹确认，取消不改值；确认后执行。
- 翻译：设置注册表引用的所有 key 在 `translation.json` 存在且 zh_CN 非空；新分类 zh_TW 缺省回落英文。
- 无障碍：行可点区域 ≥48；Switch 语义；键盘 Enter/Space/Escape；文字缩放 2.0 无溢出。

### 6.2 手动验收矩阵

- 宽度：360 / 500 / 696 / 720 / 900 / 1100 / 1600；Windows 500×600 与 1280×720；移动横屏。
- 每个分类：进入、切换、返回、缩放跨 720 保持选中与子页；宽屏子页返回；窄屏系统返回。
- 阅读：全局 / 本设备 / 本漫画三种作用域切换与覆盖清理；7 个修复 key 的覆盖实际作用到阅读器。
- 保存：WebDAV/代理/DNS/图像处理显式保存；退出未保存有确认；列表编辑即时生效。
- 破坏性：清缓存、删失效收藏、导入/迁移、开启忽略证书均确认并正确反馈。
- 搜索：中文与英文关键词、同义词、隐藏项、桌面快捷键、跳转高亮。
- 平台：Windows 无 QR 扫描入口；Android 系统返回与音量键/方向/应用锁项正常；无 Linux/iOS 残留入口。

### 6.3 命令（按仓库约定）

```text
fvm flutter analyze
fvm dart format --output=none --set-exit-if-changed <改到的文件>
fvm flutter test test/settings_layout_test.dart test/reader_settings_test.dart test/network_settings_test.dart test/settings_slider_commit_test.dart test/about_settings_test.dart
pwsh tool/test_performance_windows.ps1
git diff --check
```

动手前与阶段 5 各跑一次性能脚本，对比 `.dart_tool/performance-audit/`；新滚动列表全部接 `SmoothScrollProvider`（`SmoothCustomScrollView` 自带，设置内新子页如用 ListView/GridView 必须包）。

## 7. 风险与取舍

- **不改 key = 零迁移**：这是本方案最大的确定性来源。分类、分区、组件、导航全部是表现层；备份/sync/旧版本继续读写同一批 key。代价是 `SettingsPage.initialPage` 与测试需改，且历史 key 名里不直观的（如 `readerMode`）保留原样。
- **一次改动面较大**：建议按阶段落地，阶段 1 先把组件和逻辑统一但不移动分类，便于审阅；阶段 2 再做 IA 迁移。阶段 1 的视觉变化（统一行/分区/选择器）本身即可独立交付。
- **可见性规则取舍**：平台不支持隐藏、模式相关隐藏、父开关禁用带原因——三类并存，但按注册表统一声明，避免每个页面各写一套。
- **内容宽度上限**：限宽更符合桌面规范，但会改现有“铺满详情面板”的测试断言；建议 960px，待确认。
- **搜索成本**：注册表索引是内存中的字符串匹配，约 90 项，不构成性能风险；需注意只在打开搜索时构建索引、结果列表复用现有滚动组件。
- **“高级”是否藏起来**：直接可见最利于发现；若要更克制，可放 About 长按或构建选项，但会制造新的“藏起来”。本方案先保持可见并列为待确认。
- **保留所有现有设置**：本方案不删除任何用户设置，只搬移与重组；个别描述性文案和分区标题会改，key 不动。
- **不动响应式与动效决策**：三档宽度、52px 头部、`AppMotion` 三档时长、reduce-motion、跨阈值零动画全部沿用；设置内新增交互只使用现有 token。

## 8. 待你确认的问题

1. **顶层分类与命名**：是否接受 9 个分类 `阅读 / 外观 / 浏览与搜索 / 收藏 / 本地与下载 / 备份与同步 / 网络与安全 / 高级 / 关于` 及这个顺序？可选调整：
   - 是否把“收藏”并入“浏览与搜索”（合并后顶层 8 个）；
   - “浏览与搜索”是否改叫“探索与搜索”/“发现”；
   - 应用锁放在“网络与安全 › 安全”是否可接受（也可单开“隐私与安全”）。
2. **搜索是否本批做**：方案把它放在阶段 4；鉴于设置约 90 项且多处隐藏，建议本批一起做；若想先只做 IA 与组件，可拆出后续。
3. **宽屏内容宽度**：是否把设置详情限宽（建议 960px 居中），还是保持现在铺满右侧面板？
4. **“高级”可见性**：保持顶层可见，还是像开发者选项一样收进“关于”长按 / 构建开关？
5. **重置默认**：是否本批加入行级“恢复默认”与全局“恢复默认设置”（需要默认值注册表与确认流程），还是只做分类迁移、后续再加？
6. **`autoUpdateComicSources` 的归属**：按方案在“浏览与搜索”增加设置行，漫画源页保留现场开关（同一 key、两入口）；还是只在漫画源页保留、设置页只放“漫画源管理”入口？
7. **是否把历史/搜索历史清理放进设置**：当前按调研保持留在 History / Search 页；若你希望设置页提供统一入口，可放进“本地与下载 › 维护”并确认。
8. **视觉细节**：分区标题是否沿用现在 `_SettingPartTitle` 的“图标 + 18px 标题 + 底边”风格作为统一规范（只补到所有分类），还是改成更轻的纯文字分组标题？

## 9. 调研来源（节选）

- Apple HIG — Settings：https://developer.apple.com/design/human-interface-guidelines/settings
- Android Developers — Settings design patterns：https://developer.android.com/design/ui/mobile/guides/patterns/settings
- AOSP — Settings guidelines：https://source.android.com/docs/core/settings/settings-guidelines
- Material Design — Settings：https://m1.material.io/patterns/settings.html
- Microsoft Learn — Guidelines for app settings：https://learn.microsoft.com/en-us/windows/apps/design/app-settings/guidelines-for-app-settings
- NN/g — Progressive Disclosure：https://www.nngroup.com/articles/progressive-disclosure/
- NN/g — 5 Tips for Avoiding Confusing Category Names：https://www.nngroup.com/articles/category-names-suck/
- TTC Labs — Privacy settings naming & organization：https://www.ttclabs.net/research/how-to-make-privacy-settings-easier-to-find-using-better-names-and-organization
- LINE Engineering — Settings search：https://engineering.linecorp.com/en/blog/how-we-added-settings-searching-to-the-line-app/
- Mihon settings（Reader / Appearance / Downloads / Data and storage / Advanced / Search）：https://github.com/mihonapp/mihon/tree/main/app/src/main/java/eu/kanade/presentation/more/settings/screen
- Kotatsu settings：https://github.com/KotatsuApp/Kotatsu/blob/devel/app/src/main/res/xml/pref_root.xml
- Suwayomi-WebUI settings：https://github.com/Suwayomi/Suwayomi-WebUI/blob/master/src/features/settings/screens/Settings.tsx
- 本仓库：`lib/pages/settings/*`、`lib/components/adaptive_split_view.dart`、`lib/foundation/appdata.dart`、`lib/foundation/app_layout.dart`、`lib/foundation/motion.dart`、`doc/ui-responsive-plan.md`、`doc/ui-performance-plan.md`、`test/settings_layout_test.dart` 等。
