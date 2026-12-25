import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/foundation/covered_scrim.dart';
import 'package:venera/foundation/motion.dart';
import 'package:venera/foundation/theme_colors.dart';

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

double _scrimProgressOf(WidgetTester tester, String text) {
  final scrims = find.ancestor(
    of: find.text(text, skipOffstage: false),
    matching: find.byType(CoveredScrim, skipOffstage: false),
  );
  expect(scrims, findsOneWidget);
  return tester.widget<CoveredScrim>(scrims).progress.value;
}

void main() {
  for (final width in [360.0, 800.0]) {
    testWidgets(
      'route transition slides and preserves page state at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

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
        expect(
          route.transitionDuration,
          AppMotion.route(AppMotion.pageDuration),
        );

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
          slideAnimations().every(
            (animation) => animation.value == Offset.zero,
          ),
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
      },
    );
  }

  testWidgets('root shell route shifts under a root-level push', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Colors.blue, null, null, Brightness.light),
        onGenerateRoute: (settings) => AppPageRoute<void>(
          settings: settings,
          preventRebuild: false,
          builder: (_) => Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => context.to(() => const Text('pushed target')),
                child: const Text('home page'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('home page'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final slides = find
        .ancestor(
          of: find.text('home page'),
          matching: find.byType(SlideTransition),
        )
        .evaluate()
        .map(
          (element) => (element.widget as SlideTransition).position.value.dx,
        );
    expect(slides.any((dx) => dx < 0 && dx > -0.4), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('pushed target'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fade navigation uses standard fade without slide', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => context.to(
                () => const Center(child: Text('faded target')),
                fade: true,
              ),
              child: const Text('open fade'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open fade'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final target = find.text('faded target');
    final fade = tester.widget<FadeTransition>(
      find.ancestor(of: target, matching: find.byType(FadeTransition)),
    );
    expect(fade.opacity.value, greaterThan(0));
    expect(fade.opacity.value, lessThan(1));
    expect(
      find.ancestor(of: target, matching: find.byType(SlideTransition)),
      findsNothing,
    );
    expect(
      find.ancestor(of: target, matching: find.byType(CoveredScrim)),
      findsNothing,
    );
    expect(find.byType(CoveredScrim), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('faded target'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('static root route keeps a Material ancestor', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => AppPageRoute<void>(
          preventRebuild: false,
          transitionBuilder: const StaticPageTransitionBuilder(),
          builder: (_) => Center(
            child: InkWell(onTap: () {}, child: const Text('static root')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('static root'),
        matching: find.byType(Material),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('static root'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('fade route does not slide the route beneath it', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                AppPageRoute<void>(
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => context.to(
                        () => const Center(child: Text('fade target')),
                        fade: true,
                      ),
                      child: const Text('slide page'),
                    ),
                  ),
                ),
              ),
              child: const Text('open slide'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open slide'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('slide page'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final target = find.text('fade target');
    expect(target, findsOneWidget);
    final slides = find
        .ancestor(
          of: find.text('slide page'),
          matching: find.byType(SlideTransition),
        )
        .evaluate()
        .map(
          (element) => (element.widget as SlideTransition).position.value.dx,
        );
    expect(slides.every((dx) => dx == 0), isTrue);
    final fade = tester.widget<FadeTransition>(
      find.ancestor(of: target, matching: find.byType(FadeTransition)),
    );
    expect(fade.opacity.value, greaterThan(0));
    expect(fade.opacity.value, lessThan(1));
    expect(_scrimProgressOf(tester, 'slide page'), 0);
    expect(
      find.ancestor(of: target, matching: find.byType(CoveredScrim)),
      findsNothing,
    );

    await tester.pumpAndSettle();
    expect(find.text('fade target'), findsOneWidget);
    expect(_scrimProgressOf(tester, 'slide page'), 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('covered route scrim deepens on push and clears on pop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (settings) => AppPageRoute<void>(
          settings: settings,
          preventRebuild: false,
          builder: (_) => Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  AppPageRoute<void>(
                    builder: (_) => const Center(child: Text('scrim target')),
                  ),
                ),
                child: const Text('scrim home'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_scrimProgressOf(tester, 'scrim home'), 0);

    await tester.tap(find.text('scrim home'));
    await tester.pump();
    expect(_scrimProgressOf(tester, 'scrim home'), 0);

    await tester.pump(const Duration(milliseconds: 80));
    final pushMid = _scrimProgressOf(tester, 'scrim home');
    expect(pushMid, greaterThan(0));
    expect(pushMid, lessThan(1));
    expect(_scrimProgressOf(tester, 'scrim target'), 0);
    final oldScrim = find.ancestor(
      of: find.text('scrim home'),
      matching: find.byType(CoveredScrim),
    );
    final oldSlides = find
        .ancestor(of: oldScrim, matching: find.byType(SlideTransition))
        .evaluate()
        .map(
          (element) => (element.widget as SlideTransition).position.value.dx,
        );
    expect(oldSlides.any((dx) => dx < 0 && dx > -0.4), isTrue);

    await tester.pumpAndSettle();
    expect(_scrimProgressOf(tester, 'scrim home'), 1);
    expect(_scrimProgressOf(tester, 'scrim target'), 0);

    Navigator.of(tester.element(find.text('scrim target'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final popMid = _scrimProgressOf(tester, 'scrim home');
    expect(popMid, greaterThan(0));
    expect(popMid, lessThan(1));
    await tester.pumpAndSettle();
    expect(_scrimProgressOf(tester, 'scrim home'), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('static root route scrim follows a root-level push', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (settings) => AppPageRoute<void>(
          settings: settings,
          preventRebuild: false,
          transitionBuilder: const StaticPageTransitionBuilder(),
          builder: (_) => Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  AppPageRoute<void>(
                    builder: (_) => const Center(child: Text('static target')),
                  ),
                ),
                child: const Text('static home'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_scrimProgressOf(tester, 'static home'), 0);

    await tester.tap(find.text('static home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final mid = _scrimProgressOf(tester, 'static home');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    await tester.pumpAndSettle();
    expect(_scrimProgressOf(tester, 'static home'), 1);
    expect(_scrimProgressOf(tester, 'static target'), 0);

    Navigator.of(tester.element(find.text('static target'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final popMid = _scrimProgressOf(tester, 'static home');
    expect(popMid, greaterThan(0));
    expect(popMid, lessThan(1));
    await tester.pumpAndSettle();
    expect(_scrimProgressOf(tester, 'static home'), 0);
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
