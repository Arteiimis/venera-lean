part of 'settings_page.dart';

class ExploreSettings extends StatefulWidget {
  const ExploreSettings({super.key});

  @override
  State<ExploreSettings> createState() => _ExploreSettingsState();
}

class _ExploreSettingsState extends State<ExploreSettings> {
  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Explore".tl)),
        SelectSetting(
          title: "Display mode of comic tile".tl,
          settingKey: "comicDisplayMode",
          optionTranslation: {"detailed": "Detailed".tl, "brief": "Brief".tl},
        ).toSliver(),
        _SliderSetting(
          title: "Size of comic tile".tl,
          settingsIndex: "comicTileScale",
          interval: 0.05,
          min: 0.5,
          max: 1.5,
        ).toSliver(),
        _PopupWindowSetting(
          title: "Explore Pages".tl,
          builder: setExplorePagesWidget,
        ).toSliver(),
        _PopupWindowSetting(
          title: "Category Pages".tl,
          builder: setCategoryPagesWidget,
        ).toSliver(),
        _PopupWindowSetting(
          title: "Network Favorite Pages".tl,
          builder: setFavoritesPagesWidget,
        ).toSliver(),
        _PopupWindowSetting(
          title: "Search Sources".tl,
          builder: setSearchSourcesWidget,
        ).toSliver(),
        _SwitchSetting(
          title: "Show favorite status on comic tile".tl,
          settingKey: "showFavoriteStatusOnTile",
        ).toSliver(),
        _SwitchSetting(
          title: "Show online favorite status on comic tile".tl,
          settingKey: "showOnlineFavoriteStatusOnTile",
        ).toSliver(),
        _SwitchSetting(
          title: "Show history on comic tile".tl,
          settingKey: "showHistoryStatusOnTile",
        ).toSliver(),
        _SwitchSetting(
          title: "Reverse default chapter order".tl,
          settingKey: "reverseChapterOrder",
        ).toSliver(),
        _PopupWindowSetting(
          title: "Keyword blocking".tl,
          builder: () => _ManageBlockingWordsView(
            title: "Keyword blocking",
            settingsKey: "blockedWords",
          ),
        ).toSliver(),
        _PopupWindowSetting(
          title: "Comment keyword blocking".tl,
          builder: () => _ManageBlockingWordsView(
            title: "Comment keyword blocking",
            settingsKey: "blockedCommentWords",
          ),
        ).toSliver(),
        SelectSetting(
          title: "Default Search Target".tl,
          settingKey: "defaultSearchTarget",
          optionTranslation: {
            '_aggregated_': "Aggregated".tl,
            ...(() {
              var map = <String, String>{};
              for (var c in ComicSource.all()) {
                map[c.key] = c.name;
              }
              return map;
            }()),
          },
        ).toSliver(),
        SelectSetting(
          title: "Auto Language Filters".tl,
          settingKey: "autoAddLanguageFilter",
          optionTranslation: {
            'none': "None".tl,
            'chinese': "Chinese",
            'english': "English",
            'japanese': "Japanese",
          },
        ).toSliver(),
        SelectSetting(
          title: "Initial Page".tl,
          settingKey: "initialPage",
          optionTranslation: {
            '0': "Home Page".tl,
            '1': "Favorites Page".tl,
            '2': "Explore Page".tl,
            '3': "Categories Page".tl,
          },
        ).toSliver(),
        SelectSetting(
          title: "Display mode of comic list".tl,
          settingKey: "comicListDisplayMode",
          optionTranslation: {
            "paging": "Paging".tl,
            "Continuous": "Continuous".tl,
          },
        ).toSliver(),
      ],
    );
  }
}

class _ManageBlockingWordsView extends StatefulWidget {
  const _ManageBlockingWordsView({
    required this.title,
    required this.settingsKey,
  });

  final String title;

  final String settingsKey;

  @override
  State<_ManageBlockingWordsView> createState() =>
      _ManageBlockingWordsViewState();
}

class _ManageBlockingWordsViewState extends State<_ManageBlockingWordsView> {
  @override
  Widget build(BuildContext context) {
    assert(appdata.settings[widget.settingsKey] is List);
    return PopUpWidgetScaffold(
      title: widget.title.tl,
      tailing: [
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: Text("Add".tl),
          onPressed: add,
        ),
      ],
      body: SmoothScrollProvider(
        builder: (context, controller, physics) => ListView.builder(
          controller: controller,
          physics: physics,
          itemCount: appdata.settings[widget.settingsKey].length,
          itemBuilder: (context, index) {
            return ListTile(
              title: Text(appdata.settings[widget.settingsKey][index]),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  appdata.settings[widget.settingsKey].removeAt(index);
                  appdata.saveData();
                  setState(() {});
                },
              ),
            );
          },
        ),
      ),
    );
  }

  void add() {
    showAppDialog(
      context: App.rootContext,
      builder: (context) {
        var controller = TextEditingController();
        String? error;
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Add keyword".tl,
              content: TextField(
                controller: controller,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  label: Text("Keyword".tl),
                  errorText: error,
                ),
                onChanged: (s) {
                  if (error != null) {
                    setState(() {
                      error = null;
                    });
                  }
                },
              ).paddingHorizontal(12),
              actions: [
                Button.filled(
                  onPressed: () {
                    if (appdata.settings[widget.settingsKey].contains(
                      controller.text,
                    )) {
                      setState(() {
                        error = "Keyword already exists".tl;
                      });
                      return;
                    }
                    appdata.settings[widget.settingsKey].add(controller.text);
                    appdata.saveData();
                    this.setState(() {});
                    context.pop();
                  },
                  child: Text("Add".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

Widget setExplorePagesWidget() {
  return _MultiPagesFilter(
    title: "Explore Pages".tl,
    settingsIndex: "explore_pages",
    pages: {
      for (var c in ComicSource.all())
        for (var page in c.explorePages) page.title: page.title.ts(c.key),
    },
  );
}

Widget setCategoryPagesWidget() {
  return _MultiPagesFilter(
    title: "Category Pages".tl,
    settingsIndex: "categories",
    pages: {
      for (var c in ComicSource.all())
        if (c.categoryData != null) c.categoryData!.key: c.categoryData!.title,
    },
  );
}

Widget setFavoritesPagesWidget() {
  return _MultiPagesFilter(
    title: "Network Favorite Pages".tl,
    settingsIndex: "favorites",
    pages: {
      for (var c in ComicSource.all())
        if (c.favoriteData != null) c.favoriteData!.key: c.favoriteData!.title,
    },
  );
}

Widget setSearchSourcesWidget() {
  return _MultiPagesFilter(
    title: "Search Sources".tl,
    settingsIndex: "searchSources",
    pages: {
      for (var c in ComicSource.all())
        if (c.searchPageData != null) c.key: c.name,
    },
  );
}
