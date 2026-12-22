import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/utils/chapter_order.dart';
import 'package:venera/utils/chapter_visibility.dart';

import 'support/reader_fixture.dart' as fixture;

Finder _chaptersView() =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ChaptersView');

Finder _groupedChaptersView() => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == '_GroupedChaptersView',
);

Finder _inChapters(Finder finder) => find.descendant(
  of: find.byWidgetPredicate(
    (w) =>
        w.runtimeType.toString() == '_ChaptersView' ||
        w.runtimeType.toString() == '_GroupedChaptersView',
  ),
  matching: finder,
);

Future<void> _openChapterDrawer(WidgetTester tester) async {
  final dynamic scaffold = tester.state(
    find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_ReaderScaffold',
    ),
  );
  scaffold.openChapterDrawer();
  tester.binding.scheduleFrame();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _pumpMenu(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('flat chapter drawer computes once and keeps cached entries', (
    tester,
  ) async {
    final chapters = ComicChapters({
      for (var i = 1; i <= 400; i++) 'ep$i': 'Chapter $i',
    });
    ChapterVisibility.debugFlatCalls = 0;
    ChapterVisibility.debugGroupedCalls = 0;
    await fixture.openReader(
      tester,
      'galleryLeftToRight',
      chapters: chapters,
      settings: {'comicChapterOrder': <String, dynamic>{}},
    );
    expect(ChapterVisibility.debugFlatCalls, 0);

    await _openChapterDrawer(tester);
    expect(_chaptersView(), findsOneWidget);
    expect(_inChapters(find.text('Chapter 1')), findsOneWidget);
    expect(ChapterVisibility.debugFlatCalls, 1);
    expect(ChapterVisibility.debugGroupedCalls, 0);

    final dynamic view = tester.state(_chaptersView());
    view.setState(() {});
    await tester.pump();
    view.setState(() {});
    await tester.pump();
    expect(ChapterVisibility.debugFlatCalls, 1);

    await tester.tap(find.byKey(const Key('chapter-order')));
    await _pumpMenu(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is CheckedPopupMenuItem<ChapterOrder> &&
            widget.value == ChapterOrder.reverse,
      ),
    );
    await _pumpMenu(tester);
    expect(ChapterVisibility.debugFlatCalls, 2);
    expect(_inChapters(find.text('Chapter 400')), findsOneWidget);

    view.setState(() {});
    await tester.pump();
    expect(ChapterVisibility.debugFlatCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('grouped chapter drawer builds active group and caches groups', (
    tester,
  ) async {
    final chapters = ComicChapters.grouped({
      for (var g = 1; g <= 20; g++)
        'Volume $g': {
          for (var i = 1; i <= 50; i++) 'v$g-ep$i': 'Volume $g Chapter $i',
        },
    });
    ChapterVisibility.debugFlatCalls = 0;
    ChapterVisibility.debugGroupedCalls = 0;
    await fixture.openReader(
      tester,
      'galleryLeftToRight',
      chapters: chapters,
      settings: {'comicChapterOrder': <String, dynamic>{}},
    );
    expect(ChapterVisibility.debugGroupedCalls, 0);

    await _openChapterDrawer(tester);
    expect(_groupedChaptersView(), findsOneWidget);
    expect(_inChapters(find.text('Volume 1 Chapter 1')), findsOneWidget);
    expect(_inChapters(find.text('Volume 2 Chapter 1')), findsNothing);
    expect(ChapterVisibility.debugGroupedCalls, 1);
    expect(ChapterVisibility.debugFlatCalls, 0);

    final dynamic view = tester.state(_groupedChaptersView());
    view.setState(() {});
    await tester.pump();
    expect(ChapterVisibility.debugGroupedCalls, 1);

    await tester.tap(_inChapters(find.text('Volume 2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_inChapters(find.text('Volume 2 Chapter 1')), findsOneWidget);
    expect(_inChapters(find.text('Volume 1 Chapter 1')), findsNothing);
    expect(ChapterVisibility.debugGroupedCalls, 1);

    view.tabController.animateTo(19);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_inChapters(find.text('Volume 20 Chapter 1')), findsOneWidget);
    expect(_inChapters(find.text('Volume 2 Chapter 1')), findsNothing);
    expect(ChapterVisibility.debugGroupedCalls, 1);

    await tester.tap(find.byKey(const Key('chapter-order')));
    await _pumpMenu(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is CheckedPopupMenuItem<ChapterOrder> &&
            widget.value == ChapterOrder.reverse,
      ),
    );
    await _pumpMenu(tester);
    expect(ChapterVisibility.debugGroupedCalls, 2);
    expect(_inChapters(find.text('Volume 20 Chapter 50')), findsOneWidget);

    view.setState(() {});
    await tester.pump();
    expect(ChapterVisibility.debugGroupedCalls, 2);
    expect(tester.takeException(), isNull);
  });
}
