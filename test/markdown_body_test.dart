import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

const _releaseNotes = '''
## [2026.12.1] - 2026-12-08

### Added

- Tag chips: icons appear **before** the translated name.
- Scoop: the manifest refreshes `as soon as` a release is published.

### Fixed

- A translated name shows the name alone again.

**Full changelog:** https://github.com/Arteiimis/venera-lean/compare/v2026.12.0...v2026.12.1
''';

Iterable<TextSpan> _spans(InlineSpan span) sync* {
  if (span is! TextSpan) return;
  yield span;
  for (final child in span.children ?? const <InlineSpan>[]) {
    yield* _spans(child);
  }
}

Future<void> _pump(WidgetTester tester, String markdown, {double width = 320}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(child: MarkdownBody(markdown)),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('renders release notes structure instead of markdown syntax', (
    tester,
  ) async {
    await _pump(tester, _releaseNotes);

    expect(find.textContaining('##'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
    expect(find.text('[2026.12.1] - 2026-12-08'), findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('Fixed'), findsOneWidget);
    expect(
      find.text('Tag chips: icons appear before the translated name.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Scoop: the manifest refreshes as soon as a release is published.',
      ),
      findsOneWidget,
    );
    expect(find.byType(Divider), findsNothing);

    // The marker sits close to its item text instead of a wide gutter.
    final marker = tester.getRect(find.text('•').first);
    final itemText = tester.getRect(
      find.text('Tag chips: icons appear before the translated name.'),
    );
    expect(itemText.left - marker.right, lessThanOrEqualTo(8));
  });

  testWidgets('keeps inline emphasis, code and links', (tester) async {
    await _pump(tester, _releaseNotes);

    final item = tester.widget<Text>(
      find.text('Tag chips: icons appear before the translated name.'),
    );
    final spans = _spans(item.textSpan!).toList();
    expect(
      spans
          .where((span) => span.style?.fontWeight == FontWeight.w600)
          .map((span) => span.text),
      ['before'],
    );
    expect(
      _spans(
        tester
            .widget<Text>(
              find.text(
                'Scoop: the manifest refreshes as soon as a release is published.',
              ),
            )
            .textSpan!,
      ).where((span) => span.style?.fontFamily == 'monospace'),
      isNotEmpty,
    );

    final link = tester.widget<Text>(
      find.textContaining('https://github.com/Arteiimis/venera-lean/compare'),
    );
    final linkSpans = _spans(
      link.textSpan!,
    ).where((span) => span.recognizer != null);
    expect(linkSpans, isNotEmpty);
  });

  testWidgets('nested lists and code fences stay inside the width', (
    tester,
  ) async {
    await _pump(tester, '''
- outer item

  - nested item

1. ordered item

> quoted line

```
a very long code line that must scroll horizontally instead of overflowing the dialog
```
''', width: 240);

    expect(tester.takeException(), isNull);
    for (final text in [
      'outer item',
      'nested item',
      'ordered item',
      'quoted line',
    ]) {
      final finder = find.text(text);
      expect(finder, findsOneWidget);
      expect(tester.getSize(finder).width, lessThanOrEqualTo(240));
    }

    // A long line scrolls sideways inside the card instead of widening it.
    final fence = find.text(
      'a very long code line that must scroll horizontally instead of '
      'overflowing the dialog',
    );
    expect(fence, findsOneWidget);
    final viewport = find.ancestor(
      of: fence,
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getSize(viewport.first).width, lessThanOrEqualTo(240));
    expect(
      tester
          .state<ScrollableState>(
            find.ancestor(of: fence, matching: find.byType(Scrollable)).first,
          )
          .position
          .axisDirection,
      AxisDirection.right,
    );
  });

  testWidgets('long unbroken links wrap instead of clipping', (tester) async {
    await _pump(
      tester,
      '**Full changelog:** '
      'https://github.com/Arteiimis/venera-lean/compare/v2026.12.0...v2026.12.1',
      width: 200,
    );

    expect(tester.takeException(), isNull);
    final paragraph = find.textContaining('Full changelog:');
    expect(tester.getSize(paragraph).width, lessThanOrEqualTo(200));
    expect(tester.getSize(paragraph).height, greaterThan(30));
  });
}
