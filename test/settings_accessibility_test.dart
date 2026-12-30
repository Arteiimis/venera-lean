import 'dart:ui' show Tristate;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/settings_tiles.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/theme_colors.dart';

import 'support/test_translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTestTranslations);

  ThemeData theme() => buildAppTheme(Colors.blue, null, null, Brightness.light);

  Widget host(Widget child) => MaterialApp(
    theme: theme(),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('compact switch offers a 48px target and toggles once per tap', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var value = false;
      final changes = <bool>[];
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, setState) => CompactSwitch(
              value: value,
              onChanged: (next) => setState(() {
                changes.add(next);
                value = next;
              }),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(CompactSwitch)), const Size(48, 48));
      expect(
        tester
            .getSemantics(find.byType(CompactSwitch))
            .flagsCollection
            .isToggled,
        Tristate.isFalse,
      );
      await tester.tap(find.byType(CompactSwitch));
      await tester.pump();
      expect(changes, [true]);
      expect(
        tester
            .getSemantics(find.byType(CompactSwitch))
            .flagsCollection
            .isToggled,
        Tristate.isTrue,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'settings rows keep button semantics, dividers and 48px actions',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var taps = 0;
        final toggles = <bool>[];
        await tester.pumpWidget(
          host(
            SizedBox(
              width: 420,
              child: SettingsGroupCard(
                children: [
                  SettingsNavigationTile(
                    title: 'Navigate',
                    onTap: () => taps++,
                  ),
                  SettingsNavigationTile(
                    title: 'Disabled',
                    enabled: false,
                    onTap: () => taps += 100,
                  ),
                  SettingsActionTile(
                    title: 'Clear',
                    actionLabel: 'Run',
                    onAction: () => taps += 10,
                  ),
                  SettingsSwitchTile(
                    title: 'Help row',
                    value: false,
                    help: 'Help body',
                    onChanged: toggles.add,
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(Divider), findsNWidgets(3));
        final navFlags = tester
            .getSemantics(find.text('Navigate'))
            .flagsCollection;
        expect(navFlags.isButton, isTrue);
        expect(navFlags.isEnabled, Tristate.isTrue);
        await tester.tap(find.text('Navigate'));
        await tester.pump();
        expect(taps, 1);

        final disabledFlags = tester
            .getSemantics(find.text('Disabled'))
            .flagsCollection;
        expect(disabledFlags.isEnabled, Tristate.isFalse);
        await tester.tap(find.text('Disabled'));
        await tester.pump();
        expect(taps, 1);

        final runButton = find.widgetWithText(TextButton, 'Run');
        expect(tester.getSize(runButton).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(find.byTooltip('Help')), const Size(48, 48));
        await tester.tap(find.text('Help row'));
        await tester.pump();
        expect(toggles, [true]);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('sidebar items grow for wrapped labels and expose selection', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var taps = 0;
      await tester.pumpWidget(
        host(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 256,
              child: SidebarNavItem(
                selected: true,
                onTap: () => taps++,
                child: Row(
                  children: [
                    const Icon(Icons.widgets_outlined, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Network & Security',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.labelSm,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(
        tester.getSize(find.byType(SidebarNavItem)).height,
        greaterThan(48),
      );
      expect(tester.takeException(), isNull);
      final flags = tester
          .getSemantics(find.text('Network & Security'))
          .flagsCollection;
      expect(flags.isSelected, Tristate.isTrue);
      expect(flags.isButton, isTrue);
      await tester.tap(find.text('Network & Security'));
      expect(taps, 1);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('page bottom padding includes the system navigation inset', (
    tester,
  ) async {
    double compactBottom = 0;
    double regularBottom = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 48),
            size: Size(360, 800),
          ),
          child: Column(
            children: [
              ContentSizeScope(
                size: ContentSize.compact,
                child: Builder(
                  builder: (context) {
                    compactBottom = context.pageBottomPadding;
                    return const SizedBox();
                  },
                ),
              ),
              ContentSizeScope(
                size: ContentSize.regular,
                child: Builder(
                  builder: (context) {
                    regularBottom = context.pageBottomPadding;
                    return const SizedBox();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(compactBottom, 88);
    expect(regularBottom, 104);
  });
}
