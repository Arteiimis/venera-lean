import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

import 'temp_dir.dart';

class AppdataTestScope {
  AppdataTestScope({bool stubWrites = true, bool useCacheRoot = false})
    : _useCacheRoot = useCacheRoot {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    previousExecutor = appdata.debugWriteExecutor;
    previousDataPath = _readPath(() => App.dataPath);
    previousCachePath = _readPath(() => App.cachePath);
    root = Directory.systemTemp.createTempSync('venera-appdata-scope-');
    App.dataPath = root.path;
    if (useCacheRoot) App.cachePath = root.path;
    if (stubWrites) {
      appdata.debugWriteExecutor = (_) async => const AppDataWriteResult(
        appDigest: '',
        syncDigest: '',
        wroteAppData: false,
        wroteSyncData: false,
      );
    }
  }

  final bool _useCacheRoot;
  late final Map<String, dynamic> snapshot;
  late final AppDataWriteExecutor? previousExecutor;
  late final Directory root;
  String? previousDataPath;
  String? previousCachePath;

  static String? _readPath(String Function() read) {
    try {
      return read();
    } catch (_) {
      return null;
    }
  }

  Future<void> restore([WidgetTester? tester]) async {
    if (tester != null) {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(appdata.flushPendingWrites);
    } else {
      await appdata.flushPendingWrites();
    }
    appdata.debugWriteExecutor = previousExecutor;
    // App.dataPath is a late field and cannot be reset to uninitialized, so
    // keep the temp directory as a stable fallback when it was never set.
    final canDelete =
        previousDataPath != null &&
        (!_useCacheRoot || previousCachePath != null);
    if (canDelete) {
      App.dataPath = previousDataPath!;
      if (previousCachePath != null) App.cachePath = previousCachePath!;
      if (tester != null) {
        await deleteTempDirectory(tester, root);
      } else {
        await deleteEventually(root);
      }
    }
    appdata.restoreMemorySnapshot(snapshot);
  }
}
