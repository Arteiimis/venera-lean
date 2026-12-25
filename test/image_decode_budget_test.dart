import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/base_image_provider.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/foundation/image_provider/reader_image.dart';
import 'package:venera/network/images.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decode budget enters provider key, equality and hashCode', () {
    const original = CachedImageProvider(
      'https://example.com/cover.jpg',
      sourceKey: 'source',
      cid: 'comic',
    );
    const tile = CachedImageProvider(
      'https://example.com/cover.jpg',
      sourceKey: 'source',
      cid: 'comic',
      decodeBudget: ImageDecodeBudget.tileCover,
    );
    const brief = CachedImageProvider(
      'https://example.com/cover.jpg',
      sourceKey: 'source',
      cid: 'comic',
      decodeBudget: ImageDecodeBudget.briefCover,
    );
    expect(original.key, isNot(tile.key));
    expect(tile.key, isNot(brief.key));
    expect(original, isNot(tile));
    expect(tile, isNot(brief));
    expect(original.hashCode, isNot(tile.hashCode));
    expect(tile.hashCode, isNot(brief.hashCode));
  });

  test('decode budgets scale decoded pixels to the tier size', () {
    const original = CachedImageProvider('https://example.com/cover.jpg');
    expect(original.enableResize, isFalse);
    expect(original.getTargetSize(4000, 3000).width, 4000);

    const tile = CachedImageProvider(
      'https://example.com/cover.jpg',
      decodeBudget: ImageDecodeBudget.tileCover,
    );
    expect(tile.enableResize, isTrue);
    expect(tile.resizeExtremeRatios, isTrue);
    expect(tile.maxDecodedPixel, BaseImageProvider.tileCoverPixelBudget);
    final tileTarget = tile.getTargetSize(2400, 3400);
    expect(
      tileTarget.width! * tileTarget.height!,
      lessThanOrEqualTo(BaseImageProvider.tileCoverPixelBudget * 1.01),
    );
    expect(tileTarget.width! / tileTarget.height!, closeTo(2400 / 3400, 0.01));
    final tileSmall = tile.getTargetSize(240, 360);
    expect((tileSmall.width, tileSmall.height), (240, 360));

    const brief = CachedImageProvider(
      'https://example.com/cover.jpg',
      decodeBudget: ImageDecodeBudget.briefCover,
    );
    expect(brief.maxDecodedPixel, BaseImageProvider.briefCoverPixelBudget);
    final briefTarget = brief.getTargetSize(4000, 6000);
    expect(
      briefTarget.width! * briefTarget.height!,
      lessThanOrEqualTo(BaseImageProvider.briefCoverPixelBudget * 1.01),
    );
    final banner = brief.getTargetSize(4000, 1000);
    expect(
      banner.width! * banner.height!,
      lessThanOrEqualTo(BaseImageProvider.briefCoverPixelBudget * 1.01),
    );
    expect(banner.width! / banner.height!, closeTo(4, 0.01));
  });

  test('image favorites key includes page and budget tier', () {
    ImageFavorite favorite(int page) =>
        ImageFavorite(page, '', false, 'ep', 'comic', 1, 'source', 'Episode');
    final page1 = ImageFavoritesProvider(favorite(1));
    final page2 = ImageFavoritesProvider(favorite(2));
    expect(page1.key, isNot(page2.key));
    expect(page1, isNot(page2));

    final full = ImageFavoritesProvider(favorite(1));
    final thumbnail = ImageFavoritesProvider(
      favorite(1),
      decodeBudget: ImageDecodeBudget.favoritesTile,
    );
    expect(full.key, isNot(thumbnail.key));
    expect(full, isNot(thumbnail));
    expect(full.hashCode, isNot(thumbnail.hashCode));
    expect(full.enableResize, isFalse);
    expect(thumbnail.enableResize, isTrue);
    final target = thumbnail.getTargetSize(960, 1280);
    expect(
      target.width! * target.height!,
      lessThanOrEqualTo(ImageDecodeBudget.favoritesTile.maxPixels * 1.01),
    );
  });

  test('reader budgets skip costly rescale while guarding extreme pages', () {
    const continuous = ReaderImageProvider(
      'https://example.com/page.jpg',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
    );
    expect(continuous.enableResize, isTrue);
    expect(continuous.resizeExtremeRatios, isFalse);
    expect(
      continuous.maxDecodedPixel,
      BaseImageProvider.galleryReaderPixelBudget,
    );

    // Pages inside the shared reader budget decode untouched.
    final normal = continuous.getTargetSize(3000, 4000);
    expect((normal.width, normal.height), (3000, 4000));
    final moderateStrip = continuous.getTargetSize(1800, 3000);
    expect((moderateStrip.width, moderateStrip.height), (1800, 3000));

    // JPEGs above the budget snap to libjpeg DCT numerator/8 dimensions.
    final jpgBig = continuous.getTargetSize(5333, 3000);
    expect((jpgBig.width, jpgBig.height), (4000, 2250));
    expect(
      jpgBig.width! * jpgBig.height!,
      lessThanOrEqualTo(BaseImageProvider.galleryReaderPixelBudget),
    );
    final strip = continuous.getTargetSize(1080, 20000);
    expect((strip.width, strip.height), (810, 15000));
    expect(strip.width! / strip.height!, closeTo(1080 / 20000, 0.01));
    final wide = continuous.getTargetSize(12000, 2000);
    expect((wide.width, wide.height), (7500, 1250));
    expect(wide.width! / wide.height!, closeTo(6, 0.01));
    expect(
      wide.width! * wide.height!,
      lessThanOrEqualTo(BaseImageProvider.galleryReaderPixelBudget * 1.01),
    );

    const queryJpg = ReaderImageProvider(
      'https://example.com/page.JPEG?token=1',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
    );
    final queryTarget = queryJpg.getTargetSize(5333, 3000);
    expect((queryTarget.width, queryTarget.height), (4000, 2250));

    const tightJpg = ReaderImageProvider(
      'https://example.com/page.jpg',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
      maxDecodedPixels: 1000000,
    );
    final tightTarget = tightJpg.getTargetSize(2000, 2000);
    expect((tightTarget.width, tightTarget.height), (1000, 1000));

    // Worker-native and non-JPEG Skia formats keep full size on ordinary
    // pages, but extreme ratios and custom budgets still use the page budget.
    const jxl = ReaderImageProvider(
      'file:///D:/comic/page.jxl',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
    );
    final jxlTarget = jxl.getTargetSize(4000, 4000);
    expect((jxlTarget.width, jxlTarget.height), (4000, 4000));
    final jxlHuge = jxl.getTargetSize(5000, 4000);
    expect(
      jxlHuge.width! * jxlHuge.height!,
      lessThanOrEqualTo(
        ReaderImageProvider.workerReaderNativePixelLimit * 1.01,
      ),
    );
    final jxlExtreme = jxl.getTargetSize(3000, 8000);
    expect(
      jxlExtreme.width! * jxlExtreme.height!,
      lessThanOrEqualTo(BaseImageProvider.galleryReaderPixelBudget * 1.01),
    );
    expect(jxlExtreme.width! / jxlExtreme.height!, closeTo(0.375, 0.01));

    for (final ext in ['png', 'webp', 'gif']) {
      final provider = ReaderImageProvider(
        'file:///D:/comic/page.$ext',
        'source',
        'comic',
        'ep',
        1,
        enableResize: true,
      );
      final target = provider.getTargetSize(5000, 4000);
      expect((target.width, target.height), (5000, 4000));
      final huge = provider.getTargetSize(6000, 5000);
      expect(
        huge.width! * huge.height!,
        lessThanOrEqualTo(
          ReaderImageProvider.linearReaderNativePixelLimit * 1.01,
        ),
      );
      final extreme = provider.getTargetSize(3000, 8000);
      expect(
        extreme.width! * extreme.height!,
        lessThanOrEqualTo(BaseImageProvider.galleryReaderPixelBudget * 1.01),
      );
      expect(extreme.width! / extreme.height!, closeTo(0.375, 0.01));
    }

    const tightPng = ReaderImageProvider(
      'file:///D:/comic/page.png',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
      maxDecodedPixels: 1000000,
    );
    final tightPngTarget = tightPng.getTargetSize(5000, 4000);
    expect(
      tightPngTarget.width! * tightPngTarget.height!,
      lessThanOrEqualTo(1000000 * 1.01),
    );
    expect(tightPngTarget.width! / tightPngTarget.height!, closeTo(1.25, 0.01));

    const tightJxl = ReaderImageProvider(
      'file:///D:/comic/page.jxl',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
      maxDecodedPixels: 1000000,
    );
    final tightJxlTarget = tightJxl.getTargetSize(5000, 4000);
    expect(
      tightJxlTarget.width! * tightJxlTarget.height!,
      lessThanOrEqualTo(1000000 * 1.01),
    );

    final tinyJpeg = continuous.getTargetSize(7, 20000);
    final tinyFit = continuous.fitTargetSize(
      7,
      20000,
      BaseImageProvider.galleryReaderPixelBudget,
    );
    expect((tinyJpeg.width, tinyJpeg.height), (tinyFit.width, tinyFit.height));

    expect(
      continuous.maxDecodedPixels,
      BaseImageProvider.galleryReaderPixelBudget,
    );
    expect(continuous.key, isNot(tightJpg.key));
    expect(continuous.key, isNot(tightPng.key));
    expect(
      const ReaderImageProvider(
        'https://example.com/page.jpg',
        'source',
        'comic',
        'ep',
        1,
        enableResize: false,
      ).key,
      isNot(continuous.key),
    );
  });

  test('thumbnail disk cache key matches the downloader key', () {
    const provider = CachedImageProvider(
      'https://example.com/cover.jpg',
      sourceKey: 'source',
      cid: 'comic',
    );
    expect(
      provider.diskCacheKey,
      ImageDownloader.thumbnailCacheKey(
        'https://example.com/cover.jpg',
        'source',
        'comic',
      ),
    );
    const withoutCid = CachedImageProvider(
      'https://example.com/avatar.jpg',
      sourceKey: 'source',
    );
    expect(
      withoutCid.diskCacheKey,
      ImageDownloader.thumbnailCacheKey(
        'https://example.com/avatar.jpg',
        'source',
      ),
    );
  });

  test('disk cache hits bypass the download semaphore', () async {
    final root = await Directory.systemTemp.createTemp('venera-thumb-cache-');
    final cache = CacheManager.open(
      directory: '${root.path}/images',
      databasePath: '${root.path}/cache.db',
    );
    CacheManager.instance = cache;
    addTearDown(() async {
      CacheManager.instance = null;
      await cache.close();
      await root.delete(recursive: true);
    });
    await cache.ready;
    final bytes = base64Decode(_png);
    const url = 'https://example.com/cover.png';
    await cache.writeCache(
      ImageDownloader.thumbnailCacheKey(url, 'source', 'comic'),
      bytes,
    );
    final providers = [
      for (var i = 0; i < 20; i++)
        const CachedImageProvider(
          url,
          sourceKey: 'source',
          cid: 'comic',
          decodeBudget: ImageDecodeBudget.tileCover,
        ),
    ];
    final loads = [
      for (final provider in providers)
        provider.load(StreamController<ImageChunkEvent>(), () {}),
    ];
    expect(CachedImageProvider.loadingCount, 0);
    final results = await Future.wait(loads);
    expect(results, everyElement(orderedEquals(bytes)));
    expect(CachedImageProvider.loadingCount, 0);
  });
}
