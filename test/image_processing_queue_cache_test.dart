import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/image_config_cache.dart';
import 'package:venera/utils/future_task_queue.dart';

import 'support/source_fixture.dart';

void main() {
  group('FutureTaskQueue', () {
    test('runs in priority order with FIFO ties and one active task', () async {
      final queue = FutureTaskQueue(maxConcurrent: 1);
      final started = <String>[];
      final gates = <String, Completer<void>>{};
      Future<void> task(String key) {
        started.add(key);
        final gate = Completer<void>();
        gates[key] = gate;
        return gate.future;
      }

      final first = queue.run(() => task('a'), priority: 5);
      final second = queue.run(() => task('b'), priority: 5);
      final third = queue.run(() => task('c'), priority: 1);
      expect(started, ['a']);
      expect(queue.activeCount, 1);
      expect(queue.pendingCount, 2);

      gates['a']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(started, ['a', 'c']);
      expect(queue.activeCount, 1);
      expect(queue.pendingCount, 1);

      gates['c']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(started, ['a', 'c', 'b']);

      gates['b']!.complete();
      await Future.wait([first, second, third]);
      expect(queue.activeCount, 0);
      expect(queue.pendingCount, 0);
      queue.dispose();
    });

    test(
      'bounds concurrent work and starts queued work on completion',
      () async {
        final queue = FutureTaskQueue(maxConcurrent: 2);
        final started = <String>[];
        final gates = <String, Completer<void>>{};
        Future<void> task(String key) {
          started.add(key);
          final gate = Completer<void>();
          gates[key] = gate;
          return gate.future;
        }

        final f1 = queue.run(() => task('a'));
        final f2 = queue.run(() => task('b'));
        final f3 = queue.run(() => task('c'));
        expect(started, ['a', 'b']);
        expect(queue.activeCount, 2);
        expect(queue.pendingCount, 1);

        gates['b']!.complete();
        await Future<void>.delayed(Duration.zero);
        expect(started, ['a', 'b', 'c']);
        expect(queue.activeCount, 2);
        expect(queue.pendingCount, 0);

        gates['a']!.complete();
        gates['c']!.complete();
        await Future.wait([f1, f2, f3]);
        expect(queue.activeCount, 0);
        queue.dispose();
      },
    );

    test('propagates sync and async errors without stalling', () async {
      final queue = FutureTaskQueue(maxConcurrent: 1);
      final failures = <String>[];
      final first = queue.run<void>(() {
        throw StateError('sync');
      });
      final second = queue.run<void>(() async {
        throw ArgumentError('async');
      });
      final third = queue.run(() async {
        failures.add('third');
      });
      await expectLater(first, throwsA(isA<StateError>()));
      await expectLater(second, throwsA(isA<ArgumentError>()));
      await third;
      expect(failures, ['third']);
      expect(queue.activeCount, 0);
      expect(queue.pendingCount, 0);
      queue.dispose();
    });

    test('cancels queued and completed work and skips it', () async {
      final queue = FutureTaskQueue(maxConcurrent: 1);
      final started = <String>[];
      final firstGate = Completer<void>();
      var cancelSecond = false;
      var cancelThird = false;

      final first = queue.run(() async {
        started.add('first');
        await firstGate.future;
        return 1;
      });
      final second = queue.run(() async {
        started.add('second');
        return 2;
      }, isCancelled: () => cancelSecond);
      final third = queue.run(() async {
        started.add('third');
        return 3;
      }, isCancelled: () => cancelThird);
      cancelSecond = true;
      cancelThird = false;
      final secondExpectation = expectLater(
        second,
        throwsA(isA<TaskCancelled>()),
      );
      firstGate.complete();
      expect(await first, 1);
      expect(await third, 3);
      await secondExpectation;
      expect(started, ['first', 'third']);

      var cancelActive = false;
      final active = queue.run(() async {
        cancelActive = true;
        return 4;
      }, isCancelled: () => cancelActive);
      final activeExpectation = expectLater(
        active,
        throwsA(isA<TaskCancelled>()),
      );
      await activeExpectation;
      expect(queue.activeCount, 0);
      queue.dispose();
    });

    test('rejects work after dispose and fails pending entries', () async {
      final queue = FutureTaskQueue(maxConcurrent: 1);
      final gate = Completer<void>();
      final first = queue.run(() => gate.future);
      final second = queue.run(() async => 2);
      final firstExpectation = expectLater(
        first,
        throwsA(isA<TaskCancelled>()),
      );
      final secondExpectation = expectLater(
        second,
        throwsA(isA<TaskCancelled>()),
      );
      queue.dispose();
      expect(queue.isDisposed, isTrue);
      await secondExpectation;
      await expectLater(
        queue.run(() async => 3),
        throwsA(isA<TaskCancelled>()),
      );
      gate.complete();
      await firstExpectation;
      expect(queue.activeCount, 0);
    });
  });

  group('ImageConfigCache', () {
    test('hits cache per key and releases leases', () async {
      final cache = ImageConfigCache(maxImageEntries: 2);
      final source = Object();
      final runtime = Object();
      var loads = 0;
      Future<ImageConfigLease> load() {
        return cache.acquire(
          thumbnail: false,
          key: 'image-1',
          sourceIdentity: source,
          runtimeIdentity: runtime,
          revision: 1,
          loader: () {
            loads++;
            return {'modifyImage': 'script-$loads'};
          },
        );
      }

      final first = await load();
      expect(loads, 1);
      expect(first.config['modifyImage'], 'script-1');
      first.release();

      final second = await load();
      expect(loads, 1);
      expect(second.config['modifyImage'], 'script-1');
      second.release();
      expect(cache.imageEntryCount, 1);
      cache.clear();
      expect(cache.imageEntryCount, 0);
    });

    test(
      'invalidates on source identity, revision and runtime change',
      () async {
        final cache = ImageConfigCache();
        final runtime = Object();
        var loads = 0;
        Future<ImageConfigLease> load({
          required Object source,
          required Object revision,
          Object? usedRuntime,
        }) {
          return cache.acquire(
            thumbnail: false,
            key: 'image-1',
            sourceIdentity: source,
            runtimeIdentity: usedRuntime ?? runtime,
            revision: revision,
            loader: () {
              loads++;
              return {'load': loads};
            },
          );
        }

        final first = await load(source: 's1', revision: 1);
        first.release();
        final cached = await load(source: 's1', revision: 1);
        expect(cached.config['load'], 1);
        cached.release();

        final newSource = await load(source: 's2', revision: 1);
        expect(newSource.config['load'], 2);
        newSource.release();

        final newRevision = await load(source: 's2', revision: 2);
        expect(newRevision.config['load'], 3);
        newRevision.release();

        final newRuntime = await load(
          source: 's2',
          revision: 2,
          usedRuntime: Object(),
        );
        expect(newRuntime.config['load'], 4);
        newRuntime.release();
      },
    );

    test(
      'keeps active leases valid when retired and evicts LRU entries',
      () async {
        final cache = ImageConfigCache(maxImageEntries: 2);
        final source = Object();
        final runtime = Object();
        var loads = 0;
        Future<ImageConfigLease> load(String key, {int revision = 1}) {
          return cache.acquire(
            thumbnail: false,
            key: key,
            sourceIdentity: source,
            runtimeIdentity: runtime,
            revision: revision,
            loader: () {
              loads++;
              return {'key': key, 'load': loads};
            },
          );
        }

        final first = await load('a');
        expect(first.config['load'], 1);
        final updated = await load('a', revision: 2);
        expect(updated.config['load'], 2);
        expect(first.config['load'], 1);
        first.release();
        updated.release();

        final b = await load('b');
        b.release();
        final c = await load('c');
        c.release();
        expect(cache.imageEntryCount, 2);
        final aAgain = await load('a');
        expect(aAgain.config['load'], 5);
        aAgain.release();
        expect(cache.imageEntryCount, 2);
      },
    );

    test(
      'thumbnail namespace is independent and empty lease is safe',
      () async {
        final cache = ImageConfigCache();
        final source = Object();
        final runtime = Object();
        var loads = 0;
        final image = await cache.acquire(
          thumbnail: false,
          key: 'same',
          sourceIdentity: source,
          runtimeIdentity: runtime,
          revision: 1,
          loader: () {
            loads++;
            return {'kind': 'image'};
          },
        );
        final thumb = await cache.acquire(
          thumbnail: true,
          key: 'same',
          sourceIdentity: source,
          runtimeIdentity: runtime,
          revision: 1,
          loader: () {
            loads++;
            return {'kind': 'thumbnail'};
          },
        );
        expect(loads, 2);
        expect(image.config['kind'], 'image');
        expect(thumb.config['kind'], 'thumbnail');
        image.release();
        thumb.release();
        ImageConfigLease.empty.release();
        ImageConfigLease.empty.release();
        expect(cache.imageEntryCount, 1);
        expect(cache.thumbnailEntryCount, 1);
      },
    );

    test('source revision tracks settings and account data changes', () {
      final source = sourceFixture(key: 'revision-fixture');
      final initial = ImageConfigCache.revisionOf(source);
      expect(ImageConfigCache.revisionOf(source), initial);

      source.data['settings'] = {'quality': 'high'};
      final settingsChanged = ImageConfigCache.revisionOf(source);
      expect(settingsChanged, isNot(initial));

      source.data['settings'] = {'quality': 'low'};
      expect(ImageConfigCache.revisionOf(source), isNot(settingsChanged));

      final beforeAccount = ImageConfigCache.revisionOf(source);
      source.data['account'] = ['user', 'token'];
      expect(ImageConfigCache.revisionOf(source), isNot(beforeAccount));
    });
  });
}
