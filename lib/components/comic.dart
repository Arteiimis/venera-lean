part of 'components.dart';

ImageProvider? _findImageProvider(
  Comic comic, {
  ImageDecodeBudget decodeBudget = ImageDecodeBudget.tileCover,
}) {
  if (comic is LocalComic) {
    return LocalComicImageProvider(comic, decodeBudget: decodeBudget);
  }
  if (comic is History) {
    return HistoryImageProvider(comic, decodeBudget: decodeBudget);
  }
  if (comic is ReadLaterComic && comic.type == ComicType.local) {
    final local = LocalManager().find(comic.id, ComicType.local);
    return local == null
        ? null
        : LocalComicImageProvider(local, decodeBudget: decodeBudget);
  }
  if (comic.sourceKey == 'local') {
    final localComic = LocalManager().find(comic.id, ComicType.local);
    return localComic == null
        ? null
        : LocalComicImageProvider(localComic, decodeBudget: decodeBudget);
  }
  return CachedImageProvider(
    comic.cover,
    sourceKey: comic.sourceKey,
    cid: comic.id,
    fallbackToLocalCover: comic is FavoriteItem,
    decodeBudget: decodeBudget,
  );
}

Widget _comicPage(Comic comic) => ComicPage(
  id: comic.id,
  sourceKey: comic.sourceKey,
  cover: comic.cover,
  title: comic.title,
);

class ComicTile extends StatelessWidget {
  const ComicTile({
    super.key,
    required this.comic,
    this.enableLongPressed = true,
    this.badge,
    this.badgeOnCover = false,
    this.footer,
    this.menuOptions,
    this.onTap,
    this.onLongPressed,
    this.showOnlineFavoriteStatus = false,
  });

  final Comic comic;

  final bool enableLongPressed;

  final String? badge;

  final bool badgeOnCover;

  final Widget Function()? footer;

  final List<MenuEntry> Function()? menuOptions;

  final VoidCallback? onTap;

  final VoidCallback? onLongPressed;

  final bool showOnlineFavoriteStatus;

  void _onTap() {
    if (onTap != null) {
      onTap!();
      return;
    }
    App.mainNavigatorKey?.currentContext?.to(() => _comicPage(comic));
  }

  void _onLongPressed(BuildContext context) {
    if (onLongPressed != null) {
      onLongPressed!();
      return;
    }
    onLongPress(context);
  }

  void onLongPress(BuildContext context) {
    var renderBox = context.findRenderObject() as RenderBox;
    var size = renderBox.size;
    var location = renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
    showMenu(location, context);
  }

  void onSecondaryTap(TapDownDetails details, BuildContext context) {
    showMenu(details.globalPosition, context);
  }

