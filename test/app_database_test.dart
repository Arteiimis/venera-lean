import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/db.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('app-database-');
  });

  tearDown(() {
    directory.deleteSync(recursive: true);
  });

  test('app databases commit through a write-ahead log', () {
    final path = '${directory.path}/history.db';
    final db = openAppDatabase(path);
    addTearDown(db.close);

    expect(db.select('PRAGMA journal_mode;').first[0], 'wal');
    expect(db.select('PRAGMA synchronous;').first[0], 1);
    expect(db.select('PRAGMA busy_timeout;').first[0], 5000);

    db.execute('CREATE TABLE history (id TEXT);');
    db.execute('INSERT INTO history VALUES (?)', ['comic']);
    expect(db.select('SELECT id FROM history;').first[0], 'comic');
  });

  test('verification succeeds once and records the verified file state', () {
    final path = '${directory.path}/local_favorite.db';
    final db = openAppDatabase(path);
    addTearDown(db.close);
    db.execute('CREATE TABLE favorites (id TEXT);');

    expect(verifyAppDatabase(db, path), isTrue);
    final stat = File(path).statSync();
    final marker = File('$path.verified');
    final expected = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
    expect(marker.readAsStringSync(), expected);
    expect(verifyAppDatabase(db, path), isTrue);
  });

  test('a damaged database cannot be opened as an app database', () {
    final path = '${directory.path}/read_later.db';
    File(path).writeAsStringSync('not a sqlite database');

    expect(() => openAppDatabase(path), throwsA(isA<SqliteException>()));
  });

  test(
    'recovery open verifies WAL data in a worker and records the stamp',
    () async {
      final path = '${directory.path}/history.db';
      final db = await openAppDatabaseWithRecovery(
        path: path,
        integrityCheckFailedMessage: 'integrity check failed',
        logTag: 'AppDatabaseTest',
        createSchema: (db) {
          db.execute('CREATE TABLE IF NOT EXISTS history (id TEXT);');
        },
      );
      addTearDown(db.close);

      expect(db.select('PRAGMA journal_mode;').first[0], 'wal');
      final marker = File('$path.verified');
      expect(marker.existsSync(), isTrue);
      expect(await verifyAppDatabaseAsync(path), isTrue);

      db.execute('INSERT INTO history VALUES (?)', ['comic']);
      await marker.delete();
      expect(await verifyAppDatabaseAsync(path), isTrue);
      expect(marker.existsSync(), isTrue);
    },
  );

  test(
    'recovery replaces a damaged database after worker verification',
    () async {
      final path = '${directory.path}/read_later.db';
      File(path).writeAsStringSync('not a sqlite database');
      final db = await openAppDatabaseWithRecovery(
        path: path,
        integrityCheckFailedMessage: 'integrity check failed',
        logTag: 'AppDatabaseTest',
        createSchema: (db) {
          db.execute('CREATE TABLE IF NOT EXISTS read_later (id TEXT);');
        },
      );
      addTearDown(db.close);

      expect(() => db.select('SELECT * FROM read_later;'), returnsNormally);
      final backups = directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.contains('.corrupt.'))
          .toList();
      expect(backups, hasLength(1));
      expect(backups.single.readAsStringSync(), 'not a sqlite database');
    },
  );
}
