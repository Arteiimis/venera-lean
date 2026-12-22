import 'dart:async';
import 'package:venera/pages/project_notice.dart';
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
import 'package:venera/pages/settings/cache_retention_setting.dart';
import 'package:venera/pages/settings/archive_limit_setting.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/reader_orientation_behavior.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/data.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/import_comic.dart';
import 'package:venera/utils/translations.dart';

export 'package:venera/foundation/app_update.dart' show LatestRelease;

part 'reader.dart';
part 'explore_settings.dart';
part 'setting_components.dart';
part 'appearance.dart';
part 'local_favorites.dart';
part 'app.dart';
part 'about.dart';
part 'app_update_dialog.dart';
part 'network.dart';
part 'debug.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialPage = -1, super.key});

  final int initialPage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int? currentPage;

  bool _wasInline = false;

  final _compactCategories = ScrollController();

  final _inlineCategories = ScrollController();

  double _categoryOffset = 0;

  late final VoidCallback _detailBack = _handleDetailBack;

  ColorScheme get colors => Theme.of(context).colorScheme;

  final categories = <String>[
    "Explore",
    "Reading",
    "Appearance",
    "Local Favorites",
    "APP",
    "Network",
    "About",
    "Debug",
  ];

  final icons = <IconData>[
    Icons.explore,
    Icons.book,
    Icons.color_lens,
    Icons.collections_bookmark_rounded,
    Icons.apps,
    Icons.public,
    Icons.info,
    Icons.bug_report,
  ];

  @override
  void initState() {
    currentPage = widget.initialPage >= 0 ? widget.initialPage : null;
    _compactCategories.addListener(
      () => _trackCategoryOffset(_compactCategories, inline: false),
    );
    _inlineCategories.addListener(
      () => _trackCategoryOffset(_inlineCategories, inline: true),
    );
    super.initState();
  }

  @override
  void dispose() {
    _compactCategories.dispose();
    _inlineCategories.dispose();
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

  @override
  Widget build(BuildContext context) {
    return Material(
      child: AdaptiveWidthBuilder(
        builder: (context, inline) => _buildBody(context, inline),
      ),
    );
  }

  Widget _buildBody(BuildContext context, bool inline) {
    if (_wasInline && !inline && currentPage == null) {
      currentPage = 0;
    }
    if (_wasInline != inline) {
      _restoreCategoryOffset(inline);
    }
    _wasInline = inline;
    final selected = currentPage ?? (inline ? 0 : null);
    final details = <AdaptiveDetailItem>[
      if (selected != null)
        AdaptiveDetailItem(
          key: 'settings:$selected',
          builder: (context) => ContentLayout(
            builder: (context, _) =>
                _constrainForm(_buildSettingsContent(selected)),
          ),
        ),
    ];
    return PopScope(
      canPop: inline || selected == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (!inline && currentPage != null) {
          setState(() => currentPage = null);
        }
      },
      child: AdaptivePaneScaffold(
        inline: inline,
        compactRoot: ContentLayout(
          builder: (context, _) => _buildMaster(
            context,
            inline: false,
            selected: selected,
            showHeader: selected == null,
          ),
        ),
        inlineMaster: ContentLayout(
          builder: (context, _) => _buildMaster(
            context,
            inline: true,
            selected: selected,
            showHeader: true,
          ),
        ),
        details: details,
        onDetailBack: _detailBack,
      ),
    );
  }

  void _handleDetailBack() {
    if (currentPage != null) setState(() => currentPage = null);
  }

  Widget _buildMaster(
    BuildContext context, {
    required bool inline,
    required int? selected,
    required bool showHeader,
  }) {
    return Container(
      height: double.infinity,
      decoration: BoxDecoration(
        color: colors.surface,
        border: inline
            ? Border(right: BorderSide(color: colors.outlineVariant, width: 1))
            : null,
      ),
      child: Column(
        children: [
          if (showHeader) ...[
            SizedBox(height: context.padding.top),
            SizedBox(
              height: AppLayout.headerHeight,
              child: AppHeaderContent(
                leading: Tooltip(
                  message: "Back".tl,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: context.pop,
                  ),
                ),
                title: Text("Settings".tl),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Expanded(
            child: buildCategories(context, inline: inline, selected: selected),
          ),
        ],
      ),
    );
  }

  Widget buildCategories(
    BuildContext context, {
    required bool inline,
    required int? selected,
  }) {
    Widget buildItem(String name, int id) {
      final bool isSelected = id == selected;

      Widget content = AnimatedContainer(
        key: ValueKey(id),
        duration: AppMotion.micro(context),
        curve: AppMotion.microCurve,
        width: double.infinity,
        height: AppLayout.navRowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: isSelected ? colors.primaryContainer.toOpacity(0.36) : null,
          border: Border(
            left: BorderSide(
              color: isSelected ? colors.primary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(icons[id], size: 22),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                name,
                style: ts.s16.copyWith(
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isSelected) const Icon(Icons.arrow_right),
          ],
        ),
      );

      return Padding(
        padding: inline
            ? const EdgeInsets.symmetric(horizontal: 8)
            : EdgeInsets.zero,
        child: Semantics(
          selected: isSelected,
          button: true,
          child: InkWell(
            onTap: () {
              setState(() => currentPage = id);
            },
            child: content,
          ),
        ),
      ).paddingVertical(2);
    }

    return SmoothScrollProvider(
      controller: inline ? _inlineCategories : _compactCategories,
      builder: (context, controller, physics) => ListView.builder(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.only(bottom: context.padding.bottom),
        itemCount: categories.length,
        itemBuilder: (context, index) => buildItem(categories[index].tl, index),
      ),
    );
  }

  Widget _constrainForm(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: math.min(constraints.maxWidth, AppLayout.formMeasure),
            height: constraints.maxHeight,
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildSettingsContent(int pageIndex) {
    return switch (pageIndex) {
      0 => const ExploreSettings(),
      1 => const ReaderSettings(),
      2 => const AppearanceSettings(),
      3 => const LocalFavoritesSettings(),
      4 => const AppSettings(),
      5 => const NetworkSettings(),
      6 => const AboutSettings(),
      7 => const DebugPage(),
      _ => throw UnimplementedError(),
    };
  }
}
