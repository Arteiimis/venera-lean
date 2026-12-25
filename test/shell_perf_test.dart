import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/settings/settings_page.dart';

import 'support/appdata_scope.dart';
import 'support/favorites_test_harness.dart';
import 'support/test_translations.dart';

const _pageIcons = [
  (Icons.home_outlined, Icons.home),
  (Icons.star_outline, Icons.star),
  (Icons.explore_outlined, Icons.explore),
];

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _ProbePage extends StatefulWidget {
  const _ProbePage({required this.label, this.onBuild});

  final String label;
  final VoidCallback? onBuild;

  @override
  State<_ProbePage> createState() => _ProbePageState();
}

class _ProbePageState extends State<_ProbePage> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    widget.onBuild?.call();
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

class _ScrollProbePage extends StatefulWidget {
  const _ScrollProbePage();

  @override
  State<_ScrollProbePage> createState() => _ScrollProbePageState();
}

class _ScrollProbePageState extends State<_ScrollProbePage> {
  final controller = ScrollController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      itemCount: 100,
      itemBuilder: (context, index) =>
          SizedBox(height: 40, child: Text('row-$index')),
    );
  }
}

Widget _shell({
  required Widget Function(int index) pageBuilder,
  int pageCount = 3,
  int initialPage = 0,
  GlobalKey<NavigatorState>? navigatorKey,
  NaviObserver? observer,
}) {
  return MaterialApp(
    home: Scaffold(
      body: NaviPane(
        initialPage: initialPage,
        observer: observer ?? NaviObserver(),
        navigatorKey: navigatorKey ?? GlobalKey<NavigatorState>(),
        paneItems: [
          for (var i = 0; i < pageCount; i++)
            PaneItemEntry(
              label: 'Page $i',
              icon: _pageIcons[i].$1,
              activeIcon: _pageIcons[i].$2,
            ),
        ],
        paneActions: const [],
        pageBuilder: pageBuilder,
      ),
    ),
  );
}

FadeTransition _slotFade(
  WidgetTester tester,
  int index, {
  bool skipOffstage = true,
}) {
  return tester.widget<FadeTransition>(
    find.descendant(
      of: find.byKey(ValueKey('shell-page-$index'), skipOffstage: skipOffstage),
      matching: find.byType(FadeTransition, skipOffstage: skipOffstage),
    ),
  );
}

int _paddingBuilds = 0;
int _viewInsetsBuilds = 0;
int _sizeBuilds = 0;

class _PaddingProbe extends StatelessWidget {
  const _PaddingProbe();

  @override
  Widget build(BuildContext context) {
    _paddingBuilds++;
    return Text('padding:${context.padding.top}');
  }
}

class _ViewInsetsProbe extends StatelessWidget {
  const _ViewInsetsProbe();

  @override
  Widget build(BuildContext context) {
    _viewInsetsBuilds++;
    return Text('insets:${context.viewInsets.bottom}');
  }
}

class _SizeProbe extends StatelessWidget {
  const _SizeProbe();

  @override
  Widget build(BuildContext context) {
    _sizeBuilds++;
    return Text('size:${context.width.round()}x${context.height.round()}');
  }
}

class _MediaQueryHost extends StatefulWidget {
  const _MediaQueryHost({
    super.key,
    required this.initialData,
    required this.child,
  });

  final MediaQueryData initialData;
  final Widget child;

  @override
  State<_MediaQueryHost> createState() => _MediaQueryHostState();
}

class _MediaQueryHostState extends State<_MediaQueryHost> {
  late MediaQueryData data = widget.initialData;

  void update(MediaQueryData value) {
    setState(() => data = value);
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery(data: data, child: widget.child);
  }
}

class _ScopeProbe extends StatelessWidget {
  const _ScopeProbe({required this.onBuild});

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    final onBack = DetailPaneScope.maybeOf(context)?.onBack;
    return Text(onBack == null ? 'no-back' : 'has-back');
  }
}

class _ScopeHost extends StatefulWidget {
  const _ScopeHost({super.key});

  @override
  State<_ScopeHost> createState() => _ScopeHostState();
}

class _ScopeHostState extends State<_ScopeHost> {
  bool stable = true;
  int probeBuilds = 0;
  int backs = 0;

  late final VoidCallback _stableBack = _handleBack;

