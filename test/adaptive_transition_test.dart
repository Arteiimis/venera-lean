import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

Widget _stack(List<String> keys, {required bool inline}) {
  return MaterialApp(
    home: Scaffold(
      body: AdaptiveDetailStack(
        inline: inline,
        items: [
          for (final key in keys)
            AdaptiveDetailItem(
              key: key,
              builder: (context) => Center(child: Text('detail-$key')),
            ),
        ],
        onBack: () {},
      ),
    ),
  );
}

double _translationOf(WidgetTester tester, String key) {
  final entry = find.byKey(ValueKey('adaptive-detail-$key'));
  final translation = find.descendant(
    of: entry,
    matching: find.byType(FractionalTranslation),
  );
  expect(translation, findsOneWidget);
  return tester.widget<FractionalTranslation>(translation).translation.dx;
}

double _fadeOpacityOf(WidgetTester tester, String key) {
  final entry = find.byKey(ValueKey('adaptive-detail-$key'));
  final fade = find.descendant(
    of: entry,
    matching: find.byType(FadeTransition),
  );
  expect(fade, findsOneWidget);
  return tester.widget<FadeTransition>(fade).opacity.value;
}

List<String> _paintOrder(WidgetTester tester) {
  final clip = find.byKey(const ValueKey('adaptive-detail-clip'));
  final stack = find.descendant(of: clip, matching: find.byType(Stack)).first;
  return [
    for (final positioned in tester.widgetList<Positioned>(
      find.descendant(of: stack, matching: find.byType(Positioned)),
    ))
      (positioned.key! as ValueKey<String>).value.replaceFirst(
        'adaptive-detail-',
        '',
      ),
  ];
}

