import 'dart:async' show Future;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/image_extensions.dart';
import 'package:venera/utils/io.dart';
import 'base_image_provider.dart';
import 'local_comic_image.dart' as image_provider;

class LocalComicImageProvider
    extends BaseImageProvider<image_provider.LocalComicImageProvider> {
  const LocalComicImageProvider(
    this.comic, {
    this.decodeBudget = ImageDecodeBudget.tileCover,
  });

  final LocalComic comic;

  @override
  final ImageDecodeBudget decodeBudget;

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    File? file = comic.coverFile;
    if (!await file.exists()) {
      file = null;
      var dir = Directory(comic.baseDir);
      if (!await dir.exists()) {
        throw "Error: Comic not found.";
      }
      Directory? firstDir;
      await for (var entity in dir.list()) {
        if (entity is File) {
          if (imageExtensions.contains(entity.extension.toLowerCase())) {
            file = entity;
            break;
          }
        } else if (entity is Directory) {
          firstDir ??= entity;
        }
      }
      if (file == null && firstDir != null) {
        await for (var entity in firstDir.list()) {
          if (entity is File) {
            if (imageExtensions.contains(entity.extension.toLowerCase())) {
              file = entity;
              break;
            }
          }
        }
      }
    }
    if (file == null) {
      throw "Error: Cover not found.";
    }
    checkStop();
    var data = await file.readAsBytes();
    if (data.isEmpty) {
      throw "Exception: Empty file(${file.path}).";
    }
    return data;
  }

  @override
  Future<LocalComicImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key =>
      "local${comic.id}${comic.comicType.value}@${decodeBudget.name}";
}
