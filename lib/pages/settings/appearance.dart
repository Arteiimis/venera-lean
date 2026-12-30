part of 'settings_page.dart';

class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key});

  Future<void> _editColor(BuildContext context) async {
    final color = await showAppDialog<Color>(
      context: context,
      builder: (_) => ThemeColorDialog(
        initialColor: resolveThemeColor(
          'custom',
          appdata.settings['customThemeColor'],
        ),
      ),
    );
    if (color == null) return;
    appdata.settings['customThemeColor'] = color.toARGB32();
    appdata.settings['color'] = 'custom';
    await appdata.saveData();
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['appearance']!;
    final builders = <String, SettingsEntryBuilder>{
      'appearance.themeMode': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'appearance.themeColor': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'appearance.customThemeColor': (context, entry) {
        return ListenableBuilder(
          listenable: appdata.settings.listenKeys([
            'color',
            'customThemeColor',
          ]),
          builder: (context, _) {
            final color = resolveThemeColor(
              'custom',
              appdata.settings['customThemeColor'],
            );
            return SettingsGroupCard(
              children: [
                ListTile(
                  leading: CircleAvatar(radius: 14, backgroundColor: color),
                  title: Text(entry.titleKey.tl),
                  subtitle: Text(themeColorHex(color)),
                  trailing: Icon(
                    Icons.chevron_right,
                    color: Theme.of(context).colorScheme.textTertiary,
                  ),
                  onTap: () => _editColor(context),
                ),
              ],
            );
          },
        );
      },
      'appearance.homeLayout': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        onTap: () => openSettingsSubpage(
          context,
          'appearance.homeLayout',
          (_) => const HomeLayoutPage(),
        ),
      ),
      'appearance.initialPage': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'appearance.comicDisplayMode': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'appearance.comicTileScale': (context, entry) => SettingsSliderTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        min: 0.5,
        max: 1.5,
        interval: 0.05,
      ),
      'appearance.comicListDisplayMode': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'appearance.favoriteStatusOnTile': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
      ),
      'appearance.onlineFavoriteStatusOnTile': (context, entry) =>
          SettingsSwitchTile(
            title: entry.titleKey.tl,
            binding: _entryBinding(entry),
          ),
      'appearance.historyStatusOnTile': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
      ),
      'appearance.collapseMainSidebar': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
      ),
      'appearance.language': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry, onChanged: App.forceRebuildTree),
        options: _entryOptions(entry),
      ),
      'appearance.convertTraditional': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry, onChanged: App.forceRebuildTree),
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}
