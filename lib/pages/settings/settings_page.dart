import 'dart:async';
import 'package:venera/pages/project_notice.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/components/settings_tiles.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/components/background_tasks.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/app_update.dart';
import 'package:venera/foundation/app_update_service.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/theme_colors.dart';
import 'package:venera/pages/settings/theme_color_dialog.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/pages/settings/home_layout_page.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/reader_orientation_behavior.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/data.dart';
import 'package:venera/utils/archive_security.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/import_comic.dart';
import 'package:venera/utils/translations.dart';

export 'package:venera/foundation/app_update.dart' show LatestRelease;

part 'reader.dart';
part 'explore_settings.dart';
part 'setting_components.dart';
part 'settings_registry.dart';
part 'settings_category_view.dart';
part 'appearance.dart';
part 'local_favorites.dart';
part 'storage_settings.dart';
part 'backup_settings.dart';
part 'app.dart';
part 'about.dart';
part 'app_update_dialog.dart';
part 'network.dart';
part 'debug.dart';

class SettingsNavigationScope extends InheritedWidget {
  const SettingsNavigationScope({
    super.key,
    required this.openSubpage,
    required this.highlight,
    required super.child,
  });

  final void Function(String id, WidgetBuilder builder) openSubpage;
  final SettingsHighlightController highlight;

  static SettingsNavigationScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<SettingsNavigationScope>();
  }

  @override
  bool updateShouldNotify(SettingsNavigationScope oldWidget) {
    return openSubpage != oldWidget.openSubpage ||
        highlight != oldWidget.highlight;
  }
}

void openSettingsSubpage(
  BuildContext context,
  String id,
  WidgetBuilder builder,
) {
  final scope = SettingsNavigationScope.maybeOf(context);
  if (scope != null) {
    scope.openSubpage(id, builder);
  } else {
    context.to(() => builder(context));
  }
}

class SettingsSubpageGuardSlot {
  Future<bool> Function()? _guard;

  set guard(Future<bool> Function()? value) => _guard = value;

  Future<bool> allowLeave() async => await (_guard?.call() ?? true);
}

class SettingsSubpageGuardScope extends InheritedWidget {
  const SettingsSubpageGuardScope({
    super.key,
    required this.slot,
    required super.child,
  });

  final SettingsSubpageGuardSlot slot;

  static SettingsSubpageGuardSlot? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<SettingsSubpageGuardScope>()
        ?.slot;
  }

  @override
  bool updateShouldNotify(SettingsSubpageGuardScope oldWidget) {
    return slot != oldWidget.slot;
  }
}

mixin _UnsavedSettingsGuard<T extends StatefulWidget> on State<T> {
  bool _dirty = false;
  SettingsSubpageGuardSlot? _guardSlot;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = SettingsSubpageGuardScope.maybeOf(context);
    if (slot != _guardSlot) {
      _guardSlot?.guard = null;
      _guardSlot = slot;
      _guardSlot?.guard = _confirmLeave;
    }
  }

  @override
  void dispose() {
    _guardSlot?.guard = null;
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    return await confirmSettingAction(
      context: context,
      title: 'Discard changes?'.tl,
      content: 'Unsaved changes will be lost.'.tl,
      confirmText: 'Discard',
      destructive: true,
    );
  }

  Widget guardUnsavedPage(Widget child, {required VoidCallback onLeave}) {
    if (_guardSlot != null) return child;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final discard = await _confirmLeave();
        if (!discard || !mounted) return;
        _dirty = false;
        onLeave();
      },
      child: child,
    );
  }
}

class _SettingsSubpage {
  _SettingsSubpage(this.id, this.builder);

