import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:venera/utils/atomic_file.dart';

class AppDataSnapshot {
  const AppDataSnapshot({
    required this.dataPath,
    required this.json,
    required this.baseDisabledSyncFields,
    required this.readerScopedSettingContainers,
    this.previousAppDigest,
    this.previousSyncDigest,
  });

  final String dataPath;
  final Map<String, dynamic> json;
  final List<String> baseDisabledSyncFields;
  final List<String> readerScopedSettingContainers;
  final String? previousAppDigest;
  final String? previousSyncDigest;
}

class AppDataWriteResult {
  const AppDataWriteResult({
    required this.appDigest,
    required this.syncDigest,
    required this.wroteAppData,
    required this.wroteSyncData,
  });

  final String appDigest;
  final String syncDigest;
  final bool wroteAppData;
  final bool wroteSyncData;

  bool get changed => wroteAppData || wroteSyncData;
}

typedef AppDataWriteExecutor =
    Future<AppDataWriteResult> Function(AppDataSnapshot snapshot);

/// Encodes and writes both files in a short-lived worker isolate. A failed
/// spawn (some tests or embedded hosts disallow spawning) falls back to the
/// calling isolate rather than dropping the save.
Future<AppDataWriteResult> writeAppDataSnapshot(
  AppDataSnapshot snapshot,
) async {
  final dataPath = snapshot.dataPath;
  final json = snapshot.json;
  final baseDisabledSyncFields = snapshot.baseDisabledSyncFields;
  final readerScopedSettingContainers = snapshot.readerScopedSettingContainers;
  final previousAppDigest = snapshot.previousAppDigest;
  final previousSyncDigest = snapshot.previousSyncDigest;
  try {
    return await Isolate.run(
      () => _writeAppDataSnapshot(
        dataPath: dataPath,
        json: json,
        baseDisabledSyncFields: baseDisabledSyncFields,
        readerScopedSettingContainers: readerScopedSettingContainers,
        previousAppDigest: previousAppDigest,
        previousSyncDigest: previousSyncDigest,
      ),
    );
  } on IsolateSpawnException {
    return _writeAppDataSnapshot(
      dataPath: dataPath,
      json: json,
      baseDisabledSyncFields: baseDisabledSyncFields,
      readerScopedSettingContainers: readerScopedSettingContainers,
      previousAppDigest: previousAppDigest,
      previousSyncDigest: previousSyncDigest,
    );
  } on UnsupportedError {
    return _writeAppDataSnapshot(
      dataPath: dataPath,
      json: json,
      baseDisabledSyncFields: baseDisabledSyncFields,
      readerScopedSettingContainers: readerScopedSettingContainers,
      previousAppDigest: previousAppDigest,
      previousSyncDigest: previousSyncDigest,
    );
  } on ArgumentError {
    return _writeAppDataSnapshot(
      dataPath: dataPath,
      json: json,
      baseDisabledSyncFields: baseDisabledSyncFields,
      readerScopedSettingContainers: readerScopedSettingContainers,
      previousAppDigest: previousAppDigest,
      previousSyncDigest: previousSyncDigest,
    );
  }
}

Future<AppDataWriteResult> writeAppDataSnapshotInline(
  AppDataSnapshot snapshot,
) {
  return _writeAppDataSnapshot(
    dataPath: snapshot.dataPath,
    json: snapshot.json,
    baseDisabledSyncFields: snapshot.baseDisabledSyncFields,
    readerScopedSettingContainers: snapshot.readerScopedSettingContainers,
    previousAppDigest: snapshot.previousAppDigest,
    previousSyncDigest: snapshot.previousSyncDigest,
  );
}

Future<AppDataWriteResult> _writeAppDataSnapshot({
  required String dataPath,
  required Map<String, dynamic> json,
  required List<String> baseDisabledSyncFields,
  required List<String> readerScopedSettingContainers,
  String? previousAppDigest,
  String? previousSyncDigest,
}) async {
  final appData = jsonEncode(json);
  final syncData = jsonEncode(
    _buildSyncJson(json, baseDisabledSyncFields, readerScopedSettingContainers),
  );
  final appDigest = _digest(appData);
  final syncDigest = _digest(syncData);
  final appFile = File(p.join(dataPath, 'appdata.json'));
  final syncFile = File(p.join(dataPath, 'syncdata.json'));
  final writeAppData =
      previousAppDigest != appDigest || !await appFile.exists();
  final writeSyncData =
      previousSyncDigest != syncDigest || !await syncFile.exists();
  if (writeAppData || writeSyncData) {
    final writes = <Future<void>>[
      if (writeAppData) atomicWriteString(appFile, appData),
      if (writeSyncData) atomicWriteString(syncFile, syncData),
    ];
    await Future.wait(writes);
  }
  return AppDataWriteResult(
    appDigest: appDigest,
    syncDigest: syncDigest,
    wroteAppData: writeAppData,
    wroteSyncData: writeSyncData,
  );
}

String _digest(String content) =>
    sha256.convert(utf8.encode(content)).toString();

Map<String, dynamic> _buildSyncJson(
  Map<String, dynamic> json,
  List<String> baseDisabledSyncFields,
  List<String> readerScopedSettingContainers,
) {
  final settings = json['settings'];
  final rawSettings = settings is Map ? settings : const <dynamic, dynamic>{};
  final disabledFields = <String>[
    ...baseDisabledSyncFields,
    ..._splitField(rawSettings['disableSyncFields']?.toString() ?? ''),
  ];
  return {
    for (final entry in json.entries)
      entry.key: entry.key == 'settings'
          ? _copySyncSettings(
              rawSettings,
              disabledFields,
              readerScopedSettingContainers,
            )
          : entry.value,
  };
}

Map<String, dynamic> _copySyncSettings(
  Map rawSettings,
  List<String> disabledFields,
  List<String> readerScopedSettingContainers,
) {
  final copy = <String, dynamic>{};
  for (final entry in rawSettings.entries) {
    if (entry.key is! String) continue;
    final key = entry.key as String;
    final value = entry.value;
    if (readerScopedSettingContainers.contains(key) && value is Map) {
      final container = <String, dynamic>{};
      for (final scoped in value.entries) {
        if (scoped.key is! String) continue;
        final scopedValue = scoped.value;
        container[scoped.key as String] = scopedValue is Map
            ? Map<String, dynamic>.from(scopedValue)
            : scopedValue;
      }
      copy[key] = container;
    } else {
      copy[key] = value;
    }
  }
  _removeSyncDisabledFields(
    copy,
    disabledFields,
    readerScopedSettingContainers,
  );
  return copy;
}

void _removeSyncDisabledFields(
  Map<String, dynamic> settings,
  List<String> disabledFields,
  List<String> readerScopedSettingContainers,
) {
  for (final field in settings.keys.toList()) {
    if (disabledFields.contains(field)) {
      settings.remove(field);
    }
  }
  for (final containerKey in readerScopedSettingContainers) {
    final container = settings[containerKey];
    if (container is Map) {
      for (final scopedSettings in container.values) {
        if (scopedSettings is Map) {
          for (final field in scopedSettings.keys.toList()) {
            if (disabledFields.contains(field)) {
              scopedSettings.remove(field);
            }
          }
        }
      }
    }
  }
}

List<String> _splitField(String merged) {
  return merged
      .split(',')
      .map((field) => field.trim())
      .where((field) => field.isNotEmpty)
      .toList();
}
