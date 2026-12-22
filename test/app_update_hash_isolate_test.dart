import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_update.dart';

base class _CountingFileOverrides extends IOOverrides {
  int createFileCalls = 0;

  @override
  File createFile(String path) {
    createFileCalls++;
    return super.createFile(path);
  }
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('app-update-hash-');
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test(
    'file hashing matches crypto and does not create files on UI isolate',
    () async {
      final bytes = Uint8List.fromList(
        List<int>.generate(128 * 1024 + 7, (i) => (i * 31 + 17) & 0xff),
      );
      final file = File('${directory.path}/venera.apk');
      await file.writeAsBytes(bytes);
      final overrides = _CountingFileOverrides();
      final digest = await IOOverrides.runWithIOOverrides<Future<String>>(
        () => computeFileSha256(file),
        overrides,
      );
      expect(digest, sha256.convert(bytes).toString());
      expect(overrides.createFileCalls, 0);
    },
  );
}
