part of 'reader.dart';

void _openChapterReply(
  BuildContext context, {
  required Comment comment,
  required String comicId,
  required String epId,
  required ComicSource source,
}) {
  var parentState = context
      .findAncestorStateOfType<_ChapterCommentsPageState>();
  showSideBar(
    context,
    ChapterCommentsPage(
      comicId: comicId,
      epId: epId,
      source: source,
      comicTitle: parentState?.widget.comicTitle ?? '',
      chapterTitle: parentState?.widget.chapterTitle ?? '',
      replyComment: comment,
    ),
    showBarrier: false,
  );
}

class ChapterCommentsPage extends StatefulWidget {
  const ChapterCommentsPage({
    super.key,
    required this.comicId,
    required this.epId,
    required this.source,
    required this.comicTitle,
    required this.chapterTitle,
    this.replyComment,
  });

  final String comicId;
  final String epId;
  final ComicSource source;
  final String comicTitle;
  final String chapterTitle;
  final Comment? replyComment;

  @override
  State<ChapterCommentsPage> createState() => _ChapterCommentsPageState();
}

class _ChapterCommentsPageState extends State<ChapterCommentsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: Appbar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("Chapter Comments".tl, style: ts.s18),
            Text(widget.chapterTitle, style: ts.s12.secondary(context)),
          ],
        ),
        style: AppbarStyle.shadow,
      ),
      body: CommentPageBody(
        comicId: widget.comicId,
        subId: widget.epId,
        source: widget.source,
        replyComment: widget.replyComment,
        requireCommentIdForReply: true,
        loadComments: (comicId, subId, page, replyTo) =>
            widget.source.chapterCommentsLoader!(
              comicId,
              subId!,
              page,
              replyTo,
            ),
        sendComment: widget.source.sendChapterCommentFunc == null
            ? null
            : (comicId, subId, content, replyTo) =>
                  widget.source.sendChapterCommentFunc!(
                    comicId,
                    subId!,
                    content,
                    replyTo,
                  ),
        onReply: (context, comment) {
          _openChapterReply(
            context,
            comment: comment,
            comicId: widget.comicId,
            epId: widget.epId,
            source: widget.source,
          );
        },
      ),
    );
  }
}

class _EmbeddedChapterCommentsPage extends StatefulWidget {
  const _EmbeddedChapterCommentsPage({
    required this.comicId,
    required this.epId,
    required this.source,
    required this.comicTitle,
    required this.chapterTitle,
  });

  final String comicId;
  final String epId;
  final ComicSource source;
  final String comicTitle;
  final String chapterTitle;

  @override
  State<_EmbeddedChapterCommentsPage> createState() =>
      _EmbeddedChapterCommentsPageState();
}

class _EmbeddedChapterCommentsPageState
    extends State<_EmbeddedChapterCommentsPage> {
  bool _loading = true;
  bool _loadingFirst = false;
  bool _loadingMore = false;
  int _generation = 0;
  List<Comment>? _comments;
  String? _error;
  int _page = 1;
  int? maxPage;
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void firstLoad() async {
    if (_loadingFirst) return;
    _loadingFirst = true;
    final generation = _generation;
    try {
      var res = await widget.source.chapterCommentsLoader!(
        widget.comicId,
        widget.epId,
        1,
        null,
      );
      if (!mounted || generation != _generation) return;
      if (res.error) {
        setState(() {
          _error = res.errorMessage;
          _loading = false;
        });
      } else {
        var filteredComments = res.data
            .where((c) => !shouldBlockComment(c))
            .toList();
        setState(() {
          _comments = filteredComments;
          _error = null;
          _loading = false;
          _page = 1;
          maxPage = res.subData;
        });
      }
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    } finally {
      _loadingFirst = false;
      _reloadIfStale(generation);
    }
  }

  void loadMore() async {
    if (_loadingMore || _loadingFirst) return;
    _loadingMore = true;
    final generation = _generation;
    final nextPage = _page + 1;
    try {
      var res = await widget.source.chapterCommentsLoader!(
        widget.comicId,
        widget.epId,
        nextPage,
        null,
      );
      if (!mounted || generation != _generation) return;
      if (res.error) {
        context.showMessage(message: res.errorMessage ?? "Unknown Error");
      } else {
        var filteredComments = res.data
            .where((c) => !shouldBlockComment(c))
            .toList();
        setState(() {
          _comments!.addAll(filteredComments);
          _page = nextPage;
          if (maxPage == null && res.data.isEmpty) {
            maxPage = _page;
          }
        });
      }
    } catch (error) {
      if (!mounted || generation != _generation) return;
      context.showMessage(message: error.toString());
    } finally {
      _loadingMore = false;
      _reloadIfStale(generation);
    }
  }

  void _reloadIfStale(int generation) {
    if (!mounted || generation == _generation || !_loading || _loadingFirst) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _loading && !_loadingFirst) firstLoad();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      color: context.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildBody()),
            _buildBottom(),
            SizedBox(height: bottomInset),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              Navigator.of(context).pop();
            },
            tooltip: "Exit".tl,
          ),
          const SizedBox(width: 4),
          Icon(Icons.comment, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Chapter Comments".tl, style: ts.s18),
                Text(widget.chapterTitle, style: ts.s12.secondary(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      firstLoad();
      return const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      return NetworkError(
        message: _error!,
        retry: () {
          setState(() {
            _loading = true;
            _error = null;
          });
        },
        withAppbar: false,
      );
    } else if (_comments == null || _comments!.isEmpty) {
      return Center(child: Text("No comments yet".tl, style: ts.s14));
    } else {
      var showAvatar = _comments!.any((e) => e.avatar != null);
      return _buildCommentsList(showAvatar);
    }
  }

  Widget _buildCommentsList(bool showAvatar) {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final crossAxisCount = isLandscape ? 2 : 1;

    return SmoothScrollProvider(
      controller: _scrollController,
      builder: (context, controller, physics) => Scrollbar(
        controller: controller,
        thumbVisibility: true,
        thickness: 8,
        child: MasonryGridView.count(
          controller: controller,
          physics: physics,
          crossAxisCount: crossAxisCount,
          mainAxisSpacing: 0,
          crossAxisSpacing: 0,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: _comments!.length + 1,
          itemBuilder: (context, index) {
            if (index == _comments!.length) {
              if (_page < (maxPage ?? _page + 1)) {
                loadMore();
                return const ListLoadingIndicator();
              } else {
                return const SizedBox();
              }
            }
            final comment = _comments![index];
            return RepaintBoundary(
              key: commentItemKey(comment),
              child: CommentTile(
                comment: comment,
                source: widget.source,
                comicId: widget.comicId,
                subId: widget.epId,
                showAvatar: showAvatar,
                requireCommentIdForReply: true,
                onReply: (context) => _openChapterReply(
                  context,
                  comment: comment,
                  comicId: widget.comicId,
                  epId: widget.epId,
                  source: widget.source,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottom() {
    if (widget.source.sendChapterCommentFunc == null) {
      return const SizedBox(height: 0);
    }
    return CommentComposer(
      onSend: (content) => widget.source.sendChapterCommentFunc!(
        widget.comicId,
        widget.epId,
        content,
        null,
      ),
      onSent: () {
        setState(() {
          _generation++;
          _loading = true;
          _error = null;
          _comments?.clear();
          _page = 1;
          maxPage = null;
        });
      },
    );
  }
}
