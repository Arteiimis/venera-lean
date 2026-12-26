import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/read_later.dart';
import 'package:venera/pages/reader/reader.dart';

import 'temp_dir.dart';
import 'test_translations.dart';

Future<Uint8List>? _cachedPageBytes;
final _pageBytesBySize = <(int, int), Future<Uint8List>>{};

Future<Uint8List> _pageBytes(int width, int height) {
  if (width == 320 && height == 320) {
    return _cachedPageBytes ??= _encodePage(width, height);
  }
  return _pageBytesBySize.putIfAbsent((
    width,
    height,
  ), () => _encodePage(width, height));
}

Future<Uint8List> _encodePage(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Offset.zero & Size(width.toDouble(), height.toDouble()),
    Paint()..color = Colors.orange,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = (await image.toByteData(
    format: ui.ImageByteFormat.png,
  ))!.buffer.asUint8List();
  image.dispose();
  picture.dispose();
  return bytes;
}

bool _continuousImagesDecoded() {
  final images = find.byType(ComicImage).evaluate();
  return images.isNotEmpty &&
      images.every(
        (element) => find
            .descendant(
              of: find.byWidget(element.widget),
              matching: find.byType(RawImage),
            )
            .evaluate()
            .isNotEmpty,
      );
}

Future<void> settle(WidgetTester tester) async {
  final readerFinder = find.byType(Reader);
  if (readerFinder.evaluate().isEmpty) {
    var quiet = 0;
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final idle =
          !tester.binding.hasScheduledFrame &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty;
      quiet = idle ? quiet + 1 : 0;
      if (quiet >= 8) return;
    }
    fail('page did not settle');
  }
  var quiet = 0;
  for (var i = 0; i < 200; i++) {
    var ready = !tester.binding.hasScheduledFrame;
    if (ready) {
      final state = tester.state(readerFinder) as dynamic;
      ready = !state.isLoading && !state.isPageAnimating;
      if (ready) {
        ready =
            appdata.settings['readerMode'].toString().startsWith('continuous')
            ? _continuousImagesDecoded()
            : find.byType(RawImage).evaluate().isNotEmpty;
      }
    }
    quiet = ready ? quiet + 1 : 0;
    if (quiet >= 4) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
  fail('reader did not settle');
}

Future<LocalComic> _seedLocalComic(
  WidgetTester tester, {
  Map<String, dynamic> settings = const {},
  Map<int, Size> imageSizes = const {},
  ComicChapters? chapters,
  int pages = 30,
  void Function(LocalFavoritesManager favorites)? prepareFavorites,
  Future<void> Function()? beforeRelease,
}) async {
  await ensureTestTranslations();
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('reader-fixture-'),
  ))!;
  App.dataPath = root.path;
  App.cachePath = root.path;
  for (final channel in ['window_manager', 'venera/method_channel']) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      MethodChannel(channel),
      (call) async => call.method == 'isMaximized' ? false : null,
    );
  }
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => root.path,
  );
  final values = <String, dynamic>{
    'readerTwoPageSpread': false,
    'readerSpreadOverrides': <String, dynamic>{},
    'showSingleImageOnFirstPage': false,
    'readerScreenPicNumberForLandscape': 1,
    'readerScreenPicNumberForPortrait': 1,
    'enablePageAnimation': false,
    'limitImageWidth': true,
    'enableClockAndBatteryInfoInReader': false,
    'enableTurnPageByVolumeKey': false,
    'removeReadLaterOnComplete': false,
    'enableLongPressToZoom': true,
    'comicSpecificSettings': <String, dynamic>{},
    'deviceSpecificSettings': <String, dynamic>{},
    'deviceId': 'reader-fixture-device',
    'webdav': <String>[],
  };
  values.addAll(settings);
  final previous = {for (final key in values.keys) key: appdata.settings[key]};
  for (final entry in values.entries) {
    appdata.settings[entry.key] = entry.value;
  }
  final local = LocalManager();
  late LocalComic comic;
  await tester.runAsync(() async {
    final firstChapter = chapters == null
        ? null
        : LocalManager.getChapterDirectoryName(chapters.ids.first);
    final dir = Directory(
      '${root.path}/local/comic${firstChapter == null ? '' : '/$firstChapter'}',
    )..createSync(recursive: true);
    File('${root.path}/local_path').writeAsStringSync('${root.path}/local');
    final bytes = await _pageBytes(320, 320);
    for (var i = 1; i <= pages; i++) {
      final size = imageSizes[i];
      final data = size == null
          ? bytes
          : await _pageBytes(size.width.toInt(), size.height.toInt());
      File('${dir.path}/$i.png').writeAsBytesSync(data);
    }
    await local.init();
    await LocalFavoritesManager().init();
    prepareFavorites?.call(LocalFavoritesManager());
    await HistoryManager().init();
    await ReadLaterManager().init();
    comic = LocalComic(
      id: 'reader-fixture',
      title: 'Reader fixture',
      subtitle: '',
      tags: [],
      directory: 'comic',
      chapters: chapters,
      cover: '1.png',
      comicType: ComicType.local,
      downloadedChapters: const [],
      createdAt: DateTime.now(),
    );
    await local.add(comic);
  });
  addTearDown(() async {
    try {
      await beforeRelease?.call();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        local.close();
        LocalFavoritesManager().close();
        HistoryManager().close();
        ReadLaterManager().close();
        await deleteEventually(root);
      });
    } finally {
      for (final entry in previous.entries) {
        appdata.settings[entry.key] = entry.value;
      }
    }
  });
  return comic;
}

Future<void> seedLocalLibrary(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await _seedLocalComic(tester);
}

Future<dynamic> openReader(
  WidgetTester tester,
  String mode, {
  Map<int, Size> imageSizes = const {},
  Map<String, dynamic> settings = const {},
  ComicChapters? chapters,
  int initialChapter = 1,
  void Function(LocalFavoritesManager favorites)? prepareFavorites,
}) async {
  tester.view.physicalSize = const Size(1000, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final values = <String, dynamic>{'readerMode': mode, ...settings};
  final comic = await _seedLocalComic(
    tester,
    settings: values,
    imageSizes: imageSizes,
    chapters: chapters,
    prepareFavorites: prepareFavorites,
    beforeRelease: () async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
    },
  );
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      builder: (context, child) => WindowFrame(child!),
      home: Reader(
        type: ComicType.local,
        cid: comic.id,
        name: comic.title,
        chapters: chapters,
        initialPage: 10,
        initialChapter: initialChapter,
        history: History.fromModel(model: comic, ep: 1, page: 10),
        author: '',
        tags: [],
      ),
    ),
  );
  await settle(tester);
  final dynamic state = tester.state(find.byType(Reader));
  for (var i = 0; i < 20 && state.images == null; i++) {
    await settle(tester);
  }
  expect(state.images, hasLength(30));
  for (var i = 0; i < 20 && find.byType(RawImage).evaluate().isEmpty; i++) {
    await settle(tester);
  }
  expect(find.byType(RawImage), findsWidgets);
  return state;
}
