import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

import 'temp_dir.dart';

class AppdataTestScope {
  AppdataTestScope() {
    snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(appdata.toJson())),
    );
    previousExecutor = appdata.debugWriteExecutor;
    previousDataPath = _readDataPath();
    root = Directory.systemTemp.createTempSync('venera-appdata-scope-');
    App.dataPath = root.path;
    appdata.debugWriteExecutor = (_) async => const AppDataWriteResult(
      appDigest: '',
      syncDigest: '',
      wroteAppData: false,
      wroteSyncData: false,
    );
  }

  late final Map<String, dynamic> snapshot;
  late final AppDataWriteExecutor? previousExecutor;
  late final Directory root;
  String? previousDataPath;

  static String? _readDataPath() {
    try {
      return App.dataPath;
    } catch (_) {
      return null;
    }
  }

  Future<void> restore(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(appdata.flushPendingWrites);
    appdata.debugWriteExecutor = previousExecutor;
    // App.dataPath is a late field and cannot be reset to uninitialized, so
    // keep the temp directory as a stable fallback when it was never set.
    if (previousDataPath != null) {
      App.dataPath = previousDataPath!;
      await deleteTempDirectory(tester, root);
    }
    appdata.restoreMemorySnapshot(snapshot);
  }
}
