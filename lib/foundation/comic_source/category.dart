part of 'comic_source.dart';

class CategoryData {
  final String title;

  final List<BaseCategoryPart> categories;

  final bool enableRankingPage;

  final String key;

  final List<CategoryButtonData> buttons;

  const CategoryData({
    required this.title,
    required this.categories,
    required this.enableRankingPage,
    required this.key,
    this.buttons = const [],
  });
}

class CategoryButtonData {
  final String label;

  final void Function() onTap;

  const CategoryButtonData({
    required this.label,
    required this.onTap,
  });
}

class CategoryItem {
  final String label;

  final PageJumpTarget target;

  const CategoryItem(this.label, this.target);
}

abstract class BaseCategoryPart {
  String get title;

  List<CategoryItem> get categories;

  bool get enableRandom;

  const BaseCategoryPart();
}

class FixedCategoryPart extends BaseCategoryPart {
  @override
  final List<CategoryItem> categories;

  @override
  bool get enableRandom => false;

  @override
  final String title;

  const FixedCategoryPart(this.title, this.categories);
}

class RandomCategoryPart extends BaseCategoryPart {
  final List<CategoryItem> all;

  final int randomNumber;

  @override
  final String title;

  @override
  bool get enableRandom => true;

  List<CategoryItem> _categories() {
    if (randomNumber >= all.length) {
      return all;
    }
    var start = math.Random().nextInt(all.length - randomNumber);
    return all.sublist(start, start + randomNumber);
  }

  @override
  List<CategoryItem> get categories => _categories();

  const RandomCategoryPart(
    this.title,
    this.all,
    this.randomNumber,
  );
}

class DynamicCategoryPart extends BaseCategoryPart {
  final JSAutoFreeFunction loader;

  final String sourceKey;

  @override
  List<CategoryItem> get categories {
    var data = loader([]);
    if (data is! List) {
      throw "DynamicCategoryPart loader must return a List";
    }
    var res = <CategoryItem>[];
    for (var item in data) {
      if (item is! Map) {
        throw "DynamicCategoryPart loader must return a List of Map";
      }
      var label = item['label'];
      var target = PageJumpTarget.parse(sourceKey, item['target']);
      if (label is! String) {
        throw "Category label must be a String";
      }
      res.add(CategoryItem(label, target));
    }
    return res;
  }

  @override
  bool get enableRandom => false;

  @override
  final String title;

  const DynamicCategoryPart(this.title, this.loader, this.sourceKey);
}

CategoryData getCategoryDataWithKey(String key) {
  for (var source in ComicSource.all()) {
    if (source.categoryData?.key == key) {
      return source.categoryData!;
    }
  }
  throw "Unknown category key $key";
}
