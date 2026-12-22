import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:window_manager/window_manager.dart';

import 'support/temp_dir.dart';

// ignore: getter_not_subtype_setter_types
class _FakeWindow extends Window {
  _FakeWindow() : super.borrowed(0);

  @override
  native.Rectangle bounds = const native.Rectangle(
    x: 10,
    y: 10,
    width: 900,
    height: 600,
  );

  @override
  bool isMaximized = false;

  int addCount = 0;
  int removeCount = 0;
  FutureOr<void> Function(WindowEvent event)? _listener;

  @override
  ListenerId addListener(FutureOr<void> Function(WindowEvent) callback) {
    addCount++;
    _listener = callback;
    return addCount;
  }

  @override
  bool removeListener(ListenerId listenerId) {
    removeCount++;
    _listener = null;
    return true;
  }

  void emit(WindowEvent event) {
    _listener?.call(event);
  }
}

void main() {
  testWidgets(
    'window placement writes once after movement settles and restores',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('window-placement-'),
      ))!;
      final previousProvider = WindowPlacement.windowProvider;
      final previousWrite = WindowPlacement.writeOverride;
      final previousCache = WindowPlacement.cache;
      final previousValid = WindowPlacement.lastValidRect;
      App.dataPath = root.path;
      addTearDown(() async {
        WindowPlacement.stop();
        WindowPlacement.windowProvider = previousProvider;
        WindowPlacement.writeOverride = previousWrite;
        WindowPlacement.cache = previousCache;
        WindowPlacement.lastValidRect = previousValid;
        await deleteTempDirectory(tester, root);
      });

      final window = _FakeWindow()
        ..bounds = const native.Rectangle(
          x: 100,
          y: 80,
          width: 1000,
          height: 700,
        );
      final writes = <WindowPlacement>[];
      WindowPlacement.cache = WindowPlacement.defaultPlacement;
      WindowPlacement.lastValidRect = null;
      WindowPlacement.windowProvider = () => window;
      WindowPlacement.writeOverride = (placement) {
        writes.add(placement);
        File('${App.dataPath}/window_placement').writeAsStringSync(
          jsonEncode({
            'width': placement.rect.width,
            'height': placement.rect.height,
            'x': placement.rect.topLeft.dx,
            'y': placement.rect.topLeft.dy,
            'isMaximized': placement.isMaximized,
          }),
        );
        return Future<void>.value();
      };

      WindowPlacement.loop();
      await tester.pump();
      expect(window.addCount, 1);
      expect(writes, hasLength(1));
      expect(writes.single.rect, const Rect.fromLTWH(100, 80, 1000, 700));
      writes.clear();

      for (var i = 1; i <= 3; i++) {
        window.bounds = native.Rectangle(
          x: 100 + i * 10,
          y: 80,
          width: 1000,
          height: 700,
        );
        window.emit(
          WindowResizedEvent(
            windowId: 1,
            newSize: const native.Size(width: 1000, height: 700),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(writes, isEmpty);
      await tester.pump(const Duration(milliseconds: 149));
      expect(writes, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(writes, hasLength(1));
      expect(writes.single.rect, const Rect.fromLTWH(130, 80, 1000, 700));

      final restored = await tester.runAsync(WindowPlacement.loadFromFile);
      expect(restored!.rect, const Rect.fromLTWH(130, 80, 1000, 700));
      expect(restored.isMaximized, isFalse);

      writes.clear();
      window.isMaximized = true;
      window.bounds = const native.Rectangle(
        x: 0,
        y: 0,
        width: 1920,
        height: 1080,
      );
      window.emit(const WindowMaximizedEvent(windowId: 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes, isEmpty);
      WindowPlacement.flushSync();
      expect(writes, hasLength(1));
      expect(writes.single.isMaximized, isTrue);
      expect(WindowPlacement.timer, isNull);

      window.bounds = const native.Rectangle(
        x: -32000,
        y: -32000,
        width: 100,
        height: 100,
      );
      expect(
        WindowPlacement.current.rect,
        const Rect.fromLTWH(0, 0, 1920, 1080),
      );

      WindowPlacement.stop();
      expect(window.removeCount, 1);
    },
  );
}
