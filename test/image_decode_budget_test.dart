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

  test('reader resize caps extreme ratios while preserving strip width', () {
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

    final normal = continuous.getTargetSize(3000, 4000);
    expect(normal.width! / normal.height!, closeTo(0.75, 0.01));
    expect(
      normal.width! * normal.height!,
      lessThanOrEqualTo(BaseImageProvider.maxImagePixel * 1.01),
    );

    final strip = continuous.getTargetSize(1080, 20000);
    expect(strip.width! / strip.height!, closeTo(1080 / 20000, 0.01));
    expect(
      strip.width! * strip.height!,
      lessThanOrEqualTo(BaseImageProvider.maxExtremeRatioDecodedPixels * 1.01),
    );
    expect(strip.width!, greaterThan(600));
    expect(strip.height!, lessThanOrEqualTo(BaseImageProvider.maxDecodedEdge));

    final wide = continuous.getTargetSize(12000, 2000);
    expect(wide.width! / wide.height!, closeTo(6, 0.01));
    expect(
      wide.width! * wide.height!,
      lessThanOrEqualTo(BaseImageProvider.maxExtremeRatioDecodedPixels * 1.01),
    );
    expect(wide.width!, lessThanOrEqualTo(BaseImageProvider.maxDecodedEdge));

    final moderateStrip = continuous.getTargetSize(1800, 3000);
    expect(moderateStrip.width, greaterThan(0));
    expect(
      moderateStrip.width! * moderateStrip.height!,
      lessThanOrEqualTo(BaseImageProvider.maxImagePixel * 1.01),
    );

    const gallery = ReaderImageProvider(
      'https://example.com/page.jpg',
      'source',
      'comic',
      'ep',
      1,
      enableResize: true,
      maxDecodedPixels: BaseImageProvider.galleryReaderPixelBudget,
    );
    final galleryNormal = gallery.getTargetSize(3000, 4000);
    expect((galleryNormal.width, galleryNormal.height), (3000, 4000));
    final galleryStrip = gallery.getTargetSize(1080, 20000);
    expect(galleryStrip.width!, greaterThan(strip.width!));
    expect(
      galleryStrip.width! * galleryStrip.height!,
      lessThanOrEqualTo(BaseImageProvider.galleryReaderPixelBudget * 1.01),
    );
    expect(gallery.key, isNot(continuous.key));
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
