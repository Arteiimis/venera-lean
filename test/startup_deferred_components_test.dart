import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/log.dart';

import 'support/source_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'startup favorites init defers translated tag backfill and identity scan',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'venera-favorites-deferred-',
      );
      addTearDown(() async {
        LocalFavoritesManager().close();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
        await directory.delete(recursive: true);
      });
      App.dataPath = directory.path;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => directory.path,
          );

      final dbPath = '${directory.path}/local_favorite.db';
      final db = sqlite3.open(dbPath);
      db.execute('''
        CREATE TABLE "Legacy" (
          id TEXT, name TEXT, author TEXT, type INTEGER, tags TEXT,
          cover_path TEXT, time TEXT, display_order INTEGER
        );
      ''');
      db.execute('INSERT INTO "Legacy" VALUES (?, ?, ?, ?, ?, ?, ?, ?);', [
        'comic-1',
        'Comic',
        'Author',
        123,
        'language:english',
        'cover',
        '',
        0,
      ]);
      db.execute('''
        CREATE TABLE folder_order (folder_name TEXT PRIMARY KEY, order_value INT);
      ''');
      db.execute('INSERT INTO folder_order VALUES (?, ?);', ['Legacy', 0]);
      db.close();

      final manager = LocalFavoritesManager();
      manager.close();
      await manager.initForStartup();

      expect(manager.isInitialized, isTrue);
      expect(manager.folderNames, ['Legacy']);
      expect(manager.folderComics('Legacy'), 1);
      expect(manager.totalComics, 0);
      var notifications = 0;
      manager.addListener(() => notifications++);

      final before = sqlite3.open(dbPath);
      try {
        final row = before
            .select('SELECT translated_tags FROM "Legacy";')
            .single;
        expect(row['translated_tags'], isNull);
      } finally {
        before.close();
      }

      await manager.completeDeferredInitialization();

      expect(manager.totalComics, 1);
      expect(notifications, 1);
      final after = sqlite3.open(dbPath);
      try {
        final row = after
            .select('SELECT translated_tags FROM "Legacy";')
            .single;
        expect(row['translated_tags'], isNotNull);
      } finally {
        after.close();
      }
    },
  );

  test(
    'source parsing yields between files and continues after a parse error',
    () async {
      Log.clear();
      final directory = await Directory.systemTemp.createTemp(
        'venera-source-parse-',
      );
      addTearDown(() => directory.delete(recursive: true));
      for (final name in ['a.js', 'b.js', 'c.js', 'notes.txt']) {
        await File('${directory.path}/$name').writeAsString('// $name');
      }

      final events = <String>[];
      final parsed = <String>[];
      await ComicSourceManager.parseComicSourceFiles(
        directory: directory,
        parse: (file) async {
          final name = file.uri.pathSegments.last;
          events.add('parse:$name');
          if (name == 'b.js') {
            throw StateError('broken source script');
          }
          return sourceFixture(key: name);
        },
        add: (source) => parsed.add(source.key),
        yieldBetween: () async => events.add('yield'),
      );

      expect(parsed, unorderedEquals(['a.js', 'c.js']));
      expect(events.where((event) => event == 'yield').length, 2);
      expect(events.length, 5);
      for (var i = 0; i < events.length; i++) {
        expect(events[i].startsWith(i.isEven ? 'parse:' : 'yield'), isTrue);
      }
      expect(
        Log.logs.any(
          (entry) =>
              entry.level == LogLevel.error &&
              entry.content.contains('broken source script'),
        ),
        isTrue,
      );
    },
  );
}
