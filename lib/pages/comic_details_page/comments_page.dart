part of 'comic_page.dart';

class CommentsPage extends StatefulWidget {
  const CommentsPage({
    super.key,
    required this.data,
    required this.source,
    this.replyComment,
  });

  final ComicDetails data;

  final ComicSource source;

  final Comment? replyComment;

  @override
  State<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends State<CommentsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: Appbar(title: Text("Comments".tl), style: AppbarStyle.shadow),
      body: CommentPageBody(
        comicId: widget.data.comicId,
        subId: widget.data.subId,
        source: widget.source,
        replyComment: widget.replyComment,
        loadComments: (comicId, subId, page, replyTo) =>
            widget.source.commentsLoader!(comicId, subId, page, replyTo),
        sendComment: widget.source.sendCommentFunc,
        onReply: (context, comment) {
          showSideBar(
            context,
            CommentsPage(
              data: widget.data,
              source: widget.source,
              replyComment: comment,
            ),
            showBarrier: false,
          );
        },
      ),
    );
  }
}
