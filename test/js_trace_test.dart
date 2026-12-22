import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/js_trace.dart';
import 'package:venera/foundation/log.dart';

void main() {
  setUp(() {
    JsTrace.reset();
    Log.clear();
  });

  test('traceSync records a call and returns the body result', () {
    final result = JsTrace.traceSync(
      'js.run_code',
      () => 42,
      budget: JsTrace.callBudget,
      label: 'fast',
      sourceKey: 'source-a',
    );
    expect(result, 42);
    expect(JsTrace.calls, 1);
    expect(JsTrace.overBudgetCalls, 0);
    expect(Log.logs, isEmpty);
  });

  test('traceSync records and rethrows body errors', () {
    expect(
      () => JsTrace.traceSync<void>('js.run_code', () {
        throw StateError('boom');
      }, budget: JsTrace.callBudget),
      throwsStateError,
    );
    expect(JsTrace.calls, 1);
    expect(JsTrace.overBudgetCalls, 0);
  });

  test('traceAsync records before the wrapped future settles', () async {
    final completer = Completer<int>();
    final future = JsTrace.traceAsync(
      'js.request',
      () => completer.future,
      budget: JsTrace.requestBudget,
      label: 'Network',
      sourceKey: 'source-b',
    );
    expect(JsTrace.calls, 0);
    completer.complete(7);
    expect(await future, 7);
    expect(JsTrace.calls, 1);
    expect(JsTrace.overBudgetCalls, 0);
  });

  test('traceAsync records and rethrows asynchronous errors', () async {
    await expectLater(
      JsTrace.traceAsync<void>('js.request', () async {
        throw StateError('async boom');
      }),
      throwsStateError,
    );
    expect(JsTrace.calls, 1);
  });

  test('record flags calls strictly above budget and logs context', () {
    JsTrace.record(
      'js.run_code',
      JsTrace.callBudget,
      budget: JsTrace.callBudget,
      label: 'edge',
    );
    expect(JsTrace.overBudgetCalls, 0);
    expect(Log.logs, isEmpty);

    JsTrace.record(
      'js.run_code',
      JsTrace.callBudget + const Duration(milliseconds: 1),
      budget: JsTrace.callBudget,
      label: 'slow-script',
      sourceKey: 'source-c',
    );
    expect(JsTrace.calls, 2);
    expect(JsTrace.overBudgetCalls, 1);
    final warning = Log.logs.single;
    expect(warning.level, LogLevel.warning);
    expect(warning.title, 'JS Engine');
    expect(warning.content, contains('js.run_code'));
    expect(warning.content, contains('label=slow-script'));
    expect(warning.content, contains('source=source-c'));
  });

  test('record without budget never counts as over budget', () {
    JsTrace.record('js.parse', const Duration(minutes: 1));
    expect(JsTrace.calls, 1);
    expect(JsTrace.overBudgetCalls, 0);
    expect(Log.logs, isEmpty);
  });

  test('reset clears counters', () {
    JsTrace.record(
      'js.run_code',
      const Duration(seconds: 1),
      budget: JsTrace.callBudget,
    );
    JsTrace.reset();
    expect(JsTrace.calls, 0);
    expect(JsTrace.overBudgetCalls, 0);
  });
}
