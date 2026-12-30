import 'dart:io';

import 'dart:ui' show Tristate;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';

import 'support/reader_fixture.dart' as fixture;
import 'support/source_fixture.dart';

void main() {
  testWidgets('a downloaded comic offers a re-download action', (tester) async {
    await fixture.seedLocalLibrary(tester);

    final local = LocalManager();
    final source = sourceFixture(
      details: (id) async => Res(
        ComicDetails.fromJson({
          'title': 'Sample comic',
          'cover': 'file://${local.path}/comic/cover.png',
          'tags': <String, dynamic>{},
          'chapters': {'ep': 'Chapter'},
          'sourceKey': 'availability-fixture',
          'comicId': 'comic',
        }),
      ),
      pages: (id, ep) async => Res(['page']),
    );
    ComicSourceManager().add(source);
    await tester.runAsync(() async {
      Directory('${local.path}/comic').createSync(recursive: true);
      final fixtureComic = local.getComics(LocalSortType.name).single;
      File(
        '${fixtureComic.baseDir}/1.png',
      ).copySync('${local.path}/comic/cover.png');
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
    });

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => WindowFrame(child!),
        home: ComicPage(id: 'comic', sourceKey: source.key),
      ),
    );
    await fixture.settle(tester);

    expect(find.text('Re-download'), findsOneWidget);
    final reDownload = tester
        .getSemantics(find.text('Re-download'))
        .flagsCollection;
    expect(reDownload.isButton, isTrue);
    expect(reDownload.isEnabled, Tristate.isTrue);
    await tester.tap(find.text('Re-download'));
    await tester.pumpAndSettle();
    expect(find.text('Download Selected'), findsOneWidget);
    if (JxlTranscodeService.supported) {
      expect(find.text('Convert to JPEG XL'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    } else {
      expect(find.byType(Switch), findsNothing);
    }
    final tile = tester.widget<CheckboxListTile>(
      find.byType(CheckboxListTile).first,
    );
    expect(tile.value, isTrue);
    expect(tile.onChanged, isNotNull);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });
}
