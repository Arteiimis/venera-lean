import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/log.dart';

/// Opens a database that lives in the app data directory.
///
/// The default rollback journal fsyncs both the journal and the database on
/// every commit. Once another program saturates the disk those fsyncs take
/// hundreds of milliseconds, and because sqlite3 blocks the calling isolate
/// every history, favorite or cache write turns into a dropped frame. WAL keeps
/// commits in the log and `synchronous = NORMAL` only fsyncs at checkpoints, so
/// a commit still survives a process crash while the per-write stall is gone.
Database openAppDatabase(String path) {
  final db = sqlite3.open(path);
  try {
    db.execute('PRAGMA journal_mode = WAL;');
    db.execute('PRAGMA synchronous = NORMAL;');
    db.execute('PRAGMA busy_timeout = 5000;');
  } catch (_) {
    // A damaged file throws here; release the handle so the caller can move
    // the file aside on platforms that lock open databases.
    db.close();
    rethrow;
  }
  return db;
}

Future<Database> openAppDatabaseWithRecovery({
  required String path,
  required String integrityCheckFailedMessage,
  required String logTag,
  required void Function(Database db) createSchema,
}) async {
  Database? db;
  try {
    db = openAppDatabase(path);
    if (!verifyAppDatabase(db, path)) {
      throw StateError(integrityCheckFailedMessage);
    }
  } catch (e, s) {
    Log.error(
      logTag,
      'Database is corrupt; preserving it and creating a new one: $e',
      s,
    );
    try {
      db?.close();
    } catch (_) {
      // ignore: empty_catches
    }
    final backup = File(
      '$path.corrupt.${DateTime.now().millisecondsSinceEpoch}',
    );
    final old = File(path);
    if (old.existsSync()) {
      await old.rename(backup.path);
    }
    db = openAppDatabase(path);
  }
  createSchema(db);
  return db;
}

bool verifyAppDatabase(Database db, String path) {
  final marker = File('$path.verified');
  final stamp = _fileStamp(path);
  if (stamp != null) {
    try {
      if (marker.readAsStringSync() == stamp) return true;
    } on FileSystemException {
      // ignore: empty_catches
    }
  }
  final result = db.select('PRAGMA quick_check;');
  if (result.isEmpty || result.first[0] != 'ok') return false;
  if (stamp != null) {
    try {
      // Written synchronously so the check never leaves a write in flight
      // while the data directory is being replaced or deleted.
      marker.writeAsStringSync(stamp);
    } on FileSystemException {
      // A read-only data directory only loses the shortcut.
    }
  }
  return true;
}

String? _fileStamp(String path) {
  try {
    final stat = File(path).statSync();
    return '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
  } on FileSystemException {
    return null;
  }
}
