import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/covered_scrim.dart';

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

class _RootProbe extends StatefulWidget {
  const _RootProbe();

  @override
  State<_RootProbe> createState() => _RootProbeState();
}

class _RootProbeState extends State<_RootProbe> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        key: const ValueKey('root-probe'),
        onPressed: () => setState(() => count++),
        child: Text('root-$count'),
      ),
    );
  }
}

class _DetailProbe extends StatefulWidget {
  const _DetailProbe(this.label);

  final String label;

  @override
  State<_DetailProbe> createState() => _DetailProbeState();
}

class _DetailProbeState extends State<_DetailProbe> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        key: const ValueKey('detail-probe'),
        onPressed: () => setState(() => count++),
        child: Text('${widget.label}-$count'),
      ),
    );
  }
}

double _backgroundDx(WidgetTester tester) {
  final translation = find.descendant(
    of: find.byKey(const ValueKey('adaptive-background')),
    matching: find.byType(FractionalTranslation),
  );
  return tester.widget<FractionalTranslation>(translation).translation.dx;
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

double _entryScrimOf(WidgetTester tester, String key) {
  final entry = find.byKey(ValueKey('adaptive-detail-$key'));
  final scrim = find.descendant(of: entry, matching: find.byType(CoveredScrim));
  expect(scrim, findsOneWidget);
  return tester.widget<CoveredScrim>(scrim).progress.value;
}

double _backgroundScrimOf(WidgetTester tester) {
  final background = find.byKey(const ValueKey('adaptive-background'));
  final scrim = find.descendant(
    of: background,
    matching: find.byType(CoveredScrim),
  );
  expect(scrim, findsOneWidget);
  return tester.widget<CoveredScrim>(scrim).progress.value;
}

void _expectNoEntryScrim(WidgetTester tester, String key) {
  expect(
    find.descendant(
      of: find.byKey(ValueKey('adaptive-detail-$key')),
      matching: find.byType(CoveredScrim),
    ),
    findsNothing,
  );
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
    _expectNoEntryScrim(tester, 'a');
    _expectNoEntryScrim(tester, 'b');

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
    _expectNoEntryScrim(tester, 'a');
    _expectNoEntryScrim(tester, 'b');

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

  testWidgets('compact master shifts with parallax under a pushed detail', (
    tester,
  ) async {
    Widget scaffold(List<String> keys) {
      return MaterialApp(
        home: AdaptivePaneScaffold(
          inline: false,
          compactRoot: const Center(child: Text('master-root')),
          inlineMaster: const SizedBox(),
          details: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Center(child: Text('detail-$key')),
              ),
          ],
        ),
      );
    }

    double backgroundDx() => _backgroundDx(tester);

    await tester.pumpWidget(scaffold(const []));
    await tester.pumpAndSettle();
    await tester.pumpWidget(scaffold(const ['a']));
    await tester.pump();
    expect(backgroundDx(), 0);

    await tester.pump(const Duration(milliseconds: 150));
    expect(backgroundDx(), lessThan(0));
    expect(backgroundDx(), greaterThan(-0.4));

    await tester.pumpAndSettle();
    expect(backgroundDx(), closeTo(-0.4, 0.0001));

    await tester.pumpWidget(scaffold(const []));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(backgroundDx(), lessThan(0));
    await tester.pumpAndSettle();
    expect(backgroundDx(), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact master scrim follows detail push and pop', (
    tester,
  ) async {
    Widget scaffold(List<String> keys) {
      return MaterialApp(
        home: AdaptivePaneScaffold(
          inline: false,
          compactRoot: const Center(child: Text('master-root')),
          inlineMaster: const SizedBox(),
          details: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Center(child: Text('detail-$key')),
              ),
          ],
        ),
      );
    }

    await tester.pumpWidget(scaffold(const []));
    await tester.pumpAndSettle();
    expect(_backgroundScrimOf(tester), 0);

    await tester.pumpWidget(scaffold(const ['a']));
    await tester.pump();
    expect(_backgroundScrimOf(tester), 0);
    await tester.pump(const Duration(milliseconds: 150));
    final pushMid = _backgroundScrimOf(tester);
    expect(pushMid, greaterThan(0));
    expect(pushMid, lessThan(1));
    expect(_backgroundDx(tester), lessThan(0));
    final translation = find.descendant(
      of: find.byKey(const ValueKey('adaptive-background')),
      matching: find.byType(FractionalTranslation),
    );
    expect(
      find.descendant(of: translation, matching: find.byType(CoveredScrim)),
      findsOneWidget,
    );
    _expectNoEntryScrim(tester, 'a');
    await tester.pumpAndSettle();
    expect(_backgroundScrimOf(tester), 1);
    expect(_backgroundDx(tester), closeTo(-0.4, 0.0001));

    await tester.pumpWidget(scaffold(const []));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final popMid = _backgroundScrimOf(tester);
    expect(popMid, greaterThan(0));
    expect(popMid, lessThan(1));
    await tester.pumpAndSettle();
    expect(_backgroundScrimOf(tester), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline nested push darkens only the lower detail', (
    tester,
  ) async {
    await tester.pumpWidget(_stack(['a'], inline: true));
    await tester.pumpAndSettle();
    _expectNoEntryScrim(tester, 'a');

    await tester.pumpWidget(_stack(['a', 'b'], inline: true));
    await tester.pump();
    expect(_entryScrimOf(tester, 'a'), 0);
    _expectNoEntryScrim(tester, 'b');

    await tester.pump(const Duration(milliseconds: 150));
    final pushMid = _entryScrimOf(tester, 'a');
    expect(pushMid, greaterThan(0));
    expect(pushMid, lessThan(1));
    _expectNoEntryScrim(tester, 'b');
    final translation = find.descendant(
      of: find.byKey(const ValueKey('adaptive-detail-a')),
      matching: find.byType(FractionalTranslation),
    );
    expect(
      find.descendant(of: translation, matching: find.byType(CoveredScrim)),
      findsOneWidget,
    );

    await tester.pumpAndSettle();
    expect(_entryScrimOf(tester, 'a'), 1);
    _expectNoEntryScrim(tester, 'b');

    await tester.pumpWidget(_stack(['a'], inline: true));
    await tester.pump();
    expect(_entryScrimOf(tester, 'a'), 1);
    await tester.pump(const Duration(milliseconds: 150));
    final popMid = _entryScrimOf(tester, 'a');
    expect(popMid, greaterThan(0));
    expect(popMid, lessThan(1));
    _expectNoEntryScrim(tester, 'b');
    await tester.pumpAndSettle();
    _expectNoEntryScrim(tester, 'a');
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline stack background is not scrimmed', (tester) async {
    Widget stack(List<String> keys) {
      return MaterialApp(
        home: AdaptiveDetailStack(
          inline: true,
          background: const Offstage(
            offstage: true,
            child: ColoredBox(color: Colors.transparent),
          ),
          items: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Center(child: Text('detail-$key')),
              ),
          ],
          onBack: () {},
        ),
      );
    }

    await tester.pumpWidget(stack(const []));
    await tester.pumpAndSettle();
    await tester.pumpWidget(stack(const ['a']));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final scrim = find.descendant(
      of: find.byKey(const ValueKey('adaptive-background')),
      matching: find.byType(CoveredScrim),
    );
    expect(tester.widget<CoveredScrim>(scrim).progress.value, 0);
    await tester.pumpAndSettle();
    expect(tester.widget<CoveredScrim>(scrim).progress.value, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline detail keeps state when a parallax layer is added', (
    tester,
  ) async {
    Widget stack(List<String> keys) {
      return MaterialApp(
        home: AdaptiveDetailStack(
          inline: true,
          items: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => key == 'a'
                    ? const _DetailProbe('probe')
                    : Center(child: Text('detail-$key')),
              ),
          ],
          onBack: () {},
        ),
      );
    }

    await tester.pumpWidget(stack(const ['a']));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-probe')));
    await tester.pump();
    expect(find.text('probe-1'), findsOneWidget);
    final state = tester.state<_DetailProbeState>(find.byType(_DetailProbe));

    await tester.pumpWidget(stack(const ['a', 'b']));
    await tester.pumpAndSettle();
    expect(find.text('probe-1'), findsOneWidget);
    expect(identical(tester.state(find.byType(_DetailProbe)), state), isTrue);
    expect(_entryScrimOf(tester, 'a'), 1);

    await tester.pumpWidget(stack(const ['a']));
    await tester.pumpAndSettle();
    expect(find.text('probe-1'), findsOneWidget);
    expect(identical(tester.state(find.byType(_DetailProbe)), state), isTrue);
    _expectNoEntryScrim(tester, 'a');
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact fade replacement keeps entries un-scrimmed', (
    tester,
  ) async {
    Widget scaffold(List<String> keys) {
      return MaterialApp(
        home: AdaptivePaneScaffold(
          inline: false,
          compactRoot: const Center(child: Text('master-root')),
          inlineMaster: const SizedBox(),
          details: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Center(child: Text('detail-$key')),
              ),
          ],
        ),
      );
    }

    await tester.pumpWidget(scaffold(const ['a']));
    await tester.pumpAndSettle();
    expect(_backgroundScrimOf(tester), 1);
    _expectNoEntryScrim(tester, 'a');

    await tester.pumpWidget(scaffold(const ['b']));
    await tester.pump();
    expect(_fadeOpacityOf(tester, 'b'), 0);
    expect(_fadeOpacityOf(tester, 'a'), 1);
    _expectNoEntryScrim(tester, 'a');
    _expectNoEntryScrim(tester, 'b');

    await tester.pump(const Duration(milliseconds: 80));
    final mid = _fadeOpacityOf(tester, 'b');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    _expectNoEntryScrim(tester, 'a');
    _expectNoEntryScrim(tester, 'b');
    expect(_backgroundScrimOf(tester), 1);

    await tester.pumpAndSettle();
    _expectNoEntryScrim(tester, 'b');
    expect(find.byKey(const ValueKey('adaptive-detail-a')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline nested push only gives the top detail a back action', (
    tester,
  ) async {
    Widget stack(List<String> keys) {
      return MaterialApp(
        home: AdaptiveDetailStack(
          inline: true,
          items: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Builder(
                  builder: (context) {
                    final onBack = DetailPaneScope.maybeOf(context)?.onBack;
                    return Center(child: Text('back-$key-${onBack != null}'));
                  },
                ),
              ),
          ],
          onBack: () {},
        ),
      );
    }

    await tester.pumpWidget(stack(const ['a']));
    await tester.pumpAndSettle();
    expect(find.text('back-a-false'), findsOneWidget);

    await tester.pumpWidget(stack(const ['a', 'b']));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('back-a-false'), findsOneWidget);
    expect(find.text('back-b-true'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('back-a-false'), findsOneWidget);
    expect(find.text('back-b-true'), findsOneWidget);

    await tester.pumpWidget(stack(const ['a']));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('back-a-false'), findsOneWidget);
    expect(find.text('back-b-true'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('back-a-false'), findsOneWidget);
    expect(find.text('back-b-true'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pushing during master exit redirects parallax without jumping', (
    tester,
  ) async {
    Widget scaffold(List<String> keys) {
      return MaterialApp(
        home: AdaptivePaneScaffold(
          inline: false,
          compactRoot: const Center(child: Text('master-root')),
          inlineMaster: const SizedBox(),
          details: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Center(child: Text('detail-$key')),
              ),
          ],
        ),
      );
    }

    await tester.pumpWidget(scaffold(const []));
    await tester.pumpAndSettle();

    await tester.pumpWidget(scaffold(const ['a']));
    await tester.pumpAndSettle();
    expect(_backgroundDx(tester), closeTo(-0.4, 0.0001));

    await tester.pumpWidget(scaffold(const []));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final mid = _backgroundDx(tester);
    expect(mid, greaterThan(-0.4));
    expect(mid, lessThan(0));

    await tester.pumpWidget(scaffold(const ['b']));
    await tester.pump();
    expect(_backgroundDx(tester), closeTo(mid, 0.0001));

    await tester.pump(const Duration(milliseconds: 150));
    expect(_backgroundDx(tester), lessThan(mid));
    await tester.pumpAndSettle();
    expect(_backgroundDx(tester), closeTo(-0.4, 0.0001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact master keeps state across pushes and layout changes', (
    tester,
  ) async {
    Widget scaffold({required bool inline, required List<String> keys}) {
      return MaterialApp(
        home: AdaptivePaneScaffold(
          inline: inline,
          compactRoot: const _RootProbe(),
          inlineMaster: const SizedBox(),
          details: [
            for (final key in keys)
              AdaptiveDetailItem(
                key: key,
                builder: (context) => Center(child: Text('detail-$key')),
              ),
          ],
        ),
      );
    }

    await tester.pumpWidget(scaffold(inline: false, keys: const []));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('root-probe')));
    await tester.pump();
    expect(find.text('root-1'), findsOneWidget);

    final state = tester.state<_RootProbeState>(find.byType(_RootProbe));

    await tester.pumpWidget(scaffold(inline: false, keys: const ['a']));
    await tester.pumpAndSettle();
    expect(
      identical(
        tester.state(find.byType(_RootProbe, skipOffstage: false)),
        state,
      ),
      isTrue,
    );

    await tester.pumpWidget(scaffold(inline: true, keys: const ['a']));
    await tester.pumpAndSettle();
    expect(
      identical(
        tester.state(find.byType(_RootProbe, skipOffstage: false)),
        state,
      ),
      isTrue,
    );

    await tester.pumpWidget(scaffold(inline: false, keys: const ['a']));
    await tester.pumpAndSettle();
    expect(
      identical(
        tester.state(find.byType(_RootProbe, skipOffstage: false)),
        state,
      ),
      isTrue,
    );

    await tester.pumpWidget(scaffold(inline: false, keys: const []));
    await tester.pumpAndSettle();
    expect(find.text('root-1'), findsOneWidget);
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
