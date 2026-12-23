import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';

import 'support/source_fixture.dart';
import 'support/temp_dir.dart';
import 'support/test_translations.dart';

const _pixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

Future<Directory> _prepare(WidgetTester tester) async {
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('comic-thumbnails-'),
  ))!;
  final snapshot = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(appdata.toJson())),
  );
  App.dataPath = root.path;
  App.cachePath = root.path;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => root.path,
  );
  await tester.runAsync(() async {
    File('${root.path}/local_path').writeAsStringSync('${root.path}/local');
    Directory('${root.path}/local').createSync(recursive: true);
    final bytes = base64Decode(_pixelPngBase64);
    File('${root.path}/cover.png').writeAsBytesSync(bytes);
    File('${root.path}/sprite.png').writeAsBytesSync(bytes);
    File('${root.path}/plain.png').writeAsBytesSync(bytes);
    await LocalManager().init();
    await HistoryManager().init();
    await LocalFavoritesManager().init();
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() async {
      LocalManager().close();
      HistoryManager().close();
      LocalFavoritesManager().close();
      NetworkFavoriteStatusManager().reset();
    });
    appdata.restoreMemorySnapshot(snapshot);
    await deleteTempDirectory(tester, root);
  });
  return root;
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Timed out waiting for $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);

  testWidgets('cropped sprite previews keep source pixel coordinates', (
    tester,
  ) async {
    final root = await _prepare(tester);
    final spriteUrl = 'file://${root.path}/sprite.png';
    final plainUrl = 'file://${root.path}/plain.png';
    final source = sourceFixture(
      key: 'detail-thumbnails',
      details: (id) async => Res(
        ComicDetails.fromJson({
          'title': 'Preview comic',
          'cover': 'file://${root.path}/cover.png',
          'tags': <String, dynamic>{},
          'chapters': {'ep': 'Chapter'},
          'thumbnails': ['$spriteUrl@x=0-10&y=0-10', plainUrl],
          'sourceKey': 'detail-thumbnails',
          'comicId': 'comic',
        }),
      ),
      pages: (id, ep) async => const Res(['page']),
    );
    source.data['account'] = 'ok';
    ComicSourceManager().add(source);

    await tester.pumpWidget(
      MaterialApp(
        home: ComicPage(id: 'comic', sourceKey: source.key),
      ),
    );
    await _pumpUntil(tester, find.text('Preview'));

    final providers = tester
        .widgetList<AnimatedImage>(find.byType(AnimatedImage))
        .map((widget) => widget.image)
        .whereType<CachedImageProvider>()
        .toList();

    final sprite = providers.singleWhere(
      (provider) => provider.url == spriteUrl,
    );
    final plain = providers.singleWhere((provider) => provider.url == plainUrl);
    expect(sprite.decodeBudget, ImageDecodeBudget.original);
    expect(plain.decodeBudget, ImageDecodeBudget.briefCover);
  });
}
