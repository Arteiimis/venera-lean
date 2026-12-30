import 'package:material_ui/material_ui.dart';

/// Visual-only radii for the paper theme. Layout metrics stay in [AppLayout].
abstract final class AppRadius {
  static const double sm = 4;
  static const double lg = 10;
  static const double xl = 16;
  static const double full = 999;
  static const double nav = 12;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius fullAll = BorderRadius.all(Radius.circular(full));
  static const BorderRadius navAll = BorderRadius.all(Radius.circular(nav));
}

/// Type scale from the Folio preview (size / line-height / weight / tracking).
abstract final class AppText {
  static const TextStyle headline = TextStyle(
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
  );
  static const TextStyle titleMd = TextStyle(
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle titleSm = TextStyle(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle labelSm = TextStyle(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
  );
  static const TextStyle bodyMd = TextStyle(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle bodySm = TextStyle(
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle caption = TextStyle(
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
  );
}

/// Hairline widths for cards, outlines and dividers.
abstract final class AppStroke {
  static const double hairline = 0.6;
  static const double rule = 1;
}

/// The theme supplies enabled/focused borders, which win over [border] alone,
/// so borderless fields must clear every state explicitly.
extension BorderlessInputDecoration on InputDecoration {
  InputDecoration get borderless => _withBorder(InputBorder.none);

  InputDecoration get underlined => _withBorder(const UnderlineInputBorder());

  InputDecoration _withBorder(InputBorder border) => copyWith(
    border: border,
    enabledBorder: border,
    focusedBorder: border,
    disabledBorder: border,
    errorBorder: border,
    focusedErrorBorder: border,
  );
}

/// Paper surface colors. Neutral surfaces keep cover art and seeded accents
/// as the only saturated areas of the UI.
abstract final class PaperPalette {
  static const Color lightSurface = Color(0xFFFAF8F4);
  static const Color lightSurfaceLowest = Color(0xFFFFFFFF);
  static const Color lightSurfaceLow = Color(0xFFF5F2EC);
  static const Color lightSurfaceContainer = Color(0xFFEFEBE4);
  static const Color lightSurfaceHigh = Color(0xFFE9E4DC);
  static const Color lightSurfaceHighest = Color(0xFFE2DDD4);
  static const Color lightOnSurface = Color(0xFF1C1A17);
  static const Color lightOnSurfaceVariant = Color(0xFF5F5A52);
  static const Color lightOutline = Color(0xFF8A8378);
  static const Color lightOutlineVariant = Color(0x1F1C1A17);

  static const Color darkSurface = Color(0xFF121110);
  static const Color darkSurfaceLowest = Color(0xFF0C0B0A);
  static const Color darkSurfaceLow = Color(0xFF1A1816);
  static const Color darkSurfaceContainer = Color(0xFF201E1B);
  static const Color darkSurfaceHigh = Color(0xFF272420);
  static const Color darkSurfaceHighest = Color(0xFF2F2B26);
  static const Color darkOnSurface = Color(0xFFEDE8DF);
  static const Color darkOnSurfaceVariant = Color(0xFFCFC9BE);
  static const Color darkOutline = Color(0xFF8E877C);
  static const Color darkOutlineVariant = Color(0x29EDE8DF);

  static const Color lightDanger = Color(0xFFB3261E);
  static const Color lightDangerContainer = Color(0xFFF9DEDC);
  static const Color darkDanger = Color(0xFFF2B8B5);
  static const Color darkDangerContainer = Color(0xFF4A1F1C);
}
