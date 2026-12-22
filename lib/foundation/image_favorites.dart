part of "history.dart";

class ImageFavorite {
  final String eid;
  final String id;
  final int ep;
  final String epName;
  final String sourceKey;
  String imageKey;
  int page;
  bool? isAutoFavorite;

  ImageFavorite(
    this.page,
    this.imageKey,
    this.isAutoFavorite,
    this.eid,
    this.id,
    this.ep,
    this.sourceKey,
    this.epName,
  );

  Map<String, dynamic> toJson() {
    return {
      'page': page,
      'imageKey': imageKey,
      'isAutoFavorite': isAutoFavorite,
      'eid': eid,
      'id': id,
      'ep': ep,
      'sourceKey': sourceKey,
      'epName': epName,
    };
  }

  ImageFavorite.fromJson(Map<String, dynamic> json)
    : page = json['page'],
      imageKey = json['imageKey'],
      isAutoFavorite = json['isAutoFavorite'],
      eid = json['eid'],
      id = json['id'],
      ep = json['ep'],
      sourceKey = json['sourceKey'],
      epName = json['epName'];

  ImageFavorite copyWith({
    int? page,
    String? imageKey,
    bool? isAutoFavorite,
    String? eid,
    String? id,
    int? ep,
    String? sourceKey,
    String? epName,
  }) {
    return ImageFavorite(
      page ?? this.page,
      imageKey ?? this.imageKey,
      isAutoFavorite ?? this.isAutoFavorite,
      eid ?? this.eid,
      id ?? this.id,
      ep ?? this.ep,
      sourceKey ?? this.sourceKey,
      epName ?? this.epName,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ImageFavorite &&
        other.id == id &&
        other.sourceKey == sourceKey &&
        other.page == page &&
        other.eid == eid &&
        other.ep == ep;
  }

  @override
  int get hashCode => Object.hash(id, sourceKey, page, eid, ep);
}

class ImageFavoritesEp {
  String eid;
  final int ep;
  int maxPage;
  String epName;
  List<ImageFavorite> imageFavorites;

  ImageFavoritesEp(
    this.eid,
    this.ep,
    this.imageFavorites,
    this.epName,
    this.maxPage,
  );

  bool get isHasFirstPage {
    return imageFavorites[0].page == firstPage;
  }

  bool get isHasImageKey {
    return imageFavorites.every((e) => e.imageKey != "");
  }

  Map<String, dynamic> toJson() {
    return {
      'eid': eid,
      'ep': ep,
      'maxPage': maxPage,
      'epName': epName,
      'imageFavorites': imageFavorites.map((e) => e.toJson()).toList(),
    };
  }
}

class ImageFavoritesComic {
  final String id;
  final String title;
  String subTitle;
  String author;
  final String sourceKey;

  int maxPage;
  List<String> tags;
  List<String> translatedTags;
  final DateTime time;
  List<ImageFavoritesEp> imageFavoritesEp;
  final Map<String, dynamic> other;

  ImageFavoritesComic(
    this.id,
    this.imageFavoritesEp,
    this.title,
    this.sourceKey,
    this.tags,
    this.translatedTags,
    this.time,
    this.author,
    this.other,
    this.subTitle,
    this.maxPage,
  );

  bool get isAllHasImageKey {
    return imageFavoritesEp.every(
      (e) => e.imageFavorites.every((j) => j.imageKey != ""),
    );
  }

  int get maxPageFromEp {
    int temp = 0;
    for (var e in imageFavoritesEp) {
      temp += e.maxPage;
    }
    return temp;
  }

  bool get isAllHasFirstPage {
    return imageFavoritesEp.every((e) => e.isHasFirstPage);
  }

  Iterable<ImageFavorite> get images sync* {
    for (var e in imageFavoritesEp) {
      yield* e.imageFavorites;
    }
  }

  @override
  bool operator ==(Object other) {
    return other is ImageFavoritesComic &&
        other.id == id &&
        other.sourceKey == sourceKey;
  }

  @override
  int get hashCode => Object.hash(id, sourceKey);

