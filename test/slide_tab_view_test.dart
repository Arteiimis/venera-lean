import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

class _StatefulTab extends StatefulWidget {
  const _StatefulTab(this.label, {this.onInit});

  final String label;

  final VoidCallback? onInit;

  @override
  State<_StatefulTab> createState() => _StatefulTabState();
}

class _StatefulTabState extends State<_StatefulTab> {
  int count = 0;

  @override
  void initState() {
    super.initState();
    widget.onInit?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: () => setState(() => count++),
        child: Text('${widget.label}-$count'),
      ),
    );
  }
}

Widget _buildApp({
  required TabController controller,
  required List<Widget> children,
  bool reduceMotion = false,
  TextDirection direction = TextDirection.ltr,
}) {
  Widget child = Directionality(
    textDirection: direction,
    child: Scaffold(
      body: SlideTabBarView(controller: controller, children: children),
    ),
  );
  if (reduceMotion) {
    child = MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: child,
    );
  }
  return MaterialApp(home: child);
}

void _animate(TabController controller, int index) {
  controller.animateTo(
    index,
    duration: AppMotion.standardDuration,
    curve: AppMotion.standardCurve,
  );
}

double _offset(WidgetTester tester, int index) {
  return tester
      .widget<FractionalTranslation>(
        find.byKey(
          ValueKey('slide-tab-translation-$index'),
          skipOffstage: false,
        ),
      )
      .translation
      .dx;
}

bool _offstage(WidgetTester tester, int index) {
  return tester
      .widget<Offstage>(
        find.byKey(ValueKey('slide-tab-slot-$index'), skipOffstage: false),
      )
      .offstage;
}

T? _nearestAncestor<T extends Widget>(WidgetTester tester, int index) {
  T? result;
  tester
      .element(
        find.byKey(ValueKey('slide-tab-page-$index'), skipOffstage: false),
      )
      .visitAncestorElements((element) {
        if (element.widget case final T widget) {
          result = widget;
          return false;
        }
        return true;
      });
  return result;
}

bool _tickerEnabled(WidgetTester tester, int index) {
  return _nearestAncestor<TickerMode>(tester, index)!.enabled;
}

AnimatedBuilder _pageBuilder(WidgetTester tester, int index) {
  return _nearestAncestor<AnimatedBuilder>(tester, index)!;
}

List<int> _stackOrder(WidgetTester tester) {
  final stack = tester.widget<Stack>(
    find
        .descendant(
          of: find.byType(SlideTabBarView),
          matching: find.byType(Stack),
        )
        .first,
  );
  return [
    for (final child in stack.children)
      int.parse(
        ((child as Offstage).key! as ValueKey<String>).value.split('-').last,
      ),
  ];
}

const _threeTabs = [
  Center(child: Text('first')),
  Center(child: Text('second')),
  Center(child: Text('third')),
];

