import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/favorites/favorites_page.dart';

import 'support/favorites_test_harness.dart';

Future<void> _pump(
  WidgetTester tester, {
  String? initialLocalFolder,
  bool reduceMotion = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: Scaffold(
            body: FavoritesPage(initialLocalFolder: initialLocalFolder),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

FavoritesController _controller(WidgetTester tester) {
  final state = tester.state(find.byType(FavoritesPage)) as dynamic;
  return state.controller as FavoritesController;
}

void main() {
  testWidgets('compact entering a folder shifts root overview with parallax', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      final overviewMenu = find.byKey(const Key('favorites-overview-menu'));
      final before = tester.getTopLeft(overviewMenu);

      await tester.tap(find.text('Album'));
      await tester.pump();
      expect(tester.getTopLeft(overviewMenu), before);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(overviewMenu).dx, lessThan(before.dx));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(
        tester.getTopLeft(overviewMenu).dx,
        closeTo(before.dx - 144, 0.01),
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(overviewMenu).dx, lessThan(before.dx));
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.getTopLeft(overviewMenu), before);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('compact root pushes folders and back returns to root', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Album'},
      },
    );
    try {
      await _pump(tester);
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('Overview'), findsNothing);
      expect(find.byTooltip('Folders'), findsNothing);
      expect(
        find.byKey(const ValueKey('favorites-sidebar-folder-Album')),
        findsNothing,
      );

      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);

      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('compact back exits search before leaving the folder', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('exiting root search survives width changes without reopening', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'album');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);

      tester.view.physicalSize = const Size(360, 900);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide sidebar search enters search on the same folder', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(find.byKey(const Key('favorites-sidebar-local-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide sidebar search from another folder exits with back', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Album'},
      },
    );
    try {
      await _pump(tester);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      await tester.tap(find.byKey(const Key('favorites-sidebar-local-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(FavoritesPage), findsOneWidget);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide search can be exited for the same folder from sidebar', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(find.byKey(const Key('favorites-sidebar-local-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('favorites-sidebar-folder-$_localAllLabel')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide switching folders from search allows route pop', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album', 'Other'],
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Album'},
      },
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const Scaffold(body: FavoritesPage()),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('favorites-sidebar-folder-Other')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FavoritesPage), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide sidebar is the folder root without an overview page', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      expect(find.byKey(const Key('favorites-overview-menu')), findsNothing);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      expect(find.text('All'), findsNWidgets(2));
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': _localAllLabel,
      });

      await tester.tap(
        find.byKey(const ValueKey('favorites-sidebar-folder-Album')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': 'Album',
      });
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('standalone desktop keeps content flush without a sidebar', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Sentinel'},
      },
    );
    try {
      await _pump(tester, initialLocalFolder: 'Album');
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsNothing,
      );
      expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
      final clip = find.byKey(const ValueKey('adaptive-detail-clip'));
      expect(tester.getTopLeft(clip).dx, 0);
      expect(tester.getSize(clip).width, 1100);
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': 'Sentinel',
      });

      final controller = _controller(tester);
      controller.removeLocalFolder('Album');
      harness.manager.deleteFolder('Album');
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': 'Sentinel',
      });
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('missing standalone folder falls back to overview with back', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Sentinel'},
      },
    );
    try {
      await _pump(tester, initialLocalFolder: 'Missing');
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': 'Sentinel',
      });
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('crossing the secondary breakpoint docks the sidebar instantly', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(tester, width: 690);
    try {
      await _pump(tester);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsNothing,
      );
      final clip = find.byKey(const ValueKey('adaptive-detail-clip'));
      expect(tester.getTopLeft(clip).dx, 0);
      expect(tester.getSize(clip).width, 690);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pump();
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      expect(tester.getTopLeft(clip).dx, 256);
      expect(tester.getSize(clip).width, 1100 - 256);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopLeft(clip).dx, 256);

      tester.view.physicalSize = const Size(690, 900);
      await tester.pump();
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsNothing,
      );
      expect(tester.getTopLeft(clip).dx, 0);
      expect(tester.getSize(clip).width, 690);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('shell top bar replaces the favorites root title', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(tester, width: 360);
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          home: Scaffold(
            body: NaviPane(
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
              paneActions: [
                PaneActionEntry(
                  label: 'Settings',
                  icon: Icons.settings,
                  onTap: () {},
                ),
              ],
              pageBuilder: (index) =>
                  index == 1 ? const FavoritesPage() : const SizedBox(),
              initialPage: 1,
              observer: NaviObserver(),
              navigatorKey: GlobalKey<NavigatorState>(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.byKey(const Key('favorites-overview-menu')), findsOneWidget);
      expect(find.text('Local'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('compact favorites content clears the desktop title bar', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(tester, width: 360);
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: const EdgeInsets.only(top: 36)),
            child: child!,
          ),
          home: Scaffold(
            body: NaviPane(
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
              pageBuilder: (index) =>
                  index == 1 ? const FavoritesPage() : const SizedBox(),
              initialPage: 1,
              observer: NaviObserver(),
              navigatorKey: GlobalKey<NavigatorState>(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final barBottom = tester
          .getBottomLeft(find.byKey(const ValueKey('shell-top-bar')))
          .dy;
      final menuTop = tester
          .getTopLeft(find.byKey(const Key('favorites-overview-menu')))
          .dy;
      expect(barBottom, 36 + 52);
      expect(menuTop, greaterThanOrEqualTo(barBottom));
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('compact overview keeps its top offset when a detail opens', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 500,
      folders: const ['Album'],
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: const EdgeInsets.only(top: 36)),
            child: child!,
          ),
          home: Scaffold(
            body: NaviPane(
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
              pageBuilder: (index) =>
                  index == 1 ? const FavoritesPage() : const SizedBox(),
              initialPage: 1,
              observer: NaviObserver(),
              navigatorKey: GlobalKey<NavigatorState>(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final overviewMenu = find.byKey(const Key('favorites-overview-menu'));
      final before = tester.getTopLeft(overviewMenu);

      await tester.tap(find.text('Album'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(overviewMenu).dy, before.dy);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(overviewMenu).dy, before.dy);

      await tester.tap(find.byTooltip('Back').hitTestable());
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(overviewMenu).dy, before.dy);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(overviewMenu).dy, before.dy);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('resizing keeps the folder and exposes back to root', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );

      tester.view.physicalSize = const Size(360, 900);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide-only folder search does not carry into compact layout', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(
        find.byKey(const ValueKey('favorites-sidebar-folder-Album')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.pump();

      tester.view.physicalSize = const Size(500, 900);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-overview-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(_controller(tester).stack, isEmpty);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide selection does not carry into compact layout', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(
        find.byKey(const ValueKey('favorites-sidebar-folder-Album')),
      );
      await tester.pumpAndSettle();
      final menu = find.byKey(const Key('favorites-folder-menu'));
      expect(menu, findsOneWidget);

      tester.view.physicalSize = const Size(500, 900);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(find.byKey(const Key('favorites-overview-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(_controller(tester).stack, isEmpty);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('secondary pane stays inline inside the hysteresis band', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(tester, width: 1100);
    try {
      await _pump(tester);
      final sidebar = find.byKey(const Key('favorites-sidebar-local-menu'));
      expect(sidebar, findsOneWidget);

      tester.view.physicalSize = const Size(705, 900);
      await tester.pump();
      expect(sidebar, findsOneWidget);

      tester.view.physicalSize = const Size(695, 900);
      await tester.pump();
      expect(sidebar, findsNothing);

      tester.view.physicalSize = const Size(705, 900);
      await tester.pump();
      expect(sidebar, findsNothing);

      tester.view.physicalSize = const Size(720, 900);
      await tester.pump();
      expect(sidebar, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('renaming and deleting a folder cleans up exiting pages', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('favorites-folder-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Renamed');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(harness.manager.existsFolder('Renamed'), isTrue);
      expect(harness.manager.existsFolder('Album'), isFalse);
      expect(find.text('Renamed'), findsWidgets);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      await tester.tap(find.byKey(const Key('favorites-folder-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(harness.manager.existsFolder('Renamed'), isFalse);
      expect(find.text('Favorites'), findsOneWidget);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('repeated push and back during transition do not duplicate', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      final controller = _controller(tester);
      controller.push(const LocalFolderLocation('Album'));
      controller.push(const LocalFolderLocation('Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      controller.back();
      await tester.pump(const Duration(milliseconds: 100));
      controller.push(const LocalFolderLocation('Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      controller.back();
      controller.back();
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('normalize keeps the active folder back handler', (tester) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      final controller = _controller(tester);
      controller.push(const NetworkFolderLocation('missing-source'));
      controller.push(const LocalFolderLocation('Album'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      controller.normalize();
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('reduced motion switches pages without pending transitions', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
    );
    try {
      await _pump(tester, reduceMotion: true);
      await tester.tap(find.text('Album').last);
      await tester.pump();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });
  testWidgets('compact tab switch into an open folder crossfades in place', (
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
                  ? Builder(
                      builder: (context) => Align(
                        alignment: Alignment.topLeft,
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: MediaQuery.paddingOf(context).top,
                          ),
                          child: const Text('Home page'),
                        ),
                      ),
                    )
                  : const FavoritesPage(),
              initialPage: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final homeText = find.text('Home page');
      final homePosition = tester.getTopLeft(homeText);

      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      final folderMenu = find.byKey(const Key('favorites-folder-menu'));
      final folderPosition = tester.getTopLeft(folderMenu);

      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(homeText), homePosition);

      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pump();
      expect(find.byKey(const ValueKey('shell-top-bar')), findsNothing);
      expect(tester.getTopLeft(homeText), homePosition);
      expect(tester.getTopLeft(folderMenu), folderPosition);
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(homeText), homePosition);
      expect(tester.getTopLeft(folderMenu), folderPosition);
      final fades = find
          .ancestor(of: folderMenu, matching: find.byType(FadeTransition))
          .evaluate()
          .map((element) => (element.widget as FadeTransition).opacity.value);
      expect(fades.any((opacity) => opacity > 0 && opacity < 1), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('hidden favorites detail does not hide home shell header', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1200,
      folders: const ['Album'],
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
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
                  label: 'Favorites',
                  icon: Icons.local_activity_outlined,
                  activeIcon: Icons.local_activity,
                ),
              ],
              paneActions: [
                PaneActionEntry(
                  label: 'Settings',
                  icon: Icons.settings,
                  onTap: () {},
                ),
              ],
              pageBuilder: (index) => index == 0
                  ? const Center(child: Text('Home page'))
                  : const FavoritesPage(),
              initialPage: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('favorites-sidebar-folder-Album')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Home page'), findsOneWidget);

      tester.view.physicalSize = const Size(360, 900);
      await tester.pumpAndSettle();
      final topBar = find.byKey(const ValueKey('shell-top-bar'));
      expect(topBar, findsOneWidget);
      expect(
        find.descendant(of: topBar, matching: find.text('Home')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: topBar, matching: find.byIcon(Icons.settings)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('compact favorites remembers folder across tab switches', (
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
                  ? const Center(child: Text('Home page'))
                  : const FavoritesPage(),
              initialPage: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Home page'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.local_activity));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsNothing);
      expect(find.text('Local'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('wide favorites remembers folder across tab switches', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1200,
      folders: const ['Album'],
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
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
                  label: 'Favorites',
                  icon: Icons.local_activity_outlined,
                  activeIcon: Icons.local_activity,
                ),
              ],
              paneActions: const [],
              pageBuilder: (index) => index == 0
                  ? const Center(child: Text('Home page'))
                  : const FavoritesPage(),
              initialPage: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      _controller(tester).push(const LocalFolderLocation('Album'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Home page'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.local_activity_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);

      final rail = find.byKey(const ValueKey('shell-side-rail'));
      await tester.tap(
        find.descendant(of: rail, matching: find.byIcon(Icons.local_activity)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsNothing);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('tapping favorites tab in compact mode returns to overview', (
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
              pageBuilder: (index) => index == 1
                  ? const FavoritesPage()
                  : const Center(child: Text('Home page')),
              initialPage: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final overviewMenu = find.byKey(const Key('favorites-overview-menu'));
      final before = tester.getTopLeft(overviewMenu);
      await tester.tap(find.text('Album'));
      await tester.pump();
      expect(tester.getTopLeft(overviewMenu), before);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(overviewMenu).dx, lessThan(before.dx));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(
        tester.getTopLeft(overviewMenu).dx,
        closeTo(before.dx - 144, 0.01),
      );
      expect(_controller(tester).stack, hasLength(1));

      await tester.tap(find.byIcon(Icons.local_activity));
      await tester.pumpAndSettle();
      expect(find.text('Local'), findsOneWidget);
      expect(tester.getTopLeft(overviewMenu), before);
      expect(find.byTooltip('Back'), findsNothing);
      expect(_controller(tester).stack, isEmpty);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('reselecting active inline folder keeps search back handler', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      final album = find.byKey(
        const ValueKey('favorites-sidebar-folder-Album'),
      );
      await tester.tap(album);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.tap(album);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(find.byType(FavoritesPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('compact navigation does not overwrite saved wide selection', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 360,
      folders: const ['Album'],
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Album'},
      },
    );
    try {
      await _pump(tester);
      await tester.tap(find.text('Search').first);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': 'Album',
      });

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Local'), findsOneWidget);
      expect(appdata.implicitData['favoritesWideSelection'], {
        'type': 'local',
        'folder': 'Album',
      });

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      final controller = _controller(tester);
      expect(controller.inlineSelection, isA<LocalFolderLocation>());
      expect(
        (controller.inlineSelection as LocalFolderLocation).folder,
        'Album',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });
  testWidgets('wide default folder does not carry into compact layout', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);

      tester.view.physicalSize = const Size(500, 900);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-all-menu')), findsNothing);
      expect(find.byKey(const Key('favorites-overview-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(_controller(tester).stack, isEmpty);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-all-menu')), findsOneWidget);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('restored wide selection does not carry into compact layout', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
      implicitData: {
        'favoritesWideSelection': {'type': 'local', 'folder': 'Album'},
      },
    );
    try {
      await _pump(tester);
      final menu = find.byKey(const Key('favorites-folder-menu'));
      expect(menu, findsOneWidget);
      expect(_controller(tester).stack, isEmpty);

      tester.view.physicalSize = const Size(500, 900);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(find.byKey(const Key('favorites-overview-menu')), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(_controller(tester).stack, isEmpty);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });
}

const _localAllLabel = '^_^[%local_all%]^_^';
