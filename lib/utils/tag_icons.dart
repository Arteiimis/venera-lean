import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The icons some translated tag names carry.
///
/// assets/tag_icons.json keeps them out of the tag tables on purpose: the
/// tables stay pure text, so search, suggestions and blocking keep matching on
/// names, while a chip can show the icon that belongs to the name it displays.
/// Every icon is decoded once at startup, so a chip never waits for one or pops
/// it in after the frame.
class TagIcons {
  static const asset = "assets/tag_icons.json";

  static Map<String, Map<String, String>> _files = const {};

  static final Map<String, ui.Image> _images = {};

  static Future<void> readData() async {
    var data = await rootBundle.load(asset);
    var bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    var json =
        const JsonDecoder().convert(const Utf8Decoder().convert(bytes))
            as Map<String, dynamic>;
    _files = {
      for (var entry in (json["tags"] as Map).entries)
        entry.key as String: (entry.value as Map).cast<String, String>(),
    };
    await Future.wait([
      for (var entry in (json["icons"] as Map).entries)
        _decode(entry.key as String, entry.value as String),
    ]);
  }

  static Future<void> _decode(String file, String data) async {
    var codec = await ui.instantiateImageCodec(base64Decode(data));
    var frame = await codec.getNextFrame();
    codec.dispose();
    _images[file] = frame.image;
  }

  /// The icon that goes before a namespaced tag's translated name.
  ///
  /// Returns the decoded [ui.Image] and the width it should take at [height], so
  /// a custom painter can draw the icon without building an image widget.
  static ({ui.Image image, double width})? imageData(
    String namespace,
    String tag, {
    double height = 12,
  }) {
    var file = _files[namespace.toLowerCase()]?[tag.toLowerCase()];
    var image = file == null ? null : _images[file];
    if (image == null) {
      return null;
    }
    return (image: image, width: image.width * height / image.height);
  }

  /// The icon that goes before a tag written as `namespace:tag`, or null.
  static ({ui.Image image, double width})? imageDataOfTag(
    String tag, {
    double height = 12,
  }) {
    var colon = tag.indexOf(':');
    if (colon <= 0 || colon != tag.lastIndexOf(':')) {
      return null;
    }
    return imageData(
      tag.substring(0, colon),
      tag.substring(colon + 1),
      height: height,
    );
  }

  /// The icon that goes before a namespaced tag's translated name, drawn
  /// [height] logical pixels tall, or null when the tag has none.
  static Widget? image(String namespace, String tag, {double height = 12}) {
    var data = imageData(namespace, tag, height: height);
    if (data == null) {
      return null;
    }
    return RawImage(
      image: data.image,
      width: data.width,
      height: height,
      filterQuality: FilterQuality.medium,
    );
  }

  /// The icon for a tag written as `namespace:tag`, or null.
  static Widget? imageOfTag(String tag, {double height = 12}) {
    var data = imageDataOfTag(tag, height: height);
    if (data == null) {
      return null;
    }
    return RawImage(
      image: data.image,
      width: data.width,
      height: height,
      filterQuality: FilterQuality.medium,
    );
  }
}
