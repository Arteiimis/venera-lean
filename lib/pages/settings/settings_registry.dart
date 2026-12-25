part of 'settings_page.dart';

class SettingsEntrySpec {
  const SettingsEntrySpec({
    required this.id,
    required this.titleKey,
    this.subtitleKey,
    this.helpKey,
    this.settingKey,
    this.keywords = const [],
    this.valueLabels = const {},
    this.visible,
    this.searchVisible,
  });

  final String id;
  final String titleKey;
  final String? subtitleKey;
  final String? helpKey;
  final String? settingKey;
  final List<String> keywords;
  final Map<String, String> valueLabels;
  final bool Function()? visible;
  final bool Function()? searchVisible;

  String? currentValueLabel({bool readerScoped = false}) {
    final key = settingKey;
    if (key == null) return null;
    final value = readerScoped
        ? appdata.settings.getDeviceReaderSetting(key)
        : appdata.settings[key];
    if (value == null) return null;
    if (value is bool) return (value ? 'On' : 'Off').tl;
    if (value is String) {
      final labelKey = valueLabels[value];
      return labelKey == null ? value : labelKey.tl;
    }
    if (value is num) {
      final labelKey = valueLabels['$value'];
      return labelKey == null ? value.toString() : labelKey.tl;
    }
    return null;
  }
}

class SettingsSectionSpec {
  const SettingsSectionSpec({
    required this.id,
    required this.titleKey,
    required this.entries,
    this.icon,
    this.collapsible = false,
    this.initiallyExpanded = true,
    this.showHeader = true,
  });

  final String id;
  final String titleKey;
  final IconData? icon;
  final List<SettingsEntrySpec> entries;
  final bool collapsible;
  final bool initiallyExpanded;
  final bool showHeader;
}

class SettingsCategorySpec {
  const SettingsCategorySpec({
    required this.id,
    required this.titleKey,
    required this.icon,
    required this.sections,
  });

  final String id;
  final String titleKey;
  final IconData icon;
  final List<SettingsSectionSpec> sections;

  Iterable<SettingsEntrySpec> get entries =>
      sections.expand((section) => section.entries);
}

class SettingsSearchResult {
  const SettingsSearchResult({
    required this.category,
    required this.section,
    required this.entry,
    required this.score,
  });

  final SettingsCategorySpec category;
  final SettingsSectionSpec section;
  final SettingsEntrySpec entry;
  final int score;
}

abstract final class SettingsRegistry {
  static const _readerModeLabels = {
    'galleryLeftToRight': 'Gallery (Left to Right)',
    'galleryRightToLeft': 'Gallery (Right to Left)',
    'galleryTopToBottom': 'Gallery (Top to Bottom)',
    'continuousLeftToRight': 'Continuous (Left to Right)',
    'continuousRightToLeft': 'Continuous (Right to Left)',
    'continuousTopToBottom': 'Continuous (Top to Bottom)',
  };

  static final List<SettingsCategorySpec> categories = [
    _reading,
    _appearance,
    _browse,
    _favorites,
    _storage,
    _backup,
    _network,
    _advanced,
    _about,
  ];

  static final Map<String, SettingsCategorySpec> categoryById = {
    for (final category in categories) category.id: category,
  };

  static final Map<String, SettingsEntrySpec> entryById = {
    for (final category in categories)
      for (final entry in category.entries) entry.id: entry,
  };

  static Iterable<SettingsEntrySpec> get allEntries => entryById.values;

