import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/context.dart';

import 'support/appdata_scope.dart';

class _CounterPage extends StatefulWidget {
  const _CounterPage(this.label);

  final String label;

  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.label),
          Text('count $count'),
          TextButton(
            onPressed: () => setState(() => count++),
            child: const Text('increment'),
          ),
        ],
      ),
    );
  }
}

class _HeaderOverrideProbe extends StatefulWidget {
  const _HeaderOverrideProbe();

  @override
  State<_HeaderOverrideProbe> createState() => _HeaderOverrideProbeState();
}

class _HeaderOverrideProbeState extends State<_HeaderOverrideProbe> {
  bool active = false;

  @override
  Widget build(BuildContext context) {
    return ShellHeaderOverride(
      active: active,
      child: Center(
        child: TextButton(
          onPressed: () => setState(() => active = !active),
          child: const Text('toggle header'),
        ),
      ),
    );
  }
}

Widget _shell({
  required Widget Function(int index) pageBuilder,
  int pageCount = 3,
  int actionCount = 2,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  return MaterialApp(
    home: Scaffold(
      body: NaviPane(
        observer: NaviObserver(),
        navigatorKey: navigatorKey ?? GlobalKey<NavigatorState>(),
        paneItems: [
          for (var i = 0; i < pageCount; i++)
            PaneItemEntry(
              label: 'Page $i',
              icon: Icons.circle_outlined,
              activeIcon: Icons.circle,
            ),
        ],
        paneActions: [
          for (var i = 0; i < actionCount; i++)
            PaneActionEntry(
              label: 'Action $i',
              icon: Icons.settings,
              onTap: () {},
            ),
        ],
        pageBuilder: pageBuilder,
      ),
    ),
  );
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'starts directly in expanded mode without an entrance animation',
    (tester) async {
      _setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        _shell(pageBuilder: (i) => _CounterPage('page-$i')),
      );

      final rail = find.byKey(const ValueKey('shell-side-rail'));
      expect(rail, findsOneWidget);
      expect(tester.getSize(rail).width, 224);
      expect(find.text('Page 0'), findsOneWidget);
      expect(find.byKey(const ValueKey('shell-top-bar')), findsNothing);
      expect(find.byKey(const ValueKey('shell-bottom-bar')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, mode) in [
    (360.0, ShellMode.compact),
    (599.0, ShellMode.compact),
    (600.0, ShellMode.rail),
    (719.0, ShellMode.rail),
    (1299.0, ShellMode.rail),
    (1300.0, ShellMode.expanded),
    (1920.0, ShellMode.expanded),
  ]) {
    testWidgets('resolves shell mode $mode at width $width', (tester) async {
      _setSize(tester, Size(width, 900));
      await tester.pumpWidget(
        _shell(pageBuilder: (i) => _CounterPage('page-$i')),
      );

      final rail = find.byKey(const ValueKey('shell-side-rail'));
      final top = find.byKey(const ValueKey('shell-top-bar'));
      final bottom = find.byKey(const ValueKey('shell-bottom-bar'));
      switch (mode) {
        case ShellMode.compact:
          expect(rail, findsNothing);
          expect(top, findsOneWidget);
          expect(tester.getSize(top).height, 52);
          expect(bottom, findsOneWidget);
          expect(tester.getSize(bottom).height, 58);
        case ShellMode.rail:
          expect(tester.getSize(rail).width, 72);
          expect(find.text('Page 0'), findsNothing);
          expect(top, findsNothing);
          expect(bottom, findsNothing);
        case ShellMode.expanded:
          expect(tester.getSize(rail).width, 224);
          expect(find.text('Page 0'), findsOneWidget);
          expect(top, findsNothing);
          expect(bottom, findsNothing);
      }
      expect(find.text('page-0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('shell mode switches instantly and keep page state', (
    tester,
  ) async {
    _setSize(tester, const Size(1400, 900));
    await tester.pumpWidget(
      _shell(pageBuilder: (i) => _CounterPage('page-$i')),
    );
    await tester.tap(find.text('increment'));
    await tester.pump();
    expect(find.text('count 1'), findsOneWidget);

    tester.view.physicalSize = const Size(700, 900);
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('shell-side-rail'))).width,
      72,
    );
    expect(find.text('count 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-bottom-bar')), findsNothing);

    tester.view.physicalSize = const Size(360, 900);
    await tester.pump();
    expect(find.byKey(const ValueKey('shell-side-rail')), findsNothing);
    expect(find.text('count 1'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('shell-top-bar'))).height,
      52,
    );
    expect(find.byKey(const ValueKey('shell-bottom-bar')), findsOneWidget);

    tester.view.physicalSize = const Size(1400, 900);
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('shell-side-rail'))).width,
      224,
    );
    expect(find.text('count 1'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shell expansion and compaction use hysteresis bands', (
    tester,
  ) async {
    _setSize(tester, const Size(1320, 900));
    await tester.pumpWidget(
      _shell(pageBuilder: (i) => _CounterPage('page-$i')),
    );
    final rail = find.byKey(const ValueKey('shell-side-rail'));
    expect(tester.getSize(rail).width, 224);

    tester.view.physicalSize = const Size(1290, 900);
    await tester.pump();
    expect(tester.getSize(rail).width, 224);

    tester.view.physicalSize = const Size(1270, 900);
    await tester.pump();
    expect(tester.getSize(rail).width, 72);

    tester.view.physicalSize = const Size(1290, 900);
    await tester.pump();
    expect(tester.getSize(rail).width, 72);

    tester.view.physicalSize = const Size(1300, 900);
    await tester.pump();
    expect(tester.getSize(rail).width, 224);

    await tester.pumpWidget(
      _shell(pageBuilder: (i) => _CounterPage('page-$i')),
    );
    tester.view.physicalSize = const Size(620, 900);
    await tester.pump();
    expect(tester.getSize(rail).width, 72);

    tester.view.physicalSize = const Size(585, 900);
    await tester.pump();
    expect(rail, findsOneWidget);

    tester.view.physicalSize = const Size(570, 900);
    await tester.pump();
    expect(rail, findsNothing);

    tester.view.physicalSize = const Size(595, 900);
    await tester.pump();
    expect(rail, findsNothing);

    tester.view.physicalSize = const Size(600, 900);
    await tester.pump();
    expect(tester.getSize(rail).width, 72);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expanded sidebar collapses to an icon rail and expands again', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    try {
      _setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        _shell(pageBuilder: (i) => _CounterPage('page-$i')),
      );
      await tester.pump();
      final rail = find.byKey(const ValueKey('shell-side-rail'));
      final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));
      expect(tester.getSize(rail).width, 224);
      expect(find.text('Page 0'), findsOneWidget);
      expect(toggle, findsOneWidget);
      expect(find.byTooltip('Collapse sidebar'), findsOneWidget);

      await tester.tap(find.text('increment'));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
      final pageState = tester.state(find.byType(_CounterPage));

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.getSize(rail).width, 72);
      expect(find.text('Page 0'), findsNothing);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      expect(find.byTooltip('Collapse sidebar'), findsNothing);
      expect(find.text('count 1'), findsOneWidget);
      expect(tester.state(find.byType(_CounterPage)), same(pageState));
      expect(appdata.settings[Appdata.mainSidebarCollapsedSettingKey], isTrue);

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.getSize(rail).width, 224);
      expect(find.text('Page 0'), findsOneWidget);
      expect(find.byTooltip('Collapse sidebar'), findsOneWidget);
      expect(find.byTooltip('Expand sidebar'), findsNothing);
      expect(tester.state(find.byType(_CounterPage)), same(pageState));
      expect(appdata.settings[Appdata.mainSidebarCollapsedSettingKey], isFalse);
      expect(tester.takeException(), isNull);
    } finally {
      await scope.restore(tester);
    }
  });

  testWidgets('persisted collapsed sidebar starts as an icon rail', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    try {
      appdata.settings[Appdata.mainSidebarCollapsedSettingKey] = true;
      _setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        _shell(pageBuilder: (i) => _CounterPage('page-$i')),
      );
      await tester.pump();
      final rail = find.byKey(const ValueKey('shell-side-rail'));
      expect(tester.getSize(rail).width, 72);
      expect(find.text('Page 0'), findsNothing);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      expect(find.byTooltip('Collapse sidebar'), findsNothing);
      expect(find.text('page-0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await scope.restore(tester);
    }
  });

  testWidgets('collapsed sidebar stays folded across rail and expanded', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    try {
      appdata.settings[Appdata.mainSidebarCollapsedSettingKey] = true;
      _setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        _shell(pageBuilder: (i) => _CounterPage('page-$i')),
      );
      await tester.pump();
      final rail = find.byKey(const ValueKey('shell-side-rail'));
      final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));
      expect(tester.getSize(rail).width, 72);
      expect(toggle, findsOneWidget);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);

      tester.view.physicalSize = const Size(1270, 900);
      await tester.pump();
      expect(tester.getSize(rail).width, 72);
      expect(toggle, findsNothing);
      expect(find.text('Page 0'), findsNothing);

      tester.view.physicalSize = const Size(1290, 900);
      await tester.pump();
      expect(tester.getSize(rail).width, 72);
      expect(toggle, findsNothing);

      tester.view.physicalSize = const Size(1300, 900);
      await tester.pump();
      expect(tester.getSize(rail).width, 72);
      expect(toggle, findsOneWidget);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      expect(find.text('Page 0'), findsNothing);
      expect(find.text('page-0'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.getSize(rail).width, 224);
      expect(find.text('Page 0'), findsOneWidget);
      expect(find.text('page-0'), findsOneWidget);
      expect(appdata.settings[Appdata.mainSidebarCollapsedSettingKey], isFalse);
      expect(tester.takeException(), isNull);
    } finally {
      await scope.restore(tester);
    }
  });

  testWidgets('rail and compact shells never show the sidebar toggle', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    try {
      appdata.settings[Appdata.mainSidebarCollapsedSettingKey] = true;
      _setSize(tester, const Size(900, 900));
      await tester.pumpWidget(
        _shell(pageBuilder: (i) => _CounterPage('page-$i')),
      );
      await tester.pump();
      final rail = find.byKey(const ValueKey('shell-side-rail'));
      expect(tester.getSize(rail).width, 72);
      expect(find.byKey(const ValueKey('shell-sidebar-toggle')), findsNothing);
      expect(find.text('Page 0'), findsNothing);

      tester.view.physicalSize = const Size(400, 900);
      await tester.pump();
      expect(rail, findsNothing);
      expect(find.byKey(const ValueKey('shell-sidebar-toggle')), findsNothing);
      expect(find.text('Page 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await scope.restore(tester);
    }
  });

  testWidgets('folded rail scrolls on short viewports with large text', (
    tester,
  ) async {
    _setSize(tester, const Size(900, 300));
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: _shell(
          pageCount: 5,
          actionCount: 3,
          pageBuilder: (i) => _CounterPage('page-$i'),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('shell-side-rail')), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion switches pages without a pending transition', (
    tester,
  ) async {
    _setSize(tester, const Size(360, 900));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: NaviPane(
            observer: NaviObserver(),
            navigatorKey: GlobalKey<NavigatorState>(),
            paneItems: [
              for (var i = 0; i < 2; i++)
                PaneItemEntry(
                  label: 'Page $i',
                  icon: Icons.circle_outlined,
                  activeIcon: Icons.circle,
                ),
            ],
            paneActions: const [],
            pageBuilder: (i) => _CounterPage('page-$i'),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.circle_outlined).last);
    await tester.pump();
    expect(find.text('page-1'), findsOneWidget);
    expect(find.text('page-0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in-page header override hides and restores the shell top bar', (
    tester,
  ) async {
    _setSize(tester, const Size(360, 900));
    await tester.pumpWidget(
      _shell(pageBuilder: (_) => const _HeaderOverrideProbe()),
    );
    expect(find.byKey(const ValueKey('shell-top-bar')), findsOneWidget);

    await tester.tap(find.text('toggle header'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('shell-top-bar')), findsNothing);
    expect(find.text('toggle header'), findsOneWidget);

    await tester.tap(find.text('toggle header'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('shell-top-bar')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pushed inner route uses shell content size and covers top bar', (
    tester,
  ) async {
    _setSize(tester, const Size(360, 900));
    await tester.pumpWidget(_shell(pageBuilder: (_) => const _OpenRoutePage()));
    expect(find.byKey(const ValueKey('shell-top-bar')), findsOneWidget);
    await tester.tap(find.text('open route'));
    await tester.pumpAndSettle();
    expect(find.text('Inner route'), findsOneWidget);
    expect(find.text('size-compact'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('shell-top-bar')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('overlay routes honor MediaQuery reduced motion', (tester) async {
    final observer = _DurationObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () =>
                      showSideBar(context, const Text('sidebar body')),
                  child: const Text('open sidebar'),
                ),
                TextButton(
                  onPressed: () =>
                      showPopUpWidget(context, const Text('popup body')),
                  child: const Text('open popup'),
                ),
                TextButton(
                  onPressed: () => showMenuX(context, Offset.zero, [
                    MenuEntry(text: 'item', onClick: () {}),
                  ]),
                  child: const Text('open menu'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open sidebar'));
    await tester.pumpAndSettle();
    expect(observer.durations.last, Duration.zero);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open popup'));
    await tester.pumpAndSettle();
    expect(observer.durations.last, Duration.zero);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();
    expect(observer.durations.last, Duration.zero);
    expect(tester.takeException(), isNull);
  });
}

class _ContentSizePage extends StatelessWidget {
  const _ContentSizePage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inner route')),
      body: Builder(
        builder: (context) =>
            Center(child: Text('size-${context.contentSize.name}')),
      ),
    );
  }
}

class _OpenRoutePage extends StatelessWidget {
  const _OpenRoutePage();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => context.to(() => const _ContentSizePage()),
          child: const Text('open route'),
        ),
      ),
    );
  }
}

class _DurationObserver extends NavigatorObserver {
  final durations = <Duration>[];

  @override
  void didPush(Route route, Route? previousRoute) {
    if (route is TransitionRoute) durations.add(route.transitionDuration);
    super.didPush(route, previousRoute);
  }
}
