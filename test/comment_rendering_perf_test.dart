import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/comment_widgets.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    RichCommentContent.debugParseCount = 0;
    RichCommentContent.debugSpanBuildCount = 0;
    RichCommentContent.debugClearCache();
    appdata.settings['blockedCommentWords'] = [];
  });

  Widget wrap(String text, {bool showImages = true}) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: RichCommentContent(text: text, showImages: showImages),
        ),
      ),
    );
  }

  testWidgets('parsing is cached by text and span building is reused', (
    tester,
  ) async {
    const text =
        '<b>hello</b> <a href="https://example.com">link</a> '
        'https://example.org/a?b=1 <img src="https://img.example/1.png">';
    await tester.pumpWidget(wrap(text, showImages: false));
    expect(RichCommentContent.debugParseCount, 1);
    expect(RichCommentContent.debugSpanBuildCount, 1);
    expect(RichCommentContent.debugCacheEntries, 1);

    final selectable = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );
    final span = selectable.textSpan!;
    expect(span.toPlainText(), 'hello link https://example.org/a?b=1 ');
    final recognizers = <InlineSpan>[];
    span.visitChildren((child) {
      if (child is TextSpan && child.recognizer != null) {
        recognizers.add(child);
      }
      return true;
    });
    expect(recognizers.length, 2);

    await tester.pumpWidget(wrap(text, showImages: false));
    expect(RichCommentContent.debugParseCount, 1);
    expect(RichCommentContent.debugSpanBuildCount, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(wrap(text, showImages: false));
    expect(RichCommentContent.debugParseCount, 1);
    expect(RichCommentContent.debugCacheEntries, 1);
    expect(RichCommentContent.debugSpanBuildCount, 2);
  });

  testWidgets('parse cache stays bounded', (tester) async {
    for (var i = 0; i < 270; i++) {
      await tester.pumpWidget(
        MaterialApp(
          home: RichCommentContent(key: ValueKey(i), text: 'entry $i'),
        ),
      );
    }
    expect(RichCommentContent.debugParseCount, 270);
    expect(RichCommentContent.debugCacheEntries, 256);
  });

  test('blocked comment words are precomputed and follow list changes', () {
    Comment comment(String content) =>
        Comment.fromJson({'userName': 'u', 'content': content, 'id': 1});
    expect(shouldBlockComment(comment('Hello World')), isFalse);

    final words = ['Bad', 'bad', 'Rude'];
    appdata.settings['blockedCommentWords'] = words;
    expect(shouldBlockComment(comment('this is BAD')), isTrue);
    expect(shouldBlockComment(comment('this is rude!')), isTrue);
    expect(shouldBlockComment(comment('this is fine')), isFalse);

    words.add('Secret');
    expect(shouldBlockComment(comment('a secret message')), isTrue);
    words.removeWhere((word) => word == 'Secret' || word == 'Bad');
    expect(shouldBlockComment(comment('a secret message')), isFalse);

    appdata.settings['blockedCommentWords'] = [''];
    expect(shouldBlockComment(comment('anything')), isTrue);
  });

  test('comment keys are stable for identical comment identity', () {
    final first = Comment.fromJson({
      'userName': 'a',
      'content': 'hello',
      'id': 7,
      'time': 1,
    });
    final second = Comment.fromJson({
      'userName': 'a',
      'content': 'hello',
      'id': 7,
      'time': 1,
    });
    final other = Comment.fromJson({
      'userName': 'a',
      'content': 'world',
      'id': 8,
      'time': 1,
    });
    expect(commentItemKey(first), commentItemKey(second));
    expect(commentItemKey(first), isNot(commentItemKey(other)));
  });
}