  factory ImageFavoritesComic.fromRow(Row r) {
    var tempImageFavoritesEp = jsonDecode(r["image_favorites_ep"]);
    List<ImageFavoritesEp> finalImageFavoritesEp = [];
    tempImageFavoritesEp.forEach((i) {
      List<ImageFavorite> temp = [];
      i["imageFavorites"].forEach((j) {
        temp.add(
          ImageFavorite(
            j["page"],
            j["imageKey"],
            j["isAutoFavorite"],
            i["eid"],
            r["id"],
            i["ep"],
            r["source_key"],
            i["epName"],
          ),
        );
      });
      finalImageFavoritesEp.add(
        ImageFavoritesEp(
          i["eid"],
          i["ep"],
          temp,
          i["epName"],
          i["maxPage"] ?? 1,
        ),
      );
    });
    return ImageFavoritesComic(
      r["id"],
      finalImageFavoritesEp,
      r["title"],
      r["source_key"],
      r["tags"].split(","),
      r["translated_tags"].split(","),
      DateTime.fromMillisecondsSinceEpoch(r["time"]),
      r["author"],
      jsonDecode(r["other"]),
      r["sub_title"],
      r["max_page"],
    );
  }
}

class ImageFavoriteManager with ChangeNotifier {
  Database get _db => HistoryManager()._db;

  int _revision = 0;
  int _fullTableLoads = 0;
  List<ImageFavoritesComic>? _decoded;
  int _decodedRevision = -1;
  Database? _decodedDb;
  ImageFavoritesComputed? _computed;
  int _computedRevision = -1;
  Database? _computedDb;

  @visibleForTesting
  int get fullTableLoads => _fullTableLoads;

  List<ImageFavoritesComic> _decodedComics() {
    final db = _db;
    final cached = _decoded;
    if (cached != null &&
        _decodedRevision == _revision &&
        identical(_decodedDb, db)) {
      return cached;
    }
    _fullTableLoads++;
    var rows = db.select("select * from image_favorites;");
    List<ImageFavoritesComic> comics;
    try {
      comics = rows.map((e) => ImageFavoritesComic.fromRow(e)).toList();
    } catch (e, stackTrace) {
      Log.error("Unhandled Exception", e.toString(), stackTrace);
      comics = const [];
    }
    _decoded = comics;
    _decodedRevision = _revision;
    _decodedDb = db;
    return comics;
  }

  void _invalidateDecoded() {
    _revision++;
  }

  List<ImageFavoritesComic> get comics => getAll();

  static ImageFavoriteManager? _cache;

  ImageFavoriteManager._();

  factory ImageFavoriteManager() => (_cache ??= ImageFavoriteManager._());

  void init() {
    _db.execute(
      "CREATE TABLE IF NOT EXISTS image_favorites ("
      "id TEXT,"
      "title TEXT NOT NULL,"
      "sub_title TEXT,"
      "author TEXT,"
      "tags TEXT,"
      "translated_tags TEXT,"
      "time int,"
      "max_page int,"
      "source_key TEXT NOT NULL,"
      "image_favorites_ep TEXT NOT NULL,"
      "other TEXT NOT NULL,"
      "PRIMARY KEY (id,source_key)"
      ");",
    );
  }

