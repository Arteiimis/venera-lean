part of 'reader.dart';

/// A persisted ratio could be wrong and shift layout until a chapter reopens,
/// so this cache stays memory-only.
abstract final class ReaderImageDimensions {
  static const int maxEntries = 512;

  static final LinkedHashMap<String, Size> _entries = LinkedHashMap();

  static String key({
    required String imageKey,
    String? sourceKey,
    required String cid,
    required String eid,
    int? page,
  }) => "$imageKey@${sourceKey ?? ''}@$cid@$eid@${page ?? ''}";

  static String keyFor(ReaderImageProvider provider) => key(
    imageKey: provider.imageKey,
    sourceKey: provider.sourceKey,
    cid: provider.cid,
    eid: provider.eid,
    page: provider.page,
  );

  static Size? get(String key) {
    final size = _entries.remove(key);
    if (size == null) return null;
    _entries[key] = size;
    return size;
  }

  static void put(String key, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    _entries.remove(key);
    _entries[key] = size;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Header-only so prefetch does not decode a frame. Formats the platform
  /// descriptor cannot open (for example JXL on some builds) return null and
  /// are measured when actually decoded.
  static Future<Size?> readSizeFromBytes(Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    } catch (_) {
      return null;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  static Size? getForImage(ImageProvider image) {
    var provider = image;
    while (provider is ResizeImage) {
      provider = provider.imageProvider;
    }
    if (provider is ReaderImageProvider) return get(keyFor(provider));
    return null;
  }

  @visibleForTesting
  static int get length => _entries.length;

  @visibleForTesting
  static void clear() => _entries.clear();
}
