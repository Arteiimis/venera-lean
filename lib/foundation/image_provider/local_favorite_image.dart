import 'dart:async' show Future;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/io.dart';
import 'base_image_provider.dart';
import 'local_favorite_image.dart' as image_provider;

class LocalFavoriteImageProvider
    extends BaseImageProvider<image_provider.LocalFavoriteImageProvider> {
  const LocalFavoriteImageProvider(this.url, this.id, this.intKey);

  final String url;

  final String id;

  final int intKey;

  static void delete(String id, int intKey) {
    var fileName = (id + intKey.toString()).hashCode.toString();
    var file = File(FilePath.join(App.dataPath, 'favorite_cover', fileName));
    if (file.existsSync()) {
      file.delete();
    }
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    var sourceKey = ComicSource.fromIntKey(intKey)?.key;
    var fileName = key.hashCode.toString();
    var file = File(FilePath.join(App.dataPath, 'favorite_cover', fileName));
    if (await file.exists()) {
      return await file.readAsBytes();
    } else {
      await file.create(recursive: true);
    }
    checkStop();
    final data = await readImageProgress(
      ImageDownloader.loadThumbnail(url, sourceKey),
      chunkEvents,
      checkStop,
    );
    await file.writeAsBytes(data);
    return data;
  }

  @override
  Future<LocalFavoriteImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture(this);
  }

  @override
  String get key => id + intKey.toString();

  @override
  Future<void> clearDiskCache() async {
    final sourceKey = ComicSource.fromIntKey(intKey)?.key;
    await CacheManager().delete(
      ImageDownloader.thumbnailCacheKey(url, sourceKey),
    );
    final file = File(
      FilePath.join(App.dataPath, 'favorite_cover', key.hashCode.toString()),
    );
    if (file.existsSync()) {
      await file.delete();
    }
  }
}
