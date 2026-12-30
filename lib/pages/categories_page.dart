import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/ranking_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

import 'source_empty_state.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage>
    with
        TickerProviderStateMixin,
        AutomaticKeepAliveClientMixin<CategoriesPage> {
  var categories = <String>[];

  late TabController controller;

  List<String> _readCategories() {
    final configured = List.from(
      appdata.settings["categories"],
    ).whereType<String>();
    final available = ComicSource.all()
        .map((e) => e.categoryData?.key)
        .whereType<String>();
    return configured.where(available.contains).toList();
  }

  void onSettingsChanged() {
    final updated = _readCategories();
    if (!updated.isEqualTo(categories)) {
      final previous = controller;
      setState(() {
        categories = updated;
        controller = TabController(length: updated.length, vsync: this);
      });
      previous.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    categories = _readCategories();
    appdata.settings.addListener(onSettingsChanged);
    controller = TabController(length: categories.length, vsync: this);
  }

  void addPage() {
    showPopUpWidget(App.rootContext, setCategoryPagesWidget());
  }

  @override
  void dispose() {
    appdata.settings.removeListener(onSettingsChanged);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (categories.isEmpty) {
      return buildSourceEmptyState(
        context: context,
        title: "No Category Pages",
        onManage: addPage,
      );
    }

    return Material(
      child: Column(
        children: [
          AppTabBar(
            controller: controller,
            key: PageStorageKey(categories.toString()),
            tabs: categories.map((e) {
              String title = e;
              try {
                title = getCategoryDataWithKey(e).title;
              } catch (e) {
                // ignore: empty_catches
              }
              return Tab(text: title, key: Key(e));
            }).toList(),
            actionButton: TabActionButton(
              icon: const Icon(Icons.add),
              text: "Add".tl,
              onPressed: addPage,
            ),
          ).paddingTop(context.padding.top),
          Expanded(
            child: SlideTabBarView(
              controller: controller,
              children: categories.map((e) => _CategoryPage(e)).toList(),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class _CategoryPage extends StatefulWidget {
  const _CategoryPage(this.category);

  final String category;

  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<_CategoryPage> {
  static const _categoriesPerChunk = 32;

  CategoryData get data => getCategoryDataWithKey(widget.category);

  final _categoryCache = <int, List<CategoryItem>>{};

  List<CategoryItem> _categoriesOf(int index, BaseCategoryPart part) =>
      _categoryCache.putIfAbsent(index, () => part.categories);

  @override
  void didUpdateWidget(covariant _CategoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      _categoryCache.clear();
    }
  }

  String findComicSourceKey() {
    for (var source in ComicSource.all()) {
      if (source.categoryData?.key == widget.category) {
        return source.key;
      }
    }
    return "";
  }

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget Function(BuildContext)>[];
    final data = this.data;
    if (data.enableRankingPage || data.buttons.isNotEmpty) {
      blocks.add((context) => buildTitle(data.title));
      blocks.add(
        (context) => Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
          child: Wrap(
            children: [
              if (data.enableRankingPage)
                buildTag("Ranking".tl, () {
                  context.to(() => RankingPage(categoryKey: data.key));
                }),
              for (var buttonData in data.buttons)
                buildTag(buttonData.label.tl, buttonData.onTap),
            ],
          ),
        ),
      );
    }

    for (var index = 0; index < data.categories.length; index++) {
      final part = data.categories[index];
      if (part.enableRandom) {
        blocks.add(
          (context) => buildTitleWithRefresh(part.title, () {
            setState(() {
              _categoryCache.remove(index);
            });
          }),
        );
      } else {
        blocks.add((context) => buildTitle(part.title));
      }
      final categories = _categoriesOf(index, part);
      if (categories.isEmpty) {
        blocks.add((context) => buildTagStrip(const []));
        continue;
      }
      for (
        var start = 0;
        start < categories.length;
        start += _categoriesPerChunk
      ) {
        final chunkStart = start;
        final end = chunkStart + _categoriesPerChunk < categories.length
            ? chunkStart + _categoriesPerChunk
            : categories.length;
        final isLast = end == categories.length;
        blocks.add(
          (context) => buildTagStrip(
            categories,
            start: chunkStart,
            end: end,
            bottomPadding: isLast ? 16 : 0,
          ),
        );
      }
    }
    return SmoothScrollProvider(
      builder: (context, controller, physics) => CustomScrollView(
        controller: controller,
        physics: physics,
        slivers: [
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => blocks[index](context),
              childCount: blocks.length,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 5, 10),
      child: Text(
        title.tl,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget buildTitleWithRefresh(String title, void Function() onRefresh) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 5, 10),
      child: Row(
        children: [
          Text(
            title.tl,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
          ),
          const Spacer(),
          IconButton(onPressed: onRefresh, icon: const Icon(Icons.refresh)),
        ],
      ),
    );
  }

  Widget buildTagStrip(
    List<CategoryItem> categories, {
    int start = 0,
    int? end,
    double bottomPadding = 16,
  }) {
    final stop = end ?? categories.length;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, bottomPadding),
      child: Wrap(
        children: [
          for (var index = start; index < stop; index++)
            buildCategory(categories[index]),
        ],
      ),
    );
  }

  Widget buildCategory(CategoryItem c) {
    return buildTag(c.label, () {
      var context = App.mainNavigatorKey!.currentContext!;
      c.target.jump(context);
    });
  }

  Widget buildTag(String label, VoidCallback onClick) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Builder(
        builder: (context) {
          return Material(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            color: context.colorScheme.primaryContainer.toOpacity(0.72),
            child: InkWell(
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              onTap: onClick,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(label),
              ),
            ),
          );
        },
      ),
    );
  }

  bool get enableTranslation => App.locale.languageCode == 'zh';
}
