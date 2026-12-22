import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/custom_image_processing_worker.dart';
import 'package:venera/utils/future_task_queue.dart';
import 'package:venera/utils/image_processing_worker.dart';

const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=';

void _fakeModifyWorkerMain(SendPort bootstrapPort) {
  final commands = ReceivePort();
  bootstrapPort.send(commands.sendPort);
  final compiled = <String>{};
  final pending = <int, String>{};
  void reply(List<dynamic> message) => bootstrapPort.send(message);

  commands.listen((message) {
    if (message is! List || message.isEmpty) return;
    switch (message[0]) {
      case 'init':
        reply(['initialized']);
        break;
      case 'decode':
        final id = message[1] as int;
        final data = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final script = message[3] as String;
        if (script == 'fallback') {
          pending[id] = script;
          reply(['fallback', id]);
        } else if (script == 'error') {
          reply(['error', id, 'boom-error', 'boom-stack']);
        } else {
          final compiledNow = compiled.add(script);
          reply([
            'result',
            id,
            TransferableTypedData.fromList([
              Uint8List.fromList([...data, 9]),
            ]),
            compiledNow,
          ]);
        }
        break;
      case 'pixels':
        final id = message[1] as int;
        final pixels = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final width = message[3] as int;
        final height = message[4] as int;
        final script = pending.remove(id);
        final compiledNow = compiled.add(script ?? '');
        reply([
          'result',
          id,
          TransferableTypedData.fromList([
            Uint8List.fromList([width, height, pixels.length, ...pixels]),
          ]),
          compiledNow,
        ]);
        break;
      case 'abort':
        pending.remove(message[1] as int);
        break;
      case 'exit':
        commands.close();
        Isolate.exit();
    }
  });
}

