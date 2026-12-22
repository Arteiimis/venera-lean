import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:jxl_native/jxl_native.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/image_codec.dart';
import 'package:venera/utils/image_extensions.dart';

void main() {
  final fixture = File('test/fixtures/tiny.jxl').readAsBytesSync();
  tearDownAll(shutdownImageCodecWorkers);

  test('recognises the JXL signatures', () {
    expect(detectFileType(fixture).mime, 'image/jxl');
    final container = Uint8List.fromList([
      0x00, 0x00, 0x00, 0x0C, //
      0x4A, 0x58, 0x4C, 0x20,
      0x0D, 0x0A, 0x87, 0x0A,
      0x00, 0x00, 0x00, 0x00,
    ]);
    expect(detectFileType(container).mime, 'image/jxl');
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ]);
    expect(detectFileType(png).mime, 'image/png');
  }, skip: !jxlSupported);

  test('lists every format the codec path can decode', () {
    // The reader drops pages whose extension is not listed, so a format the
    // decoder understands but the list misses leaves the reader empty.
    final type = detectFileType(fixture);
    expect(type.ext, '.jxl');
    expect(imageExtensions, contains(type.ext.substring(1)));
  });

  test('decodes the fixture to exact pixels', () {
    final image = decodeJxl(fixture);
    expect(image.width, 8);
    expect(image.height, 8);
    expect(image.rgba.length, 8 * 8 * 4);
    // The fixture is a known gradient; it is lossless, so the first row is
    // reproducible byte for byte.
    expect(image.rgba.sublist(0, 8), [0, 0, 0, 255, 32, 0, 16, 255]);
    expect(image.rgba.sublist(8, 16), [64, 0, 32, 255, 96, 0, 48, 255]);
  }, skip: !jxlSupported);

  testWidgets('decodes through the shared codec entry point', (tester) async {
    // `decodeImageBytes` awaits a real isolate, which the fake async zone of a
    // widget test never pumps.
    final codec = await tester.runAsync(() => decodeImageBytes(fixture));
    final frame = await tester.runAsync(() => codec!.getNextFrame());
    expect(frame!.image.width, 8);
    expect(frame.image.height, 8);
    final pixels = await tester.runAsync(() => frame.image.toByteData());
    expect(pixels, isNotNull);
    codec!.dispose();
    frame.image.dispose();
  }, skip: !jxlSupported);

  testWidgets('decodes through a replaced decoder callback', (tester) async {
    // `ResizeImage` swaps the callback for a closure, which takes the PNG path.
    final codec = await tester.runAsync(
      () => decodeImageBytes(
        fixture,
        decode: (buffer, {getTargetSize}) => ui.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: getTargetSize,
        ),
      ),
    );
    final frame = await tester.runAsync(() => codec!.getNextFrame());
    expect(frame!.image.width, 8);
    expect(frame.image.height, 8);
    final pixels = await tester.runAsync(() => frame.image.toByteData());
    expect(pixels!.getUint8(3), 255);
    codec!.dispose();
    frame.image.dispose();
  }, skip: !jxlSupported);

  testWidgets('honours the target size used by cover tiles', (tester) async {
    final codec = await tester.runAsync(
      () => decodeImageBytes(
        fixture,
        getTargetSize: (width, height) =>
            const ui.TargetImageSize(width: 4, height: 4),
      ),
    );
    final frame = await tester.runAsync(() => codec!.getNextFrame());
    expect(frame!.image.width, 4);
    expect(frame.image.height, 4);
    codec!.dispose();
    frame.image.dispose();
  }, skip: !jxlSupported);

  test('encodes pixels that decode back exactly at distance 0', () {
    final source = decodeJxl(fixture);
    final encoded = encodeJxl(
      source.rgba,
      source.width,
      source.height,
      distance: 0,
    );
    expect(encoded.length, greaterThan(0));
    final round = decodeJxl(encoded);
    expect(round.width, source.width);
    expect(round.height, source.height);
    expect(round.rgba, source.rgba);
  }, skip: !jxlSupported);

  test('encodes a programmatic gradient at distance 1', () {
    const width = 96;
    const height = 64;
    final pixels = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        pixels[i] = (x * 255 ~/ width);
        pixels[i + 1] = (y * 255 ~/ height);
        pixels[i + 2] = 128;
        pixels[i + 3] = 255;
      }
    }
    final encoded = encodeJxl(
      pixels,
      width,
      height,
      distance: 1.0,
      decodingSpeed: 1,
    );
    expect(encoded.length, greaterThan(0));
    final round = decodeJxl(encoded);
    expect(round.width, width);
    expect(round.height, height);
    expect(round.rgba.length, pixels.length);
  }, skip: !jxlSupported);

  test('rejects mismatched pixel buffers', () {
    expect(
      () => encodeJxl(Uint8List(4), 4, 4),
      throwsA(isA<JxlEncodeException>()),
    );
  });

  final sampleDirectory = Platform.environment['JXL_SAMPLE_DIR'];
  test(
    'decodes every file in JXL_SAMPLE_DIR',
    () async {
      final files = Directory(sampleDirectory!)
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.jxl'))
          .toList();
      expect(files, isNotEmpty);
      for (final file in files) {
        final image = decodeJxl(await file.readAsBytes());
        expect(image.width, greaterThan(0), reason: file.path);
        expect(image.height, greaterThan(0), reason: file.path);
        expect(image.rgba.length, image.width * image.height * 4);
      }
    },
    skip:
        sampleDirectory == null ||
        !Directory(sampleDirectory).existsSync() ||
        !jxlSupported,
  );
}