  void _handleBack() {
    backs++;
  }

  void rebuild({bool? useStable}) {
    setState(() {
      if (useStable != null) stable = useStable;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AdaptivePaneScaffold(
        inline: false,
        compactRoot: const SizedBox(),
        inlineMaster: const SizedBox(),
        details: [
          AdaptiveDetailItem(
            key: 'detail',
            builder: (_) => _ScopeProbe(onBuild: () => probeBuilds++),
          ),
        ],
        onDetailBack: stable
            ? _stableBack
            : () {
                backs++;
              },
      ),
    );
  }
}

class _SettingsHost extends StatefulWidget {
  const _SettingsHost({super.key});

  @override
  State<_SettingsHost> createState() => _SettingsHostState();
}

class _SettingsHostState extends State<_SettingsHost> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => SettingsPage();
}

class _FavoritesHost extends StatefulWidget {
  const _FavoritesHost({super.key});

  @override
  State<_FavoritesHost> createState() => _FavoritesHostState();
}

class _FavoritesHostState extends State<_FavoritesHost> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => Scaffold(body: FavoritesPage());
}

final _staticPageBuilds = <String, int>{};

class _StaticPage extends StatelessWidget {
  const _StaticPage(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    _staticPageBuilds[label] = (_staticPageBuilds[label] ?? 0) + 1;
    return Center(child: Text(label));
  }
}

class _ShellHost extends StatefulWidget {
  const _ShellHost({super.key});

  @override
  State<_ShellHost> createState() => _ShellHostState();
}

class _ShellHostState extends State<_ShellHost> {
  static const _pages = [_StaticPage('page-0'), _StaticPage('page-1')];

  final _navigatorKey = GlobalKey<NavigatorState>();
  final _observer = NaviObserver();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: NaviPane(
        initialPage: 0,
        observer: _observer,
        navigatorKey: _navigatorKey,
        paneItems: [
          for (var i = 0; i < 2; i++)
            PaneItemEntry(
              label: 'Page $i',
              icon: _pageIcons[i].$1,
              activeIcon: _pageIcons[i].$2,
            ),
        ],
        paneActions: const [],
        onPageChanged: (_) => setState(() {}),
        pageBuilder: (i) => _pages[i],
      ),
    );
  }
}

