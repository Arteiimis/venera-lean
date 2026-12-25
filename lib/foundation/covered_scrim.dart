import 'package:material_ui/material_ui.dart';

const double _lightMaxOpacity = 0.28;
const double _darkMaxOpacity = 0.42;

class CoveredScrim extends StatelessWidget {
  const CoveredScrim({super.key, required this.progress, this.child});

  /// Already-curved 0..1 coverage of the layer this scrim darkens.
  final Animation<double> progress;

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final maxOpacity = Theme.of(context).brightness == Brightness.dark
        ? _darkMaxOpacity
        : _lightMaxOpacity;
    final overlay = IgnorePointer(
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: progress,
          child: ColoredBox(color: Colors.black.withValues(alpha: maxOpacity)),
        ),
      ),
    );
    if (child == null) {
      return overlay;
    }
    return Stack(fit: StackFit.expand, children: [child!, overlay]);
  }
}
