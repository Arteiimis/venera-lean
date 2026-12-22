import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/image_cache_policy.dart';

void main() {
  test('reader cache budget follows free physical memory thresholds', () {
    expect(readerImageCacheLimit(512 << 20), 100 << 20);
    expect(readerImageCacheLimit((1 << 30) - 1), 100 << 20);
    expect(readerImageCacheLimit(1 << 30), 200 << 20);
    expect(readerImageCacheLimit((2 << 30) - 1), 200 << 20);
    expect(readerImageCacheLimit(2 << 30), 300 << 20);
    expect(readerImageCacheLimit((4 << 30) - 1), 300 << 20);
    expect(readerImageCacheLimit(4 << 30), 500 << 20);
  });

  test('session cache limit only raises and never evicts on exit', () {
    expect(
      readerImageCacheSessionLimit(defaultImageCacheLimit, 5 << 30),
      500 << 20,
    );
    expect(readerImageCacheSessionLimit(500 << 20, 512 << 20), 500 << 20);
    expect(readerImageCacheSessionLimit(200 << 20, 3 << 30), 300 << 20);
    expect(readerImageCacheSessionLimit(300 << 20, 2 << 29), 300 << 20);
  });
}
