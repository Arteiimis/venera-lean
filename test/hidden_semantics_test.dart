import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

Widget _shell({required Widget Function(int index) pageBuilder}) {
  return MaterialApp(
    home: Scaffold(
      body: NaviPane(
        observer: NaviObserver(),
        navigatorKey: GlobalKey<NavigatorState>(),
        paneItems: [
          PaneItemEntry(
            label: 'Home',
            icon: Icons.home_outlined,
            activeIcon: Icons.home,
          ),
          PaneItemEntry(
            label: 'Star',
            icon: Icons.star_outline,
            activeIcon: Icons.star,
          ),
        ],
        paneActions: const [],
        pageBuilder: pageBuilder,
      ),
    ),
  );
}

bool _hasSemanticsLabel(String label) =>
    find.semantics.byLabel(label).evaluate().isNotEmpty;

void main() {
  testWidgets('outgoing shell page leaves the semantics tree while fading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _shell(
        pageBuilder: (index) =>
            Center(child: Text('page-$index', key: ValueKey('page-$index'))),
      ),
    );
    await tester.pump();
    expect(_hasSemanticsLabel('page-0'), isTrue);
    expect(_hasSemanticsLabel('page-1'), isFalse);

    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('page-0'), findsOneWidget);
    expect(_hasSemanticsLabel('page-0'), isFalse);
    expect(_hasSemanticsLabel('page-1'), isTrue);

    await tester.pumpAndSettle();
    expect(_hasSemanticsLabel('page-0'), isFalse);
    expect(_hasSemanticsLabel('page-1'), isTrue);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hidden adaptive panes and inactive details exclude semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: AdaptivePaneScaffold(
          inline: true,
          compactRoot: const Center(child: Text('compact-root')),
          inlineMaster: const Center(child: Text('master')),
          details: [
            AdaptiveDetailItem(
              key: 'a',
              builder: (_) => const Center(child: Text('detail-a')),
            ),
            AdaptiveDetailItem(
              key: 'b',
              builder: (_) => const Center(child: Text('detail-b')),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_hasSemanticsLabel('compact-root'), isFalse);
    expect(_hasSemanticsLabel('master'), isTrue);
    expect(_hasSemanticsLabel('detail-a'), isFalse);
    expect(_hasSemanticsLabel('detail-b'), isTrue);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });
}
