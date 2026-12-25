import 'dart:io' show Directory, File, ZLibEncoder;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter_test/flutter_test.dart';
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/utils/image_codec.dart';

import 'support/avif_fixtures.dart';
import 'support/jxl_cases.dart' show createJxlWorkspace, disposeJxlWorkspace;

Future<({int width, int height, Uint8List rgba})> _decode(
  Uint8List bytes, {
  ui.TargetImageSizeCallback? getTargetSize,
}) async {
  final codec = await decodeImageBytes(bytes, getTargetSize: getTargetSize);
  return _readCodec(codec);
}

Future<({int width, int height, Uint8List rgba})> _decodeFile(
  String path, {
  ui.TargetImageSizeCallback? getTargetSize,
}) async {
  final codec = await decodeImageFile(path, getTargetSize: getTargetSize);
  return _readCodec(codec);
}

Future<({int width, int height, Uint8List rgba})> _readCodec(
  ui.Codec codec,
) async {
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData();
      return (
        width: frame.image.width,
        height: frame.image.height,
        rgba: data!.buffer.asUint8List(),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void _writeChunk(BytesBuilder out, String type, List<int> data) {
  final typeBytes = type.codeUnits;
  final length = ByteData(4)..setUint32(0, data.length);
  final crc = ByteData(4)..setUint32(0, getCrc32(data, getCrc32(typeBytes)));
  out
    ..add(length.buffer.asUint8List())
    ..add(typeBytes)
    ..add(data)
    ..add(crc.buffer.asUint8List());
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Uint8List _buildPng({
  required int width,
  required int height,
  required int colorType,
  required Uint8List pixels,
  int filter = -1,
  int bitDepth = 8,
  int interlace = 0,
  List<int>? palette,
  List<int>? transparency,
  bool animationControl = false,
}) {
  final channels = switch (colorType) {
    0 => 1,
    2 => 3,
    3 => 1,
    4 => 2,
    6 => 4,
    _ => throw ArgumentError.value(colorType),
  };
  final stride = width * channels;
  final filtered = Uint8List(height * (stride + 1));
  for (var y = 0; y < height; y++) {
    final rowFilter = filter < 0 ? y % 5 : filter;
    final row = y * (stride + 1);
    filtered[row] = rowFilter;
    for (var x = 0; x < stride; x++) {
      final value = pixels[y * stride + x];
      final left = x >= channels ? pixels[y * stride + x - channels] : 0;
      final up = y > 0 ? pixels[(y - 1) * stride + x] : 0;
      final upLeft = y > 0 && x >= channels
          ? pixels[(y - 1) * stride + x - channels]
          : 0;
      filtered[row + 1 + x] = switch (rowFilter) {
        0 => value,
        1 => (value - left) & 0xff,
        2 => (value - up) & 0xff,
        3 => (value - ((left + up) >> 1)) & 0xff,
        4 => (value - _paeth(left, up, upLeft)) & 0xff,
        _ => throw ArgumentError.value(rowFilter),
      };
    }
  }
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, bitDepth)
    ..setUint8(9, colorType)
    ..setUint8(12, interlace);
  _writeChunk(out, 'IHDR', header.buffer.asUint8List());
  if (animationControl) {
    final actl = ByteData(8)
      ..setUint32(0, 2)
      ..setUint32(4, 0);
    _writeChunk(out, 'acTL', actl.buffer.asUint8List());
  }
  if (palette != null) _writeChunk(out, 'PLTE', palette);
  if (transparency != null) _writeChunk(out, 'tRNS', transparency);
  _writeChunk(out, 'IDAT', ZLibEncoder().convert(filtered));
  _writeChunk(out, 'IEND', const []);
  return out.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(() async {
    await shutdownImageCodecWorkers();
    await JxlTranscodeService.shutdownWorker();
  });

  test('decodes PNG color types and every scanline filter', () {
    final rgba = Uint8List(5 * 5 * 4);
    for (var i = 0; i < rgba.length; i++) {
      rgba[i] = (i * 17 + 3) & 0xff;
    }
    final decoded = decodePngPixels(
      _buildPng(width: 5, height: 5, colorType: 6, pixels: rgba),
    );
    expect(decoded, isNotNull);
    expect((decoded!.width, decoded.height), (5, 5));
    expect(decoded.rgba, rgba);

    const rgb = [10, 20, 30, 40, 50, 60, 10, 20, 30, 70, 80, 90];
    final rgbDecoded = decodePngPixels(
      _buildPng(
        width: 2,
        height: 2,
        colorType: 2,
        pixels: Uint8List.fromList(rgb),
        filter: 2,
        transparency: const [0, 10, 0, 20, 0, 30],
      ),
    );
    expect(rgbDecoded, isNotNull);
    expect(rgbDecoded!.rgba, [
      10,
      20,
      30,
      0,
      40,
      50,
      60,
      255,
      10,
      20,
      30,
      0,
      70,
      80,
      90,
      255,
    ]);

    final paletteDecoded = decodePngPixels(
      _buildPng(
        width: 3,
        height: 1,
        colorType: 3,
        pixels: Uint8List.fromList([0, 1, 2]),
        palette: [255, 0, 0, 0, 255, 0, 0, 0, 255],
        transparency: [128, 0],
        filter: 4,
      ),
    );
    expect(paletteDecoded, isNotNull);
    expect(paletteDecoded!.rgba, [
      255,
      0,
      0,
      128,
      0,
      255,
      0,
      0,
      0,
      0,
      255,
      255,
    ]);

    final grayDecoded = decodePngPixels(
      _buildPng(
        width: 2,
        height: 1,
        colorType: 0,
        pixels: Uint8List.fromList([9, 10]),
        transparency: const [0, 9],
        filter: 3,
      ),
    );
    expect(grayDecoded, isNotNull);
    expect(grayDecoded!.rgba, [9, 9, 9, 0, 10, 10, 10, 255]);

    final grayAlpha = decodePngPixels(
      _buildPng(
        width: 2,
        height: 1,
        colorType: 4,
        pixels: Uint8List.fromList([7, 40, 8, 255]),
        filter: 1,
      ),
    );
    expect(grayAlpha, isNotNull);
    expect(grayAlpha!.rgba, [7, 7, 7, 40, 8, 8, 8, 255]);
  });

  test('leaves interlaced, non-8-bit and animated PNGs to the engine', () {
    final rgba = Uint8List.fromList([1, 2, 3, 255]);
    expect(
      decodePngPixels(
        _buildPng(
          width: 1,
          height: 1,
          colorType: 6,
          pixels: rgba,
          interlace: 1,
        ),
      ),
      isNull,
    );
    expect(
      decodePngPixels(
        _buildPng(
          width: 1,
          height: 1,
          colorType: 6,
          pixels: rgba,
          bitDepth: 16,
        ),
      ),
      isNull,
    );
    expect(
      decodePngPixels(
        _buildPng(
          width: 1,
          height: 1,
          colorType: 6,
          pixels: rgba,
          animationControl: true,
        ),
      ),
      isNull,
    );
    final valid = _buildPng(width: 1, height: 1, colorType: 6, pixels: rgba);
    expect(decodePngPixels(valid.sublist(0, valid.length - 8)), isNull);
  });

  test('decodes engine formats from a local file path', () async {
    final dir = await Directory.systemTemp.createTemp('image-codec-file-');
    addTearDown(() => dir.delete(recursive: true));
    final rgba = Uint8List.fromList([
      10, 20, 30, 255, 40, 50, 60, 255, //
      70, 80, 90, 255, 100, 110, 120, 255,
    ]);
    final path = '${dir.path}/page.png';
    File(path).writeAsBytesSync(
      _buildPng(width: 2, height: 2, colorType: 6, pixels: rgba),
    );
    final full = await _decodeFile(path);
    expect((full.width, full.height), (2, 2));
    expect(full.rgba, rgba);

    final scaled = await _decodeFile(
      path,
      getTargetSize: (_, _) => const ui.TargetImageSize(width: 1, height: 1),
    );
    expect((scaled.width, scaled.height), (1, 1));

    final png = File(path).readAsBytesSync();
    for (final name in ['page.jxl', 'page.avif']) {
      final disguised = '${dir.path}/$name';
      File(disguised).writeAsBytesSync(png);
      final decoded = await _decodeFile(disguised);
      expect((decoded.width, decoded.height), (2, 2));
      expect(decoded.rgba, rgba);
    }
  });

  test('JXL worker decodes a local file path', () async {
    final dir = await Directory.systemTemp.createTemp('image-codec-jxl-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/page.jxl';
    File(
      path,
    ).writeAsBytesSync(File('test/fixtures/tiny.jxl').readAsBytesSync());
    final decoded = await _decodeFile(
      path,
      getTargetSize: (_, _) => const ui.TargetImageSize(width: 4, height: 4),
    );
    expect((decoded.width, decoded.height), (4, 4));
    expect(decoded.rgba.length, 4 * 4 * 4);

    final disguised = '${dir.path}/page.png';
    File(
      disguised,
    ).writeAsBytesSync(File('test/fixtures/tiny.jxl').readAsBytesSync());
    final sniffed = await _decodeFile(disguised);
    expect((sniffed.width, sniffed.height), (8, 8));
  }, skip: !jxlSupported);

  test('AVIF worker decodes a local file path', () async {
    final dir = await Directory.systemTemp.createTemp('image-codec-avif-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/page.avif';
    File(path).writeAsBytesSync(opaqueAvif());
    final decoded = await _decodeFile(
      path,
      getTargetSize: (_, _) => const ui.TargetImageSize(width: 24, height: 16),
    );
    expect((decoded.width, decoded.height), (24, 16));
    expect(decoded.rgba.sublist(0, 4), [220, 40, 20, 255]);

    final disguised = '${dir.path}/page.jpg';
    File(disguised).writeAsBytesSync(opaqueAvif());
    final sniffed = await _decodeFile(disguised);
    expect((sniffed.width, sniffed.height), (48, 32));
    expect(sniffed.rgba.sublist(0, 4), [220, 40, 20, 255]);
  });

  test('downscales JXL to the target size and premultiplies alpha', () async {
    const width = 4;
    const height = 4;
    final pixels = Uint8List(width * height * 4);
    for (var i = 0; i < width * height; i++) {
      pixels
        ..[i * 4] = 200
        ..[i * 4 + 1] = 100
        ..[i * 4 + 2] = 40
        ..[i * 4 + 3] = 128;
    }
    final encoded = encodeJxl(pixels, width, height, distance: 0);
    var callbackSize = (0, 0);
    final decoded = await _decode(
      encoded,
      getTargetSize: (intrinsicWidth, intrinsicHeight) {
        callbackSize = (intrinsicWidth, intrinsicHeight);
        return const ui.TargetImageSize(width: 2, height: 2);
      },
    );
    expect(callbackSize, (width, height));
    expect((decoded.width, decoded.height), (2, 2));
    for (var i = 0; i < 4; i++) {
      expect(decoded.rgba.sublist(i * 4, i * 4 + 4), [100, 50, 20, 128]);
    }
  }, skip: !jxlSupported);

  test(
    'concurrent JXL target and full-size decodes share one worker',
    () async {
      final fixture = Uint8List.fromList(
        await File('test/fixtures/tiny.jxl').readAsBytes(),
      );
      final results = await Future.wait([
        _decode(
          fixture,
          getTargetSize: (_, _) =>
              const ui.TargetImageSize(width: 4, height: 4),
        ),
        _decode(fixture),
      ]);
      expect((results[0].width, results[0].height), (4, 4));
      expect((results[1].width, results[1].height), (8, 8));
      expect(results[1].rgba.sublist(0, 8), [0, 0, 0, 255, 32, 0, 16, 255]);
    },
    skip: !jxlSupported,
  );

  test('downscales opaque AVIF in the decoder worker', () async {
    var callbackSize = (0, 0);
    final decoded = await _decode(
      opaqueAvif(),
      getTargetSize: (intrinsicWidth, intrinsicHeight) {
        callbackSize = (intrinsicWidth, intrinsicHeight);
        return const ui.TargetImageSize(width: 24, height: 16);
      },
    );
    expect(callbackSize, (48, 32));
    expect((decoded.width, decoded.height), (24, 16));
    expect(decoded.rgba.sublist(0, 4), [220, 40, 20, 255]);
  });

  test('downscales premultiplied AVIF alpha without changing color', () async {
    final full = await _decode(alphaAvif());
    expect((full.width, full.height), (8, 4));
    final scaled = await _decode(
      alphaAvif(),
      getTargetSize: (_, _) => const ui.TargetImageSize(width: 4, height: 2),
    );
    expect((scaled.width, scaled.height), (4, 2));
    for (var y = 0; y < 2; y++) {
      for (var x = 0; x < 4; x++) {
        final out = (y * 4 + x) * 4;
        for (var channel = 0; channel < 4; channel++) {
          var sum = 0;
          for (var dy = 0; dy < 2; dy++) {
            for (var dx = 0; dx < 2; dx++) {
              final source = ((y * 2 + dy) * full.width + x * 2 + dx) * 4;
              sum += full.rgba[source + channel];
            }
          }
          expect(
            scaled.rgba[out + channel],
            (sum + 2) ~/ 4,
            reason: 'pixel $x,$y channel $channel',
          );
        }
      }
    }
  });

  test('animated AVIF scales every frame to the target size', () async {
    final codec = await decodeImageBytes(
      animatedAvif(),
      getTargetSize: (_, _) => const ui.TargetImageSize(width: 24, height: 16),
    );
    try {
      expect(codec.frameCount, 2);
      for (var i = 0; i < 2; i++) {
        final frame = await codec.getNextFrame();
        expect((frame.image.width, frame.image.height), (24, 16));
        expect(frame.duration, const Duration(milliseconds: 100));
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  });

  test('codec workers restart after shutdown', () async {
    await shutdownImageCodecWorkers();
    final decoded = await _decode(opaqueAvif());
    expect((decoded.width, decoded.height), (48, 32));
    expect(decoded.rgba.sublist(0, 4), [220, 40, 20, 255]);
  });

  test('transcodes an AVIF page inside the transcode worker', () async {
    final root = await createJxlWorkspace();
    try {
      final dir = Directory('${root.path}/local/avif-page')..createSync();
      File('${dir.path}/001.avif').writeAsBytesSync(opaqueAvif());
      await LocalManager().refresh();
      final comic = LocalManager().findByName('avif-page')!;
      final result = await JxlTranscodeService.transcodeComic(comic);
      expect(result.converted, 1);
      expect(result.failed, 0);
      expect(File('${dir.path}/001.avif').existsSync(), isFalse);
      final decoded = decodeJxl(File('${dir.path}/001.jxl').readAsBytesSync());
      expect((decoded.width, decoded.height), (48, 32));
      await JxlTranscodeService.shutdownWorker();
      final restarted = await JxlTranscodeService.transcodeComic(comic);
      expect(restarted.skipped, 1);
    } finally {
      await disposeJxlWorkspace(root);
    }
  }, skip: !JxlTranscodeService.supported);
}