void main() {
  testWidgets('tabs mount lazily and retain page state across switches', (
    tester,
  ) async {
    _setSize(tester, const Size(400, 800));
    final builderCalls = <int>[];
    final pageBuilds = <int, int>{0: 0, 1: 0, 2: 0};

    await tester.pumpWidget(
      _shell(
        pageBuilder: (index) {
          builderCalls.add(index);
          return _ProbePage(
            label: 'page-$index',
            onBuild: () => pageBuilds[index] = pageBuilds[index]! + 1,
          );
        },
      ),
    );
    await tester.pump();

    expect(builderCalls, [0]);
    expect(find.text('page-1'), findsNothing);
    expect(find.text('page-2'), findsNothing);
    expect(pageBuilds[0], 1);

    await tester.tap(find.text('increment'));
    await tester.pump();
    expect(find.text('count 1'), findsOneWidget);
    final buildsBeforeLeaving = pageBuilds[0]!;

    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pumpAndSettle();
    expect(builderCalls, [0, 1]);
    expect(find.text('page-1'), findsOneWidget);
    expect(find.text('page-0'), findsNothing);
    expect(pageBuilds[1], 1);
    expect(pageBuilds[0], buildsBeforeLeaving);

    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.text('page-0'), findsOneWidget);
    expect(find.text('count 1'), findsOneWidget);
    expect(find.text('page-1'), findsNothing);
    expect(builderCalls, [0, 1]);
    expect(pageBuilds[0], buildsBeforeLeaving);
    expect(tester.takeException(), isNull);
  });

  testWidgets('root scroll position survives a tab round trip', (tester) async {
    _setSize(tester, const Size(400, 800));
    await tester.pumpWidget(
      _shell(
        pageBuilder: (index) => index == 0
            ? const _ScrollProbePage()
            : _ProbePage(label: 'page-$index'),
      ),
    );
    await tester.pump();
    final scrollState = tester.state<_ScrollProbePageState>(
      find.byType(_ScrollProbePage),
    );
    scrollState.controller.jumpTo(600);
    await tester.pump();
    expect(scrollState.controller.offset, 600);

    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();

    expect(
      tester.state<_ScrollProbePageState>(find.byType(_ScrollProbePage)),
      same(scrollState),
    );
    expect(scrollState.controller.offset, 600);
    expect(find.text('row-15'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tab switch fades current and outgoing then hides outgoing', (
    tester,
  ) async {
    _setSize(tester, const Size(400, 800));
    await tester.pumpWidget(
      _shell(pageBuilder: (index) => _ProbePage(label: 'page-$index')),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pump();
    expect(find.text('page-0'), findsOneWidget);
    expect(find.text('page-1'), findsOneWidget);
    expect(_slotFade(tester, 0).opacity.value, 1);
    expect(_slotFade(tester, 1).opacity.value, 0);

    await tester.pump(const Duration(milliseconds: 100));
    final outgoing = _slotFade(tester, 0).opacity.value;
    final incoming = _slotFade(tester, 1).opacity.value;
    expect(outgoing, greaterThan(0));
    expect(outgoing, lessThan(1));
    expect(incoming, greaterThan(0));
    expect(incoming, lessThan(1));
    expect(incoming, greaterThan(outgoing));

    await tester.pumpAndSettle();
    expect(find.text('page-0'), findsNothing);
    expect(find.text('page-1'), findsOneWidget);
    expect(_slotFade(tester, 1).opacity.value, 1);
    final outgoingSlot = find.byKey(
      const ValueKey('shell-page-0'),
      skipOffstage: false,
    );
    expect(
      tester
          .widget<Offstage>(
            find.byKey(const ValueKey('shell-page-0'), skipOffstage: false),
          )
          .offstage,
      isTrue,
    );
    expect(
      tester
          .widget<TickerMode>(
            find
                .descendant(
                  of: outgoingSlot,
                  matching: find.byType(TickerMode, skipOffstage: false),
                  skipOffstage: false,
                )
                .first,
          )
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<IgnorePointer>(
            find
                .descendant(
                  of: outgoingSlot,
                  matching: find.byType(IgnorePointer, skipOffstage: false),
                  skipOffstage: false,
                )
                .first,
          )
          .ignoring,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid tab switches leave only the final page visible', (
    tester,
  ) async {
    _setSize(tester, const Size(400, 800));
    await tester.pumpWidget(
      _shell(pageBuilder: (index) => _ProbePage(label: 'page-$index')),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('page-0'), findsOneWidget);
    expect(find.text('page-1'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pump();
    expect(find.text('page-0'), findsNothing);
    expect(find.text('page-1'), findsOneWidget);
    expect(find.text('page-2'), findsOneWidget);
    expect(find.text('page-0', skipOffstage: false), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('page-2'), findsOneWidget);
    expect(find.text('page-1'), findsNothing);
    expect(find.text('page-0'), findsNothing);
    expect(_slotFade(tester, 2).opacity.value, 1);
    expect(
      tester
          .widget<Offstage>(
            find.byKey(const ValueKey('shell-page-1'), skipOffstage: false),
          )
          .offstage,
      isTrue,
    );
    expect(
      tester
          .widget<Offstage>(
            find.byKey(const ValueKey('shell-page-0'), skipOffstage: false),
          )
          .offstage,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion swaps tabs without a pending transition', (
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
                  icon: _pageIcons[i].$1,
                  activeIcon: _pageIcons[i].$2,
                ),
            ],
            paneActions: const [],
            pageBuilder: (index) => _ProbePage(label: 'page-$index'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pump();
    expect(find.text('page-1'), findsOneWidget);
    expect(find.text('page-0'), findsNothing);
    expect(_slotFade(tester, 1).opacity.value, 1);
    expect(
      tester
          .widget<Offstage>(
            find.byKey(const ValueKey('shell-page-0'), skipOffstage: false),
          )
          .offstage,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('context.padding rebuilds only when padding changes', (
    tester,
  ) async {
    _paddingBuilds = 0;
    _viewInsetsBuilds = 0;
    _sizeBuilds = 0;
    final key = GlobalKey<_MediaQueryHostState>();
    final initial = const MediaQueryData(
      size: Size(400, 800),
      padding: EdgeInsets.only(top: 24),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: _MediaQueryHost(
          key: key,
          initialData: initial,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [_PaddingProbe(), _ViewInsetsProbe(), _SizeProbe()],
          ),
        ),
      ),
    );
    expect(_paddingBuilds, 1);
    expect(_viewInsetsBuilds, 1);
    expect(_sizeBuilds, 1);
    expect(find.text('padding:24.0'), findsOneWidget);
    _paddingBuilds = 0;
    _viewInsetsBuilds = 0;
    _sizeBuilds = 0;

    var data = key.currentState!.data;
    data = data.copyWith(textScaler: const TextScaler.linear(2));
    key.currentState!.update(data);
    await tester.pump();
    expect(_paddingBuilds, 0);
    expect(_viewInsetsBuilds, 0);
    expect(_sizeBuilds, 0);

    data = data.copyWith(viewInsets: const EdgeInsets.only(bottom: 200));
    key.currentState!.update(data);
    await tester.pump();
    expect(_paddingBuilds, 0);
    expect(_viewInsetsBuilds, 1);
    expect(_sizeBuilds, 0);
    expect(find.text('insets:200.0'), findsOneWidget);

    data = data.copyWith(padding: const EdgeInsets.only(top: 12));
    key.currentState!.update(data);
    await tester.pump();
    expect(_paddingBuilds, 1);
    expect(_viewInsetsBuilds, 1);
    expect(_sizeBuilds, 0);
    expect(find.text('padding:12.0'), findsOneWidget);

    data = data.copyWith(size: const Size(420, 800));
    key.currentState!.update(data);
    await tester.pump();
    expect(_paddingBuilds, 1);
    expect(_viewInsetsBuilds, 1);
    expect(_sizeBuilds, 1);
    expect(find.text('size:420x800'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ContentLayout skips builder within a breakpoint and rebuilds across',
    (tester) async {
      _setSize(tester, const Size(650, 800));
      var builds = 0;
      var layoutBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ContentLayout(
            builder: (context, size) {
              builds++;
              return LayoutBuilder(
                builder: (context, constraints) {
                  layoutBuilds++;
                  return Text(
                    'size-${size.name} width-${constraints.maxWidth.round()}',
                  );
                },
              );
            },
          ),
        ),
      );
      expect(builds, 1);
      expect(layoutBuilds, 1);
      expect(find.text('size-regular width-650'), findsOneWidget);

      tester.view.physicalSize = const Size(700, 800);
      await tester.pump();
      expect(builds, 1);
      expect(layoutBuilds, 2);
      expect(find.text('size-regular width-700'), findsOneWidget);

      tester.view.physicalSize = const Size(720, 800);
      await tester.pump();
      expect(builds, 2);
      expect(find.text('size-wide width-720'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ContentLayout rebuilds when its builder changes at the same width',
    (tester) async {
      _setSize(tester, const Size(650, 800));
      final value = ValueNotifier('a');
      addTearDown(value.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<String>(
            valueListenable: value,
            builder: (context, label, _) =>
                ContentLayout(builder: (context, size) => Text('value-$label')),
          ),
        ),
      );
      expect(find.text('value-a'), findsOneWidget);
      value.value = 'b';
      await tester.pump();
      expect(find.text('value-b'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'page widgets survive a parent rebuild with a fresh pageBuilder',
    (tester) async {
      _setSize(tester, const Size(400, 800));
      _staticPageBuilds.clear();
      final hostKey = GlobalKey<_ShellHostState>();
      await tester.pumpWidget(MaterialApp(home: _ShellHost(key: hostKey)));
      await tester.pump();
      expect(_staticPageBuilds['page-0'], 1);
      expect(_staticPageBuilds['page-1'], isNull);

      await tester.tap(find.byIcon(Icons.star_outline));
      await tester.pumpAndSettle();
      expect(find.text('page-1'), findsOneWidget);
      expect(_staticPageBuilds['page-0'], 1);
      expect(_staticPageBuilds['page-1'], 1);

      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(find.text('page-0'), findsOneWidget);
      expect(_staticPageBuilds['page-0'], 1);
      expect(_staticPageBuilds['page-1'], 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('AdaptiveWidthBuilder rebuilds only across breakpoint changes', (
    tester,
  ) async {
    _setSize(tester, const Size(800, 800));
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveWidthBuilder(
          builder: (context, inline) {
            builds++;
            return Text('inline-$inline size-${context.contentSize.name}');
          },
        ),
      ),
    );
    expect(builds, 1);
    expect(find.text('inline-true size-wide'), findsOneWidget);

    tester.view.physicalSize = const Size(750, 800);
    await tester.pump();
    expect(builds, 1);

    tester.view.physicalSize = const Size(690, 800);
    await tester.pump();
    expect(builds, 2);
    expect(find.text('inline-false size-regular'), findsOneWidget);

    tester.view.physicalSize = const Size(700, 800);
    await tester.pump();
    expect(builds, 2);

    tester.view.physicalSize = const Size(730, 800);
    await tester.pump();
    expect(builds, 3);
    expect(find.text('inline-true size-wide'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('NaviPane reuses shell subtree within a shell mode', (
    tester,
  ) async {
    _setSize(tester, const Size(1400, 900));
    final navigatorKey = GlobalKey<NavigatorState>();
    final observer = NaviObserver();
    var pageBuilds = 0;
    await tester.pumpWidget(
      _shell(
        navigatorKey: navigatorKey,
        observer: observer,
        pageBuilder: (index) => _ProbePage(
          label: 'page-$index',
          onBuild: () {
            if (index == 0) pageBuilds++;
          },
        ),
      ),
    );
    await tester.pump();
    final before = tester.widget<Navigator>(find.byKey(navigatorKey));
    final observers = before.observers;
    expect(observers, [observer]);
    expect(pageBuilds, 1);

    tester.view.physicalSize = const Size(1350, 900);
    await tester.pump();
    final sameMode = tester.widget<Navigator>(find.byKey(navigatorKey));
    expect(identical(sameMode, before), isTrue);
    expect(identical(sameMode.observers, observers), isTrue);
    expect(pageBuilds, 1);

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pump();
    final rail = tester.widget<Navigator>(find.byKey(navigatorKey));
    expect(identical(rail, before), isFalse);
    expect(identical(rail.observers, observers), isTrue);
    expect(pageBuilds, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('collapsing the sidebar keeps page state and navigator', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    try {
      _setSize(tester, const Size(1400, 900));
      final navigatorKey = GlobalKey<NavigatorState>();
      final observer = NaviObserver();
      var pageBuilds = 0;
      await tester.pumpWidget(
        _shell(
          navigatorKey: navigatorKey,
          observer: observer,
          pageBuilder: (index) => _ProbePage(
            label: 'page-$index',
            onBuild: () {
              if (index == 0) pageBuilds++;
            },
          ),
        ),
      );
      await tester.pump();
      final before = tester.widget<Navigator>(find.byKey(navigatorKey));
      await tester.tap(find.text('increment'));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
      final state = tester.state(find.byType(_ProbePage));
      final buildsBefore = pageBuilds;
      final rail = find.byKey(const ValueKey('shell-side-rail'));
      final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.getSize(rail).width, 72);
      expect(
        identical(tester.widget<Navigator>(find.byKey(navigatorKey)), before),
        isTrue,
      );
      expect(pageBuilds, buildsBefore);
      expect(find.text('count 1'), findsOneWidget);
      expect(tester.state(find.byType(_ProbePage)), same(state));

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.getSize(rail).width, 224);
      expect(
        identical(tester.widget<Navigator>(find.byKey(navigatorKey)), before),
        isTrue,
      );
      expect(pageBuilds, buildsBefore);
      expect(find.text('count 1'), findsOneWidget);
      expect(tester.state(find.byType(_ProbePage)), same(state));
      expect(tester.takeException(), isNull);
    } finally {
      await scope.restore(tester);
    }
  });

  testWidgets('cached rail updates its selection when the page changes', (
    tester,
  ) async {
    _setSize(tester, const Size(1400, 900));
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _shell(
        navigatorKey: navigatorKey,
        pageBuilder: (index) => _ProbePage(label: 'page-$index'),
      ),
    );
    await tester.pump();
    final before = tester.widget<Navigator>(find.byKey(navigatorKey));
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byIcon(Icons.star_outline), findsOneWidget);

    await tester.tap(find.byIcon(Icons.star_outline));
    await tester.pumpAndSettle();
    expect(find.text('page-1'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    final after = tester.widget<Navigator>(find.byKey(navigatorKey));
    expect(identical(after, before), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DetailPaneScope ignores parent rebuilds when onBack is stable', (
    tester,
  ) async {
    final key = GlobalKey<_ScopeHostState>();
    await tester.pumpWidget(MaterialApp(home: _ScopeHost(key: key)));
    await tester.pumpAndSettle();
    final host = key.currentState!;
    expect(host.probeBuilds, 1);
    expect(find.text('has-back'), findsOneWidget);

    host.rebuild();
    await tester.pump();
    expect(host.probeBuilds, 1);

    host.rebuild(useStable: false);
    await tester.pump();
    expect(host.probeBuilds, 2);

    host.rebuild();
    await tester.pump();
    expect(host.probeBuilds, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'SettingsPage keeps its detail back callback stable across rebuilds',
    (tester) async {
      await ensureTestTranslations();
      final snapshot = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(appdata.toJson())),
      );
      final implicitSnapshot = Map<String, dynamic>.from(appdata.implicitData);
      appdata.settings['language'] = 'en-US';
      try {
        _setSize(tester, const Size(360, 900));
        final hostKey = GlobalKey<_SettingsHostState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: App.rootNavigatorKey,
            home: _SettingsHost(key: hostKey),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(find.byType(AboutSettings), findsOneWidget);
        final scopeFinder = find
            .ancestor(
              of: find.byType(AboutSettings),
              matching: find.byType(DetailPaneScope),
            )
            .first;
        DetailPaneScope scope() => tester.widget<DetailPaneScope>(scopeFinder);
        final before = scope().onBack;
        expect(before, isNotNull);

        hostKey.currentState!.rebuild();
        await tester.pump();
        final after = scope().onBack;
        expect(identical(after, before), isTrue);

        before!();
        await tester.pumpAndSettle();
        expect(find.byType(AboutSettings), findsNothing);
        expect(find.text('Settings'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        appdata.restoreMemorySnapshot(snapshot);
        appdata.implicitData
          ..clear()
          ..addAll(implicitSnapshot);
      }
    },
  );

  testWidgets('favorites tab retains its controller across tab switches', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          home: Scaffold(
            body: NaviPane(
              initialPage: 0,
              observer: NaviObserver(),
              navigatorKey: GlobalKey<NavigatorState>(),
              paneItems: [
                PaneItemEntry(
                  label: 'Home',
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home,
                ),
                PaneItemEntry(
                  label: 'Favorites',
                  icon: Icons.local_activity_outlined,
                  activeIcon: Icons.local_activity,
                ),
              ],
              paneActions: const [],
              pageBuilder: (index) => index == 0
                  ? const _ProbePage(label: 'home')
                  : const FavoritesPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FavoritesPage), findsNothing);

      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(FavoritesPage));
      final controller = (state as dynamic).controller as FavoritesController;
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      expect(controller.stack, hasLength(1));

      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(FavoritesPage), findsNothing);
      expect(
        identical(
          tester.state(find.byType(FavoritesPage, skipOffstage: false)),
          state,
        ),
        isTrue,
      );
      expect(controller.stack, hasLength(1));

      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      final returned = tester.state(find.byType(FavoritesPage));
      expect(identical(returned, state), isTrue);
      expect(identical((returned as dynamic).controller, controller), isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets(
    'FavoritesPage keeps its detail back callback stable across rebuilds',
    (tester) async {
      final harness = await setUpFavoritesHarness(
        tester,
        width: 360,
        folders: const ['Album'],
      );
      try {
        final hostKey = GlobalKey<_FavoritesHostState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: App.rootNavigatorKey,
            home: _FavoritesHost(key: hostKey),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Album'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Back'), findsOneWidget);
        DetailPaneScope scope() =>
            tester.widget<DetailPaneScope>(find.byType(DetailPaneScope));
        final before = scope().onBack;
        expect(before, isNotNull);

        hostKey.currentState!.rebuild();
        await tester.pump();
        final after = scope().onBack;
        expect(identical(after, before), isTrue);

        before!();
        await tester.pumpAndSettle();
        expect(find.byTooltip('Back'), findsNothing);
        expect(find.text('Favorites'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await harness.dispose(tester);
      }
    },
  );
}
