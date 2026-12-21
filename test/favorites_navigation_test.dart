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
      expect(find.byTooltip('Back'), findsOneWidget);
      final content = tester.widget<Positioned>(
        find.byKey(const ValueKey('favorites-content-slot')),
      );
      expect(content.left, 0);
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

  testWidgets('wide sidebar slides in and out with the content', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(tester, width: 700);
    try {
      await _pump(tester);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsNothing,
      );
      final contentSlot = find.byKey(const ValueKey('favorites-content-slot'));
      expect(tester.widget<Positioned>(contentSlot).left, 0);

      tester.view.physicalSize = const Size(1100, 900);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      final expandingLeft = tester.widget<Positioned>(contentSlot).left!;
      expect(expandingLeft, greaterThan(0));
      expect(expandingLeft, lessThan(256));
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Positioned>(contentSlot).left, 256);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );

      tester.view.physicalSize = const Size(700, 900);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      final collapsingLeft = tester.widget<Positioned>(contentSlot).left!;
      expect(collapsingLeft, greaterThan(0));
      expect(collapsingLeft, lessThan(256));
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Positioned>(contentSlot).left, 0);
      expect(
        find.byKey(const Key('favorites-sidebar-local-menu')),
        findsNothing,
      );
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

  testWidgets('collapsing the wide sidebar clips the folder content', (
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

      tester.view.physicalSize = const Size(700, 900);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      final content = tester.widget<Positioned>(
        find.byKey(const ValueKey('favorites-content-slot')),
      );
      final contentLeft = content.left!;
      expect(contentLeft, greaterThan(0));
      expect(contentLeft, lessThan(256));
      final clipFinder = find.descendant(
        of: find.byKey(const ValueKey('favorites-content-slot')),
        matching: find.byKey(const ValueKey('favorites-stack-clip')),
      );
      expect(clipFinder, findsOneWidget);
      expect(
        tester.getSize(clipFinder).width,
        closeTo(700 - contentLeft, 0.01),
      );
      expect(
        find.descendant(
          of: clipFinder,
          matching: find.byKey(const PageStorageKey('favorites_root')),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favorites-folder-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await harness.dispose(tester);
    }
  });

  testWidgets('collapsing into a narrower window starts at clamped offset', (
    tester,
  ) async {
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const ['Album'],
    );
    try {
      await _pump(tester);
      tester.view.physicalSize = const Size(500, 900);
      await tester.pump();
      final contentSlot = find.byKey(const ValueKey('favorites-content-slot'));
      final start = tester.widget<Positioned>(contentSlot).left!;
      expect(start, closeTo(256 * (500 - 360) / 256, 0.01));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final moving = tester.widget<Positioned>(contentSlot).left!;
      expect(moving, lessThan(start));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<Positioned>(contentSlot).left!, lessThan(moving));
      await tester.pumpAndSettle();
      expect(tester.widget<Positioned>(contentSlot).left, 0);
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
}

const _localAllLabel = '^_^[%local_all%]^_^';
