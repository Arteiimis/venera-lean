part of 'settings_page.dart';

typedef SettingsEntryBuilder =
    Widget Function(BuildContext context, SettingsEntrySpec entry);

class SettingsCategoryView extends StatelessWidget {
  const SettingsCategoryView({
    super.key,
    required this.category,
    required this.builders,
    this.leadingSlivers = const [],
  });

  final SettingsCategorySpec category;
  final Map<String, SettingsEntryBuilder> builders;
  final List<Widget> leadingSlivers;

  @override
  Widget build(BuildContext context) {
    final highlight = SettingsNavigationScope.maybeOf(context)?.highlight;
    final content = <Widget>[...leadingSlivers];
    for (final section in category.sections) {
      final entries = [
        for (final entry in section.entries)
          if (builders.containsKey(entry.id) && (entry.visible?.call() ?? true))
            entry,
      ];
      if (entries.isEmpty) continue;
      content.add(
        SettingsSection(
          title: section.titleKey.tl,
          icon: section.icon,
          collapsible: section.collapsible,
          initiallyExpanded: section.initiallyExpanded,
          showHeader: section.showHeader,
          highlight: highlight,
          entryIds: {for (final entry in entries) entry.id},
          children: [
            for (final entry in entries)
              SettingsEntryAnchor(
                key: ValueKey('settings-entry-${entry.id}'),
                id: entry.id,
                highlight: highlight,
                child: builders[entry.id]!(context, entry),
              ),
          ],
        ),
      );
    }
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text(category.titleKey.tl)),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            context.pageGutter,
            context.contentIsCompact ? 12 : 16,
            context.pageGutter,
            context.pageBottomPadding,
          ),
          sliver: SliverMainAxisGroup(slivers: content),
        ),
      ],
    );
  }
}

SettingBinding _entryBinding(
  SettingsEntrySpec entry, {
  VoidCallback? onChanged,
}) {
  return SettingBinding(key: entry.settingKey!, onChanged: onChanged);
}

List<SettingOption> _entryOptions(SettingsEntrySpec entry) => [
  for (final option in entry.valueLabels.entries)
    SettingOption(option.key, option.value),
];

void closeSettingsSubpage(BuildContext context) {
  final detail = DetailPaneScope.maybeOf(context);
  final onBack = detail?.onBack;
  if (onBack != null) {
    onBack();
  } else {
    context.pop();
  }
}
