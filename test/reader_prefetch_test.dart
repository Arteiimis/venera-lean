import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/image_provider/reader_image.dart';
import 'package:venera/pages/reader/reader.dart';

const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=';

class _PendingReaderImageProvider extends ReaderImageProvider {
  const _PendingReaderImageProvider(this.id)
    : super('image-$id', 'source', 'comic', 'ep', 1, enableResize: true);

  final String id;

  @override
  Future<Uint8List> load(chunkEvents, checkStop) =>
      Completer<Uint8List>().future;
}

void main() {
  test(
    'prefetch scheduler prioritizes, bounds concurrency and cancels',
    () async {
      final completed = <String, Completer<void>>{};
      final started = <String>[];
      final cancelled = <String>[];
      ReaderPrefetchJob start(String key) {
        started.add(key);
        final completer = Completer<void>();
        completed[key] = completer;
        return ReaderPrefetchJob(
          done: completer.future,
          cancel: () {
            cancelled.add(key);
            if (!completer.isCompleted) completer.complete();
          },
        );
      }

      ReaderPrefetchRequest request(String key, int priority) =>
          ReaderPrefetchRequest(
            key: key,
            priority: priority,
            start: () => start(key),
          );

      final scheduler = ReaderPrefetchScheduler(
        maxConcurrentDownloads: 2,
        maxConcurrentDecodes: 1,
      );
      scheduler.update(
        downloads: [request('d3', 3), request('d1', 1), request('d2', 2)],
        decodes: [request('c2', 2), request('c1', 1)],
      );
      expect(started, ['d1', 'd2', 'c1']);
      expect(scheduler.activeDownloads, 2);
      expect(scheduler.activeDecodes, 1);
      expect(scheduler.scheduledDownloadKeys, contains('d3'));
      expect(scheduler.scheduledDecodeKeys, contains('c2'));
      expect(scheduler.contains('d3'), isTrue);
      expect(scheduler.contains('d1'), isTrue);

      scheduler.update(
        downloads: [request('d3', 1), request('d2', 2)],
        decodes: [request('c2', 1)],
      );
      expect(cancelled, containsAll(['d1', 'c1']));
      expect(started, contains('d3'));
      expect(started.last, 'c2');
      expect(scheduler.contains('d1'), isFalse);
      expect(scheduler.contains('c1'), isFalse);
      expect(scheduler.activeDownloads, 2);
      expect(scheduler.activeDecodes, 1);

      scheduler.update(downloads: [request('d2', 1)], decodes: const []);
      expect(cancelled, contains('d3'));
      expect(scheduler.activeDownloads, 1);
      expect(scheduler.activeDecodes, 0);

      scheduler.dispose();
      expect(cancelled, containsAll(['d2', 'c2']));
      expect(scheduler.activeDownloads, 0);
      expect(scheduler.activeDecodes, 0);
      scheduler.update(downloads: [request('late', 1)]);
      expect(started, isNot(contains('late')));
      expect(started.length, 5);
    },
  );

  test('image dimension cache is a bounded LRU keyed per provider page', () {
    ReaderImageDimensions.clear();
    final first = ReaderImageDimensions.key(
      imageKey: 'image',
      sourceKey: 'source',
      cid: 'comic',
      eid: 'ep',
      page: 1,
    );
    final second = ReaderImageDimensions.key(
      imageKey: 'image',
      sourceKey: 'source',
      cid: 'comic',
      eid: 'ep',
      page: 2,
    );
    expect(first, isNot(second));

    for (var i = 0; i < ReaderImageDimensions.maxEntries; i++) {
      ReaderImageDimensions.put('k$i', const Size(10, 20));
    }
    expect(ReaderImageDimensions.length, ReaderImageDimensions.maxEntries);
    expect(ReaderImageDimensions.get('k0'), isNotNull);
    ReaderImageDimensions.put('new', const Size(30, 40));
    expect(ReaderImageDimensions.length, ReaderImageDimensions.maxEntries);
    expect(ReaderImageDimensions.get('k1'), isNull);
    expect(ReaderImageDimensions.get('k0'), isNotNull);
    expect(ReaderImageDimensions.get('new'), const Size(30, 40));
    ReaderImageDimensions.put('bad', const Size(0, 10));
    expect(ReaderImageDimensions.get('bad'), isNull);
    ReaderImageDimensions.clear();
  });

  test('image dimension header reader decodes no frame', () async {
    ReaderImageDimensions.clear();
    final size = await ReaderImageDimensions.readSizeFromBytes(
      base64Decode(_onePixelPng),
    );
    expect(size, const Size(1, 1));
    expect(await ReaderImageDimensions.readSizeFromBytes(Uint8List(8)), isNull);
  });

  testWidgets('ComicImage placeholder prefers known reader aspect ratio', (
    tester,
  ) async {
    ReaderImageDimensions.clear();
    const cached = _PendingReaderImageProvider('cached');
    ReaderImageDimensions.put(
      ReaderImageDimensions.keyFor(cached),
      const Size(100, 200),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            height: 600,
            child: ComicImage(
              image: cached,
              width: double.infinity,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.width == 400 && widget.height == 800,
      ),
      findsOneWidget,
    );

    const unknown = _PendingReaderImageProvider('unknown');
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            height: 600,
            child: ComicImage(
              image: unknown,
              width: double.infinity,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.width == 400 && widget.height == 300,
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    ReaderImageDimensions.clear();
  });
}
