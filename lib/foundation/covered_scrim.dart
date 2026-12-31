import 'package:material_ui/material_ui.dart';

/// Shared dimming strength for every overlay that darkens what sits beneath it.
abstract final class AppScrim {
  static const double lightOpacity = 0.28;
  static const double darkOpacity = 0.42;

  static double opacityFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkOpacity : lightOpacity;

  static Color colorFor(BuildContext context, {double progress = 1}) {
    final opacity = opacityFor(Theme.of(context).brightness);
    return Colors.black.withValues(alpha: opacity * progress.clamp(0.0, 1.0));
  }
}

class CoveredScrim extends StatelessWidget {
  const CoveredScrim({super.key, required this.progress, this.child});

  /// Already-curved 0..1 coverage of the layer this scrim darkens.
  final Animation<double> progress;

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final overlay = IgnorePointer(
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: progress,
          child: ColoredBox(color: AppScrim.colorFor(context)),
        ),
      ),
    );
    if (child == null) {
      return overlay;
    }
    return Stack(fit: StackFit.expand, children: [child!, overlay]);
  }
}