void _fakeCustomWorkerMain(SendPort bootstrapPort) {
  final commands = ReceivePort();
  bootstrapPort.send(commands.sendPort);
  final compiled = <String>{};
  final pending = <int, String>{};
  void reply(List<dynamic> message) => bootstrapPort.send(message);

  commands.listen((message) {
    if (message is! List || message.isEmpty) return;
    switch (message[0]) {
      case 'init':
        reply(['initialized']);
        break;
      case 'process':
        final id = message[1] as int;
        final data = (message[2] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final script = message[3] as String;
        if (script == 'hold') {
          pending[id] = script;
        } else if (script == 'error') {
          reply(['error', id, 'custom-boom', 'custom-stack']);
        } else if (script == 'unchanged') {
          final compiledNow = compiled.add(script);
          reply(['unchanged', id, compiledNow]);
        } else if (script == 'empty') {
          final compiledNow = compiled.add(script);
          reply(['empty', id, compiledNow]);
        } else {
          final compiledNow = compiled.add(script);
          reply([
            'result',
            id,
            TransferableTypedData.fromList([
              Uint8List.fromList([...data, 66]),
            ]),
            compiledNow,
          ]);
        }
        break;
      case 'cancel':
        final id = message[1] as int;
        if (pending.remove(id) != null) {
          reply(['cancelled', id]);
        }
        break;
      case 'exit':
        commands.close();
        Isolate.exit();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('modify image worker protocol', () {
    late ImageProcessingWorker worker;

    setUp(() {
      worker = ImageProcessingWorker(
        workerEntry: _fakeModifyWorkerMain,
        initJsLoader: () async => '',
      );
    });

    tearDown(() async {
      await worker.shutdown();
    });

    test('returns results and counts each script compilation once', () async {
      final first = await worker.process(Uint8List.fromList([1, 2, 3]), 'pass');
      expect(first, [1, 2, 3, 9]);
      expect(worker.debugScriptCompiles, 1);

      final second = await worker.process(Uint8List.fromList([4, 5]), 'pass');
      expect(second, [4, 5, 9]);
      expect(worker.debugScriptCompiles, 1);

      final third = await worker.process(Uint8List.fromList([6]), 'other');
      expect(third, [6, 9]);
      expect(worker.debugScriptCompiles, 2);
      expect(worker.pendingRequestCount, 0);
    });

    test('asks the root isolate to decode and resumes with pixels', () async {
      final png = base64Decode(_onePixelPng);
      final first = await worker.process(png, 'fallback');
      expect(first.sublist(0, 3), [1, 1, 4]);
      expect(first, hasLength(7));
      expect(worker.debugScriptCompiles, 1);

      final second = await worker.process(png, 'fallback');
      expect(second.sublist(0, 3), [1, 1, 4]);
      expect(worker.debugScriptCompiles, 1);
      expect(worker.pendingRequestCount, 0);
    });

    test('propagates worker errors and stays usable', () async {
      await expectLater(
        worker.process(Uint8List.fromList([1]), 'error'),
        throwsA(
          isA<ImageProcessingException>().having(
            (error) => error.toString(),
            'message',
            contains('boom-error'),
          ),
        ),
      );
      expect(worker.pendingRequestCount, 0);
      final result = await worker.process(Uint8List.fromList([7]), 'pass');
      expect(result, [7, 9]);
    });

    test(
      'cancels before send and discards results after cancellation',
      () async {
        await expectLater(
          worker.process(
            Uint8List.fromList([1]),
            'pass',
            isCancelled: () => true,
          ),
          throwsA(isA<TaskCancelled>()),
        );
        expect(worker.pendingRequestCount, 0);

        var checks = 0;
        await expectLater(
          worker.process(
            Uint8List.fromList([2]),
            'pass',
            isCancelled: () => ++checks >= 3,
          ),
          throwsA(isA<TaskCancelled>()),
        );
        expect(worker.pendingRequestCount, 0);

        final result = await worker.process(Uint8List.fromList([3]), 'pass');
        expect(result, [3, 9]);
      },
    );
  });

  group('custom image processing worker protocol', () {
    late CustomImageProcessingWorker worker;

    setUp(() {
      worker = CustomImageProcessingWorker(
        workerEntry: _fakeCustomWorkerMain,
        initJsLoader: () async => Uint8List(0),
      );
    });

    tearDown(() async {
      await worker.shutdown();
    });

    Future<Uint8List> run(
      List<int> bytes,
      String script, {
      CustomProcessingCancelToken? token,
    }) {
      return worker.process(
        imageBytes: Uint8List.fromList(bytes),
        script: script,
        cid: 'c',
        eid: 'e',
        page: 1,
        sourceKey: 's',
        cancelToken: token,
      );
    }

    test('returns results, unchanged bytes and empty bytes', () async {
      final result = await run([1, 2, 3], 'transform');
      expect(result, [1, 2, 3, 66]);
      expect(worker.debugScriptCompiles, 1);
      final second = await run([4], 'transform');
      expect(second, [4, 66]);
      expect(worker.debugScriptCompiles, 1);

      final other = await run([5], 'second-script');
      expect(other, [5, 66]);
      expect(worker.debugScriptCompiles, 2);

      expect(await run([8, 9], 'unchanged'), [8, 9]);
      expect(worker.debugScriptCompiles, 3);
      expect(await run([8, 9], 'empty'), isEmpty);
      expect(worker.debugScriptCompiles, 4);
      expect(worker.pendingRequestCount, 0);
    });

    test('propagates errors and recovers for later requests', () async {
      await expectLater(
        run([1], 'error'),
        throwsA(
          isA<CustomImageProcessingException>().having(
            (error) => error.toString(),
            'message',
            contains('custom-boom'),
          ),
        ),
      );
      expect(worker.pendingRequestCount, 0);
      expect(await run([2], 'transform'), [2, 66]);
    });

    test(
      'cancels an in-flight request and rejects pre-cancelled work',
      () async {
        final token = CustomProcessingCancelToken();
        worker.debugOnRequestSent = (_) {
          token.cancel();
        };
        await expectLater(
          run([1], 'hold', token: token),
          throwsA(isA<TaskCancelled>()),
        );
        expect(worker.pendingRequestCount, 0);

        final preCancelled = CustomProcessingCancelToken()..cancel();
        await expectLater(
          run([2], 'transform', token: preCancelled),
          throwsA(isA<TaskCancelled>()),
        );
        expect(worker.pendingRequestCount, 0);

        worker.debugOnRequestSent = null;
        expect(await run([3], 'transform'), [3, 66]);
      },
    );
  });
}
