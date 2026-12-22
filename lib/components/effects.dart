part of 'components.dart';

class BlurEffect extends StatelessWidget {
  final Widget child;

  final double blur;

  final BorderRadius? borderRadius;

  const BlurEffect({
    required this.child,
    this.borderRadius,
    this.blur = 15,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    // A zero-sigma BackdropFilter still forces an offscreen saveLayer.
    if (blur <= 0) {
      return ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.zero,
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: blur,
          sigmaY: blur,
          tileMode: TileMode.mirror,
        ),
        child: child,
      ),
    );
  }
}

/// Text with a stroked outline drawn from the theme's inverse surface color,
/// keeping it readable over any reader background.
class StrokedText extends StatelessWidget {
  const StrokedText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 14,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = context.colorScheme.onInverseSurface,
          ),
        ),
        Text(text),
      ],
    );
  }
}
