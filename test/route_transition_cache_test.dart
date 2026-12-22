import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/motion.dart';

class _CountingPage extends StatefulWidget {
  const _CountingPage({required this.onBuild});

  final VoidCallback onBuild;

  @override
  State<_CountingPage> createState() => _CountingPageState();
}

class _CountingPageState extends State<_CountingPage> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('page-count-$count'),
          TextButton(
            onPressed: () => setState(() => count++),
            child: const Text('increment'),
          ),
        ],
      ),
    );
  }
}

void main() {
  testWidgets('route transition keeps tweens stable and preserves page state', (
    tester,
  ) async {
    late AppPageRoute<void> route;
    var pageBuilds = 0;
    final page = _CountingPage(onBuild: () => pageBuilds++);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () {
                route = AppPageRoute<void>(builder: (context) => page);
                Navigator.of(context).push(route);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    expect(route.transitionDuration, AppMotion.route(AppMotion.pageDuration));

    List<Animation<Offset>> slideAnimations() => [
      for (final element
          in find
              .ancestor(
                of: find.byType(_CountingPage),
                matching: find.byType(SlideTransition),
              )
              .evaluate())
        (element.widget as SlideTransition).position,
    ];

    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('page-count-0'), findsOneWidget);
    expect(pageBuilds, 1);
    final firstState = tester.state(find.byType(_CountingPage));
    final primaryAnimations = slideAnimations();
    expect(primaryAnimations, hasLength(2));
    expect(
      primaryAnimations.any(
        (animation) => animation.value.dx > 0 && animation.value.dx < 1,
      ),
      isTrue,
    );

    await tester.pump(const Duration(milliseconds: 100));
    expect(pageBuilds, 1);
    final midAnimations = slideAnimations();
    expect(midAnimations, hasLength(primaryAnimations.length));
    for (var i = 0; i < primaryAnimations.length; i++) {
      expect(identical(midAnimations[i], primaryAnimations[i]), isTrue);
    }

    await tester.pumpAndSettle();
    expect(pageBuilds, 1);
    expect(
      identical(tester.state(find.byType(_CountingPage)), firstState),
      isTrue,
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is PhysicalModel && widget.elevation == 6,
      ),
      findsOneWidget,
    );
    expect(
      slideAnimations().every((animation) => animation.value == Offset.zero),
      isTrue,
    );

    Navigator.of(tester.element(find.byType(_CountingPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final reverseAnimations = slideAnimations();
    expect(reverseAnimations, hasLength(primaryAnimations.length));
    for (var i = 0; i < primaryAnimations.length; i++) {
      expect(identical(reverseAnimations[i], primaryAnimations[i]), isTrue);
    }
    expect(
      reverseAnimations.any(
        (animation) => animation.value.dx > 0 && animation.value.dx < 1,
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion keeps zero transition duration', (tester) async {
    late AppPageRoute<void> route;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              route = AppPageRoute<void>(
                motionDuration: AppMotion.page(context),
                builder: (_) => const Center(child: Text('target')),
              );
              Navigator.of(context).push(route);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('target'), findsOneWidget);
    expect(route.transitionDuration, Duration.zero);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