  void addOrUpdateOrDelete(ImageFavoritesComic favorite, [bool notify = true]) {
    if (favorite.imageFavoritesEp.isEmpty) {
      _db.execute(
        """
      delete from image_favorites
      where id == ? and source_key == ?;
    """,
        [favorite.id, favorite.sourceKey],
      );
      _invalidateDecoded();
    } else {
      List<ImageFavoritesEp> tempImageFavoritesEp = [];
      for (var e in favorite.imageFavoritesEp) {
        int index = tempImageFavoritesEp.indexWhere((i) {
          return i.ep == e.ep;
        });
        // 再做一层保险, 防止出现ep为0的脏数据
        if (index == -1 && e.ep > 0) {
          tempImageFavoritesEp.add(e);
        }
      }
      tempImageFavoritesEp.sort((a, b) => a.ep.compareTo(b.ep));
      List<dynamic> finalImageFavoritesEp = jsonDecode(
        jsonEncode(tempImageFavoritesEp),
      );
      for (var e in tempImageFavoritesEp) {
        List<Map> finalImageFavorites = [];
        int epIndex = tempImageFavoritesEp.indexOf(e);
        for (ImageFavorite j in e.imageFavorites) {
          int index = finalImageFavorites.indexWhere(
            (i) => i["page"] == j.page,
          );
          if (index == -1 && j.page > 0) {
            // isAutoFavorite 为 null 不写入数据库, 同时只保留需要的属性, 避免增加太多重复字段在数据库里
            if (j.isAutoFavorite != null) {
              finalImageFavorites.add({
                "page": j.page,
                "imageKey": j.imageKey,
                "isAutoFavorite": j.isAutoFavorite,
              });
            } else {
              finalImageFavorites.add({"page": j.page, "imageKey": j.imageKey});
            }
          }
        }
        finalImageFavorites.sort((a, b) => a["page"].compareTo(b["page"]));
        finalImageFavoritesEp[epIndex]["imageFavorites"] = finalImageFavorites;
      }
      if (tempImageFavoritesEp.isEmpty) {
        throw "Error: No ImageFavoritesEp";
      }
      _db.execute(
        """
      insert or replace into image_favorites(id, title, sub_title, author, tags, translated_tags, time, max_page, source_key, image_favorites_ep, other)
      values(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
    """,
        [
          favorite.id,
          favorite.title,
          favorite.subTitle,
          favorite.author,
          favorite.tags.join(","),
          favorite.translatedTags.join(","),
          favorite.time.millisecondsSinceEpoch,
          favorite.maxPage,
          favorite.sourceKey,
          jsonEncode(finalImageFavoritesEp),
          jsonEncode(favorite.other),
        ],
      );
      _invalidateDecoded();
    }
    if (notify) {
      notifyListeners();
      DataSync.instance?.onDataChanged();
    }
  }

  bool has(String id, String sourceKey, String eid, int page, int ep) {
    var comic = find(id, sourceKey);
    if (comic == null) {
      return false;
    }
    var epIndex = comic.imageFavoritesEp.where((e) => e.eid == eid).firstOrNull;
    if (epIndex == null) {
      return false;
    }
    return epIndex.imageFavorites.any((e) => e.page == page && e.ep == ep);
  }

  List<ImageFavoritesComic> getAll([String? keyword]) {
    final decoded = _decodedComics();
    if (keyword == null || keyword == "") {
      // Callers such as data import mutate the returned list in place.
      return List.of(decoded);
    }
    final lower = keyword.toLowerCase();
    return [
      for (final comic in decoded)
        if (comic.title.toLowerCase().contains(lower) ||
            comic.subTitle.toLowerCase().contains(lower) ||
            comic.tags.join(',').toLowerCase().contains(lower) ||
            comic.translatedTags.join(',').toLowerCase().contains(lower) ||
            comic.author.toLowerCase().contains(lower))
          comic,
    ];
  }

  void deleteImageFavorite(Iterable<ImageFavorite> imageFavoriteList) {
    if (imageFavoriteList.isEmpty) {
      return;
    }
    for (var i in imageFavoriteList) {
      ImageFavoritesProvider.deleteFromCache(i);
    }
    var comics = <ImageFavoritesComic>{};
    for (var i in imageFavoriteList) {
      var comic =
          comics
              .where((c) => c.id == i.id && c.sourceKey == i.sourceKey)
              .firstOrNull ??
          find(i.id, i.sourceKey);
      if (comic == null) {
        continue;
      }
      var ep = comic.imageFavoritesEp.firstWhereOrNull((e) => e.ep == i.ep);
      if (ep == null) {
        continue;
      }
      ep.imageFavorites.remove(i);
      if (ep.imageFavorites.isEmpty) {
        comic.imageFavoritesEp.remove(ep);
      }
      comics.add(comic);
    }
    for (var i in comics) {
      addOrUpdateOrDelete(i, false);
    }
    notifyListeners();
    DataSync.instance?.onDataChanged();
  }

  int get length {
    var res = _db.select("select count(*) from image_favorites;");
    return res.first.values.first! as int;
  }

  List<ImageFavoritesComic> search(String keyword) {
    if (keyword == "") {
      return [];
    }
    return getAll(keyword);
  }