  final String id;
  final WidgetBuilder builder;
  final guardSlot = SettingsSubpageGuardSlot();
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialCategory, super.key});

  final String? initialCategory;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? _selectedCategory;

  final _subpages = <_SettingsSubpage>[];

  final _highlight = SettingsHighlightController();
  Timer? _highlightTimer;

  bool _wasInline = false;

  final _compactCategories = ScrollController();
  final _inlineCategories = ScrollController();

  final _compactSearchController = TextEditingController();
  final _inlineSearchController = TextEditingController();
  final _compactSearchFocus = FocusNode();
  final _inlineSearchFocus = FocusNode();
  String _searchQuery = '';
  bool _showAllSearchResults = false;
  static const _searchResultPageSize = 20;
  static const _searchResultScanLimit = 1000;

  double _categoryOffset = 0;

  late final VoidCallback _detailBack = _handleDetailBack;

  ColorScheme get colors => Theme.of(context).colorScheme;

  String get _defaultCategoryId => SettingsRegistry.categories.first.id;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialCategory;
    if (initial != null) {
      assert(
        SettingsRegistry.categoryById.containsKey(initial),
        'Unknown settings category: $initial',
      );
      _selectedCategory = initial;
    }
    _compactCategories.addListener(
      () => _trackCategoryOffset(_compactCategories, inline: false),
    );
    _inlineCategories.addListener(
      () => _trackCategoryOffset(_inlineCategories, inline: true),
    );
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _compactCategories.dispose();
    _inlineCategories.dispose();
    _compactSearchController.dispose();
    _inlineSearchController.dispose();
    _compactSearchFocus.dispose();
    _inlineSearchFocus.dispose();
    _highlight.dispose();
    super.dispose();
  }

  void _trackCategoryOffset(
    ScrollController controller, {
    required bool inline,
  }) {
    if (_wasInline == inline && controller.hasClients) {
      _categoryOffset = controller.offset;
    }
  }

  void _restoreCategoryOffset(bool inline) {
    final target = inline ? _inlineCategories : _compactCategories;
    final offset = _categoryOffset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !target.hasClients) return;
      final position = target.position;
      final clamped = offset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((position.pixels - clamped).abs() > 0.5) {
        target.jumpTo(clamped);
      }
    });
  }

  void _resetSearchState() {
    _searchQuery = '';
    _showAllSearchResults = false;
    _compactSearchController.clear();
    _inlineSearchController.clear();
  }

  void _clearSearch() {
    if (_searchQuery.isEmpty &&
        _compactSearchController.text.isEmpty &&
        _inlineSearchController.text.isEmpty) {
      return;
    }
    setState(_resetSearchState);
  }

  void _setSearchQuery(String value, {required bool inline}) {
    final other = inline ? _compactSearchController : _inlineSearchController;
    if (other.text != value) other.text = value;
    if (_searchQuery == value) return;
    setState(() {
      _searchQuery = value;
      _showAllSearchResults = false;
    });
  }

  void _focusSearch() {
    final node = _wasInline ? _inlineSearchFocus : _compactSearchFocus;
    node.requestFocus();
  }

  void _openSubpage(String id, WidgetBuilder builder) {
    setState(() {
      _subpages.add(_SettingsSubpage(id, builder));
    });
  }

  Future<void> _selectCategory(String id) async {
    if (!await _confirmLeaveTopSubpage() || !mounted) return;
    _resetSearchState();
    setState(() {
      _selectedCategory = id;
      _subpages.clear();
    });
  }

  Future<void> _openSearchResult(SettingsSearchResult result) async {
    if (!await _confirmLeaveTopSubpage() || !mounted) return;
    _resetSearchState();
    setState(() {
      _selectedCategory = result.category.id;
      _subpages.clear();
      _highlight.highlight(result.entry.id);
    });
    _highlightTimer?.cancel();
    _highlightTimer = Timer(
      const Duration(milliseconds: 1800),
      _highlight.clear,
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _focusSearch,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          child: AdaptiveWidthBuilder(
            builder: (context, inline) => _buildBody(context, inline),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, bool inline) {
    if (_wasInline && !inline && _selectedCategory == null) {
      _selectedCategory = _defaultCategoryId;
    }
    if (_wasInline != inline) {
      _restoreCategoryOffset(inline);
    }
    _wasInline = inline;
    final selected = _selectedCategory ?? (inline ? _defaultCategoryId : null);
    final details = <AdaptiveDetailItem>[
      if (selected != null)
        AdaptiveDetailItem(
          key: 'settings:$selected',
          builder: (context) => ContentLayout(
            builder: (context, _) => _buildSettingsContent(selected),
          ),
        ),
      if (selected != null)
        for (final subpage in _subpages)
          AdaptiveDetailItem(
            key: 'settings:$selected/${subpage.id}',
            builder: (context) => SettingsSubpageGuardScope(
              slot: subpage.guardSlot,
              child: ContentLayout(
                builder: (context, _) => subpage.builder(context),
              ),
            ),
          ),
    ];
    final canPop =
        _subpages.isEmpty &&
        (inline || _selectedCategory == null || selected == null);
    return SettingsNavigationScope(
      openSubpage: _openSubpage,
      highlight: _highlight,
      child: PopScope(
        canPop: canPop,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _handleDetailBack();
        },
        child: AdaptivePaneScaffold(
          inline: inline,
          compactRoot: ContentLayout(
            builder: (context, _) =>
                _buildMaster(context, inline: false, selected: selected),
          ),
          inlineMaster: ContentLayout(
            builder: (context, _) =>
                _buildMaster(context, inline: true, selected: selected),
          ),
          details: details,
          onDetailBack: _detailBack,
        ),
      ),
    );
  }

  bool _handlingDetailBack = false;

  Future<bool> _confirmLeaveTopSubpage() async {
    if (_subpages.isEmpty) return true;
    if (_handlingDetailBack) return false;
    final top = _subpages.last;
    _handlingDetailBack = true;
    try {
      final canLeave = await top.guardSlot.allowLeave();
      return mounted &&
          canLeave &&
          _subpages.isNotEmpty &&
          identical(_subpages.last, top);
    } finally {
      _handlingDetailBack = false;
    }
  }

  Future<void> _handleDetailBack() async {
    if (_subpages.isNotEmpty) {
      if (!await _confirmLeaveTopSubpage() || !mounted) return;
      setState(() => _subpages.removeLast());
      return;
    }
    if (_selectedCategory != null) {
      setState(() {
        _selectedCategory = null;
        _subpages.clear();
      });
    }
  }

  Future<void> _handleMasterBack() async {
    if (!await _confirmLeaveTopSubpage() || !mounted) return;
    context.pop();
  }

  Widget _buildMaster(
    BuildContext context, {
    required bool inline,
    required String? selected,
  }) {
    return Material(
      color: colors.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: inline
              ? Border(
                  right: BorderSide(
                    color: colors.outlineVariant,
                    width: AppStroke.hairline,
                  ),
                )
              : null,
        ),
        child: Column(
          children: [
            SizedBox(height: context.padding.top),
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: colors.outlineVariant,
                    width: AppStroke.hairline,
                  ),
                ),
              ),
              child: SizedBox(
                height: AppLayout.headerHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    BlurEffect(
                      blur: 15,
                      child: Material(
                        color: colors.surface.toOpacity(0.88),
                        elevation: 0,
                      ),
                    ),
                    Material(
                      type: MaterialType.transparency,
                      child: IconTheme.merge(
                        data: const IconThemeData(size: 20),
                        child: AppHeaderContent(
                          leading: Tooltip(
                            message: "Back".tl,
                            child: IconButton(
                              icon: const Icon(Icons.arrow_back),
                              onPressed: _handleMasterBack,
                            ),
                          ),
                          title: Text("Settings".tl),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            _buildSearchField(context, inline: inline),
            Expanded(
              child: _searchQuery.trim().isEmpty
                  ? buildCategories(context, inline: inline, selected: selected)
                  : _buildSearchResults(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField(BuildContext context, {required bool inline}) {
    final controller = inline
        ? _inlineSearchController
        : _compactSearchController;
    final focusNode = inline ? _inlineSearchFocus : _compactSearchFocus;
    final border = OutlineInputBorder(
      borderRadius: AppRadius.fullAll,
      borderSide: BorderSide(
        color: colors.outlineVariant,
        width: AppStroke.hairline,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search settings'.tl,
          prefixIcon: Icon(Icons.search, size: 20, color: colors.textTertiary),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear'.tl,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _clearSearch,
                ),
          isDense: true,
          border: border,
          enabledBorder: border,
          focusedBorder: OutlineInputBorder(
            borderRadius: AppRadius.fullAll,
            borderSide: BorderSide(color: colors.primary, width: 1.4),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
        ),
        onChanged: (value) => _setSearchQuery(value, inline: inline),
      ),
    );
  }

  Widget _buildSearchResults(BuildContext context) {
    final allResults = SettingsRegistry.search(
      _searchQuery,
      limit: _searchResultScanLimit,
    );
    if (allResults.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No matching settings'.tl,
                textAlign: TextAlign.center,
                style: ts.secondary(context),
              ),
              const SizedBox(height: 8),
              Text(
                'Try other keywords or check the spelling.'.tl,
                textAlign: TextAlign.center,
                style: ts.secondary(context),
              ),
            ],
          ),
        ),
      );
    }
    final results = _showAllSearchResults
        ? allResults
        : allResults.take(_searchResultPageSize).toList();
    final hasMore = results.length < allResults.length;
    return SmoothScrollProvider(
      key: ValueKey('settings-search-${_searchQuery.trim().toLowerCase()}'),
      builder: (context, controller, physics) => ListView(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.fromLTRB(
          context.pageGutter,
          8,
          context.pageGutter,
          context.pageBottomPadding + context.padding.bottom,
        ),
        children: [
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < results.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: AppStroke.rule,
                      thickness: AppStroke.rule,
                      color: colors.outlineVariant,
                    ),
                  _buildSearchResultRow(context, results[index]),
                ],
              ],
            ),
          ),
          if (hasMore)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: TextButton(
                  onPressed: () => setState(() => _showAllSearchResults = true),
                  child: Text('Show all'.tl),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchResultRow(
    BuildContext context,
    SettingsSearchResult result,
  ) {
    final entry = result.entry;
    final value = entry.currentValueLabel(
      readerScoped: result.category.id == 'reading',
    );
    final breadcrumb =
        '${result.category.titleKey.tl} › ${result.section.titleKey.tl}';
    final scope = result.category.id == 'reading'
        ? (appdata.settings.isDeviceSpecificSettingsEnabled()
              ? 'This device'.tl
              : 'Global'.tl)
        : null;
    final details = [breadcrumb, ?value, ?scope].join(' · ');
    return InkWell(
      key: ValueKey('settings-search-${entry.id}'),
      onTap: () => _openSearchResult(result),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(result.category.icon, size: 20, color: colors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.titleKey.tl,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelSm.copyWith(color: colors.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.chevron_right, size: 20, color: colors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildCategories(
    BuildContext context, {
    required bool inline,
    required String? selected,
  }) {
    Widget buildItem(SettingsCategorySpec category, {required bool isLast}) {
      final bool isSelected = category.id == selected;

      Widget content = AnimatedContainer(
        key: ValueKey(category.id),
        duration: AppMotion.micro(context),
        curve: AppMotion.microCurve,
        width: double.infinity,
        height: AppLayout.navRowHeight,
        decoration: BoxDecoration(
          color: isSelected ? colors.primaryContainer : null,
          borderRadius: AppRadius.lgAll,
        ),
        child: Stack(
          children: [
            if (isSelected)
              Positioned(
                left: 0,
                top: (AppLayout.navRowHeight - 20) / 2,
                child: Container(
                  width: 2,
                  height: 20,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      category.icon,
                      size: 20,
                      color: isSelected ? colors.primary : colors.textSecondary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        category.titleKey.tl,
                        style: AppText.labelSm.copyWith(
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected
                              ? colors.primary
                              : colors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

      Widget item = Semantics(
        selected: isSelected,
        button: true,
        child: InkWell(
          onTap: () => _selectCategory(category.id),
          borderRadius: AppRadius.lgAll,
          child: content,
        ),
      );
      if (!isLast) {
        item = Padding(padding: const EdgeInsets.only(bottom: 2), child: item);
      }
      return item;
    }

    return SmoothScrollProvider(
      controller: inline ? _inlineCategories : _compactCategories,
      builder: (context, controller, physics) => ListView.builder(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.fromLTRB(12, 8, 12, 24 + context.padding.bottom),
        itemCount: SettingsRegistry.categories.length,
        itemBuilder: (context, index) => buildItem(
          SettingsRegistry.categories[index],
          isLast: index == SettingsRegistry.categories.length - 1,
        ),
      ),
    );
  }

  Widget _buildSettingsContent(String categoryId) {
    return switch (categoryId) {
      'reading' => const ReaderSettings(),
      'appearance' => const AppearanceSettings(),
      'browse' => const BrowseSettings(),
      'favorites' => const FavoritesSettings(),
      'storage' => const StorageSettings(),
      'backup' => const BackupSettings(),
      'network' => const NetworkSettings(),
      'advanced' => const AdvancedSettings(),
      'about' => const AboutSettings(),
      _ => throw UnimplementedError('Unknown settings category: $categoryId'),
    };
  }
}
