import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

Future<List<ui.Image>> buildLargeImages({
  required int count,
  required int width,
  required int height,
}) async {
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final row = y * width * 4;
    for (var x = 0; x < width; x++) {
      final index = row + x * 4;
      final value = (x * 7 + y * 13) & 0xff;
      pixels[index] = value;
      pixels[index + 1] = 0xff - value;
      pixels[index + 2] = (value * 3) & 0xff;
      pixels[index + 3] = 0xff;
    }
  }
  final images = <ui.Image>[];
  for (var i = 0; i < count; i++) {
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    images.add(frame.image);
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
  }
  return images;
}

class PerfListCase extends StatelessWidget {
  const PerfListCase({required this.count, this.controller, super.key});

  final int count;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      itemCount: count,
      itemBuilder: (context, index) {
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: SizedBox(
            height: 96 + (index % 4) * 18,
            child: Row(
              children: [
                const SizedBox(width: 12),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: Colors.primaries[index % Colors.primaries.length],
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Row $index', style: const TextStyle(fontSize: 16)),
                      const SizedBox(height: 6),
                      const Text('Subtitle text for row'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PerfImageCase extends StatelessWidget {
  const PerfImageCase({required this.images, this.controller, super.key});

  final List<ui.Image> images;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      itemCount: images.length * 2,
      itemBuilder: (context, index) {
        final image = images[index % images.length];
        return AspectRatio(
          aspectRatio: image.width / image.height,
          child: RawImage(image: image, fit: BoxFit.cover),
        );
      },
    );
  }
}
