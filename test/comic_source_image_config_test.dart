@Tags(['environment'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/js_engine.dart';

// A source builds its image script with a template literal, and quickjs-ng
// keeps such a concatenation as a rope once it passes 1024 bytes. The Dart
// bridge converted only plain strings, so the script arrived as null and JM
// pages were rendered with their strips still swapped.
const _source = r'''
class RopeConfig extends ComicSource {
    name = "RopeConfig"
    key = "rope_config"
    version = "1.0.0"
    minAppVersion = "1.0.0"
    search = {}

    comic = {
        loadInfo: async (id) => new ComicDetails({
            title: id,
            cover: "",
            chapters: {"ep": "第1話"},
        }),
        loadEp: async (comicId, epId) => ({ images: [] }),
        onImageLoad: (url, comicId, epId) => {
            let num = 42
            return {
                headers: { "referer": "https://example.com" },
                modifyImage: `${"a".repeat(600)}${"b".repeat(500)}-${num}`,
                onLoadFailed: () => ({ headers: {} }),
            }
        },
        onThumbnailLoad: (url) => ({ headers: {} }),
    }
}
''';

const _asyncSource = r'''
class RopeAsync extends ComicSource {
    name = "RopeAsync"
    key = "rope_async"
    version = "1.0.0"
    minAppVersion = "1.0.0"
    search = {}

    comic = {
        loadInfo: async (id) => new ComicDetails({ title: id, cover: "" }),
        loadEp: async (comicId, epId) => ({ images: [] }),
        onImageLoad: async (url, comicId, epId) => ({
            headers: {},
            modifyImage: `${"x".repeat(700)}${"y".repeat(400)}`,
        }),
    }
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('rope_config-');
    App.dataPath = root.path;
    await JsEngine().init();
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test(
    'image loading config keeps a script built from a rope string',
    () async {
      final source = await ComicSourceParser().parse(
        _source,
        '${root.path}/r.js',
      );
      final config = await source.getImageLoadingConfig!(
        'https://example.com/1.webp',
        'comic',
        'ep',
      );
      expect(config['modifyImage'], '${'a' * 600}${'b' * 500}-42');
      expect(config['headers'], isA<Map>());
      expect(config['onLoadFailed'], isNotNull);
    },
  );

  test('an async image loading config is flattened after awaiting', () async {
    final source = await ComicSourceParser().parse(
      _asyncSource,
      '${root.path}/a.js',
    );
    final config = await source.getImageLoadingConfig!(
      'https://example.com/2.webp',
      'comic',
      'ep',
    );
    expect(config['modifyImage'], 'x' * 700 + 'y' * 400);
  });
}
