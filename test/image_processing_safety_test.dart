@Tags(['environment'])
library;

import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/image.dart' as pixels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'script reassembly survives repeated native decode, encode and runtime disposal',
    () async {
      final bytes = Uint32List.fromList([
        0xff0000ff,
        0xff00ff00,
        0xffff0000,
        0xffffffff,
      ]);
      final image = pixels.Image(Uint32List.sublistView(bytes, 1, 3), 1, 2);
      var encoded = image.encodePng();
      for (var i = 0; i < 3; i++) {
        encoded = await pixels.modifyImageWithScript(
          encoded,
          'function modifyImage(image) { const output = Image.empty(image.width, image.height); output.fillImageRangeAt(0, 0, image, 0, 1, 1, 1); output.fillImageRangeAt(0, 1, image, 0, 0, 1, 1); return output; }',
        );
      }
      final decoded = await pixels.Image.decodeImage(encoded);
      expect(decoded.getPixel(0, 0).value, 0xffff0000);
      expect(decoded.getPixel(0, 1).value, 0xff00ff00);
    },
  );
}
