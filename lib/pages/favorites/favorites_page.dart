import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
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

const _kLeftBarWidth = 256.0;

const _kTwoPanelChangeWidth = 720.0;

const _kMinPanelContentWidth = 360.0;

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key, this.initialLocalFolder});

  final String? initialLocalFolder;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage>
    with SingleTickerProviderStateMixin {
  late final FavoritesController _controller;

  late final AnimationController _panel;

  bool _panelSynced = false;

  double _panelTarget = 0;

  NaviPaneState? _naviPane;

  bool? _lastShellTopBar;

  FavoritesController get controller => _controller;

  @override
  void initState() {
    super.initState();
    _controller = FavoritesController(
      initialLocalFolder: widget.initialLocalFolder,
    );
    _panel = AnimationController(
      vsync: this,
      duration: AppMotion.standardDuration,
      value: 0,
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
      _naviPane?.controller.removeListener(_onNaviAnimation);
      _naviPane = pane;
      _naviPane?.addNaviItemTapListener(_onNaviItemTapped);
      _naviPane?.controller.addListener(_onNaviAnimation);
      _lastShellTopBar = _shellShowsTopBar;
    }
  }

  @override
  void dispose() {
    _naviPane?.removeNaviItemTapListener(_onNaviItemTapped);
    _naviPane?.controller.removeListener(_onNaviAnimation);
    LocalFavoritesManager().removeListener(_normalize);
    ComicSourceManager().removeListener(_normalize);
    appdata.settings.removeListener(_normalize);
    _controller.dispose();
    _panel.dispose();
    super.dispose();
  }

  void _syncPanel(bool wide, double maxPanel) {
    final target = wide ? 1.0 : 0.0;
    if (!_panelSynced) {
      _panelSynced = true;
      _panelTarget = target;
      _panel.value = target;
      return;
    }
    if (_panelTarget == target) {
      return;
    }
    _panelTarget = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _panelTarget != target) {
        return;
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        _panel.value = target;
        return;
      }
      if (!wide) {
        final clamped = min(_panel.value, maxPanel);
        if (clamped != _panel.value) {
          _panel.value = clamped;
        }
      }
      _panel.animateTo(
        target,
        duration: AppMotion.standard(context),
        curve: target > _panel.value
            ? AppMotion.standardCurve
            : AppMotion.reverseCurve,
      );
    });
  }

  double _maxPanel(double width) =>
      max(0.0, (width - _kMinPanelContentWidth) / _kLeftBarWidth);

  void _normalize() {
    if (mounted) {
      _controller.normalize();
    }
  }

  void _onNaviItemTapped(int index) {
    if (_controller.standalone || index != 1) {
      return;
    }
    _controller.resetToBase();
  }

  void _onNaviAnimation() {
    final current = _shellShowsTopBar;
    if (current == _lastShellTopBar) {
      return;
    }
    _lastShellTopBar = current;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > _kTwoPanelChangeWidth;
        _controller.setWide(wide);
        final maxPanel = _maxPanel(constraints.maxWidth);
        _syncPanel(_controller.wide, maxPanel);
        return ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final wide = _controller.wide;
            final content = _buildContentArea();
            final sidebar = _FavoritesSideBar(controller: _controller);
            return PopScope(
              canPop:
                  !_controller.canGoBack && !_controller.transientCanConsume,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) {
                  _controller.back();
                }
              },
              child: AnimatedBuilder(
                animation: _panel,
                child: content,
                builder: (context, child) {
                  final t = min(_panel.value, maxPanel);
                  final contentLeft = _kLeftBarWidth * t;
                  final showSidebar = wide || t > 0;
                  return Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      if (showSidebar)
                        Positioned(
                          key: const ValueKey('favorites-sidebar-slot'),
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: _kLeftBarWidth,
                          child: Transform.translate(
                            offset: Offset(contentLeft - _kLeftBarWidth, 0),
                            child: RepaintBoundary(
                              child: IgnorePointer(
                                ignoring: !wide,
                                child: ExcludeSemantics(
                                  excluding: !wide,
                                  child: sidebar,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        key: const ValueKey('favorites-content-slot'),
                        left: contentLeft,
                        top: 0,
                        right: 0,
                        bottom: 0,
                        child: RepaintBoundary(child: child!),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildContentArea() {
    final wide = _controller.wide;
    return _FavoritesStackView(
      key: ValueKey(wide ? 'favorites-stack-wide' : 'favorites-stack-compact'),
      locations: _controller.locations,
      builder: _buildContent,
      instantReplace: wide,
    );
  }

  bool get _shellShowsTopBar {
    final pane = _naviPane;
    return pane != null && pane.controller.value < 2;
  }

  Widget _buildContent(FavoritesLocation location) {
    return switch (location) {
      FavoritesRoot() => _FavoritesOverview(
        key: const PageStorageKey('favorites_root'),
        controller: _controller,
        showOwnAppBar: !_shellShowsTopBar,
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

class _FavoritesStackEntry {
  _FavoritesStackEntry({
    required this.key,
    required this.location,
    required this.controller,
  });

  final String key;

  FavoritesLocation location;

  Widget? page;

  final AnimationController controller;

  bool exiting = false;
}

class _FavoritesStackView extends StatefulWidget {
  const _FavoritesStackView({
    required this.locations,
    required this.builder,
    this.instantReplace = false,
    super.key,
  });

  final List<FavoritesLocation> locations;

  final Widget Function(FavoritesLocation location) builder;

  final bool instantReplace;

  @override
  State<_FavoritesStackView> createState() => _FavoritesStackViewState();
}

class _FavoritesStackViewState extends State<_FavoritesStackView>
    with TickerProviderStateMixin {
  final _entries = <_FavoritesStackEntry>[];

  @override
  void initState() {
    super.initState();
    for (final location in widget.locations) {
      _entries.add(_createEntry(location, animate: false));
    }
  }

  _FavoritesStackEntry _createEntry(
    FavoritesLocation location, {
    required bool animate,
  }) {
    final controller = AnimationController(
      vsync: this,
      duration: AppMotion.pageDuration,
      value: animate ? 0 : 1,
    );
    final entry = _FavoritesStackEntry(
      key: location.pageKey,
      location: location,
      controller: controller,
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && entry.exiting) {
        _removeEntry(entry);
      }
    });
    if (animate) {
      controller.forward();
    }
    return entry;
  }

  void _removeEntry(_FavoritesStackEntry entry) {
    if (!mounted || !_entries.contains(entry)) {
      return;
    }
    setState(() {
      _entries.remove(entry);
      entry.controller.dispose();
    });
  }

  @override
  void dispose() {
    for (final entry in _entries) {
      entry.controller.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _FavoritesStackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final locations = widget.locations;
    final nextKeys = [for (final location in locations) location.pageKey];
    final nextKeySet = nextKeys.toSet();
    final oldByKey = {for (final entry in _entries) entry.key: entry};
    if (widget.instantReplace &&
        _entries.isNotEmpty &&
        !nextKeys.any(oldByKey.containsKey)) {
      for (final entry in _entries) {
        entry.controller.dispose();
      }
      _entries
        ..clear()
        ..addAll([
          for (final location in locations)
            _createEntry(location, animate: false),
        ]);
      return;
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final hasNewEntry = nextKeys.any((key) => !oldByKey.containsKey(key));
    if (hasNewEntry) {
      for (final entry in List.of(_entries)) {
        if (entry.exiting && !nextKeySet.contains(entry.key)) {
          _entries.remove(entry);
          entry.controller.dispose();
        }
      }
    }

    final active = <_FavoritesStackEntry>[];
    for (final location in locations) {
      final existing = oldByKey[location.pageKey];
      if (existing != null && _entries.contains(existing)) {
        if (!identical(existing.location, location)) {
          final wasSearch =
              existing.location is LocalFolderLocation &&
              (existing.location as LocalFolderLocation).initialSearch;
          final nowSearch =
              location is LocalFolderLocation && location.initialSearch;
          existing.location = location;
          if (wasSearch != nowSearch) {
            existing.page = null;
          }
        }
        if (existing.exiting) {
          existing.exiting = false;
          if (reduceMotion) {
            existing.controller.value = 1;
          } else {
            existing.controller.forward(from: existing.controller.value);
          }
        }
        active.add(existing);
      } else {
        active.add(_createEntry(location, animate: !reduceMotion));
      }
    }

    final exiting = <_FavoritesStackEntry>[];
    for (final entry in _entries) {
      if (nextKeySet.contains(entry.key)) {
        continue;
      }
      if (reduceMotion) {
        entry.controller.dispose();
        continue;
      }
      if (!entry.exiting) {
        entry.exiting = true;
        entry.controller.reverse(from: 1);
      }
      exiting.add(entry);
    }

    _entries
      ..clear()
      ..addAll(active)
      ..addAll(exiting);
  }

  @override
  Widget build(BuildContext context) {
    final topKey = widget.locations.isEmpty
        ? null
        : widget.locations.last.pageKey;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    return ClipRect(
      key: const ValueKey('favorites-stack-clip'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < _entries.length; i++)
            Positioned.fill(
              key: ValueKey('favorites-stack-${_entries[i].key}'),
              child: Builder(
                builder: (_) {
                  final entry = _entries[i];
                  final Widget page;
                  if (entry.location is FavoritesRoot) {
                    page = widget.builder(entry.location);
                  } else {
                    page =
                        entry.page ??
                        (entry.page = widget.builder(entry.location));
                  }
                  final isActive = entry.key == topKey && !entry.exiting;
                  return _FavoritesStackEntryView(
                    controller: entry.controller,
                    parallax: i + 1 < _entries.length
                        ? _entries[i + 1].controller
                        : null,
                    active: isActive,
                    child: PhysicalModel(
                      color: Colors.transparent,
                      elevation: 6,
                      clipBehavior: Clip.hardEdge,
                      borderRadius: BorderRadius.zero,
                      child: TickerMode(
                        enabled: isActive || entry.exiting,
                        child: Material(
                          color: surface,
                          child: RepaintBoundary(child: page),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _FavoritesStackEntryView extends StatelessWidget {
  const _FavoritesStackEntryView({
    required this.controller,
    required this.active,
    required this.child,
    this.parallax,
  });

  final AnimationController controller;

  final AnimationController? parallax;

  final bool active;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animations = <Listenable>[controller, ?parallax];
    return AnimatedBuilder(
      animation: Listenable.merge(animations),
      child: child,
      builder: (context, child) {
        final value = AppMotion.directional(
          controller,
          curve: AppMotion.pageCurve,
        ).value;
        final parallaxValue = parallax == null
            ? 0.0
            : AppMotion.directional(
                parallax!,
                curve: AppMotion.pageCurve,
              ).value;
        final offset = (1 - value) - 0.4 * parallaxValue;
        return IgnorePointer(
          ignoring: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: FractionalTranslation(
              translation: Offset(offset, 0),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
