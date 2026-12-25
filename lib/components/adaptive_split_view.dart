part of 'components.dart';

class AdaptiveDetailItem {
  const AdaptiveDetailItem({
    required this.key,
    required this.builder,
    this.revision,
  });

  final String key;

  final WidgetBuilder builder;

  final Object? revision;
}

class DetailPaneScope extends InheritedWidget {
  const DetailPaneScope({
    super.key,
    required this.onBack,
    required super.child,
  });

  final VoidCallback? onBack;

  static DetailPaneScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<DetailPaneScope>();
  }

  @override
  bool updateShouldNotify(DetailPaneScope oldWidget) {
    return onBack != oldWidget.onBack;
  }
}

class AdaptivePaneScaffold extends StatelessWidget {
  const AdaptivePaneScaffold({
    super.key,
    required this.inline,
    required this.compactRoot,
    required this.inlineMaster,
    required this.details,
    this.onDetailBack,
    this.masterWidth = AppLayout.secondaryPaneWidth,
  });

  final bool inline;

  final Widget compactRoot;

  final Widget inlineMaster;

  final List<AdaptiveDetailItem> details;

  final VoidCallback? onDetailBack;

  final double masterWidth;

  @override
  Widget build(BuildContext context) {
    final hasDetails = details.isNotEmpty;
    final showCompactRoot = !inline;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: masterWidth,
          child: Offstage(
            offstage: !inline,
            child: IgnorePointer(
              ignoring: !inline,
              child: ExcludeSemantics(
                excluding: !inline,
                child: ExcludeFocus(
                  excluding: !inline,
                  child: TickerMode(enabled: inline, child: inlineMaster),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: inline ? masterWidth : 0,
          top: 0,
          right: 0,
          bottom: 0,
          child: AdaptiveDetailStack(
            inline: inline,
            background: Offstage(
              offstage: !showCompactRoot,
              child: IgnorePointer(
                ignoring: !showCompactRoot || hasDetails,
                child: ExcludeSemantics(
                  excluding: !showCompactRoot || hasDetails,
                  child: ExcludeFocus(
                    excluding: !showCompactRoot || hasDetails,
                    child: TickerMode(
                      enabled: showCompactRoot && !hasDetails,
                      child: compactRoot,
                    ),
                  ),
                ),
              ),
            ),
            items: details,
            onBack: onDetailBack,
          ),
        ),
      ],
    );
  }
}

class AdaptiveDetailStack extends StatefulWidget {
  const AdaptiveDetailStack({
    super.key,
    required this.inline,
    required this.items,
    this.onBack,
    this.background,
  });

  final bool inline;

  final List<AdaptiveDetailItem> items;

  final VoidCallback? onBack;

  final Widget? background;

  @override
  State<AdaptiveDetailStack> createState() => _AdaptiveDetailStackState();
}

class _AdaptiveDetailEntry {
  _AdaptiveDetailEntry({
    required this.key,
    required this.item,
    required this.controller,
    required this.fade,
  });

  final String key;

  AdaptiveDetailItem item;

  final AnimationController controller;

  Widget? page;

  bool fade;

  bool exiting = false;

  bool covered = false;

