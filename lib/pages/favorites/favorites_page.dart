import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/network_favorite_sync.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/cache.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/comic_search.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

part 'favorite_actions.dart';
part 'favorites_controller.dart';
part 'favorites_overview.dart';
part 'side_bar.dart';
part 'local_favorites_page.dart';
part 'network_favorites_page.dart';
part 'network_favorites_search.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key, this.initialLocalFolder});

  final String? initialLocalFolder;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  late final FavoritesController _controller;

  NaviPaneState? _naviPane;

  late final VoidCallback _detailBack = _handleDetailBack;

  bool _rememberScheduled = false;

  FavoritesController get controller => _controller;

  @override
  void initState() {
    super.initState();
    _controller = FavoritesController(
      initialLocalFolder: widget.initialLocalFolder,
    );
    LocalFavoritesManager().addListener(_normalize);
    ComicSourceManager().addListener(_normalize);
    appdata.settings.addListener(_normalize);
    _controller.normalize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pane = context.findAncestorStateOfType<NaviPaneState>();
    if (!identical(pane, _naviPane)) {
      _naviPane?.removeNaviItemTapListener(_onNaviItemTapped);
      _naviPane = pane;
      _naviPane?.addNaviItemTapListener(_onNaviItemTapped);
    }
  }

  @override
  void dispose() {
    _naviPane?.removeNaviItemTapListener(_onNaviItemTapped);
    LocalFavoritesManager().removeListener(_normalize);
    ComicSourceManager().removeListener(_normalize);
    appdata.settings.removeListener(_normalize);
    _controller.dispose();
    super.dispose();
  }

  void _normalize() {
    if (mounted) {
      _controller.normalize();
    }
  }

  void _onNaviItemTapped(int index) {
    if (_controller.standalone || index != 1) {
      return;
    }
    if (_naviPane?.currentPage != 1) {
      return;
    }
    _controller.resetToBase();
  }

  void _rememberInlineSelection() {
    if (_rememberScheduled) return;
    _rememberScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rememberScheduled = false;
      if (mounted) _controller.rememberInlineSelection();
    });
  }

  void _handleDetailBack() {
    if (_controller.standalone && _controller.stack.length <= 1) {
      Navigator.maybePop(context);
      return;
    }
    _controller.back();
  }

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.maybeOf(context);
    final shellCompact = shell?.mode == ShellMode.compact;
    return AdaptiveWidthBuilder(
      builder: (context, layoutInline) {
        final inline = layoutInline && !_controller.standalone;
        _controller.updateInlineLayout(inline);
        if (inline && _controller.stack.isEmpty) {
          _rememberInlineSelection();
        }
        return ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final stack = _controller.stack;
            final hasDetail = stack.isNotEmpty;
            final hidesHeader = !inline && hasDetail && shellCompact;
            final pageIndex = ShellPageScope.maybeIndexOf(context);
            final chromeHidesHeader =
                shellCompact &&
                pageIndex != null &&
                shell!.chrome.hidesHeaderFor(pageIndex);
            final viewedStack = inline && stack.isEmpty
                ? <FavoritesLocation>[_controller.inlineSelection]
                : stack;
            final details = <AdaptiveDetailItem>[
              for (final location in viewedStack)
                AdaptiveDetailItem(
                  key: location.pageKey,
                  revision: location is LocalFolderLocation
                      ? location.initialSearch
                      : null,
                  builder: (context) => ContentLayout(
                    builder: (context, _) =>
                        _buildContent(context, location, inline),
                  ),
                ),
            ];
            final rootDepth = inline ? 1 : (_controller.standalone ? 1 : 0);
            final canPop =
                stack.length <= rootDepth && !_controller.transientCanConsume;
            final body = PopScope(
              canPop: canPop,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) {
                  _controller.back();
                }
              },
              child: AdaptivePaneScaffold(
                inline: inline,
                compactRoot: Padding(
                  // Hiding the shell top bar for a compact detail lowers
                  // MediaQuery.padding.top by headerHeight; keep the overview
                  // at the same offset so it does not jump while covered.
                  padding: EdgeInsets.only(
                    top: shellCompact
                        ? MediaQuery.paddingOf(context).top +
                              (chromeHidesHeader ? AppLayout.headerHeight : 0)
                        : 0,
                  ),
                  child: ContentLayout(
                    builder: (context, _) => _FavoritesOverview(
                      key: const PageStorageKey('favorites_root'),
                      controller: _controller,
                      showOwnAppBar: !shellCompact,
                    ),
                  ),
                ),
                inlineMaster: _FavoritesSideBar(controller: _controller),
                details: details,
                onDetailBack: _detailBack,
              ),
            );
            return ShellHeaderOverride(active: hidesHeader, child: body);
          },
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    FavoritesLocation location,
    bool inline,
  ) {
    return switch (location) {
      FavoritesRoot() => ContentLayout(
        builder: (context, _) => _FavoritesOverview(
          key: const PageStorageKey('favorites_root'),
          controller: _controller,
          showOwnAppBar: !(ShellScope.modeOf(context) == ShellMode.compact),
        ),
      ),
      LocalFolderLocation(:final folder, :final initialSearch) =>
        _LocalFavoritesPage(
          key: PageStorageKey(location.pageKey),
          controller: _controller,
          folder: folder,
          initialSearch: initialSearch,
        ),
      NetworkFolderLocation(
        :final sourceKey,
        :final subFolderId,
        :final subFolderTitle,
      ) =>
        _buildNetworkFolder(location, sourceKey, subFolderId, subFolderTitle),
      NetworkSearchLocation() => _buildNetworkSearch(location),
    };
  }

  Widget _buildNetworkFolder(
    NetworkFolderLocation location,
    String sourceKey,
    String? subFolderId,
    String? subFolderTitle,
  ) {
    final data = getFavoriteDataOrNull(sourceKey);
    if (data == null) {
      return const SizedBox.shrink();
    }
    if (subFolderId != null) {
      return _FavoriteFolder(
        data,
        subFolderId,
        subFolderTitle ?? '',
        _controller,
        key: PageStorageKey(location.pageKey),
      );
    }
    return NetworkFavoritePage(
      data,
      controller: _controller,
      key: PageStorageKey(location.pageKey),
    );
  }

  Widget _buildNetworkSearch(NetworkSearchLocation location) {
    final data = getFavoriteDataOrNull(location.sourceKey);
    if (data == null) {
      return const SizedBox.shrink();
    }
    return NetworkFavoritesSearchPage(
      key: PageStorageKey(location.pageKey),
      data: data,
      title: data.title,
      initialFolder: location.folderId,
      initialFolderLabel: location.folderLabel,
      folders: location.folders,
      controller: _controller,
    );
  }
}
