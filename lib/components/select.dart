part of 'components.dart';

class Select extends StatelessWidget {
  const Select({
    super.key,
    required this.current,
    required this.values,
    this.onTap,
    this.minWidth,
  });

  final String? current;

  final List<String> values;

  final void Function(int index)? onTap;

  final double? minWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        border: Border.all(
          color: colors.outline.withValues(alpha: 0.45),
          width: AppStroke.hairline,
        ),
        borderRadius: AppRadius.lgAll,
      ),
      child: InkWell(
        borderRadius: AppRadius.lgAll,
        onTap: () {
          var renderBox = context.findRenderObject() as RenderBox;
          var offset = renderBox.localToGlobal(Offset.zero);
          var size = renderBox.size;
          showMenu(
            elevation: 3,
            color: context.colorScheme.surfaceContainerHigh,
            context: context,
            useRootNavigator: true,
            popUpAnimationStyle: AppMotion.standardStyleFor(context),
            constraints: BoxConstraints(
              minWidth: size.width,
              maxWidth: size.width,
            ),
            position: RelativeRect.fromLTRB(
              offset.dx,
              offset.dy + size.height + 2,
              offset.dx + size.height + 2,
              offset.dy,
            ),
            items: values
                .map(
                  (e) => PopupMenuItem(
                    height: App.isMobile ? 46 : 40,
                    value: e,
                    child: Text(e),
                  ),
                )
                .toList(),
          ).then((value) {
            if (value != null) {
              onTap?.call(values.indexOf(value));
            }
          });
        },
        child: SizedBox(
          height: 40,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: minWidth != null ? (minWidth! - 32) : 0,
                  ),
                  child: Text(
                    current ?? ' ',
                    style: ts.s14,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_drop_down,
                size: 20,
                color: context.colorScheme.textSecondary,
              ),
            ],
          ).padding(const EdgeInsets.symmetric(horizontal: 16)),
        ),
      ),
    );
  }
}

class OptionChip extends StatelessWidget {
  const OptionChip({
    super.key,
    required this.text,
    required this.isSelected,
    required this.onTap,
  });

  final String text;

  final bool isSelected;

  final void Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final foreground = isSelected
        ? colors.onPrimaryContainer
        : colors.textSecondary;
    return AnimatedContainer(
      duration: AppMotion.micro(context),
      curve: AppMotion.microCurve,
      decoration: BoxDecoration(
        color: isSelected ? colors.primaryContainer : colors.surfaceContainer,
        border: Border.all(
          color: isSelected
              ? colors.primary.withValues(alpha: 0.4)
              : colors.outline.withValues(alpha: 0.35),
          width: AppStroke.hairline,
        ),
        borderRadius: AppRadius.smAll,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: AppRadius.smAll,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Text(
              text,
              style: AppText.bodySm.copyWith(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
