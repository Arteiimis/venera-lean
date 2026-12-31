import 'dart:async';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:shimmer_animation/shimmer_animation.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/comic_author_link.dart';
import 'package:venera/components/comment_widgets.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/read_later.dart';
import 'package:venera/utils/chapter_visibility.dart';
import 'package:venera/utils/chapter_order.dart';
import 'package:venera/components/chapter_order_button.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/cache.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tag_icons.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';
import 'dart:math' as math;

part 'comments_page.dart';

part 'chapters.dart';

part 'thumbnails.dart';

part 'favorite.dart';

part 'comments_preview.dart';

part 'actions.dart';

part 'cover_viewer.dart';

class ComicPage extends StatefulWidget {
  const ComicPage({
    super.key,
    required this.id,
    required this.sourceKey,
    this.cover,
    this.title,
    this.initialReaderPage,
  });

  final String id;

  final String sourceKey;

  final String? cover;

  final String? title;

  final int? initialReaderPage;

  @override
  State<ComicPage> createState() => _ComicPageState();
}

class _ComicPageState extends LoadingState<ComicPage, ComicDetails>
    with _ComicPageActions {
  @override
  History? history;

  final ValueNotifier<bool> _showAppbarTitle = ValueNotifier(false);

  var scrollController = ScrollController();

  bool isDownloaded = false;

  final ValueNotifier<bool> _showFAB = ValueNotifier(false);
  bool _openedLinkPage = false;
  bool _favoriteFoldersRequested = false;

  @override
  bool get hasHistory =>
      history != null && (history!.ep > 1 || history!.page > 1);

  @override
  void onReadEnd() {
    history ??= HistoryManager().find(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    update();
  }

  @override
  Widget buildLoading() {
    return _ComicPageLoadingPlaceHolder(
      cover: widget.cover,
      title: widget.title,
      sourceKey: widget.sourceKey,
      cid: widget.id,
    );
  }

  @override
  Widget buildError() {
    final isDownloaded = LocalManager().isDownloaded(
      widget.id,
      ComicType.fromKey(widget.sourceKey),
    );
    Widget? action;
    if (isDownloaded) {
      action = FilledButton.tonal(
        child: Text("Read".tl),
        onPressed: () {
          final localComic = LocalManager().find(
            widget.id,
            ComicType.fromKey(widget.sourceKey),
          );
          if (localComic == null) {
            context.showMessage(message: "Local comic not found".tl);
            return;
          }
          localComic.read();
        },
      );
    }
    return NetworkError(message: error!, retry: retry, action: action);
  }

  @override
  void initState() {
    scrollController.addListener(onScroll);
    super.initState();
  }

  @override
  void dispose() {
    scrollController.removeListener(onScroll);
    _showFAB.dispose();
    _showAppbarTitle.dispose();
    super.dispose();
  }

  @override
  void update() {
    setState(() {});
  }

  @override
  ComicDetails get comic => data!;

  String get cover => comic.cover;

  void onScroll() {
    if (!scrollController.hasClients) return;
    var offset =
        scrollController.position.pixels -
        scrollController.position.minScrollExtent;
    _showFAB.value = offset > 0;
    _showAppbarTitle.value = offset > 100;
  }

  var isFirst = true;

  @override
  Widget buildContent(BuildContext context, ComicDetails data) {
    return Scaffold(
      floatingActionButton: ValueListenableBuilder<bool>(
        valueListenable: _showFAB,
        builder: (context, show, _) => show
            ? FloatingActionButton(
                onPressed: () {
                  scrollController.animateTo(
                    0,
                    duration: AppMotion.standard(context),
                    curve: AppMotion.standardCurve,
                  );
                },
                child: const Icon(Icons.arrow_upward),
              )
            : const SizedBox.shrink(),
      ),
      body: SmoothCustomScrollView(
        controller: scrollController,
        slivers: [
          ...buildTitle(),
          buildActions(),
          buildDescription(),
          buildInfo(),
          buildChapters(),
          buildComments(),
          buildThumbnails(),
          buildRecommend(),
          SliverPadding(
            padding: EdgeInsets.only(bottom: context.padding.bottom + 80),
          ),
        ],
      ),
    );
  }

  @override
  Future<Res<ComicDetails>> loadData() async {
    if (widget.sourceKey == 'local') {
      var localComic = LocalManager().find(widget.id, ComicType.local);
      if (localComic == null) {
        return const Res.error('Local comic not found');
      }
      var history = HistoryManager().find(widget.id, ComicType.local);
      if (isFirst) {
        Future.microtask(() {
          App.rootContext.to(() {
            return Reader(
              type: ComicType.local,
              cid: widget.id,
              name: localComic.title,
              chapters: localComic.chapters,
              initialPage: history?.page,
              initialChapter: history?.ep,
              initialChapterGroup: history?.group,
              history:
                  history ??
                  History.fromModel(model: localComic, ep: 0, page: 0),
              author: localComic.subTitle ?? '',
              tags: localComic.tags,
            );
          });
          App.mainNavigatorKey!.currentContext!.pop();
        });
        isFirst = false;
      }
      await Future.delayed(const Duration(milliseconds: 200));
      return const Res.error('Local comic');
    }
    var comicSource = ComicSource.find(widget.sourceKey);
    if (comicSource == null) {
      return const Res.error('Comic source not found');
    }
    isAddToLocalFav = LocalFavoritesManager().isExist(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    history = HistoryManager().find(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    return comicSource.loadComicInfo!(widget.id);
  }

  @override
  Future<void> onDataLoaded() async {
    isLiked = comic.isLiked ?? false;
    isFavorite = comic.isFavorite ?? false;
    if (comic.isFavorite == true) {
      NetworkFavoriteStatusManager().setFavorite(
        widget.sourceKey,
        comic.id,
        true,
      );
    } else if (comic.isFavorite == null &&
        comicSource.favoriteData?.loadFolders != null &&
        comicSource.isLogged) {
      _loadFavoriteFoldersAfterFrame();
    } else if (comic.isFavorite == false &&
        comicSource.favoriteData != null &&
        comicSource.isLogged) {
      NetworkFavoriteStatusManager().setFavorite(
        widget.sourceKey,
        comic.id,
        false,
      );
    }
    if (comic.chapters == null) {
      isDownloaded = LocalManager().isDownloaded(comic.id, comic.comicType, 0);
    }
    hasLocalCopy = LocalManager().find(comic.id, comic.comicType) != null;
    final page = widget.initialReaderPage;
    if (!_openedLinkPage && page != null && page > 0) {
      _openedLinkPage = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) read(1, page);
      });
    }
  }

  // loadFolders runs source JS/network; awaiting it here keeps the skeleton up
  // past the first content frame, so collect favorite folders afterwards.
  void _loadFavoriteFoldersAfterFrame() {
    if (_favoriteFoldersRequested) return;
    _favoriteFoldersRequested = true;
    final loadFolders = comicSource.favoriteData!.loadFolders!;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      var res = await loadFolders(comic.id);
      if (!mounted) return;
      if (!res.error && res.subData is List) {
        final favorited = List<String>.from(res.subData as List);
        isFavorite = favorited.isNotEmpty;
        _loadedFolders = res.data;
        _loadedFavorited = favorited;
        NetworkFavoriteStatusManager().setFavorite(
          widget.sourceKey,
          comic.id,
          isFavorite,
        );
        update();
      }
    });
  }

  Iterable<Widget> buildTitle() sync* {
    final titleDuration = AppMotion.micro(context);
    yield SliverAppbar(
      title: ValueListenableBuilder<bool>(
        valueListenable: _showAppbarTitle,
        builder: (context, show, child) => AnimatedOpacity(
          opacity: show ? 1.0 : 0.0,
          duration: titleDuration,
          curve: AppMotion.microCurve,
          child: child,
        ),
        child: Text(comic.title.displayText),
      ),
      actions: [
        IconButton(
          onPressed: showMoreActions,
          icon: const Icon(Icons.more_horiz),
        ),
      ],
    );

    yield const SliverPadding(padding: EdgeInsets.only(top: 8));

    yield SliverLazyToBoxAdapter(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 16),
          GestureDetector(
            onTap: () => _viewCover(context),
            onLongPress: () => _saveCover(context),
            child: Container(
              decoration: BoxDecoration(
                color: context.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: context.colorScheme.outlineVariant,
                    blurRadius: 1,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              height: 144,
              width: 144 * 0.72,
              clipBehavior: Clip.antiAlias,
              child: AnimatedImage(
                image: CachedImageProvider(
                  cover,
                  sourceKey: comic.sourceKey,
                  cid: comic.id,
                ),
                width: double.infinity,
                height: double.infinity,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(comic.title.displayText, style: ts.s18),
                if (comic.subTitle != null)
                  ComicAuthorLink(
                    comic: comic,
                    style: ts.s14,
                  ).paddingVertical(4),
                Text(
                  (ComicSource.find(comic.sourceKey)?.name) ?? '',
                  style: ts.s12.secondary(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _historyLocationText(History current) {
    final page = current.page;
    final ep = current.ep;
    final group = current.group;
    final chapters = comic.chapters;
    if (chapters == null) return 'P$page';
    var epName = 'E$ep';
    String? groupName;
    try {
      if (group == null) {
        epName = chapters.titles.elementAt(
          math.min(ep - 1, chapters.length - 1),
        );
      } else {
        groupName = chapters.groups.elementAt(group - 1);
        epName = chapters.getGroupByIndex(group - 1).values.elementAt(ep - 1);
      }
    } catch (e) {
      // ignore
    }
    return groupName == null
        ? '${epName.displayText} P$page'
        : '${groupName.displayText} ${epName.displayText} P$page';
  }

  Widget buildActions() {
    final isCompact = context.contentSize == ContentSize.compact;
    final colors = context.colorScheme;
    final historyLocation = hasHistory ? _historyLocationText(history!) : null;
    final canDownload = !isDownloaded;
    final canReDownload = hasLocalCopy || isDownloaded;

    _ActionButton primaryAction({bool fill = false}) => _ActionButton(
      fill: fill,
      kind: _ActionButtonKind.primary,
      icon: Icon(hasHistory ? Icons.menu_book : Icons.play_arrow, size: 18),
      text: (hasHistory ? 'Continue' : 'Start').tl,
      detail: historyLocation,
      onPressed: hasHistory ? continueRead : read,
      onLongPressed: hasHistory ? () => read() : null,
    );
    _ActionButton downloadAction() => _ActionButton(
      kind: _ActionButtonKind.outlined,
      icon: const Icon(Icons.download, size: 18),
      text: 'Download'.tl,
      onPressed: download,
    );
    _ActionButton reDownloadAction() => _ActionButton(
      kind: _ActionButtonKind.outlined,
      icon: const Icon(Icons.refresh, size: 18),
      text: 'Re-download'.tl,
      onPressed: () => download(replace: true),
    );
    _ActionButton favoriteAction({bool fill = false}) => _ActionButton(
      fill: fill,
      icon: const Icon(Icons.bookmark_outline_outlined, size: 18),
      activeIcon: const Icon(Icons.bookmark, size: 18),
      isActive: isFavorite || isAddToLocalFav,
      text: 'Favorite'.tl,
      onPressed: openFavPanel,
      onLongPressed: quickFavorite,
    );
    final likeAction = data!.isLiked != null
        ? _ActionButton(
            icon: const Icon(Icons.favorite_border, size: 18),
            activeIcon: const Icon(Icons.favorite, size: 18),
            isActive: isLiked,
            text:
                ((data!.likesCount != null)
                        ? (data!.likesCount! + (isLiked ? 1 : 0))
                        : (isLiked ? 'Liked'.tl : 'Like'.tl))
                    .toString(),
            isLoading: isLiking,
            onPressed: likeOrUnlike,
          )
        : null;
    final commentsAction = comicSource.commentsLoader != null
        ? _ActionButton(
            icon: const Icon(Icons.comment, size: 18),
            text: (comic.commentCount ?? 'Comments'.tl).toString(),
            onPressed: showComments,
          )
        : null;

    final downloads = <Widget>[
      if (canDownload) downloadAction(),
      if (canReDownload) reDownloadAction(),
    ];

    final Widget toolbarChild;
    if (isCompact) {
      final children = <Widget>[
        Row(
          children: [
            Expanded(child: primaryAction(fill: true)),
            const SizedBox(width: 8),
            Expanded(child: favoriteAction(fill: true)),
          ],
        ),
      ];
      final secondary = <Widget>[...downloads, ?likeAction, ?commentsAction];
      if (secondary.isNotEmpty) {
        children.addAll([
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: secondary),
        ]);
      }
      toolbarChild = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    } else {
      toolbarChild = Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          primaryAction(),
          favoriteAction(),
          ...downloads,
          ?likeAction,
          ?commentsAction,
        ],
      );
    }
    final toolbar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: toolbarChild,
    );

    return SliverLazyToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          toolbar,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(
              height: 1,
              thickness: AppStroke.rule,
              color: colors.outlineVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildDescription() {
    if (comic.description == null || comic.description!.trim().isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return SliverLazyToBoxAdapter(
      child: Column(
        children: [
          ListTile(title: Text("Description".tl)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SelectableText(
              comic.description!.displayText,
            ).fixWidth(double.infinity),
          ),
          const SizedBox(height: 16),
          const Divider(),
        ],
      ),
    );
  }

  Widget buildInfo() {
    if (comic.tags.isEmpty &&
        comic.uploader == null &&
        comic.uploadTime == null &&
        comic.updateTime == null &&
        comic.maxPage == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }

    Widget buildTag({
      required String text,
      VoidCallback? onTap,
      bool isTitle = false,
      Widget? icon,
    }) {
      final colors = context.colorScheme;
      if (isTitle) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            text.displayText,
            style: AppText.labelSm.copyWith(
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
        );
      }
      final label = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon, const SizedBox(width: 6)],
            Flexible(
              child: Text(
                text.displayText,
                style: AppText.labelSm.copyWith(
                  leadingDistribution: TextLeadingDistribution.even,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      );
      final color = colors.surfaceContainer;
      if (onTap != null) {
        return Material(
          color: color,
          borderRadius: AppRadius.smAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: text));
              context.showMessage(message: "Copied".tl);
            },
            onSecondaryTapDown: (details) {
              showMenuX(context, details.globalPosition, [
                MenuEntry(
                  icon: Icons.remove_red_eye,
                  text: "View".tl,
                  onClick: onTap,
                ),
                MenuEntry(
                  icon: Icons.copy,
                  text: "Copy".tl,
                  onClick: () {
                    Clipboard.setData(ClipboardData(text: text));
                    context.showMessage(message: "Copied".tl);
                  },
                ),
              ]);
            },
            child: label,
          ),
        );
      }
      return Container(
        decoration: BoxDecoration(color: color, borderRadius: AppRadius.smAll),
        child: label,
      );
    }

    String formatTime(String time) {
      // Sources may append an opaque update identity after the timestamp
      // (for example MangaDex: `timestamp|chapter|language`). Display only
      // the human-readable timestamp while retaining the full value for
      // follow-updates comparisons.
      if (time.contains('|')) {
        time = time.split('|').first;
      }
      if (int.tryParse(time) != null) {
        var t = int.tryParse(time);
        String formatDate(DateTime value) {
          String two(int v) => v.toString().padLeft(2, '0');
          return "${value.year}-${value.month}-${value.day} "
              "${two(value.hour)}:${two(value.minute)}:${two(value.second)}";
        }

        if (t! > 1000000000000) {
          return formatDate(DateTime.fromMillisecondsSinceEpoch(t));
        } else {
          return formatDate(DateTime.fromMillisecondsSinceEpoch(t * 1000));
        }
      }
      if (time.contains('T') || time.contains('Z')) {
        var t = DateTime.parse(time);
        String two(int v) => v.toString().padLeft(2, '0');
        return "${t.year}-${t.month}-${t.day} "
            "${two(t.hour)}:${two(t.minute)}:${two(t.second)}";
      }
      return time;
    }

    Widget buildWrap({required List<Widget> children}) {
      return Wrap(
        runSpacing: 8,
        spacing: 8,
        children: children,
      ).paddingHorizontal(16).paddingBottom(8);
    }

    bool enableTranslation =
        App.locale.languageCode == 'zh' && comicSource.enableTagsTranslate;

    return SliverLazyToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(title: Text("Information".tl)),
          if (comic.stars != null)
            Row(
              children: [
                StarRating(value: comic.stars!, size: 24, onTap: starRating),
                const SizedBox(width: 8),
                Text(comic.stars!.toStringAsFixed(2)),
              ],
            ).paddingLeft(16).paddingVertical(8),
          for (var e in comic.tags.entries)
            buildWrap(
              children: [
                if (e.value.isNotEmpty)
                  buildTag(text: e.key.ts(comicSource.key), isTitle: true),
                for (var tag in e.value)
                  buildTag(
                    text: enableTranslation
                        ? TagsTranslation.translationTagWithNamespace(
                            tag,
                            e.key.toLowerCase(),
                          )
                        : tag,
                    icon: enableTranslation
                        ? TagIcons.image(e.key, tag, height: 16)
                        : null,
                    onTap: () => onTapTag(tag, e.key),
                  ),
              ],
            ),
          if (comic.uploader != null)
            buildWrap(
              children: [
                buildTag(text: 'Uploader'.tl, isTitle: true),
                buildTag(text: comic.uploader!),
              ],
            ),
          if (comic.uploadTime != null)
            buildWrap(
              children: [
                buildTag(text: 'Upload Time'.tl, isTitle: true),
                buildTag(text: formatTime(comic.uploadTime!)),
              ],
            ),
          if (comic.updateTime != null)
            buildWrap(
              children: [
                buildTag(text: 'Update Time'.tl, isTitle: true),
                buildTag(text: formatTime(comic.updateTime!)),
              ],
            ),
          if (comic.maxPage != null)
            buildWrap(
              children: [
                buildTag(text: 'Pages'.tl, isTitle: true),
                buildTag(text: comic.maxPage.toString()),
              ],
            ),
          const SizedBox(height: 12),
          const Divider(),
        ],
      ),
    );
  }

  Widget buildChapters() {
    if (comic.chapters == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return _ComicChapters(
      history: history,
      groupedMode: comic.chapters!.isGrouped,
    );
  }

  Widget buildThumbnails() {
    if (comic.thumbnails == null && comicSource.loadComicThumbnail == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return const _ComicThumbnails();
  }

  Widget buildRecommend() {
    if (comic.recommend == null || comic.recommend!.isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: ListTile(title: Text("Related".tl))),
        SliverGridComics(
          comics: comic.recommend!,
          showOnlineFavoriteStatus: true,
        ),
      ],
    );
  }

  Widget buildComments() {
    if (comic.comments == null || comic.comments!.isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return _CommentsPart(comments: comic.comments!, showMore: showComments);
  }

  void _viewCover(BuildContext context) {
    final imageProvider = CachedImageProvider(
      cover,
      sourceKey: comic.sourceKey,
      cid: comic.id,
    );

    context.to(
      () => _CoverViewer(imageProvider: imageProvider, title: comic.title),
    );
  }

  void _saveCover(BuildContext context) async {
    try {
      final imageProvider = CachedImageProvider(
        cover,
        sourceKey: comic.sourceKey,
        cid: comic.id,
      );

      final imageStream = imageProvider.resolve(const ImageConfiguration());
      final completer = Completer<Uint8List>();

      imageStream.addListener(
        ImageStreamListener((ImageInfo info, bool _) async {
          final byteData = await info.image.toByteData(
            format: ImageByteFormat.png,
          );
          if (byteData != null) {
            completer.complete(byteData.buffer.asUint8List());
          }
        }),
      );

      final data = await completer.future;
      final fileType = detectFileType(data);
      await saveFile(filename: "cover${fileType.ext}", data: data);
    } catch (e) {
      if (context.mounted) {
        context.showMessage(message: "Error".tl);
      }
    }
  }
}

