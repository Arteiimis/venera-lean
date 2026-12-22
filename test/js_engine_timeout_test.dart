@Tags(['environment'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/js_trace.dart';
import 'package:venera/foundation/log.dart';

const _hangingScript = r'''
(() => {
  let total = 0;
  for (let i = 0; i < 1e7; i++) total += i;
  return total;
})()
''';

const _hangingSource = r'''
class HangingSource extends ComicSource {
  name = "Hanging"
  key = "hanging_timeout_fixture"
  version = "1.0.0"
  minAppVersion = "1.0.0"
  search = {}
}
(() => {
  let total = 0;
  for (let i = 0; i < 1e7; i++) total += i;
})();
''';

const _requestSource = r'''
class RequestSource extends ComicSource {
  name = "Request"
  key = "request_timeout_fixture"
  version = "1.0.0"
  minAppVersion = "1.0.0"
  search = {
    load: (keyword, options, page) => {
      if (keyword === "hang") {
        while (true) {}
      }
      return {
        comics: [{
          id: `${keyword}-${page}`,
          title: `Title ${keyword}`,
          cover: "https://example.com/cover.jpg",
          subtitle: "Sub",
          tags: ["tag"],
          description: "Description",
        }],
        maxPage: page + 1,
      };
    },
  }
  comic = {
    loadInfo: (id) => ({
      title: `Detail ${id}`,
      cover: "https://example.com/detail.jpg",
      tags: {"group": ["value"]},
      chapters: {"ep1": "Chapter 1"},
    }),
    loadEp: (id, ep) => ({images: ["https://example.com/" + id + "/" + ep + ".jpg"]}),
  }
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() async {
    JsTrace.reset();
    Log.clear();
    root = await Directory.systemTemp.createTemp('js-engine-timeout-');
    App.dataPath = root.path;
    JsEngine.timeoutOverrideMs = 200;
    await JsEngine().init();
  });

  tearDown(() async {
    JsEngine.timeoutOverrideMs = null;
    JsEngine().dispose();
    await root.delete(recursive: true);
  });

  test('a runaway runCode is interrupted, traced, and recovers', () {
    final engine = JsEngine();
    final watch = Stopwatch()..start();
    Object? error;
    try {
      engine.runCode(_hangingScript, '<hang>');
    } catch (e) {
      error = e;
    }
    watch.stop();
    expect(error, isNotNull);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    expect(JsTrace.calls, 1);
    expect(JsTrace.overBudgetCalls, 1);
    expect(Log.logs.any((e) => e.content.contains('js.run_code')), isTrue);
    expect(engine.runCode('1 + 1'), 2);
  });

  test(
    'source parsing returns after timeout and leaves the engine usable',
    () async {
      final parser = ComicSourceParser();
      Object? error;
      try {
        await parser.parse(_hangingSource, '${root.path}/hanging.js');
      } catch (e) {
        error = e;
      }
      expect(error, isNotNull);
      expect(JsTrace.overBudgetCalls, greaterThanOrEqualTo(1));
      expect(JsEngine().runCode('2 * 3'), 6);
    },
  );

  test(
    'a runaway source request becomes an error and later calls work',
    () async {
      final source = await ComicSourceParser().parse(
        _requestSource,
        '${root.path}/request.js',
      );

      final failed = await source.searchPageData!.loadPage!('hang', 1, []);
      expect(failed.error, isTrue);
      expect(failed.errorMessage, isNotNull);
      expect(JsTrace.overBudgetCalls, greaterThanOrEqualTo(1));

      final list = await source.searchPageData!.loadPage!('term', 2, []);
      expect(list.error, isFalse);
      final comic = list.data.single;
      expect(comic.id, 'term-2');
      expect(comic.title, 'Title term');
      expect(comic.subtitle, 'Sub');
      expect(comic.tags, ['tag']);
      expect(list.subData, 3);

      final details = await source.loadComicInfo!('id1');
      expect(details.error, isFalse);
      expect(details.data.title, 'Detail id1');
      expect(details.data.chapters!.allChapters, {'ep1': 'Chapter 1'});

      final pages = await source.loadComicPages!('id1', 'ep1');
      expect(pages.error, isFalse);
      expect(pages.data, ['https://example.com/id1/ep1.jpg']);
    },
  );
}