  static Future<ImageFavoritesComputed> computeImageFavorites() async {
    final manager = ImageFavoriteManager();
    while (true) {
      final db = manager._db;
      final revision = manager._revision;
      final cached = manager._computed;
      if (cached != null &&
          manager._computedRevision == revision &&
          identical(manager._computedDb, db)) {
        return cached;
      }
      final ImageFavoritesComputed result;
      final count = manager.length;
      if (count == 0) {
        result = const ImageFavoritesComputed([], [], [], 0);
      } else if (count > 100) {
        result = await _computeImageFavoritesInIsolate(App.dataPath);
      } else {
        result = _computeImageFavorites();
      }
      if (manager._revision != revision || !identical(manager._db, db)) {
        continue;
      }
      manager._computed = result;
      manager._computedRevision = revision;
      manager._computedDb = db;
      return result;
    }
  }

  static Future<ImageFavoritesComputed> _computeImageFavoritesInIsolate(
    String dataPath,
  ) {
    return Isolate.run(() async {
      App.dataPath = dataPath;
      await HistoryManager().init();
      return _computeImageFavorites();
    });
  }

  static ImageFavoritesComputed _computeImageFavorites() {
    const maxLength = 20;

    var comics = ImageFavoriteManager().getAll();
    const List<String> exceptTags = [
      '連載中',
      '',
      'translated',
      'chinese',
      'sole male',
      'sole female',
      'original',
      'doujinshi',
      'manga',
      'multi-work series',
      'mosaic censorship',
      'dilf',
      'bbm',
      'uncensored',
      'full censorship',
    ];

    Map<String, int> tagCount = {};
    Map<String, int> authorCount = {};
    Map<ImageFavoritesComic, int> comicImageCount = {};
    Map<ImageFavoritesComic, int> comicMaxPages = {};
    int count = 0;

    for (var comic in comics) {
      count += comic.images.length;
      for (var tag in comic.tags) {
        String finalTag = tag.split(":").last;
        tagCount[finalTag] = (tagCount[finalTag] ?? 0) + 1;
      }

      if (comic.author != "") {
        String finalAuthor = comic.author;
        authorCount[finalAuthor] =
            (authorCount[finalAuthor] ?? 0) + comic.images.length;
      }
      if (comic.maxPageFromEp < 10) {
        continue;
      }
      comicImageCount[comic] =
          (comicImageCount[comic] ?? 0) + comic.images.length;
      comicMaxPages[comic] = (comicMaxPages[comic] ?? 0) + comic.maxPageFromEp;
    }

    List<String> sortedTags = tagCount.keys.toList()
      ..sort((a, b) => tagCount[b]!.compareTo(tagCount[a]!));

    List<String> sortedAuthors = authorCount.keys.toList()
      ..sort((a, b) => authorCount[b]!.compareTo(authorCount[a]!));

    List<MapEntry<ImageFavoritesComic, int>> sortedComicsByNum =
        comicImageCount.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    validateTag(String tag) {
      if (tag.startsWith("Category:")) {
        return false;
      }
      return !exceptTags.contains(tag.split(":").last.toLowerCase()) &&
          !tag.isNum;
    }

    return ImageFavoritesComputed(
      sortedTags
          .where(validateTag)
          .map((tag) => TextWithCount(tag, tagCount[tag]!))
          .take(maxLength)
          .toList(),
      sortedAuthors
          .map((author) => TextWithCount(author, authorCount[author]!))
          .take(maxLength)
          .toList(),
      sortedComicsByNum
          .map((comic) => TextWithCount(comic.key.title, comic.value))
          .take(maxLength)
          .toList(),
      count,
    );
  }

  ImageFavoritesComic? find(String id, String sourceKey) {
    var row = _db.select(
      """
    select * from image_favorites
    where id == ? and source_key == ?;
    """,
      [id, sourceKey],
    );
    if (row.isEmpty) {
      return null;
    }
    return ImageFavoritesComic.fromRow(row.first);
  }
}

class TextWithCount {
  final String text;
  final int count;

  const TextWithCount(this.text, this.count);
}

class ImageFavoritesComputed {
  final List<TextWithCount> tags;

  final List<TextWithCount> authors;

  final List<TextWithCount> comics;

  final int count;

  const ImageFavoritesComputed(
    this.tags,
    this.authors,
    this.comics,
    this.count,
  );

  bool get isEmpty => tags.isEmpty && authors.isEmpty && comics.isEmpty;
}
