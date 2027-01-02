import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/reader/reader.dart';

import 'support/reader_fixture.dart' as fixture;
import 'support/source_fixture.dart';

Future<void> _pumpComicPage(
  WidgetTester tester, {
  required String key,
  required bool downloaded,
  Size size = const Size(1000, 600),
  int? historyPage,
}) async {
  await fixture.seedLocalLibrary(tester);
  tester.view.physicalSize = size;

  final local = LocalManager();
  final source = sourceFixture(
    key: key,
    details: (id) async => Res(
      ComicDetails.fromJson({
        'title': 'Sample comic',
        'cover': 'file://${local.path}/comic/cover.png',
        'tags': <String, dynamic>{},
        'chapters': {'ep': 'Chapter'},
        'sourceKey': key,
        'comicId': 'comic',
      }),
    ),
    pages: (id, ep) async => const Res<List<String>>.error('No pages'),
  );
  ComicSourceManager().add(source);
  await tester.runAsync(() async {
    Directory('${local.path}/comic').createSync(recursive: true);
    final fixtureComic = local.getComics(LocalSortType.name).single;
    File(
      '${fixtureComic.baseDir}/1.png',
    ).copySync('${local.path}/comic/cover.png');
    if (downloaded) {
      await local.add(
        LocalComic(
          id: 'comic',
          title: 'Sample comic',
          subtitle: '',
          tags: [],
          directory: 'comic',
          chapters: ComicChapters({'ep': 'Chapter'}),
          cover: 'cover.png',
          comicType: ComicType(source.key.hashCode),
          downloadedChapters: ['ep'],
          createdAt: DateTime(2026),
        ),
      );
    }
  });

  if (historyPage != null) {
    HistoryManager().addHistory(
      History.fromMap({
        'id': 'comic',
        'type': ComicType(source.key.hashCode).value,
        'title': 'Sample comic',
        'subtitle': '',
        'cover': '',
        'time': DateTime(2026, 1, 1).millisecondsSinceEpoch,
        'ep': 1,
        'page': historyPage,
        'max_page': null,
      }),
    );
  }

  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      builder: (context, child) => WindowFrame(child!),
      home: ComicPage(id: 'comic', sourceKey: source.key),
    ),
  );
  await fixture.settle(tester);
}

Future<void> _disposeTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
  await fixture.settle(tester);
}

Finder _actionButton(String label) {
  final text = find.textContaining(label);
  expect(text, findsOneWidget);
  final button = find.ancestor(of: text, matching: find.byType(InkWell));
  expect(button, findsOneWidget);
  return button;
}

Rect _actionPill(WidgetTester tester, String label) {
  final button = _actionButton(label);
  final ink = find.descendant(of: button, matching: find.byType(Ink));
  expect(ink, findsOneWidget);
  final wellRect = tester.getRect(button);
  final inkRect = tester.getRect(ink);
  expect(wellRect.height, 48);
  expect(inkRect.height, 40);
  expect(inkRect.width, wellRect.width);
  expect(inkRect.center.dx, closeTo(wellRect.center.dx, 0.001));
  expect(inkRect.center.dy, closeTo(wellRect.center.dy, 0.001));
  final border = tester.widget<InkWell>(button).customBorder!;
  final highlight = border.getOuterPath(wellRect).getBounds();
  expect(highlight.left, closeTo(inkRect.left, 0.01));
  expect(highlight.top, closeTo(inkRect.top, 0.01));
  expect(highlight.right, closeTo(inkRect.right, 0.01));
  expect(highlight.bottom, closeTo(inkRect.bottom, 0.01));
  return inkRect;
}

void main() {
  testWidgets('wide detail merges continue with history position', (
    tester,
  ) async {
    await _pumpComicPage(
      tester,
      key: 'detail-actions-wide',
      downloaded: true,
      historyPage: 3,
    );

    expect(find.text('Continue · Chapter P3'), findsOneWidget);
    expect(find.textContaining('Last Reading'), findsNothing);
    expect(find.text('Share'), findsNothing);
    expect(find.text('Re-download'), findsOneWidget);
    expect(find.text('Favorite'), findsOneWidget);
    expect(
      find.descendant(
        of: _actionButton('Continue'),
        matching: find.byType(Column),
      ),
      findsNothing,
    );

    _actionPill(tester, 'Continue');
    _actionPill(tester, 'Re-download');
    _actionPill(tester, 'Favorite');

    Color pillColor(String label) {
      final ink = find.descendant(
        of: _actionButton(label),
        matching: find.byType(Ink),
      );
      return (tester.widget<Ink>(ink).decoration as ShapeDecoration).color!;
    }

    final theme = Theme.of(tester.element(find.byType(ComicPage)));
    expect(pillColor('Continue'), theme.colorScheme.primaryContainer);
    expect(pillColor('Favorite'), theme.colorScheme.surfaceContainer);
    expect(pillColor('Re-download'), pillColor('Favorite'));

    double leftOf(String label) => tester.getTopLeft(_actionButton(label)).dx;
    expect(leftOf('Continue'), lessThan(leftOf('Favorite')));
    expect(leftOf('Favorite'), lessThan(leftOf('Download')));
    expect(leftOf('Download'), lessThan(leftOf('Re-download')));

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('Start over'), findsOneWidget);
    await tester.tap(find.text('Start over'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Reader), findsOneWidget);
    expect((tester.state(find.byType(Reader)) as dynamic).page, 1);
    await _disposeTree(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long pressing continue starts over from the first page', (
    tester,
  ) async {
    await _pumpComicPage(
      tester,
      key: 'detail-actions-longpress',
      downloaded: false,
      historyPage: 3,
    );

    await tester.longPress(find.textContaining('Continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Reader), findsOneWidget);
    expect((tester.state(find.byType(Reader)) as dynamic).page, 1);
    await _disposeTree(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact detail puts start and favorite on top', (tester) async {
    await _pumpComicPage(
      tester,
      key: 'detail-actions-compact',
      downloaded: true,
      size: const Size(500, 900),
    );

    expect(find.text('Start'), findsOneWidget);
    expect(find.textContaining('Continue'), findsNothing);
    expect(find.text('Favorite'), findsOneWidget);
    expect(find.text('Share'), findsNothing);
    expect(find.textContaining('Last Reading'), findsNothing);
    expect(find.text('Re-download'), findsOneWidget);

    final start = _actionPill(tester, 'Start');
    final favorite = _actionPill(tester, 'Favorite');
    expect(start.top, favorite.top);
    expect(start.width, greaterThan(150));
    expect(favorite.width, greaterThan(150));
    expect(
      tester.getTopLeft(find.text('Re-download')).dy,
      greaterThan(start.bottom),
    );
    await _disposeTree(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact detail keeps download below primary actions', (
    tester,
  ) async {
    await _pumpComicPage(
      tester,
      key: 'detail-actions-download',
      downloaded: false,
      size: const Size(500, 900),
    );

    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Re-download'), findsNothing);

    final start = _actionPill(tester, 'Start');
    final download = _actionPill(tester, 'Download');
    expect(download.top, greaterThan(start.bottom));
    await _disposeTree(tester);
    expect(tester.takeException(), isNull);
  });
}
