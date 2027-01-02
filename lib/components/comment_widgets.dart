import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/utils/translations.dart';

Key commentItemKey(Comment comment) => ValueKey(
  '${comment.id ?? ''}\u0000${comment.userName}\u0000${comment.time ?? ''}'
  '\u0000${comment.content.hashCode}',
);

List<String>? _blockedWordsSnapshot;
List<String> _blockedWords = const [];

List<String> _blockedCommentWords() {
  final configured = appdata.settings["blockedCommentWords"] as List;
  final snapshot = _blockedWordsSnapshot;
  if (snapshot != null && snapshot.length == configured.length) {
    var same = true;
    for (var i = 0; i < snapshot.length; i++) {
      if (configured[i].toString() != snapshot[i]) {
        same = false;
        break;
      }
    }
    if (same) return _blockedWords;
  }
  final raw = <String>[];
  final unique = <String>{};
  for (final word in configured) {
    final text = word.toString();
    raw.add(text);
    unique.add(text.toLowerCase());
  }
  _blockedWordsSnapshot = raw;
  _blockedWords = unique.toList(growable: false);
  return _blockedWords;
}

bool shouldBlockComment(Comment comment) {
  final blockedWords = _blockedCommentWords();
  if (blockedWords.isEmpty) return false;

  var content = comment.content.toLowerCase();
  for (var word in blockedWords) {
    if (content.contains(word)) {
      return true;
    }
  }
  return false;
}

class CommentPageBody extends StatefulWidget {
  const CommentPageBody({
    super.key,
    required this.comicId,
    required this.subId,
    required this.source,
    required this.replyComment,
    required this.loadComments,
    required this.sendComment,
    required this.onReply,
    this.requireCommentIdForReply = false,
  });

  final String comicId;
  final String? subId;
  final ComicSource source;
  final Comment? replyComment;
  final Future<Res<List<Comment>>> Function(
    String comicId,
    String? subId,
    int page,
    String? replyTo,
  )
  loadComments;
  final Future<Res<bool>> Function(
    String comicId,
    String? subId,
    String content,
    String? replyTo,
  )?
  sendComment;
  final void Function(BuildContext context, Comment comment) onReply;
  final bool requireCommentIdForReply;

  @override
  State<CommentPageBody> createState() => _CommentPageBodyState();
}

class _CommentPageBodyState extends State<CommentPageBody> {
  bool _loading = true;
  bool _loadingFirst = false;
  bool _loadingMore = false;
  int _generation = 0;
  List<Comment>? _comments;
  String? _error;
  int _page = 1;
  int? maxPage;

