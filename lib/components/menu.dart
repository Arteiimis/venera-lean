part of "components.dart";

void showMenuX(BuildContext context, Offset location, List<MenuEntry> entries) {
  Navigator.of(context, rootNavigator: true).push(
    _MenuRoute(entries, location, motionDuration: AppMotion.standard(context)),
  );
}

class _MenuRoute<T> extends PopupRoute<T> {
  final List<MenuEntry> entries;

  final Offset location;

  final Duration? motionDuration;

  _MenuRoute(this.entries, this.location, {this.motionDuration});

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "menu";

  double get entryHeight => 35;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    var width = entries.first.icon == null ? 216.0 : 242.0;
    final size = MediaQuery.of(context).size;
    var left = location.dx;
    if (left < 10) {
      left = 10;
    }
    if (left + width > size.width - 10) {
      left = size.width - width - 10;
    }
    var top = location.dy;
    var height = 8 + entryHeight * entries.length;
    if (top + height > size.height - 15) {
      top = size.height - height - 15;
    }
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: AppRadius.lgAll,
              boxShadow: [
                BoxShadow(
                  color: context.colorScheme.shadow.toOpacity(0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: BlurEffect(
              borderRadius: AppRadius.lgAll,
              child: Material(
                color: context.colorScheme.surfaceContainerHigh.toOpacity(0.96),
                shape: RoundedRectangleBorder(
                  borderRadius: AppRadius.lgAll,
                  side: BorderSide(
                    color: context.colorScheme.outlineVariant,
                    width: AppStroke.hairline,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Container(
                  width: width,
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: entries
                        .map((e) => buildEntry(e, context))
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget buildEntry(MenuEntry entry, BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: AppRadius.smAll,
      onTap: () {
        Navigator.of(context).pop();
        entry.onClick();
      },
      child: SizedBox(
        height: entryHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              if (entry.icon != null)
                Icon(
                  entry.icon,
                  size: 18,
                  color: entry.color ?? colors.textSecondary,
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  message: entry.text,
                  child: Text(
                    entry.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyMd.copyWith(
                      fontWeight: FontWeight.w500,
                      color: entry.color ?? colors.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Duration get transitionDuration =>
      motionDuration ?? AppMotion.route(AppMotion.standardDuration);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: AppMotion.directional(animation, curve: AppMotion.standardCurve),
      child: child,
    );
  }
}

class MenuEntry {
  final String text;
  final IconData? icon;
  final Color? color;
  final void Function() onClick;

  MenuEntry({required this.text, this.icon, this.color, required this.onClick});
}
