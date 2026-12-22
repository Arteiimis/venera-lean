import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/init.dart';

void main() {
  setUp(Log.clear);

  test(
    'deferred tasks wait for the first frame and each stage runs once',
    () async {
      final firstFrame = Completer<void>();
      final queue = StartupDeferredQueue(firstFrame: firstFrame.future);
      final events = <String>[];

      queue.add('stage_a', () async => events.add('a'));
      queue.add('stage_b', () async => events.add('b'));
      queue.add('stage_a', () async => events.add('duplicate'));

      expect(events, isEmpty);
      expect(queue.firstFrameReached, isFalse);

      final flushed = queue.flush();
      expect(events, isEmpty);
      firstFrame.complete();
      await flushed;

      expect(events, ['a', 'b']);
      expect(queue.firstFrameReached, isTrue);
    },
  );

  test(
    'a failing deferred stage is logged and later stages still run',
    () async {
      final firstFrame = Completer<void>();
      final queue = StartupDeferredQueue(firstFrame: firstFrame.future);
      final events = <String>[];

      queue.add('broken_stage', () async {
        events.add('broken');
        throw StateError('deferred failure');
      });
      queue.add('following_stage', () async => events.add('following'));

      final flushed = queue.flush();
      firstFrame.complete();
      await flushed;

      expect(events, ['broken', 'following']);
      expect(
        Log.logs.any(
          (entry) =>
              entry.level == LogLevel.error &&
              entry.content.contains('broken_stage') &&
              entry.content.contains('deferred failure'),
        ),
        isTrue,
      );
    },
  );

  test('tasks added after the first frame still run once', () async {
    final queue = StartupDeferredQueue(firstFrame: Future<void>.value());
    final events = <String>[];
    queue.add('after_frame', () async => events.add('after'));

    await queue.flush();
    expect(events, ['after']);
    await queue.flush();
    expect(events, ['after']);
  });

  test(
    'idle gate waits for the first frame before requesting idle and opens once',
    () async {
      final firstFrame = Completer<void>();
      final idle = Completer<void>();
      var idleRequests = 0;
      final gate = StartupIdleGate(
        firstFrame: firstFrame.future,
        waitForIdle: () {
          idleRequests++;
          return idle.future;
        },
      );

      var firstCompleted = 0;
      var secondCompleted = 0;
      final first = gate.opened.then((_) => firstCompleted++);
      final second = gate.opened.then((_) => secondCompleted++);

      expect(idleRequests, 0);
      firstFrame.complete();
      await Future<void>.microtask(() {});
      expect(idleRequests, 1);
      expect(firstCompleted, 0);
      expect(secondCompleted, 0);

      idle.complete();
      await Future.wait([first, second]);
      expect(firstCompleted, 1);
      expect(secondCompleted, 1);

      await gate.opened;
      expect(idleRequests, 1);
    },
  );
}
