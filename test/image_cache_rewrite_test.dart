@Tags(['environment'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/network/images.dart';

import 'support/source_fixture.dart';
import 'support/temp_dir.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=';
const _webp = 'UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoBAAEAAwA0JaQAA3AA/vuUAAA=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a cached image that never went through the source script is discarded',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'prime-image-rewrite-',
      );
      App.dataPath = root.path;
      App.cachePath = Directory('${root.path}/cache').path;
      CacheManager.instance = null;
      const key = 'rewrite_fixture';
      ComicSourceManager().add(
        sourceFixture(
          key: key,
          imageConfig: (imageKey, comicId, epId) async => {
            'modifyImage': 'let modifyImage = (image) => image',
          },
        ),
      );
      final rewritten = base64Decode(_png);
      final scrambled = base64Decode(_webp);
      try {
        const rewrittenKey =
            'http://127.0.0.1:1/page@rewrite_fixture@comic@chapter';
        await CacheManager().writeCache(rewrittenKey, rewritten);
        final events = await ImageDownloader.loadComicImageUnwrapped(
          'http://127.0.0.1:1/page',
          key,
          'comic',
          'chapter',
        ).toList();
        expect(events.single.imageBytes, rewritten);

        const scrambledKey =
            'http://127.0.0.1:2/page@rewrite_fixture@comic@chapter';
        await CacheManager().writeCache(scrambledKey, scrambled);
        await expectLater(
          ImageDownloader.loadComicImageUnwrapped(
            'http://127.0.0.1:2/page',
            key,
            'comic',
            'chapter',
          ).toList(),
          throwsA(anything),
        );
        expect(await CacheManager().readCache(scrambledKey), isNull);
      } finally {
        await CacheManager.instance?.close();
        CacheManager.instance = null;
        await deleteEventually(root);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
