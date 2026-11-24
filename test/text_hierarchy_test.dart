import 'dart:io';

import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

import 'support/test_translations.dart';

Comic _comic() => Comic(
  'Local comic',
  'file://${Directory.current.path}/assets/app_icon.png',
  'local-comic',
  'Some Author',
  const [],
  'A short summary',
  'test',
  null,
  null,
);

Widget _tileHost(Comic comic) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(width: 420, height: 160, child: ComicTile(comic: comic)),
    ),
  ),
);

TextStyle? _styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style;

void main() {
  setUp(() async {
    await ensureTestTranslations();
    appdata.settings['comicDisplayMode'] = 'detailed';
    appdata.settings['showFavoriteStatusOnTile'] = false;
    appdata.settings['showHistoryStatusOnTile'] = false;
  });

  testWidgets('secondary and tertiary levels follow the theme color scheme', (
    tester,
  ) async {
    late ColorScheme scheme;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            scheme = context.colorScheme;
            return const SizedBox();
          },
        ),
      ),
    );

    final secondary = (const TextStyle(
      fontSize: 12,
    )).secondary(tester.element(find.byType(SizedBox)));
    final tertiary = (const TextStyle(
      fontSize: 12,
    )).tertiary(tester.element(find.byType(SizedBox)));
    expect(secondary.color, scheme.textSecondary);
    expect(secondary.fontSize, 12);
    expect(tertiary.color, scheme.textTertiary);
    expect(tertiary.fontSize, 12);
  });

  test('supporting levels always recede from the primary text', () {
    // `FlexTones.vividBackground` lifts `onSurfaceVariant` above `onSurface` in
    // dark mode, so hierarchy must be derived from `onSurface` instead.
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final scheme = SeedColorScheme.fromSeeds(
        primaryKey: Colors.blue,
        brightness: brightness,
        tones: FlexTones.vividBackground(brightness),
      );
      double contrast(Color color) {
        // Text colors carry alpha, so measure what is actually composited on
        // top of the surface.
        final blended = Color.alphaBlend(color, scheme.surface);
        final light = blended.computeLuminance() + 0.05;
        final dark = scheme.surface.computeLuminance() + 0.05;
        return light > dark ? light / dark : dark / light;
      }

      final primary = contrast(scheme.onSurface);
      final secondary = contrast(scheme.textSecondary);
      final tertiary = contrast(scheme.textTertiary);
      expect(secondary, lessThan(primary), reason: '${brightness.name} secondary');
      expect(tertiary, lessThan(secondary), reason: '${brightness.name} tertiary');
      // Supporting text must still be readable, not decorative.
      expect(secondary, greaterThan(4.5), reason: '${brightness.name} secondary');
      expect(tertiary, greaterThan(3), reason: '${brightness.name} tertiary');
    }
  });

  testWidgets('comic tile keeps the title primary and mutes supporting lines', (
    tester,
  ) async {
    await tester.pumpWidget(_tileHost(_comic()));
    await tester.pumpAndSettle();

    final title = _styleOf(tester, 'Local comic');
    final subtitle = _styleOf(tester, 'Some Author');
    final description = _styleOf(tester, 'A short summary');

    // The title keeps the default onSurface color: the supporting lines must
    // not compete with it.
    expect(title?.color, isNull);
    expect(title?.fontWeight, FontWeight.w500);
    expect(subtitle?.color, isNot(title?.color));
    expect(subtitle?.color, isNotNull);
    expect(description?.color, subtitle?.color);
    expect(tester.takeException(), isNull);
  });
}
