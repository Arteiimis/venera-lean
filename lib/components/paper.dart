part of 'components.dart';

/// Paper surface: surfaceContainerLow with a hairline outline.
class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.onTap,
    this.color,
    this.radius = AppRadius.lg,
    this.margin,
    this.padding,
    this.side,
  });

  final Widget child;

  final VoidCallback? onTap;

  final Color? color;

  final double radius;

  final EdgeInsetsGeometry? margin;

  final EdgeInsetsGeometry? padding;

  final BorderSide? side;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side:
          side ??
          BorderSide(color: colors.outlineVariant, width: AppStroke.hairline),
    );
    Widget content = child;
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }
    if (onTap != null) {
      content = Semantics(
        button: true,
        enabled: true,
        child: InkWell(onTap: onTap, customBorder: shape, child: content),
      );
    }
    Widget card = Material(
      color: color ?? colors.surfaceContainerLow,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: content,
    );
    if (margin != null) {
      card = Padding(padding: margin!, child: card);
    }
    return card;
  }
}
