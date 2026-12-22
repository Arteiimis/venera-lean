import 'dart:async' show Future, StreamController;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/io.dart';
import '../history.dart';
import 'base_image_provider.dart';
import 'image_favorites_provider.dart' as image_provider;

export 'base_image_provider.dart' show ImageDecodeBudget;

class ImageFavoritesProvider
    extends BaseImageProvider<image_provider.ImageFavoritesProvider> {
  const ImageFavoritesProvider(
    this.imageFavorite, {
    this.decodeBudget = ImageDecodeBudget.original,
  });

  final ImageFavorite imageFavorite;

  @override
  final ImageDecodeBudget decodeBudget;

  int get page => imageFavorite.page;

  String get sourceKey => imageFavorite.sourceKey;

  String get cid => imageFavorite.id;

  String get eid => imageFavorite.eid;

  @override
  Future<Uint8List> load(
    StreamController<ImageChunkEvent>? chunkEvents,
    void Function()? checkStop,
  ) async {
    var imageKey = imageFavorite.imageKey;
    var localImage = await getImageFromLocal();
    checkStop?.call();
    if (localImage != null) {
      return localImage;
    }
    var cacheImage = await readFromCache();
    checkStop?.call();
    if (cacheImage != null) {
      return cacheImage;
    }
    var gotImageKey = false;
    if (imageKey == "") {
      imageKey = await getImageKey();
      checkStop?.call();
      gotImageKey = true;
    }
    Uint8List image;
    try {
      image = await getImageFromNetwork(imageKey, chunkEvents, checkStop);
    } catch (e) {
      if (gotImageKey) {
        rethrow;
      } else {
        imageKey = await getImageKey();
        image = await getImageFromNetwork(imageKey, chunkEvents, checkStop);
      }
    }
    await writeToCache(image);
    return image;
  }

  @visibleForTesting
  static File Function(String path) fileFactory = File.new;

  static File _file(String path) => fileFactory(path);

  static File _cacheFile(String cacheKey) => _file(
    FilePath.join(
      App.cachePath,
      'image_favorites',
      md5.convert(cacheKey.codeUnits).toString(),
    ),
  );

  String get _diskCacheKey =>
      "ImageFavorites ${imageFavorite.imageKey}@${imageFavorite.sourceKey}@${imageFavorite.id}@${imageFavorite.eid}@$page";

  Future<void> writeToCache(Uint8List image) async {
    var file = _cacheFile(_diskCacheKey);
    if (!await file.exists()) {
      await file.create(recursive: true);
    }
    await file.writeAsBytes(image);
  }

  Future<Uint8List?> readFromCache() async {
    var file = _cacheFile(_diskCacheKey);
    if (!await file.exists()) {
      return null;
    }
    return await file.readAsBytes();
  }

  @override
  Future<void> clearDiskCache() async {
    var file = _cacheFile(_diskCacheKey);
    if (await file.exists()) {
      await file.delete();
    }
  }

  static Future<void> deleteFromCache(ImageFavorite imageFavorite) async {
    final chapterKey =
        "ImageFavorites ${imageFavorite.imageKey}@${imageFavorite.sourceKey}@${imageFavorite.id}@${imageFavorite.eid}";
    // The page-scoped key, the chapter key written before pages were part of
    // the key, and the legacy image-only key from older versions.
    final keys = <String>{
      "$chapterKey@${imageFavorite.page}",
      chapterKey,
      imageFavorite.imageKey,
    };
    for (final key in keys) {
      final file = _cacheFile(key);
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  Future<Uint8List?> getImageFromLocal() async {
    var localComic = LocalManager().find(cid, ComicType.fromKey(sourceKey));
    if (localComic == null) {
      return null;
    }
    if (localComic.hasChapters &&
        (!localComic.chapters!.ids.contains(eid) ||
            !localComic.downloadedChapters.contains(eid))) {
      return null;
    }
    try {
      var images = await LocalManager().getImages(
        cid,
        ComicType.fromKey(sourceKey),
        eid,
      );
      if (page < 1 || page > images.length) {
        return null;
      }
      return await _file(
        images[page - 1].replaceFirst('file://', ''),
      ).readAsBytes();
    } on FileSystemException {
      // Downloads can be moved or removed outside the app. Keep the usual
      // cache/network fallback available when the recorded file is missing.
      return null;
    }
  }

  Future<Uint8List> getImageFromNetwork(
    String imageKey,
    StreamController<ImageChunkEvent>? chunkEvents,
    void Function()? checkStop,
  ) async {
    return readImageProgress(
      ImageDownloader.loadComicImage(imageKey, sourceKey, cid, eid),
      chunkEvents,
      checkStop,
    );
  }

  Future<String> getImageKey() async {
    String sourceKey = imageFavorite.sourceKey;
    String cid = imageFavorite.id;
    String eid = imageFavorite.eid;
    var page = imageFavorite.page;
    var comicSource = ComicSource.find(sourceKey);
    if (comicSource == null) {
      throw "Error: Comic source not found.";
    }
    var res = await comicSource.loadComicPages!(cid, eid);
    return res.data[page - 1];
  }

  @override
  Future<ImageFavoritesProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key =>
      "ImageFavorites ${imageFavorite.imageKey}@${imageFavorite.sourceKey}@${imageFavorite.id}@${imageFavorite.eid}@$page@${decodeBudget.name}";
}
