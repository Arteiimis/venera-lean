import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/local_comics_page.dart';

import 'support/reader_fixture.dart' as fixture;

void main() {
  tearDownAll(JxlTranscodeService.shutdownWorker);
  testWidgets('the local comic menu offers JPEG XL compression', (
    tester,
  ) async {
    await fixture.openReader(tester, 'galleryLeftToRight');
    await tester.pumpWidget(const SizedBox());
    await fixture.settle(tester);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => WindowFrame(child!),
        home: const LocalComicsPage(),
      ),
    );
    await fixture.settle(tester);
    await tester.tap(find.text('Reader fixture'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Compress to JPEG XL'), findsOneWidget);
    await tester.tap(find.text('Compress to JPEG XL'));
    await tester.pumpAndSettle();
    expect(find.textContaining('slightly lossy'), findsOneWidget);
    expect(find.text('Compress'), findsOneWidget);
    await tester.tap(find.text('Compress'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Dialog), findsNothing);
    expect(find.byKey(const Key('loading-dialog-continue')), findsNothing);
    final task = BackgroundTasks.instance.tasks.firstWhere(
      (task) => task.title.startsWith('Compressing to JPEG XL'),
    );
    expect(task.isRunning, isTrue);
    task.requestCancel();
    for (var i = 0; i < 100 && task.isRunning; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(task.isRunning, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }, skip: !JxlTranscodeService.supported);

  testWidgets('the local comic menu hides compression for a JPEG XL comic', (
    tester,
  ) async {
    await fixture.openReader(tester, 'galleryLeftToRight');
    await tester.pumpWidget(const SizedBox());
    await fixture.settle(tester);
    appdata.implicitData['local_sort'] = 'name';
    appdata.implicitData['local_custom_order'] = false;
    appdata.settings['comicDisplayMode'] = 'detailed';
    final local = LocalManager();
    final fixtureComic = local.getComics(LocalSortType.name).single;
    await tester.runAsync(() async {
      final dir = Directory('${local.path}/jxl-only')..createSync();
      File('${fixtureComic.baseDir}/1.png').copySync('${dir.path}/cover.png');
      final page = File('test/fixtures/tiny.jxl').readAsBytesSync();
      File('${dir.path}/001.jxl').writeAsBytesSync(page);
      File('${dir.path}/002.jxl').writeAsBytesSync(page);
      await local.add(
        LocalComic(
          id: 'jxl-only',
          title: 'JPEG XL comic',
          subtitle: '',
          tags: [],
          directory: 'jxl-only',
          chapters: null,
          cover: 'cover.png',
          comicType: ComicType.local,
          downloadedChapters: [],
          createdAt: DateTime(2026),
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => WindowFrame(child!),
        home: const LocalComicsPage(),
      ),
    );
    await fixture.settle(tester);
    expect(find.text('JXL'), findsOneWidget);
    await tester.tap(find.text('JPEG XL comic'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Compress to JPEG XL'), findsNothing);
    expect(find.text('Export as cbz'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  }, skip: !JxlTranscodeService.supported);
}
