import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/translations.dart';

import 'support/temp_dir.dart';

void main() {
  testWidgets(
    'continuous reader remains scrollable after repeated scrubbing and margin drags',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await AppTranslation.init();
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('reader-scrub-'),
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
      appdata.settings['readerMode'] = 'continuousTopToBottom';
      appdata.settings['enablePageAnimation'] = true;
      appdata.settings['limitImageWidth'] = true;
      appdata.settings['enableClockAndBatteryInfoInReader'] = false;
      appdata.settings['enableTurnPageByVolumeKey'] = false;
      appdata.settings['removeReadLaterOnComplete'] = false;
      appdata.settings['webdav'] = [];
      final local = LocalManager();
      late LocalComic comic;
      await tester.runAsync(() async {
        final dir = Directory('${root.path}/local/comic')
          ..createSync(recursive: true);
        File('${root.path}/local_path').writeAsStringSync('${root.path}/local');
        final bytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
        );
        for (var i = 1; i <= 30; i++) {
          File('${dir.path}/$i.png').writeAsBytesSync(bytes);
        }
        await local.init();
        await LocalFavoritesManager().init();
        await HistoryManager().init();
        comic = LocalComic(
          id: 'scrub-test',
          title: 'Scrub test',
          subtitle: '',
          tags: [],
          directory: 'comic',
          chapters: null,
          cover: '1.png',
          comicType: ComicType.local,
          downloadedChapters: [],
          createdAt: DateTime.now(),
        );
        await local.add(comic);
      });
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => WindowFrame(child!),
          home: Reader(
            type: ComicType.local,
            cid: comic.id,
            name: comic.title,
            chapters: null,
            history: History.fromModel(model: comic, ep: 1, page: 1),
            author: '',
            tags: [],
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      for (
        var i = 0;
        i < 20 &&
            tester.widget<CustomSlider>(find.byType(CustomSlider)).max < 30;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(CustomSlider), findsOneWidget);
      expect(tester.widget<CustomSlider>(find.byType(CustomSlider)).max, 30);
      final dynamic state = tester.state(find.byType(Reader));
      Future<void> settleUntil(int page) async {
        for (var i = 0; i < 60 && state.page != page; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      for (final page in [25.0, 3.0, 28.0, 5.0, 16.0]) {
        final slider = tester.widget<CustomSlider>(find.byType(CustomSlider));
        slider.onChanged(page);
        slider.onChangeEnd!(page);
      }
      await settleUntil(16);
      expect(state.page, 16);
      expect(tester.widget<CustomSlider>(find.byType(CustomSlider)).value, 16);
      final previewSlider = tester.widget<CustomSlider>(
        find.byType(CustomSlider),
      );
      previewSlider.onChanged(18.0);
      previewSlider.onChanged(24.0);
      expect(state.page, 16);
      await settleUntil(24);
      expect(state.page, 24);
      previewSlider.onChanged(17.0);
      expect(state.page, 24);
      await settleUntil(17);
      expect(state.page, 17);
      previewSlider.onChanged(23.0);
      previewSlider.onChangeEnd!(20.0);
      expect(state.page, 17);
      await settleUntil(20);
      expect(tester.widget<CustomSlider>(find.byType(CustomSlider)).value, 20);
      expect(state.page, 20);
      final cancelSlider = tester.widget<CustomSlider>(
        find.byType(CustomSlider),
      );
      cancelSlider.onChanged(9.0);
      await settleUntil(9);
      expect(state.page, 9);
      cancelSlider.onChangeCancel!();
      await settleUntil(20);
      expect(state.page, 20);
      expect(tester.widget<CustomSlider>(find.byType(CustomSlider)).value, 20);
      final blockers = tester.widgetList<AbsorbPointer>(
        find.byType(AbsorbPointer),
      );
      expect(blockers.where((w) => w.absorbing), isEmpty);
      final beforeDrag = tester
          .widget<CustomSlider>(find.byType(CustomSlider))
          .value;
      final scrollBefore = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      await tester.dragFrom(const Offset(40, 450), const Offset(0, -350));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final afterDrag = tester
          .widget<CustomSlider>(find.byType(CustomSlider))
          .value;
      final scrollAfter = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      expect(beforeDrag, 20);
      expect(scrollAfter, greaterThan(scrollBefore));
      expect(afterDrag, greaterThanOrEqualTo(beforeDrag));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => WindowFrame(child!),
          home: const SizedBox(),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      local.close();
      LocalFavoritesManager().close();
      HistoryManager().close();
      await deleteTempDirectory(tester, root);
    },
  );
}