enum _ActionButtonKind { neutral, outlined, primary }

const _actionButtonVisualHeight = 40.0;
const _actionButtonTargetHeight = 48.0;
const _actionButtonVerticalInset =
    (_actionButtonTargetHeight - _actionButtonVisualHeight) / 2;

class _ActionButtonShape extends ShapeBorder {
  const _ActionButtonShape();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final visual = Rect.fromLTRB(
      rect.left,
      rect.top + _actionButtonVerticalInset,
      rect.right,
      rect.bottom - _actionButtonVerticalInset,
    );
    if (visual.height <= 0) return Path();
    return const StadiumBorder().getOuterPath(
      visual,
      textDirection: textDirection,
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => const _ActionButtonShape();
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.text,
    required this.onPressed,
    this.onLongPressed,
    this.activeIcon,
    this.isActive,
    this.isLoading,
    this.kind = _ActionButtonKind.neutral,
    this.fill = false,
    this.detail,
  });

  final Widget icon;

  final Widget? activeIcon;

  final bool? isActive;

  final String text;

  final String? detail;

  final void Function() onPressed;

  final bool? isLoading;

  final void Function()? onLongPressed;

  final _ActionButtonKind kind;

  final bool fill;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final active = isActive ?? false;
    final loading = isLoading ?? false;
    final primary = kind == _ActionButtonKind.primary;
    final outlined = kind == _ActionButtonKind.outlined;
    final emphasized = primary || active;
    final foreground = emphasized
        ? colors.onPrimaryContainer
        : outlined
        ? colors.primary
        : colors.onSurface;
    final baseColor = outlined ? Colors.transparent : colors.surfaceContainer;
    final baseBorder = outlined
        ? colors.outline.withValues(alpha: 0.55)
        : colors.outline.withValues(alpha: 0.35);
    final labelStyle = AppText.labelSm.copyWith(
      fontWeight: emphasized || outlined ? FontWeight.w600 : FontWeight.w500,
      color: foreground,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _actionButtonTargetHeight),
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          enabled: !loading,
          child: InkWell(
            onTap: () {
              if (!loading) {
                onPressed();
              }
            },
            onLongPress: onLongPressed,
            customBorder: const _ActionButtonShape(),
            child: Center(
              widthFactor: fill ? null : 1,
              heightFactor: 1,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: emphasized ? 1 : 0),
                duration: AppMotion.micro(context),
                curve: AppMotion.microCurve,
                builder: (context, t, child) => Ink(
                  decoration: ShapeDecoration(
                    color: Color.lerp(baseColor, colors.primaryContainer, t),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: Color.lerp(
                          baseBorder,
                          colors.primary.withValues(alpha: 0.4),
                          t,
                        )!,
                        width: AppStroke.hairline,
                      ),
                    ),
                  ),
                  child: child,
                ),
                child: ConstrainedBox(
                  // Ink pads its child by the decoration border, so the pill
                  // is sized down to keep its visible height at 40px.
                  constraints: const BoxConstraints(
                    minHeight:
                        _actionButtonVisualHeight - AppStroke.hairline * 2,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Center(
                            child: loading
                                ? SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: foreground,
                                    ),
                                  )
                                : IconTheme.merge(
                                    data: IconThemeData(
                                      size: 18,
                                      color: foreground,
                                    ),
                                    child: emphasized
                                        ? (activeIcon ?? icon)
                                        : icon,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: fill ? double.infinity : 280,
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: text, style: labelStyle),
                                  if (detail != null)
                                    TextSpan(
                                      text: ' · $detail',
                                      style: labelStyle.copyWith(
                                        fontWeight: FontWeight.w500,
                                        color: foreground.withValues(
                                          alpha: 0.78,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectDownloadChapter extends StatefulWidget {
  const _SelectDownloadChapter(
    this.eps,
    this.finishSelect,
    this.downloadedEps, {
    this.replace = false,
    this.initialConvertToJxl = false,
  });

  final List<String> eps;
  final void Function(List<int>, bool) finishSelect;
  final List<int> downloadedEps;

  final bool replace;
  final bool initialConvertToJxl;

  @override
  State<_SelectDownloadChapter> createState() => _SelectDownloadChapterState();
}

class _SelectDownloadChapterState extends State<_SelectDownloadChapter> {
  List<int> selected = [];
  late bool convertToJxl;

  @override
  void initState() {
    convertToJxl = widget.initialConvertToJxl;
    if (widget.replace) {
      // A re-download starts from the chapters it can replace, so the common
      // case is one tap on "Download Selected".
      selected.addAll(widget.downloadedEps);
    }
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(
        title: Text((widget.replace ? "Re-download" : "Download").tl),
        backgroundColor: context.colorScheme.surfaceContainerLow,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (JxlTranscodeService.supported)
            SwitchListTile(
              title: Text("Convert to JPEG XL".tl),
              subtitle: Text("Slightly lossy; originals are deleted.".tl),
              value: convertToJxl,
              onChanged: (v) {
                setState(() {
                  convertToJxl = v;
                });
              },
            ),
          Expanded(
            child: SmoothScrollProvider(
              builder: (context, controller, physics) => ListView.builder(
                controller: controller,
                physics: physics,
                padding: EdgeInsets.zero,
                itemCount: widget.eps.length,
                itemBuilder: (context, i) {
                  return CheckboxListTile(
                    title: Text(widget.eps[i].displayText),
                    value:
                        selected.contains(i) ||
                        (!widget.replace && widget.downloadedEps.contains(i)),
                    onChanged:
                        !widget.replace && widget.downloadedEps.contains(i)
                        ? null
                        : (v) {
                            setState(() {
                              if (selected.contains(i)) {
                                selected.remove(i);
                              } else {
                                selected.add(i);
                              }
                            });
                          },
                  );
                },
              ),
            ),
          ),
          Container(
            height: 50,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: context.colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 16),
                Expanded(
                  child: TextButton(
                    onPressed: () {
                      var res = <int>[];
                      for (int i = 0; i < widget.eps.length; i++) {
                        if (widget.replace ||
                            !widget.downloadedEps.contains(i)) {
                          res.add(i);
                        }
                      }
                      widget.finishSelect(res, convertToJxl);
                      context.pop();
                    },
                    child: Text("Download All".tl),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () {
                            widget.finishSelect(selected, convertToJxl);
                            context.pop();
                          },
                    child: Text("Download Selected".tl),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            ),
          ),
          SizedBox(height: MediaQuery.of(context).padding.bottom),
        ],
      ),
    );
  }
}

class _ComicPageLoadingPlaceHolder extends StatelessWidget {
  const _ComicPageLoadingPlaceHolder({
    this.cover,
    this.title,
    required this.sourceKey,
    required this.cid,
  });

  final String? cover;

  final String? title;

  final String sourceKey;

  final String cid;

  @override
  Widget build(BuildContext context) {
    Widget buildContainer(
      double? width,
      double? height, {
      Color? color,
      double? radius,
    }) {
      return Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: color ?? context.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(radius ?? 4),
        ),
      );
    }

    final content = Column(
      children: [
        Appbar(title: Text(""), backgroundColor: context.colorScheme.surface),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(width: 16),
            buildImage(context),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Text((title ?? "").displayText, style: ts.s18)
                  else
                    buildContainer(200, 25),
                  const SizedBox(height: 8),
                  buildContainer(80, 20),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (context.contentSize == ContentSize.compact)
          Row(
            children: [
              Expanded(child: buildContainer(null, 36, radius: 18)),
              const SizedBox(width: 16),
              Expanded(child: buildContainer(null, 36, radius: 18)),
            ],
          ).paddingHorizontal(16),
        const Divider(),
        const SizedBox(height: 8),
        Center(
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
          ).fixHeight(24).fixWidth(24),
        ),
      ],
    );
    return MediaQuery.disableAnimationsOf(context)
        ? content
        : RepaintBoundary(
            child: Shimmer(
              color: context.isDarkMode ? Colors.grey.shade700 : Colors.white,
              child: content,
            ),
          );
  }

  Widget buildImage(BuildContext context) {
    Widget child;
    if (cover != null) {
      child = AnimatedImage(
        image: CachedImageProvider(cover!, sourceKey: sourceKey, cid: cid),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
      );
    } else {
      child = const SizedBox();
    }

    return Container(
      decoration: BoxDecoration(
        color: context.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: context.colorScheme.outlineVariant,
            blurRadius: 1,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      height: 144,
      width: 144 * 0.72,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