void main() {
  testWidgets('compact detail push slides in horizontally', (tester) async {
    await tester.pumpWidget(_stack(['a'], inline: false));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['a', 'b'], inline: false));
    await tester.pump();
    expect(_translationOf(tester, 'b'), 1);

    await tester.pump(const Duration(milliseconds: 150));
    final mid = _translationOf(tester, 'b');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));

    await tester.pumpAndSettle();
    expect(_translationOf(tester, 'b'), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact detail replacement fades without horizontal shift', (
    tester,
  ) async {
    await tester.pumpWidget(_stack(['a'], inline: false));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['b'], inline: false));
    await tester.pump();
    expect(_fadeOpacityOf(tester, 'b'), 0);
    expect(_translationOf(tester, 'b'), 0);
    expect(_translationOf(tester, 'a'), 0);

    await tester.pump(const Duration(milliseconds: 80));
    final mid = _fadeOpacityOf(tester, 'b');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    expect(_translationOf(tester, 'a'), 0);

    await tester.pumpAndSettle();
    expect(_fadeOpacityOf(tester, 'b'), 1);
    expect(find.byKey(const ValueKey('adaptive-detail-a')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline nested push still slides over the old detail', (
    tester,
  ) async {
    await tester.pumpWidget(_stack(['a'], inline: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['a', 'b'], inline: true));
    await tester.pump();
    expect(_translationOf(tester, 'b'), 1);
    expect(_translationOf(tester, 'a'), 0);

    await tester.pump(const Duration(milliseconds: 150));
    final mid = _translationOf(tester, 'b');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    expect(_translationOf(tester, 'a'), lessThan(0));

    await tester.pumpAndSettle();
    expect(_translationOf(tester, 'b'), 0);
    expect(find.byKey(const ValueKey('adaptive-detail-a')), findsOneWidget);

    await tester.pumpWidget(_stack(['a'], inline: true));
    await tester.pump();
    expect(_translationOf(tester, 'b'), 0);

    await tester.pump(const Duration(milliseconds: 150));
    expect(_translationOf(tester, 'b'), greaterThan(0));
    expect(_translationOf(tester, 'a'), lessThan(0));

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('adaptive-detail-b')), findsNothing);
    expect(_translationOf(tester, 'a'), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline sibling replacement fades without horizontal shift', (
    tester,
  ) async {
    await tester.pumpWidget(_stack(['a'], inline: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['b'], inline: true));
    await tester.pump();
    expect(_fadeOpacityOf(tester, 'b'), 0);
    expect(_fadeOpacityOf(tester, 'a'), 1);
    expect(_translationOf(tester, 'b'), 0);
    expect(_translationOf(tester, 'a'), 0);

    await tester.pump(const Duration(milliseconds: 80));
    final mid = _fadeOpacityOf(tester, 'b');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    expect(_fadeOpacityOf(tester, 'a'), 1);
    expect(_translationOf(tester, 'b'), 0);

    await tester.pumpAndSettle();
    expect(_fadeOpacityOf(tester, 'b'), 1);
    expect(find.byKey(const ValueKey('adaptive-detail-a')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline reset to another branch fades', (tester) async {
    await tester.pumpWidget(_stack(['a', 'b'], inline: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['c'], inline: true));
    await tester.pump();
    expect(_paintOrder(tester), ['a', 'b', 'c']);
    expect(_fadeOpacityOf(tester, 'c'), 0);
    expect(_translationOf(tester, 'c'), 0);

    await tester.pump(const Duration(milliseconds: 80));
    final mid = _fadeOpacityOf(tester, 'c');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));

    await tester.pumpAndSettle();
    expect(_fadeOpacityOf(tester, 'c'), 1);
    expect(find.byKey(const ValueKey('adaptive-detail-a')), findsNothing);
    expect(find.byKey(const ValueKey('adaptive-detail-b')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline nested sibling replacement fades over old top detail', (
    tester,
  ) async {
    await tester.pumpWidget(_stack(['a', 'b'], inline: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['a', 'c'], inline: true));
    await tester.pump();
    expect(_paintOrder(tester), ['a', 'b', 'c']);
    expect(_fadeOpacityOf(tester, 'c'), 0);
    expect(_fadeOpacityOf(tester, 'b'), 1);

    await tester.pump(const Duration(milliseconds: 80));
    expect(_fadeOpacityOf(tester, 'c'), greaterThan(0));
    expect(_fadeOpacityOf(tester, 'c'), lessThan(1));

    await tester.pumpAndSettle();
    expect(_paintOrder(tester), ['a', 'c']);
    expect(find.byKey(const ValueKey('adaptive-detail-b')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slide after a replacement restores parallax', (tester) async {
    await tester.pumpWidget(_stack(['a'], inline: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['b'], inline: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_stack(['b', 'c'], inline: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(_translationOf(tester, 'b'), lessThan(0));
    expect(_translationOf(tester, 'c'), greaterThan(0));
    expect(_translationOf(tester, 'c'), lessThan(1));

    await tester.pumpAndSettle();
    expect(_translationOf(tester, 'c'), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden panes and inactive details exclude focus', (
    tester,
  ) async {
    Widget button(String key) =>
        TextButton(key: ValueKey(key), onPressed: () {}, child: Text(key));

    await tester.pumpWidget(
      MaterialApp(
        home: AdaptivePaneScaffold(
          inline: true,
          compactRoot: button('hidden-root'),
          inlineMaster: button('master'),
          details: [
            AdaptiveDetailItem(key: 'a', builder: (_) => button('detail-a')),
            AdaptiveDetailItem(key: 'b', builder: (_) => button('detail-b')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    bool excluded(String key) {
      final focus = find.ancestor(
        of: find.byKey(ValueKey(key), skipOffstage: false),
        matching: find.byType(ExcludeFocus, skipOffstage: false),
      );
      return focus.evaluate().any(
        (element) => (element.widget as ExcludeFocus).excluding,
      );
    }

    expect(excluded('hidden-root'), isTrue);
    expect(excluded('master'), isFalse);
    expect(excluded('detail-a'), isTrue);
    expect(excluded('detail-b'), isFalse);
    expect(tester.takeException(), isNull);
  });
}