  void showMenu(Offset location, BuildContext context) {
    showMenuX(App.rootContext, location, [
      MenuEntry(
        icon: Icons.chrome_reader_mode_outlined,
        text: 'Details'.tl,
        onClick: () {
          App.mainNavigatorKey?.currentContext?.to(() => _comicPage(comic));
        },
      ),
      MenuEntry(
        icon: Icons.copy,
        text: 'Copy Title'.tl,
        onClick: () {
          Clipboard.setData(ClipboardData(text: comic.title));
          App.rootContext.showMessage(message: 'Title copied'.tl);
        },
      ),
      MenuEntry(
        icon: Icons.stars_outlined,
        text: 'Add to favorites'.tl,
        onClick: () {
          addFavorite([comic]);
        },
      ),
      MenuEntry(
        icon: ReadLaterManager().containsComic(comic)
            ? Icons.bookmark_remove_outlined
            : Icons.watch_later_outlined,
        text:
            (ReadLaterManager().containsComic(comic)
                    ? 'Remove from read later'
                    : 'Read later')
                .tl,
        onClick: () {
          final added = !ReadLaterManager().containsComic(comic);
          ReadLaterManager().toggle(comic);
          App.rootContext.showMessage(
            message:
                (added ? 'Added to read later' : 'Removed from read later').tl,
          );
        },
      ),
      MenuEntry(
        icon: Icons.block,
        text: 'Block'.tl,
        onClick: () => block(context),
      ),
      ...?menuOptions?.call(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicDisplayMode'];

    Widget child = type == 'detailed'
        ? _buildDetailedMode(context, badgeOnCover ? badge : null)
        : _buildBriefMode(context);

    if (appdata.settings['showHistoryStatusOnTile'] != true) {
      return child;
    }

    // Tile-sized summary instead of the full history row: the badge only needs
    // page and maxPage, and this keeps the per-build work out of the database.
    final historyBadge = HistoryManager().badgeListenable(
      comic.id,
      ComicType(comic.sourceKey.hashCode),
    );

    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: type == 'detailed' ? 16 : 6,
          top: 8,
          child: ValueListenableBuilder<HistoryBadge?>(
            valueListenable: historyBadge,
            builder: (context, badge, _) {
              if (badge == null) return const SizedBox.shrink();
              return Container(
                height: 24,
                constraints: const BoxConstraints(minWidth: 24),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: Colors.blue.toOpacity(0.9),
                  borderRadius: BorderRadius.circular(4),
                ),
                clipBehavior: Clip.antiAlias,
                child: CustomPaint(
                  painter: _ReadingHistoryPainter(
                    // Legacy rows may still store page 0.
                    badge.page == 0 ? 1 : badge.page,
                    badge.maxPage,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _favoriteBadge() => Positioned(
    top: 0,
    right: 6,
    child: _FavoriteStatusBadge(
      comic: comic,
      showOnline: showOnlineFavoriteStatus,
    ),
  );

  Widget buildImage(BuildContext context) {
    var image = _findImageProvider(
      comic,
      decodeBudget: appdata.settings['comicDisplayMode'] == 'brief'
          ? ImageDecodeBudget.briefCover
          : ImageDecodeBudget.tileCover,
    );
    if (image == null) {
      return const SizedBox();
    }
    return AnimatedImage(
      image: image,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );
  }

  Widget _buildDetailedMode(BuildContext context, String? coverBadge) {
    return LayoutBuilder(
      builder: (context, constrains) {
        final height = constrains.maxHeight - 16;
        final coverWidth = height * 0.68;

        Widget image = Container(
          width: coverWidth,
          height: double.infinity,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: context.colorScheme.outlineVariant,
                blurRadius: 1,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              buildImage(context),
              if (coverBadge != null)
                Align(
                  alignment: Alignment.bottomRight,
                  child: _coverLabel(
                    Text(_formatBadge(coverBadge)),
                    _coverLabelFontSize(coverWidth),
                    coverWidth,
                  ),
                ),
              _favoriteBadge(),
            ],
          ),
        );

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _onTap,
          onLongPress: enableLongPressed ? () => _onLongPressed(context) : null,
          onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 24, 8),
            child: Row(
              children: [
                image,
                SizedBox.fromSize(size: const Size(16, 5)),
                Expanded(
                  child: _ComicDescription(
                    title: comic.maxPage == null
                        ? comic.title.replaceAll("\n", "")
                        : "[${comic.maxPage}P]${comic.title.replaceAll("\n", "")}",
                    subtitle: comic.subtitle ?? '',
                    description: comic.description,
                    badge: badgeOnCover
                        ? comic.language
                        : (badge ?? comic.language),
                    footer: footer?.call(),
                    tags: comic.tags,
                    maxLines: 2,
                    enableTranslate:
                        ComicSource.find(
                          comic.sourceKey,
                        )?.enableTagsTranslate ??
                        false,
                    rating: comic.stars,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBriefMode(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        Widget image = Container(
          decoration: BoxDecoration(
            color: context.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.toOpacity(0.2),
                blurRadius: 2,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [buildImage(context), _favoriteBadge()],
          ),
        );

        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _onTap,
          onLongPress: enableLongPressed ? () => _onLongPressed(context) : null,
          onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: image),
                    if (badge != null)
                      Align(
                        alignment: Alignment.topLeft,
                        child: _coverLabel(
                          Text(_formatBadge(badge!)),
                          _coverLabelFontSize(constraints.maxWidth),
                          constraints.maxWidth,
                        ),
                      ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: (() {
                        final subtitle = comic.subtitle
                            ?.replaceAll('\n', '')
                            .trim();
                        final text = comic.description.isNotEmpty
                            ? comic.description.split('|').join('\n')
                            : (subtitle?.isNotEmpty == true ? subtitle : null);
                        final fortSize = _coverLabelFontSize(
                          constraints.maxWidth,
                        );

                        var children = <Widget>[];
                        if (text != null) {
                          var lines = text.split('\n');
                          lines.removeWhere((e) => e.trim().isEmpty);
                          if (lines.length > 3) {
                            lines = lines.sublist(0, 3);
                          }
                          for (var line in lines) {
                            children.add(
                              _coverLabel(
                                Text(line.displayText),
                                fortSize,
                                constraints.maxWidth,
                              ),
                            );
                          }
                        }
                        if (children.isEmpty) {
                          return const SizedBox();
                        }
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: children,
                        );
                      })(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                child: Text(
                  comic.title.replaceAll('\n', '').displayText,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ).paddingHorizontal(6).paddingVertical(8),
        );
      },
    );
  }

  double _coverLabelFontSize(double width) => width < 80
      ? 8.0
      : width < 150
      ? 10.0
      : 12.0;

  Widget _coverLabel(Widget child, double fontSize, double maxWidth) {
    return Container(
      margin: const EdgeInsets.fromLTRB(2, 0, 2, 2),
      padding: maxWidth < 80
          ? const EdgeInsets.fromLTRB(3, 1, 3, 1)
          : maxWidth < 150
          ? const EdgeInsets.fromLTRB(4, 2, 4, 2)
          : const EdgeInsets.fromLTRB(5, 2, 5, 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: Colors.black.toOpacity(0.5),
      ),
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: fontSize,
          color: Colors.white,
        ),
        textAlign: TextAlign.right,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: child,
      ),
    );
  }

  List<String> _splitText(String text) {
    var words = <String>[];
    var buffer = StringBuffer();
    var inBracket = false;
    String? prevBracket;
    for (var i = 0; i < text.length; i++) {
      var c = text[i];
      if (c == '[' || c == '(') {
        if (inBracket) {
          buffer.write(c);
        } else {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = true;
          prevBracket = c;
        }
      } else if (c == ']' || c == ')') {
        if (prevBracket == '[' && c == ']' || prevBracket == '(' && c == ')') {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = false;
        } else {
          buffer.write(c);
        }
      } else if (c == ',') {
        if (inBracket) {
          buffer.write(c);
        } else {
          words.add(buffer.toString().trim());
          buffer.clear();
        }
      } else {
        buffer.write(c);
      }
    }
    if (buffer.isNotEmpty) {
      words.add(buffer.toString().trim());
    }
    words.removeWhere((element) => element == "");
    words = words.toSet().toList();
    return words;
  }

  void block(BuildContext comicTileContext) {
    showAppDialog(
      context: App.rootContext,
      builder: (context) {
        var words = <String>[];
        var all = <String>[];
        all.addAll(_splitText(comic.title));
        if (comic.subtitle != null && comic.subtitle != "") {
          all.add(comic.subtitle!);
        }
        all.addAll(comic.tags ?? []);
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: 'Block'.tl,
              content: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(400, context.height - 136),
                ),
                child: SmoothScrollProvider(
                  builder: (context, controller, physics) =>
                      SingleChildScrollView(
                        controller: controller,
                        physics: physics,
                        child: Wrap(
                          runSpacing: 8,
                          spacing: 8,
                          children: [
                            for (var word in all)
                              OptionChip(
                                text: (comic.tags?.contains(word) ?? false)
                                    ? word.translateTagIfNeed
                                    : word,
                                isSelected: words.contains(word),
                                onTap: () {
                                  setState(() {
                                    if (!words.contains(word)) {
                                      words.add(word);
                                    } else {
                                      words.remove(word);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                ).paddingHorizontal(16),
              ),
              actions: [
                Button.filled(
                  onPressed: () {
                    context.pop();
                    for (var word in words) {
                      appdata.settings['blockedWords'].add(word);
                    }
                    appdata.saveData();
                    context.showMessage(message: 'Blocked'.tl);
                    comicTileContext
                        .findAncestorStateOfType<_SliverGridComicsState>()!
                        .update();
                  },
                  child: Text('Block'.tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _FavoriteStatusBadge extends StatelessWidget {
  const _FavoriteStatusBadge({required this.comic, required this.showOnline});

  final Comic comic;

  final bool showOnline;

  @override
  Widget build(BuildContext context) {
    final localEnabled = appdata.settings['showFavoriteStatusOnTile'] == true;
    final onlineEnabled =
        showOnline &&
        comic.sourceKey != 'local' &&
        appdata.settings['showOnlineFavoriteStatusOnTile'] != false;
    if (!localEnabled && !onlineEnabled) {
      return const SizedBox.shrink();
    }

    Widget buildWithLocal(bool online) {
      if (!localEnabled) return _badge(false, online);
      return ListenableBuilder(
        listenable: LocalFavoritesManager(),
        builder: (context, _) => _badge(
          LocalFavoritesManager().isExist(
            comic.id,
            ComicType(comic.sourceKey.hashCode),
          ),
          online,
        ),
      );
    }

    if (!onlineEnabled) return buildWithLocal(false);
    return ValueListenableBuilder<bool>(
      valueListenable: NetworkFavoriteStatusManager().listenable(
        comic.sourceKey,
        comic.id,
      ),
      builder: (context, online, _) => buildWithLocal(online),
    );
  }

  Widget _badge(bool local, bool online) {
    if (!local && !online) return const SizedBox.shrink();
    final color = local ? Colors.green : Colors.orange;
    return SizedBox(
      width: 14,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              key: ValueKey(
                local ? 'local_favorite_badge' : 'online_favorite_badge',
              ),
              painter: _BookmarkBadgePainter(color),
            ),
          ),
          if (local && online)
            Positioned(
              right: -2,
              bottom: 1,
              child: Container(
                key: const ValueKey('online_favorite_marker'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BookmarkBadgePainter extends CustomPainter {
  const _BookmarkBadgePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    const radius = 2.0;
    final path = Path()
      ..moveTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(w - radius, 0)
      ..quadraticBezierTo(w, 0, w, radius)
      ..lineTo(w, h)
      ..lineTo(w / 2, h - h * 0.22)
      ..lineTo(0, h)
      ..close();
    canvas.drawShadow(path, Colors.black54, 2, false);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BookmarkBadgePainter oldDelegate) =>
      oldDelegate.color != color;
}

String _formatBadge(String badge) {
  if (badge.isEmpty || badge != badge.toLowerCase()) return badge;
  return '${badge[0].toUpperCase()}${badge.substring(1)}';
}

class _ComicDescription extends StatelessWidget {
  const _ComicDescription({
    required this.title,
    required this.subtitle,
    required this.description,
    required this.enableTranslate,
    this.badge,
    this.footer,
    this.maxLines = 2,
    this.tags,
    this.rating,
  });

  final String title;
  final String subtitle;
  final String description;
  final String? badge;
  final Widget? footer;
  final List<String>? tags;
  final int maxLines;
  final bool enableTranslate;
  final double? rating;

  @override
  Widget build(BuildContext context) {
    final displayTitle = title.trim().displayText;
    final displaySubtitle = subtitle.displayText;
    final displayDescription = description.displayText;
    final displayTags = tags
        ?.where((element) => element.removeAllBlank != "")
        .map((e) => e.replaceAll("\n", " "))
        .toList();
    var enableTranslate =
        App.locale.languageCode == 'zh' && this.enableTranslate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          displayTitle,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14.0),
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          softWrap: true,
        ),
        if (subtitle != "")
          Text(
            displaySubtitle,
            style: ts.s10.secondary(context),
            maxLines: 1,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: 4),
        if (displayTags != null && displayTags.isNotEmpty)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxHeight < 22) {
                  return Container();
                }
                int cnt = (constraints.maxHeight - 22).toInt() ~/ 25;
                // The Wrap sits in a clipped box of exactly (cnt + 1) rows, but
                // laying it out builds and measures every chip. Only build an
                // upper bound for the rows that can be seen: a chip is never
                // narrower than ~24 logical pixels including its margins.
                final perRow = math.max(2, (constraints.maxWidth / 24).floor());
                final maxChips = (cnt + 1) * perRow;
                final tags = displayTags.length > maxChips
                    ? displayTags.sublist(0, maxChips)
                    : displayTags;
                return Container(
                  clipBehavior: Clip.antiAlias,
                  height: 21 + cnt * 24,
                  width: double.infinity,
                  decoration: const BoxDecoration(),
                  child: _TagCloud(tags: tags, translate: enableTranslate),
                ).toAlign(Alignment.topCenter);
              },
            ),
          )
        else
          const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rating != null) StarRating(value: rating!, size: 18),
                  if (displayDescription.isNotEmpty)
                    Text(
                      displayDescription,
                      style: ts.s12.secondary(context),
                      maxLines: (displayTags == null || displayTags.isEmpty)
                          ? 3
                          : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                ),
                child: Center(
                  child: Text(
                    _formatBadge(badge!),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 128),
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(fontSize: 11).secondary(context),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: footer!,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TagCloud extends LeafRenderObjectWidget {
  const _TagCloud({required this.tags, required this.translate});

  final List<String> tags;

  final bool translate;

  @override
  _RenderTagCloud createRenderObject(BuildContext context) {
    final defaultStyle = DefaultTextStyle.of(context);
    final colors = Theme.of(context).colorScheme;
    return _RenderTagCloud(
      tags: tags,
      translate: translate,
      style: defaultStyle.style.merge(const TextStyle(fontSize: 12)),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
      color: colors.secondaryContainer,
      unavailableColor: colors.errorContainer,
    );
  }

  @override
  void updateRenderObject(BuildContext context, _RenderTagCloud renderObject) {
    final defaultStyle = DefaultTextStyle.of(context);
    final colors = Theme.of(context).colorScheme;
    renderObject.update(
      tags: tags,
      translate: translate,
      style: defaultStyle.style.merge(const TextStyle(fontSize: 12)),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
      color: colors.secondaryContainer,
      unavailableColor: colors.errorContainer,
    );
  }
}

class _TagTextKey {
  const _TagTextKey(
    this.text,
    this.style,
    this.textScaler,
    this.textDirection,
    this.locale,
    this.maxWidth,
  );

  final String text;
  final TextStyle style;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Locale? locale;
  final double maxWidth;

  @override
  bool operator ==(Object other) =>
      other is _TagTextKey &&
      other.text == text &&
      other.style == style &&
      other.textScaler == textScaler &&
      other.textDirection == textDirection &&
      other.locale == locale &&
      other.maxWidth == maxWidth;

  @override
  int get hashCode =>
      Object.hash(text, style, textScaler, textDirection, locale, maxWidth);
}

/// Laid-out tag labels are reused across tiles, frames and page opens.
/// Building a widget tree per chip and laying its text out again was the
/// largest part of opening the local page on a library with hundreds of tags.
final _tagTextCache = <_TagTextKey, TextPainter>{};
const _tagTextCacheLimit = 768;

TextPainter _tagTextPainter(_TagTextKey key, {required TextStyle style}) {
  final cached = _tagTextCache.remove(key);
  if (cached != null) {
    _tagTextCache[key] = cached;
    return cached;
  }
  final painter = TextPainter(
    text: TextSpan(text: key.text, style: style),
    textDirection: key.textDirection,
    textScaler: key.textScaler,
    locale: key.locale,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: key.maxWidth);
  if (_tagTextCache.length >= _tagTextCacheLimit) {
    _tagTextCache.remove(_tagTextCache.keys.first);
  }
  _tagTextCache[key] = painter;
  return painter;
}

class _TagLayoutKey {
  _TagLayoutKey({
    required List<String> tags,
    required this.translate,
    required this.style,
    required this.textScaler,
    required this.textDirection,
    required this.locale,
    required this.width,
    required this.height,
    required this.color,
    required this.unavailableColor,
  }) : tags = List.unmodifiable(tags),
       hashCode = Object.hashAll([
         ...tags,
         translate,
         style,
         textScaler,
         textDirection,
         locale,
         width,
         height,
         color,
         unavailableColor,
       ]);

  final List<String> tags;
  final bool translate;
  final TextStyle style;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Locale? locale;
  final double width;
  final double height;
  final Color color;
  final Color unavailableColor;
  @override
  final int hashCode;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _TagLayoutKey ||
        other.hashCode != hashCode ||
        other.translate != translate ||
        other.style != style ||
        other.textScaler != textScaler ||
        other.textDirection != textDirection ||
        other.locale != locale ||
        other.width != width ||
        other.height != height ||
        other.color != color ||
        other.unavailableColor != unavailableColor ||
        other.tags.length != tags.length) {
      return false;
    }
    for (var i = 0; i < tags.length; i++) {
      if (other.tags[i] != tags[i]) return false;
    }
    return true;
  }
}

class _TagLayout {
  const _TagLayout(this.placed, this.semanticsLabel);

  final List<_PlacedTag> placed;
  final String semanticsLabel;
}

final _tagLayoutCache = <_TagLayoutKey, _TagLayout>{};
const _tagLayoutCacheLimit = 256;

class _PlacedTag {
  const _PlacedTag({
    required this.painter,
    required this.chip,
    required this.textOffset,
    required this.color,
    required this.icon,
    required this.iconRect,
  });

  final TextPainter painter;
  final Rect chip;
  final Offset textOffset;
  final Color color;
  final ui.Image? icon;
  final Rect? iconRect;
}

class _RenderTagCloud extends RenderBox {
  static bool _sameTags(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  _RenderTagCloud({
    required List<String> tags,
    required bool translate,
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
    required Locale? locale,
    required Color color,
    required Color unavailableColor,
  }) : _tags = List.of(tags),
       _translate = translate,
       _style = style,
       _textScaler = textScaler,
       _textDirection = textDirection,
       _locale = locale,
       _color = color,
       _unavailableColor = unavailableColor;

  List<String> _tags;
  bool _translate;
  TextStyle _style;
  TextScaler _textScaler;
  TextDirection _textDirection;
  Locale? _locale;
  Color _color;
  Color _unavailableColor;
  List<_PlacedTag> _placed = const [];
  String _semanticsLabel = '';

  void update({
    required List<String> tags,
    required bool translate,
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
    required Locale? locale,
    required Color color,
    required Color unavailableColor,
  }) {
    var changed = false;
    if (!_sameTags(_tags, tags)) {
      _tags = List.of(tags);
      changed = true;
    }
    if (_translate != translate) {
      _translate = translate;
      changed = true;
    }
    if (_style != style) {
      _style = style;
      changed = true;
    }
    if (_textScaler != textScaler) {
      _textScaler = textScaler;
      changed = true;
    }
    if (_textDirection != textDirection) {
      _textDirection = textDirection;
      changed = true;
    }
    if (_locale != locale) {
      _locale = locale;
      changed = true;
    }
    if (_color != color) {
      _color = color;
      changed = true;
    }
    if (_unavailableColor != unavailableColor) {
      _unavailableColor = unavailableColor;
      changed = true;
    }
    if (changed) {
      markNeedsLayout();
    }
  }

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final height = constraints.hasBoundedHeight ? constraints.maxHeight : 21.0;
    size = Size(width, height);
    final layoutKey = _TagLayoutKey(
      tags: _tags,
      translate: _translate,
      style: _style,
      textScaler: _textScaler,
      textDirection: _textDirection,
      locale: _locale,
      width: width,
      height: height,
      color: _color,
      unavailableColor: _unavailableColor,
    );
    final cachedLayout = _tagLayoutCache.remove(layoutKey);
    if (cachedLayout != null) {
      _tagLayoutCache[layoutKey] = cachedLayout;
      _placed = cachedLayout.placed;
      _semanticsLabel = cachedLayout.semanticsLabel;
      return;
    }
    final placed = <_PlacedTag>[];
    final labels = <String>[];
    final visibleRows = math.max(0, ((height + 3) / 24).floor());
    final maxChipWidth = width * 0.45;
    if (visibleRows == 0 || maxChipWidth <= 0) {
      _placed = placed;
      _semanticsLabel = '';
      return;
    }
    var row = 0;
    var x = 0.0;
    for (final rawTag in _tags) {
      final text =
          (_translate
                  ? TagsTranslation.translateTag(rawTag)
                  : rawTag.split(':').last)
              .displayText;
      final icon = _translate ? TagIcons.imageDataOfTag(rawTag) : null;
      final iconWidth = icon?.width ?? 0.0;
      final textMaxWidth = math.max(
        1.0,
        maxChipWidth - 8 - (icon != null ? iconWidth + 3 : 0),
      );
      final key = _TagTextKey(
        text,
        _style,
        _textScaler,
        _textDirection,
        _locale,
        textMaxWidth,
      );
      final painter = _tagTextPainter(key, style: _style);
      final chipWidth = math.min(
        maxChipWidth,
        8 + (icon != null ? iconWidth + 3 : 0) + painter.width,
      );
      if (x > 0 && x + chipWidth > width) {
        row++;
        x = 0;
      }
      if (row >= visibleRows) {
        break;
      }
      final left = _textDirection == TextDirection.rtl
          ? width - x - chipWidth
          : x;
      final top = row * 24.0;
      final chip = Rect.fromLTWH(left, top, chipWidth, 21);
      final iconRect = icon == null
          ? null
          : Rect.fromLTWH(left + 4, top + (21 - 12) / 2, iconWidth, 12);
      placed.add(
        _PlacedTag(
          painter: painter,
          chip: chip,
          textOffset: Offset(
            left + 4 + (icon != null ? iconWidth + 3 : 0),
            top + (21 - painter.height) / 2,
          ),
          color: rawTag == 'Unavailable' ? _unavailableColor : _color,
          icon: icon?.image,
          iconRect: iconRect,
        ),
      );
      labels.add(text);
      x += chipWidth + 4;
    }
    _placed = placed;
    _semanticsLabel = labels.join(', ');
    if (_tagLayoutCache.length >= _tagLayoutCacheLimit) {
      _tagLayoutCache.remove(_tagLayoutCache.keys.first);
    }
    _tagLayoutCache[layoutKey] = _TagLayout(_placed, _semanticsLabel);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final paint = Paint();
    final imagePaint = Paint()..filterQuality = FilterQuality.medium;
    for (final tag in _placed) {
      paint.color = tag.color;
      final chip = tag.chip.shift(offset);
      canvas.drawRRect(
        RRect.fromRectAndRadius(chip, const Radius.circular(8)),
        paint,
      );
      if (tag.icon != null && tag.iconRect != null) {
        final dst = tag.iconRect!.shift(offset);
        canvas.drawImageRect(
          tag.icon!,
          Rect.fromLTWH(
            0,
            0,
            tag.icon!.width.toDouble(),
            tag.icon!.height.toDouble(),
          ),
          dst,
          imagePaint,
        );
      }
      tag.painter.paint(canvas, tag.textOffset + offset);
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_semanticsLabel.isNotEmpty) {
      config.label = _semanticsLabel;
    }
  }
}

class _ReadingHistoryPainter extends CustomPainter {
  final int page;
  final int? maxPage;

  const _ReadingHistoryPainter(this.page, this.maxPage);

  @override
  void paint(Canvas canvas, Size size) {
    if (maxPage == null) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: "$page",
          style: TextStyle(fontSize: size.width * 0.8, color: Colors.white),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(
          (size.width - textPainter.width) / 2,
          (size.height - textPainter.height) / 2,
        ),
      );
    } else if (page == maxPage) {
      final paint = Paint()
        ..color = Colors.white
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(size.width * 0.2, size.height * 0.5),
        Offset(size.width * 0.45, size.height * 0.75),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * 0.45, size.height * 0.75),
        Offset(size.width * 0.85, size.height * 0.3),
        paint,
      );
    } else {
      final textPainter = TextPainter(
        text: TextSpan(
          text: "$page",
          style: TextStyle(fontSize: size.width * 0.8, color: Colors.white),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(canvas, const Offset(0, 0));
      final textPainter2 = TextPainter(
        text: TextSpan(
          text: "/$maxPage",
          style: TextStyle(fontSize: size.width * 0.5, color: Colors.white),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter2.layout();
      textPainter2.paint(
        canvas,
        Offset(
          size.width - textPainter2.width,
          size.height - textPainter2.height,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ReadingHistoryPainter ||
        oldDelegate.page != page ||
        oldDelegate.maxPage != maxPage;
  }
}

class SliverGridComics extends StatefulWidget {
  const SliverGridComics({
    super.key,
    required this.comics,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.badgeOnCover = false,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.selections,
    this.footerBuilder,
    this.tileWrapper,
    this.showOnlineFavoriteStatus = false,
    this.applyBlockedWordsFilter = true,
  });

  final List<Comic> comics;

  final Widget Function(BuildContext, int, Widget)? tileWrapper;

  final Widget Function(Comic comic)? footerBuilder;

  final Map<Comic, bool>? selections;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final bool badgeOnCover;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic)? onTap;

  final void Function(Comic)? onLongPressed;

  final bool showOnlineFavoriteStatus;

  final bool applyBlockedWordsFilter;

  @override
  State<SliverGridComics> createState() => _SliverGridComicsState();
}

class _SliverGridComicsState extends State<SliverGridComics> {
  final _blockedFilter = BlockedComicFilter<Comic>();

  List<Comic> comics = const [];

  void _updateComics() {
    comics = widget.applyBlockedWordsFilter
        ? _blockedFilter.apply(widget.comics)
        : widget.comics;
  }

  @override
  void didUpdateWidget(covariant SliverGridComics oldWidget) {
    // History equality intentionally ignores mutable metadata such as cover
    // and title. A new list from HistoryPage must still replace the tile
    // objects so their image-provider keys use the refreshed cover URL.
    _updateComics();
    super.didUpdateWidget(oldWidget);
  }

  @override
  void initState() {
    _updateComics();
    super.initState();
  }

  void update() {
    if (mounted) setState(_updateComics);
  }

  @override
  Widget build(BuildContext context) {
    return _SliverGridComics(
      comics: comics,
      selection: widget.selections,
      footerBuilder: widget.footerBuilder,
      onLastItemBuild: widget.onLastItemBuild,
      badgeBuilder: widget.badgeBuilder,
      badgeOnCover: widget.badgeOnCover,
      menuBuilder: widget.menuBuilder,
      onTap: widget.onTap,
      onLongPressed: widget.onLongPressed,
      tileWrapper: widget.tileWrapper,
      showOnlineFavoriteStatus: widget.showOnlineFavoriteStatus,
    );
  }
}

class _SliverGridComics extends StatelessWidget {
  const _SliverGridComics({
    required this.comics,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.badgeOnCover = false,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.selection,
    this.footerBuilder,
    this.tileWrapper,
    this.showOnlineFavoriteStatus = false,
  });

  final List<Comic> comics;

  final Widget Function(BuildContext, int, Widget)? tileWrapper;

  final Widget Function(Comic comic)? footerBuilder;

  final Map<Comic, bool>? selection;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final bool badgeOnCover;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic)? onTap;

  final void Function(Comic)? onLongPressed;

  final bool showOnlineFavoriteStatus;

  @override
  Widget build(BuildContext context) {
    Map<Key, int>? indexByKey;
    return SliverGrid(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final comic = comics[index];
          if (index == comics.length - 1) {
            onLastItemBuild?.call();
          }
          var badge = badgeBuilder?.call(comic);
          final isSelected = selection?[comic] ?? false;
          Widget tile = ComicTile(
            comic: comic,
            badge: badge,
            badgeOnCover: badgeOnCover,
            footer: footerBuilder == null ? null : () => footerBuilder!(comic),
            menuOptions: menuBuilder == null ? null : () => menuBuilder!(comic),
            onTap: onTap != null ? () => onTap!(comic) : null,
            onLongPressed: onLongPressed != null
                ? () => onLongPressed!(comic)
                : null,
            showOnlineFavoriteStatus: showOnlineFavoriteStatus,
          );
          if (tileWrapper != null) {
            tile = tileWrapper!(context, index, tile);
          }
          final hasSelection = selection != null && selection!.isNotEmpty;
          return AnimatedContainer(
            key: ValueKey(comicIdentityKey(comic)),
            duration: hasSelection ? AppMotion.micro(context) : Duration.zero,
            curve: AppMotion.microCurve,
            decoration: hasSelection && isSelected
                ? BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.secondaryContainer.toOpacity(0.72),
                    borderRadius: BorderRadius.circular(12),
                  )
                : null,
            margin: const EdgeInsets.all(4),
            child: tile,
          );
        },
        childCount: comics.length,
        findChildIndexCallback: (key) {
          indexByKey ??= {
            for (var i = 0; i < comics.length; i++)
              ValueKey(comicIdentityKey(comics[i])): i,
          };
          return indexByKey![key];
        },
      ),
      gridDelegate: SliverGridDelegateWithComics(),
    );
  }
}

String comicIdentityKey(Comic comic) => '${comic.sourceKey}\u0000${comic.id}';

class BlockedComicFilter<T extends Comic> {
  List<T>? _source;
  List<String> _blockedWords = const [];
  List<T> _result = const [];

  List<T> apply(
    List<T> source, {
    String? Function(Comic comic, List<String> blockedWords)? matcher,
  }) {
    final raw = appdata.settings['blockedWords'] as List;
    var sameWords = raw.length == _blockedWords.length;
    if (sameWords) {
      for (var i = 0; i < raw.length; i++) {
        if (raw[i] != _blockedWords[i]) {
          sameWords = false;
          break;
        }
      }
    }
    if (!sameWords) {
      _blockedWords = List<String>.from(raw);
    }
    final sameSource = _isSameSource(source);
    if (_blockedWords.isEmpty) {
      _source = source;
      return _result = source;
    }
    if (sameSource && sameWords) {
      _source = source;
      return _result;
    }
    _source = source;
    final isBlockedBy = matcher ?? findBlockedWord;
    return _result = [
      for (final comic in source)
        if (isBlockedBy(comic, _blockedWords) == null) comic,
    ];
  }

  bool _isSameSource(List<T> source) {
    final previous = _source;
    if (previous == null) return false;
    if (identical(previous, source)) return true;
    // Pages such as explore and continuous lists rebuild an equal list of the
    // same comic instances; treat that as the same source instead of rescanning.
    if (previous.length != source.length) return false;
    for (var i = 0; i < source.length; i++) {
      if (!identical(previous[i], source[i])) return false;
    }
    return true;
  }
}

String? findBlockedWord(Comic item, List<String> blockedWords) {
  for (final word in blockedWords) {
    if (item.title.contains(word)) {
      return word;
    }
    if (item.subtitle?.contains(word) ?? false) {
      return word;
    }
    if (item.description.contains(word)) {
      return word;
    }
    for (final tag in item.tags ?? const <String>[]) {
      if (tag == word) {
        return word;
      }
      if (tag.contains(':')) {
        final part = tag.split(':')[1];
        if (part == word) {
          return word;
        }
      }
    }
  }
  return null;
}

String? isBlocked(Comic item) => findBlockedWord(
  item,
  List<String>.from(appdata.settings['blockedWords'] as List),
);

class ComicList extends StatefulWidget {
  const ComicList({
    super.key,
    this.loadPage,
    this.loadNext,
    this.leadingSliver,
    this.trailingSliver,
    this.errorLeading,
    this.menuBuilder,
    this.controller,
    this.refreshHandlerCallback,
    this.enablePageStorage = false,
    this.showOnlineFavoriteStatus = false,
  });

  final Future<Res<List<Comic>>> Function(int page)? loadPage;

  final Future<Res<List<Comic>>> Function(String? next)? loadNext;

  final Widget? leadingSliver;

  final Widget? trailingSliver;

  final Widget? errorLeading;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final ScrollController? controller;

  final void Function(VoidCallback c)? refreshHandlerCallback;

  final bool enablePageStorage;

  final bool showOnlineFavoriteStatus;

  @override
  State<ComicList> createState() => ComicListState();
}

class ComicListState extends State<ComicList> {
  int? _maxPage;

  final Map<int, List<Comic>> _data = {};

  int _page = 1;

  String? _error;

  final Map<int, bool> _loading = {};

  String? _nextUrl;

  late bool enablePageStorage = widget.enablePageStorage;

  Map<String, dynamic> get state => {
    'maxPage': _maxPage,
    'data': _data,
    'page': _page,
    'error': _error,
    'loading': _loading,
    'nextUrl': _nextUrl,
  };

  void restoreState(Map<String, dynamic>? state) {
    if (state == null || !enablePageStorage) {
      return;
    }
    _maxPage = state['maxPage'];
    _data.clear();
    _data.addAll(state['data']);
    _page = state['page'];
    _error = state['error'];
    _loading.clear();
    _loading.addAll(state['loading']);
    _nextUrl = state['nextUrl'];
  }

  void storeState() {
    if (enablePageStorage) {
      PageStorage.of(context).writeState(context, state);
    }
  }

  void refresh() {
    _data.clear();
    _page = 1;
    _maxPage = null;
    _error = null;
    _nextUrl = null;
    _loading.clear();
    storeState();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    restoreState(PageStorage.of(context).readState(context));
    widget.refreshHandlerCallback?.call(refresh);
  }

  void remove(Comic c) {
    List<Comic>? withoutFirst(List<Comic>? source) {
      if (source == null) return null;
      final index = source.indexOf(c);
      if (index == -1) return null;
      return List<Comic>.of(source)..removeAt(index);
    }

    final current = withoutFirst(_data[_page]);
    if (current != null) {
      _data[_page] = current;
    } else {
      for (final entry in _data.entries) {
        final updated = withoutFirst(entry.value);
        if (updated != null) {
          _data[entry.key] = updated;
          break;
        }
      }
    }
    setState(() {});
  }

  Widget _buildPageSelector() {
    return Row(
      children: [
        FilledButton(
          onPressed: _page > 1
              ? () {
                  setState(() {
                    _error = null;
                    _page--;
                  });
                }
              : null,
          child: Text("Back".tl),
        ).fixWidth(84),
        Expanded(
          child: Center(
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  String value = '';
                  showAppDialog(
                    context: App.rootContext,
                    builder: (context) {
                      return ContentDialog(
                        title: "Jump to page".tl,
                        content: TextField(
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: "Page".tl),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (v) {
                            value = v;
                          },
                        ).paddingHorizontal(16),
                        actions: [
                          Button.filled(
                            onPressed: () {
                              Navigator.of(context).pop();
                              var page = int.tryParse(value);
                              if (page == null) {
                                context.showMessage(message: "Invalid page".tl);
                              } else {
                                if (page > 0 &&
                                    (_maxPage == null || page <= _maxPage!)) {
                                  setState(() {
                                    _error = null;
                                    _page = page;
                                  });
                                } else {
                                  context.showMessage(
                                    message: "Invalid page".tl,
                                  );
                                }
                              }
                            },
                            child: Text("Jump".tl),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Text("Page $_page / ${_maxPage ?? '?'}"),
                ),
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: _page < (_maxPage ?? (_page + 1))
              ? () {
                  setState(() {
                    _error = null;
                    _page++;
                  });
                }
              : null,
          child: Text("Next".tl),
        ).fixWidth(84),
      ],
    ).paddingVertical(8).paddingHorizontal(16);
  }

  Widget _buildSliverPageSelector() {
    return SliverToBoxAdapter(child: _buildPageSelector());
  }

  Future<void> _loadPage(int page) async {
    if (widget.loadPage == null && widget.loadNext == null) {
      _error = "loadPage and loadNext can't be null at the same time";
      Future.microtask(() {
        setState(() {});
      });
    }
    if (_data[page] != null || _loading[page] == true) {
      return;
    }
    _loading[page] = true;
    try {
      if (widget.loadPage != null) {
        var res = await widget.loadPage!(page);
        if (!mounted) return;
        if (res.success) {
          if (res.data.isEmpty) {
            setState(() {
              _data[page] = const [];
              _maxPage ??= page;
            });
          } else {
            setState(() {
              _data[page] = res.data;
              if (res.subData != null && res.subData is int) {
                _maxPage = res.subData;
              }
            });
          }
        } else {
          setState(() {
            _error = res.errorMessage ?? "Unknown error".tl;
          });
        }
      } else {
        try {
          while (_data[page] == null) {
            await _fetchNext();
          }
          if (mounted) {
            setState(() {});
          }
        } catch (e) {
          if (mounted) {
            setState(() {
              _error = e.toString();
            });
          }
        }
      }
    } finally {
      _loading[page] = false;
      storeState();
    }
  }

  Future<void> _fetchNext() async {
    var res = await widget.loadNext!(_nextUrl);
    _data[_data.length + 1] = res.data;
    if (res.subData == null) {
      _maxPage = _data.length;
    } else {
      _nextUrl = res.subData;
    }
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicListDisplayMode'];
    return type == 'paging' ? buildPagingMode() : buildContinuousMode();
  }

  Widget buildPagingMode() {
    if (_error != null) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
              },
            ),
          ),
        ],
      );
    }
    if (_data[_page] == null) {
      _loadPage(_page);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    return SmoothCustomScrollView(
      key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
      controller: widget.controller,
      slivers: [
        if (widget.leadingSliver != null) widget.leadingSliver!,
        if (_maxPage != 1) _buildSliverPageSelector(),
        SliverGridComics(
          comics: _data[_page] ?? const [],
          menuBuilder: widget.menuBuilder,
          showOnlineFavoriteStatus: widget.showOnlineFavoriteStatus,
        ),
        if (_data[_page]!.length > 6 && _maxPage != 1)
          _buildSliverPageSelector(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }

  Widget buildContinuousMode() {
    if (_error != null && _data.isEmpty) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
              },
            ),
          ),
        ],
      );
    }
    if (_data[1] == null) {
      _loadPage(1);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    return SmoothCustomScrollView(
      key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
      controller: widget.controller,
      slivers: [
        if (widget.leadingSliver != null) widget.leadingSliver!,
        SliverGridComics(
          comics: _data.values.expand((element) => element).toList(),
          menuBuilder: widget.menuBuilder,
          showOnlineFavoriteStatus: widget.showOnlineFavoriteStatus,
          onLastItemBuild: () {
            if (_error == null &&
                (_maxPage == null || _data.length < _maxPage!)) {
              _loadPage(_data.length + 1);
            }
          },
        ),
        if (_error != null)
          SliverToBoxAdapter(
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.error_outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!, maxLines: 3)),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _error = null;
                      });
                    },
                    child: Text("Retry".tl),
                  ),
                ),
              ],
            ).paddingHorizontal(16).paddingVertical(8),
          )
        else if (_maxPage == null || _data.length < _maxPage!)
          const SliverListLoadingIndicator(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }
}

class StarRating extends StatelessWidget {
  const StarRating({
    super.key,
    required this.value,
    this.onTap,
    this.size = 20,
  });

  final double value;

  final VoidCallback? onTap;

  final double size;

  @override
  Widget build(BuildContext context) {
    var interval = size * 0.1;
    var value = this.value;
    if (value.isNaN) {
      value = 0;
    }
    var child = SizedBox(
      height: size,
      width: size * 5 + interval * 4,
      child: Row(
        children: [
          for (var i = 0; i < 5; i++)
            _Star(
              value: (value - i).clamp(0.0, 1.0),
              size: size,
            ).paddingRight(i == 4 ? 0 : interval),
        ],
      ),
    );
    return onTap == null ? child : GestureDetector(onTap: onTap, child: child);
  }
}

class _Star extends StatelessWidget {
  const _Star({required this.value, required this.size});

  final double value;

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Icon(
            Icons.star_outline,
            size: size,
            color: context.colorScheme.secondary,
          ),
          ClipRect(
            clipper: _StarClipper(value),
            child: Icon(
              Icons.star,
              size: size,
              color: context.colorScheme.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StarClipper extends CustomClipper<Rect> {
  final double value;

  _StarClipper(this.value);

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, size.width * value, size.height);
  }

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) {
    return oldClipper is! _StarClipper || oldClipper.value != value;
  }
}

class RatingWidget extends StatefulWidget {
  final int count;

  final double maxRating;

  final double value;

  final double size;

  final double padding;

  final bool selectable;

  final ValueChanged<double> onRatingUpdate;

  const RatingWidget({
    super.key,
    this.maxRating = 10.0,
    this.count = 5,
    this.value = 10.0,
    this.size = 20,
    required this.padding,
    this.selectable = false,
    required this.onRatingUpdate,
  });

  @override
  State<RatingWidget> createState() => _RatingWidgetState();
}

class _RatingWidgetState extends State<RatingWidget> {
  double value = 10;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (PointerDownEvent event) {
        double x = event.localPosition.dx;
        if (x < 0) x = 0;
        pointValue(x);
      },
      onPointerMove: (PointerMoveEvent event) {
        double x = event.localPosition.dx;
        if (x < 0) x = 0;
        pointValue(x);
      },
      onPointerUp: (_) {},
      behavior: HitTestBehavior.deferToChild,
      child: buildRowRating(),
    );
  }

  void pointValue(double dx) {
    if (!widget.selectable) {
      return;
    }
    if (dx >=
        widget.size * widget.count + widget.padding * (widget.count - 1)) {
      value = widget.maxRating;
    } else {
      for (double i = 1; i < widget.count + 1; i++) {
        if (dx > widget.size * i + widget.padding * (i - 1) &&
            dx < widget.size * i + widget.padding * i) {
          value = i * (widget.maxRating / widget.count);
          break;
        } else if (dx > widget.size * (i - 1) + widget.padding * (i - 1) &&
            dx < widget.size * i + widget.padding * i) {
          value =
              (dx - widget.padding * (i - 1)) /
              (widget.size * widget.count) *
              widget.maxRating;
          break;
        }
      }
    }
    if (value % 1 >= 0.5) {
      value = value ~/ 1 + 1;
    } else {
      value = (value ~/ 1).toDouble();
    }
    if (value < 0) {
      value = 0;
    } else if (value > 10) {
      value = 10;
    }
    setState(() {
      widget.onRatingUpdate(value);
    });
  }

  int fullStars() {
    return (value / (widget.maxRating / widget.count)).floor();
  }

  double star() {
    if (widget.count / fullStars() == widget.maxRating / value) {
      return 0;
    }
    return (value % (widget.maxRating / widget.count)) /
        (widget.maxRating / widget.count);
  }

  List<Widget> buildRow() {
    int full = fullStars();
    List<Widget> children = [];
    for (int i = 0; i < full; i++) {
      children.add(
        Icon(
          Icons.star,
          size: widget.size,
          color: context.colorScheme.secondary,
        ),
      );
      if (i < widget.count - 1) {
        children.add(SizedBox(width: widget.padding));
      }
    }
    if (full < widget.count) {
      children.add(
        ClipRect(
          clipper: _SMClipper(rating: star() * widget.size),
          child: Icon(
            Icons.star,
            size: widget.size,
            color: context.colorScheme.secondary,
          ),
        ),
      );
    }

    return children;
  }

  List<Widget> buildNormalRow() {
    List<Widget> children = [];
    for (int i = 0; i < widget.count; i++) {
      children.add(
        Icon(
          Icons.star_border,
          size: widget.size,
          color: context.colorScheme.secondary,
        ),
      );
      if (i < widget.count - 1) {
        children.add(SizedBox(width: widget.padding));
      }
    }
    return children;
  }

  Widget buildRowRating() {
    return Stack(
      children: <Widget>[
        Row(children: buildNormalRow()),
        Row(children: buildRow()),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    value = widget.value;
  }
}

class _SMClipper extends CustomClipper<Rect> {
  final double rating;

  _SMClipper({required this.rating});

  @override
  Rect getClip(Size size) {
    return Rect.fromLTRB(0.0, 0.0, rating, size.height);
  }

  @override
  bool shouldReclip(_SMClipper oldClipper) {
    return rating != oldClipper.rating;
  }
}

class SimpleComicTile extends StatelessWidget {
  const SimpleComicTile({
    super.key,
    required this.comic,
    this.onTap,
    this.withTitle = false,
    this.coverHeight = 136,
  });

  final Comic comic;

  final void Function()? onTap;

  final bool withTitle;

  final double coverHeight;

  @override
  Widget build(BuildContext context) {
    var image = _findImageProvider(comic);

    Widget child = image == null
        ? const SizedBox()
        : AnimatedImage(
            image: image,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
          );

    child = Container(
      width: coverHeight * 98 / 136,
      height: coverHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: Theme.of(context).colorScheme.secondaryContainer,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );

    child = AnimatedTapRegion(
      borderRadius: 8,
      onTap:
          onTap ??
          () {
            context.to(() => _comicPage(comic));
          },
      child: child,
    );

    child = GestureDetector(
      onLongPress: () {
        final renderBox = context.findRenderObject() as RenderBox;
        final size = renderBox.size;
        final location = renderBox.localToGlobal(
          Offset((size.width - 242) / 2, size.height / 2),
        );
        ComicTile(comic: comic).showMenu(location, context);
      },
      child: child,
    );

    if (withTitle) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 4),
          SizedBox(
            width: coverHeight * 92 / 136,
            child: Center(
              child: Text(
                comic.title.replaceAll('\n', '').displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      );
    }

    return child;
  }
}
