part of 'comic_page.dart';

class _ComicThumbnails extends StatefulWidget {
  const _ComicThumbnails();

  @override
  State<_ComicThumbnails> createState() => _ComicThumbnailsState();
}

class _ComicThumbnailsState extends State<_ComicThumbnails> {
  late _ComicPageState state;

  late List<String> thumbnails;

  bool isInitialLoading = true;

  String? next;

  String? error;

  bool isLoading = false;

  bool _started = false;

  bool get _canLoadMore =>
      state.comicSource.loadComicThumbnail != null &&
      (isInitialLoading || next != null) &&
      error == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    state = context.findAncestorStateOfType<_ComicPageState>()!;
    if (_started) return;
    _started = true;
    thumbnails = List.from(state.comic.thumbnails ?? []);
  }

  void loadNext() async {
    if (isLoading ||
        state.comicSource.loadComicThumbnail == null ||
        (!isInitialLoading && next == null)) {
      return;
    }
    final retrying = error != null;
    isLoading = true;
    error = null;
    if (retrying) {
      setState(() {});
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    Res<List<String>> res;
    try {
      res = await state.comicSource.loadComicThumbnail!(state.comic.id, next);
    } catch (error) {
      res = Res.error(error.toString());
    }
    if (!mounted) return;
    setState(() {
      isLoading = false;
      if (res.success) {
        thumbnails.addAll(res.data);
        next = res.subData;
        isInitialLoading = false;
      } else {
        error = res.errorMessage;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final empty = thumbnails.isEmpty;
    return MultiSliver(
      children: [
        SliverToBoxAdapter(child: ListTile(title: Text("Preview".tl))),
        if (empty)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              if (_canLoadMore && isInitialLoading) {
                if (!isLoading) loadNext();
                return const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return const SizedBox.shrink();
            }, childCount: 1),
          )
        else
          SliverGrid(
            delegate: SliverChildBuilderDelegate(
              childCount: thumbnails.length,
              (context, index) {
                if (index == thumbnails.length - 1 &&
                    _canLoadMore &&
                    !isLoading) {
                  loadNext();
                }
                var url = thumbnails[index];
                ImagePart? part;
                if (url.contains('@')) {
                  var params = url.split('@')[1].split('&');
                  url = url.split('@')[0];
                  double? x1, y1, x2, y2;
                  try {
                    for (var p in params) {
                      if (p.startsWith('x')) {
                        var r = p.split('=')[1];
                        x1 = double.parse(r.split('-')[0]);
                        x2 = double.parse(r.split('-')[1]);
                      }
                      if (p.startsWith('y')) {
                        var r = p.split('=')[1];
                        y1 = double.parse(r.split('-')[0]);
                        y2 = double.parse(r.split('-')[1]);
                      }
                    }
                  } catch (_) {
                    // ignore
                  }
                  part = ImagePart(x1: x1, y1: y1, x2: x2, y2: y2);
                }
                return Padding(
                  padding: context.contentSize == ContentSize.compact
                      ? const EdgeInsets.all(4)
                      : const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => state.read(null, index + 1),
                          borderRadius: const BorderRadius.all(
                            Radius.circular(8),
                          ),
                          child: Container(
                            foregroundDecoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Theme.of(context).colorScheme.outline,
                              ),
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            width: double.infinity,
                            height: double.infinity,
                            clipBehavior: Clip.antiAlias,
                            child: AnimatedImage(
                              image: CachedImageProvider(
                                url,
                                sourceKey: state.widget.sourceKey,
                                // ImagePart offsets are in source pixels from a
                                // sprite sheet; decoding at a smaller budget
                                // would crop neighboring previews.
                                decodeBudget: part == null
                                    ? ImageDecodeBudget.briefCover
                                    : ImageDecodeBudget.original,
                              ),
                              fit: BoxFit.contain,
                              width: double.infinity,
                              height: double.infinity,
                              part: part,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        (index + 1).toString(),
                        style: ts.s12.secondary(context),
                      ),
                    ],
                  ),
                );
              },
            ),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              childAspectRatio: 0.68,
            ),
          ),
        if (error != null)
          SliverToBoxAdapter(
            child: Column(
              children: [
                Text(error!),
                Button.outlined(onPressed: loadNext, child: Text("Retry".tl)),
              ],
            ),
          )
        else if (isLoading && !empty)
          const SliverListLoadingIndicator(),
        const SliverToBoxAdapter(child: Divider()),
      ],
    );
  }
}