  void firstLoad() async {
    if (_loadingFirst) return;
    _loadingFirst = true;
    final generation = _generation;
    try {
      var res = await widget.loadComments(
        widget.comicId,
        widget.subId,
        1,
        widget.replyComment?.id,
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
      var res = await widget.loadComments(
        widget.comicId,
        widget.subId,
        nextPage,
        widget.replyComment?.id,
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
    if (_loading) {
      firstLoad();
      return const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      return NetworkError(
        message: _error!,
        retry: () {
          setState(() {
            _loading = true;
          });
        },
        withAppbar: false,
      );
    } else {
      var showAvatar =
          _comments!.any((e) {
            return e.avatar != null;
          }) ||
          (widget.replyComment?.avatar != null);
      return Column(
        children: [
          Expanded(
            child: SmoothScrollProvider(
              builder: (context, controller, physics) {
                return ListView.builder(
                  controller: controller,
                  physics: physics,
                  primary: false,
                  padding: EdgeInsets.zero,
                  itemCount: _comments!.length + 2,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      if (widget.replyComment != null) {
                        final replyComment = widget.replyComment!;
                        return Column(
                          children: [
                            RepaintBoundary(
                              key: ValueKey((
                                'reply',
                                commentItemKey(replyComment),
                              )),
                              child: CommentTile(
                                comment: replyComment,
                                source: widget.source,
                                comicId: widget.comicId,
                                subId: widget.subId,
                                showAvatar: showAvatar,
                                showActions: false,
                                requireCommentIdForReply:
                                    widget.requireCommentIdForReply,
                                onReply: (context) =>
                                    widget.onReply(context, replyComment),
                              ),
                            ),
                            const SizedBox(height: 8),
                            const CommentRepliesHeader(),
                          ],
                        );
                      } else {
                        return const SizedBox();
                      }
                    }
                    index--;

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
                        subId: widget.subId,
                        showAvatar: showAvatar,
                        requireCommentIdForReply:
                            widget.requireCommentIdForReply,
                        onReply: (context) => widget.onReply(context, comment),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          buildBottom(context),
        ],
      );
    }
  }

  Widget buildBottom(BuildContext context) {
    final sendComment = widget.sendComment;
    if (sendComment == null) {
      return const SizedBox(height: 0);
    }
    return CommentComposer(
      onSend: (content) => sendComment(
        widget.comicId,
        widget.subId,
        content,
        widget.replyComment?.id,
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

class CommentComposer extends StatefulWidget {
  const CommentComposer({
    super.key,
    required this.onSend,
    required this.onSent,
  });

  final Future<Res<bool>> Function(String content) onSend;
  final VoidCallback onSent;

  @override
  State<CommentComposer> createState() => _CommentComposerState();
}

class _CommentComposerState extends State<CommentComposer> {
  final controller = TextEditingController();
  bool sending = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: Material(
        color: context.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                contextMenuBuilder: appTextSelectionContextMenuBuilder,
                controller: controller,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  hintText: "Comment".tl,
                ).borderless,
                minLines: 1,
                maxLines: 5,
              ),
            ),
            if (sending)
              const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                onPressed: () async {
                  if (controller.text.isEmpty) {
                    return;
                  }
                  setState(() {
                    sending = true;
                  });
                  var b = await widget.onSend(controller.text);
                  if (!b.error) {
                    controller.text = "";
                    setState(() {
                      sending = false;
                    });
                    widget.onSent();
                  } else {
                    if (mounted) {
                      context.showMessage(message: b.errorMessage ?? "Error");
                    }
                    setState(() {
                      sending = false;
                    });
                  }
                },
                icon: Icon(
                  Icons.send,
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ),
          ],
        ).paddingLeft(16).paddingRight(4),
      ),
    );
  }
}

class CommentRepliesHeader extends StatelessWidget {
  const CommentRepliesHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: Text("Replies".tl, style: ts.s18),
    );
  }
}

class CommentTile extends StatefulWidget {
  const CommentTile({
    super.key,
    required this.comment,
    required this.source,
    required this.comicId,
    required this.subId,
    required this.showAvatar,
    required this.onReply,
    this.showActions = true,
    this.requireCommentIdForReply = false,
  });

  final Comment comment;
  final ComicSource source;
  final String comicId;
  final String? subId;
  final bool showAvatar;
  final bool showActions;
  final void Function(BuildContext context) onReply;
  final bool requireCommentIdForReply;

