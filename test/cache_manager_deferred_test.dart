import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/cache_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deferred reconciliation starts only when ready is requested', () async {
    final root = await Directory.systemTemp.createTemp(
      'venera-cache-deferred-',
    );
    final cache = CacheManager.open(
      directory: '${root.path}/cache',
      databasePath: '${root.path}/cache.db',
      deferReconcile: true,
    );
    addTearDown(() async {
      await cache.close();
      await root.delete(recursive: true);
    });
    File('${root.path}/cache/1/orphan')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3, 4]);

    expect(cache.currentSize, 0);

    await cache.ready;
    expect(cache.currentSize, 4);

    File('${root.path}/cache/1/later').writeAsBytesSync([1, 2]);
    await cache.ready;
    expect(cache.currentSize, 4);
  });

  test('closing a deferred cache without reconciliation completes', () async {
    final root = await Directory.systemTemp.createTemp('venera-cache-close-');
    final cache = CacheManager.open(
      directory: '${root.path}/cache',
      databasePath: '${root.path}/cache.db',
      deferReconcile: true,
    );
    expect(cache.currentSize, 0);
    await cache.close();
    await root.delete(recursive: true);
  });
}
