import 'dart:async';
import 'dart:developer' show Timeline;

import 'package:venera/foundation/log.dart';

const _timelineEnabled = !bool.fromEnvironment('dart.vm.product');

class JsTrace {
  static const callBudget = Duration(milliseconds: 50);
  static const parseBudget = Duration(milliseconds: 500);
  static const requestBudget = Duration(seconds: 30);
  static const htmlParseBudget = Duration(milliseconds: 100);

  static int calls = 0;
  static int overBudgetCalls = 0;

  static void reset() {
    calls = 0;
    overBudgetCalls = 0;
  }

  static T traceSync<T>(
    String event,
    T Function() body, {
    Duration? budget,
    String? label,
    String? sourceKey,
  }) {
    final watch = Stopwatch()..start();
    try {
      return body();
    } finally {
      record(
        event,
        watch.elapsed,
        budget: budget,
        label: label,
        sourceKey: sourceKey,
      );
    }
  }

  static Future<T> traceAsync<T>(
    String event,
    Future<T> Function() body, {
    Duration? budget,
    String? label,
    String? sourceKey,
  }) async {
    final watch = Stopwatch()..start();
    try {
      return await body();
    } finally {
      record(
        event,
        watch.elapsed,
        budget: budget,
        label: label,
        sourceKey: sourceKey,
      );
    }
  }

  static void record(
    String event,
    Duration elapsed, {
    Duration? budget,
    String? label,
    String? sourceKey,
  }) {
    calls++;
    final overBudget = budget != null && elapsed > budget;
    if (overBudget) {
      overBudgetCalls++;
      final context = [
        if (label != null) 'label=$label',
        if (sourceKey != null) 'source=$sourceKey',
      ].join(' ');
      Log.warning(
        'JS Engine',
        '$event exceeded ${budget.inMilliseconds}ms budget: '
            '${elapsed.inMilliseconds}ms'
            '${context.isEmpty ? '' : ' ($context)'}',
      );
    }
    if (_timelineEnabled) {
      Timeline.instantSync(
        event,
        arguments: {
          'us': elapsed.inMicroseconds,
          if (budget != null) 'budget_us': budget.inMicroseconds,
          if (overBudget) 'over_budget': true,
          'label': ?label,
          'source': ?sourceKey,
        },
      );
    }
  }
}
