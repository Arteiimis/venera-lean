import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Future<void> deleteTempDirectory(WidgetTester tester, Directory root) async {
  for (var attempt = 1; ; attempt++) {
    // runAsync reports a callback's exception on the test instead of
    // rethrowing it, so the outcome has to travel out of the callback.
    FileSystemException? failure;
    await tester.runAsync(() async {
      try {
        await root.delete(recursive: true);
      } on FileSystemException catch (e) {
        failure = e;
      }
    });
    final error = failure;
    if (error == null) return;
    if (attempt >= 10) {
      throw StateError('Temporary directory stays locked: ${error.message}');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> deleteEventually(Directory directory) async {
  for (var attempt = 1; ; attempt++) {
    try {
      await directory.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt >= 10) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
