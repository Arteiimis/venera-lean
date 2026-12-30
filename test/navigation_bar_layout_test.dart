import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';

import 'support/appdata_scope.dart';

Widget _expandedPane({double topPadding = 0}) {
  return MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(padding: EdgeInsets.only(top: topPadding)),
      child: child!,
    ),
    home: NaviPane(
      observer: NaviObserver(),
      navigatorKey: GlobalKey<NavigatorState>(),
      paneItems: [
        for (var i = 0; i < 4; i++)
          PaneItemEntry(
            label: 'Page $i',
            icon: Icons.circle_outlined,
            activeIcon: Icons.circle,
          ),
      ],
      paneActions: [
        for (var i = 0; i < 3; i++)
          PaneActionEntry(
            label: 'Action $i',
            icon: Icons.settings,
            onTap: () {},
          ),
      ],
      pageBuilder: (_) => const SizedBox.expand(),
    ),
  );
}

void main() {
  testWidgets('pane actions keep list order above the bottom on both layouts', (
    tester,
  ) async {
    Future<void> pump() => tester.pumpWidget(
      MaterialApp(
        home: NaviPane(
          observer: NaviObserver(),
          navigatorKey: GlobalKey<NavigatorState>(),
          paneItems: [
            PaneItemEntry(
              label: 'Home',
              icon: Icons.home_outlined,
              activeIcon: Icons.home,
            ),
          ],
          paneActions: [
            PaneActionEntry(
              label: 'Background tasks',
              icon: Icons.task_alt,
              onTap: () {},
            ),
            PaneActionEntry(
              label: 'Settings',
              icon: Icons.settings,
              onTap: () {},
            ),
          ],
          pageBuilder: (_) => const SizedBox.expand(),
        ),
      ),
    );

    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pump();
    await tester.pumpAndSettle();
    final tasks = tester.getCenter(find.byIcon(Icons.task_alt)).dy;
    final settings = tester.getCenter(find.byIcon(Icons.settings)).dy;
    expect(tasks, lessThan(settings));

    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    final narrowTasks = tester
        .getCenter(find.byIcon(Icons.task_alt).hitTestable())
        .dx;
    final narrowSettings = tester
        .getCenter(find.byIcon(Icons.settings).hitTestable())
        .dx;
    expect(narrowTasks, lessThan(narrowSettings));
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape side navigation fits a short viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2340, 1020);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 8),
            textScaler: const TextScaler.linear(2),
          ),
          child: child!,
        ),
        home: NaviPane(
          observer: NaviObserver(),
          navigatorKey: GlobalKey<NavigatorState>(),
          paneItems: [
            for (var i = 0; i < 4; i++)
              PaneItemEntry(
                label: 'Page $i',
                icon: Icons.circle_outlined,
                activeIcon: Icons.circle,
              ),
          ],
          paneActions: [
            for (var i = 0; i < 3; i++)
              PaneActionEntry(
                label: 'Action $i',
                icon: Icons.settings,
                onTap: () {},
              ),
          ],
          pageBuilder: (_) => const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'foldable settings fills its touch target above the system bar after resize',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 24, bottom: 80),
              viewPadding: const EdgeInsets.only(top: 24, bottom: 80),
            ),
            child: child!,
          ),
          home: NaviPane(
            observer: NaviObserver(),
            navigatorKey: GlobalKey<NavigatorState>(),
            paneItems: [
              PaneItemEntry(
                label: 'Home',
                icon: Icons.home,
                activeIcon: Icons.home,
              ),
            ],
            paneActions: [
              PaneActionEntry(
                label: 'Settings',
                icon: Icons.settings,
                onTap: () => taps++,
              ),
            ],
            pageBuilder: (_) => const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final size in [
        const Size(900, 1000),
        const Size(1000, 700),
        const Size(900, 1000),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final target = find
            .ancestor(
              of: find.byIcon(Icons.settings),
              matching: find.byType(InkWell),
            )
            .first;
        final rect = tester.getRect(target);
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.bottom, lessThanOrEqualTo(size.height - 80));
        final before = taps;
        for (final point in [
          rect.topLeft + const Offset(2, 2),
          rect.bottomRight - const Offset(2, 2),
          rect.center,
        ]) {
          await tester.tapAt(point);
          await tester.pumpAndSettle();
        }
        expect(taps, before + 3);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('expanded sidebar toggle exposes its hit target and semantics', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_expandedPane());
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));
      expect(toggle, findsOneWidget);
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));
      expect(find.byTooltip('Collapse sidebar'), findsOneWidget);
      expect(find.text('Collapse sidebar'), findsOneWidget);
      expect(find.semantics.byLabel('Collapse sidebar'), findsOneWidget);
      expect(find.byIcon(Icons.keyboard_double_arrow_left), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(toggle).width, greaterThanOrEqualTo(48));
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      expect(find.byTooltip('Collapse sidebar'), findsNothing);
      expect(find.text('Expand sidebar'), findsNothing);
      expect(find.semantics.byLabel('Expand sidebar'), findsOneWidget);
      expect(find.semantics.byLabel('Collapse sidebar'), findsNothing);
      expect(find.byIcon(Icons.keyboard_double_arrow_right), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse sidebar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
      await scope.restore(tester);
    }
  });

  testWidgets('sidebar toggle aligns with rows and divider spans full height', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    try {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_expandedPane(topPadding: 36));
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));
      final toggleIcon = find.descendant(
        of: toggle,
        matching: find.byType(Icon),
      );
      final navIcon = find.byIcon(Icons.circle_outlined).first;
      expect(tester.getTopLeft(toggleIcon).dx, tester.getTopLeft(navIcon).dx);
      expect(
        tester.getTopLeft(find.text('Collapse sidebar')).dx,
        tester.getTopLeft(find.text('Page 0')).dx,
      );

      expect(tester.getTopLeft(toggle).dy, 36);
      final border = find.byKey(const ValueKey('shell-side-border'));
      expect(border, findsOneWidget);
      expect(tester.getTopLeft(border), const Offset(223, 0));
      expect(tester.getSize(border).height, 900);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byIcon(Icons.keyboard_double_arrow_right)).dx,
        tester.getTopLeft(navIcon).dx,
      );
      expect(tester.getSize(toggle).width, greaterThanOrEqualTo(48));
      expect(tester.getTopLeft(border), const Offset(71, 0));
      expect(tester.takeException(), isNull);
    } finally {
      await scope.restore(tester);
    }
  });

  testWidgets('sidebar toggle keeps focus across Enter and Space', (
    tester,
  ) async {
    final scope = AppdataTestScope();
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_expandedPane());
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));
      final focusNode = Focus.of(
        tester.element(
          find.descendant(of: toggle, matching: find.byType(Icon)).first,
        ),
      );
      focusNode.requestFocus();
      await tester.pump();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);
      expect(FocusManager.instance.primaryFocus, same(focusNode));
      final flags = tester.getSemantics(toggle).flagsCollection;
      expect(flags.isFocused, Tristate.isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(appdata.settings[Appdata.mainSidebarCollapsedSettingKey], isTrue);
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);
      expect(focusNode.hasFocus, isTrue);
      expect(FocusManager.instance.primaryFocus, same(focusNode));

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(appdata.settings[Appdata.mainSidebarCollapsedSettingKey], isFalse);
      expect(find.byTooltip('Collapse sidebar'), findsOneWidget);
      expect(focusNode.hasFocus, isTrue);
      expect(FocusManager.instance.primaryFocus, same(focusNode));
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
      await scope.restore(tester);
    }
  });

  testWidgets('expanded sidebar scrolls its toggle with the pane', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_expandedPane());
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('shell-sidebar-toggle'));
    expect(toggle, findsOneWidget);
    final scroll = find.byType(SingleChildScrollView);
    expect(scroll, findsOneWidget);
    expect(find.descendant(of: scroll, matching: toggle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
