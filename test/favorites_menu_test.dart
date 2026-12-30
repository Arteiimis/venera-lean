import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/pages/favorites/favorites_page.dart';

import 'support/favorites_test_harness.dart';

void main() {
  for (final width in [360.0, 1100.0]) {
    testWidgets('favorite menus export and reimport folders at width $width', (
      tester,
    ) async {
      final harness = await setUpFavoritesHarness(
        tester,
        width: width,
        folders: const ['Fixture folder'],
        settings: {'webdav': []},
      );
      final root = harness.root;
      final exported = File('${root.path}/saved-favorites.json');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/file_selector'),
        (call) async => switch (call.method) {
          'getSavePath' => exported.path,
          'openFile' => [exported.path],
          _ => null,
        },
      );
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
      }

      Future<void> openLocalMenu() async {
        await tester.tap(
          find.byKey(
            Key(
              width <= 720
                  ? 'favorites-overview-menu'
                  : 'favorites-sidebar-local-menu',
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      try {
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: App.rootNavigatorKey,
            builder: (context, child) => WindowFrame(child!),
            home: const Scaffold(body: FavoritesPage()),
          ),
        );
        await tester.pumpAndSettle();
        final wide = width > 720;
        if (!wide) {
          expect(find.text('Favorites'), findsOneWidget);
          expect(find.text('Overview'), findsNothing);
        } else {
          expect(
            find.byKey(const Key('favorites-overview-menu')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('favorites-sidebar-local-menu')),
            findsOneWidget,
          );
          expect(
            find.byKey(
              const ValueKey('favorites-sidebar-folder-^_^[%local_all%]^_^'),
            ),
            findsOneWidget,
          );
        }
        await openLocalMenu();
        expect(find.text('Import from file'), findsOneWidget);
        expect(find.text('Update Comics Info'), findsOneWidget);
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        expect(find.byType(ContentDialog), findsOneWidget);
        await tester.runAsync(
          () => tester.tap(
            find.descendant(
              of: find.byType(ContentDialog),
              matching: find.text('Fixture folder'),
            ),
          ),
        );
        await settle();
        expect(exported.existsSync(), isTrue);
        final backup = jsonDecode(exported.readAsStringSync());
        expect(backup['name'], 'Fixture folder');
        expect(backup['comics'], isEmpty);

        if (!wide) {
          await tester.tap(find.text('Favorite Folders'));
          await settle();
        }
        await tester.tap(find.byKey(const Key('favorites-all-menu')));
        await tester.pumpAndSettle();
        expect(find.text('Export'), findsOneWidget);
        expect(find.text('Import from file'), findsOneWidget);
        expect(find.text('Delete Folder'), findsNothing);
        App.rootPop();
        await tester.pumpAndSettle();

        if (wide) {
          await tester.tap(
            find.byKey(
              const ValueKey('favorites-sidebar-folder-Fixture folder'),
            ),
          );
        } else {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Fixture folder').last);
        }
        await settle();
        await tester.tap(find.byKey(const Key('favorites-folder-menu')));
        await tester.pumpAndSettle();
        for (final label in [
          'Rename',
          'Reorder',
          'Export',
          'Update Comics Info',
          'Delete Folder',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        App.rootPop();
        await tester.pumpAndSettle();
        if (!wide) {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
        await openLocalMenu();
        await tester.runAsync(() => tester.tap(find.text('Import from file')));
        await settle();
        expect(harness.manager.folderNames, contains('Fixture folder(0)'));
        expect(tester.takeException(), isNull);
      } finally {
        messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/file_selector'),
          null,
        );
        await harness.dispose(tester);
      }
    });
  }
}
