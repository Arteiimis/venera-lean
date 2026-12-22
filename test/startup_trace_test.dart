import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/startup_trace.dart';

void main() {
  setUp(StartupTrace.reset);

  test('trackSync records the stage and returns the body result', () {
    final result = StartupTrace.trackSync('sync_stage', () => 42);
    expect(result, 42);
    expect(StartupTrace.stagesMs['sync_stage'], isNotNull);
    expect(StartupTrace.stagesMs['sync_stage'], greaterThanOrEqualTo(0));
  });

  test('trackAsync records the stage after the future completes', () async {
    final completer = Completer<int>();
    final future = StartupTrace.trackAsync(
      'async_stage',
      () => completer.future,
    );
    expect(StartupTrace.stagesMs.containsKey('async_stage'), isFalse);
    completer.complete(7);
    expect(await future, 7);
    expect(StartupTrace.stagesMs['async_stage'], isNotNull);
  });

  test('trackSync and trackAsync propagate errors and still record', () async {
    expect(
      () => StartupTrace.trackSync<void>('sync_error', () {
        throw StateError('sync');
      }),
      throwsStateError,
    );
    expect(StartupTrace.stagesMs.containsKey('sync_error'), isTrue);

    await expectLater(
      StartupTrace.trackAsync<void>('async_error', () async {
        throw StateError('async');
      }),
      throwsStateError,
    );
    expect(StartupTrace.stagesMs.containsKey('async_error'), isTrue);
  });

  test(
    'observe records completion without changing the source future',
    () async {
      final completer = Completer<Object?>();
      StartupTrace.observe('observed', completer.future);
      expect(StartupTrace.stagesMs.containsKey('observed'), isFalse);
      completer.complete('ok');
      await Future<void>.delayed(Duration.zero);
      expect(StartupTrace.stagesMs['observed'], isNotNull);
    },
  );

  test('observe records a failed future without unhandled errors', () async {
    final completer = Completer<Object?>();
    StartupTrace.observe('observed_error', completer.future);
    completer.completeError(StateError('boom'));
    await Future<void>.delayed(Duration.zero);
    expect(StartupTrace.stagesMs['observed_error'], isNotNull);
  });

  test('stages snapshot is unmodifiable and reset clears it', () {
    StartupTrace.trackSync('a', () => null);
    final snapshot = StartupTrace.stagesMs;
    expect(() => snapshot['b'] = 1, throwsUnsupportedError);
    StartupTrace.reset();
    expect(StartupTrace.stagesMs, isEmpty);
  });
}