  @override
  State<CommentTile> createState() => _CommentTileState();
}

class _CommentTileState extends State<CommentTile> {
  @override
  void initState() {
    likes = widget.comment.score ?? 0;
    isLiked = widget.comment.isLiked ?? false;
    voteStatus = widget.comment.voteStatus;
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showAvatar)
            Container(
              width: 36,
              height: 36,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: Theme.of(context).colorScheme.secondaryContainer,
              ),
              child: widget.comment.avatar == null
                  ? null
                  : AnimatedImage(
                      image: CachedImageProvider(
                        widget.comment.avatar!,
                        sourceKey: widget.source.key,
                        decodeBudget: ImageDecodeBudget.avatar,
                      ),
                    ),
            ).paddingRight(8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.comment.userName, style: ts.bold),
                if (widget.comment.time != null)
                  Text(widget.comment.time!, style: ts.s12.secondary(context)),
                const SizedBox(height: 4),
                CommentContent(text: widget.comment.content),
                buildActions(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildActions() {
    if (!widget.showActions) {
      return const SizedBox();
    }
    if (widget.comment.score == null && widget.comment.replyCount == null) {
      return const SizedBox();
    }
    return SizedBox(
      height: 36,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (widget.comment.score != null &&
              widget.source.voteCommentFunc != null)
            buildVote(),
          if (widget.comment.score != null &&
              widget.source.likeCommentFunc != null)
            buildLike(),
          if (widget.comment.replyCount != null &&
              (!widget.requireCommentIdForReply || widget.comment.id != null))
            buildReply(),
        ],
      ),
    ).paddingTop(8);
  }

  BoxDecoration _actionDecoration(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: colors.surfaceContainer,
      borderRadius: AppRadius.fullAll,
      border: Border.all(
        color: colors.outline.withValues(alpha: 0.3),
        width: AppStroke.hairline,
      ),
    );
  }

  Widget buildReply() {
    final iconColor = Theme.of(context).colorScheme.textSecondary;
    return Container(
      margin: const EdgeInsets.only(left: 8),
      decoration: _actionDecoration(context),
      child: InkWell(
        borderRadius: AppRadius.fullAll,
        onTap: () {
          widget.onReply(context);
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_comment_outlined, size: 16, color: iconColor),
            const SizedBox(width: 8),
            Text(widget.comment.replyCount.toString()),
          ],
        ).padding(const EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
      ),
    );
  }

  bool isLiking = false;

  bool isLiked = false;

  var likes = 0;

  Widget buildLike() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 8),
      decoration: _actionDecoration(context),
      child: InkWell(
        borderRadius: AppRadius.fullAll,
        onTap: () async {
          if (isLiking) return;
          setState(() {
            isLiking = true;
          });
          var res = await widget.source.likeCommentFunc!(
            widget.comicId,
            widget.subId,
            widget.comment.id!,
            !isLiked,
          );
          if (res.success) {
            isLiked = !isLiked;
            likes += isLiked ? 1 : -1;
          } else {
            context.showMessage(message: res.errorMessage ?? "Error");
          }
          setState(() {
            isLiking = false;
          });
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLiking)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(),
              )
            else if (isLiked)
              Icon(Icons.favorite, size: 16, color: colors.primary)
            else
              Icon(
                Icons.favorite_border,
                size: 16,
                color: colors.textSecondary,
              ),
            const SizedBox(width: 8),
            Text(likes.toString()),
          ],
        ).padding(const EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
      ),
    );
  }

  int? voteStatus;

  bool isVotingUp = false;

  bool isVotingDown = false;

  void vote(bool isUp) async {
    if (isVotingUp || isVotingDown) return;
    setState(() {
      if (isUp) {
        isVotingUp = true;
      } else {
        isVotingDown = true;
      }
    });
    var isCancel = (isUp && voteStatus == 1) || (!isUp && voteStatus == -1);
    var res = await widget.source.voteCommentFunc!(
      widget.comicId,
      widget.subId,
      widget.comment.id!,
      isUp,
      isCancel,
    );
    if (res.success) {
      if (isCancel) {
        voteStatus = 0;
      } else {
        if (isUp) {
          voteStatus = 1;
        } else {
          voteStatus = -1;
        }
      }
      widget.comment.voteStatus = voteStatus;
      widget.comment.score = res.data ?? widget.comment.score;
    } else {
      context.showMessage(message: res.errorMessage ?? "Error");
    }
    setState(() {
      isVotingUp = false;
      isVotingDown = false;
    });
  }

  Widget buildVote() {
    final colors = Theme.of(context).colorScheme;
    var upColor = colors.textSecondary;
    if (voteStatus == 1) {
      upColor = colors.primary;
    }
    var downColor = colors.textSecondary;
    if (voteStatus == -1) {
      downColor = colors.primary;
    }

    return Container(
      margin: const EdgeInsets.only(left: 8),
      decoration: _actionDecoration(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Button.icon(
            isLoading: isVotingUp,
            icon: const Icon(Icons.arrow_upward),
            size: 18,
            color: upColor,
            onPressed: () => vote(true),
          ),
          const SizedBox(width: 4),
          Text(widget.comment.score.toString()),
          const SizedBox(width: 4),
          Button.icon(
            isLoading: isVotingDown,
            icon: const Icon(Icons.arrow_downward),
            size: 18,
            color: downColor,
            onPressed: () => vote(false),
          ),
        ],
      ),
    );
  }
}

class CommentContent extends StatelessWidget {
  const CommentContent({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (!text.contains('<') && !text.contains('http')) {
      return SelectableText(
        text,
        contextMenuBuilder: appTextSelectionContextMenuBuilder,
      );
    } else {
      return RichCommentContent(text: text);
    }
  }
}
