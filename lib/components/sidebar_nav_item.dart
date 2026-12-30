part of 'components.dart';

/// Shared selection surface for the main rail, settings master and favorites
/// sidebar so all three keep identical geometry and selected colors.
class SidebarNavItem extends StatelessWidget {
  const SidebarNavItem({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.selectable = true,
  });

  final bool selected;

  final VoidCallback onTap;

  final Widget child;

  final bool selectable;

  static Color foregroundColor(ColorScheme colors, {required bool selected}) {
    return selected ? colors.onPrimaryContainer : colors.onSurface;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selectable ? selected : null,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.navAll,
        child: AnimatedContainer(
          duration: AppMotion.micro(context),
          curve: AppMotion.microCurve,
          constraints: const BoxConstraints(minHeight: AppLayout.navRowHeight),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? colors.primaryContainer : null,
            borderRadius: AppRadius.navAll,
          ),
          child: child,
        ),
      ),
    );
  }
}
