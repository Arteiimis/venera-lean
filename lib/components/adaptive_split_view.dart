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
        Positioned.fill(
          child: Offstage(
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
        ),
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
  });

  final bool inline;

  final List<AdaptiveDetailItem> items;

  final VoidCallback? onBack;

  @override
  State<AdaptiveDetailStack> createState() => _AdaptiveDetailStackState();
}

class _AdaptiveDetailEntry {
  _AdaptiveDetailEntry({
    required this.key,
    required this.item,
    required this.controller,
  });

  final String key;

  AdaptiveDetailItem item;

  final AnimationController controller;

  Widget? page;

  bool exiting = false;
}

class _AdaptiveDetailStackState extends State<AdaptiveDetailStack>
    with TickerProviderStateMixin {
  final _entries = <_AdaptiveDetailEntry>[];

  @override
  void initState() {
    super.initState();
    for (final item in widget.items) {
      _entries.add(_createEntry(item, animate: false));
    }
  }

  _AdaptiveDetailEntry _createEntry(
    AdaptiveDetailItem item, {
    required bool animate,
  }) {
    final controller = AnimationController(
      vsync: this,
      duration: AppMotion.pageDuration,
      value: animate ? 0 : 1,
    );
    final entry = _AdaptiveDetailEntry(
      key: item.key,
      item: item,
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

  void _removeEntry(_AdaptiveDetailEntry entry) {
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
  void didUpdateWidget(covariant AdaptiveDetailStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final items = widget.items;
    final nextKeys = [for (final item in items) item.key];
    final nextKeySet = nextKeys.toSet();
    final oldByKey = {for (final entry in _entries) entry.key: entry};
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final modeChanged = widget.inline != oldWidget.inline;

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

    final active = <_AdaptiveDetailEntry>[];
    for (final item in items) {
      final existing = oldByKey[item.key];
      if (existing != null && _entries.contains(existing)) {
        if (existing.item.revision != item.revision) {
          existing.page = null;
        }
        existing.item = item;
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
        active.add(_createEntry(item, animate: !reduceMotion && !modeChanged));
      }
    }

    final exiting = <_AdaptiveDetailEntry>[];
    for (final entry in _entries) {
      if (nextKeySet.contains(entry.key)) {
        continue;
      }
      if (reduceMotion || modeChanged) {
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
    final topKey = widget.items.isEmpty ? null : widget.items.last.key;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    return ClipRect(
      key: const ValueKey('adaptive-detail-clip'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < _entries.length; i++)
            Positioned.fill(
              key: ValueKey('adaptive-detail-${_entries[i].key}'),
              child: Builder(
                builder: (context) {
                  final entry = _entries[i];
                  final page = entry.page ??= entry.item.builder(context);
                  final isActive = entry.key == topKey && !entry.exiting;
                  return _AdaptiveDetailEntryView(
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
                          child: DetailPaneScope(
                            onBack: widget.inline && widget.items.length <= 1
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
        final moved = FractionalTranslation(
          translation: Offset(offset, 0),
          child: child,
        );
        return IgnorePointer(
          ignoring: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: ExcludeFocus(excluding: !active, child: moved),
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
