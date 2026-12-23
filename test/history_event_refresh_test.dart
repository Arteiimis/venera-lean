import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/utils/translations.dart';

const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=';

History _history(String id, String title, int time) => History.fromMap({
  'id': id,
  'type': ComicType.local.value,
  'title': title,
  'subtitle': '',
  'cover': 'cover.png',
  'time': time,
  'ep': 1,
  'page': 1,
  'max_page': 10,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('hidden history page applies additions after a clear reset', (
    tester,
  ) async {
    await tester.runAsync(AppTranslation.init);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('history-events-'),
    ))!;
    App.dataPath = root.path;
    final comicDir = Directory('${root.path}/local/comic')
      ..createSync(recursive: true);
    File('${root.path}/local_path').writeAsStringSync('${root.path}/local');
    File(
      '${comicDir.path}/cover.png',
    ).writeAsBytesSync(base64Decode(_onePixelPng));
    final previousFavoriteStatus = appdata.settings['showFavoriteStatusOnTile'];
    appdata.settings['showFavoriteStatusOnTile'] = false;
    HistoryManager().close();
    LocalManager().close();
    addTearDown(() async {
      appdata.settings['showFavoriteStatusOnTile'] = previousFavoriteStatus;
      HistoryManager().close();
      LocalManager().close();
      await root.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await HistoryManager().init();
      await LocalManager().init();
      for (final id in ['old', 'new']) {
        await LocalManager().add(
          LocalComic(
            id: id,
            title: id,
            subtitle: '',
            tags: const [],
            directory: 'comic',
            chapters: null,
            cover: 'cover.png',
            comicType: ComicType.local,
            downloadedChapters: const [],
            createdAt: DateTime.now(),
          ),
        );
      }
    });
    final manager = HistoryManager();
    manager.addHistory(_history('old', 'Old history', 1));

    var visible = true;
    late StateSetter setPageState;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setPageState = setState;
            return TickerMode(enabled: visible, child: const HistoryPage());
          },
        ),
      ),
    );
    await tester.pump();
    final dynamic state = tester.state(find.byType(HistoryPage));
    List<String> titles() => [
      for (final History history in state.comics as List) history.title,
    ];
    expect(titles(), ['Old history']);

    setPageState(() => visible = false);
    await tester.pump();
    manager.clearHistory();
    manager.addHistory(_history('new', 'New history', 2));

    setPageState(() => visible = true);
    await tester.pump();
    expect(titles(), ['New history']);
    for (var i = 0; i < 20 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
