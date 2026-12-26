import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shimmer_animation/shimmer_animation.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';

import 'support/source_fixture.dart';
import 'support/temp_dir.dart';
import 'support/test_translations.dart';

void main() {
  testWidgets('comic loading shimmer is wrapped in a repaint boundary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await ensureTestTranslations();
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('comic-loading-'),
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
    final pending = Completer<Res<ComicDetails>>();
    final source = sourceFixture(
      key: 'loading-fixture',
      details: (_) => pending.future,
    );
    ComicSourceManager().add(source);
    await tester.runAsync(() async {
      await LocalFavoritesManager().init();
      await HistoryManager().init();
    });
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => WindowFrame(child!),
          home: ComicPage(id: 'comic', sourceKey: source.key, title: 'Loading'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final shimmer = find.byType(Shimmer);
      expect(shimmer, findsOneWidget);
      Element? parent;
      tester.element(shimmer).visitAncestorElements((element) {
        parent = element;
        return false;
      });
      expect(parent!.widget, isA<RepaintBoundary>());
      CustomPainter? shimmerPainter() {
        for (final paint in tester.widgetList<CustomPaint>(
          find.descendant(of: shimmer, matching: find.byType(CustomPaint)),
        )) {
          final foreground = paint.foregroundPainter;
          if (foreground != null &&
              foreground.runtimeType.toString().contains(
                'CustomSplashAnimation',
              )) {
            return foreground;
          }
        }
        return null;
      }

      final firstPainter = shimmerPainter();
      expect(firstPainter, isNotNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(identical(shimmerPainter(), firstPainter), isFalse);
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(tester.takeException(), isNull);
    } finally {
      ComicSourceManager().remove(source.key);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        LocalFavoritesManager().close();
        HistoryManager().close();
      });
      await deleteTempDirectory(tester, root);
    }
  });
}
