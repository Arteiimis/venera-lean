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

void main() {
  for (final inline in [true, false]) {
    testWidgets(
      '${inline ? 'inline' : 'compact'} detail pushes slide horizontally',
      (tester) async {
        await tester.pumpWidget(_stack(['a'], inline: inline));
        await tester.pumpAndSettle();

        await tester.pumpWidget(_stack(['a', 'b'], inline: inline));
        await tester.pump();
        expect(_translationOf(tester, 'b'), 1);

        await tester.pump(const Duration(milliseconds: 150));
        final mid = _translationOf(tester, 'b');
        expect(mid, greaterThan(0));
        expect(mid, lessThan(1));

        await tester.pumpAndSettle();
        expect(_translationOf(tester, 'b'), 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '${inline ? 'inline' : 'compact'} detail replacement slides over the old page',
      (tester) async {
        await tester.pumpWidget(_stack(['a'], inline: inline));
        await tester.pumpAndSettle();

        await tester.pumpWidget(_stack(['b'], inline: inline));
        await tester.pump();
        final start = _translationOf(tester, 'b');
        expect(start, 1);
        expect(_translationOf(tester, 'a'), 0);

        await tester.pump(const Duration(milliseconds: 150));
        final mid = _translationOf(tester, 'b');
        expect(mid, greaterThan(0));
        expect(mid, lessThan(start));
        expect(_translationOf(tester, 'a'), lessThan(0));

        await tester.pumpAndSettle();
        expect(_translationOf(tester, 'b'), 0);
        expect(find.byKey(const ValueKey('adaptive-detail-a')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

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
