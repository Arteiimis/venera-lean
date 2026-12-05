part of 'comic_source.dart';

typedef ComicListBuilder = Future<Res<List<Comic>>> Function(int page);

typedef ComicListBuilderWithNext =
    Future<Res<List<Comic>>> Function(String? next);

typedef LoginFunction = Future<Res<bool>> Function(String, String);

typedef LoadComicFunc = Future<Res<ComicDetails>> Function(String id);

typedef LoadComicPagesFunc =
    Future<Res<List<String>>> Function(String id, String? ep);

typedef CommentsLoader =
    Future<Res<List<Comment>>> Function(
      String id,
      String? subId,
      int page,
      String? replyTo,
    );

typedef ChapterCommentsLoader =
    Future<Res<List<Comment>>> Function(
      String comicId,
      String epId,
      int page,
      String? replyTo,
    );

typedef SendCommentFunc =
    Future<Res<bool>> Function(
      String id,
      String? subId,
      String content,
      String? replyTo,
    );

typedef SendChapterCommentFunc =
    Future<Res<bool>> Function(
      String comicId,
      String epId,
      String content,
      String? replyTo,
    );

typedef GetImageLoadingConfigFunc =
    Future<Map<String, dynamic>> Function(
      String imageKey,
      String comicId,
      String epId,
    )?;
typedef GetThumbnailLoadingConfigFunc =
    Map<String, dynamic> Function(String imageKey)?;

typedef ComicThumbnailLoader =
    Future<Res<List<String>>> Function(String comicId, String? next);

typedef LikeOrUnlikeComicFunc =
    Future<Res<bool>> Function(String comicId, bool isLiking);

typedef LikeCommentFunc =
    Future<Res<int?>> Function(
      String comicId,
      String? subId,
      String commentId,
      bool isLiking,
    );

typedef VoteCommentFunc =
    Future<Res<int?>> Function(
      String comicId,
      String? subId,
      String commentId,
      bool isUp,
      bool isCancel,
    );

typedef HandleClickTagEvent =
    PageJumpTarget? Function(String namespace, String tag);

typedef TagSuggestionSelectFunc = String Function(String namespace, String tag);

/// [rating] is the rating value, 0-10. 1 represents 0.5 star.
typedef StarRatingFunc = Future<Res<bool>> Function(String comicId, int rating);
