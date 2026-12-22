part of 'image_favorites_page.dart';

class _ImageFavoritesItem extends StatefulWidget {
  const _ImageFavoritesItem({
    super.key,
    required this.imageFavoritesComic,
    required this.selection,
    required this.addSelected,
    required this.multiSelectMode,
    required this.finalImageFavoritesComicList,
  });

  final ImageFavoritesComic imageFavoritesComic;
  final Function(ImageFavorite) addSelected;
  final _ImageFavoritesSelection selection;
  final List<ImageFavoritesComic> finalImageFavoritesComicList;
  final bool multiSelectMode;

  @override
  State<_ImageFavoritesItem> createState() => _ImageFavoritesItemState();
}

class _ImageFavoritesItemState extends State<_ImageFavoritesItem> {
  static final _dateFormat = DateFormat('yyyy-MM-dd');

  final _scrollController = ScrollController();

  late List<ImageFavorite> _images;
  late String _dateText;
  late int _maxPage;

  List<ImageFavorite> get imageFavorites => _images;

  @override
  void initState() {
    super.initState();
    _syncDerived();
  }

  @override
  void didUpdateWidget(covariant _ImageFavoritesItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.imageFavoritesComic, widget.imageFavoritesComic)) {
      _syncDerived();
    }
  }

  void _syncDerived() {
    final comic = widget.imageFavoritesComic;
    _images = comic.images.toList();
    _dateText = _dateFormat.format(comic.time);
    _maxPage = comic.maxPageFromEp;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void goComicInfo(ImageFavoritesComic comic) {
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(id: comic.id, sourceKey: comic.sourceKey),
    );
  }

  void goReaderPage(ImageFavoritesComic comic, int ep, int page) {
    App.rootContext.to(
      () => ReaderWithLoading(
        id: comic.id,
        sourceKey: comic.sourceKey,
        initialEp: ep,
        initialPage: page,
      ),
    );
  }

  void goPhotoView(ImageFavorite imageFavorite) {
    App.rootContext.to(
      () => ImageFavoritesPhotoView(
        comic: widget.imageFavoritesComic,
        imageFavorite: imageFavorite,
      ),
    );
  }

  void copyTitle() {
    Clipboard.setData(ClipboardData(text: widget.imageFavoritesComic.title));
    App.rootContext.showMessage(message: 'Copy the title successfully'.tl);
  }

  void onLongPress() {
    var renderBox = context.findRenderObject() as RenderBox;
    var size = renderBox.size;
    var location = renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
    showMenu(location, context);
  }

  void onSecondaryTap(TapDownDetails details) {
    showMenu(details.globalPosition, context);
  }

  void showMenu(Offset location, BuildContext context) {
    showMenuX(App.rootContext, location, [
      MenuEntry(
        icon: Icons.chrome_reader_mode_outlined,
        text: 'Details'.tl,
        onClick: () {
          goComicInfo(widget.imageFavoritesComic);
        },
      ),
      MenuEntry(
        icon: Icons.copy,
        text: 'Copy Title'.tl,
        onClick: () {
          copyTitle();
        },
      ),
      MenuEntry(
        icon: Icons.select_all,
        text: 'Select All'.tl,
        onClick: () {
          for (var ele in widget.imageFavoritesComic.images) {
            widget.addSelected(ele);
          }
        },
      ),
      MenuEntry(
        icon: Icons.read_more,
        text: 'Photo View'.tl,
        onClick: () {
          goPhotoView(widget.imageFavoritesComic.images.first);
        },
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
          width: 0.6,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onSecondaryTapDown: onSecondaryTap,
        onLongPress: onLongPress,
        onTap: () {
          if (widget.multiSelectMode) {
            for (var ele in widget.imageFavoritesComic.images) {
              widget.addSelected(ele);
            }
          } else {
            goComicInfo(widget.imageFavoritesComic);
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            buildTop(),
            SizedBox(
              height: 145,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: PointerDeviceKind.values.toSet(),
                  scrollbars: false,
                ),
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: App.isDesktop,
                  child: ListView.builder(
                    controller: _scrollController,
                    scrollDirection: Axis.horizontal,
                    itemBuilder: buildItem,
                    itemCount: imageFavorites.length,
                  ),
                ),
              ),
            ).paddingHorizontal(8),
            buildBottom(),
          ],
        ),
      ),
    );
  }

  Widget buildItem(BuildContext context, int index) {
    var image = imageFavorites[index];
    int curPage = image.page;
    String pageText = curPage == firstPage
        ? '@a Cover'.tlParams({"a": image.epName})
        : curPage.toString();

    return InkWell(
      onTap: () {
        if (widget.multiSelectMode) {
          widget.addSelected(image);
        } else {
          goReaderPage(widget.imageFavoritesComic, image.ep, curPage);
        }
      },
      onLongPress: () {
        goPhotoView(image);
      },
      borderRadius: BorderRadius.circular(8),
      child: ValueListenableBuilder<bool>(
        valueListenable: widget.selection.listenableOf(image),
        builder: (context, isSelected, child) {
          return Container(
            width: 98,
            height: 128,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: isSelected
                  ? Theme.of(context).colorScheme.primaryContainer
                  : null,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: child,
          );
        },
        child: Column(
          children: [
            Container(
              height: 128,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: Theme.of(context).colorScheme.secondaryContainer,
              ),
              clipBehavior: Clip.antiAlias,
              child: AnimatedImage(
                image: ImageFavoritesProvider(
                  image,
                  decodeBudget: ImageDecodeBudget.favoritesTile,
                ),
                width: 96,
                height: 128,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
              ),
            ),
            Text(
              pageText,
              style: ts.s10.secondary(context),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ).paddingHorizontal(4);
  }

  Widget buildTop() {
    return Row(
      children: [
        Expanded(
          child: Text(
            widget.imageFavoritesComic.title,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16.0),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            softWrap: true,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text("${imageFavorites.length}/$_maxPage", style: ts.s12),
        ),
      ],
    ).paddingHorizontal(16).paddingVertical(8);
  }

  Widget buildBottom() {
    var enableTranslate = App.locale.languageCode == 'zh';
    List<String> tags = [];
    for (var tag in widget.imageFavoritesComic.tags) {
      var text = enableTranslate ? tag.translateTagsToCN : tag;
      if (text.contains(':')) {
        text = text.split(':').last;
      }
      tags.add(text);
      if (tags.length == 5) {
        break;
      }
    }
    var comicSource = ComicSource.find(widget.imageFavoritesComic.sourceKey);
    return Row(
      children: [
        Text(
          "$_dateText | ${comicSource?.name ?? "Unknown"}",
          textAlign: TextAlign.left,
          style: ts.s12.secondary(context),
        ).paddingRight(8),
        if (tags.isNotEmpty)
          Expanded(
            child: Text(
              tags
                  .map((e) => enableTranslate ? e.translateTagsToCN : e)
                  .join(" "),
              textAlign: TextAlign.right,
              style: ts.s12
                  .copyWith(overflow: TextOverflow.ellipsis)
                  .secondary(context),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    ).paddingHorizontal(8).paddingBottom(8);
  }
}
