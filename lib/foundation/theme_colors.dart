import 'dart:io';

import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/app_style.dart';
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
  final scheme = _paperScheme(
    SeedColorScheme.fromSeeds(
      primaryKey: primary,
      secondaryKey: secondary,
      tertiaryKey: tertiary,
      brightness: brightness,
      tones: FlexTones.vividBackground(brightness),
    ),
    brightness,
  );
  final theme = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    cardColor: scheme.surfaceContainerLow,
    fontFamily: key.fontFamily,
    fontFamilyFallback: key.fontFamilyFallback,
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
  final buttonText = theme.textTheme.labelLarge?.copyWith(
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );
  final result = theme.copyWith(
    listTileTheme: ListTileThemeData(
      subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.textSecondary,
      ),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: AppStroke.rule,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.primary,
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 40),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        elevation: 0,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 40),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        side: BorderSide(
          color: scheme.outline.withValues(alpha: 0.55),
          width: 0.8,
        ),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: buttonText,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 40),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        elevation: 1,
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        shape: const CircleBorder(),
        foregroundColor: scheme.onSurface,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shadowColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.xlAll),
      titleTextStyle: theme.textTheme.headlineSmall?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 20 / 14,
        color: scheme.textSecondary,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
      textStyle: theme.textTheme.titleMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.inverseSurface,
      elevation: 2,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onInverseSurface,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      actionTextColor: scheme.inversePrimary,
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      disabledThumbColor: scheme.onSurface.withValues(alpha: 0.38),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return scheme.onSurface.withValues(alpha: 0.38);
        }
        return states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.surfaceContainerLowest;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return scheme.surfaceContainerHighest;
        }
        return states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.surfaceContainerHighest;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : scheme.outline,
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.smAll),
      side: BorderSide(
        color: scheme.outline.withValues(alpha: 0.4),
        width: 0.6,
      ),
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.primaryContainer,
      labelStyle: theme.textTheme.labelLarge?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: Colors.transparent,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(scheme.outline),
      crossAxisMargin: 2,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: AppRadius.lgAll,
        borderSide: BorderSide(
          color: scheme.outline,
          width: AppStroke.hairline,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: AppRadius.lgAll,
        borderSide: BorderSide(
          color: scheme.outline,
          width: AppStroke.hairline,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppRadius.lgAll,
        borderSide: BorderSide(color: scheme.primary, width: 1.4),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: AppRadius.lgAll,
        borderSide: BorderSide(
          color: scheme.outline.withValues(alpha: 0.2),
          width: AppStroke.hairline,
        ),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: AppMotion.tooltipWait,
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: AppRadius.smAll,
      ),
      textStyle: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onInverseSurface,
      ),
    ),
    iconTheme: IconThemeData(color: scheme.onSurface, size: 24),
  );
  _themeCache[key] = result;
  return result;
}

ColorScheme _paperScheme(ColorScheme base, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final surface = dark ? PaperPalette.darkSurface : PaperPalette.lightSurface;
  final onSurface = dark
      ? PaperPalette.darkOnSurface
      : PaperPalette.lightOnSurface;
  return base.copyWith(
    surface: surface,
    surfaceContainerLowest: dark
        ? PaperPalette.darkSurfaceLowest
        : PaperPalette.lightSurfaceLowest,
    surfaceContainerLow: dark
        ? PaperPalette.darkSurfaceLow
        : PaperPalette.lightSurfaceLow,
    surfaceContainer: dark
        ? PaperPalette.darkSurfaceContainer
        : PaperPalette.lightSurfaceContainer,
    surfaceContainerHigh: dark
        ? PaperPalette.darkSurfaceHigh
        : PaperPalette.lightSurfaceHigh,
    surfaceContainerHighest: dark
        ? PaperPalette.darkSurfaceHighest
        : PaperPalette.lightSurfaceHighest,
    onSurface: onSurface,
    onSurfaceVariant: dark
        ? PaperPalette.darkOnSurfaceVariant
        : PaperPalette.lightOnSurfaceVariant,
    outline: dark ? PaperPalette.darkOutline : PaperPalette.lightOutline,
    outlineVariant: dark
        ? PaperPalette.darkOutlineVariant
        : PaperPalette.lightOutlineVariant,
    primaryContainer: Color.alphaBlend(
      base.primary.withValues(alpha: dark ? 0.20 : 0.14),
      surface,
    ),
    onPrimaryContainer: base.primary,
    secondaryContainer: Color.alphaBlend(
      base.secondary.withValues(alpha: dark ? 0.18 : 0.12),
      surface,
    ),
    onSecondaryContainer: base.secondary,
    tertiaryContainer: Color.alphaBlend(
      base.tertiary.withValues(alpha: dark ? 0.18 : 0.12),
      surface,
    ),
    onTertiaryContainer: base.tertiary,
    inverseSurface: onSurface,
    onInverseSurface: surface,
    error: dark ? PaperPalette.darkDanger : PaperPalette.lightDanger,
    errorContainer: dark
        ? PaperPalette.darkDangerContainer
        : PaperPalette.lightDangerContainer,
    onErrorContainer: dark ? PaperPalette.darkDanger : PaperPalette.lightDanger,
  );
}

ColorScheme previewPaperScheme(Color primary, Brightness brightness) {
  return _paperScheme(
    SeedColorScheme.fromSeeds(
      primaryKey: primary,
      brightness: brightness,
      tones: FlexTones.vividBackground(brightness),
    ),
    brightness,
  );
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
