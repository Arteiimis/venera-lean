import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/future_semaphore.dart';

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('limits concurrency and wakes waiters in FIFO order', () async {
    final semaphore = FutureSemaphore(2);
    final order = <int>[];
    final futures = <Future<void>>[
      for (var i = 0; i < 5; i++) semaphore.acquire().then((_) => order.add(i)),
    ];
    await _flush();
    expect(order, [0, 1]);
    expect(semaphore.active, 2);
    expect(semaphore.waiting, 3);

    semaphore.release();
    await _flush();
    expect(order, [0, 1, 2]);
    expect(semaphore.active, 2);
    expect(semaphore.waiting, 2);

    semaphore.release();
    semaphore.release();
    semaphore.release();
    semaphore.release();
    await Future.wait(futures);
    expect(order, [0, 1, 2, 3, 4]);
    expect(semaphore.active, 0);
    expect(semaphore.waiting, 0);
  });

  test('withPermit releases on success and on failure', () async {
    final semaphore = FutureSemaphore(1);
    final value = await semaphore.withPermit(() async => 7);
    expect(value, 7);
    expect(semaphore.active, 0);

    await expectLater(
      semaphore.withPermit(() async => throw StateError('stop')),
      throwsStateError,
    );
    expect(semaphore.active, 0);
    expect(semaphore.waiting, 0);

    final afterFailure = await semaphore.withPermit(() async => 9);
    expect(afterFailure, 9);
    expect(semaphore.active, 0);
  });

  test('a canceled waiter released through withPermit does not leak', () async {
    final semaphore = FutureSemaphore(1);
    var canceled = false;
    final blocking = Completer<void>();
    final first = semaphore.withPermit(() => blocking.future);
    final second = semaphore.withPermit(() async {
      if (canceled) {
        throw const FormatException('canceled');
      }
      return 1;
    });
    canceled = true;
    expect(semaphore.active, 1);
    expect(semaphore.waiting, 1);
    blocking.complete();
    await first;
    await expectLater(second, throwsFormatException);
    expect(semaphore.active, 0);
    expect(semaphore.waiting, 0);
  });

  test('releasing without an active permit is rejected', () {
    final semaphore = FutureSemaphore(1);
    expect(semaphore.release, throwsStateError);
  });
}
