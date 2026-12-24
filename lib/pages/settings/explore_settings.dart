part of 'settings_page.dart';

class BrowseSettings extends StatelessWidget {
  const BrowseSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['browse']!;
    final builders = <String, SettingsEntryBuilder>{
      'browse.sourceManager': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => context.to(() => const ComicSourcePage()),
      ),
      'browse.autoUpdateSources': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(
          entry,
          onChanged: () {
            if (appdata.settings['autoUpdateComicSources'] == true) {
              unawaited(ComicSourcePage.runStartupUpdates());
            }
          },
        ),
      ),
      'browse.explorePages': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => openSettingsSubpage(
          context,
          'browse.explorePages',
          (_) => MultiPagesFilterPage(
            titleKey: entry.titleKey,
            settingsIndex: entry.settingKey!,
            pages: _explorePagesMap(),
          ),
        ),
      ),
      'browse.categoryPages': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => openSettingsSubpage(
          context,
          'browse.categoryPages',
          (_) => MultiPagesFilterPage(
            titleKey: entry.titleKey,
            settingsIndex: entry.settingKey!,
            pages: _categoryPagesMap(),
          ),
        ),
      ),
      'browse.favoritePages': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => openSettingsSubpage(
          context,
          'browse.favoritePages',
          (_) => MultiPagesFilterPage(
            titleKey: entry.titleKey,
            settingsIndex: entry.settingKey!,
            pages: _favoritePagesMap(),
          ),
        ),
      ),
      'browse.searchSources': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => openSettingsSubpage(
          context,
          'browse.searchSources',
          (_) => MultiPagesFilterPage(
            titleKey: entry.titleKey,
            settingsIndex: entry.settingKey!,
            pages: _searchSourcesMap(),
          ),
        ),
      ),
      'browse.defaultSearchTarget': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: [
          const SettingOption('_aggregated_', 'Aggregated'),
          for (final source in ComicSource.all())
            SettingOption(source.key, source.name),
        ],
      ),
      'browse.autoLanguageFilter': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'browse.blockedWords': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => openSettingsSubpage(
          context,
          'browse.blockedWords',
          (_) => BlockingWordsPage(
            titleKey: entry.titleKey,
            settingsKey: entry.settingKey!,
          ),
        ),
      ),
      'browse.blockedCommentWords': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        onTap: () => openSettingsSubpage(
          context,
          'browse.blockedCommentWords',
          (_) => BlockingWordsPage(
            titleKey: entry.titleKey,
            settingsKey: entry.settingKey!,
          ),
        ),
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}

Map<String, String> _explorePagesMap() => {
  for (final c in ComicSource.all())
    for (final page in c.explorePages) page.title: page.title.ts(c.key),
};

Map<String, String> _categoryPagesMap() => {
  for (final c in ComicSource.all())
    if (c.categoryData != null) c.categoryData!.key: c.categoryData!.title,
};

Map<String, String> _favoritePagesMap() => {
  for (final c in ComicSource.all())
    if (c.favoriteData != null) c.favoriteData!.key: c.favoriteData!.title,
};

Map<String, String> _searchSourcesMap() => {
  for (final c in ComicSource.all())
    if (c.searchPageData != null) c.key: c.name,
};

Widget setExplorePagesWidget() => multiPagesFilterPopup(
  titleKey: 'Explore Pages',
  settingsIndex: 'explore_pages',
  pages: _explorePagesMap(),
);

Widget setCategoryPagesWidget() => multiPagesFilterPopup(
  titleKey: 'Category Pages',
  settingsIndex: 'categories',
  pages: _categoryPagesMap(),
);

Widget setFavoritesPagesWidget() => multiPagesFilterPopup(
  titleKey: 'Network Favorite Pages',
  settingsIndex: 'favorites',
  pages: _favoritePagesMap(),
);

Widget setSearchSourcesWidget() => multiPagesFilterPopup(
  titleKey: 'Search Sources',
  settingsIndex: 'searchSources',
  pages: _searchSourcesMap(),
);
