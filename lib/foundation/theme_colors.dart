import 'dart:io';

import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/foundation/motion.dart';

const themeColors = <String, Color>{
  'red': Colors.red,
  'pink': Colors.pink,
  'purple': Colors.purple,
  'deepPurple': Colors.deepPurple,
  'indigo': Colors.indigo,
  'blue': Colors.blue,
  'lightBlue': Colors.lightBlue,
  'cyan': Colors.cyan,
  'teal': Colors.teal,
  'green': Colors.green,
  'lightGreen': Colors.lightGreen,
  'lime': Colors.lime,
  'yellow': Colors.yellow,
  'amber': Colors.amber,
  'orange': Colors.orange,
  'deepOrange': Colors.deepOrange,
  'brown': Colors.brown,
  'blueGrey': Colors.blueGrey,
};

Color resolveThemeColor(Object? name, Object? custom) {
  if (name == 'custom' &&
      custom is int &&
      custom >= 0 &&
      custom <= 0xffffffff) {
    return Color(custom | 0xff000000);
  }
  return themeColors[name] ?? Colors.blue;
}

Color? parseThemeHex(String text) {
  final hex = text.trim().replaceFirst(RegExp(r'^#'), '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(0xff000000 | int.parse(hex, radix: 16));
}

String themeColorHex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

const _desktopFontFallback = <String>[
  'Segoe UI',
  'Noto Sans SC',
  'Noto Sans TC',
  'Noto Sans',
  'Microsoft YaHei',
  'PingFang SC',
  'Arial',
  'sans-serif',
];

final Map<_ThemeCacheKey, ThemeData> _themeCache = {};
int _themeBuildCount = 0;

@visibleForTesting
int get themeBuildCount => _themeBuildCount;

@visibleForTesting
void resetThemeCacheStats() {
  _themeCache.clear();
  _themeBuildCount = 0;
}

ThemeData buildAppTheme(
  Color primary,
  Color? secondary,
  Color? tertiary,
  Brightness brightness,
) {
  final useDesktopFont = Platform.isLinux || Platform.isWindows;
  final key = _ThemeCacheKey(
    primary,
    secondary,
    tertiary,
    brightness,
    useDesktopFont ? 'Noto Sans CJK' : null,
    useDesktopFont ? _desktopFontFallback : null,
  );
  final cached = _themeCache[key];
  if (cached != null) return cached;
  _themeBuildCount++;
  final theme = ThemeData(
    colorScheme: SeedColorScheme.fromSeeds(
      primaryKey: primary,
      secondaryKey: secondary,
      tertiaryKey: tertiary,
      brightness: brightness,
      tones: FlexTones.vividBackground(brightness),
    ),
    fontFamily: key.fontFamily,
    fontFamilyFallback: key.fontFamilyFallback,
    tooltipTheme: const TooltipThemeData(waitDuration: AppMotion.tooltipWait),
    // Fallback for routes created outside AppPageRoute; AppPageRoute uses the
    // same builder directly.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: SlidePageTransitionBuilder(),
        TargetPlatform.iOS: SlidePageTransitionBuilder(),
        TargetPlatform.fuchsia: SlidePageTransitionBuilder(),
        TargetPlatform.linux: SlidePageTransitionBuilder(),
        TargetPlatform.macOS: SlidePageTransitionBuilder(),
        TargetPlatform.windows: SlidePageTransitionBuilder(),
      },
    ),
  );
  final result = theme.copyWith(
    listTileTheme: ListTileThemeData(
      subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.textSecondary,
      ),
    ),
  );
  _themeCache[key] = result;
  return result;
}

class _ThemeCacheKey {
  const _ThemeCacheKey(
    this.primary,
    this.secondary,
    this.tertiary,
    this.brightness,
    this.fontFamily,
    this.fontFamilyFallback,
  );

  final Color primary;
  final Color? secondary;
  final Color? tertiary;
  final Brightness brightness;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  @override
  bool operator ==(Object other) {
    if (other is! _ThemeCacheKey) return false;
    if (primary != other.primary ||
        secondary != other.secondary ||
        tertiary != other.tertiary ||
        brightness != other.brightness ||
        fontFamily != other.fontFamily) {
      return false;
    }
    final left = fontFamilyFallback;
    final right = other.fontFamilyFallback;
    if (left == null || right == null) return left == right;
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    primary,
    secondary,
    tertiary,
    brightness,
    fontFamily,
    fontFamilyFallback == null ? null : Object.hashAll(fontFamilyFallback!),
  );
}