  static List<SettingsSearchResult> search(String query, {int limit = 20}) {
    final tokens = query
        .toLowerCase()
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return const [];
    final results = <SettingsSearchResult>[];
    for (final category in categories) {
      final categoryTitle = category.titleKey.tl.toLowerCase();
      final rawCategory = category.titleKey.toLowerCase();
      for (final section in category.sections) {
        final sectionTitle = section.titleKey.tl.toLowerCase();
        final rawSection = section.titleKey.toLowerCase();
        for (final entry in section.entries) {
          if (!(entry.visible?.call() ?? true)) continue;
          if (!(entry.searchVisible?.call() ?? true)) continue;
          final title = entry.titleKey.tl.toLowerCase();
          final rawTitle = entry.titleKey.toLowerCase();
          final subtitle = entry.subtitleKey?.tl.toLowerCase() ?? '';
          final rawSubtitle = entry.subtitleKey?.toLowerCase() ?? '';
          final help = entry.helpKey?.tl.toLowerCase() ?? '';
          final rawHelp = entry.helpKey?.toLowerCase() ?? '';
          final keywords = [
            for (final keyword in entry.keywords) keyword.toLowerCase(),
          ];
          final haystack = [
            title,
            rawTitle,
            subtitle,
            rawSubtitle,
            help,
            rawHelp,
            categoryTitle,
            rawCategory,
            sectionTitle,
            rawSection,
            entry.settingKey?.toLowerCase() ?? '',
            ...keywords,
          ].join('\n');
          if (!tokens.every(haystack.contains)) continue;
          var score = 0;
          for (final token in tokens) {
            if (title == token) {
              score += 100;
            } else if (title.startsWith(token)) {
              score += 70;
            } else if (title.contains(token)) {
              score += 50;
            } else if (keywords.any((keyword) => keyword.contains(token))) {
              score += 30;
            } else if (subtitle.contains(token) || help.contains(token)) {
              score += 20;
            } else if (sectionTitle.contains(token) ||
                categoryTitle.contains(token)) {
              score += 10;
            } else {
              score += 5;
            }
          }
          results.add(
            SettingsSearchResult(
              category: category,
              section: section,
              entry: entry,
              score: score,
            ),
          );
        }
      }
    }
    results.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.entry.titleKey.compareTo(b.entry.titleKey);
    });
    return results.take(limit).toList();
  }

  static const _userContentKeys = {
    'explore_pages',
    'categories',
    'favorites',
    'searchSources',
    'blockedWords',
    'blockedCommentWords',
  };

  static List<String> get resettableSettingKeys => [
    for (final entry in allEntries)
      if (entry.settingKey != null &&
          Settings.hasDefault(entry.settingKey!) &&
          !_userContentKeys.contains(entry.settingKey))
        entry.settingKey!,
    'customImageProcessing',
    'proxy',
    'enableDnsOverrides',
    'dnsOverrides',
    'sni',
    'disableSyncFields',
  ];

  static const _reading = SettingsCategorySpec(
    id: 'reading',
    titleKey: 'Reading',
    icon: Icons.book,
    sections: [
      SettingsSectionSpec(
        id: 'reading.modeLayout',
        titleKey: 'Reading mode & layout',
        icon: Icons.auto_stories_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'reading.mode',
            titleKey: 'Reading mode',
            settingKey: 'readerMode',
            keywords: [
              'reader mode',
              'gallery',
              'continuous',
              'webtoon',
              'long strip',
              '阅读模式',
              '翻页方式',
              '条漫',
              '画廊',
              '连续',
            ],
            valueLabels: _readerModeLabels,
          ),
          SettingsEntrySpec(
            id: 'reading.twoPageSpread',
            titleKey: 'Two-page spread',
            subtitleKey:
                'Show two pages side by side in portrait and landscape',
            settingKey: 'readerTwoPageSpread',
            searchVisible: _twoPageSpreadSearchVisible,
            keywords: ['double page', 'spread', '双页', '跨页'],
          ),
          SettingsEntrySpec(
            id: 'reading.screenPicLandscape',
            titleKey:
                'The number of pic in screen for landscape (Only Gallery Mode)',
            settingKey: 'readerScreenPicNumberForLandscape',
            searchVisible: _screenPicSearchVisible,
            keywords: ['landscape', 'columns', '横屏', '每屏', '图片数'],
          ),
          SettingsEntrySpec(
            id: 'reading.screenPicPortrait',
            titleKey:
                'The number of pic in screen for portrait (Only Gallery Mode)',
            settingKey: 'readerScreenPicNumberForPortrait',
            searchVisible: _screenPicSearchVisible,
            keywords: ['portrait', 'columns', '竖屏', '每屏', '图片数'],
          ),
          SettingsEntrySpec(
            id: 'reading.singleFirstPage',
            titleKey: 'Show single image on first page',
            settingKey: 'showSingleImageOnFirstPage',
            searchVisible: _singleFirstPageSearchVisible,
            keywords: ['first page', 'cover', '扉页', '第一页', '单图'],
          ),
          SettingsEntrySpec(
            id: 'reading.waterfall',
            titleKey: 'Waterfall reading (across chapters)',
            subtitleKey:
                'Automatically connect chapters in vertical continuous mode',
            settingKey: 'readerWaterfall',
            keywords: ['waterfall', 'webtoon', 'long strip', '瀑布流', '条漫', '跨章'],
          ),
          SettingsEntrySpec(
            id: 'reading.limitWidth',
            titleKey: 'Limit image width',
            subtitleKey: 'When using Continuous(Top to Bottom) mode',
            settingKey: 'limitImageWidth',
            keywords: ['width', 'scale', 'width limit', '宽度', '缩放'],
          ),
          SettingsEntrySpec(
            id: 'reading.scrollSpeed',
            titleKey: 'Mouse scroll speed',
            settingKey: 'readerScrollSpeed',
            searchVisible: _scrollSpeedSearchVisible,
            keywords: ['scroll', 'wheel', '滚动', '滚轮', '速度'],
          ),
          SettingsEntrySpec(
            id: 'reading.autoTurnInterval',
            titleKey: 'Auto page turning interval',
            settingKey: 'autoPageTurningInterval',
            keywords: ['auto turn', 'interval', '自动翻页', '间隔'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'reading.gestures',
        titleKey: 'Page turning & gestures',
        icon: Icons.touch_app_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'reading.tapToTurn',
            titleKey: 'Tap to turn Pages',
            settingKey: 'enableTapToTurnPages',
            keywords: ['tap', 'click', '点击', '翻页'],
          ),
          SettingsEntrySpec(
            id: 'reading.reverseTap',
            titleKey: 'Reverse tap to turn Pages',
            settingKey: 'reverseTapToTurnPages',
            keywords: ['reverse', 'tap', '反向', '点击'],
          ),
          SettingsEntrySpec(
            id: 'reading.doubleTapZoom',
            titleKey: 'Double tap to zoom',
            settingKey: 'enableDoubleTapToZoom',
            keywords: ['double tap', 'zoom', '双击', '缩放'],
          ),
          SettingsEntrySpec(
            id: 'reading.longPressZoom',
            titleKey: 'Long press to zoom',
            settingKey: 'enableLongPressToZoom',
            keywords: ['long press', 'zoom', '长按', '缩放'],
          ),
          SettingsEntrySpec(
            id: 'reading.longPressZoomPosition',
            titleKey: 'Long press zoom position',
            settingKey: 'longPressZoomPosition',
            keywords: ['long press', 'zoom', 'position', '长按', '缩放', '位置'],
            valueLabels: {'press': 'Press position', 'center': 'Screen center'},
          ),
          SettingsEntrySpec(
            id: 'reading.volumeKeys',
            titleKey: 'Turn page by volume keys',
            settingKey: 'enableTurnPageByVolumeKey',
            visible: _isAndroid,
            keywords: ['volume', 'key', '音量键', '按键'],
          ),
          SettingsEntrySpec(
            id: 'reading.quickCollect',
            titleKey: 'Quick collect image',
            settingKey: 'quickCollectImage',
            helpKey:
                'On the image browsing page, you can quickly collect images by sliding horizontally or vertically according to your reading mode',
            keywords: ['collect', 'favorite', 'image', '收藏', '图片', '快捷'],
            valueLabels: {
              'No': 'Not enable',
              'DoubleTap': 'Double Tap',
              'Swipe': 'Swipe',
            },
          ),
          SettingsEntrySpec(
            id: 'reading.orientationBehavior',
            titleKey: 'Reader screen orientation behavior',
            settingKey: 'readerOrientationBehavior',
            visible: _isAndroid,
            helpKey:
                'Except for keeping rotation after exit, all modes restore the screen orientation from before entering the reader when leaving.',
            keywords: [
              'orientation',
              'rotation',
              'landscape',
              '方向',
              '旋转',
              '横屏',
            ],
            valueLabels: {
              'keepAfterExit': 'Keep rotation after leaving reader',
              'sessionOnly': 'Restore pre-rotation state after leaving reader',
              'rememberGlobally': 'Remember for all comics',
              'rememberPerComic': 'Remember separately for each comic',
            },
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'reading.display',
        titleKey: 'Display',
        icon: Icons.brightness_6_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'reading.background',
            titleKey: 'Reader background',
            settingKey: 'readerBackground',
            keywords: ['background', 'color', '背景', '底色'],
            valueLabels: {
              'theme': 'Theme',
              'white': 'White',
              'gray': 'Gray',
              'black': 'Black',
              'sepia': 'Sepia',
            },
          ),
          SettingsEntrySpec(
            id: 'reading.nightMode',
            titleKey: 'Night mode',
            settingKey: 'readerNightMode',
            keywords: ['night', 'dark', 'warm', '夜间', '护眼', '深色'],
            valueLabels: {
              'none': 'Off',
              'warm': 'Warm',
              'dark': 'Dark',
              'red': 'Red',
            },
          ),
          SettingsEntrySpec(
            id: 'reading.nightModeIntensity',
            titleKey: 'Night mode intensity',
            settingKey: 'readerNightModeIntensity',
            searchVisible: _nightModeIntensitySearchVisible,
            keywords: ['night', 'intensity', 'brightness', '夜间', '亮度', '强度'],
          ),
          SettingsEntrySpec(
            id: 'reading.pageAnimation',
            titleKey: 'Page animation',
            settingKey: 'enablePageAnimation',
            keywords: ['animation', 'transition', '动画', '翻页动画'],
          ),
          SettingsEntrySpec(
            id: 'reading.whiteFlash',
            titleKey: 'Flash white screen on page turn',
            subtitleKey: 'Useful for reducing ghosting on e-ink screens.',
            settingKey: 'flashWhiteScreenOnPageTurn',
            keywords: [
              'e-ink',
              'kindle',
              'ghosting',
              'refresh',
              '墨水屏',
              '残影',
              '刷新',
            ],
          ),
          SettingsEntrySpec(
            id: 'reading.whiteFlashSync',
            titleKey: 'Sync white flash setting with WebDAV',
            subtitleKey:
                'Turn off to keep this e-ink preference local to this device.',
            keywords: ['webdav', 'sync', 'e-ink', '同步', '墨水屏'],
          ),
          SettingsEntrySpec(
            id: 'reading.pageNumber',
            titleKey: 'Show Page Number',
            settingKey: 'showPageNumberInReader',
            keywords: ['page number', 'indicator', '页码'],
          ),
          SettingsEntrySpec(
            id: 'reading.clockBattery',
            titleKey: 'Display time & battery info in reader',
            settingKey: 'enableClockAndBatteryInfoInReader',
            keywords: ['clock', 'time', 'battery', '时间', '电量', '状态'],
          ),
          SettingsEntrySpec(
            id: 'reading.statusBar',
            titleKey: 'Show system status bar',
            settingKey: 'showSystemStatusBar',
            keywords: ['status bar', 'fullscreen', '状态栏', '全屏'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'reading.chapters',
        titleKey: 'Chapters & comments',
        icon: Icons.list_alt_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'reading.chapterComments',
            titleKey: 'Show Chapter Comments',
            settingKey: 'showChapterComments',
            keywords: ['comments', 'chapter', '评论', '章节'],
          ),
          SettingsEntrySpec(
            id: 'reading.chapterCommentsAtEnd',
            titleKey: 'Show Comments at Chapter End',
            settingKey: 'showChapterCommentsAtEnd',
            searchVisible: _chapterCommentsAtEndSearchVisible,
            keywords: ['comments', 'end', '评论', '章末'],
          ),
          SettingsEntrySpec(
            id: 'reading.hideDuplicateChapters',
            titleKey: 'Hide Duplicate Chapters',
            settingKey: 'hideDuplicateChapters',
            keywords: ['duplicate', 'chapter', '重复', '章节', '去重'],
          ),
          SettingsEntrySpec(
            id: 'reading.removeReadLaterOnComplete',
            titleKey: 'Remove from Read Later when complete',
            settingKey: 'removeReadLaterOnComplete',
            keywords: ['read later', 'complete', '稍后读', '读完'],
          ),
          SettingsEntrySpec(
            id: 'reading.reverseChapterOrder',
            titleKey: 'Reverse default chapter order',
            settingKey: 'reverseChapterOrder',
            keywords: ['chapter order', 'reverse', '章节顺序', '倒序'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'reading.advanced',
        titleKey: 'Advanced',
        icon: Icons.tune,
        collapsible: true,
        initiallyExpanded: false,
        entries: [
          SettingsEntrySpec(
            id: 'reading.preloadImages',
            titleKey: 'Number of images preloaded',
            settingKey: 'preloadImageCount',
            keywords: ['preload', 'prefetch', 'cache', '预加载', '缓存'],
          ),
          SettingsEntrySpec(
            id: 'reading.customImageProcessing',
            titleKey: 'Custom Image Processing',
            settingKey: 'enableCustomImageProcessing',
            keywords: [
              'image processing',
              'javascript',
              'script',
              '图片处理',
              '脚本',
            ],
          ),
        ],
      ),
    ],
  );

  static const _appearance = SettingsCategorySpec(
    id: 'appearance',
    titleKey: 'Appearance',
    icon: Icons.color_lens,
    sections: [
      SettingsSectionSpec(
        id: 'appearance.theme',
        titleKey: 'Theme & color',
        icon: Icons.palette_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'appearance.themeMode',
            titleKey: 'Theme Mode',
            settingKey: 'theme_mode',
            keywords: [
              'theme',
              'dark',
              'light',
              'amoled',
              '主题',
              '深色',
              '浅色',
              '夜间',
            ],
            valueLabels: {'system': 'System', 'light': 'Light', 'dark': 'Dark'},
          ),
          SettingsEntrySpec(
            id: 'appearance.themeColor',
            titleKey: 'Theme Color',
            settingKey: 'color',
            keywords: ['color', 'accent', 'palette', '主题色', '配色', '颜色'],
            valueLabels: {
              'system': 'System',
              'red': 'Red',
              'pink': 'Pink',
              'purple': 'Purple',
              'deepPurple': 'Deep purple',
              'indigo': 'Indigo',
              'blue': 'Blue',
              'lightBlue': 'Light blue',
              'cyan': 'Cyan',
              'teal': 'Teal',
              'green': 'Green',
              'lightGreen': 'Light green',
              'lime': 'Lime',
              'yellow': 'Yellow',
              'amber': 'Amber',
              'orange': 'Orange',
              'deepOrange': 'Deep orange',
              'brown': 'Brown',
              'blueGrey': 'Blue grey',
              'custom': 'Custom',
            },
          ),
          SettingsEntrySpec(
            id: 'appearance.customThemeColor',
            titleKey: 'Custom theme color',
            settingKey: 'customThemeColor',
            keywords: ['custom color', 'color picker', '自定义主题色', '取色'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'appearance.home',
        titleKey: 'Home & startup',
        icon: Icons.home_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'appearance.homeLayout',
            titleKey: 'Customize home',
            settingKey: 'homeLayout',
            keywords: ['home', 'layout', 'modules', '首页', '布局', '自定义'],
          ),
          SettingsEntrySpec(
            id: 'appearance.initialPage',
            titleKey: 'Initial Page',
            settingKey: 'initialPage',
            keywords: ['startup', 'launch', 'start page', '启动', '首页', '起始页'],
            valueLabels: {
              '0': 'Home Page',
              '1': 'Favorites Page',
              '2': 'Explore Page',
              '3': 'Categories Page',
            },
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'appearance.cards',
        titleKey: 'Cards & lists',
        icon: Icons.grid_view_rounded,
        entries: [
          SettingsEntrySpec(
            id: 'appearance.comicDisplayMode',
            titleKey: 'Display mode of comic tile',
            settingKey: 'comicDisplayMode',
            keywords: ['tile', 'card', 'brief', 'detailed', '卡片', '封面', '列表'],
            valueLabels: {'detailed': 'Detailed', 'brief': 'Brief'},
          ),
          SettingsEntrySpec(
            id: 'appearance.comicTileScale',
            titleKey: 'Size of comic tile',
            settingKey: 'comicTileScale',
            keywords: ['tile', 'size', 'scale', '卡片', '尺寸', '缩放'],
          ),
          SettingsEntrySpec(
            id: 'appearance.comicListDisplayMode',
            titleKey: 'Display mode of comic list',
            settingKey: 'comicListDisplayMode',
            keywords: ['list', 'paging', 'continuous', '列表', '分页', '连续'],
            valueLabels: {'paging': 'Paging', 'Continuous': 'Continuous'},
          ),
          SettingsEntrySpec(
            id: 'appearance.favoriteStatusOnTile',
            titleKey: 'Show favorite status on comic tile',
            settingKey: 'showFavoriteStatusOnTile',
            keywords: ['favorite', 'badge', 'tile', '收藏状态', '角标'],
          ),
          SettingsEntrySpec(
            id: 'appearance.onlineFavoriteStatusOnTile',
            titleKey: 'Show online favorite status on comic tile',
            settingKey: 'showOnlineFavoriteStatusOnTile',
            keywords: ['favorite', 'online', 'badge', 'tile', '网络收藏', '角标'],
          ),
          SettingsEntrySpec(
            id: 'appearance.historyStatusOnTile',
            titleKey: 'Show history on comic tile',
            settingKey: 'showHistoryStatusOnTile',
            keywords: ['history', 'read', 'badge', 'tile', '历史', '已读', '角标'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'appearance.sidebar',
        titleKey: 'Sidebar',
        icon: Icons.view_sidebar_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'appearance.collapseMainSidebar',
            titleKey: 'Collapse main sidebar',
            subtitleKey: 'Use the icon rail on wide screens',
            settingKey: Appdata.mainSidebarCollapsedSettingKey,
            keywords: ['sidebar', 'rail', 'collapse', '侧栏', '收起'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'appearance.languageText',
        titleKey: 'Language & text',
        icon: Icons.translate,
        entries: [
          SettingsEntrySpec(
            id: 'appearance.language',
            titleKey: 'Language',
            settingKey: 'language',
            keywords: ['language', 'locale', '语言', '中文', 'english'],
            valueLabels: {
              'system': 'System',
              'zh-CN': '简体中文',
              'zh-TW': '繁體中文',
              'en-US': 'English',
            },
          ),
          SettingsEntrySpec(
            id: 'appearance.convertTraditional',
            titleKey: 'Convert Traditional Chinese to Simplified',
            settingKey: 'convertTraditionalToSimplified',
            keywords: [
              'chinese',
              'traditional',
              'simplified',
              '繁体',
              '简体',
              '转换',
            ],
          ),
        ],
      ),
    ],
  );

  static const _browse = SettingsCategorySpec(
    id: 'browse',
    titleKey: 'Browse & Search',
    icon: Icons.explore,
    sections: [
      SettingsSectionSpec(
        id: 'browse.sources',
        titleKey: 'Sources & pages',
        icon: Icons.extension_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'browse.sourceManager',
            titleKey: 'Comic Source',
            keywords: [
              'source',
              'extension',
              'sources',
              'manage comic sources',
              'source manager',
              '书源',
              '图源',
              '漫画源',
              '管理',
              '管理漫画源',
            ],
          ),
          SettingsEntrySpec(
            id: 'browse.autoUpdateSources',
            titleKey: 'Automatically update comic sources',
            subtitleKey: 'Only update sources from their bound libraries',
            settingKey: 'autoUpdateComicSources',
            keywords: ['source', 'update', 'auto update', '书源', '图源', '更新'],
          ),
          SettingsEntrySpec(
            id: 'browse.explorePages',
            titleKey: 'Explore Pages',
            settingKey: 'explore_pages',
            keywords: ['explore', 'pages', '发现', '探索页', '页面'],
          ),
          SettingsEntrySpec(
            id: 'browse.categoryPages',
            titleKey: 'Category Pages',
            settingKey: 'categories',
            keywords: ['category', 'categories', '分类页'],
          ),
          SettingsEntrySpec(
            id: 'browse.favoritePages',
            titleKey: 'Network Favorite Pages',
            settingKey: 'favorites',
            keywords: ['favorite', 'network', 'pages', '网络收藏', '收藏页'],
          ),
          SettingsEntrySpec(
            id: 'browse.searchSources',
            titleKey: 'Search Sources',
            settingKey: 'searchSources',
            keywords: ['search', 'source', '搜索源', '搜索'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'browse.search',
        titleKey: 'Search',
        icon: Icons.search,
        entries: [
          SettingsEntrySpec(
            id: 'browse.defaultSearchTarget',
            titleKey: 'Default Search Target',
            settingKey: 'defaultSearchTarget',
            keywords: [
              'search',
              'target',
              'source',
              'aggregated',
              '搜索',
              '默认',
              '聚合',
            ],
          ),
          SettingsEntrySpec(
            id: 'browse.autoLanguageFilter',
            titleKey: 'Auto Language Filters',
            settingKey: 'autoAddLanguageFilter',
            keywords: ['language', 'filter', 'search', '语言', '筛选', '过滤'],
            valueLabels: {
              'none': 'None',
              'chinese': 'Chinese',
              'english': 'English',
              'japanese': 'Japanese',
            },
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'browse.filters',
        titleKey: 'Content filters',
        icon: Icons.filter_alt_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'browse.blockedWords',
            titleKey: 'Keyword blocking',
            settingKey: 'blockedWords',
            keywords: ['block', 'keyword', 'filter', '屏蔽', '关键词', '过滤'],
          ),
          SettingsEntrySpec(
            id: 'browse.blockedCommentWords',
            titleKey: 'Comment keyword blocking',
            settingKey: 'blockedCommentWords',
            keywords: ['block', 'comment', 'keyword', '屏蔽', '评论', '关键词'],
          ),
        ],
      ),
    ],
  );

  static const _favorites = SettingsCategorySpec(
    id: 'favorites',
    titleKey: 'Favorites',
    icon: Icons.collections_bookmark_rounded,
    sections: [
      SettingsSectionSpec(
        id: 'favorites.local',
        titleKey: 'Local favorites',
        icon: Icons.bookmark_outline,
        entries: [
          SettingsEntrySpec(
            id: 'favorites.localFirst',
            titleKey: 'Show local favorites before network favorites',
            settingKey: 'localFavoritesFirst',
            keywords: ['local', 'favorite', 'order', '本地收藏', '网络收藏', '顺序'],
          ),
          SettingsEntrySpec(
            id: 'favorites.autoClosePanel',
            titleKey: 'Auto close favorite panel after operation',
            settingKey: 'autoCloseFavoritePanel',
            keywords: ['favorite', 'panel', 'close', '收藏', '面板', '关闭'],
          ),
          SettingsEntrySpec(
            id: 'favorites.newFavoriteAddTo',
            titleKey: 'Add new favorite to',
            settingKey: 'newFavoriteAddTo',
            keywords: ['favorite', 'add', 'folder', '收藏', '添加', '位置'],
            valueLabels: {'start': 'Start', 'end': 'End'},
          ),
          SettingsEntrySpec(
            id: 'favorites.moveAfterRead',
            titleKey: 'Move favorite after reading',
            settingKey: 'moveFavoriteAfterRead',
            keywords: ['favorite', 'move', 'read', '收藏', '阅读后', '移动'],
            valueLabels: {'none': 'None', 'end': 'End', 'start': 'Start'},
          ),
          SettingsEntrySpec(
            id: 'favorites.quickFavorite',
            titleKey: 'Quick Favorite',
            settingKey: 'quickFavorite',
            helpKey:
                'Long press on the favorite button to quickly add to this folder',
            keywords: ['quick', 'favorite', 'folder', '快捷', '收藏', '文件夹'],
          ),
          SettingsEntrySpec(
            id: 'favorites.onClick',
            titleKey: 'Click favorite',
            settingKey: 'onClickFavorite',
            keywords: ['favorite', 'click', '收藏', '点击'],
            valueLabels: {'viewDetail': 'View Detail', 'read': 'Read'},
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'favorites.maintenance',
        titleKey: 'Maintenance',
        icon: Icons.build_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'favorites.deleteInvalid',
            titleKey: 'Delete all unavailable local favorite items',
            keywords: [
              'favorite',
              'delete',
              'invalid',
              'unavailable',
              '收藏',
              '删除',
              '失效',
            ],
          ),
        ],
      ),
    ],
  );

  static const _storage = SettingsCategorySpec(
    id: 'storage',
    titleKey: 'Local & Downloads',
    icon: Icons.download_rounded,
    sections: [
      SettingsSectionSpec(
        id: 'storage.local',
        titleKey: 'Local comics',
        icon: Icons.folder_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'storage.localPath',
            titleKey: 'Storage Path for local comics',
            keywords: ['storage', 'path', 'local', 'folder', '存储', '路径', '本地'],
          ),
          SettingsEntrySpec(
            id: 'storage.setLocalPath',
            titleKey: 'Set New Storage Path',
            subtitleKey:
                'Choose an empty folder. Finish or cancel queued downloads before moving.',
            keywords: ['storage', 'path', 'move', '存储', '路径', '迁移'],
          ),
          SettingsEntrySpec(
            id: 'storage.refreshLibrary',
            titleKey: 'Refresh local library',
            keywords: [
              'refresh',
              'rescan',
              'local',
              'library',
              '刷新',
              '本地库',
              '扫描',
            ],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'storage.limits',
        titleKey: 'Cache & extraction limits',
        icon: Icons.sd_storage_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'storage.cacheSize',
            titleKey: 'Cache Size',
            keywords: ['cache', 'usage', 'size', '缓存', '大小', '占用'],
          ),
          SettingsEntrySpec(
            id: 'storage.cacheRetention',
            titleKey: 'Keep unused cache',
            helpKey:
                'Remove cached images after this many days without use. Opening an image restarts the timer. Downloaded and local comics are kept. Never disables age-based cleanup; the cache size limit still applies.',
            settingKey: 'cacheRetentionDays',
            keywords: [
              'cache',
              'retention',
              'days',
              'expire',
              '缓存',
              '保留',
              '过期',
              '清理',
            ],
            valueLabels: {
              '0': 'Never',
              '1': '1 day',
              '3': '3 days',
              '7': '7 days',
              '30': '30 days',
            },
          ),
          SettingsEntrySpec(
            id: 'storage.cacheLimit',
            titleKey: 'Cache Limit',
            settingKey: 'cacheSize',
            keywords: ['cache', 'limit', 'size', 'mb', '缓存', '上限', '限制'],
          ),
          SettingsEntrySpec(
            id: 'storage.archiveLimit',
            titleKey: 'Extraction size limit',
            helpKey:
                'Downloads that expand beyond this limit stop and wait for a single approval. Other safety limits still apply.',
            settingKey: 'archiveMaxExpandedMB',
            keywords: [
              'extraction',
              'archive',
              'zip',
              'limit',
              '解压',
              '压缩包',
              '限制',
            ],
          ),
          SettingsEntrySpec(
            id: 'storage.clearCache',
            titleKey: 'Clear Cache',
            keywords: ['clear', 'cache', 'clean', '清理', '缓存', '清除'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'storage.downloads',
        titleKey: 'Downloads',
        icon: Icons.download_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'storage.downloadThreads',
            titleKey: 'Download Threads',
            settingKey: 'downloadThreads',
            keywords: ['download', 'threads', 'concurrency', '下载', '线程', '并发'],
          ),
          SettingsEntrySpec(
            id: 'storage.jxlCompress',
            titleKey: 'Compress downloaded comics to JPEG XL',
            subtitleKey: 'Slightly lossy; originals are deleted.',
            settingKey: 'autoCompressDownloads',
            visible: _jxlSupported,
            keywords: ['jxl', 'jpeg xl', 'compress', 'download', '压缩', '下载'],
          ),
        ],
      ),
    ],
  );

  static const _backup = SettingsCategorySpec(
    id: 'backup',
    titleKey: 'Backup & Sync',
    icon: Icons.cloud_sync_outlined,
    sections: [
      SettingsSectionSpec(
        id: 'backup.backup',
        titleKey: 'Backup',
        icon: Icons.archive_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'backup.export',
            titleKey: 'Export App Data',
            subtitleKey:
                'Backups contain passwords, tokens and cookies. Store them securely and do not share them.',
            keywords: ['export', 'backup', 'venera', '导出', '备份'],
          ),
          SettingsEntrySpec(
            id: 'backup.import',
            titleKey: 'Import App Data',
            subtitleKey:
                'Import only trusted backups. Saved accounts and login sessions will be restored.',
            keywords: [
              'import',
              'restore',
              'backup',
              'venera',
              '导入',
              '恢复',
              '备份',
            ],
          ),
          SettingsEntrySpec(
            id: 'backup.migrate',
            titleKey: 'Migrate from Venera Prime',
            subtitleKey:
                'One-time import of a Venera Prime backup (settings, accounts, history, favorites). Reading statistics and follow updates stay removed.',
            keywords: ['migrate', 'venera prime', 'upstream', '迁移', '旧版', '备份'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'backup.sync',
        titleKey: 'Sync',
        icon: Icons.sync_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'backup.webdav',
            titleKey: 'WebDAV Sync',
            subtitleKey:
                'WebDAV sync includes source accounts and cookies. Use a trusted HTTPS server.',
            keywords: [
              'webdav',
              'sync',
              'backup',
              'url',
              'qr',
              '同步',
              '备份',
              '二维码',
              '服务器',
            ],
          ),
        ],
      ),
    ],
  );

  static const _network = SettingsCategorySpec(
    id: 'network',
    titleKey: 'Network & Security',
    icon: Icons.public,
    sections: [
      SettingsSectionSpec(
        id: 'network.connection',
        titleKey: 'Connection',
        icon: Icons.lan_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'network.proxy',
            titleKey: 'Proxy',
            keywords: ['proxy', 'http', 'socks', '代理', '网络'],
          ),
          SettingsEntrySpec(
            id: 'network.dns',
            titleKey: 'DNS Overrides',
            keywords: ['dns', 'sni', 'host', 'ip', 'hosts', '域名', '解析'],
          ),
        ],
      ),
      SettingsSectionSpec(
        id: 'network.security',
        titleKey: 'Security',
        icon: Icons.lock_outline,
        entries: [
          SettingsEntrySpec(
            id: 'network.auth',
            titleKey: 'Authorization Required',
            settingKey: 'authorizationRequired',
            visible: _localAuthSupported,
            keywords: [
              'auth',
              'lock',
              'biometric',
              'fingerprint',
              '应用锁',
              '认证',
              '指纹',
            ],
          ),
          SettingsEntrySpec(
            id: 'network.ignoreCert',
            titleKey: 'Ignore Certificate Errors',
            settingKey: 'ignoreBadCertificate',
            keywords: [
              'certificate',
              'tls',
              'ssl',
              'https',
              'insecure',
              '证书',
              '安全',
            ],
          ),
        ],
      ),
    ],
  );

  static const _advanced = SettingsCategorySpec(
    id: 'advanced',
    titleKey: 'Advanced',
    icon: Icons.tune,
    sections: [
      SettingsSectionSpec(
        id: 'advanced.diagnostics',
        titleKey: 'Diagnostics',
        icon: Icons.bug_report_outlined,
        entries: [
          SettingsEntrySpec(
            id: 'advanced.reloadConfigs',
            titleKey: 'Reload Configs',
            keywords: ['reload', 'config', 'source', '重载', '配置', '书源'],
          ),
          SettingsEntrySpec(
            id: 'advanced.logs',
            titleKey: 'Logs',
            keywords: [
              'log',
              'open log',
              'debug',
              'diagnostic',
              '日志',
              '调试',
              '打开日志',
            ],
          ),
          SettingsEntrySpec(
            id: 'advanced.jsEvaluator',
            titleKey: 'JS Evaluator',
            keywords: ['javascript', 'js', 'console', 'eval', '脚本', '调试'],
          ),
          SettingsEntrySpec(
            id: 'advanced.restoreDefaults',
            titleKey: 'Restore default settings',
            keywords: ['reset', 'default', 'restore', '恢复', '默认', '重置'],
          ),
        ],
      ),
    ],
  );

  static const _about = SettingsCategorySpec(
    id: 'about',
    titleKey: 'About',
    icon: Icons.info,
    sections: [
      SettingsSectionSpec(
        id: 'about.info',
        titleKey: 'About',
        showHeader: false,
        entries: [
          SettingsEntrySpec(
            id: 'about.checkUpdate',
            titleKey: 'Check for updates',
            keywords: ['update', 'version', 'upgrade', '更新', '版本', '升级'],
          ),
          SettingsEntrySpec(
            id: 'about.checkUpdateOnStart',
            titleKey: 'Check for updates on startup',
            settingKey: 'checkUpdateOnStart',
            keywords: ['update', 'startup', 'launch', '启动', '更新', '检查'],
          ),
          SettingsEntrySpec(
            id: 'about.projectNotice',
            titleKey: 'Project notice',
            keywords: ['notice', 'about', 'maintainer', '声明', '项目', '维护'],
          ),
          SettingsEntrySpec(
            id: 'about.github',
            titleKey: 'GitHub',
            keywords: ['github', 'repository', 'source', '仓库', '开源'],
          ),
        ],
      ),
    ],
  );
}

bool _isAndroid() => App.isAndroid;

dynamic _effectiveReaderValue(String key) =>
    appdata.settings.getDeviceReaderSetting(key);

bool _isHorizontalGallery(String? mode) =>
    mode == 'galleryLeftToRight' || mode == 'galleryRightToLeft';

bool _isGalleryMode(String? mode) => mode?.startsWith('gallery') ?? false;

bool _twoPageSpreadEnabled(dynamic Function(String) read) =>
    _isHorizontalGallery(read('readerMode')?.toString()) &&
    read('readerTwoPageSpread') == true;

bool _twoPageSpreadVisible(dynamic Function(String) read) =>
    _isHorizontalGallery(read('readerMode')?.toString());

bool _screenPicVisible(dynamic Function(String) read) {
  final mode = read('readerMode')?.toString();
  return _isGalleryMode(mode) && !_twoPageSpreadEnabled(read);
}

bool _singleFirstPageVisible(dynamic Function(String) read) {
  final mode = read('readerMode')?.toString();
  if (!_isGalleryMode(mode)) return false;
  if (_twoPageSpreadEnabled(read)) return true;
  final landscape = (read('readerScreenPicNumberForLandscape') as num?) ?? 1;
  final portrait = (read('readerScreenPicNumberForPortrait') as num?) ?? 1;
  return landscape > 1 || portrait > 1;
}

bool _scrollSpeedVisible(dynamic Function(String) read) =>
    (read('readerMode')?.toString() ?? '').startsWith('continuous');

bool _nightModeIntensityVisible(dynamic Function(String) read) =>
    (read('readerNightMode') ?? 'none') != 'none';

bool _chapterCommentsAtEndVisible(dynamic Function(String) read) =>
    read('showChapterComments') == true &&
    _isHorizontalGallery(read('readerMode')?.toString());

bool _twoPageSpreadSearchVisible() =>
    _twoPageSpreadVisible(_effectiveReaderValue);

bool _screenPicSearchVisible() => _screenPicVisible(_effectiveReaderValue);

bool _singleFirstPageSearchVisible() =>
    _singleFirstPageVisible(_effectiveReaderValue);

bool _scrollSpeedSearchVisible() => _scrollSpeedVisible(_effectiveReaderValue);

bool _nightModeIntensitySearchVisible() =>
    _nightModeIntensityVisible(_effectiveReaderValue);

bool _chapterCommentsAtEndSearchVisible() =>
    _chapterCommentsAtEndVisible(_effectiveReaderValue);

bool _jxlSupported() => JxlTranscodeService.supported;

bool _localAuthSupported() => App.isAndroid || App.isWindows;