void main() {
  testWidgets('initial mount shows the controller index without animating', (
    tester,
  ) async {
    final controller = TabController(
      length: 3,
      vsync: const TestVSync(),
      initialIndex: 2,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(controller: controller, children: _threeTabs),
    );
    await tester.pump();
    expect(_offstage(tester, 2), isFalse);
    expect(_offset(tester, 2), 0);
    expect(
      find.byKey(const ValueKey('slide-tab-slot-0'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('slide-tab-slot-1'), skipOffstage: false),
      findsNothing,
    );
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slide switches keep page state', (tester) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(
        controller: controller,
        children: const [
          _StatefulTab('first'),
          _StatefulTab('second'),
          _StatefulTab('third'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('first-0'));
    await tester.pump();
    expect(find.text('first-1'), findsOneWidget);

    _animate(controller, 1);
    await tester.pumpAndSettle();
    expect(find.text('second-0'), findsOneWidget);

    _animate(controller, 0);
    await tester.pumpAndSettle();
    expect(find.text('first-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'target to the right slides outgoing left and incoming from the right',
    (tester) async {
      final controller = TabController(length: 3, vsync: const TestVSync());
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _buildApp(controller: controller, children: _threeTabs),
      );
      await tester.pumpAndSettle();
      _animate(controller, 1);
      await tester.pump();
      expect(_offset(tester, 0), 0);
      expect(_offset(tester, 1), 1);
      expect(_stackOrder(tester), [0, 1]);

      await tester.pump(const Duration(milliseconds: 100));
      expect(_offset(tester, 0), closeTo(-0.875, 0.005));
      expect(_offset(tester, 1), closeTo(0.125, 0.005));
      expect(_offstage(tester, 0), isFalse);
      expect(_offstage(tester, 1), isFalse);
      expect(_tickerEnabled(tester, 0), isFalse);
      expect(_tickerEnabled(tester, 1), isTrue);

      await tester.pumpAndSettle();
      expect(_offset(tester, 1), 0);
      expect(_offstage(tester, 0), isTrue);
      expect(_stackOrder(tester), [0, 1]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'target to the left slides outgoing right and incoming from the left',
    (tester) async {
      final controller = TabController(
        length: 3,
        vsync: const TestVSync(),
        initialIndex: 2,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _buildApp(controller: controller, children: _threeTabs),
      );
      await tester.pumpAndSettle();
      _animate(controller, 1);
      await tester.pump();
      expect(_offset(tester, 2), 0);
      expect(_offset(tester, 1), -1);
      expect(_stackOrder(tester), [2, 1]);

      await tester.pump(const Duration(milliseconds: 100));
      expect(_offset(tester, 2), closeTo(0.875, 0.005));
      expect(_offset(tester, 1), closeTo(-0.125, 0.005));

      await tester.pumpAndSettle();
      expect(_offset(tester, 1), 0);
      expect(_offstage(tester, 2), isTrue);
      expect(_stackOrder(tester), [2, 1]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('RTL flips slide direction to follow index order', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(
        controller: controller,
        children: _threeTabs,
        direction: TextDirection.rtl,
      ),
    );
    await tester.pumpAndSettle();
    _animate(controller, 1);
    await tester.pump();
    expect(_offset(tester, 0), 0);
    expect(_offset(tester, 1), -1);

    await tester.pump(const Duration(milliseconds: 100));
    expect(_offset(tester, 0), closeTo(0.875, 0.005));
    expect(_offset(tester, 1), closeTo(-0.125, 0.005));

    await tester.pumpAndSettle();
    expect(_offset(tester, 1), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'distant jump slides one viewport without mounting skipped tabs',
    (tester) async {
      var skippedInits = 0;
      final controller = TabController(length: 3, vsync: const TestVSync());
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _buildApp(
          controller: controller,
          children: [
            const Center(child: Text('first')),
            _StatefulTab('skipped', onInit: () => skippedInits++),
            const Center(child: Text('third')),
          ],
        ),
      );
      await tester.pumpAndSettle();

      _animate(controller, 2);
      await tester.pump();
      expect(_stackOrder(tester), [0, 2]);
      expect(
        find.byKey(const ValueKey('slide-tab-slot-1'), skipOffstage: false),
        findsNothing,
      );
      expect(_offset(tester, 0), 0);
      expect(_offset(tester, 2), 1);

      await tester.pump(const Duration(milliseconds: 100));
      expect(_offset(tester, 0), closeTo(-0.875, 0.005));
      expect(_offset(tester, 2), closeTo(0.125, 0.005));
      expect(
        find.byKey(const ValueKey('slide-tab-slot-1'), skipOffstage: false),
        findsNothing,
      );
      expect(skippedInits, 0);

      await tester.pumpAndSettle();
      expect(skippedInits, 0);
      expect(_offstage(tester, 0), isTrue);
      expect(_offset(tester, 2), 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rapid same-direction retarget keeps page offsets continuous', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(controller: controller, children: _threeTabs),
    );
    await tester.pumpAndSettle();

    _animate(controller, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final first = _offset(tester, 0);
    final second = _offset(tester, 1);
    expect(first, closeTo(-0.875, 0.005));
    expect(second, closeTo(0.125, 0.005));

    _animate(controller, 2);
    await tester.pump();
    expect(_offset(tester, 0), closeTo(first, 0.005));
    expect(_offset(tester, 1), closeTo(second, 0.005));
    expect(_offset(tester, 2), 1);
    expect(_stackOrder(tester), [0, 1, 2]);

    await tester.pump(const Duration(milliseconds: 100));
    expect(_offset(tester, 0), closeTo(-0.984375, 0.005));
    expect(_offset(tester, 1), closeTo(-0.859375, 0.005));
    expect(_offset(tester, 2), closeTo(0.125, 0.005));

    await tester.pumpAndSettle();
    expect(_offstage(tester, 0), isTrue);
    expect(_offstage(tester, 1), isTrue);
    expect(_offset(tester, 2), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backtracking retarget reverses direction from current offsets', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(controller: controller, children: _threeTabs),
    );
    await tester.pumpAndSettle();

    _animate(controller, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final first = _offset(tester, 0);
    final second = _offset(tester, 1);

    _animate(controller, 0);
    await tester.pump();
    expect(_offset(tester, 0), closeTo(first, 0.005));
    expect(_offset(tester, 1), closeTo(second, 0.005));
    expect(_stackOrder(tester), [1, 0]);

    await tester.pump(const Duration(milliseconds: 100));
    expect(_offset(tester, 0), closeTo(-0.109375, 0.005));
    expect(_offset(tester, 1), closeTo(0.890625, 0.005));

    await tester.pumpAndSettle();
    expect(_offstage(tester, 0), isFalse);
    expect(_offset(tester, 0), 0);
    expect(_offstage(tester, 1), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid retarget drops pages already at the viewport edge', (
    tester,
  ) async {
    var secondInits = 0;
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(
        controller: controller,
        children: [
          const _StatefulTab('first'),
          _StatefulTab('second', onInit: () => secondInits++),
          const _StatefulTab('third'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    _animate(controller, 1);
    await tester.pump();
    expect(_offset(tester, 0), 0);
    expect(_offset(tester, 1), 1);
    expect(_stackOrder(tester), [0, 1]);

    _animate(controller, 2);
    await tester.pump();
    expect(_offstage(tester, 1), isTrue);
    expect(_offset(tester, 0), 0);
    expect(_offset(tester, 2), 1);
    expect(_stackOrder(tester), [1, 0, 2]);
    expect(
      _pageBuilder(tester, 1).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );

    await tester.pumpAndSettle();
    expect(secondInits, 1);
    expect(_offstage(tester, 1), isTrue);

    _animate(controller, 1);
    await tester.pumpAndSettle();
    expect(secondInits, 1);
    expect(find.text('second-0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slide honors reduced motion by snapping', (tester) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(
        controller: controller,
        reduceMotion: true,
        children: const [
          Center(child: Text('first')),
          Center(child: Text('second')),
        ],
      ),
    );
    await tester.pumpAndSettle();

    _animate(controller, 1);
    await tester.pump();
    expect(_offstage(tester, 0), isTrue);
    expect(_offset(tester, 1), 0);
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
    expect(
      _pageBuilder(tester, 1).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('direct index changes snap without animating', (tester) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(controller: controller, children: _threeTabs),
    );
    await tester.pumpAndSettle();

    controller.index = 2;
    await tester.pump();
    expect(_offstage(tester, 0), isTrue);
    expect(_offstage(tester, 2), isFalse);
    expect(_offset(tester, 2), 0);
    expect(_stackOrder(tester), [0, 2]);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('controller replacement snaps to the new index', (tester) async {
    final first = TabController(length: 3, vsync: const TestVSync());
    final second = TabController(length: 2, vsync: const TestVSync());
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(_buildApp(controller: first, children: _threeTabs));
    await tester.pumpAndSettle();

    _animate(first, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pumpWidget(
      _buildApp(
        controller: second,
        children: const [
          Center(child: Text('left')),
          Center(child: Text('right')),
        ],
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('slide-tab-slot-1'), skipOffstage: false),
      findsNothing,
    );
    expect(_offstage(tester, 0), isFalse);
    expect(_offset(tester, 0), 0);
    expect(_stackOrder(tester), [0]);
    expect(find.text('left'), findsOneWidget);
    expect(find.text('right'), findsNothing);

    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    expect(_offset(tester, 0), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pages paint an opaque surface clipped without Opacity', (
    tester,
  ) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(
        controller: controller,
        children: const [
          Align(alignment: Alignment.topLeft, child: Text('first')),
          Align(alignment: Alignment.topLeft, child: Text('second')),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(SlideTabBarView),
        matching: find.byType(ClipRect),
      ),
      findsOneWidget,
    );

    _animate(controller, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final page = find.ancestor(
      of: find.text('second'),
      matching: find.byType(ColoredBox),
    );
    expect(page, findsWidgets);
    final colors = page.evaluate().map(
      (element) => (element.widget as ColoredBox).color,
    );
    expect(
      colors,
      contains(Theme.of(tester.element(page.first)).colorScheme.surface),
    );
    expect(
      find.descendant(
        of: find.byType(SlideTabBarView),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden pages stay offstage and do not subscribe to the slide', (
    tester,
  ) async {
    final controller = TabController(length: 3, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _buildApp(
        controller: controller,
        children: const [
          _StatefulTab('first'),
          _StatefulTab('second'),
          _StatefulTab('third'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    _animate(controller, 1);
    await tester.pumpAndSettle();
    _animate(controller, 0);
    await tester.pumpAndSettle();
    expect(_offstage(tester, 1), isTrue);
    expect(_offset(tester, 1), 0);
    expect(
      _pageBuilder(tester, 1).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );
    expect(
      _pageBuilder(tester, 0).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );
    expect(tester.binding.transientCallbackCount, 0);
    expect(_nearestAncestor<RepaintBoundary>(tester, 1), isNotNull);

    _animate(controller, 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_offstage(tester, 1), isTrue);
    expect(_stackOrder(tester), [1, 0, 2]);
    expect(
      _pageBuilder(tester, 1).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );
    expect(_pageBuilder(tester, 0).animation, isA<AnimationController>());
    expect(_pageBuilder(tester, 2).animation, isA<AnimationController>());

    await tester.pumpAndSettle();
    expect(_offstage(tester, 0), isTrue);
    expect(_offset(tester, 0), 0);
    expect(_offset(tester, 2), 0);
    expect(_stackOrder(tester), [0, 1, 2]);
    expect(
      _pageBuilder(tester, 0).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );
    expect(
      _pageBuilder(tester, 2).animation,
      isA<AlwaysStoppedAnimation<double>>(),
    );
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
}