  int depth = 0;
}

class _AdaptiveDetailStackState extends State<AdaptiveDetailStack>
    with TickerProviderStateMixin {
  final _entries = <_AdaptiveDetailEntry>[];

  late final AnimationController _backgroundController;

  @override
  void initState() {
    super.initState();
    _backgroundController = AnimationController(
      vsync: this,
      duration: AppMotion.pageDuration,
      value: widget.items.isEmpty ? 0 : 1,
    );
    for (var i = 0; i < widget.items.length; i++) {
      _entries.add(
        _createEntry(widget.items[i], animate: false, depth: i, fade: false),
      );
    }
  }

  Duration _durationFor(bool fade) =>
      fade ? AppMotion.standardDuration : AppMotion.pageDuration;

  _AdaptiveDetailEntry _createEntry(
    AdaptiveDetailItem item, {
    required bool animate,
    required int depth,
    required bool fade,
  }) {
    final controller = AnimationController(
      vsync: this,
      duration: _durationFor(fade),
      value: animate ? 0 : 1,
    );
    final entry = _AdaptiveDetailEntry(
      key: item.key,
      item: item,
      controller: controller,
      fade: fade,
    )..depth = depth;
    controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && entry.exiting) {
        _removeEntry(entry);
      } else if (status == AnimationStatus.completed) {
        _removeCovered(entry);
      }
    });
    if (animate) {
      controller.forward();
    }
    return entry;
  }

  void _removeEntry(_AdaptiveDetailEntry entry) {
    if (!mounted || !_entries.contains(entry)) {
      return;
    }
    setState(() {
      _entries.remove(entry);
      entry.controller.dispose();
    });
  }

  void _removeCovered(_AdaptiveDetailEntry completed) {
    if (!mounted || completed.covered || completed.exiting) {
      return;
    }
    final items = widget.items;
    if (items.isEmpty || completed.key != items.last.key) {
      return;
    }
    final activeKeys = {for (final item in items) item.key};
    final stale = [
      for (final entry in _entries)
        if (entry.covered && !activeKeys.contains(entry.key)) entry,
    ];
    if (stale.isEmpty) {
      return;
    }
    setState(() {
      for (final entry in stale) {
        _entries.remove(entry);
        entry.controller.dispose();
      }
    });
  }

  @override
  void dispose() {
    for (final entry in _entries) {
      entry.controller.dispose();
    }
    _backgroundController.dispose();
    super.dispose();
  }

  bool _isPrefix(List<String> prefix, List<String> keys) {
    if (prefix.length > keys.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (prefix[i] != keys[i]) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant AdaptiveDetailStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final items = widget.items;
    final oldKeys = [for (final item in oldWidget.items) item.key];
    final nextKeys = [for (final item in items) item.key];
    final nextKeySet = nextKeys.toSet();
    final oldByKey = {for (final entry in _entries) entry.key: entry};
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final modeChanged = widget.inline != oldWidget.inline;
    final wasEmpty = oldWidget.items.isEmpty;
    final isEmpty = items.isEmpty;
    if (modeChanged || reduceMotion) {
      _backgroundController.stop();
      _backgroundController.value = isEmpty ? 0 : 1;
    } else if (wasEmpty != isEmpty) {
      _backgroundController.animateTo(
        isEmpty ? 0 : 1,
        duration: AppMotion.pageDuration,
        curve: isEmpty ? AppMotion.standardCurve : AppMotion.pageCurve,
      );
    }
    final fadeTransition =
        oldKeys.isNotEmpty &&
        nextKeys.isNotEmpty &&
        !_isPrefix(oldKeys, nextKeys) &&
        !_isPrefix(nextKeys, oldKeys);

    if (modeChanged) {
      for (final entry in List.of(_entries)) {
        if (!nextKeySet.contains(entry.key)) {
          _entries.remove(entry);
          entry.controller.dispose();
        }
      }
    }

    final hasNewEntry = nextKeys.any((key) => !oldByKey.containsKey(key));
    if (hasNewEntry) {
      for (final entry in List.of(_entries)) {
        if (entry.exiting && !nextKeySet.contains(entry.key)) {
          _entries.remove(entry);
          entry.controller.dispose();
        }
      }
    }

    int? replacementDepth;
    for (var i = 0; i < items.length; i++) {
      final existing = oldByKey[items[i].key];
      if (existing == null || existing.exiting || existing.covered) {
        replacementDepth = replacementDepth == null
            ? i
            : (i < replacementDepth ? i : replacementDepth);
      }
    }

    final active = <_AdaptiveDetailEntry>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final existing = oldByKey[item.key];
      if (existing != null && _entries.contains(existing)) {
        if (existing.item.revision != item.revision) {
          existing.page = null;
        }
        existing.item = item;
        existing.depth = i;
        existing.fade = fadeTransition;
        if (existing.exiting) {
          existing.exiting = false;
          existing.controller.duration = _durationFor(fadeTransition);
          if (reduceMotion) {
            existing.controller.value = 1;
          } else {
            existing.controller.forward(from: existing.controller.value);
          }
        }
        if (existing.covered) {
          existing.covered = false;
          existing.controller.duration = _durationFor(fadeTransition);
          if (reduceMotion) {
            existing.controller.value = 1;
          } else if (!existing.controller.isCompleted) {
            existing.controller.forward(from: existing.controller.value);
          }
        }
        active.add(existing);
      } else {
        active.add(
          _createEntry(
            item,
            animate: !reduceMotion && !modeChanged,
            depth: i,
            fade: fadeTransition,
          ),
        );
      }
    }

    final exiting = <_AdaptiveDetailEntry>[];
    for (final entry in List.of(_entries)) {
      if (nextKeySet.contains(entry.key)) {
        continue;
      }
      if (reduceMotion || modeChanged) {
        _entries.remove(entry);
        entry.controller.dispose();
        continue;
      }
      if (entry.covered && active.isNotEmpty) {
        continue;
      }
      if (entry.covered) {
        entry.covered = false;
      }
      if (hasNewEntry && active.isNotEmpty) {
        // Keep the replaced page as the base while the incoming page covers
        // it instead of reversing the old page on top.
        entry.covered = true;
        entry.fade = fadeTransition;
        if (replacementDepth != null && entry.depth > replacementDepth) {
          entry.depth = replacementDepth;
        }
        continue;
      }
      if (!entry.exiting) {
        entry.exiting = true;
        entry.fade = fadeTransition;
        entry.controller.duration = _durationFor(fadeTransition);
        entry.controller.reverse(from: 1);
      }
      entry.depth = items.length + exiting.length;
      exiting.add(entry);
    }

    for (final entry in active) {
      if (!_entries.contains(entry)) {
        _entries.add(entry);
      }
    }
    final positions = {
      for (var i = 0; i < _entries.length; i++) _entries[i]: i,
    };
    int layerOf(_AdaptiveDetailEntry entry) {
      if (entry.covered) return 0;
      if (entry.exiting) return 2;
      return 1;
    }

    _entries.sort((a, b) {
      final byDepth = a.depth.compareTo(b.depth);
      if (byDepth != 0) return byDepth;
      final byLayer = layerOf(a).compareTo(layerOf(b));
      if (byLayer != 0) return byLayer;
      return positions[a]!.compareTo(positions[b]!);
    });
  }

  Widget _buildBackground(Widget child) {
    return AnimatedBuilder(
      animation: _backgroundController,
      child: CoveredScrim(
        progress: widget.inline
            ? const AlwaysStoppedAnimation<double>(0)
            : _backgroundController,
        child: child,
      ),
      builder: (context, child) => FractionalTranslation(
        translation: Offset(-0.4 * _backgroundController.value, 0),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topKey = widget.items.isEmpty ? null : widget.items.last.key;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    return ClipRect(
      key: const ValueKey('adaptive-detail-clip'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.background != null)
            Positioned.fill(
              key: const ValueKey('adaptive-background'),
              child: _buildBackground(widget.background!),
            ),
          for (var i = 0; i < _entries.length; i++)
            Positioned.fill(
              key: ValueKey('adaptive-detail-${_entries[i].key}'),
              child: Builder(
                builder: (context) {
                  final entry = _entries[i];
                  final page = entry.page ??= entry.item.builder(context);
                  final isActive =
                      entry.key == topKey && !entry.exiting && !entry.covered;
                  return _AdaptiveDetailEntryView(
                    controller: entry.controller,
                    parallax: i + 1 < _entries.length
                        ? _entries[i + 1].controller
                        : null,
                    fade: entry.fade,
                    active: isActive,
                    child: PhysicalModel(
                      color: Colors.transparent,
                      elevation: 6,
                      clipBehavior: Clip.hardEdge,
                      borderRadius: BorderRadius.zero,
                      child: TickerMode(
                        enabled: isActive || entry.exiting || entry.covered,
                        child: Material(
                          color: surface,
                          child: DetailPaneScope(
                            onBack: widget.inline && entry.depth == 0
                                ? null
                                : widget.onBack,
                            child: RepaintBoundary(child: page),
                          ),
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

class _AdaptiveDetailEntryView extends StatelessWidget {
  const _AdaptiveDetailEntryView({
    required this.controller,
    required this.active,
    required this.child,
    required this.fade,
    this.parallax,
  });

  final AnimationController controller;

  final AnimationController? parallax;

  final bool fade;

  final bool active;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final parallaxCurve = fade || parallax == null
        ? null
        : AppMotion.directional(parallax!, curve: AppMotion.pageCurve);
    final animations = <Listenable>[controller, ?parallax];
    final content = Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (parallaxCurve != null) CoveredScrim(progress: parallaxCurve),
      ],
    );
    return AnimatedBuilder(
      animation: Listenable.merge(animations),
      child: content,
      builder: (context, child) {
        double opacity = 1;
        double offset = 0;
        if (fade) {
          opacity = AppMotion.directional(
            controller,
            curve: AppMotion.standardCurve,
          ).value;
        } else {
          final value = AppMotion.directional(
            controller,
            curve: AppMotion.pageCurve,
          ).value;
          final parallaxValue = parallaxCurve?.value ?? 0.0;
          offset = (1 - value) - 0.4 * parallaxValue;
        }
        return IgnorePointer(
          ignoring: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: ExcludeFocus(
              excluding: !active,
              child: FadeTransition(
                opacity: AlwaysStoppedAnimation(opacity.clamp(0.0, 1.0)),
                child: FractionalTranslation(
                  translation: Offset(offset, 0),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class AdaptiveWidthBuilder extends StatefulWidget {
  const AdaptiveWidthBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, bool inline) builder;

  @override
  State<AdaptiveWidthBuilder> createState() => _AdaptiveWidthBuilderState();
}

class _AdaptiveWidthBuilderState extends State<AdaptiveWidthBuilder> {
  bool? _inline;
  ContentSize? _size;
  bool? _cachedInline;
  Widget Function(BuildContext context, bool inline)? _builder;
  Widget? _content;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = resolveInlineSecondary(
          constraints.maxWidth,
          wasInline: _inline ?? false,
        );
        _inline = inline;
        final size = contentSizeFor(constraints.maxWidth);
        if (_content == null ||
            size != _size ||
            inline != _cachedInline ||
            !identical(widget.builder, _builder)) {
          _size = size;
          _cachedInline = inline;
          _builder = widget.builder;
          final builder = widget.builder;
          _content = ContentSizeScope(
            size: size,
            child: Builder(builder: (context) => builder(context, inline)),
          );
        }
        return _content!;
      },
    );
  }
}
