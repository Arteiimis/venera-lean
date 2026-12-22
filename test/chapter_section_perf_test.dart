import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/utils/chapter_visibility.dart';

import 'support/reader_fixture.dart' as fixture;
import 'support/source_fixture.dart';

Future<void> _openComicPage(
  WidgetTester tester, {
  required String sourceKey,
  required Map<String, dynamic> chapters,
}) async {
  await fixture.openReader(tester, 'galleryLeftToRight');
  await tester.pumpWidget(const SizedBox());
  await fixture.settle(tester);

  final local = LocalManager();
  final source = sourceFixture(
    key: sourceKey,
    details: (id) async => Res(
      ComicDetails.fromJson({
        'title': 'Sample comic',
        'cover': 'file://${local.path}/comic/1.png',
        'tags': <String, dynamic>{},
        'chapters': chapters,
        'sourceKey': sourceKey,
        'comicId': 'comic',
      }),
    ),
    pages: (id, ep) async => Res(['page']),
  );
  ComicSourceManager().add(source);
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      builder: (context, child) => WindowFrame(child!),
      home: ComicPage(id: 'comic', sourceKey: sourceKey),
    ),
  );
  await fixture.settle(tester);
}

ScrollableState _pageScrollable(WidgetTester tester) {
  final scrollable = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byType(Scrollable),
  );
  return tester.state<ScrollableState>(scrollable.first);
}

Set<String> _watchChapterTextRebuilds(WidgetTester tester, Set<String> titles) {
  bool isChapterText(Widget widget) =>
      widget is Text && widget.data != null && titles.contains(widget.data);
  final watched = {
    for (final element in find.byType(Text).evaluate())
      if (isChapterText(element.widget)) element,
  };
  final rebuilt = <String>{};
  final previous = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, builtBefore) {
    if (!watched.contains(element)) return;
    final widget = element.widget;
    if (widget is Text && widget.data != null) rebuilt.add(widget.data!);
  };
  addTearDown(() => debugOnRebuildDirtyWidget = previous);
  return rebuilt;
}

Future<void> _scrollThroughPage(
  WidgetTester tester,
  ScrollableState scrollable,
) async {
  final maxExtent = scrollable.position.maxScrollExtent;
  expect(maxExtent, greaterThan(0));
  for (var step = 1; step <= 6; step++) {
    scrollable.position.jumpTo(math.min(maxExtent, step * 120));
    await tester.pump(const Duration(milliseconds: 16));
  }
  for (var step = 5; step >= 0; step--) {
    scrollable.position.jumpTo(math.min(maxExtent, step * 120));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('scrolling the details page keeps chapter tiles cached', (
    tester,
  ) async {
    final chapters = <String, dynamic>{
      for (var i = 1; i <= 400; i++) 'ep$i': 'Chapter $i',
    };
    await _openComicPage(
      tester,
      sourceKey: 'chapter-section-perf',
      chapters: chapters,
    );
    expect(find.text('Chapter 1'), findsOneWidget);

    final scrollable = _pageScrollable(tester);
    final rebuilt = _watchChapterTextRebuilds(tester, {
      for (final title in chapters.values) title as String,
    });
    ChapterVisibility.debugFlatCalls = 0;
    ChapterVisibility.debugGroupedCalls = 0;

    await _scrollThroughPage(tester, scrollable);

    expect(ChapterVisibility.debugFlatCalls, 0);
    expect(ChapterVisibility.debugGroupedCalls, 0);
    expect(rebuilt, isEmpty);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets(
    'grouped chapters stay cached while scrolling and switching tabs',
    (tester) async {
      final chapters = <String, dynamic>{
        'Volume 1': {
          for (var i = 1; i <= 60; i++) 'v1-ep$i': 'Volume 1 Chapter $i',
        },
        'Volume 2': {
          for (var i = 1; i <= 60; i++) 'v2-ep$i': 'Volume 2 Chapter $i',
        },
      };
      await _openComicPage(
        tester,
        sourceKey: 'chapter-section-grouped-perf',
        chapters: chapters,
      );
      expect(find.text('Volume 1 Chapter 1'), findsOneWidget);
      expect(find.text('Volume 2'), findsOneWidget);

      final scrollable = _pageScrollable(tester);
      final rebuilt = _watchChapterTextRebuilds(tester, {
        for (final group in chapters.values)
          for (final title in (group as Map).values) title as String,
      });
      ChapterVisibility.debugFlatCalls = 0;
      ChapterVisibility.debugGroupedCalls = 0;

      await _scrollThroughPage(tester, scrollable);

      expect(ChapterVisibility.debugFlatCalls, 0);
      expect(ChapterVisibility.debugGroupedCalls, 0);
      expect(rebuilt, isEmpty);

      scrollable.position.jumpTo(0);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.tap(find.text('Volume 2'));
      await tester.pumpAndSettle();
      expect(find.text('Volume 2 Chapter 1'), findsOneWidget);
      expect(ChapterVisibility.debugGroupedCalls, 0);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await fixture.settle(tester);
    },
  );
}
