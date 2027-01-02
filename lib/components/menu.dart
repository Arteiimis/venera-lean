part of "components.dart";

const _menuHorizontalMargin = 10.0;
const _menuBottomMargin = 15.0;

void showMenuX(BuildContext context, Offset location, List<MenuEntry> entries) {
  Navigator.of(context, rootNavigator: true).push(
    _MenuRoute(entries, location, motionDuration: AppMotion.standard(context)),
  );
}

Widget appTextSelectionContextMenuBuilder(
  BuildContext context,
  EditableTextState state,
) {
  return _SelectionContextMenu(
    anchors: state.contextMenuAnchors,
    items: state.contextMenuButtonItems,
    hideToolbar: () => state.hideToolbar(),
  );
}

Widget appSelectableRegionContextMenuBuilder(
  BuildContext context,
  SelectableRegionState state,
) {
  return _SelectionContextMenu(
    anchors: state.contextMenuAnchors,
    items: state.contextMenuButtonItems,
    hideToolbar: () => state.hideToolbar(),
  );
}

class _MenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _MenuLayoutDelegate({required this.anchor});

  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var left = anchor.dx;
    if (left < _menuHorizontalMargin) {
      left = _menuHorizontalMargin;
    }
    if (left + childSize.width > size.width - _menuHorizontalMargin) {
      left = size.width - childSize.width - _menuHorizontalMargin;
    }
    var top = anchor.dy;
    if (top + childSize.height > size.height - _menuBottomMargin) {
      top = size.height - childSize.height - _menuBottomMargin;
    }
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_MenuLayoutDelegate oldDelegate) =>
      anchor != oldDelegate.anchor;
}

class _SelectionContextMenu extends StatelessWidget {
  const _SelectionContextMenu({
    required this.anchors,
    required this.items,
    required this.hideToolbar,
  });

  final TextSelectionToolbarAnchors anchors;

  final List<ContextMenuButtonItem> items;

  final VoidCallback hideToolbar;

  static IconData? _iconFor(ContextMenuButtonType type) => switch (type) {
    ContextMenuButtonType.cut => Icons.content_cut,
    ContextMenuButtonType.copy => Icons.copy,
    ContextMenuButtonType.paste => Icons.content_paste,
    ContextMenuButtonType.selectAll => Icons.select_all,
    ContextMenuButtonType.delete => Icons.delete_outline,
    ContextMenuButtonType.lookUp => Icons.search,
    ContextMenuButtonType.searchWeb => Icons.public,
    ContextMenuButtonType.share => Icons.share,
    ContextMenuButtonType.liveTextInput => Icons.document_scanner_outlined,
    ContextMenuButtonType.custom => null,
  };

  @override
  Widget build(BuildContext context) {
    final entries = <MenuEntry>[
      for (final item in items)
        if (item.onPressed != null)
          MenuEntry(
            text: AdaptiveTextSelectionToolbar.getButtonLabel(context, item),
            icon: _iconFor(item.type),
            onClick: () {
              hideToolbar();
              item.onPressed!();
            },
          ),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();
    return CustomSingleChildLayout(
      delegate: _MenuLayoutDelegate(anchor: anchors.primaryAnchor),
      child: _MenuPanel(entries: entries),
    );
  }
}

class _MenuPanel extends StatelessWidget {
  const _MenuPanel({required this.entries});

  final List<MenuEntry> entries;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = entries.any((e) => e.icon != null) ? 242.0 : 216.0;
    return Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: AppRadius.lgAll,
        boxShadow: [
          BoxShadow(
            color: colors.shadow.toOpacity(0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: BlurEffect(
        borderRadius: AppRadius.lgAll,
        child: Material(
          color: colors.surfaceContainerHigh.toOpacity(0.96),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.lgAll,
            side: BorderSide(
              color: colors.outlineVariant,
              width: AppStroke.hairline,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [for (final entry in entries) _MenuEntryTile(entry)],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuEntryTile extends StatelessWidget {
  const _MenuEntryTile(this.entry);

  final MenuEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: AppRadius.smAll,
      onTap: entry.onClick,
      child: SizedBox(
        height: 35,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              if (entry.icon != null) ...[
                Icon(
                  entry.icon,
                  size: 18,
                  color: entry.color ?? colors.textSecondary,
                ),
                const SizedBox(width: 10),
              ],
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

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final wrapped = [
      for (final entry in entries)
        MenuEntry(
          text: entry.text,
          icon: entry.icon,
          color: entry.color,
          onClick: () {
            Navigator.of(context).pop();
            entry.onClick();
          },
        ),
    ];
    return CustomSingleChildLayout(
      delegate: _MenuLayoutDelegate(anchor: location),
      child: _MenuPanel(entries: wrapped),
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
