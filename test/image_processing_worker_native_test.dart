@Tags(['environment'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/io.dart';
import 'package:flutter/painting.dart' show ImageChunkEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/custom_image_processing_worker.dart';
import 'package:venera/foundation/image_config_cache.dart';
import 'package:venera/foundation/image_provider/reader_image.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/future_task_queue.dart';
import 'package:venera/utils/image.dart' as pixels;
import 'package:venera/utils/image_processing_worker.dart';

import 'support/source_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDownAll(() async {
    await ImageProcessingWorker.instance.shutdown();
    await CustomImageProcessingWorker.instance.shutdown();
  });

  test(
    'modifyImage script compiles once and matches synchronous pixel reference',
    () async {
      final worker = ImageProcessingWorker.instance;
      worker.debugResetCounters();
      const script = '''
function modifyImage(image) {
  const output = Image.empty(image.width, image.height);
  output.fillImageRangeAt(0, 0, image, 0, 1, image.width, 1);
  output.fillImageRangeAt(0, 1, image, 0, 0, image.width, 1);
  return output;
}
''';
      final input = pixels.Image(
        Uint32List.fromList([0xff0000ff, 0xff00ff00, 0xffff0000, 0xffffffff]),
        2,
        2,
      );
      final png = input.encodePng();
      final result = await pixels.modifyImageWithScript(png, script);
      expect(detectFileType(result).mime, 'image/png');

      final decoded = await pixels.Image.decodeImage(result);
      expect((decoded.width, decoded.height), (2, 2));
      expect(decoded.pixels, [0xffff0000, 0xffffffff, 0xff0000ff, 0xff00ff00]);
      expect(worker.debugScriptCompiles, 1);

      final second = await pixels.modifyImageWithScript(png, script);
      final secondDecoded = await pixels.Image.decodeImage(second);
      expect(secondDecoded.pixels, decoded.pixels);
      expect(worker.debugScriptCompiles, 1);
    },
  );

  test(
    'semi-transparent images fall back to the engine decode parity',
    () async {
      const script = '''
function modifyImage(image) {
  return image;
}
''';
      final worker = ImageProcessingWorker.instance;
      final source = pixels.Image(
        Uint32List.fromList([
          pixels.Color(200, 100, 40, 128).value,
          pixels.Color(10, 20, 30, 255).value,
        ]),
        2,
        1,
      );
      final png = source.encodePng();
      final reference = await pixels.Image.decodeImage(png);
      final result = await pixels.modifyImageWithScript(png, script);
      final decoded = await pixels.Image.decodeImage(result);
      expect(decoded.pixels, reference.pixels);
      expect(decoded.getPixel(0, 0).a, 128);
      expect(worker.debugScriptCompiles, 2);
    },
  );

  test(
    'modifyImage script errors propagate and leave the worker usable',
    () async {
      final source = pixels.Image(Uint32List.fromList([0xffffffff]), 1, 1);
      final png = source.encodePng();
      await expectLater(
        pixels.modifyImageWithScript(
          png,
          'function modifyImage(image) { throw new Error("modify boom"); }',
        ),
        throwsA(predicate((error) => '$error'.contains('modify boom'))),
      );
      await expectLater(
        pixels.modifyImageWithScript(png, 'function modifyImage(image) {'),
        throwsA(anything),
      );
      final result = await pixels.modifyImageWithScript(
        png,
        'function modifyImage(image) { return image; }',
      );
      final decoded = await pixels.Image.decodeImage(result);
      expect(decoded.pixels, [0xffffffff]);
    },
  );

  test(
    'modifyImage skips cancelled requests before touching the worker',
    () async {
      final source = pixels.Image(Uint32List.fromList([0xffffffff]), 1, 1);
      final png = source.encodePng();
      await expectLater(
        pixels.modifyImageWithScript(
          png,
          'function modifyImage(image) { return image; }',
          isCancelled: () => true,
        ),
        throwsA(isA<TaskCancelled>()),
      );
    },
  );

  test('custom image processing runs async scripts and compiles once', () async {
    final worker = CustomImageProcessingWorker();
    addTearDown(worker.shutdown);
    final source = pixels.Image(
      Uint32List.fromList([pixels.Color(20, 40, 60, 255).value]),
      1,
      1,
    );
    final png = source.encodePng();
    const script =
        'async function processImage(image, cid, eid, page, sourceKey) { return image; }';
    final first = await worker.process(
      imageBytes: png,
      script: script,
      cid: 'comic',
      eid: 'ep',
      page: 1,
      sourceKey: 'source',
    );
    expect(first, png);
    expect(worker.debugScriptCompiles, 1);
    final second = await worker.process(
      imageBytes: png,
      script: script,
      cid: 'comic',
      eid: 'ep',
      page: 2,
      sourceKey: 'source',
    );
    expect(second, png);
    expect(worker.debugScriptCompiles, 1);

    final empty = await worker.process(
      imageBytes: png,
      script: 'function processImage() { return new ArrayBuffer(0); }',
      cid: 'comic',
      eid: 'ep',
      page: 1,
      sourceKey: 'source',
    );
    expect(empty, isEmpty);
  });

  test('custom image processing cancellation invokes onCancel', () async {
    final worker = CustomImageProcessingWorker();
    addTearDown(worker.shutdown);
    final source = pixels.Image(Uint32List.fromList([0xffffffff]), 1, 1);
    final png = source.encodePng();
    final token = CustomProcessingCancelToken();
    worker.debugOnRequestSent = (_) => token.cancel();
    const holdScript = '''
function processImage(image) {
  return {
    image: new Promise((resolve) => { globalThis.__resolveImage = resolve; }),
    onCancel: () => { globalThis.__onCancelCalled = true; }
  };
}
''';
    await expectLater(
      worker.process(
        imageBytes: png,
        script: holdScript,
        cid: 'comic',
        eid: 'ep',
        page: 1,
        sourceKey: 'source',
        cancelToken: token,
      ),
      throwsA(isA<TaskCancelled>()),
    );
    worker.debugOnRequestSent = null;
    const checkScript = '''
function processImage(image) {
  const bytes = new Uint8Array(1);
  bytes[0] = globalThis.__onCancelCalled ? 1 : 0;
  return bytes.buffer;
}
''';
    final result = await worker.process(
      imageBytes: png,
      script: checkScript,
      cid: 'comic',
      eid: 'ep',
      page: 1,
      sourceKey: 'source',
    );
    expect(result, [1]);
  });

  test('custom image processing errors propagate and recover', () async {
    final worker = CustomImageProcessingWorker();
    addTearDown(worker.shutdown);
    final png = pixels.Image(
      Uint32List.fromList([0xffffffff]),
      1,
      1,
    ).encodePng();
    await expectLater(
      worker.process(
        imageBytes: png,
        script: 'function processImage() { throw new Error("custom boom"); }',
        cid: 'comic',
        eid: 'ep',
        page: 1,
        sourceKey: 'source',
      ),
      throwsA(predicate((error) => '$error'.contains('custom boom'))),
    );
    final result = await worker.process(
      imageBytes: png,
      script: 'function processImage(image) { return image; }',
      cid: 'comic',
      eid: 'ep',
      page: 1,
      sourceKey: 'source',
    );
    expect(result, png);
  });

  test(
    'image loading config is cached until source revision changes',
    () async {
      final worker = ImageProcessingWorker.instance;
      worker.debugResetCounters();
      ImageConfigCache.instance.clear();
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() {
        HttpOverrides.global = previousOverrides;
        AppDio.adapterOverride = null;
        ComicSourceManager().remove('config-cache-source');
        ImageConfigCache.instance.clear();
      });
      AppDio.adapterOverride = () => IOHttpClientAdapter();

      final png = pixels.Image(
        Uint32List.fromList([0xffffffff]),
        1,
        1,
      ).encodePng();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.add(png);
        await request.response.close();
      });

      var loads = 0;
      const script =
          '// config-cache-test\nfunction modifyImage(image) { return image; }';
      final key = 'config-cache-source';
      final source = sourceFixture(
        key: key,
        imageConfig: (imageKey, comicId, epId) async {
          loads++;
          return {'modifyImage': script};
        },
      );
      ComicSourceManager().add(source);
      final url = 'http://127.0.0.1:${server.port}/page.png';
      Future<List<int>> load() async {
        final events = await ImageDownloader.loadComicImageUnwrapped(
          url,
          key,
          'comic',
          'ep',
          cacheResult: false,
          useCache: false,
        ).toList();
        expect(events, isNotEmpty);
        expect(events.last.imageBytes, isNotNull);
        return events.last.imageBytes!;
      }

      final first = await load();
      final second = await load();
      expect(detectFileType(first).mime, 'image/png');
      expect(detectFileType(second).mime, 'image/png');
      expect(loads, 1);
      expect(worker.debugScriptCompiles, 1);
      expect(requests, 2);

      source.data['settings'] = {'quality': 1};
      await load();
      await load();
      expect(loads, 2);
      expect(worker.debugScriptCompiles, 1);
      expect(requests, 4);
    },
  );

  test('reader provider runs custom processing through the worker', () async {
    final root = await Directory.systemTemp.createTemp('reader-custom-');
    addTearDown(() => root.delete(recursive: true));
    final png = pixels.Image(
      Uint32List.fromList([0xffffffff]),
      1,
      1,
    ).encodePng();
    final file = File('${root.path}/page.png')..writeAsBytesSync(png);
    final previousEnabled = appdata.settings['enableCustomImageProcessing'];
    final previousScript = appdata.settings['customImageProcessing'];
    addTearDown(() {
      appdata.settings['enableCustomImageProcessing'] = previousEnabled;
      appdata.settings['customImageProcessing'] = previousScript;
    });
    appdata.settings['enableCustomImageProcessing'] = true;
    appdata.settings['customImageProcessing'] =
        'function processImage(image) { return image; }';
    final provider = ReaderImageProvider(
      'file://${file.path}',
      null,
      'comic',
      'ep',
      1,
    );
    final chunks = StreamController<ImageChunkEvent>();
    final result = await provider.load(chunks, () {});
    expect(result, png);
    unawaited(chunks.close());
  });
}
